//
// Damage routines
//

void(entity targ, entity attacker, float damage, float silent) DoDamage;
void(entity targ, entity attacker) Poison_TryBite; // below: a spider bite can poison
void(entity targ, entity attacker) Monster_TryScorch; // sv_magic.qc: the fire creatures of the Titan Spine
float(entity attacker, vector org, float radius, float damage, float diminish, float silent) DoRadiusDamage;

// Food buff (Grilled Fish, Fish Stew): +N% of the attacker's base damage. The bonus is worked
// out on the raw damage, before armor, and its fraction is rounded up or down at random so the
// average gain is exactly N%. Rounding it up every time would turn +2.5% into a flat +1 at low
// damage. The base keeps its own fraction, so the buff can never make a hit weaker.
float(entity who, float dmg) Food_ScaleDamage =
{
	if (who.food_buff_finished <= time || who.food_damage_bonus <= 0)
		return dmg;
	float extra = dmg * who.food_damage_bonus / 100;
	float whole = floor(extra);
	if (random() < extra - whole)
		whole = whole + 1;
	return dmg + whole;
};

// Berserk (alcohol, enums.qc): same rounding as Food_ScaleDamage, melee and ranged only.
// The two call sites below are the food sites, so spells never get it (the mana-regen cost
// is the caster's reason to think twice, not a second penalty on spell damage).
float(entity who, float dmg) Berserk_ScaleDamage =
{
	if (who.classname != "player" || who.berserk_finished <= time || who.berserk_tier <= 0)
		return dmg;
	float extra = dmg * Berserk_DamagePct(who.berserk_tier) / 100;
	float whole = floor(extra);
	if (random() < extra - whole)
		whole = whole + 1;
	return dmg + whole;
};

// A player resting at a bonfire is left alone by monsters completely: they don't pick them as a target
// (sv_enemy_ai.qc), and what is already in the air (arrow, spell, swing) does nothing. Other players are not affected.
float(entity targ, entity attacker) Combat_RestingFrom =
{
	if (targ.classname != "player" || !targ.bonfire)
		return FALSE;
	return (attacker.flags & FL_MONSTER) != 0;
};

// Rings and necklace (2026-12-26): total of one effect over the three slots (Jewel_Total, enums.qc). 0 for monsters.
float(entity who, float effect) Jewel_Bonus =
{
	if (who.classname != "player")
		return 0;
	return Jewel_Total(who.ring1name, who.ring2name, who.necklacename, effect) + Aura_Bonus(who, effect) + Vamp_Bonus(who, effect); // + party auras (sv_auras.qc) + the fever, the night (sv_vampire.qc)
};

// +N% on the raw damage, rounded up or down at random like Food_ScaleDamage so small bonuses still average out
float(entity who, float dmg, float effect) Jewel_ScaleDamage =
{
	float extra = dmg * Jewel_Bonus(who, effect) / 100;
	if (extra <= 0)
		return dmg;
	float whole = floor(extra);
	if (random() < extra - whole)
		whole = whole + 1;
	return dmg + whole;
};
void(entity player, string itemname, float count) RemoveFromInventory;
void(float ignore_switch_cooldown) Player_UnequipMainhand;
float(entity player, string itemname) HasItem;
void(entity targ, entity attacker, float damage) RegisterAttacker;
void() DoJob_Hatchet;
void() DoJob_Pick;
void() DoJob_Fishing;
void(entity e) Fishing_ForceOff;

.entity last_hit_attacker;
.float last_hit_time;
.float attack_id;
.float last_hit_attackid;
// Cleave event-log compile (Jeremy, 2027-01-01; mauls added cook pass B so
// every radius swing logs the same way): while a player's sword or maul
// swing (DoRadiusDamage) is resolving, DoDamage adds each
// hit's shown damage here instead of logging a line per target, and the
// swing emits one averaged line at the end. Server-only; the line goes
// out as a plain EventLog string, so no client/payload change.
.float cleave_collect;
.float cleave_hits;
.float cleave_total;
.float cleave_wards;
.float cleave_backstabs;
.float cleave_attack_id; // swing the pending air-cleave compile belongs to
.float cleave_pending; // air sweeps collected, line not yet emitted
.float attack_event_fired;
.float attack_event_next;

// E29: attacker-tracking overflow. attackers[8] / attacker_damage[8] are fixed in
// sv_defs.qc (read-only), so attackers 9-16 live here. Declared identically in
// sv_expsys.qc (MonsterReward reads them); same duplicate-declaration pattern as
// .vector last_origin (sv_enemy_ai.qc + sv_defs.qc).
.entity overflow_attackers[8];
.float overflow_damage[8];
.float overflow_time[8]; // last-hit time, as attacker_time (sv_defs.qc)
.string overflow_name[8]; // attacker loginname at hit time, as attacker_name (sv_defs.qc)

// A new swing: DoRadiusDamage only hits each target once per attack_id. Town guards call this (sv_ally_ai.qc),
// players and monsters bump it in CSEv_DoAttack_Melee_v.
void(entity e) Combat_NextAttackId =
{
	if (!e.attack_id)
		e.attack_id = 1;
	else
		e.attack_id = (e.attack_id + 1) % 100000; // wrap after 100k
};

float(entity enemy, entity defender) check_block =
{
    vector vec = enemy.origin - defender.origin;
    vec_z = 0; // flatten to XY plane (ignore Z / vertical)
    vec = normalize(vec);

    // calculate defender's forward direction using yaw only
    makevectors([0, defender.angles_y, 0]); // only yaw
    float dot = vec * v_forward;

    if (dot > 0.7)
        return TRUE;
    return FALSE;
};

// Backstabbing is what daggers are for: the skill bonus for piercing weapons, plus DAGGER_BACKSTAB times the dagger's own average hit
// for players (2026-12-27). Whips pierce too but are no daggers: they get neither.
#define DAGGER_BACKSTAB 1.5
float(entity attacker) Dagger_Backstab =
{
	float bonus;
	if (attacker.attack_type != 2 || Is_Whip(attacker.main_hand))
		return 0;
	bonus = Skill_DamageBonus(attacker.skill_pierce) * attacker.attack_speed / 1.5;
	if (attacker.classname == "player")
		bonus += (attacker.attack_power_min + attacker.attack_power_max) * 0.5 * DAGGER_BACKSTAB;
	return ceil(bonus);
};

// Return TRUE only when this attacker is behind the defender.
float(entity attacker, entity defender) check_backstab =
{
	vector properangle = defender.angles;
	properangle_x = properangle_z = 0;
	makevectors(properangle);

	if (vlen(attacker.origin - (defender.origin - v_forward * 32)) < 15)
		return TRUE;
	return FALSE;
};

// Stagger immunity (GB-1, 2026-12-08): a target that was just staggered
// cannot be re-staggered until 0.5s after the stagger ends, so a fast
// weapon or shield bash cannot keep it locked forever. Call this instead
// of setting stagger_finished directly. Returns TRUE if the stagger was
// applied, FALSE if the target was immune — damage and other effects
// still apply, only the stagger is skipped. Sites that also lock the
// view should set lockview_finished only when this returns TRUE.
float(entity targ, float duration) Combat_TryStagger =
{
	if (targ.giant) // goes down after enough of a beating, not from one blow (sv_giants.qc)
		return FALSE;
	// Run-back monsters are invulnerable (DoDamage) and must keep moving
	// home: staggering one froze it in the dizzy pose while party hits
	// kept refreshing the stagger (2026-12-23 stuck bandit).
	if ((targ.flags & FL_MONSTER) && targ.ai_mode == AI_RUNBACK)
		return FALSE;
	if (time < targ.stagger_immune_finished)
		return FALSE;
	// Poise (2026-12-24): high stagger_resist monsters (zombies 0.85) rarely
	// flinch or stun - the hit still damages, it just doesn't interrupt.
	// Parry punish (Combat_ParryStagger) deliberately ignores this.
	if (targ.stagger_resist > 0)
	{
		if (random() < min(targ.stagger_resist, 0.95))
			return FALSE;
	}
	if (duration > 5)
		duration = 5; // watchdog: no stagger may lock anyone longer
	targ.stagger_finished = time + duration;
	targ.stagger_immune_finished = targ.stagger_finished + 0.5;
	return TRUE;
};

// Parry punish: a successful parry ALWAYS staggers the attacker, stagger
// immunity does not apply. (Combat_TryStagger silently dropped the parry
// stun whenever the attacker was still immune, e.g. 1.3s after any normal
// hit on it, so the parry negated the attack but nothing was stunned.)
// Never shortens a stagger that is already running longer, and still arms
// the 0.5s immunity afterwards so an ordinary hit cannot cut the stun short
// (the original GB-1 goal). Returns TRUE always.
float(entity targ, float duration) Combat_ParryStagger =
{
	if (targ.giant)
		return FALSE;
	if ((targ.flags & FL_MONSTER) && targ.ai_mode == AI_RUNBACK)
		return FALSE;
	float stun_end = time + duration;
	if (targ.stagger_finished < stun_end)
		targ.stagger_finished = stun_end;
	targ.stagger_immune_finished = targ.stagger_finished + 0.5;
	return TRUE;
};

// A maul came down on a raised shield (MAUL_*, sh_customdefs.qc). The caller has checked that the target faces the attacker, blocks and
// didn't parry, and takes half the block value off the damage
void(entity attacker, entity targ) Maul_BreakGuard =
{
	float stun = MAUL_STUN;
	targ.blocking = FALSE;
	if (targ.classname == "player")
	{
		stun = MAUL_STUN_PLAYER;
		targ.stamina = max(0, targ.stamina - MAUL_STUN_STAMINA);
		EventLog(targ, "^1Your guard is broken!");
	}
	if (Combat_TryStagger(targ, stun))
	{
		targ.anistate = ANISTATE_IMPACT;
		targ.lockview_finished = time + stun;
		targ.stagger_immune_finished = targ.stagger_finished + 2.0; // no stunlock, as for the other guard breaks
	}
	if (attacker.classname == "player")
		EventLog(attacker, "^2Guard broken!");
	sound(targ, CHAN_BODY, "shield2.wav", 1, ATTN_NORM);
};

// Shield bash cooldown (M-4, 2026-12-08): a bash can only be used once
// every 2 seconds, so it cannot be chained every 1s to perma-drain a
// blocking player. Separate from melee_finished (the 1s self-lock), so
// the attacker can still swing a weapon between bashes.
.float bash_finished;

