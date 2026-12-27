// cl_gamepad.qc - the controller during play (XInput / game controllers)
//
// Shared with the main menu: sui_pad.qc (which device is in use, stick values, menu navigation, button
// pictures). Button binds: data/tremor-gamepad.cfg. How it all works together: CONTROLLER.md.
//
// This file:
//   - left stick: analog movement, added to the movement command in CSQC_Input_Frame. Jump and dodge pick their
//     direction from button_up/down/left/right (cl_player.qc), so the stick sets those as well
//   - right stick: the engine turns the view (its joy* cvars are set from the player's settings here). While locked
//     on a flick changes target, with the camera key held it orbits the camera
//   - the LT layer: hotbar slots 5-10, the menu screens, sneak and chat
//   - in menus: LB / RB change screen, X is the right mouse button
//   - rumble, and the on-screen help
//
// Hooks: CSQC_InputEvent, CSQC_UpdateView (cl_main.qc), CSQC_Input_Frame, Player_Screen (cl_player.qc).
// Key codes are the QC ones (K_GP_*, cl_defs.qc), not the engine's.
// "&&" / "||" don't short-circuit in this project: no calls with side effects on their right side.

const float GP_ORBIT_SPEED = 200;	// camera orbit, degrees per second at full right stick
const float GP_EAT_MAX = 8;
const float GP_WALK_MIN = 0.3;		// slowest walk, as a part of the full speed
const float GP_SPRINT_DROP = 0.25;	// seconds with the stick at rest that end a toggled sprint
const float GP_HELP_TIME = 0.3;		// LT held this long shows what it does

float gp_lt_key;		// left trigger held (the key event, at half way; the axis reacts earlier)
float gp_eat[GP_EAT_MAX];	// controller keys whose press we used. Their release is used too, so a bind's -command
				// (e.g. -t_jump) is never sent without its +command, or the other way round
float gp_blocked;		// no moving or looking right now (menu, bonfire, dead ...). Updated every frame
float gp_menushown;		// the main menu is over the game
float gp_dir;			// button_up etc. as set by the stick: 1 up, 2 down, 4 left, 8 right
float gp_sprint;		// sprint is switched on
float gp_stick_rest;		// cltime when the left stick came to rest, 0 while it's tilted
float gp_flick_ready;		// the right stick came back to the centre since the last target change
float gp_turn_since;		// right stick at the edge since, 0 = it isn't
float gp_boost;			// 0 .. 1
float gp_lt_since;		// LT held since, 0 = it isn't
float gp_help_until;		// show the LT help on its own (first time a controller is used)
float gp_check_next;		// next look whether it's still plugged in
float gp_present;		// it was, at the last look
float gp_lost_until;		// "Controller disconnected" is showing

// what the engine's cvars were last set to
float gp_set_yaw;
float gp_set_pitch;
float gp_set_dz;
float gp_set_curve;
float gp_set_invert;

// ---------------------------------------------------------
// Rumble
// ---------------------------------------------------------
// On Windows the engine sends xinput_leftvibrator (the heavy motor) and xinput_rightvibrator (the light one) to the
// controller every frame. SDL builds use gp_rumble. Each effect fades out; a stronger one takes over a weaker one.

float gp_rum_low;
float gp_rum_high;
float gp_rum_low_fade;	// per second
float gp_rum_high_fade;
float gp_rum_sent_low;
float gp_rum_sent_high;
float gp_rum_next;

void(float low, float high, float duration) Gamepad_Rumble =
{
	if (!pad_active || autocvar_tremor_pad_rumble <= 0)
		return;
	duration = max(0.05, duration);
	if (low > gp_rum_low)
	{
		gp_rum_low = min(1, low);
		gp_rum_low_fade = gp_rum_low / duration;
	}
	if (high > gp_rum_high)
	{
		gp_rum_high = min(1, high);
		gp_rum_high_fade = gp_rum_high / duration;
	}
};

