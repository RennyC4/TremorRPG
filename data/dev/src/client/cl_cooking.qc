// Bonfire cooking screen: known recipes, materials, and the food buff at a glance.
// Recipe data (names, ingredients, skill caps, buff strength) comes from enums.qc, shared with the server.

var float cooking_selected_recipe = 1;

float(string itemname) Cooking_UIItemCount =
{
	float i;
	for (i = 0; i < inv_count; i++)
		if (inventory[i] == itemname)
			return inventory_count[i];
	return 0;
};

float(float recipe) Cooking_UIKnown = // the recipe card is carried
{
	return (Cooking_UIItemCount(Cooking_CardName(recipe)) > 0);
};

void() User_CookingScreen =
{
	if (getstatf(STAT_HEALTH) <= 0)
		return;

	float r;
	float known_count = 0;
	float fish_count = Cooking_UIItemCount(Cooking_Ingredient(cooking_selected_recipe));

	// keep the selection on a recipe that is carried
	for (r = 1; r <= COOKING_RECIPES; r++)
		if (Cooking_UIKnown(r))
			known_count++;
	if (known_count > 0 && !Cooking_UIKnown(cooking_selected_recipe))
	{
		for (r = COOKING_RECIPES; r >= 1; r--)
			if (Cooking_UIKnown(r))
				cooking_selected_recipe = r;
	}

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	vector size = [UI(470), UI(325)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.7, 0);

	// Title and bonfire subtitle.
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(14), UI(12)], MENU_TEXT_MEDIUM, "Cooking", MENU_TEXT_1, 1, 0);
	sui_text([UI(14), UI(36)], MENU_TEXT_SMALL, "Choose a recipe to prepare at the bonfire.", MENU_TEXT_2, 1, 0);

	// Left pane: recipes the character owns.
	sui_push_frame([UI(12), UI(60)], [UI(150), UI(235)]);
	sui_fill([0, 0], [UI(150), UI(235)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(150), UI(235)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(8), UI(8)], MENU_TEXT_SMALL, "RECIPES", MENU_TEXT_2, 1, 0);

	float row_y = 30;
	for (r = 1; r <= COOKING_RECIPES; r++)
	{
		if (!Cooking_UIKnown(r))
			continue;
		sui_pic([UI(8), UI(row_y + 3)], [UI(22), UI(22)], Icon_ItemPic(Cooking_CardIconKey(r)), '1 1 1', 1, 0);
		string label = Food_Name(r);
		if (r == cooking_selected_recipe)
			label = strcat("^3", label);
		if (my_button(strcat("cook_recipe_", ftos(r)), [UI(32), UI(row_y)], [UI(110), UI(27)], label, ""))
			cooking_selected_recipe = r;
		row_y += 32;
	}
	if (known_count == 0)
	{
		sui_text([UI(8), UI(38)], MENU_TEXT_SMALL, "No recipe cards carried.", MENU_TEXT_2, 1, 0);
		sui_text([UI(8), UI(58)], MENU_TEXT_SMALL, "Buy recipe cards from the cooks", MENU_TEXT_2, 1, 0);
		sui_text([UI(8), UI(72)], MENU_TEXT_SMALL, "or find them in bandit loot.", MENU_TEXT_2, 1, 0);
	}
	sui_pop_frame();

	// Right pane: selected recipe details and a single-step Craft action.
	sui_push_frame([UI(172), UI(60)], [UI(270), UI(235)]);
	sui_fill([0, 0], [UI(270), UI(235)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(270), UI(235)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	if (known_count == 0)
	{
		sui_text([UI(12), UI(12)], MENU_TEXT_LARGE, "No recipes learned", MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(50)], MENU_TEXT_SMALL, "Buy recipe cards from the cooks", MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(68)], MENU_TEXT_SMALL, "or find them in bandit loot.", MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(98)], MENU_TEXT_SMALL, "Recipe cards in your inventory", MENU_TEXT_2, 1, 0);
		sui_text([UI(12), UI(114)], MENU_TEXT_SMALL, "appear in the list on the left.", MENU_TEXT_2, 1, 0);
	}
	else
	{
		float need_fish = Cooking_FishNeeded(cooking_selected_recipe);
		float skill_limit = Cooking_SkillCap(cooking_selected_recipe);
		float skill_req = Cooking_SkillRequired(cooking_selected_recipe);
		float skill_now = getstatf(STAT_COOKING);
		float can_craft = (fish_count >= need_fish && skill_now >= skill_req);

		sui_text([UI(12), UI(12)], MENU_TEXT_LARGE, Food_Name(cooking_selected_recipe), MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(40)], MENU_TEXT_SMALL, strcat("Creates: ", Food_Name(cooking_selected_recipe)), MENU_TEXT_1, 1, 0);

		sui_text([UI(12), UI(64)], MENU_TEXT_SMALL, "INGREDIENTS", MENU_TEXT_2, 1, 0);
		vector fish_color = '1 0.35 0.35';
		if (can_craft)
			fish_color = '0.4 1 0.4';
		sui_text([UI(12), UI(80)], MENU_TEXT_SMALL, sprintf("%s     %g / %g", Cooking_Ingredient(cooking_selected_recipe), fish_count, need_fish), fish_color, 1, 0);

		sui_text([UI(12), UI(106)], MENU_TEXT_SMALL, "EAT TO GAIN", MENU_TEXT_2, 1, 0);
		sui_text([UI(12), UI(122)], MENU_TEXT_SMALL, sprintf("+%g%% melee and ranged damage", Food_Bonus(cooking_selected_recipe)), MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(136)], MENU_TEXT_SMALL, sprintf("Duration: %g minutes", Food_Duration(cooking_selected_recipe) / 60), MENU_TEXT_1, 1, 0);

		if (skill_now >= skill_limit)
			sui_text([UI(12), UI(160)], MENU_TEXT_SMALL, "This recipe no longer grants skill.", MENU_TEXT_2, 1, 0);
		else
			sui_text([UI(12), UI(160)], MENU_TEXT_SMALL, sprintf("Cooking skill gain up to %.0f", skill_limit), MENU_TEXT_2, 1, 0);
		if (skill_req > 0)
		{
			vector req_color = '1 0.35 0.35';
			if (skill_now >= skill_req)
				req_color = '0.4 1 0.4';
			sui_text([UI(12), UI(174)], MENU_TEXT_SMALL, sprintf("Requires Cooking %.0f (you have %.1f)", skill_req, skill_now), req_color, 1, 0);
		}
		else
			sui_text([UI(12), UI(174)], MENU_TEXT_SMALL, sprintf("Cooking skill: %.1f", skill_now), MENU_TEXT_2, 1, 0);

		if (can_craft)
		{
			if (my_button("cook_craft", [UI(85), UI(196)], [UI(100), UI(27)], "Craft", ""))
				sendevent("CookingCraft", "f", cooking_selected_recipe);
		}
		else
		{
			sui_push_frame([UI(85), UI(196)], [UI(100), UI(27)]);
			sui_fill([0, 0], [UI(100), UI(27)], MENU_BUTTON, 0.25, 0);
			sui_border_box([0, 0], [UI(100), UI(27)], 1, MENU_TEXT_2, 0.2, 0);
			sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
			if (skill_now < skill_req)
				sui_text([0, 0], MENU_TEXT_SMALL, sprintf("Cooking %.0f required", skill_req), MENU_TEXT_2, 0.75, 0);
			else
				sui_text([0, 0], MENU_TEXT_SMALL, "Need materials", MENU_TEXT_2, 0.75, 0);
			sui_pop_frame();
			sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		}
	}
	sui_pop_frame(); // details pane; keep the close button inside the main window
	sui_frame_9slice([0, 0], size, UI(36));
	// Same Y and height as Craft (details pane at UI(60) + button at UI(196), UI(27) tall),
	// so the two buttons sit on one baseline; drawn after the frame so it stays on top.
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (my_button("cook_close", [UI(378), UI(256)], [UI(60), UI(27)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};
