// ca_ui.qc - CSAddon immediate-mode UI widgets (Phase 1 shell)
//
// Tremor navy/gold theme: constants copied from client/cl_sui.qc (that file is
// included AFTER the csaddon files, and my_button/SUI leak alignment + input
// state, so the editor draws with raw drawfill/drawrawstring only).
// Gold is the HUD gold '1 0.84 0' (cl_hud.qc admin name / frame border).
//
// Model: widgets are drawn every frame from the overlay. Input events only
// record state here (click position, wheel, held, search typing); the next
// drawn frame's widgets consume it. Panels register their rects while drawn;
// wrap_InputEvent checks ca_over_panel() FIRST so a click on a panel can
// never fall through to placement/sculpt/selection in the world.
//
// Include order: after csfixups.qc (curmousepos/mousedown/shiftdown, MODE_*),
// before the editor_*.qc files. vidsize is (re)declared here; csaddon.qc
// owns the initialised definition.

vector vidsize;

//--- theme (copied from cl_sui.qc) ---
vector CA_BG            = '0.04 0.10 0.14'; // deep ocean navy (MENU_BG)
vector CA_BG_DARK       = '0.01 0.04 0.08'; // near-black abyss blue (MENU_BG_DARK)
vector CA_BORDER        = '0.12 0.35 0.60'; // subdued royal blue edge (MENU_BORDER)
vector CA_BUTTON        = '0.06 0.14 0.20'; // dark steel-blue panels (MENU_BUTTON)
vector CA_BUTTON_BORDER = '0.18 0.50 0.85'; // controlled glow blue (MENU_BUTTON_BORDER)
vector CA_TEXT_1        = '0.85 0.90 0.98'; // soft cool white-blue (MENU_TEXT_1)
vector CA_TEXT_2        = '0.55 0.65 0.78'; // muted secondary blue-gray (MENU_TEXT_2)
vector CA_HIGHLIGHT     = '0.20 0.55 0.90'; // focused deep azure glow (MENU_HIGHLIGHT)
vector CA_DARKEN        = '0.02 0.06 0.10'; // overlay shadow tint (MENU_DARKEN)
//semantic colours: gold = active, green = ok, amber = warning, red = destructive only
vector CA_GOLD          = '1 0.84 0';
vector CA_OK            = '0.45 0.95 0.45';
vector CA_WARN          = '1 0.75 0.2';
vector CA_DANGER        = '1 0.3 0.25';

//--- scale / metrics: base font 12, rows 20, buttons 24, tabs 28 (all scaled) ---
var float ca_scale_f = 1;
float() ca_scale =
{
	ca_scale_f = bound(1, vidsize_y / 720, 2);
	return ca_scale_f;
};
float() ca_row_h    = { return 20 * ca_scale_f; };
float() ca_btn_h    = { return 24 * ca_scale_f; };
float() ca_tab_h    = { return 28 * ca_scale_f; };
float() ca_top_h    = { return 28 * ca_scale_f; };	//shell top bar
float() ca_bottom_h = { return 24 * ca_scale_f; };	//shell bottom status bar
vector() ca_font    = { return [12 * ca_scale_f, 12 * ca_scale_f, 0]; };

//--- panel rect registry (rebuilt every drawn frame) ---
#define CA_MAXRECTS 64
vector ca_rect_pos[CA_MAXRECTS];
vector ca_rect_size[CA_MAXRECTS];
float ca_nrects;
var float ca_panels_visible = 1;	//Tab toggles the side panels / legacy overlays
float ca_help_open;		//? shortcut overlay (modal)

void(vector pos, vector size) ca_register =
{
	if (ca_nrects >= CA_MAXRECTS)
		return;
	ca_rect_pos[ca_nrects] = pos;
	ca_rect_size[ca_nrects] = size;
	ca_nrects += 1;
};

