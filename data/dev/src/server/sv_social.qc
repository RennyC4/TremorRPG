//
// Social (2026-12-04): friends list, player guilds, inspect, emotes (the "Social" button / "show_social")
//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false"): never put a call with
// side effects, or an index that's only valid when the left side is true, on the right of them.
//
// FRIENDS
//   One-way like WoW: adding someone needs no answer from them. Up to SOCIAL_MAX_FRIENDS names per
//   character, kept on the player (.friend_name) and saved in chr/<name>.fri, one name per line.
//
// GUILDS
//   chr/guilds.gld holds every guild of the server:
//
//     [GUILD]
//     NAME=Knights of the Fen
//     MOTD=Raid at dusk
//     MEMBER=2:14:RenegadeC        (rank:level:name, rank 2 = Guild Master, 1 = Officer, 0 = Member)
//
//   The map nodes of the cluster are separate processes that all use this one file, so the file is the
//   master copy: every change reloads it, changes it and writes it back in the same frame, then tells the
//   other nodes to reload ("tr_gsync"). Writes are atomic (temp file + rename, sv_saveload.qc) and
//   carry a REV= line that Guild_Save checks just before the swap, so a lost race fails instead of
//   silently overwriting another node's change. A character is in at most one guild. The guild name
//   is sent with the player entity (ESF_SOCIAL) and drawn under their name as <Guild Name>.
//
// ACROSS MAP NODES
//   clusterevent can only address a player by the name they connected with, not their character name, so
//   every event here is a broadcast (dest "") carrying the character names itself, and each node only acts
//   for its own players. Fields inside the info string are separated by ":", which character names and guild
//   names can't contain; free text (zone, message) always comes last. Without a cluster, clusterevent does
//   nothing and everything works for the players on the server.
//
// CSQC side: cl_social.qc. Shared constants: enums.qc.
//

#define GUILD_FILE "chr/guilds.gld"
#define SOCIAL_INVITE_WAIT 3 // seconds to wait for another map node to answer a guild invitation
#define SOCIAL_REFRESH_TIME 60 // seconds between online state refreshes while the Social screen is open (tr_online/tr_offline pushes cover logins/logouts in between; this only re-checks level/zone)
#define GUILD_MAX 128 // guilds on the server
#define GUILD_SLOTS 4096 // guild members on the server, all guilds together

string guild_name[GUILD_MAX];
string guild_motd[GUILD_MAX];
float guild_used[GUILD_MAX];
float guild_high; // guild indexes in use are below this
float guild_rev; // REV= of the guild file as last loaded (0 for a legacy file with no REV line)
float guild_verify_guild[GUILD_MAX]; // scratch for Guild_VerifySaved: the live file holds this guild
float guild_verify_member[GUILD_SLOTS]; // scratch for Guild_VerifySaved: the live file holds this member

string gm_name[GUILD_SLOTS]; // "" = free slot
float gm_guild[GUILD_SLOTS]; // guild index
float gm_rank[GUILD_SLOTS];
float gm_level[GUILD_SLOTS]; // level when last seen, for the roster of offline members
float gm_high; // member slots in use are below this

string social_node_token; // marks this node's own broadcasts, so it doesn't act on them twice

// =========================================================
// HELPERS
// =========================================================

float(string a, string b) Social_SameName =
{
	// strcasecmp: 0 = equal ignoring case ("" == "" included), no tempstrings
	return (strcasecmp(a, b) == 0);
};

// A player in the world on this map node, by character name (any case). world if there's none.
entity(string pname) Social_FindPlayer =
{
	entity e;

	if (pname == "")
		return world;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		if (Social_SameName(e.loginname, pname))
			return e;
	}
	return world;
};

// The text from part n on (0 = whole string) of a ":" separated string
string(string s, float n) Social_Rest =
{
	float ofs = 0;
	float sep;

	while (n > 0)
	{
		sep = strstrofs(s, ":", ofs);
		if (sep < 0)
			return "";
		ofs = sep + 1;
		n = n - 1;
	}
	return substring(s, ofs, strlen(s) - ofs);
};

// Part n (0, 1, 2 ...) of a ":" separated string
string(string s, float n) Social_Part =
{
	string rest = Social_Rest(s, n);
	float sep = strstrofs(rest, ":", 0);

	if (sep < 0)
		return rest;
	return substring(rest, 0, sep);
};

// fgets keeps a "\r" at the end of lines from files edited on Windows
string(string line) Social_StripCR =
{
	float len = strlen(line);

	if (len > 0)
	{
		if (substring(line, len - 1, 1) == "\r")
			return substring(line, 0, len - 1);
	}
	return line;
};

string() Social_NodeToken =
{
	if (social_node_token == "")
		social_node_token = sprintf("node%g:%g", floor(random() * 1000000), time);
	return social_node_token;
};

// A line in the player's chat box
void(entity to, string text) Social_Notify =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SAY);
	WriteString(MSG_MULTICAST, text);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// A line in the chat box of a player who may be on another map node
void(string pname, string text) Social_NotifyName =
{
	entity e = Social_FindPlayer(pname);

	if (e)
	{
		Social_Notify(e, text);
		return;
	}
	clusterevent("", Social_NodeToken(), "tr_gnote", strcat(pname, ":", text));
};

// Does this flood check pass? (one Social action per SOCIAL_ACTION_DELAY)
#define SOCIAL_ACTION_DELAY 0.25
float(entity p) Social_FloodOk =
{
	if (p.social_next_action > time)
		return FALSE;
	p.social_next_action = time + SOCIAL_ACTION_DELAY;
	return TRUE;
};

// Logged in and in the world
float(entity p) Social_CanAct =
{
	if (p.classname != "player")
		return FALSE;
	if (!p.loggedin)
		return FALSE;
	return TRUE;
};

// The character's name as saved (its case), "" if there's no such character.
// Uses the character file parser (LoadCharacterFile), so don't call it while a save is being read.
string(string pname) Social_CanonicalName =
{
	entity e;
	string saved;

	pname = strtrim(pname);
	if (pname == "")
		return "";
	if (strlen(pname) > CHARNAME_MAX)
		return "";
	if (!CharName_IsSafe(pname))
		return "";

	e = Social_FindPlayer(pname);
	if (e)
		return e.loginname;

	if (!LoadCharacterFile(strcat("chr/", pname, ".chr")))
		return "";

	saved = ReadSaveString("LOGINNAME");
	if (saved == "")
		return pname;
	return saved;
};

// =========================================================
// PRESENCE (online / level / zone of friends and guild members)
// =========================================================

void(entity to, string pname, float isonline, float lvl, string zone) Social_SendPresence =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_PRESENCE);
	WriteString(MSG_MULTICAST, pname);
	WriteByte(MSG_MULTICAST, isonline);
	WriteShort(MSG_MULTICAST, lvl);
	WriteString(MSG_MULTICAST, zone);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Ask the other map nodes about these players (names separated by "\n"). Nodes that have one of them
// answer with "tr_pres", which becomes a CSQC_SOCIAL_PRESENCE for the asking player.
void(entity p, string names) Social_PingRemote =
{
	if (names == "")
		return;
	clusterevent("", p.loginname, "tr_ping", names);
};

// =========================================================
// FRIENDS
// =========================================================

float(entity p, string pname) Friends_Index =
{
	float i;

	for (i = 0; i < p.friend_count; i++)
	{
		if (Social_SameName(p.friend_name[i], pname))
			return i;
	}
	return -1;
};

void(entity p) Friends_Clear =
{
	float i;

	for (i = 0; i < SOCIAL_MAX_FRIENDS; i++)
		p.friend_name[i] = "";
	p.friend_count = 0;
};

// Login name whose friends file failed verification on both copies (see Friends_Load).
// Friends_Save refuses while this is set, so a refused load can never be followed by a save
// that overwrites the corrupt file with an empty friends list. Cleared by a later successful
// load of the same name, or by Social_NewCharacter (a new character starts with no friends).
// Single slot: two players failing at once keeps only the latest name (rare; both failures
// are logged).
string friends_load_failed_name;

float(entity p) Friends_Save; // defined below; Friends_Load promotes a backup through it

void(entity p) Friends_Load =
{
	float f;
	string line;
	string filename = strcat("chr/", p.loginname, ".fri");
	string loadfile = filename;
	float from_backup = FALSE;

	if (!CharName_IsSafe(p.loginname))
		return;

	// Which copy do we trust? The live file if it verifies (a missing CHECKSUM line means a
	// legacy file, accepted on its contents); the backup if the live file is missing or fails
	// verification and the backup verifies. If neither verifies, refuse without clearing the
	// in-memory list: loading partial data would let the next save rewrite the file without
	// it. A missing live file with no backup is normal (no friends yet), not an error.
	float live = fopen(filename, FILE_READ);
	if (live >= 0)
	{
		fclose(live);
		if (!SaveFile_VerifyFileChecksum(filename))
		{
			if (SaveFile_VerifyFileChecksum(strcat(filename, ".bak")))
			{
				loadfile = strcat(filename, ".bak");
				from_backup = TRUE;
				print("^3Social: friends file failed its checksum, loading the backup\n");
			}
			else
			{
				print("^1Social: friends file and its backup failed their checksums, refusing to load\n");
				friends_load_failed_name = p.loginname; // Friends_Save refuses while this is set
				return;
			}
		}
	}
	else
	{
		float bak = fopen(strcat(filename, ".bak"), FILE_READ);
		if (bak < 0)
			return; // no friends yet
		fclose(bak);
		if (SaveFile_VerifyFileChecksum(strcat(filename, ".bak")))
		{
			loadfile = strcat(filename, ".bak");
			from_backup = TRUE;
			print("^3Social: no live friends file, loading the backup\n");
		}
		else
		{
			print("^1Social: no live friends file and its backup failed its checksum, refusing to load\n");
			friends_load_failed_name = p.loginname; // Friends_Save refuses while this is set
			return;
		}
	}

	Friends_Clear(p);

	f = fopen(loadfile, FILE_READ);
	if (f < 0)
		return; // no friends yet

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (line == "")
			continue;
		// The checksum line is file metadata, not a friend (a friend named CHECKSUM=...
		// can't be stored — same reserved prefix as the .chr checksum)
		if (substring(line, 0, 9) == "CHECKSUM=")
			continue;
		if (p.friend_count >= SOCIAL_MAX_FRIENDS)
			break;
		if (Friends_Index(p, line) >= 0)
			continue;

		p.friend_name[p.friend_count] = line;
		p.friend_count = p.friend_count + 1;
	}
	fclose(f);

	// A good load clears a previous failure for this name (the file was repaired, or the
	// backup below was just promoted back to the live file)
	if (friends_load_failed_name == p.loginname)
		friends_load_failed_name = "";

	// The live file was corrupt (or missing): write the good backup data back now, so the
	// next load reads the live file and a crash before the next friends change can't lose
	// the repair. Friends are otherwise only saved when the list changes.
	if (from_backup)
	{
		if (!Friends_Save(p))
			print("^1Social: couldn't write the friends list back from its backup\n");
	}
};

// Returns FALSE when the friends list could not be saved: the callers tell the player
// instead of announcing success. The in-memory list is kept on failure: the next friends
// save rewrites the whole list from memory, so a transient failure is retried then
// (there is no deferred-save pending flag for friends — saves are synchronous).
float(entity p) Friends_Save =
{
	float f;
	float i;

	if (!CharName_IsSafe(p.loginname))
		return FALSE;

	string filename = strcat("chr/", p.loginname, ".fri");

	// A load that failed verification on both copies (see Friends_Load) must not be followed
	// by a save: the in-memory list is empty and writing it would destroy the corrupt file
	// for good.
	if (friends_load_failed_name != "" && friends_load_failed_name == p.loginname)
	{
		print("^1Social: not saving the friends list of ", p.loginname, ", it failed verification\n");
		return FALSE;
	}

	// Write to a temp file and swap it in atomically (sv_saveload.qc): a crash must not
	// truncate the live friends file
	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
	{
		print("^1Social: can't write the friends list of ", p.loginname, "\n");
		return FALSE;
	}

	for (i = 0; i < p.friend_count; i++)
		fputs(f, p.friend_name[i], "\n");
	fclose(f);
	// Checksum the temp file and swap it in atomically (SaveFile_CommitFile, sv_saveload.qc),
	// keeping the previous good copy as <filename>.bak
	if (!SaveFile_CommitFile(filename))
	{
		print("^1Social: can't save the friends list of ", p.loginname, "\n");
		Social_Notify(p, "^1Couldn't save your friends list. The change may be lost if you log out.");
		return FALSE;
	}
	return TRUE;
};

// The whole friends list to the client (CSQC_SOCIAL_FRIENDS + one CSQC_SOCIAL_FRIEND each), then ask the
// other map nodes about the friends that aren't on this one
void(entity p) Friends_Send =
{
	float i;
	entity e;
	string remote = "";

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_FRIENDS);
	WriteByte(MSG_MULTICAST, p.friend_count);
	multicast('0 0 0', MULTICAST_ONE_R);

	for (i = 0; i < p.friend_count; i++)
	{
		e = Social_FindPlayer(p.friend_name[i]);

		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_SOCIAL_FRIEND);
		WriteString(MSG_MULTICAST, p.friend_name[i]);
		if (e)
		{
			WriteByte(MSG_MULTICAST, TRUE);
			WriteShort(MSG_MULTICAST, e.level);
			WriteString(MSG_MULTICAST, e.zonename);
		}
		else
		{
			WriteByte(MSG_MULTICAST, FALSE);
			WriteShort(MSG_MULTICAST, 0);
			WriteString(MSG_MULTICAST, "");

			if (remote == "")
				remote = p.friend_name[i];
			else
				remote = strcat(remote, "\n", p.friend_name[i]);
		}
		multicast('0 0 0', MULTICAST_ONE_R);
	}

	Social_PingRemote(p, remote);
};

void(string fname) CSEv_SocialAddFriend_s =
{
	string cname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	fname = strtrim(fname);
	if (fname == "")
		return;

	if (Social_SameName(fname, self.loginname))
	{
		Social_Notify(self, "^1You can't add yourself as a friend.");
		return;
	}
	if (Friends_Index(self, fname) >= 0)
	{
		Social_Notify(self, sprintf("^3%s is already on your friends list.", fname));
		return;
	}
	if (self.friend_count >= SOCIAL_MAX_FRIENDS)
	{
		Social_Notify(self, sprintf("^1Your friends list is full (%g).", SOCIAL_MAX_FRIENDS));
		return;
	}

	cname = Social_CanonicalName(fname);
	if (cname == "")
	{
		Social_Notify(self, sprintf("^1There's no character named %s.", fname));
		return;
	}

	self.friend_name[self.friend_count] = cname;
	self.friend_count = self.friend_count + 1;
	// The entry stays in memory even if the save failed (Friends_Save told the player):
	// the next friends save rewrites the whole list from memory, so it is retried then
	if (Friends_Save(self))
	{
		Social_Notify(self, sprintf("^5%s ^7added to your friends list.", cname));
		Client_PlaySound(self, "menu/menu_next.wav");
	}
	Friends_Send(self);
};

void(string fname) CSEv_SocialRemoveFriend_s =
{
	float idx;
	float i;
	string removed;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	idx = Friends_Index(self, fname);
	if (idx < 0)
		return;

	removed = self.friend_name[idx];
	for (i = idx; i < self.friend_count - 1; i++)
		self.friend_name[i] = self.friend_name[i + 1];
	self.friend_count = self.friend_count - 1;
	self.friend_name[self.friend_count] = "";
	// The removal stays in memory even if the save failed (Friends_Save told the player):
	// the next friends save rewrites the whole list from memory, so it is retried then
	if (Friends_Save(self))
	{
		Social_Notify(self, sprintf("^5%s ^7removed from your friends list.", removed));
		Client_PlaySound(self, "menu/menu_close.wav");
	}
	Friends_Send(self);
};

// =========================================================
// GUILD DATA (chr/guilds.gld)
// =========================================================

void() Guild_Clear =
{
	float i;

	for (i = 0; i < guild_high; i++)
	{
		guild_used[i] = FALSE;
		guild_name[i] = "";
		guild_motd[i] = "";
	}
	for (i = 0; i < gm_high; i++)
	{
		gm_name[i] = "";
		gm_guild[i] = 0;
		gm_rank[i] = 0;
		gm_level[i] = 0;
	}
	guild_high = 0;
	gm_high = 0;
	guild_rev = 0;
};

// Index of the guild with this name (any case), -1 if there's none
float(string gname) Guild_Find =
{
	float g;

	if (gname == "")
		return -1;

	for (g = 0; g < guild_high; g++)
	{
		if (!guild_used[g])
			continue;
		if (Social_SameName(guild_name[g], gname))
			return g;
	}
	return -1;
};

// Member slot of this character (any case), -1 if they're not in a guild
float(string pname) Guild_MemberSlot =
{
	float m;

	if (pname == "")
		return -1;

	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			continue;
		if (Social_SameName(gm_name[m], pname))
			return m;
	}
	return -1;
};

float(float g) Guild_MemberCount =
{
	float m;
	float n = 0;

	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			continue;
		if (gm_guild[m] == g)
			n++;
	}
	return n;
};

float() Guild_FreeIndex =
{
	float g;

	for (g = 0; g < guild_high; g++)
	{
		if (!guild_used[g])
			return g;
	}
	if (guild_high >= GUILD_MAX)
		return -1;

	g = guild_high;
	guild_high = guild_high + 1;
	guild_used[g] = FALSE;
	guild_name[g] = "";
	guild_motd[g] = "";
	return g;
};

float() Guild_FreeSlot =
{
	float m;

	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			return m;
	}
	if (gm_high >= GUILD_SLOTS)
		return -1;

	m = gm_high;
	gm_high = gm_high + 1;
	gm_name[m] = "";
	return m;
};

void(float m) Guild_FreeMemberSlot =
{
	gm_name[m] = "";
	gm_guild[m] = 0;
	gm_rank[m] = 0;
	gm_level[m] = 0;
};

// Remove a guild and all of its members, but leave its bank file alone. The bank is wiped
// only after the guild file saved (see the leave/disband paths): Guild_Delete wipes it at
// once, so a save that then lost the race would leave a live guild with an empty bank.
void(float g) Guild_DeleteKeepBank =
{
	float m;

	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			continue;
		if (gm_guild[m] == g)
			Guild_FreeMemberSlot(m);
	}
	guild_used[g] = FALSE;
	guild_name[g] = "";
	guild_motd[g] = "";
};

// Remove a guild and all of its members
void(float g) Guild_Delete =
{
	string gname = guild_name[g];

	Guild_DeleteKeepBank(g);
	if (gname != "")
		GBank_Wipe(gname); // its guild bank goes with it (sv_guildbank.qc)
};

float() Guild_ReadRev; // defined below; Guild_Load adopts the live REV when promoting a backup
float() Guild_Save; // defined below; Guild_Load promotes a backup through it

