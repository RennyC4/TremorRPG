//
// Player-type monster and enemy AI functions are handled here
//

const float AI_IDLE = 0;
const float AI_CHASE = 1;
const float AI_ATTACK = 2;
const float AI_RUNBACK = 3;
const float AI_PATROL = 4;
const float AI_DODGE = 5;
const float AI_RETURN = 6; // dungeon only: walk back to spawn, vulnerable, no heal/reset (never AI_RUNBACK)

// Dungeons are .bsp Quake maps loaded as the node map; the overworld is
// .hmp terrain (Jeremy, 2026-12-15). world.model is the node map itself,
// so this distinguishes a dungeon node from prop .bsps placed on the
// Elderfen heightmap (town/mill/house/bridge are set_prop entities there,
// world.model stays .hmp) - a bandit near town still run-backs.
// Test is NOT-.hmp, same as combat-log/spawn/weather: the original
// == "bsp" version never fired in the mines (goblins still leashed at
// ai_leash_dist*2 = 640 and ran back, Jeremy 2026-12-15), so the cluster
// node evidently does not report world.model with a .bsp suffix.
// Monsters in dungeons never execute run-back: no leash, no heal/reset,
// they keep chasing their target anywhere in the dungeon. When the target
// is gone they walk home in AI_RETURN at half speed, health stays damaged,
// and they can re-aggro on the way.
// Cached on first use: the node map never changes under a running server
// (one map per cluster node), so the substring test only has to run once.
// -1 = not worked out yet. An empty world.model (before the map is up) is
// not cached, so an early call can't poison the cache for the whole run.
var float monster_in_dungeon = -1; // var: a plain initialized global is const in QC

float() Monster_InDungeon =
{
	if (monster_in_dungeon < 0)
	{
		if (!world.model)
			return TRUE; // same answer the substring test gave for ""
		monster_in_dungeon = (!Map_IsWorld());
	}
	return monster_in_dungeon;
};

.float ai_mode;
.float ai_patrolidle;
.float ai_standstill;
.float ai_backup_finished;
.float ai_move_dist;
.float ai_leash_dist; // optional .ent field: combat leash base when set, so a small patrol radius (ai_move_dist) doesn't mean a tiny chase leash. Unset = ai_move_dist, as before
.float ai_doattack;
.float ai_attacktriggered;
.float ai_spot_finished; // can't notice players before this time (set on respawn and after a completed run-back)
.float ai_sight_finished; // next idle/patrol/return sight scan (throttled to 0.25s, see monster_ai_update_state)
.vector ai_snap_origin;   // origin Monster_SnapToGround last settled this monster at
.float ai_snap_valid;     // ai_snap_origin holds a settled spot (skip the trace while still there)
.float ai_voice_finished; // pain-voice throttle (Monster_Voice)
.float ai_idlevoice_finished; // next idle vocalisation check
float() AI_NearestPlayerDist; // defined below (player-origin cache)

// Monster voice (2026-12-23): one set per monster_id, kind 0 sight/aggro,
// 1 attack, 2 pain, 3 death, 4 idle (quiet sight varnt, ATTN_IDLE).
// The .ent noise* fields were wrong for every new enemy (goblins making
// bandit sounds, undead/wolves/spiders making goblin sounds), so the set
// is chosen here by monster_id and cannot drift per-spawn again. Unknown
// ids fall back to their noise* fields. All files precached in sv_main
// worldspawn; credits in data/sound/monsters/CREDITS.txt.
string(entity e) Monster_VoiceSet =
{
	string id = strtolower(e.monster_id);
	if (id == "bandit") return "";
	if (id == "bandit_leader") return "bandit_leader_";
	if (id == "goblin") return "goblin_";
	if (id == "goblin_chief") return "goblin_chief_";
	if (id == "frostfall_monster") return "frost_goblin_";
	if (id == "mire_monster") return "mire_goblin_";
	if (id == "verdant_monster") return "highland_goblin_";
	if (id == "ember_monster") return "marauder_";
	if (id == "sunken_monster") return "raider_";
	if (id == "sunken_boss") return "warden_";
	if (id == "mire_zombie") return "zombie_";
	if (id == "drowned_zombie") return "drowned_zombie_";
	if (id == "frost_skeleton") return "skeleton_";
	if (id == "skeleton_captain") return "skeleton_captain_";
	if (id == "dire_wolf") return "wolf_";
	if (id == "highland_wolf") return "highland_wolf_";
	if (id == "mire_spider") return "spider_";
	if (id == "reach_spider") return "reach_spider_";
	// dungeons (dev/tools/maps/dungeons.py)
	if (id == "crypt_zombie") return "drowned_zombie_";
	if (id == "crypt_skeleton" || id == "tomb_skeleton") return "skeleton_";
	if (id == "crypt_spider" || id == "crypt_brood") return "reach_spider_";
	if (id == "tomb_spider") return "spider_";
	if (id == "crypt_sister" || id == "tomb_king") return "skeleton_captain_";
	if (id == "crypt_abbot") return "warden_";
	if (id == "tomb_raider") return "marauder_";
	if (id == "tomb_zhara") return "bandit_leader_";
	if (id == "tomb_zombie" || id == "tomb_embalmer") return "zombie_";
	// level 41 to 60 (2026-12-27): the Greymoor, the southern Titan Spine, the Titan's Forge
	if (id == "moor_wolf") return "wolf_";
	if (id == "moor_reaver") return "raider_";
	if (id == "moor_wight" || id == "forge_guard") return "skeleton_";
	if (id == "moor_king" || id == "forge_drath") return "skeleton_captain_";
	if (id == "spine_troll") return "highland_goblin_";
	if (id == "spine_krag") return "goblin_chief_";
	if (id == "spine_spider" || id == "forge_spider") return "spider_";
	if (id == "forge_mother") return "reach_spider_";
	if (id == "spine_golem" || id == "forge_titan") return "warden_";
	if (id == "forge_thrall") return "zombie_";
	if (id == "forge_smith") return "marauder_";
	// the Duskmarch and Castle Dracula, level 60 to 100 (2026-12-28, dev/tools/audio/dusk_sounds.py)
	if (id == "dusk_thrall") return "thrall_";
	if (id == "dusk_ghoul") return "ghoul_";
	if (id == "dusk_wraith") return "wraith_";
	if (id == "dusk_bat") return "duskbat_";
	if (id == "dusk_wolf") return "wolf_";
	if (id == "dusk_werewolf") return "werewolf_";
	if (id == "dusk_drowned") return "drowned_zombie_";
	if (id == "dusk_bone") return "boneknight_";
	if (id == "dusk_armor") return "livingarmor_";
	if (id == "dusk_gargoyle") return "gargoyle_";
	if (id == "dusk_vampire") return "vampire_";
	if (id == "dusk_courtier") return "vampiress_";
	if (id == "boss_ulfgrim") return "ulfgrim_";
	if (id == "boss_vesna") return "vesna_";
	if (id == "boss_karel") return "karel_";
	if (id == "boss_gatekeeper") return "gatekeeper_";
	if (id == "boss_archivist") return "archivist_";
	if (id == "boss_flesh") return "unfinished_";
	if (id == "boss_reaper") return "reaper_";
	if (id == "boss_ilona") return "bride1_";
	if (id == "boss_mircalla") return "bride2_";
	if (id == "boss_verena") return "bride3_";
	return "__none__";
};

void(entity e, float kind) Monster_Voice =
{
	string setname = Monster_VoiceSet(e);
	string ev;
	string varnt = "1";
	float vol = 1;
	float attn = ATTN_NORM;
	if (e.giant) // sv_giants.qc
		return;
	if (kind == 2)
	{
		if (e.ai_voice_finished > time)
			return;
		e.ai_voice_finished = time + 1.4;
	}
	if (kind == 1 && random() < 0.35)
		return; // not every swing grunts
	if (setname == "__none__")
	{
		if (kind == 0 || kind == 4)
		{
			if (e.noise)
				sound(e, CHAN_VOICE, e.noise, kind == 4 ? 0.5 : 1, kind == 4 ? ATTN_IDLE : ATTN_NORM);
		}
		else if (kind == 1)
		{
			if (e.noise1)
				sound(e, CHAN_VOICE, e.noise1, 1, ATTN_NORM);
		}
		else if (kind == 2)
		{
			if (e.noise2)
				sound(e, CHAN_VOICE, e.noise2, 1, ATTN_NORM);
		}
		else if (e.noise3)
			sound(e, CHAN_VOICE, e.noise3, 1, ATTN_NORM);
		return;
	}
	if (kind == 0)
		ev = "sight";
	else if (kind == 4)
		ev = "idle"; // its own quieter clips since 2026-12-26, used to be the sight ones
	else if (kind == 1)
		ev = "attack";
	else if (kind == 2)
		ev = "pain";
	else
		ev = "death";
	// two variants of everything for every set (2026-12-26)
	if (random() < 0.5)
		varnt = "2";
	if (kind == 4)
	{
		vol = 0.5;
		attn = ATTN_IDLE;
	}
	sound(e, CHAN_VOICE, strcat("monsters/", setname, ev, varnt, ".wav"), vol, attn);
};

// Monster spellcasting (2026-12-15, Goblin Chief Thorn): opt-in per spawn via
// map/.ent keys, unset = never casts, so bandits/regular goblins are unaffected.
//   "spell_name" "thorn"            which spell: thorn (hits where you stand) or fireball (flies, bursts, sets you on fire)
//   "spell_cooldown" "10"      seconds between casts (0/unset = 10)
//   "spell_range" "460"        max cast distance (0/unset = 460, Thorn trace is 500)
//   "spell_cast_time" "1.6"    telegraphed cast time (0/unset = 1.6)
//   "spell_power_min" "8"      damage roll (existing fields, 0/unset = 8)
//   "spell_power_max" "14"     damage roll (0/unset = 14)
// No mana: the long cooldown + cast time + range band are the anti-spam.
.string spell_name; // "spell" is the player spell array field (sv_defs.qc)
.float spell_cooldown;
.float spell_range;
.float spell_cast_time;
.float spell_cast_finished;    // runtime: > time while a cast is in progress
.float spell_cooldown_finished; // runtime: next cast may start at this time (0 = never cast this life)

// Beast lunge (2026-12-23, Jeremy: dire wolf attack range poor, needs to jump
// at the player and bite): opt-in per spawn, unset = never lunges, so only
// beasts with a Lunge clip use it (wolves now; spiders can opt in later).
//   "lunge" "1"                 enable
//   "lunge_range" "340"         max distance to start (0/unset = 340)
//   "lunge_cooldown" "6"        seconds between lunges (0/unset = 6)
// Telegraph crouch -> traced leap arc -> contact bite -> recovery. The whole
// move plays the model's Lunge clip over LUNGE_TIME seconds (client sync).
.float lunge;
.float lunge_range;
.float lunge_cooldown;
.float lunge_cooldown_finished; // runtime: next lunge may start at this time
.float lunge_state;             // runtime: 0 none, 1 telegraph, 2 leap, 3 recovery
.float lunge_phase_finished;    // runtime: current phase ends at this time
.float lunge_leap_time;         // runtime: leap duration (distance / speed)
.float lunge_hit;               // runtime: bite already fired this leap
.vector lunge_from;             // runtime: leap start origin
.vector lunge_to;               // runtime: leap landing origin (ground)
void(float cooldown) Monster_CancelLunge; // defined with the lunge helpers below
void(entity e) Monster_SnapToGround; // defined below; monster_death needs it

