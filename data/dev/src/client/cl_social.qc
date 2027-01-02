//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false"): never put a call
// with side effects, or an index that's only valid when the left side is true, on the right of them.
//
// Social (2026-12-04): the Social screen (Friends / Guild / Emotes tabs), the right-click player menu,
// the inspect window and the guild invitation dialog. Server side: sv_social.qc. Shared: enums.qc.
//
// - "Social" HUD button / "show_social" (key O) opens the screen, like the Quest Log.
// - In cursor mode (no menu open), right-click a player: Inspect, Add / Remove Friend, Invite to Guild.
// - Right-click a friend on the Friends tab (left-click just selects): a small menu with Invite to Party (online friends;
//   greyed with the reason when offline / already in the party / party full / not the leader),
//   Whisper, Invite to Guild and Remove Friend. The party invite itself is the same
//   CSEv_PartyInvite_s the right-click menu uses, so it works cross-map and the server validates.
// - Left-click a player in cursor mode: their target frame (name / level / health / mana, like a
//   party frame) shows top-left, under the party frames. Click empty ground, right-click empty
//   ground, or Escape clears it.
// - Right-click a party frame (top-left): the leader gets Promote to Leader / Remove from Party
//   (works for members on other maps too), anyone gets Inspect for a same-map member.
// - Guild names are drawn under player names as <Guild Name> (Draw_NameTag_ChatBubble, cl_hud.qc).
// - While a text field of the Social screen has the keyboard, keys type into it instead of running their
//   binds (Social_KeyDown), and Enter submits it (Social_EnterKey).
//

void(string msg) CSQC_WrapAndAddChat; // cl_main.qc

#define SOCIAL_TAB_FRIENDS 0
#define SOCIAL_TAB_GUILD 1
#define SOCIAL_TAB_EMOTES 2
#define SOCIAL_TAB_MARRIAGE 3

#define SOCIAL_CONFIRM_LEAVE 1
#define SOCIAL_CONFIRM_DISBAND 2
#define SOCIAL_CONFIRM_KICK 3
#define SOCIAL_CONFIRM_LEADER 4
#define SOCIAL_CONFIRM_UNFRIEND 5
#define SOCIAL_CONFIRM_PARTYLEAVE 6
#define SOCIAL_CONFIRM_PARTYDISBAND 7

#define SOCIAL_PICK_DIST 1250 // same as the name tags (Draw_NameTag_ChatBubble)
#define SOCIAL_SKILLS 24 // SkillName / SkillValue (cl_hud.qc), same order as the inspect packet

// ---- Friends (CSQC_SOCIAL_FRIENDS / CSQC_SOCIAL_FRIEND, updated by CSQC_SOCIAL_PRESENCE)
float social_friend_count;
float social_friend_expected;
string social_friend_name[SOCIAL_MAX_FRIENDS];
float social_friend_online[SOCIAL_MAX_FRIENDS];
float social_friend_level[SOCIAL_MAX_FRIENDS];
string social_friend_zone[SOCIAL_MAX_FRIENDS];
float social_friend_order[SOCIAL_MAX_FRIENDS]; // display order, online first
string social_friend_sel; // selected friend's name
float social_friend_menu_open; // right-click friend menu (Invite to Party / Whisper / ...)
string social_friend_menu_name;
vector social_friend_menu_pos; // anchor, relative to the Social screen frame
float social_friend_rclick; // right-click pending, consumed by the Friends tab draw (hovered row)

// ---- Guild (CSQC_SOCIAL_GUILD / CSQC_SOCIAL_GMEMBER)
string social_guild; // "" = not in a guild
string social_guild_motd;
float social_guild_rank;
float social_gm_total; // members of the guild (from the header, also without the roster)
float social_gm_count; // roster entries received
float social_gm_expected;
string social_gm_name[GUILD_MAX_MEMBERS];
float social_gm_rank[GUILD_MAX_MEMBERS];
float social_gm_online[GUILD_MAX_MEMBERS];
float social_gm_level[GUILD_MAX_MEMBERS];
string social_gm_zone[GUILD_MAX_MEMBERS];
float social_gm_order[GUILD_MAX_MEMBERS]; // display order: online first, then by rank
float social_gm_dirty; // roster changed, sort again
string social_gm_sel; // selected member's name

// ---- Guild invitation (CSQC_SOCIAL_INVITE)
string social_invite_guild; // "" = none
string social_invite_from;
float social_invite_time;

// ---- Marriage (CSQC_SOCIAL_MARRIAGE / CSQC_SOCIAL_PROPOSE / CSQC_SOCIAL_DIVORCE)
string social_spouse; // your own spouse, "" = unmarried
float social_marriage_days; // days married (0 if unmarried)
float social_marriage_tp; // seconds until teleport is available again (0 = ready, 0 if unmarried)
float social_marriage_tp_received; // client time the last marriage state arrived (for the cooldown countdown)
float social_spouse_online; // 1 = spouse online on this node, 0 = not
string social_spouse_zone; // spouse's zone name ("" if offline or none)
float social_spouse_dist; // units between the two players, whole units (-1 if offline)
float food_icon_type;
float food_icon_finished;
string marriage_propose_from; // "" = no proposal pending
float marriage_propose_time;
string marriage_divorce_from; // "" = no divorce request pending
// ---- Sparring (CSQC_SOCIAL_SPAR_CHALLENGE / CSQC_SOCIAL_SPAR)
string spar_challenge_from; // "" = no spar challenge pending
float spar_challenge_time;
float spar_start; // time the spar becomes active (countdown ends)
float marriage_divorce_time;

// ---- Party (CSQC_PARTY / CSQC_PARTY_INVITE)
float party_count; // 0 = not in a party
string party_leader_name;
string party_member_name[PARTY_MAX];
float party_member_leader[PARTY_MAX];
float party_member_samemap[PARTY_MAX];
float party_member_inrange[PARTY_MAX];
float party_member_level[PARTY_MAX];
float party_member_hp[PARTY_MAX];
float party_member_maxhp[PARTY_MAX];
float party_member_mana[PARTY_MAX];
float party_member_maxmana[PARTY_MAX];
string party_member_zone[PARTY_MAX];
float party_member_x[PARTY_MAX]; // overworld position for the world map dot
float party_member_y[PARTY_MAX]; // (same map only; samemap 0 = no dot)
string party_invite_from; // "" = no invitation pending
float party_invite_time;
string party_target_name; // left-clicked party frame (selected member)

// Party frame geometry (top-left), shared by Social_DrawPartyFrames and the
// right-click hit test in Social_PartyFrameRightClick. Raw UI units.
#define PARTY_FRAME_X 8
#define PARTY_FRAME_Y 8
#define PARTY_FRAME_W 150
#define PARTY_FRAME_H 34
#define PARTY_FRAME_GAP 4

// ---- Target frame (left-click a player in cursor mode)
string target_frame_name; // "" = no target frame
#define TARGET_FRAME_W 170
#define TARGET_FRAME_H 34
// Top-left, in the party-frame column: solo it takes the party frames' own
// anchor (PARTY_FRAME_X/Y); in a party it stacks below the member frames
// and their Leave/Disband button row, so it never covers them. The buff
// column is middle-left and chat/event log bottom-left, well clear of the
// stack except that a full party already reaches the buff column's top
// when many buffs are up (pre-existing, party frames included).

// ---- Inspect window (CSQC_SOCIAL_INSPECT)
float social_inspect_open;
string si_name, si_guild, si_gender;
float si_level, si_health, si_maxhealth, si_maxmana, si_armor, si_helmet;
float si_atmin, si_atmax, si_atspeed, si_attype, si_projmin, si_projmax, si_block, si_spmin, si_spmax, si_pvp;
string si_mainhand, si_offhand, si_armorname, si_helmetname, si_spell;
string si_greavesname, si_capename, si_bootsname, si_shouldersname, si_glovesname; // (2026-12-07)
float si_greaves, si_cape, si_boots, si_shoulders, si_gloves;
string si_ring1name, si_ring2name, si_necklacename; // (2026-12-08)
float si_ring1, si_ring2, si_necklace;
float si_renown, si_reapermarks, si_mana; // Renown, Reaper Marks, current mana (2026-12-08)
string si_spouse; // spouse (2026-12-08)
float si_skill[SOCIAL_SKILLS];

// ---- Right-click player menu
float social_ctx_open;
float social_ctx_party_frame; // menu was opened from a party frame: party rows (+ same-map Inspect) only
string social_ctx_name;
string social_ctx_guild;
float social_ctx_level;
vector social_ctx_pos; // top-left, screen coordinates
vector social_ctx_size;

// ---- Social screen
float social_tab;
string social_in_friend;
float social_cur_friend;
string social_in_gname;
float social_cur_gname;
string social_in_invite;
float social_cur_invite;
string social_in_motd;
float social_cur_motd;
float social_motd_editing;
float social_confirm; // SOCIAL_CONFIRM_*, 0 = no question open
string social_confirm_name;
vector social_friend_scroll;
vector social_roster_scroll;
string social_focus_id; // text field that has the keyboard ("" = none), see Social_FocusedField
float social_focus_frame;
string social_submit_id; // Enter was pressed in this field (Social_EnterKey), handled while drawing
float social_last_menu;
string social_cursor_key; // key name for "toggle_cursor", shown on the invitation dialog
float social_cursor_key_next;

// =========================================================
// HELPERS
// =========================================================

float(string a, string b) Social_SameName =
{
	return (strtolower(a) == strtolower(b));
};

float(string pname) Party_MemberIndex =
{
	float i;
	for (i = 0; i < party_count; i++)
	{
		if (Social_SameName(party_member_name[i], pname))
			return i;
	}
	return -1;
};

// The local player's character name, "" if the local player entity isn't here yet
string() Social_LocalName =
{
	entity e;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.entnum == player_localentnum)
			return e.netname;
	}
	return "";
};

// TRUE when we lead the party (client-side gate for the rows; the server
// enforces it again in CSEv_PartyKick_s / CSEv_PartyPromote_s)
float() Party_LocalIsLeader =
{
	string lname;

	if (party_count <= 0)
		return FALSE;
	lname = Social_LocalName();
	if (lname == "")
		return FALSE;
	return Social_SameName(lname, party_leader_name);
};

float() Party_InvitePending =
{
	if (party_invite_from == "")
		return FALSE;
	return (time < party_invite_time + PARTY_INVITE_TIME);
};

void(float accept) Social_AnswerParty =
{
	sendevent("PartyAnswer", "f", accept);
	party_invite_from = "";
};

float(string pname) Social_FriendIndex =
{
	float i;

	for (i = 0; i < social_friend_count; i++)
	{
		if (Social_SameName(social_friend_name[i], pname))
			return i;
	}
	return -1;
};

float(string pname) Social_MemberIndex =
{
	float i;

	for (i = 0; i < social_gm_count; i++)
	{
		if (Social_SameName(social_gm_name[i], pname))
			return i;
	}
	return -1;
};

// Officers and the Guild Master can invite
float() Social_CanInvite =
{
	if (social_guild == "")
		return FALSE;
	return (social_guild_rank >= GUILD_RANK_OFFICER);
};

vector() Social_TextSize =
{
	return MENU_TEXT_SMALL * UI_TextScale();
};

void(vector pos, string text) Social_Text =
{
	sui_text(pos, Social_TextSize(), text, MENU_TEXT_1, 1, 0);
};

// Shorten text with "..." until it fits maxw
string(string s, float maxw) Social_Fit =
{
	vector tsize = Social_TextSize();
	float n;
	string cut;

	if (stringwidth(s, TRUE, tsize) <= maxw)
		return s;

	n = strlen(s);
	while (n > 0)
	{
		n = n - 1;
		cut = strcat(substring(s, 0, n), "^7...");
		if (stringwidth(cut, TRUE, tsize) <= maxw)
			return cut;
	}
	return "";
};

// A selectable list row: hover / selected highlight, TRUE when clicked
float(string id, vector pos, vector size, float selected) Social_Row =
{
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);

	if (selected)
		sui_fill([0, 0], size, MENU_HIGHLIGHT, 0.35, 0);
	else if (sui_is_hovered(id))
		sui_fill([0, 0], size, MENU_HIGHLIGHT, 0.15, 0);

	sui_action_element([0, 0], size, id, sui_noop);
	sui_pop_frame();

	return sui_is_clicked(id);
};

// Same look as my_button, but dimmed and not clickable (like HUD_DisabledButton)
void(vector pos, vector size, string text) Social_DisabledButton =
{
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BUTTON, 0.3, 0);
	sui_border_box([0, 0], size, 1, MENU_TEXT_2, 0.25, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], MENU_TEXT_SMALL, text, MENU_TEXT_2, 0.6, 0);
	sui_pop_frame();
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
};

// Call right after a text field's text_input_control: remembers that it has the keyboard
void(string id) Social_TrackFocus =
{
	if (sui_is_last_clicked(id))
	{
		social_focus_id = id;
		social_focus_frame = framecount;
	}
};

// The Social screen text field that has the keyboard, "" if none (only valid while the screen is drawn)
string() Social_FocusedField =
{
	if (social_focus_frame < framecount - 1)
		return "";
	return social_focus_id;
};

// Enter was pressed in this field: TRUE once
float(string id) Social_Submitted =
{
	if (social_submit_id == id)
	{
		social_submit_id = "";
		return TRUE;
	}
	if (SuiKeyboard_TakeSubmit(id))
		return TRUE;
	return FALSE;
};

string() Social_CursorKeyName =
{
	float n;

	if (Pad_Icons())
		return "VIEW"; // the controller's Back / View button

	if (time >= social_cursor_key_next)
	{
		social_cursor_key_next = time + 2;
		n = tokenize(findkeysforcommandex("toggle_cursor"));
		if (n > 0)
			social_cursor_key = strtoupper(argv(0));
		else
			social_cursor_key = "";
	}
	return social_cursor_key;
};

// Keys 1-0 style migration for the new key: bind O to the Social screen if nothing is bound to it yet
// and O is free (older configs never had it)
void() Social_MigrateBinds =
{
	float keynum;

	if (tokenize(findkeysforcommandex("show_social")) > 0)
		return;

	keynum = stringtokeynum("o");
	if (keynum < 0)
		return;
	if (getkeybind(keynum) == "")
		localcmd("bind o \"show_social\"\n");
};

// =========================================================
// NETWORK (called from CSQC_Parse_Event, cl_main.qc)
// =========================================================

void() Social_SortFriends =
{
	float i;
	float n = 0;

	for (i = 0; i < social_friend_count; i++)
	{
		if (social_friend_online[i])
		{
			social_friend_order[n] = i;
			n = n + 1;
		}
	}
	for (i = 0; i < social_friend_count; i++)
	{
		if (!social_friend_online[i])
		{
			social_friend_order[n] = i;
			n = n + 1;
		}
	}
};

// Should roster entry a be listed before entry b?
float(float a, float b) Social_RosterBefore =
{
	if (social_gm_online[a] != social_gm_online[b])
		return (social_gm_online[a] > social_gm_online[b]);
	return (social_gm_rank[a] > social_gm_rank[b]);
};

