//
// The three giants that roam the world (2026-12-27). Names, moves and roads: sh_giants.qc. What they look like: client/cl_giants.qc.
//
// - The overworld server makes them itself (Giants_Spawn), nothing to place in an .ent file. Cvar tremor_giants 0 = none.
// - Roaming: the server only picks the next road and says since when (GF_MOVE). It looks at them once or twice a second, and sends nothing.
// - They leave people alone. Whoever strikes one, or stays under its nose too long (Giant_Patience), has a fight with it.
// - A fight: 10 looks a second, position and moves are sent. Every blow is announced by its clip first; walk, step or jump out of the way.
// - Made for about GIANT_TEAM players of level 100 (Jeremy, 2026-12-27). Their wounds close while they fight (GIANT_MEND of their health a
//   second, not while they are down): ten need about ten minutes, six most of an hour, three or four never get there. From the eleventh
//   player on each one makes it tougher by GIANT_GROUP_HP (health and reward). Numbers: dev/tools/balance/giants.py
// - They can't be staggered by blows: every GIANT_POISE of their health in damage brings them down for five seconds, and then they take
//   GIANT_DOWN_MUL. A parry isn't possible, a shield takes the edge off (Giant_Hurt).
// - It ends when everybody is dead or gone for GIANT_LOST seconds, or when it has been drawn too far away or towards a town: healed, back on
//   its road.
// - Killed: a chest for everybody who did their part, and it stays away for GIANT_AWAY hours. The time is kept in chr/giants.sav, so that a
//   restart doesn't bring it back early.
//

#define GIANT_TEAM 10          // players it is made for
#define GIANT_GROUP_HP 0.08    // more health and reward for each one beyond that (16 are counted)
#define GIANT_MEND 0.0013      // of its health comes back every second of a fight
#define GIANT_SHARE 0.02       // of the damage: enough for a chest of one's own, experience and gold (MonsterReward, sv_expsys.qc)
#define GIANT_LOST 9           // seconds without anybody to fight
#define GIANT_LEASH 3000       // from where the fight began
#define GIANT_SIGHT 2600       // whom it goes after
#define GIANT_POISE 0.13
#define GIANT_DOWN_MUL 1.3
#define GIANT_CORPSE 75        // seconds
#define GIANT_WAVE_SPEED 560   // the ring that runs over the ground after a stomp: jump over it
#define GIANT_RUMOUR 1500      // seconds between two rumours about where they are

.float g_mode;       // GM_*
.float g_road;
.float g_back;       // walks it from its far end
.float g_t0;         // since when: road, line or resting place
.float g_until;      // rests until
.float g_node;       // where it rests, or where the line leads
.vector g_from;      // GM_LINE
.float g_hidden;     // dead and gone
.float g_act;
.float g_act_t0;
.float g_done;       // steps of the running move that have happened
.vector g_aim;
.float g_think_next; // chooses its next move then
.float g_fight;
.vector g_fight_org;
.float g_lost;       // since when there is nobody
.float g_near;       // since when somebody stands under its nose
.float g_base_hp;
.float g_base_exp;
.float g_base_gold;
.float g_fighters;
.float g_chests;
.float g_poise;
.float g_cd1;        // stomp / breath / pulse
.float g_cd2;        // throw / flight / well
.float g_cd3;        // tail / blink
.float g_cast_next;  // spirit: next star cast (a per-think chance cast almost at once and it never chased)
.float g_air;        // 0 on the ground, 1 on the wing over the fight, 2 on its way down
.float g_flights;
.float g_shots;
.float g_wave_t0;    // the ring over the ground
.vector g_wave_org;
.float g_wave_id;
.float g_wave_max;
.float g_wave_mul;
.float g_wavehit;    // player: the last ring that caught them
.float g_singed;     // player: next time dragon fire can hurt
.vector g_sent_org;
.float g_sent_yaw;
.float g_mend_sent;

entity giant_ent[GIANTS];
float giant_wave_ids;
float giant_rumour_next;
float giant_checked;
var float autocvar_tremor_giants = 1;
var float autocvar_tremor_giants_away = 1; // times the hours a dead one stays away

void() Giant_Think;
void() Giant_DeadThink;
void(float act) Giant_Do;

float(float kind) Giant_AwayHours =
{
	return ((kind == GIANT_OGRE) ? 1.5 : (kind == GIANT_SPIRIT) ? 2 : 3) * max(0, autocvar_tremor_giants_away);
};
float(float kind) Giant_Patience = // seconds one may stand close before it takes offence, 0 = it doesn't care
{
	if (kind == GIANT_DRAGON)
		return 7;
	if (kind == GIANT_OGRE)
		return 14;
	return 0;
};

// ---- networking
float(float a) Giant_Yaw = { return anglemod(a) * (65536 / 360); };

// Must match Giant_Parse (cl_giants.qc)
float(entity viewer, float bits) Giant_SendEntity =
{
	if (self.g_hidden)
		return FALSE;
	if (!Net_InRangeDist(viewer, GIANT_SEND_DIST))
		return FALSE;

	bits &= GF_ALL;
	if (self.g_mode != GM_FREE && self.g_mode != GM_AIR)
		bits &= ~GF_POS;
	else if (bits & GF_MOVE)
		bits |= GF_POS;
	WriteByte(MSG_ENTITY, ENT_GIANT);
	WriteByte(MSG_ENTITY, bits);
	if (bits & GF_INFO)
	{
		WriteByte(MSG_ENTITY, self.g_kind);
		WriteByte(MSG_ENTITY, self.level);
	}
	if (bits & GF_HEALTH)
	{
		WriteShort(MSG_ENTITY, bound(0, ceil(self.health / self.max_health * 30000), 30000));
		WriteFloat(MSG_ENTITY, self.max_health);
	}
	if (bits & GF_MOVE)
	{
		WriteByte(MSG_ENTITY, self.g_mode);
		if (self.g_mode == GM_ROAD)
		{
			WriteByte(MSG_ENTITY, self.g_road);
			WriteByte(MSG_ENTITY, self.g_back);
			WriteFloat(MSG_ENTITY, self.g_t0);
		}
		else if (self.g_mode == GM_REST)
		{
			WriteByte(MSG_ENTITY, self.g_node);
			WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
			WriteFloat(MSG_ENTITY, self.g_t0);
		}
		else if (self.g_mode == GM_LINE)
		{
			WriteByte(MSG_ENTITY, self.g_node);
			WriteFloat(MSG_ENTITY, self.g_t0);
			WriteShort(MSG_ENTITY, self.g_from_x);
			WriteShort(MSG_ENTITY, self.g_from_y);
			WriteShort(MSG_ENTITY, self.g_from_z);
		}
	}
	if (bits & GF_POS)
	{
		WriteShort(MSG_ENTITY, rint(self.origin_x));
		WriteShort(MSG_ENTITY, rint(self.origin_y));
		WriteShort(MSG_ENTITY, rint(self.origin_z));
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
	}
	if (bits & GF_ACT)
	{
		WriteByte(MSG_ENTITY, self.g_act);
		if (self.g_act)
		{
			WriteFloat(MSG_ENTITY, self.g_act_t0);
			WriteShort(MSG_ENTITY, rint(self.g_aim_x));
			WriteShort(MSG_ENTITY, rint(self.g_aim_y));
			WriteShort(MSG_ENTITY, rint(self.g_aim_z));
		}
	}
	return TRUE;
};

void() Giant_SendPos = // in a fight: only when it is worth it
{
	vector d = self.origin - self.g_sent_org;
	if (d * d < 9 && fabs(angle_diff(self.angles_y, self.g_sent_yaw)) < 2)
		return;
	self.g_sent_org = self.origin;
	self.g_sent_yaw = self.angles_y;
	self.SendFlags |= GF_POS;
};