// Read the file into memory (the file is the master copy, see the top of this file)
void() Guild_Load =
{
	float f;
	string line;
	float g = -1;
	float m;
	float dup;
	float sep;
	string key;
	string value;
	string mname;
	string loadfile = GUILD_FILE;
	float from_backup = FALSE;
	// Data dropped while parsing, reported once below: a load must never silently lose
	// guilds or members (the next save would rewrite the file without them)
	float dropped_guilds = 0;
	float dropped_members = 0;
	float dropped_dup_members = 0;
	float dropped_dup_guilds = 0;
	float dropped_nameless = 0;

	Guild_Clear();

	// Which copy do we trust? The live file if it verifies (a missing CHECKSUM line means a
	// legacy file, accepted on its contents); the backup if the live file is missing or fails
	// verification and the backup verifies. If neither verifies, refuse: loading partial data
	// would let the next save rewrite the file without it. A missing live file with no backup
	// is normal (no guilds yet), not an error.
	float live = fopen(GUILD_FILE, FILE_READ);
	if (live >= 0)
	{
		fclose(live);
		if (!SaveFile_VerifyFileChecksum(GUILD_FILE))
		{
			if (SaveFile_VerifyFileChecksum(strcat(GUILD_FILE, ".bak")))
			{
				loadfile = strcat(GUILD_FILE, ".bak");
				from_backup = TRUE;
				print("^3Social: guild file failed its checksum, loading the backup\n");
			}
			else
			{
				print("^1Social: guild file and its backup failed their checksums, refusing to load\n");
				// The REV check in Guild_Save refuses to overwrite any file whose REV differs
				// from this, so a refused load can never be followed by a save that destroys
				// the corrupt file (a lost race just reloads and tries again)
				guild_rev = -1;
				return;
			}
		}
	}
	else
	{
		float bak = fopen(strcat(GUILD_FILE, ".bak"), FILE_READ);
		if (bak < 0)
			return; // no guilds yet
		fclose(bak);
		if (SaveFile_VerifyFileChecksum(strcat(GUILD_FILE, ".bak")))
		{
			loadfile = strcat(GUILD_FILE, ".bak");
			from_backup = TRUE;
			print("^3Social: no live guild file, loading the backup\n");
		}
		else
		{
			print("^1Social: no live guild file and its backup failed its checksum, refusing to load\n");
			guild_rev = -1;
			return;
		}
	}

	f = fopen(loadfile, FILE_READ);
	if (f < 0)
		return; // no guilds yet

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (line == "")
			continue;

		// The revision line comes first, before any [GUILD] section
		if (substring(line, 0, 4) == "REV=")
		{
			guild_rev = stof(substring(line, 4, 999));
			continue;
		}

		if (line == "[GUILD]")
		{
			g = Guild_FreeIndex();
			if (g >= 0)
				guild_used[g] = TRUE;
			else
				dropped_guilds = dropped_guilds + 1; // past GUILD_MAX: this guild is lost
			continue;
		}
		if (g < 0)
			continue;

		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;

		key = substring(line, 0, sep);
		value = substring(line, sep + 1, strlen(line) - sep - 1);

		if (key == "NAME")
		{
			// A second guild with this name is a duplicate: Guild_Find only ever returns
			// the first, so the second's members would be unreachable yet still counted
			// nowhere useful. Keep the first, drop this section (dup == g is just one
			// section with two NAME= lines, which keeps its name).
			dup = Guild_Find(value);
			if (value != "" && dup >= 0 && dup != g)
			{
				dropped_dup_guilds = dropped_dup_guilds + 1;
				guild_used[g] = FALSE;
				guild_name[g] = "";
				guild_motd[g] = "";
				g = -1;
			}
			else
				guild_name[g] = value;
		}
		else if (key == "MOTD")
			guild_motd[g] = value;
		else if (key == "MEMBER")
		{
			mname = Social_Rest(value, 2);
			if (mname == "")
				continue;

			// The same player twice (in this guild or another) would be double-counted
			// by Guild_MemberCount and shown twice in the roster: keep the first entry
			if (Guild_MemberSlot(mname) >= 0)
			{
				dropped_dup_members = dropped_dup_members + 1;
				continue;
			}

			// Appended in file order: every slot is free after Guild_Clear, so no search for a free one
			if (gm_high >= GUILD_SLOTS)
			{
				dropped_members = dropped_members + 1;
				continue;
			}
			m = gm_high;
			gm_high = gm_high + 1;

			gm_name[m] = mname;
			gm_guild[m] = g;
			gm_rank[m] = bound(GUILD_RANK_MEMBER, stof(Social_Part(value, 0)), GUILD_RANK_LEADER);
			gm_level[m] = stof(Social_Part(value, 1));
		}
	}
	fclose(f);

	// A guild without a name can't be shown or found: drop it. This is a read path, so it
	// must never wipe a bank: the bank file is keyed by guild name, and a damaged NAME=
	// line must not destroy anything on disk. (Today Guild_Delete's wipe couldn't fire
	// here anyway — it is guarded on a non-empty name, and GBank_Wipe("") returns at
	// once — but the cleanup must not depend on that.) Free the members and clear the
	// slot directly instead of calling Guild_Delete.
	for (g = 0; g < guild_high; g++)
	{
		if (!guild_used[g])
			continue;
		if (guild_name[g] == "")
		{
			dropped_nameless = dropped_nameless + 1;
			for (m = 0; m < gm_high; m++)
			{
				if (gm_name[m] == "")
					continue;
				if (gm_guild[m] == g)
					Guild_FreeMemberSlot(m);
			}
			guild_used[g] = FALSE;
			guild_name[g] = "";
			guild_motd[g] = "";
		}
	}

	if (dropped_guilds > 0 || dropped_members > 0 || dropped_dup_members > 0 || dropped_dup_guilds > 0 || dropped_nameless > 0)
		print("^1Social: guild file lost data on load: ", sprintf("%g guild(s) over the %g-guild cap, %g member(s) over the %g-member cap, %g duplicate member(s), %g duplicate guild(s), %g nameless guild(s)\n", dropped_guilds, GUILD_MAX, dropped_members, GUILD_SLOTS, dropped_dup_members, dropped_dup_guilds, dropped_nameless));

	// The live file was corrupt (or missing): write the good backup data back now, so the
	// next load reads the live file and a crash before the next guild action can't lose the
	// repair. This also adopts the live file's REV first: Guild_Save refuses to overwrite a
	// file whose REV differs from the loaded one, and the backup's REV is older than the
	// live file's, so without this the next save would be refused forever.
	if (from_backup)
	{
		float live_rev = Guild_ReadRev();
		guild_rev = (live_rev < 0) ? 0 : live_rev;
		if (!Guild_Save())
			print("^1Social: couldn't write the guild file back from its backup\n");
	}
};

// The REV= of the guild file on disk right now. -1 if there is no file yet, 0 for a legacy
// file with no REV line. REV is the first line Guild_Save writes, so the scan stops there.
float() Guild_ReadRev =
{
	float f;
	string line;

	f = fopen(GUILD_FILE, FILE_READ);
	if (f < 0)
		return -1;

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (substring(line, 0, 4) == "REV=")
		{
			fclose(f);
			return stof(substring(line, 4, 999));
		}
		if (line == "[GUILD]")
		{
			fclose(f);
			return 0;
		}
	}
	fclose(f);
	return 0;
};

// TRUE when the live guild file still holds every guild and member Guild_Save just wrote.
// Only used when Guild_Save committed a file that did not exist at check time (E2): with no
// file to compare a REV against, this is the check that another node did not win the create
// race after our check. Guild names and member names are compared, not just counts: two nodes
// creating guilds with the same name at the same moment write the same REV, so only the
// member list tells them apart.
float() Guild_VerifySaved =
{
	float f;
	string line;
	float g;
	float m;
	float cur = -1;
	float sep;
	string key;
	string value;
	string mname;

	for (g = 0; g < GUILD_MAX; g++)
		guild_verify_guild[g] = FALSE;
	for (m = 0; m < GUILD_SLOTS; m++)
		guild_verify_member[m] = FALSE;

	f = fopen(GUILD_FILE, FILE_READ);
	if (f < 0)
		return FALSE;

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (line == "[GUILD]")
		{
			cur = -1;
			continue;
		}

		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;

		key = substring(line, 0, sep);
		value = substring(line, sep + 1, strlen(line) - sep - 1);

		if (key == "NAME")
		{
			cur = -1;
			for (g = 0; g < guild_high; g++)
			{
				if (!guild_used[g])
					continue;
				if (Social_SameName(guild_name[g], value))
				{
					guild_verify_guild[g] = TRUE;
					cur = g;
				}
			}
			continue;
		}

		if (key == "MEMBER")
		{
			if (cur < 0)
				continue;
			mname = Social_Rest(value, 2);
			for (m = 0; m < gm_high; m++)
			{
				if (gm_name[m] == "")
					continue;
				if (gm_guild[m] != cur)
					continue;
				if (Social_SameName(gm_name[m], mname))
					guild_verify_member[m] = TRUE;
			}
			continue;
		}
	}
	fclose(f);

	for (g = 0; g < guild_high; g++)
	{
		if (!guild_used[g])
			continue;
		if (!guild_verify_guild[g])
			return FALSE;
	}
	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			continue;
		if (!guild_verify_member[m])
			return FALSE;
	}
	return TRUE;
};

// Write the guild file atomically (temp file + rename, see SaveFile_CommitFile in sv_saveload.qc),
// with a revision check just before the swap: if another map node saved since we loaded, refuse
// instead of silently overwriting their change. The caller reloads and the player retries, which
// re-reads the fresh state. Honest limit: two nodes can still both pass the check in the same
// instant and the last rename wins, but the window is microseconds instead of a whole action.
// When no file existed at check time there was nothing to compare a REV against, so after the
// swap Guild_VerifySaved confirms the live file still holds what we wrote (E2).
// Returns FALSE on a refused or failed write; Guild_Commit handles that.
float() Guild_Save =
{
	float f;
	float g;
	float m;
	float newrev = guild_rev + 1;
	string tmp = SaveFile_TempName(GUILD_FILE);

	f = fopen(tmp, FILE_WRITE);
	if (f < 0)
	{
		print("^1Social: can't write ", GUILD_FILE, "\n");
		return FALSE;
	}

	fputs(f, sprintf("REV=%g\n", newrev));

	for (g = 0; g < guild_high; g++)
	{
		if (!guild_used[g])
			continue;

		fputs(f, "[GUILD]\n");
		fputs(f, "NAME=", guild_name[g], "\n");
		fputs(f, "MOTD=", guild_motd[g], "\n");

		for (m = 0; m < gm_high; m++)
		{
			if (gm_name[m] == "")
				continue;
			if (gm_guild[m] != g)
				continue;
			fputs(f, sprintf("MEMBER=%g:%g:%s\n", gm_rank[m], gm_level[m], gm_name[m]));
		}
		fputs(f, "\n");
	}

	fclose(f);

	// Another node saved since we loaded: don't overwrite their change
	float rev = Guild_ReadRev();
	float skipped = FALSE;
	if (rev >= 0)
	{
		if (rev != guild_rev)
		{
			fremove(tmp);
			print("^1Social: guild file changed on another node, not overwriting\n");
			return FALSE;
		}
	}
	else
		skipped = TRUE; // no file yet: nothing to compare a REV against (E2)

	// Checksum the temp file and swap it in atomically (SaveFile_CommitFile, sv_saveload.qc),
	// keeping the previous good copy as guilds.gld.bak
	if (!SaveFile_CommitFile(GUILD_FILE))
	{
		fremove(tmp);
		print("^1Social: can't write ", GUILD_FILE, "\n");
		return FALSE;
	}

	// The check above was skipped when no file existed yet (E2): confirm the file that is
	// live now is the one we just wrote, instead of a simultaneous creator's. A file that
	// does not hold our guilds means another node overwrote us after our check (or our swap
	// did not stick): report failure so the caller reloads and the player retries. Do not
	// touch the live file here: it is the winner's valid file, not ours to remove.
	// Honest limit: this only catches an overwrite that landed before this re-read. Two
	// nodes that both check before either commits still end with last-rename-wins; the
	// loser's file is then the .bak (SaveFile_AtomicReplace rotates the live file there),
	// not destroyed, but it is not merged back automatically.
	if (skipped)
	{
		if (!Guild_VerifySaved())
		{
			print("^1Social: guild file changed on another node, not overwriting\n");
			return FALSE;
		}
	}

	guild_rev = newrev;
	return TRUE;
};

// Remove a character from whatever guild they're in (used when a new character takes the name of a deleted
// one). A Guild Master is replaced by the highest ranked member, an empty guild is removed. TRUE if changed.
float(string pname) Guild_PurgeName =
{
	float m = Guild_MemberSlot(pname);
	float g;
	float best;
	float i;

	if (m < 0)
		return FALSE;

	g = gm_guild[m];
	Guild_FreeMemberSlot(m);

	if (!Guild_MemberCount(g))
	{
		// The bank is wiped by the caller only after the save stuck (Social_NewCharacter):
		// wiping here would empty the bank of a guild the save then failed to delete
		Guild_DeleteKeepBank(g);
		return TRUE;
	}

	// still has a leader?
	for (i = 0; i < gm_high; i++)
	{
		if (gm_name[i] == "")
			continue;
		if (gm_guild[i] == g)
		{
			if (gm_rank[i] == GUILD_RANK_LEADER)
				return TRUE;
		}
	}

	best = -1;
	for (i = 0; i < gm_high; i++)
	{
		if (gm_name[i] == "")
			continue;
		if (gm_guild[i] != g)
			continue;
		if (best < 0)
			best = i;
		else if (gm_rank[i] > gm_rank[best])
			best = i;
	}
	if (best >= 0)
		gm_rank[best] = GUILD_RANK_LEADER;
	return TRUE;
};

// =========================================================
// GUILD -> PLAYERS
// =========================================================

// Set the player's guild name (networked, drawn under their name) and rank from the loaded guild data
void(entity p) Guild_ApplyToPlayer =
{
	float m = Guild_MemberSlot(p.loginname);

	if (m < 0)
	{
		p.guildname = "";
		p.guild_rank = GUILD_RANK_MEMBER;
		return;
	}
	p.guildname = guild_name[gm_guild[m]];
	p.guild_rank = gm_rank[m];
};

// Guild header (CSQC_SOCIAL_GUILD) and, when full, the roster (one CSQC_SOCIAL_GMEMBER per member).
// Members on other map nodes are asked for with one "tr_gwho" broadcast.
void(entity p, float full) Guild_SendInfo =
{
	float m;
	float g = -1;
	float mcount = 0;
	entity e;
	string gname = "";
	string gmotd = "";

	if (!Net_IsClient(p))
		return;

	m = Guild_MemberSlot(p.loginname);
	if (m >= 0)
	{
		g = gm_guild[m];
		gname = guild_name[g];
		gmotd = guild_motd[g];
		mcount = Guild_MemberCount(g);
	}
	else
		full = FALSE;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_GUILD);
	WriteString(MSG_MULTICAST, gname);
	WriteString(MSG_MULTICAST, gmotd);
	WriteByte(MSG_MULTICAST, p.guild_rank);
	WriteByte(MSG_MULTICAST, full);
	WriteByte(MSG_MULTICAST, mcount);
	multicast('0 0 0', MULTICAST_ONE_R);

	if (!full)
		return;

	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			continue;
		if (gm_guild[m] != g)
			continue;

		e = Social_FindPlayer(gm_name[m]);

		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_SOCIAL_GMEMBER);
		WriteString(MSG_MULTICAST, gm_name[m]);
		WriteByte(MSG_MULTICAST, gm_rank[m]);
		if (e)
		{
			WriteByte(MSG_MULTICAST, TRUE);
			WriteShort(MSG_MULTICAST, e.level);
			WriteString(MSG_MULTICAST, e.zonename);
		}
		else
		{
			WriteByte(MSG_MULTICAST, FALSE);
			WriteShort(MSG_MULTICAST, gm_level[m]);
			WriteString(MSG_MULTICAST, "");
		}
		multicast('0 0 0', MULTICAST_ONE_R);
	}

	clusterevent("", p.loginname, "tr_gwho", gname);
};

// Put right one player's guild (client side too) after an action found it different from what they thought
void(entity p) Guild_FixPlayer =
{
	Guild_ApplyToPlayer(p);
	Guild_SendInfo(p, (p.menu == MENU_SOCIAL));
};

// After the guild data changed: update the guild name / rank of the players on this node, and resend the
// guild screen to the ones whose guild changed or who are in guild gname ("" = everyone in a guild)
void(string gname) Guild_RefreshLocal =
{
	entity p;
	string old;
	float oldrank;
	float resend;

	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin)
			continue;

		old = p.guildname;
		oldrank = p.guild_rank;
		Guild_ApplyToPlayer(p);

		resend = FALSE;
		if (old != p.guildname || oldrank != p.guild_rank)
			resend = TRUE;
		else if (p.guildname != "")
		{
			if (gname == "")
				resend = TRUE;
			else if (Social_SameName(p.guildname, gname))
				resend = TRUE;
		}

		if (resend)
			Guild_SendInfo(p, (p.menu == MENU_SOCIAL));

		// Left the guild or changed rank while looking at the guild bank (sv_guildbank.qc)
		if (p.menu == MENU_GUILDBANK)
		{
			if (old != p.guildname || oldrank != p.guild_rank)
				GBank_GuildChanged(p);
		}
	}
};

// Write the guild data and let every node (this one included) catch up. Only broadcast and
// refresh on a successful save: if another node won the race, reload the true state instead
// (the acting player's screen refreshes to it) and let them retry the action.
// Returns FALSE when the save failed: the caller must not announce success.
float(string gname) Guild_Commit =
{
	if (!Guild_Save())
	{
		Guild_Load();
		Guild_RefreshLocal(gname);
		return FALSE;
	}
	clusterevent("", Social_NodeToken(), "tr_gsync", gname);
	Guild_RefreshLocal(gname);
	return TRUE;
};

// A line for every online member of guild gname, on every node
void(string gname, string text) Guild_Message =
{
	entity p;

	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin)
			continue;
		if (p.guildname == "")
			continue;
		if (Social_SameName(p.guildname, gname))
			Social_Notify(p, text);
	}
	clusterevent("", Social_NodeToken(), "tr_gmsg", strcat(gname, ":", text));
};

// The player's own member slot after reloading the guild file, -1 (and a message) if they're not in a guild
float(entity p) Guild_MySlot =
{
	float m;

	Guild_Load();
	m = Guild_MemberSlot(p.loginname);
	if (m < 0)
	{
		Social_Notify(p, "^1You are not in a guild.");
		Guild_FixPlayer(p); // the client may still show an old guild: put it right
	}
	return m;
};

// =========================================================
// GUILD ACTIONS (sent by the Social screen, cl_social.qc)
// =========================================================

void(string gname) CSEv_SocialGuildCreate_s =
{
	string err;
	float g;
	float m;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	gname = strtrim(gname);
	err = Guild_NameError(gname);
	if (err != "")
	{
		Social_Notify(self, strcat("^1", err));
		return;
	}

	Guild_Load();

	if (Guild_MemberSlot(self.loginname) >= 0)
	{
		Social_Notify(self, "^1You are already in a guild. Leave it first.");
		Guild_FixPlayer(self);
		return;
	}
	if (Guild_Find(gname) >= 0)
	{
		Social_Notify(self, sprintf("^1A guild named %s already exists.", gname));
		return;
	}

	g = Guild_FreeIndex();
	if (g < 0)
	{
		Social_Notify(self, "^1The server can't hold any more guilds.");
		return;
	}
	m = Guild_FreeSlot();
	if (m < 0)
	{
		Social_Notify(self, "^1The server can't hold any more guild members.");
		return;
	}

	guild_used[g] = TRUE;
	guild_name[g] = gname;
	guild_motd[g] = "";

	gm_name[m] = self.loginname;
	gm_guild[m] = g;
	gm_rank[m] = GUILD_RANK_LEADER;
	gm_level[m] = self.level;

	// No leftovers from an older guild of the same name (sv_guildbank.qc) — wiped only
	// once the guild itself saved, so a failed create doesn't destroy the old bank
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. Please try again.");
		return;
	}
	GBank_Wipe(gname);

	Social_Notify(self, sprintf("^2You founded the guild <%s>! ^7Invite players from the Social screen or by right-clicking them.", gname));
	Client_PlaySound(self, "menu/btn_login.wav");
};

// Pending invitation on a player of this node, and the dialog on their screen
void(entity invitee, string inviter, string gname) Guild_ReceiveInvite =
{
	invitee.ginvite_guild = gname;
	invitee.ginvite_from = inviter;
	invitee.ginvite_expire = time + GUILD_INVITE_TIME;

	if (Net_IsClient(invitee))
	{
		msg_entity = invitee;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_SOCIAL_INVITE);
		WriteString(MSG_MULTICAST, gname);
		WriteString(MSG_MULTICAST, inviter);
		multicast('0 0 0', MULTICAST_ONE_R);
	}

	Social_Notify(invitee, sprintf("^5%s ^7invites you to join ^2<%s>^7.", inviter, gname));
	Client_PlaySound(invitee, "menu/menu_open.wav");
};

// Drop the pending invitation and its dialog
void(entity p) Guild_ClearInvite =
{
	p.ginvite_guild = "";
	p.ginvite_from = "";
	p.ginvite_expire = 0;

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_INVITE);
	WriteString(MSG_MULTICAST, "");
	WriteString(MSG_MULTICAST, "");
	multicast('0 0 0', MULTICAST_ONE_R);
};

// =========================================================
// MARRIAGE (2026-12-08): one spouse, opposite genders only.
// Proposals and divorces are same-node only (you right-click
// the player to propose, and must be on the same map to
// finalize a divorce), so the state can never disagree
// between two nodes: each spouse's .chr holds their spouse.
// =========================================================

// TRUE when the player's spouse is online on this node and within MARRIAGE_BONUS_DIST
float(entity p) Marriage_SpouseNear =
{
	entity s;

	if (p.spouse == "")
		return FALSE;
	s = Social_FindPlayer(p.spouse);
	if (!s)
		return FALSE;
	if (vlen(s.origin - p.origin) > MARRIAGE_BONUS_DIST)
		return FALSE;
	return TRUE;
};

