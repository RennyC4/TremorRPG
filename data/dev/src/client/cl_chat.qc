//
// Chat (2026-12-07): WoW style chat input. Replaces the engine's say / say_team prompts (messagemode,
// messagemode2), which the server now ignores.
//
// - Enter ("chat_open") opens the input box at the bottom of the chat box, "/" ("chat_slash") opens it with a
//   "/" already typed, "chat_reply" (unbound by default) opens a whisper to whoever whispered you last.
// - The box opens on the channel that was last used (Say, Guild, Officer, Zone, or a whisper target, like
//   WoW's sticky channels). Yell and emote aren't sticky.
// - Typing "/g ", "/w Name " ... switches the box's channel right away, like WoW. A command on its own
//   ("/g", "/w Name") + Enter switches it too and leaves the box open.
//     /s /say             say (players within CHAT_SAY_DIST, with a chat bubble)
//     /y /yell /sh        yell (CHAT_YELL_DIST)
//     /e /em /me /emote   emote: "Name text"
//     /g /guild           guild chat          /o /officer   officer chat
//     /p                  party chat (falls back to Say when the party ends: disband / leave / kick)
//     /1 /zone /general   everyone on this map (the old zone chat)
//     /w /whisper /t /tell /msg <name> <text>, /r /reply <text>
//     /wave, /bow ...     the Social screen emotes (Emote_Name, enums.qc)
//     /afk [message]      away from keyboard, on / off (sv_chat.qc)
//     /pvp [on|off]       flick open-world PvP on / off (sv_chat.qc, PvP_Set in sv_player.qc)
//     /help               the list
// - Enter sends, Escape cancels, Up / Down bring back earlier lines, Left / Right / Home / End / Backspace /
//   Delete edit. While the box is open every key types: no key binds run except the mouse (F1 - F12 are
//   reserved and swallowed by CSQC_InputEvent, cl_main.qc).
// - Controller: LT + Back opens the box with the shared on-screen keyboard (sui_keyboard.qc). A / Start
//   reopens it, B / Back closes the box; the on-screen keyboard's Done sends.
// - The server sends every line as a CSQC_CHAT packet (sv_chat.qc). It's formatted here, in the channel's
//   colour, with "^" escaped so players can't use colour codes.
//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false").
//

void(string msg) CSQC_WrapAndAddChat; // cl_main.qc
float(float evtype, float scanx) Chat_ScrollInput; // below, called from CSQC_InputEvent (cl_main.qc)
void(entity speaker, string msg) FloatingText_Add; // cl_main.qc

#define CHAT_INPUT_MAX 255 // characters that can be typed in the box
#define CHAT_HISTORY 32 // lines Up / Down can bring back

string chat_input_text; // the line being typed, strzoned ("" = empty)
float chat_input_cursor; // insert position, 0 .. strlen(chat_input_text)
float chat_input_scroll; // first character shown when the line is wider than the box
float chat_input_type; // CHATTYPE_* the line goes to
string chat_input_target; // whisper target for CHATTYPE_WHISPER, strzoned
float chat_input_opened; // time the box opened (see ChatInput_InputEvent)
float chat_pending_type; // queued open for when a menu finishes closing (0 = none)
string chat_pending_target; // strzoned
string chat_pending_text; // strzoned
float chat_pending_until; // give up if the menu never closes

float chat_sticky_type; // channel the box opens on, 0 = Say
string chat_sticky_target; // strzoned
float chat_party_active; // in a party (CSQC_PARTY, cl_social.qc): party chat is available
float chat_logged_in; // a character is (or was) in the world on this connection: there is a chat to keep
string chat_last_tell; // last player who whispered you, for /r, strzoned

float chat_hist_type[CHAT_HISTORY]; // [0] = newest
string chat_hist_target[CHAT_HISTORY]; // strzoned
string chat_hist_text[CHAT_HISTORY]; // strzoned
float chat_hist_count;
float chat_hist_pos; // -1 = the line being typed, 0 .. = a history line (set when the box opens)

// =========================================================
// HELPERS
// =========================================================

// Replace a strzoned string. The new value is zoned before the old one is freed, so val may be (part of) old.
string(string old, string val) Chat_SetStr =
{
	string z = "";

	if (val != "")
		z = strzone(val);
	if (old != "")
		strunzone(old);
	return z;
};

// Text typed by a player, drawn as typed: "^" can't start a colour code
string(string s) Chat_Escape =
{
	return strreplace("^", "^^", s);
};

// Colour code of a chat channel (WoW's colours)
string(float ctype) ChatType_Color =
{
	switch (ctype)
	{
		case CHATTYPE_YELL: return "^xF44";
		case CHATTYPE_EMOTE: return "^xF84";
		case CHATTYPE_GUILD: return "^x4F4";
		case CHATTYPE_OFFICER: return "^x4B4";
		case CHATTYPE_WHISPER: return "^xF8F";
		case CHATTYPE_WHISPER_TO: return "^xF8F";
		case CHATTYPE_ZONE: return "^xFCB";
		case CHATTYPE_PARTY: return "^xAAF"; // WoW party blue
		case CHATTYPE_AFK: return "^xF8F"; // like the whisper it answers
	}
	return "^xFFF";
};

