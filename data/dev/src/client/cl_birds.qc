//
// Birds (2026-12-07)
//
// Purely for atmosphere, so they exist only on this client: nothing is networked, every player sees their
// own birds. No models either: each bird is a handful of small polygons (body, tail, two-part wings) drawn
// with R_BeginPolygon and glsl/tremor_bird.glsl, which only adds the world's fog.
//
// Kinds:
//  - small birds: loose flocks of 4-9, fast wingbeats in bursts with the wings folded in between (bounding
//    flight), a few hundred units up
//  - crows: 2-5 together, slower steady wingbeats with short glides; more of them at dawn and dusk
//  - geese: a V of 5-9, high up, steady slow wingbeats
//  - hawks: one bird circling on a thermal (wings held in a shallow V, a few wingbeats now and then),
//    drifting with the wind, and after a while gliding away. Only in full daylight and dry weather.
//  - flushed birds: walking through the wilds now and then startles a little flock out of the ground a
//    few steps ahead, which climbs away from the player
//
// When: in daylight, a few less at dawn / dusk, none at night (the daylight weights from cl_daynight.qc).
// Rain and thunderstorms keep most of them grounded; birds already in the air just finish their flight.
// Only on the terrain overworld (.hmp), never in dungeons.
//
// Where: flocks are spawned out of sight (outside the view, or far into the fog) and fly across the area
// around the camera, then are removed once they're far away and heading further off. They follow the
// ground: the highest of the terrain, the set_prop buildings and the tree crowns below and ahead of them
// (BIRD_LOOKAHEAD seconds of flight), plus their cruising height. The buildings are engine entities, so
// they're found here by scanning the engine's entity list for .bsp models (a little each frame, the same
// way cl_weather.qc finds them for the rain) and kept as cylinders (centre, radius, top).
//
// Cost: at most BIRD_MAX birds, 7 polygons each up close and 3 further away; birds smaller than about half a
// pixel aren't drawn. A few traces a second per flock for the ground. Nothing at all at night or in dungeons.
//
// Sounds (2026-12-07): every flock calls now and then, rarely (Bird_CallGap; most flocks pass silently): small birds chirp and twitter (alarm
// calls while flushed), crows caw, geese honk, hawks scream. A flushed flock also bursts up with a flutter of
// wings. The samples (sound/birds/*.wav) were synthesized, there were no bird recordings in the project.
// Each flock has its own sound entity that follows the bird that called, so the call moves with it. The
// distance falloff is done here per kind (BIRD_SND_ATTN is tiny: the engine only pans), so geese high up
// are heard from far off while small birds only close by. Quieter in rain.
//
// Client cvars:
//   tremor_birds           1 = birds (default), 0 = none
//   tremor_birds_density   how many flocks, 0 .. 2 (default 1)
//   tremor_birds_volume    bird sound volume multiplier, 0 .. 1 (default 1, 0 = silent birds)
//   tremor_birds_debug     1 = ignore time of day and weather, spawn flocks closer (in view too), flush
//                          birds every few seconds while walking, and print a status line every 3 s
//
// Needs, compiled before it: cl_grass.qc (Grass_Cvar), cl_water.qc (WATER_PLANE_Z), cl_weather.qc
// (weather_level, storm_level), cl_storm.qc (storm_flash), cl_wind.qc (wind_dir), cl_daynight.qc (dn_*),
// cl_sky.qc (tree crowns: SkyOrb_CrownSize, .sky_crown_*).
//

var float autocvar_tremor_birds = 1;
var float autocvar_tremor_birds_density = 1;
var float autocvar_tremor_birds_volume = 1;
var float autocvar_tremor_birds_debug = 0;

#define BIRD_SND_ATTN 0.05          // tiny: the falloff is done by hand (Bird_Voice), the engine only pans
#define BIRD_SND_CHIRP1 "birds/chirp1.wav"
#define BIRD_SND_CHIRP2 "birds/chirp2.wav"
#define BIRD_SND_CHIRP3 "birds/chirp3.wav"
#define BIRD_SND_CHIRP4 "birds/chirp4.wav"
#define BIRD_SND_ALARM "birds/alarm.wav"
#define BIRD_SND_CROW1 "birds/crow1.wav"
#define BIRD_SND_CROW2 "birds/crow2.wav"
#define BIRD_SND_CROW3 "birds/crow3.wav"
#define BIRD_SND_GEESE1 "birds/geese1.wav"
#define BIRD_SND_GEESE2 "birds/geese2.wav"
#define BIRD_SND_GEESE3 "birds/geese3.wav"
#define BIRD_SND_HAWK1 "birds/hawk1.wav"
#define BIRD_SND_HAWK2 "birds/hawk2.wav"
#define BIRD_SND_FLUSH1 "birds/flush1.wav"
#define BIRD_SND_FLUSH2 "birds/flush2.wav"

#define BIRD_SHADER "tremor_bird"   // scripts/tremor_birds.shader
#define BIRD_FLOCKS 8               // flocks at once (one is always kept free for flushed birds)
#define BIRD_MAX 48                 // birds at once
#define BIRD_OBST 48                // buildings remembered
#define BIRD_SCAN_PER_FRAME 96      // engine entity numbers looked at per frame when finding buildings
#define BIRD_TARGET 5               // flocks around in full daylight, clear weather, tremor_birds_density 1
#define BIRD_SPAWN_GAP_MIN 2        // seconds between new flocks, at least ...
#define BIRD_SPAWN_GAP_MAX 7        // ... and at most
#define BIRD_VIEW_COS 0.17          // a point within about 80 degrees of the view direction counts as on screen ...
#define BIRD_HIDE_DIST 7000         // ... unless it's further than this (lost in the fog, far below a pixel)
#define BIRD_FAR 12000              // further than this from the camera: removed at once (teleports, respawns)
#define BIRD_LIFE 300               // a flock older than this is removed as soon as it's out of view
#define BIRD_FLOOR_INTERVAL 0.35    // seconds between ground checks per flock
#define BIRD_LOOKAHEAD 3.5          // seconds of flight ahead that are checked for hills, buildings and trees
#define BIRD_MARGIN 200             // sideways clearance kept from buildings and tree crowns
#define BIRD_CLIMB 180              // fastest climb, units / s
#define BIRD_SINK 90                // fastest descent, units / s
#define BIRD_CLIMB_FAST 420         // fastest climb when something much taller is ahead (a cliff, the town walls) ...
#define BIRD_CLIMB_GAP 300          // ... meaning this much above where the flock should be
#define BIRD_MIN_CLEAR 60           // never lower than this above what's right below
#define BIRD_FLUSH_GAP_MIN 45       // seconds between flushed flocks, at least ...
#define BIRD_FLUSH_GAP_MAX 90       // ... and at most
#define BIRD_FLUSH_CHANCE 0.08      // chance per half second of walking, once the gap has passed
#define BIRD_FLUSH_SPEED 90         // the player has to be moving at least this fast (units / s)
#define BIRD_PX_MIN 0.6             // birds smaller than this many pixels across aren't drawn ...
#define BIRD_PX_LOD 6               // ... and smaller than this get the 3-polygon shape

#define BKIND_SMALL 0
#define BKIND_CROW 1
#define BKIND_GOOSE 2
#define BKIND_HAWK 3

#define BSTATE_PASS 0                   // flying across (also leaving)
#define BSTATE_CIRCLE 1                 // a hawk circling on a thermal
#define BSTATE_FLUSH 2                  // just startled out of the ground, climbing

