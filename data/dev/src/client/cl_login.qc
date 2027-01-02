// Account login / character select / character creation / map transfer
//
// Multi-character select (2026-12-15): the login name is now an ACCOUNT
// (LOGIN_NAME), holding up to 3 characters (6 later). Flow:
//   MENU_LOGIN      -> account panel (login / use last login / create account)
//   MENU_CHARSELECT -> character list + model preview, with create and
//                      delete-confirm as client-side sub-states
// The server drives the menu state (STAT_MENU); login_state below only picks
// which charselect sub-state is drawn. Errors come back as CSQC_AUTHRESULT
// and are shown on the panel (they used to be console-only and invisible).

#define LOGIN_STATE_ACCOUNT 0
#define LOGIN_STATE_SELECT 1
#define LOGIN_STATE_CREATE 2

float login_state;
float login_create_page; // create screen tab: 0 = Details (name, gender), 1 = Appearance (skin / hair colour), 2 = Weapon
float login_create_kit;  // the starting weapon, 0 .. STARTKITS - 1 (StartKit_*, sh_customdefs.qc)
string login_status; // last CSQC_AUTHRESULT message, shown on the panel
float login_status_error; // TRUE = red, FALSE = green
float login_enter_pressed; // Enter key, set from CSQC_InputEvent (cl_main.qc)
float did_autofill;

// One text-input cursor per login field (E37): sharing the global `cursor`
// between fields carried the caret position across fields.
float login_cur_name;
float login_cur_password;
float login_cur_create;
float login_cur_delete;

string login_create_name; // name being typed on the create screen
float login_delete_open; // delete-confirm overlay over the select screen
float login_delete_slot;
string login_delete_typed;

float login_pw_open; // Change Password overlay over the select screen
string login_pw_old, login_pw_new, login_pw_again;
float login_cur_pwold, login_cur_pwnew, login_cur_pwagain;
void() Login_PasswordClose;
#define LOGIN_MODAL (login_delete_open || login_pw_open) // the select screen under an overlay takes no clicks

// Character list from the server (CSQC_CHARLIST header + CSQC_CHARENTRY rows).
// Arrays sized for the future 6-character limit; count/max come from the packet.
#define CHARLIST_MAX 6
float charlist_count; // characters on the account
float charlist_max; // slot limit from the server (3 now, 6 later)
float charlist_selected; // selected slot, -1 = none
float charlist_have[CHARLIST_MAX]; // an entry was received for this slot
string charlist_name[CHARLIST_MAX];
float charlist_level[CHARLIST_MAX];
float charlist_gender[CHARLIST_MAX]; // 0 = Male, 1 = Female
float charlist_renown[CHARLIST_MAX];
string charlist_zone[CHARLIST_MAX];
float charlist_lastplayed[CHARLIST_MAX]; // elapsed seconds, -1 = unknown
float charlist_helmetvis[CHARLIST_MAX];
float charlist_skin[CHARLIST_MAX]; // appearance palette indexes (enums.qc)
float charlist_hair[CHARLIST_MAX];
float charlist_eyes[CHARLIST_MAX];
float charlist_style[CHARLIST_MAX];
string charlist_weapon[CHARLIST_MAX];
string charlist_offhand[CHARLIST_MAX];
string charlist_armor[CHARLIST_MAX];
string charlist_helmet[CHARLIST_MAX];
string charlist_greaves[CHARLIST_MAX];
string charlist_cape[CHARLIST_MAX];
string charlist_boots[CHARLIST_MAX];
string charlist_shoulders[CHARLIST_MAX];
string charlist_gloves[CHARLIST_MAX];

// Double-click a character row to enter the world
float charlist_last_click_slot;
float charlist_last_click_time;

// Drag-to-rotate the preview model (select + create screens) shares its
// state and helper with the character screen doll: Doll_DragUpdate in
// cl_hud_doll.qc.

void() sParms_Write;
void(string name, string token) WriteLastLogin;
float login_auto_done; // auto-login had its turn on this connection (Login_AutoBox)

void(string msg) Login_SetError =
{
	login_status = msg;
	login_status_error = TRUE;
};

void(string msg) Login_SetInfo =
{
	login_status = msg;
	login_status_error = FALSE;
};

// ============================================================
// MAP TRANSFER LOGIN
// sparms lines: account, character, token, then the advisory equipment
// strings (sParms_Read, cl_player.qc). Old-format sparms (name, token, ...)
// fail safe: line 3 is then an equipment name, not a 64-hex token, and no
// resume is sent.
// ============================================================
void() User_ResumeCharacter_MapTransfer =
{
	string account;
	string character;
	string token;
	string line;

	account = "";
	character = "";
	token = "";

	float v = fopen("sparms", FILE_READ);
	if (v >= 0) // fopen returns -1 on failure
	{
		if ((line = fgets(v)))
			account = line;
		if ((line = fgets(v)))
			character = line;
		if ((line = fgets(v)))
			token = line; // saved account login token, not the password
		fclose(v);
	}

	// Only resume when account, character and a real token were read.
	// (Nested ifs: && does not short-circuit in QuakeC.)
	if (account != "")
		if (character != "")
			if (strlen(token) == 64)
				sendevent("ResumeCharacterMapTransfer", "sss", account, character, token);

	LOGIN_NAME = account;
	LOGIN_CHARACTER = character;
	LOGIN_TOKEN = token;

	Chat_TransferLoad(character); // the chat from before the map change (cl_chat.qc)
};

// ===============
// READ LAST LOGIN (account name + token)
// ===============
float login_last_known; // looked for the file already
float login_last_have;  // "Use Last Login" has something to use
void() ReadLastLogin =
{
	float f;
	string name, token;

	LOGIN_NAME = "";
	LOGIN_TOKEN = "";

	f = fopen("lastlogin", FILE_READ);
	if (f < 0)
		return;

	name = fgets(f);
	token = fgets(f);

	fclose(f);

	if (name && name != "")
		LOGIN_NAME = name;

	// Tokens are 64 hex characters. Anything else is an old saved password: drop it from disk.
	if (token && strlen(token) == 64)
		LOGIN_TOKEN = token;
	else if (token && token != "")
		WriteLastLogin(LOGIN_NAME, "");
};

// ================
// WRITE LAST LOGIN
// ================
void(string name, string token) WriteLastLogin =
{
	float f;

	if (!name || name == "")
		return;

	f = fopen("lastlogin", FILE_WRITE);
	if (f < 0)
		return;

	fputs(f, name, "\n");
	fputs(f, token, "\n"); // account login token from the server, never the password

	fclose(f);
};

// ============================================================
// LOGIN TOKEN (sent by the server after an account password login /
// account creation; carries the account name)
// ============================================================
void(string name, string token) User_ReceiveLoginToken =
{
	LOGIN_NAME = name;
	LOGIN_TOKEN = token;
	LOGIN_PASSWORD = ""; // the typed password isn't needed anymore
	WriteLastLogin(name, token);
};

// ============================================================
// ACCOUNT LOGIN / CREATE ACCOUNT
// ============================================================
void(float lastlogin) User_AccountLogin =
{
	// Use last login: account token from disk, lands on character select
	if (lastlogin)
	{
		ReadLastLogin();

		if (LOGIN_NAME == "")
		{
			Login_SetError("No saved login, please login with your password");
			return;
		}
		if (LOGIN_TOKEN == "")
		{
			Login_SetError("No saved login, please login with your password");
			return;
		}

		sendevent("AccountLoginToken", "ss", LOGIN_NAME, LOGIN_TOKEN);
		localsound("menu/btn_login.wav");
		return;
	}

	if (LOGIN_NAME == "")
	{
		Login_SetError("Please enter your account name");
		return;
	}
	if (LOGIN_PASSWORD == "")
	{
		Login_SetError("Please enter your password");
		return;
	}

	// Existing characters migrate on first login: the server claims the
	// character into an account of the same name (same password).
	sendevent("AccountLogin", "ss", LOGIN_NAME, LOGIN_PASSWORD);
	localsound("menu/btn_login.wav");
};

