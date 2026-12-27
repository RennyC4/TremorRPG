//
// Ground clutter: grass on the grass-painted parts of the overworld terrain (2026-12-04)
//
// FTE's own clutter (r_clutter_density / fte_clutter) can't do this on a heightmap: for terrain it uses one
// shader for the whole map, so grass would grow everywhere (sand, dirt, cliffs, under water). Instead:
//  - models/tremor_grass.iqm is a field of grass tufts, a pattern that repeats every GRASS_TILE units
//  - this draws it every frame around the camera, moved in GRASS_TILE steps so every tuft stays put in the world
//  - the vertex shader (glsl/tremor_grass.glsl) puts each tuft on the terrain and only keeps the ones on
//    grass / grass2 (read from textures/tremor_grass_mask.png), shrinks them away with distance and sways
//    them with the same wind as the trees (tremor_wind, cl_wind.qc)
// It's one model, so it costs one entity and a few draw calls; the CPU does nothing per tuft.
//
// Far grass (2026-12-06): the near field only reaches GRASS_NEARDIST. When tremor_grass_distance is set further
// (Settings menu: Grass Distance, up to GRASS_FARDIST) a second model is drawn the same way,
// models/tremor_grass_far.iqm: a ring from GRASS_NEARDIST to GRASS_FARDIST with every 4th tuft only, which the
// shader makes bigger. The two models never hold the same tuft, and the shader blends the near field into the
// far ring's thinner pattern before the near field ends. At GRASS_NEARDIST or less nothing changes.
//
// The textures come from the terrain itself. After editing world.hmp's terrain (heights, painting, holes) or
// moving a set_prop building, run data/dev/tools/grass/grass_bake.py and restart the game (or vid_reload).
// CSAddon terrain mode previews grass painting live and its Grass + / Grass - tools record override
// strokes to grass_strokes.txt, which the bake applies over the terrain-derived mask.
//
// Cvars:
//   tremor_grass 0/1          off / on (default 1)
//   tremor_grass_density 0..1 fraction of the tufts drawn (default 1)
//   tremor_grass_distance     how far it's drawn, 64 .. 4096 (default 3072, lowered from 4096 in the
//                             2026-12-23 framerate cook: the 3072..4096 ring is fogged to invisibility
//                             and was ~half the far field's vertex work; the slider still goes to 4096);
//                             above 1280 the far ring is drawn too
//   tremor_grass_tint "r g b" / tremor_grass_tint2 "r g b"   colour on grass / grass2
//
// Grass switches itself off (with one console message) if gl_compress is on, d_mipcap doesn't start at 0 or
// gl_max_size is below 2048: those change the height texture as it's loaded, which would misplace the grass.
//

var float autocvar_tremor_grass = 1;
var float autocvar_tremor_grass_debug = 0;   // see Grass_Draw: prints the grass state, the shader draws every tuft

#define GRASS_MODEL "models/tremor_grass.iqm"
#define GRASS_FAR_MODEL "models/tremor_grass_far.iqm"
#define GRASS_NEARDIST 1280         // the near model's reach; must match GRASS_RADIUS in grass_assets.py and the shader
#define GRASS_FARDIST 4096          // the far ring's reach; must match FAR_RADIUS in grass_assets.py and the shader
#define GRASS_TILE 256              // the model's repeat; must match GRASS_TILE in dev/tools/grass/grass_assets.py
#define GRASS_MAP "world.hmp"       // the textures are baked for this map only

entity grass_ent;
entity grass_far_ent;       // the far ring, only drawn when tremor_grass_distance > GRASS_NEARDIST
float grass_precached;      // near model queued with the loader (Grass_Init / first Grass_Draw)
float grass_far_precached;  // far model queued (only when tremor_grass_distance > GRASS_NEARDIST)
float grass_next_check;
float grass_blocked;        // a texture setting would corrupt the baked height texture, see Grass_SettingsOK
float grass_warned;
float grass_next_debug;

// The shader reads exact terrain heights out of textures/tremor_grass_height.png. These settings would change
// that texture when it's loaded (lossy compression, dropping its top mip level, shrinking it), which would put
// the grass at the wrong height, so grass is switched off while any of them is set.
float() Grass_SettingsOK =
{
	float maxsize;
	if (cvar("gl_compress") != 0)
		return FALSE;
	if (stof(cvar_string("d_mipcap")) > 0)      // first number = the top mip level used
		return FALSE;
	maxsize = cvar("gl_max_size");
	if (maxsize > 0 && maxsize < 2048)
		return FALSE;
	return TRUE;
};

