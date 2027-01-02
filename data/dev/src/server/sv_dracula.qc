//
// Count Dracula, the last fight: a raid for up to ten (2026-12-28). Moves, shapes and numbers: sh_dracula.qc. Looks: client/cl_dracula.qc.
// Its length and that every blow can be avoided: dev/tools/balance/dracula.py
//
// The map gives (maps/castle):
//   info_dracula_center      middle of the level floor, 1500 (x) by 1200, four pillars at +-380, +-300; "angles" turns the room
//   info_dracula             the throne: he sits here, "angles" is where he looks
//   info_dracula_add         "slot" 0 - 7: thralls and singers come out of the wall here
//   info_dracula_quazzon     outside or inside the door: Quazzon starts running here
//   info_dracula_brazier     "slot" 0 - 3 (not needed): the map has a brazier there. They go out in that order, 2 and 3 should be far apart
//   info_dracula_out         (not needed) where people are put who may not be in the room
//   set_npc                  "model" "models/quazzon_out_m.glb", at the window: takes over from the Quazzon of the fight when it is won.
//                            He is shown to a player once the quest has its kill, so that is counted when the other one has got there
//                            (Drac_PayDue). Without him: info_dracula_window, or beside the throne
//   func_gate                "targetname" "dracula_door": shut during the fight. "dracula_hoard": the treasury, open once he is dead
//   set_dlight               "targetname" "dracula_light": go out for the Beast. Those at the braziers follow the braziers
//   func_dusk_sky            the sky behind the throne (Dusk_Sky, sv_castle.qc): red moon, eclipse, sunrise
//
// - He is a "monster" with .giant and .dracula set: lock-on, blows, arrows and spells go through the giants' hooks (Dracula_Near ...).
// - One entity for him, one for Quazzon. A move is sent once (DF_ACT), a way once (DF_MOVE). Nothing is sent while nothing changes.
// - A blow: Drac_Sample when it lands, Drac_Land DRAC_GRACE later. Whoever was out of the shape at either moment, or dodged, is not hit.
// - dr_serial is the number of the fight. A player belongs to it if .d_fight, .d_name agree and .d_fell is not set. Everybody else is put
//   outside, whichever way they came in.
// - Loot: a chest with your name on it. The big one once in DRAC_LOCK hours, kept in chr/dracula.sav; else a small one.
//
// Console: tremor_dracula 0 = he is not there; tremor_dracula_start 2 / 3 = the fight begins with that phase; tremor_dracula_only <DA_*> =
// he does nothing but that move (for testing); tremor_dracula_hp = times his health; tremor_dracula_lock = hours; tremor_dracula_away = minutes
//

#define DRAC_LOCK 24          // hours between two big chests
#define DRAC_AWAY 15          // minutes until he sits there again after his death
#define DRAC_XP_EACH 18000    // a third of it with the small chest
#define DRAC_GOLD_EACH 12000
#define DRAC_GROUP_BONUS 0.05 // +5% XP/gold per extra rewarded member beyond the first, capped at DRAC_PLAYERS_MAX
#define DRAC_LEVEL_MIN 85     // to be enrolled in the fight (the quest is 98; solo at 85+ is unchanged, a low alt can't be carried in)
#define DRAC_SHARE_MIN 0.33   // smallest share of the reward a member who did nothing gets (and a small chest, no quest credit)
#define DRAC_TAUNT 230        // threat a second for holding a shield in his face (a good player does about 90 damage)
#define DRAC_WALK 185
#define DRAC_WALK_LAST 205
#define DRAC_WALK_BEAST 215

// him and Quazzon
.entity d_victim;     // who has his attention
.entity d_target;     // whom the running move is for
.float d_step;        // of the running move: blow sampled, blow landed, next blow ...
.float d_blow_t;      // when the last blow landed
.float d_queue;       // the move that follows at once
.float d_script;      // place in the order of moves
.float d_script_t;    // the next one of those is due
.float d_scripted;    // the running move (or chain of moves) is one of them: the wait for the next begins at its end
.float d_next;        // no blow before
.float d_melee;       // claw, claw, three cuts ...
.float d_hidden;      // mist or up in the air: not there for anybody
.float d_say, d_say_t0;
.float d_power;
.float d_mode_t0;
.float d_yaw_sent;
.float d_walk_next;
.float d_vial_t;
.float d_smash_t;
.float d_look;        // Quazzon: 1 = the beard is out

// players
.float d_fight;       // the fight they are in (dr_serial)
.string d_name;       // ... as whom: a client slot can change hands
.float d_fell;        // fell in it
.float d_threat;
.float d_dealt;
.float d_scale;       // reward share worked out in Dracula_Rewards, 0..1
.float d_in;          // number of the blow they stood in
.float d_blk;         // ... with the shield up
.float d_fan, d_fan_t, d_fan_yaw, d_fan_k; // Hellfire
.float d_wave, d_wave_t;  // the ring of a stomp
.float d_zbats, d_zbreath, d_zwall, d_zpool; // since when they stand in it
.float d_high_t, d_out_t;
.float d_evict_t;

// things
.float slot;          // map key
.float d_add;         // one of his household
.float d_song_hp;
.float d_born;        // pool
.float d_burnt;

entity dr_boss, dr_quaz, dr_door, dr_healer, dr_last_dive;
entity dr_mark[3];
vector dr_mark_org[3];
float dr_marks, dr_mark_t0, dr_mark_step;
float dr_serial, dr_blow, dr_alive, dr_n, dr_empty_t, dr_fight_t0, dr_tries, dr_last_line, dr_line_no;
float dr_enraged, dr_pulse_t, dr_pulses;
float dr_eclipses, dr_eclipse_t, dr_eclipse_on;
float dr_dome_on, dr_dome_r;
vector dr_dome_org;
float dr_wallfire, dr_crash, dr_free, dr_far_t, dr_combat_t, dr_song_t0, dr_songs;
float dr_ball_len[21];
float dr_fan_t[3], dr_fan_d[3];
vector dr_fan_org;
float dr_fan_yaw;
float dr_wave_t0, dr_wave_id;
vector dr_wave_org;
vector dr_throne, dr_slot[8], dr_quaz_spot, dr_out, dr_window;
float dr_window_yaw;
float dr_throne_yaw, dr_have_quaz, dr_have_out, dr_have_center;
float dr_reward_step;
float dr_told;          // the first Eclipse: he has spoken of the smith
float dr_reach_t;       // when somebody was last within reach of his claws
string dr_heroes;

var float autocvar_tremor_dracula = 1;
var float autocvar_tremor_dracula_start = 1;
var float autocvar_tremor_dracula_only = 0;
var float autocvar_tremor_dracula_hp = 1;
var float autocvar_tremor_dracula_lock = DRAC_LOCK;
var float autocvar_tremor_dracula_away = DRAC_AWAY;

void() Drac_Think;
void() Quaz_Think;
void(float act) Drac_Do;
void() Drac_ToThrone;
void() Drac_StartFight;
void() Drac_Wake;
void() Drac_ForgetAttackers;
void() Drac_AllDue;
void() Quaz_Away;
string() Social_NodeToken; // sv_social.qc
void(float n) Dusk_Sky;    // sv_castle.qc

// ---- lamps, sky and the treasury: whatever of the room hangs on how far the fight is
entity dr_key;        // holds the gate of the treasury shut (Gate_Guards, sv_dungeon.qc): he himself holds the door
float dr_scene, dr_sky;
.vector d_color;      // of a lamp, as the map has it
.float d_lamp;        // 1 .. 4: at this brazier, 0 any other, -1 the moon behind the throne
void() Drac_LampsFind =
{
	entity e;
	float k;
	vector l;
	for (e = world; (e = find(e, targetname, "dracula_light")); )
	{
		e.d_color = e.color;
		e.d_lamp = 0;
		l = Drac_Local(e.origin);
		if (l_x < 100 - DRAC_HX && fabs(l_y) < 200)
			e.d_lamp = -1;
		for (k = 0; k < DRAC_BRAZIERS; k++)
			if (Drac_Flat(e.origin - dr_brazier[k]) < 60)
				e.d_lamp = k + 1;
	}
	dr_key = spawn();
	dr_key.classname = "dracula_key";
	dr_key.guards = "dracula_hoard";
	dr_key.displayname = "Count Dracula";
	dr_key.health = 1;
	dr_scene = dr_sky = -1;
};
void() Drac_Scenery = // every think of him, does something only when it has to change
{
	entity e;
	float dawn, eclipse, last, f, now;
	dawn = (dr_boss.d_mode == DM_GONE || (dr_boss.d_mode == DM_DYING && time - dr_boss.d_mode_t0 > 1.4));
	eclipse = (dr_boss.d_act == DA_ECLIPSE && dr_boss.d_mode == DM_FIGHT);
	last = (dr_boss.d_phase == 3 && !dawn);
	now = dawn ? 2 : eclipse;
	if (now != dr_sky)
	{
		dr_sky = now;
		Dusk_Sky(now);
	}
	now = dawn + eclipse * 2 + last * 4 + dr_boss.d_form * 8 + dr_boss.d_fires * 16;
	if (now == dr_scene)
		return;
	dr_scene = now;
	dr_key.health = dawn ? 0 : 1;
	for (e = world; (e = find(e, targetname, "dracula_light")); )
	{
		if (dawn)
			f = 1;
		else if (e.d_lamp < 0)
			f = eclipse ? 0.1 : dr_boss.d_form ? 0.55 : 1;
		else if (dr_boss.d_form)
			f = 0;
		else
			f = last ? 0.3 : 1;
		if (e.d_lamp > 0 && !dawn && (dr_boss.d_form || last))
			f = (dr_boss.d_form && (dr_boss.d_fires & Drac_Bit(e.d_lamp - 1))) ? 1.25 : 0;
		e.color = e.d_color * max(f, 0.002);
		if (dawn && e.d_lamp < 0)
			e.color = '1 0.76 0.46' * vlen(e.d_color) * 1.4;
		e.SendFlags |= 1;
	}
};

// ---- networking. Must match Dracula_Parse (cl_dracula.qc)
void(vector v) Drac_WritePos =
{
	WriteShort(MSG_ENTITY, rint(v_x));
	WriteShort(MSG_ENTITY, rint(v_y));
	WriteShort(MSG_ENTITY, rint(v_z));
};
float(entity viewer, float bits) Dracula_SendEntity =
{
	float k;
	if (!Net_InRangeDist(viewer, DRAC_SEND_DIST))
		return FALSE;
	bits &= DF_ALL;
	WriteByte(MSG_ENTITY, ENT_DRACULA);
	WriteByte(MSG_ENTITY, bits);
	if (bits & DF_INFO)
	{
		WriteByte(MSG_ENTITY, self.d_who);
		Drac_WritePos(dr_org);
		WriteShort(MSG_ENTITY, Net_AngleQ(dr_yaw));
		WriteByte(MSG_ENTITY, dr_pillar);
		WriteByte(MSG_ENTITY, dr_ownfires);
		for (k = 0; k < DRAC_BRAZIERS; k++)
			Drac_WritePos(dr_brazier[k]);
	}
	if (bits & DF_HEALTH)
	{
		WriteShort(MSG_ENTITY, bound(0, ceil(self.health / max(1, self.max_health) * 30000), 30000));
		WriteFloat(MSG_ENTITY, self.max_health);
	}
	if (bits & DF_MOVE)
	{
		Drac_WritePos(self.d_from);
		Drac_WritePos(self.d_to);
		WriteFloat(MSG_ENTITY, self.d_mv_t0);
		WriteShort(MSG_ENTITY, rint(self.d_speed));
		WriteByte(MSG_ENTITY, rint(self.d_arc / 4));
		WriteShort(MSG_ENTITY, Net_AngleQ(self.d_face));
	}
	if (bits & DF_ACT)
	{
		WriteByte(MSG_ENTITY, self.d_act);
		WriteFloat(MSG_ENTITY, self.d_act_t0);
		WriteShort(MSG_ENTITY, Net_AngleQ(self.d_act_yaw));
		Drac_WritePos(self.d_act_org);
		Drac_WritePos(self.d_aim);
		WriteByte(MSG_ENTITY, self.d_act_n);
		WriteByte(MSG_ENTITY, rint(self.d_act_hit * 10));
		WriteEntity(MSG_ENTITY, self.d_target);
	}
	if (bits & DF_STATE)
	{
		WriteByte(MSG_ENTITY, self.d_mode);
		WriteByte(MSG_ENTITY, self.d_phase);
		WriteByte(MSG_ENTITY, self.d_form | (self.d_hidden ? 2 : 0) | (dr_enraged ? 4 : 0) | (self.d_look ? 8 : 0) | (dr_wallfire ? 16 : 0));
		WriteByte(MSG_ENTITY, self.d_pillars | (self.d_fires * 16));
		WriteFloat(MSG_ENTITY, dr_fight_t0);
		WriteFloat(MSG_ENTITY, self.d_mode_t0);
		WriteEntity(MSG_ENTITY, self.d_victim);
		WriteEntity(MSG_ENTITY, dr_healer);
		WriteFloat(MSG_ENTITY, dr_song_t0);
	}
	if (bits & DF_MARK)
	{
		WriteByte(MSG_ENTITY, dr_mark_t0 ? dr_marks : 0);
		WriteFloat(MSG_ENTITY, dr_mark_t0);
		for (k = 0; k < 3; k++)
			WriteEntity(MSG_ENTITY, dr_mark[k]);
	}
	if (bits & DF_SAY)
	{
		WriteByte(MSG_ENTITY, self.d_say);
		WriteFloat(MSG_ENTITY, self.d_say_t0);
	}
	return TRUE;
};
void(entity e, float line) Drac_Say =
{
	e.d_say = line;
	e.d_say_t0 = time;
	e.SendFlags |= DF_SAY;
};
void() Drac_State = { self.SendFlags |= DF_STATE; };

// ---- who fights
float(entity p) Drac_Member =
{
	if (p.classname != "player" || p.d_fight != dr_serial)
		return FALSE;
	if (!p.loggedin || p.playtest)
		return FALSE;
	return (p.d_name == p.loginname);
};
float(entity p) Drac_Alive =
{
	if (!Drac_Member(p))
		return FALSE;
	return (!p.d_fell && p.health > 0 && p.deadflag == DEAD_NO);
};
// The first one after p who fights: for (p = world; (p = Drac_NextAlive(p)); )
entity(entity p) Drac_NextAlive =
{
	while ((p = find(p, classname, "player")))
	{
		if (Drac_Alive(p))
			return p;
	}
	return world;
};
entity(entity but) Drac_AnyAlive = // by chance, not this one if there is another
{
	entity p, who = world;
	float n = 0;
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		if (p == but)
			continue;
		n++;
		if (random() * n < 1)
			who = p;
	}
	if (!who && Drac_Alive(but))
		who = but;
	return who;
};
void(string line) Drac_TellAll =
{
	entity p;
	for (p = world; (p = find(p, classname, "player")); )
		if (Drac_Member(p))
			EventLog(p, line);
};

