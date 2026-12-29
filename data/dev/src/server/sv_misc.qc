//
// setprop - put down buildings / bsps on terrain
//

// BSP entity-lump cache, keyed by model path. set_prop used to
// fopen + fread the BSP header and entity lump for EVERY instance:
// 441 rocks1.bsp props = 441 file opens re-reading the same 201-byte
// lump each load. Lump text is cached for the life of the server
// (BSPs do not change under a running server; an editor reload of
// decor.ent reuses the same lump, which is correct). The precache is
// deduped separately, per map generation (PrecacheModelOnce, sv_main.qc):
// the precache list resets per map load while this lump cache persists,
// so the first set_prop of each model on a map still precaches it.
#define SETPROP_LUMP_CACHE_MAX 160
string setprop_lump_models[SETPROP_LUMP_CACHE_MAX];
string setprop_lump_data[SETPROP_LUMP_CACHE_MAX];
float setprop_lump_lens[SETPROP_LUMP_CACHE_MAX];
float setprop_lump_count;

void() set_prop =
{
    PrecacheModelOnce(self.model); // 433 rocks1.bsp props precache it once per map

    // Honour yaw for buildings/landmarks (windmills face their valley).
    // rocks1 keeps zeroed angles: 222 rocks have nonzero .ent angles but
    // were reseated/audited unrotated - rotating them now would change
    // footprints and invalidate the float/bury/blocking audits.
    if (self.model == "bsps/rocks1.bsp")
        self.angles = '0 0 0';
    else
        self.angles = [0, self.angles_y, 0];
    self.solid = SOLID_BSP;
    setmodel(self, self.model);
    // Link into the world PVS at the .ent origin: setmodel alone does not
    // guarantee the edict bbox (Heightmap_EdictInFatPVS culls on it) is
    // placed, so a set_prop could exist yet never be networked/drawn.
    setorigin(self, self.origin);
    // Small rock props get a distance cull; buildings/vistas/towns keep
    // the engine terrain cull so landmarks stay visible (sv_customdefs.qc).
    if (self.model == "bsps/rocks1.bsp")
        Net_CullPropByDistance(self);
    setprop_count++;
    if (self.model == "bsps/windmill.bsp") setprop_has_windmill++; // count, seed has 7
    if (self.model == "bsps/aetherion.bsp") setprop_has_aetherion = 1;
    if (self.model == "bsps/dunewatch.bsp") setprop_has_dunewatch = 1;
    if (self.model == "bsps/frosthaven.bsp") setprop_has_frosthaven = 1;

    entity oself = self;
    entity newent;
    float cache_i;
    filestream fh;
    __variant *header;
    __variant *entbuf;
    string entdata;
    int filesize, readlen, bspversion, entofs, entlen;
    float offset, next_offset;
    float prop_yaw, cy, sy;
    vector child_off;
    int ent_index;

    // Cached entity lump for this model? Skip the file read entirely.
    entdata = "";
    entlen = 0;
    for (cache_i = 0; cache_i < setprop_lump_count; cache_i++)
    {
        if (setprop_lump_models[cache_i] == self.model)
        {
            entdata = setprop_lump_data[cache_i];
            entlen = setprop_lump_lens[cache_i];
            break;
        }
    }
    if (!entdata)
    {
    // Read the BSP header and locate its entity lump.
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

    // BSP29 (version 29) and BSP2 ("BSP2" magic, little-endian int
    // 844124994) share the header layout: version/magic, then lump
    // table of {offset,length} pairs, entities first (bspfile.h).
    // banditcamp/frosthaven/dunewatch are BSP2 (clipnode limits).
    if ((bspversion != 29 && bspversion != 844124994) || entofs < 12 || entlen <= 0 || entofs > filesize || entlen > filesize - entofs)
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

    entdata = strcat((string)entbuf, ""); // copy out of the memalloc buffer
    memfree(entbuf);
    if (setprop_lump_count < SETPROP_LUMP_CACHE_MAX)
    {
        setprop_lump_models[setprop_lump_count] = self.model;
        setprop_lump_data[setprop_lump_count] = entdata;
        setprop_lump_lens[setprop_lump_count] = entlen;
        setprop_lump_count++;
    }
    } // end cache-miss file read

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

        // Map "angle" key: engine map load maps it to angles_y, but
        // parseentitydata only sets fields by name and there was no
        // .angle field, so BSP-child decor (barber signs, benches,
        // candelabra) spawned unrotated. Convert it here; if the
        // engine already mapped it, .angle stays 0 and this is a no-op.
        if (newent.angle != 0)
            if (newent.angles_y == 0)
                newent.angles_y = newent.angle;

        // Fix up inline model names.
        if (substring(newent.model, 0, 1) == "*")
            newent.model = sprintf("%s:%s", newent.model, oself.model);

        if (newent.model)
            PrecacheModelOnce(newent.model);

        // Rotate child offset by the prop yaw (windmill sails hub is
        // offset -238y from the tower origin) and add yaw to the child
        // so func_rotate pitch spin happens in the yawed frame.
        prop_yaw = oself.angles_y;
        if (prop_yaw != 0)
        {
            cy = cos(deg2rad(prop_yaw));
            sy = sin(deg2rad(prop_yaw));
            child_off = newent.origin;
            newent.origin = [child_off_x * cy - child_off_y * sy,
                             child_off_x * sy + child_off_y * cy,
                             child_off_z];
            newent.angles_y += prop_yaw;
        }
        newent.origin += oself.origin;
        callfunction(self.classname);
        // The engine only turns SOLID_BSP brushes. A trigger in a turned prop stayed where it was in the unturned one
        // (nobody could enter the Tomb of the Sun King, 2026-12-27): give it the box round its turned brush instead.
        if (prop_yaw != 0 && newent.solid == SOLID_TRIGGER)
        {
            vector tc = (newent.mins + newent.maxs) * 0.5;
            vector th = (newent.maxs - newent.mins) * 0.5;
            tc = [tc_x * cy - tc_y * sy, tc_x * sy + tc_y * cy, tc_z];
            th = [fabs(th_x * cy) + fabs(th_y * sy), fabs(th_x * sy) + fabs(th_y * cy), th_z];
            newent.angles = '0 0 0';
            newent.modelindex = 0;
            setsize(newent, tc - th, tc + th);
            setorigin(newent, newent.origin);
        }
        self = oself;
    }

    self = oself;
};


