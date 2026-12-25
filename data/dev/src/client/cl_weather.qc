//
// Weather: rain (2026-12-03)
//
// The server picks when it rains and how hard (sv_weather.qc) and sends one number, the target intensity,
// as a global stat (STAT_WEATHER: 0 = clear .. 1 = heavy). Everything else happens here, on the client:
// the intensity eases towards the target (rain builds up and dies down over RAIN_FADE_TIME), and drops,
// splashes, ripples, the rain sound and a bit of extra fog follow it.
//
// How the drops are kept cheap
//
// - Rain only exists in a grid of RAIN_CELL sized cells around the camera (RAIN_GRID x RAIN_GRID). Each cell
//   is traced once, straight down from high above, to find what the rain lands on there: terrain, a
//   building roof, water, or nothing (inside a mountain). That result is cached and only traced again when
//   the camera moves to other cells, moves a long way up or down, or the buildings around it change. At most
//   RAIN_TRACES_PER_FRAME traces a frame, nearest cells first. Walking around costs about one row of 11
//   traces per cell crossed.
// - Drops don't collide. Particle collision (cliptype) is a traceline per particle per frame, and the engine
//   only does r_particle_tracelimit of those a frame for ALL effects (fountain splashes included). Instead
//   each drop is spawned exactly "fall" units above the surface of its cell and lives exactly fall / RAIN_SPEED
//   seconds, so it dies as it reaches the ground or roof. There are three lengths (tremor_rain_400 / 700 /
//   1100 in haze.cfg, their "die" MUST stay fall / RAIN_SPEED) so a drop always starts above the camera.
// - Only a small share of the drops near the camera do collide (tremor_rain_splashdrop), to splash on the
//   ground where they really land. Water cells get ripples spawned on the (flat) surface instead.
// - Cells behind the camera aren't spawned in, and far cells get fewer drops.
// - No rain where it can't fall: a cell under a roof or overhang that is above the camera gets no drops, so
//   it doesn't rain inside buildings, under bridges or in caves. Rain falling onto a roof dies on it.
//
// Buildings: the set_prop buildings are networked by the engine, not by CSQC, so client traces may not hit
// them. Each one in range gets an invisible stand-in ("rain_occluder", same model and position, read with
// getentity) that is only made solid while the rain traces run, so nothing else (camera, prediction) is
// affected by it.
//
// Client cvars:
//   tremor_rain           1 = rain on (default), 0 = no rain drawn or heard on this client
//   tremor_rain_density   drop count multiplier (default 1, 0 .. 2). Lower it on slow machines.
//   tremor_rain_volume    rain sound volume multiplier (default 1, 0 .. 1)
//   tremor_rain_fog       1 = rain thickens the fog and greys the screen a little (default), 0 = off
//

#define RAIN_CELL 128               // cell size, units
#define RAIN_RADIUS 5               // cells on each side of the camera's cell
#define RAIN_GRID 11                // RAIN_RADIUS * 2 + 1
#define RAIN_CELLS 121              // RAIN_GRID * RAIN_GRID

#define RAIN_SPEED 1000             // fall speed, units / s. haze.cfg tremor_rain_* "die" = fall / RAIN_SPEED
#define RAIN_FALL_SHORT 400         // tremor_rain_400 (die 0.4)
#define RAIN_FALL_MID 700           // tremor_rain_700 (die 0.7)
#define RAIN_FALL_LONG 1100         // tremor_rain_1100 (die 1.1). tremor_rain_splashdrop lives longer than this.
#define RAIN_ABOVE 300              // drops start at least this far above the camera
#define RAIN_ROOF_SKIP 160          // a cell whose rain lands higher than this above the camera gets no drops

#define RAIN_TRACE_UP 2048          // cell traces start this far above the camera ...
#define RAIN_TRACE_DOWN 1536        // ... and look for a surface down to this far below it
#define RAIN_RETRACE_Z 512          // trace a cell again when the camera has moved this far up or down
#define RAIN_TRACES_PER_FRAME 16

#define RAIN_DROPS 60               // drops per cell per second at intensity 1, density 1
#define RAIN_LOD_NEAR 384           // full drop count up to here, then down to RAIN_LOD_MIN at RAIN_LOD_FAR
#define RAIN_LOD_FAR 704            // RAIN_CELL * RAIN_RADIUS + RAIN_CELL / 2
#define RAIN_LOD_MIN 0.4
#define RAIN_SPLASH_DIST 512        // splashes / ripples only in cells this close
#define RAIN_SPLASH_FRACTION 0.1    // share of the drops that collide and splash
#define RAIN_RIPPLE_FRACTION 0.15   // ripples per drop on water

