//
// Experience / Leveling / Skill point systems
//

// E29: overflow attacker tracking, declared identically in sv_combat.qc
// (RegisterAttacker writes it; see the note there). attackers 9-16 live here
// because attackers[8] / attacker_damage[8] are fixed in sv_defs.qc.
.entity overflow_attackers[8];
.float overflow_damage[8];
.float overflow_time[8]; // last-hit time, as attacker_time (sv_defs.qc)
.string overflow_name[8]; // attacker loginname at hit time, as attacker_name (sv_defs.qc)


// =======================================
// Holiday bonus events (2026-12-22): automatic on real-world holidays,
// server-toggleable. tremor_sv_holidays 1 = on (default), 0 = off.
// tremor_sv_holiday_bonus = extra fraction (0.5 = +50% EXP and gold).
// Applies to monster EXP/gold and quest EXP; stacks with server
// multipliers and marriage bonuses. Dates are server local time.
// =======================================
string holiday_name;
float holiday_cached_day;
float holiday_cached_mult;
float holiday_cached_bonus; // bonus fraction the cached mult was built from

string(float month, float day) Holiday_NameFor =
{
	if (month == 12 && day >= 24 && day <= 26) return "Christmas";
	if (month == 12 && day == 31) return "New Year's Eve";
	if (month == 1 && day == 1) return "New Year's Day";
	if (month == 10 && day == 31) return "Halloween";
	if (month == 2 && day == 14) return "Valentine's Day";
	if (month == 7 && day == 1) return "Canada Day";
	if (month == 12 && day >= 20 && day <= 23) return "Winter Festival";
	return "";
};

float() Holiday_Multiplier =
{
	if (cvar("tremor_sv_holidays") <= 0)
	{
		holiday_name = "";
		return 1;
	}
	float month = stof(strftime(TRUE, "%m"));
	float day = stof(strftime(TRUE, "%d"));
	float key = month * 100 + day;
	float bonus = bound(0, cvar("tremor_sv_holiday_bonus"), 4);
	// Refresh the name even on a cache hit: toggling holidays off clears
	// it, and the MOTD reads it after calling here.
	holiday_name = Holiday_NameFor(month, day);
	if (key == holiday_cached_day && bonus == holiday_cached_bonus && holiday_cached_mult > 0)
		return holiday_cached_mult;
	holiday_cached_day = key;
	holiday_cached_bonus = bonus;
	if (holiday_name == "")
		holiday_cached_mult = 1;
	else
		holiday_cached_mult = 1 + bonus;
	return holiday_cached_mult;
};

// =======================================
// Player Level-Up System
// =======================================
void(entity p) Spell_SetPower; // sv_magic.qc
void(entity targ) Player_CheckLevelUp =
{
    // Loop to handle multiple levels if enough XP is gained, all the way:
    // feedback below already fires once for the final level, so a huge XP
    // jump no longer strands levels until the next XP gain.
    float levels = 0;
    // Hard cap 100 in-session too: load clamps level to 100 but keeps exp,
    // so levelling past 100 here re-granted +15 SP/+12 HP/+5 mana every
    // relog. At 100, exp keeps accumulating (renown) but no more grants.
    if (targ.level >= 100)
        return;
    while (targ.exp >= targ.exp_next && targ.level < 100)
    {
        levels += 1;

        targ.level += 1;
        targ.skillpoints += 15;
        targ.max_health += 12;
        targ.max_mana += 5;

        // Cap XP properly and calculate next level XP
		targ.exp_oldnext = targ.exp_next; // keep any overflow exp, exp is a running total
        targ.exp_next = ceil(100 * (targ.level * targ.level * 1.15));
    }

    // All the feedback once, for the final level reached
    if (levels > 0)
    {
		Spell_SetPower(targ); // spells grow with the level
        sound(targ, CHAN_AUTO, "levelup.wav", 1, ATTN_NORM);

        string eventlog_print = strcat("^3Level ", ftos(targ.level), " reached! +", ftos(levels * 15), " SP\n");
        EventLog(targ, eventlog_print);

        pointparticles(PART_LEVELUP, targ.origin);

        NPC_SendMarkers(targ); // level locked quests may now show a "!"
    }
};

