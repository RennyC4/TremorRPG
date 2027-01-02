//
// Items and all their different uses
//

void(entity player, string itemname, float count) RemoveFromInventory;

//
// Helper(s)
//

string(string line) Item_Value =
{
    float p;

    p = strstrofs(line, "=", 0);

    if (p == -1)
        return "";

    return substring(line, p + 1, strlen(line));
};

string(string line) Item_Key =
{
    float p;

    p = strstrofs(line, "=", 0);

    if (p == -1)
        return "";

    return strtolower(substring(line, 0, p));
};

//
//
//

// Put the item a slot held back in the inventory when something else is equipped over it.
// TRUE when there's nothing to put back (an empty slot's placeholder name) or it fit, FALSE when the inventory is full.
// This has to be its own check, not "self.helmetname != "None" && !AddToInventory(...)": && doesn't short-circuit
// in this project (fteqcc.ini "flag lo false"), so AddToInventory ran even for an empty slot and put a "None"
// (or "Plain Clothes", or an extra arrow) in the inventory.
float(string olditem, string placeholder) Equip_ReturnOld =
{
	if (olditem == "" || olditem == placeholder)
		return TRUE;
	return AddToInventory(self, olditem, 1);
};

// TRUE while a fishing cast is in progress (line out, waiting for a bite). Same timers the movement / attack
// locks use (sv_player.qc); Fishing_ForceOff (sv_job_fishing.qc) clears both when the cast ends or is cancelled.
float(entity p) Player_IsFishing =
{
	return (p.fishcast_finished > time || p.fishing_finished > time);
};

// TRUE while the player's own attack animation is playing: melee, archery, shield bash, air melee
// and the step counter all run off melee_finished (CSEv_User_StartAttack_, sv_player.qc) and the
// matching ANISTATE_* (Anistate_Handler). The other users of melee_finished (respawn lock, dodge)
// play no attack clip, so the state separates them.
float(entity p) Player_AttackAnimActive =
{
	if (p.melee_finished < time)
		return FALSE;

	if (p.anistate == ANISTATE_PUNCH)
		return TRUE;
	if (p.anistate == ANISTATE_SLASH)
		return TRUE;
	if (p.anistate == ANISTATE_STAB)
		return TRUE;
	if (p.anistate == ANISTATE_SMASH)
		return TRUE;
	if (p.anistate == ANISTATE_ARCHERY)
		return TRUE;
	if (p.anistate == ANISTATE_AIRMELEE)
		return TRUE;
	if (p.anistate == ANISTATE_STEPCOUNTER)
		return TRUE;
	if (p.anistate == ANISTATE_BASH)
		return TRUE;
	return FALSE;
};

// No main hand / off hand changes while fishing (2026-12-08): swapping the rod mid-cast left the cast running
// with another weapon in hand. Also no changes during an attack: the swing / shot would carry on with the
// new weapon's stats and the hand would change mid-clip (2026-12-14). Prints the reason and returns TRUE
// when the change must be refused.
float() Player_WeaponChangeBlocked =
{
	if (Player_IsFishing(self))
	{
		sprint(self, PRINT_HIGH, "You can't change weapons while fishing\n");
		return TRUE;
	}
	if (Player_AttackAnimActive(self))
	{
		sprint(self, PRINT_HIGH, "You can't change weapons in the middle of an attack\n");
		return TRUE;
	}
	return FALSE;
};

// TRUE when gear must not change hands right now: dead, staggered, or
// mid-cast. Applies to every slot, not just weapons (armor/ring swaps
// mid-cast/stagger were instant). Prints the reason.
float() Player_EquipChangeBlocked =
{
	if (self.health <= 0 || self.deadflag != DEAD_NO)
		return TRUE;
	if (self.stagger_finished > time)
	{
		sprint(self, PRINT_HIGH, "You can't change gear while staggered\n");
		return TRUE;
	}
	if (self.spellani_finished > time)
	{
		sprint(self, PRINT_HIGH, "You can't change gear while casting\n");
		return TRUE;
	}
	return FALSE;
};

