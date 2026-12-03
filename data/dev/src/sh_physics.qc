//
// Tremor player physics - shared by the server (SV_RunClientCommand) and client prediction
// (entity_predict), so both sides run exactly the same movement code.
//
// Replaces the engine's runstandardplayerphysics for walking. Standard Quake movement catches on
// the small edges between heightmap terrain triangles. This keeps the player on the ground and
// moves them along its surface (Tribes style), with a configurable maximum walkable slope.
// Swimming, levitating (MOVETYPE_FLY), noclip and dead players still use the engine physics.
//
// Server cvars (sent to clients as stats so prediction uses the same values):
//   tremor_physics     1 = use this physics, 0 = engine physics for everyone
//   tremor_maxslope    lowest ground normal_z that counts as walkable (0.7 = Quake ~45 deg, 0.35 = ~69 deg, default)
//   tremor_stepheight  tallest ledge you can step onto
// It also uses the engine's sv_gravity, sv_friction, sv_accelerate and sv_stopspeed.
//

#ifdef CSQC
// Fields the server has built in but the client doesn't
.float maxspeed;
.float watertype;
#endif

#define PM_MAXCLIPPLANES 5

float pm_enabled;
float pm_maxslope;
float pm_stepheight;
float pm_gravity;
float pm_friction;
float pm_accelerate;
float pm_stopspeed;

vector pm_groundnormal;
entity pm_groundent;

void() PM_ClampVars =
{
	if (pm_maxslope < 0.1)
		pm_maxslope = 0.1;
	if (pm_maxslope > 0.99)
		pm_maxslope = 0.99;
	if (pm_stepheight < 0)
		pm_stepheight = 0;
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
	PM_ClampVars();
};
#endif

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

// Standing on walkable ground? Sets pm_groundnormal / pm_groundent
float(entity e) PM_CheckGround =
{
	tracebox(e.origin, e.mins, e.maxs, e.origin - '0 0 2', MOVE_NORMAL, e);

	if (trace_startsolid || trace_fraction == 1)
		return FALSE;

	if (trace_plane_normal_z < pm_maxslope) // too steep, you slide off it
		return FALSE;

	pm_groundnormal = trace_plane_normal;
	pm_groundent = trace_ent;
	return TRUE;
};

// Last position where the player wasn't stuck, used if nothing else frees them
.vector pm_safeorigin;

// Terrain collision can leave the player slightly inside the ground, which blocks all movement.
// Try straight up first, then up and outward in 8 directions at growing distances: on a steep slope
// the nearest free space is out from the slope, not straight up. If nothing works, go back to the last
// position where they weren't stuck. World only, so overlapping a monster doesn't pop you around.
void(entity e) PM_Unstick =
{
	tracebox(e.origin, e.mins, e.maxs, e.origin, MOVE_NOMONSTERS, e);
	if (!trace_startsolid)
	{
		e.pm_safeorigin = e.origin;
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
				return;
			}
		}

		if (dist < 16)
			dist = dist * 2; // 1, 2, 4, 8, 16
		else
			dist = dist + 8; // 24
	}

	// still stuck: back to the last free spot
	if (e.pm_safeorigin != '0 0 0')
	{
		tracebox(e.pm_safeorigin, e.mins, e.maxs, e.pm_safeorigin, MOVE_NOMONSTERS, e);
		if (!trace_startsolid)
		{
			e.origin = e.pm_safeorigin;
			e.velocity = '0 0 0';
		}
	}
};

// Quake's SV_FlyMove: move along velocity for dt, sliding along anything hit.
// Returns bit 1 if a walkable floor was hit, bit 2 if something too steep to walk on (wall / ledge).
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

	for (bump = 0; bump < 4; bump++)
	{
		if (e.velocity == '0 0 0')
			break;

		tracebox(e.origin, e.mins, e.maxs, e.origin + e.velocity * time_left, MOVE_NORMAL, e);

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
			blocked |= 1;
		else
			blocked |= 2;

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
			vector crease = PM_Cross(planes[0], planes[1]);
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

// Slide move, and when walking into something too steep, try stepping up over it
void(entity e, float dt, float onground) PM_StepSlideMove =
{
	vector oldorg = e.origin;
	vector oldvel = e.velocity;

	float clip = PM_SlideMove(e, dt);

	if (!onground || !(clip & 2) || pm_stepheight <= 0)
		return;

	vector nosteporg = e.origin;
	vector nostepvel = e.velocity;

	// try the same move from a raised position
	e.origin = oldorg;
	e.velocity = oldvel;

	tracebox(e.origin, e.mins, e.maxs, e.origin + [0, 0, pm_stepheight], MOVE_NORMAL, e);
	if (trace_allsolid)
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
	if (trace_allsolid || trace_fraction == 1 || trace_plane_normal_z < pm_maxslope)
	{
		// nothing walkable there, keep the normal move
		e.origin = nosteporg;
		e.velocity = nostepvel;
		return;
	}
	e.origin = trace_endpos;

	// keep whichever move got further horizontally
	vector d_nostep = nosteporg - oldorg;
	vector d_step = e.origin - oldorg;
	d_nostep_z = 0;
	d_step_z = 0;

	if (vlen(d_step) <= vlen(d_nostep))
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

// Moving away from the ground's surface faster than this means jumping/climbing, not walking
#define PM_LEAVEGROUND_SPEED 60

void(entity e) Tremor_PlayerPhysics =
{
#ifdef CSQC
	// the server changes maxspeed (attacks, blocking, crouching), the client gets it as a stat
	float ms = getstatf(STAT_PM_MAXSPEED);
	if (ms > 0)
		e.maxspeed = ms;
	else
		e.maxspeed = 320;
#endif

#ifdef CSQC
	PM_UpdateVars(); // the server does this once per frame in StartFrame
#endif

	if (!pm_enabled || e.movetype != MOVETYPE_WALK || e.waterlevel >= 2)
	{
		runstandardplayerphysics(e);
		return;
	}

	float dt = input_timelength;
	if (dt <= 0)
		return;

#ifdef SSQC
	e.v_angle = input_angles;
#endif

	PM_Unstick(e);

	float onground = PM_CheckGround(e);
	if (onground && e.velocity * pm_groundnormal > PM_LEAVEGROUND_SPEED)
		onground = FALSE;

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

	if (onground)
	{
		e.flags |= FL_ONGROUND;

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
	else
	{
		e.flags &= ~FL_ONGROUND;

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

	PM_StepSlideMove(e, dt, onground);

	// stick to the ground walking downhill / over small dips, instead of skipping off it
	if (onground)
	{
		tracebox(e.origin, e.mins, e.maxs, e.origin - [0, 0, pm_stepheight], MOVE_NORMAL, e);
		if (!trace_allsolid && !trace_startsolid && trace_fraction < 1 && trace_plane_normal_z >= pm_maxslope)
			e.origin = trace_endpos;
	}

	// final ground state, used by jumping, fall damage and animations
	if (PM_CheckGround(e) && e.velocity * pm_groundnormal <= PM_LEAVEGROUND_SPEED)
	{
		e.flags |= FL_ONGROUND;
#ifdef SSQC
		e.groundentity = pm_groundent;
#endif
	}
	else
		e.flags &= ~FL_ONGROUND;

	PM_CategorizeWater(e);

	setorigin(e, e.origin);
#ifdef SSQC
	touchtriggers(e);
#endif
};