void() DoAttack_ShieldBash =
{
	if (self.melee_finished > time)
		return;
	if (self.bash_finished > time)
		return;
	if (self.cast_finished > time)
		return;

	if (self.flags & FL_ONGROUND)
		self.velocity = [0, 0];

	// stamina drain on swing
	if (self.classname == "player")
	{
		float stamcalc = 15 - (self.skill_endurance * 0.015); // calculation, same as regular sword swing
		if (self.stamina <= 0)
			return;
		self.stamina = max(-30, self.stamina - stamcalc);
		self.stamina_spend_finished = time + 0.6;
	}

	makevectors (self.angles);
	vector source = self.origin + '0 0 16';
	traceline (source, source + v_forward * 64, MOVE_TRIGGERS, self);

	if (trace_ent.takedamage && trace_ent.health > 0 && trace_ent.deadflag == DEAD_NO && trace_ent.godmode_finished < time)
	{
		// PVP
		if (self.classname == "player" && trace_ent.classname == "player")
		{
			if (Party_SameParty(self, trace_ent))
			{
				if (!Spar_CanFight(self, trace_ent))
					return;
			}
			if (self.pvp != 1 || trace_ent.pvp != 1)
			{
				if (!Spar_CanFight(self, trace_ent))
					return;
			}
			self.incombat = trace_ent.incombat = TRUE; // Turn off health regen, flag players for incombat
			self.incombat_finished = trace_ent.incombat_finished = time + 30; // keep players locked in combat
		}
		if (trace_ent.parry_finished < time)
		{
			// Bash damage (2026-12-08): shield block value + Unarmed skill.
			// DoDamage handles the guards (allies, godmode), XP/gold credit,
			// aggro and death.
			// M-4 (2026-12-08): the bash now respects half the target's
			// total armor (all slots), or it is the only melee tool that
			// works against a geared opponent. Floored at 1.
			float bashdmg = self.blockvalue + Skill_DamageBonus(self.skill_unarmed);
			float basharmor = trace_ent.armorvalue + trace_ent.helmetvalue + trace_ent.greavesvalue + trace_ent.capevalue + trace_ent.bootsvalue + trace_ent.shouldersvalue + trace_ent.glovesvalue + trace_ent.ring1value + trace_ent.ring2value + trace_ent.necklacevalue;
			// An Ascendant weapon in the main hand lends its +10% against
			// players to the bash too (item text; PvP_WeaponMul, sv_wargames.qc)
			if (WG_Both(self, trace_ent))
				bashdmg = WG_Armor(trace_ent, bashdmg * WG_Scale(self, trace_ent) * 0.6 * PvP_WeaponMul(self));
			else if (PvP_BothPlayers(self, trace_ent))
				bashdmg = PvP_ArmorShare(trace_ent, bashdmg * 0.6 * PvP_WeaponMul(self)); // same 0.6 the War Games path uses
			else
				bashdmg -= basharmor / 2;
			if (bashdmg < 1)
				bashdmg = 1;
			DoDamage(trace_ent, self, bashdmg, FALSE);

			// Only push, stagger or break the guard of a target that
			// survived the bash.
			if (trace_ent.health > 0 && trace_ent.deadflag == DEAD_NO)
			{
				// Pushing
				vector dir = trace_ent.origin - self.origin;
				dir = normalize(dir);
				trace_ent.velocity = '0 0 0';
				trace_ent.flags &= ~FL_ONGROUND;
				trace_ent.velocity_z += 125;
				trace_ent.velocity = trace_ent.velocity + dir * 200;
				//
				if (Combat_TryStagger(trace_ent, 3))
				{
					trace_ent.anistate = ANISTATE_IMPACT;
					trace_ent.lockview_finished = time + 3;
				}
				// Knock target out of casting
				trace_ent.cast_finished_spell = "";
				trace_ent.cast_finished = time;
				//
				// Guard break / stamina drain (2026-12-08): if the target
				// is blocking and facing us, a bash breaks a monster's
				// guard outright and drains a player's stamina by half
				// their bar. Monsters reset stamina to 100 every think,
				// so the stamina = 0 below is symbolic — the real effect
				// on a monster is blocking = FALSE + the 4.5s stagger.
				// (Jeremy explicitly allowed breaking a monster's guard
				// here, the one exception to monsters never being
				// stamina-staggered.)
				if (check_block(self, trace_ent) && trace_ent.blocking)
				{
					if (trace_ent.flags & FL_MONSTER)
					{
						trace_ent.stamina = 0;
						trace_ent.blocking = FALSE;
						if (Combat_TryStagger(trace_ent, 4.5))
							trace_ent.lockview_finished = time + 4.5;
						EventLog(self, "^2Guard broken!");
					}
					else if (trace_ent.classname == "player")
					{
						// M-4 (2026-12-08): PvP stamina drain reduced
						// 50 -> 30, so two bashes no longer drain a full bar.
						trace_ent.stamina -= 30;
						if (trace_ent.stamina < 0)
							trace_ent.stamina = 0;
						EventLog(self, "^2Guard weakened!");
						EventLog(trace_ent, "^1Your stamina is drained!");
					}
				}
				sound (trace_ent, CHAN_BODY, "shield2.wav", 1, ATTN_NORM);
			}
		}
		else // parry
		{
			float parry = TRUE;
			EventLogId(trace_ent, EVLOG_PARRY, 0);
			trace_ent.anistate = ANISTATE_PARRY;
			trace_ent.melee_finished = time + 0.5;

			// apply effects
			self.anistate = ANISTATE_IMPACT;
			// Parry punish always lands (Combat_ParryStagger ignores stagger
			// immunity) and arms immunity so one ordinary hit cannot
			// shorten the 4s punish to 0.8s.
			Combat_ParryStagger(self, 4);
			self.lockview_finished = time + 4;
			sound (self, CHAN_AUTO, "parry.wav", 1, ATTN_NORM);
		}
	}
	sound (self, CHAN_WEAPON, "shield3.wav", 1, ATTN_NORM);
	self.bash_finished = time + 2;
	self.melee_finished = time + 1;
	self.lockview_finished = time + 1;
};

// =======================================
// MAIN MELEE ATTACK FUNCTION - Traceline
// =======================================
.float staminamessage_finished;
.float inair_swing_sfx;
.float inair_wall_sfx; // wall-hit FX already played this airtime (reset on landing, sv_player.qc)
// Jump-attack bonus latch: set when an air-melee swing STARTS (sv_player.qc
// CSEv_User_StartAttack_, which already requires a real jump: pressedJump).
// Eligibility used to be re-tested at the moment a sweep connected
// (!FL_ONGROUND && inair_count >= 0.25), so an early sweep, a sweep that
// arrived after touchdown, and the client's landing sweep all connected
// UNBONUSED and the per-swing dedupe then ate the swing -- the same jump
// attack hit for 22 one time and 9 the next. The latch makes the rule
// simply: a swing started airborne after a jump is a jump attack whenever
// it connects, landing sweep included. airmelee_until bounds the latch
// (and lets the landing sweep in even if Anistate_Handler already cleared
// ANISTATE_AIRMELEE for a fast weapon); the 2s per-target immunity below
// remains the anti-spam gate.
.float airmelee_bonus;
.float airmelee_until;
// Set when a non-slash air swing's direct hit actually lands (DoDamage
// below): the swing is spent, so later sweeps of the same swing early-out
// instead of traceboxing every 100ms for a second target. Slash is exempt
// (its cleave is meant to keep sweeping and catch more targets; it never
// sets this). Cleared on the first sweep of each air swing --
// attack_event_fired is still FALSE then (StartAttack reset it, the first
// sweep sets it) -- so a stale flag from the previous swing can never eat
// the next swing's opening sweep.
.float airmelee_connected;
string() Whip_Sound = // wa-PISH, by what the lash is made of (dev/tools/sounds/make_whips.py)
{
	string tier = substring(self.main_hand, 0, 4);
	float r = floor(random() * 2.99) + 1;
	if (tier == "Mith")
		return (r > 1.5) ? "whipi1.wav" : "whipi2.wav";
	if (tier == "Suns" || tier == "Tita") // both glow
		return (r > 1.5) ? "whipf1.wav" : "whipf2.wav";
	return sprintf((tier == "Iron" || tier == "Stee") ? "whipc%g.wav" : "whip%g.wav", r);
};

string() Whip_HitSound = // the same lash when it hits: a bigger WA-PISH
{
	string tier = substring(self.main_hand, 0, 4);
	float r = floor(random() * 2.99) + 1;
	if (tier == "Mith")
		return (r > 1.5) ? "whiphiti1.wav" : "whiphiti2.wav";
	if (tier == "Suns" || tier == "Tita") // both glow
		return (r > 1.5) ? "whiphitf1.wav" : "whiphitf2.wav";
	return sprintf((tier == "Iron" || tier == "Stee") ? "whiphitc%g.wav" : "whiphit%g.wav", r);
};

// The end of the lash is the part that bites: +25% from there, for players
// After a player's trace from a to b: did it pass within pad of a giant? Then that is what it hit. Giants are SOLID_CORPSE (nobody
// gets stuck in their legs), which a player's own traces don't see, and a box says little about something with a neck and a tail
void(vector a, vector b, float pad) Giant_Meet =
{
	entity g;
	if (self.classname != "player")
		return;
	g = Giant_Trace(a, b, pad);
	if (!g)
		return;
	trace_ent = g;
	trace_fraction = 0.5;
	trace_endpos = giant_hit;
	trace_plane_normal = normalize(a - b);
};

float(entity targ, float dmg) Whip_TipDamage =
{
	vector d = (targ.giant ? Giant_Near(targ, self.origin + '0 0 32') : targ.origin) - self.origin;
	d_z = 0;
	if (self.classname != "player" || !Is_Whip(self.main_hand) || vlen(d) < WHIP_REACH * WHIP_TIP_FROM)
		return dmg;
	return dmg * WHIP_TIP_BONUS;
};

