//
// NPC Menus for dialogue / buying / selling etc are handled here
//

float(vector startpos, float max_width, string text) UI_DrawWrappedText =
{
	vector pos = startpos;
	vector textsize = MENU_TEXT_SMALL * UI_TextScale(); // scales with the window like the rest of the UI

	float len = strlen(text);
	float i;

	string line = "";
	float lines = 0;

	for (i = 0; i < len; i++)
	{
		string ch = substring(text, i, 1);

		// Manual newline
		if (ch == "\n")
		{
			if (line != "")
			{
				sui_text(pos, textsize, line, MENU_TEXT_1, 1, 0);

				lines += 1;
				pos_y += UI(10);

				line = "";
			}
			continue;
		}

		string test = strcat(line, ch);

		if (stringwidth(test, TRUE, textsize) <= max_width) // measured at the size it's drawn
		{
			line = test;
			continue;
		}

		// Overflow. Find the last space.
		float split = -1;
		float j;

		for (j = strlen(line) - 1; j >= 0; j--)
		{
			if (substring(line, j, 1) == " ")
			{
				split = j;
				break;
			}
		}

		if (split >= 0)
		{
			string left  = substring(line, 0, split);
			string right = substring(line, split + 1, strlen(line) - split - 1);
			//string right = substring(line, split + 1, strlen(line));

			sui_text(pos, textsize, left, MENU_TEXT_1, 1, 0);

			lines += 1;
			pos_y += UI(10);

			// Start next line with the text after the split.
			line = right;

			// Re-process the current character on the new line.
			i--;
		}
		else
		{
			// No spaces at all, hard wrap.
			sui_text(pos, textsize, line, MENU_TEXT_1, 1, 0);

			lines += 1;
			pos_y += UI(10);

			line = "";

			// Re-process current character.
			i--;
		}
	}

	if (line != "")
	{
		sui_text(pos, textsize, line, MENU_TEXT_1, 1, 0);
		lines += 1;
	}

	return lines;
};

//
// NPC Dialogue panel: larger text, wrapped to the panel width and scrolled when long
//

#define NPC_DIALOGUE_MAX_LINES 128

string npc_dialog_line[NPC_DIALOGUE_MAX_LINES];
float npc_dialog_line_y[NPC_DIALOGUE_MAX_LINES];
float npc_dialog_line_count;
float npc_dialog_content_h;

vector npc_dialog_scroll;
float npc_dialog_last_frame;

void(string line, float y) NPC_DialogAddLine =
{
	if (npc_dialog_line_count >= NPC_DIALOGUE_MAX_LINES)
		return;

	npc_dialog_line[npc_dialog_line_count] = line;
	npc_dialog_line_y[npc_dialog_line_count] = y;
	npc_dialog_line_count += 1;
};

// Wraps the dialogue into npc_dialog_line[] and returns how many lines there are.
float(string text, float max_width, vector textsize) NPC_WrapDialogue =
{
	float line_height = textsize_y + UI(3);
	float y = UI(2.5);
	float paragraphs = tokenizebyseparator(text, "\n");
	float p;

	npc_dialog_line_count = 0;

	for (p = 0; p < paragraphs; p++)
	{
		string para = argv(p);
		string line = "";
		float len = strlen(para);
		float i;

		for (i = 0; i < len; i++)
		{
			string ch = substring(para, i, 1);
			string test = strcat(line, ch);

			if (stringwidth(test, TRUE, textsize) <= max_width)
			{
				line = test;
				continue;
			}

			// Overflow. Find the last space on the current line.
			float split = -1;
			float j;

			for (j = strlen(line) - 1; j >= 0; j--)
			{
				if (substring(line, j, 1) == " ")
				{
					split = j;
					break;
				}
			}

			if (split >= 0)
			{
				NPC_DialogAddLine(substring(line, 0, split), y);
				y += line_height;
				line = substring(line, split + 1, strlen(line) - split - 1);

				// Re-process this character on the new line.
				i--;
			}
			else
			{
				if (line == "")
				{
					// A single character wider than the panel: keep it on its own line.
					NPC_DialogAddLine(ch, y);
					y += line_height;
					line = "";
				}
				else
				{
					// No spaces at all: hard wrap, then start the next line with this character.
					NPC_DialogAddLine(line, y);
					y += line_height;
					line = ch;
				}
			}
		}

		if (line != "")
		{
			NPC_DialogAddLine(line, y);
			y += line_height;
		}

		if (p + 1 < paragraphs)
			y += UI(4);
	}

	npc_dialog_content_h = y + UI(2.5);
	return npc_dialog_line_count;
};

//
// Quest Preview Window
//

