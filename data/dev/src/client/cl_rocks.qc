//
// Ground clutter: stones, pebbles and gravel on the sandy and barren parts of the overworld terrain (2026-12-07)
//
// Works exactly like the grass (cl_grass.qc), with its own model, shader and mask:
//  - models/tremor_rocks.iqm is a field of small low-poly stones, a pattern that repeats every ROCK_TILE units
//    (four sizes: gravel, pebbles, stones and a few bigger rocks; the small ones only near the camera)
//  - this draws it every frame around the camera, moved in ROCK_TILE steps so every stone stays put in the world
//  - the vertex shader (glsl/tremor_rocks.glsl) puts each stone on the terrain and only keeps the ones on dirt,
//    sand and rock-painted ground (read from textures/tremor_rocks_mask.png), in clumps, and sinks them away
//    with distance. It reads the same height texture as the grass (textures/tremor_grass_height.png).
// It's one model, so it costs one entity and a few draw calls; the CPU does nothing per stone.
//
// The textures come from the terrain itself. After editing world.hmp's terrain (heights, painting, holes) or
// moving a set_prop building, run data/dev/tools/grass/grass_bake.py AND data/dev/tools/rocks/rocks_bake.py,
// then restart the game.
//
// Cvars:
//   tremor_rocks 0/1          off / on (default 1)
//   tremor_rocks_density 0..1 fraction of the stones drawn (default 1)
//   tremor_rocks_distance     how far they're drawn, 64 .. 1536 (default 1536); gravel and pebbles stop sooner
//   tremor_rocks_debug 0/1    1 = draw every stone within 600 units, ignoring the mask
//
// Like the grass, the stones switch themselves off if gl_compress is on, d_mipcap doesn't start at 0 or
// gl_max_size is below 2048 (Grass_SettingsOK): those change the height texture as it's loaded.
// Needs cl_grass.qc compiled before this file (Grass_Cvar, Grass_SettingsOK).
//

var float autocvar_tremor_rocks = 1;

#define ROCK_MODEL "models/tremor_rocks.iqm"
#define ROCK_TILE 256               // the model's repeat; must match ROCK_TILE in dev/tools/rocks/rocks_assets.py
#define ROCK_MAP "world.hmp"        // the textures are baked for this map only

entity rock_ent;
float rock_precached;       // stone field queued with the loader (Rocks_Init / first Rocks_Draw)
float rock_next_check;
float rock_blocked;         // a texture setting would corrupt the baked height texture, see Grass_SettingsOK
float rock_warned;

// From CSQC_WorldLoaded, after Grass_Init
void() Rocks_Init =
{
	// The shader reads these as uniforms; an empty one reads as 0 (density 0 hides every stone).
	Grass_Cvar("tremor_rocks", "1");
	Grass_Cvar("tremor_rocks_density", "1");
	Grass_Cvar("tremor_rocks_distance", "1536");
	Grass_Cvar("tremor_rocks_debug", "0");

	// Load-time (2026-12-23): same as the grass (cl_grass.qc). The stone
	// field is 15.5MB of IQM; only queue it when this map can draw stones
	// and stones are on, and defer the blocking setmodel to the first
	// Rocks_Draw. Toggling tremor_rocks on mid-map still works.
	if (autocvar_tremor_rocks > 0)
	if (substring(world.model, -strlen(ROCK_MAP), strlen(ROCK_MAP)) == ROCK_MAP)
	if (!rock_precached)
	{
		precache_model(ROCK_MODEL);
		rock_precached = TRUE;
	}

	rock_next_check = 0;
	rock_warned = FALSE;
};

// Queue (if Rocks_Init didn't) and set up the stone entity on first use.
void() Rocks_EnsureEnt =
{
	if (!rock_precached)
	{
		precache_model(ROCK_MODEL);
		rock_precached = TRUE;
	}
	if (!rock_ent || wasfreed(rock_ent))
	{
		rock_ent = spawn();
		setmodel(rock_ent, ROCK_MODEL);
		rock_ent.classname = "rock_field";
		rock_ent.drawmask = 0;                  // only drawn by Rocks_Draw, never by addentities()
		rock_ent.renderflags = RF_NOSHADOW;     // no shadows from it (the material keeps it out of them too)
		rock_ent.angles = '0 0 0';              // the shader relies on no rotation and no scale
		rock_ent.scale = 1;
		rock_ent.solid = SOLID_NOT;
	}
};

// Every frame from CSQC_UpdateView, with the final camera position, before renderscene().
void(vector vieworg) Rocks_Draw =
{
	if (autocvar_tremor_rocks <= 0)
		return;
	if (cvar("tremor_rocks_density") <= 0)
	if (cvar("tremor_rocks_debug") <= 0)
		return; // density 0 hides every stone in the shader; don't submit the field at all
	if (substring(world.model, -strlen(ROCK_MAP), strlen(ROCK_MAP)) != ROCK_MAP)
		return; // dungeons and other maps have no baked mask

	if (cltime >= rock_next_check)
	{
		rock_next_check = cltime + 1;
		rock_blocked = !Grass_SettingsOK();
		if (rock_blocked)
		if (!rock_warned)
		{
			rock_warned = TRUE;
			print("Ground stones are off: they need gl_compress 0, d_mipcap starting at 0 and gl_max_size 0 or at least 2048\n");
		}
	}
	if (rock_blocked)
		return;
	Rocks_EnsureEnt(); // after the blocked check: never load a field that won't draw
	if (!rock_ent || wasfreed(rock_ent))
		return;

	// snap to the pattern so the stones don't slide; z isn't used (the shader puts them on the ground)
	rock_ent.origin_x = floor(vieworg_x / ROCK_TILE) * ROCK_TILE;
	rock_ent.origin_y = floor(vieworg_y / ROCK_TILE) * ROCK_TILE;
	rock_ent.origin_z = 0;
	if (cvar("tremor_rocks_debug") > 0)
		rock_ent.origin_z = vieworg_z - 40; // if the shader isn't running, the stones show up just below the eye
	addentity(rock_ent);
};
