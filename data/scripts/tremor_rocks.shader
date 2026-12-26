// Tremor RPG ground clutter: stones, pebbles and gravel on sandy and barren terrain, drawn by glsl/tremor_rocks.glsl.
//
// models/tremor_rocks.iqm uses this material. cl_rocks.qc draws that model around the camera; the vertex
// shader puts every stone on the terrain and hides the ones that aren't on stony ground.
//
// The textures (rebuild after editing the terrain: dev/tools/grass/grass_bake.py, then dev/tools/rocks/rocks_bake.py):
//   textures/tremor_grass_height.png   terrain heights, read exactly (shared with the grass)
//   textures/tremor_rocks_mask.png     where stones lie / ground light / sand vs soil (read exactly, the shader blends)
//
// Every render mode that draws this model is given the rocks program, so the stones are never drawn flat:
// normal view, dynamic lights (lanterns, torches), depth-only and crepuscular (sun ray) passes.
// They don't cast shadows (noshadows here, RF_NOSHADOW on the entity).
//
// Tuning cvars: tremor_rocks, tremor_rocks_density, tremor_rocks_distance (see glsl/tremor_rocks.glsl and
// cl_rocks.qc). Uniforms, so no reload needed.
// FTE only reads shader scripts at startup / vid_reload, so restart the game after changing this file.

tremor_rocks
{
	cull disable
	nopicmip
	surfaceparm noshadows
	surfaceparm nomarks
	// No pass per dynamic light: each one drew the whole field again (2026-12-25, over half of all triangles in
	// Elderfen at night). The lamps near the player are added in the normal pass instead (tremor_glight0..5).
	surfaceparm nodlight
	program tremor_rocks
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_rocks_mask
	}

	bemode rtlight
	{
		program tremor_rocks#RTLIGHT
		{
			map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
			blendfunc add
		}
		{
			map $nearest:$clamp:$nosrgb:textures/tremor_rocks_mask
		}
	}

	bemode depthonly
	{
		program tremor_rocks#DEPTHONLY
		{
			map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
			depthwrite
			maskcolor
		}
		{
			map $nearest:$clamp:$nosrgb:textures/tremor_rocks_mask
		}
	}

	bemode crepuscular
	{
		program tremor_rocks#CREPUSCULAR
		{
			map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
		}
		{
			map $nearest:$clamp:$nosrgb:textures/tremor_rocks_mask
		}
	}
}
