//
// Allies and special character AI functions are handled here
//
// Town guards (2026-12-06)
// - Patrol: a guard with a "target" key walks the path_corner chain it names, like Quake monsters. A corner's
//   "wait" makes it stand there that many seconds, a negative wait makes it stop there for good, and a corner
//   without a "target" ends the path (it stands at the last one). A loop of corners keeps it walking.
//   Without a path it wanders to random spots inside its town's trigger_zone and stands about in between.
// - "ai_move_dist" "1" on a guard: it stands at its post instead of patrolling (it still fights).
// - Defend: guards go after monsters that come within their sight_range, or into (and right around) their town.
//   They follow a monster a little way out of town (GUARD_CHASE_MARGIN), then give up and walk back the way
//   they came (breadcrumbs, guard_trail).
// - Patrol walking only follows straight lines checked beforehand with the guard's own box, so they don't
//   walk into walls (see Movement below).
// - Guards can't be hurt or killed: takedamage stays DAMAGE_NO and DoDamage refuses them (sv_combat.qc).
//   Monsters still fight back when a guard hits them (their swings and arrows glance off).
//
// The guard's town is the trigger_zone it stands in when it first thinks (a safe, pvp 0, zone first, then
// the smallest), else the closest safe zone within GUARD_ZONE_SEARCH (a guard posted at the gate).
// Set "zonename" on a guard to pick its zone by name instead. A guard with no zone at all wanders within
// "ai_move_dist" (default GUARD_PATROL_RADIUS) of its spawn spot.
//

void() ally_ai_think;
void() ally_respawn;
void(float flIsNew) Ally_SendFlags;
void(entity targ, entity attacker, float damage, float silent) DoDamage;
float(entity attacker, vector org, float radius, float damage, float diminish, float silent) DoRadiusDamage;
float(entity enemy, entity defender) check_block;
void(entity e) Combat_NextAttackId;

#define GUARD_ZONE_SEARCH 512      // guard outside every zone: use the closest safe zone this close
#define GUARD_ZONE_INSET 64        // random patrol spots stay this far inside the zone's edge
#define GUARD_TOWN_MARGIN 128      // monsters this close to the zone count as in town
#define GUARD_TOWN_RESPONSE 2000   // guards go after monsters in town up to this far away (others: sight_range)
#define GUARD_CHASE_MARGIN 384     // how far out of town a guard follows a monster
#define GUARD_CHASE_LEASH 768      // guards without a zone: how far from where the fight started
#define GUARD_PATROL_RADIUS 512    // guards without a zone: default wander radius around the spawn spot
#define GUARD_SCAN_RATE 0.5        // seconds between looks for monsters
#define GUARD_WALK_FRAC 0.3        // patrol speed, fraction of .speed (chasing runs at full .speed)
#define GUARD_LOOK_DIST 300        // standing guards turn to look at players this close
#define GUARD_CHASE_GIVEUP 3       // seconds without getting closer to a monster before giving up on it
#define GUARD_TRAIL_MAX 16         // breadcrumbs for the way back after a chase (size of guard_trail)

#define GUARD_MOVE_FREE 0          // walking a path_corner chain / to its post: no area limit
#define GUARD_MOVE_TOWN 1          // random patrol: may not step out of the zone
#define GUARD_MOVE_CHASE 2         // fighting: may not step out of the chase area

.float guard_init;
.entity guard_zone;                // the trigger_zone this guard keeps to
.entity guard_path;                // path_corner it's walking to
.float guard_haspost;              // stands at guard_post (stationary guard, or its path ended)
.vector guard_post;
.float guard_postyaw;
.vector guard_dest;                // random patrol destination
.float guard_has_dest;
.float guard_pause_finished;       // standing about until then
.float guard_scan_finished;
.vector guard_anchor;              // guards without a zone: where the fight started
.float guard_stuck_time;
.float guard_nextattack;
.entity guard_ignore;              // monster it couldn't reach, left alone for a while
.float guard_ignore_finished;
.float guard_chase_best;           // closest it got to the enemy ...
.float guard_chase_timer;          // ... gives up if it hasn't got closer by then
.vector guard_trail[16];           // breadcrumbs dropped while chasing (GUARD_TRAIL_MAX), walked back afterwards
.float guard_trail_count;
.vector guard_trail_prev;          // where it was last think
.entity guard_look_target;         // player a standing guard is looking at (rescanned at 2Hz, Guard_Stand)
.float guard_look_finished;        // next Guard_Stand look scan
.float guard_voice_finished;       // sight/pain voice throttle
.float guard_idle_finished;        // idle grunt timer