void() User_NPCQuestPreview =
{
	vector scrsz = [g_width, g_height];
	drawfill('0 0', scrsz, '0 0 0', 0.65);

	//
	// FRAME
	//

	vector pos = [UI(0), UI(0)];
	vector size = [UI(450), UI(350)];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.85, 0);

	//
	// HEADER
	//

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(5), UI(5)], MENU_TEXT_MEDIUM, strcat("^2Quest: ^7", quest_preview_name), MENU_TEXT_1, 1, 0);

	//
	// QUEST DESCRIPTION PANEL
	//

	vector panel_pos = [UI(5), UI(40)];
	vector panel_size = [size_x - UI(10), UI(145)];

	sui_border_box(panel_pos, panel_size, UI(2), MENU_BORDER, 0.3, 0);
	sui_fill(panel_pos, panel_size, MENU_BG_DARK, 0.75, 0);

	//
	// DESCRIPTION TEXT
	//

	sui_push_frame(panel_pos, panel_size);
	sui_clip_to_frame();

	vector text_pos = [UI(5), UI(5)];
	float max_width = 300 * UI_Scale();

	float used = UI_DrawWrappedText(text_pos, max_width, quest_preview_description);

	text_pos_y += used * UI(10);

	//
	// OBJECTIVE
	//

	text_pos_y += UI(8);

	UI_DrawWrappedText(text_pos, max_width, strcat("^3Objective:^7 ", quest_preview_objective));

	sui_reset_clip();
	sui_pop_frame();

	//
	// REWARDS PANEL
	//

	vector reward_pos = [UI(5), UI(195)];
	vector reward_size = [size_x - UI(10), UI(70)];

	sui_border_box(reward_pos, reward_size, UI(2), MENU_BORDER, 0.3, 0);
	sui_fill(reward_pos, reward_size, MENU_BG_DARK, 0.75, 0);

	sui_text([UI(10), UI(200)], MENU_TEXT_SMALL, "^5Rewards", MENU_TEXT_1, 1, 0);

	//
	// REWARD TEXT
	//

	vector reward_text_pos = [UI(10), UI(220)];
	sui_text(reward_text_pos, MENU_TEXT_SMALL, strcat("^7Experience: ^2", ftos(quest_preview_reward_exp)), MENU_TEXT_1, 1, 0);

	reward_text_pos_y += UI(12);

	sui_text(reward_text_pos, MENU_TEXT_SMALL, strcat("^7Gold: ^3", ftos(quest_preview_reward_gold)), MENU_TEXT_1, 1, 0);

	if (quest_preview_reward_item != "")
	{
		reward_text_pos_y += UI(12);

		string item_text;
		item_text = strcat("^7Item: ^5", quest_preview_reward_item);

		if (quest_preview_reward_item_count > 1)
			item_text = strcat(item_text, " x", ftos(quest_preview_reward_item_count));

		sui_text(reward_text_pos, MENU_TEXT_SMALL, item_text, MENU_TEXT_1, 1, 0);
	}

	//
	// LEVEL REQUIREMENT
	//

	sui_text([UI(300), UI(200)], MENU_TEXT_SMALL, strcat("^7Level: ^3", ftos(quest_preview_level)), MENU_TEXT_1, 1, 0);

	//
	// BUTTONS
	//

	vector btn_size = [UI(90), UI(25)];
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);

	sui_set_default_kb_focus("quest_accept"); // the controller starts here
	if (my_button("quest_accept", [UI(5), UI(-5)], btn_size, "Accept", ""))
	{
		sendevent("QuestAccept", "s", quest_preview_id);
		localsound("q_acpt.wav");

		quest_preview_description = "";
	}

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);

	if (my_button("quest_decline", [UI(-5), UI(-5)], btn_size, "Decline", ""))
	{
		sendevent("QuestPreviewCancel", "");
		localsound("menu/menu_next.wav");
	}

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();
};

// Seconds -> "m:ss", or "h:mm:ss" from an hour up
string(float secs) NPC_FormatCooldown =
{
	float h, m, s;
	string out;

	secs = ceil(secs);
	if (secs < 0)
		secs = 0;

	h = floor(secs / 3600);
	m = floor((secs - h * 3600) / 60);
	s = secs - h * 3600 - m * 60;

	if (h > 0)
	{
		out = strcat(ftos(h), ":");
		if (m < 10)
			out = strcat(out, "0");
		out = strcat(out, ftos(m), ":");
	}
	else
		out = strcat(ftos(m), ":");

	if (s < 10)
		out = strcat(out, "0");

	return strcat(out, ftos(s));
};

// Same look as my_button, but dimmed and not clickable
void(vector pos, vector size, string text) NPC_DisabledQuestRow =
{
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BUTTON, 0.3, 0);
	sui_border_box([0, 0], size, 1, MENU_TEXT_2, 0.25, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], MENU_TEXT_SMALL, text, MENU_TEXT_2, 0.6, 0);
	sui_pop_frame();
};