// The same colours as RGB, for the input box
vector(float ctype) ChatType_RGB =
{
	switch (ctype)
	{
		case CHATTYPE_YELL: return '1 0.27 0.27';
		case CHATTYPE_EMOTE: return '1 0.53 0.27';
		case CHATTYPE_GUILD: return '0.27 1 0.27';
		case CHATTYPE_OFFICER: return '0.27 0.73 0.27';
		case CHATTYPE_WHISPER: return '1 0.53 1';
		case CHATTYPE_WHISPER_TO: return '1 0.53 1';
		case CHATTYPE_ZONE: return '1 0.8 0.73';
		case CHATTYPE_PARTY: return '0.67 0.65 1';
	}
	return '1 1 1';
};

// A line for the chat box: "[Name] says: text", "[Guild] [Name]: text", "To [Name]: text" ...
string(float ctype, string cname, string ctext, float afk) Chat_FormatLine =
{
	string c = ChatType_Color(ctype);
	string n = strcat("[", Chat_Escape(cname), "]");

	ctext = Chat_Escape(ctext);
	if (afk)
		n = strcat("<AFK>", n);

	switch (ctype)
	{
		case CHATTYPE_SAY: return strcat(c, n, " says: ", ctext);
		case CHATTYPE_YELL: return strcat(c, n, " yells: ", ctext);
		case CHATTYPE_EMOTE: return strcat(c, afk ? "<AFK>" : "", Chat_Escape(cname), " ", ctext);
		case CHATTYPE_GUILD: return strcat(c, "[Guild] ", n, ": ", ctext);
		case CHATTYPE_OFFICER: return strcat(c, "[Officer] ", n, ": ", ctext);
		case CHATTYPE_WHISPER: return strcat(c, n, " whispers: ", ctext);
		case CHATTYPE_WHISPER_TO: return strcat(c, "To ", n, ": ", ctext);
		case CHATTYPE_ZONE: return strcat(c, "[1. Zone] ", n, ": ", ctext);
		case CHATTYPE_PARTY: return strcat(c, "[Party] ", n, ": ", ctext);
		case CHATTYPE_AFK: return strcat(c, n, " is AFK: ", ctext);
	}
	return strcat(c, n, ": ", ctext);
};

// A yellow system line in the chat box (WoW's system message colour)
void(string msg) Chat_System =
{
	CSQC_WrapAndAddChat(strcat("^xFF0", msg));
};

// =========================================================
// NETWORK (CSQC_CHAT, called from CSQC_Parse_Event, cl_main.qc)
// =========================================================

void() Chat_Receive =
{
	float ctype = readbyte();
	string cname = readstring();
	string ctext = readstring();
	float spk;
	entity speaker = world;
	float afk = FALSE;

	if (ctype >= CHATTYPE_FROM_AFK) // the speaker is AFK
	{
		afk = TRUE;
		ctype -= CHATTYPE_FROM_AFK;
	}

	// say / yell carry the speaking player, for the chat bubble
	if (ctype == CHATTYPE_SAY || ctype == CHATTYPE_YELL)
	{
		spk = readentitynum();
		speaker = findfloat(world, entnum, spk);
	}

	if (speaker)
	{
		FloatingText_Add(speaker, ctext);
		localsound("misc/talk.wav");
	}

	if (ctype == CHATTYPE_WHISPER)
	{
		chat_last_tell = Chat_SetStr(chat_last_tell, cname); // for /r
		localsound("misc/talk.wav");
	}

	CSQC_WrapAndAddChat(Chat_FormatLine(ctype, cname, ctext, afk));
};

// =========================================================
// KEEPING THE CHAT OVER A MAP CHANGE (2026-12-26)
// Every map node is another server: the client connects again and the whole csprogs starts over, so the chat box
// came up empty. The lines, the open channel, the /r target and the typed history go through a small file.
// Written when the map is left (Chat_TransferSave), read back when the same character arrives by map transfer
// (Chat_TransferLoad) and emptied right after, so whispers don't stay on the disk. A normal login doesn't read it
// and empties it (Chat_TransferWipe, from Login_ClearCharacterState).
// =========================================================

#define CHAT_TRANSFER_FILE "chatlog"
#define CHAT_TRANSFER_HEAD "TREMORCHAT1"

float(string cmd) WG_Command; // cl_wargames.qc

void() Chat_TransferWipe =
{
	float f = fopen(CHAT_TRANSFER_FILE, FILE_WRITE);
	if (f < 0)
		return;
	fputs(f, "");
	fclose(f);
};

// From CSQC_WRITESPARM (the server is sending us to another map) and CSQC_Shutdown (lines that still came after it)
void() Chat_TransferSave =
{
	float f;
	float i;

	if (LOGIN_CHARACTER == "" || !chat_logged_in)
		return; // login screen: nothing to keep

	f = fopen(CHAT_TRANSFER_FILE, FILE_WRITE);
	if (f < 0)
		return;

	fputs(f, CHAT_TRANSFER_HEAD, "\n");
	fputs(f, LOGIN_CHARACTER, "\n");
	fputs(f, ftos(chat_sticky_type), "\n");
	fputs(f, chat_sticky_target, "\n");
	fputs(f, chat_last_tell, "\n");

	fputs(f, ftos(chat_hist_count), "\n");
	for (i = 0; i < chat_hist_count; i++)
	{
		fputs(f, ftos(chat_hist_type[i]), "\n");
		fputs(f, chat_hist_target[i], "\n");
		fputs(f, chat_hist_text[i], "\n");
	}

	// newest first, to the end of the file
	for (i = 0; i < MAX_CHAT_MSGS; i++)
	{
		if (chat_msgs[i] == "")
			break;
		fputs(f, chat_msgs[i], "\n");
	}
	fclose(f);
};