// Town guard voice (CC0 recordings, data/sound/guard/): kind 0 sight, 1 attack, 2 pain, 3 death, 4 idle.
// Sight/pain throttled per guard so a squad doesn't chorus; attack is a coin flip per swing.
void(entity g, float kind) Guard_Voice =
{
	float r;
	if (kind == 0 || kind == 2)
	{
		if (g.guard_voice_finished > time)
			return;
		g.guard_voice_finished = time + 4 + random() * 4;
	}
	if (kind == 1 && random() < 0.5)
		return;
	r = random();
	if (kind == 0)
		sound(g, CHAN_VOICE, r < 0.34 ? "guard/sight1.wav" : (r < 0.67 ? "guard/sight2.wav" : "guard/sight3.wav"), 1, ATTN_NORM);
	else if (kind == 1)
		sound(g, CHAN_VOICE, r < 0.34 ? "guard/attack1.wav" : (r < 0.67 ? "guard/attack2.wav" : "guard/attack3.wav"), 1, ATTN_NORM);
	else if (kind == 2)
		sound(g, CHAN_VOICE, r < 0.34 ? "guard/pain1.wav" : (r < 0.67 ? "guard/pain2.wav" : "guard/pain3.wav"), 1, ATTN_NORM);
	else if (kind == 3)
		sound(g, CHAN_VOICE, r < 0.34 ? "guard/death1.wav" : (r < 0.67 ? "guard/death2.wav" : "guard/death3.wav"), 1, ATTN_NORM);
	else
		sound(g, CHAN_VOICE, r < 0.34 ? "guard/idle1.wav" : (r < 0.67 ? "guard/idle2.wav" : "guard/idle3.wav"), 0.35, ATTN_IDLE);
};

void() ally_death =
{
	// Guards can't die (DoDamage refuses allies). Kept for th_die.
	Guard_Voice(self, 3);
	self.goalentity = self.enemy = world; // reset targets
	self.velocity = '0 0 0'; // slide fix
	self.solid = SOLID_NOT;
	self.deadflag = DEAD_DEAD;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;

	Ally_SendFlags(FALSE); // Send delta snapshot
	NPC_CommitState(self); // otherwise the next think would send the same changes again
};

// =========================================================
// Zone helpers (2D, a zone's height doesn't matter for walking around in it)
// =========================================================

// Is p inside zone zn, grown by margin (negative margin: shrunk)?
float(entity zn, vector p, float margin) Guard_InZone =
{
	if (p_x < zn.absmin_x - margin || p_x > zn.absmax_x + margin)
		return FALSE;
	if (p_y < zn.absmin_y - margin || p_y > zn.absmax_y + margin)
		return FALSE;
	return TRUE;
};

// Distance from p to the zone's box (0 inside)
float(entity zn, vector p) Guard_ZoneDist =
{
	float dx = 0;
	float dy = 0;

	if (p_x < zn.absmin_x)
		dx = zn.absmin_x - p_x;
	else if (p_x > zn.absmax_x)
		dx = p_x - zn.absmax_x;

	if (p_y < zn.absmin_y)
		dy = zn.absmin_y - p_y;
	else if (p_y > zn.absmax_y)
		dy = p_y - zn.absmax_y;

	return sqrt(dx * dx + dy * dy);
};

// Closest point to p that's at least 'inset' inside the zone
vector(entity zn, vector p, float inset) Guard_ClampToZone =
{
	vector q = p;
	q_x = bound(zn.absmin_x + inset, q_x, zn.absmax_x - inset);
	q_y = bound(zn.absmin_y + inset, q_y, zn.absmax_y - inset);
	return q;
};

void() Guard_FindZone =
{
	entity zn;
	entity best = world;
	entity best_safe = world;
	float zone_area;
	float best_area = 0;
	float best_safe_area = 0;
	float d;
	float best_d;

	self.guard_zone = world;

	// Zones it stands in. Height counts here, so a roof zone over the town doesn't count as being in it.
	for (zn = find(world, classname, "trigger_zone"); zn; zn = find(zn, classname, "trigger_zone"))
	{
		if (self.zonename != "" && zn.zonename != self.zonename)
			continue;
		if (!Guard_InZone(zn, self.origin, 0))
			continue;
		if (self.origin_z < zn.absmin_z - 64 || self.origin_z > zn.absmax_z)
			continue;

		zone_area = (zn.absmax_x - zn.absmin_x) * (zn.absmax_y - zn.absmin_y);

		if (!best || zone_area < best_area)
		{
			best = zn;
			best_area = zone_area;
		}
		if (!zn.pvp && (!best_safe || zone_area < best_safe_area))
		{
			best_safe = zn;
			best_safe_area = zone_area;
		}
	}

	if (best_safe)
	{
		self.guard_zone = best_safe;
		return;
	}
	if (best)
	{
		self.guard_zone = best;
		return;
	}

	// Not standing in one (posted at the gate): the closest safe zone, or the closest one with its zonename
	best_d = GUARD_ZONE_SEARCH;
	if (self.zonename != "")
		best_d = 999999;

	for (zn = find(world, classname, "trigger_zone"); zn; zn = find(zn, classname, "trigger_zone"))
	{
		if (self.zonename != "")
		{
			if (zn.zonename != self.zonename)
				continue;
		}
		else if (zn.pvp)
			continue;

		d = Guard_ZoneDist(zn, self.origin);
		if (d <= best_d)
		{
			best = zn;
			best_d = d;
		}
	}

	self.guard_zone = best;
};