#define RAIN_FADE_TIME 20           // seconds for the rain to go from nothing to full (and back)
#define RAIN_SNAP_TIME 5            // just after joining: take the server's intensity straight away
#define RAIN_WIND_MIN 30            // drift of the drops, units / s, picked at random for each shower
#define RAIN_WIND_MAX 90
#define RAIN_SCAN_PER_FRAME 128     // engine entity numbers checked per frame when looking for buildings ...
#define RAIN_SCAN_FIRST 4096        // ... and during the first pass after a map load (no rain until it's done)

#define RAIN_STORM_DROPS 0.5        // extra drops in a full thunderstorm (x1.5)
#define RAIN_STORM_WIND 1.0         // extra drift in a full thunderstorm (x2)

// Snow (2026-12-25): in Frostfall and above the snow line it snows instead of raining, a little all the time
// and more during a shower. Same cells as the rain, so caves and houses stay dry.
#define SNOW_X 9400                 // Frostfall starts here (east of it) ...
#define SNOW_Y 10300                // ... and north of here. Matches the snow painted on the terrain.
#define SNOW_BLEND 1400             // distance over which rain turns into snow
#define SNOW_LINE 2900              // anywhere (but the desert) above this height
#define SNOW_FLAKES 9               // flakes per cell per second at full snowfall, density 1
#define SNOW_CALM 0.4               // share of that when there is no shower
#define SNOW_SPEED 75               // fall speed, units / s
float snow_here;            // 0..1, how much of the weather at the camera is snow
float snow_acc[RAIN_CELLS];
float snow_fx, snow_fx_night;

float storm_level;          // thunderstorm strength 0..1, eased in cl_storm.qc (compiled after this file)

#define RAIN_SOUND "ambience/rain.wav"
#define RAIN_SND_CHANNEL 12
#define RAIN_SND_VOLUME 0.7         // at intensity 1, in the open
#define RAIN_SND_INDOOR 0.35        // share of the volume left with a roof overhead

#define RAIN_FOG_ADD 0.02           // extra fog density at intensity 1
#define RAIN_TINT '0.30 0.33 0.38'  // screen tint at intensity 1 (an overcast look) ...
#define RAIN_TINT_ALPHA 0.12        // ... and its alpha

// What the rain lands on in a cell
#define RAIN_CELL_BLOCKED 0         // nothing: the top of the trace is inside something (mountain)
#define RAIN_CELL_GROUND 1          // the world (terrain): splashes
#define RAIN_CELL_SURFACE 2         // a building, or the bottom of a lake (no splashes there)
#define RAIN_CELL_WATER 3           // a water surface: ripples
#define RAIN_CELL_DEEP 4            // no surface within RAIN_TRACE_DOWN: drops end mid-air, far below

var float autocvar_tremor_rain = 1;          // "var" so these stay cvars, not constants
var float autocvar_tremor_rain_density = 1;
var float autocvar_tremor_rain_volume = 1;
var float autocvar_tremor_rain_fog = 1;

float weather_level;        // current rain intensity 0..1
float weather_exposure;     // 0..1, how open to the sky the camera is (smoothed)
float weather_snap_until;
float weather_wind_set;
vector weather_wind;

// effect numbers
float rain_fx[6];           // 0..2 day 400 / 700 / 1100, 3..5 the same at night
float rain_fx_splashdrop;
float rain_fx_splashdrop_night;
float rain_fx_ripple;

// cell cache, indexed by Rain_Slot (world cell coordinates wrapped into the grid)
float rain_have[RAIN_CELLS];    // TRUE once traced
float rain_cx[RAIN_CELLS];      // the cell it was traced for
float rain_cy[RAIN_CELLS];
float rain_tz[RAIN_CELLS];      // camera height it was traced from
float rain_gen[RAIN_CELLS];     // rain_cache_gen it was traced in
float rain_state[RAIN_CELLS];   // RAIN_CELL_*
float rain_catch[RAIN_CELLS];   // height of the surface the rain lands on
float rain_acc[RAIN_CELLS];     // fractional drops carried to the next frame
float rain_acc2[RAIN_CELLS];    // same for splash drops / ripples
float rain_cache_gen;           // bumped when buildings appear / move / go: every cell is traced again