void(string itemname, float id) Player_EquipItem =
{
	if (Player_EquipChangeBlocked())
		return;
	string fix_itemname = string_tolower(string_remove_spaces(itemname));
	string readfile = strcat("itm/", fix_itemname, ".txt");

	// main hand (0) and off hand (2) are locked while fishing, mid-attack, or on the shared
	// weapon switch cooldown. Nested ifs: && doesn't short-circuit here.
	if (id == 0 || id == 2)
	{
		if (self.weapon_switch_finished > time)
			return;
		if (Player_WeaponChangeBlocked())
			return;
	}

	// Stats come from the item cache (sv_itemcache.qc): the item file is parsed once
	// per server run, instead of on every equip.
	float cache = ItemCache_Index(itemname);
	if (cache < 0)
	{
		print("Player_EquipItem: ", readfile, " not found\n");
		return;
	}

	// Defense in depth: Player_EquipItem trusts its caller (CSEv_UseItem_s gates
	// on HasItem), but RemoveFromInventory silently no-ops when the item is absent,
	// so a future caller could equip from thin air. Refuse here if not owned.
	if (!HasItem(self, itemname))
	{
		sprint(self, PRINT_HIGH, "You don't have that item\n");
		return;
	}

	// --- MAIN HAND EQUIP ---
	if (id == 0)
	{
		string main_hand_e = itemcache_name[cache];
		float attack_type_e = itemcache_attack_type[cache];
		float attack_power_min_e = itemcache_attack_min[cache];
		float attack_power_max_e = itemcache_attack_max[cache];
		float attack_speed_e = itemcache_attack_speed[cache];
		float attack_stamina_e = itemcache_attack_stamina[cache];
		float attack_length_e = itemcache_attack_length[cache];
		float required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		// Two-handed: whatever is in the other hand goes back to the bags first
		if (Is_Maul(itemname))
		{
			if (self.off_hand != "Empty" && self.off_hand != "")
			{
				if (!Equip_ReturnOld(self.off_hand, "Empty")) // says "Inventory full!" itself
					return;
				sprint(self, PRINT_HIGH, sprintf("A maul takes both hands: %s put away\n", self.off_hand));
				self.off_hand = "Empty";
				self.blockvalue = 0;
				self.projectile_power_min = 0;
				self.projectile_power_max = 0;
			}
		}

		string lname = string_tolower(itemname);
		string lname2 = string_tolower(self.main_hand);

		// Remove the incoming item first so its slot can hold the old weapon.
		if (strstrofs(lname, "arrow", 0) == -1)
		{
			RemoveFromInventory(self, itemname, 1);
			if (strstrofs(lname2, "arrow", 0) == -1) // equipped arrows aren't put back (nested: && doesn't short-circuit)
			{
				if (!Equip_ReturnOld(self.main_hand, "Unarmed"))
				{
					AddToInventory(self, itemname, 1);
					return;
				}
			}
		}
		else if (strstrofs(lname2, "arrow", 0) == -1)
		{
			if (!Equip_ReturnOld(self.main_hand, "Unarmed"))
			{
				return;
			}
		}

		// Equip new weapon
		self.main_hand = main_hand_e;
		self.attack_type = attack_type_e;
		self.attack_power_min = attack_power_min_e;
		self.attack_power_max = attack_power_max_e;
		self.attack_speed = (attack_type_e == 4) ? 1.6 : attack_speed_e; // bow interval (balance 2026-12-22, was 2)
		self.attack_stamina = attack_stamina_e;
		self.attack_length = attack_length_e;

	}

	// --- ARMOR EQUIP ---
	else if (id == 1)
	{
		string armorname_e = itemcache_name[cache];
		float armorvalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.armorname, "Plain Clothes"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.armorname = armorname_e;
		self.armorvalue = armorvalue_e;
	}

	// --- OFF-HAND EQUIP ---
	else if (id == 2)
	{
		string off_hand_e = itemcache_name[cache];
		float blockvalue_e = itemcache_block[cache];
		// bow power: read into locals and applied only once the equip succeeds (2026-12-08). It used to be written
		// straight to the player while reading, so a refused bow (level too low, no room for the old item) still
		// changed it. Items without these keys (bucklers) now set 0, the same as unequipping the off hand.
		float proj_min_e = itemcache_proj_min[cache];
		float proj_max_e = itemcache_proj_max[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		if (Is_Maul(self.main_hand)) // both hands are on it: the maul goes back to the bags
		{
			Player_UnequipMainhand(TRUE);
			if (Is_Maul(self.main_hand))
				return; // no room for it
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.off_hand, "Empty"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.off_hand = off_hand_e;
		self.blockvalue = blockvalue_e;
		self.projectile_power_min = proj_min_e;
		self.projectile_power_max = proj_max_e;
	}

	// --- HELMET EQUIP ---
	else if (id == 3)
	{
		string helmetname_e = itemcache_name[cache];
		float helmetvalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.helmetname, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.helmetname = helmetname_e;
		self.helmetvalue = helmetvalue_e;
	}

	// --- GREAVES EQUIP --- (2026-12-07)
	else if (id == EQUIP_GREAVES)
	{
		string greavesname_e = itemcache_name[cache];
		float greavesvalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.greavesname, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.greavesname = greavesname_e;
		self.greavesvalue = greavesvalue_e;
	}

	// --- CAPE EQUIP --- (2026-12-07)
	else if (id == EQUIP_CAPE)
	{
		string capename_e = itemcache_name[cache];
		float capevalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.capename, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.capename = capename_e;
		self.capevalue = capevalue_e;
	}

	// --- BOOTS EQUIP --- (2026-12-07)
	else if (id == EQUIP_BOOTS)
	{
		string bootsname_e = itemcache_name[cache];
		float bootsvalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.bootsname, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.bootsname = bootsname_e;
		self.bootsvalue = bootsvalue_e;
	}

	// --- SHOULDERS EQUIP --- (2026-12-07)
	else if (id == EQUIP_SHOULDERS)
	{
		string shouldersname_e = itemcache_name[cache];
		float shouldersvalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.shouldersname, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.shouldersname = shouldersname_e;
		self.shouldersvalue = shouldersvalue_e;
	}

	// --- GLOVES EQUIP --- (2026-12-07)
	else if (id == EQUIP_GLOVES)
	{
		string glovesname_e = itemcache_name[cache];
		float glovesvalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.glovesname, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.glovesname = glovesname_e;
		self.glovesvalue = glovesvalue_e;
	}

	// --- RING 1 EQUIP --- (2026-12-08)
	else if (id == EQUIP_RING1)
	{
		string ring1name_e = itemcache_name[cache];
		float ring1value_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.ring1name, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.ring1name = ring1name_e;
		self.ring1value = ring1value_e;
	}

	// --- RING 2 EQUIP --- (2026-12-08)
	else if (id == EQUIP_RING2)
	{
		string ring2name_e = itemcache_name[cache];
		float ring2value_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.ring2name, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.ring2name = ring2name_e;
		self.ring2value = ring2value_e;
	}

	// --- NECKLACE EQUIP --- (2026-12-08)
	else if (id == EQUIP_NECKLACE)
	{
		string necklacename_e = itemcache_name[cache];
		float necklacevalue_e = itemcache_armor[cache];
		required_level = itemcache_required_level[cache];

		if (self.level < required_level)
		{
			sprint(self, PRINT_HIGH, "Level requirement has not been met\n");
			return;
		}

		RemoveFromInventory(self, itemname, 1);
		if (!Equip_ReturnOld(self.necklacename, "None"))
		{
			AddToInventory(self, itemname, 1);
			return;
		}
		self.necklacename = necklacename_e;
		self.necklacevalue = necklacevalue_e;
	}

	// A successful main hand or off hand change starts the shared switch cooldown (sv_items.qc)
	if (id == 0 || id == 2)
		self.weapon_switch_finished = time + WEAPON_SWITCH_COOLDOWN;

	// --- Equip sound and message ---
	Client_PlaySound(self, "item/equip.wav"); // play sound
	sprint(self, PRINT_HIGH, strcat(itemname, " equipped\n"));
};

// Eat a cooked food (self = the player, already checked alive and logged in by CSEv_UseItem_s).
// One food buff at a time: a stronger food replaces a weaker one, the same food restarts its timer,
// and a weaker food is refused (not used up) while a stronger buff is still running.
//
// The bar (2026-12-28): Rosie in Elderfen's hall sells it. A drink warms you up (stamina back, a little health over time isn't worth a rule);
// the third within a few minutes goes to the head: the view sways for a while (tremor_drunk, client/cl_maul.qc).
// Berserk (2027-01-01): a drink also gives the Berserk buff of its tier (enums.qc table).
//
float(string itemname) Drink_Strength =
{
	if (itemname == "Ale") return 1;
	if (itemname == "Honey Mead") return 1.5;
	if (itemname == "Elder Wine") return 2;
	if (itemname == "Dragon Spirit") return 3.5;
	return 0;
};
.float drink_level; // sinks by one a minute
.float drink_time;
void(string itemname) Drink_Have =
{
	float s = Drink_Strength(itemname);
	entity e;
	if (!s || !HasItem(self, itemname))
		return;
	// No drinking on the War Games field (cook pass B, flagged 2027-01-01):
	// Berserk is an open-world/PvP buff, not a battle consumable. The drink
	// is not consumed. A Berserk already running when the battle starts is
	// left alone (flagged design call in the pass report).
	if (self.wg_in)
	{
		EventLog(self, "^1No drinking on the War Games field.\n");
		return;
	}
	self.drink_level = max(0, self.drink_level - (time - self.drink_time) / 60) + s;
	self.drink_time = time;
	self.stamina = min(100, self.stamina + 20 + 10 * s);
	// Berserk: stronger replaces, same refreshes, weaker leaves a stronger one running.
	float btier = Berserk_TierOf(itemname);
	if (btier > 0)
	{
		if (self.berserk_finished <= time || btier >= self.berserk_tier)
		{
			self.berserk_tier = btier;
			self.berserk_finished = time + Berserk_Duration(btier);
			EventLog(self, sprintf("^1Berserk:^7 +%g%% melee and ranged damage, +%g%% health regen, -%g%% mana regen (%g min)", Berserk_DamagePct(btier), Berserk_HealthRegenPct(btier), Berserk_ManaRegenPct(btier), Berserk_Duration(btier) / 60));
		}
		else
			EventLog(self, "^1Berserk:^7 a stronger Berserk is already at work");
	}
	Client_PlaySound(self, "drink.wav");
	RemoveFromInventory(self, itemname, 1);
	if (self.drink_level < 3)
		EventLog(self, sprintf("^5%s:^7 that warms you up", itemname));
	else
	{
		EventLog(self, (self.drink_level < 7) ? "^5The floor isn't quite where it was." : "^5You love everybody in this room.");
		stuffcmd(self, sprintf("set tremor_drunk %g\n", min(120, self.drink_level * 9)));
		if (self.drink_level >= 7 && random() < 0.5)
			for (e = world; (e = find(e, classname, "player")); )
			{
				if (e.loggedin && vlen(e.origin - self.origin) < 900)
					Social_Notify(e, strcat("^xF84", self.loginname, " hiccups."));
			}
	}
};

//
// Emote clips and /sit (2026-12-29): the body does it until the clip is over (/dance and /sit: until you've had enough), or until you move, fight,
// jump, block or anything else wants the body. Only standing still and out of combat; the text goes out in any case (CSEv_SocialEmote_f)
//
.float emoting;       // the ANISTATE_ it plays, 0 = none
.float emote_finished; // 0 = no end
void(float id) Emote_Start =
{
	if (self.anistate && self.anistate == self.emoting)
		self.anistate = 0; // the next one takes over
	if (!(self.flags & FL_ONGROUND) || self.incombat || self.anistate || self.bonfire || self.crouch || self.blocking || self.waterlevel > 1)
		return;
	if (vlen(self.velocity) > 30)
		return;
	self.emoting = (id == 12) ? ANISTATE_SIT : ANISTATE_EMOTE + id;
	self.emote_finished = (id == 12 || !Emote_Time(id)) ? 0 : time + Emote_Time(id);
};
void() Sit_Think = // after everything else of the player's frame (PlayerPostThink)
{
	if (!self.emoting)
		return;
	if (self.deadflag != DEAD_NO || self.incombat || self.bonfire || self.crouch || self.blocking || !(self.flags & FL_ONGROUND) || vlen(self.velocity) > 30 || (self.emote_finished && self.emote_finished < time) || (self.anistate && self.anistate != self.emoting))
	{
		if (self.anistate == self.emoting && !self.bonfire)
			self.anistate = 0;
		self.emoting = 0;
		return;
	}
	self.anistate = self.emoting;
};

void(string itemname, float ftype) Food_Eat =
{
	float bonus = Food_Bonus(ftype);
	if (bonus <= 0 || !HasItem(self, itemname))
		return;

	if (self.food_buff_finished > time && self.food_damage_bonus > bonus)
	{
		sprint(self, PRINT_HIGH, "A stronger food effect is already active.\n");
		EventLog(self, "^5Food:^1 a stronger food effect is already active");
		return;
	}

	self.food_buff_type = ftype;
	self.food_damage_bonus = bonus;
	self.food_buff_finished = time + Food_Duration(ftype);
	FoodBuff_Send(self);
	Client_PlaySound(self, "eat.wav");
	EventLog(self, sprintf("^5%s:^2 +%g%% damage for %g min", itemname, bonus, Food_Duration(ftype) / 60));
	Vamp_Eat(self, VAMP_FOOD);
	RemoveFromInventory(self, itemname, 1);
};

void(float id, string itemname) Player_UseItem =
{
	// Fish/food: shared 1s cooldown, no eating while fishing or casting.
	// (Small Fish was instant unthrottled +5HP/+5stam, macro-eatable.)
	if (id >= 4) // every fish and dish (7-9 were missing here: trout, pike and bass dishes skipped these checks)
	{
		if (self.consumable_finished > time)
			return;
		if (Player_IsFishing(self))
		{
			sprint(self, PRINT_HIGH, "You can't do that while fishing\n");
			return;
		}
		if (self.anistate == ANISTATE_CASTING || self.anistate == ANISTATE_CASTAOE || self.anistate == ANISTATE_CASTTARGET || self.anistate == ANISTATE_CASTSELF)
		{
			sprint(self, PRINT_HIGH, "You can't do that while casting\n");
			return;
		}
		self.consumable_finished = time + 1;
	}
	// Potions are not consumed while a fishing cast is out (line in the water or waiting for a bite):
	// the rod is in hand and the cast is committed, like the other fishing locks (sv_player.qc).
	// Hotbar and inventory "Use" both end up here, so they are blocked in one place.
	if (id == 0 || id == 2)
	{
		if (self.dodge_finished > time) // no drinking mid dodge (CSEv_UseItem_s refuses with a message)
			return;
		if (Player_IsFishing(self))
		{
			sprint(self, PRINT_HIGH, "You can't use potions while fishing\n");
			return;
		}
	}

	if (id == 0) // health potion
	{
		if (HasItem(self, "Health Potion"))
		{
			self.velocity_x = self.velocity_y = 0;
			Player_RemoveCrouch(); // remove crouch
			self.alpha = 1;

			self.healthpot_heal_rate = self.max_health * 0.01; // heal 1% of max health
			self.healthpot_heal_remaining += ceil(self.max_health * Potion_HealthPart(self.potion_shards)); // 25% per health potion, more with Essence Shards
			self.potion_use_finished = time + 3; // slow player movement
			if (self.healthpot_finished < time)
				self.healthpot_finished = time + 3; // delay before first tick (drink time)
			// Buff icon end: drink delay + 0.25s ticks of 2.5% max health until the pool runs out
			self.healthpot_buff_finished = max(self.healthpot_finished, time) + ceil(self.healthpot_heal_remaining / (self.healthpot_heal_rate * 2.5)) * 0.25;

			self.anistate = ANISTATE_DRINK;
			pointparticles(PART_HEALTHPOTION, self.origin);

			Client_PlaySound(self, "drink.wav"); // sound
			sprint(self, PRINT_HIGH, strcat(itemname, " used\n"));

			string eventlog_print = (strcat(itemname, " used\n"));
			EventLog(self, eventlog_print);

			RemoveFromInventory(self, itemname, 1);
		}
		else
			sprint(self, PRINT_HIGH, "You do not posses ", strcat(itemname, " \n"));
	}
	else if (id == 1) // lantern
	{
		// Same threshold as the auto-extinguish in WaterUpdate (sv_player.qc): waist deep (waterlevel 2).
		// Wading with only the feet wet (waterlevel 1) no longer blocks it.
		if (self.waterlevel < 2)
		{
			if (!self.bonfire)
			{
				self.lantern_toggle_finished = time + 1;
				if (!self.lantern)
				{
					sound(self, CHAN_AUTO, "lantern.wav", 0.5, ATTN_NORM);
					sprint(self, PRINT_HIGH, strcat(itemname, " is lit\n"));
					self.effects |= EF_BRIGHTLIGHT;
					self.lantern = TRUE;
				}
				else
				{
					sound(self, CHAN_AUTO, "lantern.wav", 0.25, ATTN_NORM);
					sprint(self, PRINT_HIGH, strcat(itemname, " is unlit\n"));
					self.effects &= ~EF_BRIGHTLIGHT;
					self.lantern = FALSE;
				}
			}
		}
		else
			sprint(self, PRINT_HIGH, strcat(itemname, " cannot be lit underwater\n"));
	}
	else if (id == 2) // mana potion
	{
		if (HasItem(self, "Mana Potion"))
		{
			self.velocity_x = self.velocity_y = 0;
			Player_RemoveCrouch(); // remove crouch
			self.alpha = 1;

			self.manapot_heal_rate = self.max_mana * 0.01; // heal 1% of max mana
			self.manapot_heal_remaining += ceil(self.max_mana * Potion_ManaPart(self.potion_shards)); // 50% per mana potion, more with Essence Shards
			self.potion_use_finished = time + 3; // slow player movement
			if (self.manapot_finished < time)
				self.manapot_finished = time + 3; // delay before first tick (drink time)
			// Buff icon end: drink delay + 0.25s ticks of 2.5% max mana until the pool runs out
			self.manapot_buff_finished = max(self.manapot_finished, time) + ceil(self.manapot_heal_remaining / (self.manapot_heal_rate * 2.5)) * 0.25;

			self.anistate = ANISTATE_DRINK;
			pointparticles(PART_MANAPOTION, self.origin);

			Client_PlaySound(self, "drink.wav"); // sound
			sprint(self, PRINT_HIGH, strcat(itemname, " used\n"));

			eventlog_print = (strcat(itemname, " used\n"));
			EventLog(self, eventlog_print);

			RemoveFromInventory(self, itemname, 1);	
		}
		else
			sprint(self, PRINT_HIGH, "You do not posses ", strcat(itemname, " \n"));
	}
	else if (id == 3) // Add magic spell to magic screen
	{
		// LearnSpell returns void, so detect a successful learn from the
		// spell count: it only increases when a new spell is actually
		// learned. A duplicate ("is already known!") or a full spell list
		// leaves it unchanged, and the scroll must not be consumed then.
		float spells_before = self.spell_count;
		LearnSpell(itemname);
		if (self.spell_count > spells_before)
			RemoveFromInventory(self, itemname, 1);
	}
	else if (id == 4) // Fish - consumable, heal by tier
	{
		float fish_heal = 5;
		if (itemname == "River Trout") fish_heal = 15;
		if (itemname == "Mire Pike") fish_heal = 30;
		if (itemname == "Sunken Bass") fish_heal = 60;
		self.health += fish_heal;
		self.stamina += fish_heal;

		if (self.health > self.max_health) // cap
			self.health = self.max_health;
		if (self.stamina >= 100) // cap
			self.stamina = 100;

		Client_PlaySound(self, "eat.wav"); // sound
		eventlog_print = sprintf("^5%s:^2 +%g HP +%g Stam", itemname, fish_heal, fish_heal);
		EventLog(self, eventlog_print);

		RemoveFromInventory(self, itemname, 1);
	}
	else if (id == 5) // Grilled Fish: temporary damage buff
		Food_Eat(itemname, FOOD_GRILLED_FISH);
	else if (id == 6) // Fish Stew: stronger temporary damage buff
		Food_Eat(itemname, FOOD_FISH_STEW);
	else if (id == 7)
		Food_Eat(itemname, FOOD_GRILLED_TROUT);
	else if (id == 8)
		Food_Eat(itemname, FOOD_PIKE_STEW);
	else if (id == 9)
		Food_Eat(itemname, FOOD_BASS_FEAST);
	else if (id == 10)
		Food_Eat(itemname, FOOD_SKYHALL);
	else if (id == 11) // Anti-Venom: at once, no standing still like the other potions
	{
		if (!HasItem(self, itemname))
			return;
		pointparticles(PART_HEALTHPOTION, self.origin);
		Client_PlaySound(self, "drink.wav");
		EventLog(self, sprintf("^5%s:^2 %s for %g seconds", itemname, (self.poison_finished > time) ? "poison cured, and immune to it" : "immune to poison", ANTIVENOM_TIME));
		self.poison_finished = 0;
		self.poison_immune = time + ANTIVENOM_TIME;
		RemoveFromInventory(self, itemname, 1);
	}
	else if (id == 16) // herbal potions (sv_job_herbs.qc)
		Herb_Drink(itemname);
	else if (id == 15)
		Drink_Have(itemname);
	else if (id >= 12 && id <= 14) // Garlic Tonic, Holy Water, Vial of Blood (sv_vampire.qc)
		Vamp_UseItem(id);
	else
		print("Player_UseItem: Item use ID not found\n");
};

// ignore_switch_cooldown is TRUE only for server-side cleanup (last arrow fired / sold), which must
// still unequip even if the player just swapped weapons.
void(float ignore_switch_cooldown) Player_UnequipMainhand =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (!ignore_switch_cooldown)
	{
		if (self.weapon_switch_finished > time)
			return;
	}
    if (self.main_hand == "Unarmed")
    {
        sprint(self, PRINT_HIGH, "Main hand is already unequipped\n");
        return;
    }

    if (!ignore_switch_cooldown) // nested: && doesn't short-circuit, cleanup must stay silent
    {
        if (Player_EquipChangeBlocked())
            return;
    }
    if (Player_WeaponChangeBlocked()) // not while fishing
        return;

    string lname = string_tolower(self.main_hand); // case-insensitive check

    // strstrofs() returns -1 if not found, so we check for != -1 directly
	if (strstrofs(lname, "arrow", 0) == -1)
	{
		// Inventory full: keep it equipped rather than lose it
		if (!AddToInventory(self, self.main_hand, 1)) // Only re-add to inventory if it's NOT an arrow-type item
			return;
	}

    // Reset combat stats to unarmed
    self.attack_power_min = 1;
    self.attack_power_max = 1;

    // Unarmed speed scales with skill
    self.attack_speed = 3 - (self.skill_unarmed * 0.0145);
    if (self.attack_speed < 0.1)
        self.attack_speed = 0.1; // lower bound

    self.attack_stamina = 5;
    self.attack_type = 0;   // unarmed
    self.attack_length = 32;
    self.main_hand = "Unarmed";
    if (!ignore_switch_cooldown)
        self.weapon_switch_finished = time + WEAPON_SWITCH_COOLDOWN;

    Client_PlaySound(self, "item/equip.wav"); // play sound
    sprint(self, PRINT_HIGH, "Main hand unequipped\n");
};

void() CSEv_User_UnequipMainhand_ =
{
    Player_UnequipMainhand(FALSE);
};

// Tool broke mid-swing (hatchet / mining pick): destroy the equipped tool outright.
// The normal unequip above is refused mid-attack by Player_WeaponChangeBlocked, and
// breakage happens during the swing, so routing through it left the broken tool
// equipped and gathering forever. This bypasses the guard, does not return the
// tool to inventory, and clears the attack state so a replacement can be equipped
// immediately. Caller prints the "broke" message and zeroes durability.
void() Player_BreakMainhand =
{
    self.attack_power_min = 1;
    self.attack_power_max = 1;
    self.attack_speed = 3 - (self.skill_unarmed * 0.0145);
    if (self.attack_speed < 0.1)
        self.attack_speed = 0.1;
    self.attack_stamina = 5;
    self.attack_type = 0;
    self.attack_length = 32;
    self.main_hand = "Unarmed";
    self.melee_finished = time;
    self.lockview_finished = time;
    self.anistate = ANISTATE_NONE;
};

void() CSEv_User_UnequipOffhand_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.weapon_switch_finished > time)
		return;
	if (self.off_hand == "Empty")
	{
		sprint(self, PRINT_HIGH, "Off hand is unequipped already\n");
		return;
	}

	if (Player_WeaponChangeBlocked()) // not while fishing
		return;

	// Inventory full: keep it on rather than lose it
	if (!AddToInventory(self, self.off_hand, 1)) // add old item back to inventory
		return;

	self.off_hand = "Empty";
	self.weapon_switch_finished = time + WEAPON_SWITCH_COOLDOWN;
	self.blockvalue = 0;
	self.projectile_power_min = 0;
	self.projectile_power_max = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, strcat("Off hand unequipped\n"));
};

