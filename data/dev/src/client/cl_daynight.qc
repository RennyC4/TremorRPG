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
// The skyboxes can't be blended: changing r_skybox rebuilds the sky shader, and r_skyfog is a compile-time
// value in that shader. So the sky is swapped once each way (DN_SKY_NIGHT_FROM / TO), when the light is
// nearly gone and the fog colour (which the day sky is half blended with) is dark, and r_skyfog is set in
// the same frame so it's picked up by that one rebuild. Both skies are loaded and cached during map load
// (DayNight_PrecacheSky) so the swap itself doesn't have to load any textures.
//
// Only the terrain overworld (.hmp) has day / night. Dungeons keep their own lighting.
//
// set tremor_daynight_auto 0 to stop this touching the fog / sky / lightmap cvars (for tuning by hand).
//

var float autocvar_tremor_daynight_auto = 1;

#define FOG_INTERVAL 0.25           // seconds between fog commands (each one blends over 1 s)
#define LIGHT_INTERVAL 0.05         // seconds between lightmap cvar writes
#define ENTLIGHT_INTERVAL 0.1       // seconds between entity light updates
#define SKY_CHECK_INTERVAL 1        // r_skybox is checked this often (other code / the console may change it)

#define DN_SKYFOG_DAY 0.5           // r_skyfog with the day sky (as before)
#define DN_SKYFOG_NIGHT 0.12        // and the night sky: a little haze, the stars still show

string dn_skybox_day = "";
string dn_skybox_night = "night";

float dn_hour;              // current game hour 0 .. 24
float dn_clock_valid;       // the server's clock stats have arrived
float dn_abslight;          // abslight for world-lit entities right now
float dn_abslight_w;        // last value given to the entities
var float dn_lightmaps_w = -1; // ("var": assigned at run time) last value written to r_shadow_realtime_world_lightmaps
float dn_next_fog;
float dn_next_light;
float dn_next_entlight;
float dn_next_skycheck;
float dn_fog_snap;          // send the fog straight away (map load)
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

// Load and register both day / night skyboxes during map load, while the loading screen is up. Changing
// r_skybox sets the sky up synchronously in the engine, so without this the first swap at dawn / dusk
// would read and decode the other sky's textures (and build its shader) in the middle of play. r_keepimages 1
// (default.cfg) keeps both in memory until needed. Toggling and restoring happens in the same frame.
void() DayNight_PrecacheSky =
{
	string cur;

	if (cvar("tremor_daynight_auto") <= 0)
		return;
	if (substring(world.model, -3, 3) != "hmp")
		return; // dungeons use their own sky

	cur = cvar_string("r_skybox");
	cvar_set("r_skybox", dn_skybox_night);
	cvar_set("r_skybox", dn_skybox_day);
	if (cur != dn_skybox_day)
		cvar_set("r_skybox", cur);
};

// From CSQC_WorldLoaded
void() DayNight_Init =
{
	registercvar("tremor_daynight_auto", "1");
	dn_fog_snap = TRUE;
	dn_next_fog = 0;
	dn_next_light = 0;
	dn_next_entlight = 0;
	dn_next_skycheck = 0;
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

// The sky for this hour. r_skyfog first, so the recompile r_skybox causes picks it up.
void(float force) DayNight_Sky =
{
	string want;
	float skyfog;

	if (DN_NightSky(dn_hour))
	{
		want = dn_skybox_night;
		skyfog = DN_SKYFOG_NIGHT;
	}
	else
	{
		want = dn_skybox_day;
		skyfog = DN_SKYFOG_DAY;
	}

	if (cvar_string("r_skybox") != want)
	{
		if (cvar("r_skyfog") != skyfog)
			cvar_set("r_skyfog", ftos(skyfog));
		cvar_set("r_skybox", want);
	}
	else if (force && cvar("r_skyfog") != skyfog)
		cvar_set("r_skyfog", ftos(skyfog)); // only takes effect at the next recompile, harmless
};

//
// Every frame, from CSQC_UpdateView: after Storm_Update (storm_flash), before Weather / Water / Wind,
// which use timeofday and the blend weights.
//
void() DayNight_Update =
{
	float rain, storm, flash, lm, dens, grey, abl, ishmp;
	vector fogrgb, tint_pre;

	dn_hour = DayNight_ClientHour();

	ishmp = (substring(world.model, -3, 3) == "hmp");
	if (!ishmp)
	{
		// dungeons: no day / night. Same as before: entities keep the light the old dawn default gave them.
		timeofday = TIME_DAWN;
		DN_Weights(12);
		dn_abslight = 254;
		dn_tint_alpha = 0;
		dn_was_hmp = FALSE;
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
	dn_abslight = abl;
	if (fabs(dn_abslight - dn_abslight_w) >= 3 && (cltime >= dn_next_entlight || flash > 0.01))
	{
		dn_next_entlight = cltime + ENTLIGHT_INTERVAL;
		CSQC_DayNight_Update();
	}

	// screen tint: none at day, a dawn haze, a sunset glow, a night blue (premultiplied blend)
	tint_pre = DN_MixV('1 1 1' * 0.075, '0 0 0', '1 0.6 0.2' * 0.1, '0 0 1' * 0.1);
	dn_tint_alpha = DN_Mix(0.075, 0, 0.1, 0.1);
	if (dn_tint_alpha > 0.001)
		dn_tint_rgb = tint_pre * (1 / dn_tint_alpha);
	else
		dn_tint_rgb = '1 1 1';

	if (autocvar_tremor_daynight_auto <= 0)
		return;

	// world brightness
	lm = DN_Mix(0.5, 1, 0.25, 0.1);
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
		dn_next_fog = cltime + FOG_INTERVAL;
		dn_fog_snap = FALSE;

		dens = DN_Mix(0.035, 0.02, 0.035, 0.05);
		dens = Weather_FogDensity(dens) + Storm_FogAdd();

		fogrgb = DN_MixV('0.34 0.3 0.3', '0.3 0.3 0.3', '0.3 0.15 0', '0.01 0.012 0.025');
		grey = (fogrgb_x + fogrgb_y + fogrgb_z) / 3;
		fogrgb = fogrgb + ([grey, grey, grey] - fogrgb) * (0.5 * max(rain, storm));
		fogrgb = fogrgb * (1 - 0.45 * storm);

		localcmd(sprintf("fog %.4f %.3f %.3f %.3f\n", dens, fogrgb_x, fogrgb_y, fogrgb_z));
	}

	if (cltime >= dn_next_skycheck)
	{
		dn_next_skycheck = cltime + SKY_CHECK_INTERVAL;
		DayNight_Sky(FALSE);
	}
};

// The screen tint for the time of day (2D, from Player_DayNightHandler)
void(vector scrsz) DayNight_DrawOverlay =
{
	if (dn_tint_alpha > 0.002)
		drawfill('0 0', scrsz, dn_tint_rgb, dn_tint_alpha);
};