// ---- moving
void(vector to, float speed, float t0, float arc) Drac_Go =
{
	self.d_from = self.origin;
	self.d_to = to;
	self.d_speed = speed;
	self.d_mv_t0 = t0;
	self.d_arc = arc;
	self.d_yaw_sent = self.d_face;
	self.SendFlags |= DF_MOVE;
};
void() Drac_Halt =
{
	if (self.d_to != self.origin || self.d_from != self.origin)
		Drac_Go(self.origin, 0, time, 0);
};
void(vector org) Drac_Place = // there at once
{
	setorigin(self, org);
	Drac_Go(org, 0, time, 0);
};
void() Drac_Track = // keeps up with the way he was sent on
{
	vector o = Drac_MovePos(self, time);
	if (o != self.origin)
		setorigin(self, o);
};
void(float yaw) Drac_Look =
{
	self.angles = [0, yaw, 0];
	self.d_face = yaw;
	if (fabs(angle_diff(self.d_yaw_sent, yaw)) > 5)
	{
		self.d_yaw_sent = yaw;
		self.SendFlags |= DF_MOVE;
	}
};
void(vector p, float rate) Drac_TurnTo = // rate: degrees a second
{
	vector d = p - self.origin;
	if (Drac_Flat(d) < 8)
		return;
	Drac_Look(anglemod(self.angles_y + bound(rate * -0.1, angle_diff(self.angles_y, Drac_YawOf(d)), rate * 0.1)));
};
float(float form) Drac_Margin = { return form ? 100 : 44; };
// Out of the pillars, inside the walls, on the floor
vector(vector p, float form) Drac_Free =
{
	float k, r = dr_pillar * 1.15 + Drac_Thick(form) + 6;
	vector c, d;
	p = Drac_Clamp(p, Drac_Margin(form));
	for (k = 0; k < 4; k++)
	{
		c = Drac_PillarPos(k);
		d = p - c;
		d_z = 0;
		if (vlen(d) >= r)
			continue;
		if (vlen(d) < 1)
			d = dr_org - c;
		p = c + normalize(d) * r;
	}
	p_z = dr_org_z;
	return p;
};
// The next bit of the way to goal: straight, or past the side of the pillar that is in between
vector(vector goal) Drac_Way =
{
	vector from = self.origin, d, c, q, way;
	float k, r = dr_pillar * 1.15 + Drac_Thick(self.d_form) + 4, len, u, best = 999999;
	from_z = dr_org_z;
	goal = Drac_Free(goal, self.d_form);
	way = goal;
	d = goal - from;
	len = vlen(d);
	if (len < 1)
		return goal;
	d = d * (1 / len);
	for (k = 0; k < 4; k++)
	{
		c = Drac_PillarPos(k) - from;
		c_z = 0;
		u = c * d;
		if (u <= 0 || u >= len)
			continue;
		q = c - d * u; // from the line to the pillar
		if (vlen(q) >= r || vlen(c) >= best)
			continue;
		best = vlen(c);
		if (vlen(q) < 1)
			q = [0 - d_y, d_x, 0];
		way = from + c - normalize(q) * (r + 12);
	}
	way = Drac_Clamp(way, Drac_Margin(self.d_form));
	return way;
};
// Walks towards p and stops keep before it. The way is sent again only when it has changed
void(vector p, float keep, float speed) Drac_WalkTo =
{
	vector d, way;
	p_z = dr_org_z;
	d = p - self.origin;
	d_z = 0;
	if (vlen(d) <= keep + 4)
	{
		Drac_Halt();
		return;
	}
	if (time < self.d_walk_next)
		return;
	self.d_walk_next = time + 0.2;
	way = Drac_Way(p);
	if (way == Drac_Free(p, self.d_form))
		way = p - normalize(d) * keep;
	way = Drac_Clamp(way, Drac_Margin(self.d_form));
	if (vlen(way - self.d_to) < 14 && self.d_speed == speed)
		return;
	if (vlen(way - self.origin) < 6)
	{
		Drac_Halt();
		return;
	}
	Drac_Go(way, speed, time, 0);
};

// Whoever stands in him is pushed out of the way: they can walk through him (SOLID_CORPSE), but not stay there
void() Drac_Shove =
{
	entity p;
	vector d;
	float r = Drac_Thick(self.d_form) + 14;
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		d = p.origin - self.origin;
		if (fabs(d_z) > 120)
			continue;
		d_z = 0;
		if (vlen(d) > r)
			continue;
		if (vlen(d) < 1)
			d = Drac_Dir(self.angles_y);
		d = normalize(d) * 150;
		p.velocity_x = d_x;
		p.velocity_y = d_y;
	}
};

// ---- hurting
float(entity p, vector from) Drac_Faces = // is the shield turned that way?
{
	return (fabs(angle_diff(p.angles_y, Drac_YawOf(from - p.origin))) < 55);
};
// One blow of g: mul times its strength. A raised shield takes 60% and its block value off, for stamina; hard: no shield helps.
// Armor counts as against the giants. Something this heavy always gets through a little
void(entity g, entity p, float mul, vector from, float out, float up, float hard) Drac_Hurt =
{
	float dmg, cost, base, armor, shield = FALSE;
	vector d;

	if (p.health <= 0)
		return;
	base = g.d_power * mul * (dr_enraged ? DRAC_ENRAGE_MUL : 1);
	dmg = base * random_range(0.96, 1.04);
	if (!hard)
	{
		if (p.blocking || (p.d_blk == dr_blow && time - g.d_blow_t < 0.4))
			shield = Drac_Faces(p, from);
	}
	if (shield)
	{
		cost = 10 + 20 * mul;
		if (p.stamina >= cost)
		{
			dmg = dmg * 0.4 - p.blockvalue;
			out *= 0.5;
			up *= 0.4;
			p.d_threat += base * 0.5;
		}
		else
		{
			dmg *= 0.85;
			p.blocking = FALSE;
			EventLog(p, "^1Your guard is broken!");
		}
		p.stamina = max(0, p.stamina - cost);
		p.stamina_spend_finished = time + 0.6;
		sound(p, CHAN_AUTO, "shield2.wav", 1, ATTN_NORM);
	}
	armor = p.armorvalue + p.helmetvalue + p.greavesvalue + p.capevalue + p.bootsvalue + p.shouldersvalue + p.glovesvalue;
	armor += p.ring1value + p.ring2value + p.necklacevalue;
	dmg -= armor * bound(0.35, mul, 1);
	dmg = max(ceil(base * 0.12), ceil(dmg));

	if (out || up)
	{
		d = p.origin - from;
		d_z = 0;
		if (vlen(d) < 1)
			d = '1 0 0';
		p.flags &= ~FL_ONGROUND;
		p.velocity = normalize(d) * out;
		p.velocity_z = up;
	}
	Player_UpdateCombat(p);
	DoDamage(p, g, dmg, FALSE);
};
// A part of somebody's own health: blood does not care for armor
void(entity g, entity p, float part) Drac_Bleed =
{
	if (p.health <= 0 || p.godmode_finished > time)
		return;
	Player_UpdateCombat(p);
	DoDamage(p, g, max(1, ceil(p.max_health * part * (dr_enraged ? DRAC_ENRAGE_MUL : 1))), TRUE);
};
// inside: p stands in something that burns. TRUE when it hurts: DRAC_GRACE after stepping in, then every half second. fld remembers
float(entity p, .float fld, float inside) Drac_Zone =
{
	if (!inside)
	{
		p.fld = 0;
		return FALSE;
	}
	if (!p.fld)
	{
		p.fld = time;
		return FALSE;
	}
	if (time - p.fld < DRAC_GRACE - 0.02)
		return FALSE;
	p.fld = time + 0.5 - DRAC_GRACE;
	return TRUE;
};
float(entity p) Drac_FeetUp = { return p.origin_z - dr_org_z; };

// The blow lands: who stands in it?
void() Drac_Sample =
{
	entity p;
	float in;
	dr_blow++;
	self.d_blow_t = time;
	Drac_Act(self.d_act);
	if (da_live) // from where his claws are now
	{
		self.d_act_org = self.origin;
		self.d_act_yaw = self.angles_y;
	}
	Drac_Shape(self);
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		in = Drac_InShape(p.origin, self.d_fires);
		if (ds_kind < DS_LIGHTS && fabs(Drac_FeetUp(p)) > DRAC_HIGH + 40)
			in = FALSE;
		if (p.godmode_finished > time && ds_kind < DS_LIGHTS)
			in = FALSE; // rolled through it
		if (in)
			p.d_in = dr_blow;
		p.d_blk = p.blocking ? dr_blow : 0;
	}
};
// DRAC_GRACE later: whoever is still in it is hit. TRUE when somebody parried
float(float mul) Drac_Land =
{
	entity p;
	float parried = FALSE, act = self.d_act;
	float out, up, hard, serial = dr_blow;

	for (p = world; (p = Drac_NextAlive(p)); )
	{
		if (p.d_in != serial)
			continue;
		Drac_Act(act); // DoDamage and the rest may have asked for something else
		out = da_out;
		up = da_up;
		hard = da_hard;
		Drac_Shape(self);
		if (!Drac_InShape(p.origin, self.d_fires))
			continue;
		if (p.godmode_finished > self.d_blow_t && ds_kind < DS_LIGHTS)
			continue;
		if (p.blocking && p.parry_finished >= self.d_blow_t && !hard) // raised it at the right moment
		{
			if (Drac_Faces(p, self.origin))
			{
				EventLogId(p, EVLOG_PARRY, 0);
				sound(p, CHAN_AUTO, "parry.wav", 1, ATTN_NORM);
				p.anistate = ANISTATE_PARRY;
				p.melee_finished = time + 0.4;
				p.d_threat += self.d_power * mul;
				parried = TRUE;
				continue;
			}
		}
		if (mul > 0)
			Drac_Hurt(self, p, mul, self.d_act_org, out, up, hard);
		if (act == DA_ROAR && p.health > 0)
		{
			if (Combat_TryStagger(p, 2))
			{
				p.lockview_finished = time + 2;
				EventLogId(p, EVLOG_STAGGERED, 0);
			}
		}
	}
	return parried;
};

// ---- places
float(vector p, float r) Drac_PillarAt = // the pillar whose middle is within r of p, -1 = none
{
	float k;
	for (k = 0; k < 4; k++)
		if (Drac_Flat(p - Drac_PillarPos(k)) <= r)
			return k;
	return -1;
};
float(vector p, float r) Drac_PoolsAt =
{
	entity e;
	float n = 0;
	for (e = world; (e = find(e, classname, "dracpool")); )
		if (Drac_Flat(e.origin - p) <= r)
			n++;
	return n;
};

// ---- pools
float(entity viewer, float bits) DracPool_SendEntity =
{
	if (!Net_InRangeDist(viewer, DRAC_SEND_DIST))
		return FALSE;
	WriteByte(MSG_ENTITY, ENT_DRACPOOL);
	Drac_WritePos(self.origin);
	WriteFloat(MSG_ENTITY, self.d_born);
	WriteFloat(MSG_ENTITY, self.d_burnt);
	return TRUE;
};
void() DracPool_Think = { remove(self); };
void(entity e) DracPool_Burn = // holy fire: gone in a moment
{
	if (e.d_burnt)
		return;
	e.d_burnt = time;
	e.SendFlags |= 1;
	e.nextthink = time + 1.2;
};
void(vector org) DracPool_Make =
{
	entity e, old = world;
	float n = 0;
	for (e = world; (e = find(e, classname, "dracpool")); )
	{
		n++;
		if (!old || e.d_born < old.d_born)
			old = e;
	}
	if (n >= DRAC_POOLS_MAX)
		remove(old);
	e = spawn();
	e.classname = "dracpool";
	e.d_born = time;
	e.d_burnt = 0;
	org_z = dr_org_z;
	setorigin(e, org);
	e.pvsflags = PVSF_IGNOREPVS;
	e.SendEntity = DracPool_SendEntity;
	e.SendFlags = 1;
	e.think = DracPool_Think;
	e.nextthink = time + DRAC_POOL_TIME;
};
void() DracPool_ClearAll =
{
	entity e, n;
	for (e = find(world, classname, "dracpool"); e; e = n)
	{
		n = find(e, classname, "dracpool");
		remove(e);
	}
};
float(entity e) DracPool_Bad = // hurts already, and still
{
	return (!e.d_burnt && time - e.d_born >= DRAC_POOL_SAFE);
};
void() Drac_Pools =
{
	entity e, p;
	float in;
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		in = FALSE;
		if (Drac_FeetUp(p) < 40)
		{
			for (e = world; (e = find(e, classname, "dracpool")); )
			{
				if (!DracPool_Bad(e))
					continue;
				if (Drac_Flat(p.origin - e.origin) <= Drac_PoolR(time - e.d_born))
					in = TRUE;
			}
		}
		if (Drac_Zone(p, d_zpool, in))
			Drac_Bleed(self, p, DRAC_POOL_PART);
	}
	if (self.d_hidden || self.health >= self.max_health || self.d_act == DA_ECLIPSE)
		return;
	for (e = world; (e = find(e, classname, "dracpool")); )
	{
		if (!DracPool_Bad(e))
			continue;
		if (Drac_Flat(self.origin - e.origin) > Drac_PoolR(time - e.d_born))
			continue;
		self.health = min(self.max_health, self.health + self.max_health * DRAC_POOL_HEAL * 0.1);
		self.SendFlags |= DF_HEALTH;
		return;
	}
};