void() User_CreateAccount =
{
	if (LOGIN_NAME == "")
	{
		Login_SetError("Please enter an account name");
		return;
	}
	if (strlen(LOGIN_NAME) > 12) // keep in sync with CHARNAME_MAX on the server
	{
		Login_SetError("Account name cannot be longer than 12 characters");
		return;
	}
	if (LOGIN_PASSWORD == "")
	{
		Login_SetError("Please set a password");
		return;
	}

	sendevent("CreateAccount", "ss", LOGIN_NAME, LOGIN_PASSWORD);
	localsound("menu/btn_login.wav");
};

// ============================================================
// CHARACTER SELECT ACTIONS
// ============================================================
void(float slot) User_EnterWorld =
{
	if (slot < 0)
		return;
	if (slot >= CHARLIST_MAX)
		return;
	if (!charlist_have[slot])
		return;

	login_auto_done = TRUE;
	LOGIN_CHARACTER = charlist_name[slot];
	chat_logged_in = TRUE; // from here on there is a chat to keep over map changes (cl_chat.qc)
	LOGIN_PASSWORD = "";
	sendevent("EnterWorld", "f", slot); // NOTE: spec said "b" (byte) but fteqcc does not recognise that sendevent type (F333); slot travels as float, server handler is CSEv_EnterWorld_f
	localsound("menu/btn_login.wav");
};

void() User_CreateCharacter =
{
	if (login_create_name == "")
	{
		Login_SetError("Please enter a character name");
		login_create_page = 0; // the name field is on the Details tab
		return;
	}
	if (strlen(login_create_name) > 12) // keep in sync with CHARNAME_MAX on the server
	{
		Login_SetError("Character name cannot be longer than 12 characters");
		login_create_page = 0;
		return;
	}
	if (LOGIN_GENDER != "Male")
	{
		if (LOGIN_GENDER != "Female")
		{
			Login_SetError("Please select Male or Female");
			login_create_page = 0;
			return;
		}
	}

	// No password: creation happens inside the authed account session.
	// Success comes back as a fresh character list (WoW style: back to
	// select with the new character selected, not straight into the world).
	sendevent("CreateCharacter", "ssffff", login_create_name, LOGIN_GENDER, appearance_skin, appearance_hair, appearance_eyes + Appearance_Face(appearance_style) * FACE_CREATE, Appearance_Hair(appearance_style) + login_create_kit * STARTKIT_PACK); // look from the Appearance tab (cl_appearance.qc), weapon from the Weapon tab
	localsound("menu/btn_login.wav");
};

void() User_DeleteCharacter =
{
	if (!login_delete_open)
		return;
	if (login_delete_slot < 0)
		return;
	if (login_delete_slot >= CHARLIST_MAX)
		return;
	if (!charlist_have[login_delete_slot])
		return;
	if (string_tolower(login_delete_typed) != string_tolower(charlist_name[login_delete_slot]))
	{
		Login_SetError("Type the character name exactly to delete");
		return;
	}

	sendevent("DeleteCharacter", "fs", login_delete_slot, login_delete_typed); // float slot, see EnterWorld note; CSEv_DeleteCharacter_fs
	localsound("menu/btn_login.wav");
};

// ============================================================
// GENDER SELECT (create screen)
// ============================================================
void(int what) SetGender =
{
	string new_gender;

	if (!what)
		new_gender = "Male";
	else
		new_gender = "Female";

	if (LOGIN_GENDER != new_gender)
	{
		LOGIN_GENDER = new_gender;
		Doll_ResetPreviewAngle(); // preview starts facing the camera
	}
};

// ============================================================
// PER-CHARACTER STATE CLEAR (logout to select / fresh character list)
// Everything that belonged to the character just left must not leak into
// the next one: inventory, spells, hotbar, social, quests, chat, doll gear.
// Safe to run on first login too (it is all empty then anyway).
// ============================================================

// Intentional disconnect (login / character select / create screens): suppress
// auto-reconnect (m_menu.qc) BEFORE disconnecting. cvar_set directly, not
// localcmd("set ..."): CSQC localcmd runs at the insecure level and the set
// did not reliably take, so auto-reconnect kicked in after Disconnect.
void() Login_Disconnect =
{
	cvar_set("tremor_no_autoreconnect", "1");
	cvar_set("tremor_autoreconnect_login", "0");
	localcmd("disconnect\n");
};

// Auto-login (2026-12-26): after the account login go straight into the world with the character played last (the server
// preselects it), without stopping at character select. Once per connection, so coming back to that screen, a failed entry
// or choosing by hand never gets overruled. The checkbox is on the login panel (before it can happen), here and in Settings.
//   tremor_autologin  1 = on, 0 = off (default)
var float autocvar_tremor_autologin = 0;

void(vector pos, float width, string id) Login_AutoBox =
{
	float on = (autocvar_tremor_autologin > 0);
	vector box = [UI(11), UI(11)];
	sui_fill([pos_x, pos_y], box, on ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER, on ? 1 : 0.35, 0);
	sui_border_box([pos_x, pos_y], box, 1, sui_is_hovered(id) ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
	sui_text([pos_x + UI(17), pos_y + UI(1)], MENU_TEXT_SMALL * max(1, UI_TextScale() * 1.3), "Skip character select", '1 1 1', 1, 0);
	sui_action_element([pos_x, pos_y - UI(2)], [width, UI(15)], id, sui_noop);
	if (sui_is_clicked(id))
	{
		if (!LOGIN_MODAL)
		{
			cvar_set("tremor_autologin", on ? "0" : "1");
			localcmd(sprintf("seta tremor_autologin %g\n", on ? 0 : 1)); // keep it over a restart
			localsound("menu/menu_next.wav");
		}
	}
};

void() Login_ClearCharacterState =
{
	float i;

	inv_count = 0;
	spell_count = 0;
	quest_count = 0;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		hotbar_type[i] = 0;
		hotbar_name[i] = "";
		hotbar_count[i] = 0;
	}
	hotbar_pick_type = 0;
	hotbar_pick_name = "";

	social_friend_count = 0;
	social_guild = "";
	social_guild_motd = "";
	social_guild_rank = 0;
	social_spouse = "";
	social_spouse_online = 0;
	social_spouse_zone = "";
	spar_challenge_from = "";
	spar_opponent = "";

	for (i = 0; i < MAX_CHAT_MSGS; i++)
	{
		if (chat_msgs[i] != "")
			strunzone(chat_msgs[i]);
		chat_msgs[i] = "";
		chat_msg_times[i] = 0;
	}
	chat_wrap_dirty = TRUE;
	chat_logged_in = FALSE;
	Chat_TransferWipe(); // another character may be next (cl_chat.qc)

	doll_weapon = "";
	doll_offhand = "";
	doll_armor = "";
	doll_helmet = "";
	doll_greaves = "";
	doll_cape = "";
	doll_boots = "";
	doll_shoulders = "";
	doll_gloves = "";

	tt_contents = "";
};

// ============================================================
// NETWORK (called from CSQC_Parse_Event, cl_main.qc)
// Payloads are always read in full, even past the array size: an unread
// remainder desyncs the client (crash on login, 2026-12-08).
// ============================================================
void() Login_ParseCharList =
{
	float i;
	float count_in;
	float max_in;
	float selected_in;

	count_in = readbyte();
	max_in = readbyte();
	selected_in = readbyte();

	charlist_count = count_in;
	charlist_max = max_in;
	if (selected_in == 255)
		charlist_selected = -1;
	else
		charlist_selected = selected_in;

	for (i = 0; i < CHARLIST_MAX; i++)
	{
		charlist_have[i] = FALSE;
		charlist_name[i] = "";
	}

	// A fresh list means: just authed, just created/deleted, or just logged
	// out to select. Land on the select sub-state with a clean slate.
	login_state = LOGIN_STATE_SELECT;
	charlist_last_click_slot = -1;
	charlist_last_click_time = 0;
	login_delete_open = FALSE;
	login_delete_typed = "";
	Login_PasswordClose();
	login_create_name = "";
	login_status = "";
	LOGIN_PASSWORD = "";
	Doll_DragResetState(); // turntable runs straight away
	Doll_ResetPreviewAngle(); // preview starts facing the camera
	Login_ClearCharacterState();
};