// =========================================================
// Targets
// =========================================================

float(entity targ) Guard_CanSee =
{
	traceline(self.origin + '0 0 48', targ.origin + '0 0 32', TRUE, self);
	if (trace_fraction == 1)
		return TRUE;
	return FALSE;
};

float(entity m) Guard_ValidEnemy =
{
	if (!m)
		return FALSE;
	if (!(m.flags & FL_MONSTER))
		return FALSE;
	if (m.deadflag != DEAD_NO || m.health <= 0)
		return FALSE;
	if (!m.takedamage) // running back to its spawn (can't be hurt then)
		return FALSE;
	if (m.giant) // no match for those
		return FALSE;
	if (m.ai_mode == AI_RUNBACK)
		return FALSE;
	return TRUE;
};

// May the guard fight at p?
float(vector p) Guard_CanChaseTo =
{
	if (self.guard_zone)
		return Guard_InZone(self.guard_zone, p, GUARD_CHASE_MARGIN);
	if (vlen(p - self.guard_anchor) <= GUARD_CHASE_LEASH)
		return TRUE;
	return FALSE;
};

// Closest monster this guard should deal with, world if none
entity() Guard_FindEnemy =
{
	entity m;
	entity best = world;
	float d;
	float best_d = 0;
	float in_town;

	if (!self.guard_zone)
		self.guard_anchor = self.origin; // the fight starts here

	// findradius (area grid), not find(classname): that rescans all
	// ~8k edicts per guard scan. Radius covers both response ranges;
	// the per-monster checks below still decide.
	for (m = findradius(self.origin, max(self.sight_range, GUARD_TOWN_RESPONSE)); m; m = m.chain)
	{
		if (m.classname != "monster")
			continue;
		if (!Guard_ValidEnemy(m))
			continue;
		if (m == self.guard_ignore && self.guard_ignore_finished > time)
			continue;
		if (!Guard_CanChaseTo(m.origin))
			continue;

		d = vlen(m.origin - self.origin);

		in_town = FALSE;
		if (self.guard_zone)
			in_town = Guard_InZone(self.guard_zone, m.origin, GUARD_TOWN_MARGIN);

		if (in_town)
		{
			if (d > GUARD_TOWN_RESPONSE)
				continue;
		}
		else
		{
			if (d > self.sight_range)
				continue;
			if (!Guard_CanSee(m))
				continue;
		}

		if (!best || d < best_d)
		{
			best = m;
			best_d = d;
		}
	}

	return best;
};

void() Guard_DropEnemy =
{
	self.enemy = world;
	self.goalentity = world;
	self.ai_mode = AI_IDLE;
	self.anistate = ANISTATE_NONE;
	self.ai_attacktriggered = TRUE; // a swing that hasn't landed yet won't
	self.melee_finished = time;
	self.guard_has_dest = FALSE;
	self.guard_stuck_time = 0;
	self.guard_pause_finished = time + 1 + random();
	// guard_trail is kept: it walks back the way it came (Guard_Patrol)
};

// =========================================================
// Movement
// =========================================================
//
// Patrol walking only ever follows straight lines that were checked first with the guard's own box
// (Guard_PathClear), so it doesn't walk into walls. If something steps in the way (a player) it waits,
// then picks somewhere else. While chasing it steers around things (Guard_ChaseStep) and drops breadcrumbs
// (guard_trail) at every corner, so it can walk back into town the way it came.

vector guard_step_end; // where the last successful Guard_Step / Guard_PathClear ended up

