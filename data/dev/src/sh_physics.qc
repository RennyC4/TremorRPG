//
// Tremor player physics - shared by the server (SV_RunClientCommand) and client prediction
// (entity_predict), so both sides run exactly the same movement code.
//
// Replaces the engine's runstandardplayerphysics for walking. Standard Quake movement catches on
// the small edges between heightmap terrain triangles. This keeps the player on the ground and
// moves them along its surface (Tribes style), with a configurable maximum walkable slope.
// Swimming, levitating (MOVETYPE_FLY), noclip and dead players still use the engine physics.
//
// Ground is one of three kinds, by how steep it is (normal_z):
//   walk   normal_z >= tremor_maxslope               walk, run, jump as normal
//   slide  tremor_slidemin <= normal_z < maxslope    too steep to stand on: you slide down it, with
//                                                     drag capping the speed (tremor_slidespeed), and can
//                                                     steer sideways but not climb. Counts as ground for
//                                                     fall damage, so you don't "fall" down a steep hill.
//   wall   normal_z < tremor_slidemin                you fall
//
// Server cvars (sent to clients as stats so prediction uses the same values):
//   tremor_physics       1 = use this physics, 0 = engine physics for everyone
//   tremor_maxslope      lowest ground normal_z that counts as walkable (0.7 = Quake ~45 deg, 0.35 = ~69 deg, default)
//   tremor_stepheight    tallest ledge you can step onto
//   tremor_slidemin      lowest normal_z you can slide on, steeper is a wall you fall off (0.1 = ~84 deg, default)
//   tremor_slidespeed    top sliding speed (on a near vertical slope; gentler slopes top out a bit lower)
//   tremor_slidecontrol  how much sideways speed you can steer with while sliding
// It also uses the engine's sv_gravity, sv_friction, sv_accelerate and sv_stopspeed.
//

#ifdef CSQC
// Fields the server has built in but the client doesn't
.float maxspeed;
.float watertype;
#endif

#define PM_MAXCLIPPLANES 5

// Gap kept above non-world solids (players, monsters, other entities) when landing or resting on
// them. FTE's box hull treats the upper face as empty at exact contact but the lower face as solid,
// so two boxes resting exactly touch make the lower box's traces start solid and freeze it.
// Lifting the upper box by one network quantum keeps both boxes' traces clear.
#define PM_ENTITY_GAP 0.25

// How much of the step height counts in the air (PM_StepSlideMove)
#define PM_AIRSTEP 0.67

// .climbing: 1 = going up a wall, 2 = getting over its edge (PM_MantleMove). Networked, so prediction does the same.
#define CLIMB_WALL 1
#define CLIMB_MANTLE 2
// Input button (+button6, otherwise unused) the client holds in its movement commands while the jump key and forward are
// down: "climb if there's a wall". Set in CSQC_Input_Frame (cl_player.qc), read in SV_RunClientCommand (sv_player.qc) and
// by the prediction (entity_predict_from, cl_defs.qc). Commands are resent when packets get lost, and both sides move the
// player with the same code, so lag no longer costs height.
#define INPUT_CLIMB 32
#define CLIMB_REST 3          // seconds without climbing after running out of stamina on a wall
#define PM_CLIMB_DECAY 150    // units / s^2 the climbing speed drops while nothing renews it
#define PM_MANTLE_UP 125      // units / s up the last bit of the wall
#define PM_MANTLE_FORWARD 130 // units / s over the edge

#define PM_GROUND_NONE 0
#define PM_GROUND_WALK 1
#define PM_GROUND_SLIDE 2

// Bits of the player's network flags byte (Player_NetFlags in sv_player.qc, read in cl_main.qc)
#define PMNET_ONGROUND 1
#define PMNET_CLIENT 2
#define PMNET_SLIDING 4

float pm_enabled;
float pm_maxslope;
float pm_stepheight;
float pm_gravity;
float pm_friction;
float pm_accelerate;
float pm_stopspeed;
float pm_slidemin;
float pm_slidespeed;
float pm_slidecontrol;

vector pm_groundnormal;
entity pm_groundent;
float pm_impact; // fastest speed into a ground or slide surface the last move ran into

.float pm_sliding;   // on a slide surface at the end of the last physics tick (networked, PMNET_SLIDING)
.float pm_landed;    // landed (on ground or a slide) since fall damage last looked, see FallDamage_Update
.float pm_landspeed; // how hard that landing was (PM_LandImpact)

void() PM_ClampVars =
{
	if (pm_maxslope < 0.1)
		pm_maxslope = 0.1;
	if (pm_maxslope > 0.99)
		pm_maxslope = 0.99;
	if (pm_stepheight < 0)
		pm_stepheight = 0;
	if (pm_slidemin < 0.01)
		pm_slidemin = 0.01;
	if (pm_slidemin > pm_maxslope)
		pm_slidemin = pm_maxslope; // = no slide range, steeper than walkable is a wall
	if (pm_slidespeed < 0)
		pm_slidespeed = 0;
	if (pm_slidecontrol < 0)
		pm_slidecontrol = 0;
};

#ifdef SSQC
// cvar value, or the default when the cvar doesn't exist or is empty
float(string name, float def) PM_Cvar =
{
	string v = cvar_string(name);
	if (v == "")
		return def;
	return stof(v);
};

// Server: read the settings once per frame (StartFrame). These globals are also sent to every client as stats.
void() PM_UpdateVars =
{
	pm_enabled = PM_Cvar("tremor_physics", 1);
	pm_maxslope = PM_Cvar("tremor_maxslope", 0.35);
	pm_stepheight = PM_Cvar("tremor_stepheight", 18);
	pm_gravity = PM_Cvar("sv_gravity", 800);
	pm_friction = PM_Cvar("sv_friction", 4);
	pm_accelerate = PM_Cvar("sv_accelerate", 10);
	pm_stopspeed = PM_Cvar("sv_stopspeed", 100);
	pm_slidemin = PM_Cvar("tremor_slidemin", 0.1);
	pm_slidespeed = PM_Cvar("tremor_slidespeed", 400);
	pm_slidecontrol = PM_Cvar("tremor_slidecontrol", 120);
	PM_ClampVars();
};

