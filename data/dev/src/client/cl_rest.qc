//
// Sitting down by a bonfire and getting up again (2027-01-02). The white flash is gone. The screen smoulders like the edge of a page held
// to the fire: a ring of sparks runs out from it, the rim chars and glows, flares up once and then breathes slowly for as long as you rest, ash and sparks
// drift up. Getting up burns it away. Only pictures (gfx/rest_*, dev/tools/hud/rest.py), no program: the same in OpenGL and Vulkan. tremor_rest_fx 0: off.
// The camera glides to its circle round you and back, instead of jumping. The body goes down and up in Anim_FadeLength (cl_anim.qc).
//
#define REST_GLIDE 1.1   // seconds the camera takes
#define REST_FRAMES 6    // the last of rest_char0.. and rest_glow0..
#define REST_FLARE 4.6   // how far in it burns at first
#define REST_CALM 1.6    // ... and stays
#define REST_LEAVE 1.0   // seconds it takes to go
#define REST_SPARKS 22
#define REST_ASH 26

float rest_was;
float rest_at;           // when it changed, 0 = not in this session
float rest_have;         // the last camera below is a real one
vector rest_org, rest_ang;
vector rest_fromorg, rest_fromang;

float(float f) Rest_Frac = { return f - floor(f); };

float(float a, float b, float k) Rest_LerpAngle =
{
	float d = anglemod(b - a);
	if (d > 180)
		d -= 360;
	return a + d * k;
};

// From CSQC_UpdateView, when the camera of this frame is set
void() Rest_Camera =
{
	float sits = (getstatf(STAT_BONFIRE) != 0);
	float k;
	vector o = getproperty(VF_ORIGIN), a = getproperty(VF_ANGLES);

	if (getstatf(STAT_HEALTH) <= 0)
	{
		rest_have = FALSE;
		rest_was = sits;
		return;
	}
	if (sits != rest_was)
	{
		rest_was = sits;
		if (rest_have)
		{
			rest_at = cltime;
			rest_fromorg = rest_org;
			rest_fromang = rest_ang;
		}
	}
	if (rest_at && cltime < rest_at + REST_GLIDE && vlen(rest_fromorg - o) < 400) // (not across the map: you were moved)
	{
		k = bound(0, (cltime - rest_at) / REST_GLIDE, 1);
		k = k * k * (3 - 2 * k);
		if (sits && vlen(rest_fromorg - (vPlayerOrigin + '0 0 40')) < 56) // out of the first person view: starts outside your head, not in it
		{
			float clear = min(1, 62 / max(1, vlen(o - rest_fromorg)));
			k = clear + (1 - clear) * k;
		}
		o = rest_fromorg + (o - rest_fromorg) * k;
		a_x = Rest_LerpAngle(rest_fromang_x, a_x, k);
		a_y = Rest_LerpAngle(rest_fromang_y, a_y, k);
		a_z = 0;
		setproperty(VF_ORIGIN, o);
		setproperty(VF_ANGLES, a);
	}
	rest_org = o;
	rest_ang = a;
	rest_have = TRUE;
};

float rest_depth;        // how far in the rim has burnt, in pictures
float rest_left;         // ... when you got up
vector rest_fire;        // where the fire is, '0 0 0' = none found
var float autocvar_tremor_rest_fx = 1;

void() Rest_Init = // CSQC_Init (cl_main.qc)
{
	float i;
	for (i = 0; i <= REST_FRAMES; i++)
	{
		precache_pic(sprintf("gfx/rest_char%g.png", i));
		precache_pic(sprintf("gfx/rest_glow%g.png", i));
	}
	precache_pic("gfx/rest_ring.png");
	precache_pic("gfx/rest_ash.png");
};

vector() Rest_FindFire =
{
	entity e;
	float d, best = 260;
	vector at = '0 0 0';
	if (!localplayer)
		return at;
	for (e = world; (e = findfloat(e, modelindex, getmodelindex("models/bonfire.glb", TRUE))); ) // (not solid: findradius doesn't see it)
	{
		d = vlen(e.origin - localplayer.origin);
		if (d < best)
		{
			best = d;
			at = e.origin;
		}
	}
	return at;
};

// One rim between two of the pictures
void(float depth, float char_a, float glow_a) Rest_Rim =
{
	float k = bound(0, floor(depth), REST_FRAMES), f = bound(0, depth - k, 1);
	vector s = [g_width, g_height];
	float n = min(REST_FRAMES, k + 1);
	drawpic('0 0 0', sprintf("gfx/rest_char%g.png", k), s, '1 1 1', char_a, 0);
	if (f > 0.02)
		drawpic('0 0 0', sprintf("gfx/rest_char%g.png", n), s, '1 1 1', char_a * f, 0);
	drawpic('0 0 0', sprintf("gfx/rest_glow%g.png", k), s, '1 1 1', glow_a * sqrt(1 - f), 1); // (halves would leave both lines dim)
	if (f > 0.02)
		drawpic('0 0 0', sprintf("gfx/rest_glow%g.png", n), s, '1 1 1', glow_a * sqrt(f), 1);
};

