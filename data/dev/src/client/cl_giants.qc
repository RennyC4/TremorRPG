//
// The three giants, as seen by a player (2026-12-27). Rules: server/sv_giants.qc, roads and moves: sh_giants.qc,
// models: dev/tools/giants/{ogre,dragon,spirit}.py
//
// While one roams, nothing comes over the network but "on road 41 since then": Giant_PreDraw works out where it is, with
// its steps, its height over the ground and its lean in a curve. In a fight the server sends where it stands and which move
// has begun; dust, rings, fire, noise and the shaking of the ground all follow the clip here.
//

#define GIANT_FADE 600          // units over which they come out of the haze
#define GIANT_STEP_HEAR 1700
#define GIANT_STEP_SHAKE 1100

.float g_mode, g_road, g_back, g_t0, g_node, g_act, g_act_t0;
.vector g_from, g_aim, g_to;    // g_to: the last place the server gave
.float g_toyaw;
.float g_known;                 // has been drawn: positions ease from here on
.float g_z;                     // how far the ground here is off the road's own height
.float g_step;                  // walking clip, 0 .. 1
.float g_speed;                 // smoothed ground speed: the raw one sawtooths with the 10Hz fight positions
.float g_walk_until;            // keep the walk clip through the pauses between moves (breath, turning)
.float g_blend, g_blend0;       // seconds left of the change from one clip to the other
.float g_oldt;                  // of the running move, last frame: what happened in between
.float g_gone;                  // spirit: how much of it is there, 0 all .. 1 nothing
.float g_yawspeed;
.float g_fire_next;
.float g_headtag;
.float g_seen;                  // boss bar: fades
.float g_barhp;
.vector g_lastorg;

// by day their light has the sun against it: a full one would bleach the ground
float() Giant_Dark = { return (dn_hour < 5.5 || dn_hour > 19.3) ? 1 : 0.28; };

float giant_fx_slam, giant_fx_step, giant_fx_breath, giant_fx_burst, giant_fx_star, giant_fx_trailfire, giant_fx_trailstar, giant_fx_rubble, giant_fx_wisp;

void() Giants_Precache =
{
	float k;
	for (k = 0; k < GIANTS; k++)
		precache_model(Giant_Model(k));
	precache_model("models/giant_boulder.glb");
	precache_sound("giants/step1.wav");
	precache_sound("giants/step2.wav");
	precache_sound("giants/slam.wav");
	precache_sound("giants/boulder.wav");
	precache_sound("giants/wing1.wav");
	precache_sound("giants/wing2.wav");
	precache_sound("giants/breath.wav");
	precache_sound("giants/pulse.wav");
	precache_sound("giants/star.wav");
	precache_sound("giants/vanish.wav");
	precache_sound("giants/well.wav");
	Giant_LoadRoads();
};

void() Giant_Effects =
{
	if (giant_fx_slam)
		return;
	giant_fx_slam = particleeffectnum("giant_slam");
	giant_fx_step = particleeffectnum("giant_step");
	giant_fx_breath = particleeffectnum("giant_breath");
	giant_fx_burst = particleeffectnum("fireball_explode");
	giant_fx_star = particleeffectnum("giant_star");
	giant_fx_trailfire = particleeffectnum("fireball");
	giant_fx_trailstar = particleeffectnum("giant_startrail");
	giant_fx_rubble = particleeffectnum("giant_rubble");
	giant_fx_wisp = particleeffectnum("giant_wisp");
	shaderforname("tremor_giantring", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n }\n}");
	shaderforname("tremor_giantglow", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc gl_src_alpha gl_one\n }\n}");
};

// ---- rings on the ground
// The moving ones (a stomp) and the marks where something is about to come down
#define GIANT_RINGS 8
float gr_t0[GIANT_RINGS];
float gr_max[GIANT_RINGS];
vector gr_org[GIANT_RINGS];
vector gr_col[GIANT_RINGS];
float gr_glow[GIANT_RINGS];

float(float x, float y, float z) Giant_GroundZ =
{
	traceline([x, y, z + 220], [x, y, z - 420], MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1)
		return z;
	return trace_endpos_z;
};