// ---- what they throw. Where and when it comes down is settled when it leaves the hand, so it is sent once, and the server only waits
.float gs_kind;
.vector gs_from;
.vector gs_to;
.float gs_t0;
.float gs_time;
.float gs_mul;
.float gs_radius;

float(entity viewer, float bits) GiantShot_SendEntity =
{
	if (!Net_InRangeDist(viewer, GIANT_SEND_DIST))
		return FALSE;
	WriteByte(MSG_ENTITY, ENT_GIANTSHOT);
	WriteByte(MSG_ENTITY, self.gs_kind);
	WriteShort(MSG_ENTITY, rint(self.gs_from_x));
	WriteShort(MSG_ENTITY, rint(self.gs_from_y));
	WriteShort(MSG_ENTITY, rint(self.gs_from_z));
	WriteShort(MSG_ENTITY, rint(self.gs_to_x));
	WriteShort(MSG_ENTITY, rint(self.gs_to_y));
	WriteShort(MSG_ENTITY, rint(self.gs_to_z));
	WriteFloat(MSG_ENTITY, self.gs_t0);
	WriteByte(MSG_ENTITY, bound(1, rint(self.gs_time * 50), 255));
	WriteByte(MSG_ENTITY, rint(self.gs_radius / 4));
	return TRUE;
};

// ---- blows
// May the giant g hurt this one?
float(entity p) Giant_Foe =
{
	if (p.classname != "player" || !p.loggedin || p.playtest)
		return FALSE;
	if (p.health <= 0 || p.deadflag != DEAD_NO || p.bonfire || (p.flags & FL_GODMODE))
		return FALSE;
	return TRUE;
};

// One blow of giant g: mul times its strength. Armor works as against everybody else. A raised shield towards the giant takes 40% and its own
// block value off, for stamina; out and up: how it throws them
void(entity g, entity p, float mul, vector from, float out, float up) Giant_Hurt =
{
	float dmg, cost;
	vector d;

	if (p.godmode_finished > time) // stepped out of the way in time
		return;
	dmg = random_range(g.attack_power_min, g.attack_power_max) * mul;
	if (p.blocking && check_block(g, p))
	{
		cost = 25 + 25 * mul;
		if (p.stamina >= cost)
		{
			dmg = dmg * 0.6 - p.blockvalue;
			out *= 0.6;
			up *= 0.4;
		}
		else
		{
			dmg = dmg * 0.85;
			p.blocking = FALSE;
		}
		p.stamina = max(0, p.stamina - cost);
		p.stamina_spend_finished = time + 0.6;
		sound(p, CHAN_AUTO, "shield2.wav", 1, ATTN_NORM);
	}
	// a blow that is one of many (fire, stars, the ring) meets only that part of the armor
	dmg -= (p.armorvalue + p.helmetvalue + p.greavesvalue + p.capevalue + p.bootsvalue + p.shouldersvalue + p.glovesvalue + p.ring1value + p.ring2value + p.necklacevalue) * bound(0.35, mul, 1);
	dmg = max(ceil(random_range(g.attack_power_min, g.attack_power_max) * mul * 0.15), ceil(dmg)); // something this heavy always gets through

	d = p.origin - from;
	d_z = 0;
	if (d == '0 0 0')
		d = '1 0 0';
	if (out || up)
	{
		p.flags &= ~FL_ONGROUND;
		p.velocity = normalize(d) * out;
		p.velocity_z = up;
	}
	Player_UpdateCombat(p);
	DoDamage(p, g, dmg, FALSE);
};

// Everybody within radius of org and not more than high above or below
void(entity g, vector org, float radius, float high, float mul, float out, float up) Giant_Blow =
{
	entity p;
	vector d;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Giant_Foe(p))
			continue;
		d = p.origin - org;
		if (fabs(d_z) > high)
			continue;
		d_z = 0;
		if (vlen(d) > radius + 16)
			continue;
		Giant_Hurt(g, p, mul, org, out, up);
	}
};

// Everybody in front (or around an angle) of giant g, dir degrees to its left, within half degrees and reach units of its middle
void(entity g, float dir, float half, float near, float reach, float high, float mul, float out, float up) Giant_Arc =
{
	entity p;
	vector d;
	float dist;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Giant_Foe(p))
			continue;
		d = p.origin - g.origin;
		if (d_z > high || d_z < -160)
			continue;
		d_z = 0;
		dist = vlen(d);
		if (dist > reach + 16 || dist < near)
			continue;
		if (dist > 90 && fabs(angle_diff(vectoyaw(d), g.angles_y + dir)) > half)
			continue;
		Giant_Hurt(g, p, mul, g.origin, out, up);
	}
};

// The ring over the ground after a stomp: once a look, whoever stands on the ground when it passes is hurt
void(vector org, float most, float mul) Giant_WaveStart =
{
	giant_wave_ids++;
	self.g_wave_id = giant_wave_ids;
	self.g_wave_t0 = time;
	self.g_wave_org = org;
	self.g_wave_max = most;
	self.g_wave_mul = mul;
};
void() Giant_Wave =
{
	entity p;
	vector d;
	float r, dist;

	if (!self.g_wave_t0)
		return;
	r = 60 + (time - self.g_wave_t0) * GIANT_WAVE_SPEED;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (p.g_wavehit == self.g_wave_id || !Giant_Foe(p))
			continue;
		d = p.origin - self.g_wave_org;
		if (fabs(d_z) > 170)
			continue;
		d_z = 0;
		dist = vlen(d);
		if (dist > r + 10 || dist < r - GIANT_WAVE_SPEED * 0.1 - 24)
			continue;
		if (!(p.flags & FL_ONGROUND)) // jumped over it (if still in reach at the next look, that counts too)
			continue;
		p.g_wavehit = self.g_wave_id;
		Giant_Hurt(self, p, self.g_wave_mul, self.g_wave_org, 190, 210);
	}
	if (r > self.g_wave_max)
		self.g_wave_t0 = 0;
};

void() GiantShot_Gone = { remove(self); };
void() GiantShot_Think =
{
	entity g = self.owner;
	if (g.health > 0 && !g.g_hidden)
	{
		Giant_Blow(g, self.gs_to, self.gs_radius, 150, self.gs_mul, 190, 190);
		if (self.gs_kind == GS_FIRE)
		{
			entity p;
			for (p = world; (p = find(p, classname, "player")); )
				if (Giant_Foe(p) && vlen(p.origin - self.gs_to) < self.gs_radius && p.godmode_finished < time)
					Fireball_Ignite(p, g);
		}
	}
	self.think = GiantShot_Gone;
	self.nextthink = time + 0.4; // the client draws the burst itself; here a little longer so that nobody misses it
};
void(float kind, vector from, vector to, float secs, float mul, float radius) Giant_Shoot =
{
	entity s = spawn();
	s.classname = "giantshot";
	s.owner = self;
	s.gs_kind = kind;
	s.gs_from = from;
	s.gs_to = to;
	s.gs_t0 = time;
	s.gs_time = secs;
	s.gs_mul = mul;
	s.gs_radius = radius;
	setorigin(s, to);
	s.pvsflags = PVSF_IGNOREPVS;
	s.SendEntity = GiantShot_SendEntity;
	s.SendFlags = 1;
	s.think = GiantShot_Think;
	s.nextthink = time + secs;
};