void() Login_ParseCharEntry =
{
	float slot;
	string cname;
	float clevel;
	float cgender;
	float crenown;
	string czone;
	float clastplayed;
	float chelmetvis;
	string cweapon;
	string coffhand;
	string carmor;
	string chelmet;
	string cgreaves;
	string ccape;
	string cboots;
	string cshoulders;
	string cgloves;
	float cskin;
	float chair;
	float cstyle;
	float ceyes;

	// Read the whole entry into locals first (contract order), then store
	// it if the slot fits; entries past CHARLIST_MAX are read and dropped.
	slot = readbyte();
	cname = readstring();
	clevel = readshort();
	cgender = readbyte();
	crenown = readbyte();
	czone = readstring();
	clastplayed = readfloat();
	chelmetvis = readbyte();
	cweapon = readstring();
	coffhand = readstring();
	carmor = readstring();
	chelmet = readstring();
	cgreaves = readstring();
	ccape = readstring();
	cboots = readstring();
	cshoulders = readstring();
	cgloves = readstring();
	cskin = readbyte();
	chair = readbyte();
	ceyes = readbyte();
	cstyle = readbyte();

	if (slot < 0)
		return;
	if (slot >= CHARLIST_MAX)
		return;

	charlist_have[slot] = TRUE;
	charlist_name[slot] = cname;
	charlist_level[slot] = clevel;
	charlist_gender[slot] = cgender;
	charlist_renown[slot] = crenown;
	charlist_zone[slot] = czone;
	charlist_lastplayed[slot] = clastplayed;
	charlist_helmetvis[slot] = chelmetvis;
	charlist_weapon[slot] = cweapon;
	charlist_offhand[slot] = coffhand;
	charlist_armor[slot] = carmor;
	charlist_helmet[slot] = chelmet;
	charlist_greaves[slot] = cgreaves;
	charlist_cape[slot] = ccape;
	charlist_boots[slot] = cboots;
	charlist_shoulders[slot] = cshoulders;
	charlist_gloves[slot] = cgloves;
	charlist_skin[slot] = cskin;
	charlist_hair[slot] = chair;
	charlist_eyes[slot] = ceyes;
	charlist_style[slot] = cstyle;
};

void() Login_ParseAuthResult =
{
	float code;
	string msg;

	code = readbyte();
	msg = readstring();

	if (code == 1)
		Login_SetError(msg);
	else
	{
		if (code == 2)
			Login_PasswordClose();
		Login_SetInfo(msg);
	}
};

// Enter key on the account / select / create screens, called from
// CSQC_InputEvent before the UI sees the key (the UI would take Enter as a
// click, and text fields would swallow it). TRUE = used up. The action
// itself runs in the draw, where the sub-state is known.
float(float evtype, float scanx) Login_EnterKey =
{
	float menu;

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

	menu = getstatf(STAT_MENU);
	if (menu != MENU_LOGIN)
	{
		if (menu != MENU_CHARSELECT)
			return FALSE;
	}

	if (evtype == IE_KEYDOWN)
		login_enter_pressed = TRUE;
	return TRUE;
};

// Done on the on-screen keyboard in a login / create text field presses the screen's Enter action
void(string id) Login_FieldDone =
{
	if (SuiKeyboard_TakeSubmit(id))
		login_enter_pressed = TRUE;
};

// "Last played ..." line for a character row, from elapsed seconds
string(float elapsed) Login_LastPlayedText =
{
	float days;

	if (elapsed < 0)
		return "Last played: unknown";
	if (elapsed < 3600)
		return "Last played: within the hour";
	if (elapsed < 86400)
		return "Last played: today";
	if (elapsed < 172800)
		return "Last played: yesterday";

	days = floor(elapsed / 86400);
	return strcat("Last played: ", ftos(days), " days ago");
};

// ============================================================
// LOGIN SCREEN AMBIENCE (2026-12-09, strengthened after in-game feedback)
// Animated dressing over the login background: a slow Ken Burns drift, a
// warm ambient glow behind the character, a bright two-layer glow on the red
// gemstone in her circlet, clearly visible floating motes, and a smooth
// texture-based vignette. All of it is drawn inside User_LoginScreen below,
// so it only ever appears on the login screen — the title screen keeps its
// own embers (m_menu.qc). Nothing here touches login logic, buttons, or text.
// The first pass was too subtle in game (additive light on the bright beige
// background is nearly invisible), so the glow and motes use normal blending
// and much stronger values now.
// ============================================================

// Load the login ambience textures now (CSQC_WorldLoaded), so they are
// ready before the login screen first shows — same pattern as Icons_Precache
// (cl_icons.qc). Belt and braces: textured pics render without a precache
// here (progs/spouse.png is never precached and its buff icon renders), but
// this guarantees no first-frame pop-in for the new vignette texture.
void() Login_Precache =
{
	precache_pic("textures/ember_glow.png");
	precache_pic("textures/vignette.png");
	// Ornate window frame (2026-12-09): shared by the login panel and all
	// main in-game windows — precached once here at world load, not per window.
	precache_pic("textures/frame.png");
	// Character select / create model preview (2026-12-15): both body models
	// up front so the doll doesn't hitch or pop in on the select screen.
	precache_model("models/player_m.glb");
	precache_model("models/player_f.glb");
	Hair_Precache(); // cl_appearance.qc
};

// The background is drawn overscanned and panned (Ken Burns): 3% overscan each
// side, panning +/-3% on two very slow sines (~210s / ~300s periods), so the
// drift is barely noticeable. The rect is stored so the gem glow can track
// the gem while the background moves.
#define LOGIN_BG_OVERSCAN 0.03
vector login_bg_pos;
vector login_bg_size;

// Red gemstone in the circlet, as a fraction of textures/login.png (1536x1024):
// gem centre measured at pixel (1033, 344) -> (0.6725, 0.3354). The image is
// stretched to the background rect, so the same fraction lands on the gem at
// any resolution, and adding the rect offset tracks it while the background
// drifts. Face centre, same fractions, for the ambient glow.
#define LOGIN_GEM_FRAC_X 0.6725
#define LOGIN_GEM_FRAC_Y 0.3354
#define LOGIN_FACE_FRAC_X 0.70
#define LOGIN_FACE_FRAC_Y 0.48

void() Login_BackgroundDraw =
{
	vector pan;
	pan_x = sin(time * 0.03) * LOGIN_BG_OVERSCAN * g_width;
	pan_y = cos(time * 0.021) * LOGIN_BG_OVERSCAN * g_height;

	login_bg_size = [g_width * (1 + LOGIN_BG_OVERSCAN * 2), g_height * (1 + LOGIN_BG_OVERSCAN * 2)];
	login_bg_pos = [0 - LOGIN_BG_OVERSCAN * g_width + pan_x, 0 - LOGIN_BG_OVERSCAN * g_height + pan_y];

	sui_pic(login_bg_pos, login_bg_size, "textures/login.png", '1 1 1', 1, 0);
};

// Warm light behind the character's face and upper body, pulsing very
// slowly. Normal blending (not additive): additive light on the bright beige
// background and skin was invisible in game (alpha 0.03-0.07 added nothing),
// so this is drawn as a warm tint at 0.10-0.22 alpha — clearly visible on
// both the bright skin and the dark hair, without washing the face out.
void() Login_AmbientGlow =
{
	vector centre;
	vector size;
	float a;

	centre_x = login_bg_pos_x + LOGIN_FACE_FRAC_X * login_bg_size_x;
	centre_y = login_bg_pos_y + LOGIN_FACE_FRAC_Y * login_bg_size_y;
	size = [g_width * 0.7, g_height * 0.95];
	a = 0.16 + 0.06 * sin(time * 0.25);

	sui_pic(centre - size * 0.5, size, "textures/ember_glow.png", '1 0.85 0.6', a, 0);
};