void() CSEv_User_UnequipArmor_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.armorname == "Plain Clothes")
	{
		sprint(self, PRINT_HIGH, "Armor is unequipped already\n");
		return;
	}

	if (self.armorname != "Plain Clothes") // do not add starter item
	{
		// Inventory full: keep it on rather than lose it
		if (!AddToInventory(self, self.armorname, 1)) // add old item back to inventory
			return;
	}

	self.armorname = "Plain Clothes";
	self.armorvalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, strcat("Armor unequipped\n"));
};

void() CSEv_User_UnequipHelmet_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.helmetname == "None")
	{
		sprint(self, PRINT_HIGH, "Helmet is unequipped already\n");
		return;
	}

	if (self.helmetname != "None") // do not put "none" in users inventory
	{
		// Inventory full: keep it on rather than lose it
		if (!AddToInventory(self, self.helmetname, 1)) // add old item back to inventory
			return;
	}

	self.helmetname = "None";
	self.helmetvalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, strcat("Helmet unequipped\n"));
};

void() CSEv_User_UnequipGreaves_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.greavesname == "None" || self.greavesname == "")
	{
		sprint(self, PRINT_HIGH, "Greaves are unequipped already\n");
		return;
	}

	// Inventory full: keep them on rather than lose them
	if (!AddToInventory(self, self.greavesname, 1))
		return;

	self.greavesname = "None";
	self.greavesvalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Greaves unequipped\n");
};