// Called from worldspawn: send the settings to every client
void() PM_RegisterStats =
{
	globalstat(STAT_PM_ENABLED, EV_FLOAT, "pm_enabled");
	globalstat(STAT_PM_MAXSLOPE, EV_FLOAT, "pm_maxslope");
	globalstat(STAT_PM_STEPHEIGHT, EV_FLOAT, "pm_stepheight");
	globalstat(STAT_PM_GRAVITY, EV_FLOAT, "pm_gravity");
	globalstat(STAT_PM_FRICTION, EV_FLOAT, "pm_friction");
	globalstat(STAT_PM_ACCELERATE, EV_FLOAT, "pm_accelerate");
	globalstat(STAT_PM_STOPSPEED, EV_FLOAT, "pm_stopspeed");
	globalstat(STAT_PM_SLIDEMIN, EV_FLOAT, "pm_slidemin");
	globalstat(STAT_PM_SLIDESPEED, EV_FLOAT, "pm_slidespeed");
	globalstat(STAT_PM_SLIDECONTROL, EV_FLOAT, "pm_slidecontrol");
};
#else
// Client: the server's settings arrive as stats (all 0 until the first stats arrive = engine physics)
void() PM_UpdateVars =
{
	pm_enabled = getstatf(STAT_PM_ENABLED);
	pm_maxslope = getstatf(STAT_PM_MAXSLOPE);
	pm_stepheight = getstatf(STAT_PM_STEPHEIGHT);
	pm_gravity = getstatf(STAT_PM_GRAVITY);
	pm_friction = getstatf(STAT_PM_FRICTION);
	pm_accelerate = getstatf(STAT_PM_ACCELERATE);
	pm_stopspeed = getstatf(STAT_PM_STOPSPEED);
	pm_slidemin = getstatf(STAT_PM_SLIDEMIN);
	pm_slidespeed = getstatf(STAT_PM_SLIDESPEED);
	pm_slidecontrol = getstatf(STAT_PM_SLIDECONTROL);
	PM_ClampVars();
};
#endif

// Client prediction: put back the server's ground state (the network flags byte) before replaying
// inputs, because the physics reads last tick's ground state to tell "still walking" from "landing".
void(entity e, float netflags) PM_SetNetFlags =
{
	if (netflags & PMNET_ONGROUND)
		e.flags |= FL_ONGROUND;
	else
		e.flags &= ~FL_ONGROUND;
	e.pm_sliding = (netflags & PMNET_SLIDING) ? TRUE : FALSE;
};

vector(vector a, vector b) PM_Cross =
{
	return [a_y * b_z - a_z * b_y, a_z * b_x - a_x * b_z, a_x * b_y - a_y * b_x];
};

// Remove the part of vel going into the plane
vector(vector vel, vector normal, float overbounce) PM_ClipVelocity =
{
	float backoff = (vel * normal) * overbounce;
	vel = vel - normal * backoff;

	if (vel_x > -0.1 && vel_x < 0.1)
		vel_x = 0;
	if (vel_y > -0.1 && vel_y < 0.1)
		vel_y = 0;
	if (vel_z > -0.1 && vel_z < 0.1)
		vel_z = 0;

	return vel;
};

// What kind of ground a surface normal is
float(float nz) PM_GroundKind =
{
	if (nz >= pm_maxslope)
		return PM_GROUND_WALK;
	if (nz >= pm_slidemin)
		return PM_GROUND_SLIDE;
	return PM_GROUND_NONE;
};

// What is under the player within dist units? Returns PM_GROUND_*, sets pm_groundnormal / pm_groundent.
//
// A box resting on the edge between two terrain triangles (or on a brush edge) can report the edge's
// normal, which is much steeper than either surface. That used to make the player "fall" for a frame
// on bumpy ground, which turned off stepping and was the main cause of getting stuck on small rises.
// So when the box reports something too steep to walk on, look straight down under the middle and the
// four corners of the feet and use the flattest surface that's really there.
//
// Cached: one physics tick asks this up to four times, and the first ask of a tick is from the spot where the
// last tick's final ask was made. When the answer was the world (terrain / map brushes, which don't move) and
// the box is in exactly the same place with the same size, the answer can't have changed, so it's reused.
// Players standing still then cost no traces at all, and moving players save one or two boxes (and up to
// ten foot traces on terrain edges) per tick. That's per input packet per player on the server, and per
// replayed input per frame in client prediction. Server and client cache the same way, so prediction stays exact.
.vector pm_gc_org;    // where the cached answer was traced from
.vector pm_gc_mins;
.vector pm_gc_maxs;
.float pm_gc_dist;    // 0 = nothing cached
.vector pm_gc_normal; // the ground's normal there

float(entity e, float dist) PM_GroundTrace =
{
	if (e.pm_gc_dist == dist && e.origin == e.pm_gc_org && e.mins == e.pm_gc_mins && e.maxs == e.pm_gc_maxs)
	{
		float ckind = PM_GroundKind(e.pm_gc_normal_z);
		if (ckind != PM_GROUND_NONE)
		{
			pm_groundnormal = e.pm_gc_normal;
			pm_groundent = world;
		}
		return ckind;
	}
	e.pm_gc_dist = 0;

	tracebox(e.origin, e.mins, e.maxs, e.origin - [0, 0, dist], MOVE_NORMAL, e);

	if (trace_startsolid || trace_fraction == 1)
		return PM_GROUND_NONE;

	vector n = trace_plane_normal;
	entity ge = trace_ent;

	if (n_z < pm_maxslope)
	{
		vector feet = trace_endpos;
		feet_z = feet_z + e.mins_z;
		vector p;
		float i;

		for (i = 0; i < 5; i++)
		{
			p = feet;
			if (i == 1)      { p_x += e.mins_x + 1; p_y += e.mins_y + 1; }
			else if (i == 2) { p_x += e.maxs_x - 1; p_y += e.mins_y + 1; }
			else if (i == 3) { p_x += e.mins_x + 1; p_y += e.maxs_y - 1; }
			else if (i == 4) { p_x += e.maxs_x - 1; p_y += e.maxs_y - 1; }

			// from 1 unit above the feet to 4 below
			traceline(p + '0 0 1', p - '0 0 4', MOVE_NORMAL, e);
			if (!trace_startsolid && trace_fraction < 1 && trace_plane_normal_z > n_z)
			{
				n = trace_plane_normal;
				ge = trace_ent;
			}
		}
	}

	// only the world is cached: an entity underneath (a platform, another player, a felled tree) can move or go away
	if (ge == world)
	{
		e.pm_gc_org = e.origin;
		e.pm_gc_mins = e.mins;
		e.pm_gc_maxs = e.maxs;
		e.pm_gc_normal = n;
		e.pm_gc_dist = dist;
	}

	float kind = PM_GroundKind(n_z);
	if (kind != PM_GROUND_NONE)
	{
		pm_groundnormal = n;
		pm_groundent = ge;
	}
	return kind;
};

