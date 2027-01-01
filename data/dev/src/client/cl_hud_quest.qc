//
// Estimate string width for drawstring alignment
//

float quest_visible_count;
float quest_visible_index[64];
float quest_abandon_confirm;
float quest_abandon_index;
string quest_abandon_id; // abandon by id, the log can be rebuilt while the dialog is open

string quest_objective_notify_name;
string quest_objective_notify_text;
float quest_objective_notify_time;

string quest_description_requested;

//
// Draw centered UI string
//

//
// String width for drawstring alignment
// Ignores Quake color codes
//

float(string text, float size) UI_StringWidth =
{
	float width;

	text = StripColors(text);
	width = strlen(text) * (size * 0.5);

	return width;
};

//
// Get string width ignoring Quake color codes
//

float(string str, float fontsize) UI_StringWidthClean =
{
	return UI_StringWidth(StripColors(str), fontsize);
};

//
// Draw centered UI string
//

void(vector center, string text, float fontsize, float alpha, float xoffset) UI_DrawCenteredString =
{
	float width;

	vector size;
	size_x = fontsize;
	size_y = fontsize;
	size_z = 0;

	width = stringwidth(text, 0, size);

	vector pos;

	pos_x = center_x - (width * 0.5) + xoffset;
	pos_y = center_y;

	drawstring(pos, text, size, '1 1 1', alpha, 0);
};

//
// Quest Log Screen
//