void() User_NPCDialogue =
{
	vector scrsz = [g_width, g_height];
	drawfill('0 0', scrsz, '0 0 0', 0.65);

	//
	// FRAME
	//

	vector pos = [UI(0), UI(0)];
	vector size = [UI(450), UI(375)];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);

	//
	// HEADER
	//

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(2.5), UI(2.5)], MENU_TEXT_MEDIUM, strcat("^1", npc_name), MENU_TEXT_1, 1, 0);

	//
	// BUTTONS
	//

	vector btn_small = [UI(50), UI(22.5)];
	vector btn_large = [UI(85), UI(22.5)];

	//
	// BOTTOM BUTTONS
	//

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);

	// The controller starts on something useful, not on Leave: a quest to hand in, a new one, the shop / bank button
	if (npc_turnin_count > 0)
		sui_set_default_kb_focus("npc_turnin_0");
	else if (npc_available_count > 0)
		sui_set_default_kb_focus("npc_offer_0");
	else if (getstatf(STAT_VENDOR) == 1)
		sui_set_default_kb_focus("npc_buy");
	else if (getstatf(STAT_VENDOR) == 2)
		sui_set_default_kb_focus("npc_bank");
	else if (getstatf(STAT_VENDOR) == 3)
		sui_set_default_kb_focus("npc_wood");
	else if (getstatf(STAT_VENDOR) == 4)
		sui_set_default_kb_focus("npc_barber");
	else if (getstatf(STAT_VENDOR) == 5)
		sui_set_default_kb_focus("npc_smith");
	else if (getstatf(STAT_VENDOR) == 6)
		sui_set_default_kb_focus("npc_wargames");
	if (my_button("npc_leave", [UI(2.5), UI(-2.5)], btn_small, "Leave", ""))
		sendevent("ShutDownMenus", "");

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);

	float buysell = getstatf(STAT_VENDOR);
	if (buysell == 1)
	{
		if (my_button("npc_buy", [UI(-2.5), UI(-2.5)], btn_large, "Buy / Sell", ""))
			sendevent("PlayerShowBuySell", "");
	}
	else if (buysell == 2)
	{
		if (my_button("npc_bank", [UI(-2.5), UI(-2.5)], btn_large, "Banking", ""))
			sendevent("PlayerShowBanking", "");

		// Guild bank, for players in a guild (cl_guildbank.qc)
		if (social_guild != "")
		{
			if (my_button("npc_gbank", [UI(-92.5), UI(-2.5)], btn_large, "Guild Bank", ""))
			{
				GBank_BeginOpen();
				sendevent("PlayerShowGuildBank", "");
			}
		}
	}
	else if (buysell == 3)
	{
		if (my_button("npc_wood", [UI(-2.5), UI(-2.5)], btn_large, "Sell Lumber", ""))
			sendevent("PlayerSellLumber", "");
	}
	else if (buysell == 4)
	{
		if (my_button("npc_barber", [UI(-2.5), UI(-2.5)], btn_large, "Barber", ""))
		{
			barber_price_seen = FALSE; // until CSQC_BARBER_INFO quotes the price
			sendevent("PlayerShowBarber", "");
		}
	}
	else if (buysell == 5)
	{
		if (my_button("npc_smith", [UI(-2.5), UI(-2.5)], btn_large, "Smithing", ""))
			sendevent("PlayerShowSmithing", "");
	}
	else if (buysell == 6)
	{
		if (my_button("npc_wargames", [UI(-2.5), UI(-2.5)], btn_large, "War Games", ""))
			sendevent("WG", "ff", WGO_OPEN, 0);
	}

	//
	// DIALOGUE PANEL
	//

	if (npc_dialog_last_frame < framecount - 1)
		npc_dialog_scroll = '0 0 0';
	npc_dialog_last_frame = framecount;

	float npc_quest_count;
	npc_quest_count = npc_available_count + npc_turnin_count + npc_cooldown_count;

	vector dialogue_pos;
	vector dialogue_size;

	dialogue_pos = [UI(2.5), UI(25)];
	dialogue_size_x = size_x - UI(5);
	// Use the free space under the dialogue when there is no quest list.
	dialogue_size_y = (npc_quest_count > 0) ? UI(150) : UI(300);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_border_box(dialogue_pos, dialogue_size, UI(2), MENU_BORDER, 0.3, 0);

	sui_fill(dialogue_pos, dialogue_size, MENU_BG_DARK, 0.75, 0);

	//
	// DIALOGUE TEXT (larger font, wrapped to the panel and scrollable)
	//

	vector dialogue_textsize;
	dialogue_textsize = MENU_TEXT_SMALL * UI_TextScale() * 1.5;

	float dialogue_scroll_w;
	dialogue_scroll_w = UI(8);
	float max_width;
	max_width = dialogue_size_x - dialogue_scroll_w - UI(5);

	float dialogue_lines;
	dialogue_lines = NPC_WrapDialogue(npc_dialogue, max_width, dialogue_textsize);

	sui_scroll_view_begin("npc_dialogue_scroll", dialogue_pos, dialogue_size, [dialogue_size_x - dialogue_scroll_w, npc_dialog_content_h], npc_dialog_scroll, [dialogue_scroll_w, dialogue_scroll_w]);

	float i;
	for (i = 0; i < dialogue_lines; i++)
		sui_text([UI(2.5), npc_dialog_line_y[i]], dialogue_textsize, npc_dialog_line[i], MENU_TEXT_1, 1, 0);

	sui_scroll_view_end();

	//
	// QUEST PANEL
	//

	if (npc_quest_count > 0)
	{
		vector quest_pos;
		vector quest_size;

		quest_pos = [UI(2.5), dialogue_pos_y + dialogue_size_y + UI(5)];

		quest_size_x = size_x - UI(5);
		quest_size_y = UI(150);

		sui_border_box(quest_pos, quest_size, UI(2), MENU_BORDER, 0.3, 0);
		sui_fill(quest_pos, quest_size, MENU_BG_DARK, 0.75, 0);

		//
		// QUEST LIST
		//

		vector item_pos;
		sui_list_view_begin("npc_quest_list", [quest_pos_x + UI(2), quest_pos_y + UI(2)], [quest_size_x - UI(4), quest_size_y - UI(4)], [UI(180), UI(25)], npc_quest_count, npc_quest_scroll, [UI(8), UI(8)]);

		while ((i = sui_list_item(item_pos)) >= 0)
		{
			//
			// AVAILABLE QUESTS
			//

			if (i < npc_available_count)
			{
				// Repeatable offers get a blue "!", matching the world marker (5); normal stays gold
				if (my_button(strcat("npc_offer_", ftos(i)), item_pos, [UI(180), UI(22.5)], strcat(npc_available_repeatable[i] ? "^5! ^7" : "^3! ^7", npc_available_name[i]), ""))
				{
					localsound("menu/menu_next.wav");
					sendevent("QuestPreview", "s", npc_available_id[i]);
				}
			}

			//
			// TURN INS
			//

			else if (i < npc_available_count + npc_turnin_count)
			{
				float turn_index;
				turn_index = i - npc_available_count;

				// Repeatable turn-ins get a blue "?", matching the world marker (6); normal stays gold
				if (my_button(strcat("npc_turnin_", ftos(turn_index)), item_pos, [UI(180), UI(22.5)], strcat(npc_turnin_repeatable[turn_index] ? "^5?^7 " : "^3?^7 ", npc_turnin_name[turn_index]), ""))
				{
					localsound("q_acpt.wav");
					sendevent("QuestTurnIn", "s", npc_turnin_id[turn_index]);
				}
			}

			//
			// REPEATABLE QUESTS ON COOLDOWN (greyed out, not clickable; the server resends the list when one is ready)
			//

			else
			{
				float cd_index;
				cd_index = i - npc_available_count - npc_turnin_count;

				NPC_DisabledQuestRow(item_pos, [UI(180), UI(22.5)], strcat("! ", npc_cooldown_name[cd_index], "  ", NPC_FormatCooldown(npc_cooldown_end[cd_index] - cltime)));
			}
		}

		sui_list_view_end();
	}

	//
	// CLOSE BUTTON
	//

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("close", [UI(0), UI(0)], [UI(15), UI(15)], "X", ""))
		sendevent("ShutDownMenus", "");

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();
};