void(float flIsNew) Monster_SendFlags;
void() monster_ai_think;
void() monster_respawn;
void(vector ang) CSEv_DoAttack_Melee_v;
void(vector ang) CSEv_DoAttack_Arrow_v;
void(entity e) NPC_CommitState;
void(string lootfile, vector pos) Spawn_LootChest;
void(entity ent) Fireball_OnFireTick; // "On Fire" DoT tick (sv_magic.qc, included after this file)
void(float damage) Monster_CastFireball; // sv_magic.qc: at self.enemy
void(float damage, vector ang) Cast_Thorn; // player Thorn (sv_magic.qc, included after this file); reused for monster casts

// range values
float	RANGE_CLOSE				= 0;
float	RANGE_MELEE				= 1;
float	RANGE_NEAR				= 2;
float	RANGE_MID				= 3;
float	RANGE_FAR				= 4;

void(entity targ) Player_UpdateCombat =
{
	if (targ.classname != "player") // monsters also fight town guards
		return;

	targ.incombat = TRUE;
	targ.incombat_finished = time + 15;
	self.chase_since = time; // it is attacking: not a stalled chase
};

void() monster_death =
{
	// Killed mid-leap (wolf lunge) or otherwise airborne: land the corpse
	// before anything else. The leap is parametric setorigin with
	// FL_ONGROUND possibly still set, and death zeroing velocity left the
	// body hanging mid-air forever (Jeremy 2026-12-24). Snap drops it to
	// the floor under it (arc height 56 < snap trace 128), or clears
	// FL_ONGROUND over a drop so MOVETYPE_STEP gravity takes it. Loot
	// spawns after, at the landed origin.
	if (self.lunge_state == 2 || !(self.flags & FL_ONGROUND))
	{
		self.movetype = MOVETYPE_STEP;
		self.ai_snap_valid = FALSE;
		Monster_SnapToGround(self);
	}

	if (self.loottable != "")
		Spawn_LootChest(self.loottable, self.origin);

	self.angles_x = 0;
	self.enemy = world; // reset targets
	self.velocity = '0 0 0'; // slide fix
	self.solid = SOLID_NOT;
	self.deadflag = DEAD_DEAD;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;
	self.anistate = ANISTATE_DEATH;
	self.spell_cast_finished = 0; // a cast never outlives the caster
	self.lunge_state = 0; // nor a lunge (corpse already landed above)
	self.lunge_hit = FALSE;

	self.think = monster_respawn;
	self.nextthink = time + self.respawn_finished;
	if (self.summoned != "")
		self.nextthink = 0; // gets up again only when its boss calls (sv_dungeon.qc)
	if (self.summon != "")
		Summon_Dismiss(self.summon);
    Monster_SendFlags(FALSE);    // delta compare
    NPC_CommitState(self);   // snapshot
};

void() PitchToTarget =
{
	if (!self.enemy)
		return;

	makevectors(self.angles);

	vector dir_to_enemy = normalize(self.enemy.origin - self.origin);
	vector forward = v_forward;

	float dot = dotproduct(forward, dir_to_enemy);

	// Define FOV cone — e.g., 90° vision cone = 45° to each side
	float fov_cos = cos(deg2rad(45)); // cos() takes radians, cos(45) was a ~58 degree cone

	if (dot >= fov_cos)
	{
		vector view = vectoangles(self.enemy.origin - self.origin);
		self.angles_x = view_x;
	}
};

// returns 1 if the entity is in front (in sight) of self, used for stealth
float(entity enemy, entity peaking) infront_stealth =
{
	makevectors (peaking.angles);
	vector vec = normalize (enemy.origin - peaking.origin);
	float dot = vec * v_forward;

	if (!enemy.crouch)
		return TRUE;
	else
	{
		float howmuch = ((enemy.skill_stealth * 0.4) * 0.01); // value increases as players stealth stat is increased
		if (enemy.skill_stealth < 25)
			return TRUE; // Put some points into stealth, otherwise you're easily spotted

		if (dot > howmuch)
			return TRUE;
	}
	return FALSE;
};

// Returns TRUE if 'target' is roughly in front of 'self'
float(entity targ) infront =
{
	makevectors (self.angles);
	vector vec = normalize (targ.origin - self.origin);
	float dot = vec * v_forward;
	
	if ( dot > 0.5)
		return TRUE;

	return FALSE;
};

// returns the range categorization of an entity reletive to self
float(entity targ) range =
{
    float r = vlen(self.origin - targ.origin);

    // Use the monster's attack reach directly
    float melee_len = self.attack_length;

    // Fallback for monsters that don't define attack_length
    if (!melee_len || melee_len <= 0)
        melee_len = 64;

    if (r <= 40)
        return RANGE_CLOSE;
    else if (r > 40 && r <= melee_len)
        return RANGE_MELEE;
    else if (r > melee_len && r <= melee_len + 20)
        return RANGE_NEAR;
    else if (r > melee_len + 20 && r < 200)
        return RANGE_MID;
    return RANGE_FAR;
};

// this visible function returns TRUE even if sight line crossed contents (above and below water)
float (entity targ) visible =
{
 	traceline (self.origin, targ.origin, TRUE, self); // "true", see through other monsters

	if (trace_fraction == 1)
 		return TRUE;
	else
	 	return FALSE;
};

// Ranged monsters (bows now, magic later) only attack within this distance.
// Set "attack_range" on the monster in its .ent file, 0 / unset = its sight_range.
.float attack_range;

float() Monster_AttackRange =
{
	if (self.attack_range > 0)
		return self.attack_range;
	if (self.sight_range > 0)
		return self.sight_range;
	return 500;
};

void() monster_ai_attack =
{
	if (self.melee_finished < time && self.stagger_finished < time)
	{
		Monster_Voice(self, 1);
		if (self.enemy)
			Player_UpdateCombat(self.enemy); // flag + timer, not timer alone

		// The hit fires along self.angles (CSEv_DoAttack_Melee_v / _Arrow_v) at ai_doattack.
		// Fast attacks land before the monster could finish turning (a dagger hits 0.04 s in),
		// so face the target exactly as the swing starts. The facing gate in
		// monster_ai_update_state keeps this snap under 30 degrees.
		if (self.enemy)
		{
			if (self.enemy.health > 0)
				self.angles_y = vectoyaw(self.enemy.origin - self.origin);
		}

		if (!self.attack_type)
			self.anistate = ANISTATE_PUNCH;
		else if (self.attack_type == 1)
			self.anistate = ANISTATE_SLASH;
		else if (self.attack_type == 2)
			self.anistate = ANISTATE_STAB;
		else if (self.attack_type == 3)
			self.anistate = ANISTATE_SMASH;
		else if (self.attack_type == 4)
			self.anistate = ANISTATE_ARCHERY;

		// Hit lands at the same point of the clip the client shows (the clip spans one attack_speed)
		self.ai_doattack = time + (self.attack_speed * Weapon_HitFraction(self.main_hand, self.attack_type));
		self.attack_seq = (self.attack_seq + 1) % 256; // tells clients a new attack started

		self.melee_finished = time + self.attack_speed;
	}
	self.think = monster_ai_think;
	self.nextthink = time + 0.1;
};

.float avoid_dir;
.float avoid_time;
.vector last_origin;
.float stuck_time; // time the monster first stopped moving (0 = moving); time-based, see monster_ai_move
.vector stuck_origin; // stuck-detection baseline (NOT last_origin: that is the network dead-zone baseline)

// Monsters move by teleporting (setorigin) from their think, so the engine's MOVETYPE_STEP physics only
// applies gravity while FL_ONGROUND is clear (sv_phys.c WPhys_Physics_Step). Anything that leaves a
// monster above the floor with that flag still set therefore hovers instead of falling, until a later
// ground trace finds the floor and warps it down: the "monster standing in the air, then teleporting
// down" bug. Two rules keep them on the floor - never step off a drop or into a hole, and settle
// properly (drop or flag) whenever the AI places them.

// Can the monster put its feet on 'pos'? TRUE when the floor is at most a small step down, FALSE for a
// ledge, a hole in the heightmap and waist-deep water (the depth that already forces a run-back). Same
// rule the guards walk by (sv_ally_ai.qc Guard_Step).
// The water test must use the DESTINATION floor, not pos itself: pos keeps the
// monster's current height, so stepping down from a bank (pool bank -128) into
// waist-deep water (basin floor -168, water -140) tested a point 24 above the
// BANK, found air, and let the monster drop in - then the basin rim (top -144,
// 24 above the basin floor) is higher than the 18-unit step-up, so it was
// trapped in the pool in AI_RETURN forever. A monster already waist-deep is
// exempt: it is walking ashore (AI_RETURN), and refusing every step whose
// destination floor is still deep would freeze it mid-pool.
float(entity e, vector pos) Monster_CanStepTo =
{
    tracebox(pos + '0 0 18', e.mins, e.maxs, pos - '0 0 48', MOVE_NORMAL, e);
    // A player/monster standing on the monster's own head overlaps the raised start box. Ignore
    // non-world solids in that case: the floor check is about terrain/static geometry, not the
    // character riding above.
    if (trace_startsolid && trace_ent != world)
        tracebox(pos + '0 0 18', e.mins, e.maxs, pos - '0 0 48', MOVE_NOMONSTERS, e);
    if (trace_startsolid)
    {
        // The box already touches the floor (uphill side of a slope) - or
        // the destination hull is inside a wall/rock, which also reports
        // startsolid and used to accept the step, embedding the monster
        // in geometry (Warden-in-the-wall report 2026-12-23). Floor
        // contact only touches the bottom of the box: a hull raised by
        // the step height is clear of the floor but still inside a wall.
        tracebox(pos + '0 0 18', e.mins, e.maxs, pos + '0 0 18', MOVE_NOMONSTERS, e);
        return !trace_startsolid;
    }
    if (trace_fraction >= 1)
    {
        // No floor in reach: normally a ledge / hole. But if this monster is currently perched on
        // a non-world entity (a player or another monster), let it step off and drop instead of
        // freezing on top of that entity forever.
        tracebox(e.origin, e.mins, e.maxs, e.origin - '0 0 2', MOVE_NORMAL, e);
        if (!trace_startsolid && trace_fraction < 1 && trace_ent != world)
            return TRUE;
        return FALSE;
    }
    if (e.waterlevel < 2)
    {
        vector floor_pos = [pos_x, pos_y, trace_endpos_z];
        if (pointcontents(floor_pos + '0 0 24') == CONTENT_WATER)
            return FALSE; // destination floor is waist-deep or deeper
    }
    return TRUE;
};

