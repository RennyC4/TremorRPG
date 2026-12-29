//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false"): never put a call
// with side effects, or an index that's only valid when the left side is true, on the right of them.
//
// Hotbar (2026-12-04, second row 2026-12-27): 22 quick slots for items and spells, like a WoW action bar
//
// - Two rows of small square slots: 1-10 at the bottom, 11-22 (F1-F12) above. To keep the screen clear the upper row
//   only shows the slots that are in use, and is gone while all twelve are empty. It is complete on the screens where
//   things are put on the bar (Hotbar_ShowAll).
// - Keys 1-9 and 0 run "hotbar 1" .. "hotbar 10", F1-F12 "hotbar 11" .. "hotbar 22" (default.cfg; Hotbar_MigrateBinds updates older configs).
//   Using an item slot works like the inventory "Use" button (drink, eat, equip...), a spell slot
//   memorizes the spell like the magic screen "Equip" button. Pressing an equipped weapon / armor
//   slot again takes it off; equipment slots have a 1 s per-slot cooldown (HOTBAR_USE_COOLDOWN).
// - The slots can be clicked whenever the mouse cursor is on (cursor mode or a menu).
// - Binding: "Bind" on an inventory / magic screen row, then click a slot or press its key.
//   Esc or right-click cancels. Right-click a slot on those screens to clear it.
// - The server owns the bindings and saves them with the character (sv_hotbar.qc). It sends the whole
//   bar with CSQC_HOTBAR, including the inventory count of every bound item.
//
// Drawn at the bottom centre between the event log and the chat box, or above the chat box when the
// screen is too narrow for that (4:3, 5:4).
//

float hotbar_type[HOTBAR_SLOTS]; // HOTBAR_EMPTY / HOTBAR_ITEM / HOTBAR_SPELL
string hotbar_name[HOTBAR_SLOTS]; // item name, or spell name without "Spell - "
float hotbar_count[HOTBAR_SLOTS]; // items: how many are in the inventory
float hotbar_flash[HOTBAR_SLOTS]; // time the slot was last used, for the press flash
float hotbar_use_next[HOTBAR_SLOTS]; // equipment slots: not before this time (HOTBAR_USE_COOLDOWN)

// Binding: the item / spell whose "Bind" button was clicked, waiting for a slot
float hotbar_pick_type; // HOTBAR_EMPTY = not binding
string hotbar_pick_name;
float hotbar_pick_menu; // the screen it was started from, binding is cancelled when that screen closes

float hotbar_hover; // slot under the mouse cursor + 1, 0 = none (set while drawing)

// Layout, worked out every frame by Hotbar_Layout
float hotbar_shown; // drawn this frame
float hotbar_top; // top of the bar, texts at the bottom centre go above it (Hotbar_TextBaseline)
vector hotbar_origin; // top-left of slot 1
vector hotbar_origin2; // top-left of slot 11, the upper row
float hotbar_row2; // the upper row takes up room (something is on it, or a screen that shows all of it is open)
float hotbar_showall; // its empty slots are drawn too
vector hotbar_slotsize;
float hotbar_gap;
float hotbar_pad; // inside a slot
float hotbar_fs; // font size of the slot texts

// Key names shown on the slots, refreshed now and then from the real binds
string hotbar_keylabel[HOTBAR_SLOTS];
float hotbar_keylabel_next;

// FPS round 2: per-frame string caches (exact same text, rebuilt only on change).
// hotbar_slot_id: the sui element ids are constant, they were strcat+ftos per slot per frame.
// hotbar_corner_txt: ftos(count) per item slot per frame, keyed on the count.
// hotbar_keyfit: Hotbar_FitChars (a substring+stringwidth loop) per slot per frame, keyed on
// the label, font size, slot width and pad it was fitted for (+ font, like cl_compass.qc).
string hotbar_slot_id[HOTBAR_SLOTS];
string hotbar_corner_txt[HOTBAR_SLOTS];
float hotbar_corner_count[HOTBAR_SLOTS];
string hotbar_keyfit[HOTBAR_SLOTS];
string hotbar_keyfit_src[HOTBAR_SLOTS];
float hotbar_keyfit_fs[HOTBAR_SLOTS];
float hotbar_keyfit_w[HOTBAR_SLOTS];
float hotbar_keyfit_font[HOTBAR_SLOTS];