void(vector org, float most, vector col, float glow) Giant_Ring =
{
	float i, best = 0;
	for (i = 0; i < GIANT_RINGS; i++)
	{
		if (gr_max[i] <= 0)
		{
			best = i;
			break;
		}
		if (gr_t0[i] < gr_t0[best])
			best = i;
	}
	gr_t0[best] = time;
	gr_max[best] = most;
	gr_org[best] = org;
	gr_col[best] = col;
	gr_glow[best] = glow;
};

// a band around org between two radii, up units high at the inner edge
void(string sh, vector org, float r0, float r1, float up, vector col, float a0, float a1, float n) Giant_Band =
{
	float i, a, c, s;
	vector p, q, lp = '0 0 0', lq = '0 0 0';
	for (i = 0; i <= n; i++)
	{
		a = i / n * M_PI * 2;
		c = cos(a);
		s = sin(a);
		p = org + [c * r0, s * r0, 0];
		q = org + [c * r1, s * r1, 0];
		p_z = Giant_GroundZ(p_x, p_y, org_z) + 5 + up;
		q_z = Giant_GroundZ(q_x, q_y, org_z) + 5;
		if (i)
		{
			R_BeginPolygon(sh, 0, FALSE);
			R_PolygonVertex(lp, '0 0', col, a0);
			R_PolygonVertex(p, '1 0', col, a0);
			R_PolygonVertex(q, '1 1', col, a1);
			R_PolygonVertex(lq, '0 1', col, a1);
			R_EndPolygon();
		}
		lp = p;
		lq = q;
	}
};

void() Giant_RingsDraw =
{
	float i, r, f;
	string sh;
	for (i = 0; i < GIANT_RINGS; i++)
	{
		if (gr_max[i] <= 0)
			continue;
		r = 60 + (time - gr_t0[i]) * 560; // GIANT_WAVE_SPEED
		if (r > gr_max[i] || time < gr_t0[i])
		{
			gr_max[i] = 0;
			continue;
		}
		f = bound(0, (gr_max[i] - r) / (gr_max[i] * 0.4), 1);
		sh = gr_glow[i] ? "tremor_giantglow" : "tremor_giantring";
		Giant_Band(sh, gr_org[i], r, r + 34, 30, gr_col[i], 0.75 * f, 0.15 * f, 40);
		Giant_Band(sh, gr_org[i], max(10, r - 110), r, 0, gr_col[i], 0, 0.5 * f, 40);
	}
};

void(vector org, float amount, float reach) Giant_Shake =
{
	float d = vlen(org - vPlayerOrigin);
	if (d >= reach)
		return;
	amount *= 1 - d / reach;
	maul_shake = max(maul_shake, bound(0, amount, 1));
	if (amount > 0.12)
		Gamepad_Rumble(0.9 * amount, 0.3 * amount, 0.25);
};

