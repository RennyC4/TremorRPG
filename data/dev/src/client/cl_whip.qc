// Whips (2026-12-27). In the hand they are a coiled model (models/whip*.glb). While one swings, the hand holds only the handle
// (whiph*.glb) and the lash is drawn here: a strip of polygons that rolls out from the handle, snaps straight at the end of its
// reach and falls back. Everybody's: players and monsters alike. Models: dev/tools/tiers/make_whips.py.
//
// No server or network part: the shape follows the attack clip, which every client already plays.

#define WHIP_POINTS 18
#define WHIP_DIST 2200
#define WHIP_TIP_METRES '0.125 0.133 0.027'  // where the lash leaves the handle, Quake axes, like FishingRod_Tip
#define WHIP_CRACK 0.42                      // part of the clip at which it is straight

.float whip_cracked;   // the puff at the tip was shown in this swing
float whip_shader_ready;
float whip_fx;
float whip_ember_next;

// Swinging a whip right now? Then how far through the clip, 0 .. 1; else -1
float(entity e) Whip_Progress =
{
	float d;
	if (!Is_Whip(e.main_hand))
		return -1;
	if (!Trail_Swinging(e))
		return -1;
	if (e.frame != frameforname(e.modelindex, "Slash") && e.frame != frameforname(e.modelindex, "AirMelee"))
		return -1;
	d = frameduration(e.modelindex, e.frame);
	if (d <= 0)
		return -1;
	return bound(0, e.frame1time / d, 1);
};

string(entity e) Whip_Model =
{
	if (Whip_Progress(e) >= 0)
		return Gear_HandModel(e.main_hand, "whiph", "models/whiph0.glb");
	return Gear_HandModel(e.main_hand, "whip", "models/whip0.glb");
};

void() Whip_Precache =
{
	precache_model("models/whip0.glb");
	precache_model("models/whip_iron.glb");
	precache_model("models/whip_steel.glb");
	precache_model("models/whip_mithril.glb");
	precache_model("models/whip_sunstone.glb");
	precache_model("models/whip_drowned.glb");
	precache_model("models/whip_sunless.glb");
	precache_model("models/whip_titan.glb");
	precache_model("models/whiph0.glb");
	precache_model("models/whiph_iron.glb");
	precache_model("models/whiph_steel.glb");
	precache_model("models/whiph_mithril.glb");
	precache_model("models/whiph_sunstone.glb");
	precache_model("models/whiph_drowned.glb");
	precache_model("models/whiph_sunless.glb");
	precache_model("models/whiph_titan.glb");
};

// dark edges, light middle: a flat strip that reads as a round cord
void(vector a, vector b, vector sa, vector sb, vector col, float vis) Whip_Segment =
{
	vector dark = col * 0.45;
	R_PolygonVertex(a + sa, '0 0 0', dark, vis);
	R_PolygonVertex(b + sb, '1 0 0', dark, vis);
	R_PolygonVertex(b, '1 1 0', col, vis);
	R_PolygonVertex(a, '0 1 0', col, vis);
	R_EndPolygon();
	R_PolygonVertex(a, '0 0 0', col, vis);
	R_PolygonVertex(b, '1 0 0', col, vis);
	R_PolygonVertex(b - sb, '1 1 0', dark, vis);
	R_PolygonVertex(a - sa, '0 1 0', dark, vis);
	R_EndPolygon();
};