// Settle the monster onto the floor under it (at most 128 units down) and make FL_ONGROUND / velocity_z
// agree with where it is. With no floor within reach it clears FL_ONGROUND so the engine drops the
// monster instead of leaving it hanging.
void(entity e) Monster_SnapToGround =
{
    // Already settled exactly here: the trace below would only find the same
    // floor again, so skip it. This is the common case - monster_ai_think
    // calls this every 0.1s even for a monster standing still, and
    // monster_ai_move calls it after a step that didn't move. Anything that
    // unsettles the monster still gets the full trace: knockback clears
    // FL_ONGROUND (sv_combat.qc), respawn / run-back arrival move the origin
    // first, and a nonzero velocity_z means it is on its way somewhere.
    if (e.ai_snap_valid)
    {
        if (e.flags & FL_ONGROUND)
        {
            if (e.velocity_z == 0)
            {
                if (e.origin_x == e.ai_snap_origin_x && e.origin_y == e.ai_snap_origin_y && e.origin_z == e.ai_snap_origin_z)
                    return;
            }
        }
    }

    tracebox(e.origin + '0 0 16', e.mins, e.maxs, e.origin - '0 0 128', MOVE_NORMAL, e);

    // A character standing on the monster's head overlaps the raised start box above its feet.
    // That is not terrain: retry against world/static geometry only so the entity above cannot
    // latch the monster to the ground (or freeze it mid-air while someone lands on it).
    if (trace_startsolid && trace_ent != world)
        tracebox(e.origin + '0 0 16', e.mins, e.maxs, e.origin - '0 0 128', MOVE_NOMONSTERS, e);

    if (trace_startsolid)
    {
        // The trace starts inside the terrain: the uphill side of a slope under the 32x32 box. The
        // fraction is 0 then, and assigning it lifted the monster 16 units every think (the old code
        // did exactly that, so it climbed into the air on hills). It is on the floor already - keep it.
        e.flags |= FL_ONGROUND;
        e.velocity_z = 0;
        e.ai_snap_origin = e.origin;
        e.ai_snap_valid = TRUE;
        return;
    }

    if (trace_fraction < 1)
    {
        // Resting on another movable entity (player/monster/box): keep the same separation gap
        // player physics uses, so the lower entity's traces do not start on its solid lower face.
        vector snaporg = trace_endpos;
        float on_entity = (trace_ent != world);
        if (on_entity)
            snaporg_z = snaporg_z + PM_ENTITY_GAP;
        setorigin(e, snaporg);
        e.flags |= FL_ONGROUND;
        e.velocity_z = 0;
        if (on_entity)
        {
            // Do not cache: the supporting entity can move or walk away under us.
            e.ai_snap_valid = FALSE;
        }
        else
        {
            e.ai_snap_origin = e.origin;
            e.ai_snap_valid = TRUE;
        }
        return;
    }

    e.ai_snap_valid = FALSE; // airborne: settle properly once it lands
    e.flags &= ~FL_ONGROUND; // nothing below: fall, don't hover
};

// Two of them in the same place (2027-01-01). Running back to its spot a monster goes through everybody, and after ten seconds it arrives even
// where somebody stands. From then on every step of both started inside the other, was refused, and they stood in each other for good.
// So: whoever finds itself inside another monster, a guard or a chest walks out of it, a small step each think, away from its middle.
.float unstick_next;
#define UNSTICK_STEP 8
void() Monster_Unstick =
{
	entity blocker;
	vector away, dir, pos;
	float i, yaw, dist;

	if (time < self.unstick_next)
		return;
	self.unstick_next = time + 0.5 + random() * 0.3;
	tracebox(self.origin + '0 0 1', self.mins, self.maxs, self.origin + '0 0 1', MOVE_NORMAL, self);
	if (!trace_startsolid)
		return;
	blocker = trace_ent;
	if (blocker == world)
		return;
	if (blocker.classname != "monster" && blocker.classname != "ally" && blocker.classname != "set_chest")
		return; // players walk out by themselves; doors and buildings are not this
	self.unstick_next = time; // go on with the next think until it is out

	away = self.origin - blocker.origin;
	away_z = 0;
	dist = vlen(away);
	if (dist < 1) // exactly in the middle: each takes a way of its own
		yaw = (num_for_edict(self) * 137) % 360;
	else
		yaw = vectoyaw(away);
	for (i = 0; i < 7; i++) // straight away first, then more and more to the side
	{
		float off = ceil(i * 0.5) * 35 * ((i & 1) ? 1 : -1);
		dir = [cos(deg2rad(yaw + off)), sin(deg2rad(yaw + off)), 0];
		pos = self.origin + dir * UNSTICK_STEP;
		tracebox(self.origin + '0 0 18', self.mins, self.maxs, pos + '0 0 18', MOVE_NOMONSTERS, self);
		if (trace_startsolid || trace_fraction < 1)
			continue; // a wall
		if (!Monster_CanStepTo(self, pos))
			continue; // a drop, deep water
		setorigin(self, pos);
		self.ai_snap_valid = FALSE;
		return;
	}
};

// One step of a monster, dist units along dir. Flat ground first, then a stair (18 units), and when it is after somebody the hills players get up
// too (2027-01-02): they walk slopes of 69 degrees (tremor_maxslope 0.35) and pull themselves up on ledges of 58 units, a stair a step was over at 36.
// So one could stand on a steep hill or a rock and cast at leisure. Costs nothing on the flat: the rest is only tried when the step before failed.
// Returns what stopped it (world = the ground, a wall, a drop), or self when the step was made.
#define CLIMB_SLOPE 2.75   // units up for one along
#define CLIMB_LEDGE 58
entity(vector dir, float dist) Monster_TryStep =
{
	vector pos = self.origin + dir * dist;
	entity block = world;
	float up;

	tracebox(self.origin, self.mins, self.maxs, pos, MOVE_NORMAL, self);
	if (trace_fraction == 1 && !trace_startsolid)
	{
		if (Monster_CanStepTo(self, pos))
		{
			self.origin = pos;
			return self;
		}
		// A drop. Down a steep slope or off a rock after somebody who is below: as far as the ground is found again (Monster_SnapToGround)
		if (!self.enemy || self.enemy.origin_z > self.origin_z - 24)
			return world;
		tracebox(pos, self.mins, self.maxs, pos - '0 0 110', MOVE_NOMONSTERS, self);
		if (trace_startsolid || trace_fraction == 1)
			return world;
		if (self.waterlevel < 2 && pointcontents(trace_endpos + '0 0 24') == CONTENT_WATER)
			return world;
		self.origin = trace_endpos;
		return self;
	}
	if (trace_ent != world)
		block = trace_ent;

	// Waist-deep in water the step-up is taller: pool rims/banks can sit
	// 24 above the basin floor (mines pool rim -144 over floor -168),
	// more than the normal 18 step, which trapped returning monsters in
	// the basin. Only while already deep, so dry-land climbing is unchanged.
	up = (self.waterlevel >= 2) ? 32 : 18;
	pos = self.origin + [0, 0, up];
	tracebox(pos, self.mins, self.maxs, pos + dir * dist, MOVE_NORMAL, self);
	if (trace_fraction == 1 && !trace_startsolid)
	{
		if (Monster_CanStepTo(self, pos + dir * dist))
		{
			self.origin = pos + dir * dist;
			return self;
		}
	}

	// Up a steep hill, more slowly. Only after somebody, and not over somebody's head
	if (!self.enemy || block != world)
		return block;
	if (self.ai_mode == AI_DODGE || self.ai_retreat_until > time)
		return block;
	dist = max(8, dist * 0.55);
	up = dist * CLIMB_SLOPE + 6;
	if (self.enemy.origin_z > self.origin_z + 24)
		if (!Monster_InDungeon())
			up = max(up, CLIMB_LEDGE); // he is up there: a rock or a low wall is no help either
	tracebox(self.origin + '0 0 2', self.mins, self.maxs, self.origin + [0, 0, up], MOVE_NORMAL, self);
	if (trace_startsolid)
		tracebox(self.origin + '0 0 18', self.mins, self.maxs, self.origin + [0, 0, up], MOVE_NORMAL, self); // the box is in the slope
	if (trace_startsolid)
		return block;
	pos = trace_endpos;
	tracebox(pos, self.mins, self.maxs, pos + dir * dist, MOVE_NORMAL, self);
	if (trace_startsolid || trace_fraction < 0.5)
		return block;
	pos = trace_endpos;
	tracebox(pos, self.mins, self.maxs, [pos_x, pos_y, self.origin_z - 18], MOVE_NORMAL, self);
	if (trace_startsolid || trace_fraction == 1)
		return block;
	if (trace_ent != world || trace_plane_normal_z < 0.33) // steeper than a player can stand on
		return block;
	if (Monster_InDungeon() && trace_plane_normal_z > 0.95 && trace_endpos_z > self.origin_z + 24)
		return block; // a ledge, not a slope: their furniture keeps its use
	self.origin = trace_endpos;
	return self;
};

float() monster_ai_move =
{
	if (self.blocking)
		return 0;
	if (self.stagger_finished > time)
		return 0;
	if (self.melee_finished > time && self.ai_mode != AI_DODGE) // dodging overrides the attack root
		return 0;

    vector dir;

    // horizontal direction based on facing
    dir = [cos(deg2rad(self.angles_y)), sin(deg2rad(self.angles_y)), 0];
    dir.z = 0;
    if (self.ai_retreat_until > time)
        dir = dir * -1; // archer backpedal: keep facing the target, step away

    float move_dist = self.speed * Undead_SpeedMul(self); // slower by day (sv_customdefs.qc)
    if (self.ai_mode == AI_PATROL)
        move_dist *= 0.25;
    else if (self.ai_mode == AI_RETURN)
        move_dist *= 0.5; // dungeon walk home: slower than a chase, still purposeful
    else if (self.ai_mode == AI_DODGE)
        move_dist *= 0.3; // dodge roll: 0.3 * speed per 0.1s think, ~60 units over the 0.8s dodge.
        // Was 0.75 (~19 units per think, ~150-170 total): the roll carried the monster
        // far past the player instead of a short sidestep.

    vector newpos = self.origin + dir * move_dist;

    // --- Initialize avoidance memory ---
    if (!self.avoid_dir)
    {
        self.avoid_dir = (random() < 0.5) ? 1 : -1; // 1 = left, -1 = right
        self.avoid_time = 0;
    }

    // Straight on, else round it. Once round something it keeps to that side for a while: it used to change sides with every think and danced on the spot
    entity block = self;
    float side, off, tries;
    if (time > self.avoid_time)
        block = Monster_TryStep(dir, move_dist);
    else // on its way round: as little to the side as goes, but not back into it at once
    {
        block = world;
        tracebox(self.origin + '0 0 18', self.mins, self.maxs, self.origin + '0 0 18' + dir * (move_dist * 2.5), MOVE_NORMAL, self);
        if (trace_fraction == 1 && !trace_startsolid)
            block = Monster_TryStep(dir, move_dist);
    }
    if (block != self)
    {
        float crowd = (block != world && (block.classname == "player" || block.classname == "monster" || block.classname == "ally"));
        if (self.ai_retreat_until > time || self.ai_mode == AI_DODGE)
            crowd = TRUE; // (it walks backwards, or rolls: one try)
        side = self.avoid_dir;
        for (tries = 1; tries <= (crowd ? 1 : 4); tries++)
        {
            off = (tries == 4) ? -45 : 35 * tries; // 35, 70, 105 to its side, then the other one
            off *= side;
            dir = [cos(deg2rad(self.angles_y + off)), sin(deg2rad(self.angles_y + off)), 0];
            if (self.ai_retreat_until > time)
                dir = dir * -1;
            if (Monster_TryStep(dir, move_dist) == self)
            {
                if (self.ai_retreat_until <= time)
                    self.angles_y += off;
                if (tries == 4)
                    self.avoid_dir = -side;
                self.avoid_time = time + (crowd ? 0.3 : 0.8);
                block = self;
                break;
            }
        }
        if (block != self)
            self.avoid_dir = -side; // nothing there: the other side next time
    }

    // --- Snap to ground ---
    // Never trust a bare fraction here: on a steep slope the trace can start inside the terrain, and the
    // old assignment then lifted the monster 16 units per think. The helper also flags it airborne when
    // there is no floor in reach, so the engine drops it instead of letting it hover.
    Monster_SnapToGround(self);

    // --- Stuck detection ---
    // Own baseline (stuck_origin), NOT last_origin: that field is the network
    // dead-zone baseline and only updates when Monster_SendFlags actually sends
    // a position, so it is not a per-think baseline. The clock is time-based
    // (stuck_time = when the monster first stopped moving) instead of adding
    // 0.05 per call: the think runs every 0.1 s, so the old 0.5 s threshold
    // really meant ~1.0 s of being stuck.
    if (!self.last_origin)
        self.last_origin = self.origin;
    if (!self.stuck_origin)
        self.stuck_origin = self.origin;

    if (vlen(self.origin - self.stuck_origin) < 1) // very small movement
    {
        if (!self.stuck_time)
            self.stuck_time = time; // first stuck think: start the clock
        else if (time - self.stuck_time > 0.5) // stuck for >0.5s
        {
            // Force a random turn to get unstuck - unless what blocks it is the target it is facing
            // at melee range (the player's body, not a wall). Spinning away there only turned the
            // monster around right before its next swing, so it attacked in a random direction.
            // In reach it just keeps facing the target (TurnToTarget in monster_ai_update_state).
            if (!self.enemy)
                self.angles_y = anglemod(self.angles_y + random_range(-180, 180)); // random() takes no range, random(-180, 180) only turned 0..1 degrees
            else if (vlen(self.enemy.origin - self.origin) > max(self.attack_length, 64) || !infront(self.enemy))
                self.angles_y = anglemod(self.angles_y + random_range(-180, 180));
            self.stuck_time = 0;
        }
    }
    else
        self.stuck_time = 0; // reset clock if moving

    self.stuck_origin = self.origin; // baseline for next think

    setorigin(self, self.origin);
	touchtriggers(self, self.origin);

    return 1; // move successful
};

