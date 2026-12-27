// Hair styles (written by dev/tools/hair/hair.py): coloured like the body, see tremor_body.shader. .glowmod y = hair index + 1.
// #HAIRONLY: the whole model is hair (no mask), and texels with alpha under 0.5 are holes, in the light pass too.

models/hair_classic_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_classic_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_classic_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_classic_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_buzz_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_buzz_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_slick_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_slick_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_tousled_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_tousled_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_bob_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_bob_m_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_bob_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_bob_f_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_long_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_long_m_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_long_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_long_f_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_ponytail_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_ponytail_m_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_ponytail_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_ponytail_f_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_topknot_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_topknot_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_braid_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_braid_m_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_braid_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_braid_f_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_mohawk_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_mohawk_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_pigtails_m.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_pigtails_m_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_m
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_pigtails_f.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/hair_pigtails_f_h.glb/0/Hair
{
	cull disable
	diffusemap textures/tremor_hair_f
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY#FEMALE
	{
		map $diffuse
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#HAIRONLY#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}