//
// Shop screen (redesigned 2026-12-07): your bags on the left, the vendor's wares on the right.
//
// - Icon rows (List_DrawIcon, cl_hud.qc) in scrolling lists, so long inventories no longer run off the window.
// - Every row shows its real price: what one costs you to buy (haggle included), and what the vendor pays
//   for one of yours. Both come from the server (CSQC_SHOP_PRICES, Shop_SendPrices in sv_inventory.qc), so
//   they are exactly what the server will charge / pay. Unaffordable wares show their price in red.
// - Sell sells one, All sells the whole stack (PlayerSellItems). Buy buys one (a bundle of 10 for arrows).
// - Drag and drop: drag one of your items onto the vendor's side to sell the whole stack, drag a ware onto
//   your side to buy one. A press only becomes a drag after the mouse moves 6 px (SHOP_DRAG_START), so
//   clicks are unchanged. Mouse only (keyboard confirm never drags). The ghost under the cursor says what
//   the drop will do and for how much.
// - Hovering a row shows the item's description plus its price. Gold changes flash next to your gold.
//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false").
//

// ---- CSQC_SHOP_PRICES (Shop_ParsePrices)
string shop_buy_item[MAX_VENDOR_STOCK]; // one per vendor stock line
float shop_buy_price[MAX_VENDOR_STOCK];
float shop_buy_count;
string shop_sell_item[MAX_INVENTORY];
float shop_sell_price[MAX_INVENTORY];
float shop_sell_count;

// ---- screen
float shop_last_frame; // framecount the screen was last drawn (opening it starts clean)
vector shop_bag_scroll;
vector shop_ware_scroll;
float shop_gold_last; // gold last frame, for the +/- flash
float shop_gold_delta;
float shop_gold_flash; // time of the last gold change
string shop_hover_id; // tooltip shown this frame (Shop_Tooltip), "" = none

// ---- drag and drop (Shop_UpdateDrag)
#define SHOP_DRAG_NONE 0
#define SHOP_DRAG_SELL 1 // one of your items: drop on the vendor = sell the stack
#define SHOP_DRAG_BUY 2  // a ware: drop on your bags = buy one
#define SHOP_DRAG_START 6 // pixels the mouse must move before a held row becomes a drag
float shop_drag_from; // SHOP_DRAG_*
float shop_drag_active; // moved far enough: it's a drag, not a click
string shop_drag_item;
vector shop_drag_start; // screen position of the press
vector shop_bag_box_pos; // the two panels in screen coordinates (drop targets)
vector shop_bag_box_size;
vector shop_ware_box_pos;
vector shop_ware_box_size;

// ---- controller: the D-pad walks the rows themselves (A buys / sells one, X sells the stack, LB / RB changes panel,
// Y goes back to talking), so the row's tooltip shows as it does under the mouse. The right stick's pointer uses the
// buttons and drags like a mouse.
float shop_nav;       // this frame: the controller's selection, not a pointer
float shop_nav_side;  // the row it is on: 0 bags, 1 wares
float shop_nav_row;
string shop_nav_id;   // "" = not on a row (Leave, Dialogue)
float shop_nav_there; // that row was drawn this frame
string shop_nav_near[2]; // per panel: the row in the same place, or the last one above it
float shop_pad_flip;  // LB / RB, X, Y since the last frame (Gamepad_KeyDown, cl_gamepad.qc)
float shop_pad_all;
float shop_pad_talk;

// Call for every row that is drawn, after its sui_action_element. TRUE = A was pressed on it
float(string id, float side, float li) Shop_NavRow =
{
	if (!shop_nav)
		return FALSE;
	if (shop_nav_near[side] == "")
		shop_nav_near[side] = id;
	if (li <= shop_nav_row)
		shop_nav_near[side] = id;
	if (id == shop_nav_id)
		shop_nav_there = TRUE;
	if (sui_is_hovered(id))
	{
		shop_nav_id = id;
		shop_nav_side = side;
		shop_nav_row = li;
		shop_nav_there = TRUE;
	}
	return sui_is_clicked(id); // like my_button
};

// After both lists. Sold the last one: stay in that place in the list instead of jumping to the first ware
void() Shop_NavFinish =
{
	float side = shop_nav_side;
	if (!shop_nav)
	{
		shop_nav_id = "";
		return;
	}
	if (shop_pad_flip)
		side = 1 - side;
	else if (shop_nav_id == "" || shop_nav_there)
		return;
	if (shop_nav_near[side] == "")
		side = 1 - side; // that list is empty
	shop_nav_id = shop_nav_near[side];
	shop_nav_side = side;
	if (shop_nav_id != "")
		sui_focus(shop_nav_id);
};

// A row's button. The controller's selection is on the whole row, so there it is only a label
float(string id, vector pos, vector size, string text) Shop_Button =
{
	if (!shop_nav)
		return my_button(id, pos, size, text, "");
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BUTTON, 0.6, 0);
	sui_border_box([0, 0], size, 1, MENU_BUTTON_BORDER, 0.4, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], Social_TextSize(), text, MENU_TEXT_1, 1, 0);
	sui_pop_frame();
	return FALSE;
};

// Called from CSQC_Parse_Event (cl_main.qc). Reads every entry, keeps what fits. Only prices come over the net, in the order of the
// vendor's stock and of your bags as they were sent before.
void() Shop_ParsePrices =
{
	float n;
	float i;
	float iprice;

	n = readbyte();
	shop_buy_count = 0;
	for (i = 0; i < n; i++)
	{
		iprice = readfloat();
		if (i < npc_inv_count && i < MAX_VENDOR_STOCK)
		{
			shop_buy_item[shop_buy_count] = npc_inventory[i];
			shop_buy_price[shop_buy_count] = iprice;
			shop_buy_count = shop_buy_count + 1;
		}
	}

	n = readbyte();
	shop_sell_count = 0;
	for (i = 0; i < n; i++)
	{
		iprice = readfloat();
		if (i < inv_count && i < MAX_INVENTORY)
		{
			shop_sell_item[shop_sell_count] = inventory[i];
			shop_sell_price[shop_sell_count] = iprice;
			shop_sell_count = shop_sell_count + 1;
		}
	}
};

// How many one purchase gives (arrows come in bundles of 10). Same rule as Shop_BundleCount (sv_inventory.qc).
float(string item) Shop_Bundle =
{
	if (strstrofs(strtolower(item), "arrow", 0) != -1)
		return 10;
	return 1;
};