// cell offsets from the camera's cell, nearest first
float rain_ordx[RAIN_CELLS];
float rain_ordy[RAIN_CELLS];
float rain_order_ready;

entity rain_tracer;         // passed to traceline: its hitcontentsmaski makes the traces stop on water
entity rain_snd_ent;
var float rain_snd_vol = -1; // volume last given to the rain sound, -1 = not playing
float rain_snd_kick;        // next time sound() is issued again (NOREPLACE: restarts it only if it stopped)
float rain_snd_precached; // rain loop queued with the loader (first audible rain)
float rain_snd_seq;         // tremor_snd_restart_seq last seen

// building stand-ins
.float rain_srcnum;         // engine entity number it copies
.float rain_srcmodel;       // its modelindex
.float rain_sweep;          // last sweep that saw it
float rain_scan_next;
float rain_sweep_id;
float rain_sweeps_done;     // full passes since the map loaded

//
// Grid helpers
//

float(float c) Rain_Wrap =
{
	return c - RAIN_GRID * floor(c / RAIN_GRID);
};

float(float cx, float cy) Rain_Slot =
{
	return Rain_Wrap(cx) + RAIN_GRID * Rain_Wrap(cy);
};

// The slot holds a trace for this cell (it may be a little stale, it's still the right cell)
float(float slot, float cx, float cy) Rain_CellReady =
{
	return (rain_have[slot] && rain_cx[slot] == cx && rain_cy[slot] == cy);
};

// Cell offsets sorted by distance, so traces and the 3x3 exposure check start with the nearest cells
void() Rain_InitOrder =
{
	float i, j, n, x, y, d, dj;

	n = 0;
	for (j = -RAIN_RADIUS; j <= RAIN_RADIUS; j++)
	{
		for (i = -RAIN_RADIUS; i <= RAIN_RADIUS; i++)
		{
			rain_ordx[n] = i;
			rain_ordy[n] = j;
			n++;
		}
	}

	// insertion sort (121 entries, once)
	for (i = 1; i < RAIN_CELLS; i++)
	{
		x = rain_ordx[i];
		y = rain_ordy[i];
		d = x * x + y * y;
		j = i - 1;
		while (j >= 0)
		{
			dj = rain_ordx[j] * rain_ordx[j] + rain_ordy[j] * rain_ordy[j];
			if (dj <= d)
				break;
			rain_ordx[j + 1] = rain_ordx[j];
			rain_ordy[j + 1] = rain_ordy[j];
			j--;
		}
		rain_ordx[j + 1] = x;
		rain_ordy[j + 1] = y;
	}

	rain_order_ready = TRUE;
};

//
// Building stand-ins
//

// One full pass over the engine's entities is done: remove stand-ins whose building wasn't seen
void() Rain_EndSweep =
{
	entity e = find(world, classname, "rain_occluder");
	entity nx;

	while (e)
	{
		nx = find(e, classname, "rain_occluder");
		if (e.rain_sweep != rain_sweep_id)
		{
			remove(e);
			rain_cache_gen++;
		}
		e = nx;
	}
};

// Looks at RAIN_SCAN_PER_FRAME engine entity numbers a frame, makes / updates a stand-in for each .bsp model
void() Rain_ScanOccluders =
{
	float maxents = getentity(0, GE_MAXENTS);
	float budget, steps, n, active, mi;
	string mdl;
	vector org, ang;
	entity m;

	if (maxents <= 1)
	{
		rain_sweeps_done = max(rain_sweeps_done, 1); // no engine entities to look at
		return;
	}

	budget = RAIN_SCAN_PER_FRAME;
	if (!rain_sweeps_done)
		budget = RAIN_SCAN_FIRST; // find the buildings quickly, the rain waits for it

	for (steps = 0; steps < budget; steps++)
	{
		if (rain_scan_next < 1 || rain_scan_next >= maxents)
		{
			if (rain_scan_next >= 1)
			{
				Rain_EndSweep();
				rain_sweeps_done++;
			}
			rain_sweep_id++;
			rain_scan_next = 1; // 0 is the world
		}

		n = rain_scan_next;
		rain_scan_next = n + 1;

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
			continue; // a door / platform inside a building ("*1:bsps/house.bsp"), not a roof

		org = getentity(n, GE_ORIGIN);
		ang = getentity(n, GE_ANGLES);

		m = findfloat(world, rain_srcnum, n);
		if (!m)
		{
			m = spawn();
			m.classname = "rain_occluder";
			m.rain_srcnum = n;
			m.solid = SOLID_NOT; // only solid during Rain_TraceCells
			m.drawmask = 0;      // never drawn
		}

		if (m.rain_srcmodel != mi || m.origin != org || m.angles != ang)
		{
			m.angles = ang;
			setmodel(m, mdl);
			setorigin(m, org);
			m.rain_srcmodel = mi;
			rain_cache_gen++; // cells around it may be wrong now
		}
		m.rain_sweep = rain_sweep_id;
	}
};