// Last position where the player wasn't stuck, used if nothing else frees them
.vector pm_safeorigin;
.float pm_safevalid;

// Terrain collision can leave the player slightly inside the ground, which blocks all movement.
// Try straight up first, then up and outward in 8 directions at growing distances: on a steep slope
// the nearest free space is out from the slope, not straight up. If nothing works, go back to the last
// position where they weren't stuck. World only, so overlapping a monster doesn't pop you around.
.vector pm_safemins; // complete hull used when pm_safeorigin was checked
.vector pm_safemaxs;
.vector pm_snap_org;  // where the stick-to-ground snap last left the player (Tremor_PlayerPhysics)
.vector pm_snap_mins;
.vector pm_snap_maxs;
void(entity e) PM_Unstick =
{
	// Already checked free at exactly this spot with this box: the world doesn't move, so it still is.
	// (A standing player used to pay for this trace on every input packet.)
	if (e.pm_safevalid && e.origin == e.pm_safeorigin && e.mins == e.pm_safemins && e.maxs == e.pm_safemaxs)
		return;

	tracebox(e.origin, e.mins, e.maxs, e.origin, MOVE_NOMONSTERS, e);
	if (!trace_startsolid)
	{
		e.pm_safeorigin = e.origin;
		e.pm_safemins = e.mins;
		e.pm_safemaxs = e.maxs;
		e.pm_safevalid = TRUE;
		return;
	}

	float dist = 1;
	float d;
	float ang;
	vector dir;
	vector tryorg;

	while (dist <= 24)
	{
		for (d = 0; d < 9; d++)
		{
			if (d == 0)
				dir = '0 0 1';
			else
			{
				ang = (d - 1) * 45 * 0.0174533; // 45 degree steps, in radians
				dir = normalize([cos(ang), sin(ang), 1]);
			}

			tryorg = e.origin + dir * dist;
			tracebox(tryorg, e.mins, e.maxs, tryorg, MOVE_NOMONSTERS, e);
			if (!trace_startsolid)
			{
				e.origin = tryorg;
				e.pm_safeorigin = tryorg;
				e.pm_safemins = e.mins;
				e.pm_safemaxs = e.maxs;
				e.pm_safevalid = TRUE;
				return;
			}
		}

		if (dist < 16)
			dist = dist * 2; // 1, 2, 4, 8, 16
		else
			dist = dist + 8; // 24
	}

	// still stuck: back to the last free spot
	if (e.pm_safevalid)
	{
		tracebox(e.pm_safeorigin, e.mins, e.maxs, e.pm_safeorigin, MOVE_NOMONSTERS, e);
		if (!trace_startsolid)
		{
			e.origin = e.pm_safeorigin;
			e.velocity = '0 0 0';
		}
		else
			e.pm_safevalid = FALSE; // the old hull no longer fits here
	}
};

// Free the player from an overlap with a non-world solid (a monster/player landing on their head,
// a monster rising into their feet, a noclip enemy passing through). PM_Unstick only resolves world
// overlap; without this, a trace that starts inside another character reports allsolid and the
// player's velocity is zeroed forever. Search straight up (penetration from below) then horizontally
// (an entity standing on the player's head, where lifting would only push further into it), always
// verifying the path does not cross world geometry and the destination is free of everything.
void(entity e) PM_UnstickEntity =
{
	tracebox(e.origin, e.mins, e.maxs, e.origin, MOVE_NORMAL, e);
	if (!trace_startsolid)
		return;

	float dist = PM_ENTITY_GAP;
	float d;
	float ang;
	vector dir;
	vector tryorg;

	while (dist <= 64)
	{
		for (d = 0; d < 9; d++)
		{
			if (d == 0)
				dir = '0 0 1';
			else
			{
				ang = (d - 1) * 45 * 0.0174533;
				dir = [cos(ang), sin(ang), 0];
			}

			tryorg = e.origin + dir * dist;
			// Reachable through empty world space (do not teleport through walls/terrain)
			tracebox(e.origin, e.mins, e.maxs, tryorg, MOVE_NOMONSTERS, e);
			if (!trace_startsolid)
			{
				if (trace_fraction == 1)
				{
					// And free of entities at the destination
					tracebox(tryorg, e.mins, e.maxs, tryorg, MOVE_NORMAL, e);
					if (!trace_startsolid)
					{
						e.origin = tryorg;
						e.pm_safeorigin = tryorg;
						e.pm_safemins = e.mins;
						e.pm_safemaxs = e.maxs;
						e.pm_safevalid = TRUE;
						return;
					}
				}
			}
		}

		if (dist < 16)
			dist = dist * 2; // 0.25, 0.5, 1, 2, 4, 8, 16
		else if (dist < 32)
			dist = 32;
		else
			dist = dist + 8; // 40, 48, 56, 64
	}
};

// How hard a landing on a surface is, for fall damage: the speed straight into it. Landing on a slide
// surface also counts half of the speed along it above the top slide speed, so a long drop onto a steep
// slope still hurts (less than onto flat ground), while stepping or jumping onto one doesn't.
float(vector vel, vector n) PM_LandImpact =
{
	float into = -(vel * n);
	if (into < 0)
		into = 0;
	if (n_z < pm_maxslope)
	{
		float along = vlen(vel - n * (vel * n)) - pm_slidespeed;
		if (along > 0)
			into = into + along * 0.5;
	}
	return into;
};

// Trees, ore, chests and NPCs: things that stand still and have a square hitbox round something round.
// Players and monsters are left out, so holding forward in a fight doesn't slide you round your target.
float(entity ent) PM_IsScenery =
{
	if (ent == world || ent.solid != SOLID_SLIDEBOX)
		return FALSE;
	return (ent.classname != "monster" && ent.classname != "player" && ent.classname != "ally");
};

