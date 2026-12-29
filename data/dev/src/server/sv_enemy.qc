//
// Monsters: Most are defined in the maps themselves (hmp / bsp)
//
void(entity e) NPC_CommitState;
void() itemchest_think;
float(string itemname) ItemCache_Index; // sv_itemcache.qc, compiled after this file (E41)
.float lootmode; // 0 = player item chest, 1 = monster loot chest
.float loot_amount;

float(entity chest, string lootfile) Loot_FillChest =
{
    string line;
    string item;
    string chance_str;
    string amount_str;

    float fh;
    float sep;
    float sep2;
    float chance;
    float amount_min;
    float amount_max;
    float amount;
    float dropped;

    dropped = 0;

    fh = fopen(strcat("ltb/", lootfile, ".ltb"), FILE_READ);

    if (fh < 0)
    {
        // E41: a missing loot table used to mean silently no chest
        dprint(strcat("Loot_FillChest: missing loot table ltb/", lootfile, ".ltb\n"));
        return 0;
    }

    while (1)
    {
        line = fgets(fh);

        if (!line)
            break;

        line = strtrim(line);

        if (line == "")
            continue;

        //
        // Split item and chance
        //
        sep = strstrofs(line, "%", 0);

        if (sep < 0)
        {
            // E41: a line without % used to be skipped silently
            dprint(strcat("Loot_FillChest: line without % in ltb/", lootfile, ".ltb: \"", line, "\"\n"));
            continue;
        }

        item = substring(line, 0, sep);
        chance_str = substring(line, sep + 1, strlen(line));

        //
        // Default amount
        //
        amount_min = 1;
        amount_max = 1;

        //
        // Optional amount range
        // Example: Scrap Arrow %0.6 %1-6
        //
        sep2 = strstrofs(chance_str, "%", 0);

        if (sep2 >= 0)
        {
            amount_str = substring(chance_str, sep2 + 1, strlen(chance_str));
            chance_str = substring(chance_str, 0, sep2);

            amount_str = strtrim(amount_str);

            sep2 = strstrofs(amount_str, "-", 0);

            if (sep2 >= 0)
            {
                amount_min = stof(substring(amount_str, 0, sep2));
                amount_max = stof(substring(amount_str, sep2 + 1, strlen(amount_str)));
            }
            else
            {
                amount_min = stof(amount_str);
                amount_max = amount_min;
            }
        }

        item = strtrim(item);
        chance = stof(strtrim(chance_str));

        // E41: a non-numeric chance parses as 0 via stof and would never drop, and
        // a 0 / negative chance is a dead line either way — log it, don't silently
        // keep a line that can never fire.
        if (chance <= 0)
        {
            dprint(strcat("Loot_FillChest: bad chance \"", chance_str, "\" for item \"", item, "\" in ltb/", lootfile, ".ltb, line skipped\n"));
            continue;
        }

        // E41: validate the item against itm/ — a typo'd name used to spawn a
        // phantom chest item that can't be equipped or sold. ItemCache_Index
        // returns -1 when the file doesn't exist (missing names are cached, so
        // a bad line doesn't re-open the file on every kill).
        if (ItemCache_Index(item) < 0)
        {
            dprint(strcat("Loot_FillChest: unknown item \"", item, "\" in ltb/", lootfile, ".ltb, line skipped\n"));
            continue;
        }

        if (random() <= chance)
        {
            entity it;
            amount = floor(random_range(amount_min, amount_max + 1));

            it = spawn();
            it.classname = "chestloot";
            it.netname = item;
            it.loot_amount = amount;
            it.owner = chest;

            dropped = 1;
        }
    }

    fclose(fh);

    return dropped;
};

void(string lootfile, vector pos) Spawn_LootChest =
{
    entity chest;
    float hasloot;

    // TEMP: build chest first (but don’t commit visually yet)
    chest = spawn();
    chest.owner = world;

    chest.movetype = MOVETYPE_TOSS;
    chest.solid = SOLID_TRIGGER;
    chest.classname = "item";

    setmodel(chest, "models/chest.glb");
    setsize(chest, '-16 -16 -0', '16 16 16');
    setorigin(chest, pos);

    chest.velocity_z = 270;
	chest.scale = 0.75;

    chest.lootmode = 1;
    chest.netname = lootfile;

    hasloot = Loot_FillChest(chest, lootfile);

    // IMPORTANT FIX
    if (!hasloot)
    {
        remove(chest);
        return;
    }
	sound(self, CHAN_AUTO, "item/drop.wav", 1, ATTN_NORM);

    chest.think = itemchest_think;
    chest.nextthink = time + 1;
    Net_CullByDistance(chest); // not sent to clients further than tremor_sv_netcull_dist
};

