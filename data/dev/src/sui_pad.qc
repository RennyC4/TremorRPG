// Shared controller layer: compiled into csprogs.dat and menu.dat, right after sui_keyboard.qc.
//
//   - which device was used last (pad_active), and the raw stick / trigger values
//   - menu navigation: D-pad and left stick with auto-repeat, a pointer on the right stick, scrolling on LT / RT
//   - the highlight round the selected element, and the button pictures (textures/pad, dev/tools/padicons.py)
//
// The gameplay half (movement, look, rumble, the LT layer ...) is client/cl_gamepad.qc.
//
// Sticks are read from IE_JOYAXIS only. The engine also turns them into K_GP_LTHUMB_UP .. K_GP_RTHUMB_RIGHT key
// presses, but its Windows XInput code has up and down the wrong way round there (in_win.c; the axes are right),
// so those keys are swallowed by both input handlers and never used.
//
// No client-only globals here (this is menu.dat too). "&&" and "||" don't short-circuit in this project.

// Settings (Settings > Controller in menus/m_menu.qc, saved with seta; defaults also in default.cfg)
var float autocvar_tremor_pad_look = 1;		// look speed, 1 = 360 degrees a second at full tilt
var float autocvar_tremor_pad_looky = 1;	// up / down on top of that, 1 = half as fast as left / right
var float autocvar_tremor_pad_inverty = 0;	// stick up looks down
var float autocvar_tremor_pad_curve = 1.5;	// look response, 1 = straight, more = finer near the centre
var float autocvar_tremor_pad_boost = 0.4;	// extra turn speed after holding the stick at the edge for a moment
var float autocvar_tremor_pad_lookdz = 0.2;	// dead zones, 0 .. 1
var float autocvar_tremor_pad_movedz = 0.2;
var float autocvar_tremor_pad_analog = 1;	// a light tilt walks, 0 = always full speed in 8 directions
var float autocvar_tremor_pad_sprint = 1;	// 1 = click L3 to sprint until you stop, 0 = hold it
var float autocvar_tremor_pad_rumble = 0.8;	// 0 .. 1
var float autocvar_tremor_pad_icons = 1;	// button pictures: 0 never, 1 while the controller is used, 2 always

#ifdef MENU
#define PAD_NOW time
#else
#define PAD_NOW cltime
#endif

const float PAD_FULL_TILT = 0.95;	// worn sticks don't reach 1
const float PAD_REPEAT_DELAY = 0.36;
const float PAD_REPEAT = 0.085;

// float pad_active (declared in sui_sys.qc): the controller was used last, not the keyboard / mouse
float pad_devid;	// which one, the engine's device id
float pad_seen;		// one has been used since the game started
float pad_axis[6];	// 0/1 left stick, 2 LT, 3/4 right stick, 5 RT. Sticks -1..1, right and DOWN are positive
float pad_ui;		// a menu or the cursor is up (set by the caller before sui_begin)

float pad_ui_was;
float pad_w;
float pad_h;
float pad_last;		// PAD_NOW at the last frame
float pad_mouse_dist;	// how far the mouse moved since the controller was last used
vector pad_mouse_pos;
float pad_nav_key;	// D-pad key held
float pad_nav_stick;	// left stick held that way, as the same D-pad key code
float pad_nav_next;	// next repeat
float pad_nav_fresh;	// pressed since the last frame: the repeat delay starts now (a slow frame isn't a long press)
float pad_scroll_next;
float pad_scroll_block;	// triggers held since before the menu opened don't scroll

// ---------------------------------------------------------
// Input
// ---------------------------------------------------------

// K_GP_DPAD_UP (816) .. K_GP_RTHUMB_RIGHT (839): every controller key
float(float scanx) Pad_IsKey =
{
	return (scanx >= K_GP_DPAD_UP && scanx <= K_GP_RTHUMB_RIGHT);
};

// The digital copies of the sticks, see the top of the file
float(float scanx) Pad_IsThumbDir =
{
	return (scanx >= K_GP_LTHUMB_UP && scanx <= K_GP_RTHUMB_RIGHT);
};

float(float scanx) Pad_IsDpad =
{
	return (scanx >= K_GP_DPAD_UP && scanx <= K_GP_DPAD_RIGHT);
};

void() Pad_ClearAxes =
{
	float i;
	for (i = 0; i < 6; i++)
		pad_axis[i] = 0;
	pad_nav_key = 0;
	pad_nav_stick = 0;
};