void(float low, float high) Gamepad_SendRumble =
{
	low = rint(low * 20) / 20; // steps of 5%: no cvar change every single frame
	high = rint(high * 20) / 20;
	if (low == gp_rum_sent_low && high == gp_rum_sent_high)
	{
		if (cltime < gp_rum_next || (low <= 0 && high <= 0))
			return;
	}
	else
	{
		cvar_set("xinput_leftvibrator", ftos(low));
		cvar_set("xinput_rightvibrator", ftos(high));
	}
	gp_rum_sent_low = low;
	gp_rum_sent_high = high;
	gp_rum_next = cltime + 0.1;
	if (checkbuiltin(gp_rumble))
		gp_rumble(pad_devid, low * 65535, high * 65535, 200);
};

void(float dt) Gamepad_RumbleFrame =
{
	float strength = bound(0, autocvar_tremor_pad_rumble, 1);

	if (!pad_active || gp_menushown)
	{
		gp_rum_low = 0;
		gp_rum_high = 0;
	}
	Gamepad_SendRumble(gp_rum_low * strength, gp_rum_high * strength); // the start of an effect at full strength
	gp_rum_low = max(0, gp_rum_low - gp_rum_low_fade * dt);
	gp_rum_high = max(0, gp_rum_high - gp_rum_high_fade * dt);
};

// Leaving the game: the motors would keep their last value
void() Gamepad_Shutdown =
{
	gp_rum_low = 0;
	gp_rum_high = 0;
	Gamepad_SendRumble(0, 0);
	cvar_set("xinput_leftvibrator", "0");
	cvar_set("xinput_rightvibrator", "0");
};

// The player's own combat events (CSQC_EVENTLOG_ID, cl_main.qc)
void(float id, float value) Gamepad_RumbleEvent =
{
	if (id == EVLOG_TAKEN)
	{
		float hurt = value / max(1, getstatf(STAT_MAXHEALTH));
		Gamepad_Rumble(bound(0.35, 0.35 + hurt * 2.2, 1), bound(0.2, hurt * 2, 0.8), 0.28 + hurt * 0.5);
	}
	else if (id == EVLOG_HIT)
		Gamepad_Rumble(0.12, 0.38, 0.13);
	else if (id == EVLOG_STAGGERED)
		Gamepad_Rumble(1, 0.7, 0.6);
	else if (id == EVLOG_PARRY)
		Gamepad_Rumble(0.45, 1, 0.22);
	else if (id == EVLOG_BACKSTAB)
		Gamepad_Rumble(0.7, 0.8, 0.3);
};

// ---------------------------------------------------------
// Keys
// ---------------------------------------------------------

float() Gamepad_LTHeld =
{
	return (gp_lt_key || pad_axis[2] > 0.3);
};

void(float scanx) Gamepad_Eat =
{
	float i;
	for (i = 0; i < GP_EAT_MAX; i++)
	{
		if (gp_eat[i] == scanx)
			return;
	}
	for (i = 0; i < GP_EAT_MAX; i++)
	{
		if (!gp_eat[i])
		{
			gp_eat[i] = scanx;
			return;
		}
	}
	gp_eat[0] = scanx; // table full (not possible with one controller): drop the oldest
};

// Was this key's press used? Forgets it either way
float(float scanx) Gamepad_Ate =
{
	float i;
	for (i = 0; i < GP_EAT_MAX; i++)
	{
		if (gp_eat[i] == scanx)
		{
			gp_eat[i] = 0;
			return TRUE;
		}
	}
	return FALSE;
};

void(float on) Gamepad_Sprint =
{
	if (gp_sprint == on)
		return;
	gp_sprint = on;
	sendevent("Sprint", "f", on);
};

// button_up etc. from the stick. Only touches what the stick itself set, so the keyboard still works beside it
void(float dir) Gamepad_SetDir =
{
	float changed = dir | gp_dir;

	if (changed & 1)
		button_up = ((dir & 1) != 0);
	if (changed & 2)
		button_down = ((dir & 2) != 0);
	if (changed & 4)
		button_left = ((dir & 4) != 0);
	if (changed & 8)
		button_right = ((dir & 8) != 0);
	gp_dir = dir;
};

void() Gamepad_UpdateDir =
{
	vector v = Pad_Stick(0, autocvar_tremor_pad_movedz);
	float dir = 0;
	float a;

	if (v != '0 0 0' && !gp_blocked && !gp_menushown)
	{
		// 0 = straight ahead, 90 = right. Straight ahead is wider than the other seven directions: ahead is a jump,
		// everything else a dodge, and nobody holds a stick exactly straight
		a = atan2(v_x, -v_y) * (180 / M_PI);
		if (fabs(a) <= 67.5)
			dir = 1;
		if (fabs(a) > 112.5)
			dir = 2;
		if (fabs(a) > 32 && fabs(a) < 155)
			dir |= (a > 0) ? 8 : 4;
	}
	Gamepad_SetDir(dir);
};

