// tremor_field 1 = a battlefield of the War Games: it has ground pictures of its own (textures/tremor_field_*, tools/terrain/wargames.py). Set by cl_wargames.qc
// Tremor RPG terrain (2026-12-25). Replaces FTE's built-in terrain shader for maps/*.hmp.
// "terrainshader" is the name the engine looks for. The program is glsl/terrain.glsl (our copy wins over the
// engine's built-in one): side projection on steep ground, sun shading, less visible tiling, dark caves.
// The last pass is the baked height texture (dev/tools/grass/grass_bake.py).
// FTE only reads shader scripts at startup / vid_reload.
terrainshader
{
	// two-sided: the engine's smooth cave mesh (Terr_CaveEmitQuad) is wound the other way round from the terrain,
	// so with culling on you'd look straight through cave walls and floors from the inside
	cull disable
	if tremor_field
		program terrain#FIELD
	else
		program terrain
	endif
	{
		map $diffuse
		rgbgen vertex
		alphagen vertex
	}
	{
		map $upperoverlay
	}
	{
		map $loweroverlay
	}
	{
		map $fullbright
	}
	{
		map $lightmap
	}
	{
		if tremor_field
			map $nearest:$clamp:$nosrgb:textures/tremor_field_height
		else
			map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
		endif
	}

	bemode rtlight
	{
		{
			map $diffuse
			blendfunc add
		}
		{
			map $upperoverlay
		}
		{
			map $loweroverlay
		}
		{
			map $fullbright
		}
		{
			map $lightmap
		}
		{
			map $shadowmap
		}
		{
			map $lightcubemap
		}
		program terrain#RTLIGHT
	}

	bemode depthdark
	{
		program depthonly
		{
			depthwrite
		}
	}

	bemode depthonly
	{
		program depthonly
		{
			depthwrite
			maskcolor
		}
	}
}