void(vector ang) CSEv_DoAttack_Melee_v =
{
	float blocked = FALSE;
	float airmelee = FALSE;
	float stepcounter = FALSE;
	if (self.classname == "player")
	{
		if (Mount_Dismount(self))
			return;
		if (!self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD || self.stagger_finished > time)
			return;
		// A step counter owns one hit event, sent by its animation at 40% of the clip.
		// If the clip was queued/late-played (packet loss or a superseding state), the
		// server's anistate may already be NONE by the time the event arrives; keep a
		// short grace token from the counter start so that hit is not silently lost.
		if (self.anistate == ANISTATE_STEPCOUNTER)
			stepcounter = TRUE;
		else if (self.stepcounter_hit_finished > time)
			stepcounter = TRUE;
		if (self.anistate != ANISTATE_PUNCH && self.anistate != ANISTATE_SLASH &&
			self.anistate != ANISTATE_STAB && self.anistate != ANISTATE_SMASH &&
			self.anistate != ANISTATE_AIRMELEE && self.anistate != ANISTATE_STEPCOUNTER &&
			self.anistate != ANISTATE_FISHCAST && !stepcounter)
		{
			// Landing sweep of a latched air swing whose anistate already
			// cleared (fast weapon: melee_finished passed before touchdown,
			// Anistate_Handler drops AIRMELEE on landing). The swing was
			// started airborne; its final sweep is still owed.
			if (!(self.airmelee_bonus && self.airmelee_until > time))
				return;
		}
		if (self.anistate == ANISTATE_AIRMELEE || (self.airmelee_bonus && self.airmelee_until > time && self.anistate == ANISTATE_NONE))
		{
			airmelee = TRUE;
			if (!self.attack_event_fired)
				self.airmelee_connected = FALSE; // first sweep of a new air swing
			else if (self.airmelee_connected && self.attack_type != 1)
				return; // direct hit already landed this swing; slash keeps sweeping
			if (self.attack_event_next > time) return;
			self.attack_event_next = time + 0.10; // 100ms sweeps through the jump arc
		}
		else
		{
			if (self.attack_event_fired) return;
			self.attack_event_fired = TRUE;
			if (stepcounter)
				self.stepcounter_hit_finished = 0; // consume the late-play grace token
		}
		self.stepcounter_attack_active = stepcounter;
	}
	else if (!(self.flags & FL_MONSTER))
		return;

	// Hatchet runs its own code if one is equipped
	if (self.main_hand == "Hatchet")
	{
		DoJob_Hatchet();
		return;
	}
	// Mining runs its own code if one is equipped
	if (self.main_hand == "Mining Pick")
	{
		DoJob_Pick();
		return;
	}
	if (self.main_hand == "Fishing Rod")
	{
		DoJob_Fishing(); // sets the locks
		return;
	}

    // -------------------------------
    // Increment attack_id safely
    // -------------------------------
    // An air swing sweeps repeatedly (every 100ms + one landing sweep) but is
    // ONE swing: keep its attack_id across sweeps so the cleave/direct dedupe
    // below lands it at most once per target. It used to mint a fresh id per
    // sweep, so a connecting jump attack could hit again on the next sweep
    // until the jump-hit immunity happened to arm.
    if (!(airmelee && self.attack_event_fired))
    {
        if (!self.attack_id)
            self.attack_id = 1;
        else
            self.attack_id = (self.attack_id + 1) % 100000; // wrap after 100k
    }
    if (airmelee)
        self.attack_event_fired = TRUE;

    if (self.flags & FL_ONGROUND)
        self.velocity = [0, 0];

    // calculate base damage
    float damage = ceil(random_range(self.attack_power_min, self.attack_power_max));

    // Skill scaling (diminishing returns via Skill_DamageBonus), scaled by
    // attack interval (balance 2026-12-22): a flat per-hit bonus made fast
    // weapons (dagger 0.4s, unarmed 0.3s) dominate and slow ones (club
    // 1.5s, bow 1.6s) worthless at high skill. Bonus x interval = constant
    // DPS contribution regardless of weapon speed. Cleave uses this same
    // damage roll, so it inherits the scaling.
    if (!self.attack_type) // unarmed (players) / beast bite (monsters)
    {
        // The unarmed attack-speed curve is a PLAYER rule. It used to run
        // for monsters too, clobbering every attack_type 0 spawn's
        // attack_speed to 3.0 after its first hit (wolves 1.1, spiders
        // 1.3, zombies 2.0 all became 3s between attacks, and the client
        // stretched their clips to match) - the dire wolf's poor attack.
        if (self.classname == "player")
        {
            self.attack_speed = 3 - (self.skill_unarmed * 0.0145);
            if (self.attack_speed < 0.3)
                self.attack_speed = 0.3;
        }
        damage += (Skill_DamageBonus(self.skill_unarmed) * 0.55 * self.attack_speed);
    }
    else if (self.attack_type == 1) // slash
        damage += Skill_DamageBonus(self.skill_slash) * self.attack_speed;
    else if (self.attack_type == 2) // pierce
        damage += Skill_DamageBonus(self.skill_pierce) * self.attack_speed;
    else if (self.attack_type == 3) // bashing
        damage += Skill_DamageBonus(self.skill_bash) * self.attack_speed;
    else
        damage += Skill_DamageBonus(self.skill_archery) * self.attack_speed;

    // Food buff on the base damage: this covers the slash cleave (DoRadiusDamage) as well as direct hits
    damage = Jewel_ScaleDamage(self, Berserk_ScaleDamage(self, Food_ScaleDamage(self, damage)), JEWEL_MELEE);
    self.vamp_swing = time; // DoDamage: this was a blow, no spell (Vamp_Hit, sv_vampire.qc)

    // Aim direction
    if (self.flags & FL_CLIENT)
    {
        if (ang) // lock-on active
        {
            makevectors(ang);
            self.angles_x = ang_x;
            self.fixangle = TRUE;
        }
        else
            makevectors(self.v_angle);
    }
    else
        makevectors(self.angles);

    vector source = self.origin + '0 0 32';
    if ((airmelee && self.attack_type != 1) || self.attack_type == 1 || (self.flags & FL_MONSTER))
        // Direct air attacks (dagger/club/unarmed) swept a hair-thin ray from
        // feet+32: at jump apex (~46u base, up to ~110u with Acrobatics) a
        // level-aimed ray passes clean over a 56u-tall target, and 16u of
        // lateral offset missed entirely. Sweep a box instead: +-14u lateral,
        // +-28u vertical, so a level swing connects through the whole arc
        // while still needing to be aimed at the target.
        // Ground slash gets the same box as its cleave gate (2026-12-17):
        // the thin ray was the only thing deciding whether the cleave sphere
        // (centre 42u, radius 1.4x reach, front half-plane + LOS per target)
        // ran at all, so a goblin 17u off centreline, or below/above the
        // feet+32 ray on a slope or step, whiffed a swing that visually
        // connected. The box only opens the gate; the cleave still decides
        // who is hit, so reach/facing/LOS rules are unchanged.
        // Monsters get the box for every attack type (2026-12-23): a beast
        // bite on the thin ray whiffed on slopes/steps and 16u of lateral
        // offset, which read as the wolf having no attack range at all.
        tracebox(source, [-14, -14, -28], [14, 14, 28], source + v_forward * self.attack_length, MOVE_TRIGGERS, self);
    else
        traceline(source, source + v_forward * self.attack_length, MOVE_TRIGGERS, self);
	Giant_Meet(source, trace_endpos, 14);

    // Play swing SFX (only once per air-swing)
    if (!self.inair_swing_sfx)
    {
        if (!self.attack_type)
            sound(self, CHAN_WEAPON, "punch1.wav", 1, ATTN_NORM);
        else if (self.attack_type == 1)
            sound(self, CHAN_WEAPON, "sword1.wav", 1, ATTN_NORM);
        else if (self.attack_type == 2)
            sound(self, CHAN_WEAPON, Is_Whip(self.main_hand) ? Whip_Sound() : "dagger1.wav", 1, ATTN_NORM);
        else if (self.attack_type == 3)
            sound(self, CHAN_WEAPON, "club1.wav", 1, ATTN_NORM);
    }
    if (!(self.flags & FL_ONGROUND) || airmelee)
        self.inair_swing_sfx = TRUE; // landing sweep included: one swing, one sound

	// Mauls: the blow lands on the ground, whether or not somebody stood in the way (MAUL_*, sh_customdefs.qc). The cracks, dust and
	// shaking are drawn by the clients (cl_maul.qc)
	if (Is_Maul(self.main_hand))
	{
		vector slam = v_forward;
		slam_z = 0;
		slam = self.origin + '0 0 20' + normalize(slam) * MAUL_AHEAD;
		if (!airmelee || (self.flags & FL_ONGROUND)) // jumping: once, on landing
		{
			sound(self, CHAN_BODY, random() < 0.5 ? "maul1.wav" : "maul2.wav", 1, ATTN_NORM);
			DoRadiusDamage(self, slam, MAUL_RADIUS, damage, TRUE, FALSE);
		}
		return;
	}

	if (trace_fraction == 1.0) // hit nothing
	{
		// Airborne slash is exempt from this gate: the cleave sphere below
		// (front half-plane, LOS
		// checked per target) is the real hit test, but it only ran when this
		// thin centre ray happened to touch something within attack_length.
		// Mid-jump the ray sails over the target's head (source is feet+32,
		// target is 56u tall, so any apex above 24u misses level aim) and the
		// cleave never tested at all -- the swing looked like it connected
		// and whiffed. Ground slash keeps the old gate.
		if (!(airmelee && self.attack_type == 1))
			return;
	}

	// Particle on object hit. Only on an actual impact: the airborne-slash
	// exemption above lets a swing that hit NOTHING (trace_fraction == 1,
	// trace_ent == world, takedamage 0) reach here so the cleave can run,
	// and this block then spawned wall-hit particles + a tink in thin air
	// at the sword tip on every 100ms sweep. Trigger volumes (zone /
	// changelevel) are invisible and are not something a blade strikes.
	// An air swing also sweeps repeatedly, so its wall FX play once per
	// airtime like the swing sound, not once per sweep.
	if (trace_fraction < 1 && !(trace_ent.takedamage) && trace_ent.solid != SOLID_TRIGGER)
	{
		if (!(airmelee && self.inair_wall_sfx))
		{
			vector partorg = trace_endpos - v_forward * 4;
			pointparticles(PART_MELEE_HITWALL, partorg);
			if (self.attack_type != 3)
				sound(self, CHAN_AUTO, "hitw_tink.wav", 1, ATTN_NORM);
			else
				sound(self, CHAN_AUTO, "hitw_bash.wav", 1, ATTN_NORM);
		}
		if (airmelee)
			self.inair_wall_sfx = TRUE;
	}

    damage = Whip_TipDamage(trace_ent, damage);

    // ===========================
    // RADIUS DAMAGE FOR SLASH
    // ===========================
    if (self.attack_type == 1)
    {
        // Radius cleave attack handles jump, parry, FX, and attack_id internally.
        // Airborne, use a tighter sphere than the ground cleave (centre 34u
        // ahead, radius attack_length+8: a 64u sword reaches ~89u origin-to-
        // origin at base jump apex, ~55u lateral) -- the ground sphere
        // (42u / 1.4x) ungated would catch targets ~119u ahead at apex,
        // nearly double the weapon's reach.
        if (airmelee)
            DoRadiusDamage(self, self.origin + v_forward * 34, self.attack_length + 8, damage, TRUE, FALSE);
        else
            DoRadiusDamage(self, self.origin + v_forward * 42, self.attack_length * 1.4, damage, TRUE, FALSE);
        return; // skip the rest of the function
    }

    // ===========================
    // DIRECT HIT LOGIC (non-slash)
    // ===========================
    entity targ = trace_ent;
    if (!targ || !targ.takedamage || targ.health <= 0 || targ.deadflag != DEAD_NO)
        return;
    if ((self.flags & FL_MONSTER) && (targ.flags & FL_MONSTER))
        return; // monsters cannot hit each other

	if (targ.godmode_finished > time)
		return;
	// One hit per air swing, however many sweeps it takes to connect
	if (airmelee && targ.last_hit_attacker == self && targ.last_hit_attackid == self.attack_id)
		return;

    // -------------------------------
    // PVP checks
    // -------------------------------
    if (self.classname == "player" && targ.classname == "player")
    {
        if (Party_SameParty(self, targ))
        {
            if (!Spar_CanFight(self, targ))
                return;
        }
        if (self.pvp != 1 || targ.pvp != 1)
        {
            if (!Spar_CanFight(self, targ))
                return;
        }

        self.incombat = targ.incombat = TRUE;
        self.incombat_finished = targ.incombat_finished = time + 30;
        damage *= WG_Scale(self, targ);
    }

    if (airmelee)
    {
        targ.last_hit_attacker = self;
        targ.last_hit_attackid = self.attack_id;
    }

    // -------------------------------
    // Jump attack logic
    // -------------------------------
    // Latched at swing start (see airmelee_bonus above): an air-melee swing
    // is a jump attack whenever it connects -- early sweep, late sweep
    // arriving after touchdown, and the landing sweep included. The old
    // connect-time test (!FL_ONGROUND && inair_count >= 0.25) cancelled the
    // bonus exactly when the player landed with the animation still going:
    // FL_ONGROUND set, inair_count reset to 0, sweep connects unbonused.
    // Non-air-melee swings (falling slash off a ledge) keep the old
    // 0.25s-airborne test.
    float jumpattack = FALSE;
    if (airmelee && self.airmelee_bonus)
        jumpattack = TRUE;
    else if (!(self.flags & FL_ONGROUND) && self.inair_count >= 0.25)
        jumpattack = TRUE;
    // The 2s jump-hit immunity only withholds the 1.75x bonus now. It used to
    // return above, silently eating ALL melee (ground follow-ups included)
    // against that target for 2s after a jump hit.
    float jump_bonus = jumpattack;
    if (targ.jumpattack_hit_finished > time)
        jump_bonus = FALSE;

    // -------------------------------
    // Backstab check
    // -------------------------------
    float backstab = FALSE;
    float bs_damage = 0;
    if (check_backstab(self, targ) && !jump_bonus) // suppressed only when the bonus actually applies; an immunity-withheld jump hit from behind still backstabs
    {
        bs_damage = Skill_DamageBonus(self.skill_backstab);
        bs_damage += Dagger_Backstab(self);
        if (bs_damage < 1)
            bs_damage = 1;
        backstab = TRUE;
        sound(targ, CHAN_AUTO, "backstab.wav", 1, ATTN_NORM);

        if (self.classname == "player")
            EventLogId(self, EVLOG_BACKSTAB, bs_damage);

        if (targ.classname == "player")
        {
            if (Combat_TryStagger(targ, 3.5))
            {
                EventLogId(targ, EVLOG_STAGGERED, 0);
                targ.lockview_finished = time + 3.5;
                // M-14 (2026-12-08): a backstab-staggered victim cannot
                // be re-staggered for 2s after the stagger ends, so a
                // backstab cannot chain into a stunlock. The dodge-out
                // counterplay is unchanged.
                targ.stagger_immune_finished = targ.stagger_finished + 2.0;
            }
        }
    }

    // -------------------------------
    // Jump bonus multiplies BEFORE block, matching the cleave path (direct
    // used to multiply after block subtraction, so a blocked jump hit lost
    // far more than a blocked jump slash). Immunity is armed after the
    // parry check below, so a parried jump hit does not burn the window.
    if (jump_bonus)
        damage *= 1.60;
    if (self.classname == "player" && self.sprint_attack)
        damage *= 1.10; // sprint attack: momentum bonus, latched at swing start

    // Block / Parry logic
    // -------------------------------
    float parry = FALSE;
    if (check_block(self, targ) && targ.blocking && !backstab)
    {
        float stamcalc_block = 20 - (targ.skill_endurance * 0.015);

        // M-13 (2026-12-08): in PvP, blocking costs double stamina, so
        // turtling is not nearly unbreakable by normal attacks. PvE
        // blocks are unchanged.
        if (self.classname == "player" && targ.classname == "player")
            stamcalc_block *= 2;

        // (2026-12-09): scale the cost by the damage the block actually
        // prevents. Armor is subtracted after the block, so a hit armor
        // already reduces to 1 is not made worse by the block — charging
        // full stamina for preventing 0 damage made blocking vs gear a
        // stamina trap. Parry stays the better answer: it negates the
        // hit entirely and punishes the attacker.
        // Player fights price it off the armor-share pipeline the blow
        // really takes (PvP_BlockPrevented, sv_wargames.qc): the flat
        // model below put both terms on the 1-damage floor at endgame
        // armor and pinned every PvP block at the 5-stamina minimum.
        // PvE keeps the flat model, which is its real pipeline. The
        // step-counter 1.5x lands after the block subtraction below, so
        // both terms carry it; bs_damage is 0 here (block gate is
        // !backstab) and WG_Scale is 1 outside a battle.
        float stamcalc_full = stamcalc_block;
        float prevented = 0;
        if (self.classname == "player" && targ.classname == "player")
        {
            float stepmul = stepcounter ? 1.5 : 1;
            prevented = PvP_BlockPrevented(self, targ, damage * stepmul + bs_damage * WG_Scale(self, targ), (damage - PvP_BlockValue(targ, self)) * stepmul + bs_damage * WG_Scale(self, targ), PvP_WeaponMul(self));
            if (PvP_BlockValue(targ, self) > 0)
                stamcalc_block = stamcalc_block * prevented / PvP_BlockValue(targ, self);
        }
        else
        {
            float totalarmor = targ.armorvalue + targ.helmetvalue + targ.greavesvalue + targ.capevalue + targ.bootsvalue + targ.shouldersvalue + targ.glovesvalue + targ.ring1value + targ.ring2value + targ.necklacevalue;
            float dmgNoBlock = damage - totalarmor;
            if (dmgNoBlock < 1)
                dmgNoBlock = 1;
            float dmgWithBlock = damage - targ.blockvalue - totalarmor;
            if (dmgWithBlock < 1)
                dmgWithBlock = 1;
            prevented = dmgNoBlock - dmgWithBlock;
            if (targ.blockvalue > 0)
                stamcalc_block = stamcalc_block * prevented / targ.blockvalue;
        }
        if (stamcalc_block > stamcalc_full)
            stamcalc_block = stamcalc_full; // armor factor / weapon mul can price prevented above the shield's face value; the doubled base stays the ceiling
        if (stamcalc_block < 5)
            stamcalc_block = 5;

        if (targ.parry_finished < time)
        {
            if (targ.stamina >= stamcalc_block)
            {
                damage -= PvP_BlockValue(targ, self);
                targ.stamina -= stamcalc_block;

                vector dir = normalize(targ.origin - self.origin);
				targ.velocity = '0 0 0';
                targ.flags &= ~FL_ONGROUND;
                targ.velocity = dir * 150;
				
                targ.melee_finished = time + 0.5;
                targ.anistate = ANISTATE_BLOCK;
                pointparticles(PART_BLOCK, targ.origin + v_forward * 32 + v_up * targ.view_ofs_z);
				blocked = TRUE;
            }
            else if (targ.stagger_finished < time)
            {
                damage -= ceil(PvP_BlockValue(targ, self) / 2);
                targ.stamina = 0;
                targ.blocking = FALSE;
                if (Combat_TryStagger(targ, 3.5))
                {
                    EventLogId(targ, EVLOG_STAGGERED, 0);
                    targ.lockview_finished = time + 3.5;
                    // M-14 (2026-12-08): backstab stagger, 2s immunity
                    // after it ends (see the direct backstab above).
                    targ.stagger_immune_finished = targ.stagger_finished + 2.0;
                }
            }
        }
        else // parry
        {
            parry = TRUE;
            sound(targ, CHAN_AUTO, "parry.wav", 1, ATTN_NORM);
            EventLogId(targ, EVLOG_PARRY, 0);

            targ.melee_finished = time + 0.75;
            targ.anistate = ANISTATE_PARRY;

            // apply stagger to attacker
            // Parry punish always lands (Combat_ParryStagger ignores stagger
            // immunity) and arms immunity so one ordinary hit cannot
            // shorten the 4s punish to 0.8s.
            Combat_ParryStagger(self, 4);
            self.lockview_finished = time + 4;
        }
        sound(targ, CHAN_AUTO, "shield1.wav", 1, ATTN_NORM);
    }

    if (parry)
        return;

    // -------------------------------
    // Final damage application
    // -------------------------------
    if (jump_bonus)
        targ.jumpattack_hit_finished = time + 2;

	// Step-Dodge counter attack damage addition (E33: ==, not >= — IMPACT/JUMP/
	// FISHCAST sit above ANISTATE_STEPCOUNTER and must not get the 1.5x)
	// stepcounter also covers a late-played counter whose anistate is already NONE.
	if (stepcounter)
		damage *= 1.50;

	// Hit player / monster executing a charging up spell
	// (M-5, 2026-12-09): the PvP Light Heal interrupt lives in
	// DoDamage now, so every damage source cancels the cast — this
	// block only extends casts (PvE behaviour, and PvP casts other
	// than Light Heal).
	float max_cast = 5.0; // maximum time the cast can be extended
	if (targ.cast_finished > time)
	{
		float remaining = targ.cast_finished - time;
		float add = 0.8 / (1 + remaining * 0.5); // diminishing return factor
		targ.cast_finished += add;

		// enforce maximum
		if ((targ.cast_finished - time) > max_cast)
			targ.cast_finished = time + max_cast;
	}

	float whip_least = Whip_Least(damage);
	if (WG_Both(self, targ)) // War Games: armor takes a share (sv_wargames.qc)
		damage = WG_Armor(targ, (damage + bs_damage * WG_Scale(self, targ)) * PvP_WeaponMul(self));
	else if (PvP_BothPlayers(self, targ)) // open world / sparring: same share, no normalization; backstab inside the share, block already off the raw blow
		damage = PvP_ArmorShare(targ, (damage + bs_damage) * PvP_WeaponMul(self));
	else
	{
    damage -= targ.armorvalue;
    damage -= targ.helmetvalue;
    damage -= targ.greavesvalue;
    damage -= targ.capevalue;
    damage -= targ.bootsvalue;
    damage -= targ.shouldersvalue;
    damage -= targ.glovesvalue;
    damage -= targ.ring1value; // rings and necklace (2026-12-08)
    damage -= targ.ring2value;
    damage -= targ.necklacevalue;
    damage = max(damage, whip_least);
    damage += bs_damage;
	}
    damage = ceil(damage);
    if (damage < 1)
        damage = 1;

	// Apply damage
	if (!blocked)
	{
		// Only a landed stagger interrupts the swing: a poise shrug-off,
		// stagger immunity, or a dagger hit leaves the attack coming.
		if (self.attack_type != 2) // Daggers do not stagger
		{
			if (Combat_TryStagger(targ, 0.8))
			{
				if (targ.melee_finished > time)
					targ.melee_finished = time;
			}
		}
	}

    DoDamage(targ, self, damage, FALSE); // hit 'em
    if (!blocked)
        Poison_TryBite(targ, self);
	// the Emberlash sets what it hits on fire, one lash in four
	if (!blocked && self.main_hand == "Emberlash Whip" && targ.health > 0 && targ.takedamage && random() < 0.25)
		Fireball_Ignite(targ, self);
        Monster_TryScorch(targ, self);
    if (airmelee)
        self.airmelee_connected = TRUE; // swing spent: later sweeps early-out (see airmelee_connected)
    if (jumpattack && !jump_bonus && self.classname == "player")
        EventLog(self, "^3Jump attack bonus on cooldown! (2s per target)");

    // FX and hit sounds
    vector mid = targ.origin;
    vector vel = [crandom(), crandom(), fabs(crandom())] * 100;
    mid_z += (targ.mins_z + targ.maxs_z) * 0.5;
	if (targ.giant)
		mid = Giant_Near(targ, self.origin + '0 0 40');
    Hit_Blood(targ, mid, vel, 12);

    if (!self.attack_type)
        sound(targ, CHAN_AUTO, random() < 0.5 ? "punchhit.wav" : "punchhit2.wav", 1, ATTN_NORM);
    else if (self.attack_type == 2 && Is_Whip(self.main_hand))
        sound(self, CHAN_WEAPON, Whip_HitSound(), 1, ATTN_NORM); // takes the place of the swing's own sound: one WA-PISH, the blow on the crack
    else if (self.attack_type == 2)
        sound(targ, CHAN_AUTO, random() < 0.5 ? "daggerhit.wav" : "daggerhit2.wav", 1, ATTN_NORM);
    else
        sound(targ, CHAN_AUTO, random() < 0.5 ? "clubhit.wav" : "clubhit2.wav", 1, ATTN_NORM);

    // Bonus effects: Club knockback and stagger
	float club_stagger = 0.10;
	if (jumpattack)	club_stagger = 0.20;

    if (self.attack_type == 3 && random() <= club_stagger)
    {
        dir = normalize(targ.origin - self.origin);
        targ.flags &= ~FL_ONGROUND;
        targ.velocity = dir * 200;
        targ.velocity_z += 125;

        if (Combat_TryStagger(targ, 2))
            targ.lockview_finished = time + 2;

        targ.cast_finished_spell = "";
        targ.cast_finished = time;
    }
};

