//
// Day / night on the client (2026-12-04)
//
// The hour comes from the server's clock stats (sh_daynight.qc) and is worked out every frame, so it moves
// continuously. Everything follows it smoothly instead of jumping between dawn / day / dusk / night:
//
// - world brightness (r_shadow_realtime_world_lightmaps): a live cvar, written up to 20 times a second
//   when it has changed enough to see
// - fog density and colour: a full "fog d r g b" every FOG_INTERVAL. FTE blends every fog change over one
//   second by itself (CL_Fog_f / CL_BlendFog), so the chain of small steps is seamless
// - entity light (abslight of every world-lit CSQC entity), updated at most 10 times a second
// - the screen tint (night blue, dawn haze, sunset glow), drawn every frame
// - water (cl_water.qc) and rain (cl_weather.qc) use the same blend weights
//
// Rain and thunderstorms darken all of it a little more (weather_level, storm_level) and lightning flashes
// brighten it for a moment (storm_flash, cl_storm.qc).
//
// The skyboxes are cross-faded inside one shader (glsl/tremor_skybox.glsl, skybox_skyworld):
// r_skybox stays on the map's day sky (""), and tremor_sky_blend slides 0 .. 1 with the night weight
// (dn_w_night), mixing the day skyworld cubemap and the night env/nightsky cubemap. r_skyfog is no
// longer written: the shader blends the cvar (day) toward the darker night haze itself. Both
// cubemaps are loaded / queued during map load (DayNight_PrecacheSky), so nothing is loaded or
// rebuilt during play.
//
// Only the terrain overworld (.hmp) has day / night. Dungeons keep their own lighting.
//
// Town lamps (2026-12-25): baked light in a .bsp fades to 10% at night with everything else, which is why towns
// used to need many dynamic lights. A light entity in a .map can now be given "style" "20" (outdoor lamp: low by
// day, full from dusk) or "21" (indoors: always on). DayNight_Lamps raises those two lightstyles by as much as the
// world light drops, so they stay bright at night and cost nothing per frame. Compile the .bsp with light -bspxhdr,
// or the raised light clips. Only surfaces of .bsp models are lit: keep a shadowless set_dlight at the main lamps
// for the ground, players and NPCs. tremor_lamps scales both styles (1 = default).
//
// set tremor_daynight_auto 0 to stop this touching the fog / sky blend / lightmap cvars (for tuning by hand).
//
// Framerate cook 2026-12-23 (town draw costs): the entity-light findfloat loop and the fog
// command were already throttled, but the fog command was re-sent identical 4x/s all day and
// the entity-light loop ran for abslight steps under 1% of full scale. tremor_daynight_perf 1
// (default) skips a fog command that would be identical to the last one (re-asserted every 2 s
// in case something else touched the fog) and doubles the entity-light step to 6. Set it 0 for
// the exact old behaviour. Nothing here changes any value that reaches the screen by more than
// the fog command's own print precision.
//

var float autocvar_tremor_daynight_auto = 1;
var float autocvar_tremor_daynight_perf = 1; // 0 = pre-2026-12-23 fog/entity-light cadence

#define FOG_INTERVAL 0.25           // seconds between fog commands (each one blends over 1 s)
#define LIGHT_INTERVAL 0.05         // seconds between lightmap cvar writes
#define ENTLIGHT_INTERVAL 0.1       // seconds between entity light updates
#define SKY_CHECK_INTERVAL 1        // r_skybox is checked this often (other code / the console may change it)
#define SKY_BLEND_INTERVAL 0.05     // seconds between tremor_sky_blend writes
#define SKY_BLEND_STEP 0.002        // minimum change written to tremor_sky_blend (below what is visible)

string dn_skybox_day = "";

