// -------------------------
// CSQC compass, coordinates
// -------------------------

float compass_radius = 60;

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

	for (ang = 0; ang < 360; ang += step)
	{
		string lbl = heading_to_cardinal(ang);

		float rad = radius - (scale * 14);
		float radAng = (ang - yaw) * M_PI / 180;

		vector p;
		p_x = center_x + cos(radAng) * rad;
		p_y = center_y - sin(radAng) * rad;

		vector txtsize = [scale * 10, scale * 10];

		float tw = stringwidth(lbl, FALSE, txtsize); // text, use colours, size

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
	string txt = strcat("X: ", ftoa_prec(vPlayerOrigin_x, 0), "   Y: ", ftoa_prec(vPlayerOrigin_y, 0));
	HudRow_Draw(HUDROW_COORDS_Y, txt, COMPASS_FG);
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

	HudRow_Draw(HUDROW_CLOCK_Y, DN_ClockString(dn_hour), col);
};