// ---- ground
float(float x, float y, float z) Giant_Ground =
{
	traceline([x, y, z + 260], [x, y, z - 900], MOVE_NOMONSTERS, self);
	if (trace_startsolid || trace_fraction >= 1)
		return z;
	return trace_endpos_z;
};
float(vector p) Giant_InTown = // and the beginners' land; the same circles as in make_routes.py
{
	vector d;
	d = p - '-1500 -2200 0'; d_z = 0;
	if (vlen(d) < 6500)
		return TRUE;
	d = p - '-17664 -10240 0'; d_z = 0;
	if (vlen(d) < 3400)
		return TRUE;
	d = p - '15104 14080 0'; d_z = 0;
	return (vlen(d) < 3400);
};
vector(entity p) Giant_FloorAt =
{
	vector v = p.origin;
	v_z = Giant_Ground(v_x, v_y, v_z);
	return v;
};

// Somebody between its feet is pushed aside: they can be walked through (SOLID_CORPSE), but nobody should stand inside a leg
void(float force) Giant_Shove =
{
	entity p;
	vector d;
	float r = Giant_Half(self.g_kind) * 0.8;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Giant_Foe(p))
			continue;
		d = p.origin - self.origin;
		if (fabs(d_z) > 120)
			continue;
		d_z = 0;
		if (vlen(d) > r)
			continue;
		if (d == '0 0 0')
			d = '1 0 0';
		d = normalize(d) * force;
		p.velocity_x = d_x;
		p.velocity_y = d_y;
	}
};

// ---- roaming
void(float mode) Giant_SetMode =
{
	self.g_mode = mode;
	self.SendFlags |= GF_MOVE | GF_POS;
};

float(float net) Giant_RandomNode =
{
	float i, n = 0, pick = 0;
	for (i = 0; i < giant_nodes; i++)
	{
		if (giant_node_net[i] != net)
			continue;
		n++;
		if (random() * n < 1)
			pick = i;
	}
	return pick;
};

void(float node, float first) Giant_Rest =
{
	self.g_node = node;
	self.g_t0 = time;
	if (self.g_kind == GIANT_DRAGON)
		self.g_until = time + random_range(140, 320); // asleep: the time to find it
	else if (self.g_kind == GIANT_OGRE)
		self.g_until = time + random_range(12, 60);
	else
		self.g_until = time + random_range(8, 35);
	if (first)
		self.g_until = time + random_range(5, 60);
	setorigin(self, giant_node[node]);
	Giant_SetMode(GM_REST);
};

void() Giant_Depart =
{
	float i, n = 0, r = -1, old = -1, net = (self.g_kind == GIANT_DRAGON);
	for (i = 0; i < giant_roads; i++)
	{
		if (giant_road_a[i] != self.g_node && giant_road_b[i] != self.g_node)
			continue;
		if (giant_node_net[giant_road_a[i]] != net)
			continue;
		if (i == self.g_road)
		{
			old = i; // the way it came: only if there is no other
			continue;
		}
		n++;
		if (random() * n < 1)
			r = i;
	}
	if (r < 0)
		r = old;
	if (r < 0)
	{
		self.g_until = time + 30;
		return;
	}
	self.g_road = r;
	self.g_back = (giant_road_a[r] != self.g_node);
	self.g_t0 = time;
	Giant_SetMode(GM_ROAD);
};

float(float net) Giant_NearestNode =
{
	float i, best = 0, d, bd = 9999999;
	for (i = 0; i < giant_nodes; i++)
	{
		if (giant_node_net[i] != net)
			continue;
		d = vlen(giant_node[i] - self.origin);
		if (d < bd)
		{
			bd = d;
			best = i;
		}
	}
	return best;
};

// Back on the road, at its nearest place. TRUE when there; else it walks towards g_from (GM_FREE)
float() Giant_FindRoad =
{
	float r, i, f, n, d, bd = 9999999, br = 0, bi = 0;
	vector v;
	for (r = 0; r < giant_roads; r++)
	{
		if (giant_node_net[giant_road_a[r]] != 0)
			continue;
		f = giant_road_first[r];
		n = giant_road_count[r];
		for (i = 0; i < n; i++)
		{
			v = giant_point[f + i] - self.origin;
			v_z = 0;
			d = v * v;
			if (d < bd)
			{
				bd = d;
				br = r;
				bi = i;
			}
		}
	}
	self.g_from = giant_point[giant_road_first[br] + bi];
	if (bd > 60 * 60)
		return FALSE;
	self.g_road = br;
	self.g_back = random() < 0.5;
	d = giant_road_len[br] * bi / max(1, giant_road_count[br] - 1);
	if (self.g_back)
		d = giant_road_len[br] - d;
	self.g_t0 = time - Giant_TimeAt(d, giant_road_len[br], Giant_RoamSpeed(self.g_kind), Giant_RoamEase(self.g_kind));
	Giant_SetMode(GM_ROAD);
	return TRUE;
};

// How fast it closes in a fight: near a sprint (300), faster when hurt, so walking away
// (200) never works and sprinting only buys time until stamina goes. A horse (400+) still escapes.
// (Was 150-210: slower than a walk for dragon/spirit, so anybody could simply stroll off.)
float(float hurt) Giant_ChaseSpeed =
{
	if (self.g_kind == GIANT_OGRE)
		return 285 + hurt * 35;
	if (self.g_kind == GIANT_DRAGON)
		return 275 + hurt * 35;
	return 265 + hurt * 35;
};

// One step towards p on the ground. FALSE when it can't. If the straight step is a cliff
// or deep water it tries angled steps that still close the distance, instead of standing
// there facing the player forever (dragon/spirit ignored the FALSE entirely).
float(vector p, float speed, float turn) Giant_Step =
{
	vector d = p - self.origin, to, flat;
	float want, diff, z, i, off, step;
	d_z = 0;
	want = vectoyaw(d);
	diff = angle_diff(self.angles_y, want);
	self.angles_y = anglemod(self.angles_y + bound(-turn * 0.1, diff, turn * 0.1));
	if (!speed || fabs(angle_diff(want, self.angles_y)) > 70)
		return TRUE;
	step = min(speed * 0.1, vlen(d));
	for (i = 0; i < 5; i++)
	{
		off = (i == 1) ? 35 : (i == 2) ? -35 : (i == 3) ? 70 : (i == 4) ? -70 : 0;
		makevectors([0, self.angles_y + off, 0]);
		to = self.origin + v_forward * step;
		flat = to - p;
		flat_z = 0;
		if (off && vlen(flat) >= vlen(d))
			continue; // a detour must still get closer
		z = Giant_Ground(to_x, to_y, self.origin_z);
		if (trace_startsolid)
			continue; // destination inside geometry: never step into it (recheck)
		if (self.g_kind == GIANT_SPIRIT)
			z = bound(self.origin_z - 60, z, self.origin_z + 60); // drifts over drops, but glides -- no cliff teleport
		else if (fabs(z - self.origin_z) > speed * 0.1 * 1.3 + 4)
			continue; // a cliff
		if (z < -190 && self.g_kind != GIANT_SPIRIT)
			continue; // too deep
		to_z = z;
		setorigin(self, to);
		return TRUE;
	}
	return FALSE;
};

// ---- fights
float giant_seen; // players in reach of it (Giant_Pick)
// Whom to go after: the nearest of those who fight it, everybody close counts as one of them
entity() Giant_Pick =
{
	entity p, best = world;
	float d, bd = GIANT_SIGHT, i, mine;
	giant_seen = 0;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Giant_Foe(p))
			continue;
		d = vlen(p.origin - self.origin);
		if (d > GIANT_SIGHT || Giant_InTown(p.origin))
			continue;
		mine = (d < 700 || p == self.enemy);
		for (i = 0; i < 8; i++)
			if (self.attackers[i] == p || self.overflow_attackers[i] == p)
				mine = TRUE;
		if (!mine)
			continue;
		giant_seen++;
		if (p == self.enemy)
			d *= 0.75; // doesn't change its mind all the time
		if (d < bd)
		{
			bd = d;
			best = p;
		}
	}
	return best;
};

