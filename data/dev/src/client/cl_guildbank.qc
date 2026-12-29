//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false"): never put a call
// with side effects, or an index that's only valid when the left side is true, on the right of them.
//
// Guild Bank (2026-12-06): the guild bank screen, opened with the "Guild Bank" button of a banker NPC.
// Server side and the rules: sv_guildbank.qc. Shared constants: enums.qc.
//
// - Tabs along the top (the Guild Master can buy more), then "Log" and, for the Guild Master, "Settings".
// - A tab: the bank's items on the left, your inventory on the right. Pick a row, enter an amount (empty =
//   the whole stack) and press Take / Store. Gold below: Deposit / Withdraw with the amount in the gold field.
// - Rows show the item's icon (cl_icons.qc, List_DrawIcon in cl_hud.qc), like the inventory screen.
// - Drag and drop (2026-12-07): drag a row onto the other list to Take / Store it, with the amount in the
//   Amount field (empty = the whole stack), exactly like the buttons. The server does all the checks.
// - While a text field here (or on the personal Banking screen) has the keyboard, keys type into it instead
//   of running their binds (GBank_KeyDown), Enter submits the tab name (GBank_EnterKey).
//

// ---- CSQC_GBANK_INFO
string gbc_guild;
float gbc_gold;
float gbc_tabs;
float gbc_rank;
float gbc_gold_left; // GBANK_UNLIMITED = no limit
float gbc_items_left;
float gbc_tabrank[GBANK_TABS];
string gbc_tabname[GBANK_TABS];
float gbc_limit_gold[2]; // GUILD_RANK_MEMBER, GUILD_RANK_OFFICER
float gbc_limit_items[2];
float gbc_received; // an INFO packet arrived since the screen opened

// ---- CSQC_GBANK_TAB
float gbc_ask_next; // when to ask for the shown tab again
float gbc_tab_shown; // tab whose contents are in gbc_item, -1 = none (set when the screen opens)
string gbc_item[GBANK_SLOTS];
float gbc_count[GBANK_SLOTS];

// ---- CSQC_GBANK_LOG
string gbc_log[GBANK_LOG_MAX];
float gbc_log_count;

// ---- screen
float gbc_view; // tab, GBANK_VIEW_LOG or GBANK_VIEW_SETTINGS
float gbc_sel_slot; // selected bank slot, -1 = none (no initializer: fteqcc makes initialized globals const)
string gbc_sel_bank; // its item, so a stale selection is noticed
string gbc_sel_inv; // selected inventory item
string gbc_in_amount;
float gbc_cur_amount;
string gbc_in_gold;
float gbc_cur_gold;
string gbc_in_tabname;
float gbc_cur_tabname;
float gbc_rename_tab; // tab being renamed in the settings, -1 = none
vector gbc_bank_scroll;
vector gbc_inv_scroll;
vector gbc_log_scroll;
string gbc_focus_id; // text field that has the keyboard, see GBank_FocusedField
float gbc_focus_frame;
string gbc_submit_id; // Enter was pressed in this field (GBank_EnterKey)

// ---- drag and drop (GBank_UpdateDrag)
#define GBANK_DRAG_NONE 0
#define GBANK_DRAG_BANK 1 // a bank row: drop on your inventory = Take
#define GBANK_DRAG_INV 2  // an inventory row: drop on the bank = Store
#define GBANK_DRAG_START 6 // pixels the mouse must move before a held row becomes a drag
float gbc_drag_from; // GBANK_DRAG_*
float gbc_drag_active; // moved far enough: it's a drag, not a click
string gbc_drag_item;
float gbc_drag_slot; // bank slot (GBANK_DRAG_BANK)
float gbc_drag_view; // tab it started in
vector gbc_drag_start; // screen position of the press
vector gbc_bank_box_pos; // the two panels in screen coordinates (drop targets)
vector gbc_bank_box_size;
vector gbc_inv_box_pos;
vector gbc_inv_box_size;

// =========================================================
// NETWORK (called from CSQC_Parse_Event, cl_main.qc)
// =========================================================