// ---- his household
void() Drac_AddGone = { remove(self); };
void() Drac_AddDeath = // th_die: no chest, does not come back
{
	Monster_SnapToGround(self);
	self.angles_x = 0;
	self.enemy = world;
	self.velocity = '0 0 0';
	self.solid = SOLID_NOT;
	self.deadflag = DEAD_DEAD;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;
	self.anistate = ANISTATE_DEATH;
	self.spell_cast_finished = 0;
	self.think = Drac_AddGone;
	self.nextthink = time + 5;
	Monster_SendFlags(FALSE);
	NPC_CommitState(self);
	if (dr_healer != self)
		return;
	dr_healer = world; // killed at one blow, before she could stop singing
	dr_boss.SendFlags |= DF_STATE;
	Drac_TellAll("^2The song breaks off!");
};
void(float all) Drac_ClearAdds =
{
	entity e;
	for (e = world; (e = findfloat(e, d_add, TRUE)); )
	{
		if (e.health <= 0 && !all)
			continue;
		pointparticles(PART_TELEPORT, e.origin + '0 0 28');
		e.think = Drac_AddGone; // not at once: we may be in the middle of a loop over monsters
		e.nextthink = time + 0.05;
		e.solid = SOLID_NOT;
		e.takedamage = DAMAGE_NO;
	}
	dr_healer = world;
};
float() Drac_CountAdds =
{
	entity e;
	float n = 0;
	for (e = world; (e = findfloat(e, d_add, TRUE)); )
		if (e.health > 0)
			n++;
	return n;
};
void() Drac_SingerThink =
{
	entity foe;
	Fireball_OnFireTick(self);
	if (self.health <= 0)
		return; // DoDeath has set her next think
	self.nextthink = time + 0.1;
	Monster_SnapToGround(self);
	if (self.health < self.d_song_hp || dr_healer != self || self.stagger_finished > time)
	{
		// interrupted: from here on she fights like anybody else
		if (dr_healer == self)
		{
			dr_healer = world;
			dr_songs++;
			if (dr_songs < 3 && dr_boss.d_form == 0)
				Drac_Say(dr_boss, DL_SONG);
			dr_boss.SendFlags |= DF_STATE;
			Drac_TellAll("^2The song breaks off!");
		}
		self.anistate = ANISTATE_NONE;
		foe = self.enemy;
		if (!Drac_Alive(foe))
			foe = Drac_AnyAlive(world);
		self.enemy = foe;
		self.ai_mode = AI_CHASE;
		self.think = monster_ai_think;
		Monster_SendFlags(FALSE);
		NPC_CommitState(self);
		return;
	}
	self.angles_y = Drac_YawOf(dr_boss.origin - self.origin);
	self.anistate = ANISTATE_CASTTARGET;
	self.attack_speed = 1.6;
	if (time - self.melee_finished > 1.6) // the gesture again
	{
		self.melee_finished = time;
		self.attack_seq = (self.attack_seq + 1) % 256;
	}
	if (time - dr_song_t0 >= DRAC_SONG_TIME) // sung to the end
	{
		dr_boss.health = min(dr_boss.max_health * ((dr_boss.d_phase == 1) ? 1 : DRAC_PHASE2), dr_boss.health + dr_boss.max_health * DRAC_SONG_HEAL);
		dr_boss.SendFlags |= DF_HEALTH | DF_STATE;
		dr_song_t0 = time;
		Drac_TellAll("^1Her song has healed him!");
	}
	Monster_SendFlags(FALSE);
	NPC_CommitState(self);
};
entity(float kind, float k) Drac_SpawnAdd = // 0 thrall, 1 bat, 2 the singer
{
	entity e = spawn(), oself = self;
	vector org = dr_slot[k];
	org_z = dr_org_z + 10;
	e.d_add = TRUE;
	e.level = 95;
	e.exp = 120;
	e.exp_min = 90;
	e.gold = 40;
	e.gold_min = 25;
	e.sight_range = 2200;
	e.turn_speed = 34;
	e.gender = "Male";
	e.respawn_finished = 9999;
	if (kind == 2)
	{
		e.model = "models/vamp_courtier_f.glb";
		e.displayname = "Vampire Courtier";
		e.monster_id = "dusk_courtier";
		e.max_health = 700 + 90 * dr_n;
		e.attack_power_min = 210;
		e.attack_power_max = 260;
		e.attack_speed = 1.8;
		e.attack_length = 66;
		e.speed = 19;
		e.gender = "Female";
		e.spell_name = "thorn";
		e.spell_power_min = 190;
		e.spell_power_max = 240;
		e.spell_cooldown = 6;
		e.noise = "monsters/vampiress_sight1.wav";
		e.noise1 = "monsters/vampiress_attack1.wav";
		e.noise2 = "monsters/vampiress_pain1.wav";
		e.noise3 = "monsters/vampiress_death1.wav";
	}
	else if (kind == 1)
	{
		e.model = "models/bat_dusk.glb";
		e.displayname = "Blood Bat";
		e.monster_id = "dusk_bat";
		e.max_health = 260 + 20 * dr_n;
		e.attack_power_min = 180;
		e.attack_power_max = 220;
		e.attack_speed = 1.3;
		e.attack_length = 60;
		e.speed = 27;
		e.dodge_chance = 0.2;
		e.dodge_style = 1;
		e.noise = "monsters/duskbat_sight1.wav";
		e.noise1 = "monsters/duskbat_attack1.wav";
		e.noise2 = "monsters/duskbat_pain1.wav";
		e.noise3 = "monsters/duskbat_death1.wav";
	}
	else
	{
		e.model = (k % 2) ? "models/vamp_thrall_f.glb" : "models/vamp_thrall_m.glb";
		if (k % 2)
			e.gender = "Female";
		e.displayname = "Thrall";
		e.monster_id = "dusk_thrall";
		e.max_health = 560 + 35 * dr_n;
		e.attack_power_min = 220;
		e.attack_power_max = 280;
		e.attack_speed = 1.7;
		e.attack_length = 64;
		e.speed = 21;
		e.noise = "monsters/thrall_sight1.wav";
		e.noise1 = "monsters/thrall_attack1.wav";
		e.noise2 = "monsters/thrall_pain1.wav";
		e.noise3 = "monsters/thrall_death1.wav";
	}
	// against few they hit less hard, as he does
	e.attack_power_min *= dr_boss.d_power / DRAC_POWER;
	e.attack_power_max *= dr_boss.d_power / DRAC_POWER;
	e.spell_power_min *= dr_boss.d_power / DRAC_POWER;
	e.spell_power_max *= dr_boss.d_power / DRAC_POWER;
	e.angles = [0, Drac_YawOf(dr_org - org), 0];
	setorigin(e, org);
	self = e;
	set_monster();
	self = oself;
	e.th_die = Drac_AddDeath;
	pointparticles(PART_TELEPORT, e.origin + '0 0 28');
	if (kind == 2)
	{
		e.d_song_hp = e.health;
		e.melee_finished = 0;
		e.think = Drac_SingerThink;
		e.nextthink = time + 0.1;
	}
	else
	{
		e.enemy = Drac_AnyAlive(world);
		e.ai_mode = AI_CHASE;
	}
	return e;
};
void() Drac_CallCourt =
{
	float n, k, first = floor(random() * 8), kind;
	kind = (self.d_script > 7) ? 1 : 0; // the second time it is bats
	n = bound(1, floor(dr_alive / 2), 4) + (kind ? 1 : 0);
	for (k = 1; k <= n; k++)
		Drac_SpawnAdd(kind, (first + k) % 8);
	if (!dr_healer)
	{
		dr_healer = Drac_SpawnAdd(2, first % 8);
		dr_song_t0 = time;
		Drac_State();
	}
};

// ---- the door
void() Drac_DoorHold =
{
	self.velocity = '0 0 0';
	setorigin(self, self.gate_shut + (self.gate_open ? [0, 0, self.height] : '0 0 0'));
	sound(self, CHAN_BODY, "gate_stop.wav", 1, ATTN_NONE);
	self.blocked = Gate_Blocked;
	self.think = Gate_Think; // keeps it shut as long as he has .guards (sv_dungeon.qc)
	self.nextthink = self.ltime + 1;
};
void() Drac_DoorBlocked = // nobody stops this one: in with you
{
	vector v;
	if (other.classname != "player")
		return;
	v = (self.absmin + self.absmax) * 0.5;
	v = v + normalize(Drac_World(0, 0) - [v_x, v_y, dr_org_z]) * 110;
	v_z = dr_org_z + 2;
	setorigin(other, v);
	other.velocity = '0 0 0';
};
void(float secs) Drac_DoorShut =
{
	if (!dr_door)
		return;
	dr_door.gate_open = FALSE;
	dr_door.blocked = Drac_DoorBlocked;
	dr_door.velocity = [0, 0, (dr_door.gate_shut_z - dr_door.origin_z) / secs];
	dr_door.think = Drac_DoorHold;
	dr_door.nextthink = dr_door.ltime + secs;
};
void() Drac_DoorFalls = { Drac_DoorShut(0.45); };
void() Drac_DoorUp =
{
	self.velocity = '0 0 0';
	setorigin(self, self.gate_shut + [0, 0, self.height]);
	self.think = Drac_DoorFalls;
	self.nextthink = self.ltime + 2.2;
};
void() Drac_DoorBlown = // Quazzon's way of knocking
{
	if (!dr_door)
		return;
	dr_door.gate_open = TRUE;
	dr_door.blocked = Drac_DoorBlocked;
	dr_door.velocity = [0, 0, (dr_door.gate_shut_z + dr_door.height - dr_door.origin_z) / 0.25];
	dr_door.think = Drac_DoorUp;
	dr_door.nextthink = dr_door.ltime + 0.25;
};
vector() Drac_DoorPos = // middle of the doorway, on the floor
{
	vector v;
	if (!dr_door)
		return Drac_World(DRAC_HX, 0);
	v = dr_door.gate_shut + (dr_door.mins + dr_door.maxs) * 0.5;
	v_z = dr_org_z;
	return v;
};

// ---- people who have no business in the room (yet, or any more)
void(entity p) Drac_PutOut =
{
	vector v, d;
	if (p.d_evict_t > time)
		return;
	p.d_evict_t = time + 1.5;
	if (dr_have_out)
		v = dr_out;
	else
	{
		v = Drac_DoorPos();
		d = v - dr_org;
		d_z = 0;
		v = v + normalize(d) * 190;
	}
	v_z += 4;
	if (!Stk_FindSpot(p, v, 192, 64))
		stk_dest = v;
	setorigin(p, stk_dest);
	Bonfire_StandUp(p);
	p.velocity = '0 0 0';
	p.fall_maxspeed = 0;
	p.inair_count = 0;
	p.pm_landed = FALSE;
	p.pm_landspeed = 0;
	sprint(p, PRINT_HIGH, "^3The door of the throne room is shut until it is over.\n");
};

// Every look at everybody: who is still in it, who climbed the furniture, the fire along the walls, threat
void() Drac_People =
{
	entity p;
	float in, high, best = -1, t, d, cur = -1;
	entity who = world;

	dr_alive = 0;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin || p.playtest)
			continue;
		in = Drac_Inside(p.origin, -30);
		if (!Drac_Alive(p))
		{
			if (Drac_Member(p) && !p.d_fell && p.health <= 0) // this moment
			{
				p.d_fell = TRUE;
				if (dr_last_line < time && self.d_form == 0)
				{
					dr_last_line = time + 20;
					Drac_Say(self, DL_STAY + dr_line_no % 4);
					dr_line_no++;
				}
			}
			if (in && p.health > 0 && p.deadflag == DEAD_NO && !(p.flags & FL_GODMODE))
				Drac_PutOut(p);
			continue;
		}
		if (!in)
		{
			if (!p.d_out_t)
				p.d_out_t = time;
			if (time - p.d_out_t > 2.5) // left it, whatever the way
			{
				p.d_fell = TRUE;
				EventLog(p, "^3You are out of the fight.");
			}
			continue;
		}
		p.d_out_t = 0;
		dr_alive++;

		// Up on something, flying or climbing: he won't have it
		high = Drac_FeetUp(p) > DRAC_HIGH;
		if (p.levitate_finished > time)
		{
			p.levitate_finished = time - 0.01;
			EventLog(p, "^1Something pulls you down to the floor.");
		}
		if (!high)
			p.d_high_t = 0;
		else if (!p.d_high_t)
			p.d_high_t = time;
		else if (time - p.d_high_t > 1)
		{
			p.d_high_t = time;
			p.climbing = FALSE;
			p.climb_finished = time + 3;
			p.flags &= ~FL_ONGROUND;
			d = Drac_YawOf(dr_org - p.origin);
			p.velocity = Drac_Dir(d) * 260 - '0 0 200';
			pointparticles(PART_TELEPORT, p.origin + '0 0 30');
			EventLog(p, "^1Bats tear you down.");
			Drac_Bleed(self, p, 0.09);
			if (dr_last_line < time && self.d_form == 0)
			{
				dr_last_line = time + 12;
				Drac_Say(self, DL_HIGH);
			}
		}

		if (dr_wallfire)
			in = !Drac_Inside(p.origin, DRAC_WALLFIRE) && Drac_FeetUp(p) < 90;
		else
			in = FALSE;
		if (Drac_Zone(p, d_zwall, in))
		{
			if (p.godmode_finished <= time)
			{
				Drac_Hurt(self, p, DRAC_WALLFIRE_MUL, p.origin, 0, 0, TRUE);
				if (p.health > 0)
					Fireball_Ignite(p, self);
			}
		}

		// threat: damage, and a shield held in his face
		d = Drac_Flat(p.origin - self.origin);
		if (p.blocking && d < (self.d_form ? 320 : 220))
		{
			if (Drac_Faces(p, self.origin))
				p.d_threat += DRAC_TAUNT * 0.1;
		}
		t = p.d_threat + 40;
		if (d > 500)
			t *= 0.7;
		if (p == self.d_victim)
			cur = t;
		if (t > best || (t == best && d < Drac_Flat(who.origin - self.origin)))
		{
			best = t;
			who = p;
		}
	}
	if (self.d_act == DA_BITE || self.d_act == DA_DRAIN)
		return;
	if (cur < 0 || best > cur * 1.25)
	{
		if (who != self.d_victim)
		{
			self.d_victim = who;
			Drac_State();
		}
	}
};

// ---- what outlives a move: balls, the ring, the marks
void(float k) Drac_FanFire =
{
	float i, yaw;
	vector from = self.d_act_org + '0 0 44', to;
	dr_fan_org = self.d_act_org;
	dr_fan_yaw = self.d_act_yaw;
	dr_fan_t[k] = self.d_act_t0 + DRAC_FAN_FIRST + DRAC_FAN_EVERY * k;
	dr_fan_d[k] = 0;
	for (i = 0; i < Drac_FanBalls(k); i++)
	{
		yaw = Drac_FanYaw(dr_fan_yaw, k, i);
		to = from + Drac_Dir(yaw) * DRAC_BALL_REACH;
		traceline(from, to, MOVE_NOMONSTERS, self);
		dr_ball_len[k * 7 + i] = trace_fraction * DRAC_BALL_REACH;
	}
};
// How far beside the lane of ball i of fan k p stands. -1 = not at this distance along it
float(entity p, float yaw, float from, float to) Drac_Lane =
{
	vector dir = Drac_Dir(yaw), d = p.origin - dr_fan_org;
	float along;
	d_z = 0;
	along = d * dir;
	if (along < from || along > to)
		return -1;
	return vlen(d - dir * along);
};
void() Drac_Fans =
{
	float k, i, d0, d1, side, yaw;
	entity p;
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		if (!p.d_fan_t || time < p.d_fan_t)
			continue;
		p.d_fan |= Drac_Bit(p.d_fan_k); // one ball of a fan is enough
		side = Drac_Lane(p, p.d_fan_yaw, 0, 2000);
		d0 = p.d_fan_t - DRAC_GRACE;
		p.d_fan_t = 0;
		if (side < 0 || side > DRAC_BALL_LANE || p.godmode_finished > d0)
			continue;
		Drac_Hurt(self, p, DRAC_BALL_MUL, dr_fan_org, 160, 120, FALSE);
		if (p.health > 0)
			Fireball_Ignite(p, self);
	}
	for (k = 0; k < 3; k++)
	{
		if (!dr_fan_t[k])
			continue;
		d0 = dr_fan_d[k];
		d1 = (time - dr_fan_t[k]) * DRAC_BALL_SPEED;
		dr_fan_d[k] = d1;
		if (d1 > DRAC_BALL_REACH + 200)
		{
			dr_fan_t[k] = 0;
			continue;
		}
		for (p = world; (p = Drac_NextAlive(p)); )
		{
			if (p.d_fan_t || (p.d_fan & Drac_Bit(k)))
				continue;
			if (Drac_FeetUp(p) > 78 || p.godmode_finished > time)
				continue;
			for (i = 0; i < Drac_FanBalls(k); i++)
			{
				yaw = Drac_FanYaw(dr_fan_yaw, k, i);
				side = Drac_Lane(p, yaw, max(0, d0 - 20), min(d1 + 20, dr_ball_len[k * 7 + i] + 8));
				if (side < 0 || side > DRAC_BALL_LANE)
					continue;
				p.d_fan_t = time + DRAC_GRACE;
				p.d_fan_yaw = yaw;
				p.d_fan_k = k;
				break;
			}
		}
	}
};
void() Drac_Wave =
{
	entity p;
	float r, d;
	if (!dr_wave_t0)
		return;
	r = 175 + (time - dr_wave_t0) * DRAC_WAVE_SPEED;
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		if (p.d_wave_t && time >= p.d_wave_t)
		{
			p.d_wave_t = 0;
			if ((p.flags & FL_ONGROUND) && p.godmode_finished <= time - DRAC_GRACE)
				Drac_Hurt(self, p, DRAC_WAVE_MUL, dr_wave_org, 200, 220, FALSE);
			continue;
		}
		if (p.d_wave == dr_wave_id)
			continue;
		d = Drac_Flat(p.origin - dr_wave_org);
		if (d > r + 8 || d < r - DRAC_WAVE_SPEED * 0.11 - 14 || d < 175)
			continue;
		p.d_wave = dr_wave_id; // it passes a player once
		if (p.flags & FL_ONGROUND)
			p.d_wave_t = time + DRAC_GRACE * 0.6;
	}
	if (r > DRAC_WAVE_MAX + 200)
		dr_wave_t0 = 0;
};
void() Drac_ClearMarks =
{
	dr_mark[0] = dr_mark[1] = dr_mark[2] = world;
	dr_marks = 0;
	dr_mark_t0 = 0;
	dr_mark_step = 0;
	self.SendFlags |= DF_MARK;
};
void() Drac_SetMarks =
{
	entity p;
	float k, n, tries;
	Drac_ClearMarks();
	n = min(Drac_Marks(dr_n), max(1, dr_alive - 1));
	tries = 0;
	while (dr_marks < n && tries < 40)
	{
		tries++;
		p = Drac_AnyAlive((dr_n > 2) ? self.d_victim : world); // not the one who holds him, as long as there are others
		if (!p)
			break;
		if (p == dr_mark[0] || p == dr_mark[1] || p == dr_mark[2])
			continue;
		dr_mark[dr_marks] = p;
		dr_marks++;
	}
	if (!dr_marks)
		return;
	dr_mark_t0 = time;
	for (k = 0; k < dr_marks; k++)
		EventLog(dr_mark[k], "^1You carry the Mark of Blood: away from the others!");
};
void() Drac_MarkFrame =
{
	entity p, m;
	float k, in;
	if (!dr_mark_t0)
		return;
	if (!dr_mark_step)
	{
		if (time - dr_mark_t0 < DRAC_MARK_TIME)
			return;
		dr_mark_step = 1;
		dr_blow++;
		self.d_blow_t = time;
		for (k = 0; k < dr_marks; k++)
		{
			if (!Drac_Alive(dr_mark[k]))
				dr_mark[k] = world;
			dr_mark_org[k] = dr_mark[k].origin;
		}
		dr_mark_t0 = time - DRAC_MARK_TIME; // for the second half below
		return;
	}
	if (time - dr_mark_t0 < DRAC_MARK_TIME + DRAC_GRACE)
		return;
	for (k = 0; k < dr_marks; k++)
	{
		m = dr_mark[k];
		if (!m)
			continue;
		for (p = world; (p = Drac_NextAlive(p)); )
		{
			if (p == m)
			{
				Drac_Hurt(self, p, DRAC_MARK_SELF, p.origin, 0, 0, TRUE);
				continue;
			}
			// near it both when it burst and now
			in = Drac_Flat(p.origin - dr_mark_org[k]) <= DRAC_MARK_R;
			if (!in || p.godmode_finished > time - DRAC_GRACE)
				continue;
			if (Drac_Flat(p.origin - p.velocity * DRAC_GRACE - dr_mark_org[k]) > DRAC_MARK_R)
				continue; // only just walked in
			Drac_Hurt(self, p, DRAC_MARK_MUL, dr_mark_org[k], 260, 200, TRUE);
		}
	}
	Drac_ClearMarks();
};

