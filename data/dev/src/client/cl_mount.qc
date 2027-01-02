// Horses, what you see (2026-12-29). The server says which horse is under a player (.mount, from the player's net flags); the horse itself
// exists only here. The rider's clips (Ride, RideGallop) hold the body at saddle height, so armor, cape and hair follow by themselves.

.float horse_pitch;  // smoothed slope of the ground
.float horse_kind;   // the model it has
.float horse_hoof;   // gallop sample toggle: gallop0/gallop1 alternate, never repeat by chance
#define MOUNT_VIEW 27 // eyes this much higher in the saddle
#define MOUNT_SADDLE 51 // the horse tips over around this point

// How much higher a player's head is than on foot: name tag, health bar, lock-on mark, where others look
float(entity e) Rider_Lift =
{
	return e.mount ? MOUNT_VIEW : 0;
};

float() Mount_ViewLift =
{
	if (localplayer)
		if (localplayer.mount)
			return MOUNT_VIEW;
	return 0;
};

// Left and right turn the horse (and with it the camera): a horse doesn't step aside. Quick at a stand, wider at a gallop.
// Returns the turned view for this frame
#define MOUNT_TURN 125
#define MOUNT_TURN_FAST 85
float mount_turn; // eased, -1 .. 1
vector(vector ang) Mount_Steer =
{
	float want = 0, d;
	vector v;
	if (localplayer)
		if (localplayer.mount && !lock_on_active && !camorbit_active && getstatf(STAT_HEALTH) > 0 && getstatf(STAT_MENU) <= 1)
			want = mount_side;
	mount_turn = want + (mount_turn - want) * pow(0.5, bound(0, frametime, 0.1) / 0.07);
	if (fabs(mount_turn) < 0.01)
		return ang;
	if (!localplayer)
		return ang;
	if (!localplayer.mount)
	{
		mount_turn = 0;
		return ang;
	}
	v = localplayer.velocity;
	v_z = 0;
	d = MOUNT_TURN + (MOUNT_TURN_FAST - MOUNT_TURN) * bound(0, vlen(v) / 500, 1);
	ang_y = anglemod(ang_y - mount_turn * d * bound(0, frametime, 0.1));
	setproperty(VF_CL_VIEWANGLES_Y, ang_y);
	return ang;
};

void() Mount_Precache =
{
	float i;
	for (i = 1; i <= MOUNT_KINDS; i++)
		precache_model(Mount_Model(i));
	precache_model("models/stable_rail.glb");
	precache_sound("horse/step0.wav");
	precache_sound("horse/step1.wav");
	precache_sound("horse/gallop0.wav");
	precache_sound("horse/gallop1.wav");
};

entity(float kind) Horse_New =
{
	entity h = spawn();
	h.classname = "horse";
	h.drawmask = 0; // drawn by hand
	setmodel(h, Mount_Model(kind));
	h.horse_kind = kind;
	h.frame = frameforname(h.modelindex, "Idle");
	h.frame1time = random() * 5;
	h.lerpfrac = 0;
	return h;
};

// The horse's clip for a speed, blended into from the last one
void(entity h, string clip, float rate) Horse_Play =
{
	float f = frameforname(h.modelindex, clip);
	if (f < 0)
		return;
	if (h.frame != f)
	{
		h.frame2 = h.frame;
		h.frame2time = h.frame1time;
		h.lerpfrac = 1;
		h.frame = f;
		h.frame1time = 0;
	}
	h.frame1time += frametime * rate;
	h.frame2time += frametime * rate;
	h.lerpfrac = max(0, h.lerpfrac - frametime / 0.18);
};

// The rider's clip. self = the player, before the skeleton is posed. Instead of every other animation
void() Mount_Rider =
{
	string clip = "Ride";
	float f, was, len;

	if (self.horse_vfx)
		if (self.horse_vfx.frame == frameforname(self.horse_vfx.modelindex, "Gallop"))
			clip = "RideGallop";
	f = frameforname(self.modelindex, clip);
	if (f < 0)
		return;
	was = (self.frame == f);
	self.anim_state = ANIM_EMOTE; // whatever comes after starts afresh
	if (!was)
	{
		self.frame = f;
		self.frame1time = 0;
	}
	len = frameduration(self.modelindex, f);
	if (clip == "RideGallop")
	{	// up and down with the horse
		float hl = frameduration(self.horse_vfx.modelindex, self.horse_vfx.frame);
		if (hl > 0)
			self.frame1time = (self.horse_vfx.frame1time / hl) * len;
	}
	else
		self.frame1time += frametime * bound(0.35, vlen(self.velocity) / 90, 1.6);
};