void() User_QuestLogScreen =
{
	float i;
    float hp = getstatf(STAT_HEALTH);

    if (hp <= 0)
        return;

    //
    // Background
    //

    vector scrsz = [g_width, g_height];
    drawfill('0 0', scrsz, '0 0 0', 0.65);

    //
    // Main Window
    //

    vector pos = [0,0];
    vector size = [UI(450), UI(325)];

    sui_set_align([SUI_ALIGN_CENTER,SUI_ALIGN_CENTER]);
    sui_push_frame(pos,size);

    sui_fill([0,0], size, MENU_BG, 0.75,0);

    //
    // Safety selection
    //

	quest_visible_count = 0;

	for (i = 0; i < quest_count; i++)
	{
		if (quest_log[i].status == QUEST_LOCKED)
			continue;

		quest_visible_index[quest_visible_count] = i;
		quest_visible_count++;
	}

	if (quest_selected >= quest_visible_count)
		quest_selected = 0;

    //
    // Title
    //

    sui_set_align([SUI_ALIGN_CENTER,SUI_ALIGN_START]);
    sui_text([0,UI(5)], MENU_TEXT_MEDIUM * UI_TextScale(), "^2Quest Log", MENU_TEXT_1, 1, 0);

    //
    // LEFT PANEL
    //

    vector list_pos = [UI(10),UI(35)];
    vector list_size = [UI(150),UI(250)];

    sui_set_align([SUI_ALIGN_START,SUI_ALIGN_START]);

    sui_push_frame(list_pos,list_size);

    sui_fill([0,0],list_size,MENU_BG_DARK,0.5,0);
    sui_border_box([0,0],list_size,1,MENU_BORDER,0.3,0);

    //
    // Header
    //

    sui_text([UI(5),UI(5)], MENU_TEXT_SMALL * UI_TextScale(), strcat("^5Quests (",ftos(quest_count),")"), MENU_TEXT_1, 1, 0);

    vector row = [UI(5),UI(22)];

	for (i = 0; i < quest_visible_count; i++)
	{
		float q;
		string color;

		q = quest_visible_index[i];

		switch(quest_log[q].status)
		{
			case QUEST_ACTIVE:
				color = "^3";
				break;

			case QUEST_COMPLETE:
				color = "^2";
				break;

			case QUEST_AVAILABLE:
				color = "^5";
				break;

			default:
				color = "^7";
		}

		if (q == quest_selected)
			sui_fill(row-[UI(2),UI(1)], [UI(140),UI(13)], '0.35 0.3 0', 0.5, 0);

		// Repeatable quests are blue (^5, the light blue of their NPC "!" / "?"),
		// whatever their state; a complete one keeps a green "?" so ready-to-hand-in
		// still reads at a glance. Only active/complete quests reach the log.
		string label = strcat(color, quest_log[q].name);
		if (quest_log[q].repeatable)
		{
			label = strcat("^5", quest_log[q].name);
			if (quest_log[q].status == QUEST_COMPLETE)
				label = strcat(label, " ^2?");
		}

		(!quest_abandon_confirm && my_button(strcat("quest_",ftos(q)), row, [UI(140),UI(12)], label, "")) ? quest_selected = q : 0; // modal: rows inert behind confirm

		row_y += UI(14);
	}

    sui_pop_frame();

    //
    // RIGHT PANEL
    //

    vector detail_pos = [UI(170),UI(35)];
    vector detail_size = [UI(265),UI(250)];

    sui_push_frame(detail_pos,detail_size);

    sui_fill([0,0],detail_size,MENU_BG_DARK,0.5,0);
    sui_border_box([0,0],detail_size,1,MENU_BORDER,0.3,0);

    if (quest_visible_count > 0 && quest_selected < quest_count)
	{
		float q;
		float objective;

		string status;
		string status_color;

		float desc_lines;

		q = quest_selected;

		//
		// Request description if we don't have it yet
		//

		if (quest_log[q].description == "")
		{
			if (quest_description_requested != quest_log[q].id)
			{
				sendevent("QuestDescription", "s", quest_log[q].id);
				quest_description_requested = quest_log[q].id;
			}
		}

		vector text = [UI(8),UI(6)];

		sui_set_align([SUI_ALIGN_START,SUI_ALIGN_START]);


		//
		// Quest name
		//

		sui_text(text, MENU_TEXT_MEDIUM * UI_TextScale(), strcat(quest_log[q].repeatable ? "^5" : "^7", quest_log[q].name), MENU_TEXT_1, 1, 0);
		text_y += UI(18);

		//
		// Divider
		//

		sui_fill([UI(5),text_y], [UI(250),1], MENU_BORDER, 0.5, 0);
		text_y += UI(8);

		//
		// Status
		//

		switch(quest_log[q].status)
		{
			case QUEST_ACTIVE:
				status = "In Progress";
				status_color = "^3";
				break;

			case QUEST_COMPLETE:
				status = "Complete";
				status_color = "^2";
				break;

			case QUEST_AVAILABLE:
				status = "Available";
				status_color = "^5";
				break;

			default:
				status = "Unknown";
				status_color = "^7";
		}

		sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), strcat("^7Status: ", status_color, status, quest_log[q].repeatable ? " ^5(Repeatable)" : ""), MENU_TEXT_1, 1, 0);

		text_y += UI(14);

		//
		// Objectives
		//

		sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), "^6Objectives", MENU_TEXT_1, 1, 0);

		text_y += UI(14);

		for (objective = 0; objective < quest_log[q].objective_count; objective++)
		{
			string objective_color;

			if (quest_log[q].objective_progress[objective] >= quest_log[q].objective_needed[objective])
				objective_color = "^2";
			else
				objective_color = "^3";

			sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), strcat(objective_color, quest_log[q].objective_text[objective], " ^7", ftos(quest_log[q].objective_progress[objective]), "/", ftos(quest_log[q].objective_needed[objective])), MENU_TEXT_1, 1, 0);
			text_y += UI(14);
		}

		text_y += UI(6);

		//
		// Description
		//

		desc_lines = UI_DrawWrappedText(text, UI(250), quest_log[q].description); // fits the 265 wide details panel

		text_y += desc_lines * UI(10);
		text_y += UI(20);

		//
		// Rewards
		//

		sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), "^6Rewards", MENU_TEXT_1, 1, 0);

		text_y += UI(14);

		sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), strcat("^7EXP: ^2", ftos(quest_log[q].reward_exp)), MENU_TEXT_1, 1, 0);

		text_y += UI(12);

		sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), strcat("^7Gold: ^3", ftos(quest_log[q].reward_gold)), MENU_TEXT_1, 1, 0);

		if (quest_log[q].reward_item != "")
		{
			text_y += UI(12);
			sui_text(text, MENU_TEXT_SMALL * UI_TextScale(), strcat("^7Item: ^5", quest_log[q].reward_item, " x", ftos(quest_log[q].reward_item_count)), MENU_TEXT_1, 1, 0);
		}
		
		//
		// Abandon Quest
		//

		if (quest_log[q].status == QUEST_ACTIVE && !quest_abandon_confirm)
			my_button("abandon_quest", [UI(80), detail_size_y - UI(25)], [UI(100), UI(16)], "^1Abandon", "") ? (quest_abandon_confirm = TRUE, quest_abandon_index = q, quest_abandon_id = quest_log[q].id) : 0;
	}

    sui_pop_frame();

	// Legend under the panels (they end at UI(285) of the UI(325) window)
	sui_set_align([SUI_ALIGN_START,SUI_ALIGN_START]);
	sui_text([UI(10),UI(292)], MENU_TEXT_SMALL * UI_TextScale(), "^5Blue^7 = repeatable quest", MENU_TEXT_1, 1, 0);

	if (quest_abandon_confirm)
	{
		vector confirm_pos = [UI(100), UI(100)];
		vector confirm_size = [UI(250), UI(100)];

		// Dim the log behind the dialog. The dim alone blocks nothing (SUI
		// clicks hit every overlapping element); row/abandon/close are gated
		// on !quest_abandon_confirm, which is what makes this modal.
		sui_set_align([SUI_ALIGN_START,SUI_ALIGN_START]);
		sui_fill([0,0], [UI(450), UI(325)], '0 0 0', 0.4, 0);
		sui_push_frame(confirm_pos, confirm_size);

		sui_fill([0,0], confirm_size, MENU_BG_DARK, 0.9, 0);
		sui_border_box([0,0], confirm_size, 1, MENU_BORDER, 0.5, 0);

		sui_set_align([SUI_ALIGN_CENTER,SUI_ALIGN_START]);

		sui_text([0,UI(10)], MENU_TEXT_SMALL * UI_TextScale(), "^1Abandon Quest?", MENU_TEXT_1, 1, 0);

		sui_text([0,UI(32)], MENU_TEXT_SMALL * UI_TextScale(), quest_log[quest_abandon_index].name, MENU_TEXT_1, 1, 0);

		sui_set_align([SUI_ALIGN_START,SUI_ALIGN_START]);

		my_button("abandon_yes", [UI(35),UI(65)], [UI(70),UI(16)], "^2Yes", "") ?
		(
			localsound("q_aban.wav"),
			sendevent("User_AbandonQuest", "s", quest_abandon_id),
			quest_abandon_confirm = FALSE
		) : 0;

		my_button("abandon_no", [UI(145),UI(65)], [UI(70),UI(16)], "^7No", "") ?
			quest_abandon_confirm = FALSE : 0;

		sui_pop_frame();
	}

    //
    // Close
    //

    sui_set_align([SUI_ALIGN_END,SUI_ALIGN_START]);
	if (!quest_abandon_confirm && my_button("close", [0,0], [UI(15),UI(15)], "X", ""))
	{
		quest_description_requested = "";
		sendevent("ShutDownMenus","");
	}

    sui_frame_9slice([0, 0], size, UI(36));
    sui_pop_frame();
};

