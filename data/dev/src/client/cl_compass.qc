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

	// view yaw (not getproperty(VF_ANGLES): the minimap changes that when it renders, which made the
	// compass jump whenever the minimap updated)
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

// -----------
// coordinates
// -----------
void() Coords_Draw =
{
	// predicted origin (the server no longer mirrors the origin into STAT_PLAYER_X/Y/Z every frame)
	vector org = [vPlayerOrigin_x, vPlayerOrigin_y];

	string txt = strcat(
		"X: ", ftoa_prec(org_x, 0),
		" Y: ", ftoa_prec(org_y, 0)
	);

	vector scale = [UI_Scale() * 10, UI_Scale() * 10];

	float tw = stringwidth(txt, scale_x, 0);

	// =========================================================
	// FIXED COMPASS-RELATIVE ANCHOR (NOT SCREEN EDGE CALC)
	// =========================================================
	vector base;
	base_x = g_width - (UI_Scale() * 90);   // locked HUD column
	base_y = UI_Scale() * 125;                // aligned under compass

	vector pos;
	pos_x = base_x;
	pos_y = base_y;

	// =========================================================
	// BACKGROUND (stable box, not text-driven width shift)
	// =========================================================
	drawfill(
		[pos_x - (UI_Scale() * 8),
		 pos_y - (UI_Scale() * 4)],
		[UI_Scale() * 90, UI_Scale() * 16],
		'0 0 0',
		0.35,
		0
	);

	// TEXT (no longer used for positioning math)
	drawstring(pos, txt, scale, COMPASS_FG, 1, 0);
};