float() Giant_PreDraw;
// ---- what the server says. Must match Giant_SendEntity (sv_giants.qc)
void(float isnew) Giant_Parse =
{
	float bits = readbyte();
	float a, was;

	if (bits & GF_INFO)
	{
		self.g_kind = readbyte();
		self.level = readbyte();
	}
	if (bits & GF_HEALTH)
	{
		a = readshort() / 30000;
		self.max_health = readfloat();
		self.health = ceil(self.max_health * a);
	}
	if (bits & GF_MOVE)
	{
		self.g_mode = readbyte();
		if (self.g_mode == GM_ROAD)
		{
			self.g_road = readbyte();
			self.g_back = readbyte();
			self.g_t0 = readfloat();
		}
		else if (self.g_mode == GM_REST)
		{
			self.g_node = readbyte();
			self.g_toyaw = readshort() / 100;
			self.g_t0 = readfloat();
		}
		else if (self.g_mode == GM_LINE)
		{
			self.g_node = readbyte();
			self.g_t0 = readfloat();
			self.g_from_x = readshort();
			self.g_from_y = readshort();
			self.g_from_z = readshort();
		}
	}
	if (bits & GF_POS)
	{
		self.g_to_x = readshort();
		self.g_to_y = readshort();
		self.g_to_z = readshort();
		self.g_toyaw = readshort() / 100;
	}
	if (bits & GF_ACT)
	{
		was = self.g_act;
		self.g_act = readbyte();
		if (self.g_act)
		{
			a = readfloat();
			if (a != self.g_act_t0 || was != self.g_act)
			{
				self.g_act_t0 = a;
				self.g_oldt = (time - a > 1) ? time - a : 0; // came into sight in the middle of it: what is past stays past
			}
			self.g_aim_x = readshort();
			self.g_aim_y = readshort();
			self.g_aim_z = readshort();
		}
	}
	if (isnew)
	{
		self.classname = "monster"; // for lock-on and everything else that looks for enemies
		self.giant = TRUE;
		self.displayname = Giant_Name(self.g_kind);
		self.movetype = MOVETYPE_NONE;
		self.solid = SOLID_NOT;
		setmodel(self, Giant_Model(self.g_kind));
		setsize(self, [-Giant_Half(self.g_kind), -Giant_Half(self.g_kind), 0], [Giant_Half(self.g_kind), Giant_Half(self.g_kind), Giant_Height(self.g_kind)]);
		self.view_ofs = [0, 0, Giant_Height(self.g_kind) * 0.6];
		self.drawmask = MASK_ENGINE;
		self.predraw = Giant_PreDraw;
		self.worldlight = TRUE;
		self.g_headtag = gettagindex(self, "Head");
		if (timeofday_received)
			DayNight_ApplyLight(self);
	}
};

// ---- clips
float(string clip, float t, float loop, float ease) Giant_Clip =
{
	float f = frameforname(self.modelindex, clip);
	float d;
	if (f < 0)
		f = 0;
	d = frameduration(self.modelindex, f);
	if (f != self.frame)
	{
		self.frame2 = self.frame;
		self.frame2time = self.frame1time;
		self.g_blend = self.g_blend0 = self.g_known ? ease : 0;
		self.frame = f;
	}
	if (loop)
		self.frame1time = t - floor(t / d) * d;
	else
		self.frame1time = bound(0, t, d - 0.1); // past its last frame a clip starts over
	self.g_blend = max(0, self.g_blend - frametime);
	if (self.g_blend0 > 0)
	{
		f = self.g_blend / self.g_blend0;
		self.lerpfrac = f * f * (3 - 2 * f);
	}
	else
		self.lerpfrac = 0;
	return d;
};

#define Giant_When(x) (self.g_oldt < (x) && t >= (x))

void(float ahead, float right, float loud) Giant_StepFX =
{
	vector p;
	float d;
	makevectors([0, self.angles_y, 0]);
	p = self.origin + v_forward * ahead + v_right * right;
	d = vlen(p - vPlayerOrigin);
	if (d > GIANT_STEP_HEAR * 1.5)
		return;
	p_z = Giant_GroundZ(p_x, p_y, self.origin_z);
	pointparticles(giant_fx_step, p + '0 0 6', '0 0 1', loud);
	pointsound(p, random() < 0.5 ? "giants/step1.wav" : "giants/step2.wav", loud, 0.45);
	Giant_Shake(p, 0.55 * loud, GIANT_STEP_SHAKE);
};
void(float loud) Giant_WingFX =
{
	if (vlen(self.origin - vPlayerOrigin) < 3200)
		pointsound(self.origin, random() < 0.5 ? "giants/wing1.wav" : "giants/wing2.wav", loud, 0.3);
};

vector() Giant_Head =
{
	if (self.g_headtag)
		return gettaginfo(self, self.g_headtag);
	return self.origin + [0, 0, Giant_Height(self.g_kind) * 0.8];
};