// self = the player, standing where he is drawn this frame
void() Mount_Draw =
{
	entity h;
	vector vel, org, fwd, up;
	float speed, fdot, len, before, beats, za, zb, want, ground;

	if (!self.mount)
	{
		if (self.horse_vfx)
		{
			remove(self.horse_vfx);
			self.horse_vfx = __NULL__;
		}
		return;
	}
	if (self.horse_vfx)
		if (self.horse_vfx.horse_kind != self.mount)
		{
			remove(self.horse_vfx);
			self.horse_vfx = __NULL__;
		}
	if (!self.horse_vfx)
	{
		self.horse_vfx = Horse_New(self.mount);
		self.horse_pitch = 0;
	}
	h = self.horse_vfx;

	vel = self.velocity;
	vel_z = 0;
	speed = vlen(vel);
	makevectors([0, self.angles_y, 0]);
	fwd = v_forward;
	fdot = (speed > 5) ? dotproduct(normalize(vel), fwd) : 1;
	ground = (self.flags & FL_ONGROUND) || self.pm_sliding;

	before = h.frame1time;
	beats = 0;
	if (!ground && fabs(self.velocity_z) > 90)
		Horse_Play(h, "Jump", 1);
	else if (speed < 12)
		Horse_Play(h, "Idle", 1);
	else if (fdot < -0.3)
	{
		Horse_Play(h, "Backpedal", bound(0.6, speed / 40, 3));
		beats = 2;
	}
	else if (speed < 95)
	{
		Horse_Play(h, "Walk", bound(0.6, speed / 40, 2.4));
		beats = 2;
	}
	else if (speed < 290)
	{
		Horse_Play(h, "Trot", bound(0.7, speed / 129, 2.1));
		beats = 2;
	}
	else
	{
		Horse_Play(h, "Gallop", bound(0.75, speed / 385, 1.5));
		beats = 1;
	}

	// hooves: a sound each time the clip passes a beat
	len = frameduration(h.modelindex, h.frame) / max(1, beats);
	if (beats && ground && len > 0)
		if (floor(before / len) != floor(h.frame1time / len))
		{
			if (self.waterlevel)
				sound(self, CHAN_AUTO, (random() < 0.5) ? "move_wade0.wav" : "move_wade1.wav", 0.25, ATTN_NORM);
			else if (beats == 1)
			{
				// Alternate the two gallop samples (cook pass B): random
				// repeats read as a stumble in the stride. Same samples,
				// same approved level, only the order is fixed.
				self.horse_hoof = !self.horse_hoof;
				sound(self, CHAN_BODY, self.horse_hoof ? "horse/gallop0.wav" : "horse/gallop1.wav", 0.45, ATTN_NORM);
			}
			else
				sound(self, CHAN_BODY, (random() < 0.5) ? "horse/step0.wav" : "horse/step1.wav", 0.35, ATTN_NORM);
		}

	// lies along the slope, tipped around the saddle so that the rider stays in it
	want = 0;
	if (ground)
	{
		traceline(self.origin + fwd * 24 + '0 0 40', self.origin + fwd * 24 - '0 0 40', MOVE_NOMONSTERS, self);
		za = trace_endpos_z;
		traceline(self.origin - fwd * 24 + '0 0 40', self.origin - fwd * 24 - '0 0 40', MOVE_NOMONSTERS, self);
		zb = trace_endpos_z;
		want = bound(-24, atan2(za - zb, 48) * 57.29578, 24);
	}
	else
		want = bound(-14, self.velocity_z * 0.06, 14);
	self.horse_pitch += (want - self.horse_pitch) * bound(0, frametime * 9, 1);
	makevectors([-self.horse_pitch, self.angles_y, 0]); // + = nose up
	up = v_up;
	org = self.origin + [0, 0, MOUNT_SADDLE] - up * MOUNT_SADDLE;

	setorigin(h, org);
	h.angles = [-self.horse_pitch, self.angles_y, 0]; // the same angles as makevectors above: this engine doesn't turn a glb's pitch round
	h.alpha = (self.net_fade < 1) ? max(0.01, self.net_fade) : self.alpha;
	DayNight_ApplyLight(h);
	addentity(h);
};

//
// The stable in Elderfen: three horses at the rail, only here and only while someone is near
//
#define STABLE_ORG '-1330 -905 100'
#define STABLE_DIST 1800
entity stable_horse[MOUNT_KINDS];
entity stable_rail;

vector(float i) Stable_Spot =
{
	return [i * 92 - 92, 0, 0];
};

void() Stable_Draw =
{
	float i, on;
	entity h;

	on = FALSE;
	if (localplayer)
		if (dn_ishmp)
			if (vlen(getproperty(VF_ORIGIN) - STABLE_ORG) < STABLE_DIST)
				on = TRUE;
	if (on && !stable_rail)
	{
		stable_rail = spawn();
		stable_rail.drawmask = 0;
		setmodel(stable_rail, "models/stable_rail.glb");
		tracebox(STABLE_ORG + '0 66 60', '-4 -4 0', '4 4 4', STABLE_ORG + '0 66 -80', MOVE_NOMONSTERS, stable_rail);
		setorigin(stable_rail, trace_endpos);
		stable_rail.angles = '0 270 0';
	}
	if (stable_rail)
	{
		if (on)
		{
			DayNight_ApplyLight(stable_rail);
			addentity(stable_rail);
		}
		else
		{
			remove(stable_rail);
			stable_rail = __NULL__;
		}
	}
	for (i = 0; i < MOUNT_KINDS; i++)
	{
		h = stable_horse[i];
		if (!on)
		{
			if (h)
				remove(h);
			stable_horse[i] = __NULL__;
			continue;
		}
		if (!h)
		{
			h = stable_horse[i] = Horse_New(i + 1);
			setorigin(h, STABLE_ORG + Stable_Spot(i));
			tracebox(h.origin + '0 0 60', '-4 -4 0', '4 4 4', h.origin - '0 0 80', MOVE_NOMONSTERS, h);
			setorigin(h, trace_endpos);
			h.angles = [0, 90 + (i - 1) * 7, 0];
		}
		Horse_Play(h, "Idle", 0.85 + i * 0.1);
		DayNight_ApplyLight(h);
		addentity(h);
	}
};
