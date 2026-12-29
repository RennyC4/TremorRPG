//
// Thunderstorms and lightning (2026-12-04)
//
// The server says how stormy it is (STAT_STORM, 0 .. 1, sv_weather.qc) and when and where lightning strikes
// (CSQC_LIGHTNING: x, y, a shape seed and bolt / cloud flash). Everything else is here, on the client:
//
// - storm_level eases towards the stat over STORM_EASE_TIME, like the rain. A storm darkens the sky, the world
//   and the fog (cl_daynight.qc), thickens and slants the rain (cl_weather.qc), roughens the water
//   (cl_water.qc) and bends the trees harder (cl_wind.qc).
// - A bolt is a jagged line from the clouds to the ground with a few branches. Its shape comes from the seed
//   the server sent, so players standing together see the same bolt. It's drawn as camera-facing strips with
//   glsl/tremor_lightning.glsl, which ignores fog, so a bolt a few thousand units away still shows at night.
// - The flash flickers (one or two strokes, from the seed) and lights everything: it raises the
//   world lightmaps and entity light for a moment (cl_daynight.qc reads storm_flash), adds a dynamic light
//   near close bolts, and puts a short blue-white wash over the screen. All of it is weaker far away and
//   under a roof.
// - Thunder arrives after the flash, later the further away the bolt was (THUNDER_SPEED), and sounds sharper
//   close up and like a low rumble far away.
//
// Lightning never touches the player: no damage, no knockback, nothing on the server. It's only for show.
//
// Client cvars:
//   tremor_lightning          1 = lightning on (default), 0 = no bolts, flashes or thunder on this client
//   tremor_lightning_flash    strength of the screen / world flash, 0 .. 1 (default 1). Lower it if the
//                             flashes are uncomfortable; 0 keeps the bolts and thunder without flashing.
//   tremor_lightning_volume   thunder volume multiplier, 0 .. 1 (default 1)
//   tremor_lightning_light    1 = close bolts light the ground with a dynamic light (default), 0 = off
//

var float autocvar_tremor_lightning = 1;
var float autocvar_tremor_lightning_flash = 1;
var float autocvar_tremor_lightning_volume = 1;
var float autocvar_tremor_lightning_light = 1;

#define STORM_EASE_TIME 20          // seconds for a storm to build up fully (and die down), same as the rain
#define STORM_SNAP_TIME 5           // just after joining: take the server's value straight away

#define BOLT_MAX 4                  // bolts / flashes at once
#define BOLT_SEGS 40                // segments per bolt: main channel + branches
#define BOLT_MAIN_SEGS 16
#define BOLT_BRANCHES 3
#define BOLT_BRANCH_SEGS 6
#define BOLT_LIFE 0.9               // seconds a bolt is drawn / flashes for
#define BOLT_MAX_DIST 14000         // strikes further than this from the camera are ignored
#define BOLT_HEIGHT_MIN 2200        // cloud base above the strike point
#define BOLT_HEIGHT_MAX 3200

#define THUNDER_SPEED 3400          // units / s. Slower than real sound so the delay reads at game distances.
#define THUNDER_NEAR 1800           // closer than this: the sharp crack
#define THUNDER_MID 4500            // closer than this: a heavy roll, further: a low rumble
#define THUNDER_ATTN 0.05           // tiny attenuation: almost no distance falloff (done by hand), but panned

#define FLASH_SCREEN_ALPHA 0.32     // screen wash at a full close flash
#define FLASH_SCREEN_RGB '0.82 0.88 1'
#define FLASH_LIGHT_RADIUS 2200     // dynamic light of a close bolt
#define FLASH_LIGHT_DIST 3500       // only bolts closer than this get one
#define STORM_TINT '0.10 0.12 0.16' // screen darkening at full storm ...
#define STORM_TINT_ALPHA 0.16       // ... and its alpha