// dust, rings and noise of the running move, t seconds in
void(float t) Giant_ActFX =
{
	float a = self.g_act, k, d = vlen(self.origin - vPlayerOrigin);
	vector v, dir;

	if (d > 5000)
		return;
	Giant_Act(a);
	makevectors([0, self.angles_y, 0]);
	if (a == GA_ROAR && Giant_When(ga_hit))
		Giant_Shake(self.origin, 0.6, 1500);
	if (a == GA_SLAM || a == GA_STOMP || a == GA_LAND || a == GA_DEATH)
	{
		if (Giant_When(ga_hit))
		{
			if (a == GA_SLAM)
				v = v_forward * 275 + v_right * 20;
			else if (a == GA_STOMP)
				v = v_right * 55 + v_forward * 40;
			else
				v = '0 0 0';
			v = self.origin + v;
			v_z = Giant_GroundZ(v_x, v_y, self.origin_z);
			if (a != GA_DEATH || self.g_kind != GIANT_SPIRIT)
			{
				pointparticles(giant_fx_slam, v + '0 0 4', '0 0 1', 1);
				pointsound(v, "giants/slam.wav", 1, 0.25);
				Giant_Shake(v, 1.2, 1600);
			}
			if (a == GA_STOMP)
				Giant_Ring(v, 780, '0.72 0.62 0.46', FALSE);
			if (a == GA_LAND)
				Giant_Ring(v, 700, '0.80 0.60 0.40', FALSE);
		}
	}
	if (a == GA_SWEEP || a == GA_TAIL || a == GA_SWIPE)
	{
		if (Giant_When(ga_hit - 0.3))
			Giant_WingFX(1);
		if (a != GA_SWIPE && Giant_When(ga_hit))
			Giant_StepFX(a == GA_TAIL ? -330 : 230, 0, 0.8);
	}
	if (a == GA_BITE && Giant_When(ga_hit))
		Giant_StepFX(330, 0, 0.7);
	if (a == GA_THROW && Giant_When(0.88)) // tears it out of the ground
	{
		v = self.origin + v_forward * 160 - v_right * 100;
		v_z = Giant_GroundZ(v_x, v_y, self.origin_z);
		pointparticles(giant_fx_rubble, v, '0 0 1', 1);
		pointsound(v, "giants/boulder.wav", 0.7, 0.4);
	}
	if (a == GA_TAKEOFF)
	{
		if (Giant_When(0.55) || Giant_When(1.4))
		{
			Giant_WingFX(1);
			Giant_StepFX(0, 160, 1);
			Giant_StepFX(0, -160, 1);
		}
	}
	if (a == GA_BREATH)
	{
		if (Giant_When(ga_hit - 0.05))
			sound(self, CHAN_WEAPON, "giants/breath.wav", 1, 0.3);
		if (t > ga_hit && t < 3.0 && self.g_fire_next < time)
		{
			self.g_fire_next = time + 0.03;
			k = 34 - 68 * bound(0, (t - 1.08) / 1.87, 1);
			v = Giant_Head();
			makevectors([0, self.angles_y + k, 0]);
			dir = self.origin + v_forward * 760;
			dir_z = Giant_GroundZ(dir_x, dir_y, self.origin_z) + 10;
			dir = normalize(dir - v);
			pointparticles(giant_fx_breath, v + dir * 70, dir, 1);
			dynamiclight_add(v + dir * 300, 420 + random() * 60, '0.8 0.3 0.08' * (0.4 + 0.6 * Giant_Dark()));
		}
	}
	if (a == GA_PULSE && Giant_When(ga_hit))
	{
		Giant_Ring(self.origin, 900, '0.35 0.75 1', TRUE);
		pointparticles(giant_fx_star, self.origin + '0 0 200', '0 0 1', 3);
		pointsound(self.origin, "giants/pulse.wav", 1, 0.3);
		Giant_Shake(self.origin, 0.7, 1300);
	}
	if (a == GA_WELL)
	{
		if (Giant_When(0.2))
			sound(self, CHAN_WEAPON, "giants/well.wav", 1, 0.4);
		if (t < ga_hit)
		{
			// closes in on it, and the edge of what is coming
			k = 1 - (t * 1.4 - floor(t * 1.4));
			Giant_Band("tremor_giantglow", self.origin, 940 * k, 940 * k + 50, 0, '0.3 0.55 1', 0.35 * (1 - k), 0, 40);
			Giant_Band("tremor_giantglow", self.origin, 352, 368, 0, '0.6 0.85 1', 0.7 * t / ga_hit, 0.7 * t / ga_hit, 40);
			dynamiclight_add(self.origin + '0 0 220', 300 + 260 * t / ga_hit, '0.25 0.5 1.1' * Giant_Dark());
		}
		if (Giant_When(ga_hit))
		{
			pointparticles(giant_fx_star, self.origin + '0 0 120', '0 0 1', 5);
			pointsound(self.origin, "giants/pulse.wav", 1, 0.25);
			Giant_Ring(self.origin, 460, '0.6 0.85 1', TRUE);
			Giant_Shake(self.origin, 1, 1300);
		}
	}
	if (a == GA_VANISH && Giant_When(0.1))
	{
		pointparticles(giant_fx_wisp, self.origin + '0 0 200', '0 0 1', 2);
		pointsound(self.origin, "giants/vanish.wav", 1, 0.4);
	}
	if (a == GA_APPEAR && Giant_When(0.02))
		pointparticles(giant_fx_wisp, self.origin + '0 0 200', '0 0 1', 2);
	if (a == GA_DEATH && self.g_kind == GIANT_SPIRIT && t < 3.6 && self.g_fire_next < time)
	{
		self.g_fire_next = time + 0.1;
		pointparticles(giant_fx_wisp, self.origin + [crandom() * 60, crandom() * 60, 60 + random() * 330], '0 0 1', 1);
	}
};

