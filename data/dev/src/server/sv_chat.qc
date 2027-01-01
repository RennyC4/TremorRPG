//
// Chat (2026-12-07): WoW style player chat. Replaces the engine's say / say_team (zone / nearby chat),
// which SV_ParseClientCommand (sv_main.qc) now swallows.
//
// The client's chat input box (cl_chat.qc) sends
//   sendevent("Chat", "fs", type, text)          -> CSEv_Chat_fs: say, yell, emote, guild, officer, zone
//   sendevent("ChatWhisper", "ss", name, text)   -> CSEv_ChatWhisper_ss
// and every line goes out as one CSQC_CHAT packet per recipient (Chat_Send). The client formats it: channel
// colour, "[Name] says: ", "To [Name]: " ... Text goes out as typed (one line, at most CHAT_MAX_CHARS): the
// client escapes "^" when it builds the line, so players can't use colour codes.
//
// ACROSS MAP NODES (see the top of sv_social.qc)
//   Guild / officer chat is broadcast as "tr_gchat", info = guild:type:sender:text.
//   A whisper to a player who isn't on this node is broadcast as "tr_wsp", from = sender, info = target:afk:text
//   (afk: 1 = the sender is AFK). Guild chat carries the same mark in its type (CHATTYPE_FROM_AFK).
//   The target's node delivers it and answers "tr_wspok", from = target, info = sender:text, which shows the
//   sender "To [Target]: text". No answer within CHAT_WHISPER_WAIT seconds: "No player named ... is currently
//   playing." (Chat_Think). A target who is AFK also answers "tr_wspafk", from = target, info = sender:message.
//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false").
//

// /stuck (sv_stuck.qc, compiled after this file)
void(entity p) Stuck_Command;
void(entity p) Stuck_Think;
void(entity p) Stuck_PlayerLeft;

// Flood limit, shared by every chat type (was in sv_main.qc). TRUE = too fast, drop the line.
float(entity e) CheckChatFlood =
{
    // If enough time passed, reset counter
    if (time - e.chat_last_time > CHAT_FLOOD_RESET)
        e.chat_flood_count = 0;

    // Increase counter
    e.chat_flood_count += 1;

    // Detect flooding
    if (e.chat_flood_count > CHAT_FLOOD_LIMIT)
        return TRUE;

    // Detect spam speed
    if (time - e.chat_last_time < CHAT_FLOOD_TIME)
        return TRUE;

    e.chat_last_time = time;

    return FALSE;
};

// One chat line for one player. speaker: the player who talks, only sent for say / yell (chat bubble).
void(entity to, float ctype, string cname, string ctext, entity speaker) Chat_Send =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_CHAT);
	WriteByte(MSG_MULTICAST, ctype);
	WriteString(MSG_MULTICAST, cname);
	WriteString(MSG_MULTICAST, ctext);
	if (ctype == CHATTYPE_SAY || ctype == CHATTYPE_YELL
		|| ctype == CHATTYPE_SAY + CHATTYPE_FROM_AFK || ctype == CHATTYPE_YELL + CHATTYPE_FROM_AFK)
		WriteEntity(MSG_MULTICAST, speaker);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// One line of text, no line breaks (they could fake extra lines), at most CHAT_MAX_CHARS
string(string text) Chat_Clean =
{
	text = strreplace("\n", " ", text);
	text = strreplace("\r", " ", text);
	text = strreplace("\t", " ", text);
	text = strtrim(text);
	if (strlen(text) > CHAT_MAX_CHARS)
		text = strtrim(substring(text, 0, CHAT_MAX_CHARS));
	return text;
};

// =========================================================
// AFK (/afk, 2026-12-26)
// "<AFK>" goes on the player's name tag, and in front of every line they still send while AFK. Whoever whispers
// them is told, with their message. Ends with /afk again, or when they move away or attack.
// =========================================================

#define AFK_DEFAULT_MSG "Away from keyboard"
#define AFK_MSG_MAX 100
#define AFK_MOVE_DIST 48 // units from the spot they went AFK on

// Type of a line p sends, with the AFK mark
float(entity p, float ctype) Chat_TypeFrom =
{
	if (p.afk)
		return ctype + CHATTYPE_FROM_AFK;
	return ctype;
};

void(entity p) AFK_End =
{
	if (!p.afk)
		return;
	p.afk = FALSE;
	p.afk_msg = "";
	Social_Notify(p, "^xFF0You are no longer AFK.");
};

