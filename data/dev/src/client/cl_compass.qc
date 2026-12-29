// -------------------------
// CSQC compass, coordinates
// -------------------------

float compass_radius = 60;

// FPS round 2: per-frame string/width caches (exact same text/positions, rebuilt only
// when an input changes). Width keys include drawfont/drawfontscale so a font change
// can never leave a stale measurement.
float compass_lbl_w[8];      // stringwidth of each ring label at compass_lbl_scale
float compass_lbl_scale;     // UI scale compass_lbl_w was measured at (0 = never)
float compass_lbl_font;      // drawfont it was measured with
float compass_lbl_fscale;    // drawfontscale_x it was measured with
string coords_txt;           // cached "X: .. Y: .." for coords_x/coords_y
float coords_x, coords_y;
string clock_txt;            // cached clock text for clock_mins
float clock_mins;

// colors
vector COMPASS_FG   = '1 1 1';
vector COMPASS_HI   = '1 0.8 0.25';

// ----------------
// helper functions
// ----------------

float(float a) angle_normalize360 =
{
	while (a < 0) a += 360;
	while (a >= 360) a -= 360;
	return a;
};

string(float hdg) heading_to_cardinal =
{
	float idx = floor(((hdg + 22.5) % 360) / 45);
	if (idx == 0) return "N";
	if (idx == 1) return "NE";
	if (idx == 2) return "E";
	if (idx == 3) return "SE";
	if (idx == 4) return "S";
	if (idx == 5) return "SW";
	if (idx == 6) return "W";
	return "NW";
};

string(float v, float prec) ftoa_prec =
{
	if (prec <= 0) return ftos(floor(v));
	float p = pow(10, prec);
	return ftos(floor(v * p + 0.5) / p);
};

// ---------------
// compass drawing
// ---------------
void() Compass_Draw =
{
	// =========================================================
	// runtime-scaled radius (SAFE)
	// =========================================================
	float scale = UI_Scale();
	float radius = compass_radius * scale;

	// fixed anchor (top-right)
	vector center;
	center_x = g_width - (scale * 65);
	center_y = scale * 65;

	// view yaw (not getproperty(VF_ANGLES): the tremor_minimap changes that when it renders, which made the
	// compass jump whenever the tremor_minimap updated)
	float yaw = angle_normalize360(view_angles_y);

	// =========================================================
	// ring step
	// =========================================================
	float step = 45;
	float ang;

	// label widths only change with scale/font: measure once, not 8x a frame
	if (compass_lbl_scale != scale || compass_lbl_font != drawfont || compass_lbl_fscale != drawfontscale_x)
	{
		compass_lbl_scale = scale;
		compass_lbl_font = drawfont;
		compass_lbl_fscale = drawfontscale_x;
		for (ang = 0; ang < 360; ang += step)
			compass_lbl_w[ang / step] = stringwidth(heading_to_cardinal(ang), FALSE, [scale * 10, scale * 10]);
	}

	for (ang = 0; ang < 360; ang += step)
	{
		string lbl = heading_to_cardinal(ang);

		float rad = radius - (scale * 14);
		float radAng = (ang - yaw) * M_PI / 180;

		vector p;
		p_x = center_x + cos(radAng) * rad;
		p_y = center_y - sin(radAng) * rad;

		vector txtsize = [scale * 10, scale * 10];

		float tw = compass_lbl_w[ang / step]; // cached above (same text, size and font)

		vector base;
		base_x = p_x - tw * 0.5;
		base_y = p_y - (scale * 5);

		// =========================================================
		// SHADOW SYSTEM (cheap + effective)
		// =========================================================

		// main soft shadow (bottom-right)
		drawstring(
			[base_x + scale * 1.2,
			 base_y + scale * 1.2],
			lbl,
			txtsize,
			'0 0 0',
			0.65,
			0
		);

		// subtle outline (4-direction fake glow)
		drawstring([base_x + 1, base_y], lbl, txtsize, '0 0 0', 0.35, 0);
		drawstring([base_x - 1, base_y], lbl, txtsize, '0 0 0', 0.35, 0);
		drawstring([base_x, base_y + 1], lbl, txtsize, '0 0 0', 0.35, 0);
		drawstring([base_x, base_y - 1], lbl, txtsize, '0 0 0', 0.35, 0);

		// =========================================================
		// main text
		// =========================================================
		drawstring(
			base,
			lbl,
			txtsize,
			(ang == 0 ? COMPASS_HI : COMPASS_FG),
			1,
			0
		);
	}
};