// Ran into the flat side of a scenery hitbox: go round it instead of stopping dead. Keeps the speed along the
// side, and turns most of the speed into it towards the nearer corner (or the way you were already going).
#define PM_ROUND_KEEP 0.8
vector(entity e, entity ent, vector vel, vector n) PM_RoundScenery =
{
	float into = -(vel * n);
	if (into <= 0)
		return vel;
	vector side = [-n_y, n_x, 0]; // along the side, flat
	float along = vel * side;
	float dir;
	if (fabs(along) > into * 0.25)
		dir = (along > 0) ? 1 : -1;
	else
	{
		vector c = ent.origin + (ent.mins + ent.maxs) * 0.5;
		dir = ((e.origin - c) * side >= 0) ? 1 : -1;
	}
	float sp = vlen([vel_x, vel_y, 0]) * PM_ROUND_KEEP;
	if (fabs(along) > sp)
		sp = fabs(along);
	vector v = side * (dir * sp) + n * 0.5; // a touch away from the side, so the next trace starts clear
	v_z = vel_z;
	return v;
};

// Running or landing on ground you can walk on: keep your speed and turn it along the ground, instead of losing
// the part that points into the slope. Falling speed doesn't count, only the speed over the ground.
vector(vector vel, vector clipped, vector n) PM_KeepGroundSpeed =
{
	vector h = vel;
	if (h_z < 0)
		h_z = 0;
	float sp = vlen(h);
	vector along = h - n * (h * n);
	float al = vlen(along);
	if (al < 1 || al < sp * 0.2)
		return clipped; // straight into it, nothing to turn
	along = along * (sp / al) + n * 0.1;
	if (vlen(along) > vlen(clipped))
		return along;
	return clipped; // falling onto a downhill already gives more
};

// Wedged between surfaces: the way out that goes down the most, along the crease of any two of them. '0 0 0' if there is none.
vector pm_planes[PM_MAXCLIPPLANES];
vector(float num) PM_WayDown =
{
	vector best = '0 0 0';
	float i, j, k, s, len, ok;
	for (i = 0; i < num; i++)
	{
		for (j = i; j < num; j++)
		{
			vector d;
			if (i == j)
			{
				d = pm_planes[i];
				d = '0 0 -1' + d * d_z; // straight down that surface
			}
			else
				d = PM_Cross(pm_planes[i], pm_planes[j]);
			len = vlen(d);
			if (len < 0.01)
				continue;
			d = d * (1 / len);
			for (s = 0; s < 2; s++)
			{
				if (d_z < best_z - 0.001)
				{
					ok = TRUE;
					for (k = 0; k < num; k++)
						if (d * pm_planes[k] < -0.01)
							ok = FALSE;
					if (ok)
						best = d;
				}
				d = d * -1;
			}
		}
	}
	return best;
};

// Quake's SV_FlyMove: move along velocity for dt, sliding along anything hit.
// Returns bit 1 if a walkable floor was hit, bit 2 if something too steep to walk on (wall / ledge).
// Also keeps pm_impact: the fastest speed into any ground or slide surface hit (for fall damage).
float pm_moveground; // the player was on the ground or a slide when this move started
float(entity e, float dt) PM_SlideMove =
{
	float numplanes = 0;
	vector primal_velocity = e.velocity;
	vector original_velocity = e.velocity;
	vector new_velocity = '0 0 0';
	float time_left = dt;
	float blocked = 0;
	float bump;
	float i;
	float j;
	float into;

	for (bump = 0; bump < 4; bump++)
	{
		if (e.velocity == '0 0 0')
			break;

		tracebox(e.origin, e.mins, e.maxs, e.origin + e.velocity * time_left, MOVE_NORMAL, e);
		if (trace_startsolid)
		{
			// Started inside something. Get out of it and carry on with the same speed: this used to stop you dead.
			// (The trace can name the world even when it's a tree or a creature you're in, so look at both.)
			e.pm_safevalid = (e.pm_safevalid && e.origin != e.pm_safeorigin); // "this spot is free" was wrong
			PM_Unstick(e);
			PM_UnstickEntity(e);
			tracebox(e.origin, e.mins, e.maxs, e.origin + e.velocity * time_left, MOVE_NORMAL, e);

			// Terrain can say "free" for standing at a spot but "solid" for any move from it (the feet exactly on a
			// triangle edge). A hair higher is clear; the snap to the ground puts you back down after the move.
			vector lift = e.origin;
			float up;
			for (up = 0.25; trace_startsolid && up < 5; up = up * 2)
			{
				vector lifted = lift + [0, 0, up];
				tracebox(lifted, e.mins, e.maxs, lifted + e.velocity * time_left, MOVE_NORMAL, e);
				if (!trace_startsolid)
					e.origin = lifted;
			}
		}

		if (trace_allsolid)
		{
			e.velocity = '0 0 0';
			return 3;
		}

		if (trace_fraction > 0)
		{
			e.origin = trace_endpos;
			original_velocity = e.velocity;
			numplanes = 0;
		}

		if (trace_fraction == 1)
			break;

		if (trace_plane_normal_z >= pm_maxslope)
		{
			blocked |= 1;
			// Resting on a player/monster/prop: keep a small gap so the lower box's box trace does
			// not start on its lower (solid) face and freeze its movement.
			if (trace_ent != world)
				e.origin_z = e.origin_z + PM_ENTITY_GAP;
		}
		else
			blocked |= 2;

		if (trace_plane_normal_z >= pm_slidemin)
		{
			into = PM_LandImpact(e.velocity, trace_plane_normal);
			if (into > pm_impact)
				pm_impact = into;
		}

		time_left -= time_left * trace_fraction;

		if (numplanes >= PM_MAXCLIPPLANES)
		{
			e.velocity = '0 0 0';
			return 3;
		}

		pm_planes[numplanes] = trace_plane_normal;
		numplanes++;

		// a tree trunk or the like: round it
		if (trace_ent != world && fabs(trace_plane_normal_z) < 0.1 && PM_IsScenery(trace_ent))
		{
			new_velocity = PM_RoundScenery(e, trace_ent, original_velocity, trace_plane_normal);
			for (j = 0; j < numplanes - 1; j++)
			{
				if (new_velocity * pm_planes[j] < 0)
					break;
			}
			if (j == numplanes - 1)
			{
				e.velocity = new_velocity;
				original_velocity = new_velocity;
				primal_velocity = new_velocity;
				continue;
			}
		}

		// find a velocity that runs along every plane we're touching
		for (i = 0; i < numplanes; i++)
		{
			new_velocity = PM_ClipVelocity(original_velocity, pm_planes[i], 1.001); // slightly away from the plane so we never sink into it
			vector pn = pm_planes[i];
			if (pn_z >= pm_maxslope)
				new_velocity = PM_KeepGroundSpeed(original_velocity, new_velocity, pm_planes[i]);
			for (j = 0; j < numplanes; j++)
			{
				if (j != i && new_velocity * pm_planes[j] < 0)
					break;
			}
			if (j == numplanes)
				break;
		}

		if (i != numplanes)
			e.velocity = new_velocity;
		else
		{
			// stuck in a crease between two planes, slide along it
			// The crease direction must be a unit vector: the raw cross product has length sin(angle between the
			// planes), so using it as is scaled the speed by sin^2. Two terrain triangles meeting at a shallow valley
			// or ridge line (or a steep gully) took most of your speed every time you touched both, which is what made
			// bumpy terrain feel sticky.
			vector crease = '0 0 0';
			float creaselen = 0;
			if (numplanes == 2)
			{
				crease = PM_Cross(pm_planes[0], pm_planes[1]);
				creaselen = vlen(crease);
			}
			if (creaselen >= 0.001)
			{
				crease = crease * (1 / creaselen);
				new_velocity = crease * (crease * original_velocity);
			}
			else
				new_velocity = '0 0 0';

			// Nowhere to go that way. In the air, slide down out of the pocket instead of hanging there.
			if (new_velocity * primal_velocity <= 0 || new_velocity == '0 0 0')
			{
				new_velocity = '0 0 0';
				if (!pm_moveground)
				{
					vector down = PM_WayDown(numplanes);
					float fall = original_velocity * down;
					if (down != '0 0 0' && fall > 0)
						new_velocity = down * fall;
				}
				e.velocity = new_velocity;
				if (new_velocity == '0 0 0')
					break;
				primal_velocity = new_velocity;
				continue;
			}
			e.velocity = new_velocity;
		}

		// don't bounce back the way we came
		if (e.velocity * primal_velocity <= 0)
		{
			e.velocity = '0 0 0';
			break;
		}
	}

	return blocked;
};