// "/afk" or "/afk <message>": on, off when already AFK without a new message
void(entity p, string msg) AFK_Command =
{
	msg = strtrim(msg);
	if (strlen(msg) > AFK_MSG_MAX)
		msg = strtrim(substring(msg, 0, AFK_MSG_MAX));
	if (stof(infokey(p, INFOKEY_P_ISMUTED)) > 0)
		msg = ""; // a muted player can't talk through the auto-reply either

	if (p.afk && msg == "")
	{
		AFK_End(p);
		return;
	}
	if (msg == "")
		msg = AFK_DEFAULT_MSG;

	p.afk = TRUE;
	p.afk_msg = msg;
	p.afk_org = p.origin;
	p.afk_grace = time + 1.5;
	Social_Notify(p, strcat("^xFF0You are now AFK: ", strreplace("^", "^^", msg)));
};

// Every frame (Chat_Think)
void(entity p) AFK_Think =
{
	if (!p.afk)
		return;
	if (time < p.afk_grace)
	{
		p.afk_org = p.origin;
		return;
	}
	if (vlen(p.origin - p.afk_org) > AFK_MOVE_DIST || p.button0)
		AFK_End(p);
};

// from whispered e, who is on this node: tell them e is AFK
void(entity from, entity e) AFK_Reply =
{
	if (!e.afk || from == e)
		return;
	Chat_Send(from, CHATTYPE_AFK, e.loginname, e.afk_msg, world);
};

// May p send a chat line now? Says why not. Counts towards the flood limit.
float(entity p) Chat_CanTalk =
{
	// Flood check first, so rejection notifies (muted etc.) are not an
	// unflooded amplification path.
	if (CheckChatFlood(p))
	{
		Social_Notify(p, "^1Spam limit reached, please wait.");
		return FALSE;
	}
	if (stof(infokey(p, INFOKEY_P_ISMUTED)) > 0) // the server's "mute" penalty
	{
		Social_Notify(p, "^xFF0You are muted.");
		return FALSE;
	}
	return TRUE;
};

// Say / yell / emote: the logged in players within dist of p (p included)
void(entity p, float ctype, string ctext, float dist) Chat_SendNear =
{
	entity e;
	vector d;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		d = e.origin - p.origin;
		if (d * d > dist * dist)
			continue;
		Chat_Send(e, Chat_TypeFrom(p, ctype), p.loginname, ctext, p);
	}
};

// Guild / officer chat for the members of guild gname on this node
void(string gname, float ctype, string cname, string ctext) Chat_GuildLocal =
{
	entity e;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.loggedin)
			continue;
		if (e.guildname == "")
			continue;
		if (!Social_SameName(e.guildname, gname))
			continue;
		if (ctype == CHATTYPE_OFFICER || ctype == CHATTYPE_OFFICER + CHATTYPE_FROM_AFK)
		{
			if (e.guild_rank < GUILD_RANK_OFFICER)
				continue;
		}
		Chat_Send(e, ctype, cname, ctext, world);
	}
};

