//
// Magic system handlers
//

void() Player_RemoveCrouch;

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

	self.spell_equipped = requested; // update selected spell

	if (requested == "Thorn")
	{
		self.spell_power_min = 7;
		self.spell_power_max = 14;
	}
	else if (requested == "Light Heal")
	{
		self.spell_power_min = 25;
		self.spell_power_max = 50;
	}
	else if (requested == "Levitate" || requested == "None")
	{
		self.spell_power_min = 0;
		self.spell_power_max = 0;
	}

	Client_PlaySound(self, "equipspell.wav"); // sound
	sprint(self, PRINT_HIGH, strcat("Magic spell: ", requested, " memorized\n"));
};

//
// Magic Spells
//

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
	else
		makevectors (self.angles);
		

	sound (self, CHAN_WEAPON, "magic/thorn_cast.wav", 1, ATTN_NORM);

	vector source = self.origin + v_up * 32;

	damage = damage + (self.skill_offensivemagic * 0.1); // initial damage
	traceline (source, source + v_forward * spell_length, MOVE_TRIGGERS, self);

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
			if (self.pvp != 1 || trace_ent.pvp != 1)
				return;
			else
			{
				self.incombat = trace_ent.incombat = TRUE; // Turn off health regen, flag players for incombat
				self.incombat_finished = trace_ent.incombat_finished = time + 30; // keep players locked in combat
			}
		}

		if (trace_ent.parry_finished < time)
			parry = FALSE;
		else
			parry = TRUE;

		if (!parry)
		{
			// armor calculations, armor doesn't help as much compared to melee
			if (trace_ent.armorvalue / 3 > damage)
				damage = 1;
			else
				damage = damage - (trace_ent.armorvalue / 3);
			// spell resist calculations
			damage -= (trace_ent.skill_spellresist * 0.1);
			// blocking calculations
			if (check_block(self, trace_ent) && trace_ent.blocking)
				damage = damage - (trace_ent.blockvalue / 3);

			// blood logic + effects
			vector mid = trace_ent.origin;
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
			string eventlog_print = (strcat("^2Successful parry!"));
			EventLog(trace_ent, eventlog_print);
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
	amount = amount + (self.skill_defensivemagic * 0.1);
	amount = ceil(amount);
	self.health += amount;
	if (self.health > self.max_health)
		self.health = self.max_health;

	string eventlog_print = (strcat("^6Light Heal: ^2+", ftos(amount), "hp\n"));
	EventLog(self, eventlog_print);
	sound (self, CHAN_AUTO, "magic/lightheal.wav", 1, ATTN_NORM);

	pointparticles(PART_MAGIC_LIGHTHEAL, self.origin);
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

.float casting_loop;
void() Player_CastMagic = // called from player postthink
{
	float spellpower = ceil(random_range(self.spell_power_min, self.spell_power_max));

	// Charging sound
	if (self.cast_finished > time)
	{
		self.anistate = ANISTATE_CASTING;
		// The casting orb is drawn client-side (Player_CastingFX in cl_player.qc): it used to be a
		// pointparticles broadcast to every client on every frame of the cast.
		if (self.casting_loop < time)
		{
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
			return;
		}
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
		Player_RemoveCrouch();
		self.cast_finished_spell = ""; // important: always clear this after the spell is fired, or else it'll refire
	}
};


void(vector ang) CSEv_DoAttack_Magic_v = // CSQC
{
	if (self.classname != "player" || !self.loggedin || self.deadflag == DEAD_DEAD || self.health <= 0)
		return;
	if (self.spell_equipped == "None")
		return;
	if (self.bonfire)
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
		self.anistate = ANISTATE_NONE;

		sprint (self, PRINT_HIGH, "^1Spell cancelled!\n");
		return;
	}

	// calculate base spell power by selected spell
	float spellpower = ceil(random_range(self.spell_power_min, self.spell_power_max));

	if (self.spell_equipped == "Thorn")
	{
		if (self.mana >= 8)
		{
			self.spellani_finished = time + 0.5; // Delay movement so animation can play
			self.anistate = ANISTATE_CASTTARGET;
			Cast_Thorn(spellpower, ang);
			self.cancast_finished = time + 0.5;
			self.mana -= 8;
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
	else
		print ("Error CSEv_DoAttack_Magic_: Magic spell doesn't exist!\n");
};