void(float on) Rain_OccludersSolid =
{
	entity e;
	for (e = world; (e = find(e, classname, "rain_occluder")); )
	{
		if (on)
			e.solid = SOLID_BSP;
		else
			e.solid = SOLID_NOT;
		setorigin(e, e.origin); // relink with the new solid type
	}
};

//
// Cell traces
//

void(float slot, float cx, float cy, float camz) Rain_TraceCell =
{
	vector top = [(cx + 0.5) * RAIN_CELL, (cy + 0.5) * RAIN_CELL, camz + RAIN_TRACE_UP];
	float pc;

	traceline(top, top - [0, 0, RAIN_TRACE_UP + RAIN_TRACE_DOWN], MOVE_NOMONSTERS, rain_tracer);

	rain_have[slot] = TRUE;
	rain_cx[slot] = cx;
	rain_cy[slot] = cy;
	rain_tz[slot] = camz;
	rain_gen[slot] = rain_cache_gen;
	rain_catch[slot] = trace_endpos_z;

	if (trace_startsolid)
	{
		rain_state[slot] = RAIN_CELL_BLOCKED;
		return;
	}
	if (trace_fraction >= 1)
	{
		rain_state[slot] = RAIN_CELL_DEEP;
		return;
	}

	pc = pointcontents(trace_endpos - '0 0 2');
	if (pc == CONTENT_WATER || pc == CONTENT_SLIME || pc == CONTENT_LAVA)
	{
		rain_state[slot] = RAIN_CELL_WATER; // stopped on the surface
		return;
	}

	pc = pointcontents(trace_endpos + '0 0 4');
	if (pc == CONTENT_WATER || pc == CONTENT_SLIME || pc == CONTENT_LAVA)
		rain_state[slot] = RAIN_CELL_SURFACE; // went through the water to the bottom: drops end there, no splashes
	else if (trace_ent != world)
		rain_state[slot] = RAIN_CELL_SURFACE; // a building: engine particle collision wouldn't see it
	else
		rain_state[slot] = RAIN_CELL_GROUND;
};

// Traces the cells that need it, nearest first: missing cells, then stale ones
void(float camcx, float camcy, float camz) Rain_TraceCells =
{
	float k, pass, cx, cy, slot, traces, linked, fresh;

	traces = 0;
	linked = FALSE;

	for (pass = 0; pass < 2; pass++)
	{
		for (k = 0; k < RAIN_CELLS; k++)
		{
			if (traces >= RAIN_TRACES_PER_FRAME)
				break;

			cx = camcx + rain_ordx[k];
			cy = camcy + rain_ordy[k];
			slot = Rain_Slot(cx, cy);

			if (pass == 0)
			{
				if (Rain_CellReady(slot, cx, cy))
					continue;
			}
			else
			{
				fresh = (rain_gen[slot] == rain_cache_gen && fabs(rain_tz[slot] - camz) <= RAIN_RETRACE_Z);
				if (fresh)
					continue;
			}

			if (!linked)
			{
				Rain_OccludersSolid(TRUE);
				linked = TRUE;
			}
			Rain_TraceCell(slot, cx, cy, camz);
			traces++;
		}
	}

	if (linked)
		Rain_OccludersSolid(FALSE);
};

//
// Sound
//