// Tell a player their own marriage state. Payload order (cl_social.qc reads all six,
// in this order): spouse name ("" = unmarried), days married, teleport cooldown
// remaining in seconds, spouse online (1/0), spouse zone name, spouse distance in
// whole units (-1 when offline). Defined first because Marriage_DivorceOffline and
// Marriage_Repair below both call it (QuakeC needs it defined first); the days /
// cooldown helpers are forward-declared in sv_customdefs.qc.
// Sent on login, when the Social screen opens/refreshes, and on every marriage change,
// so the tab's location and cooldown are always fresh without periodic traffic.
void(entity p) Marriage_SendState =
{
	entity s;
	float days;
	float tp;
	float online;
	string zone;
	float dist;

	if (!Net_IsClient(p))
		return;

	days = 0;
	tp = 0;
	online = FALSE;
	zone = "";
	dist = -1;
	if (p.spouse != "")
	{
		days = Marriage_DaysMarried(p);
		tp = Marriage_TeleportCooldownLeft(p);
		s = Social_FindPlayer(p.spouse);
		if (s)
		{
			online = TRUE;
			zone = s.zonename;
			dist = floor(vlen(s.origin - p.origin));
		}
	}

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_MARRIAGE);
	WriteString(MSG_MULTICAST, p.spouse);
	WriteFloat(MSG_MULTICAST, days);
	WriteFloat(MSG_MULTICAST, tp);
	WriteFloat(MSG_MULTICAST, online);
	WriteString(MSG_MULTICAST, zone);
	WriteFloat(MSG_MULTICAST, dist);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Days since 1970-01-01 for a civil date (Howard Hinnant's days_from_civil).
// Exact for the Gregorian calendar, including leap years and century rules.
float(float y, float m, float d) Marriage_DaysSinceEpoch =
{
	float era;
	float yoe;
	float mp;
	float doy;
	float doe;

	if (m <= 2)
		y = y - 1;
	era = floor(y / 400);
	yoe = y - era * 400;
	mp = m - 3;
	if (mp < 0)
		mp = mp + 12;
	doy = floor((153 * mp + 2) / 5) + d - 1;
	doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy;
	return era * 146097 + doe - 719468;
};

// Today's day number, from the server's local date (strftime, like GBank_Today in sv_guildbank.qc)
float() Marriage_TodayDays =
{
	float y;
	float m;
	float d;

	y = stof(strftime(TRUE, "%Y"));
	m = stof(strftime(TRUE, "%m"));
	d = stof(strftime(TRUE, "%d"));
	return Marriage_DaysSinceEpoch(y, m, d);
};

// The day last-login tracking began (2026-12-08). A character whose last login was never recorded
// counts from here, so nobody is divorced on the first day after the update for a login that happened
// just before it — but anyone still away 7 days after the update can be divorced alone.
#define MARRIAGE_TRACKING_START 20795

// Spouse teleport (marriage tab): once an hour, overworld only, PvP off on both ends.
#define MARRIAGE_TELEPORT_COOLDOWN 3600

// Days this player has been married. A marriage recorded before MARRY_DAY existed
// (no key in the .chr) counts from when the marriage system began: no marriage can
// predate it, and every marriage recorded so far began on that day.
float(entity p) Marriage_DaysMarried =
{
	float day;

	if (p.spouse == "")
		return 0;
	day = p.marry_day;
	if (day <= 0)
		day = MARRIAGE_TRACKING_START;
	day = Marriage_TodayDays() - day;
	if (day < 0)
		day = 0;
	return day;
};

// Seconds until this player can teleport to their spouse again, 0 = ready now.
// Uses the quest wall clock (UTC, no DST jumps): the stamp is the UTC day + seconds
// of the last teleport, stored in the .chr so a relog or restart cannot refund it.
// Same elapsed math and clock-jump guard as Quest_CooldownLeft (sv_quest.qc).
float(entity p) Marriage_TeleportCooldownLeft =
{
	float elapsed;

	if (!p.marry_tp_day)
		return 0; // never teleported
	Quest_UpdateNow();
	elapsed = (quest_now_day - p.marry_tp_day) * 86400 + (quest_now_sec - p.marry_tp_sec);
	// Clock moved backwards (server clock changed): don't lock the teleport for that long
	if (elapsed < 0)
		return 0;
	if (elapsed >= MARRIAGE_TELEPORT_COOLDOWN)
		return 0;
	return MARRIAGE_TELEPORT_COOLDOWN - elapsed;
};

// TRUE when the current map is the overworld (terrain, .hmp). Both spouses are on this
// node by the same-node design, so one check covers both ends. Same test as the zone
// triggers (sv_triggers.qc) and the client teleport button (cl_social.qc).
float() Marriage_IsOverworld =
{
	string mdl;
	float len;

	mdl = world.model;
	len = strlen(mdl);
	return Map_IsWorld();
};

// Load a spouse's .chr the way login does (sv_saveload.qc): the live file when it is complete
// and checksum-valid, else the .bak when that verifies. A damaged file must not void a marriage
// the backup could still prove (E14). Leaves save_lines[] holding the trusted copy for the
// caller's ReadSave* calls. FALSE when neither copy is usable: the spouse really is gone, or
// both copies are corrupt, in which case login would refuse them too and voiding matches the
// login path. Like Social_CanonicalName, don't call while a save is being read.
float(string sname) Marriage_LoadSpouseFile =
{
	string filename = strcat("chr/", sname, ".chr");

	if (LoadCharacterFile(filename))
	{
		if (SaveFile_IsComplete(sname))
		{
			if (SaveFile_VerifyChecksum())
				return TRUE;
		}
		// Live file loaded but damaged: fall through to the backup
	}
	if (LoadCharacterFile(strcat(filename, ".bak")))
	{
		if (SaveFile_IsComplete(sname))
		{
			if (SaveFile_VerifyChecksum())
			{
				print("^3Social: spouse file for ", sname, " failed verification, using the backup\n");
				return TRUE;
			}
		}
	}
	return FALSE;
};

// TRUE when a spouse has not logged in for MARRIAGE_DIVORCE_DAYS or more, or their character is gone.
// Reads their .chr file (same pattern as Social_CanonicalName): don't call while a save is being read.
float(string sname) Marriage_SpouseOverdue =
{
	float last;
	float today;

	if (!Marriage_LoadSpouseFile(sname))
		return TRUE; // no character by that name, or neither copy usable: gone for good

	last = ReadSaveFloat("LASTLOGIN_DAYS", 0);
	if (last <= 0)
		last = MARRIAGE_TRACKING_START;
	today = Marriage_TodayDays();
	if (today - last >= MARRIAGE_DIVORCE_DAYS)
		return TRUE;
	return FALSE;
};

// Divorce from a spouse who is offline and overdue (Marriage_SpouseOverdue): clear only our side now.
// Their side is repaired when they next log in (Marriage_Repair), so a deleted or long-gone spouse
// can never leave the other player stuck married.
void(entity p) Marriage_DivorceOffline =
{
	string old;

	old = p.spouse;
	p.spouse = "";
	p.marry_day = 0; // the marriage is over; the teleport stamp is kept (the cooldown is per player, not per marriage)
	Marriage_SendState(p);
	CSEv_Player_SaveChar(p, 1); // full save, keeps the saved position like a map transfer save
	Social_Notify(p, sprintf("^7You are now divorced from ^5%s^7. They had not logged in for over %g days.", old, MARRIAGE_DIVORCE_DAYS));
};

// Repair a one-sided marriage on login: if our spouse's file is gone, or it says they are married to
// someone else (they divorced us while we were away), we are unmarried. This is what makes a
// unilateral divorce work: the other side is fixed here, on their next login.
// Returns TRUE when it voided the marriage. It does NOT tell the client itself: the caller must
// call Marriage_SendState (Social_Think does so only when TRUE; Social_PlayerLoaded sends state
// unconditionally on login, so it must not double-send here).
float(entity p) Marriage_Repair =
{
	string old;
	entity e;

	if (p.spouse == "")
		return FALSE;

	// Spouse online on this node and still married to us in memory: the
	// marriage is mutual, so reading and checksum-verifying their .chr
	// every minute (Social_Think) would only confirm it. A spouse who
	// divorced us has .spouse cleared, so that case still falls through
	// to the file check below.
	e = Social_FindPlayer(p.spouse);
	if (e)
	{
		if (e != p)
		{
			if (Social_SameName(e.spouse, p.loginname))
				return FALSE;
		}
	}

	old = p.spouse;
	if (!Marriage_LoadSpouseFile(p.spouse))
	{
		p.spouse = "";
	}
	else
	{
		if (!Social_SameName(ReadSaveString("SPOUSE"), p.loginname))
			p.spouse = "";
	}

	if (p.spouse != "")
		return FALSE;

	p.marry_day = 0; // the marriage is over; the teleport stamp is kept (the cooldown is per player, not per marriage)
	Social_Notify(p, sprintf("^3Your marriage to ^5%s ^7has ended.", old));
	CSEv_Player_SaveChar(p, 1); // full save, keeps the saved position like a map transfer save
	return TRUE;
};

// Pending proposal on a player of this node, and the dialog on their screen
void(entity target, string proposer) Marriage_ReceiveProposal =
{
	target.mpropose_from = proposer;
	target.mpropose_expire = time + MARRIAGE_PROPOSE_TIME;

	if (Net_IsClient(target))
	{
		msg_entity = target;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_SOCIAL_PROPOSE);
		WriteString(MSG_MULTICAST, proposer);
		multicast('0 0 0', MULTICAST_ONE_R);
	}

	Social_Notify(target, sprintf("^5%s ^7asks you to marry them.", proposer));
	Client_PlaySound(target, "menu/menu_open.wav");
};

// Drop the pending proposal and its dialog
void(entity p) Marriage_ClearProposal =
{
	p.mpropose_from = "";
	p.mpropose_expire = 0;

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_PROPOSE);
	WriteString(MSG_MULTICAST, "");
	multicast('0 0 0', MULTICAST_ONE_R);
};

// =========================================================
// SPARRING (2026-12-09): WoW-style duels. Same shape as the marriage proposal flow:
// challenge -> accept/decline dialog -> 5 second countdown -> match. No death penalty:
// a hit that would kill your spar partner drops them to 1 HP and ends the match
// (the clamp lives in DoDamage, sv_combat.qc). The bypass is purely pairwise via
// Spar_CanFight — .pvp is never touched, so sparring in town never flags you for PvP
// and never turns your name tag red.
// =========================================================

// TRUE when a and b are each other's spar partner and the match is active (countdown over)
float(entity a, entity b) Spar_CanFight =
{
	if (!a || !b)
		return FALSE;
	if (a.classname != "player" || b.classname != "player")
		return FALSE;
	if (a.spar_with != b)
		return FALSE;
	if (b.spar_with != a)
		return FALSE;
	if (a.spar_start > time)
		return FALSE;
	if (b.spar_start > time)
		return FALSE;
	return TRUE;
};

// Send a player their spar state: opponent name ("" = no spar) and match start time
void(entity p, string opponent, float start) Spar_SendState =
{
	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_SPAR);
	WriteString(MSG_MULTICAST, opponent);
	WriteFloat(MSG_MULTICAST, start);
	multicast('0 0 0', MULTICAST_ONE_R);
};

void(entity target, string challenger) Spar_ReceiveChallenge =
{
	target.spar_challenge_from = challenger;
	target.spar_challenge_expire = time + SPAR_CHALLENGE_TIME;

	if (Net_IsClient(target))
	{
		msg_entity = target;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_SOCIAL_SPAR_CHALLENGE);
		WriteString(MSG_MULTICAST, challenger);
		multicast('0 0 0', MULTICAST_ONE_R);
	}

	Social_Notify(target, sprintf("^5%s ^7challenges you to a spar.", challenger));
	Client_PlaySound(target, "menu/menu_open.wav");
};

// Drop the pending challenge and its dialog
void(entity p) Spar_ClearChallenge =
{
	p.spar_challenge_from = "";
	p.spar_challenge_expire = 0;

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_SPAR_CHALLENGE);
	WriteString(MSG_MULTICAST, "");
	multicast('0 0 0', MULTICAST_ONE_R);
};

// End a spar: winner wins, loser loses. winner == world means a draw, and both players
// get drawmsg ("" = generic draw line). Clears both players' burns first, so a Fireball
// burn applied during the match can't kill the loser after the match ends. Safe to call
// when no spar is active (no-op).
void(entity winner, entity loser, string drawmsg) Spar_EndMatch =
{
	entity opp;

	if (!loser)
		return;
	if (loser.spar_with == world)
		return;

	opp = loser.spar_with;

	loser.onfire_finished = 0;
	if (opp)
		opp.onfire_finished = 0;

	loser.spar_with = world;
	loser.spar_start = 0;
	if (opp)
	{
		opp.spar_with = world;
		opp.spar_start = 0;
	}

	Spar_SendState(loser, "", 0);
	if (opp)
		Spar_SendState(opp, "", 0);

	if (winner == world)
	{
		if (drawmsg == "")
			drawmsg = "^3The spar ended in a draw.";
		Social_Notify(loser, drawmsg);
		if (opp)
			Social_Notify(opp, drawmsg);
	}
	else
	{
		Social_Notify(winner, sprintf("^2You won the spar against ^5%s^7!", loser.loginname));
		Social_Notify(loser, sprintf("^3You lost the spar to ^5%s^7.", winner.loginname));
	}
};

// Pending divorce request on a player of this node, and the dialog on their screen
void(entity target, string requester) Marriage_ReceiveDivorce =
{
	target.mdivorce_from = requester;
	target.mdivorce_expire = time + MARRIAGE_DIVORCE_TIME;

	if (Net_IsClient(target))
	{
		msg_entity = target;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_SOCIAL_DIVORCE);
		WriteString(MSG_MULTICAST, requester);
		multicast('0 0 0', MULTICAST_ONE_R);
	}

	Social_Notify(target, sprintf("^5%s ^7asks you for a divorce.", requester));
	Client_PlaySound(target, "menu/menu_open.wav");
};

// Drop the pending divorce request and its dialog
void(entity p) Marriage_ClearDivorce =
{
	p.mdivorce_from = "";
	p.mdivorce_expire = 0;

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_DIVORCE);
	WriteString(MSG_MULTICAST, "");
	multicast('0 0 0', MULTICAST_ONE_R);
};

// TRUE when <p>'s live .chr exists, is their file, and its SPOUSE matches p.spouse in memory.
// A missing/unreadable file is a mismatch, never a match: a divorce expects SPOUSE="" too,
// so a failed load must not read as a successful divorce save. Don't call while a save is
// being read (LoadCharacterFile shares save_lines[] with the save code).
float(entity p) Marriage_FileMatches =
{
	if (!LoadCharacterFile(strcat("chr/", p.loginname, ".chr")))
		return FALSE;
	if (!Social_SameName(ReadSaveString("LOGINNAME"), p.loginname))
		return FALSE;
	if (!Social_SameName(ReadSaveString("SPOUSE"), p.spouse))
		return FALSE;
	return TRUE;
};

// Save both spouses' characters and verify the files agree with memory. CSEv_Player_SaveChar
// returns void (sv_saveload.qc), so the only way to know a marry/divorce save stuck is to
// read the files back: a failed save leaves the live file untouched, which the read-back
// catches. A file that missed gets one retry; TRUE only when both files hold the in-memory
// spouse values. On FALSE the caller must roll memory back and tell both players, not
// announce a marriage/divorce that did not save (E15).
float(entity a, entity b) Marriage_SavePair =
{
	CSEv_Player_SaveChar(a, 1); // full save, keeps the saved position like a map transfer save
	CSEv_Player_SaveChar(b, 1);

	if (Marriage_FileMatches(a))
	{
		if (Marriage_FileMatches(b))
			return TRUE;
	}

	// One (or both) did not stick: retry the one(s) that missed, once
	if (!Marriage_FileMatches(a))
		CSEv_Player_SaveChar(a, 1);
	if (!Marriage_FileMatches(b))
		CSEv_Player_SaveChar(b, 1);

	if (Marriage_FileMatches(a))
	{
		if (Marriage_FileMatches(b))
			return TRUE;
	}
	return FALSE;
};

// Drop a proposal <p> SENT to a third player: it sits in that player's mpropose_from, not in
// <p>'s own state. <spouse> is excluded: <p> proposing to their new spouse is the proposal
// being accepted, not a stale one (E10).
void(entity p, entity spouse) Marriage_ClearOutgoing =
{
	entity e;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		if (e == p)
			continue;
		if (e == spouse)
			continue;
		if (!Social_SameName(e.mpropose_from, p.loginname))
			continue;
		Social_Notify(e, sprintf("^3%s is now married to someone else.", p.loginname));
		Marriage_ClearProposal(e);
	}
};

// Both players are now married: set both spouses, tell both clients, save both characters.
// The saves must both stick before anyone is told (E15): on failure the in-memory marriage
// is rolled back and both players are told to try again, so Marriage_Repair can never
// dissolve a marriage the game already announced.
void(entity a, entity b) Marriage_Marry =
{
	string other_a;
	string other_b;
	float old_day_a;
	float old_day_b;

	// Proposals either of them received from a third player are void once married;
	// read them now, tell the proposers only after the saves stick
	other_a = a.mpropose_from;
	other_b = b.mpropose_from;

	old_day_a = a.marry_day;
	old_day_b = b.marry_day;
	a.spouse = b.loginname;
	b.spouse = a.loginname;
	a.marry_day = Marriage_TodayDays();
	b.marry_day = Marriage_TodayDays();

	if (!Marriage_SavePair(a, b))
	{
		a.spouse = "";
		b.spouse = "";
		a.marry_day = old_day_a;
		b.marry_day = old_day_b;
		Marriage_SendState(a);
		Marriage_SendState(b);
		Social_Notify(a, "^1Your marriage could not be saved. Please try again.");
		Social_Notify(b, "^1Your marriage could not be saved. Please try again.");
		// Best effort: write the rolled-back state back, so the files agree with memory
		// (a save that stuck for one spouse would otherwise leave their file married)
		CSEv_Player_SaveChar(a, 1); // full save, keeps the saved position like a map transfer save
		CSEv_Player_SaveChar(b, 1);
		return;
	}

	if (other_a != "")
	{
		if (!Social_SameName(other_a, b.loginname))
			Social_NotifyName(other_a, sprintf("^3%s is now married to someone else.", a.loginname));
	}
	if (other_b != "")
	{
		if (!Social_SameName(other_b, a.loginname))
			Social_NotifyName(other_b, sprintf("^3%s is now married to someone else.", b.loginname));
	}

	Marriage_ClearProposal(a);
	Marriage_ClearProposal(b);
	Marriage_ClearDivorce(a);
	Marriage_ClearDivorce(b);

	// E10: a proposal either of them SENT to a third player is void too
	Marriage_ClearOutgoing(a, b);
	Marriage_ClearOutgoing(b, a);

	Marriage_SendState(a);
	Marriage_SendState(b);

	Social_Notify(a, sprintf("^2You are now married to ^5%s^7!", b.loginname));
	Social_Notify(b, sprintf("^2You are now married to ^5%s^7!", a.loginname));
	Client_PlaySound(a, "menu/btn_login.wav");
	Client_PlaySound(b, "menu/btn_login.wav");
};

// Both players are now divorced: clear both spouses, tell both clients, save both characters.
// Pending proposals are left alone: both players are unmarried again, so those are still valid.
// Like Marriage_Marry, the saves must both stick before anyone is told (E15).
void(entity a, entity b) Marriage_Divorce =
{
	string old_a;
	string old_b;
	float old_day_a;
	float old_day_b;

	old_a = a.spouse;
	old_b = b.spouse;
	old_day_a = a.marry_day;
	old_day_b = b.marry_day;

	a.spouse = "";
	b.spouse = "";
	a.marry_day = 0;
	b.marry_day = 0;

	if (!Marriage_SavePair(a, b))
	{
		a.spouse = old_a;
		b.spouse = old_b;
		a.marry_day = old_day_a;
		b.marry_day = old_day_b;
		Marriage_SendState(a);
		Marriage_SendState(b);
		Social_Notify(a, "^1Your divorce could not be saved. Please try again.");
		Social_Notify(b, "^1Your divorce could not be saved. Please try again.");
		// Best effort: write the rolled-back state back, so the files agree with memory
		CSEv_Player_SaveChar(a, 1); // full save, keeps the saved position like a map transfer save
		CSEv_Player_SaveChar(b, 1);
		return;
	}

	Marriage_ClearDivorce(a);
	Marriage_ClearDivorce(b);

	Marriage_SendState(a);
	Marriage_SendState(b);

	Social_Notify(a, sprintf("^7You are now divorced from ^5%s^7.", b.loginname));
	Social_Notify(b, sprintf("^7You are now divorced from ^5%s^7.", a.loginname));
	Client_PlaySound(a, "menu/menu_close.wav");
	Client_PlaySound(b, "menu/menu_close.wav");
};

void(string who) CSEv_SocialGuildInvite_s =
{
	float m;
	float g;
	string gname;
	string cname;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	who = strtrim(who);
	if (who == "")
		return;

	m = Guild_MySlot(self);
	if (m < 0)
		return;

	g = gm_guild[m];
	gname = guild_name[g];

	if (gm_rank[m] < GUILD_RANK_OFFICER)
	{
		Social_Notify(self, "^1Only officers and the Guild Master can invite players.");
		return;
	}
	if (Social_SameName(who, self.loginname))
	{
		Social_Notify(self, "^1You can't invite yourself.");
		return;
	}

	cname = Social_CanonicalName(who);
	if (cname == "")
	{
		Social_Notify(self, sprintf("^1There's no character named %s.", who));
		return;
	}
	if (Guild_MemberSlot(cname) >= 0)
	{
		Social_Notify(self, sprintf("^3%s is already in a guild.", cname));
		return;
	}
	if (Guild_MemberCount(g) >= GUILD_MAX_MEMBERS)
	{
		Social_Notify(self, sprintf("^1Your guild is full (%g members).", GUILD_MAX_MEMBERS));
		return;
	}

	e = Social_FindPlayer(cname);
	if (e)
	{
		Guild_ReceiveInvite(e, self.loginname, gname);
		Social_Notify(self, sprintf("^7Guild invitation sent to ^5%s^7.", e.loginname));
		return;
	}

	// Maybe on another map node: that node answers with "tr_ginvres", otherwise Social_Think
	// says they're not online once SOCIAL_INVITE_WAIT has passed
	self.ginvite_wait_name = cname;
	self.ginvite_wait_time = time + SOCIAL_INVITE_WAIT;
	clusterevent("", self.loginname, "tr_ginvite", strcat(cname, ":", gname));
};

void(float accept) CSEv_SocialGuildAnswer_f =
{
	string gname;
	string inviter;
	float g;
	float m;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	gname = self.ginvite_guild;
	inviter = self.ginvite_from;

	if (gname == "" || self.ginvite_expire < time)
	{
		Guild_ClearInvite(self);
		Social_Notify(self, "^3You have no guild invitation.");
		return;
	}
	Guild_ClearInvite(self);

	if (!accept)
	{
		Social_Notify(self, sprintf("^7You declined the invitation to <%s>.", gname));
		Social_NotifyName(inviter, sprintf("^5%s ^7declines your guild invitation.", self.loginname));
		return;
	}

	Guild_Load();

	if (Guild_MemberSlot(self.loginname) >= 0)
	{
		Social_Notify(self, "^1You are already in a guild. Leave it first.");
		Guild_FixPlayer(self);
		return;
	}
	g = Guild_Find(gname);
	if (g < 0)
	{
		Social_Notify(self, sprintf("^1The guild <%s> no longer exists.", gname));
		return;
	}
	// The inviter must still be an officer+ of this guild: an invite must
	// not outlive their authority, nor join a recreated same-name guild.
	{
		float im = Guild_MemberSlot(inviter);
		if (im < 0 || gm_guild[im] != g || gm_rank[im] < GUILD_RANK_OFFICER)
		{
			Social_Notify(self, "^1That guild invitation is no longer valid.");
			return;
		}
	}
	if (Guild_MemberCount(g) >= GUILD_MAX_MEMBERS)
	{
		Social_Notify(self, sprintf("^1<%s> is full.", guild_name[g]));
		return;
	}
	m = Guild_FreeSlot();
	if (m < 0)
	{
		Social_Notify(self, "^1The server can't hold any more guild members.");
		return;
	}

	gname = guild_name[g]; // the guild's own spelling
	gm_name[m] = self.loginname;
	gm_guild[m] = g;
	gm_rank[m] = GUILD_RANK_MEMBER;
	gm_level[m] = self.level;

	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. You did not join — please try again.");
		return;
	}

	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7has joined the guild.", self.loginname));
	Client_PlaySound(self, "menu/btn_login.wav");
	if (guild_motd[g] != "")
		Social_Notify(self, strcat("^2Guild Message of the Day: ^7", guild_motd[g]));
};

