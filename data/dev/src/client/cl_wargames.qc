//
// War Games on the client (2026-12-29): the window (/wargames, or the Herald in Elderfen), the "your battle is ready" box, the score at the top and the
// table of everybody (Tab, and when it is over). The server decides everything: server/sv_wargames.qc. Numbers: sh_wargames.qc.
//

float wg_marks, wg_queued, wg_botson, wg_won, wg_fought, wg_maybuy;
float wg_waiting[WG_MODES], wg_fighting[WG_MODES];
float wg_page;                     // 0 the battles, 1 the Herald's gear
float wg_shoppage;                 // Rewards shelf: 0 Pitborn/Reaper, 1 Ascendant armor, 2 Ascendant arms
float wg_ready_mode, wg_ready_end; // mode + 1

float wgs_time;                    // when the last score came, 0 = no battle

// Killed in a battle: the camera follows your killer until you respawn (WG_KillCam below)
float wg_kill_entnum;              // the killer's entnum, 0 = nobody to watch (a fall, your own hand)
string wg_kill_name;
float wg_kill_until;               // cltime you may respawn (attack), the server puts you up a second later
vector wg_cam_pos;                 // smoothed camera position, '0 0 0' = not started
float wg_cam_yaw;                  // smoothed facing the camera sits behind
vector wg_cam_at;                  // last place the killer was seen, held if they vanish
float wgs_phase, wgs_end, wgs_a, wgs_b, wgs_team, wgs_flag[3];
float wg_out_until;               // cltime the forfeit falls if still outside the field, 0 = inside (WGM_OUT)

#define WGB_MAX 16
float wgb_count;
float wgb_bits[WGB_MAX], wgb_kills[WGB_MAX], wgb_deaths[WGB_MAX], wgb_caps[WGB_MAX];
string wgb_name[WGB_MAX];

vector(float t) WG_Rgb = { return (t == WG_CRIMSON) ? '1 0.36 0.28' : '0.38 0.68 1'; };

void() WG_Read =
{
	float i, n, b, k, d, c;
	string s;
	float what = readbyte();

	if (what == WGM_WINDOW)
	{
		wg_marks = readfloat();
		wg_queued = readbyte();
		wg_botson = readbyte();
		wg_won = readshort();
		wg_fought = readshort();
		wg_maybuy = readbyte();
		for (i = 0; i < WG_MODES; i++)
		{
			wg_waiting[i] = readbyte();
			wg_fighting[i] = readbyte();
		}
		if (!wg_maybuy)
			wg_page = 0;
	}
	else if (what == WGM_SCORE)
	{
		wgs_phase = readbyte();
		if (wgs_phase != WGP_FIGHT)
		{
			// Battle over (or not started): the respawn and return-to-arena
			// prompts belong to the fight, never carry them into the table
			// or the next battle (cook pass B).
			wg_kill_entnum = 0;
			wg_kill_until = 0;
			wg_kill_name = "";
			wg_out_until = 0;
		}
		wgs_end = cltime + readshort();
		wgs_a = readshort();
		wgs_b = readshort();
		b = readbyte();
		wgs_team = b & 3;
		wgs_flag[WG_CRIMSON] = floor(b / 4) & 3;
		wgs_flag[WG_AZURE] = floor(b / 16) & 3;
		wgs_time = cltime;
	}
	else if (what == WGM_BOARD)
	{
		n = readbyte();
		wgb_count = 0;
		for (i = 0; i < n; i++)
		{
			b = readbyte();
			k = readshort();
			d = readshort();
			c = readbyte();
			s = readstring();
			if (wgb_count >= WGB_MAX) // always read in full
				continue;
			wgb_bits[wgb_count] = b;
			wgb_kills[wgb_count] = k;
			wgb_deaths[wgb_count] = d;
			wgb_caps[wgb_count] = c;
			wgb_name[wgb_count] = s;
			wgb_count++;
		}
	}
	else if (what == WGM_READY)
	{
		wg_ready_mode = readbyte();
		wg_ready_end = cltime + readbyte();
	}
	else if (what == WGM_KILLED)
	{
		wg_kill_until = cltime + readbyte();
		wg_kill_entnum = readentitynum();
		wg_kill_name = readstring();
		wg_cam_pos = '0 0 0'; // glide from where you fell
		wg_cam_at = '0 0 0';
	}
	else if (what == WGM_OUT)
	{
		float left = readbyte();
		wg_out_until = left ? cltime + left : 0;
	}
};

