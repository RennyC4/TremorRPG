//
// Weather (2026-12-03)
//
// The server only decides WHEN it rains and how hard. That is one number, the target rain intensity
// (0 = clear .. 1 = heavy), sent to every client as a global stat (STAT_WEATHER, enums.qc). Stats are
// delta-compressed by the engine and sent again to anyone who connects, so this costs a few bytes per
// change and players who join mid-storm see the rain straight away. Everything you see and hear (drops,
// splashes, sound, fog) is done client-side in cl_weather.qc.
//
// Like day / night, weather only runs on the terrain (.hmp) overworld. Dungeon maps keep the stat at 0.
//
// Server cvars:
//   sv_weather              1 = random weather (default), 0 = always clear
//   sv_weather_force        -1 = off (default). 0 = force clear, 0.01 .. 1 = force rain at that intensity.
//                           For testing / events: "sv_weather_force 1" starts heavy rain, "sv_weather_force -1"
//                           hands the weather back to the random schedule (the current rain or clear spell
//                           then runs for a fresh random duration).
//   sv_weather_clear_min    shortest dry spell, seconds (default 1200 = 20 min)
//   sv_weather_clear_max    longest dry spell, seconds (default 3600 = 60 min)
//   sv_weather_rain_min     shortest rain spell, seconds (default 240 = 4 min)
//   sv_weather_rain_max     longest rain spell, seconds (default 720 = 12 min)
//

#define WEATHER_THINK 1            // seconds between checks of the schedule / cvars
#define WEATHER_SHIFT_MIN 90       // while raining, the intensity can change every 90 .. 240 s
#define WEATHER_SHIFT_MAX 240
#define WEATHER_FIRST_MIN 60       // first rain after a map start: 60 s .. sv_weather_clear_max

#define WEATHER_LIGHT 0.35
#define WEATHER_STEADY 0.65
#define WEATHER_HEAVY 1

float weather_stat;          // STAT_WEATHER: target rain intensity, 0 = clear. Read by name by globalstat.
float weather_raining;       // TRUE during a rain spell of the random schedule
float weather_spell_end;     // when the current rain / dry spell ends
float weather_next_shift;    // when the rain intensity may change next
float weather_was_forced;    // sv_weather_force was in use at the last think
entity weather_ent;

// Random number in [lo, hi]. Swaps the bounds if a cvar was set the wrong way round.
float(float lo, float hi) Weather_Range =
{
	if (hi < lo)
	{
		float t = lo;
		lo = hi;
		hi = t;
	}
	return lo + (hi - lo) * min(random(), 1);
};

float() Weather_ClearDuration =
{
	return max(30, Weather_Range(cvar("sv_weather_clear_min"), cvar("sv_weather_clear_max")));
};

float() Weather_RainDuration =
{
	return max(30, Weather_Range(cvar("sv_weather_rain_min"), cvar("sv_weather_rain_max")));
};

// Light rain is the most common, heavy rain the rarest
float() Weather_PickIntensity =
{
	float r = random();
	if (r < 0.45)
		return WEATHER_LIGHT;
	if (r < 0.85)
		return WEATHER_STEADY;
	return WEATHER_HEAVY;
};

void(float value) Weather_Set =
{
	value = bound(0, value, 1);
	if (value == weather_stat)
		return;

	if (value <= 0)
		print("Weather: clear\n");
	else if (weather_stat <= 0)
		print(strcat("Weather: rain starts, intensity ", ftos(value), "\n"));
	else
		print(strcat("Weather: rain intensity ", ftos(value), "\n"));

	weather_stat = value;
};

void() Weather_StartRain =
{
	weather_raining = TRUE;
	weather_spell_end = time + Weather_RainDuration();
	weather_next_shift = time + Weather_Range(WEATHER_SHIFT_MIN, WEATHER_SHIFT_MAX);
	Weather_Set(Weather_PickIntensity());
};

void() Weather_StopRain =
{
	weather_raining = FALSE;
	weather_spell_end = time + Weather_ClearDuration();
	Weather_Set(0);
};

void() Weather_Think =
{
	self.nextthink = time + WEATHER_THINK;

	// Admin / event override
	float force = cvar("sv_weather_force");
	if (force >= 0)
	{
		weather_was_forced = TRUE;
		Weather_Set(force);
		return;
	}

	if (weather_was_forced)
	{
		// Back to the random schedule: carry on from whatever was forced, for a fresh random duration
		weather_was_forced = FALSE;
		weather_raining = (weather_stat > 0);
		if (weather_raining)
		{
			weather_spell_end = time + Weather_RainDuration();
			weather_next_shift = time + Weather_Range(WEATHER_SHIFT_MIN, WEATHER_SHIFT_MAX);
		}
		else
			weather_spell_end = time + Weather_ClearDuration();
	}

	if (!cvar("sv_weather"))
	{
		if (weather_raining || weather_stat > 0)
			Weather_StopRain();
		weather_spell_end = time + Weather_ClearDuration(); // when it's switched back on, wait a full dry spell
		return;
	}

	if (time >= weather_spell_end)
	{
		if (weather_raining)
			Weather_StopRain();
		else
			Weather_StartRain();
		return;
	}

	// The rain gets heavier or lighter now and then
	if (weather_raining && time >= weather_next_shift)
	{
		weather_next_shift = time + Weather_Range(WEATHER_SHIFT_MIN, WEATHER_SHIFT_MAX);
		Weather_Set(Weather_PickIntensity());
	}
};

// Called from worldspawn
void() Weather_Init =
{
	registercvar("sv_weather", "1");
	registercvar("sv_weather_force", "-1");
	registercvar("sv_weather_clear_min", "1200");
	registercvar("sv_weather_clear_max", "3600");
	registercvar("sv_weather_rain_min", "240");
	registercvar("sv_weather_rain_max", "720");

	weather_stat = 0;
	globalstat(STAT_WEATHER, EV_FLOAT, "weather_stat");

	if (substring(world.model, -3, 3) != "hmp") // overworld only, like day / night
		return;
	if (weather_ent) // only once
		return;

	weather_raining = FALSE;
	weather_spell_end = time + Weather_Range(WEATHER_FIRST_MIN, max(WEATHER_FIRST_MIN, cvar("sv_weather_clear_max")));

	weather_ent = spawn();
	weather_ent.classname = "weather";
	weather_ent.think = Weather_Think;
	weather_ent.nextthink = time + 1;
};