// Bright halo on the circlet gemstone, pulsing gently — two layers, so it
// reads as a glowing gem instead of a faint tint: a wide soft halo plus a
// tight hot core, both warm red-orange. Normal blending (NOT additive):
// drawpic with DRAWFLAG_ADD and a texture does not render in CSQC here —
// every ADD textured draw on this screen was invisible in game, while every
// flags-0 textured draw (background, buff icons) renders. Position is
// recomputed from the background rect every frame, so it stays on the gem at
// any resolution and while the background drifts.
void() Login_GemGlow =
{
	vector centre;
	vector size;
	float a;

	centre_x = login_bg_pos_x + LOGIN_GEM_FRAC_X * login_bg_size_x;
	centre_y = login_bg_pos_y + LOGIN_GEM_FRAC_Y * login_bg_size_y;

	// Wide soft halo, ~11% of screen width, alpha 0.15-0.35.
	size = [g_width * 0.11, g_width * 0.11];
	a = 0.25 + 0.10 * sin(time * 1.2);
	sui_pic(centre - size * 0.5, size, "textures/ember_glow.png", '1 0.2 0.05', a, 0);

	// Tight hot core, ~6% of screen width, alpha 0.25-0.65.
	size = [g_width * 0.06, g_width * 0.06];
	a = 0.45 + 0.20 * sin(time * 1.2);
	sui_pic(centre - size * 0.5, size, "textures/ember_glow.png", '1 0.35 0.1', a, 0);
};

// Floating motes, same pattern as the title-screen embers (m_menu.qc) but
// calm dust in the light, not fire. Normal blending (not additive) and a
// deeper gold: the old additive pale-gold specks were invisible on the bright
// beige background. Bigger (4-9px), brighter (alpha 0.35-0.60) and more of
// them (40), so they are unmistakable but still gentle.
#define LOGIN_MOTES 40
float login_motes_have;
float login_motes_last_time;
float login_motes_x[LOGIN_MOTES];
float login_motes_y[LOGIN_MOTES];
float login_motes_speed[LOGIN_MOTES]; // rise speed, px/sec
float login_motes_size[LOGIN_MOTES]; // px
float login_motes_phase[LOGIN_MOTES];
float login_motes_alpha[LOGIN_MOTES];
float login_motes_swayamp[LOGIN_MOTES]; // sideways sway amplitude, px
float login_motes_swayfreq[LOGIN_MOTES]; // sideways sway frequency

// Give mote i fresh random motion/appearance. anywhere = TRUE spreads it over
// the whole screen (first fill); FALSE puts it just below the bottom edge
// (respawn after drifting off the top).
void(float i, float anywhere) LoginMote_Randomize =
{
	login_motes_x[i] = random() * g_width;
	if (anywhere)
		login_motes_y[i] = random() * g_height;
	else
		login_motes_y[i] = g_height + 8;
	login_motes_speed[i] = 4 + random() * 8;
	// Size biased small (random squared): many small specks, a few bigger ones.
	login_motes_size[i] = 4 + random() * random() * 5;
	login_motes_phase[i] = random() * 6.283;
	login_motes_alpha[i] = 0.35 + random() * 0.25;
	login_motes_swayamp[i] = 6 + random() * 18;
	login_motes_swayfreq[i] = 0.15 + random() * 0.3;
};

void() Login_MotesDraw =
{
	float i;
	float dt;
	float sway;
	float ex;
	float a;
	float half;
	vector centre;
	vector size;

	if (!login_motes_have)
	{
		for (i = 0; i < LOGIN_MOTES; i++)
			LoginMote_Randomize(i, TRUE);
		login_motes_last_time = time;
		login_motes_have = TRUE;
	}

	// Frame time from the client clock, clamped so a first frame or a long
	// pause cannot teleport motes.
	dt = time - login_motes_last_time;
	login_motes_last_time = time;
	if (dt < 0)
		dt = 0;
	if (dt > 0.1)
		dt = 0.1;

	for (i = 0; i < LOGIN_MOTES; i++)
	{
		// Rise slowly, and respawn at the bottom when off the top.
		login_motes_y[i] = login_motes_y[i] - login_motes_speed[i] * dt;
		if (login_motes_y[i] < -8)
			LoginMote_Randomize(i, FALSE);

		// If the window got narrower since this mote spawned, pull it back on screen.
		if (login_motes_x[i] > g_width)
			login_motes_x[i] = random() * g_width;

		// Gentle sideways sway on one slow sine.
		sway = sin(time * login_motes_swayfreq[i] + login_motes_phase[i]) * login_motes_swayamp[i];
		ex = login_motes_x[i] + sway;

		// Soft breathing shimmer, never fully out.
		a = login_motes_alpha[i] * (0.7 + 0.3 * sin(time * 0.9 + login_motes_phase[i] * 2.3));

		half = login_motes_size[i] * 0.5;
		size = [login_motes_size[i], login_motes_size[i]];
		centre = [ex, login_motes_y[i]];
		sui_pic(centre - [half, half], size, "textures/ember_glow.png", '1 0.8 0.45', a, 0);
	}
};

// Smooth vignette: one full-screen draw of textures/vignette.png, a radial
// gradient baked in the texture (transparent centre, smoothly darkening to
// ~0.45 alpha at the corners, ~0.13 at the edge midpoints). The old 3-band
// fills had visible hard rectangular edges. Drawn over the background and
// motes but under the login panel, so the UI stays crisp.
// NOTE: vignette.png is a NEW binary texture — it must be uploaded via the
// GitHub web UI before this code is pushed (snapshot push cannot carry it).
void() Login_Vignette =
{
	sui_pic([0, 0], [g_width, g_height], "textures/vignette.png", '1 1 1', 1, 0);
};

// ============================================================
// LOGIN SCREEN UI
// ============================================================

// Status / error line, centred in the current frame at height y
void(float y) Login_StatusLine =
{
	vector col;

	if (login_status == "")
		return;

	if (login_status_error)
		col = '1 0.4 0.35';
	else
		col = '0.55 1 0.55';

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, y], MENU_TEXT_SMALL * UI_TextScale(), login_status, col, 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
};

void() Login_DrawBackground =
{
	// Ambience (2026-12-09): Ken Burns drift, glows, motes, vignette, all
	// before the panels so the UI stays crisp. Root-frame START alignment,
	// so sui_pic / sui_fill here are plain screen coordinates.
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Login_BackgroundDraw();
	Login_AmbientGlow();
	Login_GemGlow();
	Login_MotesDraw();
	Login_Vignette();
};

void(vector pos) Login_DrawLogo =
{
	vector logo_size = [UI(214), UI(90)];
	drawpic(pos, "textures/logo2.png", logo_size, '1.5 1.5 1.5', 1, 0);
};

// Framed doll viewport centred on centre_x, top at top_y. The doll viewport
// does not clear opaque over the login art (the painted face showed through
// it in game), so the backdrop box is a deliberate near-opaque dark panel,
// same look as the character screen model box.
//
// Drag-to-rotate: Doll_DragUpdate (cl_hud_doll.qc, shared with the
// character screen doll) puts an SUI action element over the box; nothing
// clickable lives underneath it, and the delete overlay suppresses it.
void(float centre_x, float top_y, string gender, string weapon, string offhand, string armor, string helmet, string greaves, string cape, string boots, string shoulders, string gloves, float helmet_visible) Login_DrawPreview =
{
	vector size = [UI(240), UI(350)];
	vector pos;
	float turn_rate;

	pos_x = centre_x - size_x * 0.5;
	pos_y = top_y;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill(pos, size, MENU_BG_DARK, 0.92, 0);
	sui_border_box(pos, size, 2, MENU_BORDER, 0.85, 0);

	turn_rate = Doll_DragUpdate(pos, size, "login_preview_drag", !LOGIN_MODAL, 30);

	Draw_3DPDollPreview(pos, size, gender, weapon, offhand, armor, helmet, greaves, cape, boots, shoulders, gloves, helmet_visible, turn_rate);
};

// Selected character's preview, or nothing when no character is selected
void(float centre_x, float top_y) Login_DrawSelectedPreview =
{
	float slot = charlist_selected;
	string gender;

	if (slot < 0)
		return;
	if (slot >= CHARLIST_MAX)
		return;
	if (!charlist_have[slot])
		return;

	if (charlist_gender[slot] == 1)
		gender = "Female";
	else
		gender = "Male";

	doll_skin = charlist_skin[slot]; // the shared doll recolours skin / hair from these (cl_hud_doll.qc)
	doll_hair = charlist_hair[slot];
	doll_eyes = charlist_eyes[slot];
	doll_style = charlist_style[slot];
	Login_DrawPreview(centre_x, top_y, gender,
		charlist_weapon[slot], charlist_offhand[slot], charlist_armor[slot],
		charlist_helmet[slot], charlist_greaves[slot], charlist_cape[slot],
		charlist_boots[slot], charlist_shoulders[slot], charlist_gloves[slot],
		charlist_helmetvis[slot]);
};