// Focus lost etc: forget everything held
void() Gamepad_Reset =
{
	float i;
	gp_lt_key = FALSE;
	for (i = 0; i < GP_EAT_MAX; i++)
		gp_eat[i] = 0;
	Pad_ClearAxes();
	Gamepad_SetDir(0);
	Gamepad_Sprint(FALSE);
};

// What each button does while LT is held. TRUE = used
float(float scanx) Gamepad_LayerKey =
{
	switch (scanx)
	{
	case K_GP_DPAD_UP:
		Hotbar_Command("5");
		return TRUE;
	case K_GP_DPAD_RIGHT:
		Hotbar_Command("6");
		return TRUE;
	case K_GP_DPAD_DOWN:
		Hotbar_Command("7");
		return TRUE;
	case K_GP_DPAD_LEFT:
		Hotbar_Command("8");
		return TRUE;
	case K_GP_LSHOULDER:
		Hotbar_Command("9");
		return TRUE;
	case K_GP_RSHOULDER:
		Hotbar_Command("10");
		return TRUE;
	case K_GP_A:
		sendevent("PlayerShowInventory", "");
		return TRUE;
	case K_GP_B:
		sendevent("PlayerShowStats", "");
		return TRUE;
	case K_GP_X:
		sendevent("PlayerShowMagic", "");
		return TRUE;
	case K_GP_Y:
		sendevent("PlayerShowQuestLog", "");
		return TRUE;
	case K_GP_LTHUMB: // sneak
		Gamepad_Sprint(FALSE);
		sendevent("PlayerCrouch", "");
		return TRUE;
	case K_GP_MENU: // Start
		sendevent("PlayerShowSocial", "");
		return TRUE;
	case K_GP_VIEW: // Back: chat box with the on-screen keyboard
		if (ChatInput_Allowed())
		{
			ChatInput_Open(ChatInput_StickyType(), chat_sticky_target, "");
			SuiKeyboard_Open("chat_input");
		}
		return TRUE;
	}
	return FALSE;
};

// LB / RB on the player's own screens: the previous / next one, in the order of the icons on the HUD
const float GP_SCREENS = 5;
float(float i) Gamepad_ScreenMenu =
{
	if (i == 0)
		return MENU_CHARACTER;
	if (i == 1)
		return MENU_INVENTORY;
	if (i == 2)
		return MENU_MAGIC;
	if (i == 3)
		return MENU_QUESTLOG;
	return MENU_SOCIAL;
};

float gp_screen_next; // the server needs a moment to switch; it also limits how often the social screen opens
void(float player_menu, float step) Gamepad_CycleScreen =
{
	float i;
	float at = -1;

	if (cltime < gp_screen_next)
		return;
	for (i = 0; i < GP_SCREENS; i++)
	{
		if (Gamepad_ScreenMenu(i) == player_menu)
			at = i;
	}
	if (at < 0)
		return; // talking to an NPC, a bank ...
	gp_screen_next = cltime + 0.2;
	at = at + step;
	if (at < 0)
		at = GP_SCREENS - 1;
	if (at >= GP_SCREENS)
		at = 0;
	if (at == 0)
		sendevent("PlayerShowStats", "");
	else if (at == 1)
		sendevent("PlayerShowInventory", "");
	else if (at == 2)
		sendevent("PlayerShowMagic", "");
	else if (at == 3)
		sendevent("PlayerShowQuestLog", "");
	else
		sendevent("PlayerShowSocial", "");
};

