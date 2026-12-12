// Bonfire cooking screen: known recipes, materials, and the food buff at a glance.

var float cooking_selected_recipe = 1;

float(string itemname) Cooking_UIItemCount =
{
	float i;
	for (i = 0; i < inv_count; i++)
		if (inventory[i] == itemname)
			return inventory_count[i];
	return 0;
};

void() User_CookingScreen =
{
	if (getstatf(STAT_HEALTH) <= 0)
		return;

	float grilled_card = Cooking_UIItemCount("Recipe - Grilled Fish");
	float stew_card = Cooking_UIItemCount("Recipe - Hearty Stew");
	float fish_count = Cooking_UIItemCount("Small Fish");
	if (!grilled_card && stew_card)
		cooking_selected_recipe = 2;
	else if (grilled_card && !stew_card)
		cooking_selected_recipe = 1;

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

	if (grilled_card > 0)
	{
		sui_pic([UI(8), UI(33)], [UI(22), UI(22)], Icon_ItemPic("recipe-grilledfish"), '1 1 1', 1, 0);
		if (my_button("cook_recipe_grilled", [UI(32), UI(30)], [UI(110), UI(27)], "Grilled Fish", ""))
			cooking_selected_recipe = 1;
	}
	if (stew_card > 0)
	{
		sui_pic([UI(8), UI(65)], [UI(22), UI(22)], Icon_ItemPic("recipe-heartystew"), '1 1 1', 1, 0);
		if (my_button("cook_recipe_stew", [UI(32), UI(62)], [UI(110), UI(27)], "Hearty Stew", ""))
			cooking_selected_recipe = 2;
	}
	if (!grilled_card && !stew_card)
	{
		sui_text([UI(8), UI(38)], MENU_TEXT_SMALL, "No recipe cards carried.", MENU_TEXT_2, 1, 0);
		sui_text([UI(8), UI(58)], MENU_TEXT_SMALL, "Buy recipe cards from Sarzac", MENU_TEXT_2, 1, 0);
		sui_text([UI(8), UI(72)], MENU_TEXT_SMALL, "or find them in bandit loot.", MENU_TEXT_2, 1, 0);
	}
	sui_pop_frame();

	// Right pane: selected recipe details and a single-step Craft action.
	sui_push_frame([UI(172), UI(60)], [UI(270), UI(235)]);
	sui_fill([0, 0], [UI(270), UI(235)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(270), UI(235)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	float can_craft;
	float need_fish;
	float buff_bonus;
	float buff_minutes;
	float skill_limit;
	string recipe_name;
	string output_name;
	if (!grilled_card && !stew_card)
	{
		recipe_name = "No recipes learned";
		output_name = "";
		need_fish = 0;
		buff_bonus = 0;
		buff_minutes = 0;
		skill_limit = 0;
		can_craft = FALSE;
	}
	else if (cooking_selected_recipe == 2)
	{
		recipe_name = "Hearty Stew";
		output_name = "Hearty Stew";
		need_fish = 2;
		buff_bonus = 5;
		skill_limit = 25;
		buff_minutes = 5;
		can_craft = (stew_card > 0 && fish_count >= need_fish);
	}
	else
	{
		recipe_name = "Grilled Fish";
		output_name = "Grilled Fish";
		need_fish = 1;
		buff_bonus = 2.5;
		skill_limit = 10;
		buff_minutes = 5;
		can_craft = (grilled_card > 0 && fish_count >= need_fish);
	}

	sui_text([UI(12), UI(12)], MENU_TEXT_LARGE, recipe_name, MENU_TEXT_1, 1, 0);
	if (!grilled_card && !stew_card)
	{
		sui_text([UI(12), UI(50)], MENU_TEXT_SMALL, "Buy recipe cards from Sarzac", MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(68)], MENU_TEXT_SMALL, "or find them in bandit loot.", MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(98)], MENU_TEXT_SMALL, "Recipe cards in your inventory", MENU_TEXT_2, 1, 0);
		sui_text([UI(12), UI(114)], MENU_TEXT_SMALL, "in the list on the left.", MENU_TEXT_2, 1, 0);
	}
	else
	{
		sui_text([UI(12), UI(48)], MENU_TEXT_SMALL, strcat("Creates: ", output_name), MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(76)], MENU_TEXT_SMALL, "INGREDIENTS", MENU_TEXT_2, 1, 0);
		string fish_status = sprintf("Small Fish     %g / %g", fish_count, need_fish);
		vector fish_color = fish_count >= need_fish ? '0.4 1 0.4' : '1 0.35 0.35';
		sui_text([UI(12), UI(94)], MENU_TEXT_SMALL, fish_status, fish_color, 1, 0);
		sui_text([UI(12), UI(128)], MENU_TEXT_SMALL, "EAT TO GAIN", MENU_TEXT_2, 1, 0);
		sui_text([UI(12), UI(146)], MENU_TEXT_SMALL, sprintf("+%g%% melee and ranged damage", buff_bonus), MENU_TEXT_1, 1, 0);
		sui_text([UI(12), UI(162)], MENU_TEXT_SMALL, sprintf("Duration: %g minutes", buff_minutes), MENU_TEXT_1, 1, 0);
		if (getstatf(STAT_COOKING) >= skill_limit)
			sui_text([UI(12), UI(185)], MENU_TEXT_SMALL, "This recipe no longer grants skill.", MENU_TEXT_2, 1, 0);
		else
			sui_text([UI(12), UI(185)], MENU_TEXT_SMALL, sprintf("Cooking skill gain up to %.0f", skill_limit), MENU_TEXT_2, 1, 0);
		sui_text([UI(12), UI(203)], MENU_TEXT_SMALL, sprintf("Cooking skill: %.1f", getstatf(STAT_COOKING)), MENU_TEXT_2, 1, 0);
	}

	if (can_craft)
	{
		if (my_button("cook_craft", [UI(105), UI(199)], [UI(100), UI(27)], "Craft", ""))
			sendevent("CookingCraft", "f", cooking_selected_recipe);
	}
	else if (grilled_card || stew_card)
	{
		sui_push_frame([UI(105), UI(199)], [UI(100), UI(27)]);
		sui_fill([0, 0], [UI(100), UI(27)], MENU_BUTTON, 0.25, 0);
		sui_border_box([0, 0], [UI(100), UI(27)], 1, MENU_TEXT_2, 0.2, 0);
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
		sui_text([0, 0], MENU_TEXT_SMALL, "Need materials", MENU_TEXT_2, 0.75, 0);
		sui_pop_frame();
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	}
	sui_pop_frame(); // details pane; keep the close button inside the main window
	sui_frame_9slice([0, 0], size, UI(36));
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	if (my_button("cook_close", [-UI(32), -UI(39)], [UI(60), UI(24)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};