void() Social_SortRoster =
{
	float i;
	float j;
	float k;
	float stop;

	for (i = 0; i < social_gm_count; i++)
		social_gm_order[i] = i;

	// insertion sort, stable (equal entries keep the server's order)
	for (i = 1; i < social_gm_count; i++)
	{
		k = social_gm_order[i];
		j = i - 1;
		stop = FALSE;
		while (j >= 0 && !stop)
		{
			if (Social_RosterBefore(k, social_gm_order[j]))
			{
				social_gm_order[j + 1] = social_gm_order[j];
				j = j - 1;
			}
			else
				stop = TRUE;
		}
		social_gm_order[j + 1] = k;
	}
	social_gm_dirty = FALSE;
};

void(float ev) Social_Parse =
{
	string pname;
	string gname;
	string zone;
	string gmotd;
	float isonline;
	float lvl;
	float rank;
	float full;
	float n;
	float i;

	if (ev == CSQC_SOCIAL_FRIENDS)
	{
		n = readbyte();
		social_friend_expected = min(n, SOCIAL_MAX_FRIENDS);
		social_friend_count = 0;
		return;
	}

	if (ev == CSQC_SOCIAL_FRIEND)
	{
		pname = readstring();
		isonline = readbyte();
		lvl = readshort();
		zone = readstring();

		if (social_friend_count < social_friend_expected)
		{
			i = social_friend_count;
			social_friend_name[i] = pname;
			social_friend_online[i] = isonline;
			social_friend_level[i] = lvl;
			social_friend_zone[i] = zone;
			social_friend_count = i + 1;
		}
		return;
	}

	if (ev == CSQC_SOCIAL_GUILD)
	{
		gname = readstring();
		gmotd = readstring();
		rank = readbyte();
		full = readbyte();
		n = readbyte();

		if (gname != social_guild)
		{
			social_gm_count = 0;
			social_gm_expected = 0;
			social_gm_sel = "";
			social_motd_editing = FALSE;
		}

		social_guild = gname;
		social_guild_motd = gmotd;
		social_guild_rank = rank;
		social_gm_total = n;

		if (gname == "")
		{
			social_gm_count = 0;
			social_gm_expected = 0;
			social_gm_total = 0;
		}
		else if (full)
		{
			social_gm_count = 0;
			social_gm_expected = min(n, GUILD_MAX_MEMBERS);
		}
		social_gm_dirty = TRUE;
		return;
	}

	if (ev == CSQC_SOCIAL_GMEMBER)
	{
		pname = readstring();
		rank = readbyte();
		isonline = readbyte();
		lvl = readshort();
		zone = readstring();

		if (social_gm_count < social_gm_expected)
		{
			i = social_gm_count;
			social_gm_name[i] = pname;
			social_gm_rank[i] = rank;
			social_gm_online[i] = isonline;
			social_gm_level[i] = lvl;
			social_gm_zone[i] = zone;
			social_gm_count = i + 1;
			social_gm_dirty = TRUE;
		}
		return;
	}

	if (ev == CSQC_SOCIAL_PRESENCE)
	{
		pname = readstring();
		isonline = readbyte();
		lvl = readshort();
		zone = readstring();

		for (i = 0; i < social_friend_count; i++)
		{
			if (!Social_SameName(social_friend_name[i], pname))
				continue;
			social_friend_online[i] = isonline;
			if (isonline)
			{
				social_friend_level[i] = lvl;
				social_friend_zone[i] = zone;
			}
			else
				social_friend_zone[i] = "";
		}
		for (i = 0; i < social_gm_count; i++)
		{
			if (!Social_SameName(social_gm_name[i], pname))
				continue;
			social_gm_online[i] = isonline;
			if (isonline)
			{
				social_gm_level[i] = lvl; // offline members keep the level they were last seen with
				social_gm_zone[i] = zone;
			}
			else
				social_gm_zone[i] = "";
			social_gm_dirty = TRUE;
		}
		return;
	}

	if (ev == CSQC_SOCIAL_INVITE)
	{
		social_invite_guild = readstring();
		social_invite_from = readstring();
		social_invite_time = time;
		return;
	}

	if (ev == CSQC_SOCIAL_MARRIAGE)
	{
		// Payload order (sv_social.qc Marriage_SendState): spouse, days, tp cooldown,
		// spouse online, spouse zone, spouse distance. Read all six, in this order.
		social_spouse = readstring();
		social_marriage_days = readfloat();
		social_marriage_tp = readfloat();
		social_marriage_tp_received = time;
		social_spouse_online = readfloat();
		social_spouse_zone = readstring();
		social_spouse_dist = readfloat();
		// Marriage ended while the Marriage tab was open: fall back to Friends so the
		// player is never left staring at a married tab while unmarried
		if (social_spouse == "")
		{
			if (social_tab == SOCIAL_TAB_MARRIAGE)
				social_tab = SOCIAL_TAB_FRIENDS;
		}
		return;
	}

	if (ev == CSQC_SOCIAL_PROPOSE)
	{
		marriage_propose_from = readstring();
		marriage_propose_time = time;
		return;
	}

	if (ev == CSQC_SOCIAL_DIVORCE)
	{
		marriage_divorce_from = readstring();
		marriage_divorce_time = time;
		return;
	}

	if (ev == CSQC_SOCIAL_SPAR_CHALLENGE)
	{
		spar_challenge_from = readstring();
		spar_challenge_time = time;
		return;
	}

	if (ev == CSQC_SOCIAL_SPAR)
	{
		// Payload order (sv_social.qc Spar_SendState): opponent ("" = no spar), start time
		spar_opponent = readstring();
		spar_start = readfloat();
		return;
	}

	if (ev == CSQC_PARTY)
	{
		// Payload order (sv_social.qc Party_SendState): count, leader, then
		// per member name, leader, same_map, in_range, level, hp, maxhp,
		// mana, maxmana, zone, map_x, map_y. Read every entry even past PARTY_MAX.
		n = readbyte();
		party_leader_name = readstring();
		party_count = 0;
		for (i = 0; i < n; i++)
		{
			string mname = readstring();
			float mleader = readbyte();
			float msame = readbyte();
			float mrange = readbyte();
			float mlevel = readshort();
			float mhp = readfloat();
			float mmaxhp = readfloat();
			float mmana = readfloat();
			float mmaxmana = readfloat();
			string mzone = readstring();
			float mx = readfloat();
			float my = readfloat();
			if (party_count < PARTY_MAX)
			{
				party_member_name[party_count] = mname;
				party_member_leader[party_count] = mleader;
				party_member_samemap[party_count] = msame;
				party_member_inrange[party_count] = mrange;
				party_member_level[party_count] = mlevel;
				party_member_hp[party_count] = mhp;
				party_member_maxhp[party_count] = mmaxhp;
				party_member_mana[party_count] = mmana;
				party_member_maxmana[party_count] = mmaxmana;
				party_member_zone[party_count] = mzone;
				party_member_x[party_count] = mx;
				party_member_y[party_count] = my;
				party_count = party_count + 1;
			}
		}
		if (party_count == 0)
			party_target_name = "";
		// Empty state = disbanded / left / kicked: party chat falls back to Say (cl_chat.qc)
		ChatInput_PartyState(party_count > 0);
		return;
	}

	if (ev == CSQC_PARTY_INVITE)
	{
		party_invite_from = readstring();
		party_invite_time = time;
		return;
	}

	if (ev == CSQC_SOCIAL_INSPECT)
	{
		si_name = readstring();
		si_guild = readstring();
		si_gender = readstring();
		si_level = readfloat();
		si_health = readfloat();
		si_maxhealth = readfloat();
		si_maxmana = readfloat();
		si_armor = readfloat();
		si_helmet = readfloat();
		si_atmin = readfloat();
		si_atmax = readfloat();
		si_atspeed = readfloat();
		si_attype = readfloat();
		si_projmin = readfloat();
		si_projmax = readfloat();
		si_block = readfloat();
		si_spmin = readfloat();
		si_spmax = readfloat();
		si_pvp = readbyte();
		si_mainhand = readstring();
		si_offhand = readstring();
		si_armorname = readstring();
		si_helmetname = readstring();
		si_spell = readstring();
		for (i = 0; i < SOCIAL_SKILLS; i++)
			si_skill[i] = readfloat();

		si_greavesname = readstring(); // greaves and cape come after the skills (sv_social.qc)
		si_capename = readstring();
		si_greaves = readfloat();
		si_cape = readfloat();
		if (si_greavesname == "")
			si_greavesname = "None";
		if (si_capename == "")
			si_capename = "None";
		si_bootsname = readstring(); // boots after those (sv_social.qc, 2026-12-07)
		si_boots = readfloat();
		if (si_bootsname == "")
			si_bootsname = "None";
		si_shouldersname = readstring(); // shoulders after the boots (sv_social.qc, 2026-12-07)
		si_shoulders = readfloat();
		if (si_shouldersname == "")
			si_shouldersname = "None";
		si_glovesname = readstring(); // gloves after the shoulders (sv_social.qc, 2026-12-07)
		si_gloves = readfloat();
		if (si_glovesname == "")
			si_glovesname = "None";
		si_ring1name = readstring(); // rings and necklace after the gloves (sv_social.qc, 2026-12-08)
		si_ring1 = readfloat();
		si_ring2name = readstring();
		si_ring2 = readfloat();
		si_necklacename = readstring();
		si_necklace = readfloat();
		if (si_ring1name == "")
			si_ring1name = "None";
		if (si_ring2name == "")
			si_ring2name = "None";
		if (si_necklacename == "")
			si_necklacename = "None";
		si_renown = readfloat(); // Renown, Reaper Marks, current mana, spouse (sv_social.qc, 2026-12-08)
		si_reapermarks = readfloat();
		si_mana = readfloat();
		si_spouse = readstring();

		social_inspect_open = TRUE;
		social_ctx_open = FALSE;
		localsound("menu/menu_open.wav");
		return;
	}
};

// =========================================================
// ACTIONS
// =========================================================

void() Social_AddFriendFromField =
{
	string n = strtrim(social_in_friend);

	if (n == "")
		return;
	sendevent("SocialAddFriend", "s", n);
	social_in_friend = "";
	social_cur_friend = 0;
};

void() Social_InviteFromField =
{
	string n = strtrim(social_in_invite);

	if (n == "")
		return;
	sendevent("SocialGuildInvite", "s", n);
	social_in_invite = "";
	social_cur_invite = 0;
};

void() Social_CreateGuildFromField =
{
	string n = strtrim(social_in_gname);
	string err = Guild_NameError(n);

	if (err != "")
	{
		CSQC_WrapAndAddChat(strcat("^1", err)); // same rules as the server, without the round trip
		return;
	}
	sendevent("SocialGuildCreate", "s", n);
};

void() Social_SaveMotd =
{
	sendevent("SocialGuildMotd", "s", Guild_CleanMotd(social_in_motd));
	social_motd_editing = FALSE;
};

void(float accept) Social_AnswerInvite =
{
	sendevent("SocialGuildAnswer", "f", accept);
	social_invite_guild = "";
	social_invite_from = "";
};

void(float accept) Social_AnswerMarriage =
{
	sendevent("SocialMarriageAnswer", "f", accept);
	marriage_propose_from = "";
};

void(float accept) Social_AnswerSpar =
{
	sendevent("SocialSparAnswer", "f", accept);
	spar_challenge_from = "";
};

void(float accept) Social_AnswerDivorce =
{
	sendevent("SocialDivorceAnswer", "f", accept);
	marriage_divorce_from = "";
};

void(float what, string pname) Social_AskConfirm =
{
	social_confirm = what;
	social_confirm_name = pname;
};

void() Social_DoConfirm =
{
	if (social_confirm == SOCIAL_CONFIRM_LEAVE)
		sendevent("SocialGuildLeave", "");
	else if (social_confirm == SOCIAL_CONFIRM_DISBAND)
		sendevent("SocialGuildDisband", "");
	else if (social_confirm == SOCIAL_CONFIRM_KICK)
		sendevent("SocialGuildKick", "s", social_confirm_name);
	else if (social_confirm == SOCIAL_CONFIRM_LEADER)
		sendevent("SocialGuildSetLeader", "s", social_confirm_name);
	else if (social_confirm == SOCIAL_CONFIRM_PARTYLEAVE)
		sendevent("PartyLeave", "");
	else if (social_confirm == SOCIAL_CONFIRM_PARTYDISBAND)
		sendevent("PartyDisband", "");
	else if (social_confirm == SOCIAL_CONFIRM_UNFRIEND)
	{
		sendevent("SocialRemoveFriend", "s", social_confirm_name);
		if (Social_SameName(social_friend_sel, social_confirm_name))
			social_friend_sel = "";
	}

	social_confirm = 0;
	social_confirm_name = "";
};