// ---- the moves
void(float act) Drac_Do = // d_aim and d_target first
{
	Drac_Act(act);
	self.d_act = act;
	self.d_act_t0 = time;
	self.d_act_yaw = self.angles_y;
	self.d_act_org = self.origin;
	self.d_act_hit = 0;
	self.d_step = 0;
	self.SendFlags |= DF_ACT;
};
void(float act, float secs) Drac_DoFor = // the same, its blow after so many seconds
{
	Drac_Do(act);
	self.d_act_hit = secs;
};
void(float hide) Drac_Hide =
{
	self.d_hidden = hide;
	self.SendFlags |= DF_STATE;
};
float() Drac_Immune =
{
	if (self.d_mode != DM_FIGHT)
		return (self.d_mode != DM_THRONE && self.d_mode != DM_TALK && !(self.d_mode == DM_KNEEL && time - self.d_mode_t0 > 3));
	if (self.d_hidden)
		return TRUE;
	switch (self.d_act)
	{
	case DA_RISE:
	case DA_TRANSFORM:
	case DA_COLLAPSE:
	case DA_ECLIPSE:
	case DA_ASCEND:
	case DA_SHADOW:
	case DA_GONE:
		return TRUE;
	}
	return FALSE;
};
void() Drac_Guard = // DAMAGE_NO: blows ring off him like off a wall
{
	float no = Drac_Immune();
	self.takedamage = no ? DAMAGE_NO : DAMAGE_AIM;
	self.radius_candamage = !no;
	if (no)
		self.onfire_finished = 0;
};
void(float form) Drac_SetForm =
{
	self.d_form = form;
	setsize(self, [form ? -66 : -16, form ? -66 : -16, 0], [form ? 66 : 16, form ? 66 : 16, Drac_Tall(form)]);
	self.view_ofs = [0, 0, Drac_Tall(form) * 0.7];
	self.displayname = form ? "Dracula, the Beast" : "Count Dracula";
	self.SendFlags |= DF_STATE;
};
entity() Drac_Farthest =
{
	entity p, who = world;
	float d, best = -1;
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		d = Drac_Flat(p.origin - self.origin);
		if (d > best)
		{
			best = d;
			who = p;
		}
	}
	return who;
};
float(entity who) Drac_Blink =
{
	if (!who)
		return FALSE;
	Drac_Halt();
	self.d_target = who;
	self.d_aim = '0 0 0';
	Drac_Do(DA_MISTOUT);
	return TRUE;
};
void(vector to) Drac_LeapTo =
{
	float d;
	to = Drac_Free(to, 1);
	d = max(1, vlen(to - self.origin));
	Drac_TurnTo(to, 3600);
	Drac_Go(to, d / 1.0, time + 0.3, 170);
	self.d_aim = to;
	Drac_Do(DA_LEAP);
};
// The middle first, then the move
float(float act) Drac_FromMiddle =
{
	if (Drac_Flat(self.origin - dr_org) < 50)
		return FALSE;
	Drac_LeapTo(dr_org);
	self.d_queue = act;
	return TRUE;
};
void() Drac_StartBreath =
{
	entity v = self.d_victim;
	Drac_Halt();
	if (v)
		Drac_TurnTo(v.origin, 3600);
	self.d_act_n = (random() < 0.5);
	Drac_Do(DA_BREATH);
};
entity() Drac_BiteWho = // the nearest one without a raised shield
{
	entity p, who = world;
	float d, best = DRAC_BITE_REACH;
	if (dr_alive < 2)
		return world; // nobody there to help
	for (p = world; (p = Drac_NextAlive(p)); )
	{
		if (p.blocking)
			continue;
		d = Drac_Flat(p.origin - self.origin);
		if (d >= best)
			continue;
		traceline(self.origin + '0 0 40', p.origin + '0 0 40', MOVE_NOMONSTERS, self);
		if (trace_fraction < 1)
			continue;
		best = d;
		who = p;
	}
	return who;
};
// Where Quazzon will plant the hammer: no pools, no pillar, not far from him
vector(entity q) Drac_DomeSpot =
{
	float k, s, best = 999999;
	vector v, spot = dr_org;
	for (k = 0; k < 12; k++)
	{
		v = Drac_World(cos(k * M_PI / 6) * ((k % 2) ? 290 : 190), sin(k * M_PI / 6) * ((k % 2) ? 250 : 170));
		s = Drac_Flat(v - q.origin) * 0.4 + Drac_PoolsAt(v, 330) * 900 + random() * 200;
		if (Drac_PillarAt(v, dr_pillar + 130) >= 0)
			s += 700;
		if (s < best)
		{
			best = s;
			spot = v;
		}
	}
	return Drac_Free(spot, 0);
};

// ---- Quazzon (his .d_mode: QS_*)

void(float act) Quaz_Do =
{
	entity oself = self;
	self = dr_quaz;
	Drac_Do(act);
	self = oself;
};
void(float mode) Quaz_Mode =
{
	// Player_FindNPCUse looks for "npc": only while there is something to do with him
	dr_quaz.classname = (mode == QS_DOWN) ? "npc" : "quazzon";
	dr_quaz.d_mode = mode;
	dr_quaz.d_mode_t0 = time;
	dr_quaz.SendFlags |= DF_STATE;
};
// The Eclipse begins: he runs, or stays where he kneels
void() Quaz_ToTheRescue =
{
	entity oself = self;
	dr_dome_r = Drac_DomeR(dr_eclipses);
	dr_dome_on = FALSE;
	if (dr_quaz.d_mode == QS_DOWN || dr_quaz.d_mode == QS_UP)
	{
		dr_dome_org = dr_quaz.origin;
		return;
	}
	if (dr_quaz.d_mode == QS_AWAY) // the first time: from the door towards the middle
	{
		vector v = Drac_Local(Drac_DoorPos());
		dr_dome_org = Drac_Free(Drac_World(v_x * 0.42, v_y * 0.42), 0);
		return;
	}
	dr_dome_org = Drac_DomeSpot(dr_quaz);
	Quaz_Mode(QS_RUN);
	self = dr_quaz;
	self.d_act = DA_NONE;
	self.SendFlags |= DF_ACT;
	self.d_walk_next = 0;
	self = oself;
};
void() Quaz_BurstIn =
{
	entity oself = self;
	vector v;
	Drac_DoorBlown();
	self = dr_quaz;
	if (dr_have_quaz)
		v = dr_quaz_spot;
	else
		v = Drac_DoorPos();
	v_z = dr_org_z;
	Drac_Place(v);
	self.angles = [0, Drac_YawOf(dr_dome_org - v), 0];
	self.d_face = self.angles_y;
	self.d_hidden = FALSE;
	self.d_look = 0;
	self.d_vial_t = time + 14;
	self.d_smash_t = time + 10;
	self.d_act = DA_NONE;
	self.SendFlags = DF_ALL;
	Quaz_Mode(QS_RUN);
	Drac_Go(dr_dome_org, max(300, Drac_Flat(dr_dome_org - v) / 2.2), time + 0.15, 0);
	Drac_Say(self, QL_DOOR);
	self.nextthink = time + 0.1;
	self = oself;
};
void() Quaz_Use = // th_use, self.user: a hand up
{
	entity p = self.user;
	self.think = Quaz_Think; // Player_Use took it
	self.nextthink = time + 0.05;
	if (self.d_mode == QS_DOWN)
	{
		if (vlen(p.origin - self.origin) > 120 || p.health <= 0)
			return;
		Quaz_Mode(QS_UP);
		Drac_Do(QA_UP);
		Drac_Say(self, QL_UP + floor(random() * 2.99));
		p.d_threat += 100;
	}
};
void() Quaz_Dome = // the hammer is in the floor
{
	dr_dome_on = TRUE;
	dr_dome_org = self.origin;
	Drac_Do(QA_HOLD);
	self.d_act_n = dr_dome_r;
};
void() Quaz_Think =
{
	entity e, best = world;
	float d, b, t = time - self.d_act_t0;

	self.nextthink = time + 0.1;
	if (self.d_mode == QS_AWAY)
	{
		self.nextthink = time + 0.5;
		return;
	}
	Drac_Track();
	if (self.d_mode == QS_RUN)
	{
		d = Drac_Flat(dr_dome_org - self.origin);
		if (d > 14 && time - self.d_mode_t0 < 4.5) // he always gets there in time, or plants it where he is
		{
			if (self.d_speed && Drac_Flat(self.d_to - dr_dome_org) < 10)
				return; // on his way
			Drac_WalkTo(dr_dome_org, 0, 330);
			Drac_TurnTo(self.d_to, 900);
			return;
		}
		Drac_Halt();
		dr_dome_org = self.origin;
		Quaz_Mode(QS_PLANT);
		Drac_Do(QA_PLANT);
		self.d_act_n = dr_dome_r;
		Drac_Say(self, (dr_eclipses > 1) ? QL_DOME + 1 + (dr_eclipses % 2) : QL_DOME);
		return;
	}
	if (self.d_mode == QS_PLANT)
	{
		if (self.d_act == QA_PLANT)
		{
			if (t >= 0.6)
				Quaz_Dome();
			return;
		}
		if (dr_eclipse_on)
			return;
		// it is over, and it has cost him
		dr_dome_on = FALSE;
		Quaz_Mode(QS_DOWN);
		Drac_Do(QA_DOWN);
		Drac_Say(self, QL_DOWN);
		self.d_vial_t = time + 9; // calls again then
		return;
	}
	if (self.d_mode == QS_DOWN)
	{
		if (time > self.d_vial_t)
		{
			self.d_vial_t = time + 9;
			Drac_Say(self, QL_DOWN2);
		}
		return;
	}
	if (self.d_mode == QS_UP)
	{
		if (t < 1)
			return;
		if (dr_eclipse_on) // just in time: here and now
		{
			dr_dome_org = self.origin;
			Quaz_Mode(QS_PLANT);
			Drac_Do(QA_PLANT);
			self.d_act_n = dr_dome_r;
			return;
		}
		Quaz_Mode(QS_FIGHT);
		self.d_vial_t = time + 1.5;
		self.d_smash_t = time;
		Drac_Do(DA_NONE);
		return;
	}
	if (self.d_mode == QS_AFTER) // to the window, a look outside, and the map's own Quazzon stands there
	{
		if (self.d_step)
		{
			if (time < self.d_vial_t)
				return;
			Drac_AllDue();
			Quaz_Away();
			return;
		}
		d = Drac_Flat(dr_window - self.origin);
		if (d < 3 || time - self.d_mode_t0 > 6.2)
		{
			Drac_Place(dr_window);
			Drac_Look(dr_window_yaw);
			self.SendFlags |= DF_MOVE;
			self.d_step = 1;
			self.d_vial_t = time + 0.8;
		}
		else if (d > 90)
			Drac_WalkTo(dr_window, 0, self.d_smash_t);
		else if (self.d_to != dr_window)
			Drac_Go(dr_window, self.d_smash_t, time, 0);
		return;
	}
	if (self.d_mode != QS_FIGHT)
	{
		if (self.d_act)
			return;
		if (self.d_mode == QS_WATCH)
		{
			Drac_WalkTo(dr_boss.origin, 130, 200);
			Drac_TurnTo(dr_boss.origin, 200);
		}
		return;
	}

	// fights along
	if (self.d_act == QA_THROW)
	{
		if (!self.d_step && t >= 0.6 + DRAC_VIAL_FLY)
		{
			self.d_step = 1;
			for (e = world; (e = find(e, classname, "dracpool")); )
				if (Drac_Flat(e.origin - self.d_aim) < 130)
					DracPool_Burn(e);
		}
		if (t < 1.4)
			return;
		Drac_Do(DA_NONE);
	}
	if (self.d_act == QA_SMASH)
	{
		if (!self.d_step && t >= 0.6)
		{
			self.d_step = 1;
			if (Drac_Flat(dr_boss.origin - self.origin) < 150 && dr_boss.takedamage)
				DoDamage(dr_boss, self, 95, TRUE);
		}
		if (t < 1.5)
			return;
		Drac_Do(DA_NONE);
	}
	if (time >= self.d_vial_t)
	{
		b = 900;
		for (e = world; (e = find(e, classname, "dracpool")); )
		{
			if (!DracPool_Bad(e))
				continue;
			d = Drac_Flat(e.origin - self.origin);
			if (d < b)
			{
				b = d;
				best = e;
			}
		}
		if (best)
		{
			self.d_vial_t = time + 4.5;
			Drac_Halt();
			Drac_TurnTo(best.origin, 3600);
			self.d_aim = best.origin;
			Drac_Do(QA_THROW);
			if (random() < 0.4)
				Drac_Say(self, QL_VIAL + floor(random() * 1.99));
			return;
		}
	}
	if (dr_boss.d_hidden)
	{
		Drac_Halt();
		return;
	}
	Drac_TurnTo(dr_boss.origin, 260);
	if (Drac_Flat(dr_boss.origin - self.origin) < 105)
	{
		Drac_Halt();
		if (time >= self.d_smash_t)
		{
			self.d_smash_t = time + 2.4;
			Drac_Do(QA_SMASH);
		}
		return;
	}
	Drac_WalkTo(dr_boss.origin, 84, 230);
};
void() Quaz_ToTheWindow =
{
	entity e, oself = self;
	dr_window = Drac_World(90 - DRAC_HX, 170); // beside the throne
	dr_window_yaw = dr_yaw + 180;
	e = find(world, classname, "info_dracula_window");
	if (e)
	{
		dr_window = [e.origin_x, e.origin_y, dr_org_z];
		dr_window_yaw = e.angles_y;
	}
	for (e = world; (e = find(e, model, "models/quazzon_out_m.glb")); )
	{
		if (e.classname != "npc" || !Drac_Inside(e.origin, -160))
			continue;
		dr_window = e.origin;
		dr_window_yaw = e.angles_y;
	}
	Drac_Say(dr_quaz, QL_GO);
	Quaz_Do(DA_NONE);
	Quaz_Mode(QS_AFTER);
	self = dr_quaz;
	self.d_walk_next = 0;
	self.d_smash_t = bound(110, Drac_Flat(dr_window - self.origin) / 4.4, 330); // a walk, unless it is far
	self.nextthink = time + 0.05;
	self = oself;
};
void() Quaz_Away =
{
	dr_quaz.d_hidden = TRUE;
	dr_quaz.d_look = 0;
	dr_quaz.d_act = DA_NONE;
	dr_quaz.SendFlags |= DF_ACT;
	Quaz_Mode(QS_AWAY);
};

