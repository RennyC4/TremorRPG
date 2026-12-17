// Skin / hair colour (2026-12-15): the swatch picker, a live preview and the barber window.
//
// The look is two palette indexes (enums.qc: APPEARANCE_SKINS / APPEARANCE_HAIRS, index 0 = natural). They reach the
// shader as .glowmod (Appearance_Glowmod): glsl/tremor_body.glsl recolours the texels that textures/tremor_body_mask_*.png
// marks as skin (R) or hair (G).
//   * creation screen: an Appearance tab of the create panel (cl_login.qc) draws the swatches, the shared doll preview shows the
//     result, and the indexes go out with CreateCharacter;
//   * later: a barber NPC (map key "type" "3") has a Barber button in its dialogue, which opens this window (MENU_BARBER).
//     The server (sv_appearance.qc) checks everything and takes the gold.

void(entity e) Anim_Orthonormalize; // cl_anim.qc: undo matrix-lerp axis shrink

float appearance_skin; // what the picker currently shows (creation screen and barber window)
float appearance_hair;
float barber_price; // gold, from CSQC_BARBER_INFO when the window opens
float barber_price_seen; // FALSE until that packet arrives: Apply stays disabled (global initializers are const in QuakeC)
float barber_seen; // time the barber window was last drawn: a gap means it was closed, so it starts from the current look again

// the 3D preview
entity app_prev;
float app_prev_female;

// ------------------------------------------------------------------------------------------------
// preview: head and shoulders of the body model, slowly turning, with the chosen colours
// ------------------------------------------------------------------------------------------------
void(vector pos, vector size, float female, float skin, float hair) Appearance_DrawPreview =
{
	string mdl = "models/player_m.glb";
	if (female)
		mdl = "models/player_f.glb";

	if (!app_prev)
	{
		app_prev = spawn();
		app_prev.drawflags = 7; // override engine lighting, like the paper doll
		app_prev.abslight = 500;
	}
	if (app_prev.model != mdl) // first time, or the gender changed: bones belong to the model
	{
		if (app_prev.skeletonindex)
		{
			skel_delete(app_prev.skeletonindex);
			app_prev.skeletonindex = 0;
		}
		precache_model(mdl);
		setmodel(app_prev, mdl);
		app_prev.skeletonindex = skel_create(app_prev.modelindex);
		app_prev.frame = frameforname(app_prev.modelindex, "Idle");
		app_prev.frame1time = 0;
		app_prev_female = female;
	}
	if (!app_prev.modelindex)
		return;

	// the same idle clip as the paper doll (full rate for both genders, like Doll_DrawScene), turning gently so the hair
	// can be judged from the sides too
	app_prev.frame1time += frametime;
	if (app_prev.skeletonindex)
	{
		skel_build(app_prev.skeletonindex, app_prev, app_prev.modelindex, 0, 0, 0, 1);
		Anim_Orthonormalize(app_prev);
	}

	setorigin(app_prev, '0 0 0');
	app_prev.angles = [0, 180 + 30 * sin(time * 0.8), 0]; // models face +X, the camera looks along +X from the front: 180 faces it
	app_prev.glowmod = Appearance_Glowmod(skin, hair);

	// Camera: measured from the posed skeleton, so it doesn't depend on the model scale. The head bone's height is
	// the reference; the window shows 0.24 of it, centred just above the head bone (face and hair, shoulders at
	// the bottom edge). VF_AFOV is the vertical field of view
	// for a portrait box (scr_fov_mode 0), so the picture is 2 * d * tan(12.5 deg) = 0.4434 * d units tall.
	float headz = 48;
	float tag = gettagindex(app_prev, "mixamorig:Head");
	if (tag > 0)
	{
		vector hp = gettaginfo(app_prev, tag);
		if (hp_z > 20 && hp_z < 120)
			headz = hp_z;
	}
	// tuning in the console, if the framing looks off: tremor_appearance_zoom (1 = default, 2 = twice as far) and
	// tremor_appearance_lift (fraction of the head height, + moves the picture up). Unset cvars read 0 here.
	float zoom = cvar("tremor_appearance_zoom");
	if (zoom <= 0)
		zoom = 1;
	float dist = 0.24 * headz / 0.4434 * zoom;
	float centrez = headz * (1.035 + cvar("tremor_appearance_lift"));

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	vector sp = pos;
	sui_transform_box(sp, size); // to screen coordinates

	clearscene();
	setviewprop(VF_MIN, sp);
	setviewprop(VF_SIZE, size);
	setviewprop(VF_DRAWWORLD, FALSE);
	setviewprop(VF_ANGLES, '0 0 0');
	setviewprop(VF_AFOV, 25);
	setviewprop(VF_ORIGIN, [-dist, 0, centrez]);
	addentity(app_prev);
	renderscene();
};