float(vector pos, vector size, vector pt) ca_in_rect =
{
	if (pt_x < pos_x)
		return FALSE;
	if (pt_y < pos_y)
		return FALSE;
	if (pt_x >= pos_x + size_x)
		return FALSE;
	if (pt_y >= pos_y + size_y)
		return FALSE;
	return TRUE;
};

//TRUE if pt is over the shell bars or any panel drawn last frame.
//Bars are checked geometrically so they are protected even on frame one.
float(vector pt) ca_over_panel =
{
	local float i;
	ca_scale();	//input can arrive before the first drawn frame
	if (ca_help_open)
		return TRUE;
	if (pt_y < ca_top_h())
		return TRUE;
	if (pt_y >= vidsize_y - ca_bottom_h())
		return TRUE;
	for (i = 0; i < ca_nrects; i++)
	{
		if (ca_in_rect(ca_rect_pos[i], ca_rect_size[i], pt))
			return TRUE;
	}
	return FALSE;
};

//--- recorded input state (written by wrap_InputEvent, consumed by widgets) ---
float ca_click_pending;
vector ca_click_pos;
float ca_mouse_held;
float ca_wheel;			//accumulated wheel steps (+down / -up), one frame
string ca_drag_id;		//slider / scrollbar being dragged, "" = none
var float ca_search_focus = -1;	//search slot being typed into, -1 = none
#define CA_SEARCH_SLOTS 6	//ents 0/1, particles 2/3, terrain tex 4
string ca_search_text[CA_SEARCH_SLOTS];
float ca_search_cursor[CA_SEARCH_SLOTS];
string ca_tooltip_text;		//set by a hovered widget, drawn at ca_ui_end
float ca_input_blocked;		//modal (? overlay): widgets under it ignore clicks

void(vector pt) ca_ui_mouse_down =
{
	ca_mouse_held = TRUE;
	ca_click_pending = TRUE;
	ca_click_pos = pt;
};
void() ca_ui_mouse_up =
{
	ca_mouse_held = FALSE;
	ca_drag_id = "";
};
void(float dir) ca_ui_wheel =
{
	ca_wheel += dir;
};

//call before drawing the mode overlay + shell each frame
void() ca_ui_begin =
{
	ca_scale();
	ca_nrects = 0;
	ca_tooltip_text = "";
	ca_input_blocked = ca_help_open;
};
//call after the shell: tooltip on top, one-frame input expires
void() ca_ui_end =
{
	local vector pos, size;
	local float w;
	if (ca_tooltip_text != "")
	{
		w = stringwidth(ca_tooltip_text, FALSE, ca_font()) + 16 * ca_scale_f;
		size = [w, ca_row_h(), 0];
		pos = curmousepos + [14 * ca_scale_f, 18 * ca_scale_f, 0];
		if (pos_x + size_x > vidsize_x)
			pos_x = vidsize_x - size_x;
		if (pos_y + size_y > vidsize_y - ca_bottom_h())
			pos_y = curmousepos_y - size_y - 6 * ca_scale_f;
		drawfill(pos, size, CA_BG_DARK, 0.95, 0);
		drawfill(pos, [size_x, 1, 0], CA_GOLD, 0.8, 0);
		drawfill(pos + [0, size_y - 1, 0], [size_x, 1, 0], CA_BORDER, 0.9, 0);
		drawfill(pos, [1, size_y, 0], CA_BORDER, 0.9, 0);
		drawfill(pos + [size_x - 1, 0, 0], [1, size_y, 0], CA_BORDER, 0.9, 0);
		drawrawstring(pos + [8 * ca_scale_f, (size_y - 12 * ca_scale_f) * 0.5, 0],
			ca_tooltip_text, ca_font(), CA_TEXT_1, 1, 0);
	}
	ca_click_pending = FALSE;
	ca_wheel = 0;
};

void(string txt) ca_tooltip =
{
	ca_tooltip_text = txt;
};

