//
// Misc stuff, entity effects/drawing and so forth
//

.float cnt;

// check if player is looking at target | direction from viewer → target
float(entity viewer, entity target) is_facing =
{
    vector dir = target.origin - viewer.origin;
    dir_z = 0; // ignore vertical difference
    dir = normalize(dir);

    makevectors([0, viewer.angles_y, 0]); // yaw only

    float dot = dir * v_forward;

    if (dot > 0.925) // strict small cone
        return TRUE;

    return FALSE;
};

//
// Water Fountain
//

float(void) Fountain_PreDraw =
{
	if (self.last_update_time < time)
	{
		if (timeofday != TIME_NIGHT)
		{
			pointparticles(PART_FOUNTAIN, self.origin);
			if (self.cnt < time)
			{
				sound(self, CHAN_VOICE, "ambience/fountain.wav", 1, ATTN_IDLE);
				self.cnt = time + 9.8;
			}
		}
		else // shut off at night
		{
			if (self.cnt > time)
			{
				sound(self, CHAN_VOICE, __NULL__, 1, ATTN_IDLE);
				self.cnt = time;
			}
		}
		self.last_update_time = time + 0.1;
	}

    addentity(self);
    return PREDRAW_NEXT;
};

//
// Wall Torch 1
//

float(void) WallTorch1_PreDraw =
{
	if (self.last_update_time < time)
	{
		makevectors(self.angles);
		pointparticles(PART_WTORCH1, self.origin + v_forward * 18 + v_up * 22);
		self.last_update_time = time + 0.1;
	}

    addentity(self);
    return PREDRAW_NEXT;
};

//
// Wall Torch 2
//

float(void) WallTorch2_PreDraw =
{
	if (self.last_update_time < time)
	{
		makevectors(self.angles);
		pointparticles(PART_WTORCH1, self.origin + v_forward * 2 + v_up * 38);
		self.last_update_time = time + 0.1;
	}

    addentity(self);
    return PREDRAW_NEXT;
};

//
// Bonfire
//

float(void) Bonfire_PreDraw =
{
    if (self.last_update_time < time)
    {
        pointparticles(PART_BONFIRE, self.origin);
        self.last_update_time = time + 0.2;
    }

    self.pflags = PFLAGS_CORONA;
	self.light_lev = 450;
	self.color = [1, .25, 0];
	self.style = 6;
	self.view_ofs = [0, 0, 46];

    // Only for local player
    for (entity e = world; (e = find(e, classname,"player")); )
	{
		float dist = vlen(e.origin - self.origin);
		if (dist <= (USEDISTANCE * 1.13) && e.entnum == player_localentnum && visible_ofs(e) && is_facing(e, self))
			Draw_BonfireUse = TRUE;
	}

    addentity(self);
    return PREDRAW_NEXT;
};

//
// Dynamic Light
//

float(void) Dlight_PreDraw =
{
    addentity(self);
    return PREDRAW_NEXT;
};

//
// NPCs
//

float(void) NPC_PreDraw =
{
	// Face the nearest visible player within range (checking every player in turn made the last one win)
	entity nearest = world;
	float nearest_dist = 125;
	for (entity b = world; (b = find(b, classname, "player"));) 
	{
		float dist = vlen(b.origin - self.origin);
		if (dist <= nearest_dist && visible_ofs(b))
		{
			nearest = b;
			nearest_dist = dist;
		}
	}
	self.goalentity = nearest;
	if (nearest)
		TurnToTarget(0.75);
	else
		TurnToTarget(0.35);

    // Only for local player
    for (entity e = world; (e = find(e, classname,"player")); )
	{
		float dist = vlen(e.origin - self.origin);
		if (dist <= (USEDISTANCE * 1.13) && e.entnum == player_localentnum && visible_ofs(e) && is_facing(e, self))
			Draw_NPCUse = TRUE;
	}

	// Wizard particles
	if (self.part_vfx == 1)
	{
		if (self.last_update_time < time)
		{
			pointparticles(PART_WIZARD_F, self.origin);
			self.last_update_time = time + 0.1;
		}
	}

	// animate
	float speed = 1;
	speed *= frametime;


    self.frame1time += speed;

    addentity(self);
    return PREDRAW_NEXT;
};

//
// Fishing Node
//

.vector base_origin;
.float swim_phase;
.float swim_speed;
.float swim_radius;
float(void) FishNode_PreDraw =
{
    vector org;
    float t;

	if (!self.swim_speed)
	{
		self.swim_phase  = random() * 6.28318; // 0 → 2π
		self.swim_speed  = 0.6 + random() * 0.8; // slight variation
		self.swim_radius = 24 + random() * 16; // vary circle size
	}

	float radius = self.swim_radius;
	
    // ----------
    // Fade logic
    // ----------
    float fading = (self.alpha != self.target_alpha);

    if (fading)
    {
        float step = frametime * self.fade_speed;

        if (self.alpha < self.target_alpha)
        {
            self.alpha += step;
            if (self.alpha >= self.target_alpha)
                self.alpha = self.target_alpha;
        }
        else
        {
            self.alpha -= step;
            if (self.alpha <= self.target_alpha)
                self.alpha = self.target_alpha;
        }
		self.effects |= EF_ADDITIVE; // Only additive while fading
    }
    else
		self.effects &= ~EF_ADDITIVE; // Always clear when not fading

    // Fully faded out - remove model
    if (self.alpha <= 0.01 && self.target_alpha == 0)
    {
        setmodel(self, __NULL__);
    }

    // -------------------------
    // Movement / animation
    // -------------------------
    if (!self.base_origin)
        self.base_origin = self.origin;

    t = time * self.swim_speed + self.swim_phase;

    org = self.base_origin;

    org_x += cos(t) * radius;
    org_y += sin(t) * radius;
    org_z += sin(t * 2) * 2;

    self.scale = 1 + sin(t * 1.7) * 0.05; // water wobble
    self.angles_z = sin(t) * 10;          // banking

    setorigin(self, org);

    // Face movement direction
    self.angles_y = t * (180 / M_PI) + 90;

    addentity(self);
    return PREDRAW_NEXT;
};
//
// Bonfire ambient loop: ambientsound() is permanent, so only start it once per bonfire position.
// The bonfire entity can be sent again (packet loss, or coming back into sv_netcull_dist range)
// and each time used to add another copy of the loop.
//

