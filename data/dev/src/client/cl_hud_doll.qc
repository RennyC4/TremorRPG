//
// 3D Character portrait
//
// Draw_3DPDoll(pos, turn_rate) is the character screen paper doll (gear
// from the doll_* globals, synced from the local player in Player_Think,
// cl_player.qc). It is also shown by the inventory and magic screens via
// UI_DrawPlayerSummary (cl_hud.qc).
// Draw_3DPDollPreview(...) is the same doll parameterized for the character
// select / create screens (cl_login.qc, 2026-12-15), where there is no local
// player yet: gender and gear come from the character-list packet instead.
// Both share the one doll entity; whichever drew last owns its pose/gear, and
// Player_Think re-syncs the doll_* globals once back in the world.
//

void(entity e) Anim_TwoHandsDoll; // cl_anim.qc
void(entity e) Anim_Orthonormalize; // cl_anim.qc: undo matrix-lerp axis shrink

void(entity ent, vector pos, vector canvas_size, float zoom, float cam_z) entdraw =
{
    vector pad = [UI(4), UI(4)];

    vector vp_min = pos + pad;
    vector vp_size = canvas_size - pad * 2;

    setviewprop(VF_MIN, vp_min);
    setviewprop(VF_SIZE, vp_size);

    setviewprop(VF_DRAWWORLD, FALSE);
    setviewprop(VF_ANGLES, '0 0 0');
    setviewprop(VF_AFOV, 25);
    setviewprop(VF_ORIGIN, [zoom, 0, cam_z]);

    //addentity(ent);
};

entity doll;
string doll_weapon;
string doll_offhand;
string doll_armor;
string doll_helmet;
string doll_greaves;
string doll_cape;
string doll_boots;
string doll_shoulders;
string doll_gloves;
string doll_gender; // "Male" / "Female" body currently on the doll, "" before first draw
float doll_helmet_visible; // preview honours the character's Show Helmet preference
float doll_skin; // skin / hair palette indexes (enums.qc) the doll is drawn with: set by whoever draws it
float doll_eyes;
float doll_style; // hair style
float doll_hair; // (character screen: the local player, select / create screens: the character shown)

// Empty-slot sentinels are inconsistent in the save data ("" / "None" /
// "Empty" / "Unarmed" / "Plain Clothes" depending on slot), so every slot
// check goes through here instead of comparing against one spelling.
float(string itemname) Doll_SlotEmpty =
{
	if (itemname == "")
		return TRUE;
	if (itemname == "None")
		return TRUE;
	if (itemname == "Empty")
		return TRUE;
	if (itemname == "Unarmed")
		return TRUE;
	if (itemname == "Plain Clothes")
		return TRUE;
	return FALSE;
};

entity() Doll_SpawnAttachment =
{
	entity att = spawn();
	att.owner = doll;
	att.drawflags = 7; // override engine lighting
	att.abslight = 500; // new lighting level
	return att;
};

// Remove a doll attachment outright, mirroring the in-world unequip path
// (Skeleton_ObjectDraw, cl_player.qc). Keeping the entity and clearing it
// with setmodel(__NULL__) left the skinned pieces and the cape invisible
// after a trip to the create screen and back (2026-12-15): Armor_Pose and
// the cape block only call setmodel when the entity's .model name differs
// from the wanted model, and a NULL-cleared entity does not reliably
// re-set, so the piece never came back. A fresh spawn on re-equip always
// works. Skinned pieces share the doll's skeleton object: detach it, never
// delete it through the attachment. Cloth pieces own theirs: release it.
entity(entity att, float cloth) Doll_RemoveAttachment =
{
	if (att)
	{
		if (cloth)
			Cloth_Release(att);
		att.skeletonindex = 0;
		remove(att);
	}
	return world;
};

