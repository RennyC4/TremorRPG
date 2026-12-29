//
// Wind for the tree leaves (glsl/tremor_foliage.glsl, scripts/tremor_foliage.shader) and the grass
// (glsl/tremor_grass.glsl): both shaders read the wind from the cvar tremor_wind "x y strength"
// (x y = the direction it blows towards) and sway harder the stronger it is. This sets it from the
// weather (cl_weather.qc, cl_storm.qc, and the server's dry-wind stat STAT_WIND):
//  - clear weather: a slight breeze from a fixed direction (WIND_CALM_DIR, strength WIND_CALM)
//  - during a shower the wind picks up with the rain (weather_level eases in and out over 20 s) and turns
//    to blow the same way the rain drifts (weather_wind, a new random direction and speed per shower).
//    Windier showers (faster drift) make the trees sway more.
//  - during a dry windy spell (wind_level, eased from STAT_WIND) it picks up again, blowing a new random
//    direction per spell, and turns that way when it isn't raining. Rain and dry wind add up, so a windy
//    shower sways the trees and grass more than either alone.
//  - a thunderstorm adds the most (cl_storm.qc storm_level): a windy thunderstorm is the strongest wind
//    there is, so the trees and grass sway hardest then.
// Strength and direction are eased, and the cvar is only written when it has moved enough to see,
// at most 10 times a second. It's a uniform in the shader, so changing it is free (no recompile).
//
// Wind sound (2026-12-08): a quiet looped wind sound (ambience/wind.wav) follows wind_level, muffled
// indoors like the rain (weather_exposure, cl_weather.qc). Kept low on purpose (WIND_SND_VOLUME);
// tremor_wind_volume turns it down or off on this client.
//
// tremor_wind_speed (how fast the leaves move) is deliberately never changed here: the shader multiplies
// the time by it, so changing it while running would make every leaf jump.
//
// set tremor_wind_auto 0 to stop this touching tremor_wind and set it by hand. The wind sound still
// follows the server's wind then: it is about the weather, not the cvar.
//

var float autocvar_tremor_wind_auto = 1;
var float autocvar_tremor_wind_volume = 1; // wind sound volume multiplier (default 1, 0 .. 1)

#define WIND_CALM 0.25              // strength in clear weather (the value chosen in game)
#define WIND_CALM_DIR '0.8 0.6 0'   // direction it blows towards in clear weather
#define WIND_RAIN_ADD_MIN 0.2       // extra strength at full rain, for the gentlest shower wind ...
#define WIND_RAIN_ADD_MAX 0.55      // ... and for the strongest (RAIN_WIND_MIN .. RAIN_WIND_MAX in cl_weather.qc)
#define WIND_DRY_ADD 0.75           // extra strength at full dry wind (STAT_WIND = 1) ...
#define WIND_DRY_GUST 0.1           // ... give or take this much in gusts
#define WIND_STORM_ADD 0.35         // extra strength in a full thunderstorm (cl_storm.qc storm_level) ...
#define WIND_STORM_GUST 0.15        // ... give or take this much in gusts
#define WIND_FADE_TIME 20           // seconds for the dry wind to build up and die down (same as the rain)
#define WIND_SNAP_TIME 5            // just after joining: take the server's wind straight away
#define WIND_EASE_STRENGTH 2.0      // seconds to get half way to a new strength
#define WIND_EASE_DIR 4.0           // seconds to get half way to a new direction

#define WIND_SOUND "ambience/wind.wav"
#define WIND_SND_CHANNEL 13        // the rain uses 12
#define WIND_SND_VOLUME 0.243       // at full dry wind, in the open: deliberately quiet, so it never annoys
                                      // (was 0.18, raised 35% on 2026-12-08)
#define WIND_SND_INDOOR 0.35        // share of the volume left with a roof overhead (same as the rain)

vector wind_dir;            // current (eased) direction, unit length, z = 0
float wind_str;             // current (eased) strength
vector wind_dir_w;          // last values written to the cvar
float wind_str_w;
float wind_snap;            // jump straight to the targets (map load)
float wind_next_write;

float wind_level;           // current dry-wind strength 0..1, eased towards STAT_WIND
float wind_snap_until;
vector wind_dry;            // dry-wind direction this spell, unit length, z = 0
float wind_dry_set;         // a direction has been picked for this spell
entity wind_snd_ent;
var float wind_snd_vol = -1; // volume last given to the wind sound, -1 = not playing
float wind_snd_kick;        // next time sound() is issued again (NOREPLACE: restarts it only if it stopped)
float wind_snd_seq;
float wind_snd_precached; // wind loop queued with the loader (first audible wind)         // tremor_snd_restart_seq last seen

