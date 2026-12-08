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
//   sv_weather_clear_min    shortest dry spell, seconds (default 600 = 10 min)
//   sv_weather_clear_max    longest dry spell, seconds (default 1500 = 25 min)
//   sv_weather_rain_min     shortest rain spell, seconds (default 180 = 3 min)
//   sv_weather_rain_max     longest rain spell, seconds (default 480 = 8 min)
//
// Thunderstorms (2026-12-04): some rain spells are storms (sv_weather_storm_chance). The server sends the
// storm strength as a second global stat (STAT_STORM, sh_daynight.qc) and picks when and where lightning
// strikes: near each player now and then, more often as the storm builds. A strike is one small unreliable
// packet to everyone (CSQC_LIGHTNING: position, shape seed, bolt or cloud flash), so players standing
// together see the same bolt. Lightning is purely for show: nothing on the server is hit or damaged.
// Everything you see and hear is in cl_storm.qc.
//
//   sv_weather_force        also takes 1 .. 2: heavy rain plus a storm of strength (value - 1),
//                           so "sv_weather_force 2" is a full thunderstorm
//   sv_weather_storm_chance share of rain spells that turn into storms (default 0.3, 0 = never)
//   sv_lightning            1 = lightning during storms (default), 0 = none
//   sv_lightning_min / max  seconds between strikes around a player in a full / weak storm (default 6 / 22)
//

#define WEATHER_THINK 1            // seconds between checks of the schedule / cvars
#define WEATHER_SHIFT_MIN 60       // while raining, the intensity can change every 60 .. 150 s
#define WEATHER_SHIFT_MAX 150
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

float weather_storm_stat;    // STAT_STORM: target storm strength, 0 = no storm. Read by name by globalstat.
float weather_storm_end;     // a storm can blow over before the rain stops
float weather_storm_level;   // eased like the clients do it, sets how often lightning strikes
.float storm_next_strike;    // per player: when lightning strikes near them next

#define STORM_FADE_TIME 20         // same as RAIN_FADE_TIME in cl_weather.qc
#define LIGHTNING_START_LEVEL 0.2  // no strikes until the storm has built up this far
#define LIGHTNING_SHARE_DIST 2500  // a strike also counts for players this close to it
#define LIGHTNING_SEND_DIST 14000 // only players this close get the strike: the client ignores strikes
                                  // further away (BOLT_MAX_DIST, cl_storm.qc), so this changes nothing visible
#define LIGHTNING_SHEET_CHANCE 0.3 // share of strikes that only light up the clouds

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

void(float value) Weather_SetStorm =
{
	value = bound(0, value, 1);
	if (value == weather_storm_stat)
		return;

	if (value <= 0)
		print("Weather: storm over\n");
	else if (weather_storm_stat <= 0)
		print(strcat("Weather: thunderstorm, strength ", ftos(value), "\n"));

	weather_storm_stat = value;
};

// During a storm the rain stays steady or heavy
float() Weather_PickStormIntensity =
{
	if (random() < 0.6)
		return WEATHER_HEAVY;
	return WEATHER_STEADY;
};

void() Weather_StartRain =
{
	float spell = Weather_RainDuration();

	weather_raining = TRUE;
	weather_spell_end = time + spell;
	weather_next_shift = time + Weather_Range(WEATHER_SHIFT_MIN, WEATHER_SHIFT_MAX);

	if (random() < cvar("sv_weather_storm_chance"))
	{
		Weather_Set(Weather_PickStormIntensity());
		Weather_SetStorm(Weather_Range(0.7, 1));
		weather_storm_end = time + spell * Weather_Range(0.6, 0.9); // the thunder dies down first
	}
	else
	{
		Weather_Set(Weather_PickIntensity());
		Weather_SetStorm(0);
	}
};

void() Weather_StopRain =
{
	weather_raining = FALSE;
	weather_spell_end = time + Weather_ClearDuration();
	Weather_Set(0);
	Weather_SetStorm(0);
};

//
// Lightning
//

void(entity pl) Lightning_Strike =
{
	float kind, a, d, interval;
	vector org;
	entity p;

	kind = LIGHTNING_BOLT;
	if (random() < LIGHTNING_SHEET_CHANCE)
		kind = LIGHTNING_SHEET;

	a = random() * 2 * M_PI;
	if (kind == LIGHTNING_BOLT)
		d = 700 + 3800 * sqrt(random()); // mostly further away, now and then close
	else
		d = 2500 + 5000 * random();
	org = pl.origin + [cos(a) * d, sin(a) * d, 0];

	// One seed for every client: players standing together see the same bolt (cl_storm.qc)
	float seed = floor(random() * 256);
	interval = cvar("sv_lightning_min");

	// Only players close enough to see the strike get it. A broadcast used to send every strike
	// to every player on the server, however far away, and a strike per player per few seconds
	// during a storm scales with the square of the player count.
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin)
			continue;
		float dist = vlen([p.origin_x - org_x, p.origin_y - org_y, 0]);
		if (p != pl)
		{
			// players near it saw it too, they don't need their own straight away
			if (dist < LIGHTNING_SHARE_DIST)
				p.storm_next_strike = max(p.storm_next_strike, time + interval * 0.5);
		}
		if (dist > LIGHTNING_SEND_DIST)
			continue;
		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_LIGHTNING);
		WriteCoord(MSG_MULTICAST, org_x);
		WriteCoord(MSG_MULTICAST, org_y);
		WriteByte(MSG_MULTICAST, seed); // bolt shape, the same on every client
		WriteByte(MSG_MULTICAST, kind);
		multicast(org, MULTICAST_ONE); // unreliable: a lost flash doesn't matter
	}
};