#define HOTBAR_SIDE_MARGIN 236 // UI units left free on each side: the event log (left) and chat box (right) are 230 wide
#define HOTBAR_SLOT_MAX 26 // slot side, UI units. Two rows of these must stay under the Log Out button of the character screen
#define HOTBAR_SLOT_MIN 21 // smaller than this between the event log and the chat box: use the raised layout
#define HOTBAR_GAP 2
#define HOTBAR_ROW2 (HOTBAR_SLOTS - HOTBAR_ROW1)
#define HOTBAR_FLASH_TIME 0.2

vector HOTBAR_KEY_COLOUR = '1 0.85 0.4';

// =========================================================
// NETWORK
// =========================================================

// CSQC_HOTBAR (cl_main.qc CSQC_Parse_Event)
void() Hotbar_Parse =
{
	float i;
	float n = readbyte(); // only the slots that changed

	while (n-- > 0)
	{
		i = readbyte();
		hotbar_type[i] = readbyte();
		hotbar_name[i] = "";
		hotbar_count[i] = 0;

		if (hotbar_type[i] != HOTBAR_EMPTY)
			hotbar_name[i] = readstring();
		if (hotbar_type[i] == HOTBAR_ITEM)
			hotbar_count[i] = readfloat();
	}
};

// =========================================================
// STATE
// =========================================================

// Holding / wearing it (from the equipment stats)
float(string itemname) Hotbar_IsEquipped =
{
	if (itemname == "" || itemname == "None" || itemname == "Unarmed" || itemname == "Empty")
		return FALSE;

	return (getstats(STAT_MAINHAND) == itemname || getstats(STAT_OFFHAND) == itemname
		|| getstats(STAT_ARMORNAME) == itemname || getstats(STAT_HELMETNAME) == itemname
		|| getstats(STAT_GREAVESNAME) == itemname || getstats(STAT_CAPENAME) == itemname || getstats(STAT_BOOTSNAME) == itemname
		|| getstats(STAT_SHOULDERSNAME) == itemname || getstats(STAT_GLOVESNAME) == itemname
		|| getstats(STAT_RING1NAME) == itemname || getstats(STAT_RING2NAME) == itemname || getstats(STAT_NECKLACENAME) == itemname);
};

// Pressing the slot again takes this item off. The starter armor has nothing under it and arrows are
// consumed rather than returned, so neither is a toggle (same rule as the server, sv_hotbar.qc).
float(string itemname) Hotbar_TogglesUnequip =
{
	if (itemname == "" || itemname == "Plain Clothes")
		return FALSE;
	if (strstrofs(strtolower(itemname), "arrow", 0) != -1)
		return FALSE;
	return Hotbar_IsEquipped(itemname);
};

// Count in the client's copy of the inventory (sent while the inventory screen is open)
float(string itemname) Hotbar_InventoryCount =
{
	float i;

	for (i = 0; i < inv_count && i < MAX_INVENTORY; i++)
	{
		if (inventory[i] == itemname)
			return inventory_count[i];
	}
	return 0;
};

// TRUE while this item / spell is waiting for a slot (the inventory / magic screens highlight its "Bind" button)
float(float type, string name) Hotbar_IsPicking =
{
	return (hotbar_pick_type != HOTBAR_EMPTY && hotbar_pick_type == type && hotbar_pick_name == name);
};

// Returns TRUE if a binding was cancelled
float() Hotbar_CancelPick =
{
	if (hotbar_pick_type == HOTBAR_EMPTY)
		return FALSE;

	hotbar_pick_type = HOTBAR_EMPTY;
	hotbar_pick_name = "";
	return TRUE;
};

// "Bind" button: start choosing a slot for this item / spell, or stop if it already was
void(float type, string name) Hotbar_TogglePick =
{
	if (Hotbar_IsPicking(type, name))
	{
		Hotbar_CancelPick();
		return;
	}

	hotbar_pick_type = type;
	hotbar_pick_name = name;
	hotbar_pick_menu = getstatf(STAT_MENU);
	if (pad_active)
	{
		deactivate_mouse_cursor();
		sui_focus("hotbar_slot0"); // straight to the hotbar
	}
};

// Bind an item / spell to a slot. Used by the pick flow (Hotbar_Assign, below) and by drag
// and drop (InvDrag_Update, cl_hud.qc): the same event and optimistic local assign as the
// click flow, so a refused bind reverts the same way when the server re-sends the real bar.
// No dedupe: the server overwrites only the target slot, and the click flow also allows one
// binding on two slots.
void(float type, string name, float slot) Hotbar_Bind =
{
	if (type == HOTBAR_SPELL)
		name = Hotbar_SpellName(name);

	sendevent("HotbarSet", "ffs", slot, type, name);

	// Show it right away, the server answers with the real bar (and reverts it if it was refused)
	hotbar_type[slot] = type;
	hotbar_name[slot] = name;
	hotbar_count[slot] = (type == HOTBAR_ITEM) ? Hotbar_InventoryCount(name) : 0;
	hotbar_flash[slot] = time;
};

