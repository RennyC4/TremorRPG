// Tremor RPG plants under bonfires, torches and lanterns (2026-12-26).
//
// FTE's stock light pass ignores a leaf's alpha, both for textures named "{..." in a .bsp and for glTF models with
// alphaMode MASK. So each light painted the whole card, holes included: orange see-through rectangles around the palms in
// Dunewatch, pale squares around ferns and reeds near a lantern. Everything here is drawn with its holes, in every pass.
// Model plants use the same depthonly pass as the trees (alpha-tested, with wind). BSP plant textures keep
// noshadows: the world shadow pass has no per-texture alpha test, so a frond would cast a solid board's shadow.
//
// First the textures in the .bsp files (glsl/tremor_plant_rtlight.glsl), then the models (same programs as the trees, see
// tremor_foliage.shader, so they also sway a little in the wind).
// #LEAF also gives the models daylight: they were nearly black at noon (see tremor_foliage.glsl).
// A new plant model or leaf texture needs a block here too. FTE reads shader scripts at startup only.

{tr_palm
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.666#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.666
		{
			map $diffuse
			blendfunc add
		}
	}
}

{tr_leafc
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.666#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.666
		{
			map $diffuse
			blendfunc add
		}
	}
}

{tr_leafd
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.666#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.666
		{
			map $diffuse
			blendfunc add
		}
	}
}

{tr_ivyt
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.666#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.666
		{
			map $diffuse
			blendfunc add
		}
	}
}

{tr_ivy
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.666#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.666
		{
			map $diffuse
			blendfunc add
		}
	}
}

models/palm1.glb/0/palm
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

models/palm2.glb/0/palm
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

models/palm3.glb/0/palm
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

models/pine_small.glb/0/frostpine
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

models/reeds.glb/0/reeds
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

models/fern.glb/0/fern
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

models/flowers1.glb/0/flowers1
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

models/flowers2.glb/0/flowers2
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

models/drygrass.glb/0/drygrass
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

models/shrub_dry.glb/0/shrub_dry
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

// The banner in Elderfen's gates: cloth with a cut-out hem, same light pass
{tr_elder
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.5#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.5
		{
			map $diffuse
			blendfunc add
		}
	}
}

// spider webs in the dungeons
{tr_web
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.666#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.666
		{
			map $diffuse
			blendfunc add
		}
	}
}