// One step of 'dist' from 'from' along dir (flat, normalized): steps up small ledges, settles onto the ground.
// FALSE for walls, drops, deep water, and leaving the town (patrol) / the chase area (fighting).
float(vector from, vector dir, float dist, float mode) Guard_Step =
{
	vector to = from + dir * dist;
	vector up;

	tracebox(from, self.mins, self.maxs, to, MOVE_NORMAL, self);
	if (trace_fraction < 1 || trace_startsolid)
	{
		// step up a ledge / slope (same step height as monsters)
		up = from + '0 0 18';
		tracebox(up, self.mins, self.maxs, up + dir * dist, MOVE_NORMAL, self);
		if (trace_fraction < 1 || trace_startsolid)
			return FALSE;
		to = trace_endpos;
	}

	// back down onto the ground, a bigger drop than this is a ledge
	tracebox(to, self.mins, self.maxs, to - '0 0 48', MOVE_NORMAL, self);
	if (trace_fraction == 1 || trace_startsolid)
		return FALSE;
	to = trace_endpos;

	if (pointcontents(to + '0 0 24') == CONTENT_WATER)
		return FALSE;

	if (mode == GUARD_MOVE_TOWN && self.guard_zone)
	{
		// inside: stay inside. Outside (posted at the gate): any step is fine, it's heading in
		if (Guard_InZone(self.guard_zone, from, 0) && !Guard_InZone(self.guard_zone, to, 0))
			return FALSE;
	}
	else if (mode == GUARD_MOVE_CHASE)
	{
		if (!Guard_CanChaseTo(to))
			return FALSE;
	}

	guard_step_end = to;
	return TRUE;
};

// Can the guard walk in a straight line from 'from' to above / below 'dest'? Walks it in 32 unit steps the
// same way Guard_Step moves. guard_step_end = the ground spot it would end on.
float(vector from, vector dest, float mode) Guard_PathClear =
{
	vector d = dest - from;
	d_z = 0;
	float len = vlen(d);
	vector dir = normalize(d);
	vector pos = from;
	float done = 0;
	float st;

	while (done < len)
	{
		st = min(32, len - done);
		if (!Guard_Step(pos, dir, st, mode))
			return FALSE;
		pos = guard_step_end;
		done += st;
	}

	guard_step_end = pos;
	return TRUE;
};

// Turn to and walk straight towards dest. TRUE once there.
// Blocked: stands still and counts guard_stuck_time up, the caller decides when to give up.
float(vector dest, float spd, float mode) Guard_WalkTo =
{
	vector d = dest - self.origin;
	d_z = 0;
	float dist = vlen(d);

	if (dist <= max(16, spd))
		return TRUE;

	self.goalentity = world;
	self.idealangles_y = vectoyaw(d);
	TurnToTarget(self.turn_speed);

	// turn on the spot until roughly facing it
	if (fabs(angle_diff(self.angles_y, self.idealangles_y)) > 45)
	{
		self.anistate = ANISTATE_NONE;
		return FALSE;
	}

	// along the line to dest itself (not the facing), so it stays on the line that was checked
	if (Guard_Step(self.origin, normalize(d), min(spd, dist), mode))
	{
		setorigin(self, guard_step_end);
		self.guard_stuck_time = 0;
		self.anistate = ANISTATE_RUN; // walk clip while ai_mode is AI_PATROL (cl_ally.qc)
		return FALSE;
	}

	self.guard_stuck_time += 0.1;
	self.anistate = ANISTATE_NONE;
	return FALSE;
};

// Chasing: a step towards the enemy, steering round whatever is in the way (remembered side first).
// The guard keeps facing the enemy, it doesn't swing round with the steering.
float(float dist) Guard_ChaseStep =
{
	vector d = self.enemy.origin - self.origin;
	float base = vectoyaw(d);
	float i;
	float yaw;

	if (!self.avoid_dir)
		self.avoid_dir = (random() < 0.5) ? 1 : -1;

	for (i = 0; i < 5; i++)
	{
		if (i == 0)
			yaw = base;
		else if (i == 1)
			yaw = base + 40 * self.avoid_dir;
		else if (i == 2)
			yaw = base - 40 * self.avoid_dir;
		else if (i == 3)
			yaw = base + 80 * self.avoid_dir;
		else
			yaw = base - 80 * self.avoid_dir;

		if (Guard_Step(self.origin, [cos(deg2rad(yaw)), sin(deg2rad(yaw)), 0], dist, GUARD_MOVE_CHASE))
		{
			if (i == 2 || i == 4)
				self.avoid_dir *= -1; // the other side worked, try it first next time
			setorigin(self, guard_step_end);
			return TRUE;
		}
	}

	return FALSE;
};