// Which parts of the monster changed since the last NPC_CommitState (called right after this)
// Must match the ENT_MONSTER reader in cl_main.qc CSQC_Ent_Update.
void(float flIsNew) Monster_SendFlags =
{
    float flChanged = 0;
    // velocity in whole units, as players do (see below)
    vector vel_q = [rint(self.velocity_x), rint(self.velocity_y), rint(self.velocity_z)];

    if (flIsNew)
    {
        flChanged = ESF_ORIGIN | ESF_ANGLES | ESF_VELOCITY | ESF_FLAGS | ESF_EFFECTS |
                    ESF_HEALTH | ESF_MODEL | ESF_EQUIPMENT | ESF_ANIMATION | ESF_MISC | ESF_STATE;
    }
    else
    {
        // ORIGIN: same 1/8-unit dead zone as players (Player_SendFlags): monster origin steps are
        // fractional too (terrain hugging, sv_enemy_ai.qc), and every sub-epsilon step used to resend
        // the origin to every client in range. The exact origin still goes with a velocity / flags
        // change, so a stop or landing is never seen at a stale position.
        vector org_d = self.origin - self.last_origin;
        if (org_d * org_d > PLAYER_ORG_SEND_EPSILON_SQ)
            flChanged |= ESF_ORIGIN;
        else if (org_d != '0 0 0' && (vel_q != self.last_velocity || self.flags != self.last_flags))
            flChanged |= ESF_ORIGIN;
        // only yaw and roll are sent (pitch from PitchToTarget is server-side only), compared as sent
        if (Net_AngleQ(self.angles_y) != self.last_angles_q_y || Net_AngleQ(self.angles_z) != self.last_angles_q_z) flChanged |= ESF_ANGLES;
        // VELOCITY: compared in whole units — knockback decay changes it by fractions every physics
        // tick, and every one of those used to resend the velocity block.
        if (vel_q != self.last_velocity) flChanged |= ESF_VELOCITY;
        if (self.flags != self.last_flags) flChanged |= ESF_FLAGS;
        if (self.effects != self.last_effects) flChanged |= ESF_EFFECTS;
        if (self.health != self.last_health || self.max_health != self.last_max_health) flChanged |= ESF_HEALTH;
        if (self.modelindex != self.last_modelindex) flChanged |= ESF_MODEL;
        if (self.main_hand != self.last_main_hand || self.off_hand != self.last_off_hand) flChanged |= ESF_EQUIPMENT;
        if (self.anistate != self.last_anistate || self.attack_speed != self.last_attack_speed || self.attack_seq != self.last_attack_seq) flChanged |= ESF_ANIMATION;
		// name / speed / level almost never change, ai_mode changes all through combat: kept apart so the name isn't resent
		if (self.displayname != self.last_displayname || self.speed != self.last_speed || self.level != self.last_level) flChanged |= ESF_MISC;
		if (self.alpha != self.last_alpha || self.ai_mode != self.last_ai_mode || self.movetype != self.last_movetype) flChanged |= ESF_STATE;
    }

    // Remember the sent origin / velocity, but only for the parts actually sent: they are the dead-zone
    // baselines, so a sub-epsilon move must NOT update them (the next think measures from the last sent
    // position, and the accumulated drift still goes out). The rest is snapshotted in NPC_CommitState,
    // called right after this. last_origin is also the AI stuck-detection baseline (sv_enemy_ai.qc);
    // it still updates every think while the monster moves, and freezes while it is stuck, as before.
    if (flChanged & ESF_ORIGIN) self.last_origin = self.origin;
    if (flChanged & ESF_VELOCITY) self.last_velocity = vel_q;

    self.SendFlags |= flChanged; // OR in: assigning would wipe bits raised earlier this frame
};

.float net_rolled; // the last roll sent wasn't 0