// Slide move, and when it bumps into anything, also try the move stepped up and keep whichever got further.
// (It used to try stepping only after hitting something too steep to walk on. Terrain triangle edges and
// small lips often report a walkable normal, which slid you sideways or upward and cost you your speed
// instead of letting you step over: that's the "stuck on a small incline" case.)
void(entity e, float dt, float onground) PM_StepSlideMove =
{
	vector oldorg = e.origin;
	vector oldvel = e.velocity;

	pm_moveground = onground;
	float clip = PM_SlideMove(e, dt);

	float stepup = pm_stepheight;
	if (!onground)
	{
		// In the air, catching a lip with your feet used to kill your speed. Near the top of a jump or falling,
		// small lips are stepped onto as well. Not while climbing: that has its own way over an edge (PM_MantleMove).
		if (!(clip & 2) || oldvel_z > 100 || e.climbing)
			return;
		stepup = pm_stepheight * PM_AIRSTEP;
	}
	if (!clip || stepup <= 0)
		return;

	vector nosteporg = e.origin;
	vector nostepvel = e.velocity;

	// try the same move from a raised position
	e.origin = oldorg;
	e.velocity = oldvel;

	tracebox(e.origin, e.mins, e.maxs, e.origin + [0, 0, stepup], MOVE_NORMAL, e);
	if (trace_allsolid || trace_startsolid)
	{
		e.origin = nosteporg;
		e.velocity = nostepvel;
		return;
	}
	e.origin = trace_endpos;
	float raised = e.origin_z - oldorg_z;

	PM_SlideMove(e, dt);

	// and back down onto the ground
	tracebox(e.origin, e.mins, e.maxs, e.origin - [0, 0, raised + (onground ? stepup : 0)], MOVE_NORMAL, e);
	if (trace_allsolid || trace_startsolid || trace_fraction == 1)
	{
		e.origin = nosteporg;
		e.velocity = nostepvel;
		return;
	}
	e.origin = trace_endpos;
	if (trace_ent != world)
		e.origin_z = e.origin_z + PM_ENTITY_GAP;

	// only step onto something walkable (looked at properly, not just the edge the box landed on)
	if (PM_GroundTrace(e, 2) != PM_GROUND_WALK)
	{
		e.origin = nosteporg;
		e.velocity = nostepvel;
		return;
	}

	// keep whichever move got further horizontally
	vector d_nostep = nosteporg - oldorg;
	vector d_step = e.origin - oldorg;
	d_nostep_z = 0;
	d_step_z = 0;

	// Got (nearly) as far either way: take the one that kept its speed. A lip met at the very end of a move leaves
	// both at the same spot, and the plain move has already lost the speed that the step would have kept.
	float gain = vlen(d_step) - vlen(d_nostep);
	float stepspeed = vlen([e.velocity_x, e.velocity_y, 0]);
	float nostepspeed = vlen([nostepvel_x, nostepvel_y, 0]);
	if (gain < -0.05 || (gain <= 0.01 && stepspeed <= nostepspeed + 1))
	{
		e.origin = nosteporg;
		e.velocity = nostepvel;
	}
};

void(entity e) PM_CategorizeWater =
{
	vector p = e.origin;
	float cont;

	e.waterlevel = 0;
	e.watertype = CONTENT_EMPTY;

	p_z = e.origin_z + e.mins_z + 1;
	cont = pointcontents(p);
	if (cont <= CONTENT_WATER)
	{
		e.watertype = cont;
		e.waterlevel = 1;

		p_z = e.origin_z + (e.mins_z + e.maxs_z) * 0.5;
		cont = pointcontents(p);
		if (cont <= CONTENT_WATER)
		{
			e.waterlevel = 2;

			p_z = e.origin_z + e.view_ofs_z;
			cont = pointcontents(p);
			if (cont <= CONTENT_WATER)
				e.waterlevel = 3;
		}
	}
};

// Moving away from the ground's surface faster than this means jumping/climbing, not walking.
// LEAVEGROUND is for when we weren't on the ground last tick (or something launched us: jumps and
// knockbacks clear FL_ONGROUND). GLUE is for when we were: going over a crest or onto a downhill
// slope the velocity still runs along the old surface, so it points away from the new one. That used
// to count as leaving the ground (> 60 is a downhill of only ~11 deg at run speed), so you'd launch off
// every hilltop and fall down the slope, taking fall damage at the bottom. Now you follow the ground,
// unless you go over a sharp crest fast (jumps, ledge climbs and knockbacks clear FL_ONGROUND first,
// so they always take off).
#define PM_LEAVEGROUND_SPEED 60
#define PM_GLUE_SPEED 250