void() Giant_ForgetFight =
{
	float i;
	for (i = 0; i < 8; i++)
	{
		self.attackers[i] = world;
		self.attacker_damage[i] = 0;
		self.attacker_time[i] = 0;
		self.attacker_name[i] = "";
		self.overflow_attackers[i] = world;
		self.overflow_damage[i] = 0;
		self.overflow_time[i] = 0;
		self.overflow_name[i] = "";
	}
	self.guard_damage = 0;
	self.g_fighters = 0;
	self.g_poise = 0;
	self.g_flights = 0;
	self.max_health = self.g_base_hp;
	self.health = self.max_health;
	self.exp = self.g_base_exp;
	self.exp_min = ceil(self.exp * 0.8);
	self.gold = self.g_base_gold;
	self.gold_min = ceil(self.gold * 0.7);
	self.SendFlags |= GF_HEALTH;
};

vector(entity g, vector p) Giant_Near =
{
	if (g.dracula)
		return Dracula_Near(g, p); // sv_dracula.qc
	return Giant_Nearest(g.g_kind, g.origin, g.angles_y, p);
};
// A blow that brings it down does more while it is down
float(entity g) Giant_Soft =
{
	if (g.dracula)
		return Dracula_Soft(g);
	return (g.g_act == GA_STUN) ? GIANT_DOWN_MUL : 1;
};

string(float kind) Giant_Voicename = { return (kind == GIANT_OGRE) ? "giants/ogre_" : (kind == GIANT_DRAGON) ? "giants/dragon_" : "giants/spirit_"; };
void(entity e, string what, float attn) Giant_Voice = { sound(e, CHAN_VOICE, strcat(Giant_Voicename(e.g_kind), what, ".wav"), 1, attn); };

void() Giant_StartFight =
{
	float high;
	if (self.g_fight)
		return;
	self.g_fight = TRUE;
	self.g_fight_org = self.origin;
	self.g_lost = 0;
	self.g_near = 0;
	self.g_cd1 = time + 5;
	self.g_cd2 = time + 7;
	self.g_cd3 = time + 6;
	self.g_cast_next = time + 4; // spirit: no instant cast on pull, no inherited lockout (recheck)
	self.g_flights = 0;
	self.g_think_next = 0;
	high = self.origin_z - Giant_Ground(self.origin_x, self.origin_y, self.origin_z - 200);
	if (self.g_kind == GIANT_DRAGON && high > 120) // caught on the wing: it comes down to them
	{
		self.g_air = 1;
		self.g_shots = 3;
		Giant_SetMode(GM_AIR);
		Giant_Voice(self, "roar", 0.25);
	}
	else
	{
		self.g_air = 0;
		if (self.g_kind != GIANT_DRAGON || high > 4)
			self.origin_z = self.origin_z - max(0, high);
		setorigin(self, self.origin);
		Giant_SetMode(GM_FREE);
		Giant_Do(GA_ROAR);
	}
	self.nextthink = time + 0.1;
};

// Struck (DoDamage, sv_combat.qc)
void(entity g, entity by, float dmg) Giant_Struck =
{
	entity oself = self;
	float i, n, more;

	if (g.dracula)
	{
		Dracula_Struck(g, by, dmg);
		return;
	}

	self = g;
	if (by.classname == "player")
	{
		// one more against it. Beyond its team: tougher by that much, at the same share of health
		n = 0;
		for (i = 0; i < 8; i++)
		{
			if (g.attackers[i].classname == "player")
				n++;
			if (g.overflow_attackers[i].classname == "player")
				n++;
		}
		if (n > g.g_fighters)
		{
			more = (1 + max(0, n - GIANT_TEAM) * GIANT_GROUP_HP) / (1 + max(0, g.g_fighters - GIANT_TEAM) * GIANT_GROUP_HP);
			g.g_fighters = n;
			if (g.health > 0 && more > 1)
			{
				g.max_health = ceil(g.max_health * more);
				g.health = g.health * more;
				g.exp = ceil(g.exp * more);
				g.exp_min = ceil(g.exp_min * more);
				g.gold = ceil(g.gold * more);
				g.gold_min = ceil(g.gold_min * more);
			}
		}
	}
	if (g.g_act != GA_STUN)
		g.g_poise += dmg;
	if (time > g.ai_voice_finished && random() < 0.3)
	{
		g.ai_voice_finished = time + 6;
		if (!g.g_act)
			Giant_Voice(g, "pain", 0.5);
	}
	g.SendFlags |= GF_HEALTH;
	if (g.health > 0)
		Giant_StartFight();
	self = oself;
};

void() Giant_EndFight =
{
	self.g_fight = FALSE;
	self.enemy = world;
	self.g_wave_t0 = 0;
	self.g_act = GA_NONE;
	self.SendFlags |= GF_ACT;
	Giant_ForgetFight();
	if (self.g_kind == GIANT_DRAGON)
	{
		if (!self.g_air)
			Giant_Do(GA_TAKEOFF);
		else
			self.g_air = 0;
		self.g_from = self.origin;
		self.g_node = Giant_NearestNode(1);
		self.g_t0 = time + (self.g_act ? 1.6 : 0);
		Giant_SetMode(GM_LINE);
	}
	else if (!Giant_FindRoad())
		Giant_SetMode(GM_FREE); // walks there (Giant_Roam)
};

void(float act) Giant_Do =
{
	Giant_Act(act);
	self.g_act = act;
	self.g_act_t0 = time;
	self.g_done = 0;
	if (self.enemy)
		self.g_aim = Giant_FloorAt(self.enemy);
	self.SendFlags |= GF_ACT;
	if (act == GA_ROAR)
		Giant_Voice(self, "roar", 0.25);
	else if (act == GA_STUN)
		Giant_Voice(self, "pain", 0.3);
	else if (act == GA_SLAM || act == GA_STOMP || act == GA_BITE || act == GA_BREATH || act == GA_SWIPE || act == GA_PULSE || act == GA_WELL)
		Giant_Voice(self, random() < 0.5 ? "attack1" : "attack2", 0.4);
};

// Where a target will be in t seconds if it goes on like that, on the ground
vector(entity p, float t, float part) Giant_Lead =
{
	vector v = p.velocity;
	v_z = 0;
	v = p.origin + v * t * part;
	v_z = Giant_Ground(v_x, v_y, p.origin_z);
	return v;
};

// Somebody else of those who fight it, by chance: what it throws goes for the whole group
entity() Giant_AnyFoe =
{
	entity p, who = self.enemy;
	float n = 0;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Giant_Foe(p) || vlen(p.origin - self.origin) > GIANT_SIGHT)
			continue;
		n++;
		if (random() * n < 1)
			who = p;
	}
	return who;
};

