// Whips (2026-12-27). In the hand they are a coiled model (models/whip*.glb). While one swings, the hand holds only the handle
// (whiph*.glb) and the lash is drawn here: a strip of polygons that rolls out from the handle, snaps straight at the end of its
// reach and falls back. Everybody's: players and monsters alike. Models: dev/tools/tiers/make_whips.py.
//
// No server or network part: the shape follows the attack clip, which every client already plays.

#define WHIP_POINTS 40
#define WHIP_GHOSTS 4                         // in-between pictures of a fast lash, each frame
#define WHIP_GHOST_POINTS 22
#define WHIP_DIST 2200
#define WHIP_TIP_METRES '0.125 0.133 0.027'  // where the lash leaves the handle, Quake axes, like FishingRod_Tip
#define WHIP_CRACK 0.42                      // part of the clip at which it is straight

.float whip_cracked;   // the puff at the tip was shown in this swing
.float whip_side;      // this swing: 0 over the shoulder (clip Whip), 1 flat from the side (WhipSide). They take turns
.float whip_p;         // where it was drawn last frame, for the in-between pictures
.vector whip_p0;
float whip_shader_ready;
float whip_fx;
float whip_ember_next;

// The clip for a swing of e. fresh: a new swing starts now. Bodies without the two clips (dev/tools/anim/make_whip_clips.py) use Slash
float(entity e, float fresh) Whip_Clip =
{
	float over = frameforname(e.modelindex, "Whip");
	float flat = frameforname(e.modelindex, "WhipSide");
	if (over < 0 || flat < 0)
		return frameforname(e.modelindex, "Slash");
	if (fresh || (e.frame != over && e.frame != flat))
		e.whip_side = !e.whip_side;
	return e.whip_side ? flat : over;
};