void(entity e, float speed) PM_Landed =
{
	e.pm_landed = TRUE;
	if (speed > e.pm_landspeed)
		e.pm_landspeed = speed;
};

// Velocity onto the surface, keeping the speed (follow a crest or a slope change without slowing down)
void(entity e, vector n) PM_FollowSurface =
{
	float sp = vlen(e.velocity);
	e.velocity = e.velocity - n * (e.velocity * n);
	if (e.velocity != '0 0 0')
		e.velocity = normalize(e.velocity) * sp;
};

// Sliding down a surface too steep to stand on: gravity pulls you down it, drag caps the speed,
// and you can steer across or further down but never up.
void(entity e, vector wishdir, float wishspeed, float dt) PM_SlideAccelerate =
{
	vector n = pm_groundnormal;
	float grav = e.gravity;
	if (!grav)
		grav = 1;

	// resting on the surface: nothing goes into it
	float vn = e.velocity * n;
	if (vn < 0)
		e.velocity = e.velocity - n * vn;

	// the part of gravity along the surface, straight downhill (g * sin(slope angle))
	vector downhill = '0 0 -1' + n * n_z;
	float dl = vlen(downhill);
	if (dl < 0.001)
		return; // flat, can't happen while sliding
	downhill = downhill * (1 / dl);
	e.velocity = e.velocity + downhill * (pm_gravity * grav * dl * dt);

	// steering
	vector movedir = wishdir - n * (wishdir * n);
	float up = movedir * downhill;
	if (up < 0)
		movedir = movedir - downhill * up;
	if (movedir != '0 0 0' && wishspeed > 0)
	{
		movedir = normalize(movedir);
		float ctrl = wishspeed;
		if (ctrl > pm_slidecontrol)
			ctrl = pm_slidecontrol;
		float addspeed = ctrl - e.velocity * movedir;
		if (addspeed > 0)
		{
			float accelspeed = pm_accelerate * dt * wishspeed;
			if (accelspeed > addspeed)
				accelspeed = addspeed;
			e.velocity = e.velocity + movedir * accelspeed;
		}
	}

	// drag: top speed is pm_slidespeed * sin(slope angle), reached smoothly (no Tribes style runaway)
	if (pm_slidespeed > 0)
	{
		float drag = 1 - (pm_gravity * grav / pm_slidespeed) * dt;
		if (drag < 0)
			drag = 0;
		e.velocity = e.velocity * drag;
	}
};

#ifdef CSQC
// Client: read the server's physics settings once per frame, before prediction replays the inputs
// (entity_predict in cl_defs.qc). Stats can't change during a frame, so reading them again for every
// replayed input (up to ping x packet rate of them, twice when a new server state arrives) was wasted work.
void(entity e) PM_ClientFrame =
{
	// the server changes maxspeed (attacks, blocking, crouching), the client gets it as a stat
	float ms = getstatf(STAT_PM_MAXSPEED);
	if (ms > 0)
		e.maxspeed = ms;
	else
		e.maxspeed = 320;

	PM_UpdateVars(); // the server does this once per frame in StartFrame
};
#endif

// Is there something to climb right in front? The whole body looks, not one line at knee height: a window, a gap between
// stones or a sill used to end the climb halfway up. Used by the server and the client's prediction.
#define CLIMB_REACH 10 // from the front of the player's box
float(entity e, vector org, float yaw) PM_ClimbProbe =
{
	float rad = yaw * (M_PI / 180);
	vector fwd = [cos(rad), sin(rad), 0];
	vector from = org + '0 0 6';
	tracebox(from, e.mins, e.maxs - '0 0 6', from + fwd * CLIMB_REACH, MOVE_NOMONSTERS, e);
	if (trace_startsolid)
	{
		// touching something with the head or a shoulder: the old thin look ahead
		from = org + '0 0 16';
		traceline(from, from + fwd * 24, MOVE_NOMONSTERS, e);
	}
	if (trace_fraction == 1 || trace_startsolid)
		return FALSE;
	return (trace_plane_normal_z < pm_maxslope && trace_plane_normal_z > -0.7 && trace_plane_normal * fwd < -0.3); // a wall, faced
};

// Is there an edge to get onto right in front? Raise the player's own box, move it forward over the edge and lower it:
// it has to fit, and land on something you can stand on. Also works from the ground, for anything too tall to step onto.
#define MANTLE_REACH 60    // tallest edge above the feet
#define MANTLE_FORWARD 30  // how far in from the wall there has to be room
float(entity e, vector fwd) PM_FindLedge =
{
	vector up, over;

	tracebox(e.origin, e.mins, e.maxs, e.origin + [0, 0, MANTLE_REACH], MOVE_NOMONSTERS, e);
	if (trace_startsolid)
		return FALSE;
	up = trace_endpos;
	if (up_z - e.origin_z <= pm_stepheight)
		return FALSE; // no headroom

	tracebox(up, e.mins, e.maxs, up + fwd * MANTLE_FORWARD, MOVE_NOMONSTERS, e);
	if (trace_startsolid || trace_fraction * MANTLE_FORWARD < 14)
		return FALSE; // still wall up there, or too narrow to stand on
	over = trace_endpos;

	tracebox(over, e.mins, e.maxs, [over_x, over_y, e.origin_z], MOVE_NOMONSTERS, e);
	if (trace_startsolid || trace_fraction == 1)
		return FALSE; // nothing to stand on
	if (trace_plane_normal_z < pm_maxslope)
		return FALSE;
	return (trace_endpos_z - e.origin_z > pm_stepheight * 0.5);
};

// What PM_ClimbProbe hit: the world or a brush model?
float() PM_ClimbableHit =
{
	return (trace_ent == world || trace_ent.solid == SOLID_BSP);
};