//
// set_dlight - set a dynamic light
//

float(entity ePVEnt, float flChanged) Dlight_SendEntity =
{
	// NOT send-once: Dlight_PreDraw addentity()s unconditionally (no fade),
	// so sending every dlight in the PVS would hand the client every light
	// in 16384 units. Keep the distance gate (cheap axis reject now).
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
	// Send-once static scenery (sv_customdefs.qc): sent once per PVS entry,
	// the client fades it out at the scenery edge (Fountain_PreDraw).
	if (!net_sendonce_scenery)
	{
		if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
			return FALSE;
	}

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
	// Send-once static scenery (sv_customdefs.qc): sent once per PVS entry,
	// the client fades it out at the scenery edge (WallTorch1_PreDraw).
	if (!net_sendonce_scenery)
	{
		if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
			return FALSE;
	}

	WriteByte(MSG_ENTITY, ENT_WALLTORCH1);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	WriteCoord(MSG_ENTITY, self.angles_x);
	WriteCoord(MSG_ENTITY, self.angles_y);
	WriteCoord(MSG_ENTITY, self.angles_z);
	return TRUE;
};

float misc_walltorch1_precache_gen; // precache_gen (sv_main.qc) last precached in

void() misc_walltorch1 =
{
	self.SendEntity = WallTorch1_SendEntity;
	self.SendFlags = 1;

	if (precache_gen == 0 || misc_walltorch1_precache_gen != precache_gen)
	{
		misc_walltorch1_precache_gen = precache_gen;
		precache_model("models/walltorch1.glb");
	}
	setmodel(self, "models/walltorch1.glb");
	setorigin (self, self.origin);
};