// TRUE when a player carries a Wedding Band or has one equipped in either ring slot.
float(entity p) Marriage_HasBand =
{
	if (HasItem(p, MARRIAGE_BAND))
		return TRUE;
	if (p.ring1name == MARRIAGE_BAND || p.ring2name == MARRIAGE_BAND)
		return TRUE;
	return FALSE;
};

// Propose marriage to a player (right-click them in cursor mode). Same-node only.
void(string who) CSEv_SocialMarriagePropose_s =
{
	string cname;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	who = strtrim(who);
	if (who == "")
		return;
	if (Social_SameName(who, self.loginname))
	{
		Social_Notify(self, "^1You can't marry yourself.");
		return;
	}
	if (self.spouse != "")
	{
		Social_Notify(self, sprintf("^1You are already married to ^5%s^7.", self.spouse));
		return;
	}

	cname = Social_CanonicalName(who);
	if (cname == "")
	{
		Social_Notify(self, sprintf("^1There's no character named %s.", who));
		return;
	}

	// Proposals are same-node only: you right-click the player to propose
	e = Social_FindPlayer(cname);
	if (!e)
	{
		Social_Notify(self, sprintf("^3%s is not on this map right now.", cname));
		return;
	}
	if (e.spouse != "")
	{
		Social_Notify(self, sprintf("^3%s is already married.", cname));
		return;
	}
	if (self.gender == "" || e.gender == "")
	{
		Social_Notify(self, "^1Marriage needs both players to have a gender set.");
		return;
	}
	if (Social_SameName(self.gender, e.gender))
	{
		Social_Notify(self, "^1Marriage is only between a man and a woman.");
		return;
	}
	if (e.mpropose_from != "")
	{
		Social_Notify(self, sprintf("^3%s already has a proposal waiting.", cname));
		return;
	}
	if (!Marriage_HasBand(self))
	{
		Social_Notify(self, "^1You need a Wedding Band to propose marriage. Keldran sells them for 2500 gold.");
		return;
	}
	if (!Marriage_HasBand(e))
	{
		Social_Notify(self, sprintf("^3%s does not have a Wedding Band. Both of you need one to marry.", cname));
		return;
	}

	Marriage_ReceiveProposal(e, self.loginname);
	Social_Notify(self, sprintf("^7Marriage proposal sent to ^5%s^7.", e.loginname));
};

// Answer a marriage proposal: TRUE = accept, FALSE = decline
void(float accept) CSEv_SocialMarriageAnswer_f =
{
	string proposer;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	proposer = self.mpropose_from;

	if (proposer == "" || self.mpropose_expire < time)
	{
		Marriage_ClearProposal(self);
		Social_Notify(self, "^3You have no marriage proposal.");
		return;
	}
	Marriage_ClearProposal(self);

	if (!accept)
	{
		Social_Notify(self, sprintf("^7You declined ^5%s^7's marriage proposal.", proposer));
		Social_NotifyName(proposer, sprintf("^5%s ^7declines your marriage proposal.", self.loginname));
		return;
	}

	if (self.spouse != "")
	{
		Social_Notify(self, "^1You are already married.");
		Social_NotifyName(proposer, sprintf("^3%s could not accept your marriage proposal.", self.loginname));
		return;
	}

	e = Social_FindPlayer(proposer);
	if (!e)
	{
		Social_Notify(self, sprintf("^3%s is not on this map anymore.", proposer));
		Social_NotifyName(proposer, sprintf("^3%s could not accept your marriage proposal.", self.loginname));
		return;
	}
	if (e.spouse != "")
	{
		Social_Notify(self, sprintf("^3%s is already married.", proposer));
		Social_NotifyName(proposer, sprintf("^3%s could not accept your marriage proposal.", self.loginname));
		return;
	}
	if (self.gender == "" || e.gender == "" || Social_SameName(self.gender, e.gender))
	{
		Social_Notify(self, "^1Marriage is only between a man and a woman.");
		Social_NotifyName(proposer, sprintf("^3%s could not accept your marriage proposal.", self.loginname));
		return;
	}
	// Re-check the bands at accept time: either of them could have spent, sold, or
	// dropped theirs since the proposal was sent.
	if (!Marriage_HasBand(self))
	{
		Social_Notify(self, "^1You need a Wedding Band to marry. Keldran sells them for 2500 gold.");
		Social_NotifyName(proposer, sprintf("^3%s could not accept your marriage proposal.", self.loginname));
		return;
	}
	if (!Marriage_HasBand(e))
	{
		Social_Notify(self, sprintf("^3%s does not have a Wedding Band. Both of you need one to marry.", proposer));
		Social_NotifyName(proposer, sprintf("^3%s could not accept your marriage proposal.", self.loginname));
		return;
	}

	Marriage_Marry(e, self);
};

// Challenge another player to a spar. Same-node only: you right-click the player to challenge
void(string who) CSEv_SocialSparChallenge_s =
{
	string cname;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	who = strtrim(who);
	if (who == "")
		return;
	if (Social_SameName(who, self.loginname))
	{
		Social_Notify(self, "^1You can't spar yourself.");
		return;
	}
	if (self.spar_with != world)
	{
		Social_Notify(self, "^1You are already in a spar.");
		return;
	}
	if (self.health <= 0 || self.deadflag != DEAD_NO)
	{
		Social_Notify(self, "^1You must be alive to challenge someone to a spar.");
		return;
	}
	if (self.incombat && self.incombat_finished > time)
	{
		Social_Notify(self, "^1You can't spar while in combat.");
		return;
	}

	cname = Social_CanonicalName(who);
	if (cname == "")
	{
		Social_Notify(self, sprintf("^1There's no character named %s.", who));
		return;
	}

	// Spars are same-node only: you right-click the player to challenge
	e = Social_FindPlayer(cname);
	if (!e)
	{
		Social_Notify(self, sprintf("^3%s is not on this map right now.", cname));
		return;
	}
	if (e.spar_with != world)
	{
		Social_Notify(self, sprintf("^3%s is already in a spar.", cname));
		return;
	}
	if (e.spar_challenge_from != "")
	{
		Social_Notify(self, sprintf("^3%s already has a spar challenge waiting.", cname));
		return;
	}
	if (e.health <= 0 || e.deadflag != DEAD_NO)
	{
		Social_Notify(self, sprintf("^3%s is dead.", cname));
		return;
	}
	if (e.incombat && e.incombat_finished > time)
	{
		Social_Notify(self, sprintf("^3%s is in combat.", cname));
		return;
	}

	Spar_ReceiveChallenge(e, self.loginname);
	Social_Notify(self, sprintf("^7Spar challenge sent to ^5%s^7.", e.loginname));
};

// Answer a spar challenge: TRUE = accept, FALSE = decline
void(float accept) CSEv_SocialSparAnswer_f =
{
	string challenger;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	challenger = self.spar_challenge_from;

	if (challenger == "" || self.spar_challenge_expire < time)
	{
		Spar_ClearChallenge(self);
		Social_Notify(self, "^3You have no spar challenge.");
		return;
	}
	Spar_ClearChallenge(self);

	if (!accept)
	{
		Social_Notify(self, sprintf("^7You declined ^5%s^7's spar challenge.", challenger));
		Social_NotifyName(challenger, sprintf("^5%s ^7declines your spar challenge.", self.loginname));
		return;
	}

	if (self.spar_with != world)
	{
		Social_Notify(self, "^1You are already in a spar.");
		Social_NotifyName(challenger, sprintf("^3%s could not accept your spar challenge.", self.loginname));
		return;
	}

	e = Social_FindPlayer(challenger);
	if (!e)
	{
		Social_Notify(self, sprintf("^3%s is not on this map anymore.", challenger));
		Social_NotifyName(challenger, sprintf("^3%s could not accept your spar challenge.", self.loginname));
		return;
	}
	if (e.spar_with != world)
	{
		Social_Notify(self, sprintf("^3%s is already in a spar.", challenger));
		Social_NotifyName(challenger, sprintf("^3%s could not accept your spar challenge.", self.loginname));
		return;
	}
	if ((self.incombat && self.incombat_finished > time) || (e.incombat && e.incombat_finished > time))
	{
		Social_Notify(self, "^1You can't spar while either of you is in combat.");
		Social_NotifyName(challenger, sprintf("^3%s could not accept your spar challenge.", self.loginname));
		return;
	}
	if (self.health <= 0 || self.deadflag != DEAD_NO || e.health <= 0 || e.deadflag != DEAD_NO)
	{
		Social_Notify(self, "^1You must both be alive to spar.");
		Social_NotifyName(challenger, sprintf("^3%s could not accept your spar challenge.", self.loginname));
		return;
	}

	// Cross-challenge: the challenger may have a pending challenge from us; clear it
	if (e.spar_challenge_from != "")
		Spar_ClearChallenge(e);

	// Start the match: 5 second countdown, then the spar is active. Players can move
	// into position during the countdown; they are not rooted.
	self.spar_with = e;
	e.spar_with = self;
	self.spar_start = time + SPAR_COUNTDOWN;
	e.spar_start = time + SPAR_COUNTDOWN;
	Spar_SendState(self, e.loginname, self.spar_start);
	Spar_SendState(e, self.loginname, e.spar_start);
	Social_Notify(self, sprintf("^7Spar against ^5%s ^7starts in 5 seconds!", e.loginname));
	Social_Notify(e, sprintf("^7Spar against ^5%s ^7starts in 5 seconds!", self.loginname));
};

// Forfeit a spar you are in (countdown or active): your opponent wins
void() CSEv_SocialSparForfeit =
{
	entity opp;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;
	if (self.spar_with == world)
	{
		Social_Notify(self, "^3You are not in a spar.");
		return;
	}

	opp = self.spar_with;
	Spar_EndMatch(opp, self, "");
};

// Teleport to your spouse (Marriage tab button). Once an hour, overworld only, PvP off
// on both ends. The client button is only a request: every condition is re-checked here,
// and the cooldown stamp is written to the .chr immediately, so a crash or relog cannot
// refund it. No spouse consent: the tab is a perk of the marriage itself.
void() CSEv_SocialMarriageTeleport =
{
	entity s;
	vector dir;
	vector dest;
	float left;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;
	if (self.health <= 0 || self.deadflag != DEAD_NO)
	{
		Social_Notify(self, "^1You must be alive to teleport to your spouse.");
		return;
	}
	if (self.spar_with != world)
	{
		Social_Notify(self, "^1You can't teleport during a spar.");
		return;
	}
	if (self.incombat && self.incombat_finished > time)
	{
		Social_Notify(self, "^1You can't teleport to your spouse in combat.");
		return;
	}
	if (self.spouse == "")
	{
		Social_Notify(self, "^1You are not married.");
		return;
	}
	s = Social_FindPlayer(self.spouse);
	if (!s)
	{
		Social_Notify(self, sprintf("^1%s is not on this map.", self.spouse));
		return;
	}
	if (s.health <= 0 || s.deadflag != DEAD_NO)
	{
		Social_Notify(self, sprintf("^1%s is dead.", s.loginname));
		return;
	}
	if (!Social_SameName(s.spouse, self.loginname))
	{
		Social_Notify(self, "^1You are no longer married.");
		return;
	}
	if (!Marriage_IsOverworld())
	{
		Social_Notify(self, "^1You can only teleport to your spouse in the overworld.");
		return;
	}
	if (self.pvp == 1)
	{
		Social_Notify(self, "^1Turn PvP off to teleport to your spouse.");
		return;
	}
	if (s.pvp == 1)
	{
		Social_Notify(self, sprintf("^1%s has PvP on. Both of you must have PvP off to teleport.", s.loginname));
		return;
	}
	left = Marriage_TeleportCooldownLeft(self);
	if (left > 0)
	{
		Social_Notify(self, sprintf("^1You can teleport to your spouse again in %s.", Played_FormatDuration(left)));
		return;
	}

	// Land beside the spouse, never inside anything. The old code traced one
	// spot 64 units towards us with MOVE_NOMONSTERS, which ignores every
	// non-BSP solid -- trees, barrels, chests, other players -- so a spouse
	// standing by a tree teleported us straight into the trunk (2026-12-23).
	// Reuse the /stuck spot search instead (sv_stuck.qc): rings around the
	// spouse, nearest first, each candidate checked with the full standing
	// hull against everything solid (MOVE_NORMAL), dropped onto world/BSP
	// ground that can be stood on, out of water, with room to walk away.
	// A spouse mid-levitate, swimming far from shore, or boxed in a doorway
	// with no clear ring spot refuses gracefully and keeps the cooldown.
	// Level spots first, so a roof a ring closer never beats the ground a
	// ring further out; the raised pass only runs when the spouse is on a
	// slope/stairs with nothing level clear beside them.
	if (!Stk_FindSpot(self, s.origin, 256, 0))
	{
		if (!Stk_FindSpot(self, s.origin, 256, 128))
		{
			Social_Notify(self, sprintf("^1No clear spot beside ^5%s^7. Try again once they've moved.", s.loginname));
			return;
		}
	}
	dest = stk_dest;
	// Belt and braces, like the tp cheat: never setorigin into solid, and
	// oldorigin must point at the clear destination or the engine's unstick
	// would drag us back to wherever we teleported from.
	tracebox(dest, [-16, -16, 0], [16, 16, 56], dest, MOVE_NORMAL, self);
	if (trace_startsolid)
	{
		Social_Notify(self, sprintf("^1No clear spot beside ^5%s^7. Try again once they've moved.", s.loginname));
		return;
	}
	setorigin(self, dest);
	Bonfire_StandUp(self); // sitting at a bonfire stands up on teleport
	self.oldorigin = dest;
	self.velocity = '0 0 0';
	self.fall_maxspeed = 0;
	self.inair_count = 0;
	self.pm_landed = FALSE;
	self.pm_landspeed = 0;
	self.pm_sliding = FALSE;
	// Face the spouse we just arrived beside
	dir = s.origin - dest;
	dir_z = 0;
	if (vlen(dir) >= 1)
	{
		self.angles_y = atan2(dir_y, dir_x) * 57.29578;
		self.v_angle_y = self.angles_y;
		self.fixangle = TRUE;
	}

	// Stamp the teleport (UTC wall clock) and save immediately: the cooldown must
	// survive a crash or relog, and the save also keeps the new position
	Quest_UpdateNow();
	self.marry_tp_day = quest_now_day;
	self.marry_tp_sec = quest_now_sec;
	CSEv_Player_SaveChar(self, 1); // full save, keeps the saved position like a map transfer save
	Marriage_SendState(self);

	Social_Notify(self, sprintf("^2You teleported to ^5%s^7.", s.loginname));
	Social_Notify(s, sprintf("^3%s teleported to you.", self.loginname));
	Client_PlaySound(self, "menu/btn_login.wav");
	Client_PlaySound(s, "menu/btn_login.wav");
};

// Ask your spouse for a divorce (Social screen). They must agree; both must be on this map.
void() CSEv_SocialDivorceRequest =
{
	string sname;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	if (self.spouse == "")
	{
		Social_Notify(self, "^1You are not married.");
		return;
	}
	if (self.mdivorce_from != "")
	{
		// Your spouse asked first: answer their request instead of sending a second one
		Social_Notify(self, sprintf("^3%s has already asked you for a divorce. Answer their request.", self.mdivorce_from));
		return;
	}

	sname = self.spouse;

	e = Social_FindPlayer(sname);
	if (!e)
	{
		// Unilateral divorce: the spouse has not logged in for MARRIAGE_DIVORCE_DAYS or more
		if (Marriage_SpouseOverdue(sname))
		{
			Marriage_DivorceOffline(self);
			return;
		}
		Social_Notify(self, sprintf("^3%s is not on this map right now. You must be together to divorce.", sname));
		return;
	}

	// A request from you is already waiting (and still live): re-sending would reset its
	// 60 s expiry and spam the dialog and sound, so the request never expires. Mirrors the
	// proposal handler, which blocks on e.mpropose_from != "". An expired request is dead
	// (the answer handler and Social_Think both clear it), so it may be sent again.
	if (Social_SameName(e.mdivorce_from, self.loginname) && e.mdivorce_expire >= time)
	{
		Social_Notify(self, sprintf("^3%s already has your divorce request waiting.", e.loginname));
		return;
	}

	Marriage_ReceiveDivorce(e, self.loginname);
	Social_Notify(self, sprintf("^7Divorce request sent to ^5%s^7.", e.loginname));
};

// Answer a divorce request: TRUE = agree to the divorce, FALSE = stay married
void(float accept) CSEv_SocialDivorceAnswer_f =
{
	string requester;
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	requester = self.mdivorce_from;

	if (requester == "" || self.mdivorce_expire < time)
	{
		Marriage_ClearDivorce(self);
		Social_Notify(self, "^3You have no divorce request.");
		return;
	}
	Marriage_ClearDivorce(self);

	if (!accept)
	{
		Social_Notify(self, sprintf("^7You declined ^5%s^7's request for a divorce.", requester));
		Social_NotifyName(requester, sprintf("^5%s ^7does not want a divorce.", self.loginname));
		return;
	}

	if (!Social_SameName(self.spouse, requester))
	{
		Social_Notify(self, "^1You are no longer married to that player.");
		Social_NotifyName(requester, sprintf("^3%s could not accept your request for a divorce.", self.loginname));
		return;
	}

	e = Social_FindPlayer(requester);
	if (!e)
	{
		Social_Notify(self, sprintf("^3%s is not on this map anymore. You must be together to finalize a divorce.", requester));
		return;
	}

	Marriage_Divorce(e, self);
};

void() CSEv_SocialGuildLeave =
{
	float m;
	float g;
	string gname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	m = Guild_MySlot(self);
	if (m < 0)
		return;

	g = gm_guild[m];
	gname = guild_name[g];

	if (Guild_MemberCount(g) <= 1)
	{
		if (GBank_HasContents(gname)) // sv_guildbank.qc
		{
			Social_Notify(self, "^1Empty the guild bank first: as its last member, leaving disbands the guild.");
			return;
		}
		// The bank is wiped only after the guild file saved (see Guild_DeleteKeepBank):
		// a save that loses the race must leave a live guild with its bank intact
		Guild_DeleteKeepBank(g);
		if (!Guild_Commit(gname))
		{
			Social_Notify(self, "^1Couldn't save the guild. You are still in it — please try again.");
			return;
		}
		// Re-check right before the wipe: another node may have deposited since the first
		// check. The guild is already disbanded; only the wipe is aborted, so the deposit
		// survives in the orphaned bank file instead of being destroyed.
		if (GBank_HasContents(gname))
		{
			Social_Notify(self, sprintf("^7You left <%s>. As its last member, the guild has been disbanded, but the bank was refilled while you were leaving, so it was left alone.", gname));
			Client_PlaySound(self, "menu/menu_close.wav");
			return;
		}
		GBank_Wipe(gname);
		Social_Notify(self, sprintf("^7You left <%s>. As its last member, the guild has been disbanded.", gname));
		Client_PlaySound(self, "menu/menu_close.wav");
		return;
	}

	if (gm_rank[m] == GUILD_RANK_LEADER)
	{
		Social_Notify(self, "^1Make another member Guild Master before you leave, or disband the guild.");
		return;
	}

	Guild_FreeMemberSlot(m);
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. You are still in it — please try again.");
		return;
	}

	Social_Notify(self, sprintf("^7You left <%s>.", gname));
	Client_PlaySound(self, "menu/menu_close.wav");
	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7has left the guild.", self.loginname));
};

void() CSEv_SocialGuildDisband =
{
	float m;
	float g;
	string gname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	m = Guild_MySlot(self);
	if (m < 0)
		return;

	g = gm_guild[m];
	gname = guild_name[g];

	if (gm_rank[m] != GUILD_RANK_LEADER)
	{
		Social_Notify(self, "^1Only the Guild Master can disband the guild.");
		return;
	}

	if (GBank_HasContents(gname)) // sv_guildbank.qc
	{
		Social_Notify(self, "^1Empty the guild bank before you disband the guild (any banker NPC).");
		return;
	}

	// Tell the members while they're still in it (the message goes to the members of gname)
	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7has disbanded the guild.", self.loginname));

	// The bank is wiped only after the guild file saved (see Guild_DeleteKeepBank):
	// a save that loses the race must leave a live guild with its bank intact
	Guild_DeleteKeepBank(g);
	if (!Guild_Commit(gname))
	{
		// The reload put everyone back in the guild: correct the announcement above
		Guild_Message(gname, "^1The disband could not be saved — the guild still exists. Please try again.");
		Social_Notify(self, "^1Couldn't save the guild. The disband did not happen — please try again.");
		return;
	}
	// Re-check right before the wipe: another node may have deposited since the first
	// check. The guild is already disbanded; only the wipe is aborted, so the deposit
	// survives in the orphaned bank file instead of being destroyed.
	if (GBank_HasContents(gname))
	{
		Social_Notify(self, "^1The guild bank was refilled while disbanding, so it was left alone. The guild is disbanded.");
		Client_PlaySound(self, "menu/menu_close.wav");
		return;
	}
	GBank_Wipe(gname);
	Client_PlaySound(self, "menu/menu_close.wav");
};

