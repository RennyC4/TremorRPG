// cl_gamepad.qc - controller support (XInput / game controllers)
//
// Most of controller support is configuration: data/tremor-gamepad.cfg binds the buttons, and turns
// the left stick into +forward/+back/+moveleft/+moveright through the engine's gp_lthumb_* keys.
// That is deliberate: jump and dodge pick their direction from those key binds (button_up/down/
// left/right, cl_main.qc), which an analog stick would never set, so every jump would be a step dodge.
//
// This file is the part a config cannot do:
//   - the LT layer: hold the left trigger for hotbar slots 5-10, the menu shortcuts and chat
//   - keeping controller keys away from the world binds while a menu / the cursor is up. SUI already
//     navigates with the D-pad, A (confirm) and B (back) - without this, D-pad Up in the inventory
//     would also fire hotbar slot 1
//   - the right stick: the same restrictions as mouse look (lock-on, bonfire, dead, locked view),
//     and orbiting the camera while the camera key is held
//   - pad text entry: A on a text field / LT+Back opens the shared on-screen keyboard (sui_keyboard.qc)
//
// Hooks: CSQC_InputEvent (cl_main.qc). Key codes are the QC ones (K_GP_*, cl_defs.qc), not the engine's.

const float GP_ORBIT_SPEED = 120;	// camera orbit, degrees per second at full right stick
const float GP_ORBIT_DEADZONE = 0.19;	// matches the engine's joyyawthreshold / joypitchthreshold default
const float GP_EAT_MAX = 8;

var float autocvar_tremor_gamepad_inverty = 0; // settings: invert left-stick Y (movement)
float gp_lt_held;	// left trigger held: the hotbar 5-10 / menu shortcut layer is active
float gp_eat[8];	// pad keys whose press we consumed. Their release is consumed too, so a bind's -command
			// (e.g. -t_jump) is never sent without its +command, or the other way round

// FTE's Windows XInput path generates the digital thumb-direction keys with Y inverted
// (in_win.c: sThumbLY is positive UP, but LY < -16364 sets the LEFT_THUMB_UP bit; same for
// the right stick). The analog axes are correct, and SDL (Linux) is correct, so only the
// digital keys on Windows need swapping. tremor_gamepad_inverty flips it back for players
// who prefer inverted movement. A player who already worked around it by swapping the
// gp_lthumb_up/down binds themselves is detected and left alone (no double inversion).
string gp_thumb_held[4]; // manual +command held per remapped thumb key: L up/down, R up/down.
			// Separate slots are essential: the right stick's digital up/down keys fire
			// while pitching the camera, and sharing a slot with the left stick made
			// their release send -forward/-back, halting held movement until the
			// left stick was released and pressed again.

float() Gamepad_SwapY =
{
	float swap;
	swap = (cvar_string("sys_platform") == "Win");
	if (autocvar_tremor_gamepad_inverty)
		swap = !swap;
	if (getkeybind(K_GP_LTHUMB_UP) == "+back")
	{
		if (getkeybind(K_GP_LTHUMB_DOWN) == "+forward")
			swap = FALSE; // binds already swapped by hand
	}
	return swap;
};

float(float scanx) Gamepad_RemapY =
{
	if (!Gamepad_SwapY())
		return scanx;
	if (scanx == K_GP_LTHUMB_UP)
		return K_GP_LTHUMB_DOWN;
	if (scanx == K_GP_LTHUMB_DOWN)
		return K_GP_LTHUMB_UP;
	if (scanx == K_GP_RTHUMB_UP)
		return K_GP_RTHUMB_DOWN;
	if (scanx == K_GP_RTHUMB_DOWN)
		return K_GP_RTHUMB_UP;
	return scanx;
};

// Execute/release the bind of a remapped thumb key ourselves (returning FALSE would run
// the engine bind of the ORIGINAL, inverted key). +commands typed via localcmd are the
// engine's continuous-down form; the matching -command clears them.
float(float scanx) Gamepad_ThumbSlot =
{
	if (scanx == K_GP_LTHUMB_UP)
		return 0;
	if (scanx == K_GP_LTHUMB_DOWN)
		return 1;
	if (scanx == K_GP_RTHUMB_UP)
		return 2;
	if (scanx == K_GP_RTHUMB_DOWN)
		return 3;
	return -1;
};

void(float scanx) Gamepad_ThumbUp =
{
	float slot;
	string bind;
	slot = Gamepad_ThumbSlot(scanx);
	if (slot < 0)
		return;
	bind = gp_thumb_held[slot];
	if (bind == "")
		return; // this key never pressed anything (e.g. unbound right-stick pitch):
			// its release must not cancel another key's held movement
	gp_thumb_held[slot] = "";
	if (substring(bind, 0, 1) == "+")
		localcmd(strcat("-", substring(bind, 1, strlen(bind) - 1), "\n"));
};