void(float event) GBank_Parse =
{
	float t;
	float r;
	float n;
	float i;
	float s;
	string iname;
	float icount;
	float total;

	if (event == CSQC_GBANK_INFO)
	{
		gbc_guild = readstring();
		gbc_gold = readfloat();
		gbc_tabs = readbyte();
		gbc_rank = readbyte();
		gbc_gold_left = readfloat();
		gbc_items_left = readfloat();
		for (t = 0; t < GBANK_TABS; t++)
		{
			gbc_tabrank[t] = readbyte();
			gbc_tabname[t] = readstring();
		}
		for (r = 0; r < 2; r++)
		{
			gbc_limit_gold[r] = readfloat();
			gbc_limit_items[r] = readfloat();
		}
		gbc_view = readbyte();
		gbc_received = TRUE;
		return;
	}

	if (event == CSQC_GBANK_TAB)
	{
		t = readbyte();
		n = readbyte();
		for (s = 0; s < GBANK_SLOTS; s++)
		{
			gbc_item[s] = "";
			gbc_count[s] = 0;
		}
		for (i = 0; i < n; i++)
		{
			s = readbyte();
			iname = readstring();
			icount = readfloat();
			if (s < GBANK_SLOTS)
			{
				gbc_item[s] = iname;
				gbc_count[s] = icount;
			}
		}
		gbc_tab_shown = t;
		return;
	}

	if (event == CSQC_GBANK_LOG)
	{
		total = readbyte();
		i = readbyte();
		iname = readstring();
		gbc_log_count = min(total, GBANK_LOG_MAX);
		if (i < GBANK_LOG_MAX)
			gbc_log[i] = iname;
		return;
	}
};

// =========================================================
// HELPERS
// =========================================================

string(float t) GBank_TabLabel =
{
	if (gbc_tabname[t] != "")
		return gbc_tabname[t];
	return sprintf("Tab %g", t + 1);
};

string(float rank) GBank_RankPlural =
{
	if (rank == GUILD_RANK_LEADER)
		return "Guild Master";
	if (rank == GUILD_RANK_OFFICER)
		return "Officers+";
	return "Members+";
};

// Call right after a text field's text_input_control: remembers that it has the keyboard
void(string id) GBank_TrackFocus =
{
	if (sui_is_last_clicked(id))
	{
		gbc_focus_id = id;
		gbc_focus_frame = framecount;
	}
};

string() GBank_FocusedField =
{
	if (gbc_focus_frame < framecount - 1)
		return "";
	return gbc_focus_id;
};

float(string id) GBank_Submitted =
{
	if (gbc_submit_id == id)
	{
		gbc_submit_id = "";
		return TRUE;
	}
	if (SuiKeyboard_TakeSubmit(id))
		return TRUE;
	return FALSE;
};

// A text field with its backdrop and border, like the Social screen's
void(string id, vector pos, vector size, float maxlen, __inout string text, __inout float cur) GBank_Field =
{
	sui_fill(pos, size, MENU_BG_DARK, 0.75, 0);
	text_input_control(id, pos, size, maxlen, text, cur, FALSE);
	sui_border_box(pos, size, 1, MENU_BORDER, 0.3, 0);
	GBank_TrackFocus(id);
};

// Same look as my_button, but dimmed and not clickable
void(vector pos, vector size, string text) GBank_DisabledButton =
{
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BUTTON, 0.3, 0);
	sui_border_box([0, 0], size, 1, MENU_TEXT_2, 0.25, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], Social_TextSize(), text, MENU_TEXT_2, 0.6, 0);
	sui_pop_frame();
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
};

void(vector pos, vector size, string title) GBank_Panel =
{
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill(pos, size, MENU_BG_DARK, 0.5, 0);
	sui_border_box(pos, size, 1, MENU_BORDER, 0.3, 0);
	Social_Text(pos + [UI(6), UI(4)], title);
};

void(float view) GBank_SetView =
{
	if (gbc_view == view)
		return;
	gbc_view = view;
	gbc_sel_slot = -1;
	gbc_sel_bank = "";
	gbc_rename_tab = -1;
	gbc_bank_scroll = '0 0 0';
	gbc_drag_from = GBANK_DRAG_NONE;
	gbc_drag_active = FALSE;
	sendevent("GBankView", "f", view);
	gbc_ask_next = cltime + 0.5;
	localsound("menu/menu_next.wav");
};

// =========================================================
// DRAG AND DROP
// =========================================================

void() GBank_DragReset =
{
	gbc_drag_from = GBANK_DRAG_NONE;
	gbc_drag_active = FALSE;
	gbc_drag_item = "";
	gbc_drag_slot = -1;
};

