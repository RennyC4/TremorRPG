// Skin / hair colour (Tremor RPG).
//
// One block per material that shows skin or hair: the two player bodies and the four eyelid patch models.
// They replace the shader FTE generates for these glTF materials (same settings: double sided, ORM, IOR 1, metal 0,
// roughness 0.75), and only add a recolour step to the diffuse colour, see glsl/tremor_body.glsl.
//
//   pass 0  $diffuse         the body / patch texture
//   pass 1  mask             R = skin, G = hair (dev/tools/appearance/body_mask_bake.py), `bmask` in the glsl
//   e_glowmod (QC: .glowmod) x = skin index + 1, y = hair index + 1.  1 1 1 (nothing set) = the original look.
//
// FEMALE selects the reference colours of the female texture. The mask is filtered like the diffuse texture
// (it follows gl_texturemode), so the recoloured area has the same edge as the painted one.
// Needs a restart or vid_reload after editing (FTE reads shader scripts at startup).

models/player_m.glb/0/Material_0
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_body_mask_m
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
			map $clamp:$nosrgb:textures/tremor_body_mask_m
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/player_f.glb/0/Material_0
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_body_mask_f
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
			map $clamp:$nosrgb:textures/tremor_body_mask_f
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/eyelids1_m.glb/0/Eyelids1
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_eyelid_mask_1_m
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
			map $clamp:$nosrgb:textures/tremor_eyelid_mask_1_m
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/eyelids1_f.glb/0/Eyelids1
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_eyelid_mask_1_f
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
			map $clamp:$nosrgb:textures/tremor_eyelid_mask_1_f
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/eyelids2_m.glb/0/Eyelids2
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_eyelid_mask_2_m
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
			map $clamp:$nosrgb:textures/tremor_eyelid_mask_2_m
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}

models/eyelids2_f.glb/0/Eyelids2
{
	cull disable
	program tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#FEMALE
	{
		map $diffuse
	}
	{
		map $clamp:$nosrgb:textures/tremor_eyelid_mask_2_f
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
			map $clamp:$nosrgb:textures/tremor_eyelid_mask_2_f
		}
		fte_basefactor 1 1 1 1
		fte_specularfactor 1 0.75 0 1
		fte_fullbrightfactor 0 0 0 1
	}
}