// Flocks
float bfl_used[BIRD_FLOCKS];
float bfl_type[BIRD_FLOCKS];
float bfl_state[BIRD_FLOCKS];
vector bfl_pos[BIRD_FLOCKS];        // the leader (PASS / FLUSH) or the bird itself (CIRCLE)
vector bfl_dir[BIRD_FLOCKS];        // horizontal unit vector the flock flies along (CIRCLE: the tangent)
vector bfl_center[BIRD_FLOCKS];     // circle centre (CIRCLE)
float bfl_speed[BIRD_FLOCKS];
float bfl_alt[BIRD_FLOCKS];         // cruising height above the floor
float bfl_floor[BIRD_FLOCKS];       // highest obstacle below and ahead
float bfl_floor_here[BIRD_FLOCKS];  // highest obstacle right below
float bfl_next_floor[BIRD_FLOCKS];
float bfl_t0[BIRD_FLOCKS];          // cltime it was spawned
float bfl_life[BIRD_FLOCKS];        // hawks: seconds of circling before gliding off
float bfl_maxd[BIRD_FLOCKS];        // removed beyond this distance from the camera while flying away
float bfl_seed[BIRD_FLOCKS];
float bfl_wander[BIRD_FLOCKS];      // how much the course meanders, radians / s
float bfl_wob[BIRD_FLOCKS];         // how much each bird wanders about its place in the flock
float bfl_radius[BIRD_FLOCKS];
float bfl_ang[BIRD_FLOCKS];
float bfl_turn[BIRD_FLOCKS];        // 1 = circling anticlockwise (seen from above), -1 = clockwise
float bfl_next_call[BIRD_FLOCKS];   // cltime of the flock's next call
float bfl_voice[BIRD_FLOCKS];       // the flock's pitch, percent
float bfl_snd_bird[BIRD_FLOCKS];    // bird its sound entity follows, -1 = none
entity bfl_snd[BIRD_FLOCKS];        // sound entity of the flock

// Birds
float bbird_used[BIRD_MAX];
float bbird_flock[BIRD_MAX];
float bbird_new[BIRD_MAX];             // no position yet: the first update sets it without a velocity
float bbird_ground[BIRD_MAX];          // flushed: still sitting at / taking off from bbird_start
float bbird_delay[BIRD_MAX];           // flushed: seconds after the flock appears that this one takes off
float bbird_phase[BIRD_MAX];           // wingbeat phase, radians
float bbird_flap[BIRD_MAX];            // flapping (TRUE) or gliding (FALSE) right now
float bbird_switch[BIRD_MAX];          // cltime it changes between the two
float bbird_w[BIRD_MAX];               // eased wingbeat strength 0 .. 1
float bbird_span[BIRD_MAX];            // eased wing spread 0 .. 1 (small birds fold their wings between bursts)
float bbird_scale[BIRD_MAX];
float bbird_seed[BIRD_MAX];
float bbird_freq[BIRD_MAX];            // wingbeats per second
float bbird_roll[BIRD_MAX];            // bank, radians, + = right wing down
vector bbird_off[BIRD_MAX];            // place in the flock: forward, left, up
vector bbird_start[BIRD_MAX];          // flushed: where it sat
vector bbird_pos[BIRD_MAX];
vector bbird_vel[BIRD_MAX];            // smoothed velocity, gives the heading, pitch and bank
vector bbird_head[BIRD_MAX];           // last horizontal heading (unit)

// Buildings (set_prop .bsp engine entities), as cylinders
float bobst_used[BIRD_OBST];
float bobst_ent[BIRD_OBST];           // engine entity number
float bobst_mi[BIRD_OBST];            // model index the size was read for, 0 = read it again
float bobst_r[BIRD_OBST];             // horizontal radius (any rotation)
float bobst_top[BIRD_OBST];           // top above the origin
float bobst_seen[BIRD_OBST];          // sweep it was last seen in
vector bobst_org[BIRD_OBST];
float bird_scan_next;
float bird_sweep;
float bird_sweeps_done;
entity bird_probe;                  // scratch entity for reading a model's bounds

float bird_any;                     // anything alive (so switching off clears only once)
float bird_snd_precached;           // bird calls queued with the loader (first eligible Birds_Draw)
float bird_last;                    // cltime of the last update
float bird_next_spawn;
float bird_flush_next;              // no flushed flock before this
float bird_flush_check;
vector bird_plast;                  // player origin last frame
float bird_have_plast;
float bird_pspeed;                  // eased horizontal player speed
float bird_next_debug;

// Set every frame
vector bird_cam;
vector bird_fwd;
float bird_pxk;                     // pixels per unit at distance 1
float bird_light;
vector bird_tint;
float bird_leave;                   // hawks should leave (evening, rain)
float bird_poly;                    // R_BeginPolygon done for the bird being drawn
vector bird_ctop;                   // colours of the bird being drawn
vector bird_cunder;

// The bird being drawn, for Bird_Wing (QC functions take at most 8 parameters)
vector bwing_p, bwing_f, bwing_r, bwing_u;
float bwing_sc, bwing_a1, bwing_a2, bwing_span, bwing_lod;

// The kind being worked on (Bird_Type)
float bkind_len, bkind_wing, bkind_chord, bkind_tail, bkind_tailw, bkind_nose, bkind_freq, bkind_amp, bkind_dih, bkind_sweep, bkind_tip;
vector bkind_top, bkind_under;

void(float t) Bird_Type =
{
	if (t == BKIND_CROW)
	{
		bkind_len = 17; bkind_wing = 34; bkind_chord = 7; bkind_tail = 7; bkind_tailw = 4; bkind_nose = 0.55;
		bkind_freq = 3.4; bkind_amp = 0.75; bkind_dih = 0.08; bkind_sweep = 0.25; bkind_tip = 0.6;
		bkind_top = '0.07 0.07 0.08'; bkind_under = '0.05 0.05 0.06';
	}
	else if (t == BKIND_GOOSE)
	{
		bkind_len = 30; bkind_wing = 60; bkind_chord = 10; bkind_tail = 6; bkind_tailw = 5; bkind_nose = 0.8;
		bkind_freq = 2.7; bkind_amp = 0.6; bkind_dih = 0.05; bkind_sweep = 0.3; bkind_tip = 0.45;
		bkind_top = '0.30 0.28 0.24'; bkind_under = '0.52 0.50 0.45';
	}
	else if (t == BKIND_HAWK)
	{
		bkind_len = 20; bkind_wing = 46; bkind_chord = 11; bkind_tail = 8; bkind_tailw = 5; bkind_nose = 0.5;
		bkind_freq = 3.0; bkind_amp = 0.6; bkind_dih = 0.16; bkind_sweep = 0.15; bkind_tip = 0.75;
		bkind_top = '0.32 0.22 0.13'; bkind_under = '0.60 0.53 0.42';
	}
	else
	{
		bkind_len = 7; bkind_wing = 12; bkind_chord = 3.2; bkind_tail = 3.5; bkind_tailw = 1.8; bkind_nose = 0.55;
		bkind_freq = 11; bkind_amp = 1.0; bkind_dih = 0.05; bkind_sweep = 0.3; bkind_tip = 0.5;
		bkind_top = '0.30 0.24 0.17'; bkind_under = '0.45 0.39 0.30';
	}
};

// Seconds of flapping (on) or gliding (off) before switching
float(float t, float on) Bird_FlapTime =
{
	if (t == BKIND_CROW)
	{
		if (on)
			return 3 + random() * 4;
		return 0.8 + random() * 1.2;
	}
	if (t == BKIND_GOOSE)
	{
		if (on)
			return 60;
		return 0.01; // geese don't glide: straight back to flapping
	}
	if (t == BKIND_HAWK)
	{
		if (on)
			return 0.9 + random() * 0.8;
		return 6 + random() * 8;
	}
	if (on)
		return 0.35 + random() * 0.3;
	return 0.2 + random() * 0.25;
};