// Dragged from one slot to another (InvDrag_Update, cl_hud.qc): the two change places
void(float slot) Hotbar_ClearSlot;
void(float a, float b) Hotbar_Swap =
{
	float t = hotbar_type[a], u = hotbar_type[b];
	string n = hotbar_name[a], m = hotbar_name[b];

	if (a == b || t == HOTBAR_EMPTY)
		return;
	Hotbar_Bind(t, n, b);
	if (u == HOTBAR_EMPTY)
		Hotbar_ClearSlot(a);
	else
		Hotbar_Bind(u, m, a);
};

// Bind the item / spell being picked to a slot
void(float slot) Hotbar_Assign =
{
	float type = hotbar_pick_type;
	string name = hotbar_pick_name;

	Hotbar_CancelPick();

	Hotbar_Bind(type, name, slot);
};

// Empty a slot (right-click on the inventory / magic screens)
void(float slot) Hotbar_ClearSlot =
{
	if (hotbar_type[slot] == HOTBAR_EMPTY)
		return;

	sendevent("HotbarSet", "ffs", slot, HOTBAR_EMPTY, "");

	hotbar_type[slot] = HOTBAR_EMPTY;
	hotbar_name[slot] = "";
	hotbar_count[slot] = 0;
};

// Key press ("hotbar N") or click on a slot. slot: 0-21.
void(float slot) Hotbar_Activate =
{
	float player_menu = getstatf(STAT_MENU);

	if (!getstatf(STAT_LOGGEDIN) || player_menu == MENU_LOGIN || player_menu == MENU_CHARSELECT)
		return;

	// Choosing a slot for an item / spell: this is the slot
	if (hotbar_pick_type != HOTBAR_EMPTY)
	{
		Hotbar_Assign(slot);
		return;
	}

	if (!Hotbar_MenuAllows(player_menu) || getstatf(STAT_HEALTH) <= 0)
		return;
	if (hotbar_type[slot] == HOTBAR_EMPTY)
		return;

	// Equipment slots toggle (press again to unequip) with a one second cooldown per slot, so a
	// double-tap or key repeat can't flicker it. Mirrors the server guard in CSEv_HotbarUse_f.
	float equipment = FALSE;
	if (hotbar_type[slot] == HOTBAR_ITEM)
		equipment = (Item_EquipSlot(hotbar_name[slot]) != EQUIP_NONE);
	if (equipment)
	{
		if (hotbar_use_next[slot] > time)
			return;
		hotbar_use_next[slot] = time + HOTBAR_USE_COOLDOWN;
	}

	hotbar_flash[slot] = time;

	// The server equips an item in the inventory, or unequips it when it is already worn
	sendevent("HotbarUse", "f", slot);
};

// "hotbar N" console command, N = 1..22 (cl_main.qc CSQC_ConsoleCommand)
void(string arg) Hotbar_Command =
{
	float n = stof(arg);

	if (n < 1 || n > HOTBAR_SLOTS || n != floor(n))
	{
		print(sprintf("usage: hotbar <1-%g>\n", HOTBAR_SLOTS));
		return;
	}
	Hotbar_Activate(n - 1);
};

// Right mouse button down (cl_main.qc CSQC_InputEvent). Returns TRUE if the hotbar used the click.
float(float player_menu) Hotbar_RightClick =
{
	if (player_menu != MENU_INVENTORY && player_menu != MENU_MAGIC)
		return FALSE;

	// Cancels choosing a slot
	if (Hotbar_CancelPick())
		return TRUE;

	// Clears the slot under the cursor (nested: && doesn't short-circuit, hotbar_type[-1] would be read)
	if (hotbar_hover > 0)
	{
		if (hotbar_type[hotbar_hover - 1] != HOTBAR_EMPTY)
		{
			Hotbar_ClearSlot(hotbar_hover - 1);
			return TRUE;
		}
	}
	return FALSE;
};

