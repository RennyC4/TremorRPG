// Tremor RPG: models without any shine (2026-12-26).
//
// FTE writes a glTF material's metallicFactor and roughnessFactor into fte_specularfactor in that order, but its shaders read
// the second number as roughness and the third as metalness. So a material that says "not metal, fully rough" (bark, fur, wood)
// was drawn as polished metal: dark, with hard white sparkles wherever the normal map caught a light. Everything here is drawn
// with the MATTE mode of glsl/tremor_foliage*.glsl instead: plain light and shade, normal map included, no PBR and no highlight,
// from the sky and from every lamp. (Leaves, palms and pines are in tremor_foliage.shader / tremor_plants.shader.)
// The names are "<model>/<material index>/<material name>". FTE reads shader scripts at startup only.

// tree trunks
models/tree.glb/0/tree-04.002
{
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/tree2.glb/0/Tree
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/tree_hardwood.glb/0/hardwood_bark
{
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/tree_elderwood.glb/0/elderwood_bark
{
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

// the logs a felled tree drops
models/lumberbundle.glb/0/tripo_mat_5df9a8cb
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

// town cats
models/cat.glb/0/CatCoat
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

// barrels (dev/tools/barrel/make_barrel.py)
models/barrel.glb/0/barrel_mat
{
	program tremor_foliage#MATTE#ORM#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

// Sarzac, the cooks and the blacksmiths: by lamplight their skin and cloth looked like polished metal
models/wizard_f.glb/0/tripo_mat_53dd38c3
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/wizard_f.glb/1/witch_face
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/wizard_f.glb/2/witch_hair
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/chef_m.glb/0/tripo_mat_b3501fb2
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/chef_m.glb/1/chef_extra
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/smith_m.glb/0/tripo_mat_f77455a3
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/smith_m.glb/1/smith_extra
{
	cull disable
	program tremor_foliage#MATTE#ORM#VC#IOR=1.00#NOOCCLUDE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 1 0 1
	fte_fullbrightfactor 0 0 0 1

	bemode rtlight
	{
		program tremor_foliage_rtlight#MATTE#ORM
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 1 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}