float(entity ePVEnt, float flChanged) Monster_SendEntity =
{
	if (!Net_InRange(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	// The wire format: MW_* in enums.qc
	float bits = 0, more = 0;

	if (!self.net_based)
		Net_SetBase(self);
	if (flChanged & ESF_MODEL) more |= MW2_MODEL | MW2_BASE; // every new viewer gets all bits, so the base goes with the model
	if (flChanged & ESF_FLAGS) more |= MW2_FLAGS;
	if (flChanged & ESF_EFFECTS) more |= MW2_EFFECTS;
	if (flChanged & ESF_MISC) more |= MW2_NAME;
	if (flChanged & ESF_EQUIPMENT) more |= MW2_HANDS;
	if (flChanged & ESF_ANGLES)
	{
		bits |= MW_YAW;
		if (self.angles_z || (flChanged & ESF_MODEL) || self.net_rolled)
			more |= MW2_ROLL;
		self.net_rolled = (self.angles_z != 0); // back to level goes out too
	}
	if (flChanged & ESF_ORIGIN)
	{
		bits |= MW_ORG;
		if (!Net_NearBase(self))
			bits |= MW_FAR;
	}
	if (flChanged & ESF_VELOCITY) bits |= MW_VEL;
	if (flChanged & ESF_ANIMATION) bits |= MW_ANIM;
	if (flChanged & ESF_STATE) bits |= MW_STATE;
	if (flChanged & ESF_HEALTH) bits |= MW_HEALTH;
	if (more) bits |= MW_MORE;

	WriteByte(MSG_ENTITY, ENT_MONSTER);
	WriteByte(MSG_ENTITY, bits);
	if (bits & MW_MORE)
		WriteByte(MSG_ENTITY, more);
	if (more & MW2_BASE)
		Net_WriteOrgQ3(self.net_base);

	if (bits & MW_ORG)
	{
		if (bits & MW_FAR)
			Net_WriteOrgQ3(self.origin);
		else
			Net_WriteBased(self);
	}
	if (bits & MW_YAW)
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y)); // hundredths of a degree, -180..180
	if (more & MW2_ROLL)
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_z));
	if (bits & MW_VEL)
	{
		Net_WriteVelQ(self.velocity_x);
		Net_WriteVelQ(self.velocity_y);
		Net_WriteVelQ(self.velocity_z);
	}
	if (more & MW2_FLAGS)
		WriteFloat(MSG_ENTITY, self.flags);
	if (more & MW2_EFFECTS)
		WriteFloat(MSG_ENTITY, self.effects);
	if (more & MW2_MODEL)
		WriteShort(MSG_ENTITY, self.modelindex);
	if (bits & MW_HEALTH)
	{
		WriteShort(MSG_ENTITY, max(-1, self.health)); // a huge hit would wrap round to a positive number: "alive"
		WriteShort(MSG_ENTITY, self.max_health);
	}
	if (more & MW2_NAME)
	{
		WriteString(MSG_ENTITY, self.displayname);
		WriteByte(MSG_ENTITY, self.speed);
		WriteByte(MSG_ENTITY, self.level);
	}
	if (bits & MW_STATE)
	{
		WriteByte(MSG_ENTITY, rint(self.alpha * 255)); // was WriteByte(alpha), which turned 0.25 into 0
		WriteByte(MSG_ENTITY, self.ai_mode);
		WriteByte(MSG_ENTITY, self.movetype);
	}
	if (more & MW2_HANDS)
	{
		WriteString(MSG_ENTITY, self.main_hand);
		WriteString(MSG_ENTITY, self.off_hand);
	}
	if (bits & MW_ANIM)
	{
		WriteByte(MSG_ENTITY, self.anistate);
		WriteByte(MSG_ENTITY, self.attack_speed * 10); // tenths, so fractional speeds survive the byte
		WriteByte(MSG_ENTITY, self.attack_seq); // changes on every attack so the client restarts the clip
	}

	return TRUE;
};

