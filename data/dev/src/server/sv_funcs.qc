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

	if (self.rotate_state == ROTATE_OPENING)
	{
		self.rotate_state = ROTATE_OPEN;
		if (self.wait > 0)
		{
			self.think = func_rotate_autoclose;
			self.nextthink = self.ltime + self.wait;
			return;
		}
	}
	else
		self.rotate_state = ROTATE_CLOSED;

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
	duration = fabs(self.rotate_distance) / self.speed;
	self.think = func_rotate_finish;
	self.nextthink = self.ltime + duration;
};

void() func_rotate_use =
{
	// Ignore additional activations while the brush is moving.
	if (self.rotate_state == ROTATE_CLOSED)
		func_rotate_move(TRUE);
	else if (self.rotate_state == ROTATE_OPEN)
		func_rotate_move(FALSE);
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

	if (self.spawnflags & FUNC_ROTATE_START_OPEN)
	{
		self.angles = self.rotate_open_angles;
		self.rotate_state = ROTATE_OPEN;
		if (self.wait > 0)
		{
			self.think = func_rotate_autoclose;
			self.nextthink = self.ltime + self.wait;
		}
	}
	else
		self.rotate_state = ROTATE_CLOSED;
};