// Shared checks for actions on another member: TRUE and their slot in social_target_slot if allowed.
// rank_needed: the rank you need. Your rank must also be above theirs.
float social_target_slot;
float(entity p, string who, float rank_needed) Guild_CanActOn =
{
	float m;
	float t;

	social_target_slot = -1;

	m = Guild_MySlot(p);
	if (m < 0)
		return FALSE;

	if (gm_rank[m] < rank_needed)
	{
		if (rank_needed == GUILD_RANK_LEADER)
			Social_Notify(p, "^1Only the Guild Master can do that.");
		else
			Social_Notify(p, "^1Only officers and the Guild Master can do that.");
		return FALSE;
	}

	t = Guild_MemberSlot(who);
	if (t < 0)
	{
		Social_Notify(p, sprintf("^1%s is not in your guild.", who));
		return FALSE;
	}
	if (gm_guild[t] != gm_guild[m])
	{
		Social_Notify(p, sprintf("^1%s is not in your guild.", who));
		return FALSE;
	}
	if (t == m)
	{
		Social_Notify(p, "^1You can't do that to yourself.");
		return FALSE;
	}
	if (gm_rank[t] >= gm_rank[m])
	{
		Social_Notify(p, sprintf("^1%s's rank is too high for that.", gm_name[t]));
		return FALSE;
	}

	social_target_slot = t;
	return TRUE;
};

void(string who) CSEv_SocialGuildKick_s =
{
	float t;
	string gname;
	string tname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	if (!Guild_CanActOn(self, who, GUILD_RANK_OFFICER))
		return;
	t = social_target_slot;

	gname = guild_name[gm_guild[t]];
	tname = gm_name[t];

	Guild_FreeMemberSlot(t);
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. The kick did not happen — please try again.");
		return;
	}

	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7was removed from the guild by ^5%s^7.", tname, self.loginname));
	Social_NotifyName(tname, sprintf("^1You have been removed from <%s>.", gname));
};

void(string who) CSEv_SocialGuildPromote_s =
{
	float t;
	string gname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	if (!Guild_CanActOn(self, who, GUILD_RANK_LEADER))
		return;
	t = social_target_slot;

	if (gm_rank[t] != GUILD_RANK_MEMBER)
	{
		Social_Notify(self, sprintf("^3%s is already an officer. Use \"Make Guild Master\" to hand over the guild.", gm_name[t]));
		return;
	}

	gname = guild_name[gm_guild[t]];
	gm_rank[t] = GUILD_RANK_OFFICER;
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. The promotion did not happen — please try again.");
		return;
	}
	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7has been promoted to Officer.", gm_name[t]));
};

void(string who) CSEv_SocialGuildDemote_s =
{
	float t;
	string gname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	if (!Guild_CanActOn(self, who, GUILD_RANK_LEADER))
		return;
	t = social_target_slot;

	if (gm_rank[t] != GUILD_RANK_OFFICER)
	{
		Social_Notify(self, sprintf("^3%s is already a member.", gm_name[t]));
		return;
	}

	gname = guild_name[gm_guild[t]];
	gm_rank[t] = GUILD_RANK_MEMBER;
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. The demotion did not happen — please try again.");
		return;
	}
	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7is now a Member.", gm_name[t]));
};

// Hand the guild over: they become Guild Master, you become an officer
void(string who) CSEv_SocialGuildSetLeader_s =
{
	float t;
	float m;
	string gname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	if (!Guild_CanActOn(self, who, GUILD_RANK_LEADER))
		return;
	t = social_target_slot;
	m = Guild_MemberSlot(self.loginname); // valid: Guild_CanActOn found it

	gname = guild_name[gm_guild[t]];
	gm_rank[t] = GUILD_RANK_LEADER;
	gm_rank[m] = GUILD_RANK_OFFICER;
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. The handover did not happen — please try again.");
		return;
	}
	Guild_Message(gname, sprintf("^2[Guild] ^5%s ^7is the new Guild Master.", gm_name[t]));
};

void(string newmotd) CSEv_SocialGuildMotd_s =
{
	float m;
	float g;
	string gname;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	m = Guild_MySlot(self);
	if (m < 0)
		return;

	if (gm_rank[m] < GUILD_RANK_OFFICER)
	{
		Social_Notify(self, "^1Only officers and the Guild Master can set the message of the day.");
		return;
	}

	g = gm_guild[m];
	gname = guild_name[g];
	guild_motd[g] = Guild_CleanMotd(newmotd);
	if (!Guild_Commit(gname))
	{
		Social_Notify(self, "^1Couldn't save the guild. The message of the day was not changed — please try again.");
		return;
	}

	if (guild_motd[g] == "")
		Guild_Message(gname, "^2[Guild] ^7The message of the day was cleared.");
	else
		Guild_Message(gname, strcat("^2Guild Message of the Day: ^7", guild_motd[g]));
};

// =========================================================
// INSPECT (right-click a player)
// =========================================================

#define SOCIAL_INSPECT_DIST 1500

void(entity to, entity e) Social_SendInspect =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SOCIAL_INSPECT);
	WriteString(MSG_MULTICAST, e.loginname);
	WriteString(MSG_MULTICAST, e.guildname);
	WriteString(MSG_MULTICAST, e.gender);
	WriteFloat(MSG_MULTICAST, e.level);
	WriteFloat(MSG_MULTICAST, e.health);
	WriteFloat(MSG_MULTICAST, e.max_health);
	WriteFloat(MSG_MULTICAST, e.max_mana);
	WriteFloat(MSG_MULTICAST, e.armorvalue);
	WriteFloat(MSG_MULTICAST, e.helmetvalue);
	WriteFloat(MSG_MULTICAST, e.attack_power_min);
	WriteFloat(MSG_MULTICAST, e.attack_power_max);
	WriteFloat(MSG_MULTICAST, e.attack_speed);
	WriteFloat(MSG_MULTICAST, e.attack_type);
	WriteFloat(MSG_MULTICAST, e.projectile_power_min);
	WriteFloat(MSG_MULTICAST, e.projectile_power_max);
	WriteFloat(MSG_MULTICAST, e.blockvalue);
	WriteFloat(MSG_MULTICAST, e.spell_power_min);
	WriteFloat(MSG_MULTICAST, e.spell_power_max);
	WriteByte(MSG_MULTICAST, e.pvp);
	WriteString(MSG_MULTICAST, e.main_hand);
	WriteString(MSG_MULTICAST, e.off_hand);
	WriteString(MSG_MULTICAST, e.armorname);
	WriteString(MSG_MULTICAST, e.helmetname);
	WriteString(MSG_MULTICAST, e.spell_equipped);

	// Skills, in the order of SkillName (cl_hud.qc)
	WriteFloat(MSG_MULTICAST, e.skill_unarmed);
	WriteFloat(MSG_MULTICAST, e.skill_slash);
	WriteFloat(MSG_MULTICAST, e.skill_pierce);
	WriteFloat(MSG_MULTICAST, e.skill_bash);
	WriteFloat(MSG_MULTICAST, e.skill_stealth);
	WriteFloat(MSG_MULTICAST, e.skill_backstab);
	WriteFloat(MSG_MULTICAST, e.skill_offensivemagic);
	WriteFloat(MSG_MULTICAST, e.skill_defensivemagic);
	WriteFloat(MSG_MULTICAST, e.skill_neutralmagic);
	WriteFloat(MSG_MULTICAST, e.skill_endurance);
	WriteFloat(MSG_MULTICAST, e.skill_spellresist);
	WriteFloat(MSG_MULTICAST, e.skill_archery);
	WriteFloat(MSG_MULTICAST, e.skill_healthregen);
	WriteFloat(MSG_MULTICAST, e.skill_manaregen);
	WriteFloat(MSG_MULTICAST, e.skill_haggle);
	WriteFloat(MSG_MULTICAST, e.skill_climb);
	WriteFloat(MSG_MULTICAST, e.skill_swim);
	WriteFloat(MSG_MULTICAST, e.skill_acrobatic);
	WriteFloat(MSG_MULTICAST, e.skill_mining);
	WriteFloat(MSG_MULTICAST, e.skill_fishing);
	WriteFloat(MSG_MULTICAST, e.skill_woodcutting);
	WriteFloat(MSG_MULTICAST, e.skill_cooking);
	WriteFloat(MSG_MULTICAST, e.skill_smithing);
	WriteFloat(MSG_MULTICAST, e.skill_herbalism);

	// Greaves and cape (2026-12-07), after the skills: cl_social.qc reads them last
	WriteString(MSG_MULTICAST, e.greavesname);
	WriteString(MSG_MULTICAST, e.capename);
	WriteFloat(MSG_MULTICAST, e.greavesvalue);
	WriteFloat(MSG_MULTICAST, e.capevalue);
	// Boots (2026-12-07), after those: cl_social.qc reads them last
	WriteString(MSG_MULTICAST, e.bootsname);
	WriteFloat(MSG_MULTICAST, e.bootsvalue);
	// Shoulders (2026-12-07), after the boots: cl_social.qc reads them last
	WriteString(MSG_MULTICAST, e.shouldersname);
	WriteFloat(MSG_MULTICAST, e.shouldersvalue);
	// Gloves (2026-12-07), after the shoulders: cl_social.qc reads them last
	WriteString(MSG_MULTICAST, e.glovesname);
	WriteFloat(MSG_MULTICAST, e.glovesvalue);
	// Rings and necklace (2026-12-08), after the gloves: cl_social.qc reads them last
	WriteString(MSG_MULTICAST, e.ring1name);
	WriteFloat(MSG_MULTICAST, e.ring1value);
	WriteString(MSG_MULTICAST, e.ring2name);
	WriteFloat(MSG_MULTICAST, e.ring2value);
	WriteString(MSG_MULTICAST, e.necklacename);
	WriteFloat(MSG_MULTICAST, e.necklacevalue);
	// Renown, Reaper Marks, current mana and spouse (2026-12-08), after the rings/necklace: cl_social.qc reads them last
	WriteFloat(MSG_MULTICAST, e.renown);
	WriteFloat(MSG_MULTICAST, e.reaper_marks);
	WriteFloat(MSG_MULTICAST, e.mana);
	WriteString(MSG_MULTICAST, e.spouse);
	multicast('0 0 0', MULTICAST_ONE_R);
};

void(string who) CSEv_SocialInspect_s =
{
	entity e;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	e = Social_FindPlayer(who);
	if (!e)
	{
		Social_Notify(self, sprintf("^3%s is not nearby.", who));
		return;
	}
	if (e == self)
		return;
	if (vlen(e.origin - self.origin) > SOCIAL_INSPECT_DIST)
	{
		Social_Notify(self, sprintf("^3%s is too far away to inspect.", e.loginname));
		return;
	}

	Social_SendInspect(self, e);
};

// =========================================================
// EMOTES (text for now, see Emote_Text in enums.qc)
// =========================================================

#define SOCIAL_EMOTE_DELAY 2
#define SOCIAL_EMOTE_DIST 1000

void(float id) CSEv_SocialEmote_f =
{
	entity e;
	string text;

	if (!Social_CanAct(self))
		return;
	if (self.deadflag != DEAD_NO)
		return;
	if (id < 0 || id >= EMOTE_COUNT || id != floor(id))
		return;
	if (self.social_next_emote > time)
		return;
	self.social_next_emote = time + SOCIAL_EMOTE_DELAY;

	text = strcat("^xF84", Emote_Text(id, self.loginname)); // emote orange, like /e (cl_chat.qc)

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		if (vlen(e.origin - self.origin) > SOCIAL_EMOTE_DIST)
			continue;
		Social_Notify(e, text);
	}
	Emote_Start(id); // the clip (sv_items.qc)
};

// =========================================================
// PARTY (2026-12-15): WoW-style groups of up to PARTY_MAX
// =========================================================
//
// The registry is chr/parties.pty, shared by every map node of the cluster
// like the guild file: every change reloads it, changes it and writes it
// back in the same frame (REV-checked, atomic), then broadcasts "tr_psync"
// so the other nodes reload and resend their players' party frames. That
// is what lets a party survive map transfers and span maps: membership and
// leadership live in the file, not on one node. Logout-to-select /
// /party leave removes you at once (leader passes, a party of one
// disbands); a disconnect is deferred to the arrival check below, and a
// fresh login keeps an entry left by a crash or a transfer-reconnect,
// so leaving a dungeon never kicks a member or the leader. A map
// transfer is NOT
// a disconnect for this purpose, even though the old node drops the
// client (ClientDisconnect) once the new node accepts them: the
// cluster_transferring flag (SetTransferParms, sv_player.qc) exempts the
// removal, and a deferred check reaps the entry only if the player never
// actually arrives on the other node (Party_TransferCheck).
//
//   REV=12
//   NEXTID=34
//   [PARTY]
//   ID=p33
//   LEADER=RenegadeC
//   MEMBER=RenegadeC
//   MEMBER=...
//
// Frames: Party_SendState sends CSQC_PARTY (throttled to 1s, only when the
// signature changed). Same-map members carry live health/mana; members on
// other nodes are greyed with their zone, from the "tr_pstate" cluster
// heartbeat each party member broadcasts every second. Sharing rules:
// quest kill credit for party members on the same map (sv_combat.qc),
// XP/gold split among party members within PARTY_SHARE_DIST of the kill
// with a small group bonus (sv_expsys.qc), friendly fire off (DoDamage).
// Loot is free-for-all, unchanged.

#define PARTY_FILE "chr/parties.pty"
#define PARTY_REGISTRY_MAX 64 // parties on the server at once
#define PARTY_MEMBER_SLOTS 320 // PARTY_REGISTRY_MAX * PARTY_MAX
#define PARTY_REMOTE_MAX 64 // cached other-node member states for frames

string party_reg_id[PARTY_REGISTRY_MAX]; // "" = free slot
string party_reg_leader[PARTY_REGISTRY_MAX];
float party_reg_used[PARTY_REGISTRY_MAX];
float party_reg_high;
float party_rev; // REV= of the party file as last loaded (-1 = refused load)
float party_nextid; // next party id number
float party_next_revcheck; // next periodic REV check (Party_Think): one cheap check per node per second, not a full reload per member

string pmem_name[PARTY_MEMBER_SLOTS]; // "" = free slot
float pmem_party[PARTY_MEMBER_SLOTS]; // registry index
float pmem_high;

// Other-node member state cache (tr_pstate heartbeat), for greyed frames
string prem_name[PARTY_REMOTE_MAX];
string prem_zone[PARTY_REMOTE_MAX];
float prem_level[PARTY_REMOTE_MAX];
float prem_hp[PARTY_REMOTE_MAX];
float prem_maxhp[PARTY_REMOTE_MAX];
float prem_mana[PARTY_REMOTE_MAX];
float prem_maxmana[PARTY_REMOTE_MAX];
float prem_time[PARTY_REMOTE_MAX]; // this node's time the heartbeat was received (transfer-arrival check)

float(entity a, entity b) Party_SameParty =
{
	if (!a || !b)
		return FALSE;
	if (a.classname != "player" || b.classname != "player")
		return FALSE;
	if (WG_Active()) // on a battlefield only the team counts (sv_wargames.qc)
		return WG_Allies(a, b);
	if (a.party_id == "" || b.party_id == "")
		return FALSE;
	return (a.party_id == b.party_id);
};

void() Party_ClearRegistry =
{
	float i;
	for (i = 0; i < PARTY_REGISTRY_MAX; i++)
	{
		party_reg_id[i] = "";
		party_reg_leader[i] = "";
		party_reg_used[i] = FALSE;
	}
	for (i = 0; i < PARTY_MEMBER_SLOTS; i++)
	{
		pmem_name[i] = "";
		pmem_party[i] = -1;
	}
	party_reg_high = 0;
	pmem_high = 0;
	party_rev = 0;
	party_nextid = 1;
};

float(string pid) Party_Find =
{
	float i;
	if (pid == "")
		return -1;
	for (i = 0; i < party_reg_high; i++)
	{
		if (!party_reg_used[i])
			continue;
		if (party_reg_id[i] == pid)
			return i;
	}
	return -1;
};

// Registry slot of a character's membership, -1 = not in a party
float(string pname) Party_MemberSlot =
{
	float i;
	if (pname == "")
		return -1;
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "")
			continue;
		if (Social_SameName(pmem_name[i], pname))
			return i;
	}
	return -1;
};

float(float idx) Party_Count =
{
	float i;
	float n = 0;
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "")
			continue;
		if (pmem_party[i] == idx)
			n = n + 1;
	}
	return n;
};

float() Party_ReadRev =
{
	float f;
	string line;
	f = fopen(PARTY_FILE, FILE_READ);
	if (f < 0)
		return -1;
	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (substring(line, 0, 4) == "REV=")
		{
			fclose(f);
			return stof(substring(line, 4, 999));
		}
		if (line == "[PARTY]")
		{
			fclose(f);
			return 0;
		}
	}
	fclose(f);
	return 0;
};

// Read the registry file into memory (the file is the master copy)
void() Party_Load =
{
	float f;
	string line;
	float g = -1;
	float sep;
	string key;
	string value;
	string loadfile = PARTY_FILE;
	float from_backup = FALSE;

	Party_ClearRegistry();

	float live = fopen(PARTY_FILE, FILE_READ);
	if (live >= 0)
	{
		fclose(live);
		if (!SaveFile_VerifyFileChecksum(PARTY_FILE))
		{
			if (SaveFile_VerifyFileChecksum(strcat(PARTY_FILE, ".bak")))
			{
				loadfile = strcat(PARTY_FILE, ".bak");
				from_backup = TRUE;
				print("^3Social: party file failed its checksum, loading the backup\n");
			}
			else
			{
				print("^1Social: party file and its backup failed their checksums, refusing to load\n");
				party_rev = -1; // Party_Save refuses to overwrite it
				return;
			}
		}
	}
	else
	{
		float bak = fopen(strcat(PARTY_FILE, ".bak"), FILE_READ);
		if (bak < 0)
			return; // no parties yet
		fclose(bak);
		if (SaveFile_VerifyFileChecksum(strcat(PARTY_FILE, ".bak")))
		{
			loadfile = strcat(PARTY_FILE, ".bak");
			from_backup = TRUE;
		}
		else
		{
			print("^1Social: no live party file and its backup failed its checksum, refusing to load\n");
			party_rev = -1;
			return;
		}
	}

	f = fopen(loadfile, FILE_READ);
	if (f < 0)
		return;

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (line == "")
			continue;
		if (substring(line, 0, 4) == "REV=")
		{
			party_rev = stof(substring(line, 4, 999));
			continue;
		}
		if (substring(line, 0, 7) == "NEXTID=")
		{
			party_nextid = stof(substring(line, 7, 999));
			if (party_nextid < 1)
				party_nextid = 1;
			continue;
		}
		if (line == "[PARTY]")
		{
			g = -1;
			if (party_reg_high < PARTY_REGISTRY_MAX)
			{
				g = party_reg_high;
				party_reg_high = party_reg_high + 1;
				party_reg_used[g] = TRUE;
			}
			continue;
		}
		if (g < 0)
			continue;
		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;
		key = substring(line, 0, sep);
		value = substring(line, sep + 1, strlen(line) - sep - 1);
		if (key == "ID")
			party_reg_id[g] = value;
		else if (key == "LEADER")
			party_reg_leader[g] = value;
		else if (key == "MEMBER")
		{
			if (value == "")
				continue;
			if (Party_MemberSlot(value) >= 0)
				continue; // a character is in at most one party: keep the first
			if (Party_Count(g) >= PARTY_MAX)
				continue;
			if (pmem_high >= PARTY_MEMBER_SLOTS)
				continue;
			pmem_name[pmem_high] = value;
			pmem_party[pmem_high] = g;
			pmem_high = pmem_high + 1;
		}
	}
	fclose(f);

	// Drop parties with no id, no leader or fewer than two members: a party
	// of one is not a party (it disbands when it shrinks to one)
	float i;
	float m;
	for (i = 0; i < party_reg_high; i++)
	{
		if (!party_reg_used[i])
			continue;
		if (party_reg_id[i] != "")
		{
			if (party_reg_leader[i] != "")
			{
				if (Party_Count(i) >= 2)
					continue;
			}
		}
		party_reg_used[i] = FALSE;
		party_reg_id[i] = "";
		party_reg_leader[i] = "";
		for (m = 0; m < pmem_high; m++)
		{
			if (pmem_party[m] == i)
			{
				pmem_name[m] = "";
				pmem_party[m] = -1;
			}
		}
	}

	if (from_backup)
	{
		float live_rev = Party_ReadRev();
		party_rev = (live_rev < 0) ? 0 : live_rev;
		// written back by the next Party_Save; frames work from memory now
	}
};

// Periodic freshness check (Party_Think): reload only when the file's REV
// moved. Cross-node changes already arrive via tr_psync, so this is the
// fallback for a missed sync; a full Party_Load re-reads and re-checksums
// the whole file, which every member was doing every second. A refused
// load (party_rev -1) never matches, so recovery retries exactly as before.
void() Party_LoadIfChanged =
{
	float rev = Party_ReadRev();
	if (rev < 0)
	{
		// No file: nothing to load, unless a registry is in memory and
		// the file vanished under it - then clear it like a full load did
		if (party_reg_high > 0)
			Party_Load();
		return;
	}
	if (rev != party_rev)
		Party_Load();
};