// The running move: what happens in it and when. FALSE when it is over
float() Giant_Acting =
{
	float t, k, a;
	vector v;
	entity p;

	if (!self.g_act)
		return FALSE;
	Giant_Act(self.g_act);
	t = time - self.g_act_t0;
	a = self.g_act;

	// follows its target a little while it raises the blow, then it is committed
	if (self.enemy && t < ga_hit * 0.62 && a != GA_ROAR && a != GA_STUN && a != GA_TAIL && a != GA_TAKEOFF && a != GA_LAND && a != GA_VANISH && a != GA_WELL)
		Giant_Step(self.enemy.origin, 0, (a == GA_THROW || a == GA_CAST || a == GA_SHOT) ? 120 : 60); // windup tracking back to 60: 90 shrank the sidestep-dodge window (recheck, showcase)
	makevectors([0, self.angles_y, 0]);

	if (a == GA_SLAM && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		v = self.origin + v_forward * 275 + v_right * 20;
		v_z = Giant_Ground(v_x, v_y, v_z);
		Giant_Blow(self, v, 155, 150, 1.0, 240, 260);
	}
	else if (a == GA_SWEEP && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		Giant_Arc(self, 0, 85, 0, 400, 130, 0.75, 340, 170);
	}
	else if (a == GA_STOMP && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		v = self.origin + v_right * 55 + v_forward * 40;
		Giant_Blow(self, v, 150, 130, 0.8, 260, 280);
		Giant_WaveStart(v, 780, 0.42);
	}
	else if (a == GA_THROW && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		v = self.origin + v_forward * 190 - v_right * 60 + v_up * 420;
		if (self.enemy)
		{
			k = bound(0.8, vlen(self.enemy.origin - v) / 900, 2.2);
			Giant_Shoot(GS_ROCK, v, Giant_Lead(self.enemy, k, 0.7), k, 0.85, 170);
			// what comes off the rock flies at the others
			a = min(4, floor(giant_seen / 3)) + ((self.health < self.max_health * 0.5) ? 2 : 0);
			for (; a > 0; a--)
			{
				p = Giant_AnyFoe();
				k = bound(0.8, vlen(p.origin - v) / 900, 2.2) + a * 0.15;
				Giant_Shoot(GS_ROCK, v, Giant_Lead(p, k, 0.4) + [crandom() * 130, crandom() * 130, 0], k, 0.65, 140);
			}
		}
	}
	else if (a == GA_BITE && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		Giant_Arc(self, 0, 27, 0, 440, 150, 1.05, 200, 160);
	}
	else if (a == GA_TAIL && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		Giant_Arc(self, 180, 95, 90, 560, 110, 0.7, 380, 220);
	}
	else if (a == GA_BREATH)
	{
		if (t >= ga_hit && t < 3.0)
		{
			k = 34 - 68 * bound(0, (t - 1.08) / 1.87, 1); // where the head looks, as in the clip
			for (p = world; (p = find(p, classname, "player")); )
			{
				if (!Giant_Foe(p) || p.g_singed > time)
					continue;
				v = p.origin - self.origin;
				if (v_z > 260 || v_z < -260)
					continue;
				v_z = 0;
				if (vlen(v) > 830 || vlen(v) < 60 || fabs(angle_diff(vectoyaw(v), self.angles_y + k)) > 15)
					continue;
				traceline(self.origin + v_forward * 250 + '0 0 220', p.origin + '0 0 30', MOVE_NOMONSTERS, self);
				if (trace_fraction < 1)
					continue; // behind something
				p.g_singed = time + 0.45;
				if (p.godmode_finished > time)
					continue;
				Giant_Hurt(self, p, 0.34, self.origin, 0, 0);
				if (p.health > 0)
					Fireball_Ignite(p, self);
			}
		}
	}
	else if (a == GA_TAKEOFF && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		if (self.g_fight)
		{
			Giant_Blow(self, self.origin, 420, 150, 0.25, 420, 180); // the wind of its wings
			self.g_air = 1;
			Giant_SetMode(GM_AIR);
		}
	}
	else if (a == GA_SHOT && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		if (self.enemy)
		{
			v = self.origin + v_forward * 300 + v_up * 180;
			for (a = min(4, floor(giant_seen / 3)); a >= 0; a--) // one, and one more for every three of them
			{
				p = a ? Giant_AnyFoe() : self.enemy;
				k = bound(0.7, vlen(p.origin - v) / 1000, 2) + a * 0.1;
				Giant_Shoot(GS_FIRE, v, Giant_Lead(p, k, 0.75), k, 0.7, 165);
			}
		}
	}
	else if (a == GA_LAND && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		Giant_Blow(self, self.origin, 330, 150, 0.9, 420, 280);
		Giant_WaveStart(self.origin, 700, 0.35);
	}
	else if (a == GA_CAST)
	{
		// five stars, one after the other, for a big group up to ten
		if (self.g_done < bound(5, giant_seen, 10) && t >= ga_hit + self.g_done * 0.1)
		{
			if (self.enemy)
			{
				v = self.origin + v_forward * 90 + v_up * 330 + v_right * (self.g_done - 3) * 30;
				p = (giant_seen > 2) ? Giant_AnyFoe() : self.enemy;
				k = bound(0.8, vlen(p.origin - v) / 700, 2.4);
				Giant_Shoot(GS_STAR, v, Giant_Lead(p, k, 0.25 * (self.g_done % 5)) + v_right * (self.g_done - 3) * random_range(10, 60), k, 0.4, 95);
			}
			self.g_done++;
		}
	}
	else if (a == GA_PULSE && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		Giant_Blow(self, self.origin, 230, 200, 0.7, 360, 220);
		Giant_WaveStart(self.origin, 900, 0.45);
	}
	else if (a == GA_WELL)
	{
		if (t > 0.4 && t < ga_hit)
		{
			for (p = world; (p = find(p, classname, "player")); )
			{
				if (!Giant_Foe(p) || p.godmode_finished > time)
					continue;
				v = self.origin - p.origin;
				v_z = 0;
				k = vlen(v);
				if (k > 950 || k < 70)
					continue;
				v = normalize(v) * 62;
				p.velocity_x += v_x;
				p.velocity_y += v_y;
			}
		}
		else if (!self.g_done && t >= ga_hit)
		{
			self.g_done = 1;
			Giant_Blow(self, self.origin, 360, 220, 1.1, 420, 300);
		}
	}
	else if (a == GA_SWIPE && !self.g_done && t >= ga_hit)
	{
		self.g_done = 1;
		Giant_Arc(self, 0, 75, 0, 300, 160, 0.8, 260, 150);
	}
	else if (a == GA_VANISH && t >= ga_len - 0.05)
	{
		// comes out somewhere around its target
		if (self.enemy)
		{
			for (k = 0; k < 8; k++)
			{
				makevectors([0, random() * 360, 0]);
				v = self.enemy.origin + v_forward * random_range(330, 520);
				v_z = Giant_Ground(v_x, v_y, v_z);
				if (fabs(v_z - self.enemy.origin_z) < 200 && vlen(v - self.g_fight_org) < GIANT_LEASH)
				{
					setorigin(self, v);
					self.angles_y = vectoyaw(self.enemy.origin - v);
					break;
				}
			}
		}
		Giant_Do(GA_APPEAR);
		self.SendFlags |= GF_POS;
		return TRUE;
	}

	Giant_Act(self.g_act);
	if (time - self.g_act_t0 < ga_len)
		return TRUE;
	if (self.g_act == GA_LAND)
	{
		self.g_air = 0;
		Giant_SetMode(GM_FREE);
	}
	if (self.g_act == GA_STUN)
		self.g_poise = 0;
	self.g_act = GA_NONE;
	self.SendFlags |= GF_ACT;
	// a breath between two moves: the moment to strike. Shorter when it is hurt
	self.g_think_next = time + random_range(0.35, 0.9) * (self.health < self.max_health * 0.5 ? 0.6 : 1);
	return FALSE;
};