// One movement command's worth of climbing: sets .climbing and the speed, Tremor_PlayerPhysics does the moving. FALSE if
// there's nothing to climb. Shared, so no stamina or cooldowns in here.
float pm_climbed; // this movement command climbed: keep the speed for all of it, however long the command (cleared before each one)
float(entity e, float yaw, float skill) PM_ClimbMove =
{
	if (e.climbing == CLIMB_MANTLE)
		return FALSE;
	if (!PM_ClimbProbe(e, e.origin, yaw))
		return FALSE;
	if (!PM_ClimbableHit())
		return FALSE;

	pm_climbed = TRUE;
	e.climbing = CLIMB_WALL;
	e.velocity = [0, 0, min(50 + skill * 0.35, 400)];
	e.flags &= ~FL_ONGROUND;
#ifdef SSQC
	e.flags &= ~FL_PARTIALGROUND;
#endif

	// an edge in reach: get over it. (This used to be a hop of 225 straight up, with only air control to get forward onto
	// the edge, so you often dropped back down the wall.)
	float rad = yaw * (M_PI / 180);
	if (pm_enabled && PM_FindLedge(e, [cos(rad), sin(rad), 0]))
	{
		e.climbing = CLIMB_MANTLE;
		e.velocity = '0 0 0';
	}
	return TRUE;
};

// Getting over an edge: straight up until the feet clear it, then forward onto it. Only looks at the wall in front, so
// the server and the client's prediction need nothing but .climbing. PlayerClimb (sv_player.qc) starts it, after checking
// that there's room to stand up there, and gives up on it if it takes too long.
void(entity e, float dt) PM_MantleMove =
{
	makevectors([0, input_angles_y, 0]);
	vector fwd = v_forward;
	pm_moveground = FALSE;

	tracebox(e.origin, e.mins, e.maxs, e.origin + fwd * 20, MOVE_NOMONSTERS, e);
	if (trace_fraction < 1 && !trace_startsolid && trace_plane_normal_z < pm_maxslope)
		e.velocity = [fwd_x * 12, fwd_y * 12, PM_MANTLE_UP];
	else
		e.velocity = fwd * PM_MANTLE_FORWARD;
	float rising = (e.velocity_z > 0);

	e.flags &= ~FL_ONGROUND;
	e.pm_sliding = FALSE;
	vector want = e.velocity;
	PM_SlideMove(e, dt);
	e.velocity = want;

	// over the edge with ground underneath: done, walk on
	if (!rising && PM_GroundTrace(e, 4) == PM_GROUND_WALK)
		e.flags |= FL_ONGROUND;

	PM_CategorizeWater(e);
	setorigin(e, e.origin);
#ifdef SSQC
	if (e.flags & FL_ONGROUND)
		e.groundentity = pm_groundent;
	touchtriggers(e);
#endif
};

// A horse goes where it looks: forward, or slowly backwards, never sideways (2026-12-29). Server and prediction alike.
// The keys never ask for more than 350 (CSQC_Input_Frame), a horse is faster: as good as full means all it has.
// Call after makevectors with the player's yaw.
#define PM_HORSE_BACK 70
#define PM_HORSE_FULL 335
#define PM_STEEPLAND_X 30900 // DUSK_X1 (sh_dusk.qc): the Duskmarch from here on
vector(entity e) PM_HorseWish =
{
	float ahead = input_movevalues_x, side = input_movevalues_y;
	float want = sqrt(ahead * ahead + side * side); // a stick pushed at an angle still means "go"

	if (!want || fabs(ahead) < want * 0.35)
		return '0 0 0';
	if (ahead < 0)
		return v_forward * -min(want, PM_HORSE_BACK);
	if (want >= PM_HORSE_FULL)
		want = max(want, e.maxspeed);
	return v_forward * want;
};