// -----------------------------------
// clock + coordinates, under the tremor_minimap
// -----------------------------------
// Two rows the exact width of the tremor_minimap (centre g_width - 65, half width 56.25, bottom edge at 121.25,
// see the tremor_minimap call in cl_player.qc), text centred: the in-game time right under the map, the
// coordinates under that. The System / PvP buttons (cl_hud.qc) and the quest tracker (cl_hud_quest.qc)
// start below these rows.
#define HUDROW_LEFT 121.25      // left edge, from the right side of the screen
#define HUDROW_WIDTH 112.5
#define HUDROW_HEIGHT 16
#define HUDROW_CLOCK_Y 123      // top of the clock row
#define HUDROW_COORDS_Y 141     // top of the coordinates row

void(float top, string txt, vector col) HudRow_Draw =
{
	float s = UI_Scale();
	vector size = [s * 10, s * 10];
	vector box = [g_width - s * HUDROW_LEFT, s * top];
	vector boxsize = [s * HUDROW_WIDTH, s * HUDROW_HEIGHT];

	drawfill(box, boxsize, '0 0 0', 0.35, 0);

	float tw = stringwidth(txt, FALSE, size);
	vector pos = [box_x + (boxsize_x - tw) * 0.5, box_y + s * 3];

	drawstring(pos + [s, s], txt, size, '0 0 0', 0.65, 0); // shadow, like the compass labels
	drawstring(pos, txt, size, col, 1, 0);
};

void() Coords_Draw =
{
	// predicted origin (the server no longer mirrors the origin into STAT_PLAYER_X/Y/Z every frame)
	// ftoa_prec(v, 0) is ftos(floor(v)), so the text only changes when a floored coord does:
	// cache it instead of rebuilding (3 tempstrings) every frame while standing still.
	float fx = floor(vPlayerOrigin_x);
	float fy = floor(vPlayerOrigin_y);
	if (coords_txt == "" || fx != coords_x || fy != coords_y)
	{
		coords_x = fx;
		coords_y = fy;
		coords_txt = strcat("X: ", ftoa_prec(vPlayerOrigin_x, 0), "   Y: ", ftoa_prec(vPlayerOrigin_y, 0));
	}
	HudRow_Draw(HUDROW_COORDS_Y, coords_txt, COMPASS_FG);
};

// In-game time, 12-hour. The hour comes from the server's day / night clock (cl_daynight.qc); the text is
// tinted warm by day and cool at night.
void() Clock_Draw =
{
	vector col;

	if (!dn_clock_valid)
		return;

	if (substring(world.model, -3, 3) == "hmp") // dn_w_* were set for this hour by DayNight_Update
		col = DN_MixV('1 0.85 0.7', '1 0.95 0.8', '1 0.75 0.55', '0.7 0.8 1');
	else
		col = COMPASS_FG;

	// the clock text only changes once a game minute (same mins DN_ClockString works out)
	float mins = floor(DN_WrapHour(dn_clock_hour) * 60 + 0.001);
	if (mins >= 1440)
		mins = 0;
	if (clock_txt == "" || mins != clock_mins)
	{
		clock_mins = mins;
		clock_txt = DN_ClockString(dn_clock_hour);
	}
	HudRow_Draw(HUDROW_CLOCK_Y, clock_txt, col);
};
