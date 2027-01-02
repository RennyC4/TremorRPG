//
// Town folk (2026-12-22)
//
// Ambient townspeople for Elderfen town, CSQC-local only: nothing networked,
// every client sees its own crowd, zero server cost. Everyone is one of the six folk_* models (Stand / Walk / Sit), with
// their own skin, hair and dye colours, see TF_Dress.
// Spawned while the local player is near town on the overworld (.hmp),
// removed when they leave. Waypoints are town1.map local coords + the
// set_prop offset (-2194 -2046 60, area_ents/elderfen/structs.ent); ground
// height is traced per step so folk follow streets/terrain.
//
// Every town (2026-12-25): the same crowd, dogs, cats and ravens now live in Dunewatch, Frosthaven and Aetherion too.
// Only the town the player is at is ever populated (tf_town), so more towns cost nothing. To add one: a TF_T_ number,
// its set_prop origin in TF_TownOrg, its centre in TF_TownCentre, and its spots in TF_Waypoint / TF_Exit / TF_Bench /
// TF_StandSpot (all in the town map's own coordinates, z a little above the floor).
//
//   tremor_townfolk        1 = on (default), 0 = none
//   tremor_townfolk_count  wanderers (default 8, max 16; standing folk fixed 6)
//

var float autocvar_tremor_townfolk = 1;
var float autocvar_tremor_townfolk_count = 8;

#define TF_MAX 30
#define TF_MILL 4 // extra wanderers at the mill
#define TF_MILL_CENTRE '-2142 -4028 90'
#define TF_STANDING 6
#define TF_T_ELDERFEN 0
#define TF_T_DUNEWATCH 1
#define TF_T_FROSTHAVEN 2
#define TF_T_AETHERION 3
#define TF_TOWNS 4
#define TF_TOWN_CENTRE TF_TownCentre(tf_town) // fountain / plaza middle, world coords
#define TF_MAX_DZ 1200 // a town further above or below than this doesn't count (Aetherion floats over Elderfen)
#define TF_SPAWN_DIST 2600
#define TF_REMOVE_DIST 3400

.float tf_kind;      // 0 wanderer, 1 standing
.float tf_state;     // wanderer: 0 walking, 1 pausing
.float tf_timer;     // pause ends / repath time
.float tf_speed;
.float tf_seed;
.vector tf_target;
.float tf_area;     // 0 town, 1 mill
.float tf_sitting;
.entity tf_prop;     // carried prop (lumber bundle) or world
.float tf_nextprobe; // next obstacle-probe time (steering is ~30Hz, not per frame)
.float tf_steer;     // cached steering yaw between probes
.float tf_fr_idle;   // cached clip frame indices (frameforname is a string lookup)
.float tf_fr_run;    // folk: Run, dogs/cats: Walk
.float tf_fr_sit;    // folk: Sit, dogs: Eating
.float tf_tag_hand;  // cached mixamorig:RightHand tag for the carried prop
.float tf_seat_z;    // bench seat height while sitting
.float tf_nextpose;  // next Anim_Pose time (pose rate capped by distance)
.vector tf_step_to;  // validated movement segment end (trace budget)
.float tf_step_gz;   // ground z at segment end
.vector tf_step_from; // segment start (for exact z interpolation)
.float tf_step_gz0;  // ground z at segment start
.float tf_nextchat;  // next chat-pair scan time
.float tf_nextground; // next periodic re-ground check (standing/pausing)
.float tf_life;      // 0 active, 1 leaving, 2 entering, 3 at door waiting unseen, 4 hidden indoors
.vector tf_exit;     // door/edge this folk enters and leaves by
.vector tf_home;     // standing spot (kind 1)
.float tf_home_yaw;
.float tf_nextvis;   // next camera-visibility check (2Hz)
.float tf_seen;      // cached: camera can see them right now
.float tf_pet_until; // dogs/cats: being petted until this time (pause + face player)
.float tf_pet_next;  // dogs/cats: petting cooldown ready time
.float tf_pet_fx;    // dogs/cats: next heart-particle time while petted
.float tf_stuck_time; // progress watchdog deadline while walking
.vector tf_stuck_org; // origin at last watchdog check

entity tf_folk[TF_MAX];
float tf_active;
float tf_town; // TF_T_*: the town that is (or was last) populated

// set_prop origin of each town (area_ents/elderfen/structs.ent)
vector(float t) TF_TownOrg =
{
	if (t == TF_T_DUNEWATCH) return '-17664 -10240 70';
	if (t == TF_T_FROSTHAVEN) return '15104 14080 230';
	if (t == TF_T_AETHERION) return '0 -1024 2600';
	return '-2194 -2046 60';
};

vector(float t) TF_TownCentre =
{
	if (t == TF_T_ELDERFEN)
		return '-2418 -1886 100';
	return TF_TownOrg(t) + '0 0 40'; // the others are built around their plaza
};

// town map local waypoint -> world
vector(vector lpos) TF_World =
{
	return lpos + TF_TownOrg(tf_town);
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
	if (tf_town == TF_T_AETHERION)
	{
		if (i == 0) return TF_World('0 -310 30');    // around the crystal
		if (i == 1) return TF_World('290 110 30');
		if (i == 2) return TF_World('-290 110 30');
		if (i == 3) return TF_World('0 330 30');
		if (i == 4) return TF_World('554 320 30');   // the avenues
		if (i == 5) return TF_World('-554 320 30');
		if (i == 6) return TF_World('-554 -320 30');
		if (i == 7) return TF_World('554 -320 30');
		if (i == 8) return TF_World('0 -640 30');
		return TF_World('0 -880 30');                // towards the teleporter
	}
	if (tf_town != TF_T_ELDERFEN) // Dunewatch and Frosthaven share a street plan
	{
		if (i == 0) return TF_World('0 -240 30');    // around the plaza
		if (i == 1) return TF_World('240 0 30');
		if (i == 2) return TF_World('-240 0 30');
		if (i == 3) return TF_World('0 250 30');
		if (i == 4) return TF_World('60 -600 30');   // main street, past the bonfire
		if (i == 5) return TF_World('520 20 30');    // east and west streets
		if (i == 6) return TF_World('-520 20 30');
		if (i == 7) return TF_World('0 500 30');     // north street
		if (i == 8) return TF_World('370 310 30');   // forge lane
		return TF_World('0 -860 30');                // towards the gate
	}
	if (i == 0) return TF_World('-224 420 40');   // north of fountain
	if (i == 1) return TF_World('180 160 40');    // east of fountain
	if (i == 2) return TF_World('-224 -120 40');  // south of fountain
	if (i == 3) return TF_World('-640 160 40');   // west of fountain
	if (i == 4) return TF_World('384 120 24');    // Keldran shop front
	if (i == 5) return TF_World('-1000 -500 24'); // towards Chadvar/bank
	if (i == 6) return TF_World('700 -300 26');   // towards Sarzac
	if (i == 7) return TF_World('-336 -700 32');  // south street (old -256 spot was atop the gate arch, seat 124)
	if (i == 8) return TF_World('1000 -450 24');  // towards Toliver/barber
	return TF_World('-144 880 28');               // north gate, offset from the guard at -224 880
};

// Door fronts (town1.map local, just outside the swinging panels) and
// town edges: folk enter/leave through these instead of blinking.
#define TF_EXITS 6
vector TF_Exit(float i) =
{
	if (tf_town == TF_T_AETHERION)
	{
		if (i == 0) return TF_World('573 -209 30');  // the marble houses' doors
		if (i == 1) return TF_World('-573 -209 30');
		if (i == 2) return TF_World('295 378 30');
		if (i == 3) return TF_World('-295 378 30');
		if (i == 4) return TF_World('342 -437 30');
		return TF_World('0 -1130 30');               // past the teleporter
	}
	if (tf_town == TF_T_DUNEWATCH)
	{
		if (i == 0) return TF_World('0 640 30');     // north hall
		if (i == 1) return TF_World('715 40 30');    // east house
		if (i == 2) return TF_World('-715 40 30');   // west house
		if (i == 3) return TF_World('600 440 30');   // forge house
		if (i == 4) return TF_World('-600 440 30');
		return TF_World('0 -1100 30');               // gate
	}
	if (tf_town == TF_T_FROSTHAVEN)
	{
		if (i == 0) return TF_World('0 640 30');     // great hall
		if (i == 1) return TF_World('-735 -40 30');  // west longhouse
		if (i == 2) return TF_World('580 470 30');   // forge
		if (i == 3) return TF_World('-690 -485 30'); // south-west longhouse
		if (i == 4) return TF_World('560 -550 30');  // south-east longhouse
		return TF_World('0 -1100 30');               // gate
	}
	if (i == 0) return TF_World('422 -392 24');   // town hall door
	if (i == 1) return TF_World('688 -128 24');   // store door
	if (i == 2) return TF_World('-1072 -392 24'); // bank door
	if (i == 3) return TF_World('1072 -600 24');  // barber door
	if (i == 4) return TF_World('-144 880 28');   // north gate (offset from guard)
	return TF_World('-256 -860 16');              // south street edge, past the gate arch
};

// Stone benches (exact spots; Aetherion has none, see TF_Wander)
vector(float i) TF_Bench =
{
	// where the benches of both maps really stand (2027-01-01: these were spots on the bare plaza, so people sat in the air)
	if (tf_town != TF_T_ELDERFEN)
		return i ? TF_World('182.7 -93.1 18') : TF_World('-182.7 -93.1 18');
	return i ? TF_World('848 -456 12') : TF_World('-544 176 8');
};

// Fixed spots of the standing folk, facing the plaza / street. Sets tf_standyaw.
float tf_standyaw;
vector(float i) TF_StandSpot =
{
	if (tf_town == TF_T_AETHERION)
	{
		if (i == 0) { tf_standyaw = 135; return TF_World('250 -250 30'); }
		if (i == 1) { tf_standyaw = 45;  return TF_World('-250 -250 30'); }
		if (i == 2) { tf_standyaw = 210; return TF_World('330 190 30'); }
		if (i == 3) { tf_standyaw = 330; return TF_World('-330 190 30'); }
		if (i == 4) { tf_standyaw = 270; return TF_World('80 480 30'); }
		tf_standyaw = 90;
		return TF_World('-40 -760 30');
	}
	if (tf_town != TF_T_ELDERFEN)
	{
		if (i == 0) { tf_standyaw = 150; return TF_World('260 -150 30'); }
		if (i == 1) { tf_standyaw = 0;   return TF_World('-532 -392 30'); } // vendor in the west market stall (dev/tools/maps/towns.py)
		if (i == 2) { tf_standyaw = 180; return TF_World('430 -30 30'); }
		if (i == 3) { tf_standyaw = 280; return TF_World('-60 420 30'); }
		if (i == 4) { tf_standyaw = 240; return TF_World('70 560 30'); }
		tf_standyaw = 90;
		return TF_World('360 -502 30'); // vendor in the east market stall
	}
	if (i == 0) { tf_standyaw = 200; return TF_World('-80 380 40'); }
	if (i == 1) { tf_standyaw = 180; return TF_World('-626 330 40'); } // vendor in the red market stall (dev/tools/maps/town1.py)
	if (i == 2) { tf_standyaw = 140; return TF_World('320 -60 40'); }
	if (i == 3) { tf_standyaw = 60;  return TF_World('-420 -260 40'); }
	if (i == 4) { tf_standyaw = 210; return TF_World('-604 502 40'); } // vendor in the blue stall
	tf_standyaw = 20;
	return TF_World('-700 -40 40');
};