// What one purchase of a ware costs you. The server's number when it has sent one, otherwise the same
// rule worked out here (Shop_BuyPrice, sv_inventory.qc) from the stock price.
float(string item, float stockprice) Shop_BuyCost =
{
	float i;
	float price;

	for (i = 0; i < shop_buy_count; i++)
	{
		if (shop_buy_item[i] == item)
			return shop_buy_price[i];
	}

	price = stockprice - ceil(getstatf(STAT_SKILL_HAGGLE) * 0.5);
	if (price < ceil(stockprice * 0.7)) // haggle floor, same as Shop_BuyPrice (sv_inventory.qc)
		price = ceil(stockprice * 0.7);
	if (price < 1)
		price = 1;
	return price;
};

// What the vendor pays for ONE of your items, -1 = not known (yet)
float(string item) Shop_SellValue =
{
	float i;

	for (i = 0; i < shop_sell_count; i++)
	{
		if (shop_sell_item[i] == item)
			return shop_sell_price[i];
	}
	return -1;
};

// How many of an item you carry, 0 = none
float(string item) Shop_Carried =
{
	float i;

	for (i = 0; i < inv_count; i++)
	{
		if (inventory[i] == item)
			return max(0, inventory_count[i]);
	}
	return 0;
};

// The vendor's stock price for a ware, 0 = not in stock
float(string item) Shop_StockPrice =
{
	float i;

	for (i = 0; i < npc_inv_count; i++)
	{
		if (npc_inventory[i] == item)
			return max(0, npc_inventory_gold[i]);
	}
	return 0;
};

string(float g) Shop_GoldText =
{
	return strcat(ftos(g), "g");
};

// The item's description and a price line as the tooltip while this row is hovered
void(string tid, string item, string extra) Shop_Tooltip =
{
	if (tid != tt_cache_id)
	{
		tt_cache_id = tid;
		tt_cache = Tooltip_ItemText(string_remove_spaces(item));
		if (tt_cache == "")
			tt_cache = strcat("^5", item, "\n");
	}
	// description, then the equip comparison (EquipCompare_Text, cl_hud.qc; "" for things you can't equip), then the price
	tt_contents = strcat(tt_cache, EquipCompare_Text(string_remove_spaces(item)), extra);
	tt_clear_finished = time + 0.1;
	shop_hover_id = tid;
};

void(vector pos, vector size, string title) Shop_Panel =
{
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_fill(pos, size, MENU_BG_DARK, 0.6, 0);
	sui_fill(pos, [size_x, UI(16)], MENU_BUTTON, 0.7, 0);
	sui_border_box(pos, size, 1, MENU_BORDER, 0.35, 0);
	sui_fill(pos + [0, UI(16)], [size_x, 1], MENU_BORDER, 0.35, 0);
	Social_Text(pos + [UI(6), UI(4)], title);
};

// Right-aligned price text ending at x = right (row frame, aligned top left)
void(vector row, float right, string text) Shop_PriceText =
{
	float w = stringwidth(text, TRUE, Social_TextSize());
	Social_Text(row + [right - w, UI(6)], text);
};

// =========================================================
// DRAG AND DROP
// =========================================================

void() Shop_DragReset =
{
	shop_drag_from = SHOP_DRAG_NONE;
	shop_drag_active = FALSE;
	shop_drag_item = "";
};

// Call right after a row's drag handle (sui_action_element): a mouse press on it starts a (possible) drag
void(string id, float from, string item) Shop_DragCheckRow =
{
	if (shop_drag_from != SHOP_DRAG_NONE)
		return;
	if (!_cursor_is_mouse_active)
		return; // keyboard "confirm" also holds, but never drags
	if (!sui_click_held())
		return;
	if (!sui_is_held(id))
		return;

	shop_drag_from = from;
	shop_drag_active = FALSE;
	shop_drag_item = item;
	shop_drag_start = _cursor_click;
};

float(vector pos, vector size) Shop_CursorIn =
{
	return is_2dpoint_in_bbox(_cursor_position, pos, size);
};

// The panel the current drag can be dropped on (screen coordinates), FALSE if none
float(__inout vector pos, __inout vector size) Shop_DropTarget =
{
	if (shop_drag_from == SHOP_DRAG_SELL)
	{
		pos = shop_ware_box_pos;
		size = shop_ware_box_size;
		return TRUE;
	}
	if (shop_drag_from == SHOP_DRAG_BUY)
	{
		pos = shop_bag_box_pos;
		size = shop_bag_box_size;
		return TRUE;
	}
	return FALSE;
};

// Once per frame after both lists: start the drag when the mouse has moved, light up the panel it can go
// to, drop it when the button comes up.
void() Shop_UpdateDrag =
{
	vector tpos = '0 0 0';
	vector tsize = '0 0 0';
	float have;
	float stock;
	float pulse;

	if (shop_drag_from == SHOP_DRAG_NONE)
		return;

	if (sui_click_held())
	{
		if (!shop_drag_active)
		{
			if (vlen(_cursor_position - shop_drag_start) >= SHOP_DRAG_START)
				shop_drag_active = TRUE;
		}

		if (shop_drag_active)
		{
			tt_contents = ""; // no tooltips while carrying something
			if (Shop_DropTarget(tpos, tsize))
			{
				pulse = 0.6 + 0.4 * sin(time * 6);
				if (Shop_CursorIn(tpos, tsize))
					drawfill(tpos, tsize, MENU_HIGHLIGHT, 0.14, 0);
				drawfill(tpos, [tsize_x, 2], MENU_HIGHLIGHT, pulse, 0);
				drawfill(tpos + [0, tsize_y - 2], [tsize_x, 2], MENU_HIGHLIGHT, pulse, 0);
				drawfill(tpos, [2, tsize_y], MENU_HIGHLIGHT, pulse, 0);
				drawfill(tpos + [tsize_x - 2, 0], [2, tsize_y], MENU_HIGHLIGHT, pulse, 0);
			}
		}
		return;
	}

	// Button released. A plain click was handled by the buttons themselves.
	if (shop_drag_active)
	{
		if (Shop_DropTarget(tpos, tsize))
		{
			if (Shop_CursorIn(tpos, tsize))
			{
				if (shop_drag_from == SHOP_DRAG_SELL)
				{
					have = Shop_Carried(shop_drag_item); // still carrying it?
					if (have > 0)
						sendevent("PlayerSellItems", "sf", shop_drag_item, have);
				}
				else
				{
					stock = Shop_StockPrice(shop_drag_item); // still for sale?
					if (stock > 0)
						sendevent("PlayerBuyItem", "sf", shop_drag_item, stock);
				}
			}
		}
	}

	Shop_DragReset();
};