// ===============
// Give Experience
// ===============
void(entity targ, entity monster, float expmin, float expmax) GiveExperience =
{
    float amount = ceil(random_range(expmin, expmax));

    float p_lvl = targ.level;
    float m_lvl = monster.level;
    float lvl_diff = p_lvl - m_lvl;
    float lvl_mod;

    // -----------------------------
    // Level Difference Modifier
    // -----------------------------

    // Monster is same or higher level → bonus XP
    if (lvl_diff <= 0)
    {
        lvl_mod = 1.0 + (-lvl_diff * 0.05);
        if (lvl_mod > 1.25) // balance 2026-12-22: cap underlevel bonus (was uncapped, L1 leech got 92% of chief XP)
            lvl_mod = 1.25;
    }
    // Monster is slightly lower (≤ 2 levels) → no penalty
    else if (lvl_diff <= 2)
    {
        lvl_mod = 1.0;
    }
    // Monster is much lower → harsher diminishing returns
    else
    {
        float extra_lvls = lvl_diff - 2;

        // diminishing curve
        lvl_mod = 1.0 / (1.0 + (extra_lvls * 0.5));

        // Minimum 10% XP
        if (lvl_mod < 0.05)
            lvl_mod = 0.05;
    }

    amount *= lvl_mod;

    // -----------------------------
    // Server EXP Multiplier
    // -----------------------------
    if (exp_multiplier > 0)
        amount *= exp_multiplier;
    amount *= Holiday_Multiplier();

    // Shared Experience: +5% EXP when your spouse is within MARRIAGE_BONUS_DIST (sv_social.qc)
    if (Marriage_SpouseNear(targ))
        amount *= 1.05;
    amount *= 1 + Jewel_Bonus(targ, JEWEL_EXP) / 100;
    // Renown catch-up (balance 2027-01-01): +10% experience per Renown, capped
    // at +50%, so each regrind is shorter than the last. Quest XP matches
    // (GiveQuestExperience, sv_quest.qc).
    amount *= 1 + min(0.5, 0.1 * targ.renown);

    // Final rounding
    amount = ceil(amount);

    // Apply EXP
    targ.exp += amount;

    // Feedback
    string eventlog_print = strcat("^2", ftos(amount), "^7 exp received!\n");
    EventLog(targ, eventlog_print);

    // Level up check
    Player_CheckLevelUp(targ);
};

// ==========
// Give Gold
// ==========
void(entity targ, entity monster, float goldmin, float goldmax) GiveGold =
{
    float amount = ceil(random_range(goldmin, goldmax));

    // Level-gap modifier, same curve as GiveExperience (balance 2026-12-22):
    // monster gold only (quest gold passes world and is untouched). Gold had
    // no level modifier at all, so high-level players farmed low-level
    // monsters at full rate forever and leeches got full gold.
    if (monster != world)
    {
        float lvl_diff = targ.level - monster.level;
        float lvl_mod;
        if (lvl_diff <= 0)
        {
            lvl_mod = 1.0 + (-lvl_diff * 0.05);
            if (lvl_mod > 1.25)
                lvl_mod = 1.25;
        }
        else if (lvl_diff <= 2)
            lvl_mod = 1.0;
        else
        {
            lvl_mod = 1.0 / (1.0 + ((lvl_diff - 2) * 0.5));
            if (lvl_mod < 0.05)
                lvl_mod = 0.05;
        }
        amount *= lvl_mod;
    }

    gold_multiplier = cvar("tremor_sv_goldmultiplier");
    if (gold_multiplier > 0)
        amount *= gold_multiplier;
    amount *= Holiday_Multiplier();

    // Shared Fortune: +3% monster gold when your spouse is within MARRIAGE_BONUS_DIST (sv_social.qc).
    // Monster gold only: non-monster gold (quest rewards, etc.) passes world as the monster,
    // so it never gets the bonus.
    if (monster != world && Marriage_SpouseNear(targ))
        amount *= 1.03;
    if (monster != world)
        amount *= 1 + Jewel_Bonus(targ, JEWEL_GOLD) / 100;

    amount = ceil(amount);
    targ.gold += amount;

    string eventlog_print = strcat("^3", ftos(amount), "^7 gold received!\n");
    EventLog(targ, eventlog_print);
};

