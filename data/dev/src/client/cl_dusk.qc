//
// The Duskmarch on the client (2026-12-28): its night, sky, mist, storm over the castle and sounds.
//
// Everything follows from where the camera is (sh_dusk.qc: Dusk_At, Dusk_Near), nothing is sent over the network:
//   - dusk_w    0 .. 1 how far the night has closed in. DayNight_Update runs its hour through Dusk_Hour with it, so light, fog, lamps, people, lanterns
//               and the water all go to night by themselves on the way through the pass, whatever the time is in the rest of the world.
//   - dusk_near 0 .. 1 how near the castle is: bigger and redder moon, tighter clouds, more lightning, thicker air.
// Both ease over a couple of seconds, so a teleport or a respawn doesn't snap.
//   - The sky: glsl/tremor_skybox.glsl (dusksky). The moon always stands behind the castle; close by it stays where it is, so that you can walk round.
//   - The mist: glsl/tremor_mist.glsl on models/mist_field.iqm. Not drawn at all outside the Duskmarch.
//   - The storm: a flash every now and then, bolts on the castle's towers, through the bolts and thunder of cl_storm.qc.
//   - Sounds: one bed (wind, forest) and single cries now and then, by place.
// Cvars: tremor_mist 1 (0 = none, up to 1.5), tremor_dusk_flash 1 (0 = no lightning there; tremor_lightning_flash also counts).
//

var float autocvar_tremor_mist = 1;
var float autocvar_tremor_dusk_flash = 1;

float dusk_w, dusk_near;        // eased, see above
float dusk_snap;                // take them straight over (map load)
float dusk_next_write;
float dusk_next_flash;
float dusk_next_cry;
float dusk_drift;               // clouds
float dusk_sky_w;               // last value given to tremor_sky_dusk
vector dusk_mist_o;             // how far the mist has drifted
vector dusk_moon;               // where its moon stands
entity dusk_mist_ent;
float dusk_mist_ready;
entity dusk_far_ent;
float dusk_far_ready;
float dusk_far_next;
string dusk_bed;                // the sound bed that plays now
var float dusk_bed_v = -1;      // and how loud, -1 = nothing plays
float dusk_bed_kick;
entity dusk_snd_ent;

#define DUSK_MIST_MODEL "models/mist_field.iqm"
#define DUSK_FAR_MODEL "models/dusk_far.iqm"
#define DUSK_MIST_GRID 64       // the disc moves in these steps, so its vertices don't slide over the ground
#define DUSK_CHAN 1             // sound channel of the bed on dusk_snd_ent
#define DUSK_BED_VOL 0.4

void() Dusk_Init =
{
	registercvar("tremor_mist", "1");
	registercvar("tremor_dusk_flash", "1");
	registercvar("tremor_mist_a", "0");
	registercvar("tremor_mist_rgb", "0.2 0.2 0.26");
	registercvar("tremor_mist_move", "0 0 0");
	registercvar("tremor_far_look", "1 0.3 0");
	registercvar("tremor_sky_dusk", "0");
	registercvar("tremor_sky_moon", "0 0 1");
	registercvar("tremor_sky_dusk2", "0 0 0");
	cvar_set("tremor_sky_dusk", "0");
	dusk_sky_w = 0;
	dusk_snap = TRUE;
	dusk_w = 0;
	dusk_near = 0;
	dusk_next_write = 0;
	dusk_next_flash = 0;
	dusk_next_cry = 0;
	dusk_bed = "";
	dusk_bed_v = -1;
	dusk_bed_kick = 0;
	if (!dusk_snd_ent || wasfreed(dusk_snd_ent))
		dusk_snd_ent = spawn();
	dusk_moon = '0.8 0.4 0.4';
};

// The Weeping Wood: thick air under the dead trees
float(vector o) Dusk_Wood = { vector d = o - '35800 8800 0'; d_z = 0; return 1 - Dusk_Smooth(3800, 6600, vlen(d)); };
// The Red Mere: 1 over the lake. The water there is red (glsl/tremor_water.glsl has the same place)
float(vector o) Dusk_Mere = { return 1 - Dusk_Smooth(1.0, 1.9, vlen([(o_x - 50500) / 2250, (o_y - 6500) / 1560, 0])); };

