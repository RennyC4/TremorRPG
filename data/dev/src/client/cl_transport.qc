// Transport's window: back to town, or the last bonfire you rested at (MENU_TRANSPORT, 2026-12-29). The server opens it and checks
// the choice again (server/sv_transport.qc). List of fires: sh_transport.qc.

float transport_last; // index into Fire_Table + 1, 0 = none

void() Transport_Read =
{
	transport_last = readbyte();
	if (transport_last > TRANSPORT_FIRES)
		transport_last = 0;
};

void() User_TransportScreen =
{
	float y = 58;

	if (getstatf(STAT_HEALTH) <= 0)
		return;

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.5);

	vector size = [UI(300), UI(transport_last ? 182 : 150)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.7, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_pic([UI(18), UI(14)], [UI(32), UI(32)], Icon_SpellPic("transport"), '1 1 1', 1, 0);
	sui_text([UI(60), UI(14)], MENU_TEXT_MEDIUM, TRANSPORT_NAME, MENU_TEXT_1, 1, 0);
	sui_text([UI(60), UI(36)], MENU_TEXT_SMALL, "Where to?", MENU_TEXT_2, 1, 0);

	sui_set_default_kb_focus("transport_town");
	if (my_button("transport_town", [UI(18), UI(y)], [UI(264), UI(26)], sprintf("Back to town: %s", Fire_Table[TRANSPORT_TOWN].name), ""))
		sendevent("Transport", "f", TRANSPORT_TOWN);
	if (transport_last)
	{
		y += 32;
		if (my_button("transport_last", [UI(18), UI(y)], [UI(264), UI(26)], sprintf("Last bonfire: %s", Fire_Table[transport_last - 1].name), ""))
			sendevent("Transport", "f", transport_last - 1);
	}

	sui_text([UI(18), UI(y + 36)], MENU_TEXT_SMALL, sprintf("%g mana, %g seconds. Moving stops it.", TRANSPORT_MANA, TRANSPORT_CAST_TIME), MENU_TEXT_2, 1, 0);
	sui_frame_9slice([0, 0], size, UI(36));
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (my_button("transport_close", [UI(212), UI(y + 56)], [UI(70), UI(24)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};