// Every input event goes through here first. TRUE = the player did something with the controller
// (stick axes arrive every frame, also at rest)
float(float evtype, float scanx, float value, float devid) Pad_Track =
{
	float d;

	if (evtype == IE_JOYAXIS)
	{
		if (scanx < 0 || scanx > 5)
			return FALSE;
		if (devid != pad_devid)
		{
			if (fabs(value) < 0.5)
				return FALSE; // another controller, at rest
			Pad_ClearAxes();
			pad_devid = devid;
		}
		pad_axis[scanx] = value;
		if (fabs(value) < 0.5)
			return (fabs(value) > 0.3 && pad_active); // a light tilt keeps it in use, but drift can't take over
		pad_active = TRUE;
		pad_seen = TRUE;
		pad_mouse_dist = 0;
		return TRUE;
	}

	if (evtype == IE_KEYDOWN)
	{
		if (Pad_IsKey(scanx))
		{
			if (devid != pad_devid)
			{
				Pad_ClearAxes();
				pad_devid = devid;
			}
			pad_active = TRUE;
			pad_seen = TRUE;
			pad_mouse_dist = 0;
			if (Pad_IsDpad(scanx))
			{
				pad_nav_key = scanx;
				pad_nav_fresh = TRUE;
			}
			return TRUE;
		}
		if (pad_active && pad_ui && scanx >= K_MOUSE1 && scanx <= K_MOUSE5)
		{
			// a click counts where the mouse is, not where the controller's selection was
			activate_mouse_cursor();
			_sui_mouse_move(pad_mouse_pos, TRUE);
		}
		pad_active = FALSE;
		return FALSE;
	}

	if (evtype == IE_KEYUP)
	{
		if (scanx == pad_nav_key)
			pad_nav_key = 0;
		return FALSE;
	}

	// A nudge of the desk isn't "using the mouse"
	d = 0;
	if (evtype == IE_MOUSEDELTA)
		d = fabs(scanx) + fabs(value);
	else if (evtype == IE_MOUSEABS)
	{
		if (pad_mouse_pos != '0 0 0')
			d = vlen([scanx, value, 0] - pad_mouse_pos);
		pad_mouse_pos = [scanx, value, 0];
	}
	if (d > 0 && pad_active)
	{
		pad_mouse_dist += d;
		if (pad_mouse_dist > 16)
			pad_active = FALSE;
	}
	return FALSE;
};

// Every map change starts csprogs afresh, and the main menu is a program of its own. tremor_pad_used (not saved)
// tells the next one that the controller is in use, so its pictures are there from the first frame. Call every frame.
float pad_used_known;
float pad_used_sent;
void() Pad_ShareUse =
{
	if (!pad_used_known)
	{
		pad_used_known = TRUE;
		if (cvar("tremor_pad_used"))
		{
			pad_active = TRUE;
			pad_seen = TRUE;
			pad_used_sent = TRUE;
		}
	}
	if (pad_active != pad_used_sent)
	{
		pad_used_sent = pad_active;
		localcmd(pad_active ? "set tremor_pad_used 1\n" : "set tremor_pad_used 0\n");
	}
};

// Stick without its dead zone: length 0 .. 1, y positive is DOWN. which: 0 left, 1 right
vector(float which, float dz) Pad_Stick =
{
	vector v = [pad_axis[which * 3], pad_axis[which * 3 + 1], 0];
	float m = vlen(v);
	float k;

	dz = bound(0.02, dz, 0.8);
	if (m <= dz)
		return '0 0 0';
	k = (m - dz) / (PAD_FULL_TILT - dz);
	if (k > 1)
		k = 1;
	return v * (k / m);
};

// ---------------------------------------------------------
// Menus
// ---------------------------------------------------------

// One step of the menu focus / the on-screen keyboard
void(float dir) Pad_NavPulse =
{
	if (_sui_binding_command != "")
		return;
	if (SuiKeyboard_IsOpen())
	{
		SuiKeyboard_InputEvent(IE_KEYDOWN, dir, 0, pad_devid);
		if (pad_nav_key != dir)
			SuiKeyboard_AteKey(dir); // from the stick: there is no key release to swallow later
		return;
	}
	_sui_add_input(0, dir);
};

void() Pad_NavFrame =
{
	float x = pad_axis[0];
	float y = pad_axis[1];
	float dir = 0;
	float held;

	// Left stick as a D-pad. It has to come most of the way back before the same direction counts again
	if (max(fabs(x), fabs(y)) > (pad_nav_stick ? 0.4 : 0.6))
	{
		if (fabs(x) > fabs(y))
			dir = (x > 0) ? K_GP_DPAD_RIGHT : K_GP_DPAD_LEFT;
		else
			dir = (y > 0) ? K_GP_DPAD_DOWN : K_GP_DPAD_UP;
	}
	if (dir != pad_nav_stick)
	{
		pad_nav_stick = dir;
		if (dir)
		{
			Pad_NavPulse(dir);
			pad_nav_next = PAD_NOW + PAD_REPEAT_DELAY;
		}
	}

	if (pad_nav_fresh)
	{
		pad_nav_fresh = FALSE;
		pad_nav_next = PAD_NOW + PAD_REPEAT_DELAY;
	}
	held = pad_nav_key ? pad_nav_key : pad_nav_stick;
	if (held && PAD_NOW >= pad_nav_next)
	{
		pad_nav_next = PAD_NOW + PAD_REPEAT;
		Pad_NavPulse(held);
	}
};

