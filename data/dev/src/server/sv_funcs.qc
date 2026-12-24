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