void() Birds_Clear =
{
	float k;
	for (k = 0; k < BIRD_FLOCKS; k++)
		bfl_used[k] = FALSE;
	for (k = 0; k < BIRD_MAX; k++)
		bbird_used[k] = FALSE;
	bird_any = FALSE;
};

void(float f) Bird_FreeFlock =
{
	float i;
	bfl_used[f] = FALSE;
	bfl_snd_bird[f] = -1;
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (bbird_used[i])
		if (bbird_flock[i] == f)
			bbird_used[i] = FALSE;
	}
};


// Queue the bird calls once, on the first frame birds can actually appear.
void() Birds_PrecacheSounds =
{
	if (bird_snd_precached)
		return;
	bird_snd_precached = TRUE;
	precache_sound(BIRD_SND_CHIRP1);
	precache_sound(BIRD_SND_CHIRP2);
	precache_sound(BIRD_SND_CHIRP3);
	precache_sound(BIRD_SND_CHIRP4);
	precache_sound(BIRD_SND_ALARM);
	precache_sound(BIRD_SND_CROW1);
	precache_sound(BIRD_SND_CROW2);
	precache_sound(BIRD_SND_CROW3);
	precache_sound(BIRD_SND_GEESE1);
	precache_sound(BIRD_SND_GEESE2);
	precache_sound(BIRD_SND_GEESE3);
	precache_sound(BIRD_SND_HAWK1);
	precache_sound(BIRD_SND_HAWK2);
	precache_sound(BIRD_SND_FLUSH1);
	precache_sound(BIRD_SND_FLUSH2);
};

// From CSQC_WorldLoaded
void() Birds_Init =
{
	float k;
	entity e;

	Grass_Cvar("tremor_birds", "1");
	Grass_Cvar("tremor_birds_density", "1");
	Grass_Cvar("tremor_birds_volume", "1");
	Grass_Cvar("tremor_birds_debug", "0");

	// Load-time (2026-12-23): the 15 calls are 4.3MB of wav queued on
	// every world load, dungeons and tremor_birds 0 included. They are
	// queued on the first eligible Birds_Draw instead (Birds_PrecacheSounds),
	// still seconds before the first flock can call (bird_next_spawn).

	for (k = 0; k < BIRD_FLOCKS; k++)
	{
		if (!bfl_snd[k])
			bfl_snd[k] = spawn();
		else if (wasfreed(bfl_snd[k]))
			bfl_snd[k] = spawn();
		e = bfl_snd[k];
		e.classname = "bird_sound";
		bfl_snd_bird[k] = -1;
	}

	Birds_Clear();
	for (k = 0; k < BIRD_OBST; k++)
		bobst_used[k] = FALSE;
	bird_scan_next = 0;
	bird_sweeps_done = 0;

	bird_last = cltime;
	bird_next_spawn = cltime + 4;
	bird_flush_next = cltime + 30;
	bird_flush_check = 0;
	bird_have_plast = FALSE;
	bird_pspeed = 0;
	bird_next_debug = 0;
};

//
// Buildings
//

// One full pass over the engine's entities is done: forget the buildings that weren't seen in it
void() Bird_EndSweep =
{
	float k;
	for (k = 0; k < BIRD_OBST; k++)
	{
		if (bobst_used[k])
		if (bobst_seen[k] != bird_sweep)
			bobst_used[k] = FALSE;
	}
};

// Looks at BIRD_SCAN_PER_FRAME engine entity numbers a frame and remembers each .bsp model as a cylinder
void() Bird_ScanObstacles =
{
	float maxents = getentity(0, GE_MAXENTS);
	float steps, n, mi, k, slot, freeslot, rx, ry, active;
	string mdl;
	vector mn, mx, org;

	if (maxents <= 1)
	{
		bird_sweeps_done = max(bird_sweeps_done, 1); // no engine entities to look at
		return;
	}

	for (steps = 0; steps < BIRD_SCAN_PER_FRAME; steps++)
	{
		if (bird_scan_next < 1 || bird_scan_next >= maxents)
		{
			if (bird_scan_next >= 1)
			{
				Bird_EndSweep();
				bird_sweeps_done++;
			}
			bird_sweep++;
			bird_scan_next = 1; // 0 is the world
		}

		n = bird_scan_next;
		bird_scan_next = n + 1;

		active = getentity(n, GE_ACTIVE);
		if (!active)
			continue;
		mi = getentity(n, GE_MODELINDEX);
		if (mi <= 0)
			continue;
		mdl = modelnameforindex(mi);
		if (substring(mdl, -4, 4) != ".bsp")
			continue;
		if (substring(mdl, 0, 1) == "*")
			continue; // a door / platform inside a building, not the building

		slot = -1;
		freeslot = -1;
		for (k = 0; k < BIRD_OBST; k++)
		{
			if (bobst_used[k])
			{
				if (bobst_ent[k] == n)
				{
					slot = k;
					break;
				}
			}
			else if (freeslot < 0)
				freeslot = k;
		}
		if (slot < 0)
		{
			if (freeslot < 0)
				continue; // list full (more buildings than BIRD_OBST in the world)
			slot = freeslot;
			bobst_used[slot] = TRUE;
			bobst_ent[slot] = n;
			bobst_mi[slot] = 0;
		}

		if (bobst_mi[slot] != mi)
		{
			if (!bird_probe)
				bird_probe = spawn();
			setmodelindex(bird_probe, mi);
			mn = bird_probe.mins;
			mx = bird_probe.maxs;
			setmodelindex(bird_probe, 0);

			if (mx_z - mn_z < 1)
			{	// size not known yet: assume a big building, and read it again next sweep
				bobst_r[slot] = 1024;
				bobst_top[slot] = 768;
				bobst_mi[slot] = 0;
			}
			else
			{
				rx = max(fabs(mn_x), fabs(mx_x));
				ry = max(fabs(mn_y), fabs(mx_y));
				bobst_r[slot] = sqrt(rx * rx + ry * ry); // covers it at any yaw
				bobst_top[slot] = mx_z;
				bobst_mi[slot] = mi;
			}
		}
		org = getentity(n, GE_ORIGIN);
		bobst_org[slot] = org;
		bobst_seen[slot] = bird_sweep;
	}
};

// The highest thing at p (only x y are used), or within 'margin' of it sideways: terrain, water,
// a building or a tree crown.
float(vector p, float margin) Bird_Floor =
{
	float h, k, d, sc;
	vector o;
	entity e;

	traceline([p_x, p_y, 8192], [p_x, p_y, -8192], MOVE_NOMONSTERS, world);
	h = WATER_PLANE_Z;
	if (!trace_startsolid)
	if (trace_fraction < 1)
		h = max(h, trace_endpos_z);

	for (k = 0; k < BIRD_OBST; k++)
	{
		if (!bobst_used[k])
			continue;
		o = bobst_org[k];
		d = vlen([o_x - p_x, o_y - p_y, 0]);
		if (d < bobst_r[k] + margin)
			h = max(h, o_z + bobst_top[k]);
	}

	for (e = world; (e = find(e, classname, "resnode")); )
	{
		if (e.rn_state != RN_STANDING)
			continue;
		if (!e.modelindex)
			continue;
		if (e.sky_crown_mi != e.modelindex)
			SkyOrb_CrownSize(e);
		if (e.sky_crown_r <= 0)
			continue; // not a tree (ore rocks etc.)
		sc = e.scale;
		if (sc <= 0)
			sc = 1;
		d = vlen([e.origin_x - p_x, e.origin_y - p_y, 0]);
		if (d < e.sky_crown_r * sc + margin)
			h = max(h, e.origin_z + (e.sky_crown_z + e.sky_crown_r) * sc);
	}
	return h;
};