//
// Every frame, from CSQC_UpdateView: after Storm_Update, before DayNight_Update (which asks for the weights)
//
void() Dusk_Update =
{
	float w, n, k, ft, a;
	vector cam, d;

	if (substring(world.model, -3, 3) != "hmp")
	{
		dusk_w = 0;
		dusk_near = 0;
		dusk_snap = TRUE;
		return;
	}
	cam = getproperty(VF_ORIGIN);
	w = Dusk_At(cam);
	n = Dusk_Near(cam);
	ft = bound(0, frametime, 0.25);
	if (dusk_snap)
	{
		dusk_snap = FALSE;
		dusk_w = w;
		dusk_near = n;
	}
	else
	{
		k = 1 - pow(0.5, ft / 1.2);
		dusk_w = dusk_w + (w - dusk_w) * k;
		dusk_near = dusk_near + (n - dusk_near) * k;
		if (fabs(dusk_w - w) < 0.001)
			dusk_w = w;
	}
	if (dusk_w <= 0)
	{
		if (dusk_sky_w > 0)
		{
			dusk_sky_w = 0;
			cvar_set("tremor_sky_dusk", "0");
		}
		return;
	}

	// the moon behind the castle, a hand's width over its roofs. Near the mountain it stops where it is seen from the gate
	d = DUSK_CASTLE + '0 0 2300' - cam;
	a = vectoyaw(d);
	k = Dusk_Smooth(4600, 9500, vlen([d_x, d_y, 0]));
	a = DUSK_CASTLE_YAW + (anglemod(a - DUSK_CASTLE_YAW + 180) - 180) * k;
	float p = atan2(d_z, max(1, vlen([d_x, d_y, 0]))) * (180 / M_PI);
	p = bound(13, p + 3, 34) * k + 25 * (1 - k);
	a = a * (M_PI / 180);
	p = p * (M_PI / 180);
	dusk_moon = [cos(a) * cos(p), sin(a) * cos(p), sin(p)];

	dusk_drift += ft * (0.010 + 0.022 * dusk_near);
	if (dusk_drift > 400)
		dusk_drift -= 400;
	dusk_mist_o_x += ft * 17;
	dusk_mist_o_y += ft * 9;
	if (dusk_mist_o_x > 150280) // 289 cells of 520 units: the noise repeats there
		dusk_mist_o_x -= 150280;
	if (dusk_mist_o_y > 150280)
		dusk_mist_o_y -= 150280;

	// lightning: far flashes in the Duskmarch, bolts on the towers from nearby
	if (cltime >= dusk_next_flash)
	{
		if (dusk_next_flash > 0 && dusk_w > 0.85 && autocvar_tremor_dusk_flash > 0)
		{
			a = random() * 6.2832;
			if (dusk_near > 0.12 && random() < 0.35 + 0.4 * dusk_near)
				Storm_Strike(d_x + cam_x + cos(a) * 900, d_y + cam_y + sin(a) * 900, floor(random() * 255), LIGHTNING_BOLT);
			else
				Storm_Strike(cam_x + cos(a) * 6500, cam_y + sin(a) * 6500, floor(random() * 255), LIGHTNING_SHEET);
		}
		dusk_next_flash = cltime + (34 - 22 * dusk_near) * (0.45 + random() * 1.1);
	}

	if (cltime < dusk_next_write && storm_flash <= 0.01)
		return;
	dusk_next_write = cltime + 0.05;
	k = DN_Smooth((dusk_w - 0.35) / 0.5);
	if (fabs(k - dusk_sky_w) > 0.002 || (k >= 1 && dusk_sky_w < 1))
	{
		dusk_sky_w = k;
		cvar_set("tremor_sky_dusk", sprintf("%.3f", k));
	}
	cvar_set("tremor_sky_moon", sprintf("%.4f %.4f %.4f", dusk_moon_x, dusk_moon_y, dusk_moon_z));
	cvar_set("tremor_sky_dusk2", sprintf("%.3f %.3f %.4f", dusk_near, bound(0, storm_flash, 1.2), dusk_drift));
};

// How thick the mist lies at a place, 0 .. 1.2
float(vector o) Dusk_MistAt =
{
	float w = Dusk_At(o);
	w = Dusk_Smooth(0.25, 0.9, w) * 0.42;
	w = max(w, 0.95 * Dusk_Wood(o));
	w = max(w, 0.85 * Dusk_Mere(o));
	vector d = o - '40000 20000 0'; // the Field of Stakes
	d_z = 0;
	w = max(w, 0.7 * (1 - Dusk_Smooth(3000, 5600, vlen(d))));
	if (o_z > 900) // high up on the cliff it lies far below
		w = w * (1 - 0.75 * Dusk_Smooth(900, 1900, o_z));
	return w;
};