// main monster ai execution function
.float impact_frame;
// Is there room to dodge towards this yaw? Follows the ground the way monster_ai_move does
// (heightmap terrain is rarely flat): short steps with an 18 unit step-up, then settle back onto
// the ground. Walls, players and monsters block it, and so do big drops and water.
float(float yaw) monster_dodge_clear =
{
	vector dir = [cos(deg2rad(yaw)), sin(deg2rad(yaw)), 0];
	vector pos = self.origin;
	vector up = '0 0 18'; // same step height as monster_ai_move

	float dist = self.speed * 0.3 * 4; // about half of the full dodge distance (~60 units over 0.8s)
	if (dist < 32)
		dist = 32;

	float steps = 4;
	float step_len = dist / steps;
	float s;

	for (s = 0; s < steps; s++)
	{
		// forward, raised by the step height so slopes and small bumps don't block
		tracebox(pos + up, self.mins, self.maxs, pos + up + dir * step_len, MOVE_NORMAL, self);
		if (trace_fraction < 1 || trace_startsolid)
			return FALSE;

		// back down onto the ground, a drop bigger than this counts as a ledge
		vector ahead = trace_endpos;
		tracebox(ahead, self.mins, self.maxs, ahead - up - '0 0 64', MOVE_NORMAL, self);
		if (trace_fraction == 1 || trace_startsolid)
			return FALSE;

		pos = trace_endpos;

		// monsters retreat from water, don't dodge into it
		if (pointcontents(pos + '0 0 24') == CONTENT_WATER)
			return FALSE;
	}

	return TRUE;
};

// ---- Monster spellcasting helpers ----
// Defaults live here so a spawn only needs "spell_name" "thorn" to work; the chief
// sets every key explicitly in the map so tuning is visible in the generator.
#define MONSTER_SPELL_MIN_RANGE 96  // closer than this it melees instead of casting (was 160: a player closing to melee before the warmup ended meant no cast all fight, Jeremy 2026-12-15)
#define MONSTER_SPELL_WARMUP 1      // grace after first entering the cast band (was 3: fight was in melee before it expired, chief never cast)
#define MONSTER_SPELL_INTERRUPT_COOLDOWN 5 // stagger/guard-break interrupt reward
#define MONSTER_SPELL_FIZZLE_COOLDOWN 3    // lost LOS / outran the range at fire time

float() Monster_SpellCooldown =
{
	if (self.spell_cooldown > 0)
		return self.spell_cooldown;
	return 10;
};

float() Monster_SpellRange =
{
	if (self.spell_range > 0)
		return self.spell_range;
	return 460;
};

float() Monster_SpellCastTime =
{
	if (self.spell_cast_time > 0)
		return self.spell_cast_time;
	return 1.6;
};

// Cancel an in-progress cast (interrupt, run-back, lost target). The cooldown
// still applies so interrupting is a reward, not a permanent lockout.
void(float cooldown) Monster_CancelCast =
{
	if (self.spell_cast_finished > time)
		self.spell_cooldown_finished = time + cooldown;
	self.spell_cast_finished = 0;
};

// Drop the current target and head home. Overworld: classic run-back
// (noclip, invulnerable, full heal). Dungeon (.bsp): AI_RETURN walk home,
// vulnerable, health stays damaged, re-aggro possible on the way.
void() Monster_GiveUpTarget =
{
	if (self.giant) // has its own rules (sv_giants.qc)
	{
		self.enemy = world;
		return;
	}
	Monster_CancelCast(MONSTER_SPELL_FIZZLE_COOLDOWN);
	Monster_CancelLunge(MONSTER_SPELL_FIZZLE_COOLDOWN);
	self.angles_x = 0;
	self.oldenemy = self.enemy;
	self.enemy = world;
	// A stagger/block must never carry into the trip home: the stagger
	// branch returns before run-back movement, so a staggered run-back
	// monster stood dizzy and invulnerable while hits refreshed it.
	self.stagger_finished = 0;
	self.blocking = FALSE;
	if (Monster_InDungeon())
		self.ai_mode = AI_RETURN;
	else
	{
		self.ai_mode = AI_RUNBACK;
		self.takedamage = DAMAGE_NO; // invulnerable from give-up, not just once movement starts
		self.alpha = 0.25;
		self.effects |= EF_ADDITIVE;
		// Runback full-heals: attacker credit from the abandoned fight is
		// spent, clear it so it cannot pay out on a later kill.
		self.guard_damage = 0;
		{
			float ai;
			for (ai = 0; ai < 8; ai++)
			{
				self.attackers[ai] = world;
				self.attacker_damage[ai] = 0;
				self.attacker_time[ai] = 0;
				self.attacker_name[ai] = "";
				self.overflow_attackers[ai] = world;
				self.overflow_damage[ai] = 0;
				self.overflow_time[ai] = 0;
				self.overflow_name[ai] = "";
			}
		}
	}
	self.avoid_dir = 0;
	self.avoid_time = 0;
	self.anistate = ANISTATE_RUN;
};

// Does monster m, which has player p as its target, still make this combat? (music, regeneration, the combat flag)
float(entity m, entity p) Monster_StillFighting =
{
	if (m.chase_stalled)
		return FALSE;
	if (vlen(m.origin - p.origin) > HUNT_MUSIC_DIST && m.fight_time + HUNT_MUSIC_TIME < time)
		return FALSE;
	return TRUE;
};

// Every think with a target: is this chase still going anywhere? (CHASE_STALL_*, sv_customdefs.qc)
void() Monster_ChaseCheck =
{
	if (self.enemy != self.chase_target || self.fight_time + LEASH_FIGHT_TIME > time
		|| vlen(self.origin - self.chase_org) > CHASE_STALL_MOVE || vlen(self.enemy.origin - self.origin) < 100)
	{
		self.chase_target = self.enemy;
		self.chase_org = self.origin;
		self.chase_since = time;
	}
	self.chase_stalled = (time - self.chase_since > CHASE_STALL_TIME);
	if (self.chase_stalled && !Monster_InDungeon() && self.ai_mode != AI_RUNBACK)
		Monster_GiveUpTarget();
};

// Make monster m give up its target (self is swapped, Monster_GiveUpTarget works on self)
void(entity m) Monster_DropTarget =
{
	entity oldself = self;
	self = m;
	Monster_GiveUpTarget();
	self = oldself;
};

// The player sat down at a bonfire (bonfire_use, sv_npc.qc): everything that was after them gives up right now
void(entity p) Monster_ForgetPlayer =
{
	entity m;

	for (m = world; (m = find(m, classname, "monster")); )
	{
		if (m.enemy != p)
			continue;
		if (m.health <= 0 || m.deadflag != DEAD_NO)
			continue;
		Monster_DropTarget(m);
		m.oldenemy = world;
		m.goalentity = world;
	}
};

// Dungeon empty-reset (Jeremy, 2026-12-17): when the last logged-in
// player leaves a dungeon node (exit portal transfer, disconnect, or
// logout-to-select - all reach here via ClientDisconnect /
// CSEv_LogoutToSelect in sv_player.qc), warp every ALIVE monster back
// to its spawn spot instead of leaving it wherever the fight dragged
// it (AI_RETURN walking home, stuck on geometry, camped at the exit).
// Dead monsters are untouched: corpses and respawn timers run as
// normal, nothing resurrects. Health is preserved - this is a warp,
// not a heal/reset - so a half-killed Chief is still half-killed when
// the next player comes in, just back at his post. Aggro and combat
// state are cleared so nothing re-chases a stale target on re-entry.
void(entity leaving) Dungeon_ResetIfEmpty =
{
	entity p;
	entity m;
	entity oldself;

	if (!Monster_InDungeon())
		return;

	// Anyone else still in here? The leaving player is excluded by
	// identity, so callers may invoke this before or after clearing
	// their loggedin/classname.
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (p != leaving)
		{
			if (p.loggedin)
				return; // dungeon not empty
		}
	}

	Dracula_Reset(); // the raid has gone: he sits down again
	oldself = self;
	for (m = world; (m = find(m, classname, "monster")); )
	{
		if (m.health <= 0)
			continue; // dead stay dead, respawn timer untouched
		if (m.giant)
			continue; // Dracula: has just been put back
		if (m.summoned != "")
		{
			self = m;
			Summon_LieDown(); // called up by a boss: back to the floor
			continue;
		}
		if (m.deadflag != DEAD_NO)
			continue;

		self = m;
		Monster_CancelCast(0);
		Monster_CancelLunge(0);
		setorigin(m, m.saveorigin);
		m.angles = m.saveangles;
		m.idealangles_y = m.saveangles_y;
		m.velocity = '0 0 0';
		m.enemy = world;
		m.oldenemy = world;
		m.ai_mode = AI_IDLE;
		m.anistate = ANISTATE_NONE;
		m.blocking = FALSE;
		m.stagger_finished = 0;
		m.melee_finished = 0;
		m.ai_doattack = 0;
		m.ai_attacktriggered = FALSE;
		m.ai_dodge = FALSE;
		m.dodge_finished = 0;
		m.avoid_dir = 0;
		m.avoid_time = 0;
		m.alpha = 1;
		m.effects &= ~EF_ADDITIVE;
		m.solid = SOLID_SLIDEBOX;
		m.takedamage = DAMAGE_AIM;
		m.ai_standstill = time + 4 + random()*4;
		m.ai_snap_valid = FALSE; // origin moved: settle from saveorigin
		Monster_SnapToGround(m);
		Monster_SendFlags(FALSE);
		NPC_CommitState(m);
	}
	self = oldself;
};

// Try to start a cast at the current enemy. Returns TRUE when the cast started
// (caller skips melee/chase this think). All anti-spam gates live here: spell
// set, player target, cooldown ready, range band, line of sight, facing.
float(float dist) Monster_TryStartCast =
{
	if (self.spell_name != "thorn" && self.spell_name != "fireball")
		return FALSE;
	if (!self.enemy)
		return FALSE;
	if (self.enemy.classname != "player")
		return FALSE;
	if (self.blocking)
		return FALSE;
	if (dist < MONSTER_SPELL_MIN_RANGE || dist > Monster_SpellRange())
		return FALSE;
	if (!visible(self.enemy))
		return FALSE;
	if (fabs(angle_diff(self.angles_y, vectoyaw(self.enemy.origin - self.origin))) >= 45)
		return FALSE;

	// First time in the band this life: arm the warmup instead of opening with
	// a cast the moment the player steps into range.
	if (!self.spell_cooldown_finished)
	{
		self.spell_cooldown_finished = time + MONSTER_SPELL_WARMUP;
		return FALSE;
	}
	if (self.spell_cooldown_finished > time)
		return FALSE;

	self.spell_cast_finished = time + Monster_SpellCastTime();
	self.anistate = ANISTATE_CASTTARGET;
	self.attack_seq = (self.attack_seq + 1) % 256; // restart the cast gesture client-side
	self.ai_attacktriggered = TRUE; // no stale melee hit may fire out of the cast
	self.ai_doattack = time;
	self.ai_mode = AI_ATTACK;
	Player_UpdateCombat(self.enemy);

	// Telegraph: charging sound + particles, same language as player casts.
	sound(self, CHAN_VOICE, "magic/casting.wav", 1, ATTN_NORM);
	pointparticles(PART_MAGIC_CASTING, self.origin + '0 0 32');
	return TRUE;
};