// From User_ResumeCharacter_MapTransfer (cl_login.qc)
void(string character) Chat_TransferLoad =
{
	float f;
	float i;
	float n;
	string line;

	chat_logged_in = TRUE;
	f = fopen(CHAT_TRANSFER_FILE, FILE_READ);
	if (f < 0)
		return;

	line = fgets(f);
	if (line != CHAT_TRANSFER_HEAD)
	{
		fclose(f);
		return;
	}
	line = fgets(f);
	if (line != character)
	{
		fclose(f);
		Chat_TransferWipe();
		return;
	}

	chat_sticky_type = stof(fgets(f));
	chat_sticky_target = Chat_SetStr(chat_sticky_target, fgets(f));
	chat_last_tell = Chat_SetStr(chat_last_tell, fgets(f));

	n = bound(0, stof(fgets(f)), CHAT_HISTORY);
	for (i = 0; i < n; i++)
	{
		chat_hist_type[i] = stof(fgets(f));
		chat_hist_target[i] = Chat_SetStr(chat_hist_target[i], fgets(f));
		chat_hist_text[i] = Chat_SetStr(chat_hist_text[i], fgets(f));
	}
	chat_hist_count = n;

	// Below whatever this map already said
	for (i = 0; i < MAX_CHAT_MSGS; i++)
	{
		if (chat_msgs[i] == "")
			break;
	}
	while (i < MAX_CHAT_MSGS)
	{
		line = fgets(f);
		if not(line) // end of the file
			break;
		if (line == "")
			continue;
		chat_msgs[i] = strzone(line);
		chat_msg_times[i] = time;
		i++;
	}
	fclose(f);
	chat_wrap_dirty = TRUE;
	Chat_TransferWipe();
};

// =========================================================
// INPUT BOX STATE
// =========================================================

// The box can be open: logged in, no menu open (the menus use the keyboard themselves)
float() ChatInput_Allowed =
{
	if (!getstatf(STAT_LOGGEDIN))
		return FALSE;
	if (getstatf(STAT_MENU) != MENU_OFF)
		return FALSE;
	return TRUE;
};

float() ChatInput_StickyType =
{
	if (chat_sticky_type == 0)
		return CHATTYPE_SAY;
	return chat_sticky_type;
};

// Channel of the box (a whisper needs a target, Say otherwise)
void(float ctype, string target) ChatInput_SetType =
{
	if (ctype == CHATTYPE_WHISPER)
	{
		if (target == "")
			ctype = CHATTYPE_SAY;
	}

	chat_input_type = ctype;
	if (ctype == CHATTYPE_WHISPER)
		chat_input_target = Chat_SetStr(chat_input_target, target);
	else
		chat_input_target = Chat_SetStr(chat_input_target, "");
};

// New text, cursor at its end
void(string t) ChatInput_SetText =
{
	float n = strlen(t); // before Chat_SetStr: t may be the old text

	chat_input_text = Chat_SetStr(chat_input_text, t);
	chat_input_cursor = n;
	chat_input_scroll = 0;
};

// The text changed by an edit, the cursor is set by the caller
void(string t) ChatInput_Replace =
{
	chat_input_text = Chat_SetStr(chat_input_text, t);
};

void(float ctype, string target, string t) ChatInput_Open =
{
	if (!ChatInput_Allowed())
		return;

	// Already open (e.g. right-click Whisper while typing): retarget the box
	// instead of silently doing nothing; typed text is kept unless t replaces it
	if (!chat_input_active)
		ChatInput_SetText(t);
	else if (t != "")
		ChatInput_SetText(t);
	chat_input_active = TRUE;
	chat_input_opened = time;
	chat_hist_pos = -1;
	ChatInput_SetType(ctype, target);
};

// Open once menus have closed. The friends-list Whisper button sends
// ShutDownMenus to the server, but STAT_MENU only clears when the stat
// replicates back -- calling ChatInput_Open in the same frame always saw
// MENU_SOCIAL and silently refused, so Whisper appeared to do nothing.
void(float ctype, string target, string t) ChatInput_OpenAfterMenus =
{
	if (ChatInput_Allowed())
	{
		ChatInput_Open(ctype, target, t);
		return;
	}
	if (!getstatf(STAT_LOGGEDIN))
		return;
	chat_pending_type = ctype;
	chat_pending_target = Chat_SetStr(chat_pending_target, target);
	chat_pending_text = Chat_SetStr(chat_pending_text, t);
	chat_pending_until = time + 5;
};

void() ChatInput_Close =
{
	chat_scroll = 0; // sending / closing snaps back to the newest line
	chat_scroll_unseen = 0;
	chat_input_active = FALSE;
	chat_hist_pos = -1;
	ChatInput_SetText("");
	SuiKeyboard_CloseTarget("chat_input");
};

// =========================================================
// HISTORY (Up / Down)
// =========================================================

