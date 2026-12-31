float menu_active;

void() m_init =
{
	localcmd("music sound/music/title.ogg");
	splash_time = time + 2.5;
	precache_sound("menu/logo_smash.wav"); // title logo intro impact, so first play doesn't hitch
	// drawfont = loadfont("", "Courier Prime Code", "12,16,24,32,48,64,72,128,256,512", -1, 0, 0);
	drawfont = loadfont("", "fonts/trpg", "12", -1, 0, 0);
	setcursormode(TRUE,"gfx/xhair", [5, 5], cvar("vid_conautoscale"));
	Pad_Precache(); // controller button pictures (sui_pad.qc)
	current_menu = MENU_MAIN;
	
	float v = fopen("sparms", FILE_WRITE); // write and wipe sParm file
	if (v >= 0) // fopen returns -1 on failure
	{
		fputs(v, "");
		fclose(v);
	}

	// Deferred lighting is the default since 2026-12-26 (default.cfg). A saved config still has the old 0, which wins over
	// default.cfg, so switch it over once. Whoever turns it off after that keeps it off.
	if (!cvar("tremor_lightprepass_set"))
	{
		localcmd("\nseta tremor_lightprepass_set 1\n");
		if (!cvar("r_lightprepass"))
			localcmd("seta r_lightprepass 1\nvid_reload\n");
	}

	// Shadow maps replace blob shadows by default (2026-12-31). An older saved config has
	// r_shadows 1, which wins over default.cfg, so switch that over once. Off (0) is left alone
	// and anyone who picks Blob after this keeps it.
	if (!cvar("tremor_shadows_migrated"))
	{
		localcmd("\nseta tremor_shadows_migrated 1\n");
		if (cvar("r_shadows") == 1)
			localcmd("seta r_shadows 2\n");
	}
};

float m_pad_cursor; // the mouse pointer is hidden because the controller is in use

vector() randomofs = { return [random() - 0.5, random() - 0.5] * 2; };

void(vector screensize) m_draw =
{
	//	clearscene();

	vector realsize = getproperty(VF_SCREENPSIZE);
	float target_conauto = 2;
	if (realsize_y < 600) target_conauto = 1;
	else if (realsize_y < 1440) target_conauto = 2;
	else target_conauto = 4;
	
	if (target_conauto != cvar("vid_conautoscale")) localcmd(sprintf("vid_conautoscale %f\n", target_conauto));
	
	// Controller (sui_pad.qc): it has its own pointer / selection outline
	pad_ui = menu_active;
	if (menu_active)
		Pad_ShareUse();
	if (m_pad_cursor != pad_active)
	{
		m_pad_cursor = pad_active;
		setcursormode(TRUE, Pad_CursorImage(), [5, 5], cvar("vid_conautoscale"));
	}
	if (pad_test_rumble && time > pad_test_rumble)
		Pad_TestRumbleStop();

	AutoReconnect_Update();
	sui_begin(screensize_x, screensize_y);
	if (menu_active)
		root_menu(screensize);
	AutoReconnect_Draw(screensize);

	if (time < splash_time)
	{
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
		float diff = splash_time - time;
		float a;
		if (diff > 2.5)
		{
			a = 1 - (diff - 2.5) * 2;
			float xstretch = (diff - 2.5) * 4;
			sui_fill([0, 0], screensize, '0 0 0', 1, 0);
			sui_pic(randomofs() * 1, [screensize_y * (0.7 + xstretch), screensize_y * 0.7], "gfx/splash.tga", '1 1 1', a * 0.75, 1);
			sui_pic(randomofs() * 1, [screensize_y * (0.7 + xstretch), screensize_y * 0.7], "gfx/splash.tga", '1 1 1', a * 0.75, 1);
		}
		else 
		{
			a = diff * 0.6;
			sui_fill([0, 0], screensize, '0 0 0', a * 2, 0);
			sui_pic(randomofs() * a, [screensize_y * 0.7, screensize_y * 0.7], "gfx/splash.tga", '1 1 1', a, 1);
			sui_pic(randomofs() * a, [screensize_y * (0.7 + random() * 0.05), screensize_y * 0.7], "gfx/splash.tga", '1 1 1', a * 0.5, 1);
		}
	}

	if (menu_active && Pad_Icons() && time >= splash_time)
	{
		if (!SuiKeyboard_IsOpen())
		{
			Pad_Hint(K_GP_A, 0, "Select");
			if (current_menu != MENU_MAIN || clientstate() == 2)
				Pad_Hint(K_GP_B, 0, (current_menu == MENU_MAIN) ? "Resume" : "Back");
			Pad_Hint(K_GP_RTHUMB_UP, 0, "Pointer");
			Pad_DrawHints(screensize_x * 0.86, screensize_y - 15, 12, 1);
		}
	}

	sui_menu_nav();
	sui_end();
};

void() m_close =
{
	Pad_TestRumbleStop();
	localsound("menu/menu_close.wav");
	setkeydest(0);
	menu_active = FALSE;
};

void() m_open =
{
	localsound("menu/menu_open.wav");
	setkeydest(2);
	menu_active = TRUE;
};

float(float evtype, float scanx, float chary, float devid) Menu_InputEvent =
{
	// Controller (sui_pad.qc). The engine's stick-as-key events are never used, the axes are.
	// Axis events go on to the game (return FALSE), which has to know when a stick is let go under the menu.
	Pad_Track(evtype, scanx, chary, devid);
	if (evtype == IE_JOYAXIS)
		return FALSE;
	if (evtype == IE_KEYDOWN || evtype == IE_KEYUP)
	{
		if (Pad_IsThumbDir(scanx))
			return TRUE;
	}
	if (evtype == IE_MOUSEABS && pad_active)
		return TRUE; // a nudged mouse doesn't move the selection

	// B on the main menu goes back to the game
	if (evtype == IE_KEYDOWN && scanx == K_GP_B && current_menu == MENU_MAIN && !SuiKeyboard_IsOpen())
	{
		if (clientstate() == 2)
		{
			m_close();
			return TRUE;
		}
	}

	float used = sui_input_event(evtype, scanx, chary, devid);

	if (evtype == IE_KEYDOWN && !used)
	{
		switch (scanx)
		{
			case K_GP_MENU:
				m_close();
				return TRUE;
			default:
				break;
		}
		string cmd = getkeybind(scanx);
		switch (cmd)
		{
			case "togglemenu":
				m_close();
				return TRUE;
			default:
				break;
		}
	}
	if (scanx >= K_F1 && scanx <= K_F12)
		return TRUE; // the engine would run their binds (hotbar) behind the menu
	return FALSE;
};

float(string cmd) m_consolecommand =
{
	tokenize(cmd);
	switch (argv(0))
	{
		default: break;
	}
	return FALSE;
};

void(float wantmode) m_toggle =
{
	if (wantmode == 1)
		m_open();
	else if (wantmode == 0)
		m_close();
	else
		print ("m_toggle error\n");
};

void() m_shutdown = {};