// Can the camera actually see this spot? Frustum (generous 80deg half
// angle, so peripheral vision counts) + line of sight + draw distance.
// Spawn/despawn only ever happens when this is FALSE, or after walking
// to a door (Jeremy 2026-12-23: no blinking in/out at dawn/dusk).
float(vector org, float height) TF_Seen =
{
	vector cam = getproperty(VF_ORIGIN);
	if (vlen(cam) < 1)
		cam = localplayer.origin + '0 0 48';
	vector d = org + [0, 0, height] - cam;
	float dist = vlen(d);
	if (dist > 1800)
		return FALSE; // past the folk draw cull anyway
	if (dist > 90)
	{
		float p = view_angles_x * (M_PI / 180);
		float y = view_angles_y * (M_PI / 180);
		vector fwd = [cos(p) * cos(y), cos(p) * sin(y), -sin(p)];
		if ((d * fwd) < dist * 0.17) // outside ~80deg half-angle
			return FALSE;
	}
	traceline(cam, org + [0, 0, height], TRUE, world);
	if (trace_fraction < 0.98)
		return FALSE; // behind a building/wall
	return TRUE;
};

// Safe to appear/vanish here: unseen AND not just behind the player's
// shoulder (turning round a split second later would still catch the
// blink). Close spots only count when a wall actually blocks the view.
float(vector org, float height) TF_SafeHide =
{
	if (TF_Seen(org, height))
		return FALSE;
	vector cam = getproperty(VF_ORIGIN);
	if (vlen(cam) < 1)
		cam = localplayer.origin + '0 0 48';
	if (vlen(org - cam) > 350)
		return TRUE;
	traceline(cam, org + [0, 0, height], TRUE, world);
	return (trace_fraction < 0.98);
};

float(vector org) TF_GroundZ =
{
	// Start just above the feet, not high overhead: tracing from +160
	// snapped folk on top of roofs/awnings they were walking under.
	traceline(org + '0 0 40', org - '0 0 160', TRUE, world);
	if (trace_startsolid)
	{
		// Feet buried (e.g. seated on terrain before the town BSP
		// arrived, then the plaza floor materialised over them):
		// scan up for the first empty point and trace down from
		// there, so the surface they are sunk in is found instead
		// of returning org+40 and staying stuck forever.
		float up;
		for (up = 80; up <= 280; up += 40)
		{
			traceline(org + [0, 0, up], org - '0 0 160', TRUE, world);
			if (!trace_startsolid)
				break;
		}
	}
	if (trace_fraction < 1)
		return trace_endpos_z;
	return org_z;
};

// Hard movement validation: can a hull of half-extent `half`/`height`
// move from `from` to `to` without entering BSP? Probes steer, this
// guarantees the actual step (turn lag / sidesteps included) never clips.
float(vector from, vector to, float half, float height) TF_StepClear =
{
	vector a = from + [0, 0, height * 0.5];
	vector b = to + [0, 0, height * 0.5];
	tracebox(a, [-half, -half, -height * 0.5], [half, half, height * 0.5], b, TRUE, world);
	if (trace_startsolid)
		return FALSE;
	return trace_fraction >= 1;
};

// Walking the way a player does (2027-01-01): `to` lies on the ground at its own height, up to TF_STEP above or below `from`. The hull is swept
// TF_STEP above both, so kerbs, stairs and slopes don't count as walls. TF_StepClear alone is level: a kerb of four units stopped everybody.
#define TF_STEP 18
float(vector from, vector to, float half, float height) TF_WalkClear =
{
	if (to_z > from_z + TF_STEP)
		return FALSE; // too high to step on
	from_z = max(from_z, to_z) + TF_STEP;
	to_z = from_z;
	return TF_StepClear(from, to, half, height - TF_STEP);
};

// Is the way ahead walkable for dist units, following the ground?
float(vector org, vector dir, float dist, float half, float height) TF_WayClear =
{
	vector p = org, n;
	float d;
	for (d = 0; d < dist; d += 18)
	{
		n = p + dir * 18;
		n_z = TF_GroundZ(n);
		if (n_z < p_z - 40)
			return FALSE; // a drop
		if (!TF_WalkClear(p, n, half, height))
			return FALSE;
		p = n;
	}
	return TRUE;
};

// Stuck sweep (2026-12-24): random spawn/target jitter squares overlap
// buildings, the fountain and roofs - 22% of folk spawn samples were
// hull-embedded, several deterministic spawns sat inside walls or on
// roofs (seat 344-368), and a folk spawned inside geometry can never
// step out (every step starts solid). Every spawn, target and exit is
// now validated: hull empty at the seat, seat near the intended height
// (not a roof, arch top or hillside, not water), ground not a cliff.
float(vector org, float half, float height) TF_SpotClear =
{
	vector p = org;
	p_z = TF_GroundZ(org);
	if (p_z < 16)
		return FALSE; // water / below the world
	if (p_z > org_z + 28)
		return FALSE; // roof, arch top, hillside above the intended spot
	if (p_z < org_z - 64)
		return FALSE; // pit far below the intended spot
	if (!TF_WalkClear(p, p, half, height))
		return FALSE; // hull inside geometry (the lowest TF_STEP don't count: on a slope the uphill corners are in the ground)
	if (fabs(TF_GroundZ(p + '24 0 0') - p_z) > 20)
		return FALSE;
	if (fabs(TF_GroundZ(p - '24 0 0') - p_z) > 20)
		return FALSE;
	if (fabs(TF_GroundZ(p + '0 24 0') - p_z) > 20)
		return FALSE;
	if (fabs(TF_GroundZ(p - '0 24 0') - p_z) > 20)
		return FALSE;
	return TRUE;
};

// Nearest validated spot to `org` (rings of 8), seated on the ground.
// Falls back to the original spot seated, if nothing nearby is clear.
vector(vector org, float half, float height, float maxrad) TF_ClearSpot =
{
	vector p = org;
	p_z = TF_GroundZ(org);
	if (TF_SpotClear(org, half, height))
		return p;
	float r;
	float k;
	for (r = 32; r <= maxrad; r += 32)
	{
		for (k = 0; k < 8; k++)
		{
			float rad = k * (M_PI / 4);
			vector cand = org + [cos(rad) * r, sin(rad) * r, 0];
			if (TF_SpotClear(cand, half, height))
			{
				cand_z = TF_GroundZ(cand);
				return cand;
			}
		}
	}
	return p;
};

// Periodic re-ground for folk who are not walking (standing folk are
// seated once at spawn; if the town BSP had not arrived yet they were
// seated on the terrain under the plaza and stayed sunk). 1Hz per
// folk, staggered: ~30 traces/sec total, nothing like the old
// per-frame traces. Never while sitting (seat height is deliberate).
// Also the unstick net: if the hull is inside geometry (spawned before
// the town BSP arrived, then it materialised around them), relocate to
// the nearest clear spot - a small pop beats standing in a wall forever.
void(entity e, float half, float height) TF_Reground =
{
	if (time < e.tf_nextground)
		return;
	e.tf_nextground = time + 1;
	if (!TF_WalkClear(e.origin, e.origin, half, height))
	{
		vector p = TF_ClearSpot(e.origin, half, height, 256);
		vector d = p - e.origin;
		d_z = 0;
		if (vlen(d) > 1)
		{
			e.origin = p;
			e.tf_step_to = e.origin;
			e.tf_step_from = e.origin;
			e.tf_step_gz0 = e.origin_z;
			e.tf_step_gz = e.origin_z;
			e.tf_stuck_org = e.origin;
			e.tf_stuck_time = time + 6;
			return;
		}
	}
	float gz = TF_GroundZ(e.origin);
	if (fabs(gz - e.origin_z) > 2)
		e.origin_z = gz;
};

// Pose at a capped rate by distance (near 60Hz, mid 30Hz, far 15Hz,
// staggered per folk): at a 165fps cap, rebuilding 18+ skinned skeletons
// every frame is the townfolk framerate hit. Between poses the last
// skeleton holds; frame1time keeps advancing, so the next pose lands on
// the current clip time. The blend fade is advanced manually on skipped
// frames so clip fades keep their wall-clock length.
void(entity e, float dist) TF_Pose =
{
	if (time < e.tf_nextpose)
	{
		if (e.ablend_count > 0 && e.ablend_fadelen > 0)
		{
			e.ablend_fade += frametime / e.ablend_fadelen;
			if (e.ablend_fade >= 1)
			{
				e.ablend_fade = 1;
				e.ablend_count = 0;
			}
		}
		return;
	}
	float interval = 1.0 / 60;
	if (dist > 1000)
		interval = 1.0 / 15;
	else if (dist > 600)
		interval = 1.0 / 30;
	// Town FPS: well behind the camera nobody sees the pose rate (same rule
	// as Pose_Due for monsters/allies, cl_enemy.qc). At the fountain roughly
	// half the 26 folk/animals/ravens are behind you at any yaw, all posing
	// at the near 60Hz tier. Bounded by 10Hz, so turning round shows at most
	// a 100ms stale pose; movement/draw/shadow are untouched.
	if (dist > 300 && interval < 1.0 / 10 && localplayer)
	{
		vector to = e.origin - localplayer.origin;
		to_z = 0;
		float hd = vlen(to);
		if (hd > 300)
		{
			makevectors([0, view_angles_y, 0]); // view yaw, like Fountain_PreDraw
			if ((to * v_forward) < hd * -0.2)
				interval = 1.0 / 10;
		}
	}
	e.tf_nextpose = time + interval;
	Anim_Pose(e);
};