//
// Quest Accepted Notification
//

void() Draw_QuestAccepted =
{
	if (quest_notify_time <= time)
		return;

	float alpha;

	if (quest_notify_time - time < 1)
		alpha = quest_notify_time - time;
	else
		alpha = 1;

	//
	// Notification graphic
	//

	vector size;
	size_x = UI(300);
	size_y = UI(200);

	vector pos;
	pos_x = (g_width - size_x) * 0.5;
	pos_y = UI(75);

	drawpic(pos, quest_notify_image, size, '1 1 1', alpha, 0);

	//
	// Notification text
	//

	vector center;
	float fontsize;

	fontsize = UI(16);

	center_x = g_width * 0.5;
	center_y = pos_y + size_y + UI(8);

	//
	// "Accepted"
	//

	UI_DrawCenteredString(center, "Accepted", fontsize, alpha, 0);

	//
	// Quest name
	//

	center_y += UI(18);

	UI_DrawCenteredString(center, strcat("^3", quest_notify_name), fontsize, alpha, UI(8));
};

//
// Quest Completion Notification
//

void() Draw_QuestComplete =
{
	if (quest_complete_time <= time)
		return;

	float alpha;

	if (quest_complete_time - time < 1)
		alpha = quest_complete_time - time;
	else
		alpha = 1;

	//
	// Notification graphic
	//

	vector size;
	size_x = UI(300);
	size_y = UI(200);

	vector pos;
	pos_x = (g_width - size_x) * 0.5;
	pos_y = UI(75);

	drawpic(pos, "progs/q_cmplt.png", size, '1 1 1', alpha, 0);

	//
	// Notification text
	//

	vector center;
	float fontsize;

	fontsize = UI(16);

	center_x = g_width * 0.5;
	center_y = pos_y + size_y + UI(8);

	//
	// "Completed"
	//

	UI_DrawCenteredString(center, "Completed", fontsize, alpha, 0);

	//
	// Quest name
	//

	center_y += UI(18);

	UI_DrawCenteredString(center, strcat("^3", quest_complete_name), fontsize, alpha, UI(8));
};