// ---- Dracula: beginning a move from the list
void() Drac_StartEclipse =
{
	float cast = dr_eclipses ? DRAC_ECLIPSE_CAST : DRAC_ECLIPSE_FIRST;
	vector up = dr_org + '0 0 120';
	Quaz_ToTheRescue();
	dr_eclipse_on = TRUE;
	dr_eclipse_t = time + DRAC_ECLIPSE_EVERY;
	Drac_Go(up, max(60, vlen(up - self.origin) / 1.6), time + 0.1, 0);
	self.d_aim = dr_dome_org;
	self.d_act_n = dr_dome_r;
	Drac_DoFor(DA_ECLIPSE, cast);
	Drac_Say(self, DL_ECLIPSE + (dr_eclipses % 3));
	dr_eclipses++;
	dr_told = FALSE;
};
// TRUE when it has begun, FALSE when it makes no sense now
float(float act) Drac_Begin =
{
	entity p, v = self.d_victim;

	if (act == DA_MISTOUT)
	{
		if (Drac_Blink(Drac_Farthest()))
		{
			if (random() < 0.5)
				Drac_Say(self, DL_BLINK);
			return TRUE;
		}
		return FALSE;
	}
	if (act == DA_HELLFIRE)
	{
		Drac_Halt();
		if (v)
			Drac_TurnTo(v.origin, 3600);
		for (p = world; (p = Drac_NextAlive(p)); )
			p.d_fan = p.d_fan_t = 0;
		dr_fan_t[0] = dr_fan_t[1] = dr_fan_t[2] = 0;
		Drac_Do(DA_HELLFIRE);
		if (random() < 0.6)
			Drac_Say(self, DL_FIRE);
		return TRUE;
	}
	if (act == DA_BATSTORM)
	{
		Drac_Halt();
		Drac_Do(DA_BATSTORM);
		if (random() < 0.6)
			Drac_Say(self, DL_BATS);
		return TRUE;
	}
	if (act == DA_MARK)
	{
		if (dr_mark_t0 || dr_alive < 2)
			return FALSE;
		Drac_Halt();
		Drac_Do(DA_MARK);
		Drac_Say(self, DL_MARK + floor(random() * 2.99));
		return TRUE;
	}
	if (act == DA_POOLS)
	{
		Drac_Halt();
		Drac_Do(DA_POOLS);
		if (random() < 0.6)
			Drac_Say(self, DL_POOLS);
		return TRUE;
	}
	if (act == DA_CALL)
	{
		if (Drac_CountAdds() > 3)
			return FALSE;
		Drac_Halt();
		Drac_Do(DA_CALL);
		Drac_Say(self, DL_COURT);
		return TRUE;
	}
	if (act == DA_BITE)
	{
		p = Drac_BiteWho();
		if (!p)
			return FALSE;
		Drac_Halt();
		self.d_target = p;
		Drac_TurnTo(p.origin, 3600);
		Drac_Do(DA_BITE);
		if (random() < 0.5)
			Drac_Say(self, DL_BITE);
		return TRUE;
	}
	if (act == DA_SLAM || act == DA_STOMP || act == DA_ROAR)
	{
		Drac_Halt();
		if (v)
			Drac_TurnTo(v.origin, 3600);
		Drac_Do(act);
		return TRUE;
	}
	if (act == DA_GUST)
	{
		if (Drac_FromMiddle(DA_GUST))
			return TRUE;
		Drac_Halt();
		Drac_Do(DA_GUST);
		return TRUE;
	}
	if (act == DA_BREATH)
	{
		if (Drac_FromMiddle(DA_BREATH))
			return TRUE;
		Drac_StartBreath();
		return TRUE;
	}
	if (act == DA_ASCEND)
	{
		p = Drac_AnyAlive(dr_last_dive);
		if (!p)
			return FALSE;
		dr_last_dive = p;
		self.d_target = p;
		Drac_Go(self.origin + [0, 0, DRAC_AIR], DRAC_AIR / 0.9, time + 0.3, 0);
		Drac_Do(DA_ASCEND);
		return TRUE;
	}
	if (act == DA_ECLIPSE)
	{
		Drac_StartEclipse();
		return TRUE;
	}
	if (act)
	{
		Drac_Halt();
		Drac_Do(act);
		return TRUE;
	}
	return FALSE;
};

// The order of his moves. Always the same: that is what a group learns. dr_wait: seconds of plain blows before it
float dr_wait;
float(float phase, float i) Drac_Script =
{
	if (phase == 1)
	{
		switch (i % 7)
		{
		case 0: dr_wait = i ? 7 : 9; return DA_MISTOUT;
		case 1: dr_wait = 6; return DA_MARK;
		case 2: dr_wait = 8; return DA_HELLFIRE;
		case 3: dr_wait = 5; return DA_POOLS;
		case 4: dr_wait = 7; return DA_BITE;
		case 5: dr_wait = 6; return DA_CALL;
		}
		dr_wait = 9;
		return DA_BATSTORM;
	}
	if (phase == 2)
	{
		switch (i % 8)
		{
		case 0: dr_wait = 5; return DA_SLAM;
		case 1: dr_wait = 4; return DA_GUST;
		case 2: dr_wait = 5; return DA_BREATH;
		case 3: dr_wait = 5; return DA_ASCEND;
		case 4: dr_wait = 5; return DA_ROAR;
		case 5: dr_wait = 4; return DA_STOMP;
		case 6: dr_wait = 4; return DA_SLAM;
		}
		dr_wait = 5;
		return DA_ASCEND;
	}
	switch (i % 6)
	{
	case 0: dr_wait = 5; return DA_MISTOUT;
	case 1: dr_wait = 4; return DA_HELLFIRE;
	case 2: dr_wait = 4; return DA_MARK;
	case 3: dr_wait = 7; return DA_POOLS;
	case 4: dr_wait = 5; return DA_BATSTORM;
	}
	dr_wait = 5;
	return DA_BITE;
};
void() Drac_ScriptNext =
{
	Drac_Script(self.d_phase, self.d_script);
	self.d_script_t = time + dr_wait;
};
float(float act) Drac_Takes = // seconds, with everything it leaves behind
{
	if (act == DA_MARK)
		return DRAC_MARK_TIME + 2;
	if (act == DA_MISTOUT)
		return 4.8;
	if (act == DA_BITE)
		return 6.5;
	if (act == DA_HELLFIRE)
		return 7;
	Drac_Act(act);
	return da_len;
};

// He is free: what now?
void() Drac_Choose =
{
	entity v = self.d_victim;
	float d, act, walk, reach;

	if (self.d_queue)
	{
		act = self.d_queue;
		self.d_queue = 0;
		if (Drac_Begin(act))
			return;
	}
	if (!v)
	{
		Drac_Halt();
		return;
	}
	if (autocvar_tremor_dracula_only > 0)
	{
		if (time >= self.d_script_t)
		{
			self.d_script_t = time + 3;
			if (Drac_Begin(autocvar_tremor_dracula_only))
				return;
		}
	}
	else
	{
		if (self.d_phase == 3 && time >= dr_eclipse_t && !dr_mark_t0)
		{
			Drac_Begin(DA_ECLIPSE);
			self.d_scripted = TRUE;
			return;
		}
		if (time >= self.d_script_t)
		{
			act = Drac_Script(self.d_phase, self.d_script);
			// nothing that would still be going on when the Eclipse comes
			if (self.d_phase != 3 || time + Drac_Takes(act) < dr_eclipse_t + 1.5)
			{
				self.d_script++;
				if (Drac_Begin(act))
				{
					self.d_scripted = TRUE;
					return;
				}
				self.d_script_t = time + 1; // made no sense: the one after it
			}
		}
	}

	d = Drac_Flat(v.origin - self.origin);
	walk = self.d_form ? DRAC_WALK_BEAST : (self.d_phase == 3) ? DRAC_WALK_LAST : DRAC_WALK;
	reach = self.d_form ? 235 : 118;
	Drac_TurnTo(v.origin, self.d_form ? 170 : 300);

	// runs from him all the time, or stands where he can't get: he comes another way
	if (d < reach + 30)
		dr_reach_t = time;
	if (d < 430)
		dr_far_t = 0;
	else if (!dr_far_t)
		dr_far_t = time;
	if ((dr_far_t && time - dr_far_t > 3.5) || time - dr_reach_t > 6)
	{
		dr_far_t = 0;
		dr_reach_t = time;
		if (self.d_form)
			Drac_LeapTo(v.origin - normalize(v.origin - self.origin) * 170);
		else
			Drac_Blink(v);
		return;
	}
	if (d <= reach && time >= self.d_next && fabs(angle_diff(self.angles_y, Drac_YawOf(v.origin - self.origin))) < 40)
	{
		self.d_melee++;
		if (self.d_form)
			Drac_Do(DA_SWEEP);
		else
			Drac_Do((self.d_melee % 3) ? DA_CLAW : DA_COMBO);
		return;
	}
	Drac_WalkTo(v.origin, self.d_form ? 130 : 62, walk);
};

// A move is over
void() Drac_OverDo =
{
	float act = self.d_act, k;

	self.d_act = DA_NONE;
	self.SendFlags |= DF_ACT;
	self.d_next = time + (self.d_form ? 0.9 : 0.8) * ((self.d_phase == 3) ? 0.8 : 1);
	if (act == DA_RISE)
	{
		Drac_StartFight();
		return;
	}
	if (act == DA_MISTOUT)
	{
		Drac_Hide(TRUE);
		self.d_aim = '0 0 0';
		Drac_Do(DA_GONE);
		return;
	}
	if (act == DA_GONE)
	{
		if (self.d_aim == '0 0 0')
			self.d_aim = Drac_Free(dr_org, 0);
		Drac_Place(self.d_aim);
		if (self.d_target)
		{
			Drac_TurnTo(self.d_target.origin, 3600);
			self.d_act_yaw = self.angles_y;
		}
		Drac_Hide(FALSE);
		Drac_Do(DA_MISTIN);
		return;
	}
	if (act == DA_MISTIN)
	{
		if (self.d_queue) // came to the middle for something else
			return;
		if (Drac_Alive(self.d_target))
			Drac_Do(DA_AMBUSH);
		return;
	}
	if (act == DA_ASCEND)
	{
		Drac_Hide(TRUE);
		Drac_Do(DA_SHADOW);
		return;
	}
	if (act == DA_FALL && dr_crash)
	{
		dr_crash = FALSE;
		Drac_Do(DA_HEART);
		return;
	}
	if (act == DA_ECLIPSE)
	{
		dr_eclipse_on = FALSE;
		Drac_Go(Drac_Free(dr_org, 0), 220, time, 0);
		return;
	}
	if (act == DA_TRANSFORM)
	{
		dr_wallfire = TRUE;
		Drac_State();
		return;
	}
	if (act == DA_COLLAPSE)
	{
		self.d_phase = 3;
		Drac_SetForm(0);
		Drac_Place(Drac_Free(dr_org, 0));
		self.d_script = 0;
		dr_eclipses = 0;
		dr_eclipse_t = 0;
		Drac_Do(DA_MISTIN);
		self.d_queue = DA_ECLIPSE;
		return;
	}
	if (act == DA_ROAR) // one goes out, in the same order every time, the last one stays
	{
		for (k = 0; k < DRAC_BRAZIERS - 1; k++)
		{
			if (!(self.d_fires & Drac_Bit(k)))
				continue;
			self.d_fires -= Drac_Bit(k);
			Drac_State();
			break;
		}
	}
};
void() Drac_Over =
{
	Drac_OverDo();
	dr_reach_t = time;
	if (self.d_act || self.d_queue || !self.d_scripted)
		return; // there is more to come
	self.d_scripted = FALSE;
	Drac_ScriptNext();
};

// What happens at the moment of a blow, besides hurting whoever is in the shape. TRUE: another move has begun
float(float act, float k) Drac_Moment =
{
	entity p, v = self.d_target;
	float n, d, i;
	vector o;

	if (act == DA_HELLFIRE)
		Drac_FanFire(k);
	else if (act == DA_STOMP)
	{
		dr_wave_id++;
		dr_wave_t0 = time;
		dr_wave_org = self.origin;
	}
	else if (act == DA_MARK)
	{
		Drac_SetMarks();
		self.SendFlags |= DF_MARK;
	}
	else if (act == DA_POOLS)
	{
		// under one in two, somebody different each
		n = bound(2, ceil(dr_alive * 0.5), 5);
		i = dr_alive;
		for (p = world; (p = Drac_NextAlive(p)); )
		{
			if (random() * i < n)
			{
				DracPool_Make(Drac_Clamp(p.origin, 20));
				n--;
			}
			i--;
			if (n <= 0)
				break;
		}
	}
	else if (act == DA_CALL)
		Drac_CallCourt();
	else if (act == DA_GUST)
	{
		for (p = world; (p = Drac_NextAlive(p)); )
		{
			if (p.godmode_finished > time)
				continue;
			traceline(self.origin + '0 0 70', p.origin + '0 0 30', MOVE_NOMONSTERS, self);
			if (trace_fraction < 1)
				continue; // in the lee of a pillar
			o = p.origin - self.origin;
			o_z = 0;
			if (vlen(o) < 1)
				o = '1 0 0';
			d = 1;
			if (p.blocking)
			{
				if (Drac_Faces(p, self.origin))
					d = 0.6;
			}
			p.flags &= ~FL_ONGROUND;
			p.velocity = normalize(o) * (DRAC_GUST_OUT * d);
			p.velocity_z = DRAC_GUST_UP * d;
		}
	}
	else if (act == DA_TRANSFORM)
	{
		Drac_SetForm(1);
		self.d_fires = 15;
		Drac_State();
	}
	else if (act == DA_FALL)
	{
		Drac_Hide(FALSE);
		k = Drac_PillarAt(self.d_aim, DRAC_DIVE_PILLAR);
		if (k >= 0)
		{
			if (!(self.d_pillars & Drac_Bit(k)))
			{
				self.d_pillars |= Drac_Bit(k);
				dr_crash = TRUE;
				Drac_State();
				Drac_TellAll("^2The pillar cracks, and his heart lies open!");
			}
		}
	}
	else if (act == DA_BITE)
	{
		// is the one he sprang at still there, and without a shield towards him?
		if (Drac_Alive(v))
		{
			d = Drac_Flat(v.origin - self.origin);
			if (d > 105 || v.godmode_finished > time || fabs(Drac_FeetUp(v)) > 90)
				v = world;
			else if (v.blocking)
			{
				if (Drac_Faces(v, self.origin))
					v = world;
			}
		}
		else
			v = world;
		self.d_target = v;
	}
	return FALSE;
};