//
// misc_walltorch2 - wall torch 2, same as above w/ different design
//

float(entity ePVEnt, float flChanged) WallTorch2_SendEntity =
{
	// Send-once static scenery (sv_customdefs.qc): sent once per PVS entry,
	// the client fades it out at the scenery edge (WallTorch2_PreDraw).
	if (!net_sendonce_scenery)
	{
		if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
			return FALSE;
	}

	WriteByte(MSG_ENTITY, ENT_WALLTORCH2);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	WriteCoord(MSG_ENTITY, self.angles_x);
	WriteCoord(MSG_ENTITY, self.angles_y);
	WriteCoord(MSG_ENTITY, self.angles_z);
	return TRUE;
};

float misc_walltorch2_precache_gen;

void() misc_walltorch2 =
{
	self.SendEntity = WallTorch2_SendEntity;
	self.SendFlags = 1;

	if (precache_gen == 0 || misc_walltorch2_precache_gen != precache_gen)
	{
		misc_walltorch2_precache_gen = precache_gen;
		precache_model("models/walltorch2.glb");
	}
	setmodel(self, "models/walltorch2.glb");
	setorigin (self, self.origin);
};

.float first_frame; // The starting frame of the animation
.float last_frame; // The ending frame of the animation

//
// Decor (ENT_DECOR): misc_model / misc_barrel as send-once CSQC entities
// (2026-12-23 Elderfen framerate round 2). Before this they were plain
// engine-networked entities with customizeentityforclient, which the
// engine calls for every decor/barrel/rock per client per snapshot
// before any PVS cull (~479 misc_model/barrel in maps+.ent data).
// Now, like trees/ore (ResNode_SendEntity): sent once per PVS entry,
// client fades at the scenery edge and advances frames itself
// (cl_misc.qc Decor_PreDraw, cl_main.qc ENT_DECOR reader).
// Kill switch: tremor_sv_decor_csqc 0 restores the old engine path
// (map restart to take effect, spawn-time choice).
// Editor remove/respawn is unaffected: no PVSF_NOREMOVE, so remove
// still sends CSQC_Remove and the respawn is a fresh entity.
// func_illusionary brush models deliberately stay engine-networked
// (makestatic BSP submodels, not misc_model data).
//

float() Decor_CsqcEnabled =
{
	// Default ON even before worldspawn registers the cvar (dungeon
	// map entities spawn before SSQC_SendValuesToCSQC runs).
	string v = cvar_string("tremor_sv_decor_csqc");
	if (v == "")
		return TRUE;
	return stof(v) > 0;
};

