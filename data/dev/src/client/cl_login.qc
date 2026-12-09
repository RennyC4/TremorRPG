// Character login screen / creation / map transfer

string Send_LastLogin;
string Send_Token;
// One text-input cursor per login field (E37): sharing the global `cursor`
// between Name and Password carried the caret position across fields.
// Same pattern as the Social screen (social_cur_friend, etc.).
float login_cur_name;
float login_cur_password;
void() sParms_Write;
void(string name, string token) WriteLastLogin;

// ============================================================
// MAP TRANSFER LOGIN (unchanged)
// ============================================================
void() User_ResumeCharacter_MapTransfer =
{
    string line;

    // E36: clear first, so a missing or short sparms file can't resume with
    // the previous session's name/token still sitting in these globals.
    Send_LastLogin = "";
    Send_Token = "";

    float v = fopen("sparms", FILE_READ);
    if (v >= 0) // fopen returns -1 on failure
    {
        if ((line = fgets(v)))
            Send_LastLogin = line;
        if ((line = fgets(v)))
            Send_Token = line; // saved login token, not the password
        fclose(v);
    }

    // Only resume when BOTH a name and a token were actually read from the
    // file; a one-line file must not resume. (Nested ifs: && does not
    // short-circuit in QuakeC, and the codebase avoids it for guards.)
    if (Send_LastLogin != "")
        if (Send_Token != "")
            sendevent("ResumeCharacterMapTransfer", "ss", Send_LastLogin, Send_Token);

    LOGIN_NAME = Send_LastLogin;
	LOGIN_TOKEN = Send_Token;
};

// ===============
// READ LAST LOGIN
// ===============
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
    fputs(f, token, "\n"); // login token from the server, never the password

    fclose(f);
};

// ============================================================
// LOGIN TOKEN (sent by the server after a password login / character creation)
// ============================================================
void(string name, string token) User_ReceiveLoginToken =
{
    LOGIN_NAME = name;
    LOGIN_TOKEN = token;
    LOGIN_PASSWORD = ""; // the typed password isn't needed anymore
    WriteLastLogin(name, token);
};

// ============================================================
// RESUME CHARACTER
// ============================================================
void(float lastlogin) User_ResumeCharacter =
{
    // Use last login
    if (lastlogin)
    {
        ReadLastLogin();

        if (!LOGIN_NAME || LOGIN_NAME == "" || !LOGIN_TOKEN || LOGIN_TOKEN == "")
        {
            print("No saved login, please login with your password\n");
            return;
        }

        sendevent("ResumeCharacterToken", "ss", LOGIN_NAME, LOGIN_TOKEN);
		localsound ("menu/btn_login.wav");
        return;
    }

    // Manual login
    if (!LOGIN_NAME || LOGIN_NAME == "")
    {
        print("Please enter your character name\n");
        return;
    }

    if (!LOGIN_PASSWORD || LOGIN_PASSWORD == "")
    {
        print("Please enter your password\n");
        return;
    }

    // The server answers a successful login with a login token, which is saved instead of the password
    sendevent("ResumeCharacter", "ss", LOGIN_NAME, LOGIN_PASSWORD);
	localsound ("menu/btn_login.wav");
};

// ============================================================
// CREATE NEW CHARACTER
// ============================================================
void(string sendgender) User_NewCharacter =
{
    if (!LOGIN_NAME)
    {
        print("Please enter a new character name!\n");
        return;
    }
    if (!LOGIN_GENDER)
    {
        print("Please select your gender!\n");
        return;
    }
    if (!LOGIN_PASSWORD)
    {
        print("Please set a password!\n");
        return;
    }
    if (strlen(LOGIN_NAME) > 12) // keep in sync with CHARNAME_MAX on the server
    {
        print("Character name cannot be longer than 12 characters\n");
        return;
    }

    sendevent("CreateNewCharacter", "sss", LOGIN_NAME, sendgender, LOGIN_PASSWORD);
    sParms_Write();
	localsound ("menu/btn_login.wav");
};