#define MAX_BONFIRE_AMBIENT 64
vector bonfire_ambient_org[MAX_BONFIRE_AMBIENT];
float bonfire_ambient_count;

void(vector org) Bonfire_AmbientSound =
{
	float i;

	for (i = 0; i < bonfire_ambient_count; i++)
	{
		if (bonfire_ambient_org[i] == org)
			return;
	}

	if (bonfire_ambient_count >= MAX_BONFIRE_AMBIENT)
		return;

	bonfire_ambient_org[bonfire_ambient_count] = org;
	bonfire_ambient_count++;
	ambientsound(org, "bonfire2.wav", 0.5, ATTN_STATIC);
};

//
// Arrows (ENT_ARROW): the server sends the position and velocity when the arrow is fired, and again
// if it bounces or stops (sv_combat.qc Arrow_SendEntity). The flight arc is simulated here.
//

.vector arrow_org0;
.vector arrow_vel0;
.float arrow_time0;

float(void) Arrow_PreDraw =
{
	if (self.arrow_vel0 != '0 0 0')
	{
		float dt = time - self.arrow_time0;
		float grav = getstatf(STAT_PM_GRAVITY); // the server's sv_gravity

		if (dt < 0)
			dt = 0;
		if (dt > 10) // a real flight lands long before this, don't let one that fell off the map fly off forever
			dt = 10;

		vector vel = self.arrow_vel0;
		vel_z = vel_z - grav * dt;

		self.origin = self.arrow_org0 + self.arrow_vel0 * dt;
		self.origin_z = self.origin_z - 0.5 * grav * dt * dt;
		self.angles = vectoangles(vel);
	}
	else
		self.origin = self.arrow_org0; // stuck / stopped: angles as sent by the server

	setorigin(self, self.origin);
	addentity(self);
	return PREDRAW_NEXT;
};

//
// Trees and ore nodes (ENT_RESNODE, sv_misc.qc ResNode_SendEntity). The server only sends state changes,
// the fall / fade-out is animated here. Same curves as the server's old 10Hz steps:
// tree: pitch -5 per 0.1s down to -90, alpha -0.05 per 0.1s down to 0.1; ore: just the alpha.
//

.float rn_state;
.float rn_time0;

float(void) ResNode_PreDraw =
{
	if (!self.modelindex || self.rn_state == RN_HIDDEN)
		return PREDRAW_NEXT;

	float e = time - self.rn_time0;
	if (e < 0)
		e = 0;

	self.angles_x = 0;
	self.alpha = 1;

	if (self.rn_state == RN_FALLING)
	{
		self.angles_x = -min(90, 5 + 50 * e);
		self.alpha = max(0.1, 0.95 - 0.5 * e);
	}
	else if (self.rn_state == RN_FADING)
		self.alpha = max(0.1, 0.95 - 0.5 * e);

	addentity(self);
	return PREDRAW_NEXT;
};

//
// Animated misc_model (ENT_DECOR, sv_misc.qc Decor_SendEntity). Steps through first_frame..last_frame,
// one frame every |speed| seconds (backwards if speed is negative), like the server's old think did.
//

.float decor_first;
.float decor_last;
.float decor_frame0;
.float decor_speed;
.float decor_time0;

float(void) Decor_PreDraw =
{
	float spd = fabs(self.decor_speed);
	float range = self.decor_last - self.decor_first + 1;
	float e = time - self.decor_time0;
	float steps, dir, idx, prev, blend;

	if (spd <= 0 || range < 1)
	{
		addentity(self);
		return PREDRAW_NEXT;
	}

	if (e < 0)
		e = 0;

	dir = (self.decor_speed < 0) ? -1 : 1;
	steps = floor(e / spd);

	// wrap into first..last (a real modulo, so it also works going backwards)
	idx = (self.decor_frame0 - self.decor_first) + dir * steps;
	idx = idx - range * floor(idx / range);
	self.frame = self.decor_first + idx;
	self.frame1time = e - steps * spd; // time into this frame (framegroup models animate within it)

	// blend in from the previous frame like the engine did for networked frame changes
	self.lerpfrac = 0;
	if (steps > 0)
	{
		prev = idx - dir;
		prev = prev - range * floor(prev / range);
		blend = min(spd, 0.1);
		self.frame2 = self.decor_first + prev;
		self.frame2time = self.frame1time + spd;
		self.lerpfrac = 1 - min(1, self.frame1time / blend);
	}

	addentity(self);
	return PREDRAW_NEXT;
};