// Old configs bound 1-9 to "impulse 1-9" (only impulse 1 did anything: a developer / cheat helper, still
// available as "impulse 1" in the console). Move those keys, and an unbound 0, to the hotbar.
// Keys bound to anything else are left alone. Called from CSQC_WorldLoaded.
// Also unbinds the removed quick_health / quick_mana commands (z / x), potions go on the hotbar now.
void() Hotbar_MigrateBinds =
{
	float n;
	float keynum;
	string keyname;
	string current;

	for (n = 1; n <= HOTBAR_ROW1; n++)
	{
		keyname = (n == HOTBAR_ROW1) ? "0" : ftos(n);
		keynum = stringtokeynum(keyname);
		if (keynum < 0)
			continue;

		current = getkeybind(keynum);
		if (current == "" || current == strcat("impulse ", ftos(n)))
			localcmd(sprintf("bind %s \"hotbar %g\"\n", keyname, n));
	}

	// F1-F12 for the upper row. They were reserved and unbound before 2026-12-27, and old configs had help / screenshot on
	// them, so the first time they are all taken. After that only a free key gets its slot, and only if no other key has it
	float first = !cvar("tremor_fkeys_set");
	for (n = HOTBAR_ROW1 + 1; n <= HOTBAR_SLOTS; n++)
	{
		current = getkeybind(K_F1 + n - HOTBAR_ROW1 - 1);
		if (first || (current == "" && tokenize(findkeysforcommandex(sprintf("hotbar %g", n))) == 0))
			localcmd(sprintf("bind F%g \"hotbar %g\"\n", n - HOTBAR_ROW1, n));
	}
	if (first)
	{
		localcmd("seta tremor_fkeys_set 1\n");
		cvar_set("tremor_fkeys_set", "1");
	}

	_sui_unbind("quick_health"); // sui_sys.qc: unbinds every key bound to the command
	_sui_unbind("quick_mana");
};

// Called at the start of Player_Screen every frame
void(float player_menu) Hotbar_BeginFrame =
{
	hotbar_shown = FALSE;
	hotbar_hover = 0;

	// Binding only lasts while the screen it was started from is open
	if (hotbar_pick_type != HOTBAR_EMPTY && (player_menu != hotbar_pick_menu || getstatf(STAT_HEALTH) <= 0))
		Hotbar_CancelPick();
};

// Texts drawn at the bottom centre of the screen (casting, bonfire) use this as their bottom edge
float() Hotbar_TextBaseline =
{
	if (hotbar_shown)
		return hotbar_top;
	return g_height;
};

// =========================================================
// LAYOUT
// =========================================================

// Every slot of the upper row is drawn on the screens where items and spells are put on the bar
float() Hotbar_ShowAll =
{
	float m = getstatf(STAT_MENU);
	return (m == MENU_INVENTORY || m == MENU_MAGIC || m == MENU_CHARACTER || hotbar_pick_type != HOTBAR_EMPTY);
};

void() Hotbar_Layout =
{
	float gap = UI(HOTBAR_GAP);
	float gaps = gap * (HOTBAR_ROW2 - 1);
	float left_edge = UI(HOTBAR_SIDE_MARGIN);
	float right_edge = g_width - UI(HOTBAR_SIDE_MARGIN);
	float side;
	float total;
	float left;
	float bottom;
	float i;

	hotbar_fs = max(4.5, UI(8));
	hotbar_pad = UI(1.5);
	hotbar_gap = gap;

	hotbar_showall = Hotbar_ShowAll();
	hotbar_row2 = hotbar_showall;
	for (i = HOTBAR_ROW1; i < HOTBAR_SLOTS; i++)
	{
		if (hotbar_type[i] != HOTBAR_EMPTY)
			hotbar_row2 = TRUE;
	}

	// The memorized spell's name is drawn right of the mana bar (cl_hud.qc Draw_Mana), keep clear of it
	string spellname = getstats(STAT_SPELLEQUIPPED);
	if (spellname != "")
		left_edge = max(left_edge, UI(178) + stringwidth(spellname, FALSE, MENU_TEXT_SMALL) + UI(6));

	// Sized for the longer upper row, also while it is hidden: the slots don't change size when it appears
	side = min(UI(HOTBAR_SLOT_MAX), (right_edge - left_edge - gaps) / HOTBAR_ROW2);

	if (side >= UI(HOTBAR_SLOT_MIN))
	{
		// Between the event log and the chat box, just above the exp bar.
		// Centred on the screen when that fits, otherwise pushed right of the spell name.
		total = side * HOTBAR_ROW2 + gaps;
		left = min(max(left_edge, (g_width - total) * 0.5), right_edge - total);
		bottom = g_height * 0.99 - UI(5); // the exp bar starts at 99% (Draw_Exp)
	}
	else
	{
		// Narrow screens: above the chat box (its top is at g_height - UI(107), Draw_ChatLog), right of the event log
		left_edge = UI(HOTBAR_SIDE_MARGIN);
		right_edge = g_width - UI(8);
		side = min(UI(HOTBAR_SLOT_MAX), (right_edge - left_edge - gaps) / HOTBAR_ROW2);
		total = side * HOTBAR_ROW2 + gaps;
		left = left_edge + (right_edge - left_edge - total) * 0.5;
		bottom = g_height - UI(115);
	}

	hotbar_slotsize = [side, side];
	hotbar_origin2 = [left, bottom - side * 2 - gap];
	hotbar_origin = [left + (HOTBAR_ROW2 - HOTBAR_ROW1) * 0.5 * (side + gap), bottom - side];
	hotbar_top = (hotbar_row2 ? hotbar_origin2_y : hotbar_origin_y) - UI(3); // the panel behind the slots
};

