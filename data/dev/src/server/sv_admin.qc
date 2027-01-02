
//
// Admins / GMs (2026-12-08): server operators designate admins, admins get a gold
// name tag and can kick / ban players.
//
// The operator designates admins by editing admins.txt — one character name per line,
// "#" lines are comments — in the server's own directory, next to chr/. It is NOT in
// data/, so admin names never enter the repo. The server re-reads the file every time
// it needs to know, so the operator's edit takes effect on the next login (and on the
// next /kick / /ban) without a restart. A player made an admin while online gets the
// tag and the powers on their next login; one who is removed keeps them until they
// log out (their next /kick / /ban already fails, because those re-read the file).
// There is no in-game promotion: only the server operator designates admins.
//
// Bans live in banned.txt, same directory, one name per line. Since the 2026-12-15
// character select update bans are account-wide: /ban of an online character writes the
// ACCOUNT name, enforced at account login and again at EnterWorld (sv_saveload.qc), so
// an alt character can't evade it. Legacy entries naming a character still block that
// character at EnterWorld. /ban of an offline character reads ACCOUNT= from its
// .chr and bans that account too (cook pass B, 2027-01-01); only a character with
// no readable ACCOUNT= stamp falls back to the character name as given.
// /unban removes the name (use the account name for account bans). The operator can also
// edit banned.txt by hand (same format). Both files are read case-insensitively and
// tolerate Windows line endings.
//
// Kick / ban across map nodes: the game is a cluster, so when the target isn't on
// this node the kick is sent to the other nodes as a "tr_kick" cluster event
// (SV_ParseClusterEvent, sv_social.qc). The ban itself is a file, so it is enforced
// at login on whichever node the player reaches.
//
// Chat commands (sv_chat.qc, CSEv_Chat_fs — work from any channel, flood-protected,
// not muted, like /played). The name is the first word after the command and the
// rest is the reason, the same convention as /w: a character name with a space in it
// can't be targeted by these commands, just as it can't be whispered to.
//   /kick <name> [reason]   drop the player from the game
//   /ban <name> [reason]    ban the character's account and kick them if they're online
//   /unban <name>           lift a ban
//   /resetpw <name>         a new temporary password for an account (account or character name), told to the admin only (2026-12-29)
//

#define ADMIN_FILE "admins.txt"
#define BAN_FILE "banned.txt"
#define BAN_TMP_FILE "banned.tmp"

// TRUE if name (any case) is listed in filename, one per line ("#" = comment, blank = skip).
// The file is re-read every time, so the operator's edit takes effect without a restart.
// A missing file just means nobody is listed.
float(string filename, string name) Admin_IsListed =
{
	float f;
	string line;

	name = strtrim(name);
	if (name == "")
		return FALSE;

	f = fopen(filename, FILE_READ);
	if (f < 0)
		return FALSE;
	while ((line = fgets(f)))
	{
		line = strtrim(Social_StripCR(line));
		if (line == "")
			continue;
		if (substring(line, 0, 1) == "#")
			continue;
		if (Social_SameName(line, name))
		{
			fclose(f);
			return TRUE;
		}
	}
	fclose(f);
	return FALSE;
};

// Is this character an admin? (re-reads admins.txt — see the header)
float(string name) Admin_IsAdmin =
{
	return Admin_IsListed(ADMIN_FILE, name);
};

// Is this account/character name banned? (re-reads banned.txt — see the header)
float(string name) Admin_IsBanned =
{
	return Admin_IsListed(BAN_FILE, name);
};

// Ban this name (account name for online targets): append to banned.txt unless already listed.
// TRUE = the name is now in the file (or was already there).
float(string name) Admin_Ban =
{
	float f;

	if (Admin_IsBanned(name))
		return TRUE;

	f = fopen(BAN_FILE, FILE_APPEND);
	if (f < 0)
		return FALSE;
	fputs(f, name, "\n");
	fclose(f);
	return TRUE;
};