//
// Quest Tracker Update
//

float quest_tracker_alpha[64];
float quest_tracker_target[64];
float quest_tracker_collapsed;

void() QuestTracker_Update =
{
    float i;
    float speed;

    speed = frametime * 6;

    for (i = 0; i < quest_count; i++)
    {
        if (quest_log[i].status == QUEST_ACTIVE ||
            quest_log[i].status == QUEST_COMPLETE)
            quest_tracker_target[i] = 1;
        else
            quest_tracker_target[i] = 0;

        if (quest_tracker_alpha[i] < quest_tracker_target[i])
        {
            quest_tracker_alpha[i] += speed;

            if (quest_tracker_alpha[i] > 1)
                quest_tracker_alpha[i] = 1;
        }

        if (quest_tracker_alpha[i] > quest_tracker_target[i])
        {
            quest_tracker_alpha[i] -= speed;

            if (quest_tracker_alpha[i] < 0)
                quest_tracker_alpha[i] = 0;
        }
    }
};

//
// Quest Tracker
//
// The panel ends above the chat box (and above the hotbar where that sits over the chat box).
// When the quests don't all fit, whole quests are shown from quest_tracker_scroll on, with a
// "+N more" line at the bottom. The mouse wheel over the panel scrolls it in cursor mode.
//

float() Hotbar_LayoutTop; // cl_hotbar.qc

float quest_tracker_order[64]; // quest_log indices in display order: active first, then complete
float quest_tracker_count;
float quest_tracker_scroll;    // quests skipped at the top
float quest_tracker_overflow;  // the last drawn panel didn't fit everything
vector quest_tracker_pos;      // last drawn panel, for the mouse wheel
vector quest_tracker_size;

// Height of one quest: name, objectives, gap
float(float q) QuestTracker_QuestHeight =
{
	float gap = UI(8);

	if (quest_log[q].status == QUEST_COMPLETE)
		gap = UI(4);

	return UI(12) + UI(8) * quest_log[q].objective_count + gap;
};

// Append the visible quests with this status to the display order
void(float status) QuestTracker_Collect =
{
	float i;

	for (i = 0; i < quest_count; i++)
	{
		if (quest_log[i].status != status)
			continue;
		if (quest_tracker_alpha[i] <= 0)
			continue;

		quest_tracker_order[quest_tracker_count] = i;
		quest_tracker_count++;
	}
};

// One line of the panel, a little smaller when it is too long for it ("Enter the Tomb of the Sun King 0 / 1" ran off the screen)
void(vector at, string text, float maxw, float alpha) QuestTracker_Text =
{
	vector sz = MENU_TEXT_SMALL;
	float w = stringwidth(text, TRUE, sz);
	if (w > maxw)
	{
		at_y += sz_y * 0.5 * (1 - maxw / w);
		sz *= maxw / w;
	}
	drawstring(at, text, sz, '1 1 1', alpha, 0);
};