// =======================================
// ARROWS
// =======================================

.float arrow_stopped_sent;
.float arrow_damage;     // rolled at launch from the bow/arrow/skill/buffs that fired it (CSEv_DoAttack_Arrow_v)
.float arrow_weapon_mul; // the firing bow's player_damage mul, captured at launch with the damage

// Arrows are CSQC entities: the client gets the launch position and velocity once and simulates
// the arc itself (cl_misc.qc Arrow_PreDraw). They are sent again only when they stop.
// Must match the ENT_ARROW reader in cl_main.qc CSQC_Ent_Update.
float(entity ePVEnt, float flChanged) Arrow_SendEntity =
{
	if (!Net_InRange(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_ARROW);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	WriteCoord(MSG_ENTITY, self.velocity_x);
	WriteCoord(MSG_ENTITY, self.velocity_y);
	WriteCoord(MSG_ENTITY, self.velocity_z);
	WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_x)); // used once the arrow has stopped
	WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
	return TRUE;
};

.vector arrow_sent_vel;
.float arrow_sent_time;

// Send the arrow's current position and velocity to clients again
void(entity a) Arrow_Resync =
{
	a.arrow_sent_vel = a.velocity;
	a.arrow_sent_time = time;
	a.SendFlags |= 1;
};

// Giants (sv_giants.qc) are something an arrow flies through: its way since the last look is held against their body instead
.vector arrow_last;
void() arrow_touch;
float() Arrow_MeetGiant =
{
	entity g;
	vector from = self.arrow_last;
	self.arrow_last = self.origin;
	if (from == '0 0 0')
		from = self.origin;
	if (self.velocity == '0 0 0' || self.owner.classname != "player")
		return FALSE;
	g = Giant_Trace(from, self.origin, 7);
	if (!g)
		return FALSE;
	setorigin(self, giant_hit);
	other = g;
	arrow_touch();
	return TRUE;
};

void() arrow_think =
{
	if (Arrow_MeetGiant())
		return;
	if (self.velocity == '0 0 0')
	{
		// Stopped without sticking (landed on something that isn't BSP): tell clients once, so they stop simulating it
		if (!self.arrow_stopped_sent)
		{
			self.arrow_stopped_sent = TRUE;
			Arrow_Resync(self);
		}
	}
	else
	{
		self.angles = vectoangles(self.velocity);

		// Clients assume a plain gravity arc. If it bounced or slid off something, send the new path.
		vector expect = self.arrow_sent_vel - [0, 0, cvar("sv_gravity") * (time - self.arrow_sent_time)];
		if (vlen(self.velocity - expect) > 50)
			Arrow_Resync(self);
	}
	self.nextthink = time + 0.1;
};