// Gender button with a visible selected state (the old login gender buttons
// showed no selection at all). Same look as my_button, gold when selected.
float(string id, vector pos, vector size, string text, float selected) Login_GenderButton =
{
	vector basecolor;
	vector bordercolor;
	vector textcolor;

	// pos is in the parent frame's START coordinates. The caller had just
	// drawn the centred "Gender" header, so the first button inherited
	// CENTER alignment and landed shifted right over the second button
	// (in-game screenshot, 2026-12-15). Force START so box, label,
	// highlight and click rect always agree.
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);

	if (selected)
	{
		basecolor = MENU_HIGHLIGHT * 0.55;
		bordercolor = '1.00 0.78 0.18';
		textcolor = '1 1 1';
	}
	else
	{
		basecolor = sui_is_hovered(id) ? MENU_BUTTON + MENU_HIGHLIGHT * 0.25 : MENU_BUTTON;
		bordercolor = MENU_BUTTON_BORDER;
		textcolor = MENU_TEXT_1;
	}
	basecolor = sui_is_held(id) ? basecolor - MENU_DARKEN * 0.1 : basecolor;

	sui_fill([0, 0], size, basecolor, 0.95, 0);
	sui_border_box([0, 0], size, selected ? 2 : 1, bordercolor, selected ? 0.95 : 0.55, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], MENU_TEXT_SMALL, text, textcolor, 1, 0);
	sui_action_element([0, 0], size, id, sui_noop);
	sui_pop_frame();
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	return sui_is_clicked(id);
};

// The same button with the picture of a starting weapon on its left (creation screen, Weapon tab)
float(string id, vector pos, vector size, float kit, float selected) Login_KitButton =
{
	float side = size_y - UI(8);
	float clicked = Login_GenderButton(id, pos, size, "", selected);

	sui_push_frame(pos, size);
	sui_pic([UI(4), UI(4)], [side, side], Icon_ItemPic(Icon_Key((kit == 5) ? "Short Bow" : StartKit_Main(kit))), '1 1 1', 1, 0);
	sui_text([side + UI(9), (size_y - MENU_TEXT_SMALL_y) * 0.5], MENU_TEXT_SMALL, StartKit_Label(kit), selected ? '1 1 1' : MENU_TEXT_1, 1, 0);
	sui_pop_frame();

	return clicked;
};

// ============================================================
// SERVER MOTD
// ============================================================
// The box used to be a fixed 70 tall (times the UI scale) while the text is always 8 pixels a line, so in a small window
// the last lines ran off the bottom of the screen. The box is now as tall as the text and grows upwards.
float motd_lines;   // wrapped lines at motd_width / motd_scale (-1 = measure again)
float motd_width;
float motd_scale;
string motd_measured;

#define MOTD_LINE 12 // height of a line in this font at scale 1
float(float width, float scale) Login_MotdLines =
{
	if (motd_measured != motd || motd_width != width || motd_scale != scale)
	{
		// drawtextfield returns the number of lines it wrapped to: draw it once well below the screen
		while (substring(motd, 0, 1) == "\n")
			motd = strzone(substring(motd, 1, -1)); // no empty lines on top
		motd_measured = motd;
		motd_width = width;
		motd_scale = scale;
		motd_lines = max(1, drawtextfield([0, g_height * 4, 0], [width - 12, 8192, 0], 3, motd));
	}
	return motd_lines;
};

void() Login_DrawMotd =
{
	vector oldscale = drawfontscale;
	float gap = UI(10);
	float side = UI(100); // the Disconnect button in the corner
	float left, width, high, top;
	float scale = 1;

	// normally bottom centre, under the login panel
	width = min(UI(500), g_width - side * 2);
	left = (g_width - width) * 0.5;
	float bottom = g_height - gap;
	float room = g_height * 0.5 - UI(211) - gap; // below the panel's frame
	drawfontscale = '1 1 0';
	high = Login_MotdLines(width, scale) * MOTD_LINE + 12;

	if (high > room)
	{
		// too tall for that: beside the panel, above the Disconnect button
		float panel_right = UI(58) + UI(360) + UI(53);
		if (g_width - panel_right - gap >= 160)
		{
			left = panel_right;
			width = min(UI(500), g_width - panel_right - gap);
			bottom = g_height - gap * 2 - UI(18);
			room = bottom - gap;
			high = Login_MotdLines(width, scale) * MOTD_LINE + 12;
		}
		else
			room = bottom - gap; // no room beside it either: over the panel is still better than off the screen

		while (high > room && scale > 0.6) // a very long one: smaller letters
		{
			scale -= 0.1;
			drawfontscale = [scale, scale, 0];
			high = Login_MotdLines(width, scale) * MOTD_LINE * scale + 12;
		}
	}

	top = max(0, bottom - high);
	drawfill([left, top, 0], [width, high, 0], MENU_BG_DARK, 0.85, 0);
	drawtextfield([left + 6, top + 6, 0], [width - 12, high - 6, 0], 3, motd);
	drawfontscale = oldscale;
};

// ============================================================
// ACCOUNT PANEL (MENU_LOGIN)
// ============================================================
void() Login_AccountPanel =
{
	// The ornate frame is drawn OUTSIDE the panel rect (sui_frame_9slice):
	// at UI(36) thick it extends ~UI(53) left/right, ~UI(55) top and
	// ~UI(47) bottom past the panel. Panels therefore sit at least UI(58)
	// from any screen edge the frame faces, and headers start at UI(28)
	// so they clear the frame's top centre ornament (which reaches
	// ~UI(24) inside the panel). Same rules on select/create/delete.
	vector size = [UI(360), UI(328)];
	float margin = UI(58);
	vector pos;
	float y;
	// One content column: fields and buttons share left/right edges
	// (x UI(16), width UI(328)), labels above their fields.
	vector input_size = [UI(328), UI(26)];
	float btn_h = UI(28);

	pos_x = margin;
	pos_y = (g_height - size_y) * 0.5;

	Login_DrawLogo([pos_x + (size_x - UI(214)) * 0.5, UI(10)]);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);

	y = UI(28);

	// ---- HEADER ----
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, y], MENU_TEXT_MEDIUM, "Account Login", '0 1 1', 1, 0);
	y += UI(34);

	// ---- ACCOUNT NAME ----
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(16), y], MENU_TEXT_SMALL, "Account", MENU_TEXT_MEDIUM, 1, 0);
	y += UI(18);
	sui_fill([UI(16), y], input_size, MENU_BG_DARK, 0.95, 0);
	text_input_control("account_name_entry", [UI(16), y], input_size, CHARNAME_MAX, LOGIN_NAME, login_cur_name, FALSE);
	Login_FieldDone("account_name_entry");
	sui_border_box([UI(16), y], input_size, 2, MENU_BORDER, 0.55, 0);
	y += UI(38);

	// ---- PASSWORD ----
	sui_text([UI(16), y], MENU_TEXT_SMALL, "Password", MENU_TEXT_MEDIUM, 1, 0);
	y += UI(18);
	sui_fill([UI(16), y], input_size, MENU_BG_DARK, 0.95, 0);
	text_input_control("account_password_entry", [UI(16), y], input_size, 31, LOGIN_PASSWORD, login_cur_password, TRUE);
	Login_FieldDone("account_password_entry");
	sui_border_box([UI(16), y], input_size, 2, MENU_BORDER, 0.55, 0);
	y += UI(36);

	// ---- STATUS / ERROR ----
	Login_StatusLine(y);
	y += UI(20);

	// ---- LOGIN BUTTONS ----
	my_button("login_login", [UI(16), y], [UI(160), btn_h], "Login", "") ? User_AccountLogin(FALSE) : 0;
	if (!login_last_known)
	{
		login_last_known = TRUE;
		float lastf = fopen("lastlogin", FILE_READ);
		if (lastf >= 0)
		{
			login_last_have = TRUE;
			fclose(lastf);
		}
	}
	if (login_last_have)
		sui_set_default_kb_focus("login_lastlogin"); // the controller starts here
	my_button("login_lastlogin", [UI(184), y], [UI(160), btn_h], "Use Last Login", "") ? User_AccountLogin(TRUE) : 0;
	y += UI(36);

	Login_AutoBox([UI(16), y], UI(200), "login_auto");
	y += UI(20);

	// ---- CREATE ACCOUNT ----
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, y], MENU_TEXT_SMALL, "New here?", '0 1 1', 1, 0);
	y += UI(20);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	my_button("login_createaccount", [UI(16), y], [UI(328), UI(34)], "Create Account", "") ? User_CreateAccount() : 0;

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();

	// Disconnect bottom-right, MOTD bottom-centre (as before)
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	sui_fill([UI(-10), UI(-10)], [UI(80), UI(18)], MENU_BG_DARK, 0.9, 0);
	if (my_button("login_quit", [UI(-10), UI(-10), 0], [UI(80), UI(18), 0], "Disconnect", ""))
		Login_Disconnect();

	if (motd != "")
	{
		Login_DrawMotd();
	}
};