// Say, yell, emote, guild, officer and zone chat from the chat input box (cl_chat.qc)
void(float ctype, string text) CSEv_Chat_fs =
{
	entity e;
	string gname;

	if (!Social_CanAct(self))
		return;

	text = Chat_Clean(text);
	if (text == "")
		return;

	// /played: play-time report, not chat — answer privately and return before any
	// channel dispatch, so it works from any channel (and while dead: Social_CanAct
	// above only requires logged in). Case-insensitive, trailing arguments ignored;
	// "/playedfoo" and plain "played" do not match. Flood-protected, but not muted:
	// the mute penalty is for talking, and this is not talking.
	if (strtolower(text) == "/played" || substring(strtolower(text), 0, 8) == "/played ")
	{
		if (CheckChatFlood(self))
			return;
		Played_Report(self);
		return;
	}

	// /stuck (sv_stuck.qc): frees a player who can't move, else sends them to their last bonfire. Handled like
	// /played: answered privately before any channel dispatch, so it works from any channel and isn't blocked by
	// the mute penalty (it isn't talking). Flood-protected; trailing arguments ignored; "/stuckfoo" doesn't match.
	if (strtolower(text) == "/stuck" || substring(strtolower(text), 0, 7) == "/stuck ")
	{
		if (CheckChatFlood(self))
			return;
		Stuck_Command(self);
		return;
	}

	// /pvp [on|off]: flick the open-world PvP flag (Jeremy, 2027-01-01). Same
	// handling as /played: answered privately before any channel dispatch, so
	// it works from any channel and isn't blocked by the mute penalty (it
	// isn't talking). Flood-protected; "/pvpfoo" and plain "pvp" don't match.
	// All rules (safe zones, auto-flag, combat off-lock, War Games, sparring)
	// live in PvP_Set (sv_player.qc), shared with the War Games window switch.
	if (strtolower(text) == "/pvp" || substring(strtolower(text), 0, 5) == "/pvp ")
	{
		string parg;
		if (CheckChatFlood(self))
			return;
		parg = strtrim(substring(strtolower(text), 4, strlen(text) - 4));
		if (parg == "")
			PvP_Set(self, -1);
		else if (parg == "on")
			PvP_Set(self, 1);
		else if (parg == "off")
			PvP_Set(self, 0);
		else
			Social_Notify(self, "^3Usage: /pvp, /pvp on or /pvp off");
		return;
	}

	// /afk [message]: same handling. The message is checked for the mute penalty in AFK_Command.
	if (strtolower(text) == "/afk" || substring(strtolower(text), 0, 5) == "/afk ")
	{
		if (CheckChatFlood(self))
			return;
		AFK_Command(self, substring(text, 4, strlen(text) - 4));
		return;
	}

	// Admin commands (sv_admin.qc): /kick, /ban, /unban — answered privately and
	// returned before any channel dispatch, so they work from any channel (and
	// while dead: Social_CanAct above only requires logged in). Non-admins are
	// told they're not an admin; the text never goes out as chat.
	if (cvar("sv_cheats") > 0 || self.is_admin) // /vamp infect | fever <minutes> | turn | thirst <n> | cure | call | mortal: testing (sv_vampire.qc)
	{
		if (Vamp_Command(self, text))
			return;
	}
	if (Admin_HandleChat(self, text))
		return;

	// Party commands (sv_social.qc): /party invite|kick|promote|leave|disband
	if (Party_HandleChatCommand(self, text))
		return;

	if (ctype != CHATTYPE_SAY && ctype != CHATTYPE_YELL && ctype != CHATTYPE_EMOTE
		&& ctype != CHATTYPE_GUILD && ctype != CHATTYPE_OFFICER && ctype != CHATTYPE_ZONE
		&& ctype != CHATTYPE_PARTY)
		return;

	if (ctype == CHATTYPE_PARTY)
	{
		if (!Chat_CanTalk(self))
			return;
		Party_Chat(self, text);
		return;
	}

	// Flood/mute gate before guild rejection notifies (amplification)
	if (!Chat_CanTalk(self))
		return;

	if (ctype == CHATTYPE_GUILD || ctype == CHATTYPE_OFFICER)
	{
		if (self.guildname == "")
		{
			Social_Notify(self, "^xFF0You are not in a guild.");
			return;
		}
		if (ctype == CHATTYPE_OFFICER)
		{
			if (self.guild_rank < GUILD_RANK_OFFICER)
			{
				Social_Notify(self, "^xFF0You don't have permission to speak in officer chat.");
				return;
			}
		}
	}

	if (ctype == CHATTYPE_SAY)
	{
		Chat_SendNear(self, ctype, text, CHAT_SAY_DIST);
		print(strcat("[Say] ", self.loginname, ": ", text, "\n")); // server console
		return;
	}
	if (ctype == CHATTYPE_YELL)
	{
		Chat_SendNear(self, ctype, text, CHAT_YELL_DIST);
		print(strcat("[Yell] ", self.loginname, ": ", text, "\n"));
		return;
	}
	if (ctype == CHATTYPE_EMOTE)
	{
		Chat_SendNear(self, ctype, text, CHAT_SAY_DIST);
		print(strcat("[Emote] ", self.loginname, " ", text, "\n"));
		return;
	}
	if (ctype == CHATTYPE_ZONE)
	{
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (!e.loggedin)
				continue;
			Chat_Send(e, Chat_TypeFrom(self, ctype), self.loginname, text, world);
		}
		print(strcat("[Zone] ", self.loginname, ": ", text, "\n"));
		return;
	}

	// Guild / officer: this node now, the other nodes through the cluster
	gname = self.guildname;
	ctype = Chat_TypeFrom(self, ctype);
	Chat_GuildLocal(gname, ctype, self.loginname, text);
	clusterevent("", Social_NodeToken(), "tr_gchat", strcat(gname, ":", ftos(ctype), ":", self.loginname, ":", text));
};

