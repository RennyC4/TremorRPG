//
// Allies: Most are defined in the maps themselves (hmp / bsp), allies are town guards etc and are special characters
//

// The animation byte clients get: anistate, plus ALLY_ANIM_WALK when the run is a patrol walk.
// The AI state itself isn't sent, so idle / patrol / chase / attack changes cost nothing unless the clip changes.
float(float ani, float mode) Ally_NetAnim =
{
	if (ani == ANISTATE_RUN && mode == AI_PATROL)
		return ani + ALLY_ANIM_WALK;
	return ani;
};

// Which parts of the guard changed since the last NPC_CommitState (called right after this). ALLY_SEND_* in enums.qc
void(float flIsNew) Ally_SendFlags =
{
	float flChanged = 0;

	if (flIsNew)
		flChanged = ALLY_SEND_ALL;
	else
	{
		// ORIGIN: 1/8-unit dead zone, as players have (Player_SendFlags / Monster_SendFlags).
		// Guards patrol by origin stepping with fractional terrain adjustments, so exact compares
		// resent the position on drift nobody can see. XY and Z stay separate (Ally_SendEntity).
		vector org_d = self.origin - self.last_origin;
		if (org_d_x * org_d_x + org_d_y * org_d_y > PLAYER_ORG_SEND_EPSILON_SQ) flChanged |= ALLY_SEND_XY;
		if (fabs(org_d_z) > 0.125) flChanged |= ALLY_SEND_Z;
		if (Net_AngleQ(self.angles_y) != self.last_angles_q_y) flChanged |= ALLY_SEND_YAW; // compared as sent
		if (Ally_NetAnim(self.anistate, self.ai_mode) != Ally_NetAnim(self.last_anistate, self.last_ai_mode)) flChanged |= ALLY_SEND_ANIM;
		if (self.modelindex != self.last_modelindex || self.attack_speed != self.last_attack_speed) flChanged |= ALLY_SEND_INIT;
	}

	// Dead-zone baselines: only the parts actually sent update last_origin (see Monster_SendFlags).
	if (flChanged & ALLY_SEND_XY) { self.last_origin_x = self.origin_x; self.last_origin_y = self.origin_y; }
	if (flChanged & ALLY_SEND_Z) self.last_origin_z = self.origin_z;

	self.SendFlags |= flChanged; // OR in: assigning would wipe bits raised earlier this frame
};

// Must match the ENT_ALLY reader in cl_main.qc CSQC_Ent_Update
float(entity ePVEnt, float flChanged) Ally_SendEntity =
{
	if (!Net_InRange(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	// New to this client: the engine passes every bit, keep only ours so they fit the byte
	float bits = flChanged & ALLY_SEND_ALL;

	if (!self.net_based)
		Net_SetBase(self);
	if (bits & (ALLY_SEND_XY | ALLY_SEND_Z))
		if (!Net_NearBase(self))
			bits |= ALLY_WIRE_FAR;

	WriteByte(MSG_ENTITY, ENT_ALLY);
	WriteByte(MSG_ENTITY, bits);

	if (bits & ALLY_SEND_INIT)
	{
		WriteShort(MSG_ENTITY, self.modelindex);
		WriteByte(MSG_ENTITY, rint(self.attack_speed * 10)); // tenths, so fractional speeds survive the byte
		Net_WriteOrgQ3(self.net_base);
	}

	if (bits & ALLY_SEND_XY)
	{
		if (bits & ALLY_WIRE_FAR)
		{
			Net_WriteOrgQ(self.origin_x);
			Net_WriteOrgQ(self.origin_y);
		}
		else
		{
			WriteShort(MSG_ENTITY, rint((self.origin_x - self.net_base_x) * 8));
			WriteShort(MSG_ENTITY, rint((self.origin_y - self.net_base_y) * 8));
		}
	}

	if (bits & ALLY_SEND_Z)
	{
		if (bits & ALLY_WIRE_FAR)
			Net_WriteOrgQ(self.origin_z);
		else
			WriteShort(MSG_ENTITY, rint((self.origin_z - self.net_base_z) * 8));
	}

	if (bits & ALLY_SEND_YAW)
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y)); // hundredths of a degree, -180..180

	if (bits & ALLY_SEND_ANIM)
		WriteByte(MSG_ENTITY, Ally_NetAnim(self.anistate, self.ai_mode));

	return TRUE;
};

