//
// Magic system handlers
//

void() Player_RemoveCrouch;
void(entity p) Bonfire_ForceStand; // sv_player.qc: burning knocks a seated player to their feet

// Forward declaration: the item cache is defined later (sv_itemcache.qc),
// but LearnSpell / CSEv_EquipSpell_s need spell scroll level requirements.
float(string itemname) ItemCache_RequiredLevel;
void() Transport_Open; // sv_transport.qc
void() Transport_Finish;

void(string itemname) LearnSpell =
{
	float i;
	for (i = 0; i < self.spell_count; i=i+1)
	{
		if (self.spell[i] == itemname)
		{
			sprint(self, PRINT_HIGH, strcat(itemname, " is already known!\n"));
			return;
		}
	}

	// Spell scrolls can have a required level (Fireball 2, Levitate 6) so a
	// player cannot learn a spell they cannot cast yet (m-11, 2026-12-09).
	if (self.level < ItemCache_RequiredLevel(itemname))
	{
		sprint(self, PRINT_HIGH, strcat("You must be level ", ftos(ItemCache_RequiredLevel(itemname)), " to learn ", itemname, "!\n"));
		return;
	}

	if (self.spell_count < MAX_SPELLS)
	{
		self.spell[self.spell_count] = itemname;
		sprint(self, PRINT_HIGH, strcat(itemname, " has been learned!\n"));
		Client_PlaySound(self, "learnspell.wav"); // sound
		self.spell_count += 1;
		self.spells_dirty = TRUE;
	}
	else
		sprint(self, PRINT_HIGH, "You cannot learn any more spells\n");
};

// called whenever we need to send player/client ONLY magic spell data to CSQC
void(entity player) SendMagicSpells =
{
    float i;

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_MAGIC);
	WriteByte(MSG_MULTICAST, player.spell_count);
    for (i = 0; i < player.spell_count; i++)
        WriteString(MSG_MULTICAST, player.spell[i]);
	multicast(player.origin, MULTICAST_ONE_R);
};

string(string s) RemoveSpellPrefix =
{
    string prefix = "Spell - ";
    float prefix_len = strlen(prefix);

    // Check if the string starts with the prefix
    if (strlen(s) >= prefix_len && substring(s, 0, prefix_len) == prefix)
        return substring(s, prefix_len, strlen(s) - prefix_len);
    return s; // no prefix, return original string
};

// Damage of the memorized spell. Grows with the caster's level (2026-12-27), as weapons do with their tiers: without it a
// level 30 Thorn hit like a level 1 one. Healing spells work from maximum health, so their power (and its display) stays 0.
void(entity p) Spell_SetPower =
{
	p.spell_power_min = p.spell_power_max = 0;
	if (p.spell_equipped == "Thorn")
	{
		p.spell_power_min = floor(5 + p.level * 0.3);
		p.spell_power_max = floor(10 + p.level * 0.3);
	}
	else if (p.spell_equipped == "Fireball") // about 2.2x Thorn at the start, for 2.5x the mana and 3 s of casting
	{
		p.spell_power_min = floor(11 + p.level);
		p.spell_power_max = floor(22 + p.level);
	}
};

void(string spellname) CSEv_EquipSpell_s =
{
	float i;
	float known = FALSE;
	string requested = RemoveSpellPrefix(spellname);

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	// No swapping spells mid-cast: the charged spell fires with the current spell_power_min/max,
	// so memorizing another spell during the charge would change its power (e.g. Light Heal healing for Thorn's numbers).
	// Covers the magic screen "Equip" button and hotbar spell slots, which both come through here.
	if (self.cast_finished > time && self.cast_finished_spell != "")
	{
		sprint(self, PRINT_HIGH, "^1You can't change spells while casting!\n");
		return;
	}

	if (requested == "None")
		known = TRUE;
	else
	{
		for (i = 0; i < self.spell_count; i++)
		{
			if (RemoveSpellPrefix(self.spell[i]) == requested)
			{
				known = TRUE;
				break;
			}
		}
	}

	if (!known)
	{
		sprint(self, PRINT_HIGH, "You have not learned that spell\n");
		return;
	}

	// Spell scrolls can have a required level (Fireball 2, Levitate 6) so a
	// player cannot equip a spell they cannot cast yet (m-11, 2026-12-09).
	if (requested != "None" && self.level < ItemCache_RequiredLevel(strcat("Spell - ", requested)))
	{
		sprint(self, PRINT_HIGH, strcat("You must be level ", ftos(ItemCache_RequiredLevel(strcat("Spell - ", requested))), " to equip ", requested, "!\n"));
		return;
	}

	self.spell_equipped = requested; // update selected spell

	Spell_SetPower(self);

	Client_PlaySound(self, "equipspell.wav"); // sound
	sprint(self, PRINT_HIGH, strcat("Magic spell: ", requested, " memorized\n"));
};

//
// Magic Spells
//