float(entity ePVEnt, float flChanged) Decor_SendEntity =
{
	// Send-once static scenery (sv_customdefs.qc): no distance check
	// unless the send-once kill switch is off, matching ResNode.
	if (!net_sendonce_scenery)
	{
		if (!Net_InRangeScenery(ePVEnt))
			return FALSE;
	}

	// Only what differs from a plain model goes along: 17 bytes for most of them instead of 64 (2026-12-27). There are more than a thousand
	// in the world, and everybody who joins gets the ones around at once.
	float bits = 0;
	if (flChanged & DECOR_SEND_INIT)
	{
		bits = DECOR_SEND_INIT;
		if (self.angles_x || self.angles_z) bits |= DECOR_WIRE_TILT;
		if (self.scale && self.scale != 1) bits |= DECOR_WIRE_SCALE;
		if (self.frame || self.last_frame) bits |= DECOR_WIRE_FRAMES;
		if (self.effects || (self.alpha && self.alpha != 1)) bits |= DECOR_WIRE_LOOK;
		if (self.solid) bits |= DECOR_WIRE_SOLID;
	}
	WriteByte(MSG_ENTITY, ENT_DECOR);
	WriteByte(MSG_ENTITY, bits);
	if (!bits)
		return TRUE;

	Net_WriteOrgQ3(self.origin);
	WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
	if (bits & DECOR_WIRE_TILT)
	{
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_x));
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_z));
	}
	if (bits & DECOR_WIRE_SCALE)
		WriteFloat(MSG_ENTITY, self.scale);
	WriteShort(MSG_ENTITY, self.modelindex);
	if (bits & DECOR_WIRE_FRAMES)
	{
		WriteShort(MSG_ENTITY, self.frame);
		WriteShort(MSG_ENTITY, self.first_frame);
		WriteShort(MSG_ENTITY, self.last_frame);
		WriteFloat(MSG_ENTITY, self.speed);
	}
	if (bits & DECOR_WIRE_LOOK)
	{
		WriteByte(MSG_ENTITY, bound(0, rint(self.alpha * 255), 255));
		WriteShort(MSG_ENTITY, self.effects); // EF_FULLBRIGHT is 512, does not fit a byte
	}
	if (bits & DECOR_WIRE_SOLID)
	{
		WriteByte(MSG_ENTITY, self.solid);
		WriteShort(MSG_ENTITY, rint(self.mins_x * 8));
		WriteShort(MSG_ENTITY, rint(self.mins_y * 8));
		WriteShort(MSG_ENTITY, rint(self.mins_z * 8));
		WriteShort(MSG_ENTITY, rint(self.maxs_x * 8));
		WriteShort(MSG_ENTITY, rint(self.maxs_y * 8));
		WriteShort(MSG_ENTITY, rint(self.maxs_z * 8));
	}

	return TRUE;
};

// Spawn-time conversion, called at the end of misc_model/misc_barrel
// after model/size/solid/frame are final. Returns TRUE if converted
// (caller must not set a think: the client advances frames).
float() Decor_Init =
{
	if (!Decor_CsqcEnabled())
	{
		Net_CullByDistance(self); // old path: scenery cull per snapshot
		return FALSE;
	}
	self.SendEntity = Decor_SendEntity;
	self.SendFlags |= DECOR_SEND_INIT;
	return TRUE;
};

//
// misc_barrel - decor object
//

float misc_barrel_precache_gen;

void() misc_barrel =
{
	if (precache_gen == 0 || misc_barrel_precache_gen != precache_gen)
	{
		misc_barrel_precache_gen = precache_gen;
		precache_model("models/barrel.glb");
	}

	self.solid = SOLID_SLIDEBOX;
	self.worldlight = TRUE;

	setmodel(self, "models/barrel.glb");
	setsize(self, [-14, -14, 0], [14, 14, 28]);

	droptofloor();

	Decor_Init(); // send-once CSQC decor (ENT_DECOR), or old cull if kill switch off
};