// Standing about: look at a player close by, else face 'yaw'.
// The player scan (with a Guard_CanSee trace per close player) runs at 2Hz
// instead of every 0.1s think; between scans the guard keeps turning toward
// the cached player, so the look itself stays smooth. A player walking up
// is noticed within half a second, and one who leaves / dies / logs out is
// dropped on the next think by the cheap checks below.
void(float yaw) Guard_Stand =
{
	entity p;
	entity best = self.guard_look_target;
	float d;
	float best_d = GUARD_LOOK_DIST;

	self.ai_mode = AI_IDLE;
	self.anistate = ANISTATE_NONE;

	if (best)
	{
		if (!best.loggedin || best.deadflag != DEAD_NO || best.health <= 0)
			best = world;
		else if (vlen(best.origin - self.origin) > GUARD_LOOK_DIST)
			best = world;
	}

	if (self.guard_look_finished <= time)
	{
		self.guard_look_finished = time + 0.5;
		best = world;

		for (p = find(world, classname, "player"); p; p = find(p, classname, "player"))
		{
			if (!p.loggedin || p.deadflag != DEAD_NO || p.health <= 0)
				continue;
			d = vlen(p.origin - self.origin);
			if (d > best_d)
				continue;
			if (!Guard_CanSee(p))
				continue;
			best = p;
			best_d = d;
		}
	}

	self.guard_look_target = best;
	// Occasional quiet grunt when a player is nearby (tough-man idle, anti-spam 18-40s, 50% chance)
	if (best)
	{
		if (self.guard_idle_finished <= time)
		{
			self.guard_idle_finished = time + 18 + random() * 22;
			if (random() < 0.5)
				Guard_Voice(self, 4);
		}
	}
	self.idealangles_y = yaw;
	self.goalentity = best; // TurnToTarget faces goalentity if set, else idealangles
	TurnToTarget(self.turn_speed / 2);
	self.goalentity = world;
};

// =========================================================
// Way back (breadcrumbs dropped while chasing)
// =========================================================

// Called every think while fighting. Drops a crumb at the last spot that still had a clear walk back to the
// previous crumb, so every crumb-to-crumb line is walkable. FALSE when the trail is full (chased too far round
// things: give up).
float() Guard_TrailUpdate =
{
	float n = self.guard_trail_count;
	float k = n - 1;
	vector last;

	if (!n)
	{
		self.guard_trail[0] = self.origin;
		self.guard_trail_count = 1;
		self.guard_trail_prev = self.origin;
		return TRUE;
	}

	last = self.guard_trail[k];

	// Nested, not ||: || doesn't short-circuit here (fteqcc.ini "flag lo
	// false"), so Guard_PathClear's stepped traces ran every fighting think
	// even when the distance alone already forced a crumb.
	float need_crumb = (vlen(self.origin - last) > 256);
	if (!need_crumb)
		need_crumb = !Guard_PathClear(last, self.origin, GUARD_MOVE_FREE);

	if (need_crumb)
	{
		if (n >= GUARD_TRAIL_MAX)
			return FALSE;

		// the spot before this one could still walk straight back
		if (vlen(self.guard_trail_prev - last) > 8)
		{
			self.guard_trail[n] = self.guard_trail_prev;
			self.guard_trail_count = n + 1;
		}
	}

	self.guard_trail_prev = self.origin;
	return TRUE;
};

// Walk the crumbs back. TRUE while still on the way.
float() Guard_WalkTrail =
{
	float n = self.guard_trail_count;
	float k;
	vector crumb;

	if (n <= 0)
		return FALSE;

	// cut corners when the crumb before is in straight reach already
	if (n >= 2)
	{
		k = n - 2;
		if (Guard_PathClear(self.origin, self.guard_trail[k], GUARD_MOVE_FREE))
		{
			n -= 1;
			self.guard_trail_count = n;
		}
	}

	self.ai_mode = AI_PATROL;

	k = n - 1;
	crumb = self.guard_trail[k];
	if (Guard_WalkTo(crumb, self.speed * GUARD_WALK_FRAC, GUARD_MOVE_FREE))
	{
		self.guard_trail_count = n - 1;
		if (!self.guard_trail_count)
		{
			self.anistate = ANISTATE_NONE;
			self.guard_has_dest = FALSE; // back: carry on patrolling from here
		}
		return TRUE;
	}

	// someone standing in the way: try the crumb before
	if (self.guard_stuck_time > 1.5)
	{
		self.guard_stuck_time = 0;
		self.guard_trail_count = n - 1;
	}
	return TRUE;
};

// =========================================================
// Patrol
// =========================================================

// Random spot to walk to: inside the town, a checked straight walk away
float() Guard_PickDest =
{
	vector p;
	float i;
	float ang;
	float r;
	float radius;
	entity zn = self.guard_zone;

	radius = GUARD_PATROL_RADIUS;
	if (self.ai_move_dist > 1)
		radius = self.ai_move_dist;

	for (i = 0; i < 12; i++)
	{
		ang = random() * 360;
		r = 96 + random() * 448;
		p = self.origin + [cos(deg2rad(ang)), sin(deg2rad(ang)), 0] * r;

		if (zn)
		{
			if (!Guard_InZone(zn, p, -GUARD_ZONE_INSET))
				continue;
		}
		else if (vlen([p_x - self.saveorigin_x, p_y - self.saveorigin_y, 0]) > radius)
			continue;

		if (!Guard_PathClear(self.origin, p, GUARD_MOVE_TOWN))
			continue;

		self.guard_dest = guard_step_end;
		self.guard_has_dest = TRUE;
		return TRUE;
	}

	// Nothing found and outside its area: head back in (straight, even if it can't check the way)
	if (zn)
	{
		if (!Guard_InZone(zn, self.origin, -GUARD_ZONE_INSET))
		{
			self.guard_dest = Guard_ClampToZone(zn, self.origin, GUARD_ZONE_INSET);
			self.guard_has_dest = TRUE;
			return TRUE;
		}
	}
	else if (vlen([self.origin_x - self.saveorigin_x, self.origin_y - self.saveorigin_y, 0]) > radius)
	{
		self.guard_dest = self.saveorigin;
		self.guard_has_dest = TRUE;
		return TRUE;
	}

	return FALSE;
};