// Generic townsfolk (2026-12-26, dev/tools/folk/make_folk.py): six models with Stand, Walk and Sit. Skin, hair and one
// garment are coloured per person (.glowmod, scripts/tremor_folk.shader), so two of the same model don't look like twins.
#define TF_MODELS 6
#define TF_DYES 14     // colours in body_dye (glsl/tremor_body.glsl)
#define TF_STRIDE 40.5 // units one Walk cycle covers at scale 1 (STRIDE in make_folk.py x 30): keeps the feet from sliding
string(float n) TF_ModelName =
{
	if (n == 1) return "models/folk_f1.glb"; // long skirt, white apron
	if (n == 2) return "models/folk_m2.glb"; // coat and cap
	if (n == 3) return "models/folk_f2.glb"; // headscarf
	if (n == 4) return "models/folk_m3.glb"; // beard, vest
	if (n == 5) return "models/folk_f3.glb"; // straw hat, short skirt
	return "models/folk_m1.glb"; // straw hat, leather apron
};

// Model and colours for person i. The steps spread the choices evenly, so neighbours in the list always differ.
void(entity e, float i) TF_Dress =
{
	float k = i + tf_town * 5;
	float n = k % TF_MODELS;
	float u = k * 0.618;
	float skin = 1 + floor((u - floor(u)) * (APPEARANCE_SKINS - 1));

	// Natural hair only (the palette's last two are blue and crimson), dark hair on the darkest skins, now and then grey
	float hair = 1 + floor(TF_Rand(e.tf_seed + 11) * 11);
	if (skin >= 8)
		hair = 1 + floor(TF_Rand(e.tf_seed + 11) * 3);
	if (TF_Rand(e.tf_seed + 25) < 0.18)
		hair = 12 + floor(TF_Rand(e.tf_seed + 26) * 2);

	u = k * 0.381 + 0.17;
	float dye = floor((u - floor(u)) * TF_DYES);

	string mdl = TF_ModelName(n);
	precache_model(mdl);
	setmodel(e, mdl);
	e.glowmod = [skin + 1, hair + 1, dye + 1];
	e.colormod = '1 1 1';
};

entity(float i) TF_Spawn =
{
	entity e = spawn();
	e.classname = "townfolk";
	e.tf_seed = i * 17.31 + 3.7;
	e.tf_nextpose = time + TF_Rand(e.tf_seed + 21) * (1.0 / 30); // stagger poses
	e.tf_nextchat = time + TF_Rand(e.tf_seed + 22) * 0.25;
	e.solid = SOLID_NOT;
	e.drawmask = 0; // manual addentity only (MASK_ENGINE double-draws)
	e.worldlight = TRUE; // day / night lighting like everything else (they were near black next to a player)
	DayNight_ApplyLight(e);

	if (i < TF_STANDING)
	{
		// Standing folk at fixed spots, facing the fountain/street
		e.tf_kind = 1;
		vector spot = TF_StandSpot(i); // sets tf_standyaw
		float yaw = tf_standyaw;
		TF_Dress(e, i);
		e.origin = TF_ClearSpot(spot, 14, 56, 96);
		e.angles = [0, yaw, 0];
		e.scale = 0.96 + TF_Rand(e.tf_seed) * 0.08;
		e.frame = max(0, frameforname(e.modelindex, "Stand"));
		e.frame1time = TF_Rand(e.tf_seed + 4) * 6; // desync idles
	}
	else
	{
		e.tf_kind = 0;
		if (i >= TF_MAX - TF_MILL) // only spawned at Elderfen
			e.tf_area = 1;
		TF_Dress(e, i);
		if (e.tf_area)
			e.origin = TF_MILL_CENTRE + [(TF_Rand(e.tf_seed + 5) - 0.5) * 700, (TF_Rand(e.tf_seed + 18) - 0.5) * 700, 0];
		else
			e.origin = TF_Waypoint(floor(TF_Rand(e.tf_seed + 5) * TF_WAYPOINTS));
		e.origin_x += (TF_Rand(e.tf_seed + 6) - 0.5) * 160;
		e.origin_y += (TF_Rand(e.tf_seed + 7) - 0.5) * 160;
		e.origin = TF_ClearSpot(e.origin, 14, 56, 256);
		e.angles = [0, TF_Rand(e.tf_seed + 8) * 360, 0];
		e.scale = 0.95 + TF_Rand(e.tf_seed + 9) * 0.1;
		e.tf_speed = 36 + TF_Rand(e.tf_seed + 15) * 16; // stroll, units/sec
		e.tf_state = 1;
		e.tf_timer = time + TF_Rand(e.tf_seed + 16) * 6;
		e.tf_fr_idle = frameforname(e.modelindex, "Stand");
		e.tf_fr_run = frameforname(e.modelindex, "Walk");
		e.tf_fr_sit = frameforname(e.modelindex, "Sit");
		e.tf_tag_hand = gettagindex(e, "mixamorig:RightHand");
		e.tf_nextprobe = time + TF_Rand(e.tf_seed + 20) * 0.033; // stagger probes
		e.frame = e.tf_fr_idle;
		e.frame1time = TF_Rand(e.tf_seed + 17) * 3;
		if (tf_town != TF_T_AETHERION && TF_Rand(e.tf_seed + 19) < 0.35)
		{
			// Carrying a lumber bundle reads as "worker", not tourist
			e.tf_prop = spawn();
			e.tf_prop.classname = "townfolk_prop";
			e.tf_prop.solid = SOLID_NOT;
			e.tf_prop.drawmask = 0; // manual addentity only (MASK_ENGINE double-draws)
			e.tf_prop.worldlight = TRUE; // day / night lighting like everything else (they were near black next to a player)
			DayNight_ApplyLight(e.tf_prop);
			precache_model("models/lumberbundle.glb");
			setmodel(e.tf_prop, "models/lumberbundle.glb");
			e.tf_prop.scale = 0.45;
		}
	}
	e.tf_step_to = e.origin;
	e.tf_step_from = e.origin;
	e.tf_step_gz0 = e.origin_z;
	e.tf_step_gz = e.origin_z;
	e.tf_nextground = time + TF_Rand(e.tf_seed + 23); // stagger re-ground
	e.tf_life = 0;
	e.tf_home = e.origin;
	e.tf_home_yaw = e.angles_y;
	if (e.tf_area)
		e.tf_exit = TF_MILL_CENTRE + [(TF_Rand(e.tf_seed + 24) - 0.5) * 900, -520, 0];
	else
		e.tf_exit = TF_Exit(floor(TF_Rand(e.tf_seed + 24) * TF_EXITS));
	e.tf_exit = TF_ClearSpot(e.tf_exit, 14, 56, 160);
	e.tf_exit_z = e.tf_exit_z;
	e.tf_stuck_org = e.origin;
	e.tf_stuck_time = time + 6;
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
			if (tf_folk[i].tf_prop)
				remove(tf_folk[i].tf_prop);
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
	if (e.tf_state == 1) // pausing: idle/sit, chat with a nearby pausing folk
	{
		e.tf_stuck_org = e.origin; // progress watchdog only runs while walking
		e.tf_stuck_time = time + 6;
		float clipfr = e.tf_fr_idle;
		if (e.tf_sitting)
			clipfr = e.tf_fr_sit;
		if (e.frame != clipfr)
		{
			e.frame = clipfr;
			e.frame1time = 0;
		}
		e.frame1time += frametime;
		if (e.tf_sitting)
		{
			// Settle onto the bench itself (exact target, seat height
			// ~21u, the top of the stone) instead of sitting
			// wherever the arrival radius stopped them, at ground level.
			vector bd = e.tf_target - e.origin;
			bd_z = 0;
			if (vlen(bd) > 1)
				e.origin += bd * bound(0, frametime * 3, 1);
			e.origin_z += (e.tf_seat_z - e.origin_z) * bound(0, frametime * 3, 1);
		}
		if (!e.tf_sitting)
			TF_Reground(e, 14, 56); // paused folk must not stay sunk/floating
		if (!e.tf_sitting && time >= e.tf_nextchat)
		{
			e.tf_nextchat = time + 0.25; // chat scan 4Hz, not per frame
			// Chat pair: face another pausing wanderer nearby
			float j;
			for (j = 0; j < TF_MAX; j++)
			{
				entity o = tf_folk[j];
				if (o && o != e && o.tf_kind == 0 && o.tf_state == 1 && !o.tf_sitting)
				{
					vector od = o.origin - e.origin;
					if (vlen(od) < 240)
					{
						float wyaw = atan2(od_y, od_x) * (180 / M_PI);
						e.angles_y += bound(-15, Anim_Wrap180(wyaw - e.angles_y), 15); // 60deg/s over the 0.25s scan interval
						break;
					}
				}
			}
		}
		if ((e.tf_life == 1 || e.tf_life == 2) && time >= e.tf_timer)
		{
			e.tf_state = 0; // was boxed in / step-up pause: try again
			e.tf_timer = time + 45;
			e.tf_step_to = e.origin;
			return;
		}
		if (e.tf_life == 3)
		{
			// Waiting at the door to slip inside unobserved
			if (time >= e.tf_nextvis)
			{
				e.tf_nextvis = time + 0.5;
				if (TF_SafeHide(e.origin, 48))
					e.tf_life = 4;
			}
			return;
		}
		if (time >= e.tf_timer && e.tf_life == 0)
		{
			if (e.tf_sitting)
				e.origin_z = TF_GroundZ(e.origin); // back down off the bench
			e.tf_sitting = FALSE;
			if (e.tf_area)
				e.tf_target = TF_MILL_CENTRE + [(random() - 0.5) * 800, (random() - 0.5) * 800, 0];
			else if (tf_town != TF_T_AETHERION && random() < 0.18)
			{
				// Bench pause
				e.tf_target = TF_Bench(random() < 0.5);
				e.tf_sitting = TRUE; // sit on arrival (state set below)
				e.tf_seat_z = TF_GroundZ(e.tf_target) + 21; // top of models/stonebench.glb
			}
			else
				e.tf_target = TF_Waypoint(floor(random() * TF_WAYPOINTS));
			if (!e.tf_sitting)
			{
				// Jitter street targets so folk don't stack on one spot;
				// a bench target must stay exact or they sit in the street.
				e.tf_target_x += (random() - 0.5) * 200;
				e.tf_target_y += (random() - 0.5) * 200;
				// Jitter squares overlap buildings/fountain: a target
				// inside a wall means 45s of pushing against it.
				e.tf_target = TF_ClearSpot(e.tf_target, 14, 56, 192);
			}
			e.tf_state = 0;
			e.tf_timer = time + 45; // give up if blocked that long
		}
		return;
	}

	vector d = e.tf_target - e.origin;
	d_z = 0;
	float dist = vlen(d);
	float arrive = 48;
	if (e.tf_sitting)
		arrive = 20; // walk right up to the bench, settle does the rest
	if (e.tf_life == 1 && dist < 64)
	{
		// Reached the door/edge: step inside only when unobserved.
		// If watched, wait at the door (idle, facing it) and keep
		// checking - never vanish in plain sight.
		e.tf_step_to = e.origin;
		e.origin_z = TF_GroundZ(e.origin);
		e.tf_state = 1;
		e.tf_sitting = FALSE;
		e.tf_timer = time + 3600; // held by lifecycle, not wander timer
		if (TF_SafeHide(e.origin, 48))
			e.tf_life = 4; // indoors / gone
		else
			e.tf_life = 3;
		return;
	}
	if (dist < arrive || time >= e.tf_timer)
	{
		if (e.tf_life == 2)
			e.tf_life = 0; // walked in from the door, now just folk
		e.tf_step_to = e.origin;
		if (!e.tf_sitting)
			e.origin_z = TF_GroundZ(e.origin); // land exactly, no mid-ease sink
		e.tf_state = 1;
		if (dist >= arrive)
			e.tf_sitting = FALSE; // gave up en route, not at the bench
		e.tf_timer = time + 3 + random() * 9; // pause, look around / chat / sit
		return;
	}

	// Progress watchdog: steering is local, so a folk can corner-trap
	// against a building/fountain for the full 45s give-up. If they
	// have barely moved in 6s of walking, repath now instead.
	if (time >= e.tf_stuck_time)
	{
		vector moved = e.origin - e.tf_stuck_org;
		moved_z = 0;
		e.tf_stuck_org = e.origin;
		e.tf_stuck_time = time + 6;
		if (vlen(moved) < 24)
		{
			e.tf_step_to = e.origin;
			e.tf_sitting = FALSE;
			if (e.tf_life == 1)
			{
				// Heading for a door they cannot reach: try another
				if (e.tf_area)
					e.tf_exit = TF_MILL_CENTRE + [(random() - 0.5) * 900, -520, 0];
				else
					e.tf_exit = TF_Exit(floor(random() * TF_EXITS));
				e.tf_exit = TF_ClearSpot(e.tf_exit, 14, 56, 160);
				e.tf_exit_z = e.tf_exit_z;
				e.tf_target = e.tf_exit;
				e.tf_timer = time + 45;
			}
			else
			{
				e.tf_state = 1; // pause, then a fresh waypoint
				e.tf_timer = time + 1 + random() * 2;
			}
			return;
		}
	}

	// Turn toward target, walk, probing ahead for walls/stalls/counters:
	// if the way is blocked, steer to whichever side (+-50, then +-100
	// degrees) probes clear; if nothing is clear, pause and repath.
	float want = atan2(d_y, d_x) * (180 / M_PI);
	float steer = want;
	// Obstacle probes are the expensive part (up to 10 traceboxes):
	// re-probe at ~30Hz per folk, staggered at spawn, and not at all
	// beyond 1600u (past the 1400u pose LOD, unseen). Between probes
	// the cached steer is reused; TF_StepClear below still validates
	// every actual step, so nobody clips geometry on a stale steer.
	float pdist = 99999;
	if (localplayer)
		pdist = vlen(localplayer.origin - e.origin);
	if (pdist > 1600)
		steer = want;
	else if (time < e.tf_nextprobe)
		steer = e.tf_steer;
	else
	{
	// Probe rate by distance: near 30Hz, mid 15Hz, far 8Hz (segment
	// validation still guarantees no clipping between probes)
	e.tf_nextprobe = time + 0.033;
	if (pdist > 1200)
		e.tf_nextprobe = time + 0.125;
	else if (pdist > 700)
		e.tf_nextprobe = time + 0.067;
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
		tracebox(from, '-14 -14 -18', '14 14 18', from + dir * 72, TRUE, e);
		float blocked = (trace_fraction < 1 || trace_startsolid);
		if (blocked)
			blocked = !TF_WayClear(e.origin, dir, 54, 14, 56); // stairs or a slope?
		else
		{
			// knee-height probe for low walls/stalls the waist probe passes over
			from = e.origin + '0 0 14';
			tracebox(from, '-14 -14 -10', '14 14 10', from + dir * 72, TRUE, e);
			blocked = (trace_fraction < 1 || trace_startsolid);
			if (blocked) // a kerb, a step or rising ground is no obstacle
				blocked = !TF_WayClear(e.origin, dir, 54, 14, 56);
		}
		if (!blocked)
		{
			steer = want + off;
			break;
		}
		if (probe == 4)
		{
			// Boxed in: pause here, then pick a fresh waypoint
			e.tf_state = 1;
			e.tf_sitting = FALSE;
			e.tf_timer = time + 2 + random() * 4;
			return;
		}
	}
	e.tf_steer = steer;
	}
	// Sidestep the local player instead of walking through them
	if (localplayer)
	{
		vector pd = localplayer.origin - e.origin;
		pd_z = 0;
		if (vlen(pd) < 80)
		{
			float pyaw = atan2(pd_y, pd_x) * (180 / M_PI);
			if (fabs(Anim_Wrap180(pyaw - steer)) < 70)
				steer += (Anim_Wrap180(pyaw - steer) > 0) ? -55 : 55;
		}
	}
	float dyaw = Anim_Wrap180(steer - e.angles_y);
	e.angles_y += bound(-120 * frametime, dyaw, 120 * frametime);
	if (fabs(dyaw) < 60)
	{
		// Validated movement segment (trace budget): ground + hull
		// traces run once per ~0.1s segment, not per frame (at 165fps
		// a folk moves <0.5u/frame; 2 traces/frame/folk was pure waste).
		// The segment is a hull sweep, so walking it frame by frame
		// still cannot clip geometry; steering re-aims each segment.
		float spd = e.tf_speed * (1 + bound(0, weather_level, 1) * 0.7 + bound(0, storm_level, 1) * 0.5); // hurry in rain/storm
		vector seg = e.tf_step_to - e.origin;
		seg_z = 0;
		if (vlen(seg) < 1)
		{
			makevectors(e.angles);
			vector next = e.origin + v_forward * (spd * 0.1);
			float gz = TF_GroundZ(next);
			if (gz > e.origin_z + 20)
			{
				// Step-up too tall (wall/ledge/roof edge): don't teleport up,
				// pause and repath instead
				e.tf_state = 1;
				e.tf_sitting = FALSE;
				e.tf_timer = time + 1 + random() * 3;
				e.tf_step_to = e.origin;
				return;
			}
			next_z = gz;
			if (!TF_WalkClear(e.origin, next, 14, 56))
			{
				// Wall slide: axis-separated steps, else pause/repath.
				// Never enter geometry, whatever the steering probe said.
				vector slidex = [next_x, e.origin_y, e.origin_z];
				vector slidey = [e.origin_x, next_y, e.origin_z];
				slidex_z = TF_GroundZ(slidex); // slide endpoint, not the blocked one
				slidey_z = TF_GroundZ(slidey);
				if (TF_WalkClear(e.origin, slidex, 14, 56))
				{
					next = slidex;
					gz = slidex_z;
				}
				else if (TF_WalkClear(e.origin, slidey, 14, 56))
				{
					next = slidey;
					gz = slidey_z;
				}
				else
				{
					e.tf_state = 1;
					e.tf_sitting = FALSE;
					e.tf_timer = time + 1 + random() * 3;
					e.tf_step_to = e.origin;
					return;
				}
			}
			e.tf_step_to = next;
			e.tf_step_gz = gz;
			e.tf_step_from = e.origin;
			e.tf_step_gz0 = e.origin_z;
			seg = e.tf_step_to - e.origin;
			seg_z = 0;
		}
		float seglen = vlen(seg);
		if (seglen > 0)
		{
			float step = min(seglen, spd * frametime);
			e.origin += seg * (step / seglen);
			// Exact linear ground interpolation along the segment:
			// the old exponential ease lagged uphill (feet sunk into
			// slopes/steps) and floated downhill.
			vector segtot = e.tf_step_to - e.tf_step_from;
			segtot_z = 0;
			vector segdone = e.origin - e.tf_step_from;
			segdone_z = 0;
			float wantz = e.tf_step_gz;
			if (vlen(segtot) > 0)
				wantz = e.tf_step_gz0 + (e.tf_step_gz - e.tf_step_gz0) * bound(0, vlen(segdone) / vlen(segtot), 1);
			// Uphill: on the ground exactly. Downhill: fall cap so
			// ledge drops read as a step down, not a teleport.
			e.origin_z = max(wantz, e.origin_z - 260 * frametime);
		}
	}
	else
		e.tf_step_to = e.origin; // turning in place: drop stale segment

	if (e.frame != e.tf_fr_run)
	{
		e.frame = e.tf_fr_run;
		e.frame1time = 0;
	}
	// one cycle of the clip (a second) per stride, with the same hurry in rain and storm as the steps above
	e.frame1time += frametime * e.tf_speed * (1 + bound(0, weather_level, 1) * 0.7 + bound(0, storm_level, 1) * 0.5) / (TF_STRIDE * max(0.5, e.scale));
};