/*
* misc_model.qc
*
* Author: Joshua Skelton joshua.skelton@gmail.com
*/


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
    if (self.angle != 0)
        if (self.angles_y == 0)
            self.angles_y = self.angle;
    PrecacheModelOnce(self.model);
    setmodel(self, self.model);
	setsize(self, [0,0,0],[0,0,0]);

    if (self.first_frame)
		self.frame = self.first_frame;

	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.worldlight = TRUE;

    // Only animate if given a frame range
    if (!self.last_frame)
    {
		// Static decor: send-once CSQC entity (ENT_DECOR), client
		// fades at the scenery edge. set_prop buildings are
		// deliberately not converted - engine terrain cull handles
		// those (sv_customdefs.qc).
		Decor_Init();
        return;
    }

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

	// CSQC decor advances frames client-side (Decor_PreDraw); only
	// the old engine-networked path needs the server think.
	if (!Decor_Init())
	{
		self.nextthink = time + self.speed;
		self.think = misc_model_think;
	}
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
	// Send-once static scenery (sv_customdefs.qc): no distance check, so a
	// far-away tree is sent once when it enters the client's PVS instead of
	// failing this check every snapshot until the player walks within the
	// scenery distance. The client fades it out at that edge
	// (ResNode_PreDraw early-outs past it), state changes (fall / respawn)
	// still go out whenever they happen, and editor remove/respawn is
	// unaffected (no PVSF_NOREMOVE: remove still sends CSQC_Remove).
	if (!net_sendonce_scenery)
	{
		// Scenery distance: clients fade it out before this edge (Net_FadeFactor), the terrain's own cull is further
		if (!Net_InRangeScenery(ePVEnt))
			return FALSE;
	}

	float bits = flChanged & (RN_SEND_INIT | RN_SEND_STATE);
	float elapsed = bound(0, rint((time - self.rn_state_time) * 10), 255); // tenths of a second, so late joiners see the same point of the animation
	if ((bits & RN_SEND_INIT) && self.angles_z)
		bits |= RN_WIRE_ROLL;
	if ((bits & RN_SEND_STATE) && elapsed >= 255)
		bits |= RN_WIRE_OLD;

	WriteByte(MSG_ENTITY, ENT_RESNODE);
	WriteByte(MSG_ENTITY, bits);

	if (bits & RN_SEND_INIT)
	{
		Net_WriteOrgQ3(self.origin);
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y)); // pitch is the fall animation, client-side
		if (bits & RN_WIRE_ROLL)
			WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_z));
		WriteShort(MSG_ENTITY, rint(self.scale * 1000));
	}

	if (bits & RN_SEND_STATE)
	{
		WriteByte(MSG_ENTITY, self.rn_state);
		WriteShort(MSG_ENTITY, self.modelindex); // 0 while hidden (setmodel __NULL__)
		if (!(bits & RN_WIRE_OLD))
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

//
// Treasure chest (set_chest): placed in a .map / .ent, opened with the use
// key (F), lid clip animated client-side (ENT_CHEST, cl_misc.qc).
// Keys: loottable (ltb/<name>.ltb), respawn_finished (seconds until it
// closes and refills, default 900), gold / gold_min (coin range, default
// none), model (default models/treasure_chest.glb), angles (yaw = facing).
// Closed until opened. First opener loots; anything they cannot carry
// stays inside (CHEST_OPEN, treasure visible) and anyone can collect it
// with F. Once nothing is left it is CHEST_OPEN_EMPTY (empty interior, no
// prompt) until the respawn timer closes and refills it.
// Respawn state is in-memory only: a server restart resets every chest.
//

.float chest_state; // CHEST_* (enums.qc)
.float chest_state_time;
.float chest_gold_given;
.float chest_respawn_time; // absolute time the open chest closes/refills (survives OPEN -> OPEN_EMPTY)
.entity chest_opener;

float(entity targ, string itemname, float count) AddToInventory; // sv_inventory.qc, compiled after this file
float(entity player, string itemname) GetItemCount;

float(entity ePVEnt, float flChanged) Chest_SendEntity =
{
	// NOT send-once: Chest_PreDraw does its frame lookup and "Press F"
	// player scan/trace before the fade check, so far chests would cost
	// client CPU every frame. Chests are few; keep the distance gate.
	if (!Net_InRangeScenery(ePVEnt))
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_CHEST);
	WriteByte(MSG_ENTITY, flChanged & (CHEST_SEND_INIT | CHEST_SEND_STATE));

	if (flChanged & CHEST_SEND_INIT)
	{
		WriteCoord(MSG_ENTITY, self.origin_x);
		WriteCoord(MSG_ENTITY, self.origin_y);
		WriteCoord(MSG_ENTITY, self.origin_z);
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
		WriteFloat(MSG_ENTITY, self.scale);
		WriteShort(MSG_ENTITY, self.modelindex);
	}

	if (flChanged & CHEST_SEND_STATE)
	{
		float elapsed = rint((time - self.chest_state_time) * 10);
		if (elapsed > 255)
			elapsed = 255;
		if (elapsed < 0)
			elapsed = 0;
		WriteByte(MSG_ENTITY, self.chest_state);
		WriteByte(MSG_ENTITY, elapsed);
	}

	return TRUE;
};

