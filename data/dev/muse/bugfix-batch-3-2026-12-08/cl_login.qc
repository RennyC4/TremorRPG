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
// LOGIN SCREEN UI
// ============================================================
float did_autofill;
void() User_LoginScreen =
{
	// ==========
	// BACKGROUND
	// ==========
	sui_pic([0,0], [g_width, g_height], "textures/login.jpg", '1 1 1', 1, 0);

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
	logo_pos_y = pos_y - logo_size_y - UI(20);

	drawpic(logo_pos, "textures/logo2.png", logo_size, '1.5 1.5 1.5', 1, 0);

	// =====
	// PANEL
	// =====
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);

	// Panel background
	sui_fill([0,0], size, MENU_BG, 0.75, 0);
	sui_border_box([0,0], size, 2, MENU_BORDER, 0.3, 0);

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