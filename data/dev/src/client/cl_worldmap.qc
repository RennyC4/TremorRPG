// The world map (2026-12-29): the window, the names on it and the blank paper over land you haven't seen. The server knows what you have seen
// (server/sv_worldmap.qc). Shader: scripts/tremor_worldmap.shader, glsl/tremor_worldmap.glsl. Picture: dev/tools/terrain/worldmap.py.

#define WM_CELLS 6144 // WM_W * WM_H
float wm_on[WM_CELLS];   // seen
float wm_ink[WM_CELLS];  // how much of it shows, 0 .. 1: new land comes up slowly
float wm_land[WM_CELLS]; // 1 = there is land
int wm_px[WM_CELLS];
float wm_landcount, wm_seen, wm_changed, wm_drawn;
var float wm_zoom = 1;
var vector wm_mid = '0.5 0.5';  // the middle of the window on the picture, 0 .. 1 from its top left
vector wm_pos, wm_size;     // the window on the screen
vector wm_drag;
float wm_dragging;

#define WMP_REGION 0
#define WMP_TOWN 1
#define WMP_DUNGEON 2
#define WMP_PLACE 3

typedef struct { string name; float kind; float x; float y; } wmplace_t;
#define WM_PLACES 34
wmplace_t WM_Place[WM_PLACES] = {
	{"Elderfen", WMP_TOWN, -2194, -2046}, {"Dunewatch", WMP_TOWN, -17664, -10240}, {"Frosthaven", WMP_TOWN, 15104, 14080}, {"Harrow", WMP_TOWN, 43600, 6240},
	{"Elderfen Mines", WMP_DUNGEON, -2112, 8192}, {"The Drowned Crypt", WMP_DUNGEON, 17600, -5056}, {"Tomb of the Sun King", WMP_DUNGEON, -20224, -10176},
	{"The Titan's Forge", WMP_DUNGEON, 8800, -20200}, {"Castle Dracula", WMP_DUNGEON, 55500, 19500},
	{"Bandit Camp", WMP_PLACE, -6500, 14600}, {"The Barrow", WMP_PLACE, -1560, 23464}, {"The Watch", WMP_PLACE, 27200, 7900}, {"Widow's Rest", WMP_PLACE, 35500, 11400},
	{"The Mill", WMP_PLACE, -7040, -448}, {"Standing Stones", WMP_PLACE, -23600, 13100}, {"Standing Stones", WMP_PLACE, 6300, -8300},
	{"Witch's Hut", WMP_PLACE, 49388, 5949}, {"The Great Falls", WMP_PLACE, 19328, 1024},
	{"The Sunscar Waste", WMP_REGION, -20500, -3000}, {"Frostfall", WMP_REGION, 18500, 18000}, {"Verdant Highlands", WMP_REGION, -21000, 17500},
	{"The Greymoor", WMP_REGION, 1500, 21500}, {"Cinder Reach", WMP_REGION, 6600, -22500}, {"Stillmere", WMP_REGION, 1700, -16800}, {"Titan Spine", WMP_REGION, 12500, -16500},
	{"Mire Coast", WMP_REGION, 21300, -11500}, {"Sunken Reach", WMP_REGION, 20500, -1800}, {"Elderfen Lake", WMP_REGION, -2300, 11300},
	{"Borgo Pass", WMP_REGION, 28300, 10700}, {"The Weeping Wood", WMP_REGION, 39300, 9300}, {"The Red Mere", WMP_REGION, 50500, 7200},
	{"The Field of Stakes", WMP_REGION, 40000, 20500}, {"The Winding Cliff", WMP_REGION, 56200, 15000}, {"The Duskmarch", WMP_REGION, 47000, 13500}
};

float(float x, float y) WM_Cell = // -1 = off the map
{
	x = floor((x - WM_X) / WM_CELL);
	y = floor((y - WM_Y) / WM_CELL);
	if (x < 0 || y < 0 || x >= WM_W || y >= WM_H)
		return -1;
	return y * WM_W + x;
};

