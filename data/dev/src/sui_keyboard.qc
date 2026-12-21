// Shared on-screen keyboard for SUI text fields and the chat input box.
//
// client/cl_progs.src and menus/m_progs.src both compile this file right after sui_sys.qc.
// The client opens it from SUI when controller A clicks a registered text field, or from
// the LT + Back chat shortcut; menu.dat gets it for the server settings fields.
//
// While open it is modal for controller input (and mouse1, which closes it). Physical
// keyboard input still goes through the normal SUI input path, so a keyboard can be used
// alongside the pad. Key edits are queued per target id and drained by the field itself
// (sui_text_input for SUI fields, ChatInput_BeginFrame for "chat_input").
//
// No client-only globals here: this file also lives in menu.dat (no g_width/framecount/UI).

const float SUI_KB_EDIT_MAX = 64;
const float SUI_KB_EAT_MAX = 16;
const float SUI_KB_REG_MAX = 64;
const float SUI_KB_LAYOUTS = 3;
const float SUI_KB_COLS = 10;
const float SUI_KB_ROWS = 5; // 4 character rows + the action row
const float SUI_KB_ACTION_ROW = 4;
const float SUI_KB_PAD_KEY_MIN = K_GP_DPAD_UP;	// 816
const float SUI_KB_PAD_KEY_MAX = K_GP_RTHUMB_RIGHT;	// 839

float _sui_kb_open;
string _sui_kb_target;
string _sui_kb_queue_target;
string _sui_kb_submit_id;
float _sui_kb_w;
float _sui_kb_h;
float _sui_kb_frame;
float _sui_kb_seen_frame;

float _sui_kb_layout;
float _sui_kb_sel_row;
float _sui_kb_sel_col;

float _sui_kb_edit_char[SUI_KB_EDIT_MAX];
float _sui_kb_edit_scan[SUI_KB_EDIT_MAX];
float _sui_kb_edit_count;
float _sui_kb_edit_index;

float _sui_kb_eat[SUI_KB_EAT_MAX];

string _sui_kb_reg[SUI_KB_REG_MAX];
float _sui_kb_reg_count;

float _sui_kb_rows_ready;
string _sui_kb_row0[3];
string _sui_kb_row1[3];
string _sui_kb_row2[3];
string _sui_kb_row3[3];

void() SuiKeyboard_InitRows =
{
	if (_sui_kb_rows_ready)
		return;
	_sui_kb_rows_ready = TRUE;

	_sui_kb_row0[0] = "1234567890";
	_sui_kb_row0[1] = "1234567890";
	_sui_kb_row0[2] = "1234567890";

	_sui_kb_row1[0] = "qwertyuiop";
	_sui_kb_row1[1] = "QWERTYUIOP";
	_sui_kb_row1[2] = "!@#$%&*()_";

	_sui_kb_row2[0] = "asdfghjkl;";
	_sui_kb_row2[1] = "ASDFGHJKL;";
	_sui_kb_row2[2] = "-_=+[]{}<>";

	_sui_kb_row3[0] = "zxcvbnm,./";
	_sui_kb_row3[1] = "ZXCVBNM,./";
	_sui_kb_row3[2] = strcat("?:;'", chr2str(34), ",|", chr2str(92), "`~");
};

string(float layout, float row) SuiKeyboard_RowStr =
{
	if (row == 0)
		return _sui_kb_row0[layout];
	if (row == 1)
		return _sui_kb_row1[layout];
	if (row == 2)
		return _sui_kb_row2[layout];
	return _sui_kb_row3[layout];
};

void(string id) SuiKeyboard_Register =
{
	float i;

	if (id == "")
		return;
	for (i = 0; i < _sui_kb_reg_count; i++)
	{
		if (_sui_kb_reg[i] == id)
			return;
	}
	if (_sui_kb_reg_count >= SUI_KB_REG_MAX)
		return;
	_sui_kb_reg[_sui_kb_reg_count] = id;
	_sui_kb_reg_count += 1;
};

float(string id) SuiKeyboard_IsRegistered =
{
	float i;

	if (id == "")
		return FALSE;
	for (i = 0; i < _sui_kb_reg_count; i++)
	{
		if (_sui_kb_reg[i] == id)
			return TRUE;
	}
	return FALSE;
};