// First thing for every IE_KEYDOWN. TRUE = used, the engine will not run the bind
float(float scanx, float ui_active, float player_menu, float health) Gamepad_KeyDown =
{
	if (!Pad_IsKey(scanx))
		return FALSE;

	// LT is a pure modifier (in menus: scroll, sui_pad.qc) and can't be bound to anything else
	if (scanx == K_GP_LTRIGGER)
	{
		if (!ui_active)
			gp_lt_key = TRUE;
		Gamepad_Eat(scanx);
		return TRUE;
	}

	if (ui_active && player_menu == MENU_BUYSELL && !SuiKeyboard_IsOpen()) // the shop's own buttons (User_NPCBuySell, cl_npc.qc)
	{
		if (scanx == K_GP_LSHOULDER || scanx == K_GP_RSHOULDER || scanx == K_GP_X || scanx == K_GP_Y)
		{
			if (scanx == K_GP_X)
				shop_pad_all = TRUE;
			else if (scanx == K_GP_Y)
				shop_pad_talk = TRUE;
			else
			{
				deactivate_mouse_cursor(); // back from the pointer to the rows
				shop_pad_flip = TRUE;
			}
			Gamepad_Eat(scanx);
			return TRUE;
		}
	}

	if (ui_active)
	{
		if (scanx == K_GP_LSHOULDER || scanx == K_GP_RSHOULDER)
		{
			Gamepad_CycleScreen(player_menu, (scanx == K_GP_RSHOULDER) ? 1 : -1);
			Gamepad_Eat(scanx);
			return TRUE;
		}
		if (scanx == K_GP_X)
		{
			// the right mouse button: a player's or friend's menu, clear a hotbar slot
			if (!Hotbar_RightClick(player_menu))
				Social_KeyDown(player_menu, K_MOUSE2, "");
			Gamepad_Eat(scanx);
			return TRUE;
		}
	}
	else if (health <= 0)
	{
		if (scanx == K_GP_A) // A respawns as well as attack
		{
			User_DoAttack = TRUE;
			Gamepad_Eat(scanx);
			return TRUE;
		}
	}
	else if (Gamepad_LTHeld())
	{
		if (Gamepad_LayerKey(scanx))
		{
			Gamepad_Eat(scanx);
			return TRUE;
		}
	}
	else if (scanx == K_GP_LTHUMB)
	{
		if (autocvar_tremor_pad_sprint)
		{
			if (getkeybind(scanx) == "+sprint")
			{
				Gamepad_Sprint(!gp_sprint);
				Gamepad_Eat(scanx);
				return TRUE;
			}
		}
	}

	Gamepad_Ate(scanx); // not used: drop any stale record so this key's release still reaches its bind
	return FALSE;
};

// Last thing for IE_KEYDOWN, once nothing else wanted the key. While a menu or the cursor is up,
// controller keys must not reach the world binds. SUI has already seen the key (it was handed over
// before the key switch in CSQC_InputEvent), so the D-pad / A / B still navigate. TRUE = used
float(float scanx, float ui_active, float player_menu) Gamepad_UIKey =
{
	if (!ui_active)
		return FALSE;
	if (!Pad_IsKey(scanx))
		return FALSE;

	// Start (togglemenu) and Back/View (toggle_cursor, so the cursor can be left) keep their binds
	if (scanx == K_GP_MENU)
		return FALSE;
	if (scanx == K_GP_VIEW)
		return FALSE;

	// B backs out. Inside a menu that is already Escape (handled by the caller), with only the cursor up it leaves cursor mode
	if (scanx == K_GP_B)
	{
		if (!player_menu)
			cursor_mode = FALSE;
	}

	Gamepad_Eat(scanx);
	return TRUE;
};

// IE_KEYUP. TRUE = used
float(float scanx) Gamepad_KeyUp =
{
	if (!Pad_IsKey(scanx))
		return FALSE;
	if (scanx == K_GP_LTRIGGER)
		gp_lt_key = FALSE;
	return Gamepad_Ate(scanx);
};

// ---------------------------------------------------------
// Sticks
// ---------------------------------------------------------

// IE_JOYAXIS, after Pad_Track stored the value. TRUE = the engine gets zero instead.
// The engine only ever sees the right stick, and only while it may turn the view (same rules as mouse look)
float(float axis, float lockview) Gamepad_Axis =
{
	if (axis == 0 || axis == 1)
		Gamepad_UpdateDir();

	if (axis != 3 && axis != 4)
		return TRUE;
	if (gp_blocked || gp_menushown || lock_on_active || camorbit_key)
		return TRUE;
	if (lockview > time)
		return TRUE;
	return FALSE;
};