// Seconds until the next strike near a player, shorter as the storm grows
float() Lightning_Interval =
{
	float lo = max(1, cvar("sv_lightning_min"));
	float hi = max(lo, cvar("sv_lightning_max"));
	float k = bound(0, (weather_storm_level - LIGHTNING_START_LEVEL) / (1 - LIGHTNING_START_LEVEL), 1);
	return (hi + (lo - hi) * k) * Weather_Range(0.6, 1.4);
};

void() Lightning_Think =
{
	entity p;

	// ease like the clients, so strikes start as the clouds darken and stop as they clear
	if (weather_storm_level < weather_storm_stat)
		weather_storm_level = min(weather_storm_stat, weather_storm_level + WEATHER_THINK / STORM_FADE_TIME);
	else if (weather_storm_level > weather_storm_stat)
		weather_storm_level = max(weather_storm_stat, weather_storm_level - WEATHER_THINK / STORM_FADE_TIME);

	if (weather_storm_level < LIGHTNING_START_LEVEL || !cvar("sv_lightning"))
	{
		for (p = world; (p = find(p, classname, "player")); )
			p.storm_next_strike = 0;
		return;
	}

	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin)
			continue;
		if (!p.storm_next_strike)
		{
			p.storm_next_strike = time + Lightning_Interval() * random(); // spread the first strikes out
			continue;
		}
		if (time < p.storm_next_strike)
			continue;

		p.storm_next_strike = time + Lightning_Interval();
		Lightning_Strike(p);
	}
};

void() Weather_Think =
{
	self.nextthink = time + WEATHER_THINK;

	Lightning_Think(); // uses last think's storm stat, a second late doesn't matter

	// Admin / event override
	float force = cvar("sv_weather_force");
	if (force >= 0)
	{
		weather_was_forced = TRUE;
		if (force > 1)
		{	// 1 .. 2: heavy rain and a storm
			Weather_Set(1);
			Weather_SetStorm(force - 1);
		}
		else
		{
			Weather_Set(force);
			Weather_SetStorm(0);
		}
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
			weather_storm_end = weather_spell_end; // a forced storm runs with its rain
		}
		else
			weather_spell_end = time + Weather_ClearDuration();
	}

	if (!cvar("sv_weather"))
	{
		if (weather_raining || weather_stat > 0 || weather_storm_stat > 0)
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

	// The storm blows over, the rain carries on a while
	if (weather_storm_stat > 0 && time >= weather_storm_end)
		Weather_SetStorm(0);

	// The rain gets heavier or lighter now and then
	if (weather_raining && time >= weather_next_shift)
	{
		weather_next_shift = time + Weather_Range(WEATHER_SHIFT_MIN, WEATHER_SHIFT_MAX);
		if (weather_storm_stat > 0)
			Weather_Set(Weather_PickStormIntensity());
		else
			Weather_Set(Weather_PickIntensity());
	}
};

// Called from worldspawn
void() Weather_Init =
{
	Cvar_EnsureDefault("sv_weather", "1"); // sv_main.qc
	Cvar_EnsureDefault("sv_weather_force", "-1"); // sv_main.qc
	Cvar_EnsureDefault("sv_weather_clear_min", "600"); // sv_main.qc
	Cvar_EnsureDefault("sv_weather_clear_max", "1500"); // sv_main.qc
	Cvar_EnsureDefault("sv_weather_rain_min", "180"); // sv_main.qc
	Cvar_EnsureDefault("sv_weather_rain_max", "480"); // sv_main.qc
	Cvar_EnsureDefault("sv_weather_storm_chance", "0.3"); // sv_main.qc
	Cvar_EnsureDefault("sv_lightning", "1"); // sv_main.qc
	Cvar_EnsureDefault("sv_lightning_min", "6"); // sv_main.qc
	Cvar_EnsureDefault("sv_lightning_max", "22"); // sv_main.qc

	weather_stat = 0;
	globalstat(STAT_WEATHER, EV_FLOAT, "weather_stat");
	weather_storm_stat = 0;
	weather_storm_level = 0;
	globalstat(STAT_STORM, EV_FLOAT, "weather_storm_stat");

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