// Same side in a battle (lock-on, name tags)
float(entity a, entity b) WG_SameTeam =
{
	if (!a.wg_team)
		return FALSE;
	return (a.wg_team == b.wg_team);
};

float() WG_InBattle = { return (WG_Active() && wgs_time > 0); };

string(float s) WG_Clock =
{
	s = max(0, ceil(s));
	float m = floor(s / 60), r = s - m * 60;
	return strcat(ftos(m), (r < 10) ? ":0" : ":", ftos(r));
};

// ============================================================ THE WINDOW

float() Party_LocalIsLeader; // cl_social.qc
void(float i, float y) WG_Mode =
{
	string s;
	sui_fill([UI(18), UI(y)], [UI(404), UI(78)], MENU_BG_DARK, 0.7, 0);
	sui_border_box([UI(18), UI(y)], [UI(404), UI(78)], 1, MENU_BORDER, 0.5, 0);
	sui_text([UI(30), UI(y + 9)], MENU_TEXT_MEDIUM, WG_Table[i].name, '1 0.85 0.4', 1, 0);
	sui_text([UI(30), UI(y + 32)], MENU_TEXT_SMALL, WG_Table[i].place, MENU_TEXT_1, 1, 0);
	sui_text([UI(30), UI(y + 46)], MENU_TEXT_SMALL, WG_Table[i].rules, MENU_TEXT_2, 1, 0);
	if (wg_fighting[i])
		s = sprintf("%g fighting now", wg_fighting[i]);
	else
		s = "No battle right now";
	if (wg_waiting[i])
		s = strcat(s, sprintf(", %g in the queue", wg_waiting[i]));
	sui_text([UI(30), UI(y + 60)], MENU_TEXT_SMALL, s, MENU_TEXT_2, 0.8, 0);

	if (wg_queued == i + 1)
	{
		if (my_button(strcat("wg_leave", ftos(i)), [UI(322), UI(y + 8)], [UI(90), UI(26)], "Leave Queue", ""))
			sendevent("WG", "ff", WGO_LEAVE, 0);
	}
	else if (getstatf(STAT_LEVEL) < WG_LEVEL)
		HUD_DisabledButton([UI(322), UI(y + 8)], [UI(90), UI(26)], sprintf("Level %g", WG_LEVEL));
	else if (my_button(strcat("wg_join", ftos(i)), [UI(322), UI(y + 8)], [UI(90), UI(26)], Party_LocalIsLeader() ? "Queue Party" : "Join Queue", ""))
		sendevent("WG", "ff", WGO_QUEUE, i);
};