void() monster_respawn =
{
	tracebox(self.saveorigin, self.mins, self.maxs, self.saveorigin, MOVE_NORMAL, self);

	// Blocked, wait a second
	if (trace_startsolid || trace_fraction < 1)
	{
		self.nextthink = time + 1;
		self.think = monster_respawn;
		return;
	}

	// Safe to respawn now
	setorigin(self, self.saveorigin);
	// saveorigin is a few units above the ground (see set_monster). The respawned monster still has FL_ONGROUND
	// set, so the engine applies no gravity. Settle it with the AI's box trace, which also drops it further when
	// the ground moved and flags it airborne instead of leaving it hovering (movetofloor's line trace could start
	// inside a slope and not move it at all).
	Monster_SnapToGround(self);

	self.solid = SOLID_SLIDEBOX;
	self.deadflag = DEAD_NO;
	self.takedamage = DAMAGE_AIM;
	self.health = self.max_health;
	self.radius_candamage = TRUE;
	self.ai_mode = AI_IDLE;
	self.anistate = ANISTATE_NONE; // was left on ANISTATE_DEATH, so it could get up still playing the death clip
	self.blocking = FALSE;

	// E28: reset combat/AI state too, so a fast respawn doesn't inherit a stale
	// stagger, attack timer, dodge, or stuck baseline from its previous life
	self.stagger_finished = 0;
	self.melee_finished = 0;
	self.godmode_finished = 0;
	self.ai_doattack = 0;
	self.ai_attacktriggered = FALSE;
	self.ai_dodge = FALSE;
	self.dodge_angle = 0;
	self.dodge_cooldown = 0;
	self.dodge_checked = FALSE;
	self.dodge_finished = 0;
	self.spell_cast_finished = 0; // no cast/cooldown state across lives (warmup re-arms)
	self.lunge_state = 0; // no lunge state across lives
	self.lunge_hit = FALSE;
	self.lunge_cooldown_finished = 0;
	self.spell_cooldown_finished = 0;
	self.dodgedir = 0;
	self.stuck_time = 0;
	self.last_origin = '0 0 0';
	self.ai_spot_finished = time + 5; // 5 s before it can notice a player

	// Clear player-combat bonus state: edicts are reused, and a stale
	// stepcounter/airmelee/food/skill field from a previous occupant
	// must never buff a monster's hits (L3 bandit 53-damage report
	// 2026-12-23; def was 14-20).
	self.anistate = ANISTATE_NONE;
	self.stepcounter_attack_active = FALSE;
	self.stepcounter_hit_finished = 0;
	self.inair_count = 0;
	self.sprint_attack = FALSE;
	self.food_buff_finished = 0;
	self.food_damage_bonus = 0;
	self.skill_slash = self.skill_pierce = self.skill_bash = 0;
	self.skill_archery = self.skill_backstab = self.skill_unarmed = 0;

	self.think = monster_ai_think;
	self.nextthink = time + 0.1;
	
	Monster_SendFlags(FALSE); // Send full delta snapshot
	NPC_CommitState(self);
};

// One model per kind of monster (2026-12-26). Picked by monster_id like the voices (Monster_VoiceSet), so every
// spawn already in the .ent files gets it. Only the shared base models are replaced: a spawn that names some
// other model keeps it. All of them use the base model's skeleton and animation names.
// Made by dev/tools/monsters/make_monsters.py, precached in sv_main.qc.
string(string id, string mdl) Monster_ModelFor =
{
	if (mdl != "models/bandit_m.glb" && mdl != "models/goblin_m.glb" && mdl != "models/goblin_chief_m.glb" && mdl != "models/wolf.glb" && mdl != "models/spider.glb" && mdl != "models/zombie_m.glb" && mdl != "models/skeleton_m.glb")
		return mdl;
	id = strtolower(id);
	if (id == "bandit_leader") return "models/bandit_leader_m.glb";
	if (id == "sunken_monster") return "models/raider_m.glb";
	if (id == "ember_monster") return "models/marauder_m.glb";
	if (id == "verdant_monster") return "models/goblin_highland_m.glb";
	if (id == "frostfall_monster") return "models/goblin_frost_m.glb";
	if (id == "mire_monster") return "models/goblin_mire_m.glb";
	if (id == "goblin_chief") return "models/goblin_king_m.glb";
	if (id == "sunken_boss") return "models/warden_m.glb";
	if (id == "highland_wolf") return "models/wolf_highland.glb";
	if (id == "reach_spider") return "models/spider_reach.glb";
	if (id == "drowned_zombie") return "models/zombie_drowned_m.glb";
	if (id == "skeleton_captain") return "models/skeleton_captain_m.glb";
	return mdl;
};