// Reached the path_corner it was walking to
void() Guard_ReachedCorner =
{
	entity c = self.guard_path;
	entity nxt = world;

	if (c.target != "")
		nxt = find(world, targetname, c.target);

	// negative wait, or the end of the path: stand guard here from now on (Quake monsters stop too)
	if (c.wait < 0 || !nxt)
	{
		self.guard_path = world;
		self.guard_haspost = TRUE;
		self.guard_post = self.origin;
		self.guard_postyaw = self.angles_y;
		return;
	}

	self.guard_path = nxt;

	if (c.wait > 0)
		self.guard_pause_finished = time + c.wait;
};

void() Guard_Patrol =
{
	float spd = self.speed * GUARD_WALK_FRAC;

	self.enemy = world;

	// standing about
	if (self.guard_pause_finished > time)
	{
		if (self.guard_haspost)
			Guard_Stand(self.guard_postyaw);
		else
			Guard_Stand(self.angles_y);
		return;
	}

	// after a fight: back the way it came first
	if (Guard_WalkTrail())
		return;

	self.ai_mode = AI_PATROL;

	// path_corner chain (the mapper's lines between corners are trusted)
	if (self.guard_path)
	{
		if (Guard_WalkTo(self.guard_path.origin, spd, GUARD_MOVE_FREE))
		{
			Guard_ReachedCorner();
			self.anistate = ANISTATE_NONE;
			if (!self.guard_path || self.guard_pause_finished > time)
				self.ai_mode = AI_IDLE;
			return;
		}

		// someone in the way: wait a moment and try again
		if (self.guard_stuck_time > 2)
		{
			self.guard_stuck_time = 0;
			self.guard_pause_finished = time + 1 + random();
		}
		return;
	}

	// posted guard: walk back to the post, then stand there
	if (self.guard_haspost)
	{
		if (Guard_WalkTo(self.guard_post, spd, GUARD_MOVE_FREE))
		{
			Guard_Stand(self.guard_postyaw);
			return;
		}

		if (self.guard_stuck_time > 2)
		{
			self.guard_stuck_time = 0;
			self.guard_pause_finished = time + 1 + random();
		}
		return;
	}

	// random patrol
	if (!self.guard_has_dest)
	{
		if (!Guard_PickDest())
		{
			self.guard_pause_finished = time + 1 + random() * 2; // try again in a bit
			Guard_Stand(self.angles_y);
			return;
		}
	}

	if (Guard_WalkTo(self.guard_dest, spd, GUARD_MOVE_TOWN))
	{
		self.guard_has_dest = FALSE;
		self.guard_pause_finished = time + 2 + random() * 6;
		Guard_Stand(self.angles_y);
		return;
	}

	// something stepped in the way: give it a moment, then pick somewhere else
	if (self.guard_stuck_time > 1.5)
	{
		self.guard_has_dest = FALSE;
		self.guard_stuck_time = 0;
		self.guard_pause_finished = time + 0.5 + random();
	}
};

// =========================================================
// Fighting
// =========================================================

void() Guard_StartAttack =
{
	self.ai_mode = AI_ATTACK;

	// guard.glb only has a Slash clip, so every melee attack uses it
	if (self.attack_type == 4)
		self.anistate = ANISTATE_ARCHERY;
	else
		self.anistate = ANISTATE_SLASH;

	if (self.noise1)
		sound(self, CHAN_VOICE, self.noise1, 1, ATTN_NORM);
	else
		Guard_Voice(self, 1);

	// the hit lands at the same point of the clip the client shows (the clip spans one attack_speed)
	self.ai_doattack = time + (self.attack_speed * Attack_HitFraction(self.attack_type));
	self.ai_attacktriggered = FALSE;
	self.melee_finished = time + self.attack_speed;
};