// storm_level (current storm strength 0 .. 1, eased here) is declared in cl_weather.qc, which uses it first
float storm_snap_until;
float storm_snd_precached;  // thunder queued with the loader (first storm, Storm_Update)
float storm_flash;          // current flash brightness on the world, 0 .. ~1.2 (read by cl_daynight.qc)
float storm_screen_flash;   // the same for the screen wash, also weighed by the flash cvar

// active bolts
float bolt_used[BOLT_MAX];
float bolt_start[BOLT_MAX];     // cltime it struck
float bolt_kind[BOLT_MAX];      // LIGHTNING_BOLT / LIGHTNING_SHEET
float bolt_fade[BOLT_MAX];      // brightness for distance and shelter, 0 .. 1
float bolt_dist[BOLT_MAX];
float bolt_strokes[BOLT_MAX];   // return strokes 1 .. 3
float bolt_stroke_gap[BOLT_MAX];
float bolt_nsegs[BOLT_MAX];
vector bolt_ground[BOLT_MAX];
float bolt_thunder_at[BOLT_MAX];    // cltime the thunder plays, 0 = played
string bolt_thunder_snd[BOLT_MAX];
float bolt_thunder_vol[BOLT_MAX];

// bolt shapes, BOLT_SEGS per bolt
vector bolt_sa[160];    // BOLT_MAX * BOLT_SEGS
vector bolt_sb[160];
float bolt_sw[160];     // width factor

#define M_E 2.7182818
float storm_seed;       // shape random state
vector storm_pts[17];   // BOLT_MAIN_SEGS + 1 points of the main channel, while building

//
// Random numbers from the server's seed, so every client draws the same bolt.
// Wichmann-Hill style generator: every step stays well inside a float's exact integer range.
//
void(float seed) Storm_Seed =
{
	storm_seed = 1 + floor(seed) * 97 + 13;
};

float() Storm_Rand =
{
	storm_seed = storm_seed * 171;
	storm_seed = storm_seed - 30269 * floor(storm_seed / 30269);
	return storm_seed / 30269;
};

float() Storm_RandC = // -1 .. 1
{
	return Storm_Rand() * 2 - 1;
};

//
// Bolt shape
//

void(float b, vector a, vector z, float w) Storm_AddSeg =
{
	float n = bolt_nsegs[b];
	if (n >= BOLT_SEGS)
		return;
	bolt_sa[b * BOLT_SEGS + n] = a;
	bolt_sb[b * BOLT_SEGS + n] = z;
	bolt_sw[b * BOLT_SEGS + n] = w;
	bolt_nsegs[b] = n + 1;
};

void(float b) Storm_BuildBolt =
{
	vector top, ground, prev, walk, endwalk, d, bp;
	float j, k, t, len, step, br, from, blen, w;

	ground = bolt_ground[b];
	top = ground + [Storm_RandC() * 500, Storm_RandC() * 500, BOLT_HEIGHT_MIN + (BOLT_HEIGHT_MAX - BOLT_HEIGHT_MIN) * Storm_Rand()];
	len = top_z - ground_z;
	step = len / BOLT_MAIN_SEGS;

	// main channel: a random walk sideways, pulled back so it ends exactly on the strike point
	walk = '0 0 0';
	for (j = 0; j <= BOLT_MAIN_SEGS; j++)
	{
		t = j / BOLT_MAIN_SEGS;
		if (j > 0)
			walk = walk + [Storm_RandC() * step * 0.55, Storm_RandC() * step * 0.55, Storm_RandC() * step * 0.3];
		storm_pts[j] = top + (ground - top) * t + walk;
	}
	endwalk = storm_pts[BOLT_MAIN_SEGS] - ground;
	for (j = 0; j <= BOLT_MAIN_SEGS; j++)
		storm_pts[j] = storm_pts[j] - endwalk * (j / BOLT_MAIN_SEGS);

	for (j = 0; j < BOLT_MAIN_SEGS; j++)
	{
		w = 1 - 0.3 * (j / BOLT_MAIN_SEGS); // a little thinner towards the ground
		Storm_AddSeg(b, storm_pts[j], storm_pts[j + 1], w);
	}

	// branches: forks off the upper two thirds, heading down and out, fading thinner
	for (br = 0; br < BOLT_BRANCHES; br++)
	{
		from = 1 + floor(Storm_Rand() * (BOLT_MAIN_SEGS * 0.66));
		prev = storm_pts[from];
		d = normalize([Storm_RandC(), Storm_RandC(), -0.6 - Storm_Rand() * 0.8]);
		blen = step * (0.7 + Storm_Rand() * 0.6);
		w = 0.5;
		for (k = 0; k < BOLT_BRANCH_SEGS; k++)
		{
			d = normalize(d + [Storm_RandC() * 0.6, Storm_RandC() * 0.6, Storm_RandC() * 0.3 - 0.15]);
			bp = prev + d * blen;
			if (bp_z < ground_z + 50)
				break;
			Storm_AddSeg(b, prev, bp, w);
			prev = bp;
			w = w * 0.8;
			blen = blen * 0.85;
		}
	}
};