// ---- where it is and what it does, every frame
float() Giant_PreDraw =
{
	vector p, d;
	float t, dist, speed = 0, yaw, k, air = FALSE, fade, len, f, view;
	string clip;

	Giant_Effects();

	// place
	if (self.g_mode == GM_ROAD || self.g_mode == GM_LINE)
	{
		t = time - self.g_t0;
		if (self.g_mode == GM_ROAD)
		{
			len = giant_road_len[self.g_road];
			dist = Giant_Travelled(t, len, Giant_RoamSpeed(self.g_kind), Giant_RoamEase(self.g_kind));
			p = Giant_RoadPos(self.g_road, self.g_back, dist);
		}
		else
		{
			len = max(1, vlen(giant_node[self.g_node] - self.g_from));
			dist = Giant_Travelled(t, len, Giant_RoamSpeed(self.g_kind), Giant_RoamEase(self.g_kind));
			p = Giant_LinePos(self.g_kind, self.g_from, giant_node[self.g_node], len, dist);
		}
		speed = Giant_RoamSpeed(self.g_kind) * bound(0, min(t, len / Giant_RoamSpeed(self.g_kind) + Giant_RoamEase(self.g_kind) - t) / Giant_RoamEase(self.g_kind), 1);
		d = giant_way;
		yaw = LockOn_ViewYaw(d);
		air = (self.g_kind == GIANT_DRAGON);
	}
	else if (self.g_mode == GM_REST)
	{
		p = giant_node[self.g_node];
		yaw = self.g_toyaw;
		d = '0 0 0';
	}
	else
	{
		p = self.g_to;
		yaw = self.g_toyaw;
		air = (self.g_mode == GM_AIR);
		if (self.g_known)
		{
			d = p - self.origin;
			if (vlen(d) < 900 && !(self.g_act == GA_APPEAR && time - self.g_act_t0 < 0.3))
				p = self.origin + d * min(1, frametime * (air ? 9 : 7));
			d = p - self.origin;
			d_z = 0;
			if (frametime > 0)
				speed = min(600, vlen(d) / frametime);
		}
		d = '0 0 0';
	}
	view = vlen(p - vPlayerOrigin);
	if (!air && self.g_mode != GM_FREE)
	{
		// the road knows the ground every few steps, up close it counts exactly
		if (view < 3000)
		{
			k = Giant_GroundZ(p_x, p_y, p_z) - p_z;
			self.g_z = self.g_known ? self.g_z + (k - self.g_z) * min(1, frametime * 6) : k;
		}
		p_z += self.g_z;
	}

	// turning takes them a while
	k = yaw - self.angles_y;
	k -= floor((k + 180) / 360) * 360;
	if (self.g_known)
	{
		f = (self.g_mode == GM_FREE) ? 130 : 75;
		k = bound(-f * frametime, k * min(1, frametime * 6), f * frametime);
	}
	if (frametime > 0)
		self.g_yawspeed += (k / frametime - self.g_yawspeed) * min(1, frametime * 2);
	self.angles_y += k;
	self.angles_y -= floor((self.angles_y + 180) / 360) * 360;
	self.angles_x = self.angles_z = 0;
	if (air && self.g_mode != GM_AIR)
	{
		self.angles_x = LockOn_ViewPitch(d) * 0.6 * bound(0, speed / 200, 1);
		self.angles_z = bound(-32, self.g_yawspeed * -1.4, 32);
	}
	setorigin(self, p);

	// In a fight the positions arrive ten times a second and the easing above turns that
	// into a speed that sawtooths (about 0.7x..1.4x the real one), and every act, breath
	// and turn-in-place drops it to nothing. Fed straight into the clip choice below that
	// flipped Walk -> Idle -> act -> Walk, restarting the blend each time and never
	// finishing a stride: the chase animation looked like it kept resetting. Roaming
	// never showed it, its speed comes from the road formula. So: smooth the speed, and
	// hold the walk clip through short pauses; the stride phase advances with the
	// smoothed speed, so it eases to a stop instead of resetting while paused.
	if (self.g_mode == GM_FREE || self.g_mode == GM_AIR)
	{
		if (frametime > 0)
			self.g_speed += (speed - self.g_speed) * min(1, frametime * 3);
		if (self.g_speed > 60)
			self.g_walk_until = time + 0.9;
	}
	else
		self.g_speed = speed; // roaming: the road formula is already smooth

	// how much of it can be seen
	k = GIANT_SEND_DIST;
	if (draw_distance_now > 0)
		k = min(k, draw_distance_now);
	fade = bound(0, (k - view) / GIANT_FADE, 1);
	t = time - self.g_act_t0;
	if (self.g_act == GA_VANISH)
		fade *= 1 - bound(0, (t - 0.25) / 0.55, 1);
	else if (self.g_act == GA_APPEAR)
		fade *= bound(0, t / 0.6, 1);
	else if (self.g_act == GA_DEATH)
		fade *= (self.g_kind == GIANT_SPIRIT) ? 1 - bound(0, (t - 1.4) / 2.2, 1) : 1 - bound(0, (t - 68) / 5, 1);

	// clip
	if (self.g_act && !(self.g_act == GA_TAKEOFF && t > 2.15))
	{
		Giant_Act(self.g_act);
		Giant_Clip(ga_clip, t, self.g_act == GA_STUN, 0.25);
		Giant_ActFX(t);
		self.g_oldt = t;
		if (time < self.g_walk_until && self.g_act != GA_STUN && self.g_act != GA_DEATH && self.g_act != GA_VANISH)
			self.g_walk_until = time + 0.9; // was chasing into this move: resume the stride after it, no Idle in between
	}
	else if (self.g_kind == GIANT_DRAGON && air)
	{
		if (self.g_mode == GM_AIR && self.g_speed < 360) // air circle is 340 now: Hover must still exist (recheck)
		{
			clip = "Hover";
			k = 1.6;
		}
		else if (self.g_mode != GM_AIR && (d_z < -0.12 || (d_z < 0.05 && sin(time * 0.35) > 0.35)))
		{
			clip = "Glide";
			k = 4;
		}
		else
		{
			clip = "Fly";
			k = 1.9 / (1 + bound(0, d_z, 0.5));
		}
		f = self.g_step;
		self.g_step += frametime / k;
		self.g_step -= floor(self.g_step);
		if (clip != "Glide" && f < 0.12 && self.g_step >= 0.12)
			Giant_WingFX(0.8);
		Giant_Clip(clip, self.g_step * frameduration(self.modelindex, frameforname(self.modelindex, clip)), TRUE, 0.6);
	}
	else if (self.g_speed > 14 || time < self.g_walk_until)
	{
		if (self.g_kind == GIANT_SPIRIT)
		{
			clip = "Move";
			k = bound(0.3, self.g_speed / 150, 1.6) / 3.6; // drifts faster as it closes, eases near-still when paused
		}
		else
		{
			clip = "Walk";
			k = self.g_speed / ((self.g_kind == GIANT_OGRE) ? 340 : 167); // units the feet cover in one round of the clip
		}
		f = self.g_step;
		self.g_step += frametime * k;
		if (self.g_kind == GIANT_OGRE && self.g_speed > 14)
		{
			if (f < 0.5 && self.g_step >= 0.5)
				Giant_StepFX(95, 66, 1);
			if (self.g_step >= 1)
				Giant_StepFX(95, -66, 1);
		}
		else if (self.g_kind == GIANT_DRAGON && self.g_speed > 14)
		{
			if ((f < 0.5 && self.g_step >= 0.5) || self.g_step >= 1)
				Giant_StepFX(100, (self.g_step >= 1) ? -70 : 70, 0.55);
		}
		self.g_step -= floor(self.g_step);
		Giant_Clip(clip, self.g_step * frameduration(self.modelindex, frameforname(self.modelindex, clip)), TRUE, 0.5);
	}
	else if (self.g_kind == GIANT_DRAGON && self.g_mode == GM_REST && time - self.g_t0 > 9)
		Giant_Clip("Sleep", time, TRUE, 2.5);
	else
		Giant_Clip("Idle", time + self.g_kind * 1.3, TRUE, 0.6);

	if (self.g_kind == GIANT_SPIRIT && fade > 0.05 && view < 3500)
	{
		dynamiclight_add(self.origin + '0 0 260', 520 * fade, '0.16 0.32 0.66' * Giant_Dark());
		if (self.g_fire_next < time && !self.g_act)
		{
			self.g_fire_next = time + 0.25;
			pointparticles(giant_fx_wisp, self.origin + [crandom() * 90, crandom() * 90, 30 + random() * 60], '0 0 1', 0.5);
		}
	}
	self.g_known = TRUE;
	Net_AddEntityFaded(self, fade);
	return PREDRAW_NEXT;
};