// ============================================================
// CHARACTER SELECT (MENU_CHARSELECT, WoW-classic: list right,
// model centre, Enter World bottom-centre)
// ============================================================
void() Login_SelectScreen =
{
	float list_w = UI(300);
	// Frame extends ~UI(53) past the panel on each side (see account
	// panel): keep the whole frame on screen, spikes included.
	float list_x = g_width - list_w - UI(58);
	float list_y;
	float row_h;
	float row_gap = UI(6);
	float header_h = UI(52); // header text at UI(28), clear of the ornament
	float btn_h = UI(28);
	float panel_h;
	float centre_x;
	float i;
	float slot;
	float y;
	string line;
	vector name_col;

	// Rows shrink a little if the limit ever goes to 6, so the panel fits
	if (charlist_max > 3)
		row_h = UI(44);
	else
		row_h = UI(56);

	panel_h = header_h + charlist_max * (row_h + row_gap) + UI(4) + btn_h + UI(6) + btn_h + UI(8) + UI(14) + UI(14);
	// Model centred in the space left of the list frame. At the 800x600
	// base: list panel 442..742 (frame 389..795), model box 75..315.
	centre_x = (list_x - UI(53)) * 0.5;
	list_y = UI(118);
	if (list_y + panel_h + UI(47) > g_height - UI(8))
		list_y = g_height - UI(55) - panel_h;
	if (list_y < UI(58))
		list_y = UI(58);

	// Logo top-centre over the model
	Login_DrawLogo([centre_x - UI(107), UI(8)]);

	// Model preview of the selected character
	Login_DrawSelectedPreview(centre_x, UI(105));

	// Nameplate under the model
	if (charlist_selected >= 0)
	{
		if (charlist_selected < CHARLIST_MAX)
		{
			if (charlist_have[charlist_selected])
			{
				sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
				sui_push_frame([centre_x - UI(150), UI(462)], [UI(300), UI(20)]);
				sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
				sui_text([0, 0], MENU_TEXT_MEDIUM * UI_TextScale() * 0.85, charlist_name[charlist_selected], '1 0.85 0.4', 1, 0);
				sui_pop_frame();
			}
		}
	}

	// ---- CHARACTER LIST PANEL ----
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame([list_x, list_y], [list_w, panel_h]);
	sui_fill([0, 0], [list_w, panel_h], MENU_BG, 0.96, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(28)], MENU_TEXT_SMALL * UI_TextScale() * 1.2,
		strcat("Characters (", ftos(charlist_count), "/", ftos(charlist_max), ")"), '0 1 1', 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	y = header_h;
	for (i = 0; i < charlist_max; i++)
	{
		slot = i;
		if (slot >= CHARLIST_MAX)
			break;

		sui_border_box([UI(14), y], [list_w - UI(28), row_h], 1, MENU_BORDER, 0.55, 0);

		if (charlist_have[slot])
		{
			if (Social_Row(strcat("charsel_row_", ftos(slot)), [UI(14), y], [list_w - UI(28), row_h], charlist_selected == slot) && !LOGIN_MODAL)
			{
				// Double-click enters the world
				if (charlist_last_click_slot == slot)
				{
					if (time - charlist_last_click_time < 0.45)
					{
						charlist_last_click_slot = -1;
						User_EnterWorld(slot);
					}
					else
					{
						if (charlist_selected != slot)
							Doll_ResetPreviewAngle();
						charlist_selected = slot;
						charlist_last_click_slot = slot;
						charlist_last_click_time = time;
					}
				}
				else
				{
					if (charlist_selected != slot)
						Doll_ResetPreviewAngle();
					charlist_selected = slot;
					charlist_last_click_slot = slot;
					charlist_last_click_time = time;
				}
				localsound("menu/menu_next.wav");
			}

			if (charlist_selected == slot)
				name_col = '1 0.85 0.4';
			else
				name_col = MENU_TEXT_1;

			sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
			sui_text([UI(22), y + row_h * 0.07], MENU_TEXT_SMALL * UI_TextScale() * 1.5, charlist_name[slot], name_col, 1, 0);

			line = strcat("Level ", ftos(charlist_level[slot]));
			if (charlist_zone[slot] != "")
				line = strcat(line, " - ", charlist_zone[slot]);
			if (charlist_renown[slot] > 0)
				line = strcat(line, " - Renown ", ftos(charlist_renown[slot]));
			sui_text([UI(22), y + row_h * 0.43], MENU_TEXT_SMALL * UI_TextScale(), line, MENU_TEXT_2, 1, 0);
			sui_text([UI(22), y + row_h * 0.66], MENU_TEXT_SMALL * UI_TextScale() * 0.9, Login_LastPlayedText(charlist_lastplayed[slot]), MENU_TEXT_2, 0.85, 0);
		}
		else
		{
			// Empty slot: clicking it starts character creation (if allowed)
			if (Social_Row(strcat("charsel_empty_", ftos(slot)), [UI(14), y], [list_w - UI(28), row_h], FALSE) && !LOGIN_MODAL)
			{
				if (charlist_count < charlist_max)
				{
					login_state = LOGIN_STATE_CREATE;
					Appearance_ResetCreate(); // fresh picker, Details tab
					login_create_page = 0;
					login_status = "";
					if (LOGIN_GENDER == "")
						LOGIN_GENDER = "Male";
					Doll_ResetPreviewAngle();
					localsound("menu/menu_next.wav");
				}
			}
			sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
			sui_text([0, y + row_h * 0.5 - UI(6)], MENU_TEXT_SMALL * UI_TextScale(), "Empty Slot", MENU_TEXT_2, 0.55, 0);
			sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		}

		y += row_h + row_gap;
	}

	y += UI(4);

	// ---- CREATE / DELETE ----
	if (charlist_count < charlist_max)
	{
		if (my_button("charsel_create", [UI(14), y], [list_w - UI(28), btn_h], "Create Character", "") && !LOGIN_MODAL)
		{
			login_state = LOGIN_STATE_CREATE;
			Appearance_ResetCreate(); // fresh picker, Details tab
			login_create_page = 0;
			login_status = "";
			if (LOGIN_GENDER == "")
				LOGIN_GENDER = "Male";
			Doll_ResetPreviewAngle();
			localsound("menu/menu_next.wav");
		}
	}
	else
		HUD_DisabledButton([UI(14), y], [list_w - UI(28), btn_h], strcat("Create Character (", ftos(charlist_count), "/", ftos(charlist_max), ")"));
	y += btn_h + UI(6);

	if (charlist_selected >= 0)
	{
		if (my_button("charsel_delete", [UI(14), y], [list_w - UI(28), btn_h], "^1Delete Character", "") && !LOGIN_MODAL)
		{
			login_delete_open = TRUE;
			sui_focus("delete_cancel"); // controller: on the safe button
			login_delete_slot = charlist_selected;
			login_delete_typed = "";
			login_cur_delete = 0;
			login_status = "";
			localsound("menu/menu_next.wav");
		}
	}
	else
		HUD_DisabledButton([UI(14), y], [list_w - UI(28), btn_h], "Delete Character");
	y += btn_h + UI(8);

	Login_AutoBox([UI(14), y], UI(200), "charsel_auto");

	sui_frame_9slice([0, 0], [list_w, panel_h], UI(36));
	sui_pop_frame();

	// Status / error between the nameplate and Enter World
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame([centre_x - UI(150), UI(494)], [UI(300), UI(16)]);
	Login_StatusLine(0);
	sui_pop_frame();

	// ---- ENTER WORLD (bottom centre) ----
	// Opaque backing: my_button's own fill is translucent over the art.
	sui_fill([centre_x - UI(110), g_height - UI(78)], [UI(220), UI(38)], MENU_BG_DARK, 0.92, 0);
	if (charlist_selected >= 0)
	{
		if (!LOGIN_MODAL)
			sui_set_default_kb_focus("charsel_enter"); // the controller starts here
		if (my_button("charsel_enter", [centre_x - UI(110), g_height - UI(78)], [UI(220), UI(38)], "Enter World", "") && !LOGIN_MODAL)
			User_EnterWorld(charlist_selected);
	}
	else
		HUD_DisabledButton([centre_x - UI(110), g_height - UI(78)], [UI(220), UI(38)], "Enter World");

	// Disconnect bottom-left
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	sui_fill([UI(10), UI(-10)], [UI(80), UI(18)], MENU_BG_DARK, 0.9, 0);
	if (my_button("charsel_quit", [UI(10), UI(-10), 0], [UI(80), UI(18), 0], "Disconnect", ""))
		Login_Disconnect();
	sui_fill([UI(98), UI(-10)], [UI(112), UI(18)], MENU_BG_DARK, 0.9, 0);
	if (my_button("charsel_password", [UI(98), UI(-10), 0], [UI(112), UI(18), 0], "Change Password", "") && !LOGIN_MODAL)
	{
		Login_PasswordClose(); // empty fields
		login_pw_open = TRUE;
		sui_focus("pw_cancel"); // controller: on the safe button
		login_status = "";
		localsound("menu/menu_next.wav");
	}
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
};