// On the wing over the fight: circles, throws fire, comes down
void() Giant_AirFight =
{
	vector to, d;
	float z, speed;

	if (!self.enemy)
		return;
	if (self.g_air == 1)
	{
		// keeps 750 away and 420 above
		d = self.origin - self.enemy.origin;
		d_z = 0;
		if (vlen(d) < 1)
			d = '1 0 0';
		makevectors([0, vectoyaw(d) + 9, 0]);
		to = self.enemy.origin + v_forward * bound(620, vlen(d), 820);
		to_z = max(Giant_Ground(to_x, to_y, self.enemy.origin_z), 0) + 420;
	}
	else
	{
		to = self.g_aim;
	}
	d = to - self.origin;
	speed = (vlen(d) > 900) ? 520 : (self.g_air == 2 ? 360 : 340);
	if (vlen(d) > speed * 0.1)
		d = normalize(d) * speed * 0.1;
	if (self.g_air == 1 && fabs(d_z) > 14)
		d_z = bound(-14, d_z, 14) * (speed > 400 ? 2.4 : 1);
	to = self.origin + d;
	z = Giant_Ground(to_x, to_y, to_z);
	if (to_z < z)
		to_z = z;
	setorigin(self, to);
	if (vlen(self.enemy.origin - self.origin) > 1100)
		self.angles_y = anglemod(self.angles_y + bound(-14, angle_diff(self.angles_y, vectoyaw(d)), 14));
	else
		self.angles_y = anglemod(self.angles_y + bound(-9, angle_diff(self.angles_y, vectoyaw(self.enemy.origin - self.origin)), 9));

	if (self.g_air == 2)
	{
		if (self.origin_z - self.g_aim_z < 40)
		{
			to = self.g_aim;
			setorigin(self, to);
			Giant_SetMode(GM_AIR);
			Giant_Do(GA_LAND);
			self.g_aim = to;
			self.g_air = 3;
		}
		return;
	}
	if (self.g_act || self.g_think_next > time)
		return;
	if (self.g_shots > 0)
	{
		if (vlen(self.enemy.origin - self.origin) < 1500)
		{
			self.g_shots--;
			Giant_Do(GA_SHOT);
		}
		return;
	}
	// down, near them
	d = self.origin - self.enemy.origin;
	d_z = 0;
	to = self.enemy.origin + normalize(d) * 190;
	to_z = Giant_Ground(to_x, to_y, self.enemy.origin_z);
	if (to_z < -60) // not into the water
	{
		self.g_shots = 2;
		return;
	}
	self.g_aim = to;
	self.g_air = 2;
};

void() Giant_Choose =
{
	vector d = self.enemy.origin - self.origin;
	float high = d_z, dist, a, side, r = random(), hurt, flee;
	d_z = 0;
	dist = vlen(d);
	flee = dist ? (normalize(d) * self.enemy.velocity) : 0; // how fast the target is opening the gap
	side = angle_diff(self.angles_y, vectoyaw(d));
	a = fabs(side);
	hurt = 1 - self.health / self.max_health;

	if (self.g_kind == GIANT_OGRE)
	{
		if (self.g_cd1 < time && dist < 260 && (a > 60 || r < 0.35))
		{
			self.g_cd1 = time + random_range(8, 12);
			Giant_Do(GA_STOMP);
			return;
		}
		if (dist < 390 && a < 45 && high < 150 && (dist < 300 || flee < 180)) // else chase: a slam at a fleeing back only loses ground
		{
			Giant_Do((r < 0.55 && dist > 120) ? GA_SLAM : GA_SWEEP);
			return;
		}
		if (self.g_cd2 < time && dist > 480 && dist < 1900 && a < 50)
		{
			self.g_cd2 = time + random_range(6, 10) * (1 - hurt * 0.4);
			Giant_Do(GA_THROW);
			return;
		}
		if (!Giant_Step(self.enemy.origin, dist > 230 ? Giant_ChaseSpeed(hurt) : 0, 95) && self.g_cd2 < time && a < 50 && dist > 300)
		{
			self.g_cd2 = time + 5;
			Giant_Do(GA_THROW); // can't get there
		}
		return;
	}

	if (self.g_kind == GIANT_DRAGON)
	{
		if ((hurt > 0.3 && self.g_flights < 1) || (hurt > 0.6 && self.g_flights < 2) || (hurt > 0.85 && self.g_flights < 3) || (dist > 1300 && self.g_cd2 < time))
		{
			if (dist <= 1300)
				self.g_flights++;
			self.g_cd2 = time + 20;
			self.g_shots = 4 + (hurt > 0.5) * 2;
			Giant_Do(GA_TAKEOFF);
			return;
		}
		if (self.g_cd3 < time && a > 100 && dist < 560)
		{
			self.g_cd3 = time + random_range(4, 7);
			Giant_Do(GA_TAIL);
			return;
		}
		if (self.g_cd1 < time && dist > 150 && dist < 800 && a < 40 && (dist < 520 || flee < 180)) // breath locks it still 3.6s: not at a fleeing back
		{
			self.g_cd1 = time + random_range(9, 14) * (1 - hurt * 0.35);
			Giant_Do(GA_BREATH);
			return;
		}
		if (dist < 440 && dist > 100 && a < 28 && high < 170 && (dist < 340 || flee < 180))
		{
			Giant_Do(GA_BITE);
			return;
		}
		if (dist <= 100 && self.g_cd3 < time)
		{
			self.g_cd3 = time + 5;
			Giant_Do(GA_TAIL); // under its belly: shakes them off
			return;
		}
		Giant_Step(self.enemy.origin, dist > 330 ? Giant_ChaseSpeed(hurt) : (dist < 130 ? 90 : 0), 90);
		return;
	}

	// the spirit
	if (self.g_cd3 < time && (dist > 1250 || (dist < 220 && r < 0.5)))
	{
		self.g_cd3 = time + random_range(8, 13) * (1 - hurt * 0.3);
		Giant_Do(GA_VANISH);
		return;
	}
	if (self.g_cd2 < time && dist < 800)
	{
		self.g_cd2 = time + random_range(15, 21) * (1 - hurt * 0.35);
		Giant_Do(GA_WELL);
		return;
	}
	if (self.g_cd1 < time && dist < 520)
	{
		self.g_cd1 = time + random_range(8, 12);
		Giant_Do(GA_PULSE);
		return;
	}
	if (dist < 290 && a < 50)
	{
		Giant_Do(GA_SWIPE);
		return;
	}
	if (dist > 650 && dist < 1500 && a < 60 && self.g_cast_next < time)
	{
		self.g_cast_next = time + random_range(7, 11) * (1 - hurt * 0.3);
		Giant_Do(GA_CAST);
		return;
	}
	Giant_Step(self.enemy.origin, dist > 250 ? Giant_ChaseSpeed(hurt) : 0, 130);
};