void() ally_respawn =
{
	// Guards can't die (see sv_ally_ai.qc), kept in case something calls it
	self.solid = SOLID_SLIDEBOX;
	self.deadflag = DEAD_NO;
	self.takedamage = DAMAGE_NO; // can't be hurt
	self.alpha = 1; // remove me when we have animations + proper model
	self.health = self.max_health;
	self.radius_candamage = FALSE;
	self.ai_mode = AI_IDLE; // return to idling
	self.anistate = ANISTATE_NONE;
	self.enemy = self.goalentity = world;

	setorigin (self, self.saveorigin); // respawn at initial spawn spot

	self.think = ally_ai_think;
	self.nextthink = time + 0.1;
};

void() set_ally =
{
	// Guards with no stats set in the map get the same ones as the other Elderfen guards
	if (self.attack_power_max <= 0)
	{
		self.attack_power_min = 200;
		self.attack_power_max = 400;
		if (!self.attack_type)
			self.attack_type = 1; // slash (guard.glb only has a Slash clip)
	}
	if (!self.max_health)
		self.max_health = 500;
	if (!self.speed)
		self.speed = 25;
	if (!self.attack_speed)
		self.attack_speed = 1.5;
	if (!self.attack_length)
		self.attack_length = 90;
	if (!self.turn_speed)
		self.turn_speed = 20;
	if (!self.sight_range)
		self.sight_range = 500;
	if (!self.exp)
		self.exp = 1;
	if (self.displayname == "")
		self.displayname = "Guard";

	if (self.model)
		precache_model(self.model); // model

	if (self.noise)
		precache_sound(self.noise); // sight sound
	if (self.noise1)
		precache_sound(self.noise1); // attack sound
	if (self.noise2)
		precache_sound(self.noise2); // pain sound
	if (self.noise3)
		precache_sound(self.noise3); // death sound

	self.solid = SOLID_SLIDEBOX;
	self.movetype = MOVETYPE_STEP;
	self.health = self.max_health;
	self.takedamage = DAMAGE_NO; // guards can't be hurt or killed (DoDamage refuses them too)
	self.radius_candamage = FALSE; // cannot be affected by radius damage
	self.classname = "ally";
	self.idealangles = self.angles;
	self.worldlight = TRUE;
	self.view_ofs = '0 0 48'; // monster archers aim here

	self.flags |= FL_ALLY;
	self.th_die = ally_death;

	// "ai_move_dist": 1 = stands at its post, > 1 = wander radius for a guard outside every trigger_zone
	// (0 = GUARD_PATROL_RADIUS), see sv_ally_ai.qc

	self.saveorigin = self.origin; // stash initial spawn spot (settled onto the ground on the first think)

	setmodel(self, self.model);
	setsize(self, [-16, -16, 0], [16, 16, 56]);

	self.flags |= FL_FINDABLE_NONSOLID;
	self.frame = 1; // Animation will be done CSQC-side

	self.think = ally_ai_think;
	self.nextthink = time + 0.1 + random()*1; // stagger start think

	self.SendEntity = Ally_SendEntity;
	NPC_CommitState(self);
};

/*QUAKED path_corner (0.5 0.3 0) (-8 -8 -8) (8 8 8)
Patrol path for guards (set_ally), like Quake's monster paths.
A guard's "target" names the first corner, each corner's "target" names the next one.
"wait" seconds to stand at this corner (negative: stop here for good). No "target": the path ends here.
*/
void() path_corner =
{
	if (self.targetname == "")
	{
		dprint("path_corner without a targetname\n");
		remove(self);
		return;
	}

	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.modelindex = 0;
	setsize(self, '-8 -8 -8', '8 8 8');
	setorigin(self, self.origin);
};