// Highest thing under the flock and along the next BIRD_LOOKAHEAD seconds of its course
void(float f) Bird_SampleFloor =
{
	vector p = bfl_pos[f];
	vector d = bfl_dir[f] * bfl_speed[f];
	float here, ahead;

	if (bfl_state[f] == BSTATE_CIRCLE)
	{
		here = Bird_Floor(bfl_center[f], bfl_radius[f] + BIRD_MARGIN);
		bfl_floor_here[f] = here;
		bfl_floor[f] = here;
		return;
	}
	here = Bird_Floor(p, BIRD_MARGIN);
	ahead = max(Bird_Floor(p + d * (BIRD_LOOKAHEAD * 0.5), BIRD_MARGIN), Bird_Floor(p + d * BIRD_LOOKAHEAD, BIRD_MARGIN));
	bfl_floor_here[f] = here;
	bfl_floor[f] = max(here, ahead);
};

// Could the player see this point? (roughly: in front of the camera and not lost in the distance)
float(vector p) Bird_InView =
{
	vector d = p - bird_cam;
	float len = vlen(d);
	if (len > BIRD_HIDE_DIST)
		return FALSE;
	if (len < 1)
		return TRUE;
	return ((d * bird_fwd) / len > BIRD_VIEW_COS);
};

//
// Spawning
//

float() Bird_FreeFlockSlot =
{
	float f;
	for (f = 0; f < BIRD_FLOCKS; f++)
	{
		if (!bfl_used[f])
			return f;
	}
	return -1;
};

float() Bird_FreeBirds =
{
	float i, n;
	n = 0;
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (!bbird_used[i])
			n++;
	}
	return n;
};

// Gives flock f up to n birds of its kind (bird slots permitting); returns how many it got.
// Flushed birds (onground) start sitting around 'spot' and take off one after another.
float(float f, float n, float onground, vector spot) Bird_AddMembers =
{
	float t = bfl_type[f];
	float i, m, rank, side;
	vector o;

	Bird_Type(t);
	m = 0;
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (m >= n)
			break;
		if (bbird_used[i])
			continue;

		if (t == BKIND_GOOSE)
		{	// a V behind the leader
			if (m == 0)
				o = '0 0 0';
			else
			{
				rank = floor((m + 1) / 2);
				side = 1;
				if (m - 2 * floor(m / 2) == 0)
					side = -1;
				o = [0 - rank * 46, side * rank * 40, (random() * 2 - 1) * 4];
			}
		}
		else if (t == BKIND_CROW)
			o = [(random() * 2 - 1) * 160, (random() * 2 - 1) * 160, (random() * 2 - 1) * 45];
		else if (t == BKIND_HAWK)
			o = '0 0 0';
		else
			o = [(random() * 2 - 1) * 70, (random() * 2 - 1) * 70, (random() * 2 - 1) * 25];

		bbird_used[i] = TRUE;
		bbird_flock[i] = f;
		bbird_new[i] = TRUE;
		bbird_off[i] = o;
		bbird_scale[i] = 0.85 + 0.3 * random();
		bbird_seed[i] = random() * 100;
		bbird_freq[i] = bkind_freq * (0.9 + 0.2 * random());
		bbird_phase[i] = random() * 2 * M_PI;
		bbird_roll[i] = 0;
		bbird_span[i] = 1;
		if (t == BKIND_HAWK)
		{
			bbird_flap[i] = FALSE;
			bbird_w[i] = 0;
		}
		else
		{
			bbird_flap[i] = TRUE;
			bbird_w[i] = 1;
		}
		bbird_switch[i] = cltime + Bird_FlapTime(t, bbird_flap[i]) * random();

		bbird_ground[i] = onground;
		bbird_delay[i] = 0;
		if (onground)
		{
			bbird_start[i] = spot + [(random() * 2 - 1) * 40, (random() * 2 - 1) * 40, 1];
			bbird_delay[i] = random() * 0.35;
			bbird_span[i] = 0.3;
			bbird_w[i] = 0;
		}
		m++;
	}
	if (m > 0)
		bird_any = TRUE;
	return m;
};

// Common flock setup
void(float f, float t, float st) Bird_SetupFlock =
{
	bfl_used[f] = TRUE;
	bfl_type[f] = t;
	bfl_state[f] = st;
	bfl_t0[f] = cltime;
	bfl_seed[f] = random() * 100;
	bfl_life[f] = 0;
	bfl_next_floor[f] = cltime + random() * BIRD_FLOOR_INTERVAL;
	bfl_next_call[f] = -1; // Bird_Voice picks the first call at a random point of a whole gap
	bfl_snd_bird[f] = -1;
	if (t == BKIND_SMALL)
		bfl_voice[f] = 92 + random() * 16;
	else
		bfl_voice[f] = 95 + random() * 10;

	if (t == BKIND_CROW)
	{
		bfl_speed[f] = 190 + random() * 50;
		bfl_alt[f] = 500 + random() * 200;
		bfl_wander[f] = 0.15;
		bfl_wob[f] = 25;
	}
	else if (t == BKIND_GOOSE)
	{
		bfl_speed[f] = 300 + random() * 40;
		bfl_alt[f] = 1000 + random() * 300;
		bfl_wander[f] = 0.04;
		bfl_wob[f] = 4;
	}
	else if (t == BKIND_HAWK)
	{
		bfl_speed[f] = 150 + random() * 40;
		bfl_alt[f] = 650 + random() * 300;
		bfl_wander[f] = 0.05;
		bfl_wob[f] = 0;
	}
	else
	{
		bfl_speed[f] = 260 + random() * 60;
		bfl_alt[f] = 380 + random() * 140;
		bfl_wander[f] = 0.25;
		bfl_wob[f] = 12;
	}
};

// A flock flying across, through a point near the camera, starting where the player can't see it
float(float f, float t) Bird_SpawnPass =
{
	float tries, ang, dist, fl, n, debug;
	vector p, dir, d, s;

	debug = (autocvar_tremor_birds_debug > 0);
	Bird_SetupFlock(f, t, BSTATE_PASS);

	for (tries = 0; tries < 4; tries++)
	{
		ang = random() * 2 * M_PI;
		dir = [cos(ang), sin(ang), 0];
		p = [bird_cam_x + (random() * 2 - 1) * 900, bird_cam_y + (random() * 2 - 1) * 900, 0];
		dist = 2600 + random() * 1000;
		if (debug)
			dist = 900 + random() * 600;

		// try coming from one side, then from the other
		for (n = 0; n < 2; n++)
		{
			if (n == 1)
				dir = '0 0 0' - dir;
			s = p - dir * dist;
			d = dir * bfl_speed[f];
			fl = max(Bird_Floor(s, BIRD_MARGIN), Bird_Floor(s + d * (BIRD_LOOKAHEAD * 0.5), BIRD_MARGIN), Bird_Floor(s + d * BIRD_LOOKAHEAD, BIRD_MARGIN));
			s_z = fl + bfl_alt[f];
			if (debug || !Bird_InView(s))
			{
				bfl_pos[f] = s;
				bfl_dir[f] = dir;
				bfl_floor[f] = fl;
				bfl_floor_here[f] = fl;
				bfl_maxd[f] = max(dist + 600, 4000);

				if (t == BKIND_CROW)
					n = 2 + floor(random() * 4);
				else if (t == BKIND_GOOSE)
					n = 5 + floor(random() * 5);
				else
					n = 4 + floor(random() * 6);
				if (!Bird_AddMembers(f, n, FALSE, '0 0 0'))
				{
					bfl_used[f] = FALSE;
					return FALSE;
				}
				return TRUE;
			}
		}
	}
	bfl_used[f] = FALSE; // nowhere out of sight this time
	return FALSE;
};