// CSQC_Input_Frame: add the left stick to this movement command
void() Gamepad_InputFrame =
{
	vector v;
	float m;
	float speed;

	if (gp_blocked || gp_menushown)
		return;
	v = Pad_Stick(0, autocvar_tremor_pad_movedz);
	m = vlen(v);
	if (m <= 0)
		return;
	v = v * (1 / m);
	if (!autocvar_tremor_pad_analog)
	{
		// like the keyboard: 8 directions, full speed
		m = 1;
		v = '0 0 0';
		if (gp_dir & 1)
			v_y = -1;
		if (gp_dir & 2)
			v_y = 1;
		if (gp_dir & 4)
			v_x = -1;
		if (gp_dir & 8)
			v_x = 1;
		v = normalize(v);
	}

	speed = 350; // more than any walking speed, the physics caps it
	if (m < 0.97)
	{
		speed = getstatf(STAT_PM_MAXSPEED);
		if (speed <= 0)
			speed = 200;
		speed = speed * (GP_WALK_MIN + (1 - GP_WALK_MIN) * m);
	}
	input_movevalues_x = -v_y * speed;
	input_movevalues_y = v_x * speed;
};

// The player's settings, in the engine's terms
void() Gamepad_ApplySettings =
{
	float yaw = bound(0.1, autocvar_tremor_pad_look, 4);
	float pitch = yaw * 0.5 * bound(0.1, autocvar_tremor_pad_looky, 4);
	float dz = bound(0.02, autocvar_tremor_pad_lookdz, 0.8) * 0.7071; // round dead zone: the engine adds both axes up
	float curve = bound(0.5, autocvar_tremor_pad_curve, 4);
	float inv = autocvar_tremor_pad_inverty ? -1 : 1;

	yaw = rint(yaw * (1 + gp_boost * bound(0, autocvar_tremor_pad_boost, 2)) * 50) / 50;
	if (yaw != gp_set_yaw)
	{
		gp_set_yaw = yaw;
		cvar_set("joyyawsensitivity", ftos(yaw));
	}
	if (pitch != gp_set_pitch)
	{
		gp_set_pitch = pitch;
		cvar_set("joypitchsensitivity", ftos(pitch));
	}
	if (dz != gp_set_dz)
	{
		gp_set_dz = dz;
		cvar_set("joyyawthreshold", ftos(dz));
		cvar_set("joypitchthreshold", ftos(dz));
	}
	if (curve != gp_set_curve)
	{
		gp_set_curve = curve;
		cvar_set("joyexponent", ftos(curve));
	}
	if (inv != gp_set_invert)
	{
		gp_set_invert = inv;
		cvar_set("joyadvaxisu_scale", ftos(inv));
	}
};

void(float dt) Gamepad_LookFrame =
{
	vector v;
	float x;

	if (lock_on_active)
	{
		// flick left / right: the next target on that side
		x = pad_axis[3];
		if (fabs(x) < 0.35)
			gp_flick_ready = TRUE;
		else if (gp_flick_ready && !gp_blocked && !gp_menushown && fabs(x) > 0.7 && fabs(x) > fabs(pad_axis[4]))
		{
			gp_flick_ready = FALSE;
			LockOn_FlickDir = (x > 0) ? 1 : -1; // done from the player's own think (cl_player.qc)
		}
	}
	else
		gp_flick_ready = FALSE;

	if (camorbit_key && !gp_menushown)
	{
		v = Pad_Stick(1, autocvar_tremor_pad_lookdz);
		if (v != '0 0 0')
		{
			v = v * (GP_ORBIT_SPEED * dt);
			if (autocvar_tremor_pad_inverty)
				v_y = -v_y;
			CameraOrbit_Degrees(v_x, v_y * 0.6);
		}
	}

	// holding the stick at the edge speeds up the turn, so slow aiming and turning round both work
	if (fabs(pad_axis[3]) > 0.9)
	{
		if (!gp_turn_since)
			gp_turn_since = cltime;
		if (cltime - gp_turn_since > 0.2)
			gp_boost = min(1, gp_boost + dt * 3);
	}
	else
	{
		gp_turn_since = 0;
		gp_boost = max(0, gp_boost - dt * 10);
	}
};

// ---------------------------------------------------------
// Every frame (CSQC_UpdateView, before anything else looks at the input)
// ---------------------------------------------------------

