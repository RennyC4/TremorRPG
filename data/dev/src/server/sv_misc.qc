//
//setprop - put down buildings / bsps on terrain
//


//
// setprop - put down buildings / bsps on terrain
//

void() set_prop =
{
    precache_model(self.model);

    self.angles = '0 0 0';
    self.solid = SOLID_BSP;
    setmodel(self, self.model);

    entity oself = self;
    entity newent;
    filestream fh;
    __variant *header;
    __variant *entbuf;
    string entdata;
    int filesize, readlen, bspversion, entofs, entlen;
    float offset, next_offset;
    int ent_index;

    // Read the BSP header and locate its entity lump.
    //fh = fopen(strcat("data/", self.model), FILE_READ);
	fh = fopen(strcat("", self.model), FILE_READ);
    if (fh < 0)
    {
        dprint(sprintf("[set_prop] Could not open BSP: %s\n", self.model));
        return;
    }

    filesize = fsize(fh);
    header = memalloc(12);
    if (!header)
    {
        fclose(fh);
        return;
    }

    readlen = fread(fh, header, 12);
    if (readlen != 12)
    {
        dprint(sprintf("[set_prop] Could not read BSP header: %s\n", self.model));
        memfree(header);
        fclose(fh);
        return;
    }

    bspversion = (int)memgetval(header, 0);
    entofs = (int)memgetval(header, 1);
    entlen = (int)memgetval(header, 2);
    memfree(header);

    if (bspversion != 29 || entofs < 12 || entlen <= 0 || entofs > filesize || entlen > filesize - entofs)
    {
        dprint(sprintf("[set_prop] Invalid or unsupported BSP entity lump: %s (version %i, offset %i, length %i)\n", self.model, bspversion, entofs, entlen));
        fclose(fh);
        return;
    }

    // Read the entity lump into a null-terminated string.
    fseek(fh, entofs);
    entbuf = memalloc(entlen + 1);
    if (!entbuf)
    {
        fclose(fh);
        return;
    }

    memfill8(entbuf, 0, entlen + 1);
    readlen = fread(fh, entbuf, entlen);
    fclose(fh);

    if (readlen != entlen)
    {
        dprint(sprintf("[set_prop] Could not read BSP entities: %s\n", self.model));
        memfree(entbuf);
        return;
    }

    entdata = (string)entbuf;

    // Parse the embedded entities. The first entity is worldspawn.
    offset = 0;
    ent_index = 0;

    while (offset < entlen)
    {
        self = newent = spawn();
        next_offset = parseentitydata(newent, entdata, offset);

        if (next_offset <= offset || next_offset > entlen)
        {
            remove(newent);
            break;
        }

        offset = next_offset;

        if (ent_index++ == 0)
        {
            remove(newent);
            continue;
        }

        // Fix up inline model names.
        if (substring(newent.model, 0, 1) == "*")
            newent.model = sprintf("%s:%s", newent.model, oself.model);

        if (newent.model)
            precache_model(newent.model);

        newent.origin += oself.origin;
        callfunction(self.classname);
        self = oself;
    }

    self = oself;
    memfree(entbuf);

    dprint(sprintf("[set_prop] Loaded %i embedded entities from %s\n", ent_index - 1, oself.model));
};


//
// set_dlight - set a dynamic light
//

float(entity ePVEnt, float flChanged) Dlight_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_DLIGHT);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);

	WriteCoord(MSG_ENTITY, self.color_x);
	WriteCoord(MSG_ENTITY, self.color_y);
	WriteCoord(MSG_ENTITY, self.color_z);

	WriteShort(MSG_ENTITY, self.pflags);
	WriteShort(MSG_ENTITY, self.light_lev);
	WriteShort(MSG_ENTITY, self.spawnflags);
	WriteByte(MSG_ENTITY, self.style);
	return TRUE;
};

void() set_dlight =
{
	self.SendEntity = Dlight_SendEntity;
	self.SendFlags = 1;
};

//
// part_foundain - particle effect for water fountains
//

float(entity ePVEnt, float flChanged) Fountain_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_FOUNTAIN);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	return TRUE;
};

void() part_fountain =
{
	self.SendEntity = Fountain_SendEntity;
	self.SendFlags = 1;

	setmodel(self, __NULL__);
	setorigin (self, self.origin);
};

//
// misc_walltorch1 - particle effect for fancy wall torch
//

float(entity ePVEnt, float flChanged) WallTorch1_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_WALLTORCH1);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	WriteCoord(MSG_ENTITY, self.angles_x);
	WriteCoord(MSG_ENTITY, self.angles_y);
	WriteCoord(MSG_ENTITY, self.angles_z);
	return TRUE;
};

void() misc_walltorch1 =
{
	self.SendEntity = WallTorch1_SendEntity;
	self.SendFlags = 1;

	precache_model("models/walltorch1.glb");
	setmodel(self, "models/walltorch1.glb");
	setorigin (self, self.origin);
};

//
// misc_walltorch2 - wall torch 2, same as above w/ different design
//