void() arrow_touch =
{
	float parry = FALSE;
	float blocked = FALSE;
	makevectors(self.angles);

	// Town guards can't be hurt: arrows glance off them
	if (other != self.owner && (other.flags & FL_ALLY))
	{
		sound(other, CHAN_AUTO, "shield1.wav", 1, ATTN_NORM);
		remove(self);
		return;
	}

	if (other != self.owner && other.takedamage && other.health > 0 && other.deadflag == DEAD_NO && other.godmode_finished < time)
	{
        if ((self.owner.flags & FL_MONSTER) && (other.flags & FL_MONSTER))
        {
            remove(self);
            return; // monsters cannot hit each other
        }

		// Guards' arrows only hurt monsters
		if ((self.owner.flags & FL_ALLY) && !(other.flags & FL_MONSTER))
		{
			remove(self);
			return;
		}

		// Damage and the bow's player_damage mul were captured at launch
		// (CSEv_DoAttack_Arrow_v): reading the owner's gear here let a
		// mid-flight weapon swap re-price an arrow already in the air.
		// The fallback roll only covers an arrow some other path spawned
		// without capturing; the one spawn site always captures.
		float damage = self.arrow_damage;
		float weapon_mul = self.arrow_weapon_mul;
		if (damage <= 0)
		{
			float bow_power = ceil(random_range(self.owner.projectile_power_min, self.owner.projectile_power_max));
			float arrow_power = ceil(random_range(self.owner.attack_power_min, self.owner.attack_power_max));
			damage = bow_power + arrow_power + Skill_DamageBonus(self.owner.skill_archery) * 1.6; // interval-scaled like melee (bow 1.6s)
			damage = Jewel_ScaleDamage(self.owner, Berserk_ScaleDamage(self.owner, Food_ScaleDamage(self.owner, damage)), JEWEL_RANGED);
		}
		if (weapon_mul <= 0)
			weapon_mul = 1;

		// --- PVP Check ---
		if (self.owner.classname == "player" && other.classname == "player")
		{
			if (Party_SameParty(self.owner, other))
			{
				if (!Spar_CanFight(self.owner, other))
				{
					remove(self); // party friendly fire off: arrow glances away
					return;
				}
			}
			if (self.owner.pvp != 1 || other.pvp != 1)
			{
				if (!Spar_CanFight(self.owner, other))
				{
					remove(self);
					return;
				}
			}

			self.owner.incombat = other.incombat = TRUE;
			self.owner.incombat_finished = other.incombat_finished = time + 30;
			damage *= WG_Scale(self.owner, other);
		}

		// --- Parry Detection --- (must face the shooter and be blocking;
		// parrying arrows from behind / not blocking was free negation)
		if (other.parry_finished > time && other.blocking && check_block(self.owner, other))
			parry = TRUE;

		// --- Blocking ---
		self.angles_x = self.angles_z = 0; // delete angles before check_block is ran
		if (check_block(self.owner, other) && other.blocking)
		{
			float stamcalc_block = 20 - (other.skill_endurance * 0.015);

			// M-13 (2026-12-08): in PvP, blocking costs double stamina.
			if (self.owner.classname == "player" && other.classname == "player")
				stamcalc_block *= 2;

			// (2026-12-09): scale the cost by the damage the block
			// actually prevents (see direct melee) — a hit armor already
			// reduces to 1 should not drain full stamina to block.
			// Player fights price it off the armor-share pipeline with
			// the arrow's captured mul (PvP_BlockPrevented); PvE keeps
			// the flat model.
			float stamcalc_full = stamcalc_block;
			float prevented = 0;
			if (self.owner.classname == "player" && other.classname == "player")
			{
				prevented = PvP_BlockPrevented(self.owner, other, damage, damage - PvP_BlockValue(other, self.owner), weapon_mul);
				if (PvP_BlockValue(other, self.owner) > 0)
					stamcalc_block = stamcalc_block * prevented / PvP_BlockValue(other, self.owner);
			}
			else
			{
				float totalarmor = other.armorvalue + other.helmetvalue + other.greavesvalue + other.capevalue + other.bootsvalue + other.shouldersvalue + other.glovesvalue + other.ring1value + other.ring2value + other.necklacevalue;
				float dmgNoBlock = damage - totalarmor;
				if (dmgNoBlock < 1)
					dmgNoBlock = 1;
				float dmgWithBlock = damage - other.blockvalue - totalarmor;
				if (dmgWithBlock < 1)
					dmgWithBlock = 1;
				prevented = dmgNoBlock - dmgWithBlock;
				if (other.blockvalue > 0)
					stamcalc_block = stamcalc_block * prevented / other.blockvalue;
			}
			if (stamcalc_block > stamcalc_full)
				stamcalc_block = stamcalc_full;
			if (stamcalc_block < 5)
				stamcalc_block = 5;

			makevectors(other.angles);
			// --- Regular Block ---
			if (other.parry_finished < time)
			{
				if (other.stamina >= stamcalc_block)
				{
					damage -= PvP_BlockValue(other, self.owner);
					other.stamina -= stamcalc_block;

					vector dir = normalize(other.origin - self.origin);
					other.velocity = '0 0 0';
					other.flags &= ~FL_ONGROUND;
					other.velocity = dir * 150;
				
					other.melee_finished = time + 0.5;
					other.anistate = ANISTATE_BLOCK;
					pointparticles(PART_BLOCK, other.origin + v_forward * 32 + v_up * other.view_ofs_z);
					blocked = TRUE;
				}
				else
				{
					// --- Stagger on Stamina Depletion ---
					if (other.stagger_finished < time)
					{
						if (other.classname == "player")
							EventLogId(other, EVLOG_STAGGERED, 0);

						damage -= ceil(PvP_BlockValue(other, self.owner) / 2); // partial block
						other.stamina = 0;
						other.blocking = FALSE;
						if (Combat_TryStagger(other, 3))
							other.lockview_finished = time + 3;
					}
				}
			}
			else // --- Parry ---
			{
				parry = TRUE;
				sound(other, CHAN_AUTO, "parry.wav", 1, ATTN_NORM);

				EventLogId(other, EVLOG_PARRY, 0);
				
				other.melee_finished = time + 0.75;
				other.anistate = ANISTATE_PARRY;
			}

			sound(other, CHAN_AUTO, "shield1.wav", 1, ATTN_NORM);
		}

		// --- Damage Application ---
		// E34: subtract raw armor per slot and ceil once at the end, like
		// melee/cleave — ceiling each piece separately over-counts the rounding.
		if (!parry)
		{
			if (WG_Both(self.owner, other))
				damage = WG_Armor(other, damage * weapon_mul); // captured at launch, not the owner's current gear
			else if (PvP_BothPlayers(self.owner, other))
				damage = PvP_ArmorShare(other, damage * weapon_mul);
			else
			{
			damage -= other.armorvalue;
			damage -= other.helmetvalue;
			damage -= other.greavesvalue;
			damage -= other.capevalue;
			damage -= other.bootsvalue;
			damage -= other.shouldersvalue;
			damage -= other.glovesvalue;
			damage -= other.ring1value; // rings and necklace (2026-12-08)
			damage -= other.ring2value;
			damage -= other.necklacevalue;
			}

			// No fall-through block reduction: if the block branch above
			// did not run (staggered / low stamina), the shield gives
			// nothing - it used to subtract full blockvalue for free.

			damage = ceil(max(damage, 1)); // never deal 0 damage

			// Blood effect
			vector mid = other.origin;
			vector vel = [crandom(), crandom(), fabs(crandom())] * 100;
			mid_z += (other.mins_z + other.maxs_z) * 0.5;
			if (other.giant)
				mid = self.origin;
			Hit_Blood(other, mid, vel, 6);

			// Apply damage
			if (!blocked)
			{
				if (Combat_TryStagger(other, 0.8)) // impact frame on target only
				{
					if (other.melee_finished > time)
						other.melee_finished = time;
				}
			}
			
			DoDamage(other, self.owner, damage, FALSE);
			sound(self, CHAN_BODY, "arrow2.wav", 1, ATTN_NORM);
		}

		remove(self);
		return;
	}
	
	// --- Stick to wall ---
	if (other.solid == SOLID_BSP && self.velocity != '0 0 0')
	{
		sound(self, CHAN_BODY, "arrow2.wav", 1, ATTN_NORM);
		self.angles = vectoangles(self.velocity); // stuck at the angle it hit with (clients draw it with these)
		self.movetype = MOVETYPE_FLY;
		self.velocity = '0 0 0';
		self.touch = info_null;
		self.think = sub_remove;
		self.nextthink = time + 6;
		self.arrow_stopped_sent = TRUE;
		Arrow_Resync(self); // clients: stop simulating, it's stuck here
		
		// Particle on object hit
		pointparticles(PART_ARROW_HITWALL, self.origin);
	}
};

void(vector ang) CSEv_DoAttack_Arrow_v =
{
	if (self.classname == "player")
	{
		if (Mount_Dismount(self))
			return;
		if (!self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD || self.stagger_finished > time)
			return;
		if (self.anistate != ANISTATE_ARCHERY || self.attack_type != 4 || !(self.flags & FL_ONGROUND))
			return;
		if (self.attack_event_fired) return;
		if (strstrofs(string_tolower(self.off_hand), "bow", 0) == -1 ||
			strstrofs(string_tolower(self.main_hand), "arrow", 0) == -1 || !HasItem(self, self.main_hand))
			return;
		self.attack_event_fired = TRUE;
	}
	else if (!(self.flags & (FL_MONSTER | FL_ALLY))) // monsters and guards (sv_ally_ai.qc)
		return;

	entity arrow = spawn();
	arrow.owner = self;
	arrow.movetype = MOVETYPE_TOSS;
	arrow.solid = SOLID_BBOX;
	arrow.classname = "projectile";
	arrow.hitcontentsmaski = CONTENTBITS_POINTSOLID;

	// Capture the shot as fired: bow power, arrow power, archery skill,
	// food/berserk/jewel scaling and the bow's player_damage mul (the bow
	// is off-hand, the arrow main-hand, so the mul reads off_hand by name).
	// arrow_touch used to read all of this off the owner at impact, so
	// swapping weapons mid-flight re-priced the arrow. Captured before
	// the arrow is taken from inventory / the main hand unequips below.
	arrow.arrow_damage = ceil(random_range(self.projectile_power_min, self.projectile_power_max))
		+ ceil(random_range(self.attack_power_min, self.attack_power_max))
		+ Skill_DamageBonus(self.skill_archery) * 1.6; // interval-scaled like melee (bow 1.6s)
	arrow.arrow_damage = Jewel_ScaleDamage(self, Berserk_ScaleDamage(self, Food_ScaleDamage(self, arrow.arrow_damage)), JEWEL_RANGED);
	arrow.arrow_weapon_mul = PvP_WeaponMulOf(self, self.off_hand);

	if (self.flags & FL_CLIENT)
	{
		if (ang)
		{
			makevectors(ang);
			self.angles_x = ang_x;
			self.fixangle = TRUE;
		}
		else
			makevectors(self.v_angle);

		// Add lift for smoother, longer flight arcs
		float lift_scale = 0.25; // tweak 0.1–0.25
		vector forward = v_forward;
		vector up = v_up;

		forward = normalize(forward + up * lift_scale);
		arrow.velocity = forward * 1000;
		arrow.angles = vectoangles(arrow.velocity);
	}
	else // monster / guard
	{
		if (self.enemy)
		{
			vector src = self.origin + '0 0 32';
			vector dst = self.enemy.origin + self.enemy.view_ofs;
			vector toTarget = dst - src;
			float dist = vlen(toTarget);

			vector target_vel = self.enemy.velocity;
			float proj_speed = 1000;
			float t_lead = dist / proj_speed;
			vector predicted = dst + target_vel * t_lead;

			vector dir = normalize(predicted - src);
			dir_z += dist * 0.0004; // gravity compensation
			dir = normalize(dir);

			makevectors(vectoangles(dir));
		}
		else
			makevectors(self.angles);

		forward = v_forward;
		arrow.velocity = forward * 1000;
		arrow.angles = vectoangles(arrow.velocity);
	}

	setmodel(arrow, "models/arrow.glb");
	setsize(arrow, '0 0 0', '0 0 0');
	setorigin(arrow, self.origin + v_forward * 8 + '0 0 16');

	arrow.touch = arrow_touch;
	arrow.think = arrow_think;
	arrow.nextthink = time + 0.1;
	arrow.SendEntity = Arrow_SendEntity; // simulated client-side, see Arrow_SendEntity
	Arrow_Resync(arrow);

	sound(self, CHAN_WEAPON, "arrow1.wav", 1, ATTN_NORM);

	// Monsters and guards don't need to check inventory
	if (self.flags & (FL_MONSTER | FL_ALLY))
		return;

	// Remove one arrow from inventory
	RemoveFromInventory(self, self.main_hand, 1);

	// Player: unequip when out of arrows (TRUE: cleanup bypasses the weapon switch cooldown)
	if (!HasItem(self, self.main_hand))
		Player_UnequipMainhand(TRUE);
};

void(entity targ) Player_CheckLevelUp;

// Attacker credit expires 120s after the last hit (audit fix): stale pokes
// earn no XP/gold/quest credit and do not dilute the 10% threshold.
float(entity targ, float i) Combat_AttackerFresh =
{
	float atime;
	if (i < 8)
		atime = targ.attacker_time[i];
	else
		atime = targ.overflow_time[i - 8];
	if (atime <= 0)
		return FALSE;
	if (time - atime > 120)
		return FALSE;
	return TRUE;
};

// Total damage recorded against targ across both attacker arrays (E23/E29).
float(entity targ) Combat_TotalDamage =
{
	float total = 0;
	for (float i = 0; i < 16; i++)
	{
		entity a;
		float d;
		if (i < 8)
		{
			a = targ.attackers[i];
			d = targ.attacker_damage[i];
		}
		else
		{
			a = targ.overflow_attackers[i - 8];
			d = targ.overflow_damage[i - 8];
		}
		if (a && Combat_AttackerFresh(targ, i))
			total += d;
	}
	return total;
};

// Damage one attacker dealt to targ across both arrays, 0 if untracked (E23/E29).
float(entity targ, entity attacker) Combat_AttackerDamage =
{
	for (float i = 0; i < 16; i++)
	{
		if (i < 8)
		{
			if (targ.attackers[i] == attacker && Combat_AttackerFresh(targ, i))
				return targ.attacker_damage[i];
		}
		else
		{
			if (targ.overflow_attackers[i - 8] == attacker && Combat_AttackerFresh(targ, i))
				return targ.overflow_damage[i - 8];
		}
	}
	return 0;
};

// Top-damage living, logged-in player attacker on targ, or world if none meets the
// >=10% damage rule (same gate MonsterReward uses). Used when the killing blow came
// from a guard, the environment, or a killer who died the same tick (E23/E30).
entity(entity targ, float total_dmg) Combat_TopLivingAttacker =
{
	entity best = world;
	float best_dmg = 0;
	for (float i = 0; i < 16; i++)
	{
		entity cp;
		float dmg;
		if (i < 8)
		{
			cp = targ.attackers[i];
			dmg = targ.attacker_damage[i];
		}
		else
		{
			cp = targ.overflow_attackers[i - 8];
			dmg = targ.overflow_damage[i - 8];
		}
		if (!cp)
			continue;
		if (!Combat_AttackerFresh(targ, i))
			continue;
		if (cp.classname != "player")
			continue;
		if (!cp.loggedin)
			continue;
		if (cp.health <= 0)
			continue;
		if (cp.deadflag != DEAD_NO)
			continue;
		if (dmg > best_dmg)
		{
			best_dmg = dmg;
			best = cp;
		}
	}
	if (total_dmg > 0 && best_dmg >= total_dmg * 0.10)
		return best;
	return world;
};