// A hawk circling on a thermal, starting on a part of its circle the player can't see
float(float f) Bird_SpawnHawk =
{
	float tries, j, ang, dist, a0, a, debug;
	vector c, s;

	debug = (autocvar_tremor_birds_debug > 0);
	Bird_SetupFlock(f, BKIND_HAWK, BSTATE_CIRCLE);
	bfl_radius[f] = 260 + random() * 220;
	bfl_life[f] = 60 + random() * 90;
	bfl_turn[f] = 1;
	if (random() < 0.5)
		bfl_turn[f] = -1;

	for (tries = 0; tries < 4; tries++)
	{
		ang = random() * 2 * M_PI;
		dist = 900 + random() * 1300;
		c = bird_cam + [cos(ang), sin(ang), 0] * dist;
		bfl_floor[f] = Bird_Floor(c, bfl_radius[f] + BIRD_MARGIN);
		bfl_floor_here[f] = bfl_floor[f];
		c_z = bfl_floor[f] + bfl_alt[f];

		a0 = random() * 2 * M_PI;
		for (j = 0; j < 8; j++)
		{
			a = a0 + j * (M_PI / 4);
			s = c + [cos(a), sin(a), 0] * bfl_radius[f];
			if (debug || !Bird_InView(s))
			{
				bfl_center[f] = c;
				bfl_ang[f] = a;
				bfl_pos[f] = s;
				bfl_dir[f] = [0 - sin(a), cos(a), 0] * bfl_turn[f];
				bfl_maxd[f] = 4000;
				if (!Bird_AddMembers(f, 1, FALSE, '0 0 0'))
				{
					bfl_used[f] = FALSE;
					return FALSE;
				}
				return TRUE;
			}
		}
	}
	bfl_used[f] = FALSE;
	return FALSE;
};

// A little flock startled out of the ground a few steps ahead of the walking player. Only on open,
// dry, fairly flat ground with clear sky above and nothing tall close by or straight ahead.
float(float f, vector pl, vector mdir) Bird_SpawnFlush =
{
	float tries, ang, dist, gz, ra;
	vector spot, top, away;

	for (tries = 0; tries < 4; tries++)
	{
		ang = (random() * 2 - 1) * 0.9;
		dist = 170 + random() * 110;
		spot = pl + [mdir_x * cos(ang) - mdir_y * sin(ang), mdir_x * sin(ang) + mdir_y * cos(ang), 0] * dist;

		top = [spot_x, spot_y, pl_z + 300];
		traceline(top, top - '0 0 600', MOVE_NOMONSTERS, world);
		if (trace_startsolid)
			continue;
		if (trace_fraction >= 1)
			continue;
		if (trace_plane_normal_z < 0.75)
			continue; // too steep
		gz = trace_endpos_z;
		if (gz < WATER_PLANE_Z + 8)
			continue; // water
		if (fabs(gz - pl_z) > 160)
			continue; // a drop or a ledge, not where the player is walking
		if (pointcontents([spot_x, spot_y, gz + 4]) == CONTENT_WATER)
			continue;
		spot_z = gz;

		traceline(spot + '0 0 16', spot + '0 0 1500', MOVE_NOMONSTERS, world);
		if (trace_fraction < 1)
			continue; // something overhead
		if (Bird_Floor(spot, 260) > gz + 40)
			continue; // a building or tree close by

		away = spot - pl;
		away_z = 0;
		if (vlen(away) < 1)
			continue;
		away = normalize(away);
		ra = (random() * 2 - 1) * 0.4;
		away = [away_x * cos(ra) - away_y * sin(ra), away_x * sin(ra) + away_y * cos(ra), 0];
		if (Bird_Floor(spot + away * 500, BIRD_MARGIN) > gz + 250)
			continue; // something tall straight ahead

		Bird_SetupFlock(f, BKIND_SMALL, BSTATE_FLUSH);
		bfl_pos[f] = spot + '0 0 20';
		bfl_dir[f] = away;
		bfl_floor[f] = gz;
		bfl_floor_here[f] = gz;
		bfl_next_floor[f] = cltime; // look ahead straight away
		bfl_speed[f] = 300 + random() * 40;
		bfl_maxd[f] = 4000;
		if (!Bird_AddMembers(f, 4 + floor(random() * 5), TRUE, spot))
		{
			bfl_used[f] = FALSE;
			return FALSE;
		}
		return TRUE;
	}
	return FALSE;
};

//
// Flying
//

void(float f, float dt) Bird_UpdateFlock =
{
	float tt = cltime - bfl_t0[f];
	vector pos = bfl_pos[f];
	vector dir = bfl_dir[f];
	vector c;
	float w, vz, hs, target;

	if (cltime >= bfl_next_floor[f])
	{
		bfl_next_floor[f] = cltime + BIRD_FLOOR_INTERVAL;
		Bird_SampleFloor(f);
	}

	if (bfl_state[f] == BSTATE_CIRCLE)
	{
		// the thermal drifts with the wind; the circle follows the ground below it
		c = bfl_center[f] + wind_dir * (12 * dt);
		target = bfl_floor[f] + bfl_alt[f] + 60 * sin(tt * 0.05 + bfl_seed[f]);
		c_z = c_z + bound(0 - BIRD_SINK, (target - c_z) * 0.5, BIRD_CLIMB) * dt;
		bfl_center[f] = c;

		bfl_ang[f] = bfl_ang[f] + bfl_turn[f] * bfl_speed[f] / bfl_radius[f] * dt;
		if (bfl_ang[f] > 2 * M_PI)
			bfl_ang[f] = bfl_ang[f] - 2 * M_PI;
		else if (bfl_ang[f] < 0)
			bfl_ang[f] = bfl_ang[f] + 2 * M_PI;

		pos = c + [cos(bfl_ang[f]), sin(bfl_ang[f]), 0] * bfl_radius[f];
		pos_z = pos_z + 25 * sin(bfl_ang[f] + bfl_seed[f]);
		dir = [0 - sin(bfl_ang[f]), cos(bfl_ang[f]), 0] * bfl_turn[f];
		bfl_pos[f] = pos;
		bfl_dir[f] = dir;

		if (tt > bfl_life[f] || bird_leave)
		{	// glide off along the circle's tangent, climbing a little
			bfl_state[f] = BSTATE_PASS;
			bfl_speed[f] = 230;
			bfl_alt[f] = bfl_alt[f] + 250;
			bfl_maxd[f] = vlen([pos_x - bird_cam_x, pos_y - bird_cam_y, 0]) + 2500;
			bfl_next_floor[f] = cltime; // its floor was for the whole circle: check the course now
		}
		return;
	}

	if (bfl_state[f] == BSTATE_FLUSH)
	{
		hs = 140 + (bfl_speed[f] - 140) * DN_Smooth(tt / 1.5);
		pos = pos + dir * (hs * dt);
		vz = 320 * (1 - DN_Smooth(tt / 3)) + 40;
		if (bfl_floor[f] + 80 > pos_z)
			vz = max(vz, 220); // something ahead: keep climbing hard
		pos_z = pos_z + vz * dt;
		if (pos_z < bfl_floor_here[f] + 20)
			pos_z = bfl_floor_here[f] + 20;
		bfl_pos[f] = pos;
		if (tt > 3.5 || pos_z > bfl_floor[f] + bfl_alt[f] * 0.9)
			bfl_state[f] = BSTATE_PASS;
		return;
	}

	// BSTATE_PASS: fly on, meandering gently, at cruising height over whatever is below and ahead
	w = bfl_wander[f] * sin(tt * 0.23 + bfl_seed[f]) * dt;
	dir = [dir_x * cos(w) - dir_y * sin(w), dir_x * sin(w) + dir_y * cos(w), 0];
	dir = normalize(dir);
	pos = pos + dir * (bfl_speed[f] * dt);
	target = bfl_floor[f] + bfl_alt[f];
	vz = BIRD_CLIMB;
	if (target - pos_z > BIRD_CLIMB_GAP)
		vz = BIRD_CLIMB_FAST;
	vz = bound(0 - BIRD_SINK, (target - pos_z) * 0.8, vz);
	pos_z = pos_z + vz * dt;
	if (pos_z < bfl_floor_here[f] + BIRD_MIN_CLEAR)
		pos_z = bfl_floor_here[f] + BIRD_MIN_CLEAR;
	bfl_pos[f] = pos;
	bfl_dir[f] = dir;
};

