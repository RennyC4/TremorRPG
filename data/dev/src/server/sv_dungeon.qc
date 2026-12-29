//
// Dungeon rules (2026-12-27): the sealed gate in front of a boss, and bosses that call for help.
// Used by maps/crypt.bsp and maps/tomb.bsp (dev/tools/maps/dungeons.py), any map can use them.
//
//   func_gate      brush model, slides up out of the way. "targetname" its name, "height" how far (0 = its own height - 8).
//                  Shut while any monster with "guards" <that name> lives. Shuts again when one is back.
//   set_monster    "guards" "<gate>"     see above
//                  "summon" "<group>"    a boss: at 2/3 and 1/3 health every fallen monster of the group gets up and joins in
//                  "summoned" "<group>"  lies on the floor from the start, gets up only when called, leaves nothing behind
//   trigger_zone   "message"             one line for whoever enters the zone
//

.float gate_say;     // player: next time a shut gate may speak
.vector gate_shut;
.float gate_open;    // where it is or is heading

void() Gate_Stop =
{
	self.velocity = '0 0 0';
	setorigin(self, self.gate_shut + (self.gate_open ? [0, 0, self.height] : '0 0 0'));
	sound(self, CHAN_BODY, "gate_stop.wav", 1, ATTN_NORM);
};

// name of a living guard, "" when the way is free; count in guards_left
float guards_left;
string(string gate) Gate_Guards =
{
	string who = "";
	entity m;
	guards_left = 0;
	for (m = world; (m = find(m, guards, gate)); )
	{
		if (m.health <= 0 || m.deadflag != DEAD_NO)
			continue;
		guards_left++;
		who = (guards_left == 1) ? m.displayname : strcat(who, " and ", m.displayname);
	}
	return who;
};

void() Gate_StopThink;
void() Gate_Think =
{
	entity p;
	float want, t;

	Gate_Guards(self.targetname);
	want = (guards_left == 0);
	if (want != self.gate_open)
	{
		if (!want) // never shut on somebody
		{
			for (p = world; (p = find(p, classname, "player")); )
			{
				if (vlen(p.origin - (self.absmin + self.absmax) * 0.5 + [0, 0, self.height * 0.5]) < 240)
				{
					self.nextthink = self.ltime + 2;
					return;
				}
			}
		}
		self.gate_open = want;
		t = self.height / 45;
		self.velocity = [0, 0, want ? 45 : -45];
		sound(self, CHAN_BODY, "gate_move.wav", 1, ATTN_NORM);
		for (p = world; (p = find(p, classname, "player")); )
		{
			if (p.loggedin && self.targetname != "dracula_door") // the throne room's door says enough by itself
				sprint(p, PRINT_HIGH, want ? "^3Stone grinds on stone in the deep: the sealed gate is open.\n" : "^3The sealed gate falls shut again.\n");
		}
		self.think = Gate_StopThink;
		self.nextthink = self.ltime + t;
		return;
	}
	self.nextthink = self.ltime + 1;
};

void() Gate_StopThink =
{
	Gate_Stop();
	self.think = Gate_Think;
	self.nextthink = self.ltime + 1;
};

void() Gate_Blocked =
{
	if (self.gate_open)
		return;
	self.gate_open = TRUE; // somebody underneath: back up
	self.velocity = '0 0 45';
	self.think = Gate_StopThink;
	self.nextthink = self.ltime + max(0.1, (self.gate_shut_z + self.height - self.origin_z) / 45);
};

void() Gate_Touch =
{
	string who;
	if (other.classname != "player" || self.gate_open)
		return;
	if (other.gate_say > time)
		return;
	other.gate_say = time + 4;
	who = Gate_Guards(self.targetname);
	if (guards_left)
		sprint(other, PRINT_HIGH, "^3The gate is sealed. ", who, (guards_left == 1) ? "^3 still guards it.\n" : "^3 still guard it.\n");
};

void() func_gate =
{
	precache_sound("gate_move.wav");
	precache_sound("gate_stop.wav");
	self.solid = SOLID_BSP;
	self.movetype = MOVETYPE_PUSH;
	setmodel(self, self.model);
	setorigin(self, self.origin);
	if (!self.height)
		self.height = self.size_z - 8;
	self.gate_shut = self.origin;
	self.gate_open = FALSE;
	self.blocked = Gate_Blocked;
	self.touch = Gate_Touch;
	self.think = Gate_Think;
	self.nextthink = self.ltime + 3; // after every monster has spawned
};

//
// Bosses calling for help
//

// Down without loot, experience or a respawn: waiting to be called (set_monster), or the boss is gone
void() Summon_LieDown =
{
	self.enemy = self.oldenemy = world;
	self.velocity = '0 0 0';
	self.health = 0;
	self.solid = SOLID_NOT;
	self.deadflag = DEAD_DEAD;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;
	self.anistate = ANISTATE_DEATH;
	self.spell_cast_finished = 0;
	self.think = func_rotate_noop;
	self.nextthink = 0;
	Monster_SendFlags(FALSE);
	NPC_CommitState(self);
};

void(string group) Summon_Dismiss =
{
	entity m, me = self;
	for (m = world; (m = find(m, summoned, group)); )
	{
		if (m.deadflag != DEAD_NO)
			continue;
		pointparticles(particleeffectnum("tremor_teleport"), m.origin + '0 0 28');
		self = m;
		Summon_LieDown();
	}
	self = me;
};

.entity summon_foe;
void() Summon_Rise =
{
	entity foe = self.summon_foe;
	monster_respawn();
	if (self.deadflag != DEAD_NO)
	{
		self.think = Summon_Rise; // somebody stands on it: again in a second
		return;
	}
	self.ai_spot_finished = 0;
	if (foe.classname == "player")
	{
		if (foe.health > 0)
			self.enemy = foe;
	}
	pointparticles(particleeffectnum("tremor_teleport"), self.origin + '0 0 28');
	Monster_Voice(self, 0);
};

// monster_ai_think of a monster with "summon"
void() Boss_Think =
{
	entity m;
	float n, stage;

	if (self.health >= self.max_health)
		self.summon_stage = 0;
	stage = (self.health < self.max_health * 0.34) ? 2 : (self.health < self.max_health * 0.67) ? 1 : 0;
	if (stage <= self.summon_stage)
		return;
	if (!self.enemy)
		return;
	self.summon_stage = stage;
	n = 0;
	for (m = world; (m = find(m, summoned, self.summon)); )
	{
		if (m.deadflag == DEAD_NO)
			continue;
		m.summon_foe = self.enemy;
		m.think = Summon_Rise;
		m.nextthink = time + 0.3 + n * 0.35;
		n++;
	}
	if (!n)
		return;
	sound(self, CHAN_VOICE, self.noise, 1, 0.3);
	for (m = world; (m = find(m, classname, "player")); )
	{
		if (m.loggedin)
		{
			if (vlen(m.origin - self.origin) < 1800)
				sprint(m, PRINT_HIGH, "^1", self.displayname, " calls the dead to their feet!\n");
		}
	}
};
