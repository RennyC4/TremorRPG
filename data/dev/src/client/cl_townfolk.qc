//
// Town folk (2026-12-22)
//
// Ambient townspeople for Elderfen town, CSQC-local only: nothing networked,
// every client sees its own crowd, zero server cost. No dedicated models:
//   - wanderers use player_m/player_f (Idle/Run clips; Run slowed to a stroll)
//     with skin/hair palette variation (Appearance_Glowmod) and clothing tint
//   - standing folk use the shop models (merchant/banker/barber/lumberjack/
//     wizard, single idle clip) with tint/scale variation at fixed spots
// Spawned while the local player is near town on the overworld (.hmp),
// removed when they leave. Waypoints are town1.map local coords + the
// set_prop offset (-2194 -2046 60, area_ents/elderfen/structs.ent); ground
// height is traced per step so folk follow streets/terrain.
//
//   tremor_townfolk        1 = on (default), 0 = none
//   tremor_townfolk_count  wanderers (default 8, max 16; standing folk fixed 6)
//

var float autocvar_tremor_townfolk = 1;
var float autocvar_tremor_townfolk_count = 8;

#define TF_MAX 22
#define TF_STANDING 6
#define TF_TOWN_CENTRE '-2418 -1886 100' // fountain, world coords
#define TF_SPAWN_DIST 2600
#define TF_REMOVE_DIST 3400

.float tf_kind;      // 0 wanderer, 1 standing
.float tf_state;     // wanderer: 0 walking, 1 pausing
.float tf_timer;     // pause ends / repath time
.float tf_speed;
.float tf_seed;
.vector tf_target;

entity tf_folk[TF_MAX];
float tf_active;

// town1.map local waypoint -> world
vector(vector lpos) TF_World =
{
	return lpos + '-2194 -2046 60';
};

// Deterministic 0..1 from a seed (stable looks/choices per folk)
float(float seed) TF_Rand =
{
	float x = sin(seed * 127.1) * 43758.5453;
	return x - floor(x);
};

// Street waypoints (town1.map local): fountain ring, shop fronts, gates
#define TF_WAYPOINTS 10
vector TF_Waypoint(float i) =
{
	if (i == 0) return TF_World('-224 420 40');   // north of fountain
	if (i == 1) return TF_World('180 160 40');    // east of fountain
	if (i == 2) return TF_World('-224 -120 40');  // south of fountain
	if (i == 3) return TF_World('-640 160 40');   // west of fountain
	if (i == 4) return TF_World('384 120 24');    // Keldran shop front
	if (i == 5) return TF_World('-1000 -500 24'); // towards Chadvar/bank
	if (i == 6) return TF_World('700 -300 26');   // towards Sarzac
	if (i == 7) return TF_World('-256 -700 40');  // south street guard post
	if (i == 8) return TF_World('1000 -450 24');  // towards Toliver/barber
	return TF_World('-224 880 40');               // north gate guard post
};

float(vector org) TF_GroundZ =
{
	traceline(org + '0 0 160', org - '0 0 320', TRUE, world);
	if (trace_fraction < 1)
		return trace_endpos_z;
	return org_z;
};

entity(float i) TF_Spawn =
{
	entity e = spawn();
	string mdl;
	float t;
	e.classname = "townfolk";
	e.tf_seed = i * 17.31 + 3.7;
	e.solid = SOLID_NOT;
	e.drawmask = MASK_ENGINE;

	if (i < TF_STANDING)
	{
		// Standing folk at fixed spots, facing the fountain/street
		e.tf_kind = 1;
		mdl = "models/merchant_m.glb";
		vector spot = '-80 380 40';
		float yaw = 200;
		if (i == 1) { mdl = "models/banker_m.glb"; spot = '-560 300 40'; yaw = 320; }
		if (i == 2) { mdl = "models/barber_m.glb"; spot = '320 -60 40'; yaw = 140; }
		if (i == 3) { mdl = "models/lumberjack_m.glb"; spot = '-420 -260 40'; yaw = 60; }
		if (i == 4) { mdl = "models/wizard_f.glb"; spot = '80 520 40'; yaw = 240; }
		if (i == 5) { mdl = "models/merchant_m.glb"; spot = '-700 -40 40'; yaw = 20; }
		precache_model(mdl);
		setmodel(e, mdl);
		e.origin = TF_World(spot);
		e.origin_z = TF_GroundZ(e.origin);
		e.angles = [0, yaw, 0];
		e.scale = 0.96 + TF_Rand(e.tf_seed) * 0.08;
		// clothing tint so they don't clone the real shopkeepers
		t = TF_Rand(e.tf_seed + 1);
		e.colormod = [0.75 + t * 0.45, 0.75 + TF_Rand(e.tf_seed + 2) * 0.4, 0.8 + TF_Rand(e.tf_seed + 3) * 0.4];
		e.frame = 0;
		e.frame1time = TF_Rand(e.tf_seed + 4) * 4; // desync idles
	}
	else
	{
		e.tf_kind = 0;
		mdl = "models/player_m.glb";
		if (TF_Rand(e.tf_seed) > 0.5)
			mdl = "models/player_f.glb";
		precache_model(mdl);
		setmodel(e, mdl);
		e.origin = TF_Waypoint(floor(TF_Rand(e.tf_seed + 5) * TF_WAYPOINTS));
		e.origin_x += (TF_Rand(e.tf_seed + 6) - 0.5) * 160;
		e.origin_y += (TF_Rand(e.tf_seed + 7) - 0.5) * 160;
		e.origin_z = TF_GroundZ(e.origin);
		e.angles = [0, TF_Rand(e.tf_seed + 8) * 360, 0];
		e.scale = 0.95 + TF_Rand(e.tf_seed + 9) * 0.1;
		e.glowmod = Appearance_Glowmod(floor(TF_Rand(e.tf_seed + 10) * APPEARANCE_SKINS),
			floor(TF_Rand(e.tf_seed + 11) * APPEARANCE_HAIRS));
		t = TF_Rand(e.tf_seed + 12);
		e.colormod = [0.7 + t * 0.55, 0.7 + TF_Rand(e.tf_seed + 13) * 0.5, 0.75 + TF_Rand(e.tf_seed + 14) * 0.5];
		e.tf_speed = 55 + TF_Rand(e.tf_seed + 15) * 30; // stroll, units/sec
		e.tf_state = 1;
		e.tf_timer = time + TF_Rand(e.tf_seed + 16) * 6;
		e.frame = frameforname(e.modelindex, "Idle");
		e.frame1time = TF_Rand(e.tf_seed + 17) * 3;
	}
	setorigin(e, e.origin);
	return e;
};

