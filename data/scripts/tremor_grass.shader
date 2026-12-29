// tremor_field 1 = a battlefield of the War Games: it has ground pictures of its own (textures/tremor_field_*, tools/terrain/wargames.py). Set by cl_wargames.qc
// Tremor RPG ground clutter: grass on the grass-painted terrain, drawn by glsl/tremor_grass.glsl.
//
// models/tremor_grass.iqm uses this material. cl_grass.qc draws that model around the camera; the vertex
// shader puts every tuft on the terrain and hides the ones that aren't on grass.
//
// The textures (rebuild with dev/tools/grass/grass_bake.py after editing the terrain):
//   textures/tremor_grass_blades.png   the blade clumps (alpha tested)
//   textures/tremor_grass_height.png   terrain heights, read exactly (no filtering)
//   textures/tremor_grass_mask.png     where grass grows / ground light / grass vs grass2 (read exactly, the shader blends)
//
// Every render mode that draws this model is given the grass program, so the field is never drawn flat:
// normal view, dynamic lights (lanterns, torches), depth-only and crepuscular (sun ray) passes.
// It doesn't cast shadows (noshadows here, RF_NOSHADOW on the entity).
//
// Tuning cvars: tremor_grass, tremor_grass_density, tremor_grass_distance, tremor_grass_tint,
// tremor_grass_tint2 (see glsl/tremor_grass.glsl and cl_grass.qc). Uniforms, so no reload needed.
// FTE only reads shader scripts at startup / vid_reload, so restart the game after changing this file.

tremor_grass
{
	cull disable
	nopicmip
	surfaceparm noshadows
	surfaceparm nomarks
	// No pass per dynamic light: each one drew the whole field again (2026-12-25, over half of all triangles in
	// Elderfen at night). The lamps near the player are added in the normal pass instead (tremor_glight0..5).
	surfaceparm nodlight
	if tremor_field
		program tremor_grass#FIELD
	else
		program tremor_grass
	endif
	{
		map textures/tremor_grass_blades
	}
	{
		if tremor_field
			map $nearest:$clamp:$nosrgb:textures/tremor_field_height
		else
			map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
		endif
	}
	{
		if tremor_field
			map $nearest:$clamp:$nosrgb:textures/tremor_field_mask
		else
			map $nearest:$clamp:$nosrgb:textures/tremor_grass_mask
		endif
	}

	bemode rtlight
	{
		if tremor_field
			program tremor_grass#FIELD#RTLIGHT
		else
			program tremor_grass#RTLIGHT
		endif
		{
			map textures/tremor_grass_blades
			blendfunc add
		}
		{
			if tremor_field
				map $nearest:$clamp:$nosrgb:textures/tremor_field_height
			else
				map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
			endif
		}
		{
			if tremor_field
				map $nearest:$clamp:$nosrgb:textures/tremor_field_mask
			else
				map $nearest:$clamp:$nosrgb:textures/tremor_grass_mask
			endif
		}
	}

	bemode depthonly
	{
		if tremor_field
			program tremor_grass#FIELD#DEPTHONLY
		else
			program tremor_grass#DEPTHONLY
		endif
		{
			map textures/tremor_grass_blades
			depthwrite
			maskcolor
		}
		{
			if tremor_field
				map $nearest:$clamp:$nosrgb:textures/tremor_field_height
			else
				map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
			endif
		}
		{
			if tremor_field
				map $nearest:$clamp:$nosrgb:textures/tremor_field_mask
			else
				map $nearest:$clamp:$nosrgb:textures/tremor_grass_mask
			endif
		}
	}

	bemode crepuscular
	{
		if tremor_field
			program tremor_grass#FIELD#CREPUSCULAR
		else
			program tremor_grass#CREPUSCULAR
		endif
		{
			map textures/tremor_grass_blades
		}
		{
			if tremor_field
				map $nearest:$clamp:$nosrgb:textures/tremor_field_height
			else
				map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
			endif
		}
		{
			if tremor_field
				map $nearest:$clamp:$nosrgb:textures/tremor_field_mask
			else
				map $nearest:$clamp:$nosrgb:textures/tremor_grass_mask
			endif
		}
	}
}