// Start a clean session when the player asks for the guild bank (the "Guild Bank" buttons in
// cl_npc.qc). This must run at the click, not on the first frame the screen is drawn: the server's
// INFO / TAB packets can arrive in the same frame the menu opens, and resetting on that first draw
// used to wipe the tab contents the server had just sent (the screen then stayed on "Loading ..."
// until the player switched tabs).
void() GBank_BeginOpen =
{
	gbc_received = FALSE; // show "Opening the guild bank ..." until the server answers
	gbc_guild = "";
	gbc_view = 0;
	gbc_tab_shown = -1; // don't show the last visit's contents
	gbc_sel_slot = -1;
	gbc_sel_bank = "";
	gbc_sel_inv = "";
	gbc_in_amount = "";
	gbc_cur_amount = 0;
	gbc_in_gold = "";
	gbc_cur_gold = 0;
	gbc_rename_tab = -1;
	gbc_bank_scroll = '0 0 0';
	gbc_inv_scroll = '0 0 0';
	gbc_log_scroll = '0 0 0';
	GBank_DragReset();
};

// Item tooltip while the row is hovered, as in the inventory and the shop: description, what it would change on you,
// and how many there are. Not while something is being dragged.
void(string rid, string item, float count) GBank_RowTooltip =
{
	string tid;

	if (gbc_drag_active || !cursor_mode)
		return;
	if (!sui_is_hovered(rid))
		return;
	tid = strcat("gbank/", item);
	if (tid != tt_cache_id) // read the item file once per item, not every frame
	{
		tt_cache_id = tid;
		tt_cache = Tooltip_ItemText(string_remove_spaces(item));
		if (tt_cache == "")
			tt_cache = strcat("^5", item, "\n");
	}
	tt_contents = strcat(tt_cache, EquipCompare_Text(string_remove_spaces(item)));
	if (count > 1)
		tt_contents = strcat(tt_contents, sprintf("\n^7Stack of ^2%g\n", count));
	tt_clear_finished = time + 0.1; // cl_player.qc clears it when nothing renews it
};

// Call for each row right after its Social_Row: a mouse press on the row starts a (possible) drag
void(string id, float from, string item, float slot) GBank_DragCheckRow =
{
	if (gbc_drag_from != GBANK_DRAG_NONE)
		return;
	if (!_cursor_is_mouse_active)
		return; // keyboard "confirm" also holds, but never drags
	if (!sui_click_held())
		return;
	if (!sui_is_held(id))
		return;

	gbc_drag_from = from;
	gbc_drag_active = FALSE;
	gbc_drag_item = item;
	gbc_drag_slot = slot;
	gbc_drag_view = gbc_view;
	gbc_drag_start = _cursor_click;
};

float(vector pos, vector size) GBank_CursorIn =
{
	return is_2dpoint_in_bbox(_cursor_position, pos, size);
};

// The panel the current drag can be dropped on (screen coordinates), FALSE if none
float(__inout vector pos, __inout vector size) GBank_DropTarget =
{
	if (gbc_drag_from == GBANK_DRAG_BANK)
	{
		pos = gbc_inv_box_pos;
		size = gbc_inv_box_size;
		return TRUE;
	}
	if (gbc_drag_from == GBANK_DRAG_INV)
	{
		pos = gbc_bank_box_pos;
		size = gbc_bank_box_size;
		return TRUE;
	}
	return FALSE;
};

// Once per frame after both lists (GBank_DrawTabView): start the drag when the mouse has moved,
// drop it when the button comes up
void() GBank_UpdateDrag =
{
	vector tpos = '0 0 0';
	vector tsize = '0 0 0';
	float found;
	float i;

	if (gbc_drag_from == GBANK_DRAG_NONE)
		return;

	if (gbc_drag_view != gbc_view)
	{
		GBank_DragReset(); // the view changed under it
		return;
	}

	if (sui_click_held())
	{
		if (!gbc_drag_active)
		{
			if (vlen(_cursor_position - gbc_drag_start) >= GBANK_DRAG_START)
				gbc_drag_active = TRUE;
		}
		return;
	}

	// Button released: a plain click only selects the row (Social_Row did that)
	if (!gbc_drag_active)
	{
		GBank_DragReset();
		return;
	}

	if (GBank_DropTarget(tpos, tsize))
	{
		if (GBank_CursorIn(tpos, tsize))
		{
			if (gbc_drag_from == GBANK_DRAG_BANK)
			{
				// still the same item in that slot?
				if (gbc_tab_shown == gbc_view)
				{
					if (gbc_item[gbc_drag_slot] == gbc_drag_item)
					{
						sendevent("GBankWithdraw", "sff", gbc_drag_item, gbc_drag_slot, stof(gbc_in_amount));
						localsound("menu/menu_next.wav");
					}
				}
			}
			else
			{
				// still carrying it?
				found = FALSE;
				for (i = 0; i < inv_count; i++)
				{
					if (inventory[i] == gbc_drag_item)
					{
						if (inventory_count[i] > 0)
							found = TRUE;
					}
				}
				if (found)
				{
					sendevent("GBankDeposit", "sf", gbc_drag_item, stof(gbc_in_amount));
					localsound("menu/menu_next.wav");
				}
			}
		}
	}

	GBank_DragReset();
};