// The swing / shot lands. Only ever hurts monsters (see DoDamage / DoRadiusDamage).
void() Guard_DoHit =
{
	entity targ = self.enemy;
	float damage;

	if (!Guard_ValidEnemy(targ))
		return;

	if (self.attack_type == 4)
	{
		CSEv_DoAttack_Arrow_v(self.angles); // aims at self.enemy itself
		return;
	}

	makevectors([0, self.angles_y, 0]);
	damage = ceil(random_range(self.attack_power_min, self.attack_power_max));

	if (!self.attack_type)
		sound(self, CHAN_WEAPON, "punch1.wav", 1, ATTN_NORM);
	else if (self.attack_type == 1)
		sound(self, CHAN_WEAPON, "sword1.wav", 1, ATTN_NORM);
	else if (self.attack_type == 2)
		sound(self, CHAN_WEAPON, "dagger1.wav", 1, ATTN_NORM);
	else
		sound(self, CHAN_WEAPON, "club1.wav", 1, ATTN_NORM);

	// slash: a cleave in front, same as players and monsters
	if (self.attack_type == 1)
	{
		Combat_NextAttackId(self); // or it would only ever hit each monster once
		DoRadiusDamage(self, self.origin + v_forward * 42, self.attack_length * 1.4, damage, TRUE, FALSE);
		return;
	}

	// other weapons: the enemy, if it's still in reach and in front
	if (vlen(targ.origin - self.origin) > self.attack_length + 16)
		return;
	if (!infront(targ))
		return;
	if (targ.godmode_finished > time) // dodging
		return;

	if (targ.blocking && check_block(self, targ))
	{
		damage -= targ.blockvalue;
		sound(targ, CHAN_AUTO, "shield1.wav", 1, ATTN_NORM);
	}
	else if (self.attack_type != 2 && targ.ai_mode != AI_RUNBACK) // daggers don't stagger; run-back must keep moving home
	{
		// Poise + immunity, same rules as Combat_TryStagger (sv_combat.qc is
		// included after this file, so the check is replicated here).
		if (time >= targ.stagger_immune_finished)
		{
			if (!(targ.stagger_resist > 0 && random() < min(targ.stagger_resist, 0.95)))
			{
				targ.stagger_finished = time + 0.8;
				targ.stagger_immune_finished = targ.stagger_finished + 0.5;
				if (targ.melee_finished > time)
					targ.melee_finished = time;
			}
		}
	}

	damage -= targ.armorvalue;
	damage -= targ.helmetvalue;
	damage -= targ.greavesvalue; // (2026-12-07: greaves and cape count here too, as in sv_combat.qc)
	damage -= targ.capevalue;
	damage -= targ.bootsvalue;
	damage -= targ.shouldersvalue;
	damage -= targ.glovesvalue;
	damage -= targ.ring1value; // rings and necklace (2026-12-08)
	damage -= targ.ring2value;
	damage -= targ.necklacevalue;
	damage = ceil(damage);
	if (damage < 1)
		damage = 1;

	DoDamage(targ, self, damage, FALSE);

	vector mid = targ.origin;
	vector vel = [crandom(), crandom(), fabs(crandom())] * 100;
	mid_z += (targ.mins_z + targ.maxs_z) * 0.5;
	te_blood(mid, vel, 12);

	if (!self.attack_type)
		sound(targ, CHAN_AUTO, random() < 0.5 ? "punchhit.wav" : "punchhit2.wav", 1, ATTN_NORM);
	else if (self.attack_type == 2)
		sound(targ, CHAN_AUTO, random() < 0.5 ? "daggerhit.wav" : "daggerhit2.wav", 1, ATTN_NORM);
	else
		sound(targ, CHAN_AUTO, random() < 0.5 ? "clubhit.wav" : "clubhit2.wav", 1, ATTN_NORM);
};

