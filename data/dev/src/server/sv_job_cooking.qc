// Cooking: recipe cards stay in the inventory; cooking is only possible while resting at a bonfire.
// Recipe data (names, ingredients, skill caps, buff strength) is shared with the client in enums.qc.

void(entity p, float recipe) Cooking_GrantSkill =
{
	float cap = Cooking_SkillCap(recipe);
	string dish = Food_Name(recipe);

	if (p.skill_cooking >= cap)
	{
		sprint(p, PRINT_HIGH, sprintf("You cook %s. This recipe no longer improves your Cooking.\n", dish));
		return;
	}
	p.skill_cooking = min(cap, p.skill_cooking + COOKING_SKILL_GAIN * Cooking_FishNeeded(recipe));
	sprint(p, PRINT_HIGH, sprintf("You cook %s. Cooking: %.1f\n", dish, p.skill_cooking));
};

// Will the finished dish fit once the ingredients are taken out? A new item needs a free slot,
// unless the ingredient stack is used up completely (it frees its own slot).
float(entity p, float recipe) Cooking_OutputFits =
{
	if (HasItem(p, Food_Name(recipe)))
		return TRUE;
	if (p.inv_count < MAX_INVENTORY)
		return TRUE;
	return (GetItemCount(p, Cooking_Ingredient(recipe)) <= Cooking_FishNeeded(recipe));
};

void(entity p, float recipe) Cooking_Craft =
{
	if (p.classname != "player" || !p.loggedin || p.health <= 0 || p.deadflag == DEAD_DEAD)
		return;
	if (recipe != floor(recipe) || recipe < 1 || recipe > COOKING_RECIPES)
		return;
	if (!p.bonfire)
	{
		sprint(p, PRINT_HIGH, "You can only cook while resting at a bonfire.\n");
		return;
	}
	if (!HasItem(p, Cooking_CardName(recipe)))
	{
		sprint(p, PRINT_HIGH, sprintf("You need the %s recipe card first.\n", Food_Name(recipe)));
		return;
	}
	if (p.skill_cooking < Cooking_SkillRequired(recipe))
	{
		// Gated before cooldown/ingredients: nothing consumed, no XP
		sprint(p, PRINT_HIGH, sprintf("%s requires Cooking %.0f (you have %.1f).\n", Food_Name(recipe), Cooking_SkillRequired(recipe), p.skill_cooking));
		return;
	}
	if (p.cooking_cooldown_finished > time)
	{
		sprint(p, PRINT_HIGH, "Your meal is still finishing. Wait a moment before cooking again.\n");
		return;
	}
	float fish = Cooking_FishNeeded(recipe);
	if (GetItemCount(p, Cooking_Ingredient(recipe)) < fish)
	{
		sprint(p, PRINT_HIGH, sprintf("You need %g %s to cook this recipe.\n", fish, Cooking_Ingredient(recipe)));
		return;
	}
	if (!Cooking_OutputFits(p, recipe))
	{
		sprint(p, PRINT_HIGH, "Inventory full!\n"); // nothing was taken
		return;
	}

	p.cooking_cooldown_finished = time + COOKING_COOLDOWN;
	// Sizzle on a successful cook only (cooldown above gates spam to 1/second);
	// positional so nearby players at the bonfire hear it too.
	sound(p, CHAN_BODY, "cooking.wav", 1, ATTN_NORM);
	RemoveFromInventory(p, Cooking_Ingredient(recipe), fish);
	AddToInventory(p, Food_Name(recipe), 1); // fits: checked above
	Cooking_GrantSkill(p, recipe);
	Quest_Event(p, "cook", strtolower(Food_Name(recipe)), 1); // cooked by yourself: buying the dish at a restaurant doesn't count
	EventLog(p, sprintf("^5Cooking:^2 %s prepared", Food_Name(recipe)));
};

void(float recipe_id) CSEv_CookingCraft_f =
{
	if (self.classname != "player" || !self.loggedin || self.health <= 0 || !self.bonfire || self.menu != MENU_COOKING)
		return;
	Cooking_Craft(self, recipe_id);
};