void(entity e, float state) Chest_SetState =
{
	e.chest_state = state;
	e.chest_state_time = time;
	e.SendFlags |= CHEST_SEND_STATE;
};

float(entity chest) Chest_HasLoot =
{
	entity e;
	if (!chest.chest_gold_given && chest.gold > 0)
		return TRUE;
	for (e = world; (e = find(e, classname, "chestloot"));)
	{
		if (e.owner == chest)
			return TRUE;
	}
	return FALSE;
};

// Hand the chest's contents (chestloot entities from Loot_FillChest, plus
// the coin range) to a player. Returns TRUE when nothing is left inside.
float(entity chest, entity player) Chest_Collect =
{
	entity e;
	entity e_next;
	float all_collected;
	float inventory_full;

	all_collected = TRUE;
	inventory_full = FALSE;

	if (!chest.chest_gold_given)
	{
		chest.chest_gold_given = TRUE;
		if (chest.gold > 0)
		{
			float coins = floor(random_range(chest.gold_min, chest.gold + 1));
			if (coins > 0)
			{
				player.gold += coins;
				EventLog(player, strcat("Acquired ", ftos(coins), " gold\n"));
				sound(player, CHAN_AUTO, "item/chest_coins.wav", 1, ATTN_NORM);
			}
		}
	}

	e = find(world, classname, "chestloot");
	while (e)
	{
		e_next = find(e, classname, "chestloot");
		if (e.owner == chest)
		{
			float amount = e.loot_amount;
			if (amount <= 0)
				amount = 1;
			float fits = Loot_Fits(player, e.netname, amount); // potions: only as many as fit, the rest stays (sv_inventory.qc)
			if (fits > 0)
			{
				if (AddToInventory(player, e.netname, fits))
				{
					EventLog(player, strcat("Acquired ", ftos(fits), " ", e.netname, "\n"));
					sound(player, CHAN_AUTO, "item/get.wav", 1, ATTN_NORM);
					Save_MarkInventory(player);
					if (fits < amount)
					{
						e.loot_amount = amount - fits;
						all_collected = FALSE;
					}
					else
						remove(e);
				}
				else
				{
					inventory_full = TRUE;
					all_collected = FALSE;
				}
			}
			else
			{
				sprint(player, PRINT_HIGH, sprintf("You can only hold %g %ss.\n", Potion_Cap(player.potion_shards), e.netname));
				all_collected = FALSE;
			}
		}
		e = e_next;
	}

	if (inventory_full)
		sprint(player, PRINT_HIGH, "Your inventory is full. The rest stays in the chest.\n");

	return all_collected;
};

void() chest_think;

// Player_Use dispatches th_use by overwriting .think/.nextthink, so every
// chest_use must restore the state timer it clobbered: a second F press while
// the lid was opening used to replace chest_think with chest_use, the OPENING
// state then never completed and no loot was ever granted (same for the
// respawn timer when collecting from an open chest).
void() Chest_RestoreThink =
{
	if (self.chest_state == CHEST_OPENING)
	{
		self.think = chest_think;
		self.nextthink = self.chest_state_time + 0.9; // lid clip length
	}
	else if (self.chest_state == CHEST_OPEN || self.chest_state == CHEST_OPEN_EMPTY)
	{
		self.think = chest_think;
		self.nextthink = self.chest_respawn_time;
		if (self.nextthink <= time)
			self.nextthink = time + 0.1;
	}
	else if (self.chest_state == CHEST_CLOSING)
	{
		self.think = chest_think;
		self.nextthink = self.chest_state_time + 0.7; // Close clip length
	}
	else
	{
		self.think = __NULL__;
		self.nextthink = 0;
	}
};