void(float ctype, string target, string t) ChatInput_AddHistory =
{
	float i;

	if (t == "")
		return;

	// the same line again isn't stored twice in a row
	if (chat_hist_count > 0)
	{
		if (chat_hist_text[0] == t)
		{
			if (chat_hist_type[0] == ctype)
			{
				if (chat_hist_target[0] == target)
					return;
			}
		}
	}

	if (chat_hist_text[CHAT_HISTORY - 1] != "")
		strunzone(chat_hist_text[CHAT_HISTORY - 1]);
	if (chat_hist_target[CHAT_HISTORY - 1] != "")
		strunzone(chat_hist_target[CHAT_HISTORY - 1]);

	for (i = CHAT_HISTORY - 1; i > 0; i--)
	{
		chat_hist_text[i] = chat_hist_text[i - 1];
		chat_hist_target[i] = chat_hist_target[i - 1];
		chat_hist_type[i] = chat_hist_type[i - 1];
	}

	chat_hist_text[0] = strzone(t);
	chat_hist_target[0] = "";
	if (target != "")
		chat_hist_target[0] = strzone(target);
	chat_hist_type[0] = ctype;

	if (chat_hist_count < CHAT_HISTORY)
		chat_hist_count += 1;
};

// Show history line pos in the box, -1 = back to an empty line on the box's opening channel
void(float pos) ChatInput_LoadHistory =
{
	chat_hist_pos = pos;
	if (pos < 0)
	{
		ChatInput_SetType(ChatInput_StickyType(), chat_sticky_target);
		ChatInput_SetText("");
		return;
	}
	// A recalled party line comes back as Say once the party is gone, so Up + Enter
	// can't quietly re-stick party chat after a disband
	if (chat_hist_type[pos] == CHATTYPE_PARTY)
	{
		if (!chat_party_active)
		{
			ChatInput_SetType(CHATTYPE_SAY, "");
			ChatInput_SetText(chat_hist_text[pos]);
			return;
		}
	}
	ChatInput_SetType(chat_hist_type[pos], chat_hist_target[pos]);
	ChatInput_SetText(chat_hist_text[pos]);
};

// =========================================================
// COMMANDS
// =========================================================

// Channel of a slash command, 0 = not a channel command
float(string ccmd) ChatInput_ChannelCmd =
{
	if (ccmd == "/s" || ccmd == "/say")
		return CHATTYPE_SAY;
	if (ccmd == "/y" || ccmd == "/yell" || ccmd == "/sh" || ccmd == "/shout")
		return CHATTYPE_YELL;
	if (ccmd == "/e" || ccmd == "/em" || ccmd == "/me" || ccmd == "/emote")
		return CHATTYPE_EMOTE;
	if (ccmd == "/g" || ccmd == "/guild")
		return CHATTYPE_GUILD;
	if (ccmd == "/o" || ccmd == "/officer" || ccmd == "/osay")
		return CHATTYPE_OFFICER;
	if (ccmd == "/1" || ccmd == "/zone" || ccmd == "/general")
		return CHATTYPE_ZONE;
	if (ccmd == "/p")
		return CHATTYPE_PARTY;
	return 0;
};

float(string ccmd) ChatInput_IsWhisperCmd =
{
	return (ccmd == "/w" || ccmd == "/whisper" || ccmd == "/t" || ccmd == "/tell" || ccmd == "/msg" || ccmd == "/send");
};

float(string ccmd) ChatInput_IsReplyCmd =
{
	return (ccmd == "/r" || ccmd == "/reply");
};

// "/wave" ... : emote id + 1, 0 = not an emote
float(string ccmd) ChatInput_EmoteCmd =
{
	float i;

	// other words for the same thing
	if (ccmd == "/hi" || ccmd == "/hello")
		ccmd = "/wave";
	else if (ccmd == "/thanks" || ccmd == "/ty" || ccmd == "/thankyou")
		ccmd = "/thank";
	else if (ccmd == "/lol" || ccmd == "/haha")
		ccmd = "/laugh";
	else if (ccmd == "/applaud")
		ccmd = "/clap";
	else if (ccmd == "/sob")
		ccmd = "/cry";
	for (i = 0; i < EMOTE_COUNT; i++)
	{
		if (ccmd == strcat("/", strtolower(Emote_Name(i))))
			return i + 1;
	}
	return 0;
};

void() ChatInput_Help =
{
	float i;
	string emotes = "";

	for (i = 0; i < EMOTE_COUNT; i++)
	{
		if (i > 0)
			emotes = strcat(emotes, " ");
		emotes = strcat(emotes, "/", strtolower(Emote_Name(i)));
	}

	Chat_System("Chat: Enter talks on the last channel used, Up / Down bring back earlier lines.");
	Chat_System("Mouse wheel over the chat box (or PgUp / PgDn while typing) scrolls past messages.");
	Chat_System("/s say, /y yell, /e emote, /1 zone (everyone on this map)");
	Chat_System("/g guild, /o officer, /p party");
	Chat_System("/party invite|kick|promote <name>, /party leave, /party disband");
	Chat_System("/w <name> <message> whisper, /r <message> reply");
	Chat_System("/afk [message] away from keyboard: marks your name and answers whispers. /afk again or moving ends it");
	Chat_System("/played total and session play time");
	Chat_System("/pvp [on|off] flick open-world PvP on or off (not in towns, not mid-fight)");
	Chat_System("/stuck free yourself if you can't move (once every 30 minutes, not in combat)");
	Chat_System("/wargames Deathmatch and Capture the Flag, from anywhere in the open land. /leavebattle to get out of one");
	Chat_System("/kick <name> [reason], /ban <name> [reason], /unban <name> (admins only)");
	Chat_System(strcat("Emotes: ", emotes));
};