// The right stick moves a pointer, for everything the D-pad can't reach and for dragging (hold A)
void(float dt) Pad_PointerFrame =
{
	vector v = Pad_Stick(1, 0.2);
	vector pos;
	float m = vlen(v);

	if (m <= 0)
		return;
	if (!_cursor_is_mouse_active)
		activate_mouse_cursor();
	v = v * (pow(m, 0.8) * pad_h * 1.15 * dt); // about a screen height a second at full tilt
	if (_hover_action_count > 0 && !_holding_click)
		v = v * 0.65; // a little sticky on things you can click
	pos = _cursor_position + v;
	pos_x = bound(1, pos_x, pad_w - 2);
	pos_y = bound(1, pos_y, pad_h - 2);
	_sui_mouse_move(pos, TRUE);
};

void() Pad_ScrollFrame =
{
	float dir = 0;

	if (pad_axis[5] > 0.35)
		dir = K_MWHEELDOWN;
	else if (pad_axis[2] > 0.35)
		dir = K_MWHEELUP;
	else
		pad_scroll_block = FALSE;

	if (!dir || pad_scroll_block || PAD_NOW < pad_scroll_next)
		return;
	pad_scroll_next = PAD_NOW + 0.08;
	if (!_cursor_is_mouse_active)
		activate_mouse_cursor(); // leave the selection where it is on screen while the list moves under it
	_sui_add_input(0, dir);
};

// From sui_begin, before anything draws
void(float width, float height) Pad_BeginFrame =
{
	float dt = PAD_NOW - pad_last;

	pad_last = PAD_NOW;
	pad_w = width;
	pad_h = height;
	if (dt < 0 || dt > 0.1)
		dt = 0.05;

	if (pad_ui != pad_ui_was)
	{
		pad_ui_was = pad_ui;
		pad_nav_stick = 0;
		pad_nav_key = 0;
		pad_scroll_block = TRUE;
		pad_nav_next = PAD_NOW + PAD_REPEAT_DELAY;
		if (pad_ui && pad_active)
		{
			// opened with the controller: start on the screen's first element
			deactivate_mouse_cursor();
			_hover_action_count = 0;
		}
	}
	if (!pad_ui || !pad_active)
		return;

	Pad_NavFrame();
	if (SuiKeyboard_IsOpen())
		return;
	Pad_PointerFrame(dt);
	Pad_ScrollFrame();
};

// ---------------------------------------------------------
// Pictures
// ---------------------------------------------------------

// Show controller buttons instead of keys?
float() Pad_Icons =
{
	if (autocvar_tremor_pad_icons >= 2)
		return TRUE;
	return (autocvar_tremor_pad_icons == 1 && pad_active);
};

string(float scanx) Pad_IconName =
{
	switch (scanx)
	{
	case K_GP_A: return "textures/pad/a.png";
	case K_GP_B: return "textures/pad/b.png";
	case K_GP_X: return "textures/pad/x.png";
	case K_GP_Y: return "textures/pad/y.png";
	case K_GP_LSHOULDER: return "textures/pad/lb.png";
	case K_GP_RSHOULDER: return "textures/pad/rb.png";
	case K_GP_LTRIGGER: return "textures/pad/lt.png";
	case K_GP_RTRIGGER: return "textures/pad/rt.png";
	case K_GP_DPAD_UP: return "textures/pad/dup.png";
	case K_GP_DPAD_DOWN: return "textures/pad/ddown.png";
	case K_GP_DPAD_LEFT: return "textures/pad/dleft.png";
	case K_GP_DPAD_RIGHT: return "textures/pad/dright.png";
	case K_GP_LTHUMB: return "textures/pad/l3.png";
	case K_GP_RTHUMB: return "textures/pad/r3.png";
	case K_GP_MENU: return "textures/pad/menu.png";
	case K_GP_VIEW: return "textures/pad/view.png";
	case K_GP_LTHUMB_UP: return "textures/pad/ls.png"; // the sticks themselves
	case K_GP_RTHUMB_UP: return "textures/pad/rs.png";
	}
	return "";
};