// MonsterReward: reward players who did >=10% of total damage, plus party
// members of a qualifier who are alive and within PARTY_SHARE_DIST of the
// kill (2026-12-15, Jeremy: party split in range, small bonus). The party
// pool gets +5% XP/gold per extra party member in the split, capped +20%.
// Solo / non-party sharing is the old >=10% damage split, unchanged.
void(entity ent, entity killer) MonsterReward =
{
    float total_xp   = ceil(random_range(ent.exp_min, ent.exp));
    // Trash XP band buff (balance 2027-01-01): Greymoor 41-49 and Duskmarch
    // 80-98 were the worst kills-per-level in the game. Bosses (boss_*) and
    // giants excluded; moor_king is a boss despite the moor_ prefix.
    if (!ent.giant && ent.monster_id != "moor_king" &&
        ((ent.level >= 41 && ent.level <= 49 && substring(ent.monster_id, 0, 5) == "moor_") ||
         (ent.level >= 80 && ent.level <= 98 && substring(ent.monster_id, 0, 5) == "dusk_")))
        total_xp = ceil(total_xp * 1.35);
    float total_gold = ceil(random_range(ent.gold_min, ent.gold));

    // Calculate total damage dealt by all attackers (base + overflow arrays, E29)
    float total_damage = 0;
    for (float i = 0; i < 16; i++)
    {
        entity a;
        float d;
        float atime;
        string aname;
        if (i < 8)
        {
            a = ent.attackers[i];
            d = ent.attacker_damage[i];
            atime = ent.attacker_time[i];
            aname = ent.attacker_name[i];
        }
        else
        {
            a = ent.overflow_attackers[i - 8];
            d = ent.overflow_damage[i - 8];
            atime = ent.overflow_time[i - 8];
            aname = ent.overflow_name[i - 8];
        }
        // Slot-reuse guard: credit belongs to the named character only.
        if (a && aname != "" && aname != a.loginname)
            a = world;
        // Attacker credit expires 120s after the last hit: a poke hours ago
        // (or before a heal-reset/runback) earns no share and does not
        // dilute the real attackers' 10% threshold.
        if (a && atime > 0 && time - atime <= 120)
            total_damage += d;
    }

    // Collect attackers who did at least 10% of total damage, skipping anyone who
    // is no longer a living, logged-in player (E30: a corpse gets no reward).
    // Also remember the top-damage qualifier for the remainder split below.
    entity sharelist[24];
    float count = 0;
    entity top_ent = world;
    float top_dmg = 0;

    for (float i = 0; i < 16; i++)
    {
        entity a;
        float d;
        float atime;
        string aname;
        if (i < 8)
        {
            a = ent.attackers[i];
            d = ent.attacker_damage[i];
            atime = ent.attacker_time[i];
            aname = ent.attacker_name[i];
        }
        else
        {
            a = ent.overflow_attackers[i - 8];
            d = ent.overflow_damage[i - 8];
            atime = ent.overflow_time[i - 8];
            aname = ent.overflow_name[i - 8];
        }
        if (a && aname != "" && aname != a.loginname)
            continue; // slot reused by another character
        if (!a)
            continue;
        if (atime <= 0 || time - atime > 120)
            continue; // expired credit (see total_damage loop)
        if (a.classname != "player")
            continue;
        if (!a.loggedin)
            continue;
        if (a.health <= 0)
            continue;
        if (a.deadflag != DEAD_NO)
            continue;
        if (total_damage <= 0)
            continue;
        if (d < total_damage * (ent.giant ? 0.02 : 0.10)) // giants are made for ten players: each does a tenth at best (GIANT_SHARE)
            continue;
        {
            float dup = FALSE;
            for (float si = 0; si < count; si++)
                if (sharelist[si] == a)
                    dup = TRUE;
            if (dup)
                continue; // one share per player, even in both arrays
        }
        sharelist[count] = a;
        count += 1;
        if (d > top_dmg)
        {
            top_dmg = d;
            top_ent = a;
        }
    }

    // Party expansion: alive party members of a qualifier, in range of the
    // kill, join the split whether or not they dealt damage (healer counts).
    // Dead members get no XP/gold (E30 corpse rule stands; quest credit is
    // the generous one). Each player joins at most once.
    {
        entity e;
        float qi;
        float si;
        float already;
        float qcount = count;
        for (qi = 0; qi < qcount; qi++)
        {
            if (sharelist[qi].party_id == "")
                continue;
            for (e = world; (e = find(e, classname, "player")); )
            {
                if (!e.loggedin)
                    continue;
                if (e.health <= 0 || e.deadflag != DEAD_NO)
                    continue;
                if (e.party_id != sharelist[qi].party_id)
                    continue;
                if (vlen(e.origin - ent.origin) > PARTY_SHARE_DIST)
                    continue;
                already = FALSE;
                for (si = 0; si < count; si++)
                {
                    if (sharelist[si] == e)
                        already = TRUE;
                }
                if (already)
                    continue;
                if (count >= 24)
                    continue;
                sharelist[count] = e;
                count += 1;
            }
        }
    }

    // Wipe attacker tracking now, before any early return: the monster is dead and
    // the tracking is spent, so a death with no qualifying attacker must not leave
    // stale damage behind for the monster's next life. sharelist already holds the
    // entities to pay, so wiping first is safe.
    for (float i = 0; i < 8; i++)
    {
        ent.attackers[i] = world;
        ent.attacker_damage[i] = 0;
        ent.attacker_time[i] = 0;
        ent.attacker_name[i] = "";
        ent.overflow_attackers[i] = world;
        ent.overflow_damage[i] = 0;
        ent.overflow_time[i] = 0;
        ent.overflow_name[i] = "";
    }

    float guard_dmg = ent.guard_damage;
    ent.guard_damage = 0;

    if (count <= 0)
        return;

    // Town guards helped: XP and gold go down to the players' part of the damage, and under 10% there is nothing.
    // Quest credit and the loot chest don't change.
    if (guard_dmg > 0)
    {
        float player_part = total_damage / (total_damage + guard_dmg);
        if (player_part < 0.10)
            return;
        total_xp = ceil(total_xp * player_part);
        total_gold = ceil(total_gold * player_part);
    }

    // Small group bonus: +5% per extra party member in the split (members
    // beyond the first of each party), capped at +20%. Applied to the pool
    // before splitting, so a full party of 5 splits 120% five ways.
    {
        float extra = 0;
        float bi;
        float bj;
        float seen;
        for (bi = 0; bi < count; bi++)
        {
            if (sharelist[bi].party_id == "")
                continue;
            seen = FALSE;
            for (bj = 0; bj < bi; bj++)
            {
                if (sharelist[bj].party_id == sharelist[bi].party_id)
                    seen = TRUE;
            }
            if (seen)
                extra += 1;
        }
        float bonus = extra * PARTY_BONUS_PER_MEMBER;
        if (bonus > PARTY_BONUS_MAX)
            bonus = PARTY_BONUS_MAX;
        if (bonus > 0)
        {
            total_xp = ceil(total_xp * (1 + bonus));
            total_gold = ceil(total_gold * (1 + bonus));
        }
    }

    // Split XP/Gold without minting (E31): floor the per-player share and give the
    // remainder (at most count-1) to the top-damage attacker, so the total paid out
    // never exceeds the total. Per-player bonuses inside GiveExperience/GiveGold
    // (level modifier, spouse bonus) still apply on top of the share.
    float xp_base = floor(total_xp / count);
    float xp_rem = total_xp - xp_base * count;
    float gold_base = floor(total_gold / count);
    float gold_rem = total_gold - gold_base * count;

    for (float i = 0; i < count; i++)
    {
        entity p = sharelist[i];
        float xp_share = xp_base;
        float gold_share = gold_base;
        if (p == top_ent)
        {
            xp_share += xp_rem;
            gold_share += gold_rem;
        }

        // Fixed min/max values with diminishing returns handled inside
        GiveExperience(p, ent, xp_share, xp_share);
        GiveGold(p, ent, gold_share, gold_share);
    }
};