// ---- things they throw
.float gs_kind, gs_t0, gs_time, gs_radius, gs_done, gs_next;
.vector gs_from, gs_to;

float() GiantShot_PreDraw =
{
	float t = (time - self.gs_t0) / self.gs_time;
	float dist, r, a;
	vector p, fw, old;
	entity me = self;

	Giant_Effects();
	if (self.gs_done)
		return PREDRAW_NEXT;
	if (t >= 1)
	{
		self.gs_done = TRUE;
		p = self.gs_to;
		if (self.gs_kind == GS_ROCK)
		{
			pointparticles(giant_fx_slam, p + '0 0 4', '0 0 1', 0.7);
			pointparticles(giant_fx_rubble, p + '0 0 10', '0 0 1', 1);
			pointsound(p, "giants/boulder.wav", 1, 0.35);
			Giant_Shake(p, 0.8, 900);
		}
		else if (self.gs_kind == GS_FIRE)
		{
			pointparticles(giant_fx_burst, p + '0 0 30', '0 0 1', 1.6);
			pointsound(p, "magic/fireball_explode.wav", 1, 0.35);
			Giant_Shake(p, 0.55, 800);
		}
		else
		{
			pointparticles(giant_fx_star, p + '0 0 24', '0 0 1', 1);
			pointsound(p, "giants/star.wav", 0.9, 0.5);
			Giant_Shake(p, 0.25, 450);
		}
		return PREDRAW_NEXT;
	}

	// where it will come down
	r = self.gs_radius;
	a = 0.25 + 0.55 * bound(0, t, 1);
	fw = (self.gs_kind == GS_STAR) ? '0.45 0.75 1' : '1 0.42 0.16';
	Giant_Band("tremor_giantglow", self.gs_to, r - 9, r, 0, fw, a, a, 28);
	Giant_Band("tremor_giantglow", self.gs_to, 0, r * bound(0.05, t, 1), 0, fw, 0.02, a * 0.42, 28);

	t = bound(0, t, 1);
	dist = vlen(self.gs_to - self.gs_from);
	p = self.gs_from + (self.gs_to - self.gs_from) * t;
	p_z += dist * ((self.gs_kind == GS_ROCK) ? 0.22 : (self.gs_kind == GS_FIRE) ? 0.03 : 0.14) * 4 * t * (1 - t);
	old = self.origin;
	setorigin(self, p);
	if (self.gs_kind == GS_ROCK)
	{
		self.angles_x += frametime * 260;
		self.angles_y += frametime * 90;
		addentity(me);
	}
	else
	{
		makevectors(getproperty(VF_ANGLES));
		a = (self.gs_kind == GS_FIRE) ? 46 : 30;
		fw = (self.gs_kind == GS_FIRE) ? '1 0.55 0.2' : '0.6 0.85 1';
		Shard_Quad(p, v_right * a * 1.8, v_up * a * 1.8, fw, 0.85);
		Shard_Quad(p, v_right * a * 0.8, v_up * a * 0.8, '1 1 1', 0.8);
		dynamiclight_add(p, (self.gs_kind == GS_FIRE) ? 330 : 190, ((self.gs_kind == GS_FIRE) ? '0.8 0.32 0.09' : '0.25 0.5 0.95') * (0.4 + 0.6 * Giant_Dark()));
		if (self.gs_next < time)
		{
			self.gs_next = time + 0.035;
			pointparticles((self.gs_kind == GS_FIRE) ? giant_fx_trailfire : giant_fx_trailstar, p, normalize(old - p), 1);
		}
	}
	return PREDRAW_NEXT;
};