void() Pad_Precache =
{
	float k;
	for (k = K_GP_DPAD_UP; k <= K_GP_RTHUMB_UP; k++)
	{
		if (Pad_IconName(k) != "")
			precache_pic(Pad_IconName(k));
	}
	precache_pic("textures/pad/pointer.png");
	precache_pic("textures/pad/none.png");
};

// Square, h high. Raw screen coordinates
void(vector pos, float h, float scanx, float alpha) Pad_Icon =
{
	string img = Pad_IconName(scanx);
	if (img != "")
		drawpic(pos, img, [h, h], '1 1 1', alpha, 0);
};

// The controller button a command is bound to, 0 = none
float(string command) Pad_KeyFor =
{
	float k;
	for (k = K_GP_DPAD_UP; k <= K_GP_RTRIGGER; k++)
	{
		if (getkeybind(k) == command)
			return k;
	}
	return 0;
};

// What the engine should draw at the mouse position. The controller has its own pointer (Pad_EndFrame)
string() Pad_CursorImage =
{
	return pad_active ? "textures/pad/none.png" : "gfx/xhair";
};

// A row of "picture text" hints, centred on x
const float PAD_HINT_MAX = 8;
float pad_hint_key[PAD_HINT_MAX];
float pad_hint_key2[PAD_HINT_MAX];
string pad_hint_text[PAD_HINT_MAX];
float pad_hint_count;

void(float key, float key2, string text) Pad_Hint =
{
	if (pad_hint_count >= PAD_HINT_MAX)
		return;
	pad_hint_key[pad_hint_count] = key;
	pad_hint_key2[pad_hint_count] = key2;
	pad_hint_text[pad_hint_count] = text;
	pad_hint_count++;
};

void(float x, float y, float h, float alpha) Pad_DrawHints =
{
	float i;
	float total = 0;
	float gap = h * 0.7;
	vector ts = [h * 0.62, h * 0.62];

	for (i = 0; i < pad_hint_count; i++)
		total += h * (pad_hint_key2[i] ? 2 : 1) + h * 0.2 + stringwidth(pad_hint_text[i], TRUE, ts) + gap;
	total -= gap;
	x -= total * 0.5;
	if (pad_hint_count > 0)
		drawfill([x - h * 0.5, y - h * 0.12], [total + h, h * 1.24], '0.01 0.03 0.06', 0.55 * alpha, 0);
	for (i = 0; i < pad_hint_count; i++)
	{
		Pad_Icon([x, y], h, pad_hint_key[i], alpha);
		x += h;
		if (pad_hint_key2[i])
		{
			Pad_Icon([x, y], h, pad_hint_key2[i], alpha);
			x += h;
		}
		x += h * 0.2;
		drawstring([x + 1, y + h * 0.2 + 1], pad_hint_text[i], ts, '0 0 0', alpha, 0);
		drawstring([x, y + h * 0.2], pad_hint_text[i], ts, '0.9 0.92 0.96', alpha, 0);
		x += stringwidth(pad_hint_text[i], TRUE, ts) + gap;
	}
	pad_hint_count = 0;
};

// From sui_end, after everything drew: the selection outline or the pointer
void() Pad_EndFrame =
{
	float i;
	float hit;
	vector p;
	vector s;
	float a;

	if (!pad_ui || !pad_active)
		return;
	if (SuiKeyboard_IsOpen())
		return;

	if (_cursor_is_mouse_active)
	{
		a = max(12, pad_h * 0.034);
		drawpic(_cursor_position - [a * 0.06, a * 0.05], "textures/pad/pointer.png", [a, a], '1 1 1', 1, 0);
		return;
	}

	if (_hover_action_count <= 0)
		return;
	hit = -1;
	for (i = min(MAX_ACTION_ELEMENTS, _action_elements_index) - 1; i >= 0; i--)
	{
		if (_action_elements[i].id == _hover_actions[0])
		{
			hit = i;
			break;
		}
	}
	if (hit < 0)
		return;
	p = _action_elements[hit].pos - '1 1 0';
	s = _action_elements[hit].size + '2 2 0';
	if (s_x <= 2 || s_y <= 2 || s_x > pad_w * 0.7)
		return;
	a = 0.75 + 0.25 * sin(PAD_NOW * 5);
	drawfill(p, [s_x, 1], '1 0.8 0.35', a, 0);
	drawfill([p_x, p_y + s_y - 1], [s_x, 1], '1 0.8 0.35', a, 0);
	drawfill([p_x, p_y + 1], [1, s_y - 2], '1 0.8 0.35', a, 0);
	drawfill([p_x + s_x - 1, p_y + 1], [1, s_y - 2], '1 0.8 0.35', a, 0);
	drawfill(p, s, '1 0.8 0.35', 0.07, 0);
};
