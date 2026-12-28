//
// func_illusionary - brush entity that can be walked through
//

void() func_illusionary =
{
	setmodel(self, self.model);
	self.solid = SOLID_NOT;
	makestatic(self);
};

// FTEQW rotating brush entities. The ORIGIN brush in the brush model defines the pivot.
// Map keys: speed = degrees/second; rotate_distance = door travel in degrees; wait = open time (0 = stay open); noise = movement sound; noise1 = stop sound.
// Spawnflags: 1 = pitch, 2 = yaw (default), 4 = roll, 8 = swinging door, 16 = start door open.
// Without flag 8 the brush spins continuously. A negative rotate_distance reverses a door's opening direction.
.float rotate_distance;
.float rotate_state;
.vector rotate_axis;
.vector rotate_closed_angles;
.vector rotate_open_angles;
.vector rotate_target_angles;
// Door anti-grief (2026-12-23): a player standing in the sweep or
// doorway must not stop other players entering/leaving.
.float door_block_since;	// first time current blockage seen, 0 = clear
.float door_close_at;		// autoclose time while open
.float door_ghost;			// solid dropped so door can close through
.vector door_closed_absmin;	// doorway volume = closed panel bbox
.vector door_closed_absmax;

#define FUNC_ROTATE_PITCH       1
#define FUNC_ROTATE_YAW         2
#define FUNC_ROTATE_ROLL        4
#define FUNC_ROTATE_DOOR        8
#define FUNC_ROTATE_START_OPEN 16

#define ROTATE_CLOSED  0
#define ROTATE_OPENING 1
#define ROTATE_OPEN   2
#define ROTATE_CLOSING 3

void() func_rotate_noop = {};
void(float opening) func_rotate_move;

// Continuous rotation: avelocity drives it, think keeps it alive.
// A MOVETYPE_PUSH entity with nextthink 0 never runs pusher physics
// in FTE, so avelocity alone left the windmill sails frozen
// (2026-12-23). But advancing angles in think + setorigin each
// 0.05s killed client interpolation: sails turned, stopped, turned
// (Jeremy, 2026-12-23). So: avelocity integrates in pusher physics
// every server tic (same path door mode uses), think only
// reschedules and wraps angles - no setorigin, no angle jumps.
void() func_rotate_spin =
{
	// wrap each component to keep angles bounded
	if (self.angles_x >= 360) self.angles_x -= 360;
	if (self.angles_x < 0) self.angles_x += 360;
	if (self.angles_y >= 360) self.angles_y -= 360;
	if (self.angles_y < 0) self.angles_y += 360;
	if (self.angles_z >= 360) self.angles_z -= 360;
	if (self.angles_z < 0) self.angles_z += 360;
	self.avelocity = self.rotate_axis * self.speed; // reassert
	self.think = func_rotate_spin;
	self.nextthink = time + 0.05;
};

//
// ENT_MOVER (2026-12-27): windmill sails and Aetherion's floating crystals. The engine used to send the height or angle of each of them in
// every packet, to every player on the map: 8 of them were more than half of all the traffic of somebody standing still. Their way is
// known, so now it is sent once and every client works it out from the time (Mover_PreDraw, cl_misc.qc). The brush still moves on the
// server, for whoever walks into it.
//
.float mover_kind; // MOVER_*
.vector mover_base, mover_dir;
.float mover_period, mover_shape, mover_phase, mover_t0;

float(entity viewer, float bits) Mover_SendEntity =
{
	WriteByte(MSG_ENTITY, ENT_MOVER);
	WriteByte(MSG_ENTITY, self.mover_kind);
	WriteShort(MSG_ENTITY, self.modelindex);
	WriteByte(MSG_ENTITY, self.solid);
	WriteCoord(MSG_ENTITY, self.mover_kind == MOVER_BOB ? self.mover_base_x : self.origin_x);
	WriteCoord(MSG_ENTITY, self.mover_kind == MOVER_BOB ? self.mover_base_y : self.origin_y);
	WriteCoord(MSG_ENTITY, self.mover_kind == MOVER_BOB ? self.mover_base_z : self.origin_z);
	WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_x));
	WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
	WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_z));
	WriteFloat(MSG_ENTITY, self.mover_dir_x);
	WriteFloat(MSG_ENTITY, self.mover_dir_y);
	WriteFloat(MSG_ENTITY, self.mover_dir_z);
	if (self.mover_kind == MOVER_SPIN)
		WriteFloat(MSG_ENTITY, time); // the angles above are those of now
	else
	{
		WriteFloat(MSG_ENTITY, self.mover_t0);
		WriteFloat(MSG_ENTITY, self.mover_period);
		WriteFloat(MSG_ENTITY, self.mover_phase);
		WriteFloat(MSG_ENTITY, self.mover_shape);
	}
	return TRUE;
};