void() chest_use =
{
	entity player = self.user;

	if (player.classname != "player" || !player.loggedin || player.health <= 0)
	{
		Chest_RestoreThink();
		return;
	}
	if (vlen(player.origin - self.origin) > 160)
	{
		Chest_RestoreThink();
		return;
	}

	if (self.chest_state == CHEST_CLOSED)
	{
		self.chest_opener = player;
		self.chest_gold_given = FALSE;
		Loot_FillChest(self, self.loottable);
		Chest_SetState(self, CHEST_OPENING);
		sound(self, CHAN_AUTO, "item/chest_open.wav", 1, ATTN_NORM);
	}
	else if (self.chest_state == CHEST_OPEN)
	{
		if (Chest_HasLoot(self))
		{
			Chest_Collect(self, player);
			if (!Chest_HasLoot(self))
				Chest_SetState(self, CHEST_OPEN_EMPTY); // respawn deadline unchanged
		}
		else
		{
			Chest_SetState(self, CHEST_OPEN_EMPTY);
			sprint(player, PRINT_HIGH, "The chest is empty.\n");
		}
	}
	else if (self.chest_state == CHEST_OPEN_EMPTY)
	{
		sprint(player, PRINT_HIGH, "The chest is empty.\n");
	}

	Chest_RestoreThink();
};

void() chest_think =
{
	if (self.chest_state == CHEST_OPENING)
	{
		self.chest_respawn_time = time + self.respawn_finished;
		// loot goes to the opener if they are still here to take it;
		// otherwise it waits inside for whoever presses F next
		if (self.chest_opener && self.chest_opener.loggedin && self.chest_opener.health > 0)
		{
			if (vlen(self.chest_opener.origin - self.origin) <= 200)
				Chest_Collect(self, self.chest_opener);
		}
		self.chest_opener = world;
		if (Chest_HasLoot(self))
			Chest_SetState(self, CHEST_OPEN);
		else
			Chest_SetState(self, CHEST_OPEN_EMPTY);
		self.think = chest_think;
		self.nextthink = self.chest_respawn_time;
	}
	else if (self.chest_state == CHEST_OPEN || self.chest_state == CHEST_OPEN_EMPTY)
	{
		// respawn: clear anything left inside and close the lid
		entity e = find(world, classname, "chestloot");
		entity e_next;
		while (e)
		{
			e_next = find(e, classname, "chestloot");
			if (e.owner == self)
				remove(e);
			e = e_next;
		}
		Chest_SetState(self, CHEST_CLOSING);
		self.think = chest_think;
		self.nextthink = time + 0.7; // Close clip length
	}
	else if (self.chest_state == CHEST_CLOSING)
	{
		self.chest_respawn_time = 0;
		self.chest_gold_given = FALSE;
		Chest_SetState(self, CHEST_CLOSED);
		self.think = __NULL__;
	}
};

void() set_chest =
{
	if (self.model == "")
		self.model = "models/treasure_chest.glb";
	if (self.loottable == "")
		self.loottable = "chest_mines";
	if (self.respawn_finished <= 0)
		self.respawn_finished = 900;
	if (self.scale <= 0)
		self.scale = 1;

	PrecacheModelOnce(self.model);
	setmodel(self, self.model);
	setsize(self, [-22, -16, 0], [22, 16, 32]);
	self.solid = SOLID_SLIDEBOX;
	self.movetype = MOVETYPE_NONE;
	// model origin is floor centre and the bbox starts at z 0, so drop onto
	// the terrain/floor like bonfires and barrels: placement z is only a
	// starting height (the Elderfen chest copied the bonfire's z 90, but the
	// bonfire drops to the ground and the chest floated). A chest placed
	// exactly on a dungeon floor stays put.
	droptofloor();
	self.worldlight = TRUE;
	self.th_use = chest_use;

	Chest_SetState(self, CHEST_CLOSED);
	self.SendEntity = Chest_SendEntity;
	self.SendFlags |= CHEST_SEND_INIT | CHEST_SEND_STATE;
};