void() Doll_ObjectDraw =
{
	vector org, ang, offset;
	string gender = doll_gender;
	string lname;
	float is_arrow;
	float matched;

	if (!doll.skeletonindex)
	{
		doll.skeletonindex = skel_create(doll.modelindex);
		doll.frame = frameforname(doll.modelindex, "Idle");
	}
	skel_build(doll.skeletonindex, doll, doll.modelindex, 0, 0, 0, 1);
	Anim_Orthonormalize(doll);
	if (Is_Maul(doll_weapon))
		Anim_TwoHandsDoll(doll); // both hands on the haft

	//
	// draw weapon
	//

	if (!Doll_SlotEmpty(doll_weapon))
	{
		if (!doll.weapon_vfx)
			doll.weapon_vfx = Doll_SpawnAttachment();

		lname = string_tolower(doll_weapon); // case insensitivity
		matched = FALSE;

		// Misc
		if (doll_weapon == "Hatchet")
		{
			setmodel(doll.weapon_vfx, "models/hatchet0.glb");
			matched = TRUE;
		}
		if (doll_weapon == "Mining Pick")
		{
			setmodel(doll.weapon_vfx, "models/pick0.glb");
			matched = TRUE;
		}
		if (doll_weapon == "Fishing Rod")
		{
			setmodel(doll.weapon_vfx, "models/fishrod.glb");
			matched = TRUE;
		}

		// Swords
		if (doll_weapon == "Broken Sword")
		{
			setmodel(doll.weapon_vfx, "models/sword0.glb");
			matched = TRUE;
		}
		if (doll_weapon == "Short Sword" || doll_weapon == "Iron Sword" || doll_weapon == "Steel Sword" || doll_weapon == "Mithril Sword" || doll_weapon == "Sunstone Sword" || doll_weapon == "Drowned Sword" || doll_weapon == "Sunless Sword" || doll_weapon == "Titan Sword" || doll_weapon == "Aether Sword" || doll_weapon == "Harrow Sword" || doll_weapon == "Nightsteel Sword" || doll_weapon == "Bloodforged Sword" || doll_weapon == "Minute Hand" || doll_weapon == "Cinderfang Sword" || doll_weapon == "Ascendant Sword")
		{
			setmodel(doll.weapon_vfx, Gear_HandModel(doll_weapon, "sword", "models/sword1.glb"));
			matched = TRUE;
		}

		// Daggers
		if (doll_weapon == "Rusty Dagger" || doll_weapon == "Iron Dagger" || doll_weapon == "Steel Dagger" || doll_weapon == "Mithril Dagger" || doll_weapon == "Sunstone Dagger" || doll_weapon == "Drowned Dagger" || doll_weapon == "Sunless Dagger" || doll_weapon == "Titan Dagger" || doll_weapon == "Aether Dagger" || doll_weapon == "Harrow Dagger" || doll_weapon == "Nightsteel Dagger" || doll_weapon == "Bloodforged Dagger" || doll_weapon == "Mircalla Dagger" || doll_weapon == "Ascendant Dagger")
		{
			setmodel(doll.weapon_vfx, Gear_HandModel(doll_weapon, "dagger", "models/dagger0.glb"));
			matched = TRUE;
		}

		// Whips
		if (Is_Whip(doll_weapon))
		{
			setmodel(doll.weapon_vfx, Gear_HandModel(doll_weapon, "whip", "models/whip0.glb"));
			matched = TRUE;
		}

		if (Is_Maul(doll_weapon))
		{
			setmodel(doll.weapon_vfx, Gear_HandModel(doll_weapon, "maul", "models/maul0.glb"));
			matched = TRUE;
		}

		// Clubs
		if (doll_weapon == "Wood Club")
		{
			setmodel(doll.weapon_vfx, "models/club0.glb");
			matched = TRUE;
		}

		// Arrows
		is_arrow = (strstrofs(lname, "arrow", 0) != -1);
		if (is_arrow) // check if this is an arrow-type item
		{
			setmodel(doll.weapon_vfx, "models/quiver.glb");
			matched = TRUE;
		}

		// Unknown weapon: clear the model instead of leaving the previous
		// character's weapon in this character's hand (select screen switch)
		if (!matched)
			setmodel(doll.weapon_vfx, __NULL__);

		doll.weapon_vfx.colormod = Gear_Tint(doll_weapon); // every weapon, not just mauls: resets after a swap

		//
		// Draw it
		//
		if (is_arrow) // check if this is an arrow-type item
			org = gettaginfo(doll, gettagindex(doll, "mixamorig:Spine1"));
		else
			org = gettaginfo(doll, gettagindex(doll, "mixamorig:RightHand"));

		offset = '0 0 0';  // offset relative to the bone
		if (gender == "Female")
			offset = '0 10 0';

		// local offset into world space
		org += v_forward * offset_x;
		org += v_right   * offset_y;
		org += v_up      * offset_z;
		doll.weapon_vfx.origin = org;

		// angles
		ang = vectoangles(v_forward, v_up);
		doll.weapon_vfx.angles = ang;
	}
	else
	{
		if (doll.weapon_vfx)
			setmodel(doll.weapon_vfx, __NULL__);
	}

	//
	// draw offhand
	//

	if (!Doll_SlotEmpty(doll_offhand))
	{
		if (!doll.offhand_vfx)
			doll.offhand_vfx = Doll_SpawnAttachment();

		matched = FALSE;

		// Shields
		if (doll_offhand == "Broken Buckler")
		{
			setmodel(doll.offhand_vfx, "models/shield0.glb");
			matched = TRUE;
		}
		if (doll_offhand == "Flimsy Buckler" || doll_offhand == "Iron Shield" || doll_offhand == "Steel Shield" || doll_offhand == "Mithril Shield" || doll_offhand == "Sunstone Shield" || doll_offhand == "Drowned Shield" || doll_offhand == "Sunless Shield" || doll_offhand == "Titan Shield" || doll_offhand == "Aether Shield" || doll_offhand == "Harrow Shield" || doll_offhand == "Nightsteel Shield" || doll_offhand == "Bloodforged Shield" || doll_offhand == "Stakewall Shield" || doll_offhand == "Ascendant Shield")
		{
			setmodel(doll.offhand_vfx, Gear_HandModel(doll_offhand, "shield", "models/shield1.glb"));
			matched = TRUE;
		}

		// Bows
		if (doll_offhand == "Short Bow" || doll_offhand == "Long Bow" || doll_offhand == "Mithril Bow" || doll_offhand == "Sunstone Bow" || doll_offhand == "Titan Bow" || doll_offhand == "Aether Bow" || doll_offhand == "Harrow Bow" || doll_offhand == "Nightsteel Bow" || doll_offhand == "Bloodforged Bow" || doll_offhand == "Starfall Bow" || doll_offhand == "Ascendant Bow")
		{
			setmodel(doll.offhand_vfx, Gear_HandModel(doll_offhand, "bow", "models/bow0.glb"));
			matched = TRUE;
		}

		if (!matched)
			setmodel(doll.offhand_vfx, __NULL__);
		doll.offhand_vfx.colormod = Gear_Tint(doll_offhand); // shields too, and reset after a swap

		org = gettaginfo(doll, gettagindex(doll, "mixamorig:LeftHand"));
		offset = '0 0 0';  // offset relative to the bone

		// local offset into world space
		org += v_forward * offset_x;
		org += v_right   * offset_y;
		org += v_up      * offset_z;

		doll.offhand_vfx.origin = org;

		// angles
		ang = vectoangles(v_forward, v_up);
		doll.offhand_vfx.angles = ang;
	}
	else
	{
		if (doll.offhand_vfx)
			setmodel(doll.offhand_vfx, __NULL__);
	}

	//
	// draw armor
	//

	if (!Doll_SlotEmpty(doll_armor))
	{
		if (!doll.armor_vfx)
			doll.armor_vfx = Doll_SpawnAttachment();
		// The armor is skinned to the doll's skeleton: posed in Doll_DrawScene (Armor_Pose),
		// after the doll has turned for this frame
	}
	else
		doll.armor_vfx = Doll_RemoveAttachment(doll.armor_vfx, FALSE);

	//
	// Draw helmet (hidden when the character's Show Helmet preference is off;
	// the character screen passes TRUE, so it keeps showing the helmet there)
	//

	if (!Doll_SlotEmpty(doll_helmet) && doll_helmet_visible)
	{
		if (!doll.helmet_vfx)
			doll.helmet_vfx = Doll_SpawnAttachment();

		org = gettaginfo(doll, gettagindex(doll, "mixamorig:Head"));
		offset = '0 0 0';  // offset relative to the bone
		doll.helmet_vfx.scale = 1; // reset: the female hood scale must not stick to the next character
		matched = FALSE;

		//
		// Models to draw
		//

		if (Helmet_ModelPath(doll_helmet) != "")
		{
			setmodel(doll.helmet_vfx, Helmet_GearModel(doll_helmet, gender == "Female"));
			doll.helmet_vfx.colormod = Gear_Tint(doll_helmet);
			matched = TRUE;
			if (gender == "Female")
			{
				if (doll_helmet == "Bandit Hood")
				{
					doll.helmet_vfx.scale = 0.935;
					offset = '0.95 0 -2.5';  // offset relative to the bone
				}
				else
					offset = '0.3 0 -0.3';
			}
		}

		if (!matched)
			setmodel(doll.helmet_vfx, __NULL__);

		// local offset into world space
		org += v_forward * offset_x;
		org += v_right   * offset_y;
		org += v_up      * offset_z;

		doll.helmet_vfx.origin = org;

		// angles
		ang = vectoangles(v_forward, v_up);
		doll.helmet_vfx.angles = ang;

		// cloth: no wind in here, the doll turning sways it (cl_cloth.qc)
		if (doll_helmet == "Bandit Hood")
			Cloth_HoodUpdate(doll.helmet_vfx, org, v_forward, v_right, v_up, doll.helmet_vfx.scale, CLOTH_F_ALWAYS);
		else
			Cloth_Release(doll.helmet_vfx);
	}
	else
	{
		if (doll.helmet_vfx)
		{
			Cloth_Release(doll.helmet_vfx);
			setmodel(doll.helmet_vfx, __NULL__);
			doll.helmet_vfx.scale = 1;
		}
	}

	//
	// greaves / boots / shoulders / gloves: skinned, posed in Doll_DrawScene like the armor
	//

	if (!Doll_SlotEmpty(doll_greaves))
	{
		if (!doll.greaves_vfx)
			doll.greaves_vfx = Doll_SpawnAttachment();
	}
	else
		doll.greaves_vfx = Doll_RemoveAttachment(doll.greaves_vfx, FALSE);

	if (!Doll_SlotEmpty(doll_boots))
	{
		if (!doll.boots_vfx)
			doll.boots_vfx = Doll_SpawnAttachment();
	}
	else
		doll.boots_vfx = Doll_RemoveAttachment(doll.boots_vfx, FALSE);

	if (!Doll_SlotEmpty(doll_shoulders))
	{
		if (!doll.shoulders_vfx)
			doll.shoulders_vfx = Doll_SpawnAttachment();
	}
	else
		doll.shoulders_vfx = Doll_RemoveAttachment(doll.shoulders_vfx, FALSE);

	if (!Doll_SlotEmpty(doll_gloves))
	{
		if (!doll.gloves_vfx)
			doll.gloves_vfx = Doll_SpawnAttachment();
	}
	else
		doll.gloves_vfx = Doll_RemoveAttachment(doll.gloves_vfx, FALSE);

	//
	// cape: cloth simulated, posed in Doll_DrawScene after the doll turns
	//

	if (Cape_Model(doll_cape) != "")
	{
		if (!doll.cape_vfx)
			doll.cape_vfx = Doll_SpawnAttachment();
		if (doll.cape_vfx.model != Cape_Model(doll_cape))
			setmodel(doll.cape_vfx, Cape_Model(doll_cape));
		doll.cape_vfx.colormod = Gear_Tint(doll_cape);
	}
	else
		doll.cape_vfx = Doll_RemoveAttachment(doll.cape_vfx, TRUE);
};