// Create a cvar with a default. FTE's registercvar only uses the value when it's given 3 arguments
// (callargc > 2), so registercvar(name, value) creates an EMPTY cvar. Also repairs one left empty.
void(string name, string value) Grass_Cvar =
{
	registercvar(name, value, 0);
	if (cvar_string(name) == "")
		cvar_set(name, value);
};

// Spawns (or reuses) one of the grass entities and sets it up; returns it.
entity(entity e, string mdl) Grass_SetupEnt =
{
	if (!e)
		e = spawn();
	else if (wasfreed(e))
		e = spawn();
	setmodel(e, mdl);
	e.drawmask = 0;                 // only drawn by Grass_Draw, never by addentities()
	e.renderflags = RF_NOSHADOW;    // no shadows from it (the shader keeps it out of them too)
	e.angles = '0 0 0';             // the shader relies on no rotation and no scale
	e.scale = 1;
	e.solid = SOLID_NOT;
	return e;
};

// From CSQC_WorldLoaded
void() Grass_Init =
{
	GroundLight_Init(); // lamp light for the grass and the stones (cl_customdefs.qc)
	// The shader reads these as uniforms; an empty one reads as 0 (density 0 hides every tuft, tint 0 is black).
	Grass_Cvar("tremor_grass", "1");
	Grass_Cvar("tremor_grass_density", "1");
	Grass_Cvar("tremor_grass_distance", "3072"); // was 4096, see the header note
	Grass_Cvar("tremor_grass_tint", "0.31 0.31 0.11");
	Grass_Cvar("tremor_grass_tint2", "0.57 0.53 0.36");
	Grass_Cvar("tremor_grass_debug", "0");
	// CSAddon live grass-brush preview (editor_terrain.qc): stroke count + 32
	// "x y radius strength" circles for the shader. 0 = off, the player default;
	// the editor clears it on close so preview never leaks into normal play.
	Grass_Cvar("tremor_grass_preview", "0");
	cvar_set("tremor_grass_preview", "0"); // never inherit a stale editor preview across world loads
	{
		float gi;
		for (gi = 0; gi < 32; gi += 1)
			Grass_Cvar(sprintf("tremor_grass_stroke%g", gi), "0 0 0 0");
	}

	// Load-time (2026-12-23): the near + far fields are 8.4MB + 16.2MB of
	// IQM. Only queue them when this map can draw grass and grass is on
	// (far only when the distance setting uses it); a dungeon load or
	// tremor_grass 0 used to queue both anyway. precache_model only queues
	// async loader work, but setmodel blocks until the model is loaded, so
	// entity setup is deferred to the first Grass_Draw (Grass_EnsureEnts),
	// by which time the queued load has had the rest of world load to run.
	// Toggling grass on / raising the distance mid-map still works: the
	// first eligible Grass_Draw queues and sets up whatever is missing.
	if (autocvar_tremor_grass > 0)
	if (substring(world.model, -strlen(GRASS_MAP), strlen(GRASS_MAP)) == GRASS_MAP)
	{
		if (!grass_precached)
		{
			precache_model(GRASS_MODEL);
			grass_precached = TRUE;
		}
		if (cvar("tremor_grass_distance") > GRASS_NEARDIST)
		if (!grass_far_precached)
		{
			precache_model(GRASS_FAR_MODEL);
			grass_far_precached = TRUE;
		}
	}

	grass_next_check = 0;
	grass_warned = FALSE;
};