// Write the registry atomically with a REV check (same pattern as Guild_Save)
float() Party_Save =
{
	float f;
	float i;
	float m;
	float newrev = party_rev + 1;
	string tmp = SaveFile_TempName(PARTY_FILE);

	if (party_rev < 0)
		return FALSE; // refused load: never overwrite the corrupt file

	f = fopen(tmp, FILE_WRITE);
	if (f < 0)
	{
		print("^1Social: can't write ", PARTY_FILE, "\n");
		return FALSE;
	}
	fputs(f, sprintf("REV=%g\n", newrev));
	fputs(f, sprintf("NEXTID=%g\n", party_nextid));
	for (i = 0; i < party_reg_high; i++)
	{
		if (!party_reg_used[i])
			continue;
		fputs(f, "[PARTY]\n");
		fputs(f, "ID=", party_reg_id[i], "\n");
		fputs(f, "LEADER=", party_reg_leader[i], "\n");
		for (m = 0; m < pmem_high; m++)
		{
			if (pmem_name[m] == "")
				continue;
			if (pmem_party[m] != i)
				continue;
			fputs(f, "MEMBER=", pmem_name[m], "\n");
		}
		fputs(f, "\n");
	}
	fclose(f);

	float rev = Party_ReadRev();
	if (rev >= 0)
	{
		if (rev != party_rev)
		{
			fremove(tmp);
			print("^1Social: party file changed on another node, not overwriting\n");
			return FALSE;
		}
	}
	if (!SaveFile_CommitFile(PARTY_FILE))
	{
		fremove(tmp);
		print("^1Social: can't write ", PARTY_FILE, "\n");
		return FALSE;
	}
	party_rev = newrev;
	return TRUE;
};

// One member's frame data: local entity if on this node, else the remote cache
entity(string pname) Party_LocalMember =
{
	return Social_FindPlayer(pname);
};

// TRUE only when every member of p's party in the registry is positively
// found logged in on this node (and still in that party). Anything unknown
// - no registry entry, a member not found here, a stale party_id - is
// FALSE, so callers suppressing a cluster send on this fail safe towards
// sending. A member who transferred away stays in the registry and is not
// found here, so that reads FALSE too.
float(entity p) Party_AllLocal =
{
	float idx;
	float i;
	float n = 0;
	entity e;

	if (p.party_id == "")
		return FALSE;
	idx = Party_Find(p.party_id);
	if (idx < 0)
		return FALSE;
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "")
			continue;
		if (pmem_party[i] != idx)
			continue;
		e = Social_FindPlayer(pmem_name[i]);
		if (!e)
			return FALSE;
		if (e.party_id != p.party_id)
			return FALSE;
		n = n + 1;
	}
	return (n > 0);
};

float(string pname) Party_RemoteSlot =
{
	float i;
	for (i = 0; i < PARTY_REMOTE_MAX; i++)
	{
		if (prem_name[i] == "")
			continue;
		if (Social_SameName(prem_name[i], pname))
			return i;
	}
	return -1;
};

// Refresh a remote member's heartbeat time (creating the cache slot if
// needed): tr_pres/tr_online arrival evidence for Party_TransferCheck.
void(string pname) Party_RemoteTouch =
{
	float r;
	float i;

	r = Party_RemoteSlot(pname);
	if (r < 0)
	{
		for (i = 0; i < PARTY_REMOTE_MAX; i++)
		{
			if (prem_name[i] == "")
			{
				r = i;
				break;
			}
		}
	}
	if (r < 0)
		return;
	prem_name[r] = pname;
	prem_time[r] = time;
};

// Send one player their party frames (CSQC_PARTY). Throttled by the caller;
// unchanged state is not resent unless force.
void(entity p, float force) Party_SendState =
{
	float slot;
	float idx;
	float i;
	float n;
	entity e;
	string sig;
	string leader;

	if (!Net_IsClient(p))
		return;

	slot = Party_MemberSlot(p.loginname);
	if (slot < 0)
	{
		if (!force && p.party_last_sig == "none")
			return;
		p.party_last_sig = "none";
		p.party_id = "";
		p.party_leader = FALSE;
		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_PARTY);
		WriteByte(MSG_MULTICAST, 0);
		WriteString(MSG_MULTICAST, "");
		multicast('0 0 0', MULTICAST_ONE_R);
		return;
	}

	idx = pmem_party[slot];
	leader = party_reg_leader[idx];
	p.party_id = party_reg_id[idx];
	p.party_leader = Social_SameName(leader, p.loginname);

	// Signature first, so unchanged frames cost no packet
	sig = strcat(party_reg_id[idx], ":", leader);
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "")
			continue;
		if (pmem_party[i] != idx)
			continue;
		e = Party_LocalMember(pmem_name[i]);
		if (e)
		{
			sig = strcat(sig, sprintf(":%s,%g,%g,%g,%g,%g,", pmem_name[i], e.level, ceil(e.health), e.max_health, ceil(e.mana), e.max_mana));
			sig = strcat(sig, e.zonename, ",", ftos(vlen(e.origin - p.origin) <= PARTY_SHARE_DIST));
			// Overworld map position, rounded to 128u in the signature (cook
			// pass B: was 512u, so a member could cross half a map cell before
			// the dot moved). Party_Think still caps sends at once a second,
			// so a moving member costs no more packets than before; the dot
			// is now accurate to ~128u plus one second of travel.
			sig = strcat(sig, sprintf(",%g,%g", floor(e.origin_x / 128), floor(e.origin_y / 128)));
		}
		else
		{
			float r = Party_RemoteSlot(pmem_name[i]);
			if (r >= 0)
			{
				sig = strcat(sig, sprintf(":%s,r,%g,%g,%g,%g,%g,", pmem_name[i], prem_level[r], prem_hp[r], prem_maxhp[r], prem_mana[r], prem_maxmana[r]));
				sig = strcat(sig, prem_zone[r]);
			}
			else
				sig = strcat(sig, ":", pmem_name[i], ",?");
		}
	}
	if (!force && sig == p.party_last_sig)
		return;
	p.party_last_sig = sig;

	n = Party_Count(idx);
	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_PARTY);
	WriteByte(MSG_MULTICAST, n);
	WriteString(MSG_MULTICAST, leader);
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "")
			continue;
		if (pmem_party[i] != idx)
			continue;
		e = Party_LocalMember(pmem_name[i]);
		WriteString(MSG_MULTICAST, pmem_name[i]);
		WriteByte(MSG_MULTICAST, Social_SameName(leader, pmem_name[i]));
		if (e)
		{
			WriteByte(MSG_MULTICAST, TRUE); // same map
			WriteByte(MSG_MULTICAST, vlen(e.origin - p.origin) <= PARTY_SHARE_DIST);
			WriteShort(MSG_MULTICAST, e.level);
			WriteFloat(MSG_MULTICAST, ceil(e.health));
			WriteFloat(MSG_MULTICAST, e.max_health);
			WriteFloat(MSG_MULTICAST, ceil(e.mana));
			WriteFloat(MSG_MULTICAST, e.max_mana);
			WriteString(MSG_MULTICAST, e.zonename);
			WriteFloat(MSG_MULTICAST, e.origin_x); // world map dot, any distance
			WriteFloat(MSG_MULTICAST, e.origin_y); // (entity netcull is only 2500)
		}
		else
		{
			float r = Party_RemoteSlot(pmem_name[i]);
			WriteByte(MSG_MULTICAST, FALSE); // other map: greyed, zone shown
			WriteByte(MSG_MULTICAST, FALSE);
			if (r >= 0)
			{
				WriteShort(MSG_MULTICAST, prem_level[r]);
				WriteFloat(MSG_MULTICAST, prem_hp[r]);
				WriteFloat(MSG_MULTICAST, prem_maxhp[r]);
				WriteFloat(MSG_MULTICAST, prem_mana[r]);
				WriteFloat(MSG_MULTICAST, prem_maxmana[r]);
				WriteString(MSG_MULTICAST, prem_zone[r]);
				WriteFloat(MSG_MULTICAST, 0); // other map: no overworld dot,
				WriteFloat(MSG_MULTICAST, 0); // zone name in the frame instead
			}
			else
			{
				WriteShort(MSG_MULTICAST, 0);
				WriteFloat(MSG_MULTICAST, -1);
				WriteFloat(MSG_MULTICAST, 0);
				WriteFloat(MSG_MULTICAST, -1);
				WriteFloat(MSG_MULTICAST, 0);
				WriteString(MSG_MULTICAST, "");
				WriteFloat(MSG_MULTICAST, 0);
				WriteFloat(MSG_MULTICAST, 0);
			}
		}
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Refresh every local player's party fields + frames from the registry in memory
void() Party_RefreshLocal =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		Party_SendState(e, FALSE);
	}
};

// Save + tell the other nodes + refresh local frames. FALSE = lost a race,
// registry reloaded; the caller tells the player to try again.
float() Party_Commit =
{
	if (!Party_Save())
	{
		Party_Load();
		Party_RefreshLocal();
		return FALSE;
	}
	clusterevent("", Social_NodeToken(), "tr_psync", "");
	Party_RefreshLocal();
	return TRUE;
};

// A line for every member of a party, all map nodes (local now, cluster for the rest)
void(string pid, string text) Party_NotifyMembers =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		if (e.party_id != pid)
			continue;
		Social_Notify(e, text);
	}
	clusterevent("", Social_NodeToken(), "tr_pnote", strcat(pid, ":", text));
};

void(entity p, string inviter) Party_SendInvite =
{
	if (!Net_IsClient(p))
		return;
	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_PARTY_INVITE);
	WriteString(MSG_MULTICAST, inviter);
	multicast('0 0 0', MULTICAST_ONE_R);
};

void(entity p) Party_ClearInvite =
{
	p.pinvite_from = "";
	p.pinvite_party = "";
	p.pinvite_expire = 0;
	Party_SendInvite(p, "");
};

// Remove a character from their party in the loaded registry. Leadership
// passes to the next member; a party left with one member disbands.
// Returns the party id they were in ("" = they were not in one). The caller
// commits and notifies. member_names_out is not a thing in QC, so callers
// that must message the old roster capture it before calling this.
string(string pname) Party_RemoveName =
{
	float slot = Party_MemberSlot(pname);
	float idx;
	string pid;
	float i;

	if (slot < 0)
		return "";
	idx = pmem_party[slot];
	pid = party_reg_id[idx];
	pmem_name[slot] = "";
	pmem_party[slot] = -1;

	if (Party_Count(idx) <= 1)
	{
		// Disband: free the last member too
		for (i = 0; i < pmem_high; i++)
		{
			if (pmem_party[i] == idx)
			{
				pmem_name[i] = "";
				pmem_party[i] = -1;
			}
		}
		party_reg_used[idx] = FALSE;
		party_reg_id[idx] = "";
		party_reg_leader[idx] = "";
		return pid;
	}

	if (Social_SameName(party_reg_leader[idx], pname))
	{
		// Leadership passes to the next member in join order
		for (i = 0; i < pmem_high; i++)
		{
			if (pmem_name[i] == "")
				continue;
			if (pmem_party[i] != idx)
				continue;
			party_reg_leader[idx] = pmem_name[i];
			break;
		}
	}
	return pid;
};

// Names of a party's members in the loaded registry, ":" joined (for notices
// after a removal/disband, when the roster is already gone from memory)
string(float idx) Party_RosterNames =
{
	string out = "";
	float i;
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "")
			continue;
		if (pmem_party[i] != idx)
			continue;
		if (out == "")
			out = pmem_name[i];
		else
			out = strcat(out, ":", pmem_name[i]);
	}
	return out;
};

void(string names, string text) Party_NotifyNames =
{
	float i;
	float n = tokenizebyseparator(names, ":");
	string list[PARTY_MAX];
	if (n > PARTY_MAX)
		n = PARTY_MAX;
	for (i = 0; i < n; i++)
		list[i] = argv(i);
	for (i = 0; i < n; i++)
		Social_NotifyName(list[i], text);
};

// Create a party led by leadername in the loaded registry. Registry index or -1.
float(string leadername) Party_Create =
{
	float idx = -1;
	float i;
	for (i = 0; i < party_reg_high; i++)
	{
		if (!party_reg_used[i])
		{
			idx = i;
			break;
		}
	}
	if (idx < 0)
	{
		if (party_reg_high >= PARTY_REGISTRY_MAX)
			return -1;
		idx = party_reg_high;
		party_reg_high = party_reg_high + 1;
	}
	if (pmem_high >= PARTY_MEMBER_SLOTS)
		return -1;
	party_reg_used[idx] = TRUE;
	party_reg_id[idx] = sprintf("p%g", party_nextid);
	party_nextid = party_nextid + 1;
	party_reg_leader[idx] = leadername;
	pmem_name[pmem_high] = leadername;
	pmem_party[pmem_high] = idx;
	pmem_high = pmem_high + 1;
	return idx;
};

float(float idx, string pname) Party_AddMember =
{
	if (Party_Count(idx) >= PARTY_MAX)
		return FALSE;
	if (pmem_high >= PARTY_MEMBER_SLOTS)
		return FALSE;
	pmem_name[pmem_high] = pname;
	pmem_party[pmem_high] = idx;
	pmem_high = pmem_high + 1;
	return TRUE;
};

// The invitation lands on the invitee (this node). TRUE = shown.
float(entity target, string inviter, string pid) Party_ReceiveInvite =
{
	if (target.pinvite_from != "")
	{
		if (target.pinvite_expire >= time)
			return FALSE;
	}
	target.pinvite_from = inviter;
	target.pinvite_party = pid;
	target.pinvite_expire = time + PARTY_INVITE_TIME;
	Party_SendInvite(target, inviter);
	Social_Notify(target, sprintf("^5%s ^7invites you to join their party.", inviter));
	return TRUE;
};

void(string who) CSEv_PartyInvite_s =
{
	entity e;
	float slot;
	float idx;
	string pid = "";

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;
	who = strtrim(who);
	if (who == "" || strlen(who) > CHARNAME_MAX || !CharName_IsSafe(who))
		return;
	if (Social_SameName(who, self.loginname))
	{
		Social_Notify(self, "^1You can't invite yourself to a party.");
		return;
	}

	Party_Load();
	slot = Party_MemberSlot(self.loginname);
	if (slot >= 0)
	{
		idx = pmem_party[slot];
		if (!Social_SameName(party_reg_leader[idx], self.loginname))
		{
			Social_Notify(self, "^3Only the party leader can invite players.");
			return;
		}
		if (Party_Count(idx) >= PARTY_MAX)
		{
			Social_Notify(self, "^3Your party is full.");
			return;
		}
		pid = party_reg_id[idx];
	}
	if (Party_MemberSlot(who) >= 0)
	{
		Social_Notify(self, sprintf("^3%s is already in a party.", who));
		return;
	}

	e = Social_FindPlayer(who);
	if (e)
	{
		if (!Party_ReceiveInvite(e, self.loginname, pid))
		{
			Social_Notify(self, sprintf("^3%s already has a party invitation pending.", e.loginname));
			return;
		}
		Social_Notify(self, sprintf("^7Party invitation sent to ^5%s^7.", e.loginname));
		return;
	}

	// Maybe on another map node: that node answers with "tr_pinvres"
	self.pinvite_wait_name = who;
	self.pinvite_wait_time = time + SOCIAL_INVITE_WAIT;
	clusterevent("", self.loginname, "tr_pinvite", strcat(who, ":", pid));
};

void(float accept) CSEv_PartyAnswer_f =
{
	string inviter;
	string pid;
	float idx;
	float slot;
	string roster;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	inviter = self.pinvite_from;
	pid = self.pinvite_party;
	if (inviter == "" || self.pinvite_expire < time)
	{
		Party_ClearInvite(self);
		return;
	}
	Party_ClearInvite(self);

	if (!accept)
	{
		Social_Notify(self, sprintf("^7You declined ^5%s^7's party invitation.", inviter));
		Social_NotifyName(inviter, sprintf("^5%s ^7declines your party invitation.", self.loginname));
		return;
	}

	Party_Load();
	if (Party_MemberSlot(self.loginname) >= 0)
	{
		Social_Notify(self, "^3You are already in a party.");
		Social_NotifyName(inviter, sprintf("^3%s could not join your party.", self.loginname));
		return;
	}

	if (pid != "")
	{
		idx = Party_Find(pid);
		if (idx < 0)
		{
			Social_Notify(self, "^3That party no longer exists.");
			return;
		}
		if (!Social_SameName(party_reg_leader[idx], inviter))
		{
			Social_Notify(self, "^3That party's leader has changed.");
			return;
		}
	}
	else
	{
		// A new party with the inviter as leader, unless they formed one since
		slot = Party_MemberSlot(inviter);
		if (slot >= 0)
		{
			idx = pmem_party[slot];
			if (!Social_SameName(party_reg_leader[idx], inviter))
			{
				Social_Notify(self, sprintf("^3%s is no longer a party leader.", inviter));
				return;
			}
		}
		else
		{
			idx = Party_Create(inviter);
			if (idx < 0)
			{
				Social_Notify(self, "^3The party could not be formed. Try again.");
				return;
			}
		}
	}

	if (Party_Count(idx) >= PARTY_MAX)
	{
		Social_Notify(self, "^3That party is full.");
		Social_NotifyName(inviter, sprintf("^3%s could not join your party, it is full.", self.loginname));
		return;
	}
	if (!Party_AddMember(idx, self.loginname))
	{
		Social_Notify(self, "^3The party could not be formed. Try again.");
		return;
	}
	roster = Party_RosterNames(idx);
	if (!Party_Commit())
	{
		Social_Notify(self, "^3The party changed on another map. Try again.");
		return;
	}
	Party_NotifyNames(roster, sprintf("^5%s ^7has joined the party.", self.loginname));
};

void() CSEv_PartyLeave =
{
	float slot;
	float idx;
	string roster;
	string pid;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	Party_Load();
	slot = Party_MemberSlot(self.loginname);
	if (slot < 0)
	{
		Social_Notify(self, "^3You are not in a party.");
		return;
	}
	idx = pmem_party[slot];
	roster = Party_RosterNames(idx);
	pid = Party_RemoveName(self.loginname);
	if (!Party_Commit())
	{
		Social_Notify(self, "^3The party changed on another map. Try again.");
		return;
	}
	Party_NotifyNames(roster, sprintf("^5%s ^7has left the party.", self.loginname));
};

void(string who) CSEv_PartyKick_s =
{
	float slot;
	float idx;
	string roster;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;
	who = strtrim(who);
	if (who == "" || strlen(who) > CHARNAME_MAX || !CharName_IsSafe(who))
		return;
	if (Social_SameName(who, self.loginname))
	{
		Social_Notify(self, "^3Use Leave Party to leave your own party.");
		return;
	}

	Party_Load();
	slot = Party_MemberSlot(self.loginname);
	if (slot < 0)
	{
		Social_Notify(self, "^3You are not in a party.");
		return;
	}
	idx = pmem_party[slot];
	if (!Social_SameName(party_reg_leader[idx], self.loginname))
	{
		Social_Notify(self, "^3Only the party leader can remove players.");
		return;
	}
	slot = Party_MemberSlot(who);
	if (slot < 0 || pmem_party[slot] != idx)
	{
		Social_Notify(self, sprintf("^3%s is not in your party.", who));
		return;
	}
	roster = Party_RosterNames(idx);
	Party_RemoveName(who);
	if (!Party_Commit())
	{
		Social_Notify(self, "^3The party changed on another map. Try again.");
		return;
	}
	Party_NotifyNames(roster, sprintf("^5%s ^7has been removed from the party.", who));
};

void(string who) CSEv_PartyPromote_s =
{
	float slot;
	float idx;
	string roster;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;
	who = strtrim(who);
	if (who == "" || strlen(who) > CHARNAME_MAX || !CharName_IsSafe(who))
		return;

	Party_Load();
	slot = Party_MemberSlot(self.loginname);
	if (slot < 0)
	{
		Social_Notify(self, "^3You are not in a party.");
		return;
	}
	idx = pmem_party[slot];
	if (!Social_SameName(party_reg_leader[idx], self.loginname))
	{
		Social_Notify(self, "^3Only the party leader can promote a new leader.");
		return;
	}
	slot = Party_MemberSlot(who);
	if (slot < 0 || pmem_party[slot] != idx)
	{
		Social_Notify(self, sprintf("^3%s is not in your party.", who));
		return;
	}
	party_reg_leader[idx] = pmem_name[slot];
	roster = Party_RosterNames(idx);
	if (!Party_Commit())
	{
		Social_Notify(self, "^3The party changed on another map. Try again.");
		return;
	}
	Party_NotifyNames(roster, sprintf("^5%s ^7is now the party leader.", who));
};

void() CSEv_PartyDisband =
{
	float slot;
	float idx;
	string roster;
	float i;

	if (!Social_CanAct(self))
		return;
	if (!Social_FloodOk(self))
		return;

	Party_Load();
	slot = Party_MemberSlot(self.loginname);
	if (slot < 0)
	{
		Social_Notify(self, "^3You are not in a party.");
		return;
	}
	idx = pmem_party[slot];
	if (!Social_SameName(party_reg_leader[idx], self.loginname))
	{
		Social_Notify(self, "^3Only the party leader can disband the party.");
		return;
	}
	roster = Party_RosterNames(idx);
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_party[i] == idx)
		{
			pmem_name[i] = "";
			pmem_party[i] = -1;
		}
	}
	party_reg_used[idx] = FALSE;
	party_reg_id[idx] = "";
	party_reg_leader[idx] = "";
	if (!Party_Commit())
	{
		Social_Notify(self, "^3The party changed on another map. Try again.");
		return;
	}
	Party_NotifyNames(roster, "^3Your party has been disbanded.");
};

// Party chat: local members now, other nodes through the cluster
void(entity p, string text) Party_Chat =
{
	entity e;
	if (p.party_id == "")
	{
		Social_Notify(p, "^xFF0You are not in a party.");
		return;
	}
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		if (e.party_id != p.party_id)
			continue;
		Chat_Send(e, Chat_TypeFrom(p, CHATTYPE_PARTY), p.loginname, text, world);
	}
	// Whole party on this node: nobody on another node can receive it, so
	// skip the cluster broadcast. The REV check first closes the window
	// where a member joined on another node and tr_psync is still in
	// flight (the file is written before the sync is sent).
	Party_LoadIfChanged();
	if (!Party_AllLocal(p))
		clusterevent("", p.loginname, "tr_pchat", strcat(p.party_id, ":", text));
	print(strcat("[Party] ", p.loginname, ": ", text, "\n"));
};

