// Alchemy window (MENU_ALCHEMY, 2026-12-29): the use button at an alchemy table. Recipes: sh_herbs.qc.
// The server checks everything again (server/sv_job_herbs.qc).

var float herb_sel = 1;
float herb_wait_ui; // cltime until which the Brew button rests

void(vector pos, float herb, float need) Herb_Material =
{
	float have = Cooking_UIItemCount(Herb_Name(herb));
	sui_pic(pos, [UI(24), UI(24)], Icon_ItemPic(Icon_Key(Herb_Name(herb))), '1 1 1', 1, 0);
	sui_text(pos + [UI(30), UI(3)], MENU_TEXT_SMALL, Herb_Name(herb), MENU_TEXT_1, 1, 0);
	sui_text(pos + [UI(30), UI(14)], MENU_TEXT_SMALL, sprintf("%g / %g", have, need), (have >= need) ? '0.4 1 0.4' : '1 0.35 0.35', 1, 0);
};

void() User_AlchemyScreen =
{
	float i;
	float skill = getstatf(STAT_HERBALISM);

	if (getstatf(STAT_HEALTH) <= 0)
		return;

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	vector size = [UI(470), UI(340)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.7, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(14), UI(12)], MENU_TEXT_MEDIUM, "Alchemy", MENU_TEXT_1, 1, 0);
	sui_text([UI(310), UI(16)], MENU_TEXT_SMALL, sprintf("^7Your Herbalism: ^3%.1f", skill), MENU_TEXT_1, 1, 0);

	// Left: the potions
	sui_push_frame([UI(12), UI(40)], [UI(176), UI(270)]);
	sui_fill([0, 0], [UI(176), UI(270)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(176), UI(270)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	for (i = 1; i <= HERB_POTIONS; i++)
	{
		string label = Herb_Table[i].item;
		if (i == herb_sel)
			label = strcat("^3", label);
		else if (skill < Herb_Table[i].skill)
			label = strcat("^8", label);
		sui_pic([UI(6), UI(6 + (i - 1) * 26)], [UI(22), UI(22)], Icon_ItemPic(Icon_Key(Herb_Table[i].item)), '1 1 1', (skill < Herb_Table[i].skill) ? 0.5 : 1, 0);
		if (my_button(strcat("herb_item_", ftos(i)), [UI(31), UI(5 + (i - 1) * 26)], [UI(138), UI(24)], label, ""))
			herb_sel = i;
	}
	sui_pop_frame();

	// Right: the selected one
	string item = Herb_Table[herb_sel].item;
	float herb2 = Herb_Table[herb_sel].herb2;
	float carried = Cooking_UIItemCount(item);
	float enough = (Cooking_UIItemCount(Herb_Name(Herb_Table[herb_sel].herb1)) >= Herb_Table[herb_sel].count1);
	if (herb2)
		if (Cooking_UIItemCount(Herb_Name(herb2)) < Herb_Table[herb_sel].count2)
			enough = FALSE;

	sui_push_frame([UI(196), UI(40)], [UI(262), UI(270)]);
	sui_fill([0, 0], [UI(262), UI(270)], MENU_BG_DARK, 0.8, 0);
	sui_border_box([0, 0], [UI(262), UI(270)], 1, MENU_BORDER, 0.35, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	sui_pic([UI(12), UI(12)], [UI(40), UI(40)], Icon_ItemPic(Icon_Key(item)), '1 1 1', 1, 0);
	sui_text([UI(60), UI(14)], MENU_TEXT_MEDIUM, item, MENU_TEXT_1, 1, 0);
	sui_text([UI(60), UI(36)], MENU_TEXT_SMALL, sprintf("You carry %g of %g", carried, HERB_CARRY), MENU_TEXT_2, 1, 0);

	sui_text([UI(12), UI(64)], MENU_TEXT_SMALL, Herb_Table[herb_sel].does, MENU_TEXT_1, 1, 0);
	if (Herb_Table[herb_sel].duration)
		sui_text([UI(12), UI(78)], MENU_TEXT_SMALL, strcat("Lasts ", Herb_TimeText(Herb_Table[herb_sel].duration)), MENU_TEXT_2, 1, 0);
	else
		sui_text([UI(12), UI(78)], MENU_TEXT_SMALL, sprintf("Works at once. No poison for %g seconds", HERB_IMMUNE_TIME), MENU_TEXT_2, 1, 0);

	sui_text([UI(12), UI(102)], MENU_TEXT_SMALL, "HERBS", MENU_TEXT_2, 1, 0);
	Herb_Material([UI(12), UI(118)], Herb_Table[herb_sel].herb1, Herb_Table[herb_sel].count1);
	if (herb2)
		Herb_Material([UI(138), UI(118)], herb2, Herb_Table[herb_sel].count2);
	sui_text([UI(12), UI(150)], MENU_TEXT_SMALL, sprintf("%s grows", Herb_Name(Herb_Table[herb_sel].herb1)), MENU_TEXT_2, 1, 0);
	sui_text([UI(12), UI(162)], MENU_TEXT_SMALL, strcat(Herb_Where(Herb_Table[herb_sel].herb1), "."), MENU_TEXT_2, 1, 0);

	if (skill < Herb_Table[herb_sel].skill)
		sui_text([UI(12), UI(184)], MENU_TEXT_SMALL, sprintf("Needs Herbalism %g (you have %.1f)", Herb_Table[herb_sel].skill, skill), '1 0.35 0.35', 1, 0);
	else if (skill >= Herb_Table[herb_sel].cap)
		sui_text([UI(12), UI(184)], MENU_TEXT_SMALL, "Brewing this teaches you nothing more.", MENU_TEXT_2, 1, 0);
	else
		sui_text([UI(12), UI(184)], MENU_TEXT_SMALL, sprintf("Skill gain: +%.1f, up to %g", HERB_GAIN, Herb_Table[herb_sel].cap), MENU_TEXT_2, 1, 0);
	sui_text([UI(12), UI(200)], MENU_TEXT_SMALL, "One herbal potion works at a time.", MENU_TEXT_2, 1, 0);

	string why = "";
	if (skill < Herb_Table[herb_sel].skill)
		why = sprintf("Skill %g needed", Herb_Table[herb_sel].skill);
	else if (carried >= HERB_CARRY)
		why = "Can't carry more";
	else if (!enough)
		why = "Need herbs";
	else if (cltime < herb_wait_ui)
		why = "Brewing ...";
	if (why == "")
	{
		sui_set_default_kb_focus("herb_brew");
		if (my_button("herb_brew", [UI(12), UI(228)], [UI(130), UI(28)], "^2Brew", ""))
		{
			herb_wait_ui = cltime + HERB_BREW_TIME + 0.1;
			sendevent("AlchemyBrew", "f", herb_sel);
		}
	}
	else
	{
		sui_push_frame([UI(12), UI(228)], [UI(130), UI(28)]);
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
	if (my_button("herb_close", [UI(376), UI(268)], [UI(70), UI(28)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};
