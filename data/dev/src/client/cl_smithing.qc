// Blacksmithing window (MENU_SMITHING, 2026-12-27): opened with the Smithing button of a blacksmith (NPC type 4).
// Recipes: sh_smithing.qc. The server checks everything again (server/sv_job_smithing.qc).

var float smith_tier = 1;
var float smith_sel = 0; // recipe, an index into Smith_Table
float smith_opened;      // framecount of the last frame it was drawn: a fresh opening starts on the best tier

float smith_wait;        // cltime until which the Forge button rests

void(vector pos, float have, float need, string name) Smith_Material =
{
	sui_pic(pos, [UI(24), UI(24)], Icon_ItemPic(Icon_Key(name)), '1 1 1', 1, 0);
	sui_text(pos + [UI(30), UI(3)], MENU_TEXT_SMALL, name, MENU_TEXT_1, 1, 0);
	sui_text(pos + [UI(30), UI(14)], MENU_TEXT_SMALL, sprintf("%g / %g", have, need), (have >= need) ? '0.4 1 0.4' : '1 0.35 0.35', 1, 0);
};

void() User_SmithingScreen =
{
	float i, t, row_y;
	float skill = getstatf(STAT_SMITHING);

	if (getstatf(STAT_HEALTH) <= 0)
		return;

	if (smith_opened < framecount - 1)
	{
		for (t = 1; t <= SMITH_TIERS; t++)
			if (skill >= Smith_SkillRequired(t))
				smith_tier = t;
		smith_sel = -1;
	}
	smith_opened = framecount;
	// (|| doesn't short-circuit here: Smith_Table[-1] would stop the game)
	float smith_stale = (smith_sel < 0);
	if (!smith_stale)
		smith_stale = (Smith_Table[smith_sel].tier != smith_tier);
	if (smith_stale)
	{
		for (i = SMITH_RECIPES - 1; i >= 0; i--) // the tier's first
			if (Smith_Table[i].tier == smith_tier)
				smith_sel = i;
	}

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	vector size = [UI(470), UI(350)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.7, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(14), UI(12)], MENU_TEXT_MEDIUM, "Blacksmithing", MENU_TEXT_1, 1, 0);
	sui_text([UI(330), UI(16)], MENU_TEXT_SMALL, sprintf("^7Your skill: ^3%.1f", skill), MENU_TEXT_1, 1, 0);

	// Tiers
	for (t = 1; t <= SMITH_TIERS; t++)
	{
		string tname = Smith_TierName(t);
		if (skill < Smith_SkillRequired(t))
			tname = strcat("^8", tname);
		else if (t == smith_tier)
			tname = strcat("^3", tname);
		if (my_button(strcat("smith_tier_", ftos(t)), [UI(12 + (t - 1) * 74.8), UI(36)], [UI(72), UI(20)], tname, ""))
			smith_tier = t;
		if (t == smith_tier)
			sui_fill([UI(12 + (t - 1) * 74.8), UI(56)], [UI(72), UI(2)], '1 0.8 0.35', 0.9, 0);
	}

	// Left: what this tier can make
	sui_push_frame([UI(12), UI(64)], [UI(176), UI(256)]);
	sui_fill([0, 0], [UI(176), UI(256)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(176), UI(256)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	row_y = 0;
	for (i = 0; i < SMITH_RECIPES; i++)
		if (Smith_Table[i].tier == smith_tier)
			row_y++;
	float row_step = min(25, 247 / row_y);
	row_y = 5;
	for (i = 0; i < SMITH_RECIPES; i++)
	{
		if (Smith_Table[i].tier != smith_tier)
			continue;
		string label = Smith_Table[i].item;
		if (i == smith_sel)
			label = strcat("^3", label);
		sui_pic([UI(6), UI(row_y + 1)], [UI(row_step - 4), UI(row_step - 4)], Icon_ItemPic(Icon_Key(Smith_Table[i].item)), '1 1 1', 1, 0);
		if (my_button(strcat("smith_item_", ftos(i)), [UI(31), UI(row_y)], [UI(138), UI(row_step - 2)], label, ""))
			smith_sel = i;
		row_y += row_step;
	}
	sui_pop_frame();

	// Right: the selected piece
	if (Smith_Table[smith_sel].tier != smith_tier) // the tier was switched this very frame
	{
		sui_frame_9slice([0, 0], size, UI(36));
		sui_pop_frame();
		return;
	}
	string item = Smith_Table[smith_sel].item;
	float ore = Smith_Table[smith_sel].ore;
	float wood = Smith_Table[smith_sel].wood;
	float have_ore = Cooking_UIItemCount(Smith_OreName(smith_tier));
	float have_wood = Cooking_UIItemCount(Smith_WoodName(smith_tier));
	float need_skill = Smith_SkillRequired(smith_tier);

	sui_push_frame([UI(196), UI(64)], [UI(262), UI(256)]);
	sui_fill([0, 0], [UI(262), UI(256)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(262), UI(256)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	sui_pic([UI(12), UI(12)], [UI(48), UI(48)], Icon_ItemPic(Icon_Key(item)), '1 1 1', 1, 0);
	sui_text([UI(70), UI(16)], MENU_TEXT_MEDIUM, item, MENU_TEXT_1, 1, 0);
	if (Smith_Table[smith_sel].made > 1)
		sui_text([UI(70), UI(40)], MENU_TEXT_SMALL, sprintf("Makes %g", Smith_Table[smith_sel].made), MENU_TEXT_2, 1, 0);
	else
		sui_text([UI(70), UI(40)], MENU_TEXT_SMALL, strcat(Smith_TierName(smith_tier), " work"), MENU_TEXT_2, 1, 0);

	sui_text([UI(12), UI(78)], MENU_TEXT_SMALL, "MATERIALS", MENU_TEXT_2, 1, 0);
	Smith_Material([UI(12), UI(94)], have_ore, ore, Smith_OreName(smith_tier));
	Smith_Material([UI(138), UI(94)], have_wood, wood, Smith_WoodName(smith_tier));

	if (skill < need_skill)
		sui_text([UI(12), UI(136)], MENU_TEXT_SMALL, sprintf("Needs Blacksmithing %g (you have %.1f)", need_skill, skill), '1 0.35 0.35', 1, 0);
	else if (skill >= Smith_SkillCap(smith_tier))
		sui_text([UI(12), UI(136)], MENU_TEXT_SMALL, strcat(Smith_TierName(smith_tier), " work teaches you nothing more."), MENU_TEXT_2, 1, 0);
	else
		sui_text([UI(12), UI(136)], MENU_TEXT_SMALL, sprintf("Skill gain: +%.1f, up to %g", ore * Smith_GainPerOre(smith_tier), Smith_SkillCap(smith_tier)), MENU_TEXT_2, 1, 0);
	sui_text([UI(12), UI(152)], MENU_TEXT_SMALL, "Ore from mining, wood from woodcutting.", MENU_TEXT_2, 1, 0);

	string why = "";
	if (skill < need_skill)
		why = sprintf("Skill %g needed", need_skill);
	else if (have_ore < ore || have_wood < wood)
		why = "Need materials";
	else if (cltime < smith_wait)
		why = "Hammering ...";
	if (why == "")
	{
		sui_set_default_kb_focus("smith_forge");
		if (my_button("smith_forge", [UI(12), UI(214)], [UI(130), UI(28)], "^2Forge", ""))
		{
			smith_wait = cltime + SMITH_COOLDOWN + 0.1;
			sendevent("SmithingCraft", "f", smith_sel);
		}
	}
	else
	{
		sui_push_frame([UI(12), UI(214)], [UI(130), UI(28)]);
		sui_fill([0, 0], [UI(130), UI(28)], MENU_BUTTON, 0.25, 0);
		sui_border_box([0, 0], [UI(130), UI(28)], 1, MENU_TEXT_2, 0.2, 0);
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
		sui_text([0, 0], MENU_TEXT_SMALL, why, MENU_TEXT_2, 0.75, 0);
		sui_pop_frame();
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	}
	sui_pop_frame();

	sui_frame_9slice([0, 0], size, UI(36));
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (my_button("smith_close", [UI(376), UI(278)], [UI(70), UI(28)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};