// Advance an in-progress cast. Returns TRUE while casting (caller returns:
// rooted, no dodge/block/melee until it fires or is interrupted). Stagger
// interrupts before this runs (see monster_ai_update_state stagger branch).
float() Monster_UpdateCast =
{
	// 0 = no cast in progress. (Was `<= time`, which made the fire code below
	// unreachable: while casting, time < finished returned TRUE, and the think
	// the cast completed returned FALSE here, so Thorn never fired.)
	if (!self.spell_cast_finished)
		return FALSE;

	// Target gone mid-cast: fizzle on the short cooldown.
	if (!self.enemy || self.enemy.health <= 0 || self.enemy.deadflag == DEAD_DEAD || self.enemy.bonfire == TRUE)
	{
		Monster_CancelCast(MONSTER_SPELL_FIZZLE_COOLDOWN);
		self.anistate = ANISTATE_NONE;
		return TRUE;
	}

	self.anistate = ANISTATE_CASTTARGET;
	TurnToTarget(self.turn_speed / 2); // track slowly, sidestepping still breaks the shot

	if (time < self.spell_cast_finished)
		return TRUE;

	// Fire time. Re-check range/LOS: breaking line of sight or outrunning the
	// range during the telegraph fizzles the cast (short cooldown).
	float dist = vlen(self.enemy.origin - self.origin);
	self.spell_cast_finished = 0;
	if (dist > Monster_SpellRange() + 60 || !visible(self.enemy))
	{
		self.spell_cooldown_finished = time + MONSTER_SPELL_FIZZLE_COOLDOWN;
		self.anistate = ANISTATE_NONE;
		return TRUE;
	}

	// Aim exactly at the target's mid-body from the Thorn source height, then
	// reuse the player spell: same trace, armor/spell-resist/block/parry
	// handling, sounds and particles. Monster skill_offensivemagic is 0, so
	// the damage is the spawn's spell_power roll, nothing added.
	vector source = self.origin + '0 0 32';
	self.angles = vectoangles((self.enemy.origin + '0 0 28') - source);
	float dmg_min = self.spell_power_min > 0 ? self.spell_power_min : 8;
	float dmg_max = self.spell_power_max > 0 ? self.spell_power_max : 14;
	if (self.spell_name == "fireball")
		Monster_CastFireball(ceil(random_range(dmg_min, dmg_max)));
	else
		Cast_Thorn(ceil(random_range(dmg_min, dmg_max)), '0 0 0');

	self.spell_cooldown_finished = time + Monster_SpellCooldown();
	self.melee_finished = time + 0.6; // recovery root, cast gesture holds
	self.ai_attacktriggered = TRUE;
	self.ai_doattack = time;
	Player_UpdateCombat(self.enemy);
	return TRUE;
};

// ---- Beast lunge helpers ----
// Telegraph 0.45s (crouch, slow tracking: strafing breaks the aim), leap
// 0.5s along a traced arc, bite on contact/landing, then rooted recovery
// (longer on a miss, so whiffing is punishable). Phases sum to ~1.5s, the
// length the client plays the Lunge clip over. Cooldown + range band +
// telegraph are the anti-spam; the leap itself is committed (no homing).
#define LUNGE_TELEGRAPH_TIME 0.45
#define LUNGE_LEAP_TIME 0.5
#define LUNGE_ARC_HEIGHT 56
#define LUNGE_RECOVERY_HIT 0.4
#define LUNGE_RECOVERY_MISS 0.65
#define LUNGE_BITE_RADIUS 68
#define LUNGE_DAMAGE_MULT 1.25

float() Monster_LungeRange =
{
	if (self.lunge_range > 0)
		return self.lunge_range;
	return 340;
};

float() Monster_LungeCooldown =
{
	if (self.lunge_cooldown > 0)
		return self.lunge_cooldown;
	return 6;
};

// Cancel a lunge (stagger interrupt, give-up, death, respawn). The cooldown
// still applies so interrupting the telegraph is a reward, not a lockout.
void(float cooldown) Monster_CancelLunge =
{
	if (!self.lunge_state)
		return;
	if (self.lunge_state == 2)
		Monster_SnapToGround(self); // interrupted mid-leap: land where we are
	self.lunge_state = 0;
	self.lunge_hit = FALSE;
	if (self.lunge_cooldown_finished < time + cooldown)
		self.lunge_cooldown_finished = time + cooldown;
};

// Landing spot for a leap at the enemy: stop a body-length short of them,
// seated on the floor there. Returns FALSE (no lunge) when there is no
// standable, dry floor near the enemy's height (ledge, deep water, roof).
float(vector dir) Monster_LungeLanding =
{
	vector land = self.enemy.origin - dir * 44;
	tracebox(land + '0 0 64', self.mins, self.maxs, land - '0 0 128', MOVE_NOMONSTERS, self);
	if (trace_startsolid || trace_fraction >= 1)
		return FALSE;
	land_z = trace_endpos_z;
	if (land_z > self.origin_z + 96)
		return FALSE; // target up on a ledge/roof: chase, don't leap into the wall
	if (land_z < self.origin_z - 160)
		return FALSE; // target far below: no cliff-diving lunges
	if (pointcontents(land + '0 0 24') == CONTENT_WATER)
		return FALSE; // waist-deep landing
	self.lunge_to = land;
	return TRUE;
};

// Is the leap arc from 'from' to lunge_to clear of walls/trees/props?
// Sampled hull traces along the arc (players/monsters ignored: the bite
// contact check handles bodies). This is the no-clipping-through-walls gate,
// checked before the telegraph and again at leap start.
float(vector from) Monster_LungePathClear =
{
	vector prev = from;
	float i;
	for (i = 1; i <= 5; i++)
	{
		float t = i / 5;
		vector pos = from + (self.lunge_to - from) * t;
		pos_z = pos_z + sin(t * 3.14159265) * LUNGE_ARC_HEIGHT;
		tracebox(prev, self.mins, self.maxs, pos, MOVE_NOMONSTERS, self);
		if (trace_startsolid || trace_fraction < 1)
			return FALSE;
		prev = pos;
	}
	return TRUE;
};

// Fire the bite through the normal melee pipeline (armor/block/parry/sounds
// all apply), with the lunge damage bonus and a slightly longer reach so a
// contact at the edge of the bite radius still connects. Synchronous, so
// the borrowed fields are restored before anything else can read them.
void() Monster_LungeBite =
{
	self.lunge_hit = TRUE;
	if (!self.enemy)
		return;
	if (self.enemy.health <= 0)
		return;
	self.angles_y = vectoyaw(self.enemy.origin - self.origin);
	Monster_Voice(self, 1);
	float save_len = self.attack_length;
	float save_min = self.attack_power_min;
	float save_max = self.attack_power_max;
	self.attack_length = LUNGE_BITE_RADIUS + 16;
	self.attack_power_min = ceil(save_min * LUNGE_DAMAGE_MULT);
	self.attack_power_max = ceil(save_max * LUNGE_DAMAGE_MULT);
	CSEv_DoAttack_Melee_v(self.angles);
	self.attack_length = save_len;
	self.attack_power_min = save_min;
	self.attack_power_max = save_max;
	if (self.enemy)
		Player_UpdateCombat(self.enemy);
};

// Try to start a lunge at the current enemy. Returns TRUE when the
// telegraph started (caller skips melee/chase this think).
float(float dist) Monster_TryStartLunge =
{
	if (!self.lunge)
		return FALSE;
	if (self.lunge_state)
		return FALSE;
	if (!self.enemy)
		return FALSE;
	if (self.blocking)
		return FALSE;
	if (self.waterlevel >= 2)
		return FALSE;
	if (!(self.flags & FL_ONGROUND))
		return FALSE;
	float min_range = self.attack_length + 90;
	if (min_range < 170)
		min_range = 170;
	if (dist < min_range || dist > Monster_LungeRange())
		return FALSE;
	if (fabs(self.enemy.origin_z - self.origin_z) > 96)
		return FALSE;
	if (!visible(self.enemy))
		return FALSE;
	if (fabs(angle_diff(self.angles_y, vectoyaw(self.enemy.origin - self.origin))) >= 30)
		return FALSE;
	if (self.lunge_cooldown_finished > time)
		return FALSE;

	vector dir = self.enemy.origin - self.origin;
	dir_z = 0;
	dir = normalize(dir);
	if (!Monster_LungeLanding(dir))
	{
		self.lunge_cooldown_finished = time + 1; // bad landing: retry shortly, keep chasing
		return FALSE;
	}
	if (!Monster_LungePathClear(self.origin))
	{
		self.lunge_cooldown_finished = time + 1; // wall/tree in the arc: chase around instead
		return FALSE;
	}

	self.lunge_state = 1;
	self.lunge_hit = FALSE;
	self.lunge_phase_finished = time + LUNGE_TELEGRAPH_TIME;
	self.anistate = ANISTATE_LUNGE;
	self.attack_seq = (self.attack_seq + 1) % 256; // restart the Lunge clip client-side
	self.ai_attacktriggered = TRUE; // no stale melee hit may fire out of the lunge
	self.ai_doattack = time;
	self.ai_mode = AI_ATTACK;
	Player_UpdateCombat(self.enemy);
	Monster_Voice(self, 0); // snarl telegraph (sight set, full volume)
	return TRUE;
};