float dn_hour;              // current game hour 0 .. 24. In the Duskmarch it runs ahead into the night (cl_dusk.qc)
float dn_clock_hour;        // what the clock says, everywhere
float dn_clock_valid;       // the server's clock stats have arrived
float dn_abslight;          // abslight for world-lit entities right now
float dn_abslight_w;        // last value given to the entities
#define STYLE_LAMP_OUT 20           // lightstyle of baked outdoor lamps
#define STYLE_LAMP_IN 21            // and of baked indoor light
#define TOWN_ABSLIGHT 140           // least entity light inside a town (full night is 30 elsewhere)
#define TF_TOWNS 4                  // cl_townfolk.qc
float(float t) TF_TownDist;
#define LAMP_INTERVAL 0.25          // seconds between changes of them (each one rebuilds the lamp-lit lightmaps in view)
#define LAMP_STEP 0.06              // smallest relative change worth that
var float autocvar_tremor_lamps = 1;
float dn_lamp_out_w;                // last values given to the two styles
float dn_lamp_in_w;
float dn_next_lamp;
float dn_next_lamp_assert;          // the server's lightstyles arrive on connect and can reset ours: repeated every 2 s
var float dn_lightmaps_w = -1; // ("var": assigned at run time) last value written to r_shadow_realtime_world_lightmaps
var float dn_sky_blend_w = -1; // ("var": assigned at run time) last value written to tremor_sky_blend
float dn_sky_ready;         // 0 .. 1: night cubemap loaded, easing the blend in after a late load
float dn_next_fog;
float dn_next_light;
float dn_next_entlight;
float dn_next_skycheck;
float dn_next_skyblend;
float dn_fog_snap;          // send the fog straight away (map load)
var float dn_fog_dens_w = -1; // ("var": assigned at run time) last fog density sent (identical-command skip)
vector dn_fog_rgb_w;        // last fog colour sent
float dn_fog_next_assert;   // re-send the fog by this time even if unchanged
string dn_model_cached;     // world.model the cached dn_ishmp belongs to
float dn_ishmp;             // cached ".hmp" test for dn_model_cached
vector dn_tint_rgb;         // screen tint, drawn by DayNight_DrawOverlay
float dn_tint_alpha;
float dn_was_hmp;
float timeofday_received;   // TRUE once the time of day is known: new world-lit entities get lit straight away (cl_main.qc)

// The hour from the clock stats. Noon until they arrive.
float() DayNight_ClientHour =
{
	float base = getstatf(STAT_DAYCLOCK_BASE);
	float t0 = getstatf(STAT_DAYCLOCK_T0);
	float rate = getstatf(STAT_DAYCLOCK_RATE);

	if (!base && !t0 && !rate)
	{
		dn_clock_valid = FALSE;
		return 12;
	}
	dn_clock_valid = TRUE;
	return DN_WrapHour(base + (time - t0) * rate);
};

// Select the map's own sky during map load, while the loading screen is up. On the overworld that
// makes the engine set up forcedsky -> skybox_skyworld (scripts/tremor_sky.shader): its day cubemap
// (skyworld) loads synchronously and its env/nightsky map pass is queued for the worker thread, so
// neither cubemap is touched during play. r_keepimages 1 (default.cfg) keeps both in memory.
void() DayNight_PrecacheSky =
{
	if (cvar("tremor_daynight_auto") <= 0)
		return;
	if (substring(world.model, -3, 3) != "hmp")
		return; // dungeons use their own sky

	if (cvar_string("r_skybox") != dn_skybox_day)
		cvar_set("r_skybox", dn_skybox_day);
};

// From CSQC_WorldLoaded
// Baked lamps: see the comment at the top. lm is the world light (0.1 at night .. 1 by day)
void(float lm, float lampout, float lampin) DayNight_Lamps =
{
	if (lm < 0.05)
		lm = 0.05;
	lampout = lampout * autocvar_tremor_lamps / lm;
	lampin = lampin * autocvar_tremor_lamps / lm;

	if (cltime < dn_next_lamp)
		return;
	if (fabs(lampout - dn_lamp_out_w) > LAMP_STEP * dn_lamp_out_w || fabs(lampin - dn_lamp_in_w) > LAMP_STEP * dn_lamp_in_w)
	{
		dn_lamp_out_w = lampout;
		dn_lamp_in_w = lampin;
	}
	else if (cltime < dn_next_lamp_assert)
		return;
	dn_next_lamp = cltime + LAMP_INTERVAL;
	dn_next_lamp_assert = cltime + 2;
	lightstyle(STYLE_LAMP_OUT, sprintf("=%.3f", dn_lamp_out_w));
	lightstyle(STYLE_LAMP_IN, sprintf("=%.3f", dn_lamp_in_w));
};

