// Transport's window: the bonfires you know (MENU_TRANSPORT, 2026-12-29). The server opens it and checks the choice again
// (server/sv_transport.qc). List of fires: sh_transport.qc.

float transport_fires; // bits

void() Transport_Read =
{
	transport_fires = readfloat();
};

void() User_TransportScreen =
{
	float i, n = 0, known = 0, col, row, rows;
	string id;

	if (getstatf(STAT_HEALTH) <= 0)
		return;

	for (i = 0; i < TRANSPORT_FIRES; i++)
		if (Transport_Knows(transport_fires, i))
			known++;
	rows = max(1, ceil(known / 2));

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.5);

	vector size = [UI(380), UI(122 + rows * 28)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.96, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.7, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_pic([UI(18), UI(14)], [UI(32), UI(32)], Icon_SpellPic("transport"), '1 1 1', 1, 0);
	sui_text([UI(60), UI(14)], MENU_TEXT_MEDIUM, TRANSPORT_NAME, MENU_TEXT_1, 1, 0);
	sui_text([UI(60), UI(34)], MENU_TEXT_SMALL, sprintf("Choose a bonfire. You know %g of %g.", known, TRANSPORT_FIRES), MENU_TEXT_2, 1, 0);

	for (i = 0; i < TRANSPORT_FIRES; i++)
	{
		if (!Transport_Knows(transport_fires, i))
			continue;
		col = n & 1;
		row = floor(n / 2);
		id = strcat("transport_", ftos(i));
		if (!n)
			sui_set_default_kb_focus(id);
		if (my_button(id, [UI(18 + col * 174), UI(58 + row * 28)], [UI(170), UI(24)], Fire_Table[i].name, ""))
			sendevent("Transport", "f", i);
		n++;
	}

	sui_text([UI(18), UI(72 + rows * 28)], MENU_TEXT_SMALL, sprintf("%g mana, %g seconds. Moving or being hurt stops it.", TRANSPORT_MANA, TRANSPORT_CAST_TIME), MENU_TEXT_2, 1, 0);
	sui_frame_9slice([0, 0], size, UI(36));
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (my_button("transport_close", [UI(292), UI(84 + rows * 28)], [UI(70), UI(24)], "Close", ""))
		sendevent("ShutDownMenus", "");
	sui_pop_frame();
};