// ============================================================
// CREATE CHARACTER (sub-state of MENU_CHARSELECT)
// Panel left, live model preview centre (gender toggle swaps the body,
// default starting gear as a new character spawns with)
// ============================================================
void() Login_CreatePanel =
{
	// Tightened panel (was 380x270, mostly empty middle): content-sized,
	// frame-safe inset like the account panel (frame extends ~UI(53)
	// past the panel, header at UI(28) clears the top ornament).
	vector size = [UI(340), UI(292)];
	float margin = UI(58);
	vector pos;
	float y;
	// One content column: name field, gender pair and Create/Back row all
	// share left/right edges (x UI(16), width UI(308), UI(8) gaps). Before
	// this the field started at UI(76), the gender pair spanned
	// UI(32)..UI(308) and the button row UI(16)..UI(324): no two edges
	// lined up (in-game screenshot, 2026-12-15).
	vector input_size = [UI(308), UI(28)];
	float btn_w = UI(150);
	float gap = UI(8);
	float start_x = UI(16);
	float centre_x;

	pos_x = margin;
	pos_y = (g_height - size_y) * 0.5;
	// Model centred in the space right of the panel frame. At the 800x600
	// base: panel 58..398 (frame 5..451), model box 505..745.
	centre_x = (margin + size_x + UI(53) + g_width) * 0.5;

	Login_DrawLogo([pos_x + (size_x - UI(214)) * 0.5, UI(10)]);

	// Live preview with starting gear
	if (LOGIN_GENDER == "")
		LOGIN_GENDER = "Male";
	doll_skin = appearance_skin; // the shared doll recolours skin / hair from these (cl_hud_doll.qc)
	doll_hair = appearance_hair;
	doll_eyes = appearance_eyes;
	Appearance_FollowGender(LOGIN_GENDER == "Female");
	doll_style = appearance_style;
	Login_DrawPreview(centre_x, UI(105), LOGIN_GENDER,
		StartKit_Main(login_create_kit), StartKit_Off(login_create_kit), "Plain Clothes",
		"None", "None", "None", "None", "None", "None", TRUE);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);

	y = UI(28);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, y], MENU_TEXT_MEDIUM, "Create Character", '0 1 1', 1, 0);
	y += UI(24);

	// ---- TABS: Details (name, gender) | Appearance (skin / hair / eye colour, cl_appearance.qc) ----
	// The preview on the right shows the result of both. (Two grids of swatches don't fit under the name and gender
	// fields: the panel can't grow without its frame running into the logo.)
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	float tab_w = (UI(308) - gap * 2) / 3;
	if (Login_GenderButton("create_tab_details", [start_x, y], [tab_w, UI(24)], "Details", login_create_page == 0))
		login_create_page = 0;
	if (Login_GenderButton("create_tab_look", [start_x + tab_w + gap, y], [tab_w, UI(24)], "Appearance", login_create_page == 1))
		login_create_page = 1;
	if (Login_GenderButton("create_tab_weapon", [start_x + (tab_w + gap) * 2, y], [tab_w, UI(24)], "Weapon", login_create_page == 2))
		login_create_page = 2;
	y += UI(32);

	if (login_create_page == 0)
	{
		// ---- NAME (label above the full-width field) ----
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_text([UI(16), y], MENU_TEXT_SMALL, "Name", MENU_TEXT_MEDIUM, 1, 0);
		y += UI(18);
		sui_fill([UI(16), y], input_size, MENU_BG_DARK, 0.95, 0);
		text_input_control("create_name_entry", [UI(16), y], input_size, CHARNAME_MAX, login_create_name, login_cur_create, FALSE);
		Login_FieldDone("create_name_entry");
		sui_border_box([UI(16), y], input_size, 2, MENU_BORDER, 0.55, 0);
		y += UI(40);

		// ---- GENDER ----
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
		sui_text([0, y], MENU_TEXT_SMALL, "Gender", '0 1 1', 1, 0);
		y += UI(24);

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Login_GenderButton("create_male", [start_x, y], [btn_w, UI(32)], "Male", LOGIN_GENDER == "Male") ? SetGender(0) : 0;
		Login_GenderButton("create_female", [start_x + btn_w + gap, y], [btn_w, UI(32)], "Female", LOGIN_GENDER == "Female") ? SetGender(1) : 0;
		y += UI(44);
	}
	else if (login_create_page == 2)
	{
		// ---- STARTING WEAPON: two rows of three, the picked one in the hands of the preview ----
		float k;
		vector kp;
		for (k = 0; k < STARTKITS; k++)
		{
			kp = [start_x + (tab_w + gap) * (k % 3), y + UI(50) * floor(k / 3)];
			if (Login_KitButton(strcat("create_kit", ftos(k)), kp, [tab_w, UI(44)], k, login_create_kit == k))
			{
				login_create_kit = k;
				localsound("menu/menu_next.wav");
			}
		}
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
		sui_text([0, y + UI(103)], MENU_TEXT_SMALL, StartKit_Info(login_create_kit), MENU_TEXT_MEDIUM, 1, 0);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		y += UI(APPEARANCE_SWATCHES_H);
	}
	else
	{
		// ---- HAIR STYLE / SKIN / HAIR / EYES ----
		Appearance_DrawSwatches([start_x, y], LOGIN_GENDER == "Female", "create", TRUE);
		y += UI(APPEARANCE_SWATCHES_H);
	}

	// ---- STATUS / ERROR ----
	Login_StatusLine(y);
	y += UI(22);

	// ---- CREATE / BACK (184 + 8 gap + 116 = the UI(308) column) ----
	my_button("create_confirm", [UI(16), y], [UI(184), UI(38)], "Create Character", "") ? User_CreateCharacter() : 0;
	if (my_button("create_back", [UI(208), y], [UI(116), UI(38)], "Back", ""))
	{
		login_state = LOGIN_STATE_SELECT;
		login_status = "";
		Doll_ResetPreviewAngle();
		localsound("menu/menu_next.wav");
	}

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	sui_fill([UI(10), UI(-10)], [UI(80), UI(18)], MENU_BG_DARK, 0.9, 0);
	if (my_button("create_quit", [UI(10), UI(-10), 0], [UI(80), UI(18), 0], "Disconnect", ""))
		Login_Disconnect();
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
};