void() TF_Clear =
{
	float i;
	for (i = 0; i < TF_MAX; i++)
	{
		if (tf_folk[i])
		{
			if (tf_folk[i].skeletonindex)
				skel_delete(tf_folk[i].skeletonindex);
			remove(tf_folk[i]);
			tf_folk[i] = world;
		}
	}
	tf_active = FALSE;
};

void(entity e) TF_Wander =
{
	if (e.tf_state == 1) // pausing: idle, face a random-ish direction slowly
	{
		if (e.frame != frameforname(e.modelindex, "Idle"))
		{
			e.frame = frameforname(e.modelindex, "Idle");
			e.frame1time = 0;
		}
		e.frame1time += frametime;
		if (time >= e.tf_timer)
		{
			e.tf_target = TF_Waypoint(floor(random() * TF_WAYPOINTS));
			e.tf_target_x += (random() - 0.5) * 200;
			e.tf_target_y += (random() - 0.5) * 200;
			e.tf_state = 0;
			e.tf_timer = time + 45; // give up if blocked that long
		}
		return;
	}

	vector d = e.tf_target - e.origin;
	d_z = 0;
	float dist = vlen(d);
	if (dist < 48 || time >= e.tf_timer)
	{
		e.tf_state = 1;
		e.tf_timer = time + 3 + random() * 9; // pause, look around
		return;
	}

	// Turn toward target, walk, probing ahead for walls/stalls/counters:
	// if the way is blocked, steer to whichever side (+-50, then +-100
	// degrees) probes clear; if nothing is clear, pause and repath.
	float want = atan2(d_y, d_x) * (180 / M_PI);
	float steer = want;
	float probe;
	for (probe = 0; probe < 5; probe++)
	{
		float off = 0;
		if (probe == 1) off = 50;
		if (probe == 2) off = -50;
		if (probe == 3) off = 100;
		if (probe == 4) off = -100;
		float rad = (want + off) * (M_PI / 180);
		vector dir = [cos(rad), sin(rad), 0];
		vector from = e.origin + '0 0 36';
		tracebox(from, '-14 -14 -18', '14 14 18', from + dir * 56, TRUE, e);
		if (trace_fraction >= 1)
		{
			steer = want + off;
			break;
		}
		if (probe == 4)
		{
			// Boxed in: pause here, then pick a fresh waypoint
			e.tf_state = 1;
			e.tf_timer = time + 2 + random() * 4;
			return;
		}
	}
	float dyaw = Anim_Wrap180(steer - e.angles_y);
	e.angles_y += bound(-120 * frametime, dyaw, 120 * frametime);
	if (fabs(dyaw) < 60)
	{
		makevectors(e.angles);
		e.origin += v_forward * (e.tf_speed * frametime);
	}
	e.origin_z = TF_GroundZ(e.origin);

	if (e.frame != frameforname(e.modelindex, "Run"))
	{
		e.frame = frameforname(e.modelindex, "Run");
		e.frame1time = 0;
	}
	// Run clip slowed to stroll pace (no Walk clip on player models)
	e.frame1time += frametime * (e.tf_speed / 150);
};

void() Townfolk_Update =
{
	// Only on the overworld, near town, toggle on
	float want = 0;
	if (autocvar_tremor_townfolk > 0 && localplayer)
	{
		string wm = world.model;
		if (substring(wm, strlen(wm) - 3, 3) == "hmp")
		{
			float dist = vlen(localplayer.origin - TF_TOWN_CENTRE);
			if (tf_active)
			{
				if (dist < TF_REMOVE_DIST)
					want = 1;
			}
			else if (dist < TF_SPAWN_DIST)
				want = 1;
		}
	}

	if (!want)
	{
		if (tf_active)
			TF_Clear();
		return;
	}

	float count = TF_STANDING + bound(0, autocvar_tremor_townfolk_count, TF_MAX - TF_STANDING);
	float i;
	if (!tf_active)
	{
		for (i = 0; i < count; i++)
			tf_folk[i] = TF_Spawn(i);
		tf_active = TRUE;
	}

	for (i = 0; i < TF_MAX; i++)
	{
		entity e = tf_folk[i];
		if (!e)
			continue;
		if (i >= count)
		{
			if (e.skeletonindex)
				skel_delete(e.skeletonindex);
			remove(e);
			tf_folk[i] = world;
			continue;
		}
		if (e.tf_kind == 0)
			TF_Wander(e);
		else
			e.frame1time += frametime; // idle loop
		setorigin(e, e.origin);
		Anim_Pose(e);
		addentity(e);
	}
};