float tf_world_next;
float tf_world_ok;
void() TF_ResetAnimals;

// Distance from the player to a town (Elderfen includes its mill)
float(float t) TF_TownDist =
{
	vector c = TF_TownCentre(t);
	if (fabs(localplayer.origin_z - c_z) > TF_MAX_DZ)
		return 99999;
	float dist = vlen(localplayer.origin - c);
	if (t == TF_T_ELDERFEN)
		dist = min(dist, vlen(localplayer.origin - TF_MILL_CENTRE));
	return dist;
};

float tf_transition_next; // one folk arrives/leaves at a time, staggered
void() Townfolk_Update =
{
	// Only on the overworld, near town, toggle on
	float want = 0;
	if (autocvar_tremor_townfolk > 0 && localplayer)
	{
		if (time >= tf_world_next) // string ops 2Hz, not per frame
		{
			tf_world_next = time + 0.5;
			string wm = world.model;
			tf_world_ok = (substring(wm, strlen(wm) - 3, 3) == "hmp");
		}
		if (tf_world_ok)
		{
			if (tf_active)
			{
				if (TF_TownDist(tf_town) < TF_REMOVE_DIST)
					want = 1;
			}
			else
			{
				float t;
				for (t = 0; t < TF_TOWNS; t++)
				{
					if (TF_TownDist(t) >= TF_SPAWN_DIST)
						continue;
					want = 1;
					if (t != tf_town)
					{
						TF_ResetAnimals(); // the last town's dogs, cats and ravens
						tf_town = t;
					}
					break;
				}
			}
		}
	}

	if (!want)
	{
		if (tf_active)
			TF_Clear();
		return;
	}

	// Day/night + weather: full crowd by day, thin at dawn/dusk, almost
	// none at night or in a storm (folk head indoors). The count is a
	// target only: nobody blinks to reach it. Wanderers walk to a
	// door/edge and slip inside unobserved; standing folk (no walk
	// clip) wait until the camera can't see them; arrivals walk in
	// from a door the camera can't see. One transition every few
	// seconds, so dusk empties the street gradually, like real folk
	// heading home, instead of the whole crowd popping at once.
	float act = dn_w_day + 0.7 * (dn_w_dawn + dn_w_dusk) + 0.08 * dn_w_night;
	act *= (1 - 0.6 * bound(0, weather_level, 1)) * (1 - 0.85 * bound(0, storm_level, 1));
	float count = floor((TF_STANDING + bound(0, autocvar_tremor_townfolk_count, TF_MAX - TF_STANDING - TF_MILL)) * bound(0.05, act, 1));
	if (count < 1)
		count = 1;
	float millcount = floor(TF_MILL * bound(0, act, 1));
	float i;
	if (!tf_active)
	{
		// First spawn happens at TF_SPAWN_DIST, past the 1800 draw
		// cull, so setting the initial crowd is never seen.
		for (i = 0; i < TF_MAX - TF_MILL; i++)
		{
			tf_folk[i] = TF_Spawn(i);
			if (i >= count)
				tf_folk[i].tf_life = 4;
		}
		tf_active = TRUE;
		tf_transition_next = time + 4;
	}
	// Mill folk spawn when the player is near the mill (also past draw cull)
	if (tf_town == TF_T_ELDERFEN && vlen(localplayer.origin - TF_MILL_CENTRE) < TF_SPAWN_DIST)
	{
		for (i = TF_MAX - TF_MILL; i < TF_MAX; i++)
			if (!tf_folk[i])
			{
				tf_folk[i] = TF_Spawn(i);
				if (i - (TF_MAX - TF_MILL) >= millcount)
					tf_folk[i].tf_life = 4;
			}
	}

	// Staggered lifecycle transitions toward the target count
	if (time >= tf_transition_next)
	{
		tf_transition_next = time + 3 + random() * 5;
		float done = FALSE;
		// Pass 1: invisible transitions (standing folk unseen, arrivals
		// at an unseen door) - free, do those first
		for (i = 0; i < TF_MAX && !done; i++)
		{
			entity e = tf_folk[i];
			if (!e)
				continue;
			float desired;
			if (i >= TF_MAX - TF_MILL)
				desired = (i - (TF_MAX - TF_MILL) < millcount);
			else
				desired = (i < count);
			if (!desired && e.tf_life == 0 && e.tf_kind == 1 && TF_SafeHide(e.origin, 48))
			{
				e.tf_life = 4; // slipped away unobserved
				done = TRUE;
			}
			else if (desired && e.tf_life == 4)
			{
				if (e.tf_kind == 1)
				{
					if (TF_SafeHide(e.tf_home, 48))
					{
						e.origin = e.tf_home;
						e.angles_y = e.tf_home_yaw;
						e.tf_life = 0;
						done = TRUE;
					}
				}
				else
				{
					// Walk in from a door/edge the camera can't see
					// (their own if possible, else any unseen door;
					// if every door is watched, wait for a later slot)
					float canenter = TF_SafeHide(e.tf_exit, 48);
					if (!canenter && !e.tf_area)
					{
						float x;
						for (x = 0; x < TF_EXITS; x++)
							if (TF_SafeHide(TF_Exit(x), 48))
							{
								e.tf_exit = TF_Exit(x);
								e.tf_exit_z = TF_GroundZ(e.tf_exit);
								canenter = TRUE;
								break;
							}
					}
					if (canenter)
					{
					e.origin = e.tf_exit;
					e.tf_step_to = e.origin;
					e.tf_step_from = e.origin;
					e.tf_step_gz0 = e.origin_z;
					e.tf_step_gz = e.origin_z;
					if (e.tf_area)
						e.tf_target = TF_MILL_CENTRE + [(random() - 0.5) * 700, (random() - 0.5) * 700, 0];
					else
						e.tf_target = TF_Waypoint(floor(random() * TF_WAYPOINTS));
					e.tf_target = TF_ClearSpot(e.tf_target, 14, 56, 192);
					e.tf_sitting = FALSE;
					e.tf_state = 0;
					e.tf_timer = time + 45;
					e.tf_life = 2;
					done = TRUE;
					}
				}
			}
		}
		// Pass 2: a wanderer heads home (visible walk to the door is
		// the point - they only vanish once inside/unseen)
		for (i = 0; i < TF_MAX && !done; i++)
		{
			entity e = tf_folk[i];
			if (!e || e.tf_kind != 0 || e.tf_life != 0)
				continue;
			float desired;
			if (i >= TF_MAX - TF_MILL)
				desired = (i - (TF_MAX - TF_MILL) < millcount);
			else
				desired = (i < count);
			if (!desired)
			{
				if (TF_SafeHide(e.origin, 48))
					e.tf_life = 4; // already unobserved: no need to walk
				else
				{
					e.tf_target = e.tf_exit;
					e.tf_sitting = FALSE;
					e.tf_state = 0;
					e.tf_timer = time + 45;
					e.tf_step_to = e.origin;
					e.tf_life = 1;
				}
				done = TRUE;
			}
		}
		// Arrivals whose door is watched simply wait for a later slot:
		// a folk popping into a doorway in plain sight is exactly the
		// blink this replaces. Standing folk likewise stay put while
		// watched, even past their schedule.
	}

	for (i = 0; i < TF_MAX; i++)
	{
		entity e = tf_folk[i];
		if (!e)
			continue;
		float ismill = (i >= TF_MAX - TF_MILL);
		if (ismill && vlen(localplayer.origin - TF_MILL_CENTRE) > TF_REMOVE_DIST)
			continue; // mill folk only exist near the mill (spawned lazily above)
		if (e.tf_life == 4)
			continue; // indoors: no wander, pose or draw
		if (e.tf_kind == 0)
		{
			TF_Wander(e);
			setorigin(e, e.origin);
		}
		else
		{
			e.frame1time += frametime; // idle loop
			TF_Reground(e, 14, 56); // spawn seating may predate the town BSP
			setorigin(e, e.origin);
		}
		// LOD: far folk use plain frame blend - delete any built skeleton
		// so a frozen pose doesn't slide, and don't read its hand tag.
		// Draw cull 1800: past that folk are fogged specks, skip the
		// skinned draw (and its shadow pass) entirely.
		float tf_dist = vlen(localplayer.origin - e.origin);
		if (tf_dist < 1400)
			TF_Pose(e, tf_dist);
		else if (e.skeletonindex)
		{
			skel_delete(e.skeletonindex);
			e.skeletonindex = 0;
		}
		if (tf_dist < 1800)
			addentity(e);
		if (e.tf_prop && tf_dist < 1400)
		{
			if (e.tf_tag_hand > 0)
			{
				setorigin(e.tf_prop, gettaginfo(e, e.tf_tag_hand));
				e.tf_prop.angles = e.angles;
				addentity(e.tf_prop);
			}
		}
	}
};