// Right-click friend menu, drawn over the Friends tab (last, so it is topmost there).
// Invite to Party is greyed with the reason in the header when it can't be sent; whether
// the friend is in someone else's party is only known server-side, which notifies us.
void(vector wsize) Social_DrawFriendMenu =
{
	float fi;
	float rows;
	float row_h = UI(16);
	float pad = UI(4);
	float header_h = UI(26);
	float y;
	vector msize;
	vector mpos;
	vector bsize;
	string sub;
	float can_party = FALSE;
	float can_whisper = FALSE;
	float can_guild = FALSE;

	if (!social_friend_menu_open)
		return;
	fi = Social_FriendIndex(social_friend_menu_name);
	if (fi < 0)
	{
		social_friend_menu_open = FALSE; // removed meanwhile
		return;
	}

	// Header sub-line doubles as the reason Invite to Party is greyed
	if (!social_friend_online[fi])
		sub = "^8Offline";
	else if (Party_MemberIndex(social_friend_menu_name) >= 0)
		sub = "^8Already in your party";
	else if (party_count >= PARTY_MAX)
		sub = "^8Your party is full";
	else if (party_count > 0 && !Party_LocalIsLeader())
		sub = "^8Only the party leader can invite";
	else
	{
		can_party = TRUE;
		sub = social_friend_zone[fi];
		if (sub == "")
			sub = "Online";
		sub = strcat("^2", sub);
		if (social_friend_level[fi] > 0)
			sub = sprintf("%s ^3Lv %g", sub, social_friend_level[fi]);
	}
	if (social_friend_online[fi])
		can_whisper = TRUE;
	if (Social_CanInvite())
		can_guild = TRUE;

	rows = 4; // Invite to Party, Whisper, Remove Friend, Cancel
	if (can_guild)
		rows = rows + 1;
	msize = [UI(170), header_h + rows * (row_h + UI(2)) + pad];
	bsize = [msize_x - pad * 2, row_h];

	// keep it inside the Social screen
	mpos = social_friend_menu_pos;
	if (mpos_x + msize_x > wsize_x - UI(8))
		mpos_x = wsize_x - UI(8) - msize_x;
	if (mpos_y + msize_y > wsize_y - UI(8))
		mpos_y = wsize_y - UI(8) - msize_y;
	if (mpos_x < UI(8))
		mpos_x = UI(8);
	if (mpos_y < UI(8))
		mpos_y = UI(8);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(mpos, msize);
	sui_fill([0, 0], msize, MENU_BG_DARK, 0.95, 0);
	sui_border_box([0, 0], msize, 1, MENU_BUTTON_BORDER, 0.6, 0);

	Social_Text([pad, pad], Social_Fit(strcat("^5", social_friend_menu_name), msize_x - pad * 2));
	Social_Text([pad, pad + UI(11)], Social_Fit(sub, msize_x - pad * 2));

	y = header_h;
	if (can_party)
	{
		if (my_button("soc_frmenu_party", [pad, y], bsize, "Invite to Party", ""))
		{
			sendevent("PartyInvite", "s", social_friend_menu_name);
			social_friend_menu_open = FALSE;
		}
	}
	else
		Social_DisabledButton([pad, y], bsize, "Invite to Party");
	y += row_h + UI(2);

	if (can_whisper)
	{
		if (my_button("soc_frmenu_whisper", [pad, y], bsize, "Whisper", ""))
		{
			// The chat box lives on the game view, like the right-click menu's Whisper.
			// Queued: STAT_MENU is still MENU_SOCIAL this frame (ShutDownMenus is a
			// server round-trip), so a direct open was silently refused.
			sendevent("ShutDownMenus", "");
			ChatInput_OpenAfterMenus(CHATTYPE_WHISPER, social_friend_menu_name, "");
			social_friend_menu_open = FALSE;
		}
	}
	else
		Social_DisabledButton([pad, y], bsize, "Whisper");
	y += row_h + UI(2);

	if (can_guild)
	{
		if (my_button("soc_frmenu_guild", [pad, y], bsize, "Invite to Guild", ""))
		{
			sendevent("SocialGuildInvite", "s", social_friend_menu_name);
			social_friend_menu_open = FALSE;
		}
		y += row_h + UI(2);
	}

	if (my_button("soc_frmenu_remove", [pad, y], bsize, "^1Remove Friend", ""))
	{
		Social_AskConfirm(SOCIAL_CONFIRM_UNFRIEND, social_friend_menu_name);
		social_friend_menu_open = FALSE;
	}
	y += row_h + UI(2);

	if (my_button("soc_frmenu_cancel", [pad, y], bsize, "Cancel", ""))
		social_friend_menu_open = FALSE;

	sui_pop_frame();
};

// =========================================================
// SOCIAL SCREEN: FRIENDS TAB
// =========================================================

void(vector wsize) Social_DrawFriendsTab =
{
	vector list_pos = [UI(10), UI(86)];
	vector list_size = [wsize_x - UI(20), UI(170)];
	vector row_size = [list_size_x - UI(10), UI(14)];
	vector row;
	float list_index;
	float i;
	float online = 0;
	float sel;
	string status;

	for (i = 0; i < social_friend_count; i++)
	{
		if (social_friend_online[i])
			online = online + 1;
	}
	Social_SortFriends();

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), UI(54)], sprintf("^5Friends ^7(%g/%g)   ^2%g online", social_friend_count, SOCIAL_MAX_FRIENDS, online));

	// ---- list
	sui_fill(list_pos, list_size, MENU_BG_DARK, 0.5, 0);
	sui_border_box(list_pos, list_size, 1, MENU_BORDER, 0.3, 0);

	if (!social_friend_count)
		Social_Text(list_pos + [UI(8), UI(8)], Pad_Icons() ? "^8Your friends list is empty. Add friends by name below, or press X on a player with the cursor on." : "^8Your friends list is empty. Add friends by name below, or right-click a player.");

	sui_list_view_begin("soc_friend_list", list_pos + [UI(2), UI(2)], list_size - [UI(4), UI(4)], row_size, social_friend_count, social_friend_scroll, [UI(4), UI(4)]);
	while ((list_index = sui_list_item(row)) >= 0)
	{
		i = social_friend_order[list_index];
		sel = Social_SameName(social_friend_sel, social_friend_name[i]);

		// Right-click selects and opens the friend menu (Invite to Party /
		// Whisper / ...); right-clicking the same friend again closes it.
		// The click arrives via Social_KeyDown as a pending flag; the hovered
		// row here is the one under the cursor.
		if (social_friend_rclick && sui_is_hovered(strcat("soc_fr_", ftos(list_index))))
		{
			social_friend_rclick = FALSE;
			social_friend_sel = social_friend_name[i];
			if (social_friend_menu_open && Social_SameName(social_friend_menu_name, social_friend_name[i]))
				social_friend_menu_open = FALSE;
			else
			{
				social_friend_menu_open = TRUE;
				social_friend_menu_name = social_friend_name[i];
				social_friend_menu_pos = row + [UI(140), UI(14)];
			}
			localsound("menu/menu_next.wav");
		}
		// Left-click just selects (and closes any open friend menu)
		if (Social_Row(strcat("soc_fr_", ftos(list_index)), row, row_size, sel))
		{
			social_friend_sel = social_friend_name[i];
			social_friend_menu_open = FALSE;
			localsound("menu/menu_next.wav");
		}

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		if (social_friend_online[i])
		{
			status = social_friend_zone[i];
			if (status == "")
				status = "Online";
			Social_Text(row + [UI(4), UI(3)], strcat("^7", social_friend_name[i]));
			if (social_friend_level[i] > 0)
				Social_Text(row + [UI(170), UI(3)], strcat("^3Lv ", ftos(social_friend_level[i])));
			Social_Text(row + [UI(225), UI(3)], Social_Fit(strcat("^2", status), row_size_x - UI(230)));
		}
		else
		{
			Social_Text(row + [UI(4), UI(3)], strcat("^8", social_friend_name[i]));
			Social_Text(row + [UI(225), UI(3)], "^8Offline");
		}
	}
	sui_list_view_end();

	// ---- add by name
	float y = UI(264);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), y + UI(5)], "^5Name");

	sui_fill([UI(50), y], [UI(130), UI(18)], MENU_BG_DARK, 0.75, 0);
	text_input_control("soc_in_friend", [UI(50), y], [UI(130), UI(18)], CHARNAME_MAX, social_in_friend, social_cur_friend, FALSE);
	sui_border_box([UI(50), y], [UI(130), UI(18)], 1, MENU_BORDER, 0.3, 0);
	Social_TrackFocus("soc_in_friend");

	if (my_button("soc_add_friend", [UI(185), y], [UI(70), UI(18)], "Add Friend", ""))
		Social_AddFriendFromField();
	if (Social_Submitted("soc_in_friend"))
		Social_AddFriendFromField();

	// ---- selected friend
	if (social_friend_sel != "")
	{
		if (Social_FriendIndex(social_friend_sel) < 0)
			social_friend_sel = ""; // removed meanwhile
	}
	if (social_friend_sel != "")
	{
		if (Social_CanInvite())
		{
			if (my_button("soc_fr_invite", [UI(280), y], [UI(95), UI(18)], "Invite to Guild", ""))
				sendevent("SocialGuildInvite", "s", social_friend_sel);
		}
		if (my_button("soc_fr_remove", [UI(380), y], [UI(60), UI(18)], "^1Remove", ""))
			Social_AskConfirm(SOCIAL_CONFIRM_UNFRIEND, social_friend_sel);
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), UI(292)], Pad_Icons() ? "^8Tip: press X on a friend to invite them to your party or whisper them." : "^8Tip: right-click a friend to invite them to your party or whisper them.");

	social_friend_rclick = FALSE; // right-click that hit no row is dropped

	// Over everything else on the tab
	Social_DrawFriendMenu(wsize);
};

// =========================================================
// SOCIAL SCREEN: GUILD TAB
// =========================================================

// Pending invitation box (also drawn as a dialog outside the Social screen, Social_DrawInviteDialog)
float() Social_InvitePending =
{
	if (social_invite_guild == "")
		return FALSE;
	if (time > social_invite_time + GUILD_INVITE_TIME)
	{
		social_invite_guild = "";
		social_invite_from = "";
		return FALSE;
	}
	return TRUE;
};

// Pending marriage proposal box (also drawn as a dialog outside the Social screen, Social_DrawMarriageDialog)
float() Social_MarriagePending =
{
	if (marriage_propose_from == "")
		return FALSE;
	if (time > marriage_propose_time + MARRIAGE_PROPOSE_TIME)
	{
		marriage_propose_from = "";
		return FALSE;
	}
	return TRUE;
};

// Pending spar challenge box (also drawn as a dialog outside the Social screen, Social_DrawSparDialog)
float() Social_SparPending =
{
	if (spar_challenge_from == "")
		return FALSE;
	if (time > spar_challenge_time + SPAR_CHALLENGE_TIME)
	{
		spar_challenge_from = "";
		return FALSE;
	}
	return TRUE;
};

// Pending divorce request box (also drawn as a dialog outside the Social screen, Social_DrawDivorceDialog)
float() Social_DivorcePending =
{
	if (marriage_divorce_from == "")
		return FALSE;
	if (time > marriage_divorce_time + MARRIAGE_DIVORCE_TIME)
	{
		marriage_divorce_from = "";
		return FALSE;
	}
	return TRUE;
};

// TRUE when your spouse is close enough for the marriage bonuses (server: Marriage_SpouseNear).
// Uses the spouse's networked position and your own. If the spouse's entity is not networked to
// us at all, they are out of range (or not on this map), so this is FALSE — the same answer.
float() Social_SpouseNear =
{
	entity e;

	if (social_spouse == "")
		return FALSE;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.netname != social_spouse)
			continue;
		if (vlen(e.origin - vPlayerOrigin) <= MARRIAGE_BONUS_DIST)
			return TRUE;
		return FALSE; // found the spouse, but too far away
	}
	return FALSE;
};

// Remaining Levitate time in seconds, 0 when not levitating. The server networks
// levitate_finished with the player entity (sv_player.qc), and the client animates
// from it too (cl_anim.qc).
float() Social_LevitateRemaining =
{
	entity e;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.entnum != player_localentnum)
			continue;
		if (e.levitate_finished > time)
			return e.levitate_finished - time;
		return 0;
	}
	return 0;
};

// Remaining "On Fire" burn time in seconds, 0 when not burning. The server
// networks onfire_finished as STAT_ONFIRE (sv_main.qc), set when Fireball
// ignites the player; it is left at the past end time when the burn expires,
// so the icon hides itself once the burn is over.
float() Social_OnFireRemaining =
{
	float remain = getstatf(STAT_ONFIRE) - time;
	if (remain > 0)
		return remain;
	return 0;
};

// Remaining spider poison in seconds, 0 when not poisoned (Poison_TryBite, sv_combat.qc)
float() Social_PoisonRemaining =
{
	return max(0, getstatf(STAT_POISON) - time);
};

// Remaining potion heal/restore-over-time in seconds, 0 when not active. The
// server networks the pool end times as STAT_HEALTHPOT / STAT_MANAPOT
// (sv_main.qc), set on drink and cleared when the pool is spent, full,
// cancelled (jump/dodge/damage during the drink), or on death/logout.
float() Social_HealthPotRemaining =
{
	float remain = getstatf(STAT_HEALTHPOT) - time;
	if (remain > 0)
		return remain;
	return 0;
};

float() Social_ManaPotRemaining =
{
	float remain = getstatf(STAT_MANAPOT) - time;
	if (remain > 0)
		return remain;
	return 0;
};

// The server sends this directly when food is eaten, when it expires, and once
// after login. Duration is relative, so client and server clocks need not match.
void(float buff_type, float duration) Social_FoodBuffUpdate =
{
	food_icon_type = buff_type;
	if (buff_type > 0 && duration > 0)
		food_icon_finished = time + duration;
	else
		food_icon_finished = 0;
};

// One buff icon: the picture, plus a hover tooltip while the mouse cursor is on
// (toggle_cursor, or a menu). Clicking does nothing — these are not cancellable.
void(vector pos, vector size, string pic, string id, string tip) Social_DrawBuffIcon =
{
	sui_push_frame(pos, size);
	sui_pic([0, 0], size, pic, '1 1 1', 1, 0);

	if (cursor_mode)
	{
		sui_action_element([0, 0], size, id, sui_noop);
		if (sui_is_hovered(id))
		{
			tt_contents = tip;
			tt_clear_finished = time + 0.1;
		}
	}

	sui_pop_frame();
};