// Is e a living body that can block a doorway (player/NPC/monster)?
float(entity e) func_rotate_blocker =
{
	if (e == world)
		return FALSE;
	if (e.solid != SOLID_SLIDEBOX)
		return FALSE;
	if (e.health <= 0)
		return FALSE;
	return TRUE;
};

// Nudge e out of the doorway to the nearest clear side. No damage,
// ever: doors must not become a crush weapon. Returns TRUE if moved.
float(entity e) func_rotate_nudge =
{
	local vector centre, dir, dest;
	local float i, dist;

	centre = (self.door_closed_absmin + self.door_closed_absmax) * 0.5;
	dir = e.origin - centre;
	dir_z = 0;
	// Door panel is thin along its normal; leave through that axis
	// when the closed bbox tells us which axis is thin.
	if ((self.door_closed_absmax_x - self.door_closed_absmin_x) <
		(self.door_closed_absmax_y - self.door_closed_absmin_y))
		dir_y = 0;
	else
		dir_x = 0;
	if (vlen(dir) < 1)
		dir = '1 0 0';
	dir = normalize(dir);

	// Nearest side first, then further, then the far side.
	for (i = 0; i < 3; i++)
	{
		if (i == 0)
			dist = 56;
		else if (i == 1)
			dist = 96;
		else
			dist = -96;
		dest = e.origin + dir * dist;
		tracebox(dest, e.mins, e.maxs, dest, MOVE_NORMAL, e);
		if (!trace_startsolid)
		{
			setorigin(e, dest);
			e.oldorigin = dest;
			e.velocity_x = dir_x * 150 * (dist > 0 ? 1 : -1);
			e.velocity_y = dir_y * 150 * (dist > 0 ? 1 : -1);
			return TRUE;
		}
	}
	return FALSE;
};

// Pusher blocked: door keeps retrying for ~1s (normal passing
// through), then the blocker is nudged clear; if there is nowhere
// clear to nudge to, the door ghosts (closes through) and solidity
// is restored once the doorway is empty. Never traps, never crushes.
void() func_rotate_blocked =
{
	if (!(self.spawnflags & FUNC_ROTATE_DOOR))
		return;
	if (!func_rotate_blocker(other))
		return;
	if (self.door_block_since == 0)
	{
		self.door_block_since = time;
		return;
	}
	if (time - self.door_block_since < 1)
		return;
	self.door_block_since = 0;
	if (!func_rotate_nudge(other))
	{
		self.solid = SOLID_NOT;
		self.door_ghost = TRUE;
	}
};

// Anyone still inside the doorway volume?
entity() func_rotate_doorway_blocker =
{
	local vector centre;
	local entity e;

	centre = (self.door_closed_absmin + self.door_closed_absmax) * 0.5;
	e = findradius(centre, vlen(self.door_closed_absmax - self.door_closed_absmin) * 0.5 + 32);
	while (e)
	{
		if (func_rotate_blocker(e))
		{
			if (e.origin_x > self.door_closed_absmin_x - 20)
			if (e.origin_x < self.door_closed_absmax_x + 20)
			if (e.origin_y > self.door_closed_absmin_y - 20)
			if (e.origin_y < self.door_closed_absmax_y + 20)
			if (e.origin_z + e.maxs_z > self.door_closed_absmin_z)
			if (e.origin_z + e.mins_z < self.door_closed_absmax_z)
				return e;
		}
		e = e.chain;
	}
	return world;
};

void() func_rotate_open_tick;
void() func_rotate_ghost_tick =
{
	if (func_rotate_doorway_blocker() != world)
	{
		self.think = func_rotate_ghost_tick;
		self.nextthink = self.ltime + 0.25;
		return;
	}
	self.solid = SOLID_BSP;
	self.door_ghost = FALSE;
	if (self.rotate_state == ROTATE_OPEN)
	{
		self.think = func_rotate_open_tick;
		self.nextthink = self.ltime + 0.25;
	}
	else
	{
		self.think = func_rotate_noop;
		self.nextthink = 0;
	}
};