// The dragged item's icon under the mouse with what the drop will do. Screen coordinates: call after the
// window's frame is popped.
void() Shop_DrawDrag =
{
	vector isize;
	vector tsize;
	vector lpos;
	string label;
	float have;
	float unit;
	float lw;

	if (!shop_drag_active)
		return;
	if (shop_drag_from == SHOP_DRAG_NONE)
		return;

	isize = [UI(LIST_ICON_SIZE), UI(LIST_ICON_SIZE)] * 1.5;
	drawfill(_cursor_position - isize * 0.5 - '1 1 0', isize + '2 2 0', MENU_BG_DARK, 0.75, 0);
	Icon_Draw(_cursor_position - isize * 0.5, isize, shop_drag_item, FALSE);

	if (shop_drag_from == SHOP_DRAG_SELL)
	{
		have = Shop_Carried(shop_drag_item);
		unit = Shop_SellValue(shop_drag_item);
		if (unit >= 0)
			label = sprintf("^7Sell %g for ^3%s", have, Shop_GoldText(unit * have));
		else
			label = sprintf("^7Sell %g", have);
	}
	else
	{
		unit = Shop_BuyCost(shop_drag_item, Shop_StockPrice(shop_drag_item));
		if (unit > getstatf(STAT_GOLD))
			label = sprintf("^7Buy for ^1%s", Shop_GoldText(unit));
		else
			label = sprintf("^7Buy for ^3%s", Shop_GoldText(unit));
	}

	tsize = Social_TextSize();
	lw = stringwidth(label, TRUE, tsize);
	lpos = _cursor_position + [-lw * 0.5, isize_y * 0.5 + UI(3)];
	drawfill(lpos - [UI(3), UI(2)], [lw + UI(6), tsize_y + UI(4)], MENU_BG_DARK, 0.85, 0);
	drawstring(lpos, label, tsize, MENU_TEXT_1, 1, 0);
};

// =========================================================
// THE SCREEN
// =========================================================