void(float isnew) GiantShot_Parse =
{
	self.gs_kind = readbyte();
	self.gs_from_x = readshort();
	self.gs_from_y = readshort();
	self.gs_from_z = readshort();
	self.gs_to_x = readshort();
	self.gs_to_y = readshort();
	self.gs_to_z = readshort();
	self.gs_t0 = readfloat();
	self.gs_time = readbyte() / 50;
	self.gs_radius = readbyte() * 4;
	if (!isnew)
		return;
	self.classname = "giantshot";
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.drawmask = MASK_ENGINE;
	self.predraw = GiantShot_PreDraw;
	setorigin(self, self.gs_from);
	if (self.gs_kind == GS_ROCK)
	{
		setmodel(self, "models/giant_boulder.glb");
		self.scale = self.gs_radius / 170;
		self.worldlight = TRUE;
		if (timeofday_received)
			DayNight_ApplyLight(self);
	}
};

// ---- the bar at the top of the screen while one fights nearby
void() Giant_Bar =
{
	entity g, who = world;
	float d, best = 2600, w, h, a;
	vector p;
	string s;

	for (g = world; (g = findfloat(g, giant, TRUE)); )
	{
		d = vlen(g.origin - vPlayerOrigin);
		a = 0;
		if (d < 2600 && g.health > 0 && (g.g_mode == GM_FREE || g.g_mode == GM_AIR))
			a = 1;
		if (g.health <= 0 && g.g_act == GA_DEATH && time - g.g_act_t0 < 2.5)
			a = 1;
		g.g_seen = bound(0, g.g_seen + (a ? 1 : -1) * frametime * 1.8, 1);
		if (g.g_seen <= 0)
			g.g_barhp = 1;
		if (g.g_seen > 0 && d < best)
		{
			best = d;
			who = g;
		}
	}
	if (!who)
		return;
	a = who.g_seen;
	w = min(420, g_width * 0.46);
	h = 9;
	p = [g_width * 0.5 - w * 0.5, 106]; // under the quest messages
	d = bound(0, who.health / max(1, who.max_health), 1);
	who.g_barhp = max(d, who.g_barhp - frametime * 0.12); // what was just lost, in pale
	s = who.displayname;
	d = stringwidth(s, TRUE, [14, 14]);
	drawstring([g_width * 0.5 - d * 0.5 + 1, p_y - 17], s, [14, 14], '0 0 0', a, 0);
	drawstring([g_width * 0.5 - d * 0.5, p_y - 18], s, [14, 14], '0.96 0.88 0.70', a, 0);
	drawfill(p - '2 2', [w + 4, h + 4], '0 0 0', 0.75 * a, 0);
	drawfill(p, [w * who.g_barhp, h], '0.80 0.70 0.50', a, 0);
	d = bound(0, who.health / max(1, who.max_health), 1);
	drawfill(p, [w * d, h], (who.g_act == GA_STUN) ? '0.85 0.55 0.10' : '0.62 0.07 0.05', a, 0);
	drawfill(p, [w * d, 2], '1 1 1', 0.16 * a, 0);
};