// Shared doll render: pos/size are the viewport rect in screen coordinates
// (already transformed by the caller), turn_rate is degrees per second.
// cam_x/cam_z place the camera: the character screen passes the original
// (-245, 0); the login preview passes a closer, raised camera (see
// Draw_3DPDollPreview) so the character fills its tall box.
void(vector pos, vector size, float turn_rate, float cam_x, float cam_z) Doll_DrawScene =
{
	float dblink;

	Doll_ObjectDraw();

	doll.glowmod = Appearance_Glowmod(doll_skin, doll_hair, doll_eyes); // the body shader recolours skin and hair from this (glsl/tremor_body.glsl)

	doll.angles_y += turn_rate * frametime;
	// Idle at full rate for both genders, matching in-world Player_Animate /
	// Anim_LegsUpdate (speed/rate 1). The female doll used to advance at
	// frametime / 2, a leftover that made her idle exactly 2x too slow
	// (17.4s loop for an 8.7s clip; Jeremy, 2026-12-15).
	doll.frame1time += frametime;

	// Draw equippables
	clearscene();

	if (doll.weapon_vfx)
	{
		entdraw(doll.weapon_vfx, pos, size, cam_x, cam_z);
		addentity(doll.weapon_vfx);
	}

	if (doll.offhand_vfx)
	{
		entdraw(doll.offhand_vfx, pos, size, cam_x, cam_z);
		addentity(doll.offhand_vfx);
	}

	if (doll.armor_vfx)
	{
		if (Armor_Pose(doll.armor_vfx, doll, Armor_SkinnedModel(doll_armor, doll.modelindex), doll_armor))
		{
			entdraw(doll.armor_vfx, pos, size, cam_x, cam_z);
			addentity(doll.armor_vfx);
		}
		else
			doll.armor_vfx = Doll_RemoveAttachment(doll.armor_vfx, FALSE);
	}

	if (doll.helmet_vfx)
	{
		entdraw(doll.helmet_vfx, pos, size, cam_x, cam_z);
		addentity(doll.helmet_vfx);
	}

	if (doll.greaves_vfx)
	{
		if (Armor_Pose(doll.greaves_vfx, doll, Greaves_SkinnedModel(doll_greaves, doll.modelindex), doll_greaves))
		{
			entdraw(doll.greaves_vfx, pos, size, cam_x, cam_z);
			addentity(doll.greaves_vfx);
		}
		else
			doll.greaves_vfx = Doll_RemoveAttachment(doll.greaves_vfx, FALSE);
	}

	if (doll.boots_vfx)
	{
		if (Armor_Pose(doll.boots_vfx, doll, Boots_SkinnedModel(doll_boots, doll.modelindex), doll_boots))
		{
			entdraw(doll.boots_vfx, pos, size, cam_x, cam_z);
			addentity(doll.boots_vfx);
		}
		else
			doll.boots_vfx = Doll_RemoveAttachment(doll.boots_vfx, FALSE);
	}

	if (doll.shoulders_vfx)
	{
		if (Armor_Pose(doll.shoulders_vfx, doll, Shoulders_SkinnedModel(doll_shoulders, doll.modelindex), doll_shoulders))
		{
			entdraw(doll.shoulders_vfx, pos, size, cam_x, cam_z);
			addentity(doll.shoulders_vfx);
		}
		else
			doll.shoulders_vfx = Doll_RemoveAttachment(doll.shoulders_vfx, FALSE);
	}

	if (doll.gloves_vfx)
	{
		if (Armor_Pose(doll.gloves_vfx, doll, Gloves_SkinnedModel(doll_gloves, doll.modelindex), doll_gloves))
		{
			entdraw(doll.gloves_vfx, pos, size, cam_x, cam_z);
			addentity(doll.gloves_vfx);
		}
		else
			doll.gloves_vfx = Doll_RemoveAttachment(doll.gloves_vfx, FALSE);
	}

	// blink (2026-12-08): eyelid patch, skinned like the armor (Blink_Stage, cl_customdefs.qc)
	dblink = Blink_Stage(doll);
	if (dblink)
	{
		if (!doll.eyelid_vfx)
			doll.eyelid_vfx = Doll_SpawnAttachment();
		doll.eyelid_vfx.glowmod = doll.glowmod; // the lids are skin: same recolour as the face they cover
		if (Armor_Pose(doll.eyelid_vfx, doll, Eyelids_Model(doll.modelindex, dblink), ""))
		{
			entdraw(doll.eyelid_vfx, pos, size, cam_x, cam_z);
			addentity(doll.eyelid_vfx);
		}
	}

	// hair: skinned like the armor. The helmet the doll wears hides it like in the world
	string hair_mdl = Hair_SkinnedModel(doll.modelindex, doll_style, doll_helmet_visible ? doll_helmet : "");
	if (hair_mdl != "")
	{
		if (!doll.hair_vfx)
			doll.hair_vfx = Doll_SpawnAttachment();
		doll.hair_vfx.glowmod = doll.glowmod;
		if (Armor_Pose(doll.hair_vfx, doll, hair_mdl, ""))
		{
			entdraw(doll.hair_vfx, pos, size, cam_x, cam_z);
			addentity(doll.hair_vfx);
		}
	}

	// beard or make-up
	string face_mdl = Face_SkinnedModel(doll.modelindex, doll_style, doll_helmet_visible ? doll_helmet : "");
	if (face_mdl != "")
	{
		if (!doll.face_vfx)
			doll.face_vfx = Doll_SpawnAttachment();
		doll.face_vfx.glowmod = doll.glowmod;
		if (Armor_Pose(doll.face_vfx, doll, face_mdl, ""))
		{
			entdraw(doll.face_vfx, pos, size, cam_x, cam_z);
			addentity(doll.face_vfx);
		}
	}

	if (doll.cape_vfx)
	if (doll.cape_vfx.model != "")
	{
		Cloth_CapeUpdate(doll.cape_vfx, doll, CLOTH_F_ALWAYS);
		entdraw(doll.cape_vfx, pos, size, cam_x, cam_z);
		addentity(doll.cape_vfx);
	}

	entdraw(doll, pos, size, cam_x, cam_z); // draw main character
	addentity(doll);

	renderscene();
};