// ==================
// Assign Skill Point
// ==================
void(float which) CSEv_User_AddSkillPoint_f =
{
    // E1: only a logged-in, living player may spend skill points (same guard as
    // CSEv_UseItem_s / CSEv_EquipSpell_s)
    if (!self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
        return;

    if (self.skillpoints <= 0)
        return;

    // Skill names (for messages)
    string skill_name[18] =
    {
        "Unarmed", "Slash", "Pierce", "Bash", "Stealth", "Backstab",
        "Offensive Magic", "Defensive Magic", "Neutral Magic", "Endurance",
        "Spell Resist", "Archery", "Health Regen", "Mana Regen", "Haggle",
        "Climb", "Swim", "Acrobatics"
    };

    // Base cap per level, raised by Renown (M-10, 2026-12-08): +100 per Renown
    // (was +50; balance 2027-01-01, Renown paid ~+1.5% damage for a 1.15M XP
    // regrind), so a Renowned player can push skills higher, not just wider.
    // The cap is also the giants guardrail: at Renown 5 a mono-dumped damage
    // skill caps at 1510, still short of out-damaging Grumhold's mend solo.
    float cap = (self.level * 10) + 10 + 100 * self.renown;

    // Maximum hard caps for certain skills (0 = no extra cap)
    float skill_hardcap[18] =
    {
        0, 0, 0, 0, 225, 0, 0, 0, 0, 400, 0, 0, 240, 240, 0, 300, 300, 300
    };

    // Pointer to the actual skill variable
    float current;
    switch (which)
    {
        case 0: current = self.skill_unarmed; break;
        case 1: current = self.skill_slash; break;
        case 2: current = self.skill_pierce; break;
        case 3: current = self.skill_bash; break;
        case 4: current = self.skill_stealth; break;
        case 5: current = self.skill_backstab; break;
        case 6: current = self.skill_offensivemagic; break;
        case 7: current = self.skill_defensivemagic; break;
        case 8: current = self.skill_neutralmagic; break;
        case 9: current = self.skill_endurance; break;
        case 10: current = self.skill_spellresist; break;
        case 11: current = self.skill_archery; break;
        case 12: current = self.skill_healthregen; break;
        case 13: current = self.skill_manaregen; break;
        case 14: current = self.skill_haggle; break;
        case 15: current = self.skill_climb; break;
        case 16: current = self.skill_swim; break;
        case 17: current = self.skill_acrobatic; break;
        default: print("error: skill doesn't exist\n"); return;
    }

    // Determine effective cap (base cap + hard cap if any)
    float effective_cap = cap;
    if (skill_hardcap[which] > 0 && skill_hardcap[which] < cap)
        effective_cap = skill_hardcap[which]; // hard caps can only lower the level based cap, never raise it

    // Check if skill can be increased
    if (current >= effective_cap)
    {
        sprint(self, PRINT_HIGH, strcat(skill_name[which], " skill is maxed out\n"));
        return;
    }

    // Increment skill and reduce skill points. Renown bonus (2026-12-08): each point
    // is worth 1 + 0.2 per Renown (1.2 at Renown 1, 2.0 at Renown 5; was 0.1). The skills are
    // floats, like the job skills (+0.1 per action), so the fraction shows and feeds
    // the combat formulas. Clamped at the effective cap: hard caps are hard,
    // the renown bonus does not overshoot them.
    current = min(current + 1 + 0.2 * self.renown, effective_cap);
    self.skillpoints -= 1;

    // Write back to the proper skill variable
    switch (which)
    {
        case 0: self.skill_unarmed = current; break;
        case 1: self.skill_slash = current; break;
        case 2: self.skill_pierce = current; break;
        case 3: self.skill_bash = current; break;
        case 4: self.skill_stealth = current; break;
        case 5: self.skill_backstab = current; break;
        case 6: self.skill_offensivemagic = current; break;
        case 7: self.skill_defensivemagic = current; break;
        case 8: self.skill_neutralmagic = current; break;
        case 9: self.skill_endurance = current; break;
        case 10: self.skill_spellresist = current; break;
        case 11: self.skill_archery = current; break;
        case 12: self.skill_healthregen = current; break;
        case 13: self.skill_manaregen = current; break;
        case 14: self.skill_haggle = current; break;
        case 15: self.skill_climb = current; break;
        case 16: self.skill_swim = current; break;
        case 17: self.skill_acrobatic = current; break;
    }
};

// ==================
// Renown (remort, Tribes RPG)
// ==================

// A level-100 player starts over stronger: level and all 18 point-bought skills
// return to 0, and the Renown count goes up by 1, so every skill point spent from
// now on is worth 1 + 0.2*renown, and experience comes 10% faster per Renown
// (capped +50%, GiveExperience/GiveQuestExperience): the regrind itself gets
// shorter every time, not just stronger at the end of it. Job skills (Mining, Woodcutting, Fishing, Cooking) are
// NOT reset — they grow +0.1 per action, not from skill points, and they're kept.
// Everything else is kept too: gear, gold, spells, quests, guild, marriage,
// friends. The fresh start matches a new character (sv_player.qc): level 1, 100
// exp to the next level, 25 skill points to spend, 100 health, 25 mana.
void(entity p) Renown_Do =
{
    // E1: only a logged-in, living player may Renown (same guard as CSEv_User_AddSkillPoint_f)
    if (!p.loggedin || p.health <= 0 || p.deadflag == DEAD_DEAD)
        return;
    if (p.level < RENOWN_MIN_LEVEL)
        return;
    // No mid-fight / mid-cast / dungeon Renown: it full-heals and resets
    // stats, so it was a combat escape and a dungeon reset button.
    if (p.incombat && p.incombat_finished > time)
    {
        sprint(p, PRINT_HIGH, "You can't Renown in combat\n");
        return;
    }
    if (p.spellani_finished > time || p.fishcast_finished > time || p.fishing_finished > time)
    {
        sprint(p, PRINT_HIGH, "You can't Renown while casting or fishing\n");
        return;
    }
    {
        string mdl = world.model;
        float len = strlen(mdl);
        if (!Map_IsWorld())
        {
            sprint(p, PRINT_HIGH, "You can only Renown in the overworld\n");
            return;
        }
    }

    // All point-bought skills back to 0 (job skills untouched)
    p.skill_unarmed = 0;
    p.skill_slash = 0;
    p.skill_pierce = 0;
    p.skill_bash = 0;
    p.skill_stealth = 0;
    p.skill_backstab = 0;
    p.skill_offensivemagic = 0;
    p.skill_defensivemagic = 0;
    p.skill_neutralmagic = 0;
    p.skill_endurance = 0;
    p.skill_spellresist = 0;
    p.skill_archery = 0;
    p.skill_healthregen = 0;
    p.skill_manaregen = 0;
    p.skill_haggle = 0;
    p.skill_climb = 0;
    p.skill_swim = 0;
    p.skill_acrobatic = 0;

    // Fresh start, like a new character
    p.skillpoints = 25;
    p.level = 1;
    p.exp = 0;
    p.exp_next = 100;
    p.exp_oldnext = 0;
    p.max_health = 100;
    p.health = 100;
    p.max_mana = 25;
    p.mana = 25;
    p.stamina = 100;
    // Potion pools were sized off level-100 maxes; clear them and any cast.
    p.healthpot_heal_remaining = 0;
    p.healthpot_heal_rate = 0;
    p.healthpot_finished = 0;
    p.healthpot_buff_finished = 0;
    Herb_Clear(p);
    p.manapot_heal_remaining = 0;
    p.manapot_heal_rate = 0;
    p.manapot_finished = 0;
    p.manapot_buff_finished = 0;
    p.potion_use_finished = 0;
    p.spellani_finished = 0;
    p.cancast_finished = 0;

    p.renown += 1;

    // Save now: the reset must survive a crash or a logout right after it
    CSEv_Player_SaveChar(p, 0); // full save

    // Feedback (same sound and particles as a level-up)
    sound(p, CHAN_AUTO, "levelup.wav", 1, ATTN_NORM);
    pointparticles(PART_LEVELUP, p.origin);
    EventLog(p, sprintf("^3Renown %g reached! Each skill point is now worth %.1f.\n", p.renown, 1 + 0.2 * p.renown));
    NPC_SendMarkers(p); // level-locked quests may now hide their "!" again
};

// The character screen's Renown button, after its confirm dialog (cl_hud.qc)
void() CSEv_User_Renown =
{
    Renown_Do(self);
};
