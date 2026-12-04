//
// Wind for the tree leaves (glsl/tremor_foliage.glsl, scripts/tremor_foliage.shader)
//
// The leaf shader reads the wind from the cvar tremor_wind "x y strength" (x y = the direction it blows
// towards). This sets it from the rain (cl_weather.qc):
//  - clear weather: a slight breeze from a fixed direction (WIND_CALM_DIR, strength WIND_CALM)
//  - during a shower the wind picks up with the rain (weather_level eases in and out over 20 s) and turns
//    to blow the same way the rain drifts (weather_wind, a new random direction and speed per shower).
//    Windier showers (faster drift) make the trees sway more.
// Strength and direction are eased, and the cvar is only written when it has moved enough to see,
// at most 10 times a second. It's a uniform in the shader, so changing it is free (no recompile).
//
// tremor_wind_speed (how fast the leaves move) is deliberately never changed here: the shader multiplies
// the time by it, so changing it while running would make every leaf jump.
//
// set tremor_wind_auto 0 to stop this touching tremor_wind and set it by hand.
//

var float autocvar_tremor_wind_auto = 1;

#define WIND_CALM 0.25              // strength in clear weather (the value chosen in game)
#define WIND_CALM_DIR '0.8 0.6 0'   // direction it blows towards in clear weather
#define WIND_RAIN_ADD_MIN 0.2       // extra strength at full rain, for the gentlest shower wind ...
#define WIND_RAIN_ADD_MAX 0.55      // ... and for the strongest (RAIN_WIND_MIN .. RAIN_WIND_MAX in cl_weather.qc)
#define WIND_STORM_ADD 0.35         // extra strength in a full thunderstorm (cl_storm.qc storm_level) ...
#define WIND_STORM_GUST 0.15        // ... give or take this much in gusts
#define WIND_EASE_STRENGTH 2.0      // seconds to get half way to a new strength
#define WIND_EASE_DIR 4.0           // seconds to get half way to a new direction

vector wind_dir;            // current (eased) direction, unit length, z = 0
float wind_str;             // current (eased) strength
vector wind_dir_w;          // last values written to the cvar
float wind_str_w;
float wind_snap;            // jump straight to the targets (map load)
float wind_next_write;

void() Wind_Init =
{
	// The shader registers this too, whichever runs first wins with the same default.
	registercvar("tremor_wind", "0.8 0.6 0.25");
	registercvar("tremor_wind_auto", "1");

	wind_snap = TRUE;
	wind_next_write = 0;
};

// Every frame, from CSQC_UpdateView (after Weather_Update, which sets weather_level and weather_wind)
void() Wind_Update =
{
	vector dir, d;
	float str, rain, gust, k, len;

	if (autocvar_tremor_wind_auto <= 0)
	{
		wind_snap = TRUE; // when it's switched back on, take the targets straight away
		return;
	}

	dir = normalize(WIND_CALM_DIR);
	str = WIND_CALM;

	rain = bound(0, weather_level, 1);
	if (rain > 0 && weather_wind_set)
	{
		d = weather_wind;
		d_z = 0;
		len = vlen(d);
		if (len > 0.001)
		{
			// how windy this shower is, 0 .. 1
			gust = bound(0, (len - RAIN_WIND_MIN) / (RAIN_WIND_MAX - RAIN_WIND_MIN), 1);
			str = str + rain * (WIND_RAIN_ADD_MIN + (WIND_RAIN_ADD_MAX - WIND_RAIN_ADD_MIN) * gust);

			// turn towards the rain's drift as the rain builds up
			d = d * (1 / len);
			d = dir + (d - dir) * rain;
			if (vlen(d) > 0.001)
				dir = normalize(d);
		}
	}

	// thunderstorm: much stronger wind, with gusts (a slow wobble, eased below like everything else)
	if (storm_level > 0)
		str = str + storm_level * (WIND_STORM_ADD + WIND_STORM_GUST * sin(cltime * 0.7) * sin(cltime * 0.23 + 1));

	if (wind_snap || vlen(wind_dir) < 0.001)
	{
		wind_dir = dir;
		wind_str = str;
	}
	else
	{
		k = 1 - pow(0.5, bound(0, frametime, 0.25) / WIND_EASE_STRENGTH);
		wind_str = wind_str + (str - wind_str) * k;

		k = 1 - pow(0.5, bound(0, frametime, 0.25) / WIND_EASE_DIR);
		d = wind_dir + (dir - wind_dir) * k;
		if (vlen(d) > 0.001) // exactly opposite directions would pass through zero: keep the old one for a frame
			wind_dir = normalize(d);
	}

	if (!wind_snap && cltime < wind_next_write)
		return;
	wind_next_write = cltime + 0.1;

	if (wind_snap || fabs(wind_str - wind_str_w) > 0.005 || vlen(wind_dir - wind_dir_w) > 0.01)
	{
		cvar_set("tremor_wind", sprintf("%.3f %.3f %.3f", wind_dir_x, wind_dir_y, wind_str));
		wind_dir_w = wind_dir;
		wind_str_w = wind_str;
	}
	wind_snap = FALSE;
};