// Buff icons, middle-left, like World of Warcraft: one small icon per active effect,
// stacked down the very left edge and centred vertically, hover it with the mouse
// cursor for what it does. The column is centred on how many buffs are active (and
// whether any has a duration line), so it stays tidy with one buff or several.
// (Top-centre row until 2026-12-08; moved to the left edge so it never covers the
// middle of the screen.)
// To add a buff: count it in n and total, then draw it with Social_DrawBuffIcon in the same order.
void() Social_DrawBuffs =
{
	float spouse_near = Social_SpouseNear();
	float rain = (getstatf(STAT_WEATHER) > 0); // the server gives the fishing bonus (FISHING_RAIN_BONUS) while this is set
	float lev = Social_LevitateRemaining();
	float fire = Social_OnFireRemaining();
	float poison = Social_PoisonRemaining();
	float hpot = Social_HealthPotRemaining();
	float mpot = Social_ManaPotRemaining();
	float food_type = food_icon_type;
	float food;
	float food_bonus = 0;
	float food_active;
	float n = 0;
	vector size;
	float gap;
	float total;
	vector pos;
	float y;

	food = food_icon_finished - time;

	food_bonus = Food_Bonus(food_type);
	food_active = (food_type > 0 && food_bonus > 0 && food > 0);

	if (spouse_near)
		n = n + 1;
	if (rain)
		n = n + 1;
	if (lev > 0)
		n = n + 1;
	if (fire > 0)
		n = n + 1;
	if (poison > 0)
		n = n + 1;
	if (food_active)
		n = n + 1;
	if (hpot > 0)
		n = n + 1;
	if (mpot > 0)
		n = n + 1;
	float herb = bound(0, getstatf(STAT_HERBTYPE), HERB_POTIONS); // the herbal potion at work (sh_herbs.qc)
	float herb_left = getstatf(STAT_HERBTIME) - time;
	if (herb_left <= 0)
		herb = 0;
	if (herb)
		n = n + 1;
	float berserk = bound(0, getstatf(STAT_BERSERKTIER), BERSERK_TIERS); // Berserk (alcohol, enums.qc)
	float berserk_left = getstatf(STAT_BERSERKTIME) - time;
	if (berserk_left <= 0)
		berserk = 0;
	if (berserk)
		n = n + 1;

	// party auras and Aegis of Dawn (cl_auras.qc)
	float aura;
	float aura_n = 0;
	for (aura = 1; aura <= AURAS; aura++)
	{
		if (aura_until[aura] > time)
			aura_n++;
	}
	if (aegis_until > time)
		aura_n++;
	n += aura_n;
	n += Vamp_Buffs(); // Blood Fever, Nightborn, daylight, holy water (cl_vampire.qc)

	if (n == 0)
		return;

	size = [UI(24), UI(24)];
	gap = UI(4);
	// Column height: each icon is 24 tall; a timed buff also has its duration line below it.
	// (Spouse Bond and Rainy Weather have no duration; Levitate and On Fire do.)
	total = n * size_y + (n - 1) * gap;
	if (lev > 0)
		total = total + UI(12); // duration line under the Levitate icon
	if (fire > 0)
		total = total + UI(12); // duration line under the On Fire icon
	if (poison > 0)
		total = total + UI(12); // duration line under the Poison icon
	if (food_active)
		total = total + UI(12); // duration line under the food buff icon
	if (hpot > 0)
		total = total + UI(12); // duration line under the health potion icon
	if (mpot > 0)
		total = total + UI(12); // duration line under the mana potion icon
	if (berserk)
		total = total + UI(12); // duration line under the Berserk icon
	total = total + UI(12) * aura_n;
	pos = [UI(8), (g_height - total) * 0.5];

	y = Vamp_BuffsDraw(pos, size, gap);
	for (aura = 1; aura <= AURAS + 1; aura++)
	{
		float aleft = ((aura <= AURAS) ? aura_until[aura] : aegis_until) - time;
		string atip, akey, atime;
		if (aleft <= 0)
			continue;
		if (aura <= AURAS)
		{
			atip = Auras_Tip(aura);
			akey = Icon_Key(Aura_Name(aura));
		}
		else
		{
			atip = strcat("^3", AEGIS_NAME, "\n^7Being hurt raises a ward that soaks up the next blows,\n", sprintf("^7once every %g seconds.", AEGIS_WARD_TIME));
			akey = "aegisofdawn";
		}
		atime = Auras_TimeText(aleft);
		Social_DrawBuffIcon([pos_x, y], size, Icon_SpellPic(akey), strcat("buff_aura", ftos(aura)), strcat(atip, "\n^7", atime, (aleft > 60) ? " left" : " seconds left"));
		vector atpos = [pos_x + (size_x - stringwidth(atime, FALSE, MENU_TEXT_SMALL)) * 0.5, y + size_y + UI(1)];
		drawstring(atpos + [UI(1), UI(1)], atime, MENU_TEXT_SMALL, '0 0 0', 1, 0);
		drawstring(atpos, atime, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (spouse_near)
	{
		Social_DrawBuffIcon([pos_x, y], size, "progs/spouse.png", "buff_spouse",
			strcat("^xFABSpouse Bond\n",
				"^7Married to ", social_spouse, "\n",
				"^7+5% EXP  +3% gold  -2% damage  +5% mana regen\n",
				"^8Active while your spouse is within 2000 units"));
		y = y + size_y + gap;
	}
	if (rain)
	{
		Social_DrawBuffIcon([pos_x, y], size, Icon_SpellPic("rain"), "buff_rain",
			strcat("^4Rainy Weather\n",
				"^7Fish bite more often while it rains.\n",
				sprintf("^7Fish are %g%% likelier to bite", FISHING_RAIN_BONUS * 100))); // relative (x1.25) server-side, not points
		y = y + size_y + gap;
	}
	if (food_active)
	{
		vector foodpos;
		string fooddur;
		string foodtip;
		float foodw;
		vector fooddpos;

		foodpos = [pos_x, y];
		fooddur = ftos(ceil(max(0, food)));
		foodtip = strcat("^xDC9", Food_Name(food_type), "\n");
		foodtip = strcat(foodtip, "^7+", ftos(food_bonus), "% melee and ranged damage\n");
		foodtip = strcat(foodtip, "^7", fooddur, " seconds remaining");
		Social_DrawBuffIcon(foodpos, size, Icon_ItemPic(Food_IconKey(food_type)), "buff_food", foodtip);
		foodw = stringwidth(fooddur, FALSE, MENU_TEXT_SMALL);
		fooddpos = [foodpos_x + (size_x - foodw) * 0.5, foodpos_y + size_y + UI(1)];
		drawstring(fooddpos + [UI(1), UI(1)], fooddur, MENU_TEXT_SMALL, '0 0 0', 1, 0);
		drawstring(fooddpos, fooddur, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (hpot > 0)
	{
		vector hpos;
		string hdur;
		float hw;
		vector hdpos;

		hpos = [pos_x, y];
		hdur = ftos(ceil(hpot));
		Social_DrawBuffIcon(hpos, size, Icon_ItemPic("healthpotion"), "buff_healthpot",
			strcat("^2Health Potion\n",
				"^7Restoring 25% of your health over time.\n",
				"^7", hdur, " seconds remaining"));
		hw = stringwidth(hdur, FALSE, MENU_TEXT_SMALL);
		hdpos = [hpos_x + (size_x - hw) * 0.5, hpos_y + size_y + UI(1)];
		drawstring(hdpos + [UI(1), UI(1)], hdur, MENU_TEXT_SMALL, '0 0 0', 1, 0); // shadow
		drawstring(hdpos, hdur, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (mpot > 0)
	{
		vector mpos;
		string mdur;
		float mw;
		vector mdpos;

		mpos = [pos_x, y];
		mdur = ftos(ceil(mpot));
		Social_DrawBuffIcon(mpos, size, Icon_ItemPic("manapotion"), "buff_manapot",
			strcat("^4Mana Potion\n",
				"^7Restoring 50% of your mana over time.\n",
				"^7", mdur, " seconds remaining"));
		mw = stringwidth(mdur, FALSE, MENU_TEXT_SMALL);
		mdpos = [mpos_x + (size_x - mw) * 0.5, mpos_y + size_y + UI(1)];
		drawstring(mdpos + [UI(1), UI(1)], mdur, MENU_TEXT_SMALL, '0 0 0', 1, 0); // shadow
		drawstring(mdpos, mdur, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (herb)
	{
		string herbdur = ftos(ceil(herb_left));
		vector herbpos = [pos_x + (size_x - stringwidth(herbdur, FALSE, MENU_TEXT_SMALL)) * 0.5, y + size_y + UI(1)];
		Social_DrawBuffIcon([pos_x, y], size, Icon_ItemPic(Icon_Key(Herb_Table[herb].item)), "buff_herb",
			strcat("^2", Herb_Table[herb].item, "\n^7", Herb_Table[herb].does, "\n^7", herbdur, " seconds remaining"));
		drawstring(herbpos + [UI(1), UI(1)], herbdur, MENU_TEXT_SMALL, '0 0 0', 1, 0);
		drawstring(herbpos, herbdur, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (berserk)
	{
		string bdur = ftos(ceil(berserk_left));
		vector bpos = [pos_x + (size_x - stringwidth(bdur, FALSE, MENU_TEXT_SMALL)) * 0.5, y + size_y + UI(1)];
		Social_DrawBuffIcon([pos_x, y], size, Icon_SpellPic(Berserk_IconKey(berserk)), "buff_berserk",
			strcat("^1Berserk ^7(", Berserk_Name(berserk), ")\n",
				sprintf("^7+%g%% melee and ranged damage\n^7+%g%% health regeneration, -%g%% mana regeneration\n", Berserk_DamagePct(berserk), Berserk_HealthRegenPct(berserk), Berserk_ManaRegenPct(berserk)),
				"^7", bdur, " seconds remaining"));
		drawstring(bpos + [UI(1), UI(1)], bdur, MENU_TEXT_SMALL, '0 0 0', 1, 0);
		drawstring(bpos, bdur, MENU_TEXT_SMALL, '1 0.6 0.5', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (lev > 0)
	{
		vector ipos;
		string dur;
		float dw;
		vector dpos;

		ipos = [pos_x, y];
		dur = ftos(ceil(lev));

		Social_DrawBuffIcon(ipos, size, Icon_SpellPic("levitate"), "buff_levitate",
			strcat("^6Levitate\n",
				"^7You are floating above the ground.\n",
				"^7", dur, " seconds remaining"));

		// Remaining time under the icon, like the duration on a WoW buff
		dw = stringwidth(dur, FALSE, MENU_TEXT_SMALL);
		dpos = [ipos_x + (size_x - dw) * 0.5, ipos_y + size_y + UI(1)];
		drawstring(dpos + [UI(1), UI(1)], dur, MENU_TEXT_SMALL, '0 0 0', 1, 0); // shadow
		drawstring(dpos, dur, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (fire > 0)
	{
		// "On Fire" debuff (Fireball): drawn below the buffs, same column.
		// (Locals are function-scoped, so these use distinct names from the
		// Levitate block above to avoid Q207 duplicates.)
		vector fipos;
		string fdur;
		float fdw;
		vector fdpos;

		fipos = [pos_x, y];
		fdur = ftos(ceil(fire));

		Social_DrawBuffIcon(fipos, size, Icon_SpellPic("fireball"), "buff_onfire",
			strcat("^1On Fire\n",
				"^7You are burning - damage every second,\n^7scaling with the caster's Offensive Magic.\n",
				"^7", fdur, " seconds remaining"));

		// Remaining time under the icon, like the duration on a WoW buff
		fdw = stringwidth(fdur, FALSE, MENU_TEXT_SMALL);
		fdpos = [fipos_x + (size_x - fdw) * 0.5, fipos_y + size_y + UI(1)];
		drawstring(fdpos + [UI(1), UI(1)], fdur, MENU_TEXT_SMALL, '0 0 0', 1, 0); // shadow
		drawstring(fdpos, fdur, MENU_TEXT_SMALL, '1 1 1', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
	if (poison > 0)
	{
		// "Poison" debuff (spiders), last in the column
		string pdur = ftos(ceil(min(poison, POISON_DURATION)));
		vector pdpos = [pos_x + (size_x - stringwidth(pdur, FALSE, MENU_TEXT_SMALL)) * 0.5, y + size_y + UI(1)];

		Social_DrawBuffIcon([pos_x, y], size, Icon_SpellPic("poison"), "buff_poison",
			strcat("^2Poison\n",
				sprintf("^7Venom from a spider's bite hurts you every %g seconds.\n^7An Anti-Venom or a rest at a bonfire cures it.\n", POISON_TICK),
				"^7", pdur, " seconds remaining"));
		drawstring(pdpos + [UI(1), UI(1)], pdur, MENU_TEXT_SMALL, '0 0 0', 1, 0); // shadow
		drawstring(pdpos, pdur, MENU_TEXT_SMALL, '0.6 1 0.5', 1, 0);
		y = y + size_y + UI(12) + gap;
	}
};

void(vector wsize) Social_DrawNoGuild =
{
	vector boxpos;
	float y = UI(60);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), y], "^7You are not in a guild.");
	y += UI(20);

	if (Social_InvitePending())
	{
		boxpos = [UI(10), y];
		sui_fill(boxpos, [wsize_x - UI(20), UI(46)], MENU_BG_DARK, 0.6, 0);
		sui_border_box(boxpos, [wsize_x - UI(20), UI(46)], 1, MENU_BUTTON_BORDER, 0.5, 0);
		Social_Text(boxpos + [UI(8), UI(7)], sprintf("^5%s ^7invites you to join ^2<%s>", social_invite_from, social_invite_guild));

		if (my_button("soc_inv_accept", boxpos + [UI(8), UI(22)], [UI(80), UI(16)], "^2Accept", ""))
			Social_AnswerInvite(TRUE);
		if (my_button("soc_inv_decline", boxpos + [UI(95), UI(22)], [UI(80), UI(16)], "^1Decline", ""))
			Social_AnswerInvite(FALSE);

		y += UI(58);
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), y], "^5Found a guild");
	y += UI(16);

	Social_Text([UI(12), y + UI(5)], "Name");
	sui_fill([UI(50), y], [UI(200), UI(18)], MENU_BG_DARK, 0.75, 0);
	text_input_control("soc_in_gname", [UI(50), y], [UI(200), UI(18)], GUILD_NAME_MAX, social_in_gname, social_cur_gname, FALSE);
	sui_border_box([UI(50), y], [UI(200), UI(18)], 1, MENU_BORDER, 0.3, 0);
	Social_TrackFocus("soc_in_gname");

	if (my_button("soc_gcreate", [UI(255), y], [UI(100), UI(18)], "Create Guild", ""))
		Social_CreateGuildFromField();
	if (Social_Submitted("soc_in_gname"))
		Social_CreateGuildFromField();

	y += UI(26);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), y], sprintf("^8%g to %g letters, numbers, spaces or apostrophes. You become its Guild Master.", GUILD_NAME_MIN, GUILD_NAME_MAX));
	y += UI(12);
	Social_Text([UI(12), y], "^8Its name is shown under your name, and under the names of everyone who joins.");
};

void(vector wsize) Social_DrawGuild =
{
	vector tsize = Social_TextSize();
	vector list_pos = [UI(10), UI(98)];
	vector list_size = [wsize_x - UI(20), UI(150)];
	vector row_size = [list_size_x - UI(10), UI(14)];
	vector row;
	float list_index;
	float i;
	float online = 0;
	float sel;
	float selidx;
	float x;
	float y;
	string status;
	string rankcol;

	if (social_gm_dirty)
		Social_SortRoster();

	for (i = 0; i < social_gm_count; i++)
	{
		if (social_gm_online[i])
			online = online + 1;
	}

	// ---- header
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(12), UI(52)], tsize * 1.25, strcat("^2<", social_guild, ">"), MENU_TEXT_1, 1, 0);
	Social_Text([UI(12), UI(67)], sprintf("^7Your rank: ^3%s   ^7Members: ^7%g ^2(%g online)", Guild_RankName(social_guild_rank), social_gm_total, online));

	// ---- message of the day
	y = UI(80);
	if (social_motd_editing)
	{
		sui_fill([UI(12), y - UI(2)], [UI(300), UI(16)], MENU_BG_DARK, 0.75, 0);
		text_input_control("soc_in_motd", [UI(12), y - UI(2)], [UI(300), UI(16)], GUILD_MOTD_MAX, social_in_motd, social_cur_motd, FALSE);
		sui_border_box([UI(12), y - UI(2)], [UI(300), UI(16)], 1, MENU_BORDER, 0.3, 0);
		Social_TrackFocus("soc_in_motd");

		if (my_button("soc_motd_save", [UI(318), y - UI(2)], [UI(55), UI(16)], "^2Save", ""))
			Social_SaveMotd();
		if (Social_Submitted("soc_in_motd"))
			Social_SaveMotd();
		if (my_button("soc_motd_cancel", [wsize_x - UI(80), y - UI(2)], [UI(60), UI(16)], "Cancel", ""))
			social_motd_editing = FALSE;
	}
	else
	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		if (social_guild_motd == "")
			Social_Text([UI(12), y + UI(2)], "^5MOTD: ^8(none)");
		else
			Social_Text([UI(12), y + UI(2)], Social_Fit(strcat("^5MOTD: ^7", social_guild_motd), UI(350)));

		if (social_guild_rank >= GUILD_RANK_OFFICER)
		{
			if (my_button("soc_motd_edit", [wsize_x - UI(80), y - UI(2)], [UI(60), UI(16)], "Edit", ""))
			{
				social_motd_editing = TRUE;
				social_in_motd = social_guild_motd;
				social_cur_motd = strlen(social_in_motd);
			}
		}
	}

	// ---- roster
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill(list_pos, list_size, MENU_BG_DARK, 0.5, 0);
	sui_border_box(list_pos, list_size, 1, MENU_BORDER, 0.3, 0);

	if (!social_gm_count)
		Social_Text(list_pos + [UI(8), UI(8)], "^8Loading the roster ...");

	sui_list_view_begin("soc_roster", list_pos + [UI(2), UI(2)], list_size - [UI(4), UI(4)], row_size, social_gm_count, social_roster_scroll, [UI(4), UI(4)]);
	while ((list_index = sui_list_item(row)) >= 0)
	{
		i = social_gm_order[list_index];
		sel = Social_SameName(social_gm_sel, social_gm_name[i]);

		if (Social_Row(strcat("soc_gm_", ftos(list_index)), row, row_size, sel))
		{
			social_gm_sel = social_gm_name[i];
			localsound("menu/menu_next.wav");
		}

		rankcol = "^7";
		if (social_gm_rank[i] == GUILD_RANK_LEADER)
			rankcol = "^3";
		else if (social_gm_rank[i] == GUILD_RANK_OFFICER)
			rankcol = "^5";

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		if (social_gm_online[i])
		{
			status = social_gm_zone[i];
			if (status == "")
				status = "Online";
			Social_Text(row + [UI(4), UI(3)], strcat("^7", social_gm_name[i]));
			Social_Text(row + [UI(110), UI(3)], strcat(rankcol, Guild_RankName(social_gm_rank[i])));
			Social_Text(row + [UI(215), UI(3)], strcat("^3Lv ", ftos(social_gm_level[i])));
			Social_Text(row + [UI(270), UI(3)], Social_Fit(strcat("^2", status), row_size_x - UI(275)));
		}
		else
		{
			Social_Text(row + [UI(4), UI(3)], strcat("^8", social_gm_name[i]));
			Social_Text(row + [UI(110), UI(3)], strcat("^8", Guild_RankName(social_gm_rank[i])));
			if (social_gm_level[i] > 0)
				Social_Text(row + [UI(215), UI(3)], strcat("^8Lv ", ftos(social_gm_level[i])));
			Social_Text(row + [UI(270), UI(3)], "^8Offline");
		}
	}
	sui_list_view_end();

	// ---- selected member: what your rank allows on theirs
	y = UI(254);
	selidx = -1;
	if (social_gm_sel != "")
	{
		selidx = Social_MemberIndex(social_gm_sel);
		if (selidx < 0)
			social_gm_sel = ""; // left meanwhile
	}

	x = UI(10);
	if (selidx >= 0)
	{
		if (social_gm_rank[selidx] < social_guild_rank)
		{
			if (social_guild_rank == GUILD_RANK_LEADER)
			{
				if (social_gm_rank[selidx] == GUILD_RANK_MEMBER)
				{
					if (my_button("soc_gm_promote", [x, y], [UI(70), UI(16)], "Promote", ""))
						sendevent("SocialGuildPromote", "s", social_gm_name[selidx]);
					x += UI(75);
				}
				else
				{
					if (my_button("soc_gm_demote", [x, y], [UI(70), UI(16)], "Demote", ""))
						sendevent("SocialGuildDemote", "s", social_gm_name[selidx]);
					x += UI(75);
				}
				if (my_button("soc_gm_leader", [x, y], [UI(115), UI(16)], "Make Guild Master", ""))
					Social_AskConfirm(SOCIAL_CONFIRM_LEADER, social_gm_name[selidx]);
				x += UI(120);
			}
			if (my_button("soc_gm_kick", [x, y], [UI(70), UI(16)], "^1Remove", ""))
				Social_AskConfirm(SOCIAL_CONFIRM_KICK, social_gm_name[selidx]);
			x += UI(75);
		}
		if (Social_FriendIndex(social_gm_name[selidx]) < 0)
		{
			if (!Social_SameName(social_gm_name[selidx], Social_LocalName())) // character name, LOGIN_NAME is the account
			{
				if (my_button("soc_gm_friend", [x, y], [UI(80), UI(16)], "Add Friend", ""))
					sendevent("SocialAddFriend", "s", social_gm_name[selidx]);
			}
		}
	}

	// ---- invite / leave / disband
	y = UI(276);
	if (Social_CanInvite())
	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Social_Text([UI(12), y + UI(5)], "^5Invite");
		sui_fill([UI(62), y], [UI(120), UI(18)], MENU_BG_DARK, 0.75, 0);
		text_input_control("soc_in_invite", [UI(62), y], [UI(120), UI(18)], CHARNAME_MAX, social_in_invite, social_cur_invite, FALSE);
		sui_border_box([UI(62), y], [UI(120), UI(18)], 1, MENU_BORDER, 0.3, 0);
		Social_TrackFocus("soc_in_invite");

		if (my_button("soc_invite", [UI(187), y], [UI(50), UI(18)], "Invite", ""))
			Social_InviteFromField();
		if (Social_Submitted("soc_in_invite"))
			Social_InviteFromField();
	}

	if (my_button("soc_gleave", [UI(300), y], [UI(70), UI(18)], "Leave Guild", ""))
		Social_AskConfirm(SOCIAL_CONFIRM_LEAVE, "");
	if (social_guild_rank == GUILD_RANK_LEADER)
	{
		if (my_button("soc_gdisband", [UI(375), y], [UI(65), UI(18)], "^1Disband", ""))
			Social_AskConfirm(SOCIAL_CONFIRM_DISBAND, "");
	}
};

// =========================================================
// SOCIAL SCREEN: EMOTES TAB
// =========================================================

void(vector wsize) Social_DrawEmotesTab =
{
	float i;
	float col;
	float line;
	vector bpos;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), UI(56)], "^7Click one, or type it in the chat. Everybody around you sees it.");

	for (i = 0; i < EMOTE_COUNT; i++)
	{
		col = i - floor(i / 4) * 4;
		line = floor(i / 4);
		bpos = [UI(20) + col * UI(105), UI(80) + line * UI(30)];
		if (my_button(strcat("soc_emote_", ftos(i)), bpos, [UI(100), UI(24)], strcat(Emote_Name(i), "  ^8/", strtolower(Emote_Name(i))), ""))
			sendevent("SocialEmote", "f", i);
	}

};

// =========================================================
// SOCIAL SCREEN: MARRIAGE TAB
// =========================================================

// Marriage level is display only: level 100 takes 365 days married (1 year of playing).
// It changes no bonus.
void(vector wsize) Social_DrawMarriageTab =
{
	float lvl = min(100, floor(social_marriage_days * 100 / 365));
	float near = Social_SpouseNear();
	float tp_left = max(0, social_marriage_tp - (time - social_marriage_tp_received));
	float tp_mins = ceil(tp_left / 60);
	float in_overworld = (Map_IsWorld());
	float y = UI(52);
	string state = "";
	string reason = "";

	// Never draw married content while unmarried (the state event normally falls back
	// to Friends first; this is the guard if the tab is somehow open without a spouse)
	if (social_spouse == "")
	{
		social_tab = SOCIAL_TAB_FRIENDS;
		return;
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	// ---- header
	Social_Text([UI(12), y], Social_Fit(sprintf("^5Married to ^3%s", social_spouse), wsize_x - UI(24)));
	y += UI(16);

	// ---- days + level, with a thin level progress bar under it (full at 365 days)
	Social_Text([UI(12), y], sprintf("^7Days married: ^3%g   ^7Marriage Level ^3%g ^7/ 100", social_marriage_days, lvl));
	y += UI(14);
	sui_fill([UI(12), y], [UI(200), UI(8)], MENU_BG_DARK, 0.75, 0);
	if (lvl > 0)
		sui_fill([UI(12), y], [UI(200) * lvl / 100, UI(8)], MENU_HIGHLIGHT, 0.8, 0);
	sui_border_box([UI(12), y], [UI(200), UI(8)], 1, MENU_BORDER, 0.3, 0);
	y += UI(20);

	// ---- perks: each marked by whether it is active right now (spouse within 2000 units)
	Social_Text([UI(12), y], "^5Spouse perks");
	y += UI(14);
	if (near)
		state = "^2Active";
	else
		state = "^8Out of range";
	Social_Text([UI(12), y], strcat("^7+5% EXP   ", state));
	y += UI(11);
	Social_Text([UI(12), y], strcat("^7+3% monster gold   ", state));
	y += UI(11);
	Social_Text([UI(12), y], strcat("^7-2% damage   ", state));
	y += UI(11);
	Social_Text([UI(12), y], strcat("^7+5% mana regen   ", state));
	y += UI(11);
	Social_Text([UI(12), y], "^8Perks apply while your spouse is within 2000 units.");
	y += UI(18);

	// ---- spouse location
	Social_Text([UI(12), y], "^5Spouse location");
	y += UI(14);
	if (social_spouse_online)
	{
		Social_Text([UI(12), y], "^2Spouse is online");
		y += UI(11);
		if (social_spouse_zone != "")
		{
			Social_Text([UI(12), y], Social_Fit(strcat("^7In ", social_spouse_zone), wsize_x - UI(24)));
			y += UI(11);
		}
		if (social_spouse_dist >= 0)
		{
			Social_Text([UI(12), y], sprintf("^7%g units away", social_spouse_dist));
			y += UI(11);
		}
	}
	else
		Social_Text([UI(12), y], "^8Spouse is offline");
	y += UI(18);

	// ---- teleport to spouse: enabled only when the spouse is online, the cooldown
	// is ready and we are in the overworld. PvP is enforced server-side (the client
	// cannot reliably know a far-away spouse's PvP state).
	if (!social_spouse_online)
		reason = "Spouse is offline";
	else if (tp_left > 0)
	{
		if (tp_mins <= 1)
			reason = "Teleport ready in 1 minute";
		else
			reason = sprintf("Teleport ready in %g minutes", tp_mins);
	}
	else if (!in_overworld)
		reason = "Only works in the overworld";

	if (reason == "")
	{
		if (my_button("soc_marry_tp", [UI(12), y], [UI(140), UI(18)], "Teleport to Spouse", ""))
			sendevent("SocialMarriageTeleport", "");
	}
	else
	{
		// Greyed button: same shape as a real one, muted colours, no click registered
		sui_push_frame([UI(12), y], [UI(140), UI(18)]);
		sui_fill([0, 0], [UI(140), UI(18)], MENU_BUTTON, 0.4, 0);
		sui_border_box([0, 0], [UI(140), UI(18)], 1, MENU_BUTTON_BORDER, 0.25, 0);
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
		sui_text([0, 0], MENU_TEXT_SMALL, "Teleport to Spouse", MENU_TEXT_2, 1, 0);
		sui_pop_frame();
	}
	y += UI(22);
	if (reason != "")
	{
		Social_Text([UI(12), y], strcat("^8", reason));
		y += UI(11);
	}
	Social_Text([UI(12), y], "^8Requires PvP off on both ends.");

	// ---- divorce, at the bottom (moved here unchanged from the Friends tab)
	if (my_button("soc_divorce", [UI(12), UI(286)], [UI(110), UI(16)], "^1Request Divorce", ""))
		sendevent("SocialDivorceRequest", "");
};

// =========================================================
// SOCIAL SCREEN
// =========================================================

void(vector wsize) Social_DrawConfirm =
{
	vector cpos;
	vector csize = [UI(260), UI(80)];
	string question = "";

	if (social_confirm == SOCIAL_CONFIRM_LEAVE)
		question = sprintf("Leave <%s>?", social_guild);
	else if (social_confirm == SOCIAL_CONFIRM_DISBAND)
		question = sprintf("^1Disband <%s>? ^7This can't be undone.", social_guild);
	else if (social_confirm == SOCIAL_CONFIRM_KICK)
		question = sprintf("Remove %s from the guild?", social_confirm_name);
	else if (social_confirm == SOCIAL_CONFIRM_LEADER)
		question = sprintf("Make %s Guild Master? You become an officer.", social_confirm_name);
	else if (social_confirm == SOCIAL_CONFIRM_UNFRIEND)
		question = sprintf("Remove %s from your friends?", social_confirm_name);
	else if (social_confirm == SOCIAL_CONFIRM_PARTYLEAVE)
		question = "Leave your party?";
	else if (social_confirm == SOCIAL_CONFIRM_PARTYDISBAND)
		question = "^1Disband your party? ^7This can't be undone.";

	cpos = [(wsize_x - csize_x) * 0.5, (wsize_y - csize_y) * 0.5];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill([0, 0], wsize, '0 0 0', 0.4, 0);
	sui_fill(cpos, csize, MENU_BG_DARK, 0.95, 0);
	sui_border_box(cpos, csize, 1, MENU_BORDER, 0.6, 0);
	Social_Text(cpos + [UI(10), UI(14)], Social_Fit(question, csize_x - UI(20)));

	if (my_button("soc_confirm_yes", cpos + [UI(35), UI(48)], [UI(80), UI(18)], "^2Yes", ""))
		Social_DoConfirm();
	if (my_button("soc_confirm_no", cpos + [UI(145), UI(48)], [UI(80), UI(18)], "No", ""))
	{
		social_confirm = 0;
		social_confirm_name = "";
	}
};

void() User_SocialScreen =
{
	vector wsz = [UI(460), UI(310)];
	float t;
	string tabname;

	if (getstatf(STAT_HEALTH) <= 0)
		return;

	social_focus_id = ""; // set again by the field that has the keyboard (Social_TrackFocus)

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], wsz);

	sui_fill([0, 0], wsz, MENU_BG, 0.75, 0);

	// ---- title
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(5)], MENU_TEXT_MEDIUM * UI_TextScale(), "^2Social", MENU_TEXT_1, 1, 0);

	// ---- tabs
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	for (t = 0; t < 4; t++)
	{
		if (t == SOCIAL_TAB_FRIENDS)
			tabname = "Friends";
		else if (t == SOCIAL_TAB_GUILD)
			tabname = "Guild";
		else if (t == SOCIAL_TAB_EMOTES)
			tabname = "Emotes";
		else
			tabname = "Marriage";

		if (social_tab == t)
		{
			sui_fill([UI(10) + t * UI(85), UI(28)], [UI(80), UI(16)], MENU_HIGHLIGHT, 0.35, 0);
			sui_fill([UI(10) + t * UI(85), UI(44)], [UI(80), UI(2)], MENU_HIGHLIGHT, 1, 0);
		}
		// The Marriage tab is greyed out while unmarried: plain muted label in the same
		// place and size as the other tabs, no button, so it can't be switched to
		if (t == SOCIAL_TAB_MARRIAGE && social_spouse == "")
		{
			// (centred by hand: with SUI_ALIGN_CENTER the position counts from the middle of the window)
			sui_text([UI(10) + t * UI(85) + UI(40) - stringwidth("Marriage", TRUE, MENU_TEXT_SMALL) * 0.5, UI(28) + UI(8) - MENU_TEXT_SMALL_y * 0.5],
				MENU_TEXT_SMALL, "Marriage", MENU_TEXT_2, 1, 0);
		}
		else if (my_button(strcat("soc_tab_", ftos(t)), [UI(10) + t * UI(85), UI(28)], [UI(80), UI(16)], tabname, ""))
		{
			if (social_tab != t)
			{
				social_tab = t;
				social_confirm = 0;
				social_friend_menu_open = FALSE;
				localsound("menu/menu_next.wav");
			}
		}
	}

	if (social_tab != SOCIAL_TAB_EMOTES)
	{
		if (my_button("soc_refresh", [wsz_x - UI(80), UI(28)], [UI(70), UI(16)], "Refresh", ""))
			sendevent("SocialRefresh", "");
	}

	// ---- tab contents
	if (social_tab == SOCIAL_TAB_FRIENDS)
		Social_DrawFriendsTab(wsz);
	else if (social_tab == SOCIAL_TAB_GUILD)
	{
		if (social_guild == "")
			Social_DrawNoGuild(wsz);
		else
			Social_DrawGuild(wsz);
	}
	else if (social_tab == SOCIAL_TAB_MARRIAGE)
		Social_DrawMarriageTab(wsz);
	else
		Social_DrawEmotesTab(wsz);

	if (social_confirm)
		Social_DrawConfirm(wsz);

	// ---- close
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("soc_close", [0, 0], [UI(15), UI(15)], "X", ""))
		sendevent("ShutDownMenus", "");

	sui_frame_9slice([0, 0], wsz, UI(36));
	sui_pop_frame();

	social_submit_id = ""; // an Enter for a field that wasn't drawn this frame is dropped
	if (Social_FocusedField() != "")
		sui_hijack_kb_nav(KB_DIR_UP | KB_DIR_DOWN | KB_DIR_LEFT | KB_DIR_RIGHT); // arrows / WASD stay in the field
};