void(string id) SuiKeyboard_TargetSeen =
{
	if (id == "")
		return;
	if (_sui_kb_open)
	{
		if (_sui_kb_target == id)
			_sui_kb_seen_frame = _sui_kb_frame;
	}
	else if (_sui_kb_queue_target == id)
		_sui_kb_seen_frame = _sui_kb_frame; // Done / Cancel: the field drew and is taking its edit
};

float() SuiKeyboard_IsOpen =
{
	return _sui_kb_open;
};

float(float scanx) SuiKeyboard_IsPadKey =
{
	if (scanx < SUI_KB_PAD_KEY_MIN)
		return FALSE;
	if (scanx > SUI_KB_PAD_KEY_MAX)
		return FALSE;
	return TRUE;
};

void(float scanx) SuiKeyboard_EatKey =
{
	float i;

	for (i = 0; i < SUI_KB_EAT_MAX; i++)
	{
		if (_sui_kb_eat[i] == scanx)
			return;
	}
	for (i = 0; i < SUI_KB_EAT_MAX; i++)
	{
		if (!_sui_kb_eat[i])
		{
			_sui_kb_eat[i] = scanx;
			return;
		}
	}
	_sui_kb_eat[0] = scanx; // table full: drop the oldest record
};

float(float scanx) SuiKeyboard_AteKey =
{
	float i;

	for (i = 0; i < SUI_KB_EAT_MAX; i++)
	{
		if (_sui_kb_eat[i] == scanx)
		{
			_sui_kb_eat[i] = 0;
			return TRUE;
		}
	}
	return FALSE;
};

void(float ch, float scan) SuiKeyboard_QueueEdit =
{
	if (_sui_kb_edit_count >= SUI_KB_EDIT_MAX)
		return;
	_sui_kb_edit_char[_sui_kb_edit_count] = ch;
	_sui_kb_edit_scan[_sui_kb_edit_count] = scan;
	_sui_kb_edit_count += 1;
};

// Drained by a field's draw: only the target the edit was queued for may take it
float(string id, __inout float ch, __inout float scan) SuiKeyboard_GetEdit =
{
	if (id == "")
		return FALSE;
	if (_sui_kb_queue_target != id)
		return FALSE;
	if (_sui_kb_edit_index >= _sui_kb_edit_count)
		return FALSE;
	ch = _sui_kb_edit_char[_sui_kb_edit_index];
	scan = _sui_kb_edit_scan[_sui_kb_edit_index];
	_sui_kb_edit_index += 1;
	if (_sui_kb_edit_index >= _sui_kb_edit_count)
	{
		// Empty the queue so typing can go on past SUI_KB_EDIT_MAX while the keyboard stays open.
		// After Done / Cancel (keyboard closed) the queued submit / cancel terminator is the last
		// edit, so the target is released too.
		_sui_kb_edit_count = 0;
		_sui_kb_edit_index = 0;
		if (!_sui_kb_open)
			_sui_kb_queue_target = "";
	}
	return TRUE;
};

// Done was pressed for this field: its next draw submits (char 13) and asks once
void(string id) SuiKeyboard_NoteSubmit =
{
	_sui_kb_submit_id = id;
};

float(string id) SuiKeyboard_TakeSubmit =
{
	if (id == "")
		return FALSE;
	if (_sui_kb_submit_id != id)
		return FALSE;
	_sui_kb_submit_id = "";
	return TRUE;
};

void(string target) SuiKeyboard_Open =
{
	if (target == "")
		return;

	SuiKeyboard_InitRows();
	_sui_kb_open = TRUE;
	_sui_kb_target = target;
	_sui_kb_queue_target = target;
	_sui_kb_submit_id = "";
	_sui_kb_edit_count = 0;
	_sui_kb_edit_index = 0;
	_sui_kb_layout = 0;
	_sui_kb_sel_row = 2; // start on the "a" row for names
	_sui_kb_sel_col = 0;
	_sui_kb_seen_frame = _sui_kb_frame;

	// A key-bind prompt and the keyboard are both modal: only one may be up
	_sui_binding_command = "";
	_sui_binding_command_name = "";
};

// Close the overlay if it belongs to this target and drop its queued edits (e.g. chat closed)
void(string target) SuiKeyboard_CloseTarget =
{
	if (_sui_kb_open)
	{
		if (_sui_kb_target == target)
		{
			_sui_kb_open = FALSE;
			_sui_kb_target = "";
		}
	}
	if (_sui_kb_queue_target == target)
	{
		_sui_kb_edit_count = 0;
		_sui_kb_edit_index = 0;
		_sui_kb_queue_target = "";
	}
	if (_sui_kb_submit_id == target)
		_sui_kb_submit_id = "";
};