void() Wind_Init =
{
	// The shader registers this too, whichever runs first wins with the same default.
	registercvar("tremor_wind", "0.8 0.6 0.25");
	registercvar("tremor_wind_auto", "1");

	// Load-time (2026-12-23): the wind loop (1.1MB) is queued on the
	// first audible wind (Wind_Sound), not every world load.

	if (!wind_snd_ent)
		wind_snd_ent = spawn();
	else if (wasfreed(wind_snd_ent))
		wind_snd_ent = spawn();
	wind_snd_ent.classname = "wind_sound";
	wind_snd_vol = -1; // a map change stops every sound

	wind_level = 0;
	wind_dry_set = FALSE;
	wind_snap_until = cltime + WIND_SNAP_TIME;

	wind_snap = TRUE;
	wind_next_write = 0;
};

//
// Sound: same shape as Rain_Sound (cl_weather.qc), its own channel and volume tracking.
//

void(float vol) Wind_Sound =
{
	// snd_restart killed the loop; re-kick now instead of up to 2 s later
	if (autocvar_tremor_snd_restart_seq != wind_snd_seq)
	{
		wind_snd_seq = autocvar_tremor_snd_restart_seq;
		wind_snd_kick = 0;
	}

	if (vol <= 0.005)
	{
		if (wind_snd_vol >= 0)
		{
			soundupdate(wind_snd_ent, WIND_SND_CHANNEL, "", -1, ATTN_NONE, 100, 0, 0); // stop
			wind_snd_vol = -1;
		}
		return;
	}

	if (!wind_snd_precached)
	{
		wind_snd_precached = TRUE;
		precache_sound(WIND_SOUND);
	}

	if (wind_snd_vol < 0 || cltime >= wind_snd_kick)
	{
		// NOREPLACE: does nothing while it's still playing, restarts it if something stopped it
		sound(wind_snd_ent, WIND_SND_CHANNEL, WIND_SOUND, vol, ATTN_NONE, 100, SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE | SOUNDFLAG_NOREPLACE, 0);
		if (wind_snd_vol < 0)
			wind_snd_vol = vol;
		wind_snd_kick = cltime + 2;
	}

	if (fabs(vol - wind_snd_vol) > 0.01)
	{
		soundupdate(wind_snd_ent, WIND_SND_CHANNEL, "", vol, ATTN_NONE, 100, SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE, 0);
		wind_snd_vol = vol;
	}
};

// Every frame, from CSQC_UpdateView (after Weather_Update, which sets weather_level and weather_wind)
void() Wind_Update =
{
	vector dir, d;
	float str, rain, gust, k, len, target, ft, vol, wa;

	// Dry wind (2026-12-08): ease towards the server's target like the rain does, pick a new
	// direction when a windy spell starts, and run the wind sound. This is before the
	// tremor_wind_auto check, so the sound follows the weather even when the cvar is hand-set.
	target = bound(0, getstatf(STAT_WIND), 1);
	ft = bound(0, frametime, 0.1);

	if (cltime < wind_snap_until)
		wind_level = target; // joined during a windy spell: it's already blowing
	else if (wind_level < target)
		wind_level = min(target, wind_level + ft / WIND_FADE_TIME);
	else if (wind_level > target)
		wind_level = max(target, wind_level - ft / WIND_FADE_TIME);

	if (wind_level <= 0)
	{
		Wind_Sound(0);
		if (target <= 0)
			wind_dry_set = FALSE; // the next windy spell gets a new direction
	}
	else
	{
		// A new windy spell: pick its direction
		if (!wind_dry_set)
		{
			wa = random() * 2 * M_PI;
			wind_dry = [cos(wa), sin(wa), 0];
			wind_dry_set = TRUE;
		}

		vol = wind_level * (WIND_SND_INDOOR + (1 - WIND_SND_INDOOR) * weather_exposure);
		Wind_Sound(vol * WIND_SND_VOLUME * bound(0, autocvar_tremor_wind_volume, 1));
	}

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

	// dry wind steers the trees when it isn't raining; the rain steers when it is, so the
	// trees never bend one way while the rain slants another
	if (wind_level > 0 && wind_dry_set)
	{
		d = wind_dry;
		d = dir + (d - dir) * (wind_level * (1 - rain));
		if (vlen(d) > 0.001)
			dir = normalize(d);
	}

	// dry wind: stronger on its own, and it adds to the rain and storm wind, so a windy
	// thunderstorm is the strongest wind there is (with its own slow gust wobble)
	if (wind_level > 0)
		str = str + wind_level * (WIND_DRY_ADD + WIND_DRY_GUST * sin(cltime * 0.53) * sin(cltime * 0.19 + 2));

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

	cvar_set("tremor_sway_time", sprintf("%.3f", cltime)); // the sway runs on this PC's clock: the server's arrives in steps on a bad line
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