// While open: autoclose on schedule, and a body parked in the
// doorway (body-blocking other players) is nudged aside after ~2s.
// Walking through takes well under that and resets the timer.
void() func_rotate_open_tick =
{
	local entity e;
	local float speed2d;

	if (self.rotate_state != ROTATE_OPEN)
		return;
	e = func_rotate_doorway_blocker();
	if (e != world)
	{
		speed2d = sqrt(e.velocity_x * e.velocity_x + e.velocity_y * e.velocity_y);
		if (speed2d > 50)
			self.door_block_since = 0;
		else
		{
			if (self.door_block_since == 0)
				self.door_block_since = time;
			else if (time - self.door_block_since >= 2)
			{
				self.door_block_since = 0;
				func_rotate_nudge(e);
			}
		}
	}
	else
		self.door_block_since = 0;

	if (self.door_close_at > 0)
	if (time >= self.door_close_at)
	{
		func_rotate_move(FALSE);
		return;
	}
	self.think = func_rotate_open_tick;
	self.nextthink = self.ltime + 0.25;
};

void() func_rotate_autoclose =
{
	if (self.rotate_state == ROTATE_OPEN)
		func_rotate_move(FALSE);
};

void() func_rotate_finish =
{
	self.avelocity = '0 0 0';
	self.angles = self.rotate_target_angles;
	if (self.noise1)
		sound(self, CHAN_VOICE, self.noise1, 1, ATTN_NORM);

	self.door_block_since = 0;
	if (self.rotate_state == ROTATE_OPENING)
	{
		self.rotate_state = ROTATE_OPEN;
		if (self.wait > 0)
			self.door_close_at = time + self.wait;
		else
			self.door_close_at = 0;
		if (self.door_ghost)
			self.think = func_rotate_ghost_tick;
		else
			self.think = func_rotate_open_tick;
		self.nextthink = self.ltime + 0.25;
		return;
	}
	else
		self.rotate_state = ROTATE_CLOSED;

	if (self.door_ghost)
	{
		// Closed through someone: restore solidity when they leave.
		self.think = func_rotate_ghost_tick;
		self.nextthink = self.ltime + 0.25;
		return;
	}
	self.think = func_rotate_noop;
	self.nextthink = 0;
};

void(float opening) func_rotate_move =
{
	local float direction, duration;

	if (opening)
	{
		self.rotate_state = ROTATE_OPENING;
		self.rotate_target_angles = self.rotate_open_angles;
		direction = 1;
	}
	else
	{
		self.rotate_state = ROTATE_CLOSING;
		self.rotate_target_angles = self.rotate_closed_angles;
		direction = -1;
	}

	// A negative rotate_distance reverses the opening direction.
	if (self.rotate_distance < 0)
		direction = -direction;

	self.avelocity = self.rotate_axis * (self.speed * direction);
	if (self.noise)
		sound(self, CHAN_VOICE, self.noise, 1, ATTN_NORM);
	// Remaining travel, so reversing a closing door (reopen trigger
	// on either side) finishes on time instead of overshooting.
	duration = fabs((self.rotate_target_angles_x - self.angles_x) * self.rotate_axis_x +
		(self.rotate_target_angles_y - self.angles_y) * self.rotate_axis_y +
		(self.rotate_target_angles_z - self.angles_z) * self.rotate_axis_z) / self.speed;
	if (duration < 0.05)
		duration = 0.05;
	self.think = func_rotate_finish;
	self.nextthink = self.ltime + duration;
};

void() func_rotate_use =
{
	if (self.rotate_state == ROTATE_CLOSED)
		func_rotate_move(TRUE);
	else if (self.rotate_state == ROTATE_OPEN)
		func_rotate_move(FALSE);
	else if (self.rotate_state == ROTATE_CLOSING)
		func_rotate_move(TRUE); // reopen: never shut in someone's face
	// OPENING: ignore, it is already letting people through.
};