// Should flock f go now?
float(float f) Bird_FlockDone =
{
	vector d = bfl_pos[f] - bird_cam;
	float hd;

	d_z = 0;
	hd = vlen(d);
	if (hd > BIRD_FAR)
		return TRUE;
	if (cltime - bfl_t0[f] > BIRD_LIFE)
	if (!Bird_InView(bfl_pos[f]))
		return TRUE;
	if (bfl_state[f] != BSTATE_PASS)
		return FALSE;
	if (cltime - bfl_t0[f] < 3)
		return FALSE;
	if (hd > bfl_maxd[f])
	if (d * bfl_dir[f] > 0)
		return TRUE; // far away and still flying further off
	return FALSE;
};

//
// Drawing
//

// One polygon, coloured lighter on the side facing up and darker underneath (whichever side the camera sees)
void(vector a, vector b, vector c, vector d, float quad) Bird_Poly =
{
	vector n, col;
	float l, k;

	n = crossproduct(b - a, c - a);
	l = vlen(n);
	k = 0.5;
	if (l > 0.00001)
	{
		if (n * (bird_cam - a) < 0)
			n = '0 0 0' - n;
		k = 0.5 + 0.5 * n_z / l;
	}
	col = bird_cunder + (bird_ctop - bird_cunder) * k;

	if (!bird_poly)
	{
		R_BeginPolygon(BIRD_SHADER, 0, FALSE);
		bird_poly = TRUE;
	}
	R_PolygonVertex(a, '0 0 0', col, 1);
	R_PolygonVertex(b, '0 0 0', col, 1);
	R_PolygonVertex(c, '0 0 0', col, 1);
	if (quad)
		R_PolygonVertex(d, '0 0 0', col, 1);
	R_EndPolygon();
};

// One wing (side 1 = right, -1 = left) of the bird set up in bwing_*
void(float side) Bird_Wing =
{
	vector p = bwing_p;
	vector f = bwing_f;
	vector u = bwing_u;
	vector wr, sf, sb, d1, d2, ef, eb, tf, tb;
	float c, si, so, bw, xs, sc, a1, a2;

	sc = bwing_sc;
	a1 = bwing_a1;
	a2 = bwing_a2;

	c = bkind_chord * sc;
	bw = bkind_len * sc * 0.09;
	xs = bkind_len * sc * 0.08;
	si = bkind_wing * sc * 0.5 * 0.45 * bwing_span;
	so = bkind_wing * sc * 0.5 * 0.55 * bwing_span;
	wr = bwing_r * side;

	sf = p + f * (xs + c * 0.5) + wr * bw;
	sb = p + f * (xs - c * 0.5) + wr * bw;
	d1 = wr * cos(a1) + u * sin(a1);
	d2 = wr * cos(a2) + u * sin(a2);
	ef = sf + d1 * si;
	eb = sb + d1 * si + f * (c * 0.1);
	tf = ef + d2 * so - f * (c * bkind_sweep);
	tb = tf - f * (c * bkind_tip);

	if (bwing_lod)
	{
		Bird_Poly(sf, tf, tb, sb, TRUE);
		return;
	}
	Bird_Poly(sf, ef, eb, sb, TRUE);
	Bird_Poly(ef, tf, tb, eb, TRUE);
};

void(float i) Bird_Draw =
{
	float f = bbird_flock[i];
	float t = bfl_type[f];
	vector p = bbird_pos[i];
	vector v = bbird_vel[i];
	vector fh, rh, fw, u0, r, u, nose, tr, h;
	float dist, sc, px, lod, hv, sl, cb, sb, a1, a2, blen, bw, bh;

	Bird_Type(t);
	sc = bbird_scale[i];
	dist = vlen(p - bird_cam);
	px = bkind_wing * sc / max(dist, 1) * bird_pxk;
	if (px < BIRD_PX_MIN)
		return;
	lod = (px < BIRD_PX_LOD);
	bird_poly = FALSE; // R_BeginPolygon again for each bird: anything else drawing in between would end the batch

	// frame: forward along the heading, pitched with the climb / descent, banked into turns
	fh = bbird_head[i];
	rh = [fh_y, 0 - fh_x, 0];
	hv = vlen([v_x, v_y, 0]);
	sl = bound(-0.7, v_z / max(hv, 1), 0.7);
	fw = normalize(fh + '0 0 1' * sl);
	u0 = crossproduct(rh, fw);
	cb = cos(bbird_roll[i]);
	sb = sin(bbird_roll[i]);
	r = rh * cb - u0 * sb;
	u = u0 * cb + rh * sb;

	bird_ctop = [bkind_top_x * bird_tint_x, bkind_top_y * bird_tint_y, bkind_top_z * bird_tint_z] * (bird_light * 1.1);
	bird_cunder = [bkind_under_x * bird_tint_x, bkind_under_y * bird_tint_y, bkind_under_z * bird_tint_z] * (bird_light * 0.62);

	// wings: the inner part beats, the outer part follows a little behind and further
	a1 = bkind_dih + bkind_amp * bbird_w[i] * sin(bbird_phase[i]);
	a2 = a1 + 0.5 * bkind_amp * bbird_w[i] * sin(bbird_phase[i] - 0.8);
	bwing_p = p;
	bwing_f = fw;
	bwing_r = r;
	bwing_u = u;
	bwing_sc = sc;
	bwing_a1 = a1;
	bwing_a2 = a2;
	bwing_span = bbird_span[i];
	bwing_lod = lod;
	Bird_Wing(1);
	Bird_Wing(-1);

	// body: a flat diamond (and a crossing upright one up close) and a tail fan
	blen = bkind_len * sc;
	bw = blen * 0.11;
	bh = blen * 0.1;
	nose = p + fw * (blen * bkind_nose);
	tr = p - fw * (blen * 0.3);
	Bird_Poly(nose, p + r * bw, tr, p - r * bw, TRUE);
	if (lod)
		return;
	Bird_Poly(nose, p + u * bh, tr, p - u * bh, TRUE);
	h = tr - fw * (bkind_tail * sc);
	Bird_Poly(tr + fw * (blen * 0.05), h + r * (bkind_tailw * sc), h - r * (bkind_tailw * sc), '0 0 0', FALSE);
};

