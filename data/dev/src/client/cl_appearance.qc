// Skin / hair colour (2026-12-15), eye colour (2026-12-26), hair style (2026-12-27): the swatch picker, a live preview and the barber window.
//
// The look is three palette indexes (enums.qc: APPEARANCE_SKINS / _HAIRS / _EYES, index 0 = natural). They reach the
// shader as .glowmod (Appearance_Glowmod): glsl/tremor_body.glsl recolours the texels that textures/tremor_body_mask_*.png
// marks as skin (R), hair (G) or iris (B).
// The hair itself is a model on the bald body (Hair_SkinnedModel, cl_customdefs.qc), picked by HAIRSTYLE_* in enums.qc.
//   * creation screen: an Appearance tab of the create panel (cl_login.qc) draws the swatches, the shared doll preview shows the
//     result, and the indexes go out with CreateCharacter;
//   * later: a barber NPC (map key "type" "3") has a Barber button in its dialogue, which opens this window (MENU_BARBER).
//     The server (sv_appearance.qc) checks everything and takes the gold.

void(entity e) Anim_Orthonormalize; // cl_anim.qc: undo matrix-lerp axis shrink

float appearance_skin; // what the picker currently shows (creation screen and barber window)
float appearance_hair;
float appearance_eyes;
float appearance_style; // HAIRSTYLE_*, with the beard or make-up in it (FACE_PACK, enums.qc)
float appearance_female; // the gender appearance_style was picked for (creation screen)
float app_spin; // cltime the preview's full turn started: a new hair style is shown from all sides once
float barber_price; // gold, from CSQC_BARBER_INFO when the window opens
float barber_price_seen; // FALSE until that packet arrives: Apply stays disabled (global initializers are const in QuakeC)
float barber_seen; // time the barber window was last drawn: a gap means it was closed, so it starts from the current look again

// the 3D preview
entity app_prev;
entity app_prev_hair;
entity app_prev_face;
float app_prev_female;

void() Hair_Precache =
{
	float i, g;
	string f;

	for (i = 1; i < APPEARANCE_STYLES; i++)
	{
		for (g = 0; g < 2; g++)
		{
			f = strcat("models/hair_", Appearance_StyleFile(i), g ? "_f" : "_m");
			precache_model(strcat(f, ".glb"));
			if (Appearance_StyleHangs(i))
				precache_model(strcat(f, "_h.glb"));
		}
	}
	for (i = 1; i < APPEARANCE_FACES; i++)
		for (g = 0; g < 2; g++)
			precache_model(strcat("models/face_", Appearance_FaceFile(i, g), g ? "_f.glb" : "_m.glb"));
};

// ------------------------------------------------------------------------------------------------
// preview: head and shoulders of the body model, slowly turning, with the chosen colours
// ------------------------------------------------------------------------------------------------
void(vector pos, vector size, float female, float skin, float hair, float eyes, float style) Appearance_DrawPreview =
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
	// (only its first second, to and fro: later in the clip the head turns away and nods, and one sees no beard and no make-up)
	app_prev.frame1time = 0.5 - 0.5 * cos(time * 0.9);
	if (app_prev.skeletonindex)
	{
		skel_build(app_prev.skeletonindex, app_prev, app_prev.modelindex, 0, 0, 0, 1);
		Anim_Orthonormalize(app_prev);
	}

	setorigin(app_prev, '0 0 0');
	float turn = (cltime - app_spin) / 5;
	if (turn >= 0 && turn < 1)
		turn = 360 * turn * turn * (3 - 2 * turn); // once round after a new hair style
	else
		turn = 0;
	app_prev.angles = [0, 180 + 30 * sin(time * 0.8) + turn, 0]; // models face +X, the camera looks along +X from the front: 180 faces it
	app_prev.glowmod = Appearance_Glowmod(skin, hair, eyes);

	// Camera: measured from the posed skeleton, so it doesn't depend on the model scale. The head bone's height is
	// the reference; the window shows 0.24 of it, centred just above the head bone (face and hair, shoulders at
	// the bottom edge). VF_AFOV is the vertical field of view
	// for a portrait box (scr_fov_mode 0), so the picture is 2 * d * tan(12.5 deg) = 0.4434 * d units tall.
	float headz = 48;
	float heady = 0; // the idle stance leans to one side: follow the head, or half the face is out of the window
	float headx = 0;
	float tag = gettagindex(app_prev, "mixamorig:Head");
	if (tag > 0)
	{
		vector hp = gettaginfo(app_prev, tag);
		if (hp_z > 20 && hp_z < 120)
		{
			headz = hp_z;
			heady = hp_y;
			headx = hp_x;
		}
	}
	// tuning in the console, if the framing looks off: tremor_appearance_zoom (1 = default, 2 = twice as far) and
	// tremor_appearance_lift (fraction of the head height, + moves the picture up). Unset cvars read 0 here.
	float zoom = cvar("tremor_appearance_zoom");
	if (zoom <= 0)
		zoom = 1;
	// (a little further back than for the colours alone, so a mohawk and long hair fit)
	float dist = 0.285 * headz / 0.4434 * zoom;
	float centrez = headz * (1.02 + cvar("tremor_appearance_lift"));

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	vector sp = pos;
	sui_transform_box(sp, size); // to screen coordinates

	clearscene();
	setviewprop(VF_MIN, sp);
	setviewprop(VF_SIZE, size);
	setviewprop(VF_DRAWWORLD, FALSE);
	setviewprop(VF_ANGLES, '0 0 0');
	setviewprop(VF_AFOV, 25);
	setviewprop(VF_ORIGIN, [headx - dist, heady, centrez]);
	addentity(app_prev);
	string hair_mdl = Hair_SkinnedModel(app_prev.modelindex, style, "");
	if (hair_mdl != "")
	{
		if (!app_prev_hair)
		{
			app_prev_hair = spawn();
			app_prev_hair.drawflags = 7;
			app_prev_hair.abslight = 500;
		}
		app_prev_hair.glowmod = app_prev.glowmod;
		if (Armor_Pose(app_prev_hair, app_prev, hair_mdl, ""))
			addentity(app_prev_hair);
	}
	string face_mdl = Face_SkinnedModel(app_prev.modelindex, style, "");
	if (face_mdl != "")
	{
		if (!app_prev_face)
		{
			app_prev_face = spawn();
			app_prev_face.drawflags = 7;
			app_prev_face.abslight = 500;
		}
		app_prev_face.glowmod = app_prev.glowmod;
		if (Armor_Pose(app_prev_face, app_prev, face_mdl, ""))
			addentity(app_prev_face);
	}
	renderscene();
};