void() func_rotate =
{
	if (!self.model)
	{
		dprint("func_rotate: missing brush model\n");
		remove(self);
		return;
	}

	if (self.noise)
		precache_sound(self.noise);
	if (self.noise1)
		precache_sound(self.noise1);

	setmodel(self, self.model);
	self.solid = SOLID_BSP;
	self.movetype = MOVETYPE_PUSH;
	// Link at the spawn origin (windmill sails are a set_prop child:
	// origin was offset by the parent but never setorigin'd, so the
	// edict could stay linked at 0,0,0 and cull like set_prop did).
	setorigin(self, self.origin);

	// Quake angle components: X=pitch, Y=yaw, Z=roll. Default to yaw.
	self.rotate_axis = '0 1 0';
	if (self.spawnflags & FUNC_ROTATE_PITCH)
		self.rotate_axis = '1 0 0';
	else if (self.spawnflags & FUNC_ROTATE_ROLL)
		self.rotate_axis = '0 0 1';

	// Continuous rotation: avelocity + keep-alive think (see func_rotate_spin).
	if (!(self.spawnflags & FUNC_ROTATE_DOOR))
	{
		if (self.speed == 0)
			self.speed = 100;
		if (self.speed < 45)
			self.speed = 45; // 18 deg/s in windmill.map read as static, 30 still slow; 45 = 8s/rev
		self.avelocity = self.rotate_axis * self.speed; // pusher physics integrates; think keeps entity active
		self.think = func_rotate_spin;
		self.nextthink = time + 0.05;
		self.mover_kind = MOVER_SPIN;
		self.mover_dir = self.avelocity;
		self.SendEntity = Mover_SendEntity;
		self.SendFlags = 1;
		return;
	}

	// Swinging door.
	if (self.speed <= 0)
		self.speed = 90;
	if (self.rotate_distance == 0)
		self.rotate_distance = 90;

	self.rotate_closed_angles = self.angles;
	self.rotate_open_angles = self.rotate_closed_angles +
		self.rotate_axis * self.rotate_distance;
	self.use = func_rotate_use;
	self.blocked = func_rotate_blocked;
	// Doorway volume from the closed panel (captured before any
	// start-open rotation is applied).
	self.door_closed_absmin = self.absmin;
	self.door_closed_absmax = self.absmax;

	if (self.spawnflags & FUNC_ROTATE_START_OPEN)
	{
		self.angles = self.rotate_open_angles;
		self.rotate_state = ROTATE_OPEN;
		if (self.wait > 0)
			self.door_close_at = time + self.wait;
		self.think = func_rotate_open_tick;
		self.nextthink = self.ltime + 0.25;
	}
	else
		self.rotate_state = ROTATE_CLOSED;
};

//
// func_bob - brush entity that gently bobs back and forth (progs_dump,
// adapted from Arcane Dimensions; Jeremy, 2026-12-24). Smooth sine
// motion on a MOVETYPE_PUSH pusher, so a player standing on it is
// carried. Works as a map brush entity (dungeons), as a set_prop BSP
// child (overworld buildings), or with a model key naming a .bsp.
//
// Map keys (progs_dump compatible):
//   angle    direction of travel: -1 = up (default when absent/0),
//            -2 = down, 360 = east (+x), other values = yaw in degrees
//            for horizontal travel. Use 360, not 0, for east.
//   height   peak displacement from the placed position, in units
//            (default 4; total travel is 2 * height)
//   count    seconds for one full back-and-forth cycle
//            (default 2, minimum 1)
//   delay    starting delay in seconds before motion begins
//            (default 0; -1 = random phase, to desync neighbours)
//   waitmin  speed-up scale (progs_dump default 1)
//   waitmin2 slow-down scale (progs_dump default 0.75); when waitmin
//            is set, waitmin2/waitmin shapes the sine (see below)
//   spawnflags 4 = NONSOLID (decor only, carries nobody)
// Tremor aliases / extras:
//   speed    alias for count (cycle period in seconds), used only
//            when count is not set
//   phase    starting point in the cycle, 0..1 (0 = placed position
//            moving toward +height, 0.25 = peak, 0.5 = placed moving
//            back, 0.75 = trough)
//   axis     "x", "y" or "z": travel axis, overrides angle
//   start_off 1 = start stopped; trigger it (targetname) to toggle
//   spawnflags 1 = START_OFF (same as start_off 1)
//
// Example (floating platform, +/-32u, 4s cycle):
//   { "classname" "func_bob" "angle" "-1" "height" "32" "count" "4" }
//
// Blocked behaviour: no crush damage, ever (same rule as func_rotate
// doors). The sine phase runs on absolute time and the velocity has
// a correction term toward the sine path, so a body blocking the
// brush just stalls it briefly and it eases back onto its path -
// no drift, no snap, no trap.
//
.float height;
.float phase;
.float waitmin;
.float waitmin2;
.float start_off;
.string axis;
.vector bob_base;	// placed origin (centre of the oscillation)
.vector bob_dir;	// unit travel direction
.float bob_period;	// seconds per cycle
.float bob_amp;		// peak displacement (= height)
.float bob_t0;		// time the current run started (phase origin)
.float bob_phase0;	// phase at bob_t0, in cycles
.float bob_on;		// currently bobbing
.float bob_shape;	// sine shaping exponent (1 = pure sine)