// The dragged item's icon under the mouse. Screen coordinates, call outside every sui frame.
void() GBank_DrawDrag =
{
	vector isize;

	if (!gbc_drag_active)
		return;
	if (gbc_drag_from == GBANK_DRAG_NONE)
		return;

	isize = [UI(LIST_ICON_SIZE), UI(LIST_ICON_SIZE)] * 1.5;
	drawfill(_cursor_position - isize * 0.5 - '1 1 0', isize + '2 2 0', MENU_BG_DARK, 0.7, 0);
	Icon_Draw(_cursor_position - isize * 0.5, isize, gbc_drag_item, FALSE);
};

// =========================================================
// TAB VIEW: bank items | your inventory
// =========================================================

void(vector wsize) GBank_DrawTabView =
{
	vector lpos = [UI(10), UI(52)];
	vector psize = [UI(255), UI(200)];
	vector rpos = [UI(275), UI(52)];
	vector row_size = [psize_x - UI(14), UI(LIST_ICON_ROW)]; // icon rows, like the inventory screen
	vector row;
	float order[GBANK_SLOTS];
	float n = 0;
	float s;
	float i;
	float li;
	float sel;
	float can_take;
	float y;
	string line;
	string rid;
	vector tpos = '0 0 0';
	vector tsize = '0 0 0';

	// The two panels in screen coordinates, for drag and drop
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	gbc_bank_box_pos = lpos;
	gbc_bank_box_size = psize;
	sui_transform_box(gbc_bank_box_pos, gbc_bank_box_size);
	gbc_inv_box_pos = rpos;
	gbc_inv_box_size = psize;
	sui_transform_box(gbc_inv_box_pos, gbc_inv_box_size);

	// ---- the bank's side
	GBank_Panel(lpos, psize, sprintf("^5%s ^8(withdraw: %s)", GBank_TabLabel(gbc_view), GBank_RankPlural(gbc_tabrank[gbc_view])));

	if (gbc_tab_shown == gbc_view)
	{
		for (s = 0; s < GBANK_SLOTS; s++)
		{
			if (gbc_item[s] != "")
			{
				order[n] = s;
				n = n + 1;
			}
		}
	}

	// selection still there?
	if (gbc_sel_slot >= 0)
	{
		if (gbc_tab_shown != gbc_view)
			gbc_sel_slot = -1;
		else if (gbc_item[gbc_sel_slot] != gbc_sel_bank)
			gbc_sel_slot = -1;
	}

	if (gbc_tab_shown != gbc_view)
	{
		Social_Text(lpos + [UI(8), UI(22)], "^8Loading ...");
		// The server drops a click that comes right after another one: ask again until the tab is here (2026-12-29, it said
		// "Loading ..." until you left the bank)
		if (cltime > gbc_ask_next || gbc_ask_next > cltime + 2)
		{
			gbc_ask_next = cltime + 0.5;
			sendevent("GBankView", "f", gbc_view);
		}
	}
	else if (!n)
		Social_Text(lpos + [UI(8), UI(22)], "^8This tab is empty.");

	sui_list_view_begin("gb_bank_list", lpos + [UI(2), UI(18)], psize - [UI(4), UI(20)], row_size, n, gbc_bank_scroll, [UI(4), UI(4)]);
	while ((li = sui_list_item(row)) >= 0)
	{
		s = order[li];
		sel = (gbc_sel_slot == s);
		rid = strcat("gb_bank_", ftos(s));
		if (Social_Row(rid, row, row_size, sel))
		{
			gbc_sel_slot = s;
			gbc_sel_bank = gbc_item[s];
			gbc_sel_inv = "";
			localsound("menu/menu_next.wav");
		}
		GBank_DragCheckRow(rid, GBANK_DRAG_BANK, gbc_item[s], s);
		GBank_RowTooltip(rid, gbc_item[s], gbc_count[s]);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		List_DrawIcon(row, gbc_item[s], FALSE);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		line = sprintf("^7%s ^7[^2%g^7]", gbc_item[s], gbc_count[s]);
		Social_Text(row + [UI(LIST_ICON_TEXT_X), UI(6)], Social_Fit(line, row_size_x - UI(LIST_ICON_TEXT_X) - UI(4)));
	}
	sui_list_view_end();

	// ---- your inventory
	GBank_Panel(rpos, psize, "^5Your inventory ^8(drag items across)");

	if (gbc_sel_inv != "")
	{
		sel = FALSE;
		for (i = 0; i < inv_count; i++)
		{
			if (inventory[i] == gbc_sel_inv)
			{
				if (inventory_count[i] > 0)
					sel = TRUE;
			}
		}
		if (!sel)
			gbc_sel_inv = "";
	}

	if (!inv_count)
		Social_Text(rpos + [UI(8), UI(22)], "^8You carry nothing.");

	sui_list_view_begin("gb_inv_list", rpos + [UI(2), UI(18)], psize - [UI(4), UI(20)], row_size, inv_count, gbc_inv_scroll, [UI(4), UI(4)]);
	while ((li = sui_list_item(row)) >= 0)
	{
		sel = (gbc_sel_inv == inventory[li]);
		rid = strcat("gb_inv_", ftos(li));
		if (Social_Row(rid, row, row_size, sel))
		{
			gbc_sel_inv = inventory[li];
			gbc_sel_slot = -1;
			gbc_sel_bank = "";
			localsound("menu/menu_next.wav");
		}
		GBank_DragCheckRow(rid, GBANK_DRAG_INV, inventory[li], -1);
		GBank_RowTooltip(rid, inventory[li], inventory_count[li]);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		List_DrawIcon(row, inventory[li], FALSE);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		line = sprintf("^5%s ^7[^2%g^7]", inventory[li], inventory_count[li]);
		Social_Text(row + [UI(LIST_ICON_TEXT_X), UI(6)], Social_Fit(line, row_size_x - UI(LIST_ICON_TEXT_X) - UI(4)));
	}
	sui_list_view_end();

	// ---- drag and drop: light up the panel it can go to, drop it on release
	if (gbc_drag_active)
	{
		if (GBank_DropTarget(tpos, tsize))
		{
			if (GBank_CursorIn(tpos, tsize))
				drawfill(tpos, tsize, MENU_HIGHLIGHT, 0.12, 0);
			// outline in screen coordinates
			drawfill(tpos, [tsize_x, 2], MENU_HIGHLIGHT, 0.9, 0);
			drawfill(tpos + [0, tsize_y - 2], [tsize_x, 2], MENU_HIGHLIGHT, 0.9, 0);
			drawfill(tpos, [2, tsize_y], MENU_HIGHLIGHT, 0.9, 0);
			drawfill(tpos + [tsize_x - 2, 0], [2, tsize_y], MENU_HIGHLIGHT, 0.9, 0);
		}
	}
	GBank_UpdateDrag();

	// ---- amount + Take / Store
	y = UI(258);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(12), y + UI(5)], "^7Amount");
	GBank_Field("gb_in_amount", [UI(60), y], [UI(60), UI(18)], 9, gbc_in_amount, gbc_cur_amount);
	Social_Text([UI(125), y + UI(5)], "^8(empty = all)");

	can_take = (gbc_sel_slot >= 0);
	if (can_take)
	{
		if (gbc_rank < gbc_tabrank[gbc_view])
			can_take = FALSE;
		if (gbc_items_left == 0)
			can_take = FALSE;
	}

	if (can_take)
	{
		if (my_button("gb_take", [UI(205), y], [UI(60), UI(18)], "Take", ""))
			sendevent("GBankWithdraw", "sff", gbc_sel_bank, gbc_sel_slot, stof(gbc_in_amount));
	}
	else
		GBank_DisabledButton([UI(205), y], [UI(60), UI(18)], "Take");

	if (gbc_sel_inv != "")
	{
		if (my_button("gb_store", [UI(275), y], [UI(60), UI(18)], "Store", ""))
			sendevent("GBankDeposit", "sf", gbc_sel_inv, stof(gbc_in_amount));
	}
	else
		GBank_DisabledButton([UI(275), y], [UI(60), UI(18)], "Store");

	// What the selection / your rank allows
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (gbc_rank < gbc_tabrank[gbc_view])
		line = sprintf("^1Only %s can take items from this tab.", GBank_RankPlural(gbc_tabrank[gbc_view]));
	else if (gbc_items_left == GBANK_UNLIMITED)
		line = "^7Withdrawals left today: ^2Unlimited";
	else if (gbc_items_left <= 0)
		line = "^1You have no withdrawals left today.";
	else
		line = sprintf("^7Withdrawals left today: ^2%g", gbc_items_left);
	Social_Text([UI(345), y + UI(5)], Social_Fit(line, wsize_x - UI(355)));
};