void() set_monster =
{
	self.model = Monster_ModelFor(self.monster_id, self.model);
	if (self.model)
		PrecacheModelOnce(self.model); // model, once per map (sv_main.qc)
	if (self.noise)
		PrecacheSoundOnce(self.noise); // sight sound
	if (self.noise1)
		PrecacheSoundOnce(self.noise1); // attack sound
	if (self.noise2)
		PrecacheSoundOnce(self.noise2); // pain sound
	if (self.noise3)
		PrecacheSoundOnce(self.noise3); // death sound

	self.solid = SOLID_SLIDEBOX;
	self.movetype = MOVETYPE_STEP;
	if (!self.max_health)
		self.health = 1;
	else
		self.health = self.max_health;
	self.takedamage = DAMAGE_AIM;
	self.classname = "monster";
	self.radius_candamage = TRUE; // can be affected by radius damage
	self.flags |= FL_MONSTER;
	self.view_ofs = '0 0 48';
	self.th_die = monster_death;
	
	self.idealangles_y = random()*360;

	if (!self.sight_range)
		self.sight_range = 500;
	if (!self.exp)
		self.exp = 1;
	if (!self.noise)
		self.noise = "monsters/sight1.wav";
	if (!self.ai_move_dist)
		self.ai_move_dist = 2000;
	if (!self.attack_length)
		self.attack_length = 64;
	if (Is_Whip(self.main_hand)) // as far as the lash is drawn
		self.attack_length = max(self.attack_length, WHIP_REACH);
	if (!self.respawn_finished)
		self.respawn_finished = 20; // E26: was unset, so a monster without the
		// field respawned effectively instantly (monster_death: nextthink = time + 0)

	makevectors(self.angles);

	setmodel(self, self.model);
	setsize(self, [-16, -16, 0], [16, 16, 56]);

	self.flags |= FL_FINDABLE_NONSOLID;
	
	// Seat on the floor. Try the AI's box settle first: it seats exactly
	// where respawn / run-back arrival seat (they only ever snap), and for
	// the ~390 of 468 Elderfen monsters whose floor is within its reach
	// (origin+16 down to origin-128) that makes the old 10000-unit
	// movetofloor traceline redundant. Fall back to the old
	// movetofloor+snap whenever the snap did not settle the monster on
	// world geometry: airborne (floor further below, e.g. the +128
	// origins), resting on another entity (ai_snap_valid stays FALSE), or
	// origin unmoved (startsolid in a slope/wall, or already exactly
	// seated - indistinguishable, so take the old path and stay exact).
	// One deliberate difference: on a slope steep enough that the box-max
	// ground is >16 above the centre-line ground (18 Elderfen monsters),
	// the old path left the monster at the centre-line seat with its
	// uphill corners buried, while snap-first seats it on the box-max -
	// the same seat its respawn already used.
	vector spawnorg = self.origin;
	Monster_SnapToGround(self);
	if (!self.ai_snap_valid || self.origin == spawnorg)
	{
		movetofloor(self); // big drop from the mapper's origin (can be anywhere above the terrain)
		Monster_SnapToGround(self); // settle onto the floor and make FL_ONGROUND agree, so it can't spawn hovering
	}

	// Stash the spawn spot AFTER the drop, so it is on the ground and not wherever the mapper placed it (those
	// were 4-60 units up). Run-back measures its arrival in 3D to this spot, so a spot more than ~75 up could
	// never be reached, and respawns used to appear hovering there. Lifted 16 units because movetofloor puts the
	// origin exactly on the surface: on a slope the uphill corners of the 32x32 box are then inside the ground
	// and the respawn / run-back "is the spot free" tracebox would report startsolid forever.
	// monster_respawn and the run-back arrival drop the monster back onto the floor from here.
	self.saveorigin = self.origin + '0 0 16';
	self.saveangles = self.angles; // spawn facing for dungeon empty-reset
	
	// Clear player-combat bonus state: edicts are reused, and a stale
	// stepcounter/airmelee/food/skill field from a previous occupant
	// must never buff a monster's hits (L3 bandit 53-damage report
	// 2026-12-23; def was 14-20).
	self.anistate = ANISTATE_NONE;
	self.stepcounter_attack_active = FALSE;
	self.stepcounter_hit_finished = 0;
	self.inair_count = 0;
	self.sprint_attack = FALSE;
	self.food_buff_finished = 0;
	self.food_damage_bonus = 0;
	self.skill_slash = self.skill_pierce = self.skill_bash = 0;
	self.skill_archery = self.skill_backstab = self.skill_unarmed = 0;

	self.think = monster_ai_think;
	self.nextthink = time + 0.1 + random()*1; // stagger start think
	
	self.SendEntity = Monster_SendEntity;
	NPC_CommitState(self);
	if (self.summoned != "")
		Summon_LieDown(); // until its boss calls (sv_dungeon.qc)
};