#define FUNC_BOB_START_OFF 1
#define FUNC_BOB_NONSOLID  4
#define FUNC_BOB_TICK      0.05

// Shaped sine: sign(s) * |s|^shape. shape < 1 dwells near the
// extremes, shape > 1 dwells near the centre. Pure sine at 1.
float(float s) func_bob_shape_sin =
{
	if (self.bob_shape == 1)
		return s;
	if (s >= 0)
		return pow(s, self.bob_shape);
	return -pow(-s, self.bob_shape);
};

// Current cycle phase in radians, from absolute time so multiple
// bobbers with the same keys stay in sync and blocking cannot
// accumulate drift.
float() func_bob_phase_rad =
{
	local float cycles;
	cycles = self.bob_phase0 + (time - self.bob_t0) / self.bob_period;
	return cycles * 6.2831853;
};

// Set velocity for right now: sine derivative plus a correction
// toward where the sine path says the brush should be. The
// correction is what recovers position after a block (pusher
// physics rolls the move back, so without it the brush would
// keep a permanent offset from its path).
void() func_bob_set_velocity =
{
	local float rad, s, c, omega, shaped, dshaped;
	local vector target, vel;

	rad = func_bob_phase_rad();
	s = sin(rad);
	c = cos(rad);
	omega = 6.2831853 / self.bob_period;
	shaped = func_bob_shape_sin(s);
	// d/dt shaped(sin(rad)) = shape * |s|^(shape-1) * c * omega;
	// at s=0 with shape<1 that spikes, so clamp the factor.
	dshaped = c * omega;
	if (self.bob_shape != 1)
	{
		local float f;
		f = self.bob_shape * pow(fabs(s) + 0.05, self.bob_shape - 1);
		if (f > 3)
			f = 3;
		dshaped = dshaped * f;
	}
	target = self.bob_base + self.bob_dir * (self.bob_amp * shaped);
	vel = self.bob_dir * (self.bob_amp * dshaped) + (target - self.origin) * 2;
	// Cap correction speed so recovery after a long block is an
	// ease, not a launch (and a rider is never flung).
	if (vlen(vel) > self.bob_amp * omega * 2 + 64)
		vel = normalize(vel) * (self.bob_amp * omega * 2 + 64);
	self.velocity = vel;
};

void() func_bob_think =
{
	if (!self.bob_on)
		return;
	func_bob_set_velocity();
	self.think = func_bob_think;
	self.nextthink = self.ltime + FUNC_BOB_TICK;
};

// Pusher blocked: ltime (and therefore think) can freeze while
// blocked, so refresh velocity here too - the sine reverses on
// schedule and frees the blocker instead of squeezing forever.
// No damage: bobbing geometry is never a crush weapon.
void() func_bob_blocked =
{
	if (self.bob_on)
		func_bob_set_velocity();
};

void() func_bob_start =
{
	self.bob_on = TRUE;
	self.bob_t0 = time;
	func_bob_set_velocity();
	self.think = func_bob_think;
	self.nextthink = self.ltime + FUNC_BOB_TICK;
};

void() func_bob_use =
{
	if (self.bob_on)
	{
		// Freeze where it is; remember the phase so toggling
		// back on resumes the cycle instead of jumping.
		self.bob_phase0 = self.bob_phase0 +
			(time - self.bob_t0) / self.bob_period;
		self.bob_on = FALSE;
		self.velocity = '0 0 0';
		self.think = func_rotate_noop;
		self.nextthink = 0;
	}
	else
		func_bob_start();
};