// Fireball tuning (2026-12-08): a 3s-cast offensive spell that launches a slightly-homing
// projectile. On contact it explodes (radius check) for 2.2x Thorn's damage and lights
// everyone in the blast on fire (3 + 0.05 per Offensive Magic point damage per second for 5 seconds).
#define FIREBALL_MANA 30          // mana per cast
#define FIREBALL_CAST_TIME 3      // casting time in seconds
#define FIREBALL_SPEED 700        // projectile speed in units per second
#define FIREBALL_LIFETIME 3       // projectile fizzles after this many seconds without a hit
#define FIREBALL_RADIUS 150       // explosion radius in units
#define FIREBALL_DOT_DAMAGE 3     // "On Fire" base damage per tick (+ 0.05 per Offensive Magic point, see Fireball_Ignite)
#define FIREBALL_DOT_DURATION 5   // "On Fire" duration in seconds
#define FIREBALL_DOT_TICK 1       // seconds between "On Fire" ticks
#define FIREBALL_HOMING_RANGE 500 // homing only looks this far ahead of the fireball
#define FIREBALL_COOLDOWN 0       // seconds after firing before Fireball can be cast again (M-6, 2026-12-08)

// Fireball projectile fields (classname "fireball")
.float fireball_damage; // base damage (rolled power + Offensive Magic bonus, set at cast)
.float fireball_weapon_mul; // main-hand player_damage mul captured at cast (PvP_WeaponMul), like the damage
.float onfire_weapon_mul; // the same mul carried into the burn by Fireball_Explode; 1 for every other way of catching fire
.float fireball_born;   // time the projectile was spawned (lifetime check)
.float fireball_cooldown_finished; // per-player Fireball cooldown (M-6): no re-cast until this time
.float fireball_trail_finished; // next trail burst + homing scan (0.2s cadence, Fireball_Think)
.vector cast_aim_angles; // lock-on angles sent with the cast event that started the current charge; Fireball launches 3s later, when v_angle pitch is not the lock-on pitch (see Cast_Fireball)
.float cast_aim_locked; // cast_aim_angles came from lock-on (ang was not the '0 0 0' unlocked sentinel; same test melee/bow/Thorn use)