//
// The castle on its mountain from far away, over the trees and against the moon, long before it is inside the draw distance. One model (dev/tools/dusk/make_far.py)
// that is drawn at nine tenths of the draw distance and just as much smaller, so it looks exactly as big as the real thing would. A hair behind its true place:
// where the real one is drawn too, that one hides it.
//
void(vector cam) Dusk_Far =
{
	float dd, d, a, k;
	vector v;

	if (dusk_w <= 0.35)
		return;
	if (!dusk_far_ready)
	{
		precache_model(DUSK_FAR_MODEL);
		dusk_far_ready = TRUE;
	}
	if (!dusk_far_ent || wasfreed(dusk_far_ent))
	{
		dusk_far_ent = spawn();
		setmodel(dusk_far_ent, DUSK_FAR_MODEL);
		dusk_far_ent.classname = "dusk_far";
		dusk_far_ent.drawmask = 0;
		dusk_far_ent.renderflags = RF_NOSHADOW;
		dusk_far_ent.solid = SOLID_NOT;
	}
	dd = DrawDistance();
	if (dd <= 0)
		dd = 16384;
	v = DUSK_CASTLE - cam;
	d = vlen([v_x, v_y, 0]);
	a = Dusk_Smooth(dd * 0.62, dd * 0.78, d) * Dusk_Smooth(0.35, 0.8, dusk_w);
	if (a <= 0.01)
		return;
	k = min(1, dd * 0.86 / vlen(v)) * 1.012;
	v_z = -cam_z; // its origin lies at height 0
	dusk_far_ent.origin = cam + v * k;
	dusk_far_ent.scale = k;
	if (cltime >= dusk_far_next)
	{
		dusk_far_next = cltime + 0.1;
		cvar_set("tremor_far_look", sprintf("%.2f %.2f 0", a, 0.16 + 0.44 * Dusk_Smooth(5000, 26000, d) + 0.2 * Dusk_Wood(cam)));
	}
	addentity(dusk_far_ent);
};

float dusk_mist_a;
float dusk_mist_next;
void(vector cam) Dusk_Draw =
{
	float a, k;
	vector c;

	Dusk_Far(cam);
	if (dusk_w <= 0.2 || autocvar_tremor_mist <= 0) // (nested: this project compiles with && / || not short-circuiting)
	{
		dusk_mist_a = 0;
		return;
	}
	if (!dusk_mist_ready)
	{
		precache_model(DUSK_MIST_MODEL);
		dusk_mist_ready = TRUE;
	}
	if (!dusk_mist_ent || wasfreed(dusk_mist_ent))
	{
		dusk_mist_ent = spawn();
		setmodel(dusk_mist_ent, DUSK_MIST_MODEL);
		dusk_mist_ent.classname = "mist_field";
		dusk_mist_ent.drawmask = 0; // only drawn here
		dusk_mist_ent.renderflags = RF_NOSHADOW;
		dusk_mist_ent.solid = SOLID_NOT;
	}
	a = Dusk_MistAt(cam) * bound(0, autocvar_tremor_mist, 1.5);
	k = 1 - pow(0.5, bound(0, frametime, 0.25) / 1.5);
	dusk_mist_a = dusk_mist_a + (a - dusk_mist_a) * k;
	if (dusk_mist_a < 0.01)
		return;
	if (cltime >= dusk_mist_next || storm_flash > 0.01)
	{
		dusk_mist_next = cltime + 0.03;
		c = '0.115 0.125 0.185';
		c = c + ('0.19 0.055 0.06' - c) * (0.75 * Dusk_Mere(cam));
		c = c + ('0.15 0.10 0.13' - c) * (0.5 * dusk_near);
		cvar_set("tremor_mist_a", sprintf("%.3f", dusk_mist_a));
		cvar_set("tremor_mist_rgb", sprintf("%.3f %.3f %.3f", c_x, c_y, c_z));
		cvar_set("tremor_mist_move", sprintf("%.1f %.1f %.3f", dusk_mist_o_x, dusk_mist_o_y, bound(0, storm_flash, 1)));
	}
	dusk_mist_ent.origin_x = floor(cam_x / DUSK_MIST_GRID) * DUSK_MIST_GRID;
	dusk_mist_ent.origin_y = floor(cam_y / DUSK_MIST_GRID) * DUSK_MIST_GRID;
	dusk_mist_ent.origin_z = 0;
	addentity(dusk_mist_ent);
};