//
// Brightness of a bolt over its life: a bright stroke, sometimes one or two return strokes, an afterglow.
//
float(float b, float t) Storm_Envelope =
{
	float s, tk, e, k;

	if (t < 0 || t > BOLT_LIFE)
		return 0;

	e = 0.15 * pow(M_E, -t * 4); // afterglow
	for (s = 0; s < bolt_strokes[b]; s++)
	{
		tk = s * bolt_stroke_gap[b];
		if (t < tk)
			break;
		k = 1;
		if (s > 0)
			k = 0.75;
		e = e + k * pow(M_E, -(t - tk) * 26);
	}
	return min(e, 1.2);
};

//
// Thunder sounds
//

#define THUNDER_SND_NEAR "ambience/thunder_near.wav"
#define THUNDER_SND_MID "ambience/thunder_mid.wav"
#define THUNDER_SND_FAR "ambience/thunder_far.wav"

//
// A strike from the server (CSQC_Parse_Event, cl_main.qc). Always reads the whole packet.
//
void(float x, float y, float seed, float kind) Storm_Strike =
{
	float b, oldest, dist, shelter;
	vector cam, ground;

	if (autocvar_tremor_lightning <= 0)
		return;
	if (substring(world.model, -3, 3) != "hmp")
		return;

	cam = getproperty(VF_ORIGIN);
	dist = vlen([x - cam_x, y - cam_y, 0]);
	if (dist > BOLT_MAX_DIST)
		return;

	// slot: a free one, else the oldest
	oldest = 0;
	for (b = 0; b < BOLT_MAX; b++)
	{
		if (!bolt_used[b])
			break;
		if (bolt_start[b] < bolt_start[oldest])
			oldest = b;
	}
	if (b >= BOLT_MAX)
		b = oldest;

	// the ground under the strike (terrain, a roof ...)
	ground = [x, y, cam_z];
	traceline([x, y, cam_z + 6000], [x, y, cam_z - 6000], MOVE_NOMONSTERS, world);
	if (!trace_startsolid && trace_fraction < 1)
		ground_z = trace_endpos_z;

	dist = vlen(ground - cam);

	bolt_used[b] = TRUE;
	bolt_start[b] = cltime;
	bolt_kind[b] = kind;
	bolt_dist[b] = dist;
	bolt_ground[b] = ground;
	bolt_nsegs[b] = 0;

	Storm_Seed(seed);
	bolt_strokes[b] = 1 + floor(Storm_Rand() * 2); // 1 or 2 strokes: keeps flashing well under 3 a second
	bolt_stroke_gap[b] = 0.07 + Storm_Rand() * 0.06;

	// brightness: far strikes are dim, under a roof you only catch a glow through the windows
	shelter = 0.35 + 0.65 * weather_exposure;
	bolt_fade[b] = bound(0.12, 1.25 - dist / 7000, 1) * shelter;
	if (kind == LIGHTNING_SHEET)
		bolt_fade[b] = bolt_fade[b] * 0.55;

	if (kind == LIGHTNING_BOLT)
		Storm_BuildBolt(b);

	// thunder, later the further it is
	bolt_thunder_at[b] = cltime + 0.05 + dist / THUNDER_SPEED;
	if (dist < THUNDER_NEAR && kind == LIGHTNING_BOLT)
		bolt_thunder_snd[b] = THUNDER_SND_NEAR;
	else if (dist < THUNDER_MID)
		bolt_thunder_snd[b] = THUNDER_SND_MID;
	else
		bolt_thunder_snd[b] = THUNDER_SND_FAR;
	bolt_thunder_vol[b] = bound(0.25, 1.1 - dist / 10000, 1) * (0.6 + 0.4 * weather_exposure);
	if (kind == LIGHTNING_SHEET)
		bolt_thunder_vol[b] = bolt_thunder_vol[b] * 0.7;
};