void() Drac_FreeVictim =
{
	entity v = self.d_target;
	if (self.d_act != DA_DRAIN || !Drac_Member(v))
		return;
	v.stagger_finished = time;
	v.melee_finished = time;
	v.lockview_finished = time;
	if (v.health > 0)
		v.anistate = ANISTATE_NONE;
};

// The running move. FALSE when there is none
float() Drac_Acting =
{
	float act = self.d_act, t, n, k, len, hit, in, yaw, live, part;
	entity p, v;
	vector d;

	if (!act)
		return FALSE;
	Drac_Act(act);
	n = da_n;
	len = da_len;
	live = da_live;
	t = time - self.d_act_t0;
	if (self.d_act_hit) // the Eclipse: as long as it was announced
		len = self.d_act_hit + 1.4;

	// blows
	k = floor(self.d_step / 2);
	if (k < n)
	{
		hit = da_t[k];
		part = da_mul[k];
		if (self.d_act_hit && !k)
		{
			hit = self.d_act_hit;
		}
		if (live && self.d_victim && t < hit - 0.12) // goes with whom he is after, until it comes down
		{
			v = (act == DA_AMBUSH) ? self.d_target : self.d_victim;
			if (v)
			{
				Drac_TurnTo(v.origin, self.d_form ? 110 : 260);
				Drac_WalkTo(v.origin, self.d_form ? 120 : 62, (act == DA_AMBUSH) ? 250 : 215);
			}
		}
		else if (live)
			Drac_Halt();
		if (act == DA_BITE && t > hit - 0.35 && self.d_step == 0 && self.d_target) // springs
		{
			v = self.d_target;
			d = v.origin - self.origin;
			d_z = 0;
			if (vlen(d) > 50 && self.d_speed != 1500)
				Drac_Go(Drac_Free(v.origin - normalize(d) * 40, 0), 1500, time, 0);
		}
		if (!(self.d_step & 1))
		{
			if (t >= hit - 0.01)
			{
				self.d_step++;
				Drac_Sample();
				Drac_Moment(act, k);
			}
			else
				self.nextthink = min(self.nextthink, self.d_act_t0 + hit); // not a tenth of a second late
		}
		else if (t >= hit + DRAC_GRACE - 0.01)
		{
			self.d_step++;
			if (act == DA_ECLIPSE)
			{
				for (p = world; (p = Drac_NextAlive(p)); )
				{
					in = (dr_dome_on && Drac_Flat(p.origin - dr_dome_org) <= dr_dome_r + 6);
					if (in || (p.flags & FL_GODMODE))
						continue;
					p.godmode_finished = 0; // nobody rolls through the night
					DoDamage(p, self, p.max_health * 5 + 2000, FALSE);
				}
			}
			else if (act == DA_BITE)
			{
				v = self.d_target;
				if (Drac_Alive(v))
				{
					in = v.blocking;
					if (in)
						in = Drac_Faces(v, self.origin);
					if (!in && v.godmode_finished <= self.d_blow_t && Drac_Flat(v.origin - self.origin) < 130)
					{
						dr_free = 0;
						Drac_Do(DA_DRAIN);
						EventLog(v, "^1He has you!");
						return TRUE;
					}
				}
			}
			else if (part > 0) // the others hurt in a way of their own, below
			{
				if (Drac_Land(part))
				{
					if (act == DA_COMBO && k == 2) // the third cut, parried
					{
						Drac_Do(DA_STUN);
						Drac_Say(self, DL_PARRY);
						return TRUE;
					}
				}
			}
		}
		else
			self.nextthink = min(self.nextthink, self.d_act_t0 + hit + DRAC_GRACE);
	}

	// what goes on for longer
	if (act == DA_ECLIPSE && dr_quaz.d_mode == QS_AWAY && t >= DRAC_QUAZ_ENTER)
		Quaz_BurstIn();
	if (act == DA_ECLIPSE && dr_eclipses == 1 && !dr_told && t >= DRAC_QUAZ_ENTER + 2.8)
	{
		dr_told = TRUE;
		Drac_Say(self, DL_DAUGHTER);
	}
	if (act == DA_GONE && t >= 0.7 && self.d_aim == '0 0 0')
	{
		v = self.d_target;
		if (!Drac_Alive(v))
			v = self.d_target = Drac_Farthest();
		if (v)
			self.d_aim = Drac_Free(v.origin - Drac_Dir(v.angles_y) * 76, 0);
		else
			self.d_aim = Drac_Free(dr_org, 0);
		self.SendFlags |= DF_ACT; // the mist gathers there
	}
	else if (act == DA_BATSTORM)
	{
		Drac_Shape(self);
		for (p = world; (p = Drac_NextAlive(p)); )
		{
			in = (t >= DRAC_BATS_FROM && t < DRAC_BATS_TO);
			if (in)
				in = (Drac_InShape(p.origin, 0) && Drac_FeetUp(p) < DRAC_HIGH + 40);
			if (Drac_Zone(p, d_zbats, in))
			{
				if (p.godmode_finished <= time)
					Drac_Hurt(self, p, DRAC_BATS_MUL, self.origin, 0, 0, TRUE);
			}
		}
	}
	else if (act == DA_BREATH)
	{
		yaw = Drac_BreathYaw(self, t);
		for (p = world; (p = Drac_NextAlive(p)); )
		{
			in = FALSE;
			if (t >= DRAC_BREATH_FROM && t < DRAC_BREATH_TO)
			{
				d = p.origin - self.origin;
				if (Drac_Flat(d) < DRAC_BREATH_REACH && fabs(angle_diff(yaw, Drac_YawOf(d))) < DRAC_BREATH_HALF)
				{
					traceline(self.origin + '0 0 110', p.origin + '0 0 30', MOVE_NOMONSTERS, self);
					in = (trace_fraction >= 1);
				}
			}
			if (Drac_Zone(p, d_zbreath, in))
			{
				if (p.godmode_finished <= time)
				{
					Drac_Hurt(self, p, DRAC_BREATH_MUL, self.origin, 60, 40, FALSE);
					if (p.health > 0)
						Fireball_Ignite(p, self);
				}
			}
		}
	}
	else if (act == DA_SHADOW)
	{
		if (!Drac_Alive(self.d_target))
		{
			self.d_target = Drac_AnyAlive(world);
			self.SendFlags |= DF_ACT;
		}
		if (t >= len && self.d_target)
		{
			v = self.d_target;
			self.d_aim = Drac_Clamp(v.origin, 60);
			d = Drac_Free(self.d_aim, 1); // lands beside the pillar, not in it
			setorigin(self, d + [0, 0, DRAC_AIR]);
			Drac_Do(DA_FALL);
			Drac_Go(d, DRAC_AIR / 0.55, time + 1.05, 0);
			return TRUE;
		}
	}
	else if (act == DA_DRAIN)
	{
		v = self.d_target;
		k = dr_free >= self.max_health * DRAC_DRAIN_FREE;
		if (!Drac_Alive(v) || t >= len || k || dr_alive < 2)
		{
			Drac_FreeVictim();
			if (Drac_Alive(v))
			{
				v.flags &= ~FL_ONGROUND;
				v.velocity = Drac_Dir(self.angles_y) * 260 + '0 0 180';
			}
			if (k)
			{
				Drac_TellAll("^2He lets go!");
				Drac_Do(DA_SHAKEN);
				return TRUE;
			}
			Drac_Over();
			return TRUE;
		}
		// held: can't move, strike, jump or roll
		v.stagger_finished = max(v.stagger_finished, time + 0.35);
		v.melee_finished = max(v.melee_finished, time + 0.35);
		v.lockview_finished = time + 0.35;
		v.velocity = [0, 0, min(0, v.velocity_z)];
		Drac_TurnTo(v.origin, 900);
		if (t >= self.d_step * 0.5)
		{
			self.d_step++;
			Drac_Bleed(self, v, DRAC_DRAIN_PART);
			self.health = min(self.max_health, self.health + self.max_health * DRAC_DRAIN_HEAL);
			self.SendFlags |= DF_HEALTH;
		}
	}

	if (t >= len)
	{
		Drac_Over();
		return (self.d_act != DA_NONE);
	}
	return TRUE;
};

// ---- the course of the fight
void() Drac_ClearRoom = // whatever is still going on ends
{
	entity p;
	Drac_FreeVictim();
	Drac_ClearMarks();
	DracPool_ClearAll();
	dr_fan_t[0] = dr_fan_t[1] = dr_fan_t[2] = 0;
	dr_wave_t0 = 0;
	dr_eclipse_on = dr_dome_on = FALSE;
	dr_wallfire = FALSE;
	dr_crash = FALSE;
	dr_far_t = 0;
	self.d_queue = 0;
	self.d_act_hit = 0;
	for (p = world; (p = find(p, classname, "player")); )
	{
		p.d_fan = p.d_fan_t = p.d_wave_t = 0;
		p.d_zbats = p.d_zbreath = p.d_zwall = p.d_zpool = 0;
	}
	Drac_State();
};
float() Drac_MayChange = // not up in the air or half mist
{
	switch (self.d_act)
	{
	case DA_GONE:
	case DA_MISTOUT:
	case DA_MISTIN:
	case DA_ASCEND:
	case DA_SHADOW:
	case DA_FALL:
	case DA_LEAP:
	case DA_ECLIPSE:
	case DA_TRANSFORM:
	case DA_COLLAPSE:
		return FALSE;
	}
	return TRUE;
};
void() Drac_Course =
{
	if (!Drac_MayChange())
		return;
	if (self.d_phase == 1 && self.health <= self.max_health * DRAC_PHASE2)
	{
		Drac_ClearRoom();
		Drac_Halt();
		self.d_phase = 2;
		self.d_script = 0;
		self.d_melee = 0;
		self.d_scripted = TRUE;
		Drac_Say(self, DL_BEAST);
		Drac_Do(DA_TRANSFORM);
		Drac_State();
	}
	else if (self.d_phase == 2 && self.health <= self.max_health * DRAC_PHASE3)
	{
		Drac_ClearRoom();
		Drac_ClearAdds(FALSE);
		Drac_Halt();
		self.d_scripted = TRUE;
		Drac_Do(DA_COLLAPSE);
	}
	else if (self.d_phase == 3 && self.health <= 1)
	{
		// the last blow is for the players
		Drac_ClearRoom();
		Drac_ClearAdds(FALSE);
		Drac_Halt();
		self.origin_z = dr_org_z;
		Drac_Place(Drac_Free(self.origin, 0));
		self.health = 1;
		self.d_mode = DM_KNEEL;
		self.d_mode_t0 = time;
		dr_enraged = FALSE;
		dr_reward_step = 0;
		Drac_Do(DA_KNEEL);
		Drac_Say(self, DL_KNEEL);
		self.SendFlags |= DF_HEALTH | DF_STATE;
		if (dr_quaz.d_mode != QS_AWAY)
		{
			if (dr_quaz.d_mode == QS_DOWN)
				Quaz_Do(QA_UP);
			else
				Quaz_Do(DA_NONE);
			Quaz_Mode(QS_WATCH);
		}
	}
};
void() Drac_Rage =
{
	entity p;
	if (time - dr_fight_t0 < DRAC_ENRAGE)
		return;
	if (!dr_enraged)
	{
		dr_enraged = TRUE;
		dr_pulse_t = time + 4;
		dr_pulses = 0;
		Drac_Say(self, DL_ENRAGE);
		Drac_State();
		Drac_TellAll("^1He has lost his patience.");
	}
	if (time < dr_pulse_t)
		return;
	dr_pulse_t = time + 2;
	dr_pulses++;
	for (p = world; (p = Drac_NextAlive(p)); )
		Drac_Bleed(self, p, 0.02 + 0.008 * dr_pulses); // times DRAC_ENRAGE_MUL
};
void() Drac_Lost = // nobody left on their feet
{
	Drac_ClearRoom();
	Drac_ClearAdds(TRUE);
	Drac_Hide(FALSE);
	self.d_mode = DM_WIPE;
	self.d_mode_t0 = time;
	dr_enraged = FALSE;
	dr_reward_step = 0;
	if (self.d_form)
		Drac_SetForm(0);
	Drac_Place(Drac_Free(self.origin, 0));
	Drac_Do(DA_LAUGH);
	Drac_Say(self, DL_WIPE + dr_tries % 3);
	Quaz_Away();
};
void() Drac_WipeThink =
{
	float t = time - self.d_mode_t0;
	if (!dr_reward_step && t > 3.2)
	{
		dr_reward_step = 1;
		Drac_Halt();
		Drac_Do(DA_MISTOUT);
	}
	else if (dr_reward_step == 1 && t > 4)
	{
		dr_reward_step = 2;
		self.health = self.max_health;
		self.d_phase = 1;
		self.d_pillars = 0;
		self.d_act = DA_NONE;
		self.SendFlags |= DF_ACT | DF_HEALTH | DF_STATE;
		self.angles = [0, dr_throne_yaw, 0];
		self.d_face = dr_throne_yaw;
		Drac_Place(dr_throne);
		self.guards = ""; // the door opens (Gate_Think)
	}
	if (t > DRAC_WIPE_TIME)
		Drac_ToThrone();
};

void() Drac_ToThrone =
{
	entity p;
	Drac_ClearRoom();
	Drac_ClearAdds(TRUE);
	Drac_SetForm(0);
	self.d_mode = DM_THRONE;
	self.d_mode_t0 = time;
	self.d_phase = 1;
	self.d_hidden = FALSE;
	self.d_pillars = 0;
	self.d_fires = 0;
	self.d_act = DA_NONE;
	self.d_victim = self.d_target = world;
	self.d_script = self.d_melee = 0;
	self.deadflag = DEAD_NO;
	self.guards = "";
	self.health = self.max_health = DRAC_HP_EACH * (DRAC_PLAYERS_MIN - DRAC_HP_LESS);
	self.guard_damage = 0;
	self.angles = [0, dr_throne_yaw, 0];
	self.d_face = dr_throne_yaw;
	Drac_Place(dr_throne);
	dr_enraged = FALSE;
	dr_healer = world;
	Quaz_Away();
	for (p = world; (p = find(p, classname, "player")); )
		if (p.d_fight == dr_serial)
			p.d_fight = 0;
	Drac_Guard();
	self.think = Drac_Think;
	self.nextthink = time + 0.25;
	self.SendFlags |= DF_ALL;
};