//
// Sounds: a bed that follows the place, and single cries round the player. From CSQC_UpdateView, a few times a second.
//
float dusk_snd_next;
void() Dusk_Sounds =
{
	string bed;
	vector o, p;
	float a, r;

	if (cltime < dusk_snd_next)
		return;
	dusk_snd_next = cltime + 0.1;
	if (!localplayer)
		return;

	bed = "";
	o = vPlayerOrigin;
	if (dusk_w > 0.45)
	{
		if (Dusk_Wood(o) > 0.35)
			bed = "dusk/forest_night.wav";
		else if (dusk_near > 0.55 || o_z > 900)
			bed = "dusk/wind_cliff.wav";
		else
			bed = "dusk/wind_ruin.wav";
	}
	// fade the old one out, then the new one in (looped sounds the way cl_weather.qc does it)
	if (bed != dusk_bed)
	{
		if (dusk_bed_v > 0)
			dusk_bed_v = max(0, dusk_bed_v - 0.02);
		if (dusk_bed_v <= 0.005)
		{
			if (dusk_bed_v >= 0)
				soundupdate(dusk_snd_ent, DUSK_CHAN, "", -1, ATTN_NONE, 100, 0, 0); // stop
			dusk_bed_v = -1;
			dusk_bed = bed;
			dusk_bed_kick = 0;
			if (bed != "")
				precache_sound(bed);
		}
	}
	else if (bed != "" && dusk_bed_v < DUSK_BED_VOL)
		dusk_bed_v = min(DUSK_BED_VOL, max(dusk_bed_v, 0) + 0.012);
	if (dusk_bed != "" && dusk_bed_v >= 0)
	{
		if (cltime >= dusk_bed_kick)
		{
			dusk_bed_kick = cltime + 2;
			sound(dusk_snd_ent, DUSK_CHAN, dusk_bed, max(0.01, dusk_bed_v), ATTN_NONE, 100, SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE | SOUNDFLAG_NOREPLACE, 0);
		}
		soundupdate(dusk_snd_ent, DUSK_CHAN, "", max(0.01, dusk_bed_v), ATTN_NONE, 100, SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE, 0);
	}
	if (dusk_w < 0.8 || cltime < dusk_next_cry)
		return;
	if (dusk_next_cry > 0)
	{
		a = random() * 6.2832;
		p = o + [cos(a), sin(a), 0.25] * (900 + random() * 900);
		r = random();
		if (dusk_near > 0.5)
		{
			if (r < 0.34)
				pointsound(DUSK_CASTLE + '0 0 1200', "dusk/organ_ghost.wav", 1, 0.12);
			else if (r < 0.62)
				pointsound(p + '0 0 300', "dusk/bats_flock.wav", 0.8, 0.6);
			else
				pointsound(p, sprintf("dusk/wolf_howl%g.wav", 1 + floor(random() * 2.99)), 0.7, 0.35);
		}
		else if (r < 0.45)
			pointsound(p, sprintf("dusk/wolf_howl%g.wav", 1 + floor(random() * 2.99)), 0.75, 0.35);
		else if (r < 0.65)
			pointsound('45100 7600 700', "dusk/bells_far.wav", 1, 0.12);
		else if (r < 0.85)
			pointsound(p + '0 0 260', "dusk/bats_flock.wav", 0.7, 0.6);
		else
			pointsound(p, sprintf("dusk/bridge_creak%g.wav", 1 + floor(random() * 2.99)), 0.6, 0.6);
	}
	dusk_next_cry = cltime + 26 + random() * 50;
};

//
// Music: the server only knows "explore", "town", "dungeon" and "fight". Here they turn into the Duskmarch's own pieces, by place
//
#define DUSK_MUSIC_LAND 31
#define DUSK_MUSIC_CLIFF 32
#define DUSK_MUSIC_HARROW 33
#define DUSK_MUSIC_CASTLE 34
#define DUSK_MUSIC_FIGHT 35

string(float pool, float index) Dusk_MusicTrack =
{
	if (pool == DUSK_MUSIC_LAND)
		return "music/dusk/1.ogg";
	if (pool == DUSK_MUSIC_CLIFF)
		return "music/dusk/2.ogg";
	if (pool == DUSK_MUSIC_HARROW)
		return "music/harrow/1.ogg";
	if (pool == DUSK_MUSIC_CASTLE)
		return index ? "music/castle/2.ogg" : "music/castle/1.ogg";
	return "music/castle/3.ogg";
};

float dusk_music_cliff; // with some give, so that walking along the edge doesn't switch it back and forth
float(float music) Dusk_Music =
{
	vector d;

	if (substring(world.model, -3, 3) != "hmp")
	{
		if (world.model != "maps/castle.bsp")
			return music;
		if (music == MUSIC_COMBAT)
			return DUSK_MUSIC_FIGHT;
		return (music == MUSIC_NONE) ? music : DUSK_MUSIC_CASTLE;
	}
	if (Dusk_At(vPlayerOrigin) < 0.6)
		return music;
	if (music == MUSIC_ELDERFEN)
		return DUSK_MUSIC_HARROW;
	if (music != MUSIC_EXPLORE)
		return music;
	d = vPlayerOrigin - DUSK_CASTLE;
	d_z = 0;
	dusk_music_cliff = vlen(d) < (dusk_music_cliff ? 7400 : 6700);
	return dusk_music_cliff ? DUSK_MUSIC_CLIFF : DUSK_MUSIC_LAND;
};