// WoW-style ambient emotes: rarely, a nearby folk says/does something,
// shown as floating text over their head for a few seconds.
.string tf_emote;
.float tf_emote_until;
float tf_emote_next;

string(float i) TF_EmoteLine =
{
	// the odd numbered *actions* are shared, the talk is each town's own
	if (dn_w_night > 0.5 && tf_town != TF_T_AETHERION) // after dark: The Long Night
	{
		if (i == 0) return "You're out late.";
		if (i == 2) return "Did you hear that? No? Good.";
		if (i == 4) return "Shutters. Shutters. Who left the shutters?";
		if (i == 5) return "She was buried on a Tuesday.";
		if (i == 7) return "Don't whistle. Not now.";
		if (i == 8) return "Bats. It's only bats.";
		if (i == 10) return "If it knocks, count its fingers.";
		if (i == 11) return "Have you got any garlic? Any at all?";
		if (i == 13) return "A lady asked me the way. Very polite.";
		if (i == 14) return "Don't ask anybody in. Not even me.";
	}
	if (tf_town == TF_T_DUNEWATCH)
	{
		if (i == 0) return "Shade's worth more than gold today.";
		if (i == 2) return "The oasis is up again. Good year.";
		if (i == 4) return "Sand in my boots. Always sand.";
		if (i == 5) return "Yasmin drives a hard bargain.";
		if (i == 7) return "Don't walk the dunes after dark.";
		if (i == 8) return "Fill your waterskin before you go.";
		if (i == 10) return "They say there's a second oasis, hidden.";
		if (i == 11) return "Wind's turning. Sandstorm, maybe.";
		if (i == 13) return "Omar's hammer never stops.";
		if (i == 14) return "Dates! Fresh dates!";
	}
	if (tf_town == TF_T_FROSTHAVEN)
	{
		if (i == 0) return "Cold enough for you?";
		if (i == 2) return "Wolves were close last night.";
		if (i == 4) return "Erik says the woodpile's low.";
		if (i == 5) return "Hot stew at the hall tonight.";
		if (i == 7) return "Keep to the trail on the mountain.";
		if (i == 8) return "Mind the ice by the steps.";
		if (i == 10) return "The great tree's never lost a lantern.";
		if (i == 11) return "More snow on the way.";
		if (i == 13) return "You'll want a thicker cloak.";
		if (i == 14) return "Brigid has furs, if you've coin.";
	}
	if (tf_town == TF_T_AETHERION)
	{
		if (i == 0) return "The crystal sings today. Listen.";
		if (i == 2) return "You can see Elderfen from the edge.";
		if (i == 4) return "Don't lean on the railings.";
		if (i == 5) return "The air is thinner up here.";
		if (i == 7) return "First time in Aetherion?";
		if (i == 8) return "We don't talk about how it floats.";
		if (i == 10) return "The sanctum opens at dawn.";
		if (i == 11) return "Clouds below, sky above. Perfect.";
		if (i == 13) return "The towers were here before us.";
		if (i == 14) return "Even the ravens come up to visit.";
	}
	if (i == 0) return "Lovely day in Elderfen.";
	if (i == 1) return "*whistles a tune*";
	if (i == 2) return "Heard the mines are haunted again.";
	if (i == 3) return "*stretches*";
	if (i == 4) return "Toliver owes me a haircut.";
	if (i == 5) return "Fish stew for supper, again.";
	if (i == 6) return "*yawns*";
	if (i == 7) return "Bandits on the road, they say.";
	if (i == 8) return "Mind the fountain, it's slippery.";
	if (i == 9) return "*hums*";
	if (i == 10) return "Keldran's prices keep climbing.";
	if (i == 11) return "Rain's coming, I can feel it.";
	if (i == 12) return "*waves at a neighbour*";
	if (i == 13) return "Sarzac gives me the creeps.";
	if (i == 14) return "Fresh bread at dawn, don't be late.";
	return "*sighs contentedly*";
};