void() WG_BattlePage =
{
	float i, y = 88;
	string s;
	sui_set_default_kb_focus("wg_join0");
	for (i = 0; i < WG_MODES; i++)
	{
		WG_Mode(i, y);
		y += 86;
	}
	// bots
	vector box = [UI(11), UI(11)];
	sui_fill([UI(18), UI(y + 4)], box, wg_botson ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER, wg_botson ? 1 : 0.35, 0);
	sui_border_box([UI(18), UI(y + 4)], box, 1, sui_is_hovered("wg_bots") ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
	sui_text([UI(36), UI(y + 5)], MENU_TEXT_SMALL, "Fight with bots when there are not enough players", MENU_TEXT_1, 1, 0);
	sui_action_element([UI(18), UI(y + 1)], [UI(300), UI(17)], "wg_bots", sui_noop);
	if (sui_is_clicked("wg_bots"))
	{
		localsound("menu/menu_next.wav");
		sendevent("WG", "ff", WGO_BOTS, wg_botson ? 0 : 1);
	}
	s = wg_botson ? "A battle starts within seconds, and players take the bots' places." : "Real players only. It starts once there are two of you.";
	sui_text([UI(36), UI(y + 20)], MENU_TEXT_SMALL, s, MENU_TEXT_2, 1, 0);
	sui_text([UI(36), UI(y + 34)], MENU_TEXT_SMALL, "All levels meet as equals. You lose no gold and return to where you stood.", MENU_TEXT_2, 0.8, 0);
};

void() WG_ShopPage =
{
	float i, x, y, first, last, row;
	string key;
	vector size = [UI(198), UI(34)];

	// Three shelves of twelve or fewer: the window only fits six rows
	if (wg_shoppage == 1) { first = 12; last = 19; }
	else if (wg_shoppage == 2) { first = 19; last = WG_SHOPS; }
	else { first = 0; last = 12; }

	for (i = first; i < last; i++)
	{
		row = i - first;
		x = (row >= 6) ? 224 : 18;
		y = 104 + (row % 6) * 38;
		key = string_tolower(string_remove_spaces(WG_Shop[i].item));
		sui_fill([UI(x), UI(y)], size, MENU_BG_DARK, 0.7, 0);
		sui_border_box([UI(x), UI(y)], size, 1, sui_is_hovered(strcat("wg_item", ftos(i))) ? MENU_HIGHLIGHT : MENU_BORDER, 0.6, 0);
		sui_pic([UI(x + 3), UI(y + 3)], [UI(28), UI(28)], Icon_ItemPic(key), Icon_Tint(key), 1, 0);
		sui_text([UI(x + 36), UI(y + 6)], MENU_TEXT_SMALL, WG_Shop[i].item, MENU_TEXT_1, 1, 0);
		if (WG_Shop[i].trade != "")
			sui_text([UI(x + 36), UI(y + 19)], MENU_TEXT_SMALL, sprintf("%g marks + %s", WG_Shop[i].marks, WG_Shop[i].trade), (wg_marks >= WG_Shop[i].marks) ? '0.55 1 0.55' : '1 0.5 0.4', 1, 0);
		else
			sui_text([UI(x + 36), UI(y + 19)], MENU_TEXT_SMALL, sprintf("%g marks", WG_Shop[i].marks), (wg_marks >= WG_Shop[i].marks) ? '0.55 1 0.55' : '1 0.5 0.4', 1, 0);
		sui_action_element([UI(x), UI(y)], [UI(142), UI(34)], strcat("wg_item", ftos(i)), sui_noop);
		if (sui_is_hovered(strcat("wg_item", ftos(i))))
		{
			tt_contents = Tooltip_ItemText(key);
			tt_clear_finished = time + 0.1;
		}
		if (wg_marks < WG_Shop[i].marks)
			HUD_DisabledButton([UI(x + 146), UI(y + 6)], [UI(46), UI(22)], "Buy");
		else if (my_button(strcat("wg_buy", ftos(i)), [UI(x + 146), UI(y + 6)], [UI(46), UI(22)], "Buy", ""))
			sendevent("WG", "ff", WGO_BUY, i);
	}
	if (wg_shoppage == 0)
		sui_text([UI(18), UI(86)], MENU_TEXT_SMALL, sprintf("Every piece takes %g%% off the blows of other players.", WG_RESOLVE), MENU_TEXT_2, 1, 0);
	else if (wg_shoppage == 1)
		sui_text([UI(18), UI(86)], MENU_TEXT_SMALL, sprintf("Ascendant (85): %g%% Resolve a piece, upgrade your Reaper set.", WG_RESOLVE_ASCENDANT), MENU_TEXT_2, 1, 0);
	else
		sui_text([UI(18), UI(86)], MENU_TEXT_SMALL, sprintf("Ascendant arms (85): +%g%% damage against players.", WG_PLAYER_DAMAGE), MENU_TEXT_2, 1, 0);
	if (my_button("wg_shelf0", [UI(292), UI(80)], [UI(40), UI(20)], wg_shoppage == 0 ? "^3Gear" : "Gear", ""))
		wg_shoppage = 0;
	if (my_button("wg_shelf1", [UI(336), UI(80)], [UI(40), UI(20)], wg_shoppage == 1 ? "^3Armor" : "Armor", ""))
		wg_shoppage = 1;
	if (my_button("wg_shelf2", [UI(380), UI(80)], [UI(40), UI(20)], wg_shoppage == 2 ? "^3Arms" : "Arms", ""))
		wg_shoppage = 2;
};

// PvP out in the world: on or off. Nothing to choose where it isn't allowed (STAT_PVP 0: towns)
void(float y) WG_PvpSwitch =
{
	float pvp = getstatf(STAT_PVP);
	sui_text([UI(18), UI(y + 5)], MENU_TEXT_SMALL, (pvp == 1) ? "Open world PvP: ^1On" : "Open world PvP: ^2Off", MENU_TEXT_1, 1, 0);
	if (!pvp)
		HUD_DisabledButton([UI(150), UI(y)], [UI(90), UI(22)], "Not here");
	else if (my_button("wg_pvp", [UI(150), UI(y)], [UI(90), UI(22)], (pvp == 1) ? "Turn Off" : "Turn On", ""))
		sendevent("User_TogglePVP", "");
};

// The crossed swords under the compass (cl_hud.qc): opens the window, or closes it
void() WG_HudButton =
{
	if (WG_Active())
		Chat_System("You are in a battle. /leavebattle ends it for you, without a reward.");
	else if (getstatf(STAT_MENU) == MENU_WARGAMES)
		sendevent("ShutDownMenus", "");
	else
		sendevent("WG", "ff", WGO_OPEN, 0);
};

void() User_WarGamesScreen =
{
	vector size = [UI(440), UI(384)];

	if (getstatf(STAT_HEALTH) <= 0)
		return;
	drawfill('0 0', [g_width, g_height], '0 0 0', 0.5);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(22)], MENU_TEXT_MEDIUM, "War Games", '0 1 1', 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(18), UI(28)], MENU_TEXT_SMALL, sprintf("Reaper Marks: %g", wg_marks), '1 0.85 0.4', 1, 0);
	sui_text([UI(340), UI(28)], MENU_TEXT_SMALL, sprintf("Won %g of %g", wg_won, wg_fought), MENU_TEXT_2, 1, 0);

	if (wg_maybuy)
	{
		if (my_button("wg_tab0", [UI(118), UI(50)], [UI(100), UI(22)], wg_page ? "Battles" : "^3Battles", ""))
			wg_page = 0;
		if (my_button("wg_tab1", [UI(222), UI(50)], [UI(100), UI(22)], wg_page ? "^3Rewards" : "Rewards", ""))
			wg_page = 1;
	}
	else
	{
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
		sui_text([0, UI(56)], MENU_TEXT_SMALL, "Oswin the Herald in Elderfen trades gear for your marks.", MENU_TEXT_2, 1, 0);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	}
	if (wg_page)
		WG_ShopPage();
	else
		WG_BattlePage();

	sui_frame_9slice([0, 0], size, UI(36));
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	WG_PvpSwitch(350);
	if (my_button("wg_close", [UI(352), UI(346)], [UI(70), UI(24)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};

// ============================================================ THE READY BOX: over everything, menus too

void() WG_DrawReady =
{
	vector size = [UI(280), UI(104)];
	vector pos;

	if (!wg_ready_mode || cltime > wg_ready_end || wg_ready_mode > WG_MODES || WG_Active())
		return;
	pos = [(g_width - size_x) * 0.5, UI(96)];
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BG, 0.95, 0);
	sui_border_box([0, 0], size, 2, '1 0.78 0.18', 0.6 + 0.4 * sin(cltime * 5), 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(10)], MENU_TEXT_MEDIUM, "Your battle is ready", '1 0.85 0.4', 1, 0);
	sui_text([0, UI(34)], MENU_TEXT_SMALL, sprintf("%s, %s (%g)", WG_Table[wg_ready_mode - 1].name, WG_Table[wg_ready_mode - 1].place, ceil(wg_ready_end - cltime)), MENU_TEXT_1, 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (my_button("wg_enter", [UI(18), UI(54)], [UI(118), UI(26)], "Enter Battle", ""))
		sendevent("WG", "ff", WGO_ENTER, 0);
	if (my_button("wg_decline", [UI(144), UI(54)], [UI(118), UI(26)], "Not Now", ""))
		sendevent("WG", "ff", WGO_DECLINE, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	if (!cursor_mode)
		sui_text([0, UI(86)], MENU_TEXT_SMALL, "or type /enter", MENU_TEXT_2, 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_pop_frame();
};

// ============================================================ IN THE BATTLE

void(string s, vector pos, float size, vector col, float align) WG_Text = // align 0 left, 0.5 middle, 1 right
{
	vector z = [size, size];
	pos_x -= stringwidth(s, TRUE, z) * align;
	drawstring(pos + [1, 1, 0], s, z, '0 0 0', 0.85, 0);
	drawstring(pos, s, z, col, 1, 0);
};

string(float f) WG_FlagWord = { return (f == 1) ? "taken" : (f == 2) ? "dropped" : "safe"; };

void() WG_DrawScore =
{
	float k = UI_Scale(), mid = g_width * 0.5, left = wgs_end - cltime;
	string s;

	if (!WG_InBattle())
		return;
	drawfill([mid - 118 * k, 6 * k, 0], [236 * k, 40 * k, 0], '0.03 0.05 0.08', 0.6, 0);
	if (wgs_phase == WGP_WAIT)
	{
		WG_Text(WG_Table[wg_mode].name, [mid, 10 * k, 0], 13 * k, '1 0.85 0.4', 0.5);
		WG_Text(strcat("Begins in ", WG_Clock(left)), [mid, 27 * k, 0], 11 * k, '1 1 1', 0.5);
		return;
	}
	WG_Text((wgs_phase == WGP_OVER) ? "Over" : WG_Clock(left), [mid, 10 * k, 0], 14 * k, (left < 30) ? '1 0.5 0.4' : '1 1 1', 0.5);
	if (wg_mode == WG_CTF)
	{
		WG_Text(ftos(wgs_a), [mid - 40 * k, 8 * k, 0], 20 * k, WG_Rgb(WG_CRIMSON), 1);
		WG_Text(ftos(wgs_b), [mid + 40 * k, 8 * k, 0], 20 * k, WG_Rgb(WG_AZURE), 0);
		WG_Text("Crimson", [mid - 64 * k, 12 * k, 0], 11 * k, WG_Rgb(WG_CRIMSON), 1);
		WG_Text("Azure", [mid + 64 * k, 12 * k, 0], 11 * k, WG_Rgb(WG_AZURE), 0);
		WG_Text(strcat("flag ", WG_FlagWord(wgs_flag[WG_CRIMSON])), [mid - 64 * k, 30 * k, 0], 9 * k, wgs_flag[WG_CRIMSON] ? '1 0.85 0.4' : '0.7 0.7 0.7', 1);
		WG_Text(strcat("flag ", WG_FlagWord(wgs_flag[WG_AZURE])), [mid + 64 * k, 30 * k, 0], 9 * k, wgs_flag[WG_AZURE] ? '1 0.85 0.4' : '0.7 0.7 0.7', 0);
		WG_Text(strcat("You are ", WG_TeamName(wgs_team)), [mid, 31 * k, 0], 9 * k, WG_Rgb(wgs_team), 0.5);
	}
	else
	{
		s = sprintf("You %g", wgs_a);
		WG_Text(s, [mid - 44 * k, 12 * k, 0], 13 * k, '0.55 1 0.55', 1);
		WG_Text(sprintf("Best %g", wgs_b), [mid + 44 * k, 12 * k, 0], 13 * k, '1 0.85 0.4', 0);
		WG_Text(sprintf("First to %g kills", WG_Table[WG_DM].goal), [mid, 31 * k, 0], 9 * k, '0.7 0.7 0.7', 0.5);
	}
};

// Everybody, best first
void() WG_DrawBoard =
{
	float i, j, n, best, k = UI_Scale(), x, y, w = 330 * k, h, t, bits;
	float used[WGB_MAX];
	vector col;

	h = (58 + wgb_count * 15) * k;
	x = (g_width - w) * 0.5;
	y = max(54 * k, (g_height - h) * 0.42);
	drawfill([x, y, 0], [w, h, 0], '0.03 0.05 0.08', 0.88, 0);
	WG_Text(strcat(WG_Table[wg_mode].name, ", ", WG_Table[wg_mode].place), [g_width * 0.5, y + 8 * k, 0], 14 * k, '1 0.85 0.4', 0.5);
	y += 32 * k;
	WG_Text("Kills", [x + 215 * k, y, 0], 9 * k, '0.7 0.7 0.7', 1);
	WG_Text("Deaths", [x + 262 * k, y, 0], 9 * k, '0.7 0.7 0.7', 1);
	if (wg_mode == WG_CTF)
		WG_Text("Flags", [x + 312 * k, y, 0], 9 * k, '0.7 0.7 0.7', 1);
	y += 14 * k;
	for (i = 0; i < WGB_MAX; i++)
		used[i] = FALSE;
	for (n = 0; n < wgb_count; n++)
	{
		best = -1;
		for (j = 0; j < wgb_count; j++)
		{
			if (used[j])
				continue;
			if (best < 0)
			{
				best = j;
				continue;
			}
			t = (floor(wgb_bits[best] / 4) - floor(wgb_bits[j] / 4)) * 100000 + (wgb_caps[j] - wgb_caps[best]) * 1000 + (wgb_kills[j] - wgb_kills[best]) * 10 - (wgb_deaths[j] - wgb_deaths[best]) * 0.01;
			if (t > 0)
				best = j;
		}
		used[best] = TRUE;
		bits = wgb_bits[best];
		t = floor(bits / 4);
		col = t ? WG_Rgb(t) : '0.9 0.9 0.9';
		if (bits & 2)
			drawfill([x + 6 * k, y - 2 * k, 0], [w - 12 * k, 14 * k, 0], '1 1 1', 0.12, 0);
		WG_Text(strcat(wgb_name[best], (bits & 1) ? " ^8(bot)" : ""), [x + 14 * k, y, 0], 11 * k, col, 0);
		WG_Text(ftos(wgb_kills[best]), [x + 215 * k, y, 0], 11 * k, '1 1 1', 1);
		WG_Text(ftos(wgb_deaths[best]), [x + 262 * k, y, 0], 11 * k, '1 1 1', 1);
		if (wg_mode == WG_CTF)
			WG_Text(ftos(wgb_caps[best]), [x + 312 * k, y, 0], 11 * k, '1 1 1', 1);
		y += 15 * k;
	}
};

// Where the flags are, over everything (Capture the Flag)
void() WG_DrawFlags =
{
	entity e;
	vector p;
	float k = UI_Scale(), t;
	string s;

	if (!WG_InBattle() || wg_mode != WG_CTF || wgs_phase != WGP_FIGHT)
		return;
	for (e = world; (e = find(e, classname, "player")); )
	{
		t = e.wg_carry;
		if (!t || e.entnum == player_localentnum)
			continue;
		p = project(e.origin + '0 0 100');
		if (p_z <= 0)
			continue;
		s = (e.wg_team == wgs_team) ? "protect" : "stop";
		WG_Text(s, [p_x, p_y - 12 * k, 0], 11 * k, WG_Rgb(t), 0.5);
	}
	for (e = world; (e = find(e, classname, "player")); )
		if (e.entnum == player_localentnum && e.wg_carry)
			WG_Text("You carry the flag. Bring it home!", [g_width * 0.5, 54 * k, 0], 13 * k, WG_Rgb(e.wg_carry), 0.5);
};

// ============================================================ THE DEAD WATCH THEIR KILLER
// Until you respawn the camera sits behind whoever killed you (the server keeps them
// networked to you past the 2500 cull, sv_customdefs.qc Net_InRange). camera_mode is
// never touched, so respawning hands back exactly the view you died in.

entity() WG_Killer =
{
	entity e;
	if (!wg_kill_entnum)
		return world;
	e = findfloat(world, entnum, wg_kill_entnum);
	if (!e)
		return world;
	if (e.classname != "player" || e.entnum == player_localentnum)
		return world;
	// Identity check (cook pass B): entnums are recycled, so a killer who
	// disconnects mid-watch could hand their number to an unrelated player
	// and the camera would follow a stranger. The name the server sent with
	// WGM_KILLED must still match; a mismatch holds the last place seen.
	if (wg_kill_name != "")
	{
		if (e.netname != wg_kill_name)
			return world;
	}
	return e;
};

// 0..1, for the death screen to thin out while you watch (cl_hud.qc, like Dracula_Watching)
float() WG_KillCamWatching =
{
	if (getstatf(STAT_HEALTH) > 0)
	{
		wg_kill_entnum = 0;
		wg_kill_until = 0;
		return 0;
	}
	if (!WG_InBattle() || wgs_phase != WGP_FIGHT || !wg_kill_entnum)
		return 0;
	if (cltime > wg_kill_until + 2) // the server puts you up at +1; past that something is stale
		return 0;
	return 1;
};

// From CSQC_UpdateView where the death camera would run (cl_main.qc). TRUE = camera placed
float() WG_KillCam =
{
	entity k;
	vector at, eye, d;
	float k_yaw, glide;

	if (!WG_KillCamWatching())
		return FALSE;
	k = WG_Killer();
	if (k)
	{
		wg_cam_at = k.origin + '0 0 48';
		k_yaw = k.angles_y;
	}
	else if (wg_cam_at == '0 0 0')
		return FALSE; // never saw them: the old death camera
	else
		k_yaw = wg_cam_yaw; // they died / left / respawned away: hold the last place seen

	if (wg_cam_pos == '0 0 0')
	{
		wg_cam_pos = getproperty(VF_ORIGIN); // where you fell: glide, do not snap
		wg_cam_yaw = view_angles_y;
	}
	// Behind the killer, a little above, looking at them. Their own facing turns
	// slowly enough to follow; a respawn teleport is a cut, not a flight across the field.
	wg_cam_yaw = LerpYaw(wg_cam_yaw, k_yaw, 2.5, frametime);
	makevectors([0, wg_cam_yaw, 0]);
	eye = wg_cam_at - v_forward * 170 + '0 0 72';
	if (vlen(eye - wg_cam_pos) > 900)
		wg_cam_pos = eye;
	else
	{
		glide = min(1, frametime * 3.5);
		wg_cam_pos = wg_cam_pos + (eye - wg_cam_pos) * glide;
	}
	tracebox(wg_cam_at, '-8 -8 -8', '8 8 8', wg_cam_pos, MOVE_NOMONSTERS, world);
	eye = wg_cam_pos;
	if (!trace_startsolid)
		eye = trace_endpos + trace_plane_normal * 2;
	d = normalize(wg_cam_at - eye);
	setviewprop(VF_VIEWENTITY, 0);
	setviewprop(VF_ORIGIN, eye);
	setviewprop(VF_ANGLES, [LockOn_ViewPitch(d), LockOn_ViewYaw(d), 0]);
	return TRUE;
};

void() WG_DrawKilled =
{
	float k = UI_Scale(), left;
	string s;

	if (getstatf(STAT_HEALTH) > 0 || !WG_InBattle() || wgs_phase != WGP_FIGHT || !wg_kill_until)
		return;
	left = wg_kill_until - cltime;
	if (wg_kill_name != "")
		s = strcat("Killed by ", wg_kill_name);
	else
		s = "You have fallen";
	WG_Text(s, [g_width * 0.5, g_height * 0.68, 0], 15 * k, '1 0.85 0.4', 0.5);
	if (left > 0)
		s = sprintf("Respawning in %g", ceil(left));
	else
		s = Pad_Icons() ? "Press A to respawn" : "Press Attack to respawn";
	WG_Text(s, [g_width * 0.5, g_height * 0.73, 0], 13 * k, '1 1 1', 0.5);
};

// Outside the field: the forfeit countdown (the server decides, WGM_OUT)
void() WG_DrawOutside =
{
	float k = UI_Scale(), left;

	if (!wg_out_until || wgs_phase != WGP_FIGHT)
		return;
	left = wg_out_until - cltime;
	if (left <= 0)
		return;
	WG_Text(sprintf("Return to the arena! %g", ceil(left)), [g_width * 0.5, g_height * 0.30, 0], 17 * k, '1 0.36 0.28', 0.5);
	WG_Text("Leave the field and you forfeit: no Reaper Marks.", [g_width * 0.5, g_height * 0.30 + 20 * k, 0], 12 * k, '1 1 1', 0.5);
};

// From CSQC_UpdateView, inside the sui frame, after the rest of the screen
void() WG_Hud =
{
	WG_DrawReady();
	if (!WG_InBattle())
		return;
	WG_DrawFlags();
	WG_DrawScore();
	WG_DrawOutside();
	WG_DrawKilled();
	if (showscores || wgs_phase == WGP_OVER)
		WG_DrawBoard();
};

// Chat commands (cl_chat.qc). TRUE = it was one
float(string cmd) WG_Command =
{
	if (cmd == "/wargames" || cmd == "/wg")
	{
		if (WG_Active())
			Chat_System("You are in a battle. /leavebattle ends it for you, without a reward.");
		else
			sendevent("WG", "ff", WGO_OPEN, 0);
		return TRUE;
	}
	if (cmd == "/enter")
	{
		sendevent("WG", "ff", WGO_ENTER, 0);
		return TRUE;
	}
	if (cmd == "/leavebattle")
	{
		sendevent("WG", "ff", WGO_QUIT, 0);
		return TRUE;
	}
	return FALSE;
};