void(float damage, vector ang) Cast_Thorn =
{
	float spell_length = 500;
	float parry = FALSE;

	if (self.flags & FL_CLIENT)
	{
		if (ang) // sent from CSQC when lock-on is active
		{
			makevectors (ang);
			self.angles_x = ang_x;
			self.fixangle = TRUE;
		}
		else
			makevectors (self.v_angle);
	}
	else if (self.enemy)
	{
		// Monster caster: recompute aim from the target directly, in
		// +x=DOWN view convention for makevectors. Do not derive it from
		// self.angles: that is vectoangles output (sv_enemy_ai.qc
		// Monster_CastSpell), whose pitch sign is scaled by r_meshpitch
		// (1 = view convention, -1 legacy = entity convention), so
		// negating it -- or not -- is config-dependent. Same trap that
		// inverted player lock-on pitch 2026-12-23. Aim point/source
		// match Monster_CastSpell: mid-body from source height 32.
		vector mdir = (self.enemy.origin + '0 0 28') - (self.origin + '0 0 32');
		float mpitch = -atan2(mdir_z, sqrt(mdir_x * mdir_x + mdir_y * mdir_y)) * (180 / M_PI);
		float myaw = atan2(mdir_y, mdir_x) * (180 / M_PI);
		makevectors ([mpitch, myaw, 0]);
	}
	else
		makevectors ([0, self.angles_y, 0]);
		

	sound (self, CHAN_WEAPON, "magic/thorn_cast.wav", 1, ATTN_NORM);

	vector source = self.origin + v_up * 32;

	damage = damage + Skill_DamageBonus(self.skill_offensivemagic); // initial damage
	damage = Jewel_ScaleDamage(self, damage, JEWEL_SPELL);
	traceline (source, source + v_forward * spell_length, MOVE_TRIGGERS, self);
	Giant_Meet(source, trace_endpos, 6);

	if (trace_fraction == 1)
	{
		pointsound(trace_endpos, "magic/thorn_misc.wav", 1, ATTN_STATIC); // was a temporary entity just to carry the sound

		pointparticles(PART_MAGIC_THORN2, trace_endpos);
		return; // hit nothing
	}

	if (trace_ent.takedamage && trace_ent.health > 0 && trace_ent.deadflag == DEAD_NO && trace_ent.godmode_finished < time)
	{
		if (self.classname == "player" && trace_ent.classname == "player") // PVP checks
		{
			if (Party_SameParty(self, trace_ent))
			{
				if (!Spar_CanFight(self, trace_ent))
					return; // party friendly fire off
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
			parry = FALSE;
		else
			parry = TRUE;

		if (!parry)
		{
			// armor: total armor / 3 (balance 2026-12-22; chest-only made spells near-true-damage vs geared players)
			// An Ascendant weapon in the main hand lends its +10% against
			// players to the cast too (item text; PvP_WeaponMul, sv_wargames.qc)
			if (WG_Both(self, trace_ent))
				damage = WG_Armor(trace_ent, damage * WG_Scale(self, trace_ent) * 1.6 * PvP_WeaponMul(self));
			else if (PvP_BothPlayers(self, trace_ent))
			{
				damage = PvP_ArmorShare(trace_ent, damage * PvP_WeaponMul(self));
				damage -= Skill_DamageBonus(trace_ent.skill_spellresist + Jewel_Bonus(trace_ent, JEWEL_RESIST));
			}
			else
			{
			float spellarmor = (trace_ent.armorvalue + trace_ent.helmetvalue + trace_ent.greavesvalue + trace_ent.capevalue + trace_ent.bootsvalue + trace_ent.shouldersvalue + trace_ent.glovesvalue + trace_ent.ring1value + trace_ent.ring2value + trace_ent.necklacevalue) / 3;
			if (spellarmor > damage)
				damage = 1;
			else
				damage = damage - spellarmor;
			// spell resist: diminishing returns like offense (was flat 0.1/pt, floored Thorn at resist 100)
			damage -= Skill_DamageBonus(trace_ent.skill_spellresist + Jewel_Bonus(trace_ent, JEWEL_RESIST));
			}
			// blocking calculations
			if (check_block(self, trace_ent) && trace_ent.blocking)
				damage = WG_Both(self, trace_ent) ? damage * 0.6 : damage - (PvP_BlockValue(trace_ent, self) / 3);

			// blood logic + effects
			vector mid = trace_ent.giant ? trace_endpos - [0, 0, (trace_ent.mins_z + trace_ent.maxs_z) * 0.5] : trace_ent.origin;
			mid_z += (trace_ent.mins_z + trace_ent.maxs_z) * 0.5;
			vector vel = [crandom(), crandom(), fabs(crandom())] * 100;
			te_blood(mid, vel, 12);
			
			damage = ceil(damage); // round up final damage output
			DoDamage(trace_ent, self, damage, FALSE);

			sound (trace_ent, CHAN_AUTO, "magic/thorn_misc.wav", 1, ATTN_STATIC);
			sound (trace_ent, CHAN_AUTO, "magic/thorn_hit.wav", 1, ATTN_NORM);
			pointparticles(PART_MAGIC_THORN1, mid);
		}
		else // parry
		{
			sound (trace_ent, CHAN_AUTO, "parry.wav", 1, ATTN_NORM);
			sound (trace_ent, CHAN_AUTO, "magic/thorn_misc.wav", 1, ATTN_STATIC);
			pointparticles(PART_MAGIC_THORN2, trace_endpos);
			// Mirror melee/arrow parry: ANISTATE_PARRY is what makes the
			// client emit the PART_PARRY spark (cl_playerani.qc); without
			// it a Thorn parry had sound/text but no particle effect.
			pointparticles(PART_PARRY, trace_endpos);
			trace_ent.melee_finished = time + 0.75;
			trace_ent.anistate = ANISTATE_PARRY;
			EventLogId(trace_ent, EVLOG_PARRY, 0);
		}
	}
	else
	{
		pointsound(trace_endpos, "magic/thorn_misc.wav", 1, ATTN_STATIC);

		pointparticles(PART_MAGIC_THORN2, trace_endpos);
	}
};

void(float amount) Cast_LightHeal =
{
	// M-8 (2026-12-08): heal a random 15-20% of max HP, not a flat 25-50, so
	// the spell stays relevant as HP pools grow. Defensive Magic still adds
	// +0.1 per point on top, so the skill still matters.
	amount = self.max_health * (0.15 + random() * 0.05);
	amount = amount + Skill_DamageBonus(self.skill_defensivemagic);
	amount = ceil(amount * Vamp_HolyMul(self)); // holy light doesn't like the Nightborn (sv_vampire.qc)
	self.d_healed += min(amount, max(0, self.max_health - self.health)); // Dracula reward share: real healing only, no overheal farming
	self.health += amount;
	if (self.health > self.max_health)
		self.health = self.max_health;

	string eventlog_print = (strcat("^6Light Heal: ^2+", ftos(amount), "hp\n"));
	EventLog(self, eventlog_print);
	sound (self, CHAN_AUTO, "magic/lightheal.wav", 1, ATTN_NORM);

	pointparticles(PART_MAGIC_LIGHTHEAL, self.origin);
};

#define LIGHTSGRACE_MANA 35
#define LIGHTSGRACE_CAST_TIME 3
#define LIGHTSGRACE_RANGE 250

void() Cast_LightsGrace =
{
	// AoE heal: every living player within 250u (caster included) heals
	// 10-15% of their max HP + caster's Defensive Magic bonus. Each healed
	// player gets the lightheal particle burst + sound at their position.
	entity pl;
	float healed = 0;
	for (pl = world; (pl = find(pl, classname, "player"));)
	{
		if (!pl.loggedin || pl.health <= 0 || pl.deadflag == DEAD_DEAD)
			continue;
		if (vlen(pl.origin - self.origin) > LIGHTSGRACE_RANGE)
			continue;
		float amount = pl.max_health * (0.10 + random() * 0.05);
		amount = ceil((amount + Skill_DamageBonus(self.skill_defensivemagic)) * Vamp_HolyMul(pl)); // (sv_vampire.qc)
		self.d_healed += min(amount, max(0, pl.max_health - pl.health)); // Dracula reward share (see Cast_LightHeal)
		pl.health += amount;
		if (pl.health > pl.max_health)
			pl.health = pl.max_health;
		pointparticles(PART_MAGIC_LIGHTHEAL, pl.origin);
		sound(pl, CHAN_AUTO, "magic/lightheal.wav", 1, ATTN_NORM);
		EventLog(pl, strcat("^6Light's Grace: ^2+", ftos(amount), "hp\n"));
		healed += 1;
	}
	if (healed > 1)
		EventLog(self, strcat("^6Light's Grace healed ", ftos(healed), " players\n"));
};

void() Cast_Levitate =
{
	float amount = self.skill_neutralmagic * 0.1;
	float lev_time = 3 + amount;

	self.levitate_finished = time + lev_time;

	string eventlog_print = strcat("^6Levitate Time: ^2", ftos(lev_time), " sec\n");
	EventLog(self, eventlog_print);

	sound(self, CHAN_AUTO, "magic/levitate.wav", 1, ATTN_NORM);
	pointparticles(PART_MAGIC_LEVITATE, self.origin);
};

//
// Fireball
//

float(entity targ, entity owner) Fireball_ValidTarget =
{
	// Shared filter for the homing scan and the explosion radius check: who may the
	// fireball home toward and hurt. Mirrors DoDamage's own guards (sv_combat.qc) so
	// the two never disagree about a target. Nested ifs, not &&: && doesn't
	// short-circuit here (fteqcc.ini "flag lo false").
	if (!targ)
		return FALSE;
	if (targ == owner)
		return FALSE;
	if (!targ.takedamage)
		return FALSE;
	if (targ.health <= 0)
		return FALSE;
	if (targ.deadflag != DEAD_NO)
		return FALSE;
	if (targ.godmode_finished > time)
		return FALSE;
	if (targ.flags & FL_ALLY) // town guards can't be hurt
		return FALSE;
	if (Combat_RestingFrom(targ, owner)) // no blast and no burn either
		return FALSE;
	if (owner.flags & FL_MONSTER)
	{
		if (targ.flags & FL_MONSTER) // monsters can't hit each other
			return FALSE;
	}
	if (owner.flags & FL_ALLY)
	{
		if (!(targ.flags & FL_MONSTER)) // guards only hurt monsters
			return FALSE;
	}
	if (owner.classname == "player")
	{
		if (targ.classname == "player")
		{
			// Party friendly fire off: no homing, no blast (spar still works)
			if (Party_SameParty(owner, targ))
			{
				if (!Spar_CanFight(owner, targ))
					return FALSE;
			}
			// PvP: both must have it on, or the blast doesn't touch them — unless
			// the two are sparring, in which case the spar bypass applies
			if (owner.pvp != 1 || targ.pvp != 1)
			{
				if (!Spar_CanFight(owner, targ))
					return FALSE;
			}
		}
	}
	return TRUE;
};

void(entity targ, entity attacker, float damage, float weapon_mul) Fireball_DamageTarget =
{
	// Same pipeline as Thorn (Cast_Thorn above): armor and spell resist soak some of
	// the blast, and a blocking target soaks more. No parry: you can't parry an explosion.
	// weapon_mul is the caster's main-hand player_damage mul captured at
	// cast (fireball_weapon_mul): an Ascendant weapon in hand lends its
	// +10% against players to the blast, as its item text promises, and a
	// swap during the flight cannot re-price it.
	if (WG_Both(attacker, targ)) // War Games (sv_wargames.qc)
	{
		damage = WG_Armor(targ, damage * WG_Scale(attacker, targ) * 1.4 * weapon_mul);
		if (check_block(attacker, targ) && targ.blocking)
			damage *= 0.6;
		DoDamage(targ, attacker, ceil(damage), FALSE);
		return;
	}
	if (PvP_BothPlayers(attacker, targ))
		damage = PvP_ArmorShare(targ, damage * weapon_mul);
	else
	{
		float spellarmor = (targ.armorvalue + targ.helmetvalue + targ.greavesvalue + targ.capevalue + targ.bootsvalue + targ.shouldersvalue + targ.glovesvalue + targ.ring1value + targ.ring2value + targ.necklacevalue) / 3;
		if (spellarmor > damage)
			damage = 1;
		else
			damage = damage - spellarmor;
	}
	damage -= Skill_DamageBonus(targ.skill_spellresist + Jewel_Bonus(targ, JEWEL_RESIST));
	if (check_block(attacker, targ) && targ.blocking)
		damage = damage - (PvP_BlockValue(targ, attacker) / 3);

	// Fire vulnerability (zombies fire_vuln 2): double what gets through.
	damage = damage * Fire_Mul(targ); // and undead by day (sv_customdefs.qc)
	damage = damage * Herb_FireMul(targ); // Emberward Potion

	damage = ceil(damage);
	DoDamage(targ, attacker, damage, FALSE);
};

void(entity targ, entity attacker) Fireball_Ignite =
{
	// Light the target on fire for FIREBALL_DOT_DURATION seconds. Re-igniting refreshes
	// the duration; it never stacks the per-tick damage.
	targ.onfire_finished = time + FIREBALL_DOT_DURATION + 0.5; // +0.5 so the t+5 tick lands (guard is <=time): full 5 ticks
	targ.onfire_tick = time + FIREBALL_DOT_TICK; // first tick in 1s
	// On Fire DoT scales with the caster's Offensive Magic (M-6, 2026-12-09):
	// 3 + 0.05 per point, so at OffMag 100 the burn is 8/s (40 over 5s) instead of 3/s (15).
	targ.onfire_damage = ceil(FIREBALL_DOT_DAMAGE + attacker.skill_offensivemagic * 0.05);
	if (attacker.flags & FL_MONSTER)
		targ.onfire_damage = ceil(FIREBALL_DOT_DAMAGE + attacker.level * 0.2); // no skill to go by
	targ.onfire_attacker = attacker;
	targ.onfire_weapon_mul = 1; // Fireball_Explode raises this to the cast-captured mul; every other ignite (Emberlash, scorch, giants) burns plain

	if (targ.classname == "player")
		EventLog(targ, "^1You are on fire!\n");
	pointparticles(PART_FIREBALL, targ.origin + '0 0 24');
};

void(entity fb) Fireball_Explode =
{
	// "origin" is an entity field name, so a local called origin confuses fteqcc
	// ("origin is not a field"): use blast_org instead. Same for "owner" below.
	vector blast_org = fb.origin;
	entity caster = fb.owner;
	float damage = fb.fireball_damage;
	float weapon_mul = fb.fireball_weapon_mul; // captured at cast, with the damage
	if (weapon_mul <= 0)
		weapon_mul = 1;

	pointparticles(PART_FIREBALL_EXPLODE, blast_org);
	sound(fb, CHAN_WEAPON, "magic/fireball_explode.wav", 1, ATTN_NORM);

	// Radius check: everyone in the blast takes the fireball's damage and catches fire.
	// Line of sight: the blast cannot reach through walls (M-5, 2026-12-08). Same
	// trace as the melee cleave (sv_combat.qc): blast center -> target, ignoring
	// entities (MOVE_NOMONSTERS); anything solid in between blocks the hit.
	// The direct hit is at distance 0, so it is always in the blast.
	for (entity targ = findradius(blast_org, FIREBALL_RADIUS); targ; targ = targ.chain)
	{
		if (!Fireball_ValidTarget(targ, caster))
			continue;
		traceline(blast_org, targ.origin, MOVE_NOMONSTERS, fb);
		if (trace_fraction < 1)
			continue;
		Fireball_DamageTarget(targ, caster, damage, weapon_mul);
		// Don't light a corpse on fire: the blast just killed this target, and
		// burn fields on it are dead weight (the tick guards on health/deadflag).
		if (targ.health > 0 && targ.deadflag != DEAD_DEAD)
		{
			Fireball_Ignite(targ, caster);
			targ.onfire_weapon_mul = weapon_mul; // the burn is part of the same cast; the tick only applies it player-vs-player
		}
	}
	// a giant: findradius measures to its middle, which is far above a blast at its feet
	if (caster.classname == "player")
	{
		entity big = Giant_Trace(blast_org, blast_org, FIREBALL_RADIUS);
		if (big && vlen(big.origin + (big.mins + big.maxs) * 0.5 - blast_org) >= FIREBALL_RADIUS)
		{
			Fireball_DamageTarget(big, caster, damage, weapon_mul);
			if (big.health > 0)
			{
				Fireball_Ignite(big, caster);
				big.onfire_weapon_mul = weapon_mul; // a giant is no player: the tick's player-vs-player guard keeps this inert
			}
		}
	}
};

void() Fireball_Touch =
{
	// Never explode on the caster (the fireball spawns just in front of them)
	if (other == self.owner)
		return;
	Fireball_Explode(self);
	remove(self);
};

void() Fireball_Think =
{
	// Lifetime: fizzle out if it never hits anything
	if (time - self.fireball_born > FIREBALL_LIFETIME)
	{
		pointparticles(PART_FIREBALL, self.origin);
		remove(self);
		return;
	}

	// Trail + homing run at 0.2s instead of every 0.1s think (the lifetime
	// check above stays at think rate). The trail burst is doubled so the
	// flame density per second is unchanged.
	if (self.fireball_trail_finished > time)
	{
		self.nextthink = time + 0.1;
		return;
	}
	self.fireball_trail_finished = time + 0.2;

	// Trail: a double burst of flame at the fireball's position
	pointparticles(PART_FIREBALL, self.origin);
	pointparticles(PART_FIREBALL, self.origin);

	// Slight homing: steer toward the nearest valid enemy roughly in front of the
	// fireball. The blend is the old 10%-per-0.1s curve composed over two
	// thinks: 0.9 * 0.9 = 0.81 of the old heading kept, 1 - 0.81 = 0.19
	// toward the target, so the turn rate per second is the same gentle
	// curve (about 6 degrees per 0.1s). The forward-cone check means it can
	// never turn around and come back.
	entity best = world;
	float best_dist = FIREBALL_HOMING_RANGE;
	for (entity targ = findradius(self.origin, FIREBALL_HOMING_RANGE); targ; targ = targ.chain)
	{
		if (!Fireball_ValidTarget(targ, self.owner))
			continue;
		vector to_targ = targ.origin - self.origin;
		if (targ.giant)
			to_targ_z += 150; // not at its feet
		float dist = vlen(to_targ);
		if (dist >= best_dist)
			continue;
		if (vlen(self.velocity) > 0)
		{
			vector dir = normalize(self.velocity);
			// Vector * is the dot product: below 0.5 is more than ~60 degrees off course
			if (dir * normalize(to_targ) < 0.5)
				continue;
		}
		best = targ;
		best_dist = dist;
	}
	if (best != world)
	{
		vector dir = normalize(best.origin + '0 0 24' - self.origin); // aim at the torso
		float speed = vlen(self.velocity);
		self.velocity = normalize(self.velocity * 0.81 + dir * speed * 0.19) * speed;
		self.angles = vectoangles(self.velocity);
	}

	self.nextthink = time + 0.1;
};

void(float damage) Cast_Fireball =
{
	// Aim: unlocked, launch where the caster is looking when the 3s charge
	// finishes (self.v_angle), so they can track during the cast. Locked,
	// v_angle pitch is NOT the lock-on pitch -- lock-on only reports yaw to
	// the server (VF_CL_VIEWANGLES_Y in cl_lockon.qc; VF_ANGLES is draw-only),
	// so the pitch was whatever the mouse/fixangle last left, tilting the
	// fireball up off the target. Thorn/bow/melee avoid this by taking the
	// lock-on angle from their attack event; Fireball's event arrives at
	// cast start, so CSEv_DoAttack_Magic_v stores it in cast_aim_angles.
	// Use its pitch (target elevation at cast start; homing forgives drift)
	// with the live v_angle yaw, which lock-on keeps tracking all charge.
	if (self.cast_aim_locked)
	{
		makevectors([self.cast_aim_angles_x, self.v_angle_y, 0]);
		self.angles_x = self.cast_aim_angles_x;
		self.fixangle = TRUE; // like Thorn/bow/melee: sync the view pitch to the shot
	}
	else
		makevectors(self.v_angle);

	sound(self, CHAN_WEAPON, "magic/fireball_cast.wav", 1, ATTN_NORM);

	vector source = self.origin + v_forward * 24 + v_up * 32;

	damage = damage + Skill_DamageBonus(self.skill_offensivemagic); // same bonus as Thorn
	damage = Jewel_ScaleDamage(self, damage, JEWEL_SPELL);

	entity fb = spawn();
	fb.classname = "fireball";
	fb.owner = self;
	fb.fireball_damage = damage;
	fb.fireball_weapon_mul = PvP_WeaponMul(self); // main hand at cast; 1 for a monster caster
	fb.movetype = MOVETYPE_FLY;
	fb.solid = SOLID_BBOX;
	setsize(fb, '-4 -4 -4', '4 4 4');
	setorigin(fb, source);
	fb.velocity = v_forward * FIREBALL_SPEED;
	fb.angles = vectoangles(fb.velocity);
	fb.think = Fireball_Think;
	fb.nextthink = time + 0.1;
	fb.touch = Fireball_Touch;
	fb.fireball_born = time;
};

// A monster's fireball ("spell_name" "fireball"): the same ball, thrown at where the target stands
void(float damage) Monster_CastFireball =
{
	entity fb;
	float up = max(1, self.scale) * 34;
	vector source = self.origin + [0, 0, up];
	vector dir = normalize(self.enemy.origin + '0 0 20' - source);

	sound(self, CHAN_WEAPON, "magic/fireball_cast.wav", 1, ATTN_NORM);
	fb = spawn();
	fb.classname = "fireball";
	fb.owner = self;
	fb.fireball_damage = damage;
	fb.fireball_weapon_mul = PvP_WeaponMul(self); // main hand at cast; 1 for a monster caster
	fb.movetype = MOVETYPE_FLY;
	fb.solid = SOLID_BBOX;
	setsize(fb, '-4 -4 -4', '4 4 4');
	setorigin(fb, source + dir * 24);
	fb.velocity = dir * FIREBALL_SPEED;
	fb.angles = vectoangles(fb.velocity);
	fb.think = Fireball_Think;
	fb.nextthink = time + 0.1;
	fb.touch = Fireball_Touch;
	fb.fireball_born = time;
};

// Creatures of the Titan's Forge: some bites and blows set you on fire (Poison_TryBite, sv_combat.qc)
void(entity targ, entity attacker) Monster_TryScorch =
{
	if (targ.classname != "player" || !(attacker.flags & FL_MONSTER))
		return;
	if (attacker.monster_id != "spine_spider" && attacker.monster_id != "forge_spider" && attacker.monster_id != "forge_mother" && attacker.monster_id != "forge_thrall")
		return;
	if (targ.health <= 0 || targ.deadflag != DEAD_NO || (targ.flags & FL_GODMODE) || targ.godmode_finished > time || targ.bonfire)
		return;
	if (targ.onfire_finished > time)
		return;
	if (random() < 0.2)
		Fireball_Ignite(targ, attacker);
};

void() set_dlight; // sv_misc.qc
// Faint orange dynamic light flash on a burning target (each DoT tick, where the
// flame particles draw). A short-lived set_dlight entity: same ENT_DLIGHT path as
// the town torches, much smaller/dimmer, removed after a third of a second.
void() Fireball_BurnLightThink =
{
	remove(self);
};
void(entity ent) Fireball_BurnLight =
{
	entity l = spawn();
	l.classname = "set_dlight";
	setorigin(l, ent.origin + '0 0 24');
	l.color = '0.55 0.20 0.04'; // faint orange (town torch is 1 0.333 0 at lev 300)
	l.light_lev = 150;
	l.style = 1; // flicker
	l.spawnflags = 0;
	l.pflags = 0;
	l.think = Fireball_BurnLightThink;
	l.nextthink = time + 0.35;
	entity oself = self;
	self = l;
	set_dlight();
	self = oself;
};

void(entity ent) Fireball_OnFireTick =
{
	// "On Fire" DoT tick. Called from the player postthink (sv_player.qc) and the
	// monster think (sv_enemy_ai.qc): if the burn is active and a tick is due, deal
	// the tick damage and show the flames. The timestamp check makes the tick rate
	// independent of how often the caller's think runs.
	if (ent.onfire_finished <= time)
		return;
	if (ent.onfire_tick > time)
		return;
	if (ent.health <= 0)
		return;
	if (ent.deadflag == DEAD_DEAD)
		return;

	entity attacker = ent.onfire_attacker;
	// The caster may have logged out mid-burn: the fire still hurts, it just has no
	// one to credit. DoDamage handles a world attacker safely (no feedback, no XP).
	if (!attacker)
		attacker = world;

	float burn = ent.onfire_damage;
	// The cast-captured Ascendant mul rides the burn, player-vs-player
	// only (a bonfire burn has a world attacker and never sees it)
	if (ent.classname == "player" && attacker.classname == "player" && ent.onfire_weapon_mul > 1)
		burn = burn * ent.onfire_weapon_mul;
	burn = ceil(burn * Fire_Mul(ent) * Herb_FireMul(ent)); // zombies burn for double too, undead by day for triple
	DoDamage(ent, attacker, burn, TRUE); // silent: no "You've taken" spam
	pointparticles(PART_FIREBALL, ent.origin + '0 0 24');
	Fireball_BurnLight(ent); // faint orange light with the tick flames
	ent.onfire_tick = time + FIREBALL_DOT_TICK;

	// A burn tick knocks a player off their seat at a bonfire
	if (ent.classname == "player")
	{
		if (ent.bonfire && ent.health > 0)
			Bonfire_ForceStand(ent);
	}
};

.float casting_loop;
void() Player_CastMagic = // called from player postthink
{
	Spell_SetPower(self); // the level counts
	float spellpower = ceil(random_range(self.spell_power_min, self.spell_power_max));

	// Charging sound
	if (self.cast_finished > time)
	{
		self.anistate = ANISTATE_CASTING;
		// The casting orb is drawn client-side (Player_CastingFX in cl_player.qc): it used to be a
		// pointparticles broadcast to every client on every frame of the cast.
		if (self.casting_loop < time)
		{
			if (self.cast_finished_spell != TRANSPORT_NAME) // 8 seconds of it are a white screen: that one has its own (Transport_Think)
				pointparticles(PART_MAGIC_CASTING, self.origin);
			sound (self, CHAN_VOICE, "magic/casting.wav", 1, ATTN_NORM);
			self.casting_loop = time + 1.5;
		}
	}

	// Charging is finished, unleash spell
	if (self.cast_finished < time && self.cast_finished_spell != "")
	{
		// A cast that outlived its caster fizzles instead of firing from a corpse
		// (PlayerDeath also clears the charge; this covers any path where it survived)
		if (self.deadflag == DEAD_DEAD || self.health <= 0 || !self.loggedin)
		{
			self.cast_finished_spell = "";
			self.cast_aim_angles = '0 0 0';
			self.cast_aim_locked = FALSE;
			return;
		}
		if (self.cast_finished_spell == TRANSPORT_NAME)
			Transport_Finish(); // clears cast_finished_spell
		if (self.cast_finished_spell == "Light Heal")
		{
			// The mana check at cast start was 3 seconds ago: re-check here, or mana can go
			// negative. A fizzled cast costs nothing.
			if (self.mana < 20)
			{
				sprint(self, PRINT_HIGH, "^1Not enough mana!\n");
				self.cast_finished_spell = "";
			}
			else
			{
				self.anistate = ANISTATE_CASTSELF;
				self.spellani_finished = time + 2; // Delay movement so animation can play
				Cast_LightHeal(spellpower);
				self.mana -= 20;
				if (self.mana < 0)
					self.mana = 0;
			}
		}
		if (self.cast_finished_spell == "Light's Grace")
		{
			if (self.mana < LIGHTSGRACE_MANA)
			{
				sprint(self, PRINT_HIGH, "^1Not enough mana!\n");
				self.cast_finished_spell = "";
			}
			else
			{
				self.anistate = ANISTATE_CASTAOE;
				self.spellani_finished = time + 2;
				Cast_LightsGrace();
				self.mana -= LIGHTSGRACE_MANA;
				if (self.mana < 0)
					self.mana = 0;
			}
		}
		if (self.cast_finished_spell == "Levitate")
		{
			// Same re-check: the cast start check was 6 seconds ago
			if (self.mana < 50)
			{
				sprint(self, PRINT_HIGH, "^1Not enough mana!\n");
				self.cast_finished_spell = "";
			}
			else
			{
				self.anistate = ANISTATE_CASTSELF;
				self.spellani_finished = time + 2; // Delay movement so animation can play
				Cast_Levitate();
				self.mana -= 50;
				if (self.mana < 0)
					self.mana = 0;
			}
		}
		if (Aura_Find(self.cast_finished_spell))
		{
			if (self.mana < AURA_MANA) // same re-check
			{
				sprint(self, PRINT_HIGH, "^1Not enough mana!\n");
				self.cast_finished_spell = "";
			}
			else
			{
				self.anistate = ANISTATE_CASTAOE;
				self.spellani_finished = time + 1.5;
				Cast_Aura(Aura_Find(self.cast_finished_spell));
				self.mana -= AURA_MANA;
			}
		}
		if (self.cast_finished_spell == "Fireball")
		{
			// Same re-check: the cast start check was 3 seconds ago
			if (self.mana < FIREBALL_MANA)
			{
				sprint(self, PRINT_HIGH, "^1Not enough mana!\n");
				self.cast_finished_spell = "";
			}
			else
			{
				self.anistate = ANISTATE_CASTTARGET;
				self.spellani_finished = time + 0.5; // Delay movement so animation can play
				Cast_Fireball(spellpower);
				// M-6 (2026-12-08): 2s cooldown after firing, so Fireball cannot be
				// chain-cast every 3s. Enforced at cast start in CSEv_DoAttack_Magic_v.
				self.fireball_cooldown_finished = time + FIREBALL_COOLDOWN;
				self.mana -= FIREBALL_MANA;
				if (self.mana < 0)
					self.mana = 0;
			}
		}
		Player_RemoveCrouch();
		self.cast_finished_spell = ""; // important: always clear this after the spell is fired, or else it'll refire
		self.cast_aim_angles = '0 0 0';
		self.cast_aim_locked = FALSE; // consumed by Cast_Fireball above (or fizzled); never carry into the next cast
	}
};


void(vector ang) CSEv_DoAttack_Magic_v = // CSQC
{
	if (self.classname != "player" || !self.loggedin || self.deadflag == DEAD_DEAD || self.health <= 0)
		return;
	if (Mount_Dismount(self))
		return;
	if (self.spell_equipped == "None")
		return;
	if (self.bonfire)
		return;
	if (self.dodge_finished > time) // no casting mid dodge / step dodge: it overwrote the dodge anistate
		return;
	if (self.cancast_finished > time) // for insta-cast spells
		return;
	if (self.stagger_finished > time)
		return;
	if (self.melee_finished > time)
		return;

	Player_RemoveCrouch();

	// Player cancels spell during charge
	if (self.cast_finished > time)
	{
		self.cast_finished = time;
		self.cast_finished_spell = ""; // important: always clear this after the spell is fired, or else it'll refire
		self.cast_aim_angles = '0 0 0';
		self.cast_aim_locked = FALSE;
		self.anistate = ANISTATE_NONE;

		sprint (self, PRINT_HIGH, "^1Spell cancelled!\n");
		return;
	}

	// calculate base spell power by selected spell
	Spell_SetPower(self); // the level counts
	float spellpower = ceil(random_range(self.spell_power_min, self.spell_power_max));

	if (self.spell_equipped == "Thorn")
	{
		if (self.mana >= 12)
		{
			self.spellani_finished = time + 0.5; // Delay movement so animation can play
			self.anistate = ANISTATE_CASTTARGET;
			Cast_Thorn(spellpower, ang);
			self.cancast_finished = time + 1.0; // balance 2027-01-01: Thorn was double melee DPS (absolutely broken, the one nerf)
			self.mana -= 12;
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else if (self.spell_equipped == "Light Heal")
	{
		if (self.mana >= 20)
		{
			self.cast_finished_spell = self.spell_equipped; // this is cleared once the spell is done casting
			self.cast_finished = time + 3; // casting time	
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else if (self.spell_equipped == "Light's Grace")
	{
		if (self.mana >= LIGHTSGRACE_MANA)
		{
			self.cast_finished_spell = self.spell_equipped;
			self.cast_finished = time + LIGHTSGRACE_CAST_TIME;
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else if (self.spell_equipped == "Levitate")
	{
		if (self.mana >= 50)
		{
			self.cast_finished_spell = self.spell_equipped; // this is cleared once the spell is done casting
			self.cast_finished = time + 6; // casting time	
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else if (self.spell_equipped == "Fireball")
	{
		if (self.fireball_cooldown_finished > time)
			sprint(self, PRINT_HIGH, "^1Fireball is recharging!\n");
		else if (self.mana >= FIREBALL_MANA)
		{
			self.cast_finished_spell = self.spell_equipped; // this is cleared once the spell is done casting
			self.cast_finished = time + FIREBALL_CAST_TIME; // casting time
			self.cast_aim_angles = ang; // lock-on angles, or '0 0 0' unlocked; Cast_Fireball fires from these 3s later
			self.cast_aim_locked = (ang != '0 0 0');
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else if (Aura_Find(self.spell_equipped)) // party auras (sv_auras.qc)
	{
		if (self.mana >= AURA_MANA)
		{
			self.cast_finished_spell = self.spell_equipped;
			self.cast_finished = time + AURA_CAST_TIME;
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else if (self.spell_equipped == TRANSPORT_NAME) // asks where to first, the cast starts with the answer
		Transport_Open();
	else if (self.spell_equipped == AEGIS_NAME) // instant, usable in the middle of a fight
	{
		if (self.mana >= AEGIS_MANA)
		{
			self.spellani_finished = time + 0.5;
			self.anistate = ANISTATE_CASTSELF;
			self.cancast_finished = time + 1.5; // the global cooldown
			self.mana -= AEGIS_MANA;
			Cast_Aegis(ang);
		}
		else
			sprint (self, PRINT_HIGH, "^1Not enough mana!\n");
	}
	else
		print ("Error CSEv_DoAttack_Magic_: Magic spell doesn't exist!\n");
};