// =========================================================
// LOG VIEW
// =========================================================

void(vector wsize) GBank_DrawLogView =
{
	vector lpos = [UI(10), UI(52)];
	vector lsize = [wsize_x - UI(20), UI(224)];
	vector row_size = [lsize_x - UI(14), UI(13)];
	vector row;
	float li;

	GBank_Panel(lpos, lsize, sprintf("^5Transactions ^8(the latest %g)", GBANK_LOG_MAX));

	if (!gbc_log_count)
		Social_Text(lpos + [UI(8), UI(22)], "^8Nothing has happened yet.");

	sui_list_view_begin("gb_log_list", lpos + [UI(2), UI(18)], lsize - [UI(4), UI(20)], row_size, gbc_log_count, gbc_log_scroll, [UI(4), UI(4)]);
	while ((li = sui_list_item(row)) >= 0)
	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Social_Text(row + [UI(4), UI(2)], Social_Fit(gbc_log[li], row_size_x - UI(8)));
	}
	sui_list_view_end();
};

// =========================================================
// SETTINGS VIEW (Guild Master)
// =========================================================

// "[<] value [>]" for one daily limit
void(string id, vector pos, float rank, float kind, float value) GBank_LimitStepper =
{
	float step = GBank_StepOf(kind, value);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (step > 0)
	{
		if (my_button(strcat(id, "_dn"), pos, [UI(18), UI(16)], "<", ""))
			sendevent("GBankSetLimit", "fff", rank, kind, GBank_StepValue(kind, step - 1));
	}
	else
		GBank_DisabledButton(pos, [UI(18), UI(16)], "<");

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text(pos + [UI(24), UI(4)], strcat("^3", GBank_LimitText(value)));

	if (step < GBANK_STEPS - 1)
	{
		if (my_button(strcat(id, "_up"), pos + [UI(85), 0], [UI(18), UI(16)], ">", ""))
			sendevent("GBankSetLimit", "fff", rank, kind, GBank_StepValue(kind, step + 1));
	}
	else
		GBank_DisabledButton(pos + [UI(85), 0], [UI(18), UI(16)], ">");
};