void() Storm_ParseStrike =
{
	float x = readcoord();
	float y = readcoord();
	float seed = readbyte();
	float kind = readbyte();
	Storm_Strike(x, y, seed, kind);
};

//
// Setup, from CSQC_WorldLoaded
//
void() Storm_Init =
{
	float b;

	// Load-time (2026-12-23): thunder (1.0MB) is queued on the first
	// frame a storm is actually up (Storm_Update), not every world load.

	for (b = 0; b < BOLT_MAX; b++)
	{
		bolt_used[b] = FALSE;
		bolt_thunder_at[b] = 0;
	}
	storm_level = 0;
	storm_flash = 0;
	storm_screen_flash = 0;
	storm_snap_until = cltime + STORM_SNAP_TIME;
};

//
// Every frame, from CSQC_UpdateView once the camera is final (before DayNight_Update and renderscene)
//
void() Storm_Update =
{
	float target, ft, b, t, e, bestdist, flash, light_b;

	ft = bound(0, frametime, 0.1);

	if (substring(world.model, -3, 3) != "hmp")
		target = 0;
	else
		target = bound(0, getstatf(STAT_STORM), 1);

	if (target > 0 && !storm_snd_precached)
	{
		storm_snd_precached = TRUE;
		precache_sound(THUNDER_SND_NEAR);
		precache_sound(THUNDER_SND_MID);
		precache_sound(THUNDER_SND_FAR);
	}

	if (cltime < storm_snap_until)
		storm_level = target;
	else if (storm_level < target)
		storm_level = min(target, storm_level + ft / STORM_EASE_TIME);
	else if (storm_level > target)
		storm_level = max(target, storm_level - ft / STORM_EASE_TIME);

	flash = 0;
	light_b = -1;
	bestdist = FLASH_LIGHT_DIST;

	for (b = 0; b < BOLT_MAX; b++)
	{
		if (!bolt_used[b])
			continue;

		// thunder
		if (bolt_thunder_at[b] && cltime >= bolt_thunder_at[b])
		{
			bolt_thunder_at[b] = 0;
			if (autocvar_tremor_lightning_volume > 0)
				pointsound(bolt_ground[b] + '0 0 400', bolt_thunder_snd[b], bolt_thunder_vol[b] * bound(0, autocvar_tremor_lightning_volume, 1), THUNDER_ATTN);
		}

		t = cltime - bolt_start[b];
		e = Storm_Envelope(b, t) * bolt_fade[b];
		if (t > BOLT_LIFE && !bolt_thunder_at[b])
		{
			bolt_used[b] = FALSE; // flash over and thunder played
			continue;
		}

		flash = max(flash, e);
		if (bolt_kind[b] == LIGHTNING_BOLT && e > 0.02 && bolt_dist[b] < bestdist)
		{
			bestdist = bolt_dist[b];
			light_b = b;
		}
	}

	storm_flash = flash * bound(0, autocvar_tremor_lightning_flash, 1);
	storm_screen_flash = storm_flash;

	// the nearest live bolt lights the ground around it (one light at most, no shadows)
	if (light_b >= 0 && autocvar_tremor_lightning_light > 0 && autocvar_tremor_lightning_flash > 0)
	{
		e = Storm_Envelope(light_b, cltime - bolt_start[light_b]) * bound(0, autocvar_tremor_lightning_flash, 1);
		dynamiclight_add(bolt_ground[light_b] + '0 0 600', FLASH_LIGHT_RADIUS, '1.6 1.75 2.1' * e, 0, "", PFLAGS_NOSHADOW);
	}
};