// The ring of sparks, t 0 .. 1 from the fire outwards
void(float t, float most, float a) Rest_Ring =
{
	vector c;
	float r;
	if (t <= 0 || t >= 1)
		return;
	c = (rest_fire == '0 0 0') ? [g_width * 0.5, g_height * 0.6, 1] : project(rest_fire + '0 0 20');
	if (c_z <= 0)
		c = [g_width * 0.5, g_height * 0.6, 1];
	r = g_height * most * (1 - (1 - t) * (1 - t)) + 8;
	drawpic([c_x - r, c_y - r * 0.8, 0], "gfx/rest_ring.png", [r * 2, r * 1.6, 0], '1 1 1', a * (1 - t) * bound(0, t * 8, 1), 1);
};

// Under the HUD, every frame
void() Rest_Glow =
{
	float t, a, glow, i, r, l, x, y, flick, want;

	if (!rest_at || !autocvar_tremor_rest_fx)
		return;
	t = cltime - rest_at;
	if (t < 0)
		return;
	flick = 0.84 + 0.10 * sin(cltime * 7.3) + 0.06 * sin(cltime * 17.1 + 1);
	if (rest_was)
	{
		if (t < 0.05 || rest_fire == '0 0 0')
			rest_fire = Rest_FindFire();
		if (t < 1.1) // flares up
		{
			l = t / 1.1;
			want = REST_FLARE * l * (2 - l);
		}
		else // and calms down
		{
			l = bound(0, (t - 1.1) / 2.6, 1);
			l = l * l * (3 - 2 * l);
			want = REST_FLARE + (REST_CALM + 0.45 * sin((t - 3.7) * 0.9) - REST_FLARE) * l;
		}
		rest_depth = want;
		rest_left = want;
		a = bound(0, t / 0.4, 1) * (1 - 0.14 * bound(0, (t - 1.1) / 2.6, 1));
		glow = flick * (1.15 - 0.30 * bound(0, (t - 1.1) / 2.6, 1)) * bound(0, t / 0.25, 1);
		l = 1;
	}
	else
	{
		if (t > REST_LEAVE)
			return;
		l = 1 - t / REST_LEAVE; // burns up: the rim runs out of the picture, brightest at the start
		rest_depth = max(0, rest_left + 1.2 * sin(min(1, t / REST_LEAVE * 2.2) * M_PI) * 0.8 - rest_left * (1 - l));
		a = l * 0.86;
		glow = flick * l * (1 + 0.5 * l);
	}

	// light of the fire from below
	for (i = 0; i < 10; i++)
		drawfill([0, g_height * (1 - (i + 1) / 20)], [g_width, g_height / 20 + 1], '1 0.42 0.12', 0.10 * glow * (1 - i / 10) * (1 - i / 10), 1);
	Rest_Rim(rest_depth, a, min(1, glow));
	if (rest_was)
	{
		Rest_Ring(t / 1.0, 1.35, 1);
		Rest_Ring((t - 0.22) / 1.3, 1.0, 0.7);
	}

	for (i = 0; i < REST_ASH; i++) // ash, slow, in front of everything
	{
		r = Rest_Frac(i * 0.6180339 + 0.31);
		y = Rest_Frac(cltime * (0.035 + 0.035 * Rest_Frac(i * 0.377)) + Rest_Frac(i * 0.731));
		x = g_width * r + sin(cltime * (0.4 + r * 0.5) + i * 2.4) * 22;
		want = UI_Scale() * (2.5 + 4 * Rest_Frac(i * 0.91));
		drawpic([x, g_height * (1.03 - y * 1.06), 0], "gfx/rest_ash.png", [want, want * (0.55 + 0.45 * sin(cltime * 1.7 + i)), 0], '1 1 1', 0.55 * a * sin(y * M_PI), 0);
	}
	for (i = 0; i < REST_SPARKS; i++) // sparks, quicker
	{
		r = Rest_Frac(i * 0.6180339);
		y = Rest_Frac(cltime * (0.14 + 0.16 * Rest_Frac(i * 0.377)) + Rest_Frac(i * 0.731));
		x = g_width * r + sin(cltime * (1.3 + r) + i * 2.1) * 14;
		want = UI_Scale() * 1.1;
		drawfill([x, g_height * (1 - y * 0.75)], [want, want], '1 0.62 0.25', min(1, glow) * (1 - y) * 0.8, 1);
	}
};