//consume a recorded click inside this rect (first widget hit wins)
float(vector pos, vector size) ca_consume_click =
{
	if (ca_input_blocked)
		return FALSE;
	if (!ca_click_pending)
		return FALSE;
	if (!ca_in_rect(pos, size, ca_click_pos))
		return FALSE;
	ca_click_pending = FALSE;
	return TRUE;
};
float(vector pos, vector size) ca_hovered =
{
	return ca_in_rect(pos, size, curmousepos);
};

//--- text helpers (raw strings: entity values may contain ^ colour codes) ---
string(string txt, float maxw) ca_clip =
{
	local float n;
	if (stringwidth(txt, FALSE, ca_font()) <= maxw)
		return txt;
	n = strlen(txt);
	while (n > 0)
	{
		if (stringwidth(strcat(substring(txt, 0, n), ">"), FALSE, ca_font()) <= maxw)
			return strcat(substring(txt, 0, n), ">");
		n -= 1;
	}
	return ">";
};
//left-aligned, vertically centred in a row of height h at pos
void(vector pos, float h, string txt, vector col) ca_text =
{
	drawrawstring(pos + [0, (h - 12 * ca_scale_f) * 0.5, 0], txt, ca_font(), col, 1, 0);
};
void(vector pos, vector size, string txt, vector col) ca_text_c =
{
	local float w;
	w = stringwidth(txt, FALSE, ca_font());
	drawrawstring(pos + [(size_x - w) * 0.5, (size_y - 12 * ca_scale_f) * 0.5, 0],
		txt, ca_font(), col, 1, 0);
};
void(vector pos, vector size, string txt, vector col) ca_text_r =
{
	local float w;
	w = stringwidth(txt, FALSE, ca_font());
	drawrawstring(pos + [size_x - w, (size_y - 12 * ca_scale_f) * 0.5, 0],
		txt, ca_font(), col, 1, 0);
};

void(vector pos, vector size, vector col, float alpha) ca_border =
{
	drawfill(pos, [size_x, 1, 0], col, alpha, 0);
	drawfill(pos + [0, size_y - 1, 0], [size_x, 1, 0], col, alpha, 0);
	drawfill(pos, [1, size_y, 0], col, alpha, 0);
	drawfill(pos + [size_x - 1, 0, 0], [1, size_y, 0], col, alpha, 0);
};

//navy panel, royal-blue border, gold title. Registers its rect.
void(vector pos, vector size, string title) ca_panel =
{
	local float th;
	ca_register(pos, size);
	drawfill(pos, size, CA_BG, 0.92, 0);
	ca_border(pos, size, CA_BORDER, 0.9);
	if (title != "")
	{
		th = ca_row_h();
		drawfill(pos + [1, 1, 0], [size_x - 2, th, 0], CA_BG_DARK, 0.85, 0);
		drawfill(pos + [1, th + 1, 0], [size_x - 2, 1, 0], CA_GOLD, 0.55, 0);
		ca_text(pos + [8 * ca_scale_f, 1, 0], th, title, CA_GOLD);
	}
};

//button: returns TRUE on the frame it is clicked
float(vector pos, vector size, string label, float active, float destructive) ca_button =
{
	local vector bg, bd, tx;
	local float hov;
	hov = ca_hovered(pos, size);
	bg = CA_BUTTON;
	bd = CA_BUTTON_BORDER;
	tx = CA_TEXT_1;
	if (active)
	{
		bg = CA_BUTTON + CA_HIGHLIGHT * 0.35;
		bd = CA_GOLD;
		tx = CA_GOLD;
	}
	else if (hov)
		bg = CA_BUTTON + CA_HIGHLIGHT * 0.22;
	if (destructive)
	{
		bd = CA_DANGER;
		tx = CA_DANGER;
		if (hov)
			bg = '0.22 0.05 0.05';
	}
	drawfill(pos, size, bg, 0.92, 0);
	ca_border(pos, size, bd, hov ? 1 : 0.65);
	ca_text_c(pos, size, ca_clip(label, size_x - 8 * ca_scale_f), tx);
	return ca_consume_click(pos, size);
};