void() SuiKeyboard_FinishDone =
{
	if (!_sui_kb_open)
		return;
	_sui_kb_open = FALSE;
	_sui_kb_target = "";
	SuiKeyboard_QueueEdit(13, 0);
};

void() SuiKeyboard_FinishCancel =
{
	if (!_sui_kb_open)
		return;
	_sui_kb_open = FALSE;
	_sui_kb_target = "";
	SuiKeyboard_QueueEdit(27, 0);
};

void(float dx, float dy) SuiKeyboard_Move =
{
	if (dy < 0)
	{
		if (_sui_kb_sel_row > 0)
			_sui_kb_sel_row -= 1;
	}
	else if (dy > 0)
	{
		if (_sui_kb_sel_row < SUI_KB_ROWS - 1)
			_sui_kb_sel_row += 1;
	}

	if (_sui_kb_sel_row == SUI_KB_ACTION_ROW)
		_sui_kb_sel_col = floor(_sui_kb_sel_col * 0.5) * 2;

	if (dx != 0)
	{
		if (_sui_kb_sel_row == SUI_KB_ACTION_ROW)
		{
			_sui_kb_sel_col += dx * 2;
			if (_sui_kb_sel_col < 0)
				_sui_kb_sel_col = 0;
			if (_sui_kb_sel_col > 8)
				_sui_kb_sel_col = 8;
		}
		else
		{
			_sui_kb_sel_col += dx;
			if (_sui_kb_sel_col < 0)
				_sui_kb_sel_col = 0;
			if (_sui_kb_sel_col > SUI_KB_COLS - 1)
				_sui_kb_sel_col = SUI_KB_COLS - 1;
		}
	}
};

void(float delta) SuiKeyboard_CycleLayout =
{
	_sui_kb_layout += delta;
	if (_sui_kb_layout < 0)
		_sui_kb_layout += SUI_KB_LAYOUTS;
	if (_sui_kb_layout >= SUI_KB_LAYOUTS)
		_sui_kb_layout -= SUI_KB_LAYOUTS;
};

void() SuiKeyboard_Activate =
{
	float cell;
	string rowstr;
	float c;

	if (_sui_kb_sel_row < SUI_KB_ACTION_ROW)
	{
		rowstr = SuiKeyboard_RowStr(_sui_kb_layout, _sui_kb_sel_row);
		c = str2chr(rowstr, _sui_kb_sel_col);
		if (c > 0)
			SuiKeyboard_QueueEdit(c, 0);
		return;
	}

	cell = floor(_sui_kb_sel_col * 0.5);
	switch (cell)
	{
		case 0: // shift / case
			if (_sui_kb_layout == 0)
				_sui_kb_layout = 1;
			else if (_sui_kb_layout == 1)
				_sui_kb_layout = 0;
			else
				_sui_kb_layout = 1;
			break;
		case 1: // 123 / abc
			if (_sui_kb_layout == 2)
				_sui_kb_layout = 0;
			else
				_sui_kb_layout = 2;
			break;
		case 2: // space
			SuiKeyboard_QueueEdit(32, 0);
			break;
		case 3: // backspace
			SuiKeyboard_QueueEdit(8, 0);
			break;
		case 4: // done
			SuiKeyboard_FinishDone();
			break;
	}
};

string(float cell) SuiKeyboard_ActionLabel =
{
	switch (cell)
	{
		case 0: return "Shift";
		case 1:
			if (_sui_kb_layout == 2)
				return "abc";
			return "123";
		case 2: return "Space";
		case 3: return "Back";
		case 4: return "Done";
	}
	return "";
};