void(float vol) Rain_Sound =
{
	// snd_restart killed the loop; re-kick now instead of up to 2 s later
	if (autocvar_tremor_snd_restart_seq != rain_snd_seq)
	{
		rain_snd_seq = autocvar_tremor_snd_restart_seq;
		rain_snd_kick = 0;
	}

	if (vol <= 0.005)
	{
		if (rain_snd_vol >= 0)
		{
			soundupdate(rain_snd_ent, RAIN_SND_CHANNEL, "", -1, ATTN_NONE, 100, 0, 0); // stop
			rain_snd_vol = -1;
		}
		return;
	}

	if (!rain_snd_precached)
	{
		rain_snd_precached = TRUE;
		precache_sound(RAIN_SOUND);
	}

	if (rain_snd_vol < 0 || cltime >= rain_snd_kick)
	{
		// NOREPLACE: does nothing while it's still playing, restarts it if something stopped it
		sound(rain_snd_ent, RAIN_SND_CHANNEL, RAIN_SOUND, vol, ATTN_NONE, 100, SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE | SOUNDFLAG_NOREPLACE, 0);
		if (rain_snd_vol < 0)
			rain_snd_vol = vol;
		rain_snd_kick = cltime + 2;
	}

	if (fabs(vol - rain_snd_vol) > 0.01)
	{
		soundupdate(rain_snd_ent, RAIN_SND_CHANNEL, "", vol, ATTN_NONE, 100, SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE, 0);
		rain_snd_vol = vol;
	}
};

//
// Fog / screen tint, used by Player_DayNightHandler (cl_player.qc)
//

float(float base) Weather_FogDensity =
{
	if (autocvar_tremor_rain <= 0 || autocvar_tremor_rain_fog <= 0)
		return base;
	return base + weather_level * RAIN_FOG_ADD;
};

void(vector scrsz) Weather_DrawOverlay =
{
	if (weather_level <= 0 || autocvar_tremor_rain <= 0 || autocvar_tremor_rain_fog <= 0)
		return;
	drawfill('0 0 0', scrsz, RAIN_TINT, RAIN_TINT_ALPHA * weather_level);
};

// 0..1: is this a place where it snows
float(vector org) Weather_SnowAt =
{
	float a, b;
	if (substring(world.model, -3, 3) != "hmp")
		return 0;
	a = bound(0, min(org_x - SNOW_X, org_y - SNOW_Y) / SNOW_BLEND + 0.5, 1);
	a = max(a, bound(0, min(org_x - 3300, org_y - 22000) / SNOW_BLEND + 0.5, 1)); // the northern peaks, west of Frostfall proper
	b = bound(0, (org_z - SNOW_LINE) / 500 + 0.5, 1);
	if (org_x < -8000)
	{
		if (org_y < 6000)
			b = 0; // the Sunscar mesas stay dry
	}
	return max(a, b);
};

//
// Setup, from CSQC_WorldLoaded
//

void() Weather_Init =
{
	float k;

	snow_fx = particleeffectnum("tremor_snow");
	snow_fx_night = particleeffectnum("tremor_snow_night");
	snow_here = 0;

	rain_fx[0] = particleeffectnum("tremor_rain_400");
	rain_fx[1] = particleeffectnum("tremor_rain_700");
	rain_fx[2] = particleeffectnum("tremor_rain_1100");
	rain_fx[3] = particleeffectnum("tremor_rain_night_400");
	rain_fx[4] = particleeffectnum("tremor_rain_night_700");
	rain_fx[5] = particleeffectnum("tremor_rain_night_1100");
	rain_fx_splashdrop = particleeffectnum("tremor_rain_splashdrop");
	rain_fx_splashdrop_night = particleeffectnum("tremor_rain_splashdrop_night");
	rain_fx_ripple = particleeffectnum("tremor_rain_ripple");

	// Load-time (2026-12-23): the rain loop (1.1MB) is queued on the
	// first audible rain (Rain_Sound), not every world load.

	if (!rain_tracer)
		rain_tracer = spawn();
	else if (wasfreed(rain_tracer))
		rain_tracer = spawn();
	rain_tracer.classname = "rain_tracer";
	rain_tracer.hitcontentsmaski = CONTENTBITS_POINTSOLID | CONTENTBIT_WATER | CONTENTBIT_SLIME | CONTENTBIT_LAVA;

	if (!rain_snd_ent)
		rain_snd_ent = spawn();
	else if (wasfreed(rain_snd_ent))
		rain_snd_ent = spawn();
	rain_snd_ent.classname = "rain_sound";
	rain_snd_vol = -1; // a map change stops every sound

	if (!rain_order_ready)
		Rain_InitOrder();

	for (k = 0; k < RAIN_CELLS; k++)
	{
		rain_have[k] = FALSE;
		rain_acc[k] = 0;
		rain_acc2[k] = 0;
	}
	rain_cache_gen++;
	rain_scan_next = 0;
	rain_sweeps_done = 0;

	weather_level = 0;
	weather_exposure = 1;
	weather_wind_set = FALSE;
	weather_snap_until = cltime + RAIN_SNAP_TIME;
};