void() DayNight_Init =
{
	registercvar("tremor_daynight_auto", "1");
	registercvar("tremor_daynight_perf", "1");
	registercvar("tremor_sky_blend", "0");
	registercvar("tremor_lamps", "1");
	dn_next_lamp = 0;
	dn_next_lamp_assert = 0;
	dn_fog_snap = TRUE;
	dn_fog_dens_w = -1;
	dn_fog_next_assert = 0;
	dn_next_fog = 0;
	dn_next_light = 0;
	dn_next_entlight = 0;
	dn_next_skycheck = 0;
	dn_next_skyblend = 0;
	dn_sky_blend_w = -1;
	dn_sky_ready = 0;
	dn_lightmaps_w = -1;
	dn_abslight_w = -1000;
	DayNight_PrecacheSky();
};

// Day / night lighting for one entity. CSQC abslight is the inverse of the server's value (255 - server).
void(entity c) DayNight_ApplyLight =
{
	c.drawflags |= 7;
	c.abslight = dn_abslight;
};

void() CSQC_DayNight_Update =
{
	// update entity lighting on world map client-side
	for (entity c = world;(c = findfloat(c, worldlight, TRUE));)
		DayNight_ApplyLight(c);
	dn_abslight_w = dn_abslight;
};

// Keep the map's own forcedsky ("" => skyworld, shader skybox_skyworld) selected. Changing r_skybox
// rebuilds the sky shader, so the day / night cross-fade happens inside that one shader instead.
void() DayNight_Sky =
{
	if (cvar_string("r_skybox") != dn_skybox_day)
		cvar_set("r_skybox", dn_skybox_day);
};

// Cross-fade weight for the skybox and water shaders: 0 full day, 1 full night, sliding through the
// dawn / dusk transition with dn_w_night. The night cubemap is loaded by the worker thread; until it
// is actually loaded hold the weight at the day sky and ease the gate open once it arrives, so a
// loading or failed cubemap never shows as black.
void() DayNight_SkyBlend =
{
	float want;

	if (dn_sky_ready < 1)
	{
		if (resourcestatus(RESTYPE_TEXTURE, 0, "env/nightsky") == RESSTATE_LOADED)
			dn_sky_ready = min(1, dn_sky_ready + bound(0, frametime, 0.25) / 0.75);
		else
			dn_sky_ready = 0;
	}
	if (cltime < dn_next_skyblend)
		return;

	want = dn_w_night * dn_sky_ready;
	if (want < 0.002)
		want = 0;
	else if (want > 0.998)
		want = 1;

	if (dn_sky_blend_w >= 0 && fabs(want - dn_sky_blend_w) < SKY_BLEND_STEP)
		return;
	dn_next_skyblend = cltime + SKY_BLEND_INTERVAL;
	dn_sky_blend_w = want;
	cvar_set("tremor_sky_blend", sprintf("%.3f", want));
};