void(float i, float dt) Bird_UpdateBird =
{
	float f = bbird_flock[i];
	float t = bfl_type[f];
	float tt = cltime - bfl_t0[f];
	vector dir = bfl_dir[f];
	vector p, o, left, st, vi, h, hp;
	float s, k, sitting, want, spanwant, hv, sn, rate, freq;

	// where it should be: its place in the flock, wandering about it a little
	if (bfl_state[f] == BSTATE_CIRCLE)
		p = bfl_pos[f];
	else
	{
		o = bbird_off[i];
		s = bbird_seed[i];
		left = [0 - dir_y, dir_x, 0];
		p = bfl_pos[f] + dir * o_x + left * o_y + '0 0 1' * o_z;
		p = p + [sin(cltime * 0.9 + s), sin(cltime * 1.13 + s * 1.7), 0.5 * sin(cltime * 0.71 + s * 2.3)] * bfl_wob[f];
	}

	// flushed: sitting until its moment, then rising into its place over 1.6 s
	sitting = FALSE;
	if (bbird_ground[i])
	{
		st = bbird_start[i];
		if (tt < bbird_delay[i])
		{
			p = st;
			sitting = TRUE;
		}
		else
		{
			k = (tt - bbird_delay[i]) / 1.6;
			if (k >= 1)
				bbird_ground[i] = FALSE;
			else
				p = st + (p - st) * DN_Smooth(k);
		}
	}

	if (bbird_new[i])
	{
		bbird_new[i] = FALSE;
		bbird_pos[i] = p;
		bbird_vel[i] = dir * bfl_speed[f];
		if (sitting)
			bbird_vel[i] = '0 0 0';
		bbird_head[i] = dir;
	}
	else if (dt > 0)
	{
		vi = (p - bbird_pos[i]) * (1 / dt);
		bbird_vel[i] = bbird_vel[i] + (vi - bbird_vel[i]) * min(1, dt * 5);
		bbird_pos[i] = p;

		// heading and bank from the smoothed velocity
		vi = bbird_vel[i];
		hv = vlen([vi_x, vi_y, 0]);
		hp = bbird_head[i];
		h = hp;
		if (hv > 5)
			h = [vi_x, vi_y, 0] * (1 / hv);
		sn = hp_x * h_y - hp_y * h_x; // sine of the turn this frame, + = to the left
		rate = sn / dt;
		bbird_roll[i] = bbird_roll[i] + (bound(-0.7, 0 - rate * 0.8, 0.7) - bbird_roll[i]) * min(1, dt * 3);
		bbird_head[i] = h;
	}

	// wingbeats
	if (sitting)
	{
		want = 0;
		spanwant = 0.3;
	}
	else if (bfl_state[f] == BSTATE_FLUSH || bbird_ground[i])
	{
		want = 1;
		spanwant = 1;
	}
	else
	{
		if (cltime >= bbird_switch[i])
		{
			bbird_flap[i] = !bbird_flap[i];
			bbird_switch[i] = cltime + Bird_FlapTime(t, bbird_flap[i]);
		}
		want = bbird_flap[i];
		spanwant = 1;
		if (t == BKIND_SMALL)
		if (!bbird_flap[i])
			spanwant = 0.35; // wings folded between bursts
	}
	bbird_w[i] = bbird_w[i] + (want - bbird_w[i]) * min(1, dt * 6);
	bbird_span[i] = bbird_span[i] + (spanwant - bbird_span[i]) * min(1, dt * 10);

	freq = bbird_freq[i];
	if (bfl_state[f] == BSTATE_FLUSH)
		freq = freq * 1.3;
	bbird_phase[i] = bbird_phase[i] + dt * freq * 2 * M_PI;
	if (bbird_phase[i] > 2 * M_PI)
		bbird_phase[i] = bbird_phase[i] - 2 * M_PI * floor(bbird_phase[i] / (2 * M_PI));
};

// Picks a kind of flock for the time of day and weather; -1 = none fits
float(float hawks, float rain) Bird_PickType =
{
	float tw = dn_w_dawn + dn_w_dusk;
	float ws, wc, wg, wh, r;

	ws = 0.35;
	wc = 0.27 + 0.25 * tw;
	wg = 0.13;
	wh = 0.25 * dn_w_day;
	if (hawks >= 2 || rain > 0.2)
		wh = 0;
	if (autocvar_tremor_birds_debug > 0)
	if (hawks < 2)
		wh = 0.25;

	r = random() * (ws + wc + wg + wh);
	if (r < ws)
		return BKIND_SMALL;
	r = r - ws;
	if (r < wc)
		return BKIND_CROW;
	r = r - wc;
	if (r < wg)
		return BKIND_GOOSE;
	if (wh > 0)
		return BKIND_HAWK;
	return BKIND_SMALL;
};

//
// Sounds
//

// A random bird of flock f (one already placed), -1 = none
float(float f) Bird_PickMember =
{
	float i, n, k;
	n = 0;
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (bbird_used[i])
		if (bbird_flock[i] == f)
		if (!bbird_new[i])
			n++;
	}
	if (n < 1)
		return -1;
	k = floor(random() * n);
	if (k >= n)
		k = n - 1;
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (bbird_used[i])
		if (bbird_flock[i] == f)
		if (!bbird_new[i])
		{
			if (k <= 0)
				return i;
			k--;
		}
	}
	return -1;
};

// Volume at distance d: full up to 'near', falling smoothly to nothing at 'far'
float(float d, float near, float far) Bird_Falloff =
{
	float k = 1 - (d - near) / (far - near);
	k = bound(0, k, 1);
	return k * k;
};

// Plays a sample on flock f's sound entity at p, following bird i (-1 = stays at p)
void(float f, string smp, float vol, vector p, float i, float pitch) Bird_Play =
{
	entity e = bfl_snd[f];
	if (!e)
		return;
	if (vol < 0.01)
		return;
	e.origin = p;
	bfl_snd_bird[f] = i;
	sound(e, 0, smp, min(vol, 1), BIRD_SND_ATTN, pitch, 0, 0); // channel 0: calls don't cut each other off
};

// Seconds until a flock of kind t calls again
float(float t) Bird_CallGap =
{
	if (t == BKIND_CROW)
		return 40 + random() * 50;
	if (t == BKIND_GOOSE)
		return 35 + random() * 45;
	if (t == BKIND_HAWK)
		return 45 + random() * 55;
	return 10 + random() * 15;
};

// Flock f calls, when it's time (every frame from Birds_Draw)
void(float f, float rain) Bird_Voice =
{
	float t = bfl_type[f];
	float i, d, vol, r, pitch;
	string smp;
	vector p;

	if (bfl_next_call[f] < 0)
	{	// new flock: most pass by without a sound
		bfl_next_call[f] = cltime + random() * Bird_CallGap(t);
		return;
	}
	if (cltime < bfl_next_call[f])
		return;
	bfl_next_call[f] = cltime + Bird_CallGap(t);

	i = Bird_PickMember(f);
	if (i < 0)
		return;
	p = bbird_pos[i];
	d = vlen(p - bird_cam);
	r = random();

	if (t == BKIND_CROW)
	{
		vol = 0.75 * Bird_Falloff(d, 450, 2700);
		smp = BIRD_SND_CROW1;
		if (r > 0.8)
			smp = BIRD_SND_CROW3;
		else if (r > 0.45)
			smp = BIRD_SND_CROW2;
	}
	else if (t == BKIND_GOOSE)
	{
		vol = 0.8 * Bird_Falloff(d, 900, 3900);
		smp = BIRD_SND_GEESE1;
		if (r > 0.66)
			smp = BIRD_SND_GEESE3;
		else if (r > 0.33)
			smp = BIRD_SND_GEESE2;
	}
	else if (t == BKIND_HAWK)
	{
		vol = 0.65 * Bird_Falloff(d, 700, 3200);
		smp = BIRD_SND_HAWK1;
		if (r > 0.7)
			smp = BIRD_SND_HAWK2;
	}
	else if (bfl_state[f] == BSTATE_FLUSH)
	{
		vol = 0.5 * Bird_Falloff(d, 300, 1500);
		smp = BIRD_SND_ALARM;
	}
	else
	{
		vol = 0.55 * Bird_Falloff(d, 300, 1700);
		smp = BIRD_SND_CHIRP1;
		if (r > 0.75)
			smp = BIRD_SND_CHIRP4;
		else if (r > 0.5)
			smp = BIRD_SND_CHIRP3;
		else if (r > 0.25)
			smp = BIRD_SND_CHIRP2;
	}

	vol = vol * (1 - 0.5 * rain) * bound(0, autocvar_tremor_birds_volume, 1);
	pitch = bfl_voice[f] * (0.97 + 0.06 * random());
	Bird_Play(f, smp, vol, p, i, pitch);
};