// Top-left of slot i
vector(float i) Hotbar_SlotPos =
{
	if (i >= HOTBAR_ROW1)
		return hotbar_origin2 + [(i - HOTBAR_ROW1) * (hotbar_slotsize_x + hotbar_gap), 0];
	return hotbar_origin + [i * (hotbar_slotsize_x + hotbar_gap), 0];
};

// Is slot i on the screen? The main row always, the upper row's empty slots only when all of it is shown
float(float i) Hotbar_SlotVisible =
{
	return (i < HOTBAR_ROW1 || hotbar_showall || hotbar_type[i] != HOTBAR_EMPTY);
};

// Top of the bar for the current screen size, valid before the bar is drawn (quest tracker, cl_hud_quest.qc)
float() Hotbar_LayoutTop =
{
	Hotbar_Layout();
	return hotbar_top;
};

// =========================================================
// DRAG AND DROP (cl_hud.qc InvDrag_*)
// =========================================================

// The hotbar slot under the mouse cursor, or -1. Uses last frame's layout: Hotbar_Draw runs
// after the screens, and the bar doesn't move between frames. (hotbar_shown can't guard this:
// Hotbar_BeginFrame clears it before the screens draw, so it is FALSE when InvDrag_Update runs.)
float() Hotbar_SlotUnderCursor =
{
	float i;
	vector pos;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		if (!Hotbar_SlotVisible(i))
			continue;
		pos = Hotbar_SlotPos(i);
		if (is_2dpoint_in_bbox(_cursor_position, pos, hotbar_slotsize))
			return i;
	}
	return -1;
};

// The size of a slot (for the drag highlight, with Hotbar_SlotPos)
vector() Hotbar_SlotSize =
{
	return hotbar_slotsize;
};

// =========================================================
// TEXT FITTING
// =========================================================

// Longest start of 'text' that fits in maxw (at least one character)
float(string text, vector size, float maxw) Hotbar_FitChars =
{
	float n;
	float len = strlen(text);

	for (n = len; n > 1; n--)
	{
		if (stringwidth(substring(text, 0, n), FALSE, size) <= maxw)
			return n;
	}
	return min(1, len);
};

// =========================================================
// DRAWING
// =========================================================

void(vector pos, vector size, vector colour, float alpha) Hotbar_Box =
{
	drawfill(pos, [size_x, 1], colour, alpha, 0); // top
	drawfill(pos + [0, size_y - 1], [size_x, 1], colour, alpha, 0); // bottom
	drawfill(pos + [0, 1], [1, size_y - 2], colour, alpha, 0); // left
	drawfill(pos + [size_x - 1, 1], [1, size_y - 2], colour, alpha, 0); // right
};

void(vector pos, string text, vector size, vector colour, float alpha) Hotbar_Text =
{
	drawstring(pos + [UI(1), UI(1)], text, size, '0 0 0', alpha, 0); // shadow
	drawstring(pos, text, size, colour, alpha, 0);
};

void() Hotbar_RefreshKeyLabels =
{
	float i;
	float n;

	if (time < hotbar_keylabel_next)
		return;
	hotbar_keylabel_next = time + 0.5;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		n = tokenize(findkeysforcommandex(sprintf("hotbar %g", i + 1)));
		if (n > 0)
			hotbar_keylabel[i] = argv(0);
		else
			hotbar_keylabel[i] = "";
	}
};