// Advance an in-progress lunge. Returns TRUE while lunging (caller returns:
// no dodge/block/melee/movement until it lands and recovers). Stagger
// interrupts before this runs (see monster_ai_update_state stagger branch).
float() Monster_UpdateLunge =
{
	if (!self.lunge_state)
		return FALSE;

	// Target gone mid-lunge: land/recover where we are, short cooldown.
	if (!self.enemy || self.enemy.health <= 0 || self.enemy.bonfire == TRUE)
	{
		Monster_CancelLunge(2);
		self.anistate = ANISTATE_NONE;
		return TRUE;
	}

	self.anistate = ANISTATE_LUNGE;
	self.ai_mode = AI_ATTACK;

	if (self.lunge_state == 1) // telegraph: crouch, track slowly
	{
		TurnToTarget(self.turn_speed / 2);
		if (time < self.lunge_phase_finished)
			return TRUE;
		// Leap start: aim is locked here (no homing after this). Re-check
		// the landing/arc against where the target actually is now; a
		// target that broke line of sight or got a wall between us makes
		// the beast whiff in place instead of clipping through.
		vector dir = self.enemy.origin - self.origin;
		dir_z = 0;
		if (vlen(dir) < 1)
			dir = [cos(deg2rad(self.angles_y)), sin(deg2rad(self.angles_y)), 0];
		else
			dir = normalize(dir);
		self.angles_y = vectoyaw(dir);
		self.lunge_from = self.origin;
		if (!Monster_LungeLanding(dir) || !Monster_LungePathClear(self.origin))
		{
			self.lunge_state = 3;
			self.lunge_phase_finished = time + LUNGE_RECOVERY_MISS;
			self.melee_finished = self.lunge_phase_finished;
			self.lunge_cooldown_finished = time + Monster_LungeCooldown();
			return TRUE;
		}
		self.lunge_state = 2;
		self.lunge_leap_time = LUNGE_LEAP_TIME;
		self.lunge_phase_finished = time + LUNGE_LEAP_TIME;
		self.flags &= ~FL_ONGROUND;
		self.velocity = '0 0 0';
		self.ai_snap_valid = FALSE;
		sound(self, CHAN_AUTO, "jump.wav", 0.7, ATTN_NORM);
		self.nextthink = time + 0.05;
		return TRUE;
	}

	if (self.lunge_state == 2) // leap: parametric arc, hull-traced per step
	{
		float t = 1 - (self.lunge_phase_finished - time) / self.lunge_leap_time;
		if (t < 0)
			t = 0;
		if (t > 1)
			t = 1;
		vector pos = self.lunge_from + (self.lunge_to - self.lunge_from) * t;
		pos_z = pos_z + sin(t * 3.14159265) * LUNGE_ARC_HEIGHT;
		tracebox(self.origin, self.mins, self.maxs, pos, MOVE_NOMONSTERS, self);
		if (trace_startsolid || trace_fraction < 1)
		{
			// Something moved into the arc (door, prop): stop short of it,
			// drop to the floor, miss recovery. Never clip through.
			if (!trace_startsolid)
				setorigin(self, trace_endpos);
			Monster_SnapToGround(self);
			self.lunge_state = 3;
			self.lunge_phase_finished = time + LUNGE_RECOVERY_MISS;
			self.melee_finished = self.lunge_phase_finished;
			self.lunge_cooldown_finished = time + Monster_LungeCooldown();
			return TRUE;
		}
		setorigin(self, pos);
		self.ai_snap_valid = FALSE;

		// Bite on contact, once, mid-leap
		if (!self.lunge_hit)
		{
			vector d = self.enemy.origin - self.origin;
			float hd = sqrt(d_x * d_x + d_y * d_y);
			if (hd < LUNGE_BITE_RADIUS)
			{
				if (fabs(d_z) < 64)
					Monster_LungeBite();
			}
		}

		if (t < 1)
		{
			self.nextthink = time + 0.05;
			return TRUE;
		}
		// Landing
		setorigin(self, self.lunge_to);
		Monster_SnapToGround(self);
		if (!self.lunge_hit)
		{
			vector d2 = self.enemy.origin - self.origin;
			float hd2 = sqrt(d2_x * d2_x + d2_y * d2_y);
			if (hd2 < LUNGE_BITE_RADIUS + 12)
			{
				if (fabs(d2_z) < 64)
					Monster_LungeBite();
			}
		}
		self.lunge_state = 3;
		if (self.lunge_hit)
			self.lunge_phase_finished = time + LUNGE_RECOVERY_HIT;
		else
			self.lunge_phase_finished = time + LUNGE_RECOVERY_MISS;
		self.melee_finished = self.lunge_phase_finished;
		self.lunge_cooldown_finished = time + Monster_LungeCooldown();
		return TRUE;
	}

	// Recovery: rooted, punishable, clip tail plays out
	if (time < self.lunge_phase_finished)
		return TRUE;
	self.lunge_state = 0;
	self.lunge_hit = FALSE;
	self.anistate = ANISTATE_NONE;
	self.ai_mode = AI_CHASE;
	return TRUE;
};