void() Townfolk_Emotes =
{
	if (!tf_active || !localplayer)
		return;
	if (time >= tf_emote_next)
	{
		tf_emote_next = time + 25 + random() * 35; // rare
		// pick a random folk near the player
		float start = floor(random() * TF_MAX);
		float j;
		for (j = 0; j < TF_MAX; j++)
		{
			entity e = tf_folk[(start + j) % TF_MAX];
			if (e && e.tf_life == 0 && vlen(e.origin - localplayer.origin) < 900)
			{
				e.tf_emote = TF_EmoteLine(floor(random() * 16));
				e.tf_emote_until = time + 4;
				break;
			}
		}
	}
	float i;
	for (i = 0; i < TF_MAX; i++)
	{
		entity e = tf_folk[i];
		if (!e || time >= e.tf_emote_until)
			continue;
		float dist = vlen(e.origin - localplayer.origin);
		if (dist > 1100)
			continue;
		vector head = e.origin + [0, 0, 84];
		traceline(localplayer.origin + [0, 0, 48], head, TRUE, world);
		if (trace_fraction < 1)
			continue;
		vector scr = project(head);
		if (scr_z <= 0)
			continue;
		vector sz = [13, 13];
		float alpha = bound(0, e.tf_emote_until - time, 1);
		scr_x -= stringwidth(e.tf_emote, FALSE, sz) * 0.5;
		scr_y -= 16;
		drawstring(scr + [1, 1], e.tf_emote, sz, '0 0 0', alpha * 0.85, 0);
		drawstring(scr, e.tf_emote, sz, '1 0.95 0.8', alpha, 0);
	}
};

// ----------------------------------------------------------------------------
// Town life extras (2026-12-22): folk reacting to the player,
// ravens at the fountain. (Window glow removed 2026-12-23 at
// Jeremy's request - see git history if it comes back.)
// ----------------------------------------------------------------------------

// Ravens at the fountain (CC0 OpenGameArt model, Teh_Bucket): peck/shuffle on the
// ground, flush and circle when the player gets close, land again.
#define TF_PIGEONS 3 // ravens. 7 until 2026-12-26, animals halved (12 -> 6 a town)
entity tf_pig[TF_PIGEONS];
float tf_pig_state[TF_PIGEONS]; // 0 ground, 1 flying, 2 landing (glide down)
float tf_pig_phase[TF_PIGEONS];
vector tf_pig_land[TF_PIGEONS]; // landing spot while state 2
float tf_pig_fr_stand; // cached clip indices (raven.glb: stand/fly)
float tf_pig_fr_fly;
float tf_pig_init;

// Perch spot on a ring around the fountain (150-240u out): outside the
// basin, on the plaza where they can be seen. The old square scatter
// put raven 0 in the far corner (TF_Rand(0) is 0) and others in the basin.
vector(float seed) TF_RavenSpot =
{
	float ang = TF_Rand(seed * 3.1 + 1.7) * 6.2832;
	// 215-275u: plaza (seat 76). The old 150-240 ring put most ravens
	// on the fountain rim (seat 108) or in the basin wall.
	float rad = 215 + TF_Rand(seed * 5.7 + 4.3) * 60;
	vector spot = TF_TOWN_CENTRE + [cos(ang) * rad, sin(ang) * rad, 0];
	return TF_ClearSpot(spot, 8, 16, 96);
};

void() TF_Pigeons =
{
	if (!localplayer || !tf_active)
		return;
	// Night roost without blinking: at dusk each raven (staggered
	// threshold) flushes and flies off to roost, vanishing only once
	// far/unseen; at dawn they fly back in and glide down. States:
	// 0 ground, 1 circling, 2 landing, 3 roosting hidden, 4 flying home.
	float i;
	if (!tf_pig_init)
	{
		tf_pig_init = TRUE;
		precache_model("models/raven.glb");
		for (i = 0; i < TF_PIGEONS; i++)
		{
			entity e = spawn();
			e.classname = "pigeon";
			e.solid = SOLID_NOT;
			e.drawmask = 0; // manual addentity only (MASK_ENGINE double-draws)
			e.worldlight = TRUE; // day / night lighting like everything else (they were near black next to a player)
			DayNight_ApplyLight(e);
			setmodel(e, "models/raven.glb");
			e.scale = 1; // raven pre-scaled in Blender (0.40m long, feet at origin)
			e.colormod = '1 1 1';
			e.origin = TF_RavenSpot(i + 1);
			e.tf_nextpose = time + i * 0.004; // stagger poses
			e.tf_nextchat = time + i * 0.036; // stagger ground traces
			tf_pig_fr_stand = frameforname(e.modelindex, "stand");
			tf_pig_fr_fly = frameforname(e.modelindex, "fly");
			if (tf_pig_fr_fly < 0)
				tf_pig_fr_fly = tf_pig_fr_stand; // model without a fly clip
			e.frame = tf_pig_fr_stand;
			tf_pig[i] = e;
			tf_pig_phase[i] = TF_Rand(i * 9.3) * 6.28;
		}
	}
	for (i = 0; i < TF_PIGEONS; i++)
	{
		entity e = tf_pig[i];
		if (!e || wasfreed(e))
		{
			// Engine freed a raven (map/node travel without a reset):
			// drop the flock and respawn clean next frame.
			float j;
			for (j = 0; j < TF_PIGEONS; j++)
			{
				if (tf_pig[j] && !wasfreed(tf_pig[j]))
					remove(tf_pig[j]);
				tf_pig[j] = world;
				tf_pig_state[j] = 0;
			}
			tf_pig_init = FALSE;
			return;
		}
		float dist = vlen(e.origin - localplayer.origin);
		float roost = (dn_w_night > 0.45 + i * 0.05);
		if (roost && (tf_pig_state[i] == 0 || tf_pig_state[i] == 2))
			tf_pig_state[i] = 4; // dusk: head home, don't blink out
		if (!roost && tf_pig_state[i] == 3 && time >= e.tf_nextvis)
		{
			// Dawn return: start high and far, fly in visibly
			e.tf_nextvis = time + 6 + i * 4; // stagger the flock
			e.origin = TF_TOWN_CENTRE + [-1100 - i * 120, 900, 620];
			tf_pig_state[i] = 2;
			tf_pig_land[i] = TF_RavenSpot(random() * 100 + i);
		}
		if (tf_pig_state[i] == 3)
		{
			if (roost)
				e.tf_nextvis = time + 6 + i * 5; // dawn return stagger
			continue; // roosting: no pose/draw
		}
		if (tf_pig_state[i] == 4)
		{
			if (e.frame != tf_pig_fr_fly)
			{
				e.frame = tf_pig_fr_fly;
				e.frame1time = 0;
			}
			vector roostpt = TF_TOWN_CENTRE + [-1100 - i * 120, 900, 620];
			vector rd = roostpt - e.origin;
			e.origin += normalize(rd) * min(vlen(rd), 340 * frametime);
			e.angles_y = atan2(rd_y, rd_x) * (180 / M_PI);
			e.frame1time += frametime;
			setorigin(e, e.origin);
			if (vlen(rd) < 60 || !TF_Seen(e.origin, 0))
			{
				tf_pig_state[i] = 3;
				e.tf_nextvis = time + i * 4; // dawn stagger offset
			}
			else if (dist < 1600)
			{
				TF_Pose(e, dist);
				addentity(e);
			}
			continue;
		}
		if (tf_pig_state[i] != 1 && dist < 150)
			tf_pig_state[i] = 1; // flush from ground or mid-landing
		if (roost && tf_pig_state[i] == 1)
			tf_pig_state[i] = 4;
		if (tf_pig_state[i] == 1)
		{
			if (e.frame != tf_pig_fr_fly)
			{
				e.frame = tf_pig_fr_fly;
				e.frame1time = 0;
			}
			tf_pig_phase[i] += frametime * 0.9;
			vector home = TF_TOWN_CENTRE + [cos(tf_pig_phase[i]) * 260, sin(tf_pig_phase[i]) * 260, 190 + sin(time * 2 + i) * 24];
			e.origin += (home - e.origin) * bound(0, frametime * 1.6, 1);
			e.angles_y = tf_pig_phase[i] * (180 / M_PI) + 90;
			e.frame1time += frametime; // fly clip at its own rate
			if (dist > 420 && random() < frametime * 0.25)
			{
				// Glide down to a chosen spot instead of teleporting
				// from circling flight straight to the ground.
				tf_pig_state[i] = 2;
				tf_pig_land[i] = TF_RavenSpot(random() * 100 + i);
			}
		}
		else if (tf_pig_state[i] == 2)
		{
			vector ld = tf_pig_land[i] - e.origin;
			float ldist = vlen(ld);
			if (ldist < 12)
			{
				tf_pig_state[i] = 0;
				e.origin = tf_pig_land[i];
				e.frame = tf_pig_fr_stand;
				e.frame1time = 0;
			}
			else
			{
				// Descend at a glide pace, slowing near the spot,
				// facing the direction of travel.
				float lspeed = bound(60, ldist * 1.2, 220);
				e.origin += normalize(ld) * min(ldist, lspeed * frametime);
				e.angles_y = atan2(ld_y, ld_x) * (180 / M_PI);
				e.frame1time += frametime;
			}
		}
		else
		{
			if (e.frame != tf_pig_fr_stand)
			{
				e.frame = tf_pig_fr_stand;
				e.frame1time = 0;
			}
			tf_pig_phase[i] += frametime * (0.6 + TF_Rand(i) * 0.5);
			e.origin_x += sin(tf_pig_phase[i] * 3.1) * 6 * frametime;
			e.origin_y += cos(tf_pig_phase[i] * 2.3) * 6 * frametime;
			// Ground trace at 4Hz staggered, not per frame per raven
			if (time >= e.tf_nextchat)
			{
				e.tf_nextchat = time + 0.25;
				e.origin_z = TF_GroundZ(e.origin);
			}
			// Slow meandering turns, not a continuous spin in place
			e.angles_y += sin(tf_pig_phase[i] * 0.7) * 25 * frametime;
			e.frame1time += frametime;
		}
		setorigin(e, e.origin);
		if (dist < 1600)
		{
			TF_Pose(e, dist);
			addentity(e);
		}
	}
};

// Folk react to the player passing close: face them, sometimes wave.
float tf_react_next;
float tf_react_scan;
void() TF_React =
{
	if (!localplayer || !tf_active || time < tf_react_scan)
		return;
	tf_react_scan = time + 0.1; // scan 10Hz, not per frame
	float i;
	for (i = 0; i < TF_MAX; i++)
	{
		entity e = tf_folk[i];
		if (!e || e.tf_kind != 0 || e.tf_life != 0)
			continue;
		vector d = localplayer.origin - e.origin;
		if (vlen(d) < 170 && e.tf_state == 1)
		{
			float wyaw = atan2(d_y, d_x) * (180 / M_PI);
			e.angles_y += bound(-9, Anim_Wrap180(wyaw - e.angles_y), 9); // 90deg/s over the 0.1s scan
			if (time >= tf_react_next && random() < 0.015 && time >= e.tf_emote_until) // ~0.15/s at 10Hz scan
			{
				e.tf_emote = "*waves*";
				if (random() < 0.4)
					e.tf_emote = "Morning!";
				e.tf_emote_until = time + 2.5;
				tf_react_next = time + 20; // not every folk, not often
			}
		}
	}
};