//mode / panel tab: gold underline + gold text when active
float(vector pos, vector size, string label, float active) ca_tab =
{
	local vector bg, tx;
	local float hov;
	hov = ca_hovered(pos, size);
	bg = CA_BG_DARK;
	tx = CA_TEXT_2;
	if (active)
	{
		bg = CA_BUTTON + CA_HIGHLIGHT * 0.30;
		tx = CA_GOLD;
	}
	else if (hov)
	{
		bg = CA_BUTTON;
		tx = CA_TEXT_1;
	}
	drawfill(pos, size, bg, 0.92, 0);
	if (active)
		drawfill(pos + [0, size_y - 3 * ca_scale_f, 0], [size_x, 3 * ca_scale_f, 0], CA_GOLD, 1, 0);
	ca_text_c(pos, size, label, tx);
	return ca_consume_click(pos, size);
};

//on/off toggle with a pill; returns TRUE when clicked (caller flips)
float(vector pos, vector size, string label, float on) ca_toggle =
{
	local vector pill, knob;
	local float pw, ph;
	pw = 34 * ca_scale_f;
	ph = 16 * ca_scale_f;
	pill = pos + [size_x - pw, (size_y - ph) * 0.5, 0];
	ca_text(pos, size_y, label, CA_TEXT_1);
	drawfill(pill, [pw, ph, 0], on ? CA_HIGHLIGHT * 0.55 : CA_BG_DARK, 0.95, 0);
	ca_border(pill, [pw, ph, 0], on ? CA_GOLD : CA_BORDER, 0.9);
	knob = pill + [(on ? pw - ph : 0) + 2 * ca_scale_f, 2 * ca_scale_f, 0];
	drawfill(knob, [ph - 4 * ca_scale_f, ph - 4 * ca_scale_f, 0],
		on ? CA_GOLD : CA_TEXT_2, 1, 0);
	return ca_consume_click(pos, size);
};

//slider with label + readout; click jumps, drag scrubs. decimals = readout dp.
void(string id, vector pos, vector size, string label, __inout float value,
	float vmin, float vmax, float decimals) ca_slider =
{
	local float lx, tw, frac, hx;
	local string readout;
	lx = pos_x + 74 * ca_scale_f;
	tw = size_x - 74 * ca_scale_f - 44 * ca_scale_f;
	if (tw < 30 * ca_scale_f)
		tw = 30 * ca_scale_f;
	if (ca_consume_click([lx, pos_y], [tw, size_y]))
		ca_drag_id = id;
	if (ca_drag_id == id)
	{
		if (ca_input_blocked)
			ca_drag_id = "";
		else if (ca_mouse_held)
			value = vmin + bound(0, (curmousepos_x - lx) / tw, 1) * (vmax - vmin);
		else
			ca_drag_id = "";
	}
	value = bound(vmin, value, vmax);
	frac = (vmax > vmin) ? (value - vmin) / (vmax - vmin) : 0;
	ca_text(pos, size_y, label, CA_TEXT_1);
	drawfill([lx, pos_y + size_y * 0.5 - 2 * ca_scale_f, 0],
		[tw, 4 * ca_scale_f, 0], CA_BG_DARK, 0.95, 0);
	drawfill([lx, pos_y + size_y * 0.5 - 2 * ca_scale_f, 0],
		[tw * frac, 4 * ca_scale_f, 0], CA_HIGHLIGHT, 0.9, 0);
	hx = lx + tw * frac - 5 * ca_scale_f;
	drawfill([hx, pos_y + (size_y - 16 * ca_scale_f) * 0.5, 0],
		[10 * ca_scale_f, 16 * ca_scale_f, 0],
		(ca_drag_id == id) ? CA_GOLD : CA_TEXT_1, 1, 0);
	if (decimals <= 0)
		readout = sprintf("%i", (int)(value + 0.5));
	else if (decimals == 1)
		readout = sprintf("%.1f", value);
	else
		readout = sprintf("%.2f", value);
	ca_text_r([lx + tw + 4 * ca_scale_f, pos_y, 0],
		[40 * ca_scale_f, size_y, 0], readout, CA_GOLD);
};