void() monster_ai_update_state =
{
	// A monster killed mid-think must never run AI: route it to its death routine
	// instead of letting the attack logic steal the think slot back. This closes the
	// steal for any damage source that kills inside the monster's own think, not
	// just the burn tick (and the runback-blocked branch below, which also resets
	// think to monster_ai_think).
	if (self.health <= 0 || self.deadflag == DEAD_DEAD)
	{
		self.think = monster_death;
		self.nextthink = time;
		return;
	}

	makevectors(self.angles);

	if (self.ai_mode == AI_DODGE)
	{
		// Hit after the dodge's invulnerability ran out: end the dodge so the stagger takes over,
		// otherwise it would stay frozen in the dodge pose (movement is blocked while staggered)
		if (self.stagger_finished > time)
		{
			self.angles_y = self.dodge_angle;
			self.ai_mode = AI_CHASE;
			self.ai_dodge = FALSE;
			self.dodge_finished = time;
			self.nextthink = time + 0.1;
			return;
		}

		// dodge is over, back to fighting. Checked BEFORE moving: the old order
		// moved first and ended the dodge after, so the monster took one extra
		// slide step after the dodge duration had already expired.
		if (self.dodge_finished < time && self.ai_dodge)
		{
			self.ai_attacktriggered = TRUE; 	// important: remove incoming attack logic
			self.ai_doattack = time - 0.25; 	// important: remove incoming attack logic

			self.angles_y = self.dodge_angle; // restore angle
			self.ai_mode = AI_CHASE;
			self.anistate = ANISTATE_NONE;
			self.ai_dodge = FALSE;
			self.nextthink = time + 0.1;
			return;
		}

		if (self.dodge_finished < time && !self.ai_dodge)
		{
			self.dodge_angle = self.angles_y; // store angle

			// pick random direction to dodge in
			self.dodgedir = min(2, floor(random() * 3)); // 3 directions (0 = back, 1 = left, 2 = right). Was ceil(), which gave 1..3: never back, right twice as often
			if (!self.dodgedir)
				self.angles_y -= 180; // backward
			else if (self.dodgedir == 1)
				self.angles_y -= 90; // left
			else
				self.angles_y += 90; // right
			//

			self.ai_dodge = TRUE;
		}
		else
			monster_ai_move(); // dodge movement

		self.nextthink = time + 0.1;
		return;
	}

    if (self.ai_mode != AI_RUNBACK && self.stagger_finished <= time)
        Monster_Unstick();

    // ---------------------------
    // Manual waterlevel check
    // ---------------------------
    vector feet_pos = self.origin + '0 0 8';
    vector waist_pos = self.origin + '0 0 24';
    vector head_pos = self.origin + '0 0 48';

    float cont_feet = pointcontents(feet_pos);
    float cont_waist = pointcontents(waist_pos);
    float cont_head = pointcontents(head_pos);

    self.waterlevel = 0;
    if (cont_feet == CONTENT_WATER) self.waterlevel = 1;
    if (cont_waist == CONTENT_WATER) self.waterlevel = 2;
    if (cont_head == CONTENT_WATER) self.waterlevel = 3;

    // ---------------------------
    // Force run-back if water above waist (overworld only). In a dungeon
    // waist-deep water cancels any cast and drops the target, then the
    // monster walks home in AI_RETURN - no run-back, no heal. It does not
    // return early: the return movement below has to run to get it ashore.
    // ---------------------------
    if (self.waterlevel >= 2)
    {
        if (Monster_InDungeon())
        {
            // Also when already returning but holding an enemy: DoDamage sets
            // enemy on every hit, and the AI_RETURN block below converts a
            // returning monster with an enemy straight back to AI_CHASE, so
            // shooting a goblin wading home let it fight (and the Chief start
            // a cast) waist-deep for a think before the next give-up. Giving
            // up again here clears that enemy before combat can run.
            if (self.ai_mode != AI_RETURN || self.enemy)
                Monster_GiveUpTarget();
        }
        else if (self.ai_mode != AI_RUNBACK)
        {
            Monster_GiveUpTarget();
            return;
        }
    }

    // ---------------------------
    // Stagger / impact handling
    // ---------------------------
    if (self.stagger_finished > time)
    {
        if (self.ai_mode == AI_RUNBACK)
        {
            // Never let a stagger freeze run-back (invulnerable + dizzy +
            // hits refreshing it = stuck bandit, 2026-12-23). Clear and
            // fall through to the run-back movement below.
            self.stagger_finished = 0;
            self.blocking = FALSE;
        }
        else
        {
            Monster_CancelCast(MONSTER_SPELL_INTERRUPT_COOLDOWN); // stagger/guard-break interrupts a cast
            Monster_CancelLunge(MONSTER_SPELL_INTERRUPT_COOLDOWN); // stagger interrupts a lunge telegraph/leap
            self.ai_attacktriggered = TRUE;
            self.ai_doattack = time;

            if (self.impact_frame > time)
                self.anistate = ANISTATE_IMPACT;
            else
                self.anistate = ANISTATE_STUNNED;

            return;
        }
    }
    self.impact_frame = time + 1; // impact frame timing

    // ---------------------------
    // Idle / Patrol behavior
    // ---------------------------
    if (self.ai_mode == AI_IDLE || self.ai_mode == AI_PATROL || self.ai_mode == AI_RETURN)
    {
        // Idle regeneration is overworld-only: a damaged dungeon monster
        // stays damaged until it dies and respawns (no run-back reset).
        if (!self.enemy)
        {
            if (!Monster_InDungeon())
            {
                if (self.health < self.max_health)
                    self.health++;
                else
                {
                    self.health = self.max_health;
                    self.guard_damage = 0; // healed up: the next fight counts from the start
                }
            }
        }

        if (self.ai_mode != AI_RETURN)
        {
        if (self.ai_patrolidle < time)
        {
            if (self.ai_move_dist != 1)
            {
                self.angles_x = 0;
                self.idealangles_y = random()*360;
                if (self.ai_move_dist > 1)
                    self.ai_patrolidle = time + 2 + random()*5;
                if (random() < 0.44)
                    self.ai_standstill = time + 2 + random()*10;
                TurnToTarget(self.turn_speed);
                self.ai_mode = AI_IDLE;
                self.anistate = ANISTATE_NONE;
            }
            else
            {
                self.angles_x = 0;
                self.ai_mode = AI_IDLE;
                self.anistate = ANISTATE_NONE;
            }
        }
        else
        {
            if (self.ai_standstill < time)
            {
                monster_ai_move();
                self.ai_mode = AI_PATROL;
                self.anistate = ANISTATE_RUN;
            }
        }
        } // ai_mode != AI_RETURN (patrol wander only; return movement is below)

		// Idle vocalisation: sparse, quiet, short-range, only with a player
		// near enough to hear it (ATTN_IDLE). 9-23s per monster, 55% chance.
		if (self.ai_idlevoice_finished < time)
		{
			self.ai_idlevoice_finished = time + 9 + random() * 14;
			if (random() < 0.55)
			{
				if (AI_NearestPlayerDist() < 1100)
					Monster_Voice(self, 4);
			}
		}

		// Detect nearby players (not for a few seconds after a respawn / finished run-back: ai_spot_finished).
		// Being hit still makes it fight back, that goes through DoDamage.
		// A returning dungeon monster re-aggros normally, except while it is
		// still waist-deep in water (that would loop it straight back in).
		// The findradius scan is throttled to every 0.25s (this block only
		// runs while idle / patrolling / returning, never in combat): it was
		// the one radius query every awake monster ran every 0.1s think.
		// Monsters wake and respawn on staggered thinks, and the first scan
		// after waking re-phases by a random slice of the interval, so a
		// crowd doesn't all scan on the same think. Worst case a player
		// stepping into sight is noticed one interval late.
		entity spot_list = world;
		if (self.ai_spot_finished < time)
		{
			if (self.waterlevel < 2)
			{
				if (self.ai_sight_finished <= time)
				{
					if (!self.ai_sight_finished)
						self.ai_sight_finished = time + random() * 0.25; // first scan: pick a phase
					else
						self.ai_sight_finished = time + 0.25;
					spot_list = findradius(self.origin, self.sight_range);
				}
			}
		}
		for (entity targ = spot_list; targ; targ = targ.chain)
		{
			if (targ.classname != "player")
				continue;

			float lvl_diff = targ.level - self.level;

			// Ignore players 20+ levels above the monster
			if (lvl_diff >= 20)
				continue;

			float sight_mult = 1.0;
			if (lvl_diff > 0)
			{
				sight_mult = 1.0 - (lvl_diff * 0.05); // -5% per level
				if (sight_mult < 0)
					sight_mult = 0;
			}

			float effective_sight = self.sight_range * sight_mult * Vamp_SightMul(targ); // the Nightborn are quiet at night (sv_vampire.qc)

			// findradius() already filtered by max sight_range, but higher level
			// players have a smaller effective detection radius.
			if (vlen(targ.origin - self.origin) > effective_sight)
				continue;

			if (targ.deadflag == DEAD_DEAD)
				continue;

			if (!visible(targ))
				continue;

			if (!infront_stealth(targ, self))
				continue;

			if (targ.bonfire == TRUE)
				continue;

			if (targ.flags & FL_NOTARGET)
				continue;

			Monster_Voice(self, 0);

			self.enemy = targ;
			self.ai_mode = AI_CHASE;
			self.anistate = ANISTATE_RUN;

			Player_UpdateCombat(targ);

			EventLogId(targ, EVLOG_ENGAGE, 0); // "^1You engage in combat!"

			break; // Stop after acquiring the first valid target
		}
    }

    // ---------------------------
    // Distance from spawn handling
    // ---------------------------
    float b = vlen(self.origin - self.saveorigin);
    // Patrol / idle wander is bounded by ai_move_dist. In combat the leash is
    // ai_leash_dist when the spawn sets one (dungeon goblins patrol a few
    // steps but still chase across their room), else ai_move_dist as before -
    // so elderfen spawns without the field behave exactly as they did.
    float ai_move_dist_check = (self.ai_move_dist <= 1) ? 2000 : self.ai_move_dist;

	if (self.enemy && self.enemy != world)
	{
		if (self.ai_leash_dist > 0)
			ai_move_dist_check = self.ai_leash_dist;
		ai_move_dist_check *= 2; // double leash range when in combat

		// Leash sweep (2026-12-26): 20 bandits and 11 dire wolves had 400 (= 800 units, under 3 seconds of sprinting), so a
		// fight that moved at all made them give up, heal and run home. Nobody gives up closer to home than
		// tremor_sv_leash_min now, and one that is still trading blows keeps going half as far again.
		if (ai_move_dist_check < leash_min)
			ai_move_dist_check = leash_min;
		if (self.fight_time + LEASH_FIGHT_TIME > time)
			ai_move_dist_check *= 1.5;
	}

    // Dungeon monsters have no combat leash at all: pulled any distance
    // from spawn, they keep chasing. Only a targetless one that has
    // wandered past its patrol bound walks home (AI_RETURN, no heal).
    if (Monster_InDungeon())
    {
        if (!self.enemy)
        {
            if (self.ai_mode != AI_RETURN && b >= ai_move_dist_check)
                Monster_GiveUpTarget();
        }
    }
    else if (self.ai_mode != AI_RUNBACK && b >= ai_move_dist_check)
    {
        Monster_GiveUpTarget();
    }

    // ---------------------------
    // Run-back behavior
    // ---------------------------
    if (self.ai_mode == AI_RUNBACK)
    {
		self.enemy = world;
		vector target = self.saveorigin;
        float dist = vlen(self.origin - target);

        if (dist > 75)
        {
            vector flat_target = [target_x, target_y, self.origin_z];
            vector dir = normalize(flat_target - self.origin);

			// Face target
			vector ang = vectoangles(dir);
			self.angles_y = ang_y;

            //self.velocity = dir * self.speed;
			self.origin += dir * self.speed;

            // smooth vertical alignment
            float dz = target_z - self.origin_z;
            float climb_rate = 2;
            if (fabs(dz) > 1)
                self.origin_z += climb_rate * (dz > 0 ? 1 : -1);

            // terrain hugging
            vector start = self.origin + '0 0 16';
            vector end = self.origin - '0 0 128';
            tracebox(start, self.mins, self.maxs, end, MOVE_NORMAL, self);

            if (trace_fraction < 1)
            {
                float ground_z = trace_endpos_z;
                float diff = ground_z - self.origin_z;

                if (fabs(diff) > 2)
                    self.origin_z += diff * 0.25;
                else
                    self.origin_z = ground_z;
            }

			// Relink properly
            setorigin(self, self.origin);

            // cosmetics
            self.alpha = 0.25;
            self.effects |= EF_ADDITIVE;

            self.enemy = world;

			if (self.movetype != MOVETYPE_NOCLIP)
				self.movetype = MOVETYPE_NOCLIP;

            if (self.health != self.max_health)
                self.health = self.max_health;
			self.takedamage = DAMAGE_NO;
        }
        else
        {
            tracebox(self.saveorigin, self.mins, self.maxs, self.saveorigin, MOVE_NORMAL, self);
            if (trace_startsolid || trace_fraction < 1)
            {
                // Blocked arrival (player camped on the spawn, geometry):
                // wait briefly, but never sit invulnerable forever - after
                // 10s arrive anyway and let the ground snap sort it out.
                if (!self.stuck_time)
                    self.stuck_time = time;
                if (time - self.stuck_time < 10)
                {
                    self.think = monster_ai_think;
                    self.nextthink = time + 1;
                    return;
                }
            }
            self.stuck_time = 0;

            setorigin(self, self.saveorigin + v_up * 5);
            self.enemy = world;

            self.movetype = MOVETYPE_STEP;
			self.takedamage = DAMAGE_AIM;

            self.ai_standstill = time + 4 + random()*4;
            self.ai_spot_finished = time + 5; // 5 s before it can notice a player again
            self.ai_mode = AI_IDLE;
            self.anistate = ANISTATE_NONE;

            self.alpha = 1;
            self.effects &= ~EF_ADDITIVE;
            self.velocity = '0 0 0';
            // Same box settle the AI uses: the spot is saveorigin (ground + 16), so the old movetofloor
            // line trace could start inside a slope and leave it hovering. The helper drops it and sets
            // FL_ONGROUND, or flags it airborne when the spawn spot is over a hole.
            Monster_SnapToGround(self);
        }
		return;
    }

    // ---------------------------
    // Dungeon return-home (AI_RETURN): walk back to spawn at half speed,
    // vulnerable, health stays damaged, no alpha/noclip/invulnerability.
    // A new target (spotted above, or damage via DoDamage) drops straight
    // back into combat below.
    // ---------------------------
    if (self.ai_mode == AI_RETURN)
    {
        if (self.enemy)
        {
            self.ai_mode = AI_CHASE;
        }
        else
        {
            vector home = self.saveorigin;
            float home_dist = vlen([home_x - self.origin_x, home_y - self.origin_y, 0]);

            if (home_dist <= 40)
            {
                self.enemy = world;
                self.ai_standstill = time + 4 + random()*4;
                self.ai_mode = AI_IDLE;
                self.anistate = ANISTATE_NONE;
                self.velocity = '0 0 0';
                Monster_SnapToGround(self);
            }
            else
            {
                self.angles_y = vectoyaw([home_x - self.origin_x, home_y - self.origin_y, 0]);
                self.anistate = ANISTATE_RUN;
                monster_ai_move(); // half speed in AI_RETURN, normal collision/avoidance
            }
            return;
        }
    }

	// ---------------------------
	// Lost target: dead, sitting at a bonfire, or logged out / left the map
	// (player entity no longer logged in). Dungeon monsters walk home
	// damaged; overworld monsters run back as before.
	// ---------------------------
	if (self.enemy)
	{
		float target_gone = FALSE;
		if (self.enemy.health <= 0 || self.enemy.bonfire == TRUE)
			target_gone = TRUE;
		// A gone player's entity is renamed "notloggedin" (ClientDisconnect, login screen), so testing for
		// classname "player" meant this never fired. FL_CLIENT stays set on the slot.
		if (self.enemy.flags & FL_CLIENT)
		{
			if (self.enemy.classname != "player" || !self.enemy.loggedin)
				target_gone = TRUE;
		}
		if (target_gone)
			Monster_GiveUpTarget();
		else
			Monster_ChaseCheck();
	}

	// ---------------------------
	// Combat & Defensive Behavior
	// ---------------------------
	if (self.enemy)
	{
		self.stamina = 100; // needed to pass some combat checks

		// ---------------------------
		// Handle active blocking
		// ---------------------------
		if (self.blocking)
		{
			if (time >= self.block_finished)
			{
				// Block duration ended
				self.blocking = FALSE;
				self.anistate = ANISTATE_NONE;
			}
			else
			{
				// Maintain block animation
				self.anistate = ANISTATE_BLOCK;
				self.nextthink = time + 0.05; // refresh quickly during block
				return; // skip other actions while blocking
			}
		}

		// ---------------------------
		// Spellcasting: rooted and committed while a cast is in progress
		// (no dodge/block/melee/movement until it fires or is interrupted)
		// ---------------------------
		if (Monster_UpdateCast())
			return;

		// Beast lunge: committed while telegraphing/leaping/recovering
		if (Monster_UpdateLunge())
			return;

		// ---------------------------
		// Turn to target if not staggered
		// ---------------------------
		if (self.stagger_finished < time)
		{
			if (self.melee_finished > time)
				TurnToTarget(self.turn_speed / 2);
			else
				TurnToTarget(self.turn_speed);
		}

		// ---------------------------
		// Chase mode if not running back
		// ---------------------------
		if (self.ai_mode != AI_RUNBACK)
			self.ai_mode = AI_CHASE;

		// Players, and town guards that hit it (DoDamage makes the attacker the enemy). Guards can't be hurt,
		// the monster just fights back until the guards kill it or it gives up (leash)
		if (((self.enemy.flags & FL_CLIENT) && self.enemy.classname == "player" && self.enemy.health > 0) ||
			((self.enemy.flags & FL_ALLY) && self.enemy.deadflag == DEAD_NO))
		{
			dist = vlen((self.enemy.origin - self.origin));

			// ---------------------------
			// Defensive maneuvers: dodge
			// ---------------------------
			float attacking = (self.enemy.melee_finished > time || self.enemy.spellani_finished > time);

			if (attacking && !self.dodge_checked) // Player started a new attack
			{
				self.dodge_checked = TRUE;

				if (self.dodge_finished < time && self.dodge_cooldown < time && infront(self.enemy) && self.dodge_chance > 0)
				{
					if (random() < self.dodge_chance)
					{
						// Pick a random direction (0 = back, 1 = left, 2 = right), trying the others if it's blocked.
						// dodge_style 1 (wolves/spiders): sidestep only - left/right, never back, and the
						// Run clip instead of the Dodge roll clip (a rolling wolf/spider looks silly).
						float sidestep = (self.dodge_style == 1);
						float dodge_pick = sidestep ? 1 + floor(random() * 2) : floor(random() * 3);
						float dodge_yaw = 0;
						float dodge_ok = FALSE;
						float dodge_try;

						for (dodge_try = 0; dodge_try < (sidestep ? 2 : 3); dodge_try++)
						{
							if (!dodge_pick)
								dodge_yaw = anglemod(self.angles_y + 180);
							else if (dodge_pick == 1)
								dodge_yaw = anglemod(self.angles_y - 90);
							else
								dodge_yaw = anglemod(self.angles_y + 90);

							if (monster_dodge_clear(dodge_yaw))
							{
								dodge_ok = TRUE;
								break;
							}

							dodge_pick = sidestep ? (dodge_pick == 1 ? 2 : 1) : (dodge_pick + 1) % 3;
						}

						// No room anywhere: skip the dodge rather than get stuck against a wall
						if (dodge_ok)
						{
							self.dodge_angle = self.angles_y;
							self.dodgedir = dodge_pick;
							self.angles_y = dodge_yaw;

							// Dodging cancels the monster's own attack. Its attack cooldown would otherwise root it in place,
							// and an attack it dodged out of could still land
							self.melee_finished = time;
							self.ai_attacktriggered = TRUE;
							self.ai_doattack = time;

							self.ai_mode = AI_DODGE;
							self.anistate = sidestep ? ANISTATE_RUN : ANISTATE_DODGE;
							self.dodge_finished = time + (sidestep ? 0.4 : 0.8);
							self.dodge_cooldown = time + 1.2;
							self.godmode_finished = time + (sidestep ? 0.25 : 0.4); // little more lee-way than player; sidestep is shorter

							self.ai_dodge = TRUE;
							return;
						}
					}
				}
			}
			else if (!attacking) // ready for the next attack
				self.dodge_checked = FALSE;

			// ---------------------------
			// Defensive maneuvers: block
			// ---------------------------
			// Latch the block decision per incoming swing (same pattern as
			// dodge_checked): re-rolling every think turned a stated 30%
			// block chance into ~97% over a swing's duration.
			if (attacking && !self.block_checked)
			{
				self.block_checked = TRUE;
				if (!self.blocking && infront(self.enemy) && self.blockvalue > 0 && self.block_chance > 0)
				{
					if (random() < self.block_chance)
					{
						self.blocking = TRUE;
						self.anistate = ANISTATE_BLOCK;
						self.block_finished = time + 0.5; // block lasts 0.5s
						self.nextthink = time + 0.05; // refresh think quickly
						return; // skip attacks until block ends
					}
				}
			}
			else if (!attacking)
				self.block_checked = FALSE;

			// ---------------------------
			// Attack logic
			// ---------------------------
			if (self.melee_finished < time && self.stagger_finished < time)
			{
				// Actively hunting: refresh incombat every think. The old
				// branches only set it when already FALSE, so a kited or
				// stuck monster let the 15s timer expire ("You've left
				// combat") then reapplied it, looping (Jeremy 2026-12-24).
				// But not from a monster that can't get to the player or was left far behind: that kept
				// combat (music, no health regeneration) up for as long as it stood there (2026-12-26).
				if (self.enemy && Monster_StillFighting(self, self.enemy))
				{
					float since = self.chase_since; // hunting is no attack, the stall clock keeps running
					Player_UpdateCombat(self.enemy);
					self.chase_since = since;
				}
				// Spellcast (opt-in per spawn, e.g. Goblin Chief Thorn): only in
				// the range band with LOS, on its long cooldown; melee stays
				// primary up close and it chases while the spell recharges.
				if (Monster_TryStartCast(dist))
					return;

				// Beast lunge (wolves): leap+bite from mid range instead of
				// chasing all the way into a short-reach bite
				if (Monster_TryStartLunge(dist))
					return;

				// Ranged attack
				if (self.attack_type == 4)
				{
					// Only fire within attack range, otherwise close in first (stops shots from silly
					// distances, which also kept putting the player back into combat)
					// Point-blank fuzzy logic: inside 180u an archer usually
					// backs off instead of firing (arrows hurt a lot), but
					// ~25% of shot decisions it fires anyway. Decision is
					// latched per shot, not re-rolled every think.
					if (dist < 180 && self.archer_decide_finished < time)
					{
						self.archer_decide_finished = time + 1.2;
						if (random() >= 0.25)
							self.ai_retreat_until = time + 0.9;
					}
					if (dist > RANGE_MELEE && dist <= Monster_AttackRange() && visible(self.enemy) && self.ai_retreat_until < time)
					{

						self.ai_attacktriggered = FALSE;
						self.ai_mode = AI_ATTACK;
						self.anistate = ANISTATE_NONE;
						self.think = monster_ai_attack;
					}
					else
					{
						self.ai_mode = AI_CHASE;
						self.anistate = ANISTATE_RUN;
					}
				}
				// Melee attack
				else if (dist <= self.attack_length)
				{
					// The swing lands along self.angles (CSEv_DoAttack_Melee_v), so only start
					// it once the monster actually faces its target - the same 30 degree gate
					// the guards use (sv_ally_ai.qc). The TurnToTarget above runs every think,
					// so it squares up within a think or two; until then it stands still
					// instead of walking into the player or swinging past them.
					float face_diff = fabs(angle_diff(self.angles_y, vectoyaw(self.enemy.origin - self.origin)));

					if (face_diff < 30)
					{

						self.ai_attacktriggered = FALSE;
						self.ai_mode = AI_ATTACK;
						self.anistate = ANISTATE_NONE;
						self.think = monster_ai_attack;
					}
					else
					{
						self.ai_mode = AI_CHASE;
						self.anistate = ANISTATE_NONE;
						return; // in reach but not facing: stand and keep turning
					}
				}
				else
				{

					self.ai_mode = AI_CHASE;
					self.anistate = ANISTATE_RUN;
				}
			}
			else if (self.stagger_finished < time)
			{
				if (self.ai_doattack < time && !self.ai_attacktriggered)
				{
					if (self.attack_type == 4)
						CSEv_DoAttack_Arrow_v(self.angles);
					else
						CSEv_DoAttack_Melee_v(self.angles);

					self.ai_attacktriggered = TRUE;
				}
				else if (self.melee_finished < time)
				{
					self.anistate = ANISTATE_NONE;
					self.ai_attacktriggered = FALSE;
				}
			}
		}

		PitchToTarget();

		// ---------------------------
		// Movement
		// ---------------------------
		if (self.ai_mode != AI_RUNBACK)
			monster_ai_move();
	}

    // ---------------------------
    // Handle dead target / bonfire (target may have died during combat above)
    // ---------------------------
    if (self.enemy && (self.enemy.health <= 0 || self.enemy.bonfire == TRUE))
        Monster_GiveUpTarget();
};