// Point the doll at a gender + gear set, switching the body model (and its
// skeleton) when the gender changes. The select screen flips between male
// and female characters, which the old spawn-once doll could not do.
void(string gender, string weapon, string offhand, string armor, string helmet, string greaves, string cape, string boots, string shoulders, string gloves, float helmet_visible) Doll_SetPreview =
{
	doll_weapon = weapon;
	doll_offhand = offhand;
	doll_armor = armor;
	doll_helmet = helmet;
	doll_greaves = greaves;
	doll_cape = cape;
	doll_boots = boots;
	doll_shoulders = shoulders;
	doll_gloves = gloves;
	doll_helmet_visible = helmet_visible;

	if (!doll) // Call this one time so we're not spawning infinite entities
	{
		doll = spawn();

		precache_model("models/player_m.glb");
		precache_model("models/player_f.glb");

		doll.drawflags = 7; // override engine lighting
		doll.abslight = 500; // new lighting level

		setorigin(doll, '0 0 0');
		doll.angles_y -= 180;
		doll_gender = ""; // force the body setup below
	}

	if (doll_gender != gender)
	{
		if (gender == "Male")
		{
			setmodel(doll, "models/player_m.glb");
			modelindex_player_m = doll.modelindex;
		}
		else
		{
			setmodel(doll, "models/player_f.glb");
			modelindex_player_f = doll.modelindex;
		}
		doll_gender = gender;

		// The skeleton belongs to the old body model: drop it and let
		// Doll_ObjectDraw recreate it (with the Idle frame) for the new one.
		if (doll.skeletonindex)
		{
			skel_delete(doll.skeletonindex);
			doll.skeletonindex = 0;
		}
		doll.frame = 0;
		doll.frame1time = 0;

		// Attachment scales are per-body (female hood 0.935): reset them so
		// nothing from the previous character sticks to this one. Models are
		// re-picked from the gear names every frame in Doll_ObjectDraw, and
		// skinned pieces re-pose against the new skeleton in Doll_DrawScene.
		// Skinned attachments hold the just-deleted skeleton handle until
		// Armor_Pose reassigns it; detach it now so nothing can pose or
		// delete through a stale handle if their slot is empty this frame.
		if (doll.armor_vfx)
			doll.armor_vfx.skeletonindex = 0;
		if (doll.greaves_vfx)
			doll.greaves_vfx.skeletonindex = 0;
		if (doll.boots_vfx)
			doll.boots_vfx.skeletonindex = 0;
		if (doll.shoulders_vfx)
			doll.shoulders_vfx.skeletonindex = 0;
		if (doll.gloves_vfx)
			doll.gloves_vfx.skeletonindex = 0;
		if (doll.eyelid_vfx)
			doll.eyelid_vfx.skeletonindex = 0;
		if (doll.hair_vfx)
			doll.hair_vfx.skeletonindex = 0;
		if (doll.face_vfx)
			doll.face_vfx.skeletonindex = 0;
		if (doll.helmet_vfx)
			doll.helmet_vfx.scale = 1;
		if (doll.weapon_vfx)
			doll.weapon_vfx.scale = 1;
		if (doll.offhand_vfx)
			doll.offhand_vfx.scale = 1;
	}
};