void() CSEv_User_UnequipCape_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.capename == "None" || self.capename == "")
	{
		sprint(self, PRINT_HIGH, "No cape to take off\n");
		return;
	}

	// Inventory full: keep it on rather than lose it
	if (!AddToInventory(self, self.capename, 1))
		return;

	self.capename = "None";
	self.capevalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Cape unequipped\n");
};

void() CSEv_User_UnequipBoots_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.bootsname == "None" || self.bootsname == "")
	{
		sprint(self, PRINT_HIGH, "Boots are unequipped already\n");
		return;
	}

	// Inventory full: keep them on rather than lose them
	if (!AddToInventory(self, self.bootsname, 1))
		return;

	self.bootsname = "None";
	self.bootsvalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Boots unequipped\n");
};

void() CSEv_User_UnequipShoulders_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.shouldersname == "None" || self.shouldersname == "")
	{
		sprint(self, PRINT_HIGH, "Shoulders are unequipped already\n");
		return;
	}

	// Inventory full: keep them on rather than lose them
	if (!AddToInventory(self, self.shouldersname, 1))
		return;

	self.shouldersname = "None";
	self.shouldersvalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Shoulders unequipped\n");
};

void() CSEv_User_UnequipGloves_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.glovesname == "None" || self.glovesname == "")
	{
		sprint(self, PRINT_HIGH, "Gloves are unequipped already\n");
		return;
	}

	// Inventory full: keep them on rather than lose them
	if (!AddToInventory(self, self.glovesname, 1))
		return;

	self.glovesname = "None";
	self.glovesvalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Gloves unequipped\n");
};