// Unban this name: rewrite banned.txt without the name (temp file + rename, so a
// crash can't truncate the live list). TRUE = the name was listed and is now gone.
float(string name) Admin_Unban =
{
	float f;
	float tmp;
	string line;
	float found = FALSE;

	f = fopen(BAN_FILE, FILE_READ);
	if (f < 0)
		return FALSE; // no ban file: nobody is banned

	tmp = fopen(BAN_TMP_FILE, FILE_WRITE);
	if (tmp < 0)
	{
		fclose(f);
		return FALSE;
	}
	while ((line = fgets(f)))
	{
		line = strtrim(Social_StripCR(line));
		if (line == "")
			continue;
		if (substring(line, 0, 1) == "#")
		{
			fputs(tmp, line, "\n");
			continue;
		}
		if (Social_SameName(line, name))
		{
			found = TRUE;
			continue; // drop this line
		}
		fputs(tmp, line, "\n");
	}
	fclose(f);
	fclose(tmp);

	if (!found)
	{
		fremove(BAN_TMP_FILE);
		return FALSE;
	}
	if (frename(BAN_TMP_FILE, BAN_FILE) != 0)
	{
		fremove(BAN_TMP_FILE);
		return FALSE;
	}
	return TRUE;
};

// Drop target from the game. If they're on this node, drop them here; otherwise send
// the kick to the other nodes (Admin_ClusterEvent). banned = TRUE says "banned" in
// the messages instead of "kicked". The admin is always told what happened.
void(entity admin, string target, string reason, float banned) Admin_DropPlayer =
{
	entity e;
	string verb = "kicked";
	string verbing = "Kicked";

	if (banned)
	{
		verb = "banned";
		verbing = "Banned";
	}

	e = Social_FindPlayer(target);
	if (e)
	{
		if (reason != "")
			Social_Notify(e, sprintf("^1You have been %s by %s. Reason: %s", verb, admin.loginname, reason));
		else
			Social_Notify(e, sprintf("^1You have been %s by %s.", verb, admin.loginname));
		if (reason != "")
			Social_Notify(admin, sprintf("^3%s %s. Reason: %s", verbing, e.loginname, reason));
		else
			Social_Notify(admin, sprintf("^3%s %s.", verbing, e.loginname));
		print(sprintf("[%s] %s %s %s\n", verbing, admin.loginname, verb, e.loginname)); // server console
		e.combatlog_exempt = TRUE; // kicked/banned, not combat-logging
		stuffcmd(e, "set tremor_no_autoreconnect 1\n"); // kicked/banned: no auto-reconnect
	dropclient(e);
		return;
	}

	// Not on this node: the other nodes get the kick. (If they're offline everywhere
	// the event just finds nobody, which is harmless.) info = banned:target:reason,
	// so the reason keeps its colons (Social_Rest, not Social_Part, reads it).
	clusterevent("", Social_NodeToken(), "tr_kick", strcat(ftos(banned), ":", target, ":", reason));
	Social_Notify(admin, sprintf("^3%s is not on this map. The %s was sent to the other maps.", target, verb));
};

// A kick / ban from another map node. info = banned(0/1):target:reason.
// TRUE = it was a tr_kick event.
float(string from, string cmd, string info) Admin_ClusterEvent =
{
	entity e;
	string target;
	string reason;
	float banned;

	if (cmd != "tr_kick")
		return FALSE;

	// Asked from this node: the target was already handled directly (or isn't here).
	if (Social_FindPlayer(from))
		return TRUE;

	banned = stof(Social_Part(info, 0));
	target = Social_Part(info, 1);
	reason = Social_Rest(info, 2);

	e = Social_FindPlayer(target);
	if (!e)
		return TRUE;

	if (banned)
	{
		if (reason != "")
			Social_Notify(e, sprintf("^1You have been banned by %s. Reason: %s", from, reason));
		else
			Social_Notify(e, sprintf("^1You have been banned by %s.", from));
		print(strcat("[Banned] ", from, " banned ", e.loginname, "\n")); // server console
	}
	else
	{
		if (reason != "")
			Social_Notify(e, sprintf("^1You have been kicked by %s. Reason: %s", from, reason));
		else
			Social_Notify(e, sprintf("^1You have been kicked by %s.", from));
		print(strcat("[Kicked] ", from, " kicked ", e.loginname, "\n")); // server console
	}
	e.combatlog_exempt = TRUE; // kicked/banned, not combat-logging
	stuffcmd(e, "set tremor_no_autoreconnect 1\n"); // kicked/banned: no auto-reconnect
	dropclient(e);
	return TRUE;
};