// The last channel used is the one the box opens on next time (yell and emote aren't kept, like WoW)
void(float ctype, string target) ChatInput_MakeSticky =
{
	if (ctype == CHATTYPE_YELL || ctype == CHATTYPE_EMOTE)
		return;

	chat_sticky_type = ctype;
	if (ctype == CHATTYPE_WHISPER)
		chat_sticky_target = Chat_SetStr(chat_sticky_target, target);
	else
		chat_sticky_target = Chat_SetStr(chat_sticky_target, "");
};

// Party membership changed (CSQC_PARTY, cl_social.qc). Leaving, being kicked, or the party
// disbanding (an empty party state covers all three) drops a party chat back to Say, so the
// next line doesn't go to a party that no longer exists. Only party is touched: a guild or
// whisper channel the player chose stays chosen, in the open box and as the sticky channel.
void(float inparty) ChatInput_PartyState =
{
	chat_party_active = inparty;
	if (inparty)
		return;

	if (chat_sticky_type == CHATTYPE_PARTY)
		ChatInput_MakeSticky(CHATTYPE_SAY, "");
	if (chat_input_active)
	{
		if (chat_input_type == CHATTYPE_PARTY)
			ChatInput_SetType(CHATTYPE_SAY, ""); // the typed text is kept, only the channel changes
	}
};

// Send a message to a channel (sv_chat.qc checks everything again)
void(float ctype, string target, string msg) ChatInput_SendTo =
{
	msg = strtrim(msg);
	if (msg == "")
		return;
	if (strlen(msg) > CHAT_MAX_CHARS)
		msg = substring(msg, 0, CHAT_MAX_CHARS);

	if (ctype == CHATTYPE_WHISPER)
	{
		if (target == "")
			return;
		sendevent("ChatWhisper", "ss", target, msg);
	}
	else
		sendevent("Chat", "fs", ctype, msg);

	ChatInput_MakeSticky(ctype, target);
};

// Enter: send the line or run its command. A channel command on its own switches the box and keeps it open.
void() ChatInput_Submit =
{
	string line = strtrim(chat_input_text);
	float ltype = chat_input_type;
	string ltarget = chat_input_target;
	float sp;
	string lcmd;
	string lrest;
	float lchan;
	string wname;
	string wmsg;
	float emote;

	if (line == "")
	{
		ChatInput_Close();
		return;
	}

	ChatInput_AddHistory(ltype, ltarget, line);

	// Plain text: the box's channel
	if (substring(line, 0, 1) != "/")
	{
		ChatInput_SendTo(ltype, ltarget, line);
		ChatInput_Close();
		return;
	}

	// A command: "/cmd rest"
	sp = strstrofs(line, " ", 0);
	if (sp < 0)
	{
		lcmd = strtolower(line);
		lrest = "";
	}
	else
	{
		lcmd = strtolower(substring(line, 0, sp));
		lrest = strtrim(substring(line, sp + 1, -1));
	}

	lchan = ChatInput_ChannelCmd(lcmd);
	if (lchan)
	{
		if (lrest == "")
		{
			ChatInput_SetType(lchan, "");
			ChatInput_SetText("");
			return;
		}
		ChatInput_SendTo(lchan, "", lrest);
		ChatInput_Close();
		return;
	}

	if (ChatInput_IsWhisperCmd(lcmd))
	{
		if (lrest == "")
		{
			Chat_System("Usage: /w <name> <message>");
			ChatInput_Close();
			return;
		}

		sp = strstrofs(lrest, " ", 0);
		if (sp < 0)
		{
			wname = lrest;
			wmsg = "";
		}
		else
		{
			wname = substring(lrest, 0, sp);
			wmsg = strtrim(substring(lrest, sp + 1, -1));
		}

		if (wmsg == "")
		{
			ChatInput_SetType(CHATTYPE_WHISPER, wname); // "/w Name": a Tell box for them
			ChatInput_SetText("");
			return;
		}
		ChatInput_SendTo(CHATTYPE_WHISPER, wname, wmsg);
		ChatInput_Close();
		return;
	}

	if (ChatInput_IsReplyCmd(lcmd))
	{
		if (chat_last_tell == "")
		{
			Chat_System("Nobody has whispered you yet.");
			ChatInput_Close();
			return;
		}
		if (lrest == "")
		{
			ChatInput_SetType(CHATTYPE_WHISPER, chat_last_tell);
			ChatInput_SetText("");
			return;
		}
		ChatInput_SendTo(CHATTYPE_WHISPER, chat_last_tell, lrest);
		ChatInput_Close();
		return;
	}

	emote = ChatInput_EmoteCmd(lcmd);
	if (emote)
	{
		sendevent("SocialEmote", "f", emote - 1); // the Social screen's emotes (sv_social.qc)
		ChatInput_Close();
		return;
	}

	if (lcmd == "/help" || lcmd == "/?" || lcmd == "/chathelp")
	{
		ChatInput_Help();
		ChatInput_Close();
		return;
	}

	// /played: ask the server for the play-time report. Sent as a plain say line —
	// the server intercepts it before any channel dispatch — and never through
	// ChatInput_SendTo, so it doesn't change the sticky channel. Arguments ignored.
	if (lcmd == "/party")
	{
		sendevent("Chat", "fs", CHATTYPE_SAY, line);
		ChatInput_Close();
		return;
	}

	if (lcmd == "/played")
	{
		sendevent("Chat", "fs", CHATTYPE_SAY, "/played");
		ChatInput_Close();
		return;
	}

	// /pvp [on|off]: kept as typed for the server, sent like /played (the
	// server intercepts it before any channel dispatch and answers privately)
	if (lcmd == "/pvp")
	{
		sendevent("Chat", "fs", CHATTYPE_SAY, line);
		ChatInput_Close();
		return;
	}

	// /afk [message]: kept as typed for the server, sent like /played
	if (lcmd == "/afk")
	{
		sendevent("Chat", "fs", CHATTYPE_SAY, line);
		ChatInput_Close();
		return;
	}

	// /stuck: ask the server to free us. Sent as a plain say line like /played (the server intercepts it
	// before any channel dispatch), so it doesn't change the sticky channel. Arguments ignored.
	if (WG_Command(lcmd)) // cl_wargames.qc
	{
		ChatInput_Close();
		return;
	}
	if (lcmd == "/stuck")
	{
		sendevent("Chat", "fs", CHATTYPE_SAY, "/stuck");
		ChatInput_Close();
		return;
	}

	Chat_System(strcat("Unknown command ", Chat_Escape(lcmd), ". Type /help for the chat commands."));
	ChatInput_Close();
};