void() User_NPCBuySell =
{
	vector wsz = [UI(540), UI(360)];
	vector lpos = [UI(10), UI(28)];
	vector rpos = [UI(275), UI(28)];
	vector psize = [UI(255), UI(286)];
	vector row_size = [psize_x - UI(14), UI(LIST_ICON_ROW)]; // icon rows, like the inventory screen
	vector btn_size = [UI(30), UI(12)];
	vector row;
	float order[MAX_VENDOR_STOCK]; // bags fit in MAX_INVENTORY, wares need vendor stock size
	float n;
	float i;
	float li;
	float gold = getstatf(STAT_GOLD);
	float unit;
	float stock;
	float cost;
	float handle_w;
	float age;
	string item;
	string rid;
	string line;
	string ptext;
	string extra;

	// Just opened: start clean
	if (shop_last_frame < framecount - 1)
	{
		shop_bag_scroll = '0 0 0';
		shop_ware_scroll = '0 0 0';
		shop_gold_last = gold;
		shop_gold_flash = -100;
		Shop_DragReset();
		shop_nav_id = "";
		shop_nav_side = 1;
		shop_nav_row = 0;
		shop_pad_flip = FALSE;
		shop_pad_all = FALSE;
		shop_pad_talk = FALSE;
	}
	shop_last_frame = framecount;
	shop_hover_id = "";
	shop_nav = (pad_active && !_cursor_is_mouse_active);
	shop_nav_there = FALSE;
	shop_nav_near[0] = "";
	shop_nav_near[1] = "";

	// gold flash
	if (gold != shop_gold_last)
	{
		shop_gold_delta = gold - shop_gold_last;
		shop_gold_flash = time;
		shop_gold_last = gold;
	}

	// darken screen
	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	// =================
	// FRAME
	// =================
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], wsz);

	sui_fill([0, 0], wsz, MENU_BG, 0.85, 0);

	// =================
	// HEADER
	// =================
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(10), UI(5)], MENU_TEXT_MEDIUM * UI_TextScale(), strcat("^1", npc_name), MENU_TEXT_1, 1, 0);

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("shop_close", [0, 0], [UI(15), UI(15)], "X", ""))
		sendevent("ShutDownMenus", "");

	// The two panels in screen coordinates, for drag and drop
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	shop_bag_box_pos = lpos;
	shop_bag_box_size = psize;
	sui_transform_box(shop_bag_box_pos, shop_bag_box_size);
	shop_ware_box_pos = rpos;
	shop_ware_box_size = psize;
	sui_transform_box(shop_ware_box_pos, shop_ware_box_size);

	// =================
	// YOUR BAGS (left)
	// =================
	n = 0;
	for (i = 0; i < inv_count; i++)
	{
		if (inventory_count[i] > 0)
		{
			order[n] = i;
			n = n + 1;
		}
	}

	Shop_Panel(lpos, psize, strcat("^2", Social_LocalName() != "" ? Social_LocalName() : LOGIN_NAME, "^7's bags")); // character name; LOGIN_NAME is the account
	if (!n)
		Social_Text(lpos + [UI(8), UI(24)], "^8Your bags are empty.");

	handle_w = row_size_x - UI(74); // the row left of the Sell / All buttons is the drag handle

	sui_list_view_begin("shop_bag_list", lpos + [UI(2), UI(18)], psize - [UI(4), UI(20)], row_size, n, shop_bag_scroll, [UI(4), UI(4)]);
	while ((li = sui_list_item(row)) >= 0)
	{
		i = order[li];
		item = inventory[i];
		unit = Shop_SellValue(item);
		rid = strcat("shop_bag_", item);

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_action_element(row, [handle_w, row_size_y], rid, sui_noop, !shop_nav); // keyboard nav goes to the buttons, the controller's to the rows
		Shop_DragCheckRow(rid, SHOP_DRAG_SELL, item);
		if (li == 0 && shop_nav && npc_inv_count <= 0)
			sui_set_default_kb_focus(rid);
		if (Shop_NavRow(rid, 0, li))
			sendevent("PlayerSellItem", "s", item);
		if (shop_pad_all && shop_nav && sui_is_hovered(rid))
			sendevent("PlayerSellItems", "sf", item, inventory_count[i]);

		if (sui_is_hovered(rid))
		{
			if (!shop_drag_active)
			{
				sui_fill(row, row_size, MENU_HIGHLIGHT, 0.15, 0);

				if (unit < 0)
					extra = "\n^8The vendor's offer is on its way...\n";
				else if (inventory_count[i] > 1)
					extra = sprintf("\n^7Sells for ^3%s^7 each, ^3%s^7 for all %g\n", Shop_GoldText(unit), Shop_GoldText(unit * inventory_count[i]), inventory_count[i]);
				else
					extra = sprintf("\n^7Sells for ^3%s\n", Shop_GoldText(unit));
				if (!shop_nav)
					extra = strcat(extra, "^8Drag onto ", npc_name, " to sell the whole stack\n");
				Shop_Tooltip(sprintf("shop/s/%s/%g/%g", item, unit, inventory_count[i]), item, extra);
				if (shop_nav)
					tt_anchor = [shop_ware_box_pos_x + UI(2), _cursor_position_y - UI(8), 1]; // beside the row, over the other list
			}
		}

		List_DrawIcon(row, item, FALSE);

		if (unit < 0)
			ptext = "^8...";
		else
			ptext = strcat("^3", Shop_GoldText(unit));
		Shop_PriceText(row, handle_w - UI(4), ptext);

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		line = sprintf("^5%s ^7[^2%g^7]", item, inventory_count[i]);
		Social_Text(row + [UI(LIST_ICON_TEXT_X), UI(6)], Social_Fit(line, handle_w - UI(LIST_ICON_TEXT_X) - stringwidth(ptext, TRUE, Social_TextSize()) - UI(10)));

		sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
		if (Shop_Button(strcat("shop_s_", item), row + [-UI(4), UI(4)], btn_size, "Sell"))
			sendevent("PlayerSellItem", "s", item);
		if (inventory_count[i] > 1)
		{
			if (Shop_Button(strcat("shop_sa_", item), row + [-UI(38), UI(4)], btn_size, "All"))
				sendevent("PlayerSellItems", "sf", item, inventory_count[i]);
		}
	}
	sui_list_view_end();

	// =================
	// THE VENDOR'S WARES (right)
	// =================
	n = 0;
	for (i = 0; i < npc_inv_count; i++)
	{
		if (npc_inventory_gold[i] > 0)
		{
			order[n] = i;
			n = n + 1;
		}
	}

	Shop_Panel(rpos, psize, strcat("^1", npc_name, "^7's wares"));
	if (!n)
		Social_Text(rpos + [UI(8), UI(24)], "^8Nothing for sale right now.");

	handle_w = row_size_x - UI(40); // left of the Buy button

	sui_list_view_begin("shop_ware_list", rpos + [UI(2), UI(18)], psize - [UI(4), UI(20)], row_size, n, shop_ware_scroll, [UI(4), UI(4)]);
	while ((li = sui_list_item(row)) >= 0)
	{
		i = order[li];
		item = npc_inventory[i];
		stock = npc_inventory_gold[i];
		cost = Shop_BuyCost(item, stock);
		rid = strcat("shop_ware_", item);

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_action_element(row, [handle_w, row_size_y], rid, sui_noop, !shop_nav); // keyboard nav goes to the buttons, the controller's to the rows
		Shop_DragCheckRow(rid, SHOP_DRAG_BUY, item);
		if (Shop_NavRow(rid, 1, li))
			sendevent("PlayerBuyItem", "sf", item, stock);

		if (sui_is_hovered(rid))
		{
			if (!shop_drag_active)
			{
				sui_fill(row, row_size, MENU_HIGHLIGHT, 0.15, 0);

				if (Shop_Bundle(item) > 1)
					extra = sprintf("\n^7Costs ^3%s^7 for a bundle of %g\n", Shop_GoldText(cost), Shop_Bundle(item));
				else
					extra = sprintf("\n^7Costs ^3%s\n", Shop_GoldText(cost));
				if (cost > gold)
					extra = strcat(extra, "^1You can't afford this\n");
				else if (!shop_nav)
					extra = strcat(extra, "^8Drag into your bags to buy\n");
				Shop_Tooltip(sprintf("shop/b/%s/%g/%g", item, cost, cost > gold), item, extra);
				if (shop_nav)
					tt_anchor = [shop_ware_box_pos_x - UI(2), _cursor_position_y - UI(8), 2];
			}
		}

		List_DrawIcon(row, item, FALSE);

		if (cost > gold)
			ptext = strcat("^1", Shop_GoldText(cost));
		else
			ptext = strcat("^3", Shop_GoldText(cost));
		Shop_PriceText(row, handle_w - UI(4), ptext);

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		if (Shop_Bundle(item) > 1)
			line = sprintf("^5%s ^7x%g", item, Shop_Bundle(item));
		else
			line = strcat("^5", item);
		Social_Text(row + [UI(LIST_ICON_TEXT_X), UI(6)], Social_Fit(line, handle_w - UI(LIST_ICON_TEXT_X) - stringwidth(ptext, TRUE, Social_TextSize()) - UI(10)));

		sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
		if (li == 0)
			sui_set_default_kb_focus(shop_nav ? rid : strcat("shop_b_", item)); // the controller starts here
		if (Shop_Button(strcat("shop_b_", item), row + [-UI(4), UI(4)], btn_size, "Buy"))
			sendevent("PlayerBuyItem", "sf", item, stock);
	}
	sui_list_view_end();

	// ---- drag and drop: light up the panel it can go to, drop it on release
	Shop_UpdateDrag();
	Shop_NavFinish();
	if (shop_pad_talk)
		sendevent("PlayerShowDialogue", "");
	shop_pad_flip = FALSE;
	shop_pad_all = FALSE;
	shop_pad_talk = FALSE;

	// No row hovered this frame: let the tooltip go (nothing else on this screen clears it)
	if (shop_hover_id == "")
	{
		if (tt_clear_finished < time)
			tt_contents = "";
	}

	// =================
	// FOOTER: gold, hint, buttons
	// =================
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_END]);
	line = strcat("^7Gold: ^3", ftos(gold));
	sui_text([0, UI(-24)], MENU_TEXT_MEDIUM * UI_TextScale() * 0.75, line, MENU_TEXT_1, 1, 0);

	age = time - shop_gold_flash;
	if (age >= 0)
	{
		if (age < 1.5)
		{
			if (shop_gold_delta > 0)
				ptext = strcat("^2+", ftos(shop_gold_delta));
			else
				ptext = strcat("^1", ftos(shop_gold_delta));
			// right of the gold text, drifting up as it fades
			sui_text([stringwidth(line, TRUE, MENU_TEXT_MEDIUM * UI_TextScale() * 0.75) * 0.5 + UI(6) + stringwidth(ptext, TRUE, Social_TextSize()) * 0.5, UI(-26) - age * UI(6)], Social_TextSize(), ptext, MENU_TEXT_1, 1 - age / 1.5, 0);
		}
	}

	sui_text([0, UI(-9)], Social_TextSize(), shop_nav ? "^8A buys or sells one, X sells the whole stack" : "^8Drag items across to buy or sell", MENU_TEXT_1, 0.9, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	if (my_button("npc_leave", [UI(5), UI(-5)], [UI(50), UI(22.5)], "Leave", ""))
		sendevent("ShutDownMenus", "");

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	if (my_button("npc_talk", [UI(-5), UI(-5)], [UI(85), UI(22.5)], "Dialogue", ""))
		sendevent("PlayerShowDialogue", "");

	sui_frame_9slice([0, 0], wsz, UI(36));
	sui_pop_frame();

	Shop_DrawDrag(); // on top of everything
};