// =========================================================
// RIGHT-CLICK PLAYER MENU (cursor mode, no menu open)
// =========================================================

// The other player under the mouse cursor, nearest first. world if none.
entity() Social_PlayerUnderCursor =
{
	entity b;
	entity best = world;
	float bestdist = 0;
	float dist;
	vector eye = getproperty(VF_ORIGIN);
	vector st;
	vector sb;
	float h;
	float w;
	float midx;

	for (b = world; (b = find(b, classname, "player")); )
	{
		if (b.entnum == player_localentnum)
			continue;
		if (b.modelindex == 0)
			continue;
		if (b.netname == "")
			continue;
		if (b.alpha > 0)
		{
			if (b.alpha < 0.35)
				continue; // sneaking: can't be picked out
		}

		dist = vlen(b.origin - vPlayerOrigin);
		if (dist > SOCIAL_PICK_DIST)
			continue;

		st = project(b.origin + [0, 0, b.maxs_z + 14 + Rider_Lift(b)]); // above the head, the name tag counts too
		sb = project(b.origin);
		if (st_z <= 0)
			continue;
		if (sb_z <= 0)
			continue;

		h = sb_y - st_y;
		if (h < 12)
			h = 12;
		w = max(h * 0.45, 14);
		midx = (st_x + sb_x) * 0.5;

		if (cursor_pos_x < midx - w * 0.5)
			continue;
		if (cursor_pos_x > midx + w * 0.5)
			continue;
		if (cursor_pos_y < st_y)
			continue;
		if (cursor_pos_y > st_y + h)
			continue;

		// not behind a wall
		traceline(eye, b.origin + [0, 0, b.maxs_z * 0.6], TRUE, world);
		if (trace_fraction < 1)
			continue;

		if (!best || dist < bestdist)
		{
			best = b;
			bestdist = dist;
		}
	}
	return best;
};