// A space was just typed at the end: "/g ", "/w Name ", "/r " ... switch the channel right away (WoW)
void() ChatInput_CheckSwitch =
{
	float len = strlen(chat_input_text);
	string body;
	float sp;
	string lcmd;
	float lchan;
	string wname;

	if (len < 3)
		return;
	if (substring(chat_input_text, 0, 1) != "/")
		return;
	if (chat_input_cursor != len)
		return;
	if (substring(chat_input_text, len - 1, 1) != " ")
		return;

	body = substring(chat_input_text, 0, len - 1); // without the space

	sp = strstrofs(body, " ", 0);
	if (sp < 0)
	{
		lcmd = strtolower(body);
		lchan = ChatInput_ChannelCmd(lcmd);
		if (lchan)
		{
			ChatInput_SetType(lchan, "");
			ChatInput_SetText("");
			return;
		}
		if (ChatInput_IsReplyCmd(lcmd))
		{
			if (chat_last_tell != "")
			{
				ChatInput_SetType(CHATTYPE_WHISPER, chat_last_tell);
				ChatInput_SetText("");
			}
		}
		return;
	}

	// "/w Name "
	lcmd = strtolower(substring(body, 0, sp));
	if (!ChatInput_IsWhisperCmd(lcmd))
		return;
	wname = substring(body, sp + 1, -1);
	if (wname == "")
		return;
	if (strstrofs(wname, " ", 0) >= 0)
		return;

	ChatInput_SetType(CHATTYPE_WHISPER, wname);
	ChatInput_SetText("");
};

// =========================================================
// EDITING
// =========================================================

void(float c) ChatInput_Insert =
{
	float len = strlen(chat_input_text);
	float cur = chat_input_cursor;

	if (len >= CHAT_INPUT_MAX)
		return;

	ChatInput_Replace(strcat(substring(chat_input_text, 0, cur), chr2str(c), substring(chat_input_text, cur, len - cur)));
	chat_input_cursor = cur + 1;

	if (c == 32)
		ChatInput_CheckSwitch();
};

void() ChatInput_Backspace =
{
	float len = strlen(chat_input_text);
	float cur = chat_input_cursor;

	if (cur <= 0)
		return;

	ChatInput_Replace(strcat(substring(chat_input_text, 0, cur - 1), substring(chat_input_text, cur, len - cur)));
	chat_input_cursor = cur - 1;
};

void() ChatInput_Delete =
{
	float len = strlen(chat_input_text);
	float cur = chat_input_cursor;

	if (cur >= len)
		return;

	ChatInput_Replace(strcat(substring(chat_input_text, 0, cur), substring(chat_input_text, cur + 1, len - cur - 1)));
};

// =========================================================
// HOOKS (cl_main.qc CSQC_ConsoleCommand / CSQC_InputEvent / CSQC_WorldLoaded, cl_player.qc Player_Screen)
// =========================================================

// The chat key binds. TRUE = it was one of them.
float(string ccmd) ChatInput_Command =
{
	if (ccmd == "chat_open")
	{
		ChatInput_Open(ChatInput_StickyType(), chat_sticky_target, "");
		return TRUE;
	}
	if (ccmd == "chat_slash")
	{
		ChatInput_Open(ChatInput_StickyType(), chat_sticky_target, "/");
		return TRUE;
	}
	if (ccmd == "chat_reply")
	{
		if (chat_last_tell != "")
			ChatInput_Open(CHATTYPE_WHISPER, chat_last_tell, "");
		else
			ChatInput_Open(ChatInput_StickyType(), chat_sticky_target, "");
		return TRUE;
	}
	return FALSE;
};