// Turntable control shared by the login preview (cl_login.qc) and the
// character screen doll (cl_hud.qc): reset to facing the camera (the spawn
// angle), and drag-to-rotate yaw. Only one of those screens draws at a
// time, and each resets this state on entry, so the shared drag state
// cannot leak between them.
void() Doll_ResetPreviewAngle =
{
	if (doll)
		doll.angles_y = 180;
};

void(float deg) Doll_AddPreviewYaw =
{
	if (doll)
		doll.angles_y += deg;
};

// Drag-to-rotate state: hold left mouse over the doll box and drag
// horizontally. Auto-turntable pauses while dragging and for 3s after
// release, then resumes from the dragged angle.
float doll_dragging;
float doll_drag_last_x;
float doll_drag_time; // last drag activity (time), for the resume delay

// Forget any drag in progress and let the turntable run straight away.
// Callers pair this with Doll_ResetPreviewAngle on screen entry.
void() Doll_DragResetState =
{
	doll_dragging = FALSE;
	doll_drag_time = -10;
};

// Register the drag action element over pos/size (caller's frame, top-left
// based) and return the turntable rate to draw with this frame: the given
// rate normally, 0 while dragging or within 3s of release. Yaw follows
// mouse X at 360 degrees per box-width drag; dragging right turns the
// character's front right, like grabbing them. Mouse state is SUI's own
// (_cursor_position / sui_is_held), the same input path every button uses.
//
// Ordering matters: SUI hit-tests front-to-back, so elements registered
// AFTER this one are topmost. Callers register the drag element before
// any control that overlaps the doll box (equipment slots, Show Helmet
// toggle), and those controls keep their clicks and tooltips. When
// enabled is FALSE (a modal dialog is up) no element is registered and
// the turntable simply runs.
float(vector pos, vector size, string id, float enabled, float turn_rate) Doll_DragUpdate =
{
	if (!enabled)
	{
		doll_dragging = FALSE;
		return turn_rate;
	}

	// Mouse-only element: excluded from keyboard navigation so it can
	// never steal kb focus from the screen's real controls.
	sui_action_element(pos, size, id, sui_noop, TRUE);

	if (sui_is_held(id))
	{
		if (doll_dragging)
			Doll_AddPreviewYaw((_cursor_position_x - doll_drag_last_x) * 360 / size_x);
		doll_dragging = TRUE;
		doll_drag_last_x = _cursor_position_x;
		doll_drag_time = time;
	}
	else
		doll_dragging = FALSE;

	if (doll_dragging)
		return 0;
	if (time - doll_drag_time < 3)
		return 0;
	return turn_rate;
};