//click-to-edit text field (display half; the caller owns the edit cursor
//logic, e.g. editor_ents editkey/editcursor). Returns TRUE when clicked.
float(vector pos, vector size, string value, float editing, float cursorpos,
	string placeholder) ca_field =
{
	local string shown;
	local float off, maxchars;
	drawfill(pos, size, CA_BG_DARK, 0.92, 0);
	ca_border(pos, size, editing ? CA_GOLD : CA_BORDER, editing ? 1 : 0.6);
	if (editing)
	{
		//raw text with | cursor, scrolled so the cursor stays visible
		shown = strcat(substring(value, 0, cursorpos), "|", substring(value, cursorpos, -1));
		maxchars = (size_x - 10 * ca_scale_f) / (7.2 * ca_scale_f);
		off = cursorpos + 1 - maxchars;
		if (off < 0)
			off = 0;
		shown = substring(shown, off, maxchars);
		ca_text(pos + [5 * ca_scale_f, 0, 0], size_y, shown, CA_TEXT_1);
	}
	else if (value == "")
		ca_text(pos + [5 * ca_scale_f, 0, 0], size_y, placeholder, CA_TEXT_2);
	else
		ca_text(pos + [5 * ca_scale_f, 0, 0], size_y,
			ca_clip(value, size_x - 10 * ca_scale_f), CA_TEXT_1);
	return ca_consume_click(pos, size);
};

//search field bound to a ca_search_text slot; click focuses, typing is
//routed by wrap_InputEvent -> ca_ui_key while focused.
void(float slot, vector pos, vector size, string placeholder) ca_search_field =
{
	local float focused;
	focused = (ca_search_focus == slot);
	if (ca_field(pos, size, ca_search_text[slot], focused,
		ca_search_cursor[slot], placeholder))
	{
		ca_search_focus = slot;
		ca_search_cursor[slot] = strlen(ca_search_text[slot]);
	}
	if (focused)
	{
		if (ca_hovered(pos, size))
			ca_tooltip("Type to filter - Esc/Enter done");
	}
};

//typing into the focused search slot; TRUE = consumed
float(float key, float unic) ca_ui_key =
{
	local float slot, cur;
	local string txt;
	if (ca_search_focus < 0)
		return FALSE;
	slot = ca_search_focus;
	txt = ca_search_text[slot];
	cur = ca_search_cursor[slot];
	if (cur > strlen(txt))
		cur = strlen(txt);
	if (key == K_ESCAPE || key == K_ENTER)
		ca_search_focus = -1;
	else if (key == K_LEFTARROW)
	{
		if (cur > 0)
			cur -= 1;
	}
	else if (key == K_RIGHTARROW)
	{
		if (cur < strlen(txt))
			cur += 1;
	}
	else if (key == K_HOME)
		cur = 0;
	else if (key == K_END)
		cur = strlen(txt);
	else if (key == K_BACKSPACE)
	{
		if (cur > 0)
		{
			txt = strcat(substring(txt, 0, cur - 1), substring(txt, cur, -1));
			cur -= 1;
		}
	}
	else if (key == K_DEL)
	{
		if (cur < strlen(txt))
			txt = strcat(substring(txt, 0, cur), substring(txt, cur + 1, -1));
	}
	else if (unic >= 32)
	{
		txt = strcat(substring(txt, 0, cur), chr2str(unic), substring(txt, cur, -1));
		cur += 1;
	}
	else
		return FALSE;
	ca_search_text[slot] = txt;
	ca_search_cursor[slot] = cur;
	return TRUE;
};