void(vector at, float q) QuestTracker_DrawQuest =
{
	float alpha = quest_tracker_alpha[q];
	float complete = (quest_log[q].status == QUEST_COMPLETE);
	float objective;
	string color;
	string line;

	at_x += (1 - alpha) * UI(10); // slides in while fading

	color = "^7";
	if (complete)
		color = "^2";

	QuestTracker_Text(at, strcat(color, quest_log[q].name), UI(168), alpha);

	at_x += UI(14);
	at_y += UI(12);

	for (objective = 0; objective < quest_log[q].objective_count; objective++)
	{
		if (complete)
			line = strcat("^2", quest_log[q].objective_text[objective]);
		else
		{
			color = "^3";

			if (quest_log[q].objective_progress[objective] >= quest_log[q].objective_needed[objective])
				color = "^2";

			line = strcat(color, quest_log[q].objective_text[objective], " ", ftos(rint(quest_log[q].objective_progress[objective])), " / ", ftos(rint(quest_log[q].objective_needed[objective])));
		}

		QuestTracker_Text(at, line, UI(154), alpha);

		at_y += UI(8);
	}
};

void() Draw_QuestTracker =
{
	float padding = UI(6);
	float header_h = UI(22);
	float footer_h = UI(14);

	float i;
	float y;
	float h;
	float total;
	float room;
	float last_start;
	float below;

	vector pos;
	vector size;
	vector chat_pos;

	string collapse_text;
	string more;

	quest_tracker_overflow = FALSE;
	quest_tracker_count = 0;
	QuestTracker_Collect(QUEST_ACTIVE);
	QuestTracker_Collect(QUEST_COMPLETE);

	if (!quest_tracker_count)
		return;

	//
	// Panel size, limited to the space above the chat box
	//

	size = [UI(180), UI(20), 0];
	pos = [g_width - size_x - UI(8), UI(200), 0]; // below the System / PvP buttons (cl_hud.qc)
	if (autocvar_tremor_show_framerate > 0)
		pos_y += UI(18); // the buttons stepped down for the framerate row; follow them

	if (!quest_tracker_collapsed)
	{
		chat_pos = ChatBox_Pos();
		room = min(chat_pos_y, Hotbar_LayoutTop()) - UI(6) - pos_y;

		total = header_h;
		for (i = 0; i < quest_tracker_count; i++)
			total += QuestTracker_QuestHeight(quest_tracker_order[i]);

		if (total > room)
		{
			quest_tracker_overflow = TRUE;
			total = room;

			// Furthest scroll: the first quest from which all the rest fit
			h = header_h + footer_h;
			last_start = quest_tracker_count;
			for (i = quest_tracker_count - 1; i >= 0; i--)
			{
				h += QuestTracker_QuestHeight(quest_tracker_order[i]);
				if (h > room)
					break;
				last_start = i;
			}
			if (last_start > quest_tracker_count - 1)
				last_start = quest_tracker_count - 1;

			quest_tracker_scroll = bound(0, quest_tracker_scroll, last_start);
		}
		else
			quest_tracker_scroll = 0;

		size_y = total;
	}

	quest_tracker_pos = pos;
	quest_tracker_size = size;

	//
	// Background
	//

	drawfill(pos, size, '0 0 0', 0.25);

	//
	// Header
	//

	drawstring(pos + [padding, UI(8), 0], "^3Quests", MENU_TEXT_SMALL, '1 1 1', 1, 0);

	//
	// Collapse button
	//

	if (quest_tracker_collapsed)
		collapse_text = " + ";
	else
		collapse_text = " - ";

	my_button("quest_tracker_collapse", pos + [size_x - UI(28), UI(4)], [UI(20), UI(12)], collapse_text, "") ? quest_tracker_collapsed = !quest_tracker_collapsed : 0;

	if (quest_tracker_collapsed)
	{
		quest_tracker_overflow = FALSE;
		return;
	}

	//
	// Quests
	//

	room = size_y;
	if (quest_tracker_overflow)
		room -= footer_h;

	y = header_h;
	for (i = quest_tracker_scroll; i < quest_tracker_count; i++)
	{
		h = QuestTracker_QuestHeight(quest_tracker_order[i]);
		if (y + h > room + 0.5) // 0.5: rounding when everything fits exactly
			break;

		QuestTracker_DrawQuest(pos + [padding, y, 0], quest_tracker_order[i]);
		y += h;
	}

	//
	// What is out of view
	//

	if (quest_tracker_overflow)
	{
		below = quest_tracker_count - i;

		if (below > 0)
			more = strcat("+", ftos(below), " more");
		else
			more = strcat("+", ftos(quest_tracker_scroll), " above");

		if (cursor_mode)
			more = strcat(more, " (mouse wheel)");

		drawstring(pos + [padding, size_y - UI(11), 0], strcat("^3", more), MENU_TEXT_SMALL, '1 1 1', 0.8, 0);
	}
};