// Whisper from the chat input box (cl_chat.qc): /w name text, /r text, or typing in a "Tell" box
void(string wto, string text) CSEv_ChatWhisper_ss =
{
	entity e;

	if (!Social_CanAct(self))
		return;

	text = Chat_Clean(text);
	wto = strtrim(wto);
	if (text == "")
		return;
	if (wto == "")
		return;

	// Not a possible character name (also keeps ":" out of the cluster event)
	if (strlen(wto) > CHARNAME_MAX || !CharName_IsSafe(wto))
	{
		Social_Notify(self, "^xFF0No player by that name is currently playing.");
		return;
	}

	if (!Chat_CanTalk(self))
		return;

	e = Social_FindPlayer(wto);
	if (e)
	{
		Chat_Send(e, Chat_TypeFrom(self, CHATTYPE_WHISPER), self.loginname, text, world);
		Chat_Send(self, CHATTYPE_WHISPER_TO, e.loginname, text, world);
		AFK_Reply(self, e);
		return;
	}

	// Maybe on another map node: that node answers with "tr_wspok", otherwise Chat_Think says
	// they're not playing once CHAT_WHISPER_WAIT has passed
	self.whisper_wait_name = wto;
	self.whisper_wait_time = time + CHAT_WHISPER_WAIT;
	clusterevent("", self.loginname, "tr_wsp", strcat(wto, ":", (self.afk ? "1" : "0"), ":", text));
};

// Every frame for logged in players (Social_Think)
void(entity p) Chat_Think =
{
	AFK_Think(p); // ends AFK when they move or attack
	Stuck_Think(p); // sv_stuck.qc: loads the /stuck file once per login, records bonfires, finishes transfers

	if (p.whisper_wait_name != "")
	{
		if (time > p.whisper_wait_time)
		{
			Social_Notify(p, sprintf("^xFF0No player named '%s' is currently playing.", p.whisper_wait_name));
			p.whisper_wait_name = "";
		}
	}
};

// The player is leaving this node (Social_PlayerLeft)
void(entity p) Chat_PlayerLeft =
{
	p.whisper_wait_name = "";
	p.whisper_wait_time = 0;
	p.afk = FALSE;
	p.afk_msg = "";
	WG_PlayerLeft(p); // sv_wargames.qc
	Stuck_PlayerLeft(p); // sv_stuck.qc
};

// Chat events from the other map nodes (SV_ParseClusterEvent, sv_social.qc). TRUE = it was one of them.
float(string from, string cmd, string info) Chat_ClusterEvent =
{
	entity e;
	float ctype;
	string gname;
	string sender;
	string text;

	// Guild / officer chat. info = guild:type:sender:text
	if (cmd == "tr_gchat")
	{
		if (from == Social_NodeToken())
			return TRUE; // this node's own: its players got it directly

		gname = Social_Part(info, 0);
		ctype = stof(Social_Part(info, 1));
		sender = Social_Part(info, 2);
		text = Social_Rest(info, 3);
		if (ctype == CHATTYPE_GUILD || ctype == CHATTYPE_OFFICER
			|| ctype == CHATTYPE_GUILD + CHATTYPE_FROM_AFK || ctype == CHATTYPE_OFFICER + CHATTYPE_FROM_AFK)
			Chat_GuildLocal(gname, ctype, sender, text);
		return TRUE;
	}

	// Whisper from a player of another node. from = sender, info = target:afk:text
	if (cmd == "tr_wsp")
	{
		if (Social_FindPlayer(from))
			return TRUE; // sent from this node: the target isn't here

		e = Social_FindPlayer(Social_Part(info, 0));
		if (!e)
			return TRUE;

		text = Social_Rest(info, 2);
		ctype = CHATTYPE_WHISPER;
		if (stof(Social_Part(info, 1)))
			ctype += CHATTYPE_FROM_AFK;
		Chat_Send(e, ctype, from, text, world);
		clusterevent("", e.loginname, "tr_wspok", strcat(from, ":", text));
		if (e.afk)
			clusterevent("", e.loginname, "tr_wspafk", strcat(from, ":", e.afk_msg));
		return TRUE;
	}

	// The whisper reached its target on another node. from = target, info = sender:text
	// Dracula has fallen on another node. info = who did it
	if (cmd == "tr_dracula")
	{
		if (from != Social_NodeToken())
			Dracula_News(info); // sv_dracula.qc
		return TRUE;
	}
	if (cmd == "tr_wspok")
	{
		e = Social_FindPlayer(Social_Part(info, 0));
		if (!e)
			return TRUE;

		if (Social_SameName(e.whisper_wait_name, from))
			e.whisper_wait_name = "";
		Chat_Send(e, CHATTYPE_WHISPER_TO, from, Social_Rest(info, 1), world);
		return TRUE;
	}

	// ... and that player is AFK. from = target, info = sender:message
	if (cmd == "tr_wspafk")
	{
		e = Social_FindPlayer(Social_Part(info, 0));
		if (e)
			Chat_Send(e, CHATTYPE_AFK, from, Social_Rest(info, 1), world);
		return TRUE;
	}

	return FALSE;
};