void() GBank_SaveTabName =
{
	if (gbc_rename_tab < 0)
		return;
	sendevent("GBankRenameTab", "fs", gbc_rename_tab, GBank_CleanTabName(gbc_in_tabname));
	gbc_rename_tab = -1;
	localsound("menu/menu_next.wav");
};

// Buy the next tab with gold from the guild bank (Guild Master only). Every tab costs more, see GBank_TabCost (enums.qc).
void(vector pos, vector size) GBank_BuyTabButton =
{
	float cost;
	string label;

	if (gbc_rank != GUILD_RANK_LEADER || gbc_tabs >= GBANK_TABS)
		return;
	cost = GBank_TabCost(gbc_tabs);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (gbc_gold >= cost)
	{
		label = sprintf("Buy tab %g of %g: ^3%gg", gbc_tabs + 1, GBANK_TABS, cost);
		if (my_button("gb_buytab", pos, size, label, ""))
			sendevent("GBankBuyTab", "");
	}
	else
		GBank_DisabledButton(pos, size, sprintf("Tab %g: needs %g guild gold", gbc_tabs + 1, cost));
};

void(vector wsize) GBank_DrawSettingsView =
{
	float r;
	float t;
	float y;
	float nextrank;
	string rname;

	GBank_Panel([UI(10), UI(52)], [wsize_x - UI(20), UI(292)], "^5Daily limits ^8(the Guild Master has none)");

	for (r = GUILD_RANK_OFFICER; r >= GUILD_RANK_MEMBER; r--)
	{
		y = UI(74) + (GUILD_RANK_OFFICER - r) * UI(22);
		if (r == GUILD_RANK_OFFICER)
			rname = "^5Officers";
		else
			rname = "^7Members";

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Social_Text([UI(20), y + UI(4)], rname);
		Social_Text([UI(85), y + UI(4)], "^7Gold / day");
		GBank_LimitStepper(sprintf("gb_lg_%g", r), [UI(150), y], r, GBANK_LIMIT_GOLD, gbc_limit_gold[r]);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Social_Text([UI(285), y + UI(4)], "^7Withdrawals / day");
		GBank_LimitStepper(sprintf("gb_li_%g", r), [UI(395), y], r, GBANK_LIMIT_ITEMS, gbc_limit_items[r]);
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	Social_Text([UI(16), UI(126)], "^5Tabs ^8(everyone in the guild can store items in every tab)");

	for (t = 0; t < gbc_tabs; t++)
	{
		y = UI(142) + t * UI(21);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

		if (gbc_rename_tab == t)
		{
			GBank_Field("gb_in_tabname", [UI(20), y], [UI(140), UI(16)], GBANK_TABNAME_MAX, gbc_in_tabname, gbc_cur_tabname);
			if (my_button("gb_tabname_save", [UI(165), y], [UI(45), UI(16)], "^2Save", ""))
				GBank_SaveTabName();
			if (GBank_Submitted("gb_in_tabname"))
				GBank_SaveTabName();
			if (my_button("gb_tabname_cancel", [UI(215), y], [UI(50), UI(16)], "Cancel", ""))
				gbc_rename_tab = -1;
		}
		else
		{
			Social_Text([UI(20), y + UI(4)], Social_Fit(strcat("^7", GBank_TabLabel(t)), UI(140)));
			if (my_button(sprintf("gb_tabname_%g", t), [UI(165), y], [UI(60), UI(16)], "Rename", ""))
			{
				gbc_rename_tab = t;
				gbc_in_tabname = gbc_tabname[t];
				gbc_cur_tabname = strlen(gbc_in_tabname);
			}
		}

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Social_Text([UI(285), y + UI(4)], "^7Can take items");
		nextrank = gbc_tabrank[t] + 1;
		if (nextrank > GUILD_RANK_LEADER)
			nextrank = GUILD_RANK_MEMBER;
		if (my_button(sprintf("gb_tabrank_%g", t), [UI(375), y], [UI(110), UI(16)], GBank_RankPlural(gbc_tabrank[t]), ""))
			sendevent("GBankSetTabRank", "ff", t, nextrank);
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (gbc_tabs < GBANK_TABS)
	{
		Social_Text([UI(16), UI(321)], sprintf("^8The next tab costs ^3%g gold^8 from the guild bank.", GBank_TabCost(gbc_tabs)));
		GBank_BuyTabButton([wsize_x - UI(205), UI(317)], [UI(190), UI(18)]);
	}
	else
		Social_Text([UI(16), UI(321)], "^8The guild bank has all of its tabs.");
};

// =========================================================
// SCREEN (cl_player.qc, player_menu == MENU_GUILDBANK)
// =========================================================

// A button that opens a view, lit up while that view is open
float(string id, vector pos, float w, string label, float open) GBank_TabButton =
{
	if (open)
	{
		sui_fill(pos, [w, UI(16)], MENU_HIGHLIGHT, 0.35, 0);
		sui_fill(pos + [0, UI(16)], [w, UI(2)], MENU_HIGHLIGHT, 1, 0);
	}
	return my_button(id, pos, [w, UI(16)], label, "");
};

void() User_GuildBankScreen =
{
	vector wsz = [UI(540), UI(392)];
	float t;
	float x;
	float y;
	string label;
	string left;

	// The screen starts clean: GBank_BeginOpen does the reset when the player opens it (cl_npc.qc).
	gbc_focus_id = ""; // set again by the field that has the keyboard (GBank_TrackFocus)

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], wsz);

	sui_fill([0, 0], wsz, MENU_BG, 0.75, 0);

	// ---- title
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	if (gbc_guild == "")
		label = "^2Guild Bank";
	else
		label = sprintf("^2<%s> ^7Guild Bank", gbc_guild);
	sui_text([0, UI(5)], MENU_TEXT_MEDIUM * UI_TextScale(), label, MENU_TEXT_1, 1, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (gbc_received)
		Social_Text([UI(10), UI(8)], strcat("^7Rank: ^3", Guild_RankName(gbc_rank)));

	if (!gbc_received)
	{
		Social_Text([UI(12), UI(60)], "^8Opening the guild bank ...");
	}
	else
	{
		// ---- Log, Settings (title line, right)
		if (GBank_TabButton("gb_tab_log", [wsz_x - UI(150), UI(7)], UI(50), "Log", gbc_view == GBANK_VIEW_LOG))
			GBank_SetView(GBANK_VIEW_LOG);
		if (gbc_rank == GUILD_RANK_LEADER)
		{
			if (GBank_TabButton("gb_tab_settings", [wsz_x - UI(95), UI(7)], UI(65), "Settings", gbc_view == GBANK_VIEW_SETTINGS))
				GBank_SetView(GBANK_VIEW_SETTINGS);
		}

		// ---- the tabs, narrower when there are more than fit
		float tabw = min(UI(80), (wsz_x - UI(20) - UI(4) * (gbc_tabs - 1)) / gbc_tabs);
		x = UI(10);
		for (t = 0; t < gbc_tabs; t++)
		{
			if (GBank_TabButton(sprintf("gb_tab_%g", t), [x, UI(28)], tabw, Social_Fit(GBank_TabLabel(t), tabw - UI(6)), gbc_view == t))
				GBank_SetView(t);
			x += tabw + UI(4);
		}

		// ---- the view
		if (gbc_view < GBANK_TABS)
		{
			if (gbc_view >= gbc_tabs)
				gbc_view = 0;
			GBank_DrawTabView(wsz);
		}
		else if (gbc_view == GBANK_VIEW_LOG)
			GBank_DrawLogView(wsz);
		else if (gbc_rank == GUILD_RANK_LEADER)
			GBank_DrawSettingsView(wsz);
		else
			GBank_SetView(0); // lost the rank meanwhile

		// ---- gold (the settings use the whole window)
		if (gbc_view != GBANK_VIEW_SETTINGS)
		{
		y = UI(290);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_fill([UI(10), y - UI(4)], [wsz_x - UI(20), UI(2)], MENU_BORDER, 0.3, 0);

		if (gbc_gold_left == GBANK_UNLIMITED)
			left = "^2Unlimited";
		else
			left = sprintf("^3%g", gbc_gold_left);
		Social_Text([UI(12), y + UI(4)], sprintf("^7Guild gold: ^3%g   ^7Your gold: ^3%g   ^7Gold you can take today: %s", gbc_gold, getstatf(STAT_GOLD), left));

		y = UI(310);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		Social_Text([UI(12), y + UI(5)], "^7Gold");
		GBank_Field("gb_in_gold", [UI(50), y], [UI(100), UI(18)], 9, gbc_in_gold, gbc_cur_gold);
		if (my_button("gb_gold_dep", [UI(158), y], [UI(80), UI(18)], "Deposit", ""))
			sendevent("GBankDepositGold", "s", gbc_in_gold);
		if (gbc_gold_left != 0)
		{
			if (my_button("gb_gold_wd", [UI(243), y], [UI(80), UI(18)], "Withdraw", ""))
				sendevent("GBankWithdrawGold", "s", gbc_in_gold);
		}
		else
			GBank_DisabledButton([UI(243), y], [UI(80), UI(18)], "Withdraw");
		GBank_BuyTabButton([wsz_x - UI(200), y], [UI(190), UI(18)]);
		}
	}

	// ---- bottom buttons
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	if (my_button("npc_leave", [UI(5), UI(-5)], [UI(50), UI(22.5)], "Leave", ""))
		sendevent("ShutDownMenus", "");

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_END]);
	if (my_button("gb_personal", [0, UI(-5)], [UI(100), UI(22.5)], "Personal Bank", ""))
		sendevent("PlayerShowBanking", "");

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	if (my_button("npc_talk", [UI(-5), UI(-5)], [UI(85), UI(22.5)], "Dialogue", ""))
		sendevent("PlayerShowDialogue", "");

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("gb_close", [0, 0], [UI(15), UI(15)], "X", ""))
		sendevent("ShutDownMenus", "");

	sui_frame_9slice([0, 0], wsz, UI(36));
	sui_pop_frame();

	// A drag only lives in a tab view (GBank_UpdateDrag runs there)
	if (!gbc_received)
		GBank_DragReset();
	else if (gbc_view >= GBANK_TABS)
		GBank_DragReset();
	GBank_DrawDrag(); // on top of everything

	gbc_submit_id = ""; // an Enter for a field that wasn't drawn this frame is dropped
	if (GBank_FocusedField() != "")
		sui_hijack_kb_nav(KB_DIR_UP | KB_DIR_DOWN | KB_DIR_LEFT | KB_DIR_RIGHT); // arrows / WASD stay in the field
};

// =========================================================
// INPUT HOOKS (cl_main.qc CSQC_InputEvent)
// =========================================================

// Enter in the tab name field submits it. Called before the UI sees the key. TRUE = used up.
float(float evtype, float scanx) GBank_EnterKey =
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
	if (getstatf(STAT_MENU) != MENU_GUILDBANK)
		return FALSE;

	fid = GBank_FocusedField();
	if (fid != "gb_in_tabname")
		return FALSE;

	if (evtype == IE_KEYDOWN)
		gbc_submit_id = fid;
	return TRUE;
};

// Typing in a guild bank / personal bank text field: keys only type (mouse buttons still click).
// TRUE = used up, the key's bind doesn't run.
float(float player_menu, float scanx) GBank_KeyDown =
{
	if (player_menu != MENU_GUILDBANK)
	{
		if (player_menu != MENU_BANKING)
			return FALSE;
	}
	if (GBank_FocusedField() == "")
		return FALSE;
	if (scanx >= K_MOUSE1)
	{
		if (scanx <= K_MOUSE10)
			return FALSE;
	}
	return TRUE;
};