// Keys while the box is open. TRUE = used up (no bind runs).
float(float evtype, float scanx, float chary) ChatInput_InputEvent =
{
	float len;

	if (!chat_input_active)
		return FALSE;
	if (!ChatInput_Allowed())
	{
		ChatInput_Close(); // a menu opened, or logged out
		return FALSE;
	}

	// Releases go through: a movement key held when the box opened must still stop the player
	if (evtype != IE_KEYDOWN)
		return FALSE;

	// Controller keys while the on-screen keyboard is closed (it is routed before chat when open):
	// Start / A reopen it, B / Back closes the box. Every pad press is paired with its release.
	if (SuiKeyboard_IsPadKey(scanx))
	{
		SuiKeyboard_EatKey(scanx);
		if (scanx == K_GP_B || scanx == K_GP_VIEW)
			ChatInput_Close();
		else if (scanx == K_GP_A || scanx == K_GP_MENU)
			SuiKeyboard_Open("chat_input");
		return TRUE;
	}

	// The mouse still clicks / targets, F1 - F12 still use the hotbar
	if (scanx >= K_MOUSE1)
	{
		if (scanx <= K_MOUSE10)
			return FALSE;
	}
	if (scanx >= K_F1)
	{
		if (scanx <= K_F12)
			return FALSE;
	}

	// A character without a key in the frame the box opened is the key that opened it ("/", Enter),
	// when the engine sends the character apart from the key press: don't type it twice
	if (scanx == 0)
	{
		if (time == chat_input_opened)
			return TRUE;
	}

	if (scanx == K_ESCAPE || chary == 27)
	{
		ChatInput_Close();
		return TRUE;
	}
	if (scanx == K_ENTER || scanx == K_KP_ENTER || chary == 13)
	{
		ChatInput_Submit();
		return TRUE;
	}
	if (scanx == K_BACKSPACE || chary == 8)
	{
		ChatInput_Backspace();
		return TRUE;
	}
	if (scanx == K_DEL)
	{
		ChatInput_Delete();
		return TRUE;
	}

	len = strlen(chat_input_text);
	if (scanx == K_LEFTARROW)
	{
		if (chat_input_cursor > 0)
			chat_input_cursor -= 1;
		return TRUE;
	}
	if (scanx == K_RIGHTARROW)
	{
		if (chat_input_cursor < len)
			chat_input_cursor += 1;
		return TRUE;
	}
	if (scanx == K_HOME)
	{
		chat_input_cursor = 0;
		return TRUE;
	}
	if (scanx == K_END)
	{
		chat_input_cursor = len;
		return TRUE;
	}
	if (scanx == K_UPARROW)
	{
		if (chat_hist_pos + 1 < chat_hist_count)
			ChatInput_LoadHistory(chat_hist_pos + 1);
		return TRUE;
	}
	if (scanx == K_DOWNARROW)
	{
		if (chat_hist_pos >= 0)
			ChatInput_LoadHistory(chat_hist_pos - 1);
		return TRUE;
	}
	if (scanx == K_PGUP)
	{
		chat_scroll += CHAT_VISIBLE_LINES - 1; // a page of history (clamped when drawn)
		return TRUE;
	}
	if (scanx == K_PGDN)
	{
		chat_scroll -= CHAT_VISIBLE_LINES - 1;
		if (chat_scroll < 0)
			chat_scroll = 0;
		return TRUE;
	}

	// Printable characters (plain ASCII, like the other text fields)
	if (chary >= 32)
	{
		if (chary < 127)
		{
			ChatInput_Insert(chary);
			return TRUE;
		}
	}

	return TRUE; // anything else (Tab, Shift, Ctrl ...) does nothing while typing
};

// Header of the box: the channel the line goes to
string() ChatInput_Header =
{
	switch (chat_input_type)
	{
		case CHATTYPE_YELL: return "Yell: ";
		case CHATTYPE_EMOTE: return "Emote: ";
		case CHATTYPE_GUILD: return "Guild: ";
		case CHATTYPE_OFFICER: return "Officer: ";
		case CHATTYPE_WHISPER: return strcat("Tell ", Chat_Escape(chat_input_target), ": ");
		case CHATTYPE_ZONE: return "1. Zone: ";
		case CHATTYPE_PARTY: return "Party: ";
	}
	return "Say: ";
};

// Start of every HUD frame (Player_Screen): the box closes as soon as a menu opens or the player logs out
void() ChatInput_BeginFrame =
{
	float ch;
	float scan;
	float ptype;
	string ptarget;
	string ptext;

	// Queued open (friends-list Whisper): fire as soon as the menu stat clears
	if (chat_pending_type)
	{
		if (!getstatf(STAT_LOGGEDIN) || time > chat_pending_until)
		{
			chat_pending_type = 0;
			chat_pending_target = Chat_SetStr(chat_pending_target, "");
			chat_pending_text = Chat_SetStr(chat_pending_text, "");
		}
		else if (ChatInput_Allowed())
		{
			ptype = chat_pending_type;
			ptarget = chat_pending_target;
			ptext = chat_pending_text;
			chat_pending_type = 0;
			chat_pending_target = "";
			chat_pending_text = "";
			ChatInput_Open(ptype, ptarget, ptext);
			if (ptarget != "")
				strunzone(ptarget);
			if (ptext != "")
				strunzone(ptext);
		}
	}

	if (!chat_input_active)
		SuiKeyboard_CloseTarget("chat_input"); // never leave the overlay up for a closed box
	else if (!ChatInput_Allowed())
		ChatInput_Close();
	else
	{
		// Controller edits from the shared on-screen keyboard (sui_keyboard.qc)
		SuiKeyboard_TargetSeen("chat_input");
		while (SuiKeyboard_GetEdit("chat_input", ch, scan))
		{
			if (ch == 27) // B / Escape: cancel the box
			{
				ChatInput_Close();
				return;
			}
			if (ch == 13) // Done: send / run the command
			{
				ChatInput_Submit();
				if (!chat_input_active)
					return;
			}
			else if (ch == 8) // backspace
				ChatInput_Backspace();
			else if (ch >= 32)
			{
				if (ch < 127)
					ChatInput_Insert(ch);
			}
		}
	}
};