void() func_bob =
{
	local float dir_yaw, is_child, is_engine_brush;

	if (!self.model)
	{
		dprint("func_bob: missing brush model\n");
		remove(self);
		return;
	}

	// Period: count (progs_dump), else speed alias, else 2s.
	self.bob_period = self.count;
	if (self.bob_period == 0)
		self.bob_period = self.speed;
	if (self.bob_period == 0)
		self.bob_period = 2;
	if (self.bob_period < 1)
		self.bob_period = 1; // progs_dump minimum cycle

	self.bob_amp = self.height;
	if (self.bob_amp == 0)
		self.bob_amp = 4; // progs_dump default intensity
	if (self.bob_amp < 0)
		self.bob_amp = -self.bob_amp;

	// Sine shaping from waitmin/waitmin2, only when the mapper
	// actually set waitmin (unset = pure sine, the Tremor default).
	self.bob_shape = 1;
	if (self.waitmin > 0)
	{
		local float w2;
		w2 = self.waitmin2;
		if (w2 == 0)
			w2 = 0.75; // progs_dump default
		self.bob_shape = w2 / self.waitmin;
		if (self.bob_shape < 0.4)
			self.bob_shape = 0.4;
		if (self.bob_shape > 2.5)
			self.bob_shape = 2.5;
	}

	// Travel direction. Three spawn paths feed angle differently:
	// engine map load maps "angle" to angles_y (.angle stays 0, model
	// is an inline "*n"); set_prop children get .angle as written and
	// angles_y = angle + the building's yaw (model rewritten to
	// "*n:bsps/<building>.bsp"); .ent/placed spawns set both fields
	// exactly as written. The model name tells the paths apart.
	is_child = (strstrofs(self.model, ":", 0) >= 0);
	is_engine_brush = (substring(self.model, 0, 1) == "*" && !is_child);
	self.bob_dir = '0 0 1'; // default: up/down
	if (self.axis == "x")
		self.bob_dir = '1 0 0';
	else if (self.axis == "y")
		self.bob_dir = '0 1 0';
	else if (self.axis == "z")
		self.bob_dir = '0 0 1';
	else if (self.angle == -1)
		self.bob_dir = '0 0 1';
	else if (self.angle == -2)
		self.bob_dir = '0 0 -1';
	else if (self.angle != 0)
	{
		// Horizontal: a set_prop child's bob direction rotates with
		// its building (angles_y already includes that yaw); other
		// spawns use the angle key itself.
		dir_yaw = is_child ? self.angles_y : self.angle;
		self.bob_dir = [cos(deg2rad(dir_yaw)), sin(deg2rad(dir_yaw)), 0];
	}
	else if (is_engine_brush && self.angles_y == -1)
	{
		self.bob_dir = '0 0 1';
		self.angles_y = 0;
	}
	else if (is_engine_brush && self.angles_y == -2)
	{
		self.bob_dir = '0 0 -1';
		self.angles_y = 0;
	}
	else if (is_engine_brush && self.angles_y != 0)
	{
		// Engine-loaded horizontal angle (angles_y is the direction,
		// not a brush rotation - same convention as func_door).
		dir_yaw = self.angles_y;
		self.bob_dir = [cos(deg2rad(dir_yaw)), sin(deg2rad(dir_yaw)), 0];
		self.angles_y = 0;
	}
	// Brush orientation for set_prop children: angles_y had the
	// direction angle folded in; remove it, keeping building yaw.
	// Other spawns keep angles_y as their brush orientation.
	if (is_child && self.angle != 0)
		self.angles_y -= self.angle;

	setmodel(self, self.model);
	if (self.spawnflags & FUNC_BOB_NONSOLID)
		self.solid = SOLID_NOT;
	else
		self.solid = SOLID_BSP;
	self.movetype = MOVETYPE_PUSH;
	self.bob_base = self.origin;

	// Starting phase: explicit phase key, else random for delay -1.
	self.bob_phase0 = self.phase;
	if (self.delay == -1)
		self.bob_phase0 += random();
	// Sit on the sine path from the first frame (phase 0 = base).
	setorigin(self, self.bob_base +
		self.bob_dir * (self.bob_amp *
			func_bob_shape_sin(sin(self.bob_phase0 * 6.2831853))));

	self.use = func_bob_use;
	self.blocked = func_bob_blocked;

	if ((self.spawnflags & FUNC_BOB_START_OFF) || self.start_off)
	{
		self.bob_on = FALSE;
		self.velocity = '0 0 0';
		return;
	}
	if (self.delay > 0)
	{
		// progs_dump starting delay: sit still, then start.
		self.bob_on = FALSE;
		self.velocity = '0 0 0';
		self.think = func_bob_start;
		self.nextthink = self.ltime + self.delay;
		return;
	}
	func_bob_start();
	if (self.targetname == "") // one that can be switched off goes the old way
	{
		self.mover_kind = MOVER_BOB;
		self.mover_base = self.bob_base;
		self.mover_dir = self.bob_dir * self.bob_amp;
		self.mover_period = self.bob_period;
		self.mover_phase = self.bob_phase0;
		self.mover_shape = self.bob_shape;
		self.mover_t0 = self.bob_t0;
		self.SendEntity = Mover_SendEntity;
		self.SendFlags = 1;
	}
};