float(entity ePVEnt, float flChanged) WallTorch2_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_WALLTORCH2);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	WriteCoord(MSG_ENTITY, self.angles_x);
	WriteCoord(MSG_ENTITY, self.angles_y);
	WriteCoord(MSG_ENTITY, self.angles_z);
	return TRUE;
};

void() misc_walltorch2 =
{
	self.SendEntity = WallTorch2_SendEntity;
	self.SendFlags = 1;

	precache_model("models/walltorch2.glb");
	setmodel(self, "models/walltorch2.glb");
	setorigin (self, self.origin);
};

//
// misc_barrel - decor object
//

void() misc_barrel =
{
	precache_model("models/barrel.glb");

	self.solid = SOLID_SLIDEBOX;
	self.worldlight = TRUE;

	setmodel(self, "models/barrel.glb");
	setsize(self, [-14, -14, 0], [14, 14, 28]);

	droptofloor();
};


/*
* misc_model.qc
*
* Author: Joshua Skelton joshua.skelton@gmail.com
*/

.float first_frame; // The starting frame of the animation
.float last_frame; // The ending frame of the animation

void() misc_model_think =
{
    self.nextthink = time + fabs(self.speed);
    self.frame = self.frame + sign(self.speed);
    self.frame = wrap(self.frame, self.first_frame, self.last_frame);
};

/*
* misc_model
*
* An entity for displaying models. A frame range can be given to animate the
* model.
*
* mdl: The model to display. Can be of type mdl, bsp, or spr.
* frame: The frame to display. Can be used to offset the animation.
* first_frame: The starting frame of the animation.
* last_frame: The last frame of the animation.
*/

void() misc_model =
{
    precache_model(self.model);
    setmodel(self, self.model);
	setsize(self, [0,0,0],[0,0,0]);

    if (self.first_frame)
		self.frame = self.first_frame;

	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.worldlight = TRUE;

    // Only animate if given a frame range
    if (!self.last_frame)
        return;

	// Randomize start from between first/last frame
	if (self.spawnflags & 1)
	{
		self.frame = self.first_frame;
		float diff;
		diff = self.last_frame - self.first_frame;

		self.frame = self.frame + ceil(random()*diff);
	}

    // Default animation speed to 10 fps
    if (!self.speed)
        self.speed = 10 / 60;

	self.nextthink = time + self.speed;
	self.think = misc_model_think;
};

//
// Trees and ore nodes (ENT_RESNODE). CSQC entities so the fall / fade-out animation runs client-side
// (cl_misc.qc ResNode_PreDraw) from a single state change, instead of the server changing angles / alpha
// 10 times a second. The server still changes .alpha / .angles_x for its own checks, those aren't sent.
// Must match the ENT_RESNODE reader in cl_main.qc CSQC_Ent_Update.
//

.float rn_state; // RN_* (enums.qc)
.float rn_state_time;
.vector rn_mins; // collision size from the spawn function, restored on respawn (hiding it with setmodel(__NULL__)
.vector rn_maxs; // doesn't keep the size, and setmodel() on respawn can give it the model's bounds instead)

float(entity ePVEnt, float flChanged) ResNode_SendEntity =
{
	// Scenery distance: clients fade it out before this edge (Net_FadeFactor), the terrain's own cull is further
	if (!Net_InRangeScenery(ePVEnt))
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_RESNODE);
	WriteByte(MSG_ENTITY, flChanged & (RN_SEND_INIT | RN_SEND_STATE));

	if (flChanged & RN_SEND_INIT)
	{
		WriteCoord(MSG_ENTITY, self.origin_x);
		WriteCoord(MSG_ENTITY, self.origin_y);
		WriteCoord(MSG_ENTITY, self.origin_z);
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y)); // pitch is the fall animation, client-side
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_z));
		WriteFloat(MSG_ENTITY, self.scale);
	}

	if (flChanged & RN_SEND_STATE)
	{
		float elapsed = rint((time - self.rn_state_time) * 10); // tenths of a second, so late joiners see the same point of the animation
		if (elapsed > 255)
			elapsed = 255;
		if (elapsed < 0)
			elapsed = 0;

		WriteByte(MSG_ENTITY, self.rn_state);
		WriteShort(MSG_ENTITY, self.modelindex); // 0 while hidden (setmodel __NULL__)
		WriteByte(MSG_ENTITY, elapsed);
	}

	return TRUE;
};

void(entity e, float state) ResNode_SetState =
{
	if (e.rn_state == state)
		return;
	e.rn_state = state;
	e.rn_state_time = time;
	e.SendFlags |= RN_SEND_STATE;
};

// Called from the spawn functions (misc_tree, misc_ore_copper ...)
void(entity e, float state) ResNode_Init =
{
	e.rn_state = state;
	e.rn_state_time = time;
	e.rn_mins = e.mins;
	e.rn_maxs = e.maxs;
	e.SendEntity = ResNode_SendEntity;
	e.SendFlags |= RN_SEND_INIT | RN_SEND_STATE;
};