// Town dogs (Quaternius CC0 Shiba Inu + Husky, models/dog_*.glb):
// wander waypoints like folk, trot, pause to idle/eat, follow nobody.
#define TF_DOGS 3     // dogs first, then cats (5 until 2026-12-26)
#define TF_FIRSTCAT 2  // two dogs, one cat
entity tf_dog[TF_DOGS];
float tf_dog_init;

// Petting (Jeremy 2026-12-24): press the use key (+button3 / +use, GP_X on
// pad) near a town cat/dog. Animals are CSQC-local, so this is client-only:
// no server round-trip, other players see their own animals. Priority:
// NPC / bonfire / chest / door use wins -- the prompt is suppressed in
// Player_Screen when another use prompt is up, and TF_PetUseKey re-checks
// proximity/trace here before consuming the key, so the server's Player_Use
// still gets the press whenever something real is usable.
#define TF_PET_RANGE 100
float tf_pet_global_next; // anti-spam across animals

entity() TF_PetTarget =
{
	if (!localplayer || !tf_active || !tf_dog_init)
		return world;
	if (getstatf(STAT_HEALTH) <= 0)
		return world;
	entity best = world;
	float best_dist = TF_PET_RANGE;
	makevectors([0, view_angles_y, 0]); // yaw only: animals are at your feet
	float i;
	for (i = 0; i < TF_DOGS; i++)
	{
		entity e = tf_dog[i];
		if (!e || wasfreed(e) || e.tf_life != 0)
			continue;
		if (time < e.tf_pet_next)
			continue; // this one has had enough love for now
		vector d = e.origin - localplayer.origin;
		d_z = 0;
		float dist = vlen(d);
		if (dist > best_dist)
			continue;
		if (dist >= 1)
		{
			if ((normalize(d) * v_forward) < 0.35)
				continue; // roughly facing it
		}
		traceline(localplayer.origin + '0 0 48', e.origin + '0 0 16', TRUE, world);
		if (trace_fraction < 1)
			continue; // wall between you and the animal
		best = e;
		best_dist = dist;
	}
	return best;
};

// TRUE if a server-side use (NPC talk, bonfire rest, chest, door) is in
// range, mirroring the server checks loosely (Player_Use trace 72u +
// bonfire/chest proximity fallbacks). Client classnames: npc,
// treasure_chest, bonfires arrive as dlight with the bonfire model.
float() TF_ServerUseNear =
{
	float i;
	string names[2];
	names[0] = "npc";
	names[1] = "treasure_chest";
	makevectors([0, view_angles_y, 0]);
	for (i = 0; i < 2; i++)
	{
		entity e;
		for (e = world; (e = find(e, classname, names[i]));)
		{
			vector d = e.origin - localplayer.origin;
			d_z = 0;
			if (vlen(d) <= 110)
			{
				if (vlen(d) < 1 || (normalize(d) * v_forward) > 0.35)
					return TRUE;
			}
		}
	}
	entity e;
	for (e = world; (e = find(e, classname, "dlight"));)
	{
		if (modelnameforindex(e.modelindex) != "models/bonfire.glb")
			continue;
		vector d = e.origin - localplayer.origin;
		d_z = 0;
		if (vlen(d) <= 100)
		{
			if (vlen(d) < 1 || (normalize(d) * v_forward) > 0.35)
				return TRUE;
		}
	}
	// Door / button: same forward trace the server use does (72u, eye height)
	makevectors(view_angles);
	vector src = localplayer.origin + '0 0 48';
	traceline(src, src + v_forward * 72, TRUE, localplayer);
	if (trace_ent)
	{
		string cn = trace_ent.classname;
		if (cn == "func_rotate" || cn == "func_door" || cn == "func_button" || cn == "npc" || cn == "treasure_chest")
			return TRUE;
	}
	return FALSE;
};

// Use-key press from CSQC_InputEvent. TRUE = petted, consume the key so the
// server doesn't also answer "There's nothing there ...".
float() TF_PetUseKey =
{
	if (time < tf_pet_global_next)
		return FALSE;
	entity e = TF_PetTarget();
	if (!e)
		return FALSE;
	if (TF_ServerUseNear())
		return FALSE; // real use wins; let the press through
	tf_pet_global_next = time + 1;
	e.tf_pet_next = time + 8; // per-animal cooldown
	e.tf_pet_until = time + 2.5;
	e.tf_pet_fx = 0;
	e.tf_state = 1; // pause where it stands
	e.tf_timer = max(e.tf_timer, time + 3);
	e.tf_step_to = e.origin;
	// Happy sound: existing real CC0 clips (BigSoundBank), softer than ambient
	precache_sound("animals/cat_meow.wav");
	precache_sound("animals/dog_bark.wav");
	if (e.modelindex && modelnameforindex(e.modelindex) == "models/cat.glb")
		pointsound(e.origin + '0 0 16', "animals/cat_meow.wav", 0.35, ATTN_NORM);
	else
		pointsound(e.origin + '0 0 24', "animals/dog_bark.wav", 0.3, ATTN_NORM);
	return TRUE;
};

// Floating "<3" over a petted animal (2D pass, beside Townfolk_Emotes)
void() TF_PetEmotes =
{
	if (!tf_active || !localplayer || !tf_dog_init)
		return;
	float i;
	for (i = 0; i < TF_DOGS; i++)
	{
		entity e = tf_dog[i];
		if (!e || wasfreed(e) || time >= e.tf_pet_until)
			continue;
		vector head = e.origin + [0, 0, 44 + 6 * sin(time * 4 + i)];
		vector scr = project(head);
		if (scr_z <= 0)
			continue;
		vector sz = [14, 14];
		float alpha = bound(0, e.tf_pet_until - time, 1);
		scr_x -= stringwidth("<3", FALSE, sz) * 0.5;
		drawstring(scr + [1, 1], "<3", sz, '0 0 0', alpha * 0.85, 0);
		drawstring(scr, "<3", sz, '1 0.45 0.6', alpha, 0);
	}
};