// ============================================================
// GENDER SELECT
// ============================================================
void(int what) SetGender =
{
    if (!what)
    {
        print("Male selected\n");
        LOGIN_GENDER = "Male";
    }
    else
    {
        print("Female selected\n");
        LOGIN_GENDER = "Female";
    }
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

	sui_pic(login_bg_pos, login_bg_size, "textures/login.jpg", '1 1 1', 1, 0);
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
float did_autofill;
void() User_LoginScreen =
{
	// ==========
	// BACKGROUND
	// ==========
	// Ambience (2026-12-09): the background drifts almost imperceptibly (Ken
	// Burns), then the glows, motes and vignette layer over it — all before the
	// panel, so the UI stays crisp. Root-frame START alignment, so sui_pic /
	// sui_fill here are plain screen coordinates.
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Login_BackgroundDraw();
	Login_AmbientGlow();
	Login_GemGlow();
	Login_MotesDraw();
	Login_Vignette();

	// ========
	// AUTOFILL
	// ========
	if (!did_autofill)
	{
		ReadLastLogin();
		did_autofill = TRUE;
	}

	// ==========
	// MAIN PANEL
	// ==========
	vector size = [UI(380), UI(270)];
	float margin = UI(40);

	vector pos;
	pos_x = margin;
	pos_y = (g_height - size_y) * 0.5;

	// ====
	// LOGO
	// ====
	vector logo_size = [UI(214), UI(90)];

	vector logo_pos;
	logo_pos_x = pos_x + (size_x - logo_size_x) * 0.5;
	logo_pos_y = pos_y - logo_size_y - UI(55); // gap clears the ornate frame top (UI(36) thick -> ~UI(50) band)

	drawpic(logo_pos, "textures/logo2.png", logo_size, '1.5 1.5 1.5', 1, 0);

	// =====
	// PANEL
	// =====
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);

	// Panel background
	sui_fill([0,0], size, MENU_BG, 0.75, 0);
	sui_frame_9slice([0, 0], size, UI(36));

	// ============
	// CONTENT FLOW
	// ============
	float y = UI(10);
	vector input_size = [UI(240), UI(25)];

	// ---- HEADER ----
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([size_x * 0.01, y], MENU_TEXT_MEDIUM, "Character Information", '0 1 1', 1, 0);

	y += UI(35);

	// ---- NAME ----
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	sui_text([UI(10), y + UI(5)], MENU_TEXT_SMALL, "Name", MENU_TEXT_MEDIUM, 1, 0);

	sui_fill([UI(80), y - UI(5)], input_size, MENU_BG_DARK, 0.75, 0);
	text_input_control("name_entry", [UI(80), y - UI(5)], input_size, CHARNAME_MAX, LOGIN_NAME, login_cur_name, FALSE);
	sui_border_box([UI(80), y - UI(5)], input_size, 2, MENU_BORDER, 0.3, 0);

	y += UI(35);

	// ---- PASSWORD ----
	sui_text([UI(10), y + UI(5)], MENU_TEXT_SMALL, "Password", MENU_TEXT_MEDIUM, 1, 0);

	sui_fill([UI(80), y - UI(5)], input_size, MENU_BG_DARK, 0.75, 0);
	text_input_control("password_entry", [UI(80), y - UI(5)], input_size, 31, LOGIN_PASSWORD, login_cur_password, TRUE);
	sui_border_box([UI(80), y - UI(5)], input_size, 2, MENU_BORDER, 0.3, 0);

	y += UI(40);

	// ---- LOGIN BUTTONS ----
	float btn_h = UI(24);

	my_button("login_login", [0, y], [size_x * 0.5, btn_h], "Login", "") ? User_ResumeCharacter(FALSE) : 0;
	my_button("login_lastlogin", [size_x * 0.5, y], [size_x * 0.5, btn_h], "Use Last Login", "") ? User_ResumeCharacter(TRUE) : 0;

	y += UI(35);

	// ---- NEW CHARACTER ----
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([size_x * 0.45, y], MENU_TEXT_SMALL, "New Character", '0 1 1', 1, 0);

	y += UI(25);

	// ---- GENDER BUTTONS ----
	float btn_w = UI(70);
	float gap = UI(20);

	float start_x = (size_x - (btn_w * 2 + gap)) * 0.5;

	my_button("login_male", [start_x, y], [btn_w, UI(26)], "Male", "") ? SetGender(0) : 0;
	my_button("login_female", [start_x + btn_w + gap, y], [btn_w, UI(26)], "Female", "") ? SetGender(1) : 0;

	y += UI(40);

	// ---- CREATE CHARACTER ----
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);

	my_button("login_newchar", [0, y], [size_x, UI(36)], "Create New Character", "")? User_NewCharacter(LOGIN_GENDER) : 0;

	// ===========
	// CLOSE PANEL
	// ===========
	sui_pop_frame();

	// =================
	// DISCONNECT BUTTON
	// =================
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);

	my_button("login_quit", [UI(-10), UI(-10), 0], [UI(70), UI(16), 0], "Disconnect", "") ? localcmd("disconnect\n") : 0;

	// ====
	// MOTD
	// ====
	if (motd != "")
	{
		vector msize = [UI(500), UI(70), 0];

		vector mpos;
		mpos_x = (g_width - msize_x) * 0.5;
		mpos_y = g_height - UI(70) - UI(10);

		drawfill(mpos, msize, MENU_BG_DARK, 0.25, 0);
		drawtextfield(mpos, msize, 3, motd);
	}
};