//--- scrollable list region (pixel scroll; caller draws rows between
//ca_list_begin / ca_list_end, rows are clipped to the region) ---
//scroll is in pixels. Wheel over the region scrolls; scrollbar thumb drags.
void(string id, vector pos, vector size, float content_h, __inout float scroll) ca_list_begin =
{
	local float maxscroll, trackx, thumbh, thumby;
	maxscroll = content_h - size_y;
	if (maxscroll < 0)
		maxscroll = 0;
	if (ca_wheel != 0)
	{
		if (ca_hovered(pos, size))
		{
			scroll += ca_wheel * ca_row_h() * 3;
			ca_wheel = 0;
		}
	}
	scroll = bound(0, scroll, maxscroll);
	//scrollbar interaction (right edge strip)
	trackx = pos_x + size_x - 10 * ca_scale_f;
	if (maxscroll > 0)
	{
		if (ca_consume_click([trackx, pos_y], [10 * ca_scale_f, size_y]))
			ca_drag_id = id;
		if (ca_drag_id == id)
		{
			if (ca_input_blocked)
				ca_drag_id = "";
			else if (ca_mouse_held)
			{
				thumbh = size_y * size_y / content_h;
				if (thumbh < 24 * ca_scale_f)
					thumbh = 24 * ca_scale_f;
				thumby = bound(0, (curmousepos_y - pos_y - thumbh * 0.5) /
					(size_y - thumbh), 1);
				scroll = thumby * maxscroll;
			}
			else
				ca_drag_id = "";
		}
	}
	drawsetcliparea(pos_x, pos_y, size_x - 12 * ca_scale_f, size_y);
};
void(vector pos, vector size, float content_h, float scroll) ca_list_end =
{
	local float maxscroll, trackx, thumbh, thumby;
	drawresetcliparea();
	maxscroll = content_h - size_y;
	if (maxscroll <= 0)
		return;
	trackx = pos_x + size_x - 10 * ca_scale_f;
	drawfill([trackx, pos_y, 0], [8 * ca_scale_f, size_y, 0], CA_BG_DARK, 0.8, 0);
	thumbh = size_y * size_y / content_h;
	if (thumbh < 24 * ca_scale_f)
		thumbh = 24 * ca_scale_f;
	thumby = pos_y + (size_y - thumbh) * bound(0, scroll / maxscroll, 1);
	drawfill([trackx, thumby, 0], [8 * ca_scale_f, thumbh, 0],
		ca_hovered([trackx, pos_y], [10 * ca_scale_f, size_y]) ? CA_GOLD : CA_HIGHLIGHT,
		0.9, 0);
};

//list row: returns TRUE when clicked
float(vector pos, vector size, string label, float selected) ca_row =
{
	local float hov;
	hov = ca_hovered(pos, size);
	if (selected)
		drawfill(pos, size, CA_BUTTON + CA_HIGHLIGHT * 0.35, 0.95, 0);
	else if (hov)
		drawfill(pos, size, CA_BUTTON, 0.85, 0);
	if (selected)
		drawfill(pos, [3 * ca_scale_f, size_y, 0], CA_GOLD, 1, 0);
	ca_text(pos + [8 * ca_scale_f, 0, 0], size_y,
		ca_clip(label, size_x - 16 * ca_scale_f),
		selected ? CA_GOLD : CA_TEXT_1);
	return ca_consume_click(pos, size);
};

//ornate gold frame (sui_frame_9slice from sui_sys.qc) around a panel.
//SUI frame state is saved/restored so nothing leaks into the HUD pass;
//if the texture is unavailable the ca_panel underneath still reads fine.
void(vector pos, vector size) ca_ornate_frame =
{
	local float saved_index;
	local vector saved_align, saved_pos, saved_size;
	saved_index = _frame_index;
	saved_align = _frames[0].align;
	saved_pos = _frames[0].pos;
	saved_size = _frames[0].size;
	_frame_index = 0;
	_frames[0].pos = '0 0 0';
	_frames[0].size = vidsize;
	_frames[0].align = [SUI_ALIGN_START, SUI_ALIGN_START];
	sui_push_frame(pos, size);
	sui_frame_9slice([0, 0], size, 36 * ca_scale_f);
	sui_pop_frame();
	_frame_index = saved_index;
	_frames[0].align = saved_align;
	_frames[0].pos = saved_pos;
	_frames[0].size = saved_size;
};