// Controller: which button uses slot i. Slots 1-4 are whatever they're bound to (the D-pad), 5-10 are the fixed
// LT combinations (Gamepad_LayerKey, cl_gamepad.qc)
float() Gamepad_LayerShown;
float(float i) Hotbar_PadKey =
{
	switch (i)
	{
	case 4: return K_GP_DPAD_UP;
	case 5: return K_GP_DPAD_RIGHT;
	case 6: return K_GP_DPAD_DOWN;
	case 7: return K_GP_DPAD_LEFT;
	case 8: return K_GP_LSHOULDER;
	case 9: return K_GP_RSHOULDER;
	}
	return Pad_KeyFor(strcat("hotbar ", ftos(i + 1)));
};

void(float i, vector pos, float hovered, string spell_now) Hotbar_DrawSlot =
{
	vector sz = hotbar_slotsize;
	vector fsz = [hotbar_fs, hotbar_fs];
	float pad = hotbar_pad;
	float type = hotbar_type[i];
	string name = hotbar_name[i];
	float active = FALSE; // the memorized spell / an item being held or worn
	float usable = TRUE;
	string corner = ""; // bottom right: stack count, "E" (equipped) or a red "0"
	vector corner_colour = MENU_TEXT_1;

	if (type == HOTBAR_SPELL)
		active = (name == spell_now);
	else if (type == HOTBAR_ITEM)
	{
		active = Hotbar_IsEquipped(name);

		if (hotbar_count[i] > 1)
		{
			if (hotbar_corner_txt[i] == "" || hotbar_corner_count[i] != hotbar_count[i])
			{
				hotbar_corner_count[i] = hotbar_count[i];
				hotbar_corner_txt[i] = ftos(hotbar_count[i]);
			}
			corner = hotbar_corner_txt[i];
		}
		else if (hotbar_count[i] <= 0)
		{
			if (active)
			{
				corner = "E";
				corner_colour = '0.45 1 0.45';
			}
			else
			{
				corner = "0";
				corner_colour = '1 0.3 0.3';
				usable = FALSE;
			}
		}
	}

	// Background
	if (hovered)
		drawfill(pos, sz, MENU_BUTTON + MENU_HIGHLIGHT * 0.25, 0.9, 0);
	else
		drawfill(pos, sz, MENU_BG_DARK, (type == HOTBAR_EMPTY) ? 0.45 : 0.8, 0);

	// Icon (cl_icons.qc), a square centred in the slot. Dimmed when there are none left to use.
	if (type != HOTBAR_EMPTY)
	{
		float icon_side = min(sz_x, sz_y) - pad * 2;
		vector icon_pos = pos + [(sz_x - icon_side) * 0.5, (sz_y - icon_side) * 0.5];
		Icon_Draw(icon_pos, [icon_side, icon_side], name, (type == HOTBAR_SPELL));
		if (!usable)
			drawfill(icon_pos, [icon_side, icon_side], '0 0 0', 0.55, 0);
	}

	// Press flash
	float since = time - hotbar_flash[i];
	if (hotbar_flash[i] > 0 && since >= 0 && since < HOTBAR_FLASH_TIME)
		drawfill(pos, sz, '1 1 1', 0.35 * (1 - since / HOTBAR_FLASH_TIME), 0);

	// Border: double and bright for the active one
	if (active)
	{
		Hotbar_Box(pos, sz, MENU_HIGHLIGHT, 1);
		Hotbar_Box(pos + [1, 1], sz - [2, 2], MENU_HIGHLIGHT, 0.6);
	}
	else
		Hotbar_Box(pos, sz, MENU_BORDER, 0.6);

	// Choosing a slot: every slot pulses
	if (hotbar_pick_type != HOTBAR_EMPTY)
		Hotbar_Box(pos, sz, HOTBAR_KEY_COLOUR, 0.5 + 0.4 * sin(time * 6));

	// Key, top left
	string key = hotbar_keylabel[i];
	if (Pad_Icons() && i < HOTBAR_ROW1)
	{
		// bright = what the D-pad and shoulder buttons do right now (LT switches between 1-4 and 5-10)
		float pad_now = ((i >= 4) == Gamepad_LayerShown());
		Pad_Icon(pos + [1, 1], min(sz_x * 0.46, hotbar_fs * 1.6), Hotbar_PadKey(i), pad_now ? 1 : 0.38);
		if (pad_now && Gamepad_LayerShown())
			Hotbar_Box(pos, sz, HOTBAR_KEY_COLOUR, 0.8);
	}
	else if (key != "")
	{
		float fit_w = sz_x - pad * 2;
		if (hotbar_keyfit_src[i] != key || hotbar_keyfit_fs[i] != hotbar_fs ||
			hotbar_keyfit_w[i] != fit_w || hotbar_keyfit_font[i] != drawfont)
		{
			hotbar_keyfit_font[i] = drawfont;
			hotbar_keyfit_src[i] = key;
			hotbar_keyfit_fs[i] = hotbar_fs;
			hotbar_keyfit_w[i] = fit_w;
			hotbar_keyfit[i] = substring(key, 0, Hotbar_FitChars(key, fsz, fit_w));
		}
		Hotbar_Text(pos + [pad, pad], hotbar_keyfit[i], fsz, HOTBAR_KEY_COLOUR, (type == HOTBAR_EMPTY) ? 0.55 : 1);
	}

	// Count / equipped, bottom right
	if (corner != "")
	{
		float cw = stringwidth(corner, FALSE, fsz);
		Hotbar_Text(pos + [sz_x - pad - cw, sz_y - pad - hotbar_fs], corner, fsz, corner_colour, 1);
	}

	// The name isn't written on the slot any more, the icon shows what it is (full name in the tooltip)
};