float(float evtype, float scanx, float chary, float devid) SuiKeyboard_InputEvent =
{
	float i;

	if (evtype == IE_FOCUS)
	{
		// Focus lost: forget held eat records, keep the keyboard itself up
		for (i = 0; i < SUI_KB_EAT_MAX; i++)
			_sui_kb_eat[i] = 0;
		return FALSE;
	}

	if (evtype == IE_KEYUP)
	{
		if (SuiKeyboard_AteKey(scanx))
			return TRUE;
		return FALSE;
	}

	if (evtype != IE_KEYDOWN)
		return FALSE;
	if (!_sui_kb_open)
		return FALSE;

	SuiKeyboard_InitRows();

	// Mouse click dismisses the keyboard (the click itself is swallowed)
	if (scanx == K_MOUSE1)
	{
		SuiKeyboard_EatKey(K_MOUSE1);
		SuiKeyboard_FinishCancel();
		return TRUE;
	}

	// Physical Escape closes the keyboard without closing the menu underneath in one press
	if (scanx == K_ESCAPE)
	{
		SuiKeyboard_EatKey(K_ESCAPE);
		SuiKeyboard_FinishCancel();
		return TRUE;
	}

	if (!SuiKeyboard_IsPadKey(scanx))
		return FALSE;

	// Every controller button is modal while the keyboard is up
	SuiKeyboard_EatKey(scanx);

	if (scanx == K_GP_DPAD_UP || scanx == K_GP_LTHUMB_UP)
	{
		SuiKeyboard_Move(0, -1);
		return TRUE;
	}
	if (scanx == K_GP_DPAD_DOWN || scanx == K_GP_LTHUMB_DOWN)
	{
		SuiKeyboard_Move(0, 1);
		return TRUE;
	}
	if (scanx == K_GP_DPAD_LEFT || scanx == K_GP_LTHUMB_LEFT)
	{
		SuiKeyboard_Move(-1, 0);
		return TRUE;
	}
	if (scanx == K_GP_DPAD_RIGHT || scanx == K_GP_LTHUMB_RIGHT)
	{
		SuiKeyboard_Move(1, 0);
		return TRUE;
	}

	switch (scanx)
	{
		case K_GP_A:
			SuiKeyboard_Activate();
			return TRUE;
		case K_GP_B:
		case K_GP_VIEW:
			SuiKeyboard_FinishCancel();
			return TRUE;
		case K_GP_X:
			SuiKeyboard_QueueEdit(8, 0);
			return TRUE;
		case K_GP_Y:
			SuiKeyboard_QueueEdit(32, 0);
			return TRUE;
		case K_GP_LSHOULDER:
			SuiKeyboard_CycleLayout(-1);
			return TRUE;
		case K_GP_RSHOULDER:
			SuiKeyboard_CycleLayout(1);
			return TRUE;
		case K_GP_MENU:
			SuiKeyboard_FinishDone();
			return TRUE;
	}
	return TRUE;
};

float() SuiKeyboard_Scale =
{
	float s = _sui_kb_w / 800;
	float sy = _sui_kb_h / 600;

	if (sy < s)
		s = sy;
	if (s < 0.7)
		s = 0.7;
	return s;
};