// Rings and necklace (2026-12-08)
void() CSEv_User_UnequipRing1_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.ring1name == "None" || self.ring1name == "")
	{
		sprint(self, PRINT_HIGH, "Ring 1 is unequipped already\n");
		return;
	}

	// Inventory full: keep it on rather than lose it
	if (!AddToInventory(self, self.ring1name, 1))
		return;

	self.ring1name = "None";
	self.ring1value = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Ring 1 unequipped\n");
};

void() CSEv_User_UnequipRing2_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.ring2name == "None" || self.ring2name == "")
	{
		sprint(self, PRINT_HIGH, "Ring 2 is unequipped already\n");
		return;
	}

	// Inventory full: keep it on rather than lose it
	if (!AddToInventory(self, self.ring2name, 1))
		return;

	self.ring2name = "None";
	self.ring2value = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Ring 2 unequipped\n");
};

void() CSEv_User_UnequipNecklace_ =
{
	if (!self.loggedin) // character select / login screen: no character to unequip from
		return;
	if (Player_EquipChangeBlocked())
		return;
	if (self.necklacename == "None" || self.necklacename == "")
	{
		sprint(self, PRINT_HIGH, "Necklace is unequipped already\n");
		return;
	}

	// Inventory full: keep it on rather than lose it
	if (!AddToInventory(self, self.necklacename, 1))
		return;

	self.necklacename = "None";
	self.necklacevalue = 0;

	Client_PlaySound(self, "item/equip.wav"); // sound
	sprint(self, PRINT_HIGH, "Necklace unequipped\n");
};

// A whip's many small hits all lost the whole armor each time and ended at 1 (2026-12-28). The lash finds the gaps: 30% of the blow always gets through
float(float damage) Whip_Least =
{
	return Is_Whip(self.main_hand) ? damage * 0.3 : 0;
};

// What comes off a target when it is hit: bones, empty armor, stone and spirits have no blood
void(entity targ, vector at, vector vel, float n) Hit_Blood =
{
	string m = targ.model;
	if (strstrofs(m, "skel", 0) >= 0 || strstrofs(m, "living_armor", 0) >= 0 || strstrofs(m, "wraith", 0) >= 0 || strstrofs(m, "_angel", 0) >= 0 || strstrofs(m, "golem", 0) >= 0)
	{
		te_gunshot(at); // dust and chips
		return;
	}
	te_blood(at, vel, n);
};
