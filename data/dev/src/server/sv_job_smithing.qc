// Blacksmithing (2026-12-27): ore + wood -> gear, at a blacksmith (NPC map key "type" "4"). Recipes: sh_smithing.qc.
// The window is client/cl_smithing.qc.

.float smithing_cooldown_finished;

// Standing at a blacksmith, with the given window open
float(entity p, float need_menu) Smith_Access =
{
	if (p.classname != "player" || !p.loggedin || p.health <= 0 || p.deadflag == DEAD_DEAD)
		return FALSE;
	if (p.menu != need_menu)
		return FALSE;
	if (!NPC_PlayerNear(p))
		return FALSE;
	return (p.npc_last_talk.type == 4);
};

void() CSEv_PlayerShowSmithing =
{
	if (!Smith_Access(self, MENU_DIALOGUE))
		return;
	Client_PlaySound(self, "menu/menu_next.wav");
	self.menu = MENU_SMITHING;
};

void(float recipe) CSEv_SmithingCraft_f =
{
	string item, orename, woodname;
	float tier, ore, wood, made, cap, was;

	if (!Smith_Access(self, MENU_SMITHING))
		return;
	if (recipe != floor(recipe) || recipe < 0 || recipe >= SMITH_RECIPES)
		return;

	item = Smith_Table[recipe].item;
	tier = Smith_Table[recipe].tier;
	ore = Smith_Table[recipe].ore;
	wood = Smith_Table[recipe].wood;
	made = Smith_Table[recipe].made;
	orename = Smith_OreName(tier);
	woodname = Smith_WoodName(tier);

	// Everything that can refuse comes before anything is taken
	if (self.skill_smithing < Smith_SkillRequired(tier))
	{
		sprint(self, PRINT_HIGH, sprintf("%s needs Blacksmithing %g (you have %.1f).\n", item, Smith_SkillRequired(tier), self.skill_smithing));
		return;
	}
	if (self.smithing_cooldown_finished > time)
		return;
	if (GetItemCount(self, orename) < ore || GetItemCount(self, woodname) < wood)
	{
		sprint(self, PRINT_HIGH, sprintf("%s takes %g %s and %g %s.\n", item, ore, orename, wood, woodname));
		return;
	}
	if ((item == "Hatchet" || item == "Mining Pick") && (HasItem(self, item) || self.main_hand == item)) // one each, as when picking one up
	{
		sprint(self, PRINT_HIGH, sprintf("You can only carry one %s.\n", item));
		return;
	}
	// a free slot, or one that a used up stack of ore or wood leaves behind
	if (!HasItem(self, item) && self.inv_count >= MAX_INVENTORY && GetItemCount(self, orename) > ore && GetItemCount(self, woodname) > wood)
	{
		sprint(self, PRINT_HIGH, "Inventory full!\n");
		return;
	}

	self.smithing_cooldown_finished = time + SMITH_COOLDOWN;
	RemoveFromInventory(self, orename, ore);
	RemoveFromInventory(self, woodname, wood);
	AddToInventory(self, item, made);
	// A freshly forged tool is new: reset its durability like shop-buying
	// does, or it inherits the broken tool's 0 and breaks on first swing.
	// Safe: forging while carrying that tool is refused above.
	if (item == "Hatchet")
		self.hatchet_durability = 100;
	if (item == "Mining Pick")
		self.pick_durability = 100;
	Save_MarkInventory(self);
	sound(self.npc_last_talk, CHAN_BODY, "smithing.wav", 1, ATTN_NORM); // from the smith, so everybody at the forge hears it

	cap = Smith_SkillCap(tier);
	was = self.skill_smithing;
	if (was < cap)
		self.skill_smithing = min(cap, was + ore * Smith_GainPerOre(tier));
	if (made > 1)
		EventLog(self, sprintf("^5Blacksmithing:^2 %g %s forged", made, item));
	else
		EventLog(self, sprintf("^5Blacksmithing:^2 %s forged", item));
	if (self.skill_smithing > was)
		sprint(self, PRINT_HIGH, sprintf("You forge %s. Blacksmithing: %.1f\n", item, self.skill_smithing));
	else
		sprint(self, PRINT_HIGH, sprintf("You forge %s. %s work teaches you nothing more.\n", item, Smith_TierName(tier)));
};