// Queue (if Grass_Init didn't) and set up the grass entities on first use.
// setmodel blocks until its model finishes loading, so this runs on the
// first eligible frame rather than in CSQC_WorldLoaded (see Grass_Init).
void() Grass_EnsureEnts =
{
	if (!grass_precached)
	{
		precache_model(GRASS_MODEL);
		grass_precached = TRUE;
	}
	if (!grass_ent || wasfreed(grass_ent))
	{
		grass_ent = Grass_SetupEnt(grass_ent, GRASS_MODEL);
		grass_ent.classname = "grass_field";
	}
	if (cvar("tremor_grass_distance") > GRASS_NEARDIST)
	{
		if (!grass_far_precached)
		{
			precache_model(GRASS_FAR_MODEL);
			grass_far_precached = TRUE;
		}
		if (!grass_far_ent || wasfreed(grass_far_ent))
		{
			grass_far_ent = Grass_SetupEnt(grass_far_ent, GRASS_FAR_MODEL);
			grass_far_ent.classname = "grass_field_far";
		}
	}
};

// Every frame from CSQC_UpdateView, with the final camera position, before renderscene().
void(vector vieworg) Grass_Draw =
{
	if (autocvar_tremor_grass_debug > 0 && cltime >= grass_next_debug)
	{
		// diagnostics, every 2 seconds: is it drawn, with what model, where
		grass_next_debug = cltime + 2;
		print(sprintf("grass: on %g, map \"%s\", blocked %g, view %v\n", autocvar_tremor_grass, world.model, grass_blocked, vieworg));
		print(sprintf("grass: density \"%s\", distance \"%s\", tint \"%s\", tint2 \"%s\", world lightmaps \"%s\"\n",
			cvar_string("tremor_grass_density"), cvar_string("tremor_grass_distance"), cvar_string("tremor_grass_tint"),
			cvar_string("tremor_grass_tint2"), cvar_string("r_shadow_realtime_world_lightmaps")));
		if (grass_ent)
			print(sprintf("grass: entity %g, freed %g, model \"%s\", modelindex %g, origin %v\n",
				num_for_edict(grass_ent), wasfreed(grass_ent), grass_ent.model, grass_ent.modelindex, grass_ent.origin));
		else
			print("grass: no entity (Grass_Init didn't run)\n");
		if (grass_far_ent)
			print(sprintf("grass: far entity %g, freed %g, model \"%s\", modelindex %g, drawn %g\n",
				num_for_edict(grass_far_ent), wasfreed(grass_far_ent), grass_far_ent.model, grass_far_ent.modelindex,
				cvar("tremor_grass_distance") > GRASS_NEARDIST));
	}

	if (autocvar_tremor_grass <= 0)
		return;
	if (cvar("tremor_grass_density") <= 0)
	if (autocvar_tremor_grass_debug <= 0)
		return; // density 0 hides every tuft in the shader; don't submit the fields at all
	if (substring(world.model, -strlen(GRASS_MAP), strlen(GRASS_MAP)) != GRASS_MAP)
		return; // dungeons and other maps have no baked grass

	if (cltime >= grass_next_check)
	{
		grass_next_check = cltime + 1;
		grass_blocked = !Grass_SettingsOK();
		if (grass_blocked && !grass_warned)
		{
			grass_warned = TRUE;
			print("Grass is off: it needs gl_compress 0, d_mipcap starting at 0 and gl_max_size 0 or at least 2048\n");
		}
	}
	if (grass_blocked)
		return;
	Grass_EnsureEnts(); // after the blocked check: never load a field that won't draw
	if (!grass_ent || wasfreed(grass_ent))
		return;

	// snap to the pattern so the tufts don't slide; z isn't used (the shader puts them on the ground)
	grass_ent.origin_x = floor(vieworg_x / GRASS_TILE) * GRASS_TILE;
	grass_ent.origin_y = floor(vieworg_y / GRASS_TILE) * GRASS_TILE;
	grass_ent.origin_z = 0;
	if (autocvar_tremor_grass_debug > 0)
		grass_ent.origin_z = vieworg_z - 40; // if the shader isn't running, the flat field shows up just below the eye
	addentity(grass_ent);

	// the far ring: same origin, so its tufts line up with the near field's. The shader blends towards it
	// exactly when this is true (it compares the same distance with the same GRASS_NEARDIST).
	// (nested ifs: this project compiles with && / || not short-circuiting)
	if (cvar("tremor_grass_distance") * draw_auto_grass > GRASS_NEARDIST) // draw_auto_grass: Draw Distance on Auto (cl_customdefs.qc)
	if (grass_far_ent)
	if (!wasfreed(grass_far_ent))
	{
		grass_far_ent.origin = grass_ent.origin;
		addentity(grass_far_ent);
	}
};