void() WM_ReadLand =
{
	float f, x, y = 0;
	string line;

	wm_landcount = -1; // tried
	f = fopen("gfx/worldmap_land.txt", FILE_READ);
	if (f < 0)
		return;
	wm_landcount = 0;
	while ((line = fgets(f)))
	{
		if (y >= WM_H)
			break;
		for (x = 0; x < WM_W; x++)
		{
			if (str2chr(line, x) != '1')
				continue;
			wm_land[y * WM_W + x] = 1;
			wm_landcount++;
		}
		y++;
	}
	fclose(f);
};

void() WM_Read = // CSQC_WORLDMAP
{
	float i, j, k, c, b, r;
	float first = readbyte();
	float rows = readbyte();

	if (first)
	{
		for (i = 0; i < WM_CELLS; i++)
			wm_on[i] = 0;
	}
	for (i = 0; i < rows; i++)
	{
		r = readbyte();
		for (j = 0; j < 12; j++)
		{
			b = readbyte();
			if (r >= WM_H)
				continue;
			c = r * WM_W + j * 8;
			for (k = 0; k < 8; k++)
			{
				wm_on[c + k] = b % 2;
				b = floor(b / 2);
			}
		}
	}
	wm_changed = TRUE;
};

// The paper's edge moves: new land comes up over a second or so
void() WM_Ink =
{
	float i, v, step, moving = FALSE;

	if (!wm_landcount)
		WM_ReadLand();
	if (!wm_changed)
		return;
	step = bound(0.004, frametime, 0.1) * 0.9;
	wm_seen = 0;
	for (i = 0; i < WM_CELLS; i++)
	{
		v = wm_ink[i];
		if (wm_on[i])
		{
			if (wm_land[i])
				wm_seen++;
			if (v < 1)
			{
				v = min(1, v + step);
				moving = TRUE;
			}
		}
		else if (v)
		{
			v = 0;
			moving = TRUE;
		}
		wm_ink[i] = v;
		wm_px[i] = (int)floor(v * 255) * 0x010101i | 0xff000000i;
	}
	r_uploadimage("worldmap_seen", (int)WM_W, (int)WM_H, &wm_px[0]);
	wm_drawn = TRUE;
	wm_changed = moving;
};

vector(float x, float y) WM_Screen = // world to screen
{
	vector u;
	u_x = (x - WM_X) / (WM_W * WM_CELL);
	u_y = 1 - (y - WM_Y) / (WM_H * WM_CELL);
	u_z = 0;
	u = (u - wm_mid) * wm_zoom;
	return [wm_pos_x + (u_x + 0.5) * wm_size_x, wm_pos_y + (u_y + 0.5) * wm_size_y];
};

float(vector p, float edge) WM_Inside =
{
	if (p_x < wm_pos_x + edge || p_y < wm_pos_y + edge)
		return FALSE;
	return (p_x < wm_pos_x + wm_size_x - edge) && (p_y < wm_pos_y + wm_size_y - edge);
};

void() WM_Clamp =
{
	float h = 0.5 / wm_zoom;
	wm_mid_x = bound(h, wm_mid_x, 1 - h);
	wm_mid_y = bound(h, wm_mid_y, 1 - h);
	wm_mid_z = 0;
};

// Closer or farther; the point under the cursor stays where it is
void(float by, vector at) WM_ZoomAt =
{
	vector u;
	float old = wm_zoom;
	u_x = (at_x - wm_pos_x) / wm_size_x - 0.5;
	u_y = (at_y - wm_pos_y) / wm_size_y - 0.5;
	u_z = 0;
	wm_zoom = bound(1, wm_zoom * by, 6);
	wm_mid += u * (1 / old - 1 / wm_zoom);
	WM_Clamp();
};