void(float health, float atbonfire, float player_menu, float menushown) Gamepad_Frame =
{
	float dt = clframetime;

	if (dt < 0 || dt > 0.1)
		dt = 0.05;

	if (gp_menushown && !menushown)
		gp_rum_sent_low = -1; // the menu's rumble test may have left something: send ours again
	gp_menushown = menushown;
	pad_ui = (player_menu > 0 || cursor_mode);
	if (menushown)
		pad_ui = FALSE; // the main menu is on top and has its own copy of all this
	Pad_ShareUse();
	if (pad_ui)
		sui_set_default_kb_focus(""); // screens that care set their own while they draw
	gp_blocked = (pad_ui || atbonfire || health <= 0 || SuiKeyboard_IsOpen());

	Gamepad_UpdateDir();
	if (pad_ui && pad_active)
	{
		cursor_pos_x = _cursor_position_x; // for code that asks for the mouse (player menu, chat box)
		cursor_pos_y = _cursor_position_y;
	}

	// a toggled sprint ends when you stop
	if (pad_axis[0] * pad_axis[0] + pad_axis[1] * pad_axis[1] > autocvar_tremor_pad_movedz * autocvar_tremor_pad_movedz)
		gp_stick_rest = 0;
	else if (!gp_stick_rest)
		gp_stick_rest = cltime;
	if (gp_sprint)
	{
		if (gp_blocked || !pad_active)
			Gamepad_Sprint(FALSE);
		else if (gp_stick_rest)
		{
			if (cltime - gp_stick_rest > GP_SPRINT_DROP)
				Gamepad_Sprint(FALSE);
		}
	}

	if (pad_ui || health <= 0 || menushown)
		gp_lt_key = FALSE;
	if (gp_blocked || menushown || !pad_active)
		gp_lt_since = 0;
	else if (!Gamepad_LTHeld())
		gp_lt_since = 0;
	else if (!gp_lt_since)
		gp_lt_since = cltime;

	Gamepad_LookFrame(dt);
	Gamepad_ApplySettings();
	Gamepad_RumbleFrame(dt);

	// Unplugged / batteries empty?
	if (pad_active && cltime > gp_check_next)
	{
		gp_check_next = cltime + 1;
		if (checkbuiltin(gp_getlayout))
		{
			// only when the engine said it was there before: some builds can't tell
			if (gp_getlayout(pad_devid))
				gp_present = TRUE;
			else if (gp_present)
			{
				gp_present = FALSE;
				pad_active = FALSE;
				gp_lost_until = cltime + 4;
				Gamepad_Reset();
			}
		}
	}

	// The first time ever: show what LT does without being asked
	if (pad_active && !gp_blocked && player_menu == MENU_OFF && !cvar("tremor_pad_helped"))
	{
		localcmd("seta tremor_pad_helped 1\n");
		cvar_set("tremor_pad_helped", "1");
		gp_help_until = cltime + 9;
	}
};

// ---------------------------------------------------------
// On-screen help
// ---------------------------------------------------------

// TRUE while LT is down: the hotbar lights up slots 5-10 (cl_hotbar.qc)
float() Gamepad_LayerShown =
{
	return (gp_lt_since > 0);
};

void(float x, float y, float key, string text) Gamepad_HelpRow =
{
	Pad_Icon([x, y], UI(15), key, 1);
	drawstring([x + UI(19) + 1, y + UI(3) + 1], text, [UI(9), UI(9)], '0 0 0', 1, 0);
	drawstring([x + UI(19), y + UI(3)], text, [UI(9), UI(9)], '0.9 0.92 0.96', 1, 0);
};