// The input box, over the bottom of the chat box (Draw_ChatLog leaves that line free)
void() ChatInput_Draw =
{
	vector bpos;
	vector bsize;
	vector epos;
	vector esize;
	vector fs = MENU_TEXT_SMALL;
	vector rgb;
	float h;
	float pad;
	float tx;
	float ty;
	float avail;
	float cx;
	string header;

	if (!chat_input_active)
		return;
	if (!ChatInput_Allowed())
	{
		ChatInput_Close();
		return;
	}

	bsize = ChatBox_Size();
	bpos = ChatBox_Pos();
	h = UI(14);
	pad = UI(3);
	epos = [bpos_x, bpos_y + bsize_y - h];
	esize = [bsize_x, h];
	rgb = ChatType_RGB(chat_input_type);

	drawfill(epos, esize, '0 0 0', 0.8, 0);
	drawfill(epos, [esize_x, 1], rgb, 0.6, 0); // top edge in the channel's colour

	header = ChatInput_Header();
	tx = epos_x + pad;
	ty = epos_y + (h - fs_y) * 0.5;
	drawstring([tx, ty], header, fs, rgb, 1, 0);
	tx = tx + stringwidth(header, TRUE, fs);

	avail = epos_x + esize_x - pad - tx;
	if (avail < fs_x * 2)
		avail = fs_x * 2;

	// Scroll so the cursor stays in view ...
	if (chat_input_scroll > chat_input_cursor)
		chat_input_scroll = chat_input_cursor;
	while (chat_input_scroll < chat_input_cursor)
	{
		if (stringwidth(Chat_Escape(substring(chat_input_text, chat_input_scroll, chat_input_cursor - chat_input_scroll)), TRUE, fs) <= avail - 2)
			break;
		chat_input_scroll += 1;
	}
	// ... and back when the text left of it fits again
	while (chat_input_scroll > 0)
	{
		if (stringwidth(Chat_Escape(substring(chat_input_text, chat_input_scroll - 1, -1)), TRUE, fs) > avail - 2)
			break;
		chat_input_scroll -= 1;
	}

	drawsetcliparea(tx, epos_y, avail, h);
	drawstring([tx, ty], Chat_Escape(substring(chat_input_text, chat_input_scroll, -1)), fs, rgb, 1, 0);

	cx = tx + stringwidth(Chat_Escape(substring(chat_input_text, chat_input_scroll, chat_input_cursor - chat_input_scroll)), TRUE, fs);
	if (time - chat_input_opened - floor(time - chat_input_opened) < 0.5) // blinks once a second
		drawfill([cx, ty], [1, fs_y], rgb, 1, 0);
	drawresetcliparea();
};

// Old configs: the say / say_team prompt keys are unbound, Enter and "/" open the chat if they're free
void() Chat_MigrateBinds =
{
	float keynum;

	_sui_unbind("messagemode"); // sui_sys.qc: unbinds every key bound to the command
	_sui_unbind("messagemode2");

	if (tokenize(findkeysforcommandex("chat_open")) == 0)
	{
		keynum = stringtokeynum("ENTER");
		if (keynum >= 0)
		{
			if (getkeybind(keynum) == "")
				localcmd("bind ENTER \"chat_open\"\n");
		}
	}

	if (tokenize(findkeysforcommandex("chat_slash")) == 0)
	{
		keynum = stringtokeynum("/");
		if (keynum >= 0)
		{
			if (getkeybind(keynum) == "")
				localcmd("bind \"/\" \"chat_slash\"\n");
		}
	}
};

// =========================================================
// SCROLLBACK (mouse wheel, called from CSQC_InputEvent in cl_main.qc)
// =========================================================

// TRUE = the wheel scrolled the chat history and is used up. It scrolls while the input
// box is open (anywhere), or with the cursor over the chat box in cursor mode. Menus keep
// the wheel for their own scroll views. Three lines a notch, like a desktop chat.
float(float evtype, float scanx) Chat_ScrollInput =
{
	vector pos;
	vector size;

	if (evtype != IE_KEYDOWN)
		return FALSE;
	if (scanx != K_MWHEELUP)
	{
		if (scanx != K_MWHEELDOWN)
			return FALSE;
	}
	if (!getstatf(STAT_LOGGEDIN))
		return FALSE;
	if (getstatf(STAT_MENU) != MENU_OFF)
		return FALSE;

	if (!chat_input_active)
	{
		if (!cursor_mode)
			return FALSE;
		pos = ChatBox_Pos();
		size = ChatBox_Size();
		if (cursor_pos_x < pos_x)
			return FALSE;
		if (cursor_pos_x > pos_x + size_x)
			return FALSE;
		if (cursor_pos_y < pos_y)
			return FALSE;
		if (cursor_pos_y > pos_y + size_y)
			return FALSE;
	}

	if (scanx == K_MWHEELUP)
		chat_scroll += 3; // clamped to the history when drawn (Draw_ChatLog)
	else
	{
		chat_scroll -= 3;
		if (chat_scroll < 0)
			chat_scroll = 0;
	}
	return TRUE;
};
