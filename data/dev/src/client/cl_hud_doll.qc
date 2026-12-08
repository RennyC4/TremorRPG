//
// 3D Character portrait
//

void(entity ent, vector pos, vector canvas_size, float zoom) entdraw =
{
    vector pad = [UI(4), UI(4)];

    vector vp_min = pos + pad;
    vector vp_size = canvas_size - pad * 2;

    setviewprop(VF_MIN, vp_min);
    setviewprop(VF_SIZE, vp_size);

    setviewprop(VF_DRAWWORLD, FALSE);
    setviewprop(VF_ANGLES, '0 0 0');
    setviewprop(VF_AFOV, 25);
    setviewprop(VF_ORIGIN, [zoom, 0, 0]);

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

void() Doll_ObjectDraw =
{
	vector org, ang, offset;
	string gender = getstats(STAT_GENDER);
	if (!doll.skeletonindex)
	{
		doll.skeletonindex = skel_create(doll.modelindex);
		doll.frame = frameforname(doll.modelindex, "Idle");
	}
	skel_build(doll.skeletonindex, doll, doll.modelindex, 0, 0, 0, 1);

	//
	// draw weapon
	//

	if (doll_weapon != "" && doll_weapon != "Unarmed")
	{
		if (!doll.weapon_vfx)
		{
			doll.weapon_vfx = spawn();
			doll.weapon_vfx.owner = doll;
			doll.weapon_vfx.drawflags = 7; // override engine lighting
			doll.weapon_vfx.abslight = 500; // new lighting level
			
		}
		else
		{
			string lname = string_tolower(doll_weapon); // case insensitivity

			// Misc
			if (doll_weapon == "Hatchet")
				setmodel(doll.weapon_vfx, "models/hatchet0.glb");
			if (doll_weapon == "Mining Pick")
				setmodel(doll.weapon_vfx, "models/pick0.glb");
			if (doll_weapon == "Fishing Rod")
				setmodel(doll.weapon_vfx, "models/fishrod.glb");

			// Swords
			if (doll_weapon == "Broken Sword")
				setmodel(doll.weapon_vfx, "models/sword0.glb");
			if (doll_weapon == "Short Sword")
				setmodel(doll.weapon_vfx, "models/sword1.glb");

			// Daggers
			if (doll_weapon == "Rusty Dagger")
				setmodel(doll.weapon_vfx, "models/dagger0.glb");

			// Clubs
			if (doll_weapon == "Wood Club")
				setmodel(doll.weapon_vfx, "models/club0.glb");

			// Arrows
			float is_arrow = (strstrofs(lname, "arrow", 0) != -1);
			if (is_arrow) // check if this is an arrow-type item
				setmodel(doll.weapon_vfx, "models/quiver.glb");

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
	}
	else
	{
		if (doll.weapon_vfx)
			setmodel(doll.weapon_vfx, __NULL__);
	}

	//
	// draw offhand
	//

	if (doll_offhand != "" && doll_offhand != "Empty")
	{
		if (!doll.offhand_vfx)
		{
			doll.offhand_vfx = spawn();
			doll.offhand_vfx.owner = doll;
			doll.offhand_vfx.drawflags = 7; // override engine lighting
			doll.offhand_vfx.abslight = 500; // new lighting level
		}
		else
		{
			//
			// Models to draw
			//

			// Shields
			if (doll_offhand == "Broken Buckler")
				setmodel(doll.offhand_vfx, "models/shield0.glb");
			if (doll_offhand == "Flimsy Buckler")
				setmodel(doll.offhand_vfx, "models/shield1.glb");

			// Bows
			if (doll_offhand == "Short Bow")
				setmodel(doll.offhand_vfx, "models/bow0.glb");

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
	}
	else
	{
		if (doll.offhand_vfx)
			setmodel(doll.offhand_vfx, __NULL__);
	}


	//
	// draw armor
	//

	if (doll_armor != "Plain Clothes")
	{
		if (!doll.armor_vfx)
		{
			doll.armor_vfx = spawn();
			doll.armor_vfx.owner = doll;
			doll.armor_vfx.drawflags = 7; // override engine lighting
			doll.armor_vfx.abslight = 500; // new lighting level
		}
		// The armor is skinned to the doll's skeleton: posed in Draw_3DPDoll (Armor_Pose),
		// after the doll has turned for this frame
	}
	else
	{
		if (doll.armor_vfx)
			setmodel(doll.armor_vfx, __NULL__);
	}

	//
	// Draw helmet
	//

	if (doll_helmet != "None")
	{
		if (!doll.helmet_vfx)
		{
			doll.helmet_vfx = spawn();
			doll.helmet_vfx.owner = doll;
			doll.helmet_vfx.drawflags = 7; // override engine lighting
			doll.helmet_vfx.abslight = 500; // new lighting level
		}
		else
		{
			org = gettaginfo(doll, gettagindex(doll, "mixamorig:Head"));
			offset = '0 0 0';  // offset relative to the bone

			//
			// Models to draw
			//

			if (doll_helmet == "Bandit Hood")
			{
				setmodel(doll.helmet_vfx, "models/helmet0.glb");
				if (gender == "Female")
				{
					doll.helmet_vfx.scale = 0.935;
					offset = '0.95 0 -2.5';  // offset relative to the bone
				}
			}
			
			// local offset into world space
			org += v_forward * offset_x;
			org += v_right   * offset_y;
			org += v_up      * offset_z;

			doll.helmet_vfx.origin = org;

			// angles
			ang = vectoangles(v_forward, v_up);
			doll.helmet_vfx.angles = ang;

			// cloth: no wind in here, the doll turning sways it (cl_cloth.qc)
			if (doll.helmet_vfx.model != "")
				Cloth_HoodUpdate(doll.helmet_vfx, org, v_forward, v_right, v_up, doll.helmet_vfx.scale, CLOTH_F_ALWAYS);
		}
	}
	else
	{
		if (doll.helmet_vfx)
		{
			Cloth_Release(doll.helmet_vfx);
			setmodel(doll.helmet_vfx, __NULL__);
		}
	}

	//
	// greaves (2026-12-07): skinned, posed in Draw_3DPDoll like the armor
	//

	if (doll_greaves != "None" && doll_greaves != "")
	{
		if (!doll.greaves_vfx)
		{
			doll.greaves_vfx = spawn();
			doll.greaves_vfx.owner = doll;
			doll.greaves_vfx.drawflags = 7; // override engine lighting
			doll.greaves_vfx.abslight = 500; // new lighting level
		}
	}
	else
	{
		if (doll.greaves_vfx)
			setmodel(doll.greaves_vfx, __NULL__);
	}

	//
	// boots (2026-12-07): skinned, posed in Draw_3DPDoll like the greaves
	//

	if (doll_boots != "None" && doll_boots != "")
	{
		if (!doll.boots_vfx)
		{
			doll.boots_vfx = spawn();
			doll.boots_vfx.owner = doll;
			doll.boots_vfx.drawflags = 7; // override engine lighting
			doll.boots_vfx.abslight = 500; // new lighting level
		}
	}
	else
	{
		if (doll.boots_vfx)
			setmodel(doll.boots_vfx, __NULL__);
	}

	//
	// shoulders (2026-12-07): skinned, posed in Draw_3DPDoll like the greaves
	//

	if (doll_shoulders != "None" && doll_shoulders != "")
	{
		if (!doll.shoulders_vfx)
		{
			doll.shoulders_vfx = spawn();
			doll.shoulders_vfx.owner = doll;
			doll.shoulders_vfx.drawflags = 7; // override engine lighting
			doll.shoulders_vfx.abslight = 500; // new lighting level
		}
	}
	else
	{
		if (doll.shoulders_vfx)
			setmodel(doll.shoulders_vfx, __NULL__);
	}

	//
	// gloves (2026-12-07): skinned, posed in Draw_3DPDoll like the greaves
	//

	if (doll_gloves != "None" && doll_gloves != "")
	{
		if (!doll.gloves_vfx)
		{
			doll.gloves_vfx = spawn();
			doll.gloves_vfx.owner = doll;
			doll.gloves_vfx.drawflags = 7; // override engine lighting
			doll.gloves_vfx.abslight = 500; // new lighting level
		}
	}
	else
	{
		if (doll.gloves_vfx)
			setmodel(doll.gloves_vfx, __NULL__);
	}

	//
	// cape (2026-12-07): cloth simulated, posed in Draw_3DPDoll after the doll turns
	//

	if (Cape_Model(doll_cape) != "")
	{
		if (!doll.cape_vfx)
		{
			doll.cape_vfx = spawn();
			doll.cape_vfx.owner = doll;
			doll.cape_vfx.drawflags = 7; // override engine lighting
			doll.cape_vfx.abslight = 500; // new lighting level
		}
		if (doll.cape_vfx.model != Cape_Model(doll_cape))
			setmodel(doll.cape_vfx, Cape_Model(doll_cape));
	}
	else
	{
		if (doll.cape_vfx)
		{
			Cloth_Release(doll.cape_vfx);
			setmodel(doll.cape_vfx, __NULL__);
		}
	}
};

void(vector pos) Draw_3DPDoll =
{
	vector size = [150, 250];
	sui_transform_box(pos, size);

	string gender = getstats(STAT_GENDER);

    if (!doll) // Call this one time so we're not spawning infinite entities
    {
 		doll = spawn();

        precache_model("models/player_m.glb");
        precache_model("models/player_f.glb");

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

		doll.drawflags = 7; // override engine lighting
		doll.abslight = 500; // new lighting level

        setorigin(doll, '0 0 0');
		doll.angles_y -= 180;
	}

	Doll_ObjectDraw();

	doll.angles_y += 50 * frametime;
	if (gender == "Female")
		doll.frame1time += frametime / 2;
	else
		doll.frame1time += frametime;

	size = [UI(175), UI(275)];

	// Draw equippables
	clearscene();

	if (doll.weapon_vfx)
	{
		entdraw(doll.weapon_vfx, pos, size, -245);
		addentity(doll.weapon_vfx);
	}

	if (doll.offhand_vfx)
	{
		entdraw(doll.offhand_vfx, pos, size, -245);
		addentity(doll.offhand_vfx);
	}

	if (doll.armor_vfx)
	if (Armor_Pose(doll.armor_vfx, doll, Armor_SkinnedModel(doll_armor, doll.modelindex)))
	{
		entdraw(doll.armor_vfx, pos, size, -245);
		addentity(doll.armor_vfx);
	}
	
	if (doll.helmet_vfx)
	{
		entdraw(doll.helmet_vfx, pos, size, -245);
		addentity(doll.helmet_vfx);
	}

	if (doll.greaves_vfx)
	if (Armor_Pose(doll.greaves_vfx, doll, Greaves_SkinnedModel(doll_greaves, doll.modelindex)))
	{
		entdraw(doll.greaves_vfx, pos, size, -245);
		addentity(doll.greaves_vfx);
	}

	if (doll.boots_vfx)
	if (Armor_Pose(doll.boots_vfx, doll, Boots_SkinnedModel(doll_boots, doll.modelindex)))
	{
		entdraw(doll.boots_vfx, pos, size, -245);
		addentity(doll.boots_vfx);
	}

	if (doll.shoulders_vfx)
	if (Armor_Pose(doll.shoulders_vfx, doll, Shoulders_SkinnedModel(doll_shoulders, doll.modelindex)))
	{
		entdraw(doll.shoulders_vfx, pos, size, -245);
		addentity(doll.shoulders_vfx);
	}

	if (doll.gloves_vfx)
	if (Armor_Pose(doll.gloves_vfx, doll, Gloves_SkinnedModel(doll_gloves, doll.modelindex)))
	{
		entdraw(doll.gloves_vfx, pos, size, -245);
		addentity(doll.gloves_vfx);
	}

	// blink (2026-12-08): eyelid patch, skinned like the armor (Blink_Stage, cl_customdefs.qc)
	float dblink = Blink_Stage(doll);
	if (dblink)
	{
		if (!doll.eyelid_vfx)
		{
			doll.eyelid_vfx = spawn();
			doll.eyelid_vfx.owner = doll;
			doll.eyelid_vfx.drawflags = 7; // override engine lighting
			doll.eyelid_vfx.abslight = 500; // new lighting level
		}
		if (Armor_Pose(doll.eyelid_vfx, doll, Eyelids_Model(doll.modelindex, dblink)))
		{
			entdraw(doll.eyelid_vfx, pos, size, -245);
			addentity(doll.eyelid_vfx);
		}
	}

	if (doll.cape_vfx)
	if (doll.cape_vfx.model != "")
	{
		Cloth_CapeUpdate(doll.cape_vfx, doll, CLOTH_F_ALWAYS);
		entdraw(doll.cape_vfx, pos, size, -245);
		addentity(doll.cape_vfx);
	}
	
	entdraw(doll, pos, size, -245); // draw main character
	addentity(doll);

	renderscene();
};