// Player origins, cached for 0.5s. find(classname,"player") rescans
// every edict (~8k now the .ent loader spawns the whole world), and
// every sleeping monster/guard called it each wake check:
// ~473 monsters / 1.25s x 8k edicts = ~3M classname compares/sec.
// Players move <=300u/s, so 0.5s-stale origins (<=150u) are well
// inside the wake margins (sight_range + 500).
#define AI_PLAYER_CACHE_MAX 32
static vector ai_player_org[AI_PLAYER_CACHE_MAX];
static float ai_player_n;
static float ai_player_cache_time;

void() AI_RefreshPlayerCache =
{
	if (time < ai_player_cache_time)
		return;
	ai_player_cache_time = time + 0.5;
	ai_player_n = 0;
	for (entity p = world; (p = find(p, classname, "player")); )
	{
		if (ai_player_n >= AI_PLAYER_CACHE_MAX)
			break;
		ai_player_org[ai_player_n] = p.origin;
		ai_player_n++;
	}
};

// Distance to the nearest player (cached origins), 1000000000 if none
float() AI_NearestPlayerDist =
{
	AI_RefreshPlayerCache();
	float best = 1000000000;
	float i;
	for (i = 0; i < ai_player_n; i++)
	{
		vector d = ai_player_org[i] - self.origin;
		float dd = d * d;
		if (dd < best)
			best = dd;
	}
	if (best >= 1000000000)
		return 1000000000;
	return sqrt(best);
};

// Is any logged in player within 'dist' of self?
float(float dist) AI_PlayerNearby =
{
	return AI_NearestPlayerDist() <= dist;
};

// Sleep interval by nearest-player distance: far monsters wake-check
// rarely (a sprinting player needs ~13s to cover 8000->1600), near
// ones keep the old ~1s responsiveness. No behaviour change in range.
float(float nearest) AI_SleepInterval =
{
	if (nearest > 8000)
		return 4 + random();
	if (nearest > 4000)
		return 2 + random() * 0.5;
	return 1 + random() * 0.5;
};

#define AI_WAKE_DIST 3000 // allies (guards) with no player this close sleep (no movement, no network updates)
#define MONSTER_WAKE_DIST 1600 // monsters sleep sooner: still well outside sight_range, so nothing visibly changes

void() monster_ai_think =
{
	// "On Fire" debuff (Fireball): ticks damage while the burn is active. This is
	// before the sleep check below, so a burning monster keeps taking damage even
	// while idle — and the tick's DoDamage aggros it, so it won't sleep mid-burn.
	Fireball_OnFireTick(self);

	// The burn tick may have killed the monster (DoDamage -> DoDeath sets think to
	// monster_death, nextthink = time). Stop here: the AI below would otherwise keep
	// running on a corpse, and the attack logic in monster_ai_update_state can steal
	// the think slot back (think = monster_ai_attack -> monster_ai_think), cancelling
	// the death for good — a zombie that chases, attacks, can't be locked on to
	// (health <= 0) and can't be hurt (DoDamage refuses it). Returning before
	// nextthink is overwritten leaves DoDeath's nextthink = time intact, so
	// monster_death runs on the very next think.
	if (self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (self.summon != "")
		Boss_Think(); // (sv_dungeon.qc)

	// Watchdog: no combat state may lock a live monster forever, whatever
	// set it (stale edict fields, interrupted timers, state combos).
	// Longest legit stagger is the 4.5s guard-break; dodge godmode 0.4s.
	if (self.stagger_finished > time + 5)
		self.stagger_finished = time + 5;
	if (self.godmode_finished > time + 1)
		self.godmode_finished = time + 1;
	if (self.blocking && time >= self.block_finished)
		self.blocking = FALSE;
	if (self.lunge_state && self.lunge_phase_finished < time - 2)
		Monster_CancelLunge(2); // lunge state may never lock a live monster
	if (self.ai_mode != AI_RUNBACK && self.takedamage == DAMAGE_NO)
		self.takedamage = DAMAGE_AIM;

	// Settle before the sleep check. An idle / sleeping monster never runs monster_ai_move, so one left
	// above the floor (spawn, respawn, knockback) used to hover until it next decided to walk, then
	// warp down. Doing it here fixes it on the next think, even for monsters that are about to sleep.
	Monster_SnapToGround(self);

	// Sleep while idle and nobody is around: no patrol movement and no updates to send.
	// Wakes up within ~1.5s of a player coming into range, which is far outside sight_range.
	// Nested ifs, not &&: && doesn't short-circuit here (fteqcc.ini "flag lo false"), so the player scan
	// used to run every think for every monster, even ones already fighting.
	if (!self.enemy)
	{
		if (self.ai_mode == AI_IDLE || self.ai_mode == AI_PATROL)
		{
			float nearest = AI_NearestPlayerDist();
			if (nearest > max(MONSTER_WAKE_DIST, self.sight_range + 500))
			{
				if (!Monster_InDungeon())
					self.guard_damage = 0;
				if (!Monster_InDungeon())
					self.health = self.max_health; // what idle regeneration would get to anyway (overworld only; dungeon damage sticks)
				self.ai_mode = AI_IDLE;
				self.anistate = ANISTATE_NONE;
				Monster_SendFlags(FALSE);
				NPC_CommitState(self);
				self.nextthink = time + (Monster_InDungeon() ? 1 + random() * 0.5 : AI_SleepInterval(nearest));
				return;
			}
		}
	}

    // Default think rate. Set BEFORE the update so the state code can change it: it used to be set
    // afterwards, which overwrote the faster 0.05s refresh while blocking and the 1s retry when the
    // way back to the spawn spot is blocked.
    self.nextthink = time + 0.1;

    monster_ai_update_state();   // Monster logic + movement
    Monster_SendFlags(FALSE);    // delta compare
    NPC_CommitState(self);   // snapshot
};