void() SuiKeyboard_Draw =
{
	float sc;
	float kw;
	float kh;
	float gap;
	float pad;
	float header_h;
	float panelw;
	float panelh;
	float px;
	float py;
	float grid_y;
	float row;
	float col;
	float cell;
	float kx;
	float ky;
	float cw;
	float lw;
	float selected;
	float fs;
	vector tsize;
	vector asize;
	string rowstr;
	string label;
	string hint;
	vector keycol;
	vector textcol;

	SuiKeyboard_InitRows();

	if (_sui_kb_w <= 0 || _sui_kb_h <= 0)
		return;

	sc = SuiKeyboard_Scale();
	kw = 40 * sc;
	kh = 28 * sc;
	gap = 4 * sc;
	pad = 8 * sc;
	header_h = 12 * sc;
	panelw = pad * 2 + SUI_KB_COLS * kw + (SUI_KB_COLS - 1) * gap;
	panelh = pad * 2 + header_h + gap + SUI_KB_ROWS * kh + (SUI_KB_ROWS - 1) * gap;

	px = (_sui_kb_w - panelw) * 0.5;
	if (_sui_kb_target == "chat_input")
		py = 6 * sc; // keep the chat box at the bottom visible
	else
		py = _sui_kb_h - panelh - 6 * sc;

	if (px < 0)
		px = 0;
	if (py < 0)
		py = 0;
	if (px + panelw > _sui_kb_w)
		px = _sui_kb_w - panelw;
	if (py + panelh > _sui_kb_h)
		py = _sui_kb_h - panelh;
	if (px < 0)
		px = 0;
	if (py < 0)
		py = 0;

	// Absolute screen coordinates, whatever nested frame the menu left active
	sui_reset_frame();
	sui_push_frame([0, 0], [_sui_kb_w, _sui_kb_h]);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	sui_fill([px, py], [panelw, panelh], '0.01 0.04 0.08', 0.96, 0);
	sui_border_box([px, py], [panelw, panelh], max(1, sc), '0.18 0.50 0.85', 0.9, 0);

	fs = 12 * sc;
	tsize = [fs, fs, 0];
	asize = [fs * 0.85, fs * 0.85, 0];

	hint = "D-pad move  A type  X backspace  Y space  LB/RB layout  Start done  B cancel";
	sui_text([px + pad, py + pad], [8.5 * sc, 8.5 * sc, 0], hint, '0.55 0.65 0.78', 1, 0);

	grid_y = py + pad + header_h + gap;

	// Character rows
	for (row = 0; row < SUI_KB_ACTION_ROW; row++)
	{
		rowstr = SuiKeyboard_RowStr(_sui_kb_layout, row);
		for (col = 0; col < SUI_KB_COLS; col++)
		{
			kx = px + pad + col * (kw + gap);
			ky = grid_y + row * (kh + gap);

			selected = FALSE;
			if (_sui_kb_sel_row == row)
			{
				if (_sui_kb_sel_col == col)
					selected = TRUE;
			}

			if (selected)
			{
				keycol = '0.20 0.55 0.90';
				textcol = '1 1 1';
			}
			else
			{
				keycol = '0.06 0.14 0.20';
				textcol = '0.85 0.90 0.98';
			}

			sui_fill([kx, ky], [kw, kh], keycol, 0.92, 0);
			sui_border_box([kx, ky], [kw, kh], max(1, sc), '0.18 0.50 0.85', 0.65, 0);

			label = substring(rowstr, col, 1);
			cw = stringwidth(label, 1, tsize);
			sui_text([kx + (kw - cw) * 0.5, ky + (kh - fs) * 0.5], tsize, label, textcol, 1, 0);
		}
	}

	// Action row: 5 cells, each spanning two grid columns
	for (cell = 0; cell < 5; cell++)
	{
		col = cell * 2;
		kx = px + pad + col * (kw + gap);
		ky = grid_y + SUI_KB_ACTION_ROW * (kh + gap);
		cw = 2 * kw + gap;

		selected = FALSE;
		if (_sui_kb_sel_row == SUI_KB_ACTION_ROW)
		{
			if (floor(_sui_kb_sel_col * 0.5) == cell)
				selected = TRUE;
		}

		if (selected)
		{
			keycol = '0.20 0.55 0.90';
			textcol = '1 1 1';
		}
		else
		{
			keycol = '0.06 0.14 0.20';
			textcol = '0.85 0.90 0.98';
		}

		sui_fill([kx, ky], [cw, kh], keycol, 0.92, 0);
		sui_border_box([kx, ky], [cw, kh], max(1, sc), '0.18 0.50 0.85', 0.65, 0);

		label = SuiKeyboard_ActionLabel(cell);
		lw = stringwidth(label, 1, asize);
		sui_text([kx + (cw - lw) * 0.5, ky + (kh - asize_y) * 0.5], asize, label, textcol, 1, 0);
	}
};

void(float width, float height) SuiKeyboard_BeginFrame =
{
	_sui_kb_w = width;
	_sui_kb_h = height;
	_sui_kb_frame += 1;
};

void() SuiKeyboard_EndFrame =
{
	if (!_sui_kb_open)
	{
		// Closed by Done / Cancel: if the target field didn't draw and take the edit this frame, drop it
		if (_sui_kb_queue_target != "")
		{
			if (_sui_kb_seen_frame != _sui_kb_frame)
			{
				_sui_kb_edit_count = 0;
				_sui_kb_edit_index = 0;
				_sui_kb_queue_target = "";
				_sui_kb_submit_id = "";
			}
		}
		return;
	}

	// The field / chat box that owned the keyboard was not drawn this frame: close quietly
	if (_sui_kb_seen_frame != _sui_kb_frame)
	{
		_sui_kb_open = FALSE;
		_sui_kb_target = "";
		_sui_kb_edit_count = 0;
		_sui_kb_edit_index = 0;
		_sui_kb_queue_target = "";
		_sui_kb_submit_id = "";
		_last_clicked_action_count = 0;
		return;
	}

	SuiKeyboard_Draw();
};