void(entity e) Tremor_PlayerPhysics =
{
#ifdef SSQC
	e.v_angle = input_angles; // before the engine physics branch too: wall climbing aims with v_angle
#endif

	if (pm_enabled && e.movetype == MOVETYPE_WALK && e.climbing == CLIMB_MANTLE && input_timelength > 0 && !(e.flags & FL_ONGROUND))
	{
		PM_MantleMove(e, input_timelength); // out of the water too
		return;
	}

	if (!pm_enabled || e.movetype != MOVETYPE_WALK || e.waterlevel >= 2)
	{
		e.pm_sliding = FALSE;
		runstandardplayerphysics(e);
		return;
	}

	float dt = input_timelength;
	if (dt <= 0)
		return;

	PM_Unstick(e);

	// touching ground or a slide at the end of the last tick?
	float wascontact = (e.flags & FL_ONGROUND) || e.pm_sliding;
	float vn;

	// Climbing a wall (PlayerClimb in sv_player.qc, networked as .climbing) goes up slower than
	// PM_LEAVEGROUND_SPEED at low climbing skill (50 + skill * 0.35), so starting a climb from the
	// ground counted as walking: the climb speed was flattened onto the ground and nothing happened.
	// While climbing and moving up, never count as being on the ground.
	float climbingup = (e.climbing && e.velocity_z > 0);

	float ground = PM_GroundTrace(e, 2);
	if (ground != PM_GROUND_NONE && climbingup)
		ground = PM_GROUND_NONE;
	if (ground != PM_GROUND_NONE)
	{
		vn = e.velocity * pm_groundnormal;
		if (vn > (wascontact ? PM_GLUE_SPEED : PM_LEAVEGROUND_SPEED))
			ground = PM_GROUND_NONE; // jumping, knocked up, or over a crest too fast to follow it
		else if (wascontact)
		{
			if (vn > 0)
				PM_FollowSurface(e, pm_groundnormal); // crest / slope change: follow the new surface
			else if (vn < 0 && ground == PM_GROUND_WALK)
				e.velocity = PM_KeepGroundSpeed(e.velocity, e.velocity - pm_groundnormal * vn, pm_groundnormal); // the ground gets steeper: run up it, don't lose the speed into it
		}
		else
			PM_Landed(e, PM_LandImpact(e.velocity, pm_groundnormal));
	}

	// wanted direction, flat (yaw only)
	makevectors([0, input_angles_y, 0]);
	vector wishvel = v_forward * input_movevalues_x + v_right * input_movevalues_y;
	wishvel_z = 0;

	if (e.mount)
		wishvel = PM_HorseWish(e);
	float wishspeed = vlen(wishvel);
	vector wishdir = '0 0 0';
	if (wishspeed > 0)
		wishdir = wishvel * (1 / wishspeed);
	if (e.maxspeed > 0 && wishspeed > e.maxspeed)
		wishspeed = e.maxspeed;
	// The Duskmarch is twice as steep as the old world, and a speed along the slope is a slow one across the map. Most of that is given back there
	if (ground == PM_GROUND_WALK && e.origin_x > PM_STEEPLAND_X)
		wishspeed = wishspeed * (1 + 0.8 * (1 / bound(0.6, pm_groundnormal_z, 1) - 1));

	float speed;
	float current;
	float addspeed;
	float accelspeed;

	if (ground == PM_GROUND_WALK)
	{
		e.flags |= FL_ONGROUND;
		e.pm_sliding = FALSE;

		// friction
		speed = vlen(e.velocity);
		if (speed > 0)
		{
			float control = (speed < pm_stopspeed) ? pm_stopspeed : speed;
			float newspeed = speed - control * pm_friction * dt;
			if (newspeed < 0)
				newspeed = 0;
			e.velocity = e.velocity * (newspeed / speed);
		}

		// accelerate along the ground's surface, so slopes redirect you instead of blocking you
		vector movedir = wishdir - pm_groundnormal * (wishdir * pm_groundnormal);
		if (movedir != '0 0 0')
			movedir = normalize(movedir);

		current = e.velocity * movedir;
		addspeed = wishspeed - current;
		if (addspeed > 0)
		{
			accelspeed = pm_accelerate * dt * wishspeed;
			if (accelspeed > addspeed)
				accelspeed = addspeed;
			e.velocity = e.velocity + movedir * accelspeed;
		}

		// stay on the surface
		e.velocity = e.velocity - pm_groundnormal * (e.velocity * pm_groundnormal);
	}
	else if (ground == PM_GROUND_SLIDE)
	{
		e.flags &= ~FL_ONGROUND;
		e.pm_sliding = TRUE;
		PM_SlideAccelerate(e, wishdir, wishspeed, dt);
	}
	else
	{
		e.flags &= ~FL_ONGROUND;
		e.pm_sliding = FALSE;

		// Quake style air control
		float airspeed = wishspeed;
		if (airspeed > 30)
			airspeed = 30;

		current = e.velocity * wishdir;
		addspeed = airspeed - current;
		if (addspeed > 0)
		{
			accelspeed = pm_accelerate * wishspeed * dt;
			if (accelspeed > addspeed)
				accelspeed = addspeed;
			e.velocity = e.velocity + wishdir * accelspeed;
		}

		float grav = e.gravity;
		if (!grav)
			grav = 1;
		// Climbing up: PM_ClimbMove sets the speed with every command that holds the climb button. Lose it slowly in between,
		// so a command or two without it costs nothing; letting go still ends the climb at once.
		if (climbingup)
			e.velocity_z = max(0, e.velocity_z - (pm_climbed ? 0 : PM_CLIMB_DECAY * dt));
		else
			e.velocity_z = e.velocity_z - pm_gravity * grav * dt;
	}

	float premovespeed = vlen(e.velocity);
	vector premoveorg = e.origin;
	pm_impact = 0;
	PM_StepSlideMove(e, dt, ground != PM_GROUND_NONE);

	// Standing still on the world, exactly where the last snap left us: the snap below would find the same
	// spot again, so skip its trace (an idle player used to cost it on every input packet).
	float atrest = (ground == PM_GROUND_WALK && pm_groundent == world && e.velocity == '0 0 0'
		&& e.origin == premoveorg && e.origin == e.pm_snap_org && e.mins == e.pm_snap_mins && e.maxs == e.pm_snap_maxs);

	// stick to the ground walking downhill / over small dips, instead of skipping off it.
	// Walking off onto something too steep to stand on puts you on it, sliding, instead of falling.
	if (ground != PM_GROUND_NONE && !atrest)
	{
		tracebox(e.origin, e.mins, e.maxs, e.origin - [0, 0, pm_stepheight], MOVE_NORMAL, e);
		if (!trace_allsolid && !trace_startsolid && trace_fraction < 1)
		{
			vector beforesnap = e.origin;
			e.origin = trace_endpos;
			if (trace_ent != world)
				e.origin_z = e.origin_z + PM_ENTITY_GAP;
			if (PM_GroundTrace(e, 2) == PM_GROUND_NONE)
				e.origin = beforesnap; // a cliff edge: nothing to stand or slide on there, fall
		}
		e.pm_snap_org = e.origin;
		e.pm_snap_mins = e.mins;
		e.pm_snap_maxs = e.maxs;
	}

	// final ground state, used by jumping, fall damage and animations
	float endground = PM_GroundTrace(e, 2);

	// Falling, but jammed in a pocket with no way down (between rocks, a steep gully's end): nothing moved and nothing
	// can. Count it as standing, so you can walk, jump or climb out. You used to hang there until you typed /stuck.
	if (ground == PM_GROUND_NONE && endground == PM_GROUND_NONE && !climbingup && e.velocity == '0 0 0' && premovespeed > 0
		&& vlen(e.origin - premoveorg) < 0.05)
	{
		endground = PM_GROUND_WALK;
		pm_groundnormal = '0 0 1';
		pm_groundent = world;
	}
	if (endground != PM_GROUND_NONE && climbingup && e.velocity_z > 0)
		endground = PM_GROUND_NONE; // still climbing up (see climbingup above)
	if (endground != PM_GROUND_NONE)
	{
		vn = e.velocity * pm_groundnormal;
		if (vn > ((ground != PM_GROUND_NONE) ? PM_GLUE_SPEED : PM_LEAVEGROUND_SPEED))
			endground = PM_GROUND_NONE;
	}

	if (ground == PM_GROUND_NONE && endground != PM_GROUND_NONE)
	{
		// landed during this move
		float endimpact = PM_LandImpact(e.velocity, pm_groundnormal);
		if (endimpact > pm_impact)
			pm_impact = endimpact;
		PM_Landed(e, pm_impact);
	}

	// coming off a slide onto walkable ground, run out of it instead of stopping dead
	// (friction then slows you down over a short distance)
	if (ground == PM_GROUND_SLIDE && endground == PM_GROUND_WALK && e.velocity != '0 0 0')
	{
		e.velocity = e.velocity - pm_groundnormal * (e.velocity * pm_groundnormal);
		if (e.velocity != '0 0 0' && vlen(e.velocity) < premovespeed)
			e.velocity = normalize(e.velocity) * premovespeed;
	}

	if (endground == PM_GROUND_WALK)
	{
		e.flags |= FL_ONGROUND;
		e.pm_sliding = FALSE;
#ifdef SSQC
		e.groundentity = pm_groundent;
#endif
	}
	else
	{
		e.flags &= ~FL_ONGROUND;
		e.pm_sliding = (endground == PM_GROUND_SLIDE);
	}

	PM_CategorizeWater(e);

	setorigin(e, e.origin);
#ifdef SSQC
	touchtriggers(e);
#endif
};