// Shared quest kill credit (2026-12-15): EVERY player
// who dealt any recorded damage to targ this life gets the quest kill, not
// just the killer/top-damage player. Yes, it is damage-based, with no
// threshold: one recorded hit counts, so a support-ish hitter or a
// lower-level helper who only landed a few blows still completes e.g. Kill
// the Goblin Chief alongside the group. Same map is implicit (attacker
// tracking only holds players who hit it on this node), must still be
// logged in, and the recorded attacker_name must match so a reused client
// slot cannot inherit credit. Dead-but-present counts: dying during the
// fight does not lose the quest. Party (2026-12-15): party members of a
// credited attacker who are on this map within PARTY_SHARE_DIST of the
// kill also get credit, damage or not, so a healer counts. Attacker slots are unique per player
// (RegisterAttacker), so each player is credited exactly once per kill.
// Must run BEFORE MonsterReward, which wipes the attacker tracking.
// XP/gold sharing is unchanged (>=10% rule in MonsterReward, sv_expsys.qc).
void(entity targ, float total_dmg) Combat_QuestKillCredit =
{
	entity cp;
	entity e;
	float dmg;
	string aname;
	float i;
	float j;
	float ncredited = 0;
	string credited[32];
	float already;

	if (total_dmg <= 0)
		return;

	for (i = 0; i < 16; i++)
	{
		if (i < 8)
		{
			cp = targ.attackers[i];
			dmg = targ.attacker_damage[i];
			aname = targ.attacker_name[i];
		}
		else
		{
			cp = targ.overflow_attackers[i - 8];
			dmg = targ.overflow_damage[i - 8];
			aname = targ.overflow_name[i - 8];
		}
		if (!cp)
			continue;
		if (!Combat_AttackerFresh(targ, i))
			continue;
		if (cp.classname != "player")
			continue;
		if (!cp.loggedin)
			continue;
		if (dmg <= 0)
			continue;
		if (aname != "")
			if (!Social_SameName(cp.loginname, aname))
				continue;
		Quest_Event(cp, "kill", strtolower(targ.monster_id), 1);
		if (ncredited < 32)
		{
			credited[ncredited] = cp.loginname;
			ncredited = ncredited + 1;
		}
		// Party members on this map in range share the credit, healer included
		if (cp.party_id != "")
		{
			for (e = world; (e = find(e, classname, "player")); )
			{
				if (e == cp)
					continue;
				if (!e.loggedin)
					continue;
				if (e.party_id != cp.party_id)
					continue;
				if (vlen(e.origin - targ.origin) > PARTY_SHARE_DIST)
					continue;
				already = FALSE;
				for (j = 0; j < ncredited; j++)
				{
					if (Social_SameName(credited[j], e.loginname))
						already = TRUE;
				}
				if (already)
					continue;
				Quest_Event(e, "kill", strtolower(targ.monster_id), 1);
				if (ncredited < 32)
				{
					credited[ncredited] = e.loginname;
					ncredited = ncredited + 1;
				}
			}
		}
	}
};

void(entity targ, entity attacker) DoDeath =
{
    // MONSTER DEATH (shared rewards)
    if (targ.flags & FL_MONSTER)
    {
		// E23: kill credit is no longer killing-blow only, and quest credit
		// is now shared (Combat_QuestKillCredit above): every player who
		// dealt any recorded damage gets the quest kill, including when
		// the killing blow came from a guard, an ally, or the environment.
		// MonsterReward then
		// splits XP/gold among the >=10% attackers and wipes the tracking;
		// it runs unconditionally so a death with no qualifier cannot leave
		// stale damage behind for the monster's next life.
		float total_dmg = Combat_TotalDamage(targ);

		if (targ.giant)
			Giant_CountChests(targ);
		Combat_QuestKillCredit(targ, total_dmg);
		MonsterReward(targ, attacker);
    }

    // PVP KILL
    if (WG_Active() && targ.classname == "player")
        WG_Killed(targ, attacker); // the War Games keep their own count, and nobody loses gold there
    else if (targ.classname == "player" && attacker.classname == "player")
    {
        attacker.reaper_marks += targ.level;

        if (targ.gold > 1)
        {
            float steal = ceil(targ.gold / 4);
            if (steal > targ.gold)
                steal = targ.gold;
            attacker.gold += steal;
            string eventlog_print = strcat("^3", ftos(steal), "^7 gold stolen!\n");
            EventLog(attacker, eventlog_print);
        }
    }

    // Play death animation / sound
    if (targ.th_die)
    {
        Monster_Voice(targ, 3);

        targ.think = targ.th_die;
        targ.nextthink = time;
    }
    else
        print(targ.classname, "'s th_die routine is missing\n");
};

// =======================================
// MAIN DAMAGE FUNCTION
// =======================================
void(entity targ, entity attacker, float damage, float silent) DoDamage =
{
	if (!targ)
		return;
	if (targ.flags & FL_ALLY) // town guards can't be hurt or killed, but a hit still makes them grunt
	{
		if (!silent)
			Guard_Voice(targ, 2);
		return;
	}
	if ((attacker.flags & FL_ALLY) && !(targ.flags & FL_MONSTER)) // guards only ever hurt monsters
		return;
	if (targ.health <= 0 || targ.deadflag == DEAD_DEAD)
		return;
	if (targ.flags & FL_MONSTER && targ.ai_mode == AI_RUNBACK)
		return;
	if (targ.flags & FL_MONSTER && attacker.flags & FL_MONSTER)
		return;
	if (targ.godmode_finished > time)
		return;
	if (Combat_RestingFrom(targ, attacker))
		return;
	// Party friendly fire is OFF (Jeremy, 2026-12-15), even PvP-flagged.
	// Sparring your party member still works: the spar bypass is pairwise.
	if (Party_SameParty(attacker, targ))
	{
		if (!Spar_CanFight(attacker, targ))
			return;
	}

	if (damage <= 0)
		damage = 1;
	if (targ.giant)
		damage = ceil(damage * Giant_Soft(targ));
	damage = Vamp_Scale(targ, attacker, damage); // daylight, holy water, the Count and his own (sv_vampire.qc)

	// Combat Bond: 2% less damage taken when your spouse is within MARRIAGE_BONUS_DIST (sv_social.qc)
	float ward_absorbed = FALSE; // the ward ate the whole hit: feedback says so, not "0 damage"
	if (targ.classname == "player")
	{
		if (Marriage_SpouseNear(targ))
			damage *= 0.98;
		damage *= 1 - Jewel_Bonus(targ, JEWEL_DEFENSE) / 100;
		damage *= Herb_ArmorMul(targ); // Stoneskin Brew
		if (!(targ.flags & FL_GODMODE))
		{
			damage = Aegis_Absorb(targ, damage); // can be 0 from here on: the ward took it all
			if (damage <= 0)
				ward_absorbed = TRUE;
		}
	}

	// Sparring (2026-12-09): a hit that would kill your spar partner drops them to 1 HP
	// and ends the match instead — no death, no gold loss, no reaper marks, no respawn.
	// The match ends in the death block below (spar_defeat), after all the normal
	// hit feedback, incombat flagging and cast cancels have run.
	float spar_defeat = FALSE;
	if (targ.classname == "player" && attacker.classname == "player")
	{
		if (damage > 0) // a ward that ate it all stays eaten (recheck 2027-01-01)
			damage = max(1, damage * WG_Resolve(targ)); // the Herald's gear (sv_wargames.qc)
		WG_BotHurt(targ, attacker); // sv_wgbots.qc
		attacker.wg_hurt += damage;
		if (Spar_CanFight(attacker, targ))
		{
			if (targ.health - damage <= 0)
			{
				// Drop them to 1 HP, never below: health can be fractional (the 2%
				// marriage-bond multiplier), so clamp damage at 0 and pin health to
				// exactly 1 in the defeat branch below instead of going negative.
				damage = targ.health - 1;
				if (damage < 0)
					damage = 0;
				spar_defeat = TRUE;
			}
		}
	}

	// apply actual damage
	if (!(targ.flags & FL_GODMODE))
	{
		targ.health -= damage;
		RegisterAttacker(targ, attacker, damage);
		Vamp_Hit(targ, attacker, damage); // a vampire's bite, a vampire's thirst (sv_vampire.qc)
		if (targ.giant)
			Giant_Struck(targ, attacker, damage);
		targ.fight_time = time; // monsters: no giving up while blows land (leash, sv_enemy_ai.qc)
		if (attacker != world) // drowning, falling: nobody's blow
			attacker.fight_time = time;
	}

	// Event log lines go out as a byte id + the number, the client builds the text (EVLOG_* in enums.qc)

	// One shown number for the log and the floating damage numbers, computed
	// once from the damage actually applied above. Health is fractional (the
	// spouse/jewel/herb multipliers can take a 1-damage hit to 0.6) and the
	// HUD truncates it, so that hit visibly costs 1 HP — the log used to
	// floor it to "0 damage" and the damage number was suppressed entirely.
	// There are no 0-damage hits (Jeremy, 2027-01-01): anything that got
	// through shows at least 1, and only a hit that truly applied nothing
	// (ward ate it all, spar clamp at 1 HP, godmode) shows 0 here and gets
	// no damage line at all. Gameplay damage itself is unchanged.
	float shown = 0;
	if (damage > 0)
	{
		if (!(targ.flags & FL_GODMODE))
			shown = max(1, floor(damage));
	}

	// attacker feedback: "You hit for ^2<damage> ^7damage"
	// During a sword cleave the per-target lines are compiled into one
	// averaged line at the end of the swing (DoRadiusDamage): accumulate
	// the same shown value the line would have printed. The victim's
	// taken line and the floating numbers below are untouched.
	if (attacker.classname == "player" && attacker.cleave_collect)
	{
		if (shown > 0)
		{
			attacker.cleave_hits += 1;
			attacker.cleave_total += shown;
		}
		else if (ward_absorbed)
			attacker.cleave_wards += 1;
	}
	else if (attacker.classname == "player" && shown > 0)
		EventLogId(attacker, EVLOG_HIT, shown);
	else if (attacker.classname == "player" && ward_absorbed)
		EventLog(attacker, "^3Absorbed by a ward");
	// spar defeat at 1 HP / godmode: no damage line, the spar win line (or
	// nothing) is the feedback — never a fake ward absorb or "0 damage"

	// Floating damage numbers (client toggle tremor_damagenumbers):
	// dealt numbers to the attacker, taken numbers to the victim.
	if (shown >= 1)
	{
		vector dpos = targ.origin + [0, 0, targ.maxs_z + 8];
		if (targ.giant) // where the blow fell, its head is far up
			dpos = Giant_Near(targ, attacker.origin + '0 0 70') + '0 0 14';
		if (attacker.classname == "player" && attacker != targ)
		{
			msg_entity = attacker;
			WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
			WriteByte(MSG_MULTICAST, CSQC_DAMAGENUM);
			WriteCoord(MSG_MULTICAST, dpos_x); WriteCoord(MSG_MULTICAST, dpos_y); WriteCoord(MSG_MULTICAST, dpos_z);
			WriteShort(MSG_MULTICAST, shown);
			WriteByte(MSG_MULTICAST, 0);
			multicast(attacker.origin, MULTICAST_ONE_R);
		}
		if (targ.classname == "player")
		{
			msg_entity = targ;
			WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
			WriteByte(MSG_MULTICAST, CSQC_DAMAGENUM);
			WriteCoord(MSG_MULTICAST, dpos_x); WriteCoord(MSG_MULTICAST, dpos_y); WriteCoord(MSG_MULTICAST, dpos_z);
			WriteShort(MSG_MULTICAST, shown);
			WriteByte(MSG_MULTICAST, 1);
			multicast(targ.origin, MULTICAST_ONE_R);
		}
	}

	// victim feedback: "You've taken ^1<damage> ^7damage"
	if (targ.classname == "player" && !silent && shown > 0)
		EventLogId(targ, EVLOG_TAKEN, shown);
	if (targ.classname == "player")
		Aegis_Hurt(targ); // Aegis of Dawn: a ward against the next blows

	// PVP engage. A ward that ate the whole hit still counts: the blow
	// landed, RegisterAttacker above already stamped the victim's
	// attacker_time (the /pvp off-lock and combat-log window read it,
	// sv_player.qc), and on the paths with no pre-stamp of their own
	// (fireball blast, burn tick, vampire bite) the attacker used to
	// stay unstamped and could flick /pvp off at once while the victim
	// sat locked for 30s. The attacker started it: stamp both.
	if (targ.classname == "player" && attacker.classname == "player" && attacker != targ)
	{
		if (damage > 0 || ward_absorbed)
		{
			// Every landed PvP hit refreshes BOTH locks (recheck 2027-01-01):
			// refreshing only on engage let a fireball attacker flick /pvp off
			// 11s after his last hit while the victim stayed locked by stamps.
			if (targ.incombat_finished < time)
			{
				EventLogId(attacker, EVLOG_ENGAGE, 0); // "^1You engage in combat!"
				EventLogId(targ, EVLOG_ENGAGE, 0);
			}
			targ.incombat = attacker.incombat = TRUE;
			targ.incombat_finished = attacker.incombat_finished = time + 30;
		}
	}

	// cancel potions
	if (targ.potion_use_finished > time)
	{
		targ.healthpot_heal_rate = targ.healthpot_heal_remaining = 0;
		targ.healthpot_finished = time;
		targ.healthpot_buff_finished = time;
		targ.manapot_heal_rate = targ.manapot_heal_remaining = 0;
		targ.manapot_finished = time;
		targ.manapot_buff_finished = time;
		targ.potion_use_finished = time;

		EventLog(targ, "^1You drop your potion!");
	}

	// M-5 (2026-12-09): in PvP, ANY damage that reaches a player
	// casting Light Heal cancels the cast. This is the authoritative
	// interrupt — the direct-hit path only covered unarmed/dagger/club
	// hits, while swords (DoRadiusDamage), arrows, Thorn and Fireball
	// all route through here and never touched the cast.
	if (targ.classname == "player" && attacker.classname == "player" && (targ.cast_finished_spell == "Light Heal" || targ.cast_finished_spell == "Light's Grace"))
	{
		targ.cast_finished_spell = "";
		targ.cast_finished = time;
		EventLog(targ, "^1Spell cancelled!");
	}

	// Transport breaks from any harm, whoever or whatever does it
	if (targ.classname == "player" && targ.cast_finished_spell == TRANSPORT_NAME)
		Transport_Break(targ);

	// cancel Fishing
	if (targ.fishcast_finished > time || targ.fishing_finished > time || targ.anistate == ANISTATE_FISHCAST || targ.anistate == ANISTATE_FISHIDLE)
		Fishing_ForceOff(targ);

	// monsters
	if (targ.flags & FL_MONSTER)
	{
		Monster_Voice(targ, 2);

		// (a burn from a player who has sat down at a bonfire since doesn't bring it after them)
		if (!Combat_RestingFrom(attacker, targ))
			targ.goalentity = targ.enemy = attacker;
	}

	// death
	if (targ.health <= 0)
	{
		targ.deadflag = TRUE;
		DoDeath(targ, attacker);
	}
	else if (spar_defeat && targ.health <= 1 && targ.deadflag == DEAD_NO)
	{
		targ.health = 1;
		Spar_EndMatch(attacker, targ, "");
	}
};