// =========================================================
// HOVER HIGHLIGHT (cursor mode, no menu open)
// =========================================================
// The other player under the mouse cursor is drawn lit up (Player_HoverApply, cl_player.qc). It uses the
// same picking as the right-click menu, so whoever lights up is whoever a right-click would open.
// Worked out after renderscene with the final camera, so the player predraws use it on the next frame
// (the predraws run in addentities, before the camera is placed).

var float autocvar_tremor_hover_highlight = 1; // 0 = no highlight on the player under the mouse cursor

entity hover_player; // world if none

void(float player_menu) Social_HoverUpdate =
{
	entity b;

	hover_player = world;

	if (!autocvar_tremor_hover_highlight)
		return;
	if (!cursor_mode)
		return;
	if (player_menu != MENU_OFF)
		return;
	if (!getstatf(STAT_LOGGEDIN))
		return;

	// right-click menu open: keep its player lit instead of whoever is under the cursor now
	if (social_ctx_open)
	{
		for (b = world; (b = find(b, classname, "player")); )
		{
			if (b.entnum == player_localentnum)
				continue;
			if (b.netname == social_ctx_name)
			{
				if (b.alpha > 0)
				{
					if (b.alpha < 0.35)
						return; // started sneaking: don't give them away
				}
				hover_player = b;
				return;
			}
		}
		return;
	}

	hover_player = Social_PlayerUnderCursor();
};

// Right-click on a party frame (top-left). TRUE if the cursor was on a frame
// (the click is used up either way, so it never falls through to picking a
// player standing behind the frames). The leader gets Promote / Remove for
// any other member, including members on other maps (the registry is
// cross-map and the server validates leadership); a non-leader gets Inspect
// for a same-map member only. Right-clicking your own frame, or another
// member's frame as a non-leader when they are on another map, just closes
// any open menu.
float() Social_PartyFrameRightClick =
{
	float i;
	vector pos;
	vector size;
	string lname;
	float leader;
	entity e;

	if (party_count <= 0)
		return FALSE;

	size = [UI(PARTY_FRAME_W), UI(PARTY_FRAME_H)];
	for (i = 0; i < party_count; i++)
	{
		pos = [UI(PARTY_FRAME_X), UI(PARTY_FRAME_Y) + i * (size_y + UI(PARTY_FRAME_GAP))];
		if (cursor_pos_x < pos_x || cursor_pos_x > pos_x + size_x)
			continue;
		if (cursor_pos_y < pos_y || cursor_pos_y > pos_y + size_y)
			continue;

		lname = Social_LocalName();
		leader = Party_LocalIsLeader();
		if (Social_SameName(party_member_name[i], lname))
		{
			social_ctx_open = FALSE;
			return TRUE;
		}
		if (!leader)
		{
			if (!party_member_samemap[i])
			{
				social_ctx_open = FALSE;
				return TRUE;
			}
		}

		party_target_name = party_member_name[i];
		social_ctx_open = TRUE;
		social_ctx_party_frame = TRUE;
		social_ctx_name = party_member_name[i];
		social_ctx_level = party_member_level[i];
		social_ctx_guild = "";
		if (party_member_samemap[i])
		{
			// Guild tag for the menu header, when their entity is on this map
			for (e = world; (e = find(e, classname, "player")); )
			{
				if (Social_SameName(e.netname, social_ctx_name))
				{
					social_ctx_guild = e.guildname;
					break;
				}
			}
		}
		social_ctx_pos = [cursor_pos_x + 4, cursor_pos_y + 4];
		localsound("menu/menu_next.wav");
		return TRUE;
	}
	return FALSE;
};

// Right mouse button pressed. TRUE if it opened / closed the player menu (the click is used up).
float(float player_menu) Social_RightClick =
{
	entity b;

	if (player_menu != MENU_OFF)
		return FALSE;
	if (!cursor_mode)
		return FALSE;
	if (!getstatf(STAT_LOGGEDIN))
		return FALSE;

	// Party frames sit over the game view: they win over 3D player picking
	if (Social_PartyFrameRightClick())
		return TRUE;

	b = Social_PlayerUnderCursor();
	if (!b)
	{
		if (social_ctx_open)
		{
			social_ctx_open = FALSE;
			return TRUE;
		}
		if (target_frame_name != "")
		{
			target_frame_name = "";
			return TRUE;
		}
		return FALSE;
	}

	target_frame_name = b.netname; // right-clicking them targets them too
	social_ctx_open = TRUE;
	social_ctx_party_frame = FALSE;
	social_ctx_name = b.netname;
	social_ctx_guild = b.guildname;
	social_ctx_level = b.level;
	social_ctx_pos = [cursor_pos_x + 4, cursor_pos_y + 4];
	localsound("menu/menu_next.wav");
	return TRUE;
};

// Left mouse button pressed in cursor mode: target the player under the cursor
// (their frame shows top-left, Social_DrawTargetFrame), or clear the target
// on empty ground. TRUE if the click is used up. Clicks on UI elements (party
// frames, HUD buttons, the context menu) belong to the UI and never reach the
// picking: the hover list from the last drawn frame says the cursor is on one.
float(float player_menu) Social_LeftClick =
{
	entity b;

	if (player_menu != MENU_OFF)
		return FALSE;
	if (!cursor_mode)
		return FALSE;
	if (!getstatf(STAT_LOGGEDIN))
		return FALSE;
	if (_hover_action_count > 0)
		return FALSE; // party frame / HUD button / menu row: the UI's click

	b = Social_PlayerUnderCursor();
	if (b)
	{
		target_frame_name = b.netname;
		localsound("menu/menu_next.wav");
		return TRUE;
	}
	if (target_frame_name != "")
	{
		target_frame_name = "";
		return TRUE;
	}
	return FALSE;
};