// Full name and hints above the slot under the cursor
void(float i, float binding_screen) Hotbar_DrawTooltip =
{
	string line1;
	string line2 = "";
	string line3 = "";
	string line_gs = "";
	vector size = MENU_TEXT_SMALL;
	float type = hotbar_type[i];

	if (type == HOTBAR_EMPTY)
	{
		line1 = "^7Empty slot";
		if (binding_screen)
			line2 = "^8Use \"Bind\" on an item or spell";
	}
	else
	{
		if (type == HOTBAR_SPELL)
		{
			line1 = strcat("^5", hotbar_name[i]);
			line2 = (hotbar_name[i] == getstats(STAT_SPELLEQUIPPED)) ? "^2Memorized" : "^7Spell: click or press the key to memorize";
		}
		else
		{
			line1 = strcat("^7", hotbar_name[i]);
			if (Hotbar_IsEquipped(hotbar_name[i]))
			{
				line2 = "^2Equipped";
				if (Hotbar_TogglesUnequip(hotbar_name[i]))
					line2 = "^2Equipped ^8- press again to unequip";
			}
			else if (hotbar_count[i] <= 0)
				line2 = "^1None left";
			else
				line2 = sprintf("^7In inventory: %g", hotbar_count[i]);
			// per-item Gear Score for equippable items ("" otherwise), minus its trailing newline
			line_gs = ItemGearScore_Text(string_remove_spaces(hotbar_name[i]));
			if (line_gs != "")
				line_gs = substring(line_gs, 0, strlen(line_gs) - 1);
		}
		if (binding_screen)
			line3 = Pad_Icons() ? "^8X to clear" : "^8Right-click to clear";
	}

	float w = max(stringwidth(line1, TRUE, size), max(stringwidth(line2, TRUE, size), max(stringwidth(line3, TRUE, size), stringwidth(line_gs, TRUE, size))));
	float lines = 1 + (line2 != "" ? 1 : 0) + (line3 != "" ? 1 : 0) + (line_gs != "" ? 1 : 0); // a string compare isn't always just 0 / 1
	float line_h = size_y + 2;
	vector box = [w + 8, lines * line_h + 4];

	vector slot_pos = Hotbar_SlotPos(i);
	vector pos;
	pos_x = bound(2, slot_pos_x + (hotbar_slotsize_x - box_x) * 0.5, g_width - box_x - 2);
	pos_y = hotbar_top - box_y - UI(3);

	drawfill(pos, box, MENU_BG_DARK, 0.92, 0);
	Hotbar_Box(pos, box, MENU_BORDER, 0.6);

	vector tpos = pos + [4, 3];
	drawstring(tpos, line1, size, '1 1 1', 1, 0);
	if (line2 != "")
	{
		tpos_y += line_h;
		drawstring(tpos, line2, size, '1 1 1', 1, 0);
	}
	if (line3 != "")
	{
		tpos_y += line_h;
		drawstring(tpos, line3, size, '1 1 1', 1, 0);
	}
	if (line_gs != "")
	{
		tpos_y += line_h;
		drawstring(tpos, line_gs, size, '1 1 1', 1, 0);
	}
};