float(float evtype, float scanx) WorldMap_ScrollInput = // CSQC_InputEvent. TRUE = used
{
	if (getstatf(STAT_MENU) != MENU_WORLDMAP || evtype != IE_KEYDOWN)
		return FALSE;
	if (scanx != K_MWHEELUP && scanx != K_MWHEELDOWN)
		return FALSE;
	WM_ZoomAt((scanx == K_MWHEELUP) ? 1.3 : 1 / 1.3, WM_Inside(_cursor_position, 0) ? _cursor_position : wm_pos + wm_size * 0.5);
	return TRUE;
};

void(vector p, string s, float size, vector col, float alpha) WM_Label = // centred, on a soft light edge like ink on paper
{
	vector z = [size, size];
	p_x = floor(p_x - stringwidth(s, TRUE, z) * 0.5);
	p_y = floor(p_y);
	vector paper = '0.93 0.87 0.72';
	drawstring(p + [-1, 0], s, z, paper, alpha * 0.55, 0);
	drawstring(p + [1, 0], s, z, paper, alpha * 0.55, 0);
	drawstring(p + [0, -1], s, z, paper, alpha * 0.55, 0);
	drawstring(p + [0, 1], s, z, paper, alpha * 0.55, 0);
	drawstring(p, s, z, col, alpha, 0);
};

float(float x, float y, float r) WM_Seen = // how well land around a spot is known, 0 .. 1
{
	float i, j, c, n = 0, k = 0;
	for (i = -r; i <= r; i++)
	{
		for (j = -r; j <= r; j++)
		{
			c = WM_Cell(x + i * WM_CELL, y + j * WM_CELL);
			k++;
			if (c >= 0)
				n += wm_ink[c];
		}
	}
	return n / k;
};