//
// Every frame, from CSQC_UpdateView: after Storm_Update (storm_flash), before Weather / Water / Wind,
// which use timeofday and the blend weights.
//
void() DayNight_Update =
{
	float rain, storm, flash, lm, dens, grey, abl, ishmp;
	vector fogrgb, tint_pre;

	dn_clock_hour = DayNight_ClientHour();
	dn_hour = Dusk_Hour(dn_clock_hour, dusk_w);

	// ".hmp" test cached per map model instead of a substring every frame
	if (world.model != dn_model_cached)
	{
		dn_model_cached = world.model;
		dn_ishmp = (substring(world.model, -3, 3) == "hmp");
	}
	ishmp = dn_ishmp;
	if (!ishmp)
	{
		// dungeons: no day / night. Same as before: entities keep the light the old dawn default gave them.
		timeofday = TIME_DAWN;
		DN_Weights(12);
		dn_abslight = 254;
		if (dn_abslight_w != dn_abslight) // on arrival: entities made before the first update had light 0 and stayed black
			CSQC_DayNight_Update();
		dn_tint_alpha = 0;
		dn_was_hmp = FALSE;
		if (dn_lightmaps_w != 1)
		{	// entered at night, the world outside had left it at a tenth and the whole dungeon was that dark (2026-12-28). Once: the last fight turns it too
			dn_lightmaps_w = 1;
			cvar_set("r_shadow_realtime_world_lightmaps", "1");
		}
		DayNight_Lamps(1, 1, 1);
		return;
	}
	if (!dn_was_hmp)
	{
		dn_was_hmp = TRUE;
		dn_fog_snap = TRUE;
		dn_next_skycheck = 0;
	}

	timeofday = DN_Phase(dn_hour); // also sets dn_w_* for this frame
	if (dn_clock_valid)
		timeofday_received = TRUE;

	rain = 0;
	if (autocvar_tremor_rain > 0 && autocvar_tremor_rain_fog > 0)
		rain = bound(0, weather_level, 1);
	storm = bound(0, storm_level, 1);
	flash = storm_flash;

	// entity light: dawn 254, day 455, dusk 65, night 30 (the old four values, now blended)
	abl = DN_Mix(254, 455, 65, 30);
	abl = abl * (1 - 0.15 * rain - 0.25 * storm) + flash * 220;
	// lamplight in towns: people don't turn into silhouettes there at night. Fades out past the walls.
	if (localplayer && abl < TOWN_ABSLIGHT)
	{
		float town = 0;
		float ti;
		for (ti = 0; ti < TF_TOWNS; ti++)
			town = max(town, bound(0, (1900 - TF_TownDist(ti)) / 500, 1));
		abl = max(abl, TOWN_ABSLIGHT * town);
	}
	abl += 112 * dusk_w; // moonlight: always night there, so a little brighter than a night elsewhere
	dn_abslight = abl;
	// step 6 (~1.3% of the 455 full-day value, invisible) halves the findfloat
	// loop runs through dawn/dusk; steady day/night abl doesn't move at all
	float abl_step = 3;
	if (autocvar_tremor_daynight_perf > 0)
		abl_step = 6;
	if (fabs(dn_abslight - dn_abslight_w) >= abl_step && (cltime >= dn_next_entlight || flash > 0.01))
	{
		dn_next_entlight = cltime + ENTLIGHT_INTERVAL;
		CSQC_DayNight_Update();
	}

	// screen tint: none at day, a dawn haze, a sunset glow, a night blue (premultiplied blend)
	if (dn_w_day >= 1)
	{
		// full day: the mixes below give alpha 0 and rgb '1 1 1' exactly
		dn_tint_alpha = 0;
		dn_tint_rgb = '1 1 1';
	}
	else
	{
		tint_pre = DN_MixV('1 1 1' * 0.075, '0 0 0', '1 0.6 0.2' * 0.1, '0 0 1' * 0.1);
		dn_tint_alpha = DN_Mix(0.075, 0, 0.1, 0.1);
		if (dusk_w > 0)
		{	// silver and violet instead of plain blue: one sees more, and the lamps keep their colour
			tint_pre = tint_pre + ('0.020 0.017 0.042' - tint_pre) * dusk_w;
			dn_tint_alpha = dn_tint_alpha + (0.045 - dn_tint_alpha) * dusk_w;
		}
		if (dn_tint_alpha > 0.001)
			dn_tint_rgb = tint_pre * (1 / dn_tint_alpha);
		else
			dn_tint_rgb = '1 1 1';
	}

	if (autocvar_tremor_daynight_auto <= 0)
	{
		dn_fog_next_assert = 0; // hand-tuned fog while off: re-assert ours on return
		return;
	}

	// world brightness
	lm = DN_Mix(0.5, 1, 0.25, 0.1) + 0.42 * dusk_w * dusk_w;
	DayNight_Lamps(lm, DN_Mix(0.6, 0.35, 1.1, 1.3), DN_Mix(0.9, 1, 1, 1)); // from the light before rain and flashes
	lm = lm * (1 - 0.15 * rain - 0.3 * storm) + flash * 0.9;
	if (fabs(lm - dn_lightmaps_w) >= 0.004 && (cltime >= dn_next_light || flash > 0.01 || dn_lightmaps_w < 0))
	{
		dn_next_light = cltime + LIGHT_INTERVAL;
		cvar_set("r_shadow_realtime_world_lightmaps", sprintf("%.3f", lm));
		dn_lightmaps_w = lm;
	}

	// fog: thicker at dawn / dusk / night, coloured by the time of day, greyer and darker in rain and storms
	if (cltime >= dn_next_fog || dn_fog_snap)
	{
		float fog_snap = dn_fog_snap; // captured: a snap must send even if the values match the cache (e.g. back from a dungeon, whose fog is up)
		dn_next_fog = cltime + FOG_INTERVAL;
		dn_fog_snap = FALSE;

		dens = DN_Mix(0.035, 0.02, 0.035, 0.05);
		dens = Weather_FogDensity(dens) + Storm_FogAdd();

		fogrgb = DN_MixV('0.34 0.3 0.3', '0.3 0.3 0.3', '0.3 0.15 0', '0.01 0.012 0.025');
		if (dusk_w > 0)
		{	// the Duskmarch: violet air, thick in the wood, clear enough towards the castle to see it from far away
			float dkw = DN_Smooth((dusk_w - 0.3) / 0.6);
			vector dkc = '0.026 0.024 0.046' + '0.030 -0.006 -0.012' * dusk_near;
			fogrgb = fogrgb + (dkc - fogrgb) * dkw;
			dens = dens + (0.030 + 0.032 * Dusk_Wood(getproperty(VF_ORIGIN)) - 0.006 * dusk_near - dens) * dkw;
		}
		grey = (fogrgb_x + fogrgb_y + fogrgb_z) / 3;
		fogrgb = fogrgb + ([grey, grey, grey] - fogrgb) * (0.5 * max(rain, storm));
		fogrgb = fogrgb * (1 - 0.45 * storm);

		// Identical-command skip (tremor_daynight_perf): steady clear weather
		// recomputes the same fog every FOG_INTERVAL. Epsilons are under the
		// command's print precision; the 2 s re-assert bounds any staleness if
		// something else set the fog meanwhile. Weather/storm movement and
		// dawn/dusk drift exceed the epsilons and send as before.
		float fog_same = FALSE;
		if (autocvar_tremor_daynight_perf > 0 && !fog_snap && cltime < dn_fog_next_assert)
		{
			if (fabs(dens - dn_fog_dens_w) < 0.00002)
			{
				if (fabs(fogrgb_x - dn_fog_rgb_w_x) < 0.00008 && fabs(fogrgb_y - dn_fog_rgb_w_y) < 0.00008 && fabs(fogrgb_z - dn_fog_rgb_w_z) < 0.00008) // the Duskmarch's air is 0.02 bright: steps of 0.001 showed
					fog_same = TRUE;
			}
		}
		if (!fog_same)
		{
			localcmd(sprintf("fog %.5f %.5f %.5f %.5f\n", dens, fogrgb_x, fogrgb_y, fogrgb_z));
			dn_fog_dens_w = dens;
			dn_fog_rgb_w = fogrgb;
			dn_fog_next_assert = cltime + 2;
		}
	}

	if (cltime >= dn_next_skycheck)
	{
		dn_next_skycheck = cltime + SKY_CHECK_INTERVAL;
		DayNight_Sky();
	}
	DayNight_SkyBlend();
};

// The screen tint for the time of day (2D, from Player_DayNightHandler)
void(vector scrsz) DayNight_DrawOverlay =
{
	if (dn_tint_alpha > 0.002)
		drawfill('0 0', scrsz, dn_tint_rgb, dn_tint_alpha);
};