void(entity e, vector cam) Whip_DrawFor =
{
	entity w = e.weapon_vfx;
	float p, i, s, open, fall, ang, len, step, vis, width, k;
	vector fwd, side, p0, p1, s0, s1, dir, tocam, col, lit;

	p = Whip_Progress(e);
	if (p < 0)
	{
		e.whip_cracked = FALSE;
		return;
	}
	if (!w || vlen(e.origin - cam) > WHIP_DIST)
		return;
	if (p < WHIP_CRACK * 0.5)
		e.whip_cracked = FALSE; // the next swing of a series

	// where the lash leaves the handle
	vector tip = WHIP_TIP_METRES * trail_units * (w.scale ? w.scale : 1);
	vector wang = w.angles;
	wang_x = wang_x * trail_mp;
	wang_z = wang_z * trail_mr;
	makevectors(wang);
	p0 = w.origin + v_forward * tip_x - v_right * tip_y + v_up * tip_z;

	// the way it is aimed: the player's own along the view, others along their facing
	vector aim = [0, e.angles_y, 0];
	if (e.entnum == player_localentnum)
		aim = [bound(-50, input_angles_x, 50), input_angles_y, 0];
	if (lock_on_active && e.entnum == player_localentnum)
		aim_x = lockon_angles_x;
	makevectors(aim);
	fwd = v_forward;
	side = v_right;
	vector up = v_up;

	len = WHIP_REACH + 6;
	step = len / (WHIP_POINTS - 1);
	vis = w.alpha ? w.alpha : 1;
	if (vis < 0.02)
		return;
	lit = getlight(p0 + '0 0 8') / 255;
	k = bound(0.25, max(lit_x, max(lit_y, lit_z)), 1.1);
	col = '0.42 0.25 0.14';
	if (substring(e.main_hand, 0, 5) == "Iron ") col = '0.36 0.34 0.34';
	if (substring(e.main_hand, 0, 6) == "Steel ") col = '0.50 0.55 0.62';
	if (substring(e.main_hand, 0, 8) == "Mithril ") col = '0.58 0.76 0.90';
	if (substring(e.main_hand, 0, 9) == "Sunstone ") col = '0.86 0.50 0.20';
	if (substring(e.main_hand, 0, 6) == "Titan ") col = '0.72 0.26 0.10';
	col = col * k;

	R_BeginPolygon("tremor_whip", 0, FALSE);
	for (i = 1; i < WHIP_POINTS; i++)
	{
		s = i / (WHIP_POINTS - 1);
		// each part starts thrown back over the shoulder and is pulled forward a moment after the part before it: that rolling
		// loop is what makes a whip a whip
		open = bound(0, (p - 0.08 - 0.20 * s) / 0.15, 1);
		open = open * open * (3 - 2 * open);
		fall = bound(0, (p - WHIP_CRACK - 0.06 - 0.14 * (1 - s)) / 0.42, 1);
		fall = fall * fall * (3 - 2 * fall);
		ang = 152 * (1 - open) - 3 * open - (68 + 34 * s) * fall; // degrees up from the aim
		ang += 9 * sin((s * 9) - p * 26) * (1 - fabs(open * 2 - 1) * 0.6) * (1 - fall);
		dir = fwd * cos(ang * M_PI / 180) + up * sin(ang * M_PI / 180) + side * (0.30 * (1 - open) - 0.10 * fall * s);
		p1 = p0 + normalize(dir) * step * (1 - 0.35 * fall);

		tocam = cam - p1;
		s1 = crossproduct(dir, tocam);
		width = 1.15 - 0.80 * s;
		s1 = (vlen(s1) > 0.001) ? normalize(s1) * width : up * width;
		if (i == 1)
			s0 = s1;
		Whip_Segment(p0, p1, s0, s1, col, vis);
		p0 = p1;
		s0 = s1;
	}

	// embers off a sunstone lash, frost off a mithril one
	if (p > 0.15 && p < 0.7 && whip_ember_next < cltime)
	{
		whip_ember_next = cltime + 0.03;
		if (substring(e.main_hand, 0, 5) == "Sunst" || substring(e.main_hand, 0, 5) == "Titan")
			pointparticles(particleeffectnum("whip_ember"), p0, '0 0 0', 1);
		else if (substring(e.main_hand, 0, 5) == "Mithr")
			pointparticles(particleeffectnum("whip_frost"), p0, '0 0 0', 1);
	}

	if (p >= WHIP_CRACK && !e.whip_cracked)
	{
		e.whip_cracked = TRUE;
		if (!whip_fx)
			whip_fx = particleeffectnum("whip_crack");
		pointparticles(whip_fx, p0, fwd, 1);
	}
};

// Once per frame, right after Trail_Draw (which reads trail_units, trail_mp and trail_mr)
void() Whip_Draw =
{
	entity e;
	vector cam = getproperty(VF_ORIGIN);

	if (!whip_shader_ready)
	{
		shaderforname("tremor_whip", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n depthwrite\n }\n}");
		whip_shader_ready = TRUE;
	}
	trail_units = cvar("mod_gltf_scale");
	if (trail_units <= 0)
		trail_units = 30;
	trail_mp = cvar("r_meshpitch");
	trail_mr = cvar("r_meshroll");
	if (!trail_mp)
		trail_mp = 1;
	if (!trail_mr)
		trail_mr = 1;

	for (e = world; (e = find(e, classname, "player")); )
		Whip_DrawFor(e, cam);
	for (e = world; (e = find(e, classname, "monster")); )
		Whip_DrawFor(e, cam);
};