// TRUE = the wheel scrolled the tracker and is used up (called from CSQC_InputEvent in cl_main.qc).
// Same rules as Chat_ScrollInput: cursor mode, no menu open, cursor over the panel. One quest a notch.
float(float evtype, float scanx) QuestTracker_ScrollInput =
{
	if (evtype != IE_KEYDOWN)
		return FALSE;
	if (scanx != K_MWHEELUP)
	{
		if (scanx != K_MWHEELDOWN)
			return FALSE;
	}
	if (!quest_tracker_overflow)
		return FALSE;
	if (!cursor_mode)
		return FALSE;
	if (!getstatf(STAT_LOGGEDIN))
		return FALSE;
	if (getstatf(STAT_MENU) != MENU_OFF)
		return FALSE;
	if (cursor_pos_x < quest_tracker_pos_x)
		return FALSE;
	if (cursor_pos_x > quest_tracker_pos_x + quest_tracker_size_x)
		return FALSE;
	if (cursor_pos_y < quest_tracker_pos_y)
		return FALSE;
	if (cursor_pos_y > quest_tracker_pos_y + quest_tracker_size_y)
		return FALSE;

	if (scanx == K_MWHEELUP)
		quest_tracker_scroll = max(0, quest_tracker_scroll - 1);
	else
		quest_tracker_scroll += 1; // clamped when drawn (Draw_QuestTracker)

	return TRUE;
};

//
// Quest Objective Complete Notification
//

void() Draw_QuestObjectiveComplete =
{
	if (time >= quest_objective_notify_time)
		return;

	vector screen;
	screen_x = g_width;
	screen_y = g_height;

	float cx = screen_x * 0.5;
	float duration = 3;

	float t = (quest_objective_notify_time - time) / duration;
	t = bound(0, t, 1);

	float fade;
	if (t < 0.33)
		fade = t / 0.33;
	else
		fade = 1;

	string title = "Objective Complete";
	string msg = quest_objective_notify_text;

	vector title_size = '14 14 0';
	vector size = '16 16 0';

	float title_width = stringwidth(title, 0, title_size);
	float text_width = stringwidth(msg, 0, size);

	vector title_pos;
	title_pos_x = floor(cx - title_width * 0.5);
	title_pos_y = UI(55);

	vector pos;
	pos_x = floor(cx - text_width * 0.5);
	pos_y = UI(75);

	// Title shadow
	drawstring(title_pos + '2 2 0', title, title_size, '0 0 0', fade * 0.6, 0);

	// Title
	drawstring(title_pos, title, title_size, '1 1 1', fade, 0);

	// Objective shadow
	drawstring(pos + '2 0 0', msg, size, '0 0 0', fade * 0.6, 0);
	drawstring(pos + '-2 0 0', msg, size, '0 0 0', fade * 0.6, 0);
	drawstring(pos + '0 2 0', msg, size, '0 0 0', fade * 0.6, 0);
	drawstring(pos + '0 -2 0', msg, size, '0 0 0', fade * 0.6, 0);

	// Objective
	drawstring(pos, msg, size, '1 0.82 0.15', fade, 0);
};