//
// The bolts, queued as polygons. After clearscene and the camera, before renderscene.
//
void() Storm_DrawBolts =
{
	float b, k, i, e, wcore, wglow;
	vector cam, a, z, mid, dir, side, s1, s2;

	if (autocvar_tremor_lightning <= 0)
		return;

	cam = getproperty(VF_ORIGIN);

	for (b = 0; b < BOLT_MAX; b++)
	{
		if (!bolt_used[b] || bolt_kind[b] != LIGHTNING_BOLT || !bolt_nsegs[b])
			continue;
		e = Storm_Envelope(b, cltime - bolt_start[b]);
		if (e < 0.03)
			continue;
		e = min(e, 1);

		// a few pixels wide at any distance
		wcore = max(5, bolt_dist[b] * 0.0035);
		wglow = wcore * 7;

		R_BeginPolygon("tremor_lightning", 0, FALSE);
		for (k = 0; k < bolt_nsegs[b]; k++)
		{
			i = b * BOLT_SEGS + k;
			a = bolt_sa[i];
			z = bolt_sb[i];
			mid = (a + z) * 0.5;
			dir = normalize(z - a);
			side = normalize(crossproduct(dir, cam - mid));
			if (vlen(side) < 0.5)
				continue; // looking straight along the segment

			// glow
			s1 = side * (wglow * bolt_sw[i]);
			R_PolygonVertex(a - s1, '0 0 0', '0.45 0.55 1', e * 0.55);
			R_PolygonVertex(a + s1, '1 0 0', '0.45 0.55 1', e * 0.55);
			R_PolygonVertex(z + s1, '1 1 0', '0.45 0.55 1', e * 0.55);
			R_PolygonVertex(z - s1, '0 1 0', '0.45 0.55 1', e * 0.55);
			R_EndPolygon();

			// core
			s2 = side * (wcore * bolt_sw[i]);
			R_PolygonVertex(a - s2, '0 0 0', '1 1 1', e);
			R_PolygonVertex(a + s2, '1 0 0', '1 1 1', e);
			R_PolygonVertex(z + s2, '1 1 0', '1 1 1', e);
			R_PolygonVertex(z - s2, '0 1 0', '1 1 1', e);
			R_EndPolygon();
		}
	}
};

//
// Fog / light / screen helpers used by cl_daynight.qc and Player_DayNightHandler (cl_player.qc)
//

// Extra fog density in a storm
float() Storm_FogAdd =
{
	return storm_level * 0.015;
};

// Storm darkening and the lightning wash, drawn over the rain tint
void(vector scrsz) Storm_DrawOverlay =
{
	if (storm_level > 0)
		drawfill('0 0 0', scrsz, STORM_TINT, STORM_TINT_ALPHA * storm_level);
	if (storm_screen_flash > 0.01)
		drawfill('0 0 0', scrsz, FLASH_SCREEN_RGB, min(1, storm_screen_flash) * FLASH_SCREEN_ALPHA, DRAWFLAG_ADD);
};