// Swinging a whip right now? Then how far through the clip, 0 .. 1; else -1
float(entity e) Whip_Progress =
{
	float d;
	string n;
	if (!Is_Whip(e.main_hand))
		return -1;
	if (!Trail_Swinging(e))
		return -1;
	n = frametoname(e.modelindex, e.frame);
	if (n != "Whip" && n != "WhipSide" && n != "Slash" && n != "AirMelee")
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
	precache_model("models/whip_nightsteel.glb");
	precache_model("models/whip_bloodforged.glb");
	precache_model("models/whip_bloodline.glb");
	precache_model("models/whiph0.glb");
	precache_model("models/whiph_iron.glb");
	precache_model("models/whiph_steel.glb");
	precache_model("models/whiph_mithril.glb");
	precache_model("models/whiph_sunstone.glb");
	precache_model("models/whiph_drowned.glb");
	precache_model("models/whiph_sunless.glb");
	precache_model("models/whiph_titan.glb");
	precache_model("models/whiph_nightsteel.glb");
	precache_model("models/whiph_bloodforged.glb");
	precache_model("models/whiph_bloodline.glb");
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

// One picture of the lash at p of the swing, from the handle's end p0. fwd / up / side: the way it is aimed. Leaves the tip in whip_end.
//   0 .. 0.14     it uncoils and falls back behind the hand
//   .. 0.42       each part is pulled forward a moment after the part before it: that rolling loop is what makes a whip a whip
//   0.42          straight, CRACK, and a shiver runs back along it
//   .. 1          it drops, a wave runs out of it, and it is gathered in again
vector whip_end;
void(float p, vector p0, vector fwd, vector up, vector side, vector cam, vector col, float vis, float points, float thin) Whip_Lash =
{
	float i, s, open, fall, ang, step, width, out, in, sway;
	vector p1, s0, s1, dir, tocam;

	out = bound(0, (p + 0.03) / 0.15, 1);
	out = out * (2 - out);
	in = bound(0, (p - 0.80) / 0.20, 1);
	in = in * in * (3 - 2 * in);
	step = (WHIP_REACH + 6) / (points - 1) * (0.25 + 0.75 * out) * (1 - 0.72 * in);
	s0 = '0 0 0';
	thin = thin * bound(1, vlen(cam - p0) / 140, 2.2); // no thicker than its handle close by, but still seen from far off

	for (i = 1; i < points; i++)
	{
		s = i / (points - 1);
		open = bound(0, (p - 0.05 - 0.19 * s) / 0.18, 1);
		open = open * open * open * (open * (open * 6 - 15) + 10);
		fall = bound(0, (p - WHIP_CRACK - 0.05 - 0.13 * (1 - s)) / 0.40, 1);
		fall = fall * fall * (3 - 2 * fall);
		ang = (168 + 34 * s) * (1 - open) - 3 * open - (62 + 34 * s) * fall; // degrees up from the aim
		// while it hangs behind the hand it sags: the far end lies lower than the near one
		sway = 8 * sin(s * 9 - p * 26) * (1 - fabs(open * 2 - 1) * 0.6) * (1 - fall);
		if (p > WHIP_CRACK)
			sway += 15 * s * sin(s * 13 + (p - WHIP_CRACK) * 62) * bound(0, 1 - (p - WHIP_CRACK) / 0.26, 1);
		sway += 16 * sin(s * 7 + (p - WHIP_CRACK) * 17) * fall * (1 - fall) * 2;
		ang += sway;
		dir = fwd * cos(ang * M_PI / 180) + up * sin(ang * M_PI / 180) + side * (0.30 * (1 - open) - 0.12 * fall * s + 0.10 * sin(s * 8 - p * 15) * fall);
		p1 = p0 + normalize(dir) * step * (1 - 0.35 * fall);

		tocam = cam - p1;
		s1 = crossproduct(dir, tocam);
		width = (0.62 - 0.38 * s) * thin;
		s1 = (vlen(s1) > 0.001) ? normalize(s1) * width : up * width;
		if (i == 1)
			s0 = s1;
		Whip_Segment(p0, p1, s0, s1, col, vis);
		p0 = p1;
		s0 = s1;
	}
	whip_end = p0;
};

void(entity e, vector cam) Whip_DrawFor =
{
	entity w = e.weapon_vfx;
	float p, i, vis, k, roll, from;
	vector fwd, side, p0, col, lit, a, b;

	p = Whip_Progress(e);
	if (p < 0)
	{
		e.whip_cracked = FALSE;
		e.whip_p = 1;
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
	a = v_right;
	b = v_up;
	// from the side: the whole loop lies over to the right
	roll = 0.10;
	if (frametoname(e.modelindex, e.frame) == "WhipSide")
		roll = 1.17;
	vector up = b * cos(roll) + a * sin(roll);
	side = a * cos(roll) - b * sin(roll);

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
	if (substring(e.main_hand, 0, 9) == "Emberlash")
	{
		col = '1.0 0.42 0.08' * (0.85 + 0.15 * sin(cltime * 23)); // burns, so it doesn't dim at night
		k = 1;
	}
	col = col * k;

	// The tip crosses the whole screen in a few pictures. Fill in the ones between the last and this one, fainter the older they are
	from = e.whip_p;
	if (p > from && p - from < 0.25 && p > 0.05 && from < 0.72)
	{
		R_BeginPolygon("tremor_whip_blur", 0, FALSE);
		for (i = 1; i <= WHIP_GHOSTS; i++)
		{
			k = i / (WHIP_GHOSTS + 1);
			Whip_Lash(from + (p - from) * k, e.whip_p0 + (p0 - e.whip_p0) * k, fwd, up, side, cam, col, vis * 0.30 * k, WHIP_GHOST_POINTS, 1.25);
		}
	}
	e.whip_p = p;
	e.whip_p0 = p0;
	R_BeginPolygon("tremor_whip", 0, FALSE);
	Whip_Lash(p, p0, fwd, up, side, cam, col, vis, WHIP_POINTS, 1);

	// embers off a sunstone or titan lash, frost off a mithril one
	if (p > 0.15 && p < 0.7 && whip_ember_next < cltime)
	{
		whip_ember_next = cltime + 0.03;
		if (substring(e.main_hand, 0, 9) == "Emberlash")
		{	// fire all along the outer half
			pointparticles(particleeffectnum("whip_ember"), whip_end, '0 0 0', 2);
			pointparticles(particleeffectnum("whip_ember"), p0 + (whip_end - p0) * (0.5 + random() * 0.5), '0 0 0', 2);
			dynamiclight_add(whip_end, 110, '0.42 0.17 0.04');
		}
		if (substring(e.main_hand, 0, 5) == "Sunst" || substring(e.main_hand, 0, 5) == "Titan")
			pointparticles(particleeffectnum("whip_ember"), whip_end, '0 0 0', 1);
		else if (substring(e.main_hand, 0, 5) == "Mithr")
			pointparticles(particleeffectnum("whip_frost"), whip_end, '0 0 0', 1);
	}

	if (p >= WHIP_CRACK && !e.whip_cracked)
	{
		e.whip_cracked = TRUE;
		if (!whip_fx)
			whip_fx = particleeffectnum("whip_crack");
		pointparticles(whip_fx, whip_end, fwd, 1);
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
		shaderforname("tremor_whip_blur", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n }\n}");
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