// ------------------------------------------------------------------------------------------------
// Poison (Jeremy 2026-12-26): spiders can leave it with a bite. Numbers: POISON_* in enums.qc.
// ------------------------------------------------------------------------------------------------
float(entity e) Monster_IsVenomous =
{
	if (!(e.flags & FL_MONSTER))
		return FALSE;
	return (e.monster_id == "mire_spider" || e.monster_id == "reach_spider" || e.monster_id == "crypt_spider" || e.monster_id == "crypt_brood" || e.monster_id == "tomb_spider");
};

void(entity targ, entity attacker) Poison_TryBite =
{
	if (targ.classname != "player" || !Monster_IsVenomous(attacker))
		return;
	if (targ.health <= 0 || targ.deadflag != DEAD_NO || (targ.flags & FL_GODMODE) || targ.godmode_finished > time || targ.bonfire)
		return;
	if (targ.poison_immune > time) // drank an Anti-Venom
		return;
	if (random() >= POISON_CHANCE)
		return;

	float dmg = max(1, ceil(attacker.level * POISON_LEVEL_MUL));
	if (targ.poison_finished > time)
		targ.poison_damage = max(targ.poison_damage, dmg); // still poisoned: renewed, the running tick timer stays
	else
	{
		targ.poison_damage = dmg;
		targ.poison_tick = time + POISON_TICK;
		EventLog(targ, "^2You have been poisoned!\n");
	}
	targ.poison_attacker = attacker;
	targ.poison_finished = time + POISON_DURATION + 0.5; // +0.5 so the last tick still lands
};

// Every frame from PlayerPostThink
void(entity p) Poison_Think =
{
	if (p.poison_finished <= time || p.poison_tick > time)
		return;
	if (p.health <= 0 || p.deadflag != DEAD_NO)
	{
		p.poison_finished = 0;
		return;
	}
	p.poison_tick = time + POISON_TICK;

	entity attacker = p.poison_attacker;
	if (!attacker || attacker.health <= 0)
		attacker = world; // the spider is dead: its poison still works, nobody gets the credit
	pointparticles(PART_POISON, p.origin + '0 0 36');
	DoDamage(p, attacker, p.poison_damage, TRUE); // silent: the number floats up, no line in the event log every time
};

// Emit the compiled cleave line for the collected swing and clear it.
// Air swings sweep every 100ms under one attack_id, so their compile
// accumulates across sweeps and flushes when the swing ends (landing /
// latch expiry in PlayerPostThink, or the next swing) -- one line per
// swing, not per sweep (recheck 2027-01-01).
void(entity attacker) Cleave_Flush =
{
    if (!attacker.cleave_pending && !attacker.cleave_collect)
        return;
    attacker.cleave_collect = FALSE;
    attacker.cleave_pending = FALSE;
    if (attacker.cleave_hits == 1)
    {
        EventLogId(attacker, EVLOG_HIT, attacker.cleave_total);
        if (attacker.cleave_backstabs > 0)
            EventLog(attacker, "^1Backstab!");
        if (attacker.cleave_wards > 0)
            EventLog(attacker, strcat("^3(", ftos(attacker.cleave_wards), " warded)"));
    }
    else if (attacker.cleave_hits > 1)
    {
        float avg = floor(attacker.cleave_total / attacker.cleave_hits + 0.5);
        if (avg < 1)
            avg = 1;
        string line = strcat("Cleave hit ", ftos(attacker.cleave_hits), " targets for ^2", ftos(avg), " ^7avg damage (^2", ftos(attacker.cleave_total), " ^7total)");
        if (attacker.cleave_backstabs > 0)
            line = strcat(line, " ^1(backstab!)");
        if (attacker.cleave_wards > 0)
            line = strcat(line, " ^3(", ftos(attacker.cleave_wards), " warded)");
        EventLog(attacker, line);
    }
    else if (attacker.cleave_wards > 0)
        EventLog(attacker, "^3Absorbed by a ward");
    attacker.cleave_hits = attacker.cleave_total = attacker.cleave_wards = attacker.cleave_backstabs = 0;
};