void() Giant_Fight =
{
	vector d;

	self.nextthink = time + 0.1;
	self.enemy = Giant_Pick();
	Giant_Wave();
	if (self.g_act != GA_STUN && self.health < self.max_health)
	{
		self.health = min(self.max_health, self.health + self.max_health * GIANT_MEND * 0.1);
		if (self.g_mend_sent < time) // seen on its bar twice a second
		{
			self.g_mend_sent = time + 0.5;
			self.SendFlags |= GF_HEALTH;
		}
	}
	if (!self.enemy)
	{
		if (!self.g_lost)
			self.g_lost = time;
		if (time - self.g_lost > GIANT_LOST && (!self.g_act || self.g_act == GA_STUN) && self.g_air != 3)
		{
			Giant_EndFight();
			return;
		}
	}
	else
		self.g_lost = 0;
	d = self.origin - self.g_fight_org;
	d_z = 0;
	if (!self.g_act && self.g_air < 2)
	{
		if (vlen(d) > GIANT_LEASH || Giant_InTown(self.origin))
		{
			Giant_EndFight();
			return;
		}
	}

	if (self.g_poise > self.max_health * GIANT_POISE && !self.g_air && self.g_act != GA_STUN && self.g_act != GA_VANISH && self.g_act != GA_APPEAR && self.g_act != GA_TAKEOFF && self.g_act != GA_LAND)
	{
		self.g_poise = 0;
		Giant_Do(GA_STUN);
	}
	if (self.g_air == 1 || self.g_air == 2)
	{
		Giant_Acting();
		Giant_AirFight();
	}
	else if (!Giant_Acting() && self.enemy && self.g_think_next < time)
		Giant_Choose();
	else if (!self.g_act && self.enemy)
	{
		// Breath between moves closes at half speed, but only to the same
		// stop distance Giant_Choose uses -- ungated it walked into/through
		// the player and shoved them (recheck 2027-01-01).
		float stop = (self.g_kind == GIANT_OGRE) ? 230 : (self.g_kind == GIANT_DRAGON) ? 330 : 250;
		vector bd = self.enemy.origin - self.origin;
		bd_z = 0;
		if (vlen(bd) > stop)
			Giant_Step(self.enemy.origin, Giant_ChaseSpeed(1 - self.health / self.max_health) * 0.5, 70);
	}
	if (!self.g_air && self.g_kind != GIANT_SPIRIT)
		Giant_Shove(170);
	Giant_SendPos();
};

// "A dragon sleeps in the Greymoor": now and then, to whoever is in the world
void() Giant_Rumour =
{
	string zone, line;
	entity p;
	zone = CoordZone_At(self.origin);
	if (zone == "")
		return;
	giant_rumour_next = time + GIANT_RUMOUR * random_range(0.8, 1.3);
	if (substring(zone, 0, 4) != "The " && substring(zone, 0, 4) != "Elde")
		zone = strcat("the ", zone);
	else if (substring(zone, 0, 4) == "The ")
		zone = strcat("the ", substring(zone, 4, -1));
	if (self.g_kind == GIANT_DRAGON)
		line = strcat("Smoke over ", zone, ": a dragon has come down there to sleep.");
	else if (self.g_kind == GIANT_OGRE)
		line = strcat("Travellers say a hill got up and walked, in ", zone, ".");
	else
		line = strcat("A pale light was seen drifting through ", zone, ".");
	for (p = world; (p = find(p, classname, "player")); )
		if (p.loggedin)
			EventLog(p, strcat("^5", line));
};

void() Giant_Roam =
{
	entity p;
	float near = 99999, d, len;
	vector v;

	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Giant_Foe(p))
			continue;
		d = vlen(p.origin - self.origin);
		if (d < near)
			near = d;
	}
	self.nextthink = time + ((near < 2600) ? 0.2 : 1);

	if (self.g_mode == GM_FREE) // on its way back from a fight
	{
		self.nextthink = time + 0.1;
		near = Giant_Step(self.g_from, 170, 90);
		v = self.g_from - self.origin;
		v_z = 0;
		if (!near || vlen(v) < 50)
		{
			setorigin(self, self.g_from); // there, or something is in the way
			Giant_FindRoad();
		}
		Giant_SendPos();
		return;
	}
	if (self.g_mode == GM_ROAD)
	{
		len = giant_road_len[self.g_road];
		d = Giant_Travelled(time - self.g_t0, len, Giant_RoamSpeed(self.g_kind), Giant_RoamEase(self.g_kind));
		v = Giant_RoadPos(self.g_road, self.g_back, d);
		if (self.g_kind != GIANT_DRAGON)
			v_z = Giant_Ground(v_x, v_y, v_z);
		setorigin(self, v);
		self.angles_y = vectoyaw(giant_way);
		if (d >= len)
		{
			Giant_Rest(self.g_back ? giant_road_a[self.g_road] : giant_road_b[self.g_road], FALSE);
			if (giant_rumour_next < time)
				Giant_Rumour();
		}
	}
	else if (self.g_mode == GM_LINE)
	{
		if (self.g_act && time - self.g_act_t0 > 2.2)
		{
			self.g_act = GA_NONE;
			self.SendFlags |= GF_ACT;
		}
		len = max(1, vlen(giant_node[self.g_node] - self.g_from));
		d = Giant_Travelled(time - self.g_t0, len, Giant_RoamSpeed(self.g_kind), Giant_RoamEase(self.g_kind));
		setorigin(self, Giant_LinePos(self.g_kind, self.g_from, giant_node[self.g_node], len, d));
		self.angles_y = vectoyaw(giant_way);
		if (d >= len)
			Giant_Rest(self.g_node, FALSE);
	}
	else if (time > self.g_until && near > 1100) // doesn't get up and leave while somebody is coming to it
		Giant_Depart();

	// too close for too long
	if (Giant_Patience(self.g_kind) && self.g_mode != GM_LINE && near < ((self.g_kind == GIANT_DRAGON) ? 420 : 210))
	{
		if (!self.g_near)
		{
			self.g_near = time;
			Giant_Voice(self, "warn", 0.8);
		}
		else if (time - self.g_near > Giant_Patience(self.g_kind))
			Giant_StartFight();
	}
	else
		self.g_near = 0;
};

void() Giant_Think =
{
	if (!autocvar_tremor_giants && !self.g_fight)
	{
		self.g_hidden = TRUE;
		self.SendFlags |= GF_ALL;
		self.solid = SOLID_NOT;
		self.takedamage = DAMAGE_NO;
		self.radius_candamage = FALSE;
		self.nextthink = time + 10;
		return;
	}
	if (self.g_hidden)
	{
		self.g_hidden = FALSE;
		self.solid = SOLID_CORPSE;
		self.takedamage = DAMAGE_AIM;
		self.radius_candamage = TRUE;
		self.SendFlags |= GF_ALL;
		setorigin(self, self.origin);
	}
	Fireball_OnFireTick(self);
	if (self.health <= 0)
		return;
	if (self.g_fight)
		Giant_Fight();
	else
		Giant_Roam();
};

// ---- the time a dead one stays away
.float g_back_at; // unix time
void() Giants_Save =
{
	float fh = fopen("chr/giants.sav", FILE_WRITE), i;
	if (fh < 0)
		return;
	for (i = 0; i < GIANTS; i++)
		if (giant_ent[i])
			fputs(fh, sprintf("%d %s\n", i, (giant_ent[i].health > 0) ? "0" : strcat(ftos(floor(giant_ent[i].g_back_at / 60)))));
	fclose(fh);
};
float() Giant_Minutes = { return floor(stof(strftime(FALSE, "%s")) / 60); }; // since 1970: whole minutes still fit a float exactly

void() Giant_Awake = // back in the world, somewhere
{
	self.health = self.max_health = self.g_base_hp;
	self.deadflag = DEAD_NO;
	self.g_hidden = FALSE;
	self.g_fight = FALSE;
	self.g_act = GA_NONE;
	self.g_air = 0;
	self.g_wave_t0 = 0;
	self.solid = SOLID_CORPSE;
	self.takedamage = DAMAGE_AIM;
	self.radius_candamage = TRUE;
	self.g_road = -1;
	Giant_ForgetFight();
	Giant_Rest(Giant_RandomNode(self.g_kind == GIANT_DRAGON), TRUE);
	self.angles = [0, random() * 360, 0];
	self.SendFlags |= GF_ALL;
	self.think = Giant_Think;
	self.nextthink = time + 0.5 + random();
};