// The right-click menu cannot inspect another player's private inventory.
// Show the proposal action while unmarried; the server validates both players' bands.
void() Social_DrawContextMenu =
{
	float rows; // counted below, per menu flavour
	float can_invite = FALSE;
	float can_propose = FALSE;
	float party_row = 0; // 1 = Invite to Party, 2 = Promote + Remove (leader, member target)
	float party_idx = Party_MemberIndex(social_ctx_name);
	float party_samemap = FALSE;
	float in_spar = (spar_opponent != "");
	float row_h = UI(16);
	float pad = UI(4);
	float header_h = UI(26);
	float y;
	vector bsize;
	float isfriend = (Social_FriendIndex(social_ctx_name) >= 0);

	if (party_idx >= 0)
		party_samemap = party_member_samemap[party_idx];

	if (social_ctx_party_frame)
	{
		// Party-frame menu: Promote / Remove for the leader, Inspect for a
		// same-map member, Cancel. Nothing else (no guild / marriage / spar
		// rows: the target may be on another map).
		if (party_idx < 0)
		{
			// They left / were removed / the party disbanded under the open menu
			social_ctx_open = FALSE;
			return;
		}
		if (!Party_LocalIsLeader())
		{
			if (!party_samemap)
			{
				// Inspect-only menu and they are no longer on this map
				social_ctx_open = FALSE;
				return;
			}
		}
		rows = 1; // Cancel
		if (party_samemap)
			rows = rows + 1; // Inspect
	}
	else
	{
		rows = 4; // Inspect, Whisper, Add / Remove Friend, Cancel
		if (Social_CanInvite())
		{
			if (social_ctx_guild == "")
			{
				can_invite = TRUE;
				rows = rows + 1;
			}
		}

		// Inventory is not replicated to the client, so don't gate this on our own band.
		// The server checks that both players have a Wedding Band before creating the proposal.
		if (social_spouse == "")
		{
			can_propose = TRUE;
			rows = rows + 1;
		}
	}

	// Party rows: invite when solo or leader with room; leader managing a member
	if (party_idx >= 0)
	{
		// Target is in our party: leader gets Promote + Remove rows (never for ourself)
		if (Party_LocalIsLeader())
		{
			if (!Social_SameName(social_ctx_name, Social_LocalName()))
				party_row = 2;
		}
		if (party_row == 2)
			rows = rows + 2;
	}
	else if (!social_ctx_party_frame)
	{
		if (party_count == 0)
		{
			party_row = 1;
			rows = rows + 1;
		}
		else if (party_count < PARTY_MAX)
		{
			if (Party_LocalIsLeader())
			{
				party_row = 1;
				rows = rows + 1;
			}
		}
	}

	if (!social_ctx_party_frame)
	{
		// One spar row always shows: "Challenge to Spar" when you are not in a spar,
		// "Forfeit Spar" while you are in one (countdown or active)
		rows = rows + 1;
	}

	social_ctx_size = [UI(130), header_h + rows * (row_h + UI(2)) + pad];
	bsize = [social_ctx_size_x - pad * 2, row_h];

	// keep it on screen
	if (social_ctx_pos_x + social_ctx_size_x > g_width)
		social_ctx_pos_x = g_width - social_ctx_size_x;
	if (social_ctx_pos_y + social_ctx_size_y > g_height)
		social_ctx_pos_y = g_height - social_ctx_size_y;
	if (social_ctx_pos_x < 0)
		social_ctx_pos_x = 0;
	if (social_ctx_pos_y < 0)
		social_ctx_pos_y = 0;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(social_ctx_pos, social_ctx_size);

	sui_fill([0, 0], social_ctx_size, MENU_BG_DARK, 0.95, 0);
	sui_border_box([0, 0], social_ctx_size, 1, MENU_BUTTON_BORDER, 0.6, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([pad, pad], Social_Fit(sprintf("^5%s ^3Lv %g", social_ctx_name, social_ctx_level), social_ctx_size_x - pad * 2));
	if (social_ctx_guild != "")
		Social_Text([pad, pad + UI(11)], Social_Fit(strcat("^2<", social_ctx_guild, ">"), social_ctx_size_x - pad * 2));

	y = header_h;

	// Inspect needs them on this map (the server also checks distance);
	// a party-frame menu for an other-map member skips it
	if (!social_ctx_party_frame || party_samemap)
	{
		if (my_button("soc_ctx_inspect", [pad, y], bsize, "Inspect", ""))
		{
			sendevent("SocialInspect", "s", social_ctx_name);
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);
	}

	if (!social_ctx_party_frame)
	{
		// Opens the chat input box as a "Tell" box for them (cl_chat.qc)
		if (my_button("soc_ctx_whisper", [pad, y], bsize, "Whisper", ""))
		{
			ChatInput_Open(CHATTYPE_WHISPER, social_ctx_name, "");
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);

		if (isfriend)
		{
			if (my_button("soc_ctx_friend", [pad, y], bsize, "Remove Friend", ""))
			{
				sendevent("SocialRemoveFriend", "s", social_ctx_name);
				social_ctx_open = FALSE;
			}
		}
		else
		{
			if (my_button("soc_ctx_friend", [pad, y], bsize, "Add Friend", ""))
			{
				sendevent("SocialAddFriend", "s", social_ctx_name);
				social_ctx_open = FALSE;
			}
		}
		y += row_h + UI(2);
	}

	if (can_invite)
	{
		if (my_button("soc_ctx_invite", [pad, y], bsize, "Invite to Guild", ""))
		{
			sendevent("SocialGuildInvite", "s", social_ctx_name);
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);
	}

	if (can_propose)
	{
		if (my_button("soc_ctx_marry", [pad, y], bsize, "Propose Marriage", ""))
		{
			sendevent("SocialMarriagePropose", "s", social_ctx_name);
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);
	}

	if (!social_ctx_party_frame)
	{
		if (in_spar)
		{
			if (my_button("soc_ctx_forfeit", [pad, y], bsize, "Forfeit Spar", ""))
			{
				sendevent("SocialSparForfeit", "");
				social_ctx_open = FALSE;
			}
			y += row_h + UI(2);
		}
		else
		{
			if (my_button("soc_ctx_spar", [pad, y], bsize, "Challenge to Spar", ""))
			{
				sendevent("SocialSparChallenge", "s", social_ctx_name);
				social_ctx_open = FALSE;
			}
			y += row_h + UI(2);
		}
	}

	if (party_row == 1)
	{
		if (my_button("soc_ctx_party_invite", [pad, y], bsize, "Invite to Party", ""))
		{
			sendevent("PartyInvite", "s", social_ctx_name);
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);
	}
	else if (party_row == 2)
	{
		if (my_button("soc_ctx_party_promote", [pad, y], bsize, "Promote to Leader", ""))
		{
			sendevent("PartyPromote", "s", social_ctx_name);
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);
		if (my_button("soc_ctx_party_kick", [pad, y], bsize, "Remove from Party", ""))
		{
			sendevent("PartyKick", "s", social_ctx_name);
			social_ctx_open = FALSE;
		}
		y += row_h + UI(2);
	}

	if (my_button("soc_ctx_cancel", [pad, y], bsize, "Cancel", ""))
		social_ctx_open = FALSE;

	sui_pop_frame();
};

// One unit frame: label, health bar, mana bar. Shared by the party frames
// and the target frame (both top-left) so they always match. The
// action element makes clicks on the frame belong to the UI (party frames
// select/inspect; the target frame just absorbs the click).
void(vector fpos, vector fsize, string label, float hp, float maxhp, float mana, float maxmana, float grey, float selected, string action_id) Social_DrawUnitFrame =
{
	float frac;
	vector barcol;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(fpos, fsize);
	sui_fill([0, 0], fsize, MENU_BG_DARK, grey ? 0.55 : 0.85, 0);
	if (selected)
		sui_border_box([0, 0], fsize, 1, MENU_HIGHLIGHT, 0.9, 0);
	else
		sui_border_box([0, 0], fsize, 1, MENU_BUTTON_BORDER, grey ? 0.25 : 0.6, 0);

	Social_Text([UI(4), UI(2)], Social_Fit(label, fsize_x - UI(8)));

	// Health bar
	sui_fill([UI(4), UI(14)], [fsize_x - UI(8), UI(7)], '0.08 0.08 0.08', 0.9, 0);
	if (maxhp > 0 && hp > 0)
	{
		frac = hp / maxhp;
		if (frac > 1)
			frac = 1;
		barcol = '0.15 0.75 0.2';
		if (frac < 0.5)
			barcol = '0.85 0.7 0.1';
		if (frac < 0.25)
			barcol = '0.85 0.15 0.1';
		if (grey)
			barcol = barcol * 0.45;
		sui_fill([UI(4), UI(14)], [(fsize_x - UI(8)) * frac, UI(7)], barcol, 0.95, 0);
	}
	// Mana bar
	sui_fill([UI(4), UI(23)], [fsize_x - UI(8), UI(5)], '0.08 0.08 0.08', 0.9, 0);
	if (maxmana > 0 && mana > 0)
	{
		frac = mana / maxmana;
		if (frac > 1)
			frac = 1;
		barcol = '0.15 0.35 0.9';
		if (grey)
			barcol = barcol * 0.45;
		sui_fill([UI(4), UI(23)], [(fsize_x - UI(8)) * frac, UI(5)], barcol, 0.95, 0);
	}

	sui_action_element([0, 0], fsize, action_id, sui_noop);
	sui_pop_frame();
};

// Party frames, top-left: name, level, health + mana bars, leader marked,
// other-map / out-of-range members greyed with their zone. Left-click a
// frame to select that member (and inspect them when on this map).
// Right-click a frame for the party menu (Social_PartyFrameRightClick).
void() Social_DrawPartyFrames =
{
	float i;
	vector pos;
	vector size;
	float grey;
	string label;
	entity e;

	if (party_count <= 0)
		return;

	size = [UI(PARTY_FRAME_W), UI(PARTY_FRAME_H)];
	pos = [UI(PARTY_FRAME_X), UI(PARTY_FRAME_Y)];

	for (i = 0; i < party_count; i++)
	{
		grey = FALSE;
		if (!party_member_samemap[i])
			grey = TRUE;
		else if (!party_member_inrange[i])
			grey = TRUE;

		label = sprintf("^5%s ^3Lv %g", party_member_name[i], party_member_level[i]);
		if (party_member_leader[i])
			label = strcat(label, " ^3(Leader)");
		if (grey)
		{
			if (party_member_zone[i] != "")
				label = strcat(label, " ^8", party_member_zone[i]);
			else
				label = strcat(label, " ^8away");
		}
		Social_DrawUnitFrame(pos, size, label, party_member_hp[i], party_member_maxhp[i],
			party_member_mana[i], party_member_maxmana[i], grey,
			Social_SameName(party_member_name[i], party_target_name), sprintf("party_frame_%g", i));

		if (sui_is_clicked(sprintf("party_frame_%g", i)))
		{
			party_target_name = party_member_name[i];
			if (party_member_samemap[i])
			{
				// Select them as the current target entity (not weapon lock-on:
				// friendly fire is off) and open inspect, the existing target UI
				for (e = world; (e = find(e, classname, "player")); )
				{
					if (e.netname == party_member_name[i])
					{
						if (e.entnum != player_localentnum)
						{
							lock_on_target = e;
							lock_on_active = FALSE;
							sendevent("SocialInspect", "s", party_member_name[i]);
						}
						break;
					}
				}
			}
		}
		pos_y = pos_y + size_y + UI(PARTY_FRAME_GAP);
	}

	// Leave / disband under the frames
	if (my_button("party_leave", pos, [UI(72), UI(15)], "Leave Party", ""))
		Social_AskConfirm(SOCIAL_CONFIRM_PARTYLEAVE, "");
	// Leader is us when the leader name is the local player's (server enforces too)
	if (Party_LocalIsLeader())
	{
		if (my_button("party_disband", pos + [UI(76), 0], [UI(74), UI(15)], "Disband", ""))
			Social_AskConfirm(SOCIAL_CONFIRM_PARTYDISBAND, "");
	}
};

// Target frame, top-left: the player left-clicked in cursor mode, drawn
// like a party frame from their replicated entity (health / mana / level
// ride the player entity update, sv_player.qc). Clears itself when they
// leave the map / replication range (entity gone) or start sneaking; greyed
// past name-tag range while still replicated, and marked Dead at 0 health
// until they respawn or are cleared. Stacks under the party frames and
// their Leave/Disband row (Social_DrawPartyFrames geometry); solo it sits
// at the party anchor. The centred spar banner never reaches x UI(178)
// even at the narrowest virtual width (800: banner starts at UI(260)).
void() Social_DrawTargetFrame =
{
	entity e;
	entity target = world;
	vector size;
	vector pos;
	string label;
	float grey;

	if (target_frame_name == "")
		return;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.entnum == player_localentnum)
			continue;
		if (Social_SameName(e.netname, target_frame_name))
		{
			target = e;
			break;
		}
	}
	if (!target)
	{
		target_frame_name = ""; // left the map / out of replication range
		return;
	}
	if (target.alpha > 0)
	{
		if (target.alpha < 0.35)
		{
			target_frame_name = ""; // sneaking: don't keep tracking them
			return;
		}
	}

	grey = (vlen(target.origin - vPlayerOrigin) > SOCIAL_PICK_DIST);
	label = sprintf("^5%s ^3Lv %g", target.netname, target.level);
	if (target.guildname != "")
		label = strcat(label, " ^2<", target.guildname, ">");
	if (target.health <= 0)
		label = strcat(label, " ^1Dead");
	else if (grey)
		label = strcat(label, " ^8away");

	size = [UI(TARGET_FRAME_W), UI(TARGET_FRAME_H)];
	pos = [UI(PARTY_FRAME_X), UI(PARTY_FRAME_Y)];
	if (party_count > 0)
	{
		// Below the member frames plus the Leave/Disband row under them
		// (UI(15) tall), with the usual frame gap. party_count is the
		// drawn count (capped at PARTY_MAX when parsed), matching
		// Social_DrawPartyFrames exactly.
		pos_y = pos_y + party_count * (UI(PARTY_FRAME_H) + UI(PARTY_FRAME_GAP))
			+ UI(15) + UI(PARTY_FRAME_GAP);
	}
	Social_DrawUnitFrame(pos, size, label, target.health, target.max_health,
		target.mana, target.max_mana, grey, TRUE, "target_frame");
};

// Party invitation dialog: same shape as the guild invite dialog, stacked
// below any other pending dialogs
void(float player_menu) Social_DrawPartyDialog =
{
	vector wsz = [UI(280), UI(62)];
	vector pos;
	string key;

	pos = [(g_width - wsz_x) * 0.5, UI(70)];
	if (Social_InvitePending())
		pos_y = pos_y + UI(70);
	if (Social_MarriagePending())
		pos_y = pos_y + UI(70);
	if (Social_DivorcePending())
		pos_y = pos_y + UI(70);
	if (Social_SparPending())
		pos_y = pos_y + UI(70);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, wsz);
	sui_fill([0, 0], wsz, MENU_BG_DARK, 0.9, 0);
	sui_border_box([0, 0], wsz, 1, MENU_BUTTON_BORDER, 0.6, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(8), UI(7)], Social_Fit(sprintf("^5%s ^7invites you to join their party.", party_invite_from), wsz_x - UI(16)));
	if (!cursor_mode)
	{
		key = Social_CursorKeyName();
		if (key == "")
			Social_Text([UI(8), UI(22)], "^8Turn on the mouse cursor to answer.");
		else
			Social_Text([UI(8), UI(22)], sprintf("^8Press %s for the mouse cursor to answer.", key));
	}
	if (my_button("party_dlg_accept", [UI(8), UI(38)], [UI(80), UI(16)], "^2Accept", ""))
		Social_AnswerParty(TRUE);
	if (my_button("party_dlg_decline", [UI(95), UI(38)], [UI(80), UI(16)], "^1Decline", ""))
		Social_AnswerParty(FALSE);
	sui_pop_frame();
};

// =========================================================
// INSPECT WINDOW
// =========================================================

float() Social_InspectGearScore =
{
	float armor = si_armor + si_helmet + si_greaves + si_cape + si_boots + si_shoulders + si_gloves + si_ring1 + si_ring2 + si_necklace
		+ Jewel_TotalScore(si_ring1name, si_ring2name, si_necklacename);

	// Same PvP term as the character screen (GearScore_PvpScore, cl_hud.qc):
	// inspect used to skip it, undercounting Resolve/Ascendant gear on others.
	return GearScore_PvpScore(si_helmetname, si_shouldersname, si_armorname, si_glovesname, si_greavesname, si_bootsname, si_mainhand, si_offhand, si_block, si_atmin, si_atmax, si_atspeed, si_projmin, si_projmax)
		+ GearScore_Calc(armor, si_block, si_mainhand, si_offhand, si_attype, si_atmin, si_atmax, si_atspeed, si_projmin, si_projmax);
};

void() Social_DrawInspect =
{
	vector wsz = [UI(380), UI(380)]; // 55 taller for the greaves, cape, boots, shoulders and gloves lines (2026-12-07), 33 more for the necklace and rings (2026-12-08), 22 more for the Renown and Reaper Marks lines (2026-12-08)
	vector p;
	float i;
	float dps = 0;
	string dps_type = "";
	string pvptext;
	string hdr;
	float isfriend = (Social_FriendIndex(si_name) >= 0);
	float bx;
	string sval_str;

	Calc_DPS(si_atmin, si_atmax, si_atspeed, si_attype, si_projmin, si_projmax,
		si_skill[0], si_skill[1], si_skill[2], si_skill[3], si_skill[11], dps, dps_type);

	if (si_pvp == 1)
		pvptext = "^1PvP: On";
	else
		pvptext = "^2PvP: Off";

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], wsz);

	sui_fill([0, 0], wsz, MENU_BG, 0.85, 0);
	sui_border_box([0, 0], wsz, 2, MENU_BORDER, 0.4, 0);

	// ---- header
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(10), UI(6)], MENU_TEXT_MEDIUM * UI_TextScale() * 0.75, strcat("^5", si_name), MENU_TEXT_1, 1, 0);
	Social_Text([UI(10), UI(22)], sprintf("^7Level %g %s", si_level, si_gender));
	// Guild and spouse on one line, like the character screen: "<Guild> Married to <name>", green then pink
	hdr = "";
	if (si_guild != "")
		hdr = strcat("^2<", si_guild, ">");
	if (si_spouse != "")
	{
		if (hdr != "")
			hdr = strcat(hdr, " ");
		hdr = strcat(hdr, "^xFABMarried to ", si_spouse);
	}
	if (hdr != "")
		Social_Text([UI(10), UI(33)], hdr);

	// ---- gear and stats (left)
	p = [UI(10), UI(50)];
	sui_fill(p - [UI(4), UI(4)], [UI(220), UI(300)], MENU_BG_DARK, 0.5, 0);
	Social_Text(p, "^6Equipment"); p_y += UI(13);
	Social_Text(p, Social_Fit(strcat("^5Main Hand: ^7", si_mainhand), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Off Hand: ^7", si_offhand), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Armor: ^7", si_armorname), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Helmet: ^7", si_helmetname), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Shoulders: ^7", si_shouldersname), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Greaves: ^7", si_greavesname), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Cape: ^7", si_capename), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Gloves: ^7", si_glovesname), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Boots: ^7", si_bootsname), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Necklace: ^7", si_necklacename), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Ring 1: ^7", si_ring1name), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Ring 2: ^7", si_ring2name), UI(210))); p_y += UI(11);
	Social_Text(p, Social_Fit(strcat("^5Spell: ^7", si_spell), UI(210))); p_y += UI(17);

	Social_Text(p, "^6Stats"); p_y += UI(13);
	Social_Text(p, sprintf("^5Health: ^7%g / %g", ceil(si_health), si_maxhealth)); p_y += UI(11);
	Social_Text(p, sprintf("^5Mana: ^7%g / %g", ceil(si_mana), si_maxmana)); p_y += UI(11);
	Social_Text(p, sprintf("^5Attack: ^7%g-%g", si_atmin, si_atmax)); p_y += UI(11);
	Social_Text(p, Social_Fit(sprintf("^1DPS: ^7%.2f ^8(%s)", dps, dps_type), UI(210))); p_y += UI(11);
	Social_Text(p, sprintf("^5Spell Power: ^7%g-%g", si_spmin, si_spmax)); p_y += UI(11);
	Social_Text(p, sprintf("^5Armor: ^7%g   ^5Block: ^7%g", si_armor + si_helmet + si_greaves + si_cape + si_boots + si_shoulders + si_gloves + si_ring1 + si_ring2 + si_necklace, si_block)); p_y += UI(11);
	Social_Text(p, strcat("^6Gear Score: ^xFAB", ftos(Social_InspectGearScore()))); p_y += UI(11);
	Social_Text(p, pvptext); p_y += UI(11);
	// Renown, same wording as the character screen (cl_hud.qc); Reaper Marks in red, like the character screen
	if (si_renown > 0)
		Social_Text(p, sprintf("^5Renown: ^7%g ^8(%.1f per skill point)", si_renown, 1 + 0.2 * si_renown));
	else
		Social_Text(p, "^5Renown: ^70");
	p_y += UI(11);
	Social_Text(p, sprintf("^1Reaper Marks: ^7%g", si_reapermarks));

	// ---- skills (right)
	p = [UI(240), UI(50)];
	sui_fill(p - [UI(4), UI(4)], [UI(134), UI(300)], MENU_BG_DARK, 0.5, 0);
	Social_Text(p, "^6Skills"); p_y += UI(12);
	for (i = 0; i < SOCIAL_SKILLS; i++)
	{
		sui_text(p, Social_TextSize() * 0.85, strcat("^7", SkillName(i)), MENU_TEXT_1, 1, 0);
		// job skills (18-23: Mining, Fishing, Wood Cutting, Cooking, Blacksmithing, Herbalism) have one decimal, like the Skills screen (cl_hud.qc)
		if (i > 17)
			sval_str = sprintf("%.1f", si_skill[i]);
		else
			sval_str = ftos(si_skill[i]);
		sui_text(p + [UI(108), 0], Social_TextSize() * 0.85, strcat("^3", sval_str), MENU_TEXT_1, 1, 0);
		p_y += UI(7.5);
	}

	// ---- buttons
	bx = UI(10);
	if (isfriend)
	{
		if (my_button("soc_insp_friend", [bx, UI(354)], [UI(90), UI(18)], "Remove Friend", ""))
			sendevent("SocialRemoveFriend", "s", si_name);
	}
	else
	{
		if (my_button("soc_insp_friend", [bx, UI(354)], [UI(90), UI(18)], "Add Friend", ""))
			sendevent("SocialAddFriend", "s", si_name);
	}
	bx += UI(95);

	if (Social_CanInvite())
	{
		if (si_guild == "")
		{
			if (my_button("soc_insp_invite", [bx, UI(354)], [UI(95), UI(18)], "Invite to Guild", ""))
				sendevent("SocialGuildInvite", "s", si_name);
		}
	}

	if (my_button("soc_insp_close", [wsz_x - UI(70), UI(354)], [UI(60), UI(18)], "Close", ""))
		social_inspect_open = FALSE;

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("soc_insp_x", [0, 0], [UI(15), UI(15)], "X", ""))
		social_inspect_open = FALSE;

	sui_pop_frame();
};