// ------------------------------------------------------------------------------------------------
// swatches: 12 skin tones, 16 hair colours, 12 eye colours. Edits appearance_skin / appearance_hair / appearance_eyes.
// pos is inside the current frame (START aligned).
//   wide:  one row each, for the creation panel: UI(304) x UI(APPEARANCE_SWATCHES_H)
//   else:  two rows each, for the barber window: UI(184) x UI(253)
// Both have the hair style and the beard or make-up on top: < name >.
// ------------------------------------------------------------------------------------------------
#define APPEARANCE_SWATCHES_H 126

#define APP_SKIN 0
#define APP_HAIR 1
#define APP_EYES 2

vector(float kind, float i, float female) Appearance_RGB =
{
	if (kind == APP_SKIN)
		return Appearance_SkinRGB(i, female);
	if (kind == APP_HAIR)
		return Appearance_HairRGB(i, female);
	return Appearance_EyeRGB(i, female);
};

string(float kind, float i) Appearance_Name =
{
	if (kind == APP_SKIN)
		return strcat("Skin: ", Appearance_SkinName(i));
	if (kind == APP_HAIR)
		return strcat("Hair: ", Appearance_HairName(i));
	return strcat("Eyes: ", Appearance_EyeName(i));
};

// One group: the label and count swatches, cols in a row. Returns the picked index (cur if nothing was clicked).
float(vector pos, float kind, float count, float cols, float cur, float sw, float gap, float female, string idpre) Appearance_SwatchGroup =
{
	float i, cx, cy, x, y;
	float hov = -1;
	string id;

	for (i = 0; i < count; i++)
	{
		cy = floor(i / cols);
		cx = i - cy * cols;
		x = pos_x + cx * (sw + gap);
		y = pos_y + UI(13) + cy * (sw + gap);
		id = strcat(idpre, ftos(i));
		if (my_button(id, [x, y], [sw, sw], "", ""))
		{
			cur = i;
			localsound("menu/menu_next.wav");
		}
		if (sui_is_hovered(id))
			hov = i;
		sui_fill([x + UI(2), y + UI(2)], [sw - UI(4), sw - UI(4)], Appearance_RGB(kind, i, female), 1, 0);
		if (i == cur)
			sui_border_box([x - UI(1), y - UI(1)], [sw + UI(2), sw + UI(2)], 2, '1 1 1', 1, 0);
	}
	if (hov < 0)
		hov = cur;
	sui_text([pos_x, pos_y], MENU_TEXT_SMALL, Appearance_Name(kind, hov), MENU_TEXT_MEDIUM, 1, 0);
	return cur;
};

// Hair style (kind 0), beard or make-up (kind 1): < name >, wraps round. Anything wrong in appearance_style can't be drawn, so it needs no check here.
void(vector pos, float width, float female, string idpre, float kind) Appearance_StyleRow =
{
	float bw = UI(24);
	float bh = UI(20);
	float step = 0;
	float count = kind ? APPEARANCE_FACES : APPEARANCE_STYLES;
	float hair = Appearance_Hair(appearance_style);
	float face = Appearance_Face(appearance_style);

	if (my_button(strcat(idpre, kind ? "_face_prev" : "_style_prev"), pos, [bw, bh], "<", ""))
		step = count - 1;
	if (my_button(strcat(idpre, kind ? "_face_next" : "_style_next"), [pos_x + width - bw, pos_y], [bw, bh], ">", ""))
		step = 1;
	if (step)
	{
		if (kind)
			face = (face + step) % count;
		else
		{
			hair = (hair + step) % count;
			app_spin = cltime; // all round once; a face is looked at from the front
		}
		appearance_style = hair + face * FACE_PACK;
		localsound("menu/menu_next.wav");
	}
	sui_fill([pos_x + bw + UI(3), pos_y], [width - 2 * bw - UI(6), bh], MENU_BG_DARK, 0.75, 0);
	string txt = kind ? Appearance_FaceName(face, female) : Appearance_StyleName(hair, female);
	float w = stringwidth(txt, TRUE, MENU_TEXT_SMALL);
	sui_text([pos_x + (width - w) * 0.5, pos_y + (bh - MENU_TEXT_SMALL_y) * 0.5], MENU_TEXT_SMALL, txt, MENU_TEXT_MEDIUM, 1, 0);
};