// A flushed flock bursting up out of the ground at its spot
void(float f) Bird_FlushSound =
{
	vector p = bfl_pos[f];
	float vol, i, k;
	string smp;

	vol = 0.85 * Bird_Falloff(vlen(p - bird_cam), 300, 1100) * bound(0, autocvar_tremor_birds_volume, 1);
	smp = BIRD_SND_FLUSH1;
	if (random() < 0.5)
		smp = BIRD_SND_FLUSH2;

	// follow the first of its birds (none is placed yet, so the sound starts at the spot)
	k = -1;
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (bbird_used[i])
		if (bbird_flock[i] == f)
		{
			k = i;
			break;
		}
	}
	Bird_Play(f, smp, vol, p, k, 100);
	bfl_next_call[f] = cltime + 0.35 + random() * 0.3; // then one alarm call
};

//
// Every frame from CSQC_UpdateView, with the final camera position, before renderscene()
//
void(vector cam) Birds_Draw =
{
	float dt, f, i, act, rain, storm, wx, want, active, hawks, fovy, vh, t, debug, mspeed;
	vector ang, vs, mv;
	entity snde;

	if (autocvar_tremor_birds <= 0 || substring(world.model, -3, 3) != "hmp")
	{
		if (bird_any)
			Birds_Clear();
		bird_have_plast = FALSE;
		return;
	}

	Birds_PrecacheSounds();

	dt = bound(0, cltime - bird_last, 0.1);
	bird_last = cltime;
	debug = (autocvar_tremor_birds_debug > 0);

	// obstacle scan deferred until activity known (no night scanning)

	// camera and how big things look
	bird_cam = cam;
	ang = getproperty(VF_ANGLES);
	bird_fwd = [cos(ang_x * (M_PI / 180)) * cos(ang_y * (M_PI / 180)), cos(ang_x * (M_PI / 180)) * sin(ang_y * (M_PI / 180)), 0 - sin(ang_x * (M_PI / 180))];
	fovy = getproperty(VF_FOV_Y);
	if (fovy < 1 || fovy > 170)
		fovy = 75;
	vs = getproperty(VF_SIZE);
	vh = vs_y;
	if (vh < 1)
		vh = 720;
	bird_pxk = vh * 0.5 * cos(fovy * (M_PI / 360)) / sin(fovy * (M_PI / 360));

	// light and how many birds are about
	rain = 0;
	if (autocvar_tremor_rain > 0)
		rain = bound(0, weather_level, 1);
	storm = bound(0, storm_level, 1);
	bird_light = DN_Mix(0.62, 1, 0.55, 0.12) * (1 - 0.3 * rain - 0.3 * storm) + storm_flash * 0.6;
	bird_tint = DN_MixV('1 0.9 0.85', '1 1 1', '1 0.75 0.55', '0.6 0.7 1');
	act = dn_w_day + 0.85 * (dn_w_dawn + dn_w_dusk);
	wx = (1 - 0.85 * rain) * (1 - storm);
	bird_leave = (act < 0.4 || rain > 0.3 || storm > 0.05);
	if (debug)
	{
		act = 1;
		wx = 1;
		bird_leave = FALSE;
	}
	if (act >= 0.05 || bird_any)
		Bird_ScanObstacles(); // skip the 96-ent scan all night

	// flocks: move, and remove the ones that are done
	active = 0;
	hawks = 0;
	for (f = 0; f < BIRD_FLOCKS; f++)
	{
		if (!bfl_used[f])
			continue;
		Bird_UpdateFlock(f, dt);
		if (Bird_FlockDone(f))
		{
			Bird_FreeFlock(f);
			continue;
		}
		active++;
		if (bfl_type[f] == BKIND_HAWK)
			hawks++;
		Bird_Voice(f, rain);
	}

	// new flocks (once the buildings are known, so none start inside one)
	if (bird_sweeps_done > 0)
	if (cltime >= bird_next_spawn)
	{
		bird_next_spawn = cltime + BIRD_SPAWN_GAP_MIN + random() * (BIRD_SPAWN_GAP_MAX - BIRD_SPAWN_GAP_MIN);
		want = floor(BIRD_TARGET * act * wx * bound(0, autocvar_tremor_birds_density, 2) + 0.5);
		want = min(want, BIRD_FLOCKS - 1);
		if (active < want)
		{
			f = Bird_FreeFlockSlot();
			if (f >= 0)
			if (Bird_FreeBirds() >= 3)
			{
				t = Bird_PickType(hawks, rain);
				if (t == BKIND_HAWK)
					Bird_SpawnHawk(f);
				else
					Bird_SpawnPass(f, t);
			}
		}
	}

	// flushed birds: the player walking through open country now and then startles some out of the ground
	mv = '0 0 0';
	if (bird_have_plast)
		mv = vPlayerOrigin - bird_plast;
	mv_z = 0;
	if (bird_have_plast)
	if (dt > 0.0001)
	{
		mspeed = vlen(mv) / dt;
		if (mspeed > 2000)
			mspeed = 0; // teleported
		bird_pspeed = bird_pspeed + (mspeed - bird_pspeed) * min(1, dt * 4);
	}
	bird_plast = vPlayerOrigin;
	bird_have_plast = TRUE;

	if (bird_sweeps_done > 0)
	if (cltime >= bird_flush_next)
	if (cltime >= bird_flush_check)
	{
		bird_flush_check = cltime + 0.5;
		if (bird_pspeed > BIRD_FLUSH_SPEED)
		if (vlen(mv) > 0.01)
		if (getstatf(STAT_HEALTH) > 0)
		if ((act * wx > 0.35 && rain < 0.25 && storm < 0.05) || debug)
		if (random() < BIRD_FLUSH_CHANCE || debug)
		{
			f = Bird_FreeFlockSlot();
			if (f >= 0)
			if (Bird_FreeBirds() >= 4)
			if (Bird_SpawnFlush(f, vPlayerOrigin, normalize(mv)))
			{
				Bird_FlushSound(f);
				if (debug)
					bird_flush_next = cltime + 6;
				else
					bird_flush_next = cltime + BIRD_FLUSH_GAP_MIN + random() * (BIRD_FLUSH_GAP_MAX - BIRD_FLUSH_GAP_MIN);
			}
		}
	}

	// the birds
	for (i = 0; i < BIRD_MAX; i++)
	{
		if (!bbird_used[i])
			continue;
		if (!bfl_used[bbird_flock[i]])
		{
			bbird_used[i] = FALSE;
			continue;
		}
		Bird_UpdateBird(i, dt);
		f = bbird_flock[i];
		if (bfl_snd_bird[f] == i)
		{
			snde = bfl_snd[f];
			if (snde)
				snde.origin = bbird_pos[i]; // the call follows the bird that made it
		}
		Bird_Draw(i);
	}

	if (debug)
	if (cltime >= bird_next_debug)
	{
		bird_next_debug = cltime + 3;
		active = 0;
		for (f = 0; f < BIRD_FLOCKS; f++)
		{
			if (bfl_used[f])
				active++;
		}
		hawks = 0;
		for (i = 0; i < BIRD_OBST; i++)
		{
			if (bobst_used[i])
				hawks++;
		}
		print(strcat("birds: ", ftos(active), " flocks, ", ftos(BIRD_MAX - Bird_FreeBirds()), " birds, "));
		print(strcat(ftos(hawks), " buildings known, sweeps ", ftos(bird_sweeps_done), "\n"));
	}
};