// Split "name [reason]" after a command: the name is the first word, the rest is the reason.
// QuakeC passes strings by value, so the results come back in these globals, not in parameters.
string admin_split_name;
string admin_split_reason;
void(string rest) Admin_SplitTarget =
{
	float sp;

	rest = strtrim(rest);
	sp = strstrofs(rest, " ", 0);
	if (sp < 0)
	{
		admin_split_name = rest;
		admin_split_reason = "";
		return;
	}
	admin_split_name = substring(rest, 0, sp);
	admin_split_reason = strtrim(substring(rest, sp + 1, strlen(rest) - sp - 1));
};

// "/resetpw name": the account gets a random password and its saved logins end. Never an empty one: an account without a password can't be
// logged in to at all (CSEv_AccountLogin_ss)
void(entity admin, string name) Admin_ResetPassword =
{
	string pw = "", abc = "abcdefghjkmnpqrstuvwxyz23456789", acc;
	float i, r = Account_Load(name);

	if (!r)
	{	// a character's name: its account
		if (Character_LoadFileVerified(name) == 1)
		{
			acc = ReadSaveString("ACCOUNT");
			if (acc != "")
				r = Account_Load(acc);
		}
	}
	if (r != 1)
	{
		Social_Notify(admin, (r < 0) ? "^1That account's save is damaged, nothing was changed." : "^xFF0No account or character by that name.");
		return;
	}
	for (i = 0; i < 10; i++)
		pw = strcat(pw, substring(abc, min(strlen(abc) - 1, floor(random() * strlen(abc))), 1));
	acc_password_hash = EncodePassword(acc_name, pw);
	acc_token_hash = "";
	if (!Account_Save())
	{
		Social_Notify(admin, "^1The account can't be written right now, nothing was changed.");
		return;
	}
	Social_Notify(admin, sprintf("^2Account ^7%s^2 has a new password: ^7%s", acc_name, pw));
	Social_Notify(admin, "^8Capital letters in the account name count. Send it to them privately.");
};

