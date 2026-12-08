//
// Experience / Leveling / Skill point systems
//

// =======================================
// Player Level-Up System
// =======================================
void(entity targ) Player_CheckLevelUp =
{
    // Loop to handle multiple levels if enough XP is gained, capped per call: a huge XP jump
    // (an inflated save, a big multiplier) used to gain every level in one frame, playing the
    // sound, event log, particles and NPC scans once per level. Leftover XP stays as overflow
    // and levels on the next XP gain, so no XP is lost.
    float levels = 0;
    while (targ.exp >= targ.exp_next)
    {
        if (levels >= 5)
            break;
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

    // Shared Experience: +5% EXP when your spouse is within MARRIAGE_BONUS_DIST (sv_social.qc)
    if (Marriage_SpouseNear(targ))
        amount *= 1.05;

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

    gold_multiplier = cvar("sv_goldmultiplier");
    if (gold_multiplier > 0)
        amount *= gold_multiplier;

    // Shared Fortune: +3% monster gold when your spouse is within MARRIAGE_BONUS_DIST (sv_social.qc).
    // Monster gold only: non-monster gold (quest rewards, etc.) passes world as the monster,
    // so it never gets the bonus.
    if (monster != world && Marriage_SpouseNear(targ))
        amount *= 1.03;

    amount = ceil(amount);
    targ.gold += amount;

    string eventlog_print = strcat("^3", ftos(amount), "^7 gold received!\n");
    EventLog(targ, eventlog_print);
};

// MonsterReward, Only reward players who did ≥10% of total damage
void(entity ent, entity killer) MonsterReward =
{
    float total_xp   = ceil(random_range(ent.exp_min, ent.exp));
    float total_gold = ceil(random_range(ent.gold_min, ent.gold));

    // Calculate total damage dealt by all attackers
    float total_damage = 0;
    for (float i = 0; i < 8; i++)
        if (ent.attackers[i])
            total_damage += ent.attacker_damage[i];

    if (total_damage <= 0)
        return;

    // Collect attackers who did at least 10% of total damage
    entity sharelist[8];
    float count = 0;

    for (float i = 0; i < 8; i++)
    {
        if (!ent.attackers[i])
            continue;

        // Check damage contribution
        if (ent.attacker_damage[i] >= total_damage * 0.10)
        {
            sharelist[count] = ent.attackers[i];
            count += 1;
        }
    }

    if (count <= 0)
        return;

    // Split XP/Gold evenly among valid attackers
    float xp_each   = total_xp / count;
    float gold_each = total_gold / count;

    for (float i = 0; i < count; i++)
    {
        entity p = sharelist[i];

        // Fixed min/max values with diminishing returns handled inside
        GiveExperience(p, ent, xp_each, xp_each);
        GiveGold(p, ent, gold_each, gold_each);
    }

    // IMPORTANT: wipe attacker tracking after rewards
    for (float i = 0; i < 8; i++)
    {
        ent.attackers[i] = world;
        ent.attacker_damage[i] = 0;
    }
};

// ==================
// Assign Skill Point
// ==================
void(float which) CSEv_User_AddSkillPoint_f =
{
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

    // Base cap per level
    float cap = (self.level * 10) + 10;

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

    // Increment skill and reduce skill points
    current += 1;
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