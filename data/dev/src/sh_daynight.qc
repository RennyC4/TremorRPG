//
// Day / night clock (2026-12-04): shared between SSQC and CSQC
//
// The server keeps one continuous game clock (sv_main.qc, daynight_think). It doesn't send the time over and
// over: it sends where the clock was at a given server time and how fast it runs, as three global stats.
// Every client then works out the exact hour itself, every frame:
//
//     hour = STAT_DAYCLOCK_BASE + (time - STAT_DAYCLOCK_T0) * STAT_DAYCLOCK_RATE      (wrapped to 0..24)
//
// The stats only change when the clock is set by hand or its speed changes, so this costs nothing per frame
// and everyone sees the same time. Lighting, fog, sky, water and the HUD clock all follow that hour smoothly
// (cl_daynight.qc) instead of jumping between four states.
//
// The four old states (TIME_DAWN / DAY / DUSK / NIGHT) still exist for the code that only needs to know
// "is it night": DN_Phase gives the one that dominates at an hour.
//

#define STAT_DAYCLOCK_BASE 115  // game hour (0 .. 24) at server time STAT_DAYCLOCK_T0
#define STAT_DAYCLOCK_T0 116    // server time the base was taken at
#define STAT_DAYCLOCK_RATE 117  // game hours per real second, 0 = clock stopped
#define STAT_STORM 118          // target thunderstorm strength 0 .. 1 (sv_weather.qc), clients ease towards it

#define CSQC_LIGHTNING 28       // lightning strike: coord x, coord y, byte seed, byte kind (sv_weather.qc -> cl_storm.qc)
#define LIGHTNING_BOLT 0        // a bolt down to the ground
#define LIGHTNING_SHEET 1       // a flash inside the clouds, no bolt

// Same values as TIME_DAWN / DAY / DUSK / NIGHT (sv_defs.qc, cl_player.qc)
#define DN_DAWN 0
#define DN_DAY 1
#define DN_DUSK 2
#define DN_NIGHT 3

// The day, in game hours. Between two keys the look blends with a smoothstep.
#define DN_NIGHT_END 4.5        // full night until here
#define DN_DAWN_PEAK 5.75       // dawn colours strongest
#define DN_DAY_START 7.25       // full day from here
#define DN_DAY_END 17.5         // full day until here
#define DN_DUSK_PEAK 18.75      // sunset colours strongest
#define DN_NIGHT_START 20.25    // full night from here

// The skyboxes can't be blended (changing r_skybox rebuilds the sky shader), so they are swapped once each
// way while the screen is at its darkest and the sky is mostly fogged. Both are cached up front by
// cl_daynight.qc (DayNight_PrecacheSky), so the swap doesn't load any textures mid-game.
#define DN_SKY_NIGHT_FROM 19.75 // night skybox from here ...
#define DN_SKY_NIGHT_TO 4.75    // ... until here

#define DN_DEFAULT_LENGTH 1200  // real seconds per game day (sv_daynight_length), 1 game hour = 50 s
#define DN_DEFAULT_START 8      // hour the clock starts at on a fresh server (sv_daynight_clock)

// blend weights for the hour last given to DN_Weights, they add up to 1
float dn_w_dawn, dn_w_day, dn_w_dusk, dn_w_night;

float(float h) DN_WrapHour =
{
	return h - 24 * floor(h / 24);
};

float(float f) DN_Smooth =
{
	f = bound(0, f, 1);
	return f * f * (3 - 2 * f);
};

void(float h) DN_Weights =
{
	float s;

	h = DN_WrapHour(h);
	dn_w_dawn = 0;
	dn_w_day = 0;
	dn_w_dusk = 0;
	dn_w_night = 0;

	if (h < DN_NIGHT_END || h >= DN_NIGHT_START)
		dn_w_night = 1;
	else if (h < DN_DAWN_PEAK)
	{
		s = DN_Smooth((h - DN_NIGHT_END) / (DN_DAWN_PEAK - DN_NIGHT_END));
		dn_w_night = 1 - s;
		dn_w_dawn = s;
	}
	else if (h < DN_DAY_START)
	{
		s = DN_Smooth((h - DN_DAWN_PEAK) / (DN_DAY_START - DN_DAWN_PEAK));
		dn_w_dawn = 1 - s;
		dn_w_day = s;
	}
	else if (h < DN_DAY_END)
		dn_w_day = 1;
	else if (h < DN_DUSK_PEAK)
	{
		s = DN_Smooth((h - DN_DAY_END) / (DN_DUSK_PEAK - DN_DAY_END));
		dn_w_day = 1 - s;
		dn_w_dusk = s;
	}
	else
	{
		s = DN_Smooth((h - DN_DUSK_PEAK) / (DN_NIGHT_START - DN_DUSK_PEAK));
		dn_w_dusk = 1 - s;
		dn_w_night = s;
	}
};

// The state that dominates at this hour (DN_DAWN .. DN_NIGHT). Also sets dn_w_*.
float(float h) DN_Phase =
{
	float best = DN_DAY;
	float bw;

	DN_Weights(h);
	bw = dn_w_day;
	if (dn_w_night > bw)
	{
		best = DN_NIGHT;
		bw = dn_w_night;
	}
	if (dn_w_dawn > bw)
	{
		best = DN_DAWN;
		bw = dn_w_dawn;
	}
	if (dn_w_dusk > bw)
		best = DN_DUSK;
	return best;
};

// TRUE while the night skybox should be up
float(float h) DN_NightSky =
{
	h = DN_WrapHour(h);
	return (h >= DN_SKY_NIGHT_FROM || h < DN_SKY_NIGHT_TO);
};

// Blend four values (dawn, day, dusk, night) with the current weights
float(float dawn, float day, float dusk, float night) DN_Mix =
{
	return dawn * dn_w_dawn + day * dn_w_day + dusk * dn_w_dusk + night * dn_w_night;
};

vector(vector dawn, vector day, vector dusk, vector night) DN_MixV =
{
	return dawn * dn_w_dawn + day * dn_w_day + dusk * dn_w_dusk + night * dn_w_night;
};

// "7:05 PM"
string(float h) DN_ClockString =
{
	float mins, hr, mm, h12;
	string ampm, smm;

	mins = floor(DN_WrapHour(h) * 60 + 0.001);
	if (mins >= 1440)
		mins = 0;
	hr = floor(mins / 60);
	mm = mins - hr * 60;

	if (hr < 12)
		ampm = "AM";
	else
		ampm = "PM";

	h12 = hr - 12 * floor(hr / 12);
	if (h12 == 0)
		h12 = 12;

	if (mm < 10)
		smm = strcat("0", ftos(mm));
	else
		smm = ftos(mm);

	return strcat(ftos(h12), ":", smm, " ", ampm);
};