// One admin chat command from the chat input box (CSEv_Chat_fs, sv_chat.qc).
// TRUE = the text was an admin command (handled here, never sent as chat).
float(entity admin, string text) Admin_HandleChat =
{
	string lower;
	string rest;
	string target;
	string reason;
	string cname;

	lower = strtolower(text);

	// /resetpw
	if (lower == "/resetpw" || substring(lower, 0, 9) == "/resetpw ")
	{
		if (CheckChatFlood(admin))
			return TRUE;
		if (!Admin_IsAdmin(admin.loginname))
		{
			Social_Notify(admin, "^1You are not an admin.");
			return TRUE;
		}
		target = strtrim(substring(text, 9, strlen(text) - 9));
		if (target == "" || strlen(target) > CHARNAME_MAX || !CharName_IsSafe(target))
		{
			Social_Notify(admin, "^xFF0Usage: /resetpw <account or character name>");
			return TRUE;
		}
		Admin_ResetPassword(admin, target);
		return TRUE;
	}

	// /kick
	if (lower == "/kick" || substring(lower, 0, 6) == "/kick ")
	{
		// Flood check first: Admin_IsAdmin re-reads admins.txt, and the
		// rejection notify must not be an unflooded amplification path.
		if (CheckChatFlood(admin))
			return TRUE;
		if (!Admin_IsAdmin(admin.loginname))
		{
			Social_Notify(admin, "^1You are not an admin.");
			return TRUE;
		}
		if (lower == "/kick")
		{
			Social_Notify(admin, "^xFF0Usage: /kick <name> [reason]");
			return TRUE;
		}
		Admin_SplitTarget(substring(text, 6, strlen(text) - 6));
		target = admin_split_name;
		reason = admin_split_reason;
		if (strlen(target) > CHARNAME_MAX || !CharName_IsSafe(target))
		{
			Social_Notify(admin, "^xFF0No player by that name.");
			return TRUE;
		}
		// On this node, or on another map node (Admin_DropPlayer sends the kick there).
		// If they're offline everywhere the event just finds nobody.
		Admin_DropPlayer(admin, target, reason, FALSE);
		return TRUE;
	}

	// /ban
	if (lower == "/ban" || substring(lower, 0, 5) == "/ban ")
	{
		// Flood check first: Admin_IsAdmin re-reads admins.txt, and the
		// rejection notify must not be an unflooded amplification path.
		if (CheckChatFlood(admin))
			return TRUE;
		if (!Admin_IsAdmin(admin.loginname))
		{
			Social_Notify(admin, "^1You are not an admin.");
			return TRUE;
		}
		if (lower == "/ban")
		{
			Social_Notify(admin, "^xFF0Usage: /ban <name> [reason]");
			return TRUE;
		}
		Admin_SplitTarget(substring(text, 5, strlen(text) - 5));
		target = admin_split_name;
		reason = admin_split_reason;
		cname = Social_CanonicalName(target);
		if (cname == "")
		{
			Social_Notify(admin, "^xFF0No player by that name.");
			return TRUE;
		}
		// Bans are account-wide (2026-12-15): an online target's account name goes in
		// the file, so their other characters are banned too. An offline target (or
		// one on another node) resolves through ACCOUNT= in its .chr, the same read
		// /resetpw does; only a character with no readable stamp falls back to the
		// character name (still enforced at EnterWorld).
		{
			entity online = Social_FindPlayer(cname);
			string banname = cname;
			if (online)
			{
				if (online.account_name != "")
					banname = online.account_name;
			}
			if (banname == cname)
			{
				if (Character_LoadFileVerified(cname) == 1)
				{
					string acc = ReadSaveString("ACCOUNT");
					if (acc != "")
						banname = acc;
				}
			}
			if (Admin_IsBanned(banname))
			{
				Social_Notify(admin, sprintf("^3%s is already banned.", cname));
				return TRUE;
			}
			if (!Admin_Ban(banname))
			{
				Social_Notify(admin, "^1Couldn't write the ban file. The ban did not happen.");
				return TRUE;
			}
			if (banname != cname)
				Social_Notify(admin, sprintf("^3Banned account %s (character %s).", banname, cname));
		}
		Admin_DropPlayer(admin, cname, reason, TRUE);
		return TRUE;
	}

	// /unban
	if (lower == "/unban" || substring(lower, 0, 7) == "/unban ")
	{
		// Flood check first: Admin_IsAdmin re-reads admins.txt, and the
		// rejection notify must not be an unflooded amplification path.
		if (CheckChatFlood(admin))
			return TRUE;
		if (!Admin_IsAdmin(admin.loginname))
		{
			Social_Notify(admin, "^1You are not an admin.");
			return TRUE;
		}
		if (lower == "/unban")
		{
			Social_Notify(admin, "^xFF0Usage: /unban <name>");
			return TRUE;
		}
		Admin_SplitTarget(substring(text, 7, strlen(text) - 7));
		target = admin_split_name;
		reason = admin_split_reason;
		if (strlen(target) > CHARNAME_MAX || !CharName_IsSafe(target))
		{
			Social_Notify(admin, "^xFF0No player by that name.");
			return TRUE;
		}
		if (!Admin_IsBanned(target))
		{
			Social_Notify(admin, sprintf("^3%s is not banned.", target));
			return TRUE;
		}
		if (!Admin_Unban(target))
		{
			Social_Notify(admin, "^1Couldn't write the ban file. The unban did not happen.");
			return TRUE;
		}
		Social_Notify(admin, sprintf("^3%s is unbanned.", target));
		print(strcat("[Unbanned] ", admin.loginname, " unbanned ", target, "\n")); // server console
		return TRUE;
	}

	return FALSE;
};