// Regular play, after the hotbar (Player_Screen, cl_player.qc)
void() Gamepad_DrawHUD =
{
	float show = FALSE;
	vector sz;
	vector p;
	string msg;

	if (cltime < gp_lost_until)
	{
		msg = "Controller disconnected";
		sz = [UI(12), UI(12)];
		p = [(g_width - stringwidth(msg, FALSE, sz)) * 0.5, g_height * 0.16];
		drawstring(p + '1 1 0', msg, sz, '0 0 0', 1, 0);
		drawstring(p, msg, sz, '1 0.55 0.4', 1, 0);
	}

	if (!Pad_Icons())
		return;
	if (gp_lt_since > 0)
	{
		if (cltime - gp_lt_since > GP_HELP_TIME)
			show = TRUE;
	}
	if (cltime < gp_help_until)
		show = TRUE;
	if (!show)
		return;

	// two columns above the hotbar
	sz = [UI(216), UI(92)];
	p = [(g_width - sz_x) * 0.5, Hotbar_TextBaseline() - sz_y - UI(12)];
	drawfill(p, sz, MENU_BG_DARK, 0.8, 0);
	Hotbar_Box(p, sz, '0.77 0.63 0.33', 0.7);
	Pad_Icon(p + [UI(8), UI(5)], UI(16), K_GP_LTRIGGER, 1);
	drawstring(p + [UI(29), UI(9)], "Hold for more", [UI(9), UI(9)], '1 0.85 0.4', 1, 0);
	Gamepad_HelpRow(p_x + UI(8), p_y + UI(25), K_GP_A, "Inventory");
	Gamepad_HelpRow(p_x + UI(8), p_y + UI(41), K_GP_B, "Character");
	Gamepad_HelpRow(p_x + UI(8), p_y + UI(57), K_GP_X, "Magic");
	Gamepad_HelpRow(p_x + UI(8), p_y + UI(73), K_GP_Y, "Quest Log");
	Gamepad_HelpRow(p_x + UI(112), p_y + UI(25), K_GP_LTHUMB, "Sneak");
	Gamepad_HelpRow(p_x + UI(112), p_y + UI(41), K_GP_MENU, "Social");
	Gamepad_HelpRow(p_x + UI(112), p_y + UI(57), K_GP_VIEW, "Chat");
	Pad_Icon([p_x + UI(112), p_y + UI(73)], UI(15), K_GP_DPAD_UP, 1);
	Pad_Icon([p_x + UI(128), p_y + UI(73)], UI(15), K_GP_LSHOULDER, 1);
	Pad_Icon([p_x + UI(144), p_y + UI(73)], UI(15), K_GP_RSHOULDER, 1);
	drawstring([p_x + UI(163), p_y + UI(76)], "Hotbar", [UI(9), UI(9)], '0.9 0.92 0.96', 1, 0);
};

// Menus: what the buttons do here, along the bottom edge (Player_Screen, last)
void(float player_menu) Gamepad_DrawMenuHints =
{
	float i;
	float own = FALSE;

	if (!pad_ui || SuiKeyboard_IsOpen() || !Pad_Icons())
		return;
	for (i = 0; i < GP_SCREENS; i++)
	{
		if (Gamepad_ScreenMenu(i) == player_menu)
			own = TRUE;
	}
	if (player_menu == MENU_BUYSELL)
	{
		Pad_Hint(K_GP_A, 0, (shop_nav && shop_nav_id != "") ? (shop_nav_side ? "Buy" : "Sell") : "Select");
		if (!shop_nav_side)
			Pad_Hint(K_GP_X, 0, "Sell all");
		Pad_Hint(K_GP_LSHOULDER, K_GP_RSHOULDER, "Bags / wares");
		Pad_Hint(K_GP_Y, 0, "Dialogue");
	}
	else
		Pad_Hint(K_GP_A, 0, "Select");
	if (player_menu != MENU_LOGIN && player_menu != MENU_CHARSELECT)
		Pad_Hint(K_GP_B, 0, player_menu ? "Close" : "Cursor off");
	if (own)
		Pad_Hint(K_GP_LSHOULDER, K_GP_RSHOULDER, "Screens");
	if (player_menu == MENU_INVENTORY || player_menu == MENU_MAGIC)
		Pad_Hint(K_GP_X, 0, "Clear slot");
	else if (player_menu == MENU_SOCIAL || player_menu == MENU_OFF)
		Pad_Hint(K_GP_X, 0, "Player menu");
	if (player_menu > MENU_LOGIN && player_menu != MENU_CHARSELECT)
		Pad_Hint(K_GP_LTRIGGER, K_GP_RTRIGGER, "Scroll");
	Pad_Hint(K_GP_RTHUMB_UP, 0, "Pointer");
	Pad_DrawHints(g_width * 0.5, UI(3), UI(13), 1);
};
