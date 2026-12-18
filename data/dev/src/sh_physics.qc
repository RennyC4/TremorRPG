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

// Quake's SV_FlyMove: move along velocity for dt, sliding along anything hit.
// Returns bit 1 if a walkable floor was hit, bit 2 if something too steep to walk on (wall / ledge).
// Also keeps pm_impact: the fastest speed into any ground or slide surface hit (for fall damage).
float(entity e, float dt) PM_SlideMove =
{
	vector planes[PM_MAXCLIPPLANES];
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

		float unstick_tried = FALSE;
		float attempt = 0;
		while (attempt < 2)
		{
			tracebox(e.origin, e.mins, e.maxs, e.origin + e.velocity * time_left, MOVE_NORMAL, e);
			if (!trace_startsolid)
				break;
			if (trace_ent == world)
				break;
			if (unstick_tried)
				break;
			unstick_tried = TRUE;
			PM_UnstickEntity(e);
			attempt = attempt + 1;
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

		planes[numplanes] = trace_plane_normal;
		numplanes++;

		// find a velocity that runs along every plane we're touching
		for (i = 0; i < numplanes; i++)
		{
			new_velocity = PM_ClipVelocity(original_velocity, planes[i], 1.001); // slightly away from the plane so we never sink into it
			for (j = 0; j < numplanes; j++)
			{
				if (j != i && new_velocity * planes[j] < 0)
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
			if (numplanes != 2)
			{
				e.velocity = '0 0 0';
				return 3;
			}
			// The crease direction must be a unit vector: the raw cross product has length sin(angle between the
			// planes), so using it as is scaled the speed by sin^2. Two terrain triangles meeting at a shallow valley
			// or ridge line (or a steep gully) took most of your speed every time you touched both, which is what made
			// bumpy terrain feel sticky.
			vector crease = PM_Cross(planes[0], planes[1]);
			float creaselen = vlen(crease);
			if (creaselen < 0.001)
			{
				e.velocity = '0 0 0'; // (almost) parallel planes, nowhere to slide
				break;
			}
			crease = crease * (1 / creaselen);
			e.velocity = crease * (crease * e.velocity);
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

	float clip = PM_SlideMove(e, dt);

	if (!onground || !clip || pm_stepheight <= 0)
		return;

	vector nosteporg = e.origin;
	vector nostepvel = e.velocity;

	// try the same move from a raised position
	e.origin = oldorg;
	e.velocity = oldvel;

	tracebox(e.origin, e.mins, e.maxs, e.origin + [0, 0, pm_stepheight], MOVE_NORMAL, e);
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
	tracebox(e.origin, e.mins, e.maxs, e.origin - [0, 0, raised + pm_stepheight], MOVE_NORMAL, e);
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

	if (vlen(d_step) <= vlen(d_nostep) + 0.01)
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

void(entity e) Tremor_PlayerPhysics =
{
#ifdef SSQC
	e.v_angle = input_angles; // before the engine physics branch too: wall climbing aims with v_angle
#endif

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
		}
		else
			PM_Landed(e, PM_LandImpact(e.velocity, pm_groundnormal));
	}

	// wanted direction, flat (yaw only)
	makevectors([0, input_angles_y, 0]);
	vector wishvel = v_forward * input_movevalues_x + v_right * input_movevalues_y;
	wishvel_z = 0;

	float wishspeed = vlen(wishvel);
	vector wishdir = '0 0 0';
	if (wishspeed > 0)
		wishdir = wishvel * (1 / wishspeed);
	if (e.maxspeed > 0 && wishspeed > e.maxspeed)
		wishspeed = e.maxspeed;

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
