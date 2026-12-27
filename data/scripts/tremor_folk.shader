// Townsfolk (written by dev/tools/folk/make_folk.py): skin and hair colour like the players (tremor_body.shader), and a dye for one garment.
// .glowmod: x = skin index + 1, y = hair index + 1, z = dye index + 1

models/folk_m1.glb/0/Body
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_m1
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_m1
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_m1.glb/0/Cloth
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_m2.glb/0/Body
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_m2
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_m2
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_m2.glb/0/Cloth
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_m3.glb/0/Body
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_m3
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_m3
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_m3.glb/0/Cloth
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_f1.glb/0/Body
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_f1
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_f1
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_f1.glb/0/Cloth
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_f2.glb/0/Body
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_f2
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_f2
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_f2.glb/0/Cloth
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_f3.glb/0/Body
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_f3
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_f3
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/folk_f3.glb/0/Cloth
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#CLOTHDYE#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.85 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#CLOTHDYE#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_folk_mask_cloth
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.85 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