// ======================
// RADIUS ATTACK FUNCTION
// ======================
float(entity attacker, vector org, float radius, float damage, float diminish, float silent) DoRadiusDamage =
{
    float did_damage = FALSE;
    float blocked = FALSE;

    // Compile this swing's event-log lines (see cleave_* fields above).
    // A player's sword cleave and maul slam (the two radius swings): one
    // averaged line per swing either way (cook pass B; mauls used to log a
    // line per target). Monsters/guards have no event log to spam.
    float collect = FALSE;
    if (attacker.classname == "player")
    {
        if (attacker.attack_type == 1)
            collect = TRUE;
        if (Is_Maul(attacker.main_hand))
            collect = TRUE;
    }
    if (collect)
    {
        if (attacker.cleave_pending && attacker.cleave_attack_id != attacker.attack_id)
            Cleave_Flush(attacker); // previous air swing never flushed
        if (!attacker.cleave_pending)
        {
            attacker.cleave_hits = 0;
            attacker.cleave_total = 0;
            attacker.cleave_wards = 0;
            attacker.cleave_backstabs = 0;
            attacker.cleave_attack_id = attacker.attack_id;
        }
        attacker.cleave_collect = TRUE;
    }

    // Determine jump attack: latched at swing start for air melee (see
    // airmelee_bonus), so the landing sweep and sweeps arriving after
    // touchdown still count. Falling non-air-melee slashes keep the old
    // 0.25s-airborne test.
    float jumpattack = FALSE;
    if (attacker.anistate == ANISTATE_AIRMELEE && attacker.airmelee_bonus)
        jumpattack = TRUE;
    else if (attacker.airmelee_bonus && attacker.airmelee_until > time && attacker.anistate == ANISTATE_NONE)
        jumpattack = TRUE; // landing sweep after the anistate cleared
    else if (!(attacker.flags & FL_ONGROUND) && attacker.inair_count >= 0.25)
        jumpattack = TRUE;
    float jump_cooldown_told = FALSE;

    // Facing uses the aim direction the cleave centre was placed with
    // (v_forward at call time: lock-on / look yaw for players), not body yaw,
    // which can lag the aim mid-jump and reject targets the swing covers.
    vector aim_forward = v_forward;
    aim_forward_z = 0;
    if (aim_forward == '0 0 0')
    {
        makevectors([0, attacker.angles_y, 0]);
        aim_forward = v_forward;
    }
    aim_forward = normalize(aim_forward);

    // Ensure attack ID exists
    if (!attacker.attack_id)
        attacker.attack_id = 1;

    for (entity targ = world; (targ = findfloat(targ, radius_candamage, TRUE));)
    {
        blocked = FALSE;
        if (targ == attacker)
            continue;
	    if ((targ.flags & FL_MONSTER) && (attacker.flags & FL_MONSTER))
			continue; // skip monster vs monster
		if ((attacker.flags & FL_ALLY) && !(targ.flags & FL_MONSTER))
			continue; // guards' cleaves only hit monsters
		if (targ.flags & FL_ALLY)
			continue; // guards can't be hurt
		if (targ == self)
			continue;
		vector hit_at = targ.origin;
		if (targ.giant)
			hit_at = Giant_Near(targ, org);
        vector rdist = hit_at - org;
        if (rdist * rdist > radius * radius) // squared, no square root for the targets out of range
            continue;
        if (targ.godmode_finished > time)
            continue;
        if (!targ.takedamage || targ.health <= 0 || targ.deadflag != DEAD_NO)
            continue;

        // Cheap rejects first: duplicate, facing and PvP/party are all
        // field reads, so run them before the LOS traceline below -- a
        // target already hit this swing, behind the attacker, or not
        // fightable (party member / PvP off, sparring aside) no longer
        // costs a trace on every sweep. All three are read-only rejects:
        // the dedupe stamp and the incombat flagging stay after the
        // traceline, exactly where they were, so a wall-blocked or
        // rejected target is stamped/flagged no differently than before.
        // (One deliberate exception: a PvP/party-rejected target no
        // longer consumes its dedupe stamp, since the stamp now sits
        // after the reject. It still takes no damage; it is simply
        // re-checked cheaply on later sweeps instead of being marked
        // as if hit.)
        if (targ.last_hit_attacker == attacker && targ.last_hit_attackid == attacker.attack_id)
            continue; // already hit by this swing

		// Facing: the cleave sphere is centred ahead of the attacker but
		// extends behind them, so without this anything directly behind
		// the attacker gets hit. Generous front half-plane (yaw only, so
		// height and look pitch don't matter) — side targets at the edge
		// of the swing still get hit. Same yaw-only pattern as check_block.
		vector to_targ = hit_at - attacker.origin;
		to_targ_z = 0;
		if (normalize(to_targ) * aim_forward <= 0 && !(targ.giant && vlen(to_targ) < 24)) // (standing in its leg)
			continue;

        // PVP / party rejects (the incombat flagging for a fightable
        // target stays below, after the traceline, as before)
        if (attacker.classname == "player" && targ.classname == "player")
        {
            // Party friendly fire off (sparring your party member still works)
            if (Party_SameParty(attacker, targ))
            {
                if (!Spar_CanFight(attacker, targ))
                    continue;
            }
            // If either player has PVP disabled, skip damage — unless the two are sparring
            if (attacker.pvp != 1 || targ.pvp != 1)
            {
                if (!Spar_CanFight(attacker, targ))
                    continue;
            }
        }

		// Line of sight: a cleave is a physical swing, it cannot reach
		// through walls. Trace attacker -> target at torso height
		// (origin+32 both ends, same height the swing itself traces from),
		// ignoring other entities (MOVE_NOMONSTERS, same pattern as
		// visible() in sv_enemy_ai.qc); anything solid in between blocks
		// the hit. Feet-to-feet (origin -> origin) grazed the floor, so
		// any step, slope break or pool rim between two combatants in
		// the mines silently ate the hit (2026-12-17).
		traceline(attacker.origin + '0 0 32', targ.giant ? hit_at + '0 0 8' : targ.origin + '0 0 32', MOVE_NOMONSTERS, attacker);
		if (trace_fraction < 1)
			continue;

        targ.last_hit_attacker = attacker;
        targ.last_hit_attackid = attacker.attack_id;

        // Damage calculation
        float dmg = damage * WG_Scale(attacker, targ);
        if (diminish)
        {
            // Jump cleave falloff ignores VERTICAL separation and floors at
            // 75%: the sphere centre rides at the attacker's feet, so at
            // jump apex (~46u up) the height alone put a perfectly placed
            // target 46u from the centre (factor ~0.48), and jumping right
            // onto a target put it ~57u away (factor ~0.30, the floor) --
            // the better the jump, the worse the hit, a ~3x swing on top
            // of the bonus. Ground cleave falloff is unchanged.
            float distance_length;
            if (jumpattack)
            {
                vector rdist_h = rdist;
                rdist_h_z = 0;
                distance_length = vlen(rdist_h);
            }
            else
                distance_length = vlen(rdist);
            float distance_factor = 1 - pow(distance_length / radius, 1.5); // gentler falloff
            dmg = damage * distance_factor;
            float dmg_floor = jumpattack ? 0.75 : 0.3;
            if (dmg < damage * dmg_floor)
                dmg = damage * dmg_floor;
        }

        // Fightable PvP target (rejects ran before the traceline above):
        // flag both in combat, at the same point in the hit as before --
        // only once the swing has actually reached the target.
        if (attacker.classname == "player" && targ.classname == "player")
        {
            attacker.incombat = targ.incombat = TRUE;
            attacker.incombat_finished = targ.incombat_finished = time + 30;
        }

        // Apply jump attack bonus (immunity withholds the bonus, not the hit).
        // The immunity itself is only armed after the parry check below: a
        // parried jump slash deals no damage and must not burn the target's
        // 2s window (the direct-melee path already returns before arming it).
        float jump_bonus = FALSE;
        if (jumpattack)
        {
            if (attacker.classname == "player" && targ.jumpattack_hit_finished <= time)
            {
                dmg *= 1.60; // unified with direct path (was 1.75 cleave-only)
                jump_bonus = TRUE;
            }
        }

		if (attacker.classname == "player" && attacker.sprint_attack)
			dmg *= 1.10; // sprint attack momentum, unified with direct path (was 1.15)

		// Step-Dodge counter attack damage addition (E33: the attacker's state, not
		// self's, and ==, not >= — see the direct-melee path above)
		if (attacker.classname == "player" && (attacker.anistate == ANISTATE_STEPCOUNTER || attacker.stepcounter_attack_active))
			dmg *= 1.50; // player-only: stale anistate on a reused edict must not buff monsters

		// -------------------------------
		// Backstab check
		// -------------------------------
		float backstab = FALSE;
		float bs_damage = 0;
		if (check_backstab(attacker, targ) && !jump_bonus) // see direct melee: immunity-withheld jump hit can still backstab
		{
			bs_damage = Skill_DamageBonus(attacker.skill_backstab);
			bs_damage += Dagger_Backstab(attacker);
			if (bs_damage < 1)
				bs_damage = 1;
			backstab = TRUE;

			sound(targ, CHAN_AUTO, "backstab.wav", 1, ATTN_NORM);

			if (attacker.classname == "player" && !attacker.cleave_collect)
				EventLogId(attacker, EVLOG_BACKSTAB, bs_damage);

			if (targ.classname == "player")
			{
				if (Combat_TryStagger(targ, 3))
				{
					EventLogId(targ, EVLOG_STAGGERED, 0);
					targ.lockview_finished = time + 3;
					// M-14 (2026-12-08): backstab stagger, 2s immunity
					// after it ends.
					targ.stagger_immune_finished = targ.stagger_finished + 2.0;
				}
			}
		}

        // -------------------------------
        // Block / Parry logic
        // -------------------------------
        float parry = FALSE;

        if (check_block(attacker, targ) && targ.blocking)
        {
            float stamcalc_block = 20 - (targ.skill_endurance * 0.015);

            // M-13 (2026-12-08): in PvP, blocking costs double stamina.
            if (attacker.classname == "player" && targ.classname == "player")
                stamcalc_block *= 2;

            // (2026-12-09): scale the cost by the damage the block
            // actually prevents (see direct melee) — a hit armor already
            // reduces to 1 should not drain full stamina to block.
            // Player fights price it off the armor-share pipeline
            // (PvP_BlockPrevented); PvE keeps the flat model. Jump,
            // sprint and step-counter multipliers are already in dmg
            // here; bs_damage enters the share scaled by WG_Scale (1
            // outside a battle), exactly as the final blow below does.
            // A maul never pays this cost (Maul_BreakGuard drains its
            // own), so for mauls the number is computed and unused.
            float stamcalc_full = stamcalc_block;
            float prevented = 0;
            if (attacker.classname == "player" && targ.classname == "player")
            {
                prevented = PvP_BlockPrevented(attacker, targ, dmg + bs_damage * WG_Scale(attacker, targ), dmg - PvP_BlockValue(targ, attacker) + bs_damage * WG_Scale(attacker, targ), PvP_WeaponMul(attacker));
                if (PvP_BlockValue(targ, attacker) > 0)
                    stamcalc_block = stamcalc_block * prevented / PvP_BlockValue(targ, attacker);
            }
            else
            {
                float totalarmor = targ.armorvalue + targ.helmetvalue + targ.greavesvalue + targ.capevalue + targ.bootsvalue + targ.shouldersvalue + targ.glovesvalue + targ.ring1value + targ.ring2value + targ.necklacevalue;
                float dmgNoBlock = dmg - totalarmor;
                if (dmgNoBlock < 1)
                    dmgNoBlock = 1;
                float dmgWithBlock = dmg - targ.blockvalue - totalarmor;
                if (dmgWithBlock < 1)
                    dmgWithBlock = 1;
                prevented = dmgNoBlock - dmgWithBlock;
                if (targ.blockvalue > 0)
                    stamcalc_block = stamcalc_block * prevented / targ.blockvalue;
            }
            if (stamcalc_block > stamcalc_full)
                stamcalc_block = stamcalc_full;
            if (stamcalc_block < 5)
                stamcalc_block = 5;

            if (targ.parry_finished < time)
            {
                if (Is_Maul(attacker.main_hand))
                {
                    dmg -= ceil(PvP_BlockValue(targ, attacker) / 2);
                    Maul_BreakGuard(attacker, targ);
                }
                else if (targ.stamina >= stamcalc_block)
                {
                    dmg -= PvP_BlockValue(targ, attacker);
                    targ.stamina -= stamcalc_block;

					// E33: knockback runs away from the attacker, not from self
					vector dir = normalize(targ.origin - attacker.origin);
					targ.velocity = '0 0 0';
					targ.flags &= ~FL_ONGROUND;
					targ.velocity = dir * 150;
                    targ.melee_finished = time + 0.5;
                    targ.anistate = ANISTATE_BLOCK;
                    pointparticles(PART_BLOCK, targ.origin + v_forward * 32 + v_up * targ.view_ofs_z);
					blocked = TRUE;
                }
                else if (targ.stagger_finished < time)
                {
                    dmg -= ceil(PvP_BlockValue(targ, attacker) / 2);
                    targ.stamina = 0;
                    targ.blocking = FALSE;
                    if (Combat_TryStagger(targ, 3))
                    {
                        EventLogId(targ, EVLOG_STAGGERED, 0);
                        targ.lockview_finished = time + 3;
                        // M-14 (2026-12-08): backstab stagger, 2s immunity
                        // after it ends.
                        targ.stagger_immune_finished = targ.stagger_finished + 2.0;
                    }
                }
            }
            else // parry
            {
                parry = TRUE;
                sound(targ, CHAN_AUTO, "parry.wav", 1, ATTN_NORM);
                EventLogId(targ, EVLOG_PARRY, 0);

                targ.melee_finished = time + 0.75;
                targ.anistate = ANISTATE_PARRY;

                // Parry punish always lands (Combat_ParryStagger ignores
                // stagger immunity) and arms immunity afterwards.
                Combat_ParryStagger(attacker, 3.5);
                attacker.lockview_finished = time + 3.5;
            }
            sound(targ, CHAN_AUTO, "shield1.wav", 1, ATTN_NORM);
        }

        if (parry)
            continue; // no backstab credit for a parried blow (recheck)

        if (backstab && attacker.classname == "player" && attacker.cleave_collect)
            attacker.cleave_backstabs += 1; // folded into the one cleave line

        if (jump_bonus)
            targ.jumpattack_hit_finished = time + 2;

        // -------------------------------
        // Final damage application
        // -------------------------------
		float whip_least = Whip_Least(dmg);
		if (WG_Both(attacker, targ))
			dmg = WG_Armor(targ, (dmg + bs_damage * WG_Scale(attacker, targ)) * PvP_WeaponMul(attacker));
		else if (PvP_BothPlayers(attacker, targ))
			dmg = PvP_ArmorShare(targ, (dmg + bs_damage) * PvP_WeaponMul(attacker));
		else
		{
        dmg -= targ.armorvalue;
        dmg -= targ.helmetvalue;
        dmg -= targ.greavesvalue;
        dmg -= targ.capevalue;
        dmg -= targ.bootsvalue;
        dmg -= targ.shouldersvalue;
        dmg -= targ.glovesvalue;
        dmg -= targ.ring1value; // rings and necklace (2026-12-08)
        dmg -= targ.ring2value;
        dmg -= targ.necklacevalue;
        dmg = max(dmg, whip_least);
        dmg += bs_damage; // backstab is bonus damage, added after armor (same as direct melee)
		}
		dmg = (ceil(dmg)); // round
        if (dmg < 1)
            dmg = 1;

		// Apply damage
		if (!blocked)
		{
			if (attacker.attack_type != 2) // Daggers do not stagger (although daggers don't do cleave either)
			{
				if (Combat_TryStagger(targ, 0.8))
				{
					if (targ.melee_finished > time)
						targ.melee_finished = time;
				}
			}
		}
		DoDamage(targ, attacker, dmg, silent); // hit 'em
        if (jumpattack && !jump_bonus && attacker.classname == "player" && !jump_cooldown_told)
        {
            EventLog(attacker, "^3Jump attack bonus on cooldown! (2s per target)");
            jump_cooldown_told = TRUE;
        }

        did_damage = TRUE;

        // -------------------------------
        // Visual & Audio feedback
        // -------------------------------
        vector mid = targ.origin;
        vector vel = [crandom(), crandom(), fabs(crandom())] * 100;
        mid_z += (targ.mins_z + targ.maxs_z) * 0.5;
		if (targ.giant)
			mid = hit_at;
        Hit_Blood(targ, mid, vel, 12);

        if (!attacker.attack_type)
            sound(targ, CHAN_AUTO, random() < 0.5 ? "punchhit.wav" : "punchhit2.wav", 1, ATTN_NORM);
        else if (attacker.attack_type == 1)
            sound(targ, CHAN_AUTO, random() < 0.5 ? "swordhit.wav" : "swordhit2.wav", 1, ATTN_NORM);
        else if (attacker.attack_type == 2)
            sound(targ, CHAN_AUTO, random() < 0.5 ? "daggerhit.wav" : "daggerhit2.wav", 1, ATTN_NORM);
        else
            sound(targ, CHAN_AUTO, random() < 0.5 ? "clubhit.wav" : "clubhit2.wav", 1, ATTN_NORM);
    }

    if (collect)
    {
        attacker.cleave_collect = FALSE;
        // Air swing still sweeping: keep compiling under this attack_id;
        // PlayerPostThink flushes on landing/latch expiry.
        if (attacker.airmelee_bonus && attacker.airmelee_until > time && !(attacker.flags & FL_ONGROUND))
            attacker.cleave_pending = TRUE;
        else
        {
            attacker.cleave_pending = TRUE;
            Cleave_Flush(attacker);
        }
    }

    return did_damage;
};

//
// RegisterAttacker: Used to keep track of players who have dealt damage to a monster, used for rewards
//
void(entity targ, entity attacker, float damage) RegisterAttacker =
{
    if (!attacker)
        return;
    // Town guards: only the damage that counted (the health is already taken off, so take off what went below 0)
    if ((attacker.flags & FL_ALLY) && (targ.flags & FL_MONSTER))
    {
        targ.guard_damage += max(0, damage + min(0, targ.health));
        return;
    }
    if (attacker.classname != "player")
        return;
    if (attacker == targ)
        return; // self damage (own fireball blast) is not an attacker

    // Last-hit stamp for the combat-log PvP window (CombatLog_ApplyDeath,
    // sv_player.qc): attackers[] alone never expires, so without this a hit from
    // hours ago would still count. Sparring hits stamp 0 instead - a spar is
    // penalty-free, so it must never arm combat-log death, and a spar hit also
    // clears any window an earlier real hit from the same player opened.
    float hit_time = time;
    if (targ.classname == "player" && Spar_CanFight(attacker, targ))
        hit_time = 0;

    for (float i = 0; i < 8; i++)
    {
        // already recorded as attacker — add damage
        if (targ.attackers[i] == attacker)
        {
            targ.attacker_damage[i] += damage;
            targ.attacker_time[i] = hit_time;
            targ.attacker_name[i] = attacker.loginname;
            return;
        }

        // free slot — record new attacker
        if (!targ.attackers[i])
        {
            targ.attackers[i] = attacker;
            targ.attacker_damage[i] = damage;
            targ.attacker_time[i] = hit_time;
            targ.attacker_name[i] = attacker.loginname;
            return;
        }
    }

    // E29: base array full — try the overflow array (attackers 9-16)
    for (float i = 0; i < 8; i++)
    {
        // already recorded as attacker — add damage
        if (targ.overflow_attackers[i] == attacker)
        {
            targ.overflow_damage[i] += damage;
            targ.overflow_time[i] = hit_time;
            targ.overflow_name[i] = attacker.loginname;
            return;
        }

        // free slot — record new attacker
        if (!targ.overflow_attackers[i])
        {
            targ.overflow_attackers[i] = attacker;
            targ.overflow_damage[i] = damage;
            targ.overflow_time[i] = hit_time;
            targ.overflow_name[i] = attacker.loginname;
            return;
        }
    }

    // 17th+ attacker: no slot left, damage is dropped (same as the old 9th+
    // behaviour — a 17-player pile on one monster is out of scope).
};