// =========================================================
// GUILD INVITATION DIALOG (outside the Social screen)
// =========================================================

void(float player_menu) Social_DrawInviteDialog =
{
	vector wsz = [UI(280), UI(62)];
	vector pos;
	string key;

	pos = [(g_width - wsz_x) * 0.5, UI(70)];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, wsz);

	sui_fill([0, 0], wsz, MENU_BG_DARK, 0.9, 0);
	sui_border_box([0, 0], wsz, 1, MENU_BUTTON_BORDER, 0.6, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(8), UI(7)], Social_Fit(sprintf("^5%s ^7invites you to join ^2<%s>", social_invite_from, social_invite_guild), wsz_x - UI(16)));

	if (!cursor_mode)
	{
		key = Social_CursorKeyName();
		if (key == "")
			Social_Text([UI(8), UI(22)], "^8Turn on the mouse cursor to answer.");
		else
			Social_Text([UI(8), UI(22)], sprintf("^8Press %s for the mouse cursor to answer.", key));
	}

	if (my_button("soc_dlg_accept", [UI(8), UI(38)], [UI(80), UI(16)], "^2Accept", ""))
		Social_AnswerInvite(TRUE);
	if (my_button("soc_dlg_decline", [UI(95), UI(38)], [UI(80), UI(16)], "^1Decline", ""))
		Social_AnswerInvite(FALSE);

	sui_pop_frame();
};

// Marriage proposal dialog: same shape as the guild invite dialog, stacked below it when both are pending
void(float player_menu) Social_DrawMarriageDialog =
{
	vector wsz = [UI(280), UI(62)];
	vector pos;
	string key;

	pos = [(g_width - wsz_x) * 0.5, UI(70)];
	if (Social_InvitePending())
		pos_y = UI(140);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, wsz);

	sui_fill([0, 0], wsz, MENU_BG_DARK, 0.9, 0);
	sui_border_box([0, 0], wsz, 1, MENU_BUTTON_BORDER, 0.6, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(8), UI(7)], Social_Fit(sprintf("^5%s ^7asks you to marry them.", marriage_propose_from), wsz_x - UI(16)));

	if (!cursor_mode)
	{
		key = Social_CursorKeyName();
		if (key == "")
			Social_Text([UI(8), UI(22)], "^8Turn on the mouse cursor to answer.");
		else
			Social_Text([UI(8), UI(22)], sprintf("^8Press %s for the mouse cursor to answer.", key));
	}

	if (my_button("soc_mrg_accept", [UI(8), UI(38)], [UI(80), UI(16)], "^2Accept", ""))
		Social_AnswerMarriage(TRUE);
	if (my_button("soc_mrg_decline", [UI(95), UI(38)], [UI(80), UI(16)], "^1Decline", ""))
		Social_AnswerMarriage(FALSE);

	sui_pop_frame();
};

// Spar challenge dialog: same shape as the marriage proposal dialog, stacked below the
// guild invite, marriage proposal and divorce dialogs when several are pending
void(float player_menu) Social_DrawSparDialog =
{
	vector wsz = [UI(280), UI(62)];
	vector pos;
	string key;

	pos = [(g_width - wsz_x) * 0.5, UI(70)];
	if (Social_InvitePending())
		pos_y = UI(140);
	if (Social_MarriagePending())
		pos_y = pos_y + UI(70);
	if (Social_DivorcePending())
		pos_y = pos_y + UI(70);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, wsz);

	sui_fill([0, 0], wsz, MENU_BG_DARK, 0.9, 0);
	sui_border_box([0, 0], wsz, 1, MENU_BUTTON_BORDER, 0.6, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(8), UI(7)], Social_Fit(sprintf("^5%s ^7challenges you to a spar.", spar_challenge_from), wsz_x - UI(16)));

	if (!cursor_mode)
	{
		key = Social_CursorKeyName();
		if (key == "")
			Social_Text([UI(8), UI(22)], "^8Turn on the mouse cursor to answer.");
		else
			Social_Text([UI(8), UI(22)], sprintf("^8Press %s for the mouse cursor to answer.", key));
	}

	if (my_button("soc_spar_accept", [UI(8), UI(38)], [UI(80), UI(16)], "^2Accept", ""))
		Social_AnswerSpar(TRUE);
	if (my_button("soc_spar_decline", [UI(95), UI(38)], [UI(80), UI(16)], "^1Decline", ""))
		Social_AnswerSpar(FALSE);

	sui_pop_frame();
};

// Spar banner: countdown before the match starts, then "Sparring <name>" while the match runs
void() Social_DrawSparBanner =
{
	vector wsz = [UI(280), UI(24)];
	vector pos;
	string text;
	float secs;

	if (spar_opponent == "")
		return;

	if (time < spar_start)
	{
		secs = ceil(spar_start - time);
		text = sprintf("^7Spar vs ^5%s ^7starts in %g...", spar_opponent, secs);
	}
	else
	{
		text = sprintf("^7Sparring ^5%s", spar_opponent);
	}

	pos = [(g_width - wsz_x) * 0.5, UI(8)];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, wsz);

	sui_fill([0, 0], wsz, MENU_BG_DARK, 0.9, 0);
	sui_border_box([0, 0], wsz, 1, MENU_BUTTON_BORDER, 0.6, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(8), UI(4)], Social_Fit(text, wsz_x - UI(16)));

	sui_pop_frame();
};

// Divorce request dialog: stacked below the guild invite and marriage proposal dialogs when pending
void(float player_menu) Social_DrawDivorceDialog =
{
	vector wsz = [UI(280), UI(62)];
	vector pos;
	string key;

	pos = [(g_width - wsz_x) * 0.5, UI(70)];
	if (Social_InvitePending())
		pos_y = UI(140);
	if (Social_MarriagePending())
		pos_y = pos_y + UI(70);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, wsz);

	sui_fill([0, 0], wsz, MENU_BG_DARK, 0.9, 0);
	sui_border_box([0, 0], wsz, 1, MENU_BUTTON_BORDER, 0.6, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(8), UI(7)], Social_Fit(sprintf("^5%s ^7asks you for a divorce.", marriage_divorce_from), wsz_x - UI(16)));

	if (!cursor_mode)
	{
		key = Social_CursorKeyName();
		if (key == "")
			Social_Text([UI(8), UI(22)], "^8Turn on the mouse cursor to answer.");
		else
			Social_Text([UI(8), UI(22)], sprintf("^8Press %s for the mouse cursor to answer.", key));
	}

	if (my_button("soc_div_accept", [UI(8), UI(38)], [UI(80), UI(16)], "^2Accept", ""))
		Social_AnswerDivorce(TRUE);
	if (my_button("soc_div_decline", [UI(95), UI(38)], [UI(80), UI(16)], "^1Decline", ""))
		Social_AnswerDivorce(FALSE);

	sui_pop_frame();
};

// =========================================================
// FRAME / INPUT HOOKS (cl_player.qc Player_Screen, cl_main.qc CSQC_InputEvent)
// =========================================================

// Start of the HUD frame
void(float player_menu) Social_BeginFrame =
{
	if (player_menu != MENU_OFF)
	{
		social_ctx_open = FALSE; // the player menu and inspect window belong to the game view
		social_inspect_open = FALSE;
	}
	if (!cursor_mode)
		social_ctx_open = FALSE;

	if (player_menu != social_last_menu)
	{
		if (player_menu == MENU_SOCIAL)
		{
			social_confirm = 0;
			social_motd_editing = FALSE;
			social_friend_menu_open = FALSE;
		}
		social_last_menu = player_menu;
	}
};

// End of the HUD frame: the windows that float over the game
void(float player_menu) Social_DrawOverlays =
{
	if (player_menu == MENU_LOGIN || player_menu == MENU_CHARSELECT)
		return;
	if (!getstatf(STAT_LOGGEDIN))
		return;
	Social_DrawPartyFrames(); // top-left, also while dead: watch the party finish
	// Party leave/disband confirm floats over the game (the social screen
	// draws guild confirms itself; don't draw twice there)
	if (player_menu != MENU_SOCIAL)
	{
		if (social_confirm == SOCIAL_CONFIRM_PARTYLEAVE || social_confirm == SOCIAL_CONFIRM_PARTYDISBAND)
			Social_DrawConfirm([g_width, g_height]);
	}
	Social_DrawTargetFrame(); // top-left, under the party frames
	if (Party_InvitePending())
		Social_DrawPartyDialog(player_menu);
	if (player_menu == MENU_OFF)
	{
		// The context menu also draws while dead: party frames do, and a dead
		// leader can still promote / remove from them (server allows it)
		if (social_ctx_open)
			Social_DrawContextMenu();
		if (getstatf(STAT_HEALTH) > 0)
		{
			if (social_inspect_open)
				Social_DrawInspect();
		}
	}
	if (getstatf(STAT_HEALTH) <= 0)
		return;

	// Guild invite floats over every screen/tab except the Guild tab
	// itself, which already shows the in-tab copy (Social_DrawNoGuild).
	if (player_menu != MENU_SOCIAL || social_tab != SOCIAL_TAB_GUILD)
	{
		if (Social_InvitePending())
			Social_DrawInviteDialog(player_menu);
	}

	// Marriage dialogs float over every screen (there is no in-tab copy of them, unlike the guild invite)
	if (Social_MarriagePending())
		Social_DrawMarriageDialog(player_menu);
	if (Social_DivorcePending())
		Social_DrawDivorceDialog(player_menu);
	if (Social_SparPending())
		Social_DrawSparDialog(player_menu);
	if (spar_opponent != "")
		Social_DrawSparBanner();
};

// Enter in a Social screen text field submits it. Called before the UI sees the key: the UI would take
// Enter as a click. TRUE = used up.
float(float evtype, float scanx) Social_EnterKey =
{
	string fid;

	if (evtype != IE_KEYDOWN)
	{
		if (evtype != IE_KEYUP)
			return FALSE;
	}
	if (scanx != K_ENTER)
	{
		if (scanx != K_KP_ENTER)
			return FALSE;
	}
	if (getstatf(STAT_MENU) != MENU_SOCIAL)
		return FALSE;

	fid = Social_FocusedField();
	if (fid == "")
		return FALSE;

	if (evtype == IE_KEYDOWN)
		social_submit_id = fid;
	return TRUE;
};

// Key pressed (after the UI saw it). TRUE = used up, the key's bind doesn't run.
float(float player_menu, float scanx, string bind) Social_KeyDown =
{
	// Typing in a text field: keys only type (Escape first leaves the field, mouse buttons still click)
	if (player_menu == MENU_SOCIAL)
	{
		if (Social_FocusedField() != "")
		{
			if (scanx >= K_MOUSE1)
			{
				if (scanx <= K_MOUSE10)
					return FALSE;
			}
			return TRUE;
		}
	}

	if (scanx == K_MOUSE2)
	{
		if (player_menu == MENU_SOCIAL)
		{
			if (social_tab == SOCIAL_TAB_FRIENDS)
			{
				social_friend_rclick = TRUE;
				return TRUE;
			}
			return FALSE;
		}
		if (Social_RightClick(player_menu))
			return TRUE;
	}

	// A left click outside the player menu closes it (and still does what it
	// does: target the player under the cursor, or clear on empty ground)
	if (scanx == K_MOUSE1)
	{
		if (social_ctx_open)
		{
			if (cursor_pos_x < social_ctx_pos_x || cursor_pos_y < social_ctx_pos_y
				|| cursor_pos_x > social_ctx_pos_x + social_ctx_size_x || cursor_pos_y > social_ctx_pos_y + social_ctx_size_y)
				social_ctx_open = FALSE;
		}
		if (Social_LeftClick(player_menu))
			return TRUE;
	}

	// Escape closes the player menu / inspect window before anything else
	if (bind == "togglemenu")
	{
		if (social_ctx_open)
		{
			social_ctx_open = FALSE;
			return TRUE;
		}
		if (social_inspect_open)
		{
			if (player_menu == MENU_OFF)
			{
				social_inspect_open = FALSE;
				return TRUE;
			}
		}
		if (player_menu == MENU_SOCIAL)
		{
			if (social_friend_menu_open)
			{
				social_friend_menu_open = FALSE;
				return TRUE;
			}
			if (social_confirm)
			{
				social_confirm = 0;
				return TRUE;
			}
		}
		// Escape clears the target frame before it opens the menu
		if (player_menu == MENU_OFF)
		{
			if (target_frame_name != "")
			{
				target_frame_name = "";
				return TRUE;
			}
		}
	}
	return FALSE;
};