void(float scanx, string bind) Gamepad_ThumbDown =
{
	float slot;
	slot = Gamepad_ThumbSlot(scanx);
	if (slot < 0)
		return;
	if (gp_thumb_held[slot] == bind)
		return; // repeat keydown for a key already held
	Gamepad_ThumbUp(scanx); // bind changed while held: release the old +command first
	gp_thumb_held[slot] = bind;
	localcmd(strcat(bind, "\n"));
};

// K_GP_DPAD_UP (816) .. K_GP_RTHUMB_RIGHT (839): every controller button, including the stick directions
float(float scanx) Gamepad_IsKey =
{
	if (scanx >= K_GP_DPAD_UP)
	{
		if (scanx <= K_GP_RTHUMB_RIGHT)
			return TRUE;
	}
	return FALSE;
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
	gp_eat[0] = scanx; // table full (not possible with one pad): drop the oldest
};

// Was this key's press consumed? Forgets it either way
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

// Focus lost etc: forget held state so a lost release can't leave the layer stuck on
void() Gamepad_Reset =
{
	float i;
	gp_lt_held = FALSE;
	for (i = 0; i < GP_EAT_MAX; i++)
		gp_eat[i] = 0;
	Gamepad_ThumbUp(K_GP_LTHUMB_UP); // focus lost: never leave manual movement held
	Gamepad_ThumbUp(K_GP_LTHUMB_DOWN);
	Gamepad_ThumbUp(K_GP_RTHUMB_UP);
	Gamepad_ThumbUp(K_GP_RTHUMB_DOWN);
};

// LT layer: what each button does while the left trigger is held. These mirror the keyboard
// shortcuts (hotbar 5-10, and i / c / m / l / o in cl_main.qc CSQC_ConsoleCommand). TRUE = used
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
	case K_GP_LTHUMB: // LT+L3: crouch (L3 alone is sprint now)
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

// First thing for every IE_KEYDOWN. TRUE = consumed, the engine will not run the bind.
float(float scanx, float ui_active) Gamepad_KeyDown =
{
	if (!Gamepad_IsKey(scanx))
		return FALSE;

	// LT is a pure modifier and can't be bound to anything else
	if (scanx == K_GP_LTRIGGER)
	{
		gp_lt_held = TRUE;
		Gamepad_Eat(scanx);
		return TRUE;
	}

	// The layer is a gameplay thing: menus use the same buttons for navigation
	if (gp_lt_held)
	{
		if (!ui_active)
		{
			if (Gamepad_LayerKey(scanx))
			{
				Gamepad_Eat(scanx);
				return TRUE;
			}
		}
	}

	Gamepad_Ate(scanx); // not consumed: drop any stale record so this key's release still reaches its bind
	return FALSE;
};

// Last thing for IE_KEYDOWN, once nothing else wanted the key. While a menu or the cursor is up,
// controller keys must not reach the world binds. SUI has already seen the key (it was handed over
// before the key switch in CSQC_InputEvent), so the D-pad / A / B still navigate. TRUE = consumed
float(float scanx, float ui_active, float player_menu) Gamepad_UIKey =
{
	if (!ui_active)
		return FALSE;
	if (!Gamepad_IsKey(scanx))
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

// IE_KEYUP. TRUE = consumed
float(float scanx) Gamepad_KeyUp =
{
	if (!Gamepad_IsKey(scanx))
		return FALSE;
	if (scanx == K_GP_LTRIGGER)
		gp_lt_held = FALSE;
	return Gamepad_Ate(scanx);
};

// IE_JOYAXIS. axis: 0/1 left stick X/Y, 2 left trigger, 3/4 right stick X/Y, 5 right trigger.
// value is -1..1 (triggers 0..1); stick Y is positive DOWN. Returning TRUE zeroes the axis for the engine.
float(float axis, float value, float ui_active, float player_menu, float atbonfire, float health, float lockview) Gamepad_Axis =
{
	float v;
	float dt;

	// On-screen keyboard open: sticks neither move nor look
	if (SuiKeyboard_IsOpen())
		return TRUE;

	// Left stick: movement comes from the gp_lthumb_* binds, and the config blanks joyadvaxisx/y.
	// If someone restores analog movement anyway, keep it from walking the player around in menus.
	if (axis == 0 || axis == 1)
	{
		if (ui_active || atbonfire || player_menu > 0)
			return TRUE;
		return FALSE;
	}

	// Right stick: look. Same rules as mouse look (IE_MOUSEDELTA in cl_main.qc)
	if (axis == 3 || axis == 4)
	{
		if (ui_active)
			return TRUE;
		if (lockview > time || health <= 0 || lock_on_active || atbonfire)
			return TRUE;

		// Camera key held: the stick orbits the camera instead of turning the player (cl_camera.qc)
		if (camorbit_key)
		{
			v = value;
			if (fabs(v) < GP_ORBIT_DEADZONE)
				v = 0;
			dt = clframetime;
			if (dt <= 0 || dt > 0.1)
				dt = 0.02;
			if (axis == 3)
				CameraOrbit_Degrees(v * GP_ORBIT_SPEED * dt, 0);
			else
				CameraOrbit_Degrees(0, v * GP_ORBIT_SPEED * dt);
			return TRUE;
		}
	}

	return FALSE;
};