void(vector pos, float female, string idpre, float wide) Appearance_DrawSwatches =
{
	float sw = UI(20);
	float gap = UI(3);
	float step = UI(13) + 2 * (sw + gap) + UI(8);
	float skincols = 6;
	float haircols = 8;

	if (wide)
	{
		sw = UI(17);
		gap = UI(2);
		step = UI(34);
		skincols = APPEARANCE_SKINS;
		haircols = APPEARANCE_HAIRS;
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	// hair, and the beard or make-up: side by side on the creation panel, one below the other at the barber
	Appearance_StyleRow(pos, wide ? UI(152) : UI(184), female, idpre, 0);
	if (!wide)
		pos_y += UI(23);
	Appearance_StyleRow(wide ? [pos_x + UI(156), pos_y] : pos, wide ? UI(152) : UI(184), female, idpre, 1);
	pos_y += wide ? UI(25) : UI(28);
	appearance_skin = Appearance_SwatchGroup(pos, APP_SKIN, APPEARANCE_SKINS, skincols, appearance_skin, sw, gap, female, strcat(idpre, "_skin"));
	pos_y += step;
	appearance_hair = Appearance_SwatchGroup(pos, APP_HAIR, APPEARANCE_HAIRS, haircols, appearance_hair, sw, gap, female, strcat(idpre, "_hair"));
	pos_y += step;
	appearance_eyes = Appearance_SwatchGroup(pos, APP_EYES, APPEARANCE_EYES, skincols, appearance_eyes, sw, gap, female, strcat(idpre, "_eyes"));
};

// ------------------------------------------------------------------------------------------------
// creation screen (cl_login.qc): its Appearance tab calls Appearance_DrawSwatches; the model preview on the right is the
// shared doll (cl_hud_doll.qc) with doll_skin / doll_hair set from the picker. Fresh start each time the screen opens.
// ------------------------------------------------------------------------------------------------
void() Appearance_ResetCreate =
{
	appearance_female = FALSE;
	appearance_style = Appearance_DefaultStyle(FALSE);
	appearance_skin = 0;
	appearance_hair = 0;
	appearance_eyes = 0;
};

// The other gender was picked: its own starting hair, unless a style was chosen already
void(float female) Appearance_FollowGender =
{
	if (female == appearance_female)
		return;
	appearance_style = Appearance_Hair(appearance_style); // his beard is no make-up
	if (appearance_style == Appearance_DefaultStyle(appearance_female))
		appearance_style = Appearance_DefaultStyle(female);
	appearance_female = female;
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

	vector size = [UI(352), UI(366)];
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.75, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, UI(8)], MENU_TEXT_LARGE, "Barber", MENU_TEXT_MEDIUM, 1, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	vector bpos = [UI(14), UI(48)];
	vector bsize = [UI(120), UI(247)];
	sui_fill(bpos, bsize, MENU_BG_DARK, 0.75, 0);
	Appearance_DrawPreview(bpos, bsize, female, appearance_skin, appearance_hair, appearance_eyes, appearance_style);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_border_box(bpos, bsize, 2, MENU_BORDER, 0.3, 0);

	Appearance_DrawSwatches([UI(148), UI(48)], female, "barber", FALSE);

	// price, your gold
	float same = (localplayer && appearance_skin == localplayer.skintone && appearance_hair == localplayer.haircolor && appearance_eyes == localplayer.eyecolor && appearance_style == localplayer.hairstyle);
	string pricetxt = "A new look is free";
	if (!barber_price_seen)
		pricetxt = "Asking the price...";
	else if (barber_price > 0)
		pricetxt = strcat("A new look costs ^3", ftos(barber_price), "^7 gold");
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([UI(148), UI(305)], MENU_TEXT_SMALL, pricetxt, MENU_TEXT_MEDIUM, 1, 0);
	sui_text([UI(148), UI(317)], MENU_TEXT_SMALL, strcat("Your gold: ^3", ftos(gold)), MENU_TEXT_MEDIUM, 1, 0);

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
		sendevent("BarberApply", "ffff", appearance_skin, appearance_hair, appearance_eyes, appearance_style);

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (my_button("barber_close", [UI(-6), UI(6)], [UI(16), UI(16)], "X", ""))
		sendevent("ShutDownMenus", "");

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_frame_9slice([0, 0], size, UI(14));
	sui_pop_frame();
};
