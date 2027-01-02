// Beards and make-up (written by dev/tools/hair/face.py): a patch of the face in the body's own shader, see tremor_body.shader, and locks as in tremor_hair.shader.

models/face_stubble_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_stubble_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_stubble_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_moustache_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_moustache_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_moustache_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_moustache_m.glb/1/Beard
{
	cull disable
	diffusemap textures/tremor_beard_m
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

models/face_goatee_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_goatee_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_goatee_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_goatee_m.glb/1/Beard
{
	cull disable
	diffusemap textures/tremor_beard_m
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

models/face_chops_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_chops_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_chops_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_chops_m.glb/1/Beard
{
	cull disable
	diffusemap textures/tremor_beard_m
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

models/face_full_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_full_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_full_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_full_m.glb/1/Beard
{
	cull disable
	diffusemap textures/tremor_beard_m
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

models/face_long_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_long_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_long_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_long_m.glb/1/Beard
{
	cull disable
	diffusemap textures/tremor_beard_m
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

models/face_braided_m.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_braided_m_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_braided_m_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_braided_m.glb/1/Beard
{
	cull disable
	diffusemap textures/tremor_beard_m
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

models/face_braided_m.glb/2/Hair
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

models/face_rose_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_rose_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_rose_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_crimson_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_crimson_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_crimson_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_kohl_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_kohl_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_kohl_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_smoke_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_smoke_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_smoke_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_gilded_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_gilded_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_gilded_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_woad_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_woad_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_woad_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/face_warpaint_f.glb/0/Face
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_face_warpaint_f_mask
	}
	fte_basefactor 1 1 1 1
	fte_specularfactor 1 0.75 0 1
	fte_fullbrightfactor 0 0 0 1
	bemode rtlight
	{
		program tremor_body_rtlight#ORM#BODYTINT#FEMALE
		{
			map $diffuse
			blendfunc add
		}
		{
			map $clamp:$nosrgb:textures/tremor_face_warpaint_f_mask
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}
