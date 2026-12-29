// Herbalism (2026-12-29): picking herbs, brewing and drinking. The tables: sh_herbs.qc. The window: client/cl_herbs.qc.
//
// .ent entities:  misc_herb      level 1..6 (Herb_Name): a herb. Pick it with the use button, no tool.
//                 misc_alchemy   an alchemy table, use it to brew. angles 0 = its front looks along +x

void() herb_respawn =
{
	setmodel(self, self.mdl);
	self.angles_y = random() * 360;
	self.SendFlags |= RN_SEND_INIT;
	ResNode_SetState(self, RN_STANDING);
	self.think = __NULL__;
	self.nextthink = 0;
};

void() herb_hide =
{
	setmodel(self, __NULL__);
	ResNode_SetState(self, RN_HIDDEN);
	self.think = herb_respawn;
	self.nextthink = time + 300 + random() * 300;
};

void(entity herb) Herb_Pick = // self = player
{
	float kind = herb.level;
	float need = Herb_Skill(kind);
	float amount = 1;
	float was = self.skill_herbalism;
	string item = Herb_Name(kind);

	if (herb.rn_state != RN_STANDING)
		return;
	if (Player_IsFishing(self))
		return;
	if (was < need)
	{
		EventLog(self, sprintf("^1%s needs Herbalism %g^7 (you have %.1f)", item, need, was));
		return;
	}
	if (random() < bound(0.15, 0.15 + (was - need) * 0.01, 0.6))
		amount++;
	if (random() < Herb_GatherMul(self, 1.35) - 1)
		amount++;
	if (!AddToInventory(self, item, amount)) // says itself that the bags are full
		return;

	ResNode_SetState(herb, RN_FADING); // at once: nobody else gets this one
	herb.think = herb_hide;
	herb.nextthink = time + 1.8;

	Save_MarkInventory(self);
	sound(self, CHAN_AUTO, "item/get.wav", 1, ATTN_NORM);
	EventLog(self, sprintf("Acquired %g %s\n", amount, item));
	if (was < Herb_SkillCap(kind))
	{
		self.skill_herbalism = min(Herb_SkillCap(kind), was + HERB_GAIN);
		sprint(self, PRINT_HIGH, sprintf("Herbalism increased to %.1f\n", self.skill_herbalism));
	}
	Quest_Event(self, "gather", strtolower(item), 1);
};

void(entity table) Alchemy_Open = // self = player
{
	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag != DEAD_NO || self.menu)
		return;
	if (Player_IsFishing(self))
		return;
	self.herb_table = table;
	self.menu = MENU_ALCHEMY;
	Client_PlaySound(self, "menu/menu_open.wav");
};

void() alchemy_use = // the use trace hit it (Player_Use)
{
	entity table = self;
	self.think = __NULL__;
	self.nextthink = 0;
	self = table.user;
	if (vlen(table.origin - self.origin) <= HERB_TABLE_RANGE)
		Alchemy_Open(table);
	self = table;
};

// The use button found nothing else: a herb or a table within reach that the player faces (herbs aren't solid, no trace hits them)
float() Herb_TryUse =
{
	entity e, best;
	float dist, best_dist, pass;
	vector dir;

	best = world;
	best_dist = USEDISTANCE * 1.13; // the client prompt's range (ResNode_PreDraw, cl_misc.qc)
	makevectors([0, self.angles_y, 0]);
	for (pass = 0; pass < 2; pass++)
	{
		for (e = world; (e = find(e, classname, pass ? "misc_alchemy" : "misc_herb"));)
		{
			if (e.rn_state != RN_STANDING)
				continue;
			dist = vlen(e.origin - self.origin);
			if (dist > best_dist)
				continue;
			dir = e.origin - self.origin;
			dir_z = 0;
			if (vlen(dir) >= 24) // right at your feet counts as in front of you
				if ((normalize(dir) * v_forward) <= CHEST_USE_DOT)
					continue;
			traceline(self.origin + self.view_ofs, e.origin + '0 0 20', TRUE, self);
			if (trace_fraction < 1)
				continue;
			best = e;
			best_dist = dist;
		}
	}
	if (!best)
		return FALSE;
	if (best.classname == "misc_alchemy")
		Alchemy_Open(best);
	else
		Herb_Pick(best);
	return TRUE;
};

void() misc_herb =
{
	if (!(self.level >= 1) || self.level > HERBS || self.level != floor(self.level))
		self.level = 1;
	self.mdl = strcat("models/herb_", strtolower(Herb_Name(self.level)), ".glb");
	PrecacheModelOnce(self.mdl);
	self.netname = Herb_Name(self.level);
	self.worldlight = TRUE;
	self.solid = SOLID_NOT;
	self.takedamage = DAMAGE_NO;
	self.angles_y = random() * 360;
	setmodel(self, self.mdl);
	setsize(self, [-6, -6, 0], [6, 6, 24]);
	self.origin_z += 32;
	if (!droptofloor())
		setorigin(self, self.origin);
	ResNode_Root(3, 4);
	ResNode_Init(self, RN_STANDING); // networked like trees and ore (sv_misc.qc)
};

void() misc_alchemy =
{
	self.mdl = "models/alchemy_table.glb";
	PrecacheModelOnce(self.mdl);
	self.netname = "Alchemy Table";
	self.worldlight = TRUE;
	self.takedamage = DAMAGE_NO;
	self.solid = SOLID_BBOX;
	setmodel(self, self.mdl);
	setsize(self, [-20, -20, 0], [20, 20, 40]);
	self.origin_z += 8;
	if (!droptofloor())
		setorigin(self, self.origin);
	self.th_use = alchemy_use;
	ResNode_Init(self, RN_STANDING);
};