// Character banking screens
string BANK_AMOUNT;
void() User_NPCBanking =
{
	// darken screen
	vector scrsz = [g_width, g_height];
	drawfill('0 0', scrsz, '0 0 0', 0.65);

	vector pos = [0, 0];
	vector size = [360, 160];

	// line
	vector drawline_pos;
	float line_length = 118;
	drawline_pos = [25, 25];

	float disp_gold = getstatf(STAT_GOLD);
	float disp_gold_bank = getstatf(STAT_GOLD_BANK);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);
	// Small raw-pixel window (360x160, not UI units): thinner frame, 20 raw px.
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);

	sui_text([0, 0], MENU_TEXT_LARGE, "Banking", MENU_TEXT_MEDIUM, 1, 0);
	sui_line(pos, 1, [drawline_pos_x, drawline_pos_y], [drawline_pos_x + line_length, drawline_pos_y], '1 1 1', 1); // draw silly line

	// Draw player vs bank gold
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	pos = [0, -30];
	string player_gold = strcat("Your gold: ", ftos(disp_gold));
	string player_gold_bank = strcat("Stored gold: ", ftos(disp_gold_bank));

	sui_text(pos, MENU_TEXT_SMALL, player_gold, MENU_TEXT_MEDIUM, 1, 0);
	pos_y += 10;
	sui_text(pos, MENU_TEXT_SMALL, player_gold_bank, MENU_TEXT_MEDIUM, 1, 0);
	//

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_CENTER]);
	pos = [5,0];
	sui_text(pos, MENU_TEXT_MEDIUM, "Amount:", MENU_TEXT_1, 1, 0);

	pos = [75,0];
	// input box for numbers
	sui_fill(pos, '240 25 0', MENU_BG_DARK, 0.75, 0);
	text_input_control("gold_deposit", pos, [240, 25], 31, BANK_AMOUNT, cursor, FALSE);
	GBank_TrackFocus("gold_deposit"); // keys type into the field instead of running binds (cl_guildbank.qc)
	sui_border_box(pos, '240 25 0', 2, MENU_BORDER, 0.3, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_CENTER]);
	pos_y += 25;
	my_button("bank_deposit", [pos_x, pos_y], [240 / 2, 20], "Deposit", "") ? sendevent("User_BankDeposit", "s", BANK_AMOUNT) : 0;
	my_button("bank_withdraw", [pos_x+120, pos_y], [240 / 2, 20], "Withdraw", "") ? sendevent("User_BankWithdraw", "s", BANK_AMOUNT) : 0;

	// all buttons
	pos_y += 20;
	
	my_button("bank_deposit_all", [pos_x, pos_y], [240 / 2, 20], "Deposit All", "") ? sendevent("User_BankDepositAll", "s", BANK_AMOUNT) : 0;
	my_button("bank_withdraw_all", [pos_x+120, pos_y], [240 / 2, 20], "Withdraw All", "") ? sendevent("User_BankWithdrawAll", "s", BANK_AMOUNT) : 0;

	pos_y += 25;

	// Leave button & X button
	pos = [0,0];
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	my_button("npc_leave", pos, [50, 22.5], "Leave", "") ? sendevent("ShutDownMenus", "") : 0;
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	my_button("close", [0, 0], [15, 15], "X", "") ? sendevent("ShutDownMenus", "") : 0;

	// Dialogue button
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	my_button("npc_talk", pos, [50, 22.5], "Dialogue", "") ? sendevent("PlayerShowDialogue", "") : 0;

	// Guild bank, for players in a guild (cl_guildbank.qc)
	if (social_guild != "")
	{
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_END]);
		if (my_button("npc_gbank", pos, [70, 22.5], "Guild Bank", ""))
		{
			GBank_BeginOpen();
			sendevent("PlayerShowGuildBank", "");
		}
	}

	sui_frame_9slice([0, 0], size, 20);
	sui_pop_frame();
};