// Somebody is near, or has struck him where he sits
void() Drac_Wake =
{
	self.d_mode = DM_TALK;
	self.d_mode_t0 = time;
	dr_reward_step = 0;
	Drac_Say(self, dr_tries ? DL_AGAIN + (dr_tries - 1) % 4 : DL_LATE);
	Drac_State();
};
void() Drac_RiseUp =
{
	Drac_DoorShut(0.7);
	self.guards = "dracula_door";
	Drac_Say(self, dr_tries ? 0 : DL_STAND);
	self.d_mode = DM_FIGHT;
	self.d_mode_t0 = time;
	self.d_phase = 1;
	Drac_Do(DA_RISE);
	Drac_State();
};
void() Drac_StartFight = // he stands, the door is shut: whoever is inside is in it, up to DRAC_PLAYERS_MAX of level DRAC_LEVEL_MIN+
{
	entity p, best;
	float n = 0, start;

	dr_serial++;
	dr_heroes = "";
	// Enrol the highest levels first, at most DRAC_PLAYERS_MAX: the room
	// (and his health, below) is built for ten, and everybody inside used
	// to be enrolled however many there were, scaling him to 24. The rest
	// are put outside with the reason, like anybody else with no business
	// in the room. Solo and ordinary groups enrol exactly as before.
	while (n < DRAC_PLAYERS_MAX)
	{
		best = world;
		for (p = world; (p = find(p, classname, "player")); )
		{
			if (!p.loggedin || p.playtest || p.health <= 0 || p.deadflag != DEAD_NO)
				continue;
			if (p.d_fight == dr_serial || p.level < DRAC_LEVEL_MIN)
				continue;
			if (!Drac_Inside(p.origin, -30))
				continue;
			if (!best || p.level > best.level)
				best = p;
		}
		if (!best)
			break;
		p = best;
		p.d_fight = dr_serial;
		p.d_name = strcat(p.loginname, ""); // a copy: the name goes when they log out
		p.d_fell = FALSE;
		p.d_threat = p.d_dealt = p.d_healed = p.d_scale = 0;
		p.d_in = p.d_blk = p.d_fan = p.d_fan_t = p.d_wave = p.d_wave_t = 0;
		p.d_zbats = p.d_zbreath = p.d_zwall = p.d_zpool = 0;
		p.d_high_t = p.d_out_t = 0;
		n++;
	}
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin || p.playtest || p.health <= 0 || p.deadflag != DEAD_NO)
			continue;
		if (p.d_fight == dr_serial)
			continue;
		if (!Drac_Inside(p.origin, -30))
			continue;
		if (p.level < DRAC_LEVEL_MIN)
			EventLog(p, sprintf("^3The Count does not deign to fight you yet. Come back at level %g.\n", DRAC_LEVEL_MIN));
		else
			EventLog(p, sprintf("^3The throne room holds %g. You are put outside until it is over.\n", DRAC_PLAYERS_MAX));
		Drac_PutOut(p);
	}
	if (!n) // struck from outside, and nobody (who may fight him) came in
	{
		Drac_ToThrone();
		return;
	}
	dr_n = n;
	n = bound(DRAC_PLAYERS_MIN, n, DRAC_PLAYERS_MAX);
	self.max_health = ceil(DRAC_HP_EACH * (n - DRAC_HP_LESS) * max(0.01, autocvar_tremor_dracula_hp));
	self.health = self.max_health;
	n = bound(0, (n - DRAC_PLAYERS_MIN) / (DRAC_PLAYERS_MAX - DRAC_PLAYERS_MIN), 1);
	self.d_power = DRAC_POWER * (DRAC_POWER_FEW + (1 - DRAC_POWER_FEW) * n);
	dr_fight_t0 = time;
	dr_tries++;
	dr_alive = dr_n;
	dr_empty_t = 0;
	dr_enraged = FALSE;
	dr_songs = 0;
	dr_last_line = time + 10;
	dr_last_dive = world;
	dr_eclipses = 0;
	self.d_fires = 0;
	self.d_pillars = 0;
	self.d_melee = 0;
	self.d_script = 0;
	self.d_queue = 0;
	self.d_victim = self.d_target = world;
	self.d_walk_next = 0;
	self.d_next = time + 1;
	self.d_scripted = FALSE;
	dr_reach_t = time;
	dr_far_t = 0;
	Drac_ScriptNext();
	Drac_ForgetAttackers();
	self.SendFlags |= DF_ALL;
	start = floor(autocvar_tremor_dracula_start);
	if (start == 2)
		self.health = self.max_health * DRAC_PHASE2;
	else if (start >= 3)
	{
		self.d_phase = 2;
		self.health = self.max_health * DRAC_PHASE3;
	}
	Drac_Go(Drac_Free(dr_org + (dr_throne - dr_org) * 0.55, 0), 200, time, 0); // down from the throne
};

void() Drac_FightThink =
{
	entity p;
	if (self.d_act == DA_RISE)
	{
		Drac_Acting();
		return;
	}
	Drac_People();
	if (!dr_alive)
	{
		if (!dr_empty_t)
			dr_empty_t = time;
		if (time - dr_empty_t > 1.2 && self.d_mode == DM_FIGHT)
		{
			Drac_Lost();
			return;
		}
	}
	else
		dr_empty_t = 0;
	if (time > dr_combat_t) // music, slower regeneration, no logging out
	{
		dr_combat_t = time + 3;
		for (p = world; (p = Drac_NextAlive(p)); )
			Player_UpdateCombat(p);
	}
	Drac_Course();
	if (self.d_mode != DM_FIGHT)
		return;
	Drac_Rage();
	Drac_Pools();
	Drac_Fans();
	Drac_Wave();
	Drac_MarkFrame();
	if (!Drac_Acting())
		Drac_Choose();
	if (!self.d_hidden && self.d_act != DA_DRAIN && self.d_act != DA_ECLIPSE)
		Drac_Shove();
};

void() Drac_Think =
{
	entity p;
	float near, d, t;

	self.nextthink = time + 0.1;
	if (self.deadflag != DEAD_NO) // Dracula_Death has it from here
		return;
	if (!autocvar_tremor_dracula && self.d_mode != DM_FIGHT)
	{
		self.d_mode = DM_GONE;
		self.takedamage = DAMAGE_NO;
		self.radius_candamage = FALSE;
		self.SendFlags |= DF_STATE;
		self.nextthink = time + 5;
		return;
	}
	if (self.d_mode == DM_GONE)
	{
		Drac_ToThrone();
		return;
	}
	Fireball_OnFireTick(self);
	if (self.health <= 0)
		return;
	Drac_Scenery();
	Drac_Track();
	Drac_Guard();

	if (self.d_mode == DM_FIGHT)
	{
		Drac_FightThink();
		Drac_Guard();
		return;
	}
	if (self.d_mode == DM_WIPE)
	{
		Drac_WipeThink();
		return;
	}
	if (self.d_mode == DM_KNEEL)
	{
		t = time - self.d_mode_t0;
		if (dr_quaz.d_mode == QS_WATCH && dr_quaz.d_act == QA_UP && t > 1.1)
			Quaz_Do(DA_NONE);
		if (!dr_reward_step && t > 4)
		{
			dr_reward_step = 1;
			Drac_Say(dr_quaz, QL_YOURS);
		}
		else if (dr_reward_step == 1 && t > 7.5)
		{
			dr_reward_step = 2;
			Drac_Say(dr_quaz, QL_YOURS2);
		}
		else if (dr_reward_step == 2 && t > 11)
		{
			dr_reward_step = 3;
			Drac_Say(self, DL_KNEEL2);
		}
		else if (t > 14 && dr_quaz.d_act == DA_NONE && !Drac_NextAlive(world)) // they all fell with him: then he does it
			Quaz_Do(QA_SMASH);
		else if (dr_quaz.d_act == QA_SMASH && time - dr_quaz.d_act_t0 > 0.6)
			DoDamage(self, dr_quaz, 10, TRUE);
		return;
	}

	// on the throne
	near = 99999;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin || p.playtest || p.health <= 0 || p.deadflag != DEAD_NO || (p.flags & FL_NOTARGET))
			continue;
		if (!Drac_Inside(p.origin, -30))
			continue;
		d = Drac_Flat(p.origin - self.origin);
		if (d < near)
			near = d;
	}
	if (self.d_mode == DM_THRONE)
	{
		self.nextthink = time + 0.25;
		if (near < DRAC_WAKE && time - self.d_mode_t0 > 2)
			Drac_Wake();
		return;
	}
	t = time - self.d_mode_t0; // talking
	if (near > 1200)
	{
		if (t > 15)
			Drac_ToThrone(); // they have left again
		return;
	}
	if (!dr_tries && !dr_reward_step && t > 4.2)
	{
		dr_reward_step = 1;
		Drac_Say(self, DL_PLACES);
	}
	if (t > (dr_tries ? 5 : 9.5) || (near < 140 && t > 1.5))
		Drac_RiseUp();
};

// ---- the hooks of the combat code (sv_giants.qc: Giant_Near and the others hand on what has .dracula)
vector(entity g, vector p) Dracula_Near = { return Drac_Nearest(g.origin, g.d_form, p); };
float(entity g) Dracula_Soft =
{
	if (g.takedamage == DAMAGE_NO)
		return 0;
	if (g.d_mode == DM_FIGHT)
	{
		if (g.d_act == DA_HEART)
			return DRAC_HEART_MUL;
		if (g.d_act == DA_STUN || g.d_act == DA_SHAKEN)
			return 1.25;
	}
	return 1;
};
entity(vector a, vector b, float pad) Dracula_Trace =
{
	float i, n;
	vector p, q;
	entity g = dr_boss;
	if (!g.dracula) // another map
		return world;
	if (g.health <= 0 || g.d_hidden || g.d_mode == DM_GONE || g.deadflag != DEAD_NO)
		return world;
	if (vlen(g.origin - a) > 400 + vlen(b - a))
		return world;
	n = ceil(vlen(b - a) / 10);
	for (i = 0; i <= n; i++)
	{
		p = a + (b - a) * (n ? i / n : 0);
		q = Drac_Nearest(g.origin, g.d_form, p);
		if (vlen(q - p) <= pad)
		{
			giant_hit = p;
			return g;
		}
	}
	return world;
};
void() Drac_ForgetAttackers =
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
};
// Struck (DoDamage has already taken it off his health)
void(entity g, entity by, float dmg) Dracula_Struck =
{
	entity oself = self;
	float least;

	self = g;
	if (g.d_mode == DM_KNEEL)
	{
		if ((by.classname == "player" || by == dr_quaz) && time - g.d_mode_t0 > 3)
			g.health = 0; // whatever the blow was worth
		else
			g.health = 1;
		self = oself;
		return;
	}
	if (g.d_mode != DM_FIGHT)
	{
		g.health = g.max_health;
		if (g.d_mode == DM_THRONE)
			Drac_Wake();
		else if (g.d_mode == DM_TALK && time - g.d_mode_t0 > 1.5)
			Drac_RiseUp();
		self = oself;
		return;
	}
	if (by.classname == "player")
	{
		if (Drac_Member(by))
		{
			by.d_dealt += dmg;
			by.d_threat += dmg;
			dr_free += dmg;
		}
		else
			g.health = min(g.max_health, g.health + dmg); // from outside: doesn't count
	}
	least = (g.d_phase == 1) ? g.max_health * DRAC_PHASE2 : (g.d_phase == 2) ? g.max_health * DRAC_PHASE3 : 1;
	if (g.health < least)
		g.health = least;
	g.SendFlags |= DF_HEALTH;
	self = oself;
};

// ---- his end
#define DRAC_LOCKS 256
string dr_lock_name[DRAC_LOCKS];
float dr_lock_min[DRAC_LOCKS];
float dr_locks;
float() Drac_Minutes = { return floor(stof(strftime(FALSE, "%s")) / 60); };
void() Drac_LockLoad = // "minutes name" a line; what is over is left out
{
	float fh, m, sp, now = Drac_Minutes();
	string l;
	dr_locks = 0;
	fh = fopen("chr/dracula.sav", FILE_READ);
	if (fh < 0)
		return;
	while ((l = fgets(fh)))
	{
		sp = strstrofs(l, " ", 0);
		if (sp < 1 || dr_locks >= DRAC_LOCKS)
			continue;
		m = stof(substring(l, 0, sp));
		if (m > now || now - m >= autocvar_tremor_dracula_lock * 60)
			continue;
		dr_lock_min[dr_locks] = m;
		dr_lock_name[dr_locks] = strtrim(substring(l, sp + 1, strlen(l)));
		dr_locks++;
	}
	fclose(fh);
};
void() Drac_LockSave =
{
	float i, fh = fopen("chr/dracula.sav", FILE_WRITE);
	if (fh < 0)
	{
		print("Dracula: can't write chr/dracula.sav\n");
		return;
	}
	for (i = 0; i < dr_locks; i++)
		fputs(fh, sprintf("%d %s\n", dr_lock_min[i], dr_lock_name[i]));
	fclose(fh);
};
float(string who) Drac_LockLeft = // hours, 0 = the big chest
{
	float i;
	for (i = 0; i < dr_locks; i++)
		if (Social_SameName(dr_lock_name[i], who))
			return max(0.1, autocvar_tremor_dracula_lock - (Drac_Minutes() - dr_lock_min[i]) / 60);
	return 0;
};
void(string who) Drac_LockSet =
{
	float i;
	for (i = 0; i < dr_locks; i++)
		if (Social_SameName(dr_lock_name[i], who))
			break;
	if (i >= DRAC_LOCKS)
		return;
	dr_lock_name[i] = strcat(who, "");
	dr_lock_min[i] = Drac_Minutes();
	if (i >= dr_locks)
		dr_locks = i + 1;
};

void() Drac_ChestTouch =
{
	if (other.classname != "player" || !other.loggedin)
		return;
	if (!Social_SameName(other.loginname, self.d_name))
	{
		if (other.d_evict_t < time) // not every frame
		{
			other.d_evict_t = time + 3;
			sprint(other, PRINT_HIGH, "This one has ", self.d_name, "'s name on it.\n");
		}
		return;
	}
	Item_Touch();
};
void() Drac_ChestReady =
{
	self.touch = Drac_ChestTouch;
	self.think = lootchest_expire;
	self.nextthink = time + 420;
};
void(string who, string loot, vector org) Drac_Chest =
{
	entity c = spawn();
	c.owner = world;
	c.movetype = MOVETYPE_TOSS;
	c.solid = SOLID_TRIGGER;
	c.classname = "item";
	setmodel(c, "models/chest.glb");
	setsize(c, '-16 -16 -0', '16 16 16');
	setorigin(c, org);
	c.velocity = '0 0 270';
	c.scale = 0.9;
	c.lootmode = 1;
	c.netname = loot;
	c.d_name = strcat(who, "");
	if (!Loot_FillChest(c, loot))
	{
		remove(c);
		return;
	}
	c.think = Drac_ChestReady;
	c.nextthink = time + 1;
	Net_CullByDistance(c);
};