void(float k) WM_Marks =
{
	float i, a, s, big;
	vector p;
	string hover = "";
	vector hoverat = '0 0 0';
	vector ink = '0.16 0.10 0.05';
	float mouse = cursor_mode;

	// names of regions first, everything else over them
	for (i = 0; i < WM_PLACES; i++)
	{
		if (WM_Place[i].kind != WMP_REGION)
			continue;
		a = bound(0, WM_Seen(WM_Place[i].x, WM_Place[i].y, 2) * 2.4 - 0.5, 1);
		p = WM_Screen(WM_Place[i].x, WM_Place[i].y);
		if (a <= 0 || !WM_Inside(p, 8 * k))
			continue;
		WM_Label(p, WM_Place[i].name, 11 * k * bound(1, 0.7 + wm_zoom * 0.3, 1.7), '0.30 0.15 0.06', a * 0.85);
	}
	// bonfires you have seen
	s = 9 * k * bound(1, 0.7 + wm_zoom * 0.3, 1.6);
	for (i = 0; i < TRANSPORT_FIRES; i++)
	{
		p = Fire_Table[i].org;
		a = WM_Seen(p_x, p_y, 0) * ((wm_zoom > 2) ? 1 : 0.8);
		if (wm_zoom < 2 && (i == TRANSPORT_TOWN || Fire_Table[i].name == "Dunewatch" || Fire_Table[i].name == "Frosthaven" || Fire_Table[i].name == "Harrow Inn"))
			continue; // under the town's own sign
		p = WM_Screen(p_x, p_y);
		if (a <= 0 || !WM_Inside(p, s * 0.5))
			continue;
		drawpic(p - [s, s] * 0.5, "gfx/map_fire.png", [s, s], '1 1 1', a, 0);
		if (mouse && vlen(_cursor_position - p) < s * 0.7)
		{
			hover = strcat("Bonfire: ", Fire_Table[i].name);
			hoverat = p;
		}
	}
	for (i = 0; i < WM_PLACES; i++)
	{
		if (WM_Place[i].kind == WMP_REGION)
			continue;
		a = WM_Seen(WM_Place[i].x, WM_Place[i].y, 0);
		p = WM_Screen(WM_Place[i].x, WM_Place[i].y);
		big = (WM_Place[i].kind == WMP_TOWN) ? 15 : (WM_Place[i].kind == WMP_DUNGEON) ? 13 : 8;
		s = big * k * bound(1, 0.7 + wm_zoom * 0.3, 1.7);
		if (a <= 0 || !WM_Inside(p, s * 0.5))
			continue;
		drawpic(p - [s, s] * 0.5, (WM_Place[i].kind == WMP_TOWN) ? "gfx/map_town.png" : (WM_Place[i].kind == WMP_DUNGEON) ? "gfx/map_dungeon.png" : "gfx/map_place.png", [s, s], '1 1 1', a, 0);
		if (WM_Place[i].kind == WMP_TOWN || wm_zoom > 2)
			WM_Label(p + [0, s * 0.45], WM_Place[i].name, ((WM_Place[i].kind == WMP_TOWN) ? 9.5 : 8.5) * k * bound(1, 0.7 + wm_zoom * 0.3, 1.4), ink, a);
		else if (mouse && vlen(_cursor_position - p) < s * 0.7)
		{
			hover = WM_Place[i].name;
			hoverat = p;
		}
	}
	// the party: positions come with the party frames (CSQC_PARTY), so a
	// member shows at any distance on this map, not just inside the 2500u
	// entity netcull. Other-map members get no dot (their zone is in the
	// party frame); dead members show grey.
	if (Map_IsWorld())
	{
		for (i = 0; i < party_count; i++)
		{
			if (!party_member_samemap[i])
				continue;
			if (Social_SameName(party_member_name[i], Social_LocalName()))
				continue; // the pulsing arrow below is you
			p = WM_Screen(party_member_x[i], party_member_y[i]);
			if (!WM_Inside(p, 4 * k))
				continue;
			drawfill(p - [2.5, 2.5] * k, [5, 5] * k, '0 0 0', 0.8, 0);
			if (party_member_hp[i] <= 0)
				drawfill(p - [1.7, 1.7] * k, [3.4, 3.4] * k, '0.55 0.55 0.55', 1, 0);
			else
				drawfill(p - [1.7, 1.7] * k, [3.4, 3.4] * k, '0.35 0.75 1', 1, 0);
			// clamp the label onto the paper at the map edge (recheck)
			vector lp = p + [0, 3 * k];
			float lw = stringwidth(party_member_name[i], TRUE, [8 * k, 8 * k]) * 0.5;
			lp_x = bound(wm_pos_x + lw + 2, lp_x, wm_pos_x + wm_size_x - lw - 2);
			WM_Label(lp, party_member_name[i], 8 * k, '0.10 0.25 0.55', 1);
		}
	}
	if (Map_IsWorld())
	{
		p = WM_Screen(vPlayerOrigin_x, vPlayerOrigin_y);
		if (WM_Inside(p, 2))
		{
			s = 17 * k * (1 + 0.07 * sin(cltime * 4));
			drawrotpic(p, [-0.5, -0.5] * s, [0.5, 0.5] * s, "gfx/map_you.png", '1 1 1', 1, 90 - view_angles_y);
		}
	}
	if (hover != "")
	{
		s = stringwidth(hover, TRUE, [9 * k, 9 * k]);
		p = hoverat + [-s * 0.5 - 4 * k, -20 * k];
		p_x = bound(wm_pos_x, p_x, wm_pos_x + wm_size_x - s - 8 * k);
		p_y = max(wm_pos_y, p_y);
		drawfill(p, [s + 8 * k, 13 * k], '0.05 0.04 0.03', 0.85, 0);
		drawstring(p + [4 * k, 2 * k], hover, [9 * k, 9 * k], '1 0.88 0.6', 1, 0);
	}
};