// "/party ..." typed in chat (sv_chat.qc intercepts before channel dispatch)
float(entity p, string text) Party_HandleChatCommand =
{
	string low = strtolower(text);
	string rest;
	float sp;

	if (low != "/party")
	{
		if (substring(low, 0, 7) != "/party ")
			return FALSE;
	}
	rest = strtrim(substring(text, 6, strlen(text) - 6));
	low = strtolower(rest);
	sp = strstrofs(low, " ", 0);

	// Run the handler as the player: the CSEv handlers read self
	entity oldself = self;
	self = p;
	if (low == "" || low == "help")
	{
		Social_Notify(p, "^xFF0Party: /party invite <name>, /party kick <name>, /party promote <name>");
		Social_Notify(p, "^xFF0/party leave, /party disband. Chat with /p <message>.");
	}
	else if (low == "leave")
		CSEv_PartyLeave();
	else if (low == "disband")
		CSEv_PartyDisband();
	else if (substring(low, 0, 7) == "invite ")
		CSEv_PartyInvite_s(strtrim(substring(rest, 7, strlen(rest) - 7)));
	else if (substring(low, 0, 5) == "kick ")
		CSEv_PartyKick_s(strtrim(substring(rest, 5, strlen(rest) - 5)));
	else if (substring(low, 0, 8) == "promote ")
		CSEv_PartyPromote_s(strtrim(substring(rest, 8, strlen(rest) - 8)));
	else
		Social_Notify(p, "^xFF0Usage: /party invite|kick|promote <name>, /party leave, /party disband");
	self = oldself;
	return TRUE;
};

// Heartbeat for other nodes' frames: name is the cluster "from". Sent on
// change, plus a 5s keepalive: the receiving node's prem_time is the
// transfer-arrival evidence (Party_TransferCheck wants it under 10s old),
// so an unchanged member still proves liveness, just not every second.
// When the whole party is on this node the change sends are suppressed
// (no other node has a member whose frames could use them), but the 5s
// keepalive still goes out: a node a member transferred from may be
// running Party_TransferCheck and needs prem_time under 10s old.
void(entity p) Party_BroadcastState =
{
	string info;
	if (p.party_id == "")
		return;
	info = sprintf("%s:%g:%g:%g:%g:%g:%s", p.party_id, p.level, ceil(p.health), p.max_health, ceil(p.mana), p.max_mana, p.zonename);
	if (info == p.party_bcast_sig)
		if (time - p.party_bcast_time < 5)
			return;
	if (time - p.party_bcast_time < 5)
	{
		// A change inside the keepalive window: only other nodes care,
		// and only if a member is actually on one. The registry is at
		// most a second stale here (Party_Think's REV check runs just
		// before this), and a member who left is still in it but not
		// found locally, so Party_AllLocal fails safe towards sending.
		// Remember the signature so the keepalive below sends the
		// current state when it falls due, not a stale one.
		if (Party_AllLocal(p))
		{
			p.party_bcast_sig = info;
			return;
		}
	}
	p.party_bcast_sig = info;
	p.party_bcast_time = time;
	clusterevent("", p.loginname, "tr_pstate", info);
};

// Character loaded (Social_PlayerLoaded). Membership is kept on BOTH a
// map transfer (fresh FALSE) and a fresh login: a normal logout removes
// you immediately (Party_PlayerLeft), so an entry still present at login
// means a crash, a server restart, or a transfer whose arrival was
// treated as a fresh login (reconnect during the load) - all cases where
// kicking the member (the leader included) is the bug Jeremy reported
// leaving the mines. Ghost entries are reaped by Party_TransferCheck on
// the node they left, not here.
void(entity p, float fresh) Party_PlayerLoaded =
{

	p.pinvite_from = "";
	p.pinvite_party = "";
	p.pinvite_expire = 0;
	p.pinvite_wait_name = "";
	p.party_last_sig = "";
	p.party_bcast_sig = ""; // force the arrival heartbeat below, whatever the slot held before
	p.party_bcast_time = 0;
	p.party_next_update = 0;
	p.cluster_transferring = FALSE; // arrived (or fresh login): no transfer pending on this node

	Party_Load();
	Party_SendState(p, TRUE);
	Party_BroadcastState(p);
	// Other local members' frames now show this player same-map again
	Party_RefreshLocal();
};

// Deferred arrival check for a member who left this node by map transfer
// (or by a disconnect that may have been one - see Party_PlayerLeft).
// The membership is kept (below), so if the transfer never completes -
// client quit/crashed mid-transfer, destination died - the entry would be
// a ghost. This thinker fires PARTY_TRANSFER_GRACE after the old node
// dropped them: a member who arrived is heartbeating tr_pstate from the
// new node (or is back on this node). A single stale heartbeat is NOT
// proof they never arrived (slow load, missed cluster event, heartbeat
// suppression while the party was all-local on the destination), so a
// stale check pings the cluster (tr_ping -> tr_pres refreshes prem_time)
// and retries; only PARTY_TRANSFER_RETRIES unanswered checks remove
// them, like a disconnect. self.netname = character, self.party_id =
// party at leaving, self.health = retries used.
#define PARTY_TRANSFER_GRACE 30 // seconds to arrive + load on the new node
#define PARTY_TRANSFER_RETRIES 6 // extra 10s ping/recheck rounds before reaping
void() Party_TransferCheck =
{
	float slot;
	float idx;
	float r;
	string roster;
	entity e;

	Party_Load();
	slot = Party_MemberSlot(self.netname);
	if (slot >= 0)
	{
		idx = pmem_party[slot];
		if (party_reg_id[idx] == self.party_id)
		{
			e = Social_FindPlayer(self.netname);
			if (e)
			{
				if (e.party_id == self.party_id)
				{
					remove(self); // back on this node, still in the party
					return;
				}
			}
			r = Party_RemoteSlot(self.netname);
			if (r >= 0)
			{
				if (time - prem_time[r] < 15)
				{
					remove(self); // heartbeating from another node: arrived
					return;
				}
			}
			if (self.health < PARTY_TRANSFER_RETRIES)
			{
				self.health = self.health + 1;
				clusterevent("", Social_NodeToken(), "tr_ping", self.netname);
				self.nextthink = time + 10;
				return;
			}
			roster = Party_RosterNames(idx);
			Party_RemoveName(self.netname);
			if (Party_Commit())
				Party_NotifyNames(roster, sprintf("^5%s ^7has left the party.", self.netname));
		}
	}
	remove(self);
};

// Leaving this node (Social_PlayerLeft): disconnect, logout-to-select, or
// a cluster map transfer. A transfer DOES reach here - the engine drops
// the client on the old node once the new node accepts them, running
// ClientDisconnect - so it must be told apart from leaving for good, or
// every transfer removes the member and a party of two disbands. The
// cluster_transferring flag is set by SetTransferParms before the player
// leaves; the clustertransfer() query is the belt to its braces (it
// returns the destination while a transfer is in flight, null otherwise).
// A transferring member keeps their membership and leadership; the
// deferred check above reaps it only if they never arrive. defer (a
// plain ClientDisconnect, not logout-to-select) gets the same deferred
// treatment even when neither the flag nor the query fired: a transfer
// whose detection missed must not kick the member, and a genuine quit
// is reaped by the same check once the pings go unanswered. The cost
// is a quit member's frame lingering ~90s; logout-to-select and
// /party leave still remove immediately.
void(entity p, float defer) Party_PlayerLeft =
{
	float slot;
	float idx;
	string roster;
	string pname = p.loginname;
	float transferring = p.cluster_transferring;
	string dest;

	if (!transferring)
	{
		dest = clustertransfer(p);
		if (dest != __NULL__)
			if (dest != "")
				transferring = TRUE;
	}

	if (pname != "")
	{
		if (p.pinvite_from != "")
			Social_NotifyName(p.pinvite_from, sprintf("^3Your party invitation to ^5%s ^7was withdrawn.", pname));
		if (!transferring)
		{
			// Withdraw invites this player sent: accepting a solo invite
			// after the inviter logs out created a ghost-led party.
			entity q;
			for (q = world; (q = find(q, classname, "player")); )
			{
				if (q == p)
					continue;
				if (!Social_SameName(q.pinvite_from, pname))
					continue;
				Party_ClearInvite(q);
				Social_Notify(q, sprintf("^3%s logged out; their party invitation was withdrawn.", pname));
			}
			clusterevent("", pname, "tr_pinvwd", "");
		}
		Party_Load();
		slot = Party_MemberSlot(pname);
		if (slot >= 0)
		{
			idx = pmem_party[slot];
			if (transferring || defer)
			{
				entity check = spawn();
				check.classname = "party_transfer_check";
				check.netname = pname;
				check.party_id = party_reg_id[idx];
				check.think = Party_TransferCheck;
				check.nextthink = time + PARTY_TRANSFER_GRACE;
			}
			else
			{
				roster = Party_RosterNames(idx);
				Party_RemoveName(pname);
				if (Party_Commit())
					Party_NotifyNames(roster, sprintf("^5%s ^7has left the party.", pname));
			}
		}
	}
	p.cluster_transferring = FALSE; // decided: the next occupant of this slot starts clean
	p.party_id = "";
	p.party_leader = FALSE;
	p.pinvite_from = "";
	p.pinvite_party = "";
	p.pinvite_expire = 0;
	p.pinvite_wait_name = "";
	p.party_last_sig = "";
	p.party_bcast_sig = "";
	p.party_bcast_time = 0;
};

// Name-reuse / deleted character: no party entry may carry over
void(string pname) Party_PurgeName =
{
	Party_Load();
	if (Party_MemberSlot(pname) >= 0)
	{
		Party_RemoveName(pname);
		Party_Commit();
	}
};

// Every frame for logged in players (Social_Think)
void(entity p) Party_Think =
{
	// A transfer that aborted (destination refused / same node) leaves the
	// player here with the flag set; once its deadline passes and the
	// engine says no transfer is in flight, clear it so a later genuine
	// disconnect still removes them from the party instead of being
	// mistaken for a transfer. (The deadline, not the query alone, so a
	// query that only reports the destination once accepted can never
	// clear the flag mid-transfer.)
	if (p.cluster_transferring)
	{
		if (time > p.cluster_transferring)
		{
			string dest = clustertransfer(p);
			float inflight = FALSE;
			if (dest != __NULL__)
				if (dest != "")
					inflight = TRUE;
			if (!inflight)
				p.cluster_transferring = FALSE;
		}
	}
	if (p.pinvite_wait_name != "")
	{
		if (time > p.pinvite_wait_time)
		{
			Social_Notify(p, sprintf("^3%s is not online.", p.pinvite_wait_name));
			p.pinvite_wait_name = "";
		}
	}
	if (p.pinvite_from != "")
	{
		if (time > p.pinvite_expire)
		{
			Social_Notify(p, sprintf("^3The party invitation from ^5%s ^7has expired.", p.pinvite_from));
			Social_NotifyName(p.pinvite_from, sprintf("^3Your party invitation to ^5%s ^7has expired.", p.loginname));
			Party_ClearInvite(p);
		}
	}
	if (p.party_id != "")
	{
		if (time > p.party_next_update)
		{
			p.party_next_update = time + 1;
			// One REV check per node per second, whoever gets here first;
			// the full reload only happens when the registry actually moved
			if (time >= party_next_revcheck)
			{
				party_next_revcheck = time + 1;
				Party_LoadIfChanged();
			}
			Party_SendState(p, FALSE);
			Party_BroadcastState(p);
		}
	}
};

// Party cluster events (SV_ParseClusterEvent). TRUE = it was one of them.
float(string from, string cmd, string info) Party_ClusterEvent =
{
	entity e;
	string who;
	string pid;
	string text;
	float r;
	float i;
	float lvl;
	float hp;
	float maxhp;
	float mana;
	float maxmana;
	string zone;
	float changed;

	// The registry changed on another node: reload + refresh local frames.
	// LoadIfChanged: a duplicate sync (or one the periodic REV check already
	// picked up) skips the full re-read + checksum; REV moved still reloads.
	if (cmd == "tr_psync")
	{
		if (from == Social_NodeToken())
			return TRUE;
		Party_LoadIfChanged();
		Party_RefreshLocal();
		return TRUE;
	}

	// A line for every member of a party. info = partyid:text
	if (cmd == "tr_pnote")
	{
		if (from == Social_NodeToken())
			return TRUE;
		pid = Social_Part(info, 0);
		text = Social_Rest(info, 1);
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			if (e.party_id != pid)
				continue;
			Social_Notify(e, text);
		}
		return TRUE;
	}

	// Party chat from another node. from = sender, info = partyid:text
	if (cmd == "tr_pchat")
	{
		if (Social_FindPlayer(from))
			return TRUE; // sent from this node: its members got it directly
		pid = Social_Part(info, 0);
		text = Social_Rest(info, 1);
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			if (e.party_id != pid)
				continue;
			Chat_Send(e, CHATTYPE_PARTY, from, text, world);
		}
		return TRUE;
	}

	// Member heartbeat from another node. from = member,
	// info = partyid:level:hp:maxhp:mana:maxmana:zone
	if (cmd == "tr_pstate")
	{
		if (Social_FindPlayer(from))
			return TRUE; // local member: frames read the entity directly
		r = Party_RemoteSlot(from);
		if (r < 0)
		{
			for (i = 0; i < PARTY_REMOTE_MAX; i++)
			{
				if (prem_name[i] == "")
				{
					r = i;
					break;
				}
			}
		}
		if (r < 0)
		{
			// Cache full: evict the stalest heartbeat instead of dropping
			// every new remote member forever (slots were never freed).
			r = 0;
			for (i = 1; i < PARTY_REMOTE_MAX; i++)
			{
				if (prem_time[i] < prem_time[r])
					r = i;
			}
			prem_name[r] = "";
		}
		lvl = stof(Social_Part(info, 1));
		hp = stof(Social_Part(info, 2));
		maxhp = stof(Social_Part(info, 3));
		mana = stof(Social_Part(info, 4));
		maxmana = stof(Social_Part(info, 5));
		zone = Social_Rest(info, 6);
		changed = FALSE;
		if (prem_name[r] == "")
			changed = TRUE;
		if (prem_level[r] != lvl)
			changed = TRUE;
		if (prem_hp[r] != hp)
			changed = TRUE;
		if (prem_maxhp[r] != maxhp)
			changed = TRUE;
		if (prem_mana[r] != mana)
			changed = TRUE;
		if (prem_maxmana[r] != maxmana)
			changed = TRUE;
		if (prem_zone[r] != zone)
			changed = TRUE;
		prem_name[r] = from;
		prem_level[r] = lvl;
		prem_hp[r] = hp;
		prem_maxhp[r] = maxhp;
		prem_mana[r] = mana;
		prem_maxmana[r] = maxmana;
		prem_zone[r] = zone;
		prem_time[r] = time; // arrival evidence for Party_TransferCheck
		if (!changed)
			return TRUE; // keepalive only: no reload, no frame refresh
		// Refresh local members of that party (signature check drops no-ops).
		// The heartbeat itself doesn't change the registry, so only reload
		// it when its REV actually moved (a membership change we missed).
		pid = Social_Part(info, 0);
		Party_LoadIfChanged();
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			if (e.party_id != pid)
				continue;
			Party_SendState(e, FALSE);
		}
		return TRUE;
	}

	// from invites a player of another node. info = invitee:partyid
	if (cmd == "tr_pinvite")
	{
		who = Social_Part(info, 0);
		pid = Social_Rest(info, 1);
		e = Social_FindPlayer(who);
		if (!e)
			return TRUE;
		if (Social_FindPlayer(from))
			return TRUE; // the inviter is here too, handled directly
		Party_Load();
		if (Party_MemberSlot(who) >= 0)
			text = sprintf("^3%s is already in a party.", e.loginname);
		else if (!Party_ReceiveInvite(e, from, pid))
			text = sprintf("^3%s already has a party invitation pending.", e.loginname);
		else
			text = sprintf("^7Party invitation sent to ^5%s^7.", e.loginname);
		clusterevent("", e.loginname, "tr_pinvres", strcat(from, ":", text));
		return TRUE;
	}

	// Inviter logged out on another node: withdraw their pending invite here.
	if (cmd == "tr_pinvwd")
	{
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!Social_SameName(e.pinvite_from, from))
				continue;
			Party_ClearInvite(e);
			Social_Notify(e, sprintf("^3%s logged out; their party invitation was withdrawn.", from));
		}
		return TRUE;
	}

	// Answer to tr_pinvite. info = inviter:text
	if (cmd == "tr_pinvres")
	{
		e = Social_FindPlayer(Social_Part(info, 0));
		if (!e)
			return TRUE;
		if (Social_SameName(e.pinvite_wait_name, from))
			e.pinvite_wait_name = "";
		Social_Notify(e, Social_Rest(info, 1));
		return TRUE;
	}

	return FALSE;
};

// =========================================================
// SOCIAL SCREEN
// =========================================================

// Everything the Social screen shows, fresh from the files
void(entity p) Social_SendAll =
{
	Friends_Send(p);
	Guild_Load(); // other nodes may have changed it
	Guild_ApplyToPlayer(p);
	Guild_SendInfo(p, TRUE);
	p.social_refresh_time = time + SOCIAL_REFRESH_TIME;

	if (p.ginvite_guild != "")
	{
		if (p.ginvite_expire >= time)
		{
			msg_entity = p;
			WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
			WriteByte(MSG_MULTICAST, CSQC_SOCIAL_INVITE);
			WriteString(MSG_MULTICAST, p.ginvite_guild);
			WriteString(MSG_MULTICAST, p.ginvite_from);
			multicast('0 0 0', MULTICAST_ONE_R);
		}
	}

	// E11: same for a pending marriage proposal / divorce request, so the dialog
	// comes back if the client missed the event that first showed it
	if (p.mpropose_from != "")
	{
		if (p.mpropose_expire >= time)
		{
			msg_entity = p;
			WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
			WriteByte(MSG_MULTICAST, CSQC_SOCIAL_PROPOSE);
			WriteString(MSG_MULTICAST, p.mpropose_from);
			multicast('0 0 0', MULTICAST_ONE_R);
		}
	}

	if (p.mdivorce_from != "")
	{
		if (p.mdivorce_expire >= time)
		{
			msg_entity = p;
			WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
			WriteByte(MSG_MULTICAST, CSQC_SOCIAL_DIVORCE);
			WriteString(MSG_MULTICAST, p.mdivorce_from);
			multicast('0 0 0', MULTICAST_ONE_R);
		}
	}

	Marriage_SendState(p);
	Party_Load();
	Party_SendState(p, TRUE);
	if (p.pinvite_from != "")
	{
		if (p.pinvite_expire >= time)
			Party_SendInvite(p, p.pinvite_from);
	}
};

// called from CSQC ("show_social" console command + button)
void() CSEv_PlayerShowSocial =
{
	if (self.deadflag != DEAD_NO)
		return;
	if (!Social_CanAct(self))
		return;

	if (self.menu == MENU_SOCIAL)
	{
		self.menushut_finished = time + 0.2; // prevent +attack misfire
		self.menu = MENU_OFF;
		Client_PlaySound(self, "menu/menu_close.wav");
	}
	else if (self.menu == MENU_CHARACTER || self.menu == MENU_INVENTORY || self.menu == MENU_MAGIC || self.menu == MENU_QUESTLOG || self.menu == MENU_OFF)
	{
		if (!Social_FloodOk(self)) // opening reloads guild/party + cluster pings
			return;
		if (self.menu == MENU_OFF)
			Client_PlaySound(self, "menu/menu_open.wav");
		else
			Client_PlaySound(self, "menu/menu_next.wav");

		self.menu = MENU_SOCIAL;
		Social_SendAll(self);
	}
};

// "Refresh" on the Social screen
void() CSEv_SocialRefresh =
{
	if (!Social_CanAct(self))
		return;
	if (self.menu != MENU_SOCIAL)
		return;
	if (self.social_refresh_time > time + SOCIAL_REFRESH_TIME - 2) // at most every 2 seconds
		return;
	Social_SendAll(self);
};

// Online state of friends and guild members again (while the Social screen is open). Players on this
// node are sent right away, the others are asked for. Nobody is marked offline here: that comes from
// "tr_offline" when they leave, so the list doesn't flicker.
void(entity p) Social_RefreshPresence =
{
	float i;
	float m;
	entity e;
	string remote = "";

	for (i = 0; i < p.friend_count; i++)
	{
		e = Social_FindPlayer(p.friend_name[i]);
		if (e)
			Social_SendPresence(p, e.loginname, TRUE, e.level, e.zonename);
		else if (remote == "")
			remote = p.friend_name[i];
		else
			remote = strcat(remote, "\n", p.friend_name[i]);
	}
	Social_PingRemote(p, remote);

	if (p.guildname == "")
		return;

	for (m = 0; m < gm_high; m++)
	{
		if (gm_name[m] == "")
			continue;
		// Guild match first: Social_FindPlayer scans every player, so only
		// pay it for our own guild's roster, not every guild's
		if (!Social_SameName(guild_name[gm_guild[m]], p.guildname))
			continue;
		e = Social_FindPlayer(gm_name[m]);
		if (!e)
			continue;
		if (e.guildname == "")
			continue;
		if (Social_SameName(e.guildname, p.guildname))
			Social_SendPresence(p, e.loginname, TRUE, e.level, e.zonename);
	}
	clusterevent("", p.loginname, "tr_gwho", p.guildname);
};