// Character select / create preview (cl_login.qc): pos/size are the viewport
// rect in the caller's frame, turn_rate degrees per second (30 on select).
// Camera: the doll origin is at its feet and the model is ~56 units tall.
// The old character-screen camera (-245, z 0) left the character filling
// only the top ~46% of the tall UI(240)xUI(350) login box, feet at box
// centre (in-game screenshot, 2026-12-15). -136 with the camera raised to
// mid-body (z 28.5) fills ~84% of the box height, head near the top and
// feet near the bottom, with a little headroom for a raised sword tip.
void(vector pos, vector size, string gender, string weapon, string offhand, string armor, string helmet, string greaves, string cape, string boots, string shoulders, string gloves, float helmet_visible, float turn_rate) Draw_3DPDollPreview =
{
	sui_transform_box(pos, size);
	Doll_SetPreview(gender, weapon, offhand, armor, helmet, greaves, cape, boots, shoulders, gloves, helmet_visible);
	Doll_DrawScene(pos, size, turn_rate, -136, 28.5);
};

// Character screen paper doll: gear from the doll_* globals (Player_Think),
// gender from the stat, helmet always shown as before, original viewport
// size and camera. turn_rate is the caller's turntable speed (50deg/s, or
// 0 while drag-to-rotate pauses it; see Doll_DragUpdate).
void(vector pos, float turn_rate) Draw_3DPDoll =
{
	vector size = [150, 250];
	string gender;

	sui_transform_box(pos, size);

	if (getstats(STAT_GENDER) == "Male")
		gender = "Male";
	else
		gender = "Female";

	if (localplayer)
	{
		doll_skin = localplayer.skintone;
		doll_hair = localplayer.haircolor;
		doll_eyes = localplayer.eyecolor + Vamp_EyeFlag(localplayer); // (cl_vampire.qc)
		doll_style = localplayer.hairstyle;
	}
	else
	{
		doll_skin = 0;
		doll_hair = 0;
		doll_eyes = 0;
		doll_style = HAIRSTYLE_CLASSIC;
	}
	Doll_SetPreview(gender, doll_weapon, doll_offhand, doll_armor, doll_helmet, doll_greaves, doll_cape, doll_boots, doll_shoulders, doll_gloves, TRUE);
	// Original camera (-245, z 0) and viewport: unchanged.
	Doll_DrawScene(pos, [UI(175), UI(275)], turn_rate, -245, 0);
};