void() Guard_Fight =
{
	float dist;
	float diff;
	float reach;
	float in_reach;
	float step;

	self.goalentity = world;

	// breadcrumbs for the way back. Trail full: it went too far round things, let this one go
	if (!Guard_TrailUpdate())
	{
		self.guard_ignore = self.enemy;
		self.guard_ignore_finished = time + 10;
		Guard_DropEnemy();
		return;
	}

	// staggered (a monster parried): stand there, no swing lands (guard.glb has no stunned clip)
	if (self.stagger_finished > time)
	{
		self.ai_attacktriggered = TRUE;
		self.ai_mode = AI_CHASE;
		self.anistate = ANISTATE_NONE;
		self.guard_chase_timer = time + GUARD_CHASE_GIVEUP;
		return;
	}

	// mid swing: keep turning (slower), land the hit at the right point of the clip
	if (self.melee_finished > time)
	{
		TurnToTarget(self.turn_speed / 2);
		if (!self.ai_attacktriggered && self.ai_doattack <= time)
		{
			self.ai_attacktriggered = TRUE;
			Guard_DoHit();
		}
		self.guard_chase_timer = time + GUARD_CHASE_GIVEUP;
		return;
	}

	// swing over: a moment in the fight stance, so clients see the clip change and restart it on the next swing
	if (self.ai_mode == AI_ATTACK)
	{
		self.anistate = ANISTATE_NONE;
		self.guard_nextattack = time + 0.2;
	}

	self.ai_mode = AI_CHASE;
	TurnToTarget(self.turn_speed);

	dist = vlen(self.enemy.origin - self.origin);
	diff = fabs(angle_diff(self.angles_y, vectoyaw(self.enemy.origin - self.origin)));

	if (self.attack_type == 4)
	{
		reach = self.sight_range;
		if (self.attack_range > 0)
			reach = self.attack_range;
		in_reach = (dist <= reach && Guard_CanSee(self.enemy));
	}
	else
	{
		reach = self.attack_length;
		in_reach = (dist <= reach);
	}

	if (in_reach)
	{
		self.guard_chase_best = dist;
		self.guard_chase_timer = time + GUARD_CHASE_GIVEUP;
		self.anistate = ANISTATE_NONE;
		if (diff < 30 && self.guard_nextattack <= time)
			Guard_StartAttack();
		return;
	}

	// Not getting any closer for a while (round a building, edge of the chase area): leave it alone for a bit
	if (dist < self.guard_chase_best - 8)
	{
		self.guard_chase_best = dist;
		self.guard_chase_timer = time + GUARD_CHASE_GIVEUP;
	}
	else if (self.guard_chase_timer < time)
	{
		self.guard_ignore = self.enemy;
		self.guard_ignore_finished = time + 10;
		Guard_DropEnemy();
		return;
	}

	// run at it, stopping inside reach
	if (diff >= 90)
	{
		self.anistate = ANISTATE_NONE; // turn round on the spot first
		return;
	}

	step = self.speed;
	if (self.attack_type != 4)
		step = min(step, dist - reach * 0.6);

	if (Guard_ChaseStep(step))
		self.anistate = ANISTATE_RUN;
	else
		self.anistate = ANISTATE_NONE;
};

// =========================================================
// Main think
// =========================================================

void() ally_ai_think =
{
	entity e;

	self.nextthink = time + 0.1;

	// First think: everything else has spawned by now (zones and path_corners can come after the guard)
	if (!self.guard_init)
	{
		self.guard_init = TRUE;

		// settle onto the ground (map origins can float a little or sit just inside it)
		tracebox(self.origin + '0 0 18', self.mins, self.maxs, self.origin - '0 0 128', MOVE_NORMAL, self);
		if (!trace_startsolid && trace_fraction < 1)
			setorigin(self, trace_endpos);
		self.saveorigin = self.origin;

		Guard_FindZone();

		if (self.target != "")
		{
			self.guard_path = find(world, targetname, self.target);
			if (!self.guard_path)
				dprint(strcat("Guard: no path_corner named ", self.target, "\n"));
		}

		if (!self.guard_path && self.ai_move_dist == 1)
		{
			self.guard_haspost = TRUE;
			self.guard_post = self.saveorigin;
			self.guard_postyaw = self.angles_y;
		}
	}

	// enemy dead, running home, or gone out of the area this guard covers
	if (self.enemy)
	{
		if (!Guard_ValidEnemy(self.enemy) || !Guard_CanChaseTo(self.enemy.origin))
			Guard_DropEnemy();
	}

	// Nobody around: sleep. Check again in a second instead of every 0.1s (AI_PlayerNearby is in sv_enemy_ai.qc)
	// Nested ifs: && doesn't short-circuit here, so a guard with an enemy used to scan the players anyway
	if (!self.enemy)
	{
		float nearest = AI_NearestPlayerDist();
		if (nearest > max(AI_WAKE_DIST, self.sight_range))
		{
			self.ai_mode = AI_IDLE;
			self.anistate = ANISTATE_NONE;
			Ally_SendFlags(FALSE);
			NPC_CommitState(self);
			self.nextthink = time + AI_SleepInterval(nearest);
			return;
		}
	}

	// look for monsters
	if (!self.enemy && self.guard_scan_finished < time)
	{
		self.guard_scan_finished = time + GUARD_SCAN_RATE;

		e = Guard_FindEnemy();
		if (e)
		{
			self.enemy = e;
			if (!self.noise)
				Guard_Voice(self, 0);
			else
				sound(self, CHAN_VOICE, self.noise, 1, ATTN_NORM);
			self.guard_has_dest = FALSE;
			self.guard_stuck_time = 0;
			self.guard_nextattack = time;
			self.guard_pause_finished = time;
			self.guard_chase_best = 999999;
			self.guard_trail_prev = self.origin;
			self.guard_chase_timer = time + GUARD_CHASE_GIVEUP;
		}
	}

	if (self.enemy)
		Guard_Fight();
	else
		Guard_Patrol();

	Ally_SendFlags(FALSE);   // delta compare
	NPC_CommitState(self);   // snapshot
};