// =========================================================
// LOGIN / LOGOUT (hooks in sv_saveload.qc / sv_player.qc)
// =========================================================

// Tell a player of this node that pname came online (fresh login) or changed map (fresh FALSE)
void(entity e, string pname, float fresh, float lvl, string gname, string zone) Social_OnlineNotice =
{
	float isfriend = (Friends_Index(e, pname) >= 0);
	float ismate = FALSE;

	if (gname != "")
	{
		if (e.guildname != "")
			ismate = Social_SameName(e.guildname, gname);
	}

	if (!isfriend && !ismate)
		return;

	Social_SendPresence(e, pname, TRUE, lvl, zone);

	if (!fresh)
		return;

	if (isfriend)
		Social_Notify(e, sprintf("^5%s ^7has come online.", pname));
	else
		Social_Notify(e, sprintf("^2[Guild] ^5%s ^7has come online.", pname));
};

// pname left this node: mark them offline for e, then ask the other nodes, in case they only changed map
void(entity e, string pname, string gname) Social_OfflineNotice =
{
	float isfriend = (Friends_Index(e, pname) >= 0);
	float ismate = FALSE;

	if (gname != "")
	{
		if (e.guildname != "")
			ismate = Social_SameName(e.guildname, gname);
	}

	if (!isfriend && !ismate)
		return;

	Social_SendPresence(e, pname, FALSE, 0, "");
	clusterevent("", e.loginname, "tr_ping", pname);
};

// After the character was loaded: fresh = a login (says "has come online"), FALSE = arrived from another map
void(entity p, float fresh) Social_PlayerLoaded =
{
	entity e;
	float m;

	Friends_Load(p);
	Friends_Send(p); // the right-click player menu offers Add / Remove Friend from it

	Guild_Load();
	Guild_ApplyToPlayer(p);

	// Remember the level for the roster of offline members
	m = Guild_MemberSlot(p.loginname);
	if (m >= 0)
	{
		if (gm_level[m] != p.level)
		{
			gm_level[m] = p.level;
			// Like Guild_Commit, but this is bookkeeping on login, not a player action:
			// tell the other nodes on success, stay silent on a lost race
			if (Guild_Save())
				clusterevent("", Social_NodeToken(), "tr_gsync", p.guildname);
		}
	}

	p.ginvite_guild = "";
	p.ginvite_from = "";
	p.ginvite_expire = 0;
	p.ginvite_wait_name = "";
	p.social_refresh_time = 0;

	// /played: fresh logins start a new session; map-transfer resumes retain the
	// accumulated session total saved by the previous node. Every save folds only
	// the current server-time segment, not the whole login, into both totals.
	if (fresh)
		p.playtime_session_total = 0;
	p.playtime_session_start = time;

	// Admin / GM (sv_admin.qc, admins.txt): gold name tag + kick / ban powers.
	// Re-read here, so a player made an admin while away gets it on this login.
	p.is_admin = Admin_IsAdmin(p.loginname);

	// E11: a proposal / divorce request pending on the old node dies here (proposals are
	// same-node only, so it can never complete after a transfer or a fresh login). Drop
	// it through the Clear functions so the dialog is hidden on this client, and tell
	// the other party instead of leaving them waiting. Social_PlayerLeft already told
	// them when this player left the old node, so this normally finds nothing to clear.
	if (p.mpropose_from != "")
	{
		Social_NotifyName(p.mpropose_from, sprintf("^3Your marriage proposal to ^5%s ^7was withdrawn.", p.loginname));
		Marriage_ClearProposal(p);
	}
	if (p.mdivorce_from != "")
	{
		Social_NotifyName(p.mdivorce_from, sprintf("^3Your divorce request to ^5%s ^7was withdrawn.", p.loginname));
		Marriage_ClearDivorce(p);
	}

	Party_PlayerLoaded(p, fresh); // party frames; fresh login drops a stale entry, transfer keeps it
	Guild_SendInfo(p, FALSE); // the client needs its own guild and rank (right-click menu)
	Marriage_Repair(p); // a spouse who divorced us (or whose character is gone) while we were away
	Marriage_SendState(p); // the client needs its own spouse (right-click menu, Social screen)

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e == p)
			continue;
		if (!e.loggedin)
			continue;
		Social_OnlineNotice(e, p.loginname, fresh, p.level, p.guildname, p.zonename);
	}
	clusterevent("", p.loginname, "tr_online", sprintf("%g:%g:%s:%s", fresh, p.level, p.guildname, p.zonename));

	if (fresh)
	{
		if (m >= 0)
		{
			if (guild_motd[gm_guild[m]] != "")
				Social_Notify(p, strcat("^2Guild Message of the Day: ^7", guild_motd[gm_guild[m]]));
		}
	}
};

// Name-reuse purge for a brand new character: nothing may carry over from a deleted
// character that had the same name. Split out of Social_NewCharacter for character-select
// creation (2026-12-15), where the character is written to disk without entering the
// world, so there must be no friends/guild/online-notice load (Social_PlayerLoaded).
void(entity p) Social_PurgeNewCharacter =
{
	string gname = "";
	Party_PurgeName(p.loginname); // no party entry may carry over to a reused name
	float m;

	// Nothing may carry over from a deleted character with the same name — including a marriage
	// left on this reused client slot. Clear it (and the last-login day) before the creation save.
	p.spouse = "";
	p.marry_day = 0;
	p.marry_tp_day = 0;
	p.marry_tp_sec = 0;
	p.lastlogin_days = 0;
	p.is_admin = 0; // a new character starts with no admin powers, even on a reused slot
	p.playtime_total = 0; // /played: a fresh character starts at zero, never on a deleted one's time
	p.playtime_session_total = 0;
	p.playtime_session_start = 0; // Social_PlayerLoaded restarts the clock on first entry

	Friends_Clear(p);
	// A new character starts with no friends, so a failed load recorded for this name must
	// not block the intentional overwrite below
	if (friends_load_failed_name == p.loginname)
		friends_load_failed_name = "";
	if (!Friends_Save(p)) // overwrites a leftover friends file
		print("^1Social: couldn't overwrite the friends file of ", p.loginname, "\n");

	Guild_Load();
	m = Guild_MemberSlot(p.loginname);
	if (m >= 0)
		gname = guild_name[gm_guild[m]];
	if (Guild_PurgeName(p.loginname))
	{
		if (Guild_Commit(gname))
		{
			// The purge emptied the guild: its bank goes with it, now that the save stuck
			if (gname != "" && Guild_Find(gname) < 0)
				GBank_Wipe(gname);
		}
		else
			print("^1Social: couldn't save the guild file after purging ", p.loginname, "\n");
	}
};

// A brand new character entering the world (legacy creation path)
void(entity p) Social_NewCharacter =
{
	Social_PurgeNewCharacter(p);
	Social_PlayerLoaded(p, TRUE);
};

// Guild cleanup for a character deleted from the select screen (2026-12-15): roster entry
// removed now instead of waiting for a same-name recreation to purge it. A spouse's side
// self-repairs on their next login (Marriage_Repair); friends lists are one-way and keep
// the name, like a character who simply never logs in again.
void(string pname) Social_PurgeDeletedCharacter =
{
	string gname = "";
	float m;

	Party_PurgeName(pname);
	Guild_Load();
	m = Guild_MemberSlot(pname);
	if (m >= 0)
		gname = guild_name[gm_guild[m]];
	if (Guild_PurgeName(pname))
	{
		if (Guild_Commit(gname))
		{
			if (gname != "" && Guild_Find(gname) < 0)
				GBank_Wipe(gname);
		}
		else
			print("^1Social: couldn't save the guild file after deleting ", pname, "\n");
	}
};

// The player is leaving this node (logout, or moving to another map)
void(entity p, float defer_party) Social_PlayerLeft =
{
	entity e;
	float m;
	string pname = p.loginname;
	string gname = p.guildname;

	if (p.loggedin && p.classname == "player" && pname != "")
	{
		// Remember the level for the roster of offline members
		if (gname != "")
		{
			Guild_Load();
			m = Guild_MemberSlot(pname);
			if (m >= 0)
			{
				if (gm_level[m] != p.level)
				{
					gm_level[m] = p.level;
					// Bookkeeping on logout, not a player action: tell the other nodes on
					// success, stay silent on a lost race
					if (Guild_Save())
						clusterevent("", Social_NodeToken(), "tr_gsync", gname);
				}
			}
		}

		for (e = world; (e = find(e, classname, "player")); )
		{
			if (e == p)
				continue;
			if (!e.loggedin)
				continue;
			Social_OfflineNotice(e, pname, gname);
		}
		clusterevent("", pname, "tr_offline", gname);
	}

	Friends_Clear(p);
	p.guildname = "";
	p.guild_rank = GUILD_RANK_MEMBER;
	p.spouse = ""; // must not carry over to whoever gets this client slot next
	p.marry_day = 0;
	p.marry_tp_day = 0;
	p.marry_tp_sec = 0;
	p.lastlogin_days = 0;
	p.is_admin = 0; // admin powers must not carry over to whoever gets this slot next
	p.ginvite_guild = "";
	p.ginvite_from = "";
	p.ginvite_expire = 0;
	p.ginvite_wait_name = "";
	p.ginvite_wait_time = 0;

	// A proposal / divorce request pending on this player dies when they leave the node
	// (proposals are same-node only, and the expiry below only runs for logged-in
	// players): tell the other party now instead of leaving them waiting for an answer
	// that can never come (E12). Clearing here also keeps a reused client slot from
	// inheriting the dead request (E11).
	if (pname != "")
	{
		if (p.mpropose_from != "")
			Social_NotifyName(p.mpropose_from, sprintf("^3Your marriage proposal to ^5%s ^7was withdrawn.", pname));
		if (p.mdivorce_from != "")
			Social_NotifyName(p.mdivorce_from, sprintf("^3Your divorce request to ^5%s ^7was withdrawn.", pname));
		// Spar: a pending challenge on this player dies when they leave the node, and
		// an active spar is a forfeit — the opponent wins. Spar_EndMatch clears the
		// opponent's spar state too, so a reused slot can't inherit it (E11).
		if (p.spar_challenge_from != "")
			Social_NotifyName(p.spar_challenge_from, sprintf("^3Your spar challenge to ^5%s ^7was withdrawn.", pname));
		if (p.spar_with != world)
			Spar_EndMatch(p.spar_with, p, "");
	}
	p.mpropose_from = "";
	p.mpropose_expire = 0;
	p.mdivorce_from = "";
	p.mdivorce_expire = 0;
	p.spar_challenge_from = "";
	p.spar_challenge_expire = 0;
	p.spar_with = world;
	p.spar_start = 0;

	p.social_refresh_time = 0;
	p.social_next_action = 0;
	p.social_next_emote = 0;
	p.playtime_session_start = 0; // /played: stop the session clock.
	p.playtime_session_total = 0; // next fresh login starts at zero; transfer state was saved before leaving.
	// Safe on both paths out:
	// logout saves (and folds) in ClientDisconnect before calling here, and a map transfer
	// saves (and folds) in SetChangeParms before the client leaves this node; ClientDisconnect
	// deliberately does not save again on a transfer (stale snapshot), so the seconds between
	// that save and arrival are not counted. The new node restarts the clock in
	// Social_PlayerLoaded.
	Party_PlayerLeft(p, defer_party); // logout removes you now; disconnect/transfer keeps the party until the arrival check decides
	Chat_PlayerLeft(p); // sv_chat.qc
};

// Every frame from PlayerPreThink, logged in players only
void(entity p) Social_Think =
{
	entity opp;

	Chat_Think(p); // whisper to another map node that nobody answered (sv_chat.qc)
	Party_Think(p); // invite expiry + throttled party frame state

	if (p.ginvite_wait_name != "")
	{
		if (time > p.ginvite_wait_time)
		{
			Social_Notify(p, sprintf("^3%s is not online.", p.ginvite_wait_name));
			p.ginvite_wait_name = "";
		}
	}

	if (p.ginvite_guild != "")
	{
		if (time > p.ginvite_expire)
		{
			Social_Notify(p, sprintf("^3The invitation to <%s> has expired.", p.ginvite_guild));
			Guild_ClearInvite(p);
		}
	}

	if (p.mpropose_from != "")
	{
		if (time > p.mpropose_expire)
		{
			Social_Notify(p, sprintf("^3The marriage proposal from ^5%s ^7has expired.", p.mpropose_from));
			Social_NotifyName(p.mpropose_from, sprintf("^3Your marriage proposal to ^5%s ^7has expired.", p.loginname));
			Marriage_ClearProposal(p);
		}
	}

	if (p.mdivorce_from != "")
	{
		if (time > p.mdivorce_expire)
		{
			Social_Notify(p, sprintf("^3The divorce request from ^5%s ^7has expired.", p.mdivorce_from));
			Social_NotifyName(p.mdivorce_from, sprintf("^3Your divorce request to ^5%s ^7has expired.", p.loginname));
			Marriage_ClearDivorce(p);
		}
	}

	// Sparring (2026-12-09): challenge expiry, then supervision of an active spar
	if (p.spar_challenge_from != "")
	{
		if (time > p.spar_challenge_expire)
		{
			Social_Notify(p, sprintf("^3The spar challenge from ^5%s ^7has expired.", p.spar_challenge_from));
			Social_NotifyName(p.spar_challenge_from, sprintf("^3Your spar challenge to ^5%s ^7has expired.", p.loginname));
			Spar_ClearChallenge(p);
		}
	}

	if (p.spar_with != world)
	{
		opp = p.spar_with;

		// A participant died for a non-spar reason (monster, fall, drowning,
		// third-party PvP): the spar ends and the survivor wins. The death itself
		// is a normal death with normal penalties — only spar-partner damage is
		// penalty-free. Both thinks see this; the first Spar_EndMatch wins, the
		// second is a no-op because spar_with is already world.
		if (p.health <= 0 || p.deadflag != DEAD_NO)
		{
			if (opp.health <= 0 || opp.deadflag != DEAD_NO)
				Spar_EndMatch(world, p, "");
			else
				Spar_EndMatch(opp, p, "");
		}
		else if (opp.health <= 0 || opp.deadflag != DEAD_NO)
		{
			Spar_EndMatch(p, opp, "");
		}
		// Too far apart: draw. Applies during the countdown too — you challenged
		// someone you could see, so 2000 units apart means someone ran off.
		else if (vlen(p.origin - opp.origin) > SPAR_MAX_DIST)
		{
			Spar_EndMatch(world, p, "^3The spar ended — you moved too far apart.");
		}
		// Time limit, counted from the match start (not from the challenge): draw
		else if (p.spar_start <= time && time > p.spar_start + SPAR_TIME_LIMIT)
		{
			Spar_EndMatch(world, p, "^3The spar ended in a draw — time ran out.");
		}
		// Sitting at a bonfire is a deliberate disengage: draw
		else if (p.bonfire)
		{
			Spar_EndMatch(world, p, "^3The spar ended — someone sat down at a bonfire.");
		}
	}

	// Marriage (2026-12-08): re-check the marriage is still mutual, so a spouse whose character
	// was deleted is auto-voided even mid-session, not just on the next login. At most once a
	// minute per player; Marriage_Repair is a no-op while the spouse's file still says they are
	// married to us. (No race with Marriage_Marry / Marriage_Divorce: both .chr saves are
	// synchronous in the same frame, so a think can never run between them.)
	if (p.spouse != "")
	{
		if (time > p.marriage_check_time)
		{
			p.marriage_check_time = time + 60;

			// E13: keep LASTLOGIN_DAYS fresh during long sessions, so a spouse in a 7+ day
			// continuous session is not treated as absent by Marriage_SpouseOverdue (which
			// reads the .chr file, and that field was only written at login / map transfer).
			// At most one save a day per married player. A server clock jump forward still
			// misfires this check: nothing in the code can tell a jump from a real absence.
			if (p.lastlogin_days != Marriage_TodayDays())
			{
				p.lastlogin_days = Marriage_TodayDays();
				CSEv_Player_SaveChar(p, 1); // full save, keeps the saved position like a map transfer save
			}

			if (Marriage_Repair(p))
				Marriage_SendState(p); // the client must hear the marriage is over, not just the HUD
		}
	}

	if (p.menu == MENU_SOCIAL)
	{
		if (time > p.social_refresh_time)
		{
			p.social_refresh_time = time + SOCIAL_REFRESH_TIME;
			Social_RefreshPresence(p);
		}
	}
};

// =========================================================
// MAP CLUSTER EVENTS (see the top of this file)
// =========================================================

#define SOCIAL_PING_MAX 64

void(string dest, string from, string cmd, string info) SV_ParseClusterEvent =
{
	entity e;
	entity r;
	float n;
	float i;
	string names[SOCIAL_PING_MAX];
	string who;
	string gname;
	string text;

	// Whispers and guild / officer chat (sv_chat.qc)
	if (Chat_ClusterEvent(from, cmd, info))
		return;

	// How a battle of the War Games stands (sv_wargames.qc)
	if (cmd == "tr_wg")
	{
		WG_NodeNews(info);
		return;
	}

	// Party registry / frames / chat (above)
	if (Party_ClusterEvent(from, cmd, info))
		return;

	// Admin kicks from another map node (sv_admin.qc)
	if (Admin_ClusterEvent(from, cmd, info))
		return;

	// A fresh account login on another node drops any older session here (sv_saveload.qc)
	if (Account_ClusterEvent(from, cmd, info))
		return;

	// Someone asks which of these players (info, "\n" separated) are here: answer for each one we have
	if (cmd == "tr_ping")
	{
		if (Social_FindPlayer(from))
			return; // asked from this node: its own players were answered directly

		n = tokenizebyseparator(info, "\n");
		if (n > SOCIAL_PING_MAX)
			n = SOCIAL_PING_MAX;
		for (i = 0; i < n; i++)
			names[i] = argv(i); // copied first: nothing below may change argv under the loop
		for (i = 0; i < n; i++)
		{
			e = Social_FindPlayer(names[i]);
			if (e)
				clusterevent("", e.loginname, "tr_pres", sprintf("%s:%g:%s", from, e.level, e.zonename));
		}
		return;
	}

	// Answer to tr_ping / tr_gwho: from is online on another node. info = asker:level:zone
	if (cmd == "tr_pres")
	{
		// Arrival evidence for Party_TransferCheck, whoever asked
		Party_RemoteTouch(from);
		r = Social_FindPlayer(Social_Part(info, 0));
		if (r)
			Social_SendPresence(r, from, TRUE, stof(Social_Part(info, 1)), Social_Rest(info, 2));
		return;
	}

	// Someone wants the online members of guild info
	if (cmd == "tr_gwho")
	{
		if (Social_FindPlayer(from))
			return; // asked from this node, answered directly

		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			if (e.guildname == "")
				continue;
			if (Social_SameName(e.guildname, info))
				clusterevent("", e.loginname, "tr_pres", sprintf("%s:%g:%s", from, e.level, e.zonename));
		}
		return;
	}

	// from logged in or changed map. info = fresh:level:guild:zone
	if (cmd == "tr_online")
	{
		if (Social_FindPlayer(from))
			return; // they're here: this node told its players already (or they're still leaving it)
		Party_RemoteTouch(from); // arrival evidence for Party_TransferCheck

		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			Social_OnlineNotice(e, from, stof(Social_Part(info, 0)), stof(Social_Part(info, 1)), Social_Part(info, 2), Social_Rest(info, 3));
		}
		return;
	}

	// from left a node. info = their guild
	if (cmd == "tr_offline")
	{
		if (Social_FindPlayer(from))
			return; // they moved to this map

		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			Social_OfflineNotice(e, from, info);
		}
		return;
	}

	// The guild file changed on node from. info = the guild
	if (cmd == "tr_gsync")
	{
		if (from == Social_NodeToken())
			return;
		Guild_Load();
		Guild_RefreshLocal(info);
		return;
	}

	// The guild bank of guild info changed on node from (sv_guildbank.qc)
	if (cmd == "tr_gbsync")
	{
		if (from == Social_NodeToken())
			return;
		GBank_RefreshViewers(info);
		return;
	}

	// Message for the members of a guild. info = guild:text
	if (cmd == "tr_gmsg")
	{
		if (from == Social_NodeToken())
			return;

		gname = Social_Part(info, 0);
		text = Social_Rest(info, 1);
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			if (e.guildname == "")
				continue;
			if (Social_SameName(e.guildname, gname))
				Social_Notify(e, text);
		}
		return;
	}

	// Message for one player. info = name:text
	if (cmd == "tr_gnote")
	{
		e = Social_FindPlayer(Social_Part(info, 0));
		if (e)
			Social_Notify(e, Social_Rest(info, 1));
		return;
	}

	// from invites a player of another node. info = invitee:guild
	if (cmd == "tr_ginvite")
	{
		who = Social_Part(info, 0);
		gname = Social_Rest(info, 1);

		e = Social_FindPlayer(who);
		if (!e)
			return;
		if (Social_FindPlayer(from))
			return; // the inviter is here too, they were handled directly

		if (e.guildname != "")
			text = sprintf("^3%s is already in a guild.", e.loginname);
		else
		{
			Guild_ReceiveInvite(e, from, gname);
			text = sprintf("^7Guild invitation sent to ^5%s^7.", e.loginname);
		}
		clusterevent("", e.loginname, "tr_ginvres", strcat(from, ":", text));
		return;
	}

	// Answer to tr_ginvite from the invitee's node. info = inviter:text
	if (cmd == "tr_ginvres")
	{
		e = Social_FindPlayer(Social_Part(info, 0));
		if (!e)
			return;
		if (Social_SameName(e.ginvite_wait_name, from))
			e.ginvite_wait_name = "";
		Social_Notify(e, Social_Rest(info, 1));
		return;
	}
};