void() User_WorldMapScreen =
{
	float k = UI(1);
	float w = min(g_width - 36 * k, (g_height - 74 * k) * WM_W / WM_H);
	vector m;

	if (getstatf(STAT_HEALTH) <= 0)
		return;
	WM_Ink();

	wm_size = [floor(w), floor(w * WM_H / WM_W)];
	wm_pos = [floor((g_width - wm_size_x) * 0.5), floor((g_height - wm_size_y) * 0.5)];
	drawfill('0 0', [g_width, g_height], '0 0 0', 0.55);
	drawfill(wm_pos - [12, 26] * k, wm_size + [24, 52] * k, MENU_BG, 0.96, 0);

	// drag it around
	sui_reset_align();
	sui_action_element(wm_pos, wm_size, "wm_map", sui_noop, TRUE);
	if (sui_is_held("wm_map"))
	{
		if (wm_dragging)
		{
			m = _cursor_position - wm_drag;
			wm_mid -= [m_x / wm_size_x, m_y / wm_size_y] * (1 / wm_zoom);
			WM_Clamp();
		}
		wm_drag = _cursor_position;
		wm_dragging = TRUE;
	}
	else
		wm_dragging = FALSE;

	if (wm_drawn)
	{
		float h = 1 / wm_zoom;
		drawsubpic(wm_pos, wm_size, "tremor_worldmap", [wm_mid_x - h * 0.5, wm_mid_y - h * 0.5], [h, h], '1 1 1', 1, 0);
	}
	drawsetcliparea(wm_pos_x, wm_pos_y, wm_size_x, wm_size_y);
	WM_Marks(k);
	drawresetcliparea();

	sui_push_frame(wm_pos - [12, 26] * k, wm_size + [24, 52] * k);
	sui_frame_9slice([0, 0], wm_size + [24, 52] * k, UI(30));
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(9)], MENU_TEXT_SMALL, Map_IsWorld() ? "World Map" : "World Map  (you are below ground)", '1 0.85 0.4', 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	if (wm_landcount > 0)
		sui_text([UI(22), UI(-9)], MENU_TEXT_SMALL, sprintf("Explored: %d%%", floor(wm_seen / wm_landcount * 100)), MENU_TEXT_1, 1, 0);
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	if (my_button("wm_close", [UI(-22), UI(-5)], [UI(56), UI(17)], "Close", ""))
		sendevent("PlayerShowWorldMap", "");
	if (my_button("wm_in", [UI(-84), UI(-5)], [UI(20), UI(17)], "+", ""))
	{
		if (wm_zoom < 1.05 && Map_IsWorld()) // from the whole world: on yourself
			wm_mid = [(vPlayerOrigin_x - WM_X) / (WM_W * WM_CELL), 1 - (vPlayerOrigin_y - WM_Y) / (WM_H * WM_CELL)];
		WM_ZoomAt(wm_zoom < 1.05 ? 2.2 : 1.5, wm_pos + wm_size * 0.5);
	}
	if (my_button("wm_out", [UI(-108), UI(-5)], [UI(20), UI(17)], "-", ""))
		WM_ZoomAt(1 / 1.5, wm_pos + wm_size * 0.5);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_pop_frame();
};

// The compass (or the minimap in it) is a button while the cursor is out
void() WorldMap_CompassButton =
{
	float s = UI_Scale();
	vector pos = [g_width - 121 * s, 9 * s];
	vector size = [112, 112] * s;

	if (!cursor_mode)
		return;
	sui_reset_align();
	sui_action_element(pos, size, "compass_map", sui_noop);
	if (sui_is_hovered("compass_map"))
	{
		drawfill(pos, size, '1 1 1', 0.07, 1);
		tt_contents = "World Map";
		tt_clear_finished = time + 0.1;
	}
	if (sui_is_clicked("compass_map"))
		sendevent("PlayerShowWorldMap", "");
};

// N opens it, if N is free (older configs never had it)
void() WorldMap_MigrateBinds =
{
	if (tokenize(findkeysforcommandex("show_map")) > 0)
		return;
	if (getkeybind(stringtokeynum("n")) == "")
		localcmd("bind n \"show_map\"\n");
};