// ------------------------------------------------------------------------------------------------
// swatches: 12 skin tones and 16 hair colours. Edits appearance_skin / appearance_hair.
// pos is inside the current frame (START aligned). Needs about UI(184) x UI(126).
// ------------------------------------------------------------------------------------------------
void(vector pos, float female, string idpre) Appearance_DrawSwatches =
{
	float sw = UI(20);
	float gap = UI(3);
	float i, cx, cy, x, y, hov;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	// ---- skin: 2 rows of 6 ----
	hov = -1;
	for (i = 0; i < APPEARANCE_SKINS; i++)
	{
		cy = floor(i / 6);
		cx = i - cy * 6;
		x = pos_x + cx * (sw + gap);
		y = pos_y + UI(13) + cy * (sw + gap);
		if (my_button(strcat(idpre, "_skin", ftos(i)), [x, y], [sw, sw], "", ""))
		{
			appearance_skin = i;
			localsound("menu/menu_next.wav");
		}
		if (sui_is_hovered(strcat(idpre, "_skin", ftos(i))))
			hov = i;
		sui_fill([x + UI(2), y + UI(2)], [sw - UI(4), sw - UI(4)], Appearance_SkinRGB(i, female), 1, 0);
		if (i == appearance_skin)
			sui_border_box([x - UI(1), y - UI(1)], [sw + UI(2), sw + UI(2)], 2, '1 1 1', 1, 0);
	}
	if (hov < 0)
		hov = appearance_skin;
	sui_text([pos_x, pos_y], MENU_TEXT_SMALL, strcat("Skin: ", Appearance_SkinName(hov)), MENU_TEXT_MEDIUM, 1, 0);

	// ---- hair: 2 rows of 8 ----
	float hy0 = pos_y + UI(13) + 2 * (sw + gap) + UI(8);
	hov = -1;
	for (i = 0; i < APPEARANCE_HAIRS; i++)
	{
		cy = floor(i / 8);
		cx = i - cy * 8;
		x = pos_x + cx * (sw + gap);
		y = hy0 + UI(13) + cy * (sw + gap);
		if (my_button(strcat(idpre, "_hair", ftos(i)), [x, y], [sw, sw], "", ""))
		{
			appearance_hair = i;
			localsound("menu/menu_next.wav");
		}
		if (sui_is_hovered(strcat(idpre, "_hair", ftos(i))))
			hov = i;
		sui_fill([x + UI(2), y + UI(2)], [sw - UI(4), sw - UI(4)], Appearance_HairRGB(i, female), 1, 0);
		if (i == appearance_hair)
			sui_border_box([x - UI(1), y - UI(1)], [sw + UI(2), sw + UI(2)], 2, '1 1 1', 1, 0);
	}
	if (hov < 0)
		hov = appearance_hair;
	sui_text([pos_x, hy0], MENU_TEXT_SMALL, strcat("Hair: ", Appearance_HairName(hov)), MENU_TEXT_MEDIUM, 1, 0);
};

// ------------------------------------------------------------------------------------------------
// creation screen (cl_login.qc): its Appearance tab calls Appearance_DrawSwatches; the model preview on the right is the
// shared doll (cl_hud_doll.qc) with doll_skin / doll_hair set from the picker. Fresh start each time the screen opens.
// ------------------------------------------------------------------------------------------------
void() Appearance_ResetCreate =
{
	appearance_skin = 0;
	appearance_hair = 0;
};

// ------------------------------------------------------------------------------------------------
// the barber window (MENU_BARBER)
// ------------------------------------------------------------------------------------------------
void() User_BarberScreen =
{
	float female = (getstats(STAT_GENDER) == "Female");
	float gold = getstatf(STAT_GOLD);

	barber_seen = time; // picker + price are initialised by the CSQC_BARBER_INFO handler (cl_main.qc)

	drawfill('0 0', [g_width, g_height], '0 0 0', 0.65);

	vector size = [UI(352), UI(232)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.75, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(8)], MENU_TEXT_LARGE, "Barber", MENU_TEXT_MEDIUM, 1, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	vector bpos = [UI(14), UI(40)];
	vector bsize = [UI(120), UI(130)];
	sui_fill(bpos, bsize, MENU_BG_DARK, 0.75, 0);
	Appearance_DrawPreview(bpos, bsize, female, appearance_skin, appearance_hair);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_border_box(bpos, bsize, 2, MENU_BORDER, 0.3, 0);

	Appearance_DrawSwatches([UI(148), UI(40)], female, "barber");

	// price, your gold
	float same = (localplayer && appearance_skin == localplayer.skintone && appearance_hair == localplayer.haircolor);
	string pricetxt = "A new look is free";
	if (!barber_price_seen)
		pricetxt = "Asking the price...";
	else if (barber_price > 0)
		pricetxt = strcat("A new look costs ^3", ftos(barber_price), "^7 gold");
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(148), UI(172)], MENU_TEXT_SMALL, pricetxt, MENU_TEXT_MEDIUM, 1, 0);
	sui_text([UI(148), UI(184)], MENU_TEXT_SMALL, strcat("Your gold: ^3", ftos(gold)), MENU_TEXT_MEDIUM, 1, 0);

	// buttons
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	if (my_button("barber_back", [UI(10), UI(-10)], [UI(70), UI(22)], "Back", ""))
		sendevent("PlayerBarberBack", "");

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	string applytxt = "Apply";
	if (same)
		applytxt = "No change";
	else if (gold < barber_price)
		applytxt = "Too expensive";
	if (my_button("barber_apply", [UI(-10), UI(-10)], [UI(100), UI(22)], applytxt, "") && !same && barber_price_seen && gold >= barber_price)
		sendevent("BarberApply", "ff", appearance_skin, appearance_hair);

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("barber_close", [UI(-6), UI(6)], [UI(16), UI(16)], "X", ""))
		sendevent("ShutDownMenus", "");

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_frame_9slice([0, 0], size, UI(14));
	sui_pop_frame();
};