// Called from DoDeath before anything is paid out (Giant_CountChests): he pays everybody who was in it, standing or fallen, himself
.float d_chest; // 1 the big one, 2 the small one
.float d_due;   // the kill still has to be counted for the quest: at the end of the scene, or before they are gone
void(entity p) Drac_PayDue =
{
	if (!p.d_due)
		return;
	p.d_due = FALSE;
	if (p.d_name == p.loginname && p.loggedin)
		Quest_Event(p, "kill", "boss_dracula", 1);
};
void() Drac_AllDue =
{
	entity p;
	for (p = world; (p = find(p, classname, "player")); )
		Drac_PayDue(p);
};
void() Dracula_Leaves = { Drac_PayDue(self); }; // before the character is saved for the last time here
void(entity g) Dracula_Rewards =
{
	entity p, oself = self;
	float left, part, bonus, members, counted, total, contrib;

	self = g;
	Drac_LockLoad();
	// Each member's share of the reward, by what they did in the fight:
	// damage dealt plus healing done, against everybody's. (Not threat:
	// taunting in his face inflates it far past any damage number.) An even share pays in full;
	// standing by pays DRAC_SHARE_MIN of it, a small chest and no quest
	// credit, so a carried alt is no longer paid like a raider. Still
	// standing at the end is worth at least two thirds: surviving him
	// is work too, and a healer's numbers run smaller than a hitter's.
	// Solo is an even share by definition and pays exactly as before.
	members = 0;
	total = 0;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Drac_Member(p))
			continue;
		members++;
		total += p.d_dealt + 2 * p.d_healed;
	}
	counted = 0;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Drac_Member(p))
			continue;
		contrib = p.d_dealt + 2 * p.d_healed;
		p.d_scale = (total > 0) ? bound(DRAC_SHARE_MIN, contrib / total * members, 1) : 1;
		if (!p.d_fell)
			p.d_scale = max(p.d_scale, 0.66);
		if (p.d_scale >= 0.5)
			counted++;
	}
	// Group bonus (balance: solo paid the same per head as a full raid):
	// +5% per extra member who really fought, beyond the first.
	bonus = 1 + DRAC_GROUP_BONUS * min(max(counted - 1, 0), DRAC_PLAYERS_MAX - 1);
	dr_heroes = "";
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!Drac_Member(p))
			continue;
		p.d_due = (p.d_scale >= 0.5); // the quest counts a fight you were part of
		left = Drac_LockLeft(p.loginname);
		part = (left ? 0.33 : 1) * p.d_scale;
		p.d_chest = (left || p.d_scale < 0.99) ? 2 : 1;
		GiveExperience(p, g, DRAC_XP_EACH * part * bonus, DRAC_XP_EACH * part * bonus);
		GiveGold(p, g, DRAC_GOLD_EACH * part * bonus, DRAC_GOLD_EACH * part * bonus);
		if (p.d_scale < 0.99)
			EventLog(p, "^3Your share is the smaller for how little of the fight was yours. A small chest this time.\n");
		else if (left) // (the lock itself is set when the big chest stands there: Drac_DeadThink)
			EventLog(p, sprintf("^3You have had your share of the Count's treasure. A small chest this time (%d hours left).", ceil(left)));
		if (p.d_due)
			dr_heroes = strcat(dr_heroes, (dr_heroes == "") ? "" : ", ", p.loginname);
	}
	Drac_ForgetAttackers(); // so that MonsterReward finds nobody left to pay
	self = oself;
};

// On their feet again where they fell, like PlayerSpawn(3) without the way to the bonfire
void(entity p) Drac_Raise =
{
	entity oself = self;
	self = p;
	self.classname = "player";
	self.health = ceil(self.max_health * 0.4);
	self.takedamage = DAMAGE_AIM;
	self.movetype = MOVETYPE_WALK;
	setsize(self, [-16, -16, 0], [16, 16, 56]);
	self.view_ofs = [0, 0, 48];
	self.deadflag = DEAD_NO;
	self.radius_candamage = TRUE;
	self.solid = SOLID_SLIDEBOX;
	self.dimension_hit = player_dimension_hit;
	self.dimension_solid = player_dimension_solid;
	self.flags |= FL_FINDABLE_NONSOLID;
	self.stamina = 100;
	self.poison_finished = 0;
	self.onfire_finished = 0;
	self.incombat_finished = time;
	self.crouch = FALSE;
	self.alpha = 1;
	self.canbackstab = TRUE;
	self.melee_finished = time + 1;
	self.stagger_finished = time;
	self.lockview_finished = time;
	self.anistate = ANISTATE_NONE;
	self.velocity = '0 0 0';
	if (self.food_buff_paused > 0 && self.food_buff_type > 0)
	{
		self.food_buff_finished = time + self.food_buff_paused;
		self.food_buff_client_synced = FALSE;
	}
	self.food_buff_paused = 0;
	setorigin(self, [self.origin_x, self.origin_y, max(self.origin_z, dr_org_z + 1)]);
	pointparticles(PART_LEVELUP, self.origin);
	sound(self, CHAN_AUTO, "magic/lightheal.wav", 1, ATTN_NORM);
	EventLog(self, "^2The morning puts you back on your feet.");
	self = oself;
};

void(string heroes) Dracula_News = // to everybody on this map; the other maps get it through the cluster (Chat_ClusterEvent)
{
	entity p;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin)
			continue;
		Social_Notify(p, "^3The sun has risen over Castle Dracula. The Count is dead.");
		Social_Notify(p, strcat("^3The Long Night was ended by ", heroes, "."));
	}
};

void() Drac_DeadThink =
{
	entity p;
	float t = time - self.d_mode_t0, n, k;
	vector v;

	self.nextthink = time + 0.2;
	Drac_Scenery();
	for (p = world; (p = find(p, classname, "player")); )
		if (p.d_due && !Drac_Inside(p.origin, -60)) // is outside already: does not have to wait for the end of the scene
			Drac_PayDue(p);
	if (self.d_mode == DM_GONE)
	{
		self.nextthink = time + 5;
		if (t < max(0.2, autocvar_tremor_dracula_away) * 60)
			return;
		for (p = world; (p = find(p, classname, "player")); )
			if (p.loggedin && Drac_Inside(p.origin, -200))
				return; // not while somebody looks
		dr_tries = 0;
		Drac_ToThrone();
		return;
	}
	if (dr_reward_step == 0 && t > 1.4)
	{
		dr_reward_step = 1;
		Drac_Say(self, DL_DAWN);
	}
	else if (dr_reward_step == 1 && t > 4)
	{
		dr_reward_step = 2;
		Dracula_News(dr_heroes);
		clusterevent("", Social_NodeToken(), "tr_dracula", dr_heroes);
		for (p = world; (p = find(p, classname, "player")); )
		{
			if (Drac_Member(p) && p.deadflag != DEAD_NO && Drac_Inside(p.origin, -30))
				Drac_Raise(p);
		}
	}
	else if (dr_reward_step == 2 && t > 6)
	{
		dr_reward_step = 3;
		dr_quaz.d_look = 1; // the fire in his beard goes out
		dr_quaz.SendFlags |= DF_STATE;
		self.guards = "";
		n = 0;
		for (p = world; (p = find(p, classname, "player")); )
			if (Drac_Member(p) && p.d_chest)
				n++;
		k = 0;
		for (p = world; (p = find(p, classname, "player")); )
		{
			if (!Drac_Member(p) || !p.d_chest)
				continue;
			v = Drac_Free(self.origin + Drac_Dir(360 * k / max(1, n)) * (n > 6 ? 170 : 120), 0) + '0 0 24';
			Drac_Chest(p.loginname, (p.d_chest == 1) ? "boss_dracula" : "dracula_small", v);
			if (p.d_chest == 1)
				Drac_LockSet(p.loginname);
			p.d_chest = 0;
			k++;
		}
		Drac_LockSave();
	}
	else if (dr_reward_step == 3 && t > 6.8)
	{
		dr_reward_step = 4;
		Drac_Say(dr_quaz, QL_HUH);
	}
	else if (dr_reward_step == 4 && t > 8)
	{
		dr_reward_step = 5;
		Drac_Say(dr_quaz, QL_OUT);
	}
	else if (dr_reward_step == 5 && t > 9.8) // he has crumbled at 8.8 (cl_dracula.qc). At the window, and gone, about six seconds later
	{
		dr_reward_step = 6;
		if (dr_quaz.d_mode == QS_AWAY)
			Drac_AllDue();
		else
			Quaz_ToTheWindow();
	}
	else if (dr_reward_step == 6 && t > 15 && dr_quaz.d_mode == QS_AWAY)
	{
		dr_reward_step = 7;
		self.d_mode = DM_GONE; // ash; his entity keeps the light of the morning in the windows
		self.d_mode_t0 = time;
		self.d_hidden = TRUE;
		self.SendFlags |= DF_STATE;
	}
};
void() Dracula_Death = // th_die
{
	self.enemy = world;
	self.deadflag = DEAD_DEAD;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;
	self.health = 0;
	self.d_mode = DM_DYING;
	self.d_mode_t0 = time;
	dr_reward_step = 0;
	Drac_Do(DA_DEATH);
	self.SendFlags |= DF_ALL;
	self.think = Drac_DeadThink;
	self.nextthink = time + 0.2;
};

// The last player has left the map (Dungeon_ResetIfEmpty)
void() Dracula_Reset =
{
	entity oself = self;
	if (!dr_boss.dracula)
		return;
	if (dr_boss.deadflag != DEAD_NO)
		return;
	self = dr_boss;
	if (self.d_mode != DM_GONE)
	{
		dr_tries = 0;
		Drac_ToThrone();
	}
	self = oself;
};

// ---- the map
void() Dracula_Precache =
{
	float i;
	string v;
	PrecacheModelOnce("models/vamp_thrall_m.glb");
	PrecacheModelOnce("models/vamp_thrall_f.glb");
	PrecacheModelOnce("models/vamp_courtier_f.glb");
	PrecacheModelOnce("models/bat_dusk.glb");
	PrecacheModelOnce("models/chest.glb");
	precache_sound("gate_move.wav");
	precache_sound("gate_stop.wav");
	for (i = 0; i < 3; i++)
	{
		v = (i == 0) ? "thrall" : (i == 1) ? "vampiress" : "duskbat";
		PrecacheSoundOnce(sprintf("monsters/%s_sight1.wav", v));
		PrecacheSoundOnce(sprintf("monsters/%s_attack1.wav", v));
		PrecacheSoundOnce(sprintf("monsters/%s_pain1.wav", v));
		PrecacheSoundOnce(sprintf("monsters/%s_death1.wav", v));
	}
};
entity() Drac_NewEntity =
{
	entity e = spawn();
	e.movetype = MOVETYPE_NONE;
	e.pvsflags = PVSF_IGNOREPVS; // Net_InRangeDist in Dracula_SendEntity
	e.SendEntity = Dracula_SendEntity;
	return e;
};
void() Dracula_Setup = // when everything of the map is there
{
	entity e, c, throne = self;
	float k, half, best;
	vector v, w;

	c = find(world, classname, "info_dracula_center");
	dr_have_center = (c != world);
	v = c ? c.origin : throne.origin;
	traceline(v + '0 0 40', v - '0 0 200', MOVE_NOMONSTERS, self); // the floor
	if (!trace_startsolid && trace_fraction < 1)
		v_z = trace_endpos_z;
	Drac_Room(v, c ? c.angles_y : 0);
	if (!dr_have_center)
		print("Dracula: the map has no info_dracula_center\n");

	Drac_DefaultBraziers();
	dr_ownfires = FALSE;
	for (e = world; (e = find(e, classname, "info_dracula_brazier")); )
	{
		if (e.slot < 0 || e.slot >= DRAC_BRAZIERS)
			continue;
		dr_ownfires = TRUE;
		w = e.origin;
		w_z = dr_org_z;
		dr_brazier[e.slot] = w;
	}
	// half a pillar: from outside towards its middle, along both directions
	best = 0;
	for (k = 0; k < 4; k++)
	{
		w = Drac_PillarPos(k) + '0 0 70';
		traceline(w - dr_ax * 200, w, MOVE_NOMONSTERS, self);
		half = (!trace_startsolid && trace_fraction < 1) ? 200 * (1 - trace_fraction) : 0;
		best = max(best, half);
		traceline(w - dr_ay * 200, w, MOVE_NOMONSTERS, self);
		half = (!trace_startsolid && trace_fraction < 1) ? 200 * (1 - trace_fraction) : 0;
		best = max(best, half);
	}
	if (!best)
		print("Dracula: no pillars found at +-380, +-300\n");
	dr_pillar = best ? bound(36, best, 110) : 64;

	for (k = 0; k < 8; k++) // without entries in the map: along the long walls
		dr_slot[k] = Drac_World(((k % 4) - 1.5) * 340, (k < 4) ? DRAC_HY - 60 : 60 - DRAC_HY);
	for (e = world; (e = find(e, classname, "info_dracula_add")); )
		if (e.slot >= 0 && e.slot < 8)
			dr_slot[e.slot] = e.origin;
	e = find(world, classname, "info_dracula_quazzon");
	dr_have_quaz = (e != world);
	if (e)
		dr_quaz_spot = e.origin;
	e = find(world, classname, "info_dracula_out");
	dr_have_out = (e != world);
	if (e)
		dr_out = e.origin;
	dr_door = world;
	for (e = world; (e = find(e, targetname, "dracula_door")); )
		if (e.classname == "func_gate")
			dr_door = e;
	if (!dr_door)
		print("Dracula: the map has no func_gate \"dracula_door\"\n");
	Drac_LampsFind();
	dr_throne = throne.origin;
	dr_throne_yaw = throne.angles_y;

	e = Drac_NewEntity();
	dr_quaz = e;
	e.d_who = 1;
	e.classname = "quazzon"; // "npc" when he can be used (Quaz_Mode)
	e.netname = "Quazzon the Firebeard";
	e.displayname = "Quazzon the Firebeard";
	e.type = 9; // no shop
	e.flags = FL_ALLY;
	e.solid = SOLID_NOT;
	e.takedamage = DAMAGE_NO;
	e.th_use = Quaz_Use;
	setsize(e, '-16 -16 0', '16 16 60');
	e.think = Quaz_Think;
	e.nextthink = time + 1;
	e.d_hidden = TRUE;
	setorigin(e, dr_org);
	e.d_from = e.d_to = dr_org;

	e = Drac_NewEntity();
	dr_boss = e;
	e.d_who = 0;
	e.classname = "monster";
	e.giant = TRUE;
	e.dracula = TRUE;
	e.g_kind = -1;
	e.displayname = "Count Dracula";
	e.monster_id = "boss_dracula";
	e.level = DRAC_LEVEL;
	e.attack_power_min = e.attack_power_max = DRAC_POWER;
	e.flags = FL_MONSTER | FL_FINDABLE_NONSOLID;
	e.solid = SOLID_CORPSE; // nobody gets stuck in him; blows find him through Giant_Trace
	e.th_die = Dracula_Death;
	e.saveorigin = dr_throne;
	e.saveangles = throne.angles;
	self = e;
	Drac_ToThrone();
	self = throne; // stays as a mark, has nothing more to do
};
void() info_dracula =
{
	// globals outlive the map
	dr_boss = dr_quaz = dr_door = dr_healer = dr_last_dive = world;
	dr_mark[0] = dr_mark[1] = dr_mark[2] = world;
	dr_marks = dr_mark_t0 = dr_mark_step = 0;
	dr_serial = dr_blow = dr_tries = dr_alive = dr_enraged = 0;
	dr_wallfire = dr_dome_on = dr_eclipse_on = dr_wave_t0 = 0;
	Dracula_Precache();
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.think = Dracula_Setup;
	self.nextthink = time + 1;
};
void() info_dracula_center = { self.solid = SOLID_NOT; };
void() info_dracula_add = { self.solid = SOLID_NOT; };
void() info_dracula_quazzon = { self.solid = SOLID_NOT; };
void() info_dracula_brazier = { self.solid = SOLID_NOT; };
void() info_dracula_out = { self.solid = SOLID_NOT; };
void() info_dracula_window = { self.solid = SOLID_NOT; };
