// Tremor RPG foliage: wind sway for tree leaves, drawn by glsl/tremor_foliage.glsl
// (and glsl/tremor_foliage_rtlight.glsl for lanterns and other dynamic lights).
//
// The vertex shader moves the leaves in the GPU, so it costs a few ALU ops per vertex and nothing on the CPU,
// and every tree sways a little differently (the phase comes from the tree's world position).
// The trunk material isn't touched, so it stays still; the leaf crown leans downwind and flutters,
// most at the top of the tree and hardly at all where the branches meet the trunk.
// A felled tree lies flat, so its leaves stop moving on their own.
//
// Tuning cvars (uniforms, so changing them takes effect at once, no reload needed):
//   tremor_wind "x y s"    x y = direction the wind blows towards, s = strength
//                          (default "0.8 0.6 0.25" = a slight breeze; 1 = windy; 0 = still)
//   tremor_wind_speed      how fast it moves (default 1)
//
// These replace the shaders FTE generates from tree.glb's own material (double-sided, PBR metal 0 /
// roughness 0.5), except that the leaves are alpha TESTED (cutoff 0.5), not alpha blended, and
// roughness is raised to 0.9: fte_specularfactor is ORM order (occlusion, roughness, metalness),
// so the old "1 0 0.5 1" meant roughness 0 (clamped 0.04, mirror) and metalness 0.5 -- white sun
// sparkles on every leaf card. Leaves are matte: roughness 0.9, metalness 0.
// Blended surfaces don't write depth and FTE doesn't sort them back to front per tree, so far trees
// drew over near ones (and a tree's own leaf cards overlapped in the wrong order). The leaf texture's
// alpha is ~all 0 or 255, so testing looks the same, writes depth, and needs no sorting at all.
// bemode depthonly offers an alpha-tested shadow-map pass (glsl/tremor_foliage.glsl, #DEPTHONLY) that uses the
// same wind sway, so each leaf casts a leaf-shaped shadow instead of the whole card casting a solid board.
// FTE names gltf materials
// "<model path>/<material index>/<material name>" (mod_gltf_privatematerials 1, the default).
// The second block covers mod_gltf_privatematerials 0.
// FTE only reads shader scripts at startup / vid_reload, so restart the game after changing this file.

models/tree.glb/1/tree-branches-mix-diffuse.002
{
	cull disable
	program tremor_foliage#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.9 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode depthonly
	{
		cull disable
		program tremor_foliage#DEPTHONLY#ALPHATEST=>0.5
		{
			map $diffuse
			depthwrite
			maskcolor
		}
	}

	bemode rtlight
	{
		program tremor_foliage_rtlight#ORM#ALPHATEST=>0.5
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.9 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

tree-branches-mix-diffuse.002
{
	cull disable
	program tremor_foliage#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.9 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode depthonly
	{
		cull disable
		program tremor_foliage#DEPTHONLY#ALPHATEST=>0.5
		{
			map $diffuse
			depthwrite
			maskcolor
		}
	}

	bemode rtlight
	{
		program tremor_foliage_rtlight#ORM#ALPHATEST=>0.5
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.9 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

// Frostpine (misc_tree level 4+, 2026-12-25)
models/tree_frost.glb/0/frostpine
{
	cull disable
	program tremor_foliage#LEAF#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.9 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode depthonly
	{
		cull disable
		program tremor_foliage#DEPTHONLY#ALPHATEST=>0.5
		{
			map $diffuse
			depthwrite
			maskcolor
		}
	}

	bemode rtlight
	{
		program tremor_foliage_rtlight#ORM#ALPHATEST=>0.5
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.9 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

frostpine
{
	cull disable
	program tremor_foliage#LEAF#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.9 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode depthonly
	{
		cull disable
		program tremor_foliage#DEPTHONLY#ALPHATEST=>0.5
		{
			map $diffuse
			depthwrite
			maskcolor
		}
	}

	bemode rtlight
	{
		program tremor_foliage_rtlight#ORM#ALPHATEST=>0.5
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.9 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

// Hardwood and Elderwood (misc_tree level 2 and 3, 2026-12-26). Their bark is in tremor_matte.shader.
// #LEAF lights both sides of a leaf, about 2.4 times what the regular trees (tree.glb) get: at full base colour these glowed among them.
// fte_basefactor takes them down to match (2026-12-27).
models/tree_hardwood.glb/1/hardwood_leaves
{
	cull disable
	program tremor_foliage#LEAF#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5
	{
		map $diffuse
	}
	fte_basefactor 0.46 0.46 0.46 1
	fte_specularfactor 1 0.9 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode depthonly
	{
		cull disable
		program tremor_foliage#DEPTHONLY#ALPHATEST=>0.5
		{
			map $diffuse
			depthwrite
			maskcolor
		}
	}

	bemode rtlight
	{
		program tremor_foliage_rtlight#ORM#ALPHATEST=>0.5
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 0.46 0.46 0.46 1
		fte_specularfactor 1 0.9 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/tree_elderwood.glb/1/elderwood_leaves
{
	cull disable
	program tremor_foliage#LEAF#ORM#VC#IOR=1.50#NOOCCLUDE#ALPHATEST=>0.5
	{
		map $diffuse
	}
	fte_basefactor 0.46 0.46 0.46 1
	fte_specularfactor 1 0.9 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode depthonly
	{
		cull disable
		program tremor_foliage#DEPTHONLY#ALPHATEST=>0.5
		{
			map $diffuse
			depthwrite
			maskcolor
		}
	}

	bemode rtlight
	{
		program tremor_foliage_rtlight#ORM#ALPHATEST=>0.5
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 0.46 0.46 0.46 1
		fte_specularfactor 1 0.9 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}