void() Giant_DeadThink =
{
	float z, t = time - self.g_act_t0;

	self.nextthink = time + 0.1;
	if (self.g_hidden)
	{
		self.nextthink = time + 20;
		if (Giant_Minutes() * 60 >= self.g_back_at)
		{
			Giant_Awake();
			Giants_Save();
		}
		return;
	}
	if (t < 5) // killed on the wing: falls
	{
		z = Giant_Ground(self.origin_x, self.origin_y, self.origin_z);
		if (self.origin_z > z + 1)
		{
			setorigin(self, [self.origin_x, self.origin_y, max(z, self.origin_z - (20 + t * 60))]);
			Giant_SendPos();
		}
		return;
	}
	self.nextthink = time + 5;
	if (t > GIANT_CORPSE)
	{
		self.g_hidden = TRUE;
		self.SendFlags |= GF_ALL;
	}
};

// Everybody who did their part of it (GIANT_SHARE) gets a chest (called from DoDeath, before the tally is wiped)
void(entity g) Giant_CountChests =
{
	float i, all = 0, n = 0;
	if (g.dracula)
	{
		Dracula_Rewards(g);
		return;
	}
	for (i = 0; i < 8; i++)
		all += g.attacker_damage[i] + g.overflow_damage[i];
	for (i = 0; i < 8; i++)
	{
		if (g.attackers[i].classname == "player" && g.attacker_damage[i] >= all * GIANT_SHARE)
			n++;
		if (g.overflow_attackers[i].classname == "player" && g.overflow_damage[i] >= all * GIANT_SHARE)
			n++;
	}
	g.g_chests = bound(1, n, 16);
};

void() Giant_Death = // th_die
{
	float i;
	vector v;
	entity p;
	string zone;

	self.enemy = world;
	self.solid = SOLID_NOT;
	self.deadflag = DEAD_DEAD;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;
	self.g_fight = FALSE;
	self.g_wave_t0 = 0;
	self.health = 0;
	Giant_SetMode(self.g_air ? GM_AIR : GM_FREE);
	self.g_air = 0;
	Giant_Do(GA_DEATH);
	Giant_Voice(self, "death", 0.2);
	self.SendFlags |= GF_ALL;

	for (i = 0; i < self.g_chests; i++)
	{
		makevectors([0, self.angles_y + 360 * i / self.g_chests + 90, 0]);
		v = self.origin + v_forward * ((i % 2) ? 260 : 190);
		v_z = Giant_Ground(v_x, v_y, v_z) + 24;
		Spawn_LootChest(self.loottable, v);
	}
	zone = CoordZone_At(self.origin);
	for (p = world; (p = find(p, classname, "player")); )
		if (p.loggedin)
			EventLog(p, strcat("^3", Giant_Name(self.g_kind), " has fallen", (zone != "") ? strcat(" (", zone, ")") : "", "!"));
	self.g_back_at = Giant_Minutes() * 60 + ceil(Giant_AwayHours(self.g_kind) * 3600 * random_range(0.85, 1.2));
	Giants_Save();
	self.think = Giant_DeadThink;
	self.nextthink = time + 0.1;
};

void(float kind, float lev, float hp, float power, float xp, float money, string id, string loot) Giant_Make =
{
	entity g = spawn(), oself = self;
	giant_ent[kind] = g;
	self = g;
	g.classname = "monster"; // lock-on, quests, rewards and the rest of the game treat it as one
	g.giant = TRUE;
	g.g_kind = kind;
	g.displayname = Giant_Name(kind);
	g.monster_id = id;
	g.loottable = loot;
	g.level = lev;
	g.g_base_hp = hp;
	g.g_base_exp = xp;
	g.g_base_gold = money;
	g.attack_power_min = ceil(power * 0.88);
	g.attack_power_max = ceil(power * 1.12);
	g.flags = FL_MONSTER | FL_FINDABLE_NONSOLID;
	g.movetype = MOVETYPE_NONE;
	g.view_ofs = [0, 0, Giant_Height(kind) * 0.6];
	g.th_die = Giant_Death;
	if (kind == GIANT_DRAGON)
		g.fire_vuln = 0.25;
	setsize(g, [-Giant_Half(kind), -Giant_Half(kind), 0], [Giant_Half(kind), Giant_Half(kind), Giant_Height(kind)]);
	g.pvsflags = PVSF_IGNOREPVS; // its own distance check (Giant_SendEntity)
	g.SendEntity = Giant_SendEntity;
	Giant_Awake();
	self = oself;
};

void() Giants_Precache =
{
	float k;
	string v;
	for (k = 0; k < GIANTS; k++)
	{
		v = Giant_Voicename(k);
		precache_sound(strcat(v, "roar.wav"));
		precache_sound(strcat(v, "attack1.wav"));
		precache_sound(strcat(v, "attack2.wav"));
		precache_sound(strcat(v, "pain.wav"));
		precache_sound(strcat(v, "death.wav"));
		precache_sound(strcat(v, "warn.wav"));
	}
};

// worldspawn, overworld only
void() Giants_Spawn =
{
	float fh, k, m;
	string l;

	Giant_LoadRoads();
	if (!giant_net_ok)
	{
		print("giants: data/giants.txt is missing, no giants\n");
		return;
	}
	giant_rumour_next = time + 240;
	// level, health for a team of ten, strength, experience and gold for all of them together: dev/tools/balance/giants.py
	Giant_Make(GIANT_OGRE, 100, 200000, 700, 180000, 120000, "giant_ogre", "giant_ogre");
	Giant_Make(GIANT_SPIRIT, 100, 205000, 690, 190000, 125000, "giant_spirit", "giant_spirit");
	Giant_Make(GIANT_DRAGON, 100, 225000, 760, 210000, 140000, "giant_dragon", "giant_dragon");

	fh = fopen("chr/giants.sav", FILE_READ);
	if (fh < 0)
		return;
	while ((l = fgets(fh)))
	{
		if (tokenize(l) < 2)
			continue;
		k = stof(argv(0));
		m = stof(argv(1));
		if (k < 0 || k >= GIANTS)
			continue;
		if (m <= Giant_Minutes() || m > Giant_Minutes() + 60 * 24) // over, or the clock was wrong
			continue;
		entity g = giant_ent[k];
		g.g_back_at = m * 60;
		g.g_hidden = TRUE;
		g.health = 0;
		g.deadflag = DEAD_DEAD;
		g.solid = SOLID_NOT;
		g.takedamage = DAMAGE_NO;
		g.radius_candamage = FALSE;
		g.think = Giant_DeadThink;
		g.nextthink = time + 5;
	}
	fclose(fh);
};

// ---- for the rest of the combat code
// The first giant that a blow from a to b passes within pad of, or world: swords and spells reach neck, tail and legs, not just the box
entity(vector a, vector b, float pad) Giant_Trace =
{
	float k, i, n;
	vector p, q;
	entity g;
	g = Dracula_Trace(a, b, pad);
	if (g)
		return g;
	for (k = 0; k < GIANTS; k++)
	{
		g = giant_ent[k];
		if (!g)
			continue;
		if (g.g_hidden || g.health <= 0)
			continue;
		if (vlen(g.origin - a) > 900 + vlen(b - a))
			continue;
		n = ceil(vlen(b - a) / 24);
		for (i = 0; i <= n; i++)
		{
			p = a + (b - a) * (n ? i / n : 0);
			q = Giant_Nearest(g.g_kind, g.origin, g.angles_y, p);
			if (vlen(q - p) <= pad)
			{
				giant_hit = p;
				return g;
			}
		}
	}
	return world;
};
