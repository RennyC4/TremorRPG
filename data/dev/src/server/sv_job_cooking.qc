// Cooking: recipe cards stay in inventory; cooking is available while resting at a bonfire.
const float COOKING_GRILLED_SKILL_CAP = 10;
const float COOKING_STEW_SKILL_CAP = 25;

void(entity p, float skill_cap, string recipe_name) Cooking_GrantSkill =
{
	if (p.skill_cooking >= skill_cap)
	{
		sprint(p, PRINT_HIGH, sprintf("You cook %s. This recipe no longer improves your Cooking.\n", recipe_name));
		return;
	}
	p.skill_cooking = min(skill_cap, p.skill_cooking + 0.1);
	sprint(p, PRINT_HIGH, sprintf("You cook %s. Cooking: %.1f\n", recipe_name, p.skill_cooking));
};

void(entity p) Cooking_ListRecipes =
{
	if (p.classname != "player" || !p.loggedin)
		return;
	if (HasItem(p, "Recipe - Grilled Fish"))
		sprint(p, PRINT_HIGH, "Known recipe: Grilled Fish (1 Small Fish). Open the cooking screen at a bonfire to craft it.\n");
	if (HasItem(p, "Recipe - Hearty Stew"))
		sprint(p, PRINT_HIGH, "Known recipe: Hearty Stew (2 Small Fish). Open the cooking screen at a bonfire to craft it.\n");
	if (!HasItem(p, "Recipe - Grilled Fish") && !HasItem(p, "Recipe - Hearty Stew"))
		sprint(p, PRINT_HIGH, "You don't know any recipes yet. Find or buy a recipe card.\n");
};

void(entity p) Cooking_CookGrilledFish =
{
	if (p.classname != "player" || !p.loggedin || p.health <= 0 || p.deadflag == DEAD_DEAD)
		return;
	if (!p.bonfire)
	{
		sprint(p, PRINT_HIGH, "You can only cook while resting at a bonfire.\n");
		return;
	}
	if (!HasItem(p, "Recipe - Grilled Fish"))
	{
		sprint(p, PRINT_HIGH, "You need the Grilled Fish recipe. Find or buy its recipe card first.\n");
		return;
	}
	if (p.cooking_cooldown_finished > time)
	{
		sprint(p, PRINT_HIGH, "Your meal is still finishing. Wait a moment before cooking again.\n");
		return;
	}
	if (!HasItem(p, "Small Fish"))
	{
		sprint(p, PRINT_HIGH, "You need a Small Fish to cook this recipe.\n");
		return;
	}
	if (!AddToInventory(p, "Grilled Fish", 1))
		return; // preserve ingredients if the output cannot fit

	p.cooking_cooldown_finished = time + 1;
	RemoveFromInventory(p, "Small Fish", 1);
	Cooking_GrantSkill(p, COOKING_GRILLED_SKILL_CAP, "Grilled Fish");
	EventLog(p, "^5Cooking:^2 Grilled Fish prepared");
};

void(entity p) Cooking_CookHeartyStew =
{
	if (p.classname != "player" || !p.loggedin || p.health <= 0 || p.deadflag == DEAD_DEAD)
		return;
	if (!p.bonfire)
	{
		sprint(p, PRINT_HIGH, "You can only cook while resting at a bonfire.\n");
		return;
	}
	if (!HasItem(p, "Recipe - Hearty Stew"))
	{
		sprint(p, PRINT_HIGH, "You need the Hearty Stew recipe card first.\n");
		return;
	}
	if (p.cooking_cooldown_finished > time)
	{
		sprint(p, PRINT_HIGH, "Your meal is still finishing. Wait a moment before cooking again.\n");
		return;
	}
	if (GetItemCount(p, "Small Fish") < 2)
	{
		sprint(p, PRINT_HIGH, "You need 2 Small Fish to cook this recipe.\n");
		return;
	}
	if (!AddToInventory(p, "Hearty Stew", 1))
		return;
	p.cooking_cooldown_finished = time + 1;
	RemoveFromInventory(p, "Small Fish", 2);
	Cooking_GrantSkill(p, COOKING_STEW_SKILL_CAP, "Hearty Stew");
	EventLog(p, "^5Cooking:^2 Hearty Stew prepared");
};

void(float recipe_id) CSEv_CookingCraft_f =
{
	if (self.classname != "player" || !self.loggedin || self.health <= 0 || !self.bonfire || self.menu != MENU_COOKING)
		return;
	if (recipe_id == 1)
		Cooking_CookGrilledFish(self);
	else if (recipe_id == 2)
		Cooking_CookHeartyStew(self);
};