void() TF_Dogs =
{
	if (!localplayer || !tf_active)
		return;
	float i;
	if (!tf_dog_init)
	{
		tf_dog_init = TRUE;
		for (i = 0; i < TF_DOGS; i++)
		{
			entity e = spawn();
			e.classname = "towndog";
			e.solid = SOLID_NOT;
			e.drawmask = 0; // manual addentity only (MASK_ENGINE double-draws)
			e.worldlight = TRUE; // day / night lighting like everything else (they were near black next to a player)
			DayNight_ApplyLight(e);
			string mdl = "models/dog_shiba.glb";
			if (i == 1 || tf_town == TF_T_FROSTHAVEN) mdl = "models/dog_husky.glb"; // sled dogs up north
			if (i >= TF_FIRSTCAT) mdl = "models/cat.glb"; // Maine Coon, Grab3D CC0
			precache_model(mdl);
			setmodel(e, mdl);
			e.scale = 1;
			e.origin = TF_ClearSpot(TF_Waypoint((i * 3) % TF_WAYPOINTS), 12, 30, 160);
			e.tf_state = 1;
			e.tf_timer = time + i * 4;
			e.tf_speed = 85 + i * 15;
			e.tf_fr_idle = frameforname(e.modelindex, "Idle");
			e.tf_fr_sit = frameforname(e.modelindex, "Eating");
			e.tf_fr_run = frameforname(e.modelindex, "Walk");
			e.tf_nextprobe = time + i * 0.007; // stagger probes
			e.tf_nextpose = time + i * 0.004; // stagger poses
			e.frame = e.tf_fr_idle;
			e.tf_step_to = e.origin;
			e.tf_step_from = e.origin;
			e.tf_step_gz0 = e.origin_z;
			e.tf_step_gz = e.origin_z;
			e.tf_nextground = time + i * 0.2; // stagger re-ground
			e.tf_life = 0;
			e.tf_exit = TF_ClearSpot(TF_Exit(floor(TF_Rand(i * 13.7 + 2) * TF_EXITS)), 12, 30, 160);
			e.tf_exit_z = e.tf_exit_z;
			e.tf_stuck_org = e.origin;
			e.tf_stuck_time = time + 6;
			e.tf_nextvis = time + 5 + i * 7; // staggered schedule checks
			tf_dog[i] = e;
		}
	}
	// Schedule: dogs head indoors at night/storm (one stays out),
	// cats are night creatures and stay. Same rule as folk: walk to
	// a door/edge, vanish only unseen, walk back in at dawn.
	float dogact = dn_w_day + 0.7 * (dn_w_dawn + dn_w_dusk) + 0.08 * dn_w_night;
	dogact *= (1 - 0.6 * bound(0, weather_level, 1)) * (1 - 0.85 * bound(0, storm_level, 1));
	for (i = 0; i < TF_DOGS; i++)
	{
		entity e = tf_dog[i];
		if (!e)
			continue;
		float desired = TRUE;
		if (i < TF_FIRSTCAT)
			desired = (dogact > 0.25 + i * 0.3); // staggered thresholds
		if (time >= e.tf_nextvis)
		{
			e.tf_nextvis = time + 6;
			if (!desired && e.tf_life == 0)
			{
				if (TF_SafeHide(e.origin, 16))
					e.tf_life = 4;
				else
				{
					e.tf_target = e.tf_exit;
					e.tf_state = 0;
					e.tf_timer = time + 45;
					e.tf_step_to = e.origin;
					e.tf_life = 1;
				}
			}
			else if (desired && e.tf_life == 4 && TF_SafeHide(e.tf_exit, 16))
			{
				e.origin = e.tf_exit;
				e.tf_step_to = e.origin;
				e.tf_step_from = e.origin;
				e.tf_step_gz0 = e.origin_z;
				e.tf_step_gz = e.origin_z;
				e.tf_target = TF_ClearSpot(TF_Waypoint(floor(random() * TF_WAYPOINTS)), 12, 30, 192);
				e.tf_state = 0;
				e.tf_timer = time + 45;
				e.tf_life = 2;
			}
			else if (e.tf_life == 3 && TF_SafeHide(e.origin, 16))
				e.tf_life = 4;
		}
		if (e.tf_life == 4)
			continue; // indoors
		if (time < e.tf_pet_until)
		{
			// Being petted: stay put, turn to face the player, happy
			// idle/eating clip, gentle scale pulse, heart sparkles
			// (health-potion effect reads pink/red). tf_timer was
			// pushed out on the press, so it resumes wandering after.
			e.tf_state = 1;
			e.tf_step_to = e.origin;
			vector pd = localplayer.origin - e.origin;
			float want_yaw = atan2(pd_y, pd_x) * (180 / M_PI);
			e.angles_y += bound(-180 * frametime, Anim_Wrap180(want_yaw - e.angles_y), 180 * frametime);
			e.scale = 1 + 0.03 * sin(time * 10 + i * 2);
			if (time >= e.tf_pet_fx)
			{
				e.tf_pet_fx = time + 0.35;
				pointparticles(PART_HEALTHPOTION, e.origin + [0, 0, 30]);
			}
		}
		else if (e.scale != 1)
			e.scale = 1;
		if (e.tf_state == 1)
		{
			e.tf_stuck_org = e.origin;
			e.tf_stuck_time = time + 6;
			TF_Reground(e, 12, 30); // paused dogs/cats must not stay sunk
			float clipfr = e.tf_fr_idle;
			if (i == 2)
				clipfr = e.tf_fr_sit; // Eating (dogs + cats)
			if (e.frame != clipfr)
			{
				e.frame = clipfr;
				e.frame1time = 0;
			}
			e.frame1time += frametime;
			if (time >= e.tf_timer && e.tf_life == 0)
			{
				e.tf_target = TF_ClearSpot(TF_Waypoint(floor(random() * TF_WAYPOINTS)), 12, 30, 192);
				e.tf_state = 0;
				e.tf_timer = time + 40;
			}
			else if (time >= e.tf_timer && (e.tf_life == 1 || e.tf_life == 2))
			{
				e.tf_state = 0; // boxed-in pause over, keep heading
				e.tf_timer = time + 45;
				e.tf_step_to = e.origin;
			}
		}
		else
		{
			vector d = e.tf_target - e.origin;
			d_z = 0;
			if (e.tf_life == 1 && vlen(d) < 64)
			{
				e.origin_z = TF_GroundZ(e.origin);
				e.tf_step_to = e.origin;
				e.tf_state = 1;
				e.tf_timer = time + 3600;
				if (TF_SafeHide(e.origin, 16))
					e.tf_life = 4;
				else
					e.tf_life = 3; // wait at the door unobserved
			}
			else if (vlen(d) < 56 || time >= e.tf_timer)
			{
				if (e.tf_life == 2)
					e.tf_life = 0;
				e.origin_z = TF_GroundZ(e.origin); // land exactly
				e.tf_step_to = e.origin;
				e.tf_state = 1;
				e.tf_timer = time + 4 + random() * 10;
			}
			else
			{
				// Progress watchdog, same as folk: corner-trapped
				// dogs/cats repath in 6s, not after the 40s give-up.
				if (time >= e.tf_stuck_time)
				{
					vector moved = e.origin - e.tf_stuck_org;
					moved_z = 0;
					e.tf_stuck_org = e.origin;
					e.tf_stuck_time = time + 6;
					if (vlen(moved) < 24)
					{
						e.tf_step_to = e.origin;
						if (e.tf_life == 1)
						{
							e.tf_exit = TF_ClearSpot(TF_Exit(floor(random() * TF_EXITS)), 12, 30, 160);
							e.tf_exit_z = e.tf_exit_z;
							e.tf_target = e.tf_exit;
							e.tf_timer = time + 45;
						}
						else
						{
							e.tf_state = 1;
							e.tf_timer = time + 1 + random() * 2;
						}
					}
				}
				float want = atan2(d_y, d_x) * (180 / M_PI);
				// Obstacle probe (same as folk), skipped beyond 1600u;
				// cached steer between probes, and TF_StepClear below
				// still validates every step. Probe rate tiers by
				// distance like the folk (was flat 30Hz to 1600u).
				float dog_pdist = vlen(localplayer.origin - e.origin);
				if (dog_pdist > 1600)
					e.tf_steer = want;
				else if (time < e.tf_nextprobe)
					want = e.tf_steer;
				else
				{
				e.tf_nextprobe = time + 0.033;
				if (dog_pdist > 1200)
					e.tf_nextprobe = time + 0.125;
				else if (dog_pdist > 700)
					e.tf_nextprobe = time + 0.067;
				float probe;
				for (probe = 0; probe < 5; probe++)
				{
					float off = 0;
					if (probe == 1) off = 50;
					if (probe == 2) off = -50;
					if (probe == 3) off = 100;
					if (probe == 4) off = -100;
					float pyaw = (want + off) * (M_PI / 180);
					vector pdir = [cos(pyaw), sin(pyaw), 0];
					vector pfrom = e.origin + '0 0 18';
					tracebox(pfrom, '-12 -12 -10', '12 12 10', pfrom + pdir * 64, TRUE, e);
					float pclear = (!trace_startsolid && trace_fraction >= 1);
					if (!pclear)
						pclear = TF_WayClear(e.origin, pdir, 54, 12, 30);
					if (pclear)
					{
						want += off;
						break;
					}
					if (probe == 4)
					{
						e.tf_state = 1;
						e.tf_timer = time + 2 + random() * 4;
					}
				}
				e.tf_steer = want;
				}
				e.angles_y += bound(-140 * frametime, Anim_Wrap180(want - e.angles_y), 140 * frametime);
				// Validated segment like folk: traces per 0.1s, not per frame
				vector seg = e.tf_step_to - e.origin;
				seg_z = 0;
				if (vlen(seg) < 1)
				{
					makevectors(e.angles);
					vector next = e.origin + v_forward * (e.tf_speed * 0.1);
					float gz = TF_GroundZ(next);
					next_z = gz;
					if (TF_WalkClear(e.origin, next, 12, 30))
					{
						e.tf_step_to = next;
						e.tf_step_gz = gz;
						e.tf_step_from = e.origin;
						e.tf_step_gz0 = e.origin_z;
						seg = e.tf_step_to - e.origin;
						seg_z = 0;
					}
					else
					{
						e.tf_state = 1;
						e.tf_timer = time + 2;
						e.tf_step_to = e.origin;
					}
				}
				float seglen = vlen(seg);
				if (seglen > 0 && e.tf_state == 0)
				{
					float step = min(seglen, e.tf_speed * frametime);
					e.origin += seg * (step / seglen);
					// Exact linear ground interpolation (see folk)
					vector segtot = e.tf_step_to - e.tf_step_from;
					segtot_z = 0;
					vector segdone = e.origin - e.tf_step_from;
					segdone_z = 0;
					float wantz = e.tf_step_gz;
					if (vlen(segtot) > 0)
						wantz = e.tf_step_gz0 + (e.tf_step_gz - e.tf_step_gz0) * bound(0, vlen(segdone) / vlen(segtot), 1);
					e.origin_z = max(wantz, e.origin_z - 260 * frametime);
				}
				if (e.frame != e.tf_fr_run)
				{
					e.frame = e.tf_fr_run;
					e.frame1time = 0;
				}
				e.frame1time += frametime * 1.4;
			}
		}
		setorigin(e, e.origin);
		float dogdist = vlen(localplayer.origin - e.origin);
		if (dogdist < 1600)
		{
			TF_Pose(e, dogdist);
			addentity(e);
		}
	}
	// Pet prompt for Player_Screen (suppressed there if a real use
	// prompt is up). Cheap: 5 animals, one LOS trace at most.
	entity pet = TF_PetTarget();
	if (pet)
	{
		Draw_PetUse = TRUE;
		Draw_PetCat = (modelnameforindex(pet.modelindex) == "models/cat.glb");
	}
};

// Ambient animal sounds (real CC0 recordings, clipped): dog bark +
// cat meow (BigSoundBank, CC0). Ravens are silent for now - they were
// cooing like pigeons, and there is no raven caw recording in the repo.
// Sparing by design: one global cooldown, low volume, only when the
// animal is reasonably near, quieter at night.
float tf_snd_next;
float tf_snd_init;
void() TF_AnimalSounds =
{
	if (!localplayer || !tf_active)
		return;
	if (!tf_snd_init)
	{
		tf_snd_init = TRUE;
		precache_sound("animals/dog_bark.wav");
		precache_sound("animals/cat_meow.wav");
		tf_snd_next = time + 20 + random() * 30;
	}
	if (time < tf_snd_next)
		return;
	// next sound in 35-90s (longer at night): ambience, not a zoo
	tf_snd_next = time + 35 + random() * 55 + dn_w_night * 60;
	entity e = world;
	if (tf_dog_init)
	{
		float i = min(floor(random() * TF_DOGS), TF_DOGS - 1); // random() can return 1
		e = tf_dog[i];
		if (e && e.tf_life == 0 && vlen(e.origin - localplayer.origin) < 900)
		{
			if (i >= TF_FIRSTCAT)
				pointsound(e.origin + '0 0 16', "animals/cat_meow.wav", 0.4, ATTN_NORM);
			else if (random() < 0.6) // barks are the most annoying: rarer
				pointsound(e.origin + '0 0 24', "animals/dog_bark.wav", 0.45, ATTN_NORM);
		}
	}
};


// Drop the dogs, cats and ravens: they respawn at the current town
void() TF_ResetAnimals =
{
	float i;
	tf_pig_init = FALSE;
	tf_dog_init = FALSE;
	for (i = 0; i < TF_PIGEONS; i++)
	{
		if (tf_pig[i] && !wasfreed(tf_pig[i]))
		{
			if (tf_pig[i].skeletonindex)
				skel_delete(tf_pig[i].skeletonindex);
			remove(tf_pig[i]);
		}
		tf_pig[i] = world;
		tf_pig_state[i] = 0;
	}
	for (i = 0; i < TF_DOGS; i++)
	{
		if (tf_dog[i] && !wasfreed(tf_dog[i]))
		{
			if (tf_dog[i].skeletonindex)
				skel_delete(tf_dog[i].skeletonindex);
			remove(tf_dog[i]);
		}
		tf_dog[i] = world;
	}
};

// World (re)load: drop every local town entity and flag so nothing stale
// survives map/node travel. Entities may already be freed by the engine.
void() Townfolk_Reset =
{
	float i;
	for (i = 0; i < TF_MAX; i++)
	{
		if (tf_folk[i] && !wasfreed(tf_folk[i]))
		{
			if (tf_folk[i].tf_prop && !wasfreed(tf_folk[i].tf_prop))
				remove(tf_folk[i].tf_prop);
			if (tf_folk[i].skeletonindex)
				skel_delete(tf_folk[i].skeletonindex);
			remove(tf_folk[i]);
		}
		tf_folk[i] = world;
	}
	tf_active = FALSE;
	TF_ResetAnimals();
};