// ============================================================
// DELETE CONFIRM OVERLAY (over the select screen)
// ============================================================
void() Login_DeleteOverlay =
{
	vector size = [UI(380), UI(226)];
	vector pos;
	float y;
	float matched;

	if (login_delete_slot < 0)
		return;
	if (login_delete_slot >= CHARLIST_MAX)
		return;
	if (!charlist_have[login_delete_slot])
	{
		login_delete_open = FALSE;
		return;
	}

	// Dim the select screen behind the dialog
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill([0, 0], [g_width, g_height], '0 0 0', 0.55, 0);

	pos_x = (g_width - size_x) * 0.5;
	pos_y = (g_height - size_y) * 0.5;

	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BG_DARK, 0.97, 0);

	y = UI(28); // clear of the frame top ornament, like the other panels
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, y], MENU_TEXT_MEDIUM * UI_TextScale() * 0.9,
		strcat("^1Delete ", charlist_name[login_delete_slot], "?"), MENU_TEXT_1, 1, 0);
	y += UI(30);
	sui_text([0, y], MENU_TEXT_SMALL * UI_TextScale(), "This character will be gone forever.", MENU_TEXT_1, 1, 0);
	y += UI(20);
	sui_text([0, y], MENU_TEXT_SMALL * UI_TextScale(), "Type the character name to confirm:", MENU_TEXT_2, 1, 0);
	y += UI(24);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	// Field shares the button row's column (x UI(20), width UI(340))
	sui_fill([UI(20), y], [UI(340), UI(25)], MENU_BG, 0.95, 0);
	text_input_control("delete_name_entry", [UI(20), y], [UI(340), UI(25)], CHARNAME_MAX, login_delete_typed, login_cur_delete, FALSE);
	sui_border_box([UI(20), y], [UI(340), UI(25)], 2, MENU_BORDER, 0.4, 0);
	y += UI(38);

	Login_StatusLine(y);
	y += UI(20);

	matched = (string_tolower(login_delete_typed) == string_tolower(charlist_name[login_delete_slot]));
	if (matched)
	{
		if (my_button("delete_confirm", [UI(20), y], [UI(160), UI(30)], "^1Delete Character", ""))
			User_DeleteCharacter();
	}
	else
		HUD_DisabledButton([UI(20), y], [UI(160), UI(30)], "Delete Character");

	if (my_button("delete_cancel", [UI(200), y], [UI(160), UI(30)], "Cancel", ""))
	{
		login_delete_open = FALSE;
		login_delete_typed = "";
		login_status = "";
		localsound("menu/menu_next.wav");
	}

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();
};

// ============================================================
// CHANGE PASSWORD OVERLAY (over the select screen, 2026-12-29). The server decides: CSEv_ChangePassword_ss, sv_saveload.qc
// ============================================================
void() Login_PasswordClose =
{
	login_pw_open = FALSE;
	login_pw_old = login_pw_new = login_pw_again = ""; // never kept
	login_cur_pwold = login_cur_pwnew = login_cur_pwagain = 0;
};

void() User_ChangePassword =
{
	if (login_pw_old == "")
	{
		Login_SetError("Please enter your current password");
		return;
	}
	if (strlen(login_pw_new) < PASSWORD_MIN)
	{
		Login_SetError(sprintf("The new password needs at least %g characters", PASSWORD_MIN));
		return;
	}
	if (login_pw_new != login_pw_again)
	{
		Login_SetError("The new passwords are not the same");
		return;
	}
	Login_SetInfo("One moment...");
	sendevent("ChangePassword", "ss", login_pw_old, login_pw_new);
	localsound("menu/btn_login.wav");
};

void(string id, float y, string label, __inout string text, __inout float cur) Login_PasswordField =
{
	sui_text([UI(20), y], MENU_TEXT_SMALL * UI_TextScale(), label, MENU_TEXT_2, 1, 0);
	sui_fill([UI(20), y + UI(15)], [UI(340), UI(25)], MENU_BG, 0.95, 0);
	text_input_control(id, [UI(20), y + UI(15)], [UI(340), UI(25)], PASSWORD_MAX, text, cur, TRUE);
	Login_FieldDone(id);
	sui_border_box([UI(20), y + UI(15)], [UI(340), UI(25)], 2, MENU_BORDER, 0.4, 0);
};

void() Login_PasswordOverlay =
{
	vector size = [UI(380), UI(300)];
	vector pos;
	float y;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill([0, 0], [g_width, g_height], '0 0 0', 0.55, 0);
	pos_x = (g_width - size_x) * 0.5;
	pos_y = (g_height - size_y) * 0.5;

	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BG_DARK, 0.97, 0);

	y = UI(28); // clear of the frame top ornament, like the other panels
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, y], MENU_TEXT_MEDIUM * UI_TextScale() * 0.9, "Change Password", '0 1 1', 1, 0);
	y += UI(30);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Login_PasswordField("pw_old", y, "Current password", login_pw_old, login_cur_pwold);
	y += UI(50);
	Login_PasswordField("pw_new", y, "New password", login_pw_new, login_cur_pwnew);
	y += UI(50);
	Login_PasswordField("pw_again", y, "New password again", login_pw_again, login_cur_pwagain);
	y += UI(50);

	Login_StatusLine(y);
	y += UI(20);

	if (my_button("pw_confirm", [UI(20), y], [UI(160), UI(30)], "Change Password", ""))
		User_ChangePassword();
	if (my_button("pw_cancel", [UI(200), y], [UI(160), UI(30)], "Cancel", ""))
	{
		Login_PasswordClose();
		login_status = "";
		localsound("menu/menu_next.wav");
	}

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();
};

// ============================================================
// LOGIN / SELECT SCREEN ENTRY (Player_Screen, cl_player.qc)
// MENU_LOGIN = account panel, MENU_CHARSELECT = select/create/delete.
// No HUD, chat or tremor_minimap in either (buff icons stay hidden here too).
// ============================================================
void() User_LoginScreen =
{
	float menu = getstatf(STAT_MENU);

	Login_DrawBackground();

	if (!did_autofill)
	{
		ReadLastLogin();
		did_autofill = TRUE;
	}

	// Auto-reconnect (m_menu.qc) landed us back here: one-shot Use Last
	// Login to character select. Cleared first, so a bad token shows the
	// error on the panel instead of looping.
	if (menu == MENU_LOGIN)
		if (stof(cvar_string("tremor_autoreconnect_login")) != 0)
		{
			cvar_set("tremor_autoreconnect_login", "0");
			User_AccountLogin(TRUE);
		}

	// Enter key action for the current screen (flag set in CSQC_InputEvent)
	if (login_enter_pressed)
	{
		login_enter_pressed = FALSE;
		if (menu == MENU_LOGIN)
			User_AccountLogin(FALSE);
		else if (login_pw_open)
			User_ChangePassword();
		else if (!LOGIN_MODAL)
		{
			if (login_state == LOGIN_STATE_CREATE)
				User_CreateCharacter();
			else if (charlist_selected >= 0)
				User_EnterWorld(charlist_selected);
		}
	}

	// Auto-login: once, when the list has arrived
	if (menu == MENU_CHARSELECT)
		if (!login_auto_done)
			if (charlist_max > 0)
			{
				float auto_slot = charlist_selected;
				if (auto_slot < 0 && charlist_count == 1) // never played yet, but there's only the one
					for (float ai = 0; ai < CHARLIST_MAX; ai++)
						if (charlist_have[ai])
							auto_slot = ai;
				if (autocvar_tremor_autologin <= 0 || auto_slot < 0)
					login_auto_done = TRUE;
				else if (charlist_have[auto_slot]) // its row is here too
					User_EnterWorld(auto_slot);
			}

	if (menu == MENU_CHARSELECT)
	{
		if (login_state == LOGIN_STATE_CREATE)
			Login_CreatePanel();
		else
			Login_SelectScreen();

		if (login_delete_open)
			Login_DeleteOverlay();
		else if (login_pw_open)
			Login_PasswordOverlay();
	}
	else
	{
		login_state = LOGIN_STATE_ACCOUNT;
		Login_AccountPanel();
	}
};