void(float recipe) CSEv_AlchemyBrew_f =
{
	string item, name1, name2;
	float need1, need2, was, fits;

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag != DEAD_NO)
		return;
	if (self.menu != MENU_ALCHEMY || !self.herb_table)
		return;
	if (vlen(self.herb_table.origin - self.origin) > HERB_TABLE_RANGE)
	{
		self.menu = MENU_OFF;
		return;
	}
	if (!(recipe >= 1) || recipe > HERB_POTIONS || recipe != floor(recipe))
		return;
	if (self.herb_brew_finished > time)
		return;

	item = Herb_Table[recipe].item;
	name1 = Herb_Name(Herb_Table[recipe].herb1);
	need1 = Herb_Table[recipe].count1;
	name2 = Herb_Name(Herb_Table[recipe].herb2);
	need2 = Herb_Table[recipe].count2;
	was = self.skill_herbalism;

	// Everything that can refuse comes before anything is taken
	if (was < Herb_Table[recipe].skill)
	{
		sprint(self, PRINT_HIGH, sprintf("%s needs Herbalism %g (you have %.1f).\n", item, Herb_Table[recipe].skill, was));
		return;
	}
	if (GetItemCount(self, name1) < need1 || (need2 > 0 && GetItemCount(self, name2) < need2))
	{
		sprint(self, PRINT_HIGH, "You don't have the herbs for that.\n");
		return;
	}
	if (GetItemCount(self, item) >= HERB_CARRY)
	{
		sprint(self, PRINT_HIGH, sprintf("You can only carry %g %ss.\n", HERB_CARRY, item));
		return;
	}
	fits = (HasItem(self, item) || self.inv_count < MAX_INVENTORY || GetItemCount(self, name1) <= need1);
	if (!fits && need2 > 0)
		fits = (GetItemCount(self, name2) <= need2);
	if (!fits)
	{
		sprint(self, PRINT_HIGH, "Inventory full!\n");
		return;
	}

	self.herb_brew_finished = time + HERB_BREW_TIME;
	RemoveFromInventory(self, name1, need1);
	if (need2 > 0)
		RemoveFromInventory(self, name2, need2);
	AddToInventory(self, item, 1);
	Save_MarkInventory(self);
	sound(self.herb_table, CHAN_BODY, "cooking.wav", 0.8, ATTN_NORM);

	EventLog(self, sprintf("^5Herbalism:^2 %s brewed", item));
	if (was < Herb_Table[recipe].cap)
	{
		self.skill_herbalism = min(Herb_Table[recipe].cap, was + HERB_GAIN);
		sprint(self, PRINT_HIGH, sprintf("Herbalism increased to %.1f\n", self.skill_herbalism));
	}
	Quest_Event(self, "brew", strtolower(item), 1);
};

void(string itemname) Herb_Drink = // Player_UseItem, self = player
{
	float type = Herb_PotionId(itemname);

	if (!type || !HasItem(self, itemname))
		return;
	if (self.dodge_finished > time)
		return;
	if (self.herb_wait > time)
	{
		EventLog(self, sprintf("^1Another herbal potion in %g seconds", ceil(self.herb_wait - time)));
		return;
	}
	if (type == HERB_RUNNER && self.food_buff_finished > time)
	{
		EventLog(self, "^1Your meal restores stamina already. The tea would add nothing.");
		return;
	}
	if (type == HERB_CURE && self.poison_finished <= time && self.onfire_finished <= time)
	{
		EventLog(self, "^1You are neither poisoned nor burning.");
		return;
	}

	self.herb_wait = time + HERB_WAIT;
	if (type == HERB_CURE) // at once, leaves the potion at work alone
	{
		self.poison_finished = 0;
		self.onfire_finished = 0;
		self.poison_immune = max(self.poison_immune, time + HERB_IMMUNE_TIME);
		EventLog(self, sprintf("^5%s:^2 poison and fire are gone, no new poison for %g seconds", itemname, HERB_IMMUNE_TIME));
	}
	else
	{
		self.herb_type = type;
		self.herb_finished = time + Herb_Table[type].duration;
		self.herb_tick = time;
		EventLog(self, sprintf("^5%s:^2 %s, %s", itemname, Herb_Table[type].does, Herb_TimeText(Herb_Table[type].duration)));
	}
	pointparticles((type == HERB_CLEARMIND) ? PART_MANAPOTION : PART_HEALTHPOTION, self.origin);
	Client_PlaySound(self, "drink.wav");
	RemoveFromInventory(self, itemname, 1);
	Save_MarkInventory(self);
};

void() Herb_Think = // PlayerPostThink, a living player
{
	float heal, sap;

	if (!self.herb_type)
		return;
	if (self.herb_finished <= time)
	{
		if (Herb_Table[self.herb_type].duration > 60)
			EventLog(self, sprintf("%s wears off", Herb_Table[self.herb_type].item));
		self.herb_type = 0;
		self.herb_finished = 0;
		return;
	}
	if (self.herb_tick > time)
		return;

	heal = sap = 0;
	if (self.herb_type == HERB_DRAUGHT)
		heal = 0.12;
	else if (self.herb_type == HERB_CLEARMIND)
		sap = 0.30;
	else if (self.herb_type == HERB_RESTORATIVE)
		heal = 0.25;
	else if (self.herb_type == HERB_ELIXIR)
		heal = sap = 0.25;

	self.herb_tick = max(self.herb_tick + 1, time + 0.5); // once a second, evenly
	if (heal > 0 && self.health < self.max_health)
		self.health = min(self.max_health, self.health + self.max_health * heal / Herb_Table[self.herb_type].duration);
	if (sap > 0 && self.mana < self.max_mana)
		self.mana = min(self.max_mana, self.mana + self.max_mana * sap / Herb_Table[self.herb_type].duration);
};