// "Bind <name>: ..." above the bar while choosing a slot
void() Hotbar_DrawPickPrompt =
{
	string shown = hotbar_pick_name;
	string colour = "^7";

	if (hotbar_pick_type == HOTBAR_SPELL)
	{
		shown = Hotbar_SpellName(shown);
		colour = "^5";
	}

	string msg = strcat("^3Bind ", colour, shown, "^7: click a slot or press its key  ^8(Esc / right-click: cancel)");
	if (Pad_Icons())
		msg = strcat("^3Bind ", colour, shown, "^7: pick a slot and press A  ^8(B: cancel)");
	vector size = MENU_TEXT_SMALL;
	float w = stringwidth(msg, TRUE, size);

	if (w > g_width * 0.95) // shrink to fit narrow screens
	{
		size = size * (g_width * 0.95 / w);
		w = stringwidth(msg, TRUE, size);
	}

	vector pos = [(g_width - w) * 0.5, hotbar_top - size_y - UI(5)];
	drawfill(pos - [4, 2], [w + 8, size_y + 4], MENU_BG_DARK, 0.85, 0);
	drawstring(pos + [1, 1], msg, size, '0 0 0', 1, 0); // shadow
	drawstring(pos, msg, size, '1 1 1', 1, 0);
};

// Draw the bar. Called from Player_Screen (cl_player.qc) during play and on the player's own screens.
void(float player_menu) Hotbar_Draw =
{
	float i;
	float binding_screen = (player_menu == MENU_INVENTORY || player_menu == MENU_MAGIC);
	string spell_now = getstats(STAT_SPELLEQUIPPED);

	Hotbar_Layout();
	Hotbar_RefreshKeyLabels();
	hotbar_shown = TRUE;
	hotbar_hover = 0;

	// Panel behind the slots
	float total_w = hotbar_slotsize_x * HOTBAR_ROW1 + hotbar_gap * (HOTBAR_ROW1 - 1);
	vector panel_pos = hotbar_origin - [UI(3), UI(3)];
	vector panel_size = [total_w + UI(6), hotbar_slotsize_y + UI(6)];
	drawfill(panel_pos, panel_size, MENU_BG, 0.45, 0);
	Hotbar_Box(panel_pos, panel_size, MENU_BORDER, 0.3);
	if (hotbar_showall)
	{
		total_w = hotbar_slotsize_x * HOTBAR_ROW2 + hotbar_gap * (HOTBAR_ROW2 - 1);
		drawfill(hotbar_origin2 - [UI(3), UI(3)], [total_w + UI(6), hotbar_slotsize_y + UI(3)], MENU_BG, 0.45, 0);
	}

	// Full screen frame aligned to the top left, so the click areas below are in screen coordinates
	// whatever alignment the HUD code before this left on the root frame
	sui_push_frame([0, 0], [g_width, g_height]);

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		if (!Hotbar_SlotVisible(i))
			continue;
		vector pos = Hotbar_SlotPos(i);
		if (hotbar_slot_id[i] == "")
			hotbar_slot_id[i] = strcat("hotbar_slot", ftos(i)); // constant: build once, not per frame
		string id = hotbar_slot_id[i];
		float hovered = FALSE;

		// Clickable only while the mouse cursor is on (cursor mode, or a menu turned it on)
		if (cursor_mode)
		{
			sui_action_element(pos, hotbar_slotsize, id, sui_noop);
			hovered = sui_is_hovered(id);
			if (hovered)
				hotbar_hover = i + 1;
			if (binding_screen && hotbar_type[i] != HOTBAR_EMPTY && hotbar_pick_type == HOTBAR_EMPTY)
			{
				float drag_was = invdrag_enabled;
				invdrag_enabled = TRUE;
				InvDrag_Check(id, INVDRAG_HOTBAR, hotbar_name[i], i);
				invdrag_enabled = drag_was;
			}
			if (sui_is_clicked(id) && !(invdrag_from == INVDRAG_HOTBAR && invdrag_active))
				Hotbar_Activate(i);
		}

		Hotbar_DrawSlot(i, pos, hovered, spell_now);
	}

	sui_pop_frame();

	// "LT" on the line between slots 4 and 5: from there on it takes the left trigger
	if (Pad_Icons())
	{
		float lt_h = UI(11);
		Pad_Icon([hotbar_origin_x + 4 * (hotbar_slotsize_x + hotbar_gap) - (hotbar_gap + lt_h) * 0.5, hotbar_origin_y - lt_h * 0.75],
			lt_h, K_GP_LTRIGGER, Gamepad_LayerShown() ? 1 : 0.7);
	}

	if (hotbar_pick_type != HOTBAR_EMPTY)
		Hotbar_DrawPickPrompt();
	else if (hotbar_hover > 0)
		Hotbar_DrawTooltip(hotbar_hover - 1, binding_screen);
};