//
// Every frame, from CSQC_UpdateView once the camera is final (just before renderscene)
//

void() Weather_Update =
{
	float target, ft, k, cx, cy, slot, st, catchz, d, dot, lod, need, fall, v, n, rate, night, cull_yaw;
	float camcx, camcy, open, known, w, vol, wa, ws;
	vector cam, ang, ctr, org, vel, wind;

	if (autocvar_tremor_rain <= 0 || !rain_order_ready)
	{
		weather_level = 0;
		Rain_Sound(0);
		return;
	}

	target = bound(0, getstatf(STAT_WEATHER), 1);
	ft = bound(0, frametime, 0.1); // no burst of drops after a hitch

	if (cltime < weather_snap_until)
		weather_level = target; // joined during a shower: it's already raining
	else if (weather_level < target)
		weather_level = min(target, weather_level + ft / RAIN_FADE_TIME);
	else if (weather_level > target)
		weather_level = max(target, weather_level - ft / RAIN_FADE_TIME);

	snow_here = Weather_SnowAt(getproperty(VF_ORIGIN));

	if (weather_level <= 0 && snow_here <= 0)
	{
		Rain_Sound(0);
		if (target <= 0)
		{
			weather_wind_set = FALSE; // the next shower gets a new wind
			return;
		}
	}

	// A new shower: pick its wind
	if (!weather_wind_set)
	{
		wa = random() * 2 * M_PI;
		ws = RAIN_WIND_MIN + (RAIN_WIND_MAX - RAIN_WIND_MIN) * random();
		weather_wind = [cos(wa) * ws, sin(wa) * ws, 0];
		weather_wind_set = TRUE;
	}

	Rain_ScanOccluders();
	if (!rain_sweeps_done)
		return; // until the buildings are known, it would rain inside them

	cam = getproperty(VF_ORIGIN);
	ang = getproperty(VF_ANGLES);
	camcx = floor(cam_x / RAIN_CELL);
	camcy = floor(cam_y / RAIN_CELL);

	Rain_TraceCells(camcx, camcy, cam_z);

	// How open the camera is to the sky: the 3x3 cells around it (the first 9 in rain_ord), its own cell
	// counting most. Covered = the rain lands above the camera there.
	open = 0;
	known = 0;
	for (k = 0; k < 9; k++)
	{
		cx = camcx + rain_ordx[k];
		cy = camcy + rain_ordy[k];
		slot = Rain_Slot(cx, cy);
		if (!Rain_CellReady(slot, cx, cy))
			continue;

		w = 1;
		if (k == 0)
			w = 4;
		known += w;
		if (rain_state[slot] != RAIN_CELL_BLOCKED)
		{
			if (rain_catch[slot] <= cam_z)
				open += w;
		}
	}
	if (known > 0)
		weather_exposure += (open / known - weather_exposure) * min(1, ft * 3);

	vol = weather_level * (RAIN_SND_INDOOR + (1 - RAIN_SND_INDOOR) * weather_exposure);
	vol = vol * (1 - 0.92 * snow_here); // snow falls quietly
	Rain_Sound(vol * RAIN_SND_VOLUME * bound(0, autocvar_tremor_rain_volume, 1));

	if (ft <= 0)
		return;
	if (weather_level <= 0 && snow_here <= 0)
		return; // nothing to spawn (fading in from 0, or paused)

	// Drops
	makevectors([0, ang_y, 0]);
	cull_yaw = (fabs(ang_x) < 50); // looking far up or down, rain all around can be on screen
	night = (timeofday == TIME_NIGHT);
	// a thunderstorm (cl_storm.qc) brings more drops and drives them sideways harder
	rate = RAIN_DROPS * weather_level * (1 - snow_here) * bound(0, autocvar_tremor_rain_density, 2) * ft * (1 + RAIN_STORM_DROPS * storm_level);
	wind = weather_wind * (1 + RAIN_STORM_WIND * storm_level);
	vel = wind - [0, 0, RAIN_SPEED];

	for (k = 0; k < RAIN_CELLS; k++)
	{
		cx = camcx + rain_ordx[k];
		cy = camcy + rain_ordy[k];
		slot = Rain_Slot(cx, cy);
		if (!Rain_CellReady(slot, cx, cy))
			continue; // not traced yet

		st = rain_state[slot];
		if (st == RAIN_CELL_BLOCKED)
			continue;
		catchz = rain_catch[slot];
		if (catchz > cam_z + RAIN_ROOF_SKIP)
			continue; // lands on a roof / slope above the camera: can't be seen falling, and keeps it dry inside

		ctr = [(cx + 0.5) * RAIN_CELL, (cy + 0.5) * RAIN_CELL, 0];
		d = vlen([ctr_x - cam_x, ctr_y - cam_y, 0]);

		if (cull_yaw && d > RAIN_CELL * 1.5)
		{
			dot = (ctr_x - cam_x) * v_forward_x + (ctr_y - cam_y) * v_forward_y;
			if (dot < d * -0.2)
				continue; // more than ~100 degrees off the view direction
		}

		lod = 1;
		if (d > RAIN_LOD_NEAR)
			lod = max(RAIN_LOD_MIN, 1 - (1 - RAIN_LOD_MIN) * (d - RAIN_LOD_NEAR) / (RAIN_LOD_FAR - RAIN_LOD_NEAR));

		if (snow_here > 0)
		{
			snow_acc[slot] += SNOW_FLAKES * snow_here * (SNOW_CALM + (1 - SNOW_CALM) * weather_level) * bound(0, autocvar_tremor_rain_density, 2) * lod * ft;
			n = floor(snow_acc[slot]);
			if (n > 0)
			{
				snow_acc[slot] -= n;
				// anywhere from just over the ground to well above the camera; the ground hides them when they land
				org = [ctr_x, ctr_y, max(catchz + 130, cam_z + 40 + crandom() * 170)];
				pointparticles(night ? snow_fx_night : snow_fx, org, wind * 0.6 - [0, 0, SNOW_SPEED], n);
			}
		}
		if (rate <= 0)
			continue;

		// Shortest drop that still starts above the camera. It dies on the surface (catchz), or mid-air far
		// below for a deep drop (cliff edge).
		need = cam_z + RAIN_ABOVE - catchz;
		if (need <= RAIN_FALL_SHORT)
		{
			v = 0;
			fall = RAIN_FALL_SHORT;
		}
		else if (need <= RAIN_FALL_MID)
		{
			v = 1;
			fall = RAIN_FALL_MID;
		}
		else
		{
			v = 2;
			fall = RAIN_FALL_LONG;
		}

		// Spawned upwind, so the drops land in this cell
		org = [ctr_x - wind_x * fall / RAIN_SPEED, ctr_y - wind_y * fall / RAIN_SPEED, catchz + fall];
		if (need > fall)
			org_z = cam_z + RAIN_ABOVE;

		rain_acc[slot] += rate * lod;
		n = floor(rain_acc[slot]);
		if (n > 0)
		{
			rain_acc[slot] -= n;
			if (night)
				pointparticles(rain_fx[v + 3], org, vel, n);
			else
				pointparticles(rain_fx[v], org, vel, n);
		}

		if (d > RAIN_SPLASH_DIST)
			continue;

		if (st == RAIN_CELL_GROUND && need <= RAIN_FALL_LONG)
		{
			// a few colliding drops, they splash where they really land
			rain_acc2[slot] += rate * RAIN_SPLASH_FRACTION;
			n = floor(rain_acc2[slot]);
			if (n > 0)
			{
				rain_acc2[slot] -= n;
				if (night)
					pointparticles(rain_fx_splashdrop_night, org, vel, n);
				else
					pointparticles(rain_fx_splashdrop, org, vel, n);
			}
		}
		else if (st == RAIN_CELL_WATER)
		{
			rain_acc2[slot] += rate * RAIN_RIPPLE_FRACTION;
			n = floor(rain_acc2[slot]);
			if (n > 0)
			{
				rain_acc2[slot] -= n;
				pointparticles(rain_fx_ripple, [ctr_x, ctr_y, catchz + 1], '0 0 0', n);
			}
		}
	}
};
