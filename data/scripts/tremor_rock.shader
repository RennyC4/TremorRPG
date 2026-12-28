// Tremor RPG: natural surfaces of the .bsp props and maps, drawn by glsl/tremor_rock.glsl (2026-12-27).
// The picture is projected from three sides, so it has no seams between brush faces. Use these textures on anything that grew or
// broke off: boulders, cliffs, mounds, leaf masses. Cut stone, wood, walls and floors keep their own texture alignment (bl.py).
// Moss, grass and snow lie on top by themselves: put one texture on the whole rock, not another one on its upper faces.
// FTE only reads shader scripts at startup / vid_reload, so restart the game after changing this file.

// bare grey rock
tr_cliff
{
	program tremor_rock
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT
		{
			map $diffuse
			blendfunc add
		}
	}
}

// grey rock, moss and grass on what faces up
tr_cliffm
{
	diffusemap textures/tr_cliff
	normalmap textures/tr_cliff_norm
	program tremor_rock#TOP=1#TOPAT=0.70#TOPSOFT=0.20
	{
		map $diffuse
	}
	{
		map textures/tr_grass
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#TOP=1#TOPAT=0.70#TOPSOFT=0.20
		{
			map $diffuse
			blendfunc add
		}
		{
			map textures/tr_grass
		}
	}
}

// the same, but grown over: the floating isles
tr_cliffg
{
	diffusemap textures/tr_cliff
	normalmap textures/tr_cliff_norm
	program tremor_rock#TOP=1#TOPAT=0.40#TOPSOFT=0.12
	{
		map $diffuse
	}
	{
		map textures/tr_grass
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#TOP=1#TOPAT=0.40#TOPSOFT=0.12
		{
			map $diffuse
			blendfunc add
		}
		{
			map textures/tr_grass
		}
	}
}

// grey rock with snow lying on it
tr_cliffs
{
	diffusemap textures/tr_cliff
	normalmap textures/tr_cliff_norm
	program tremor_rock#TOP=1#TOPAT=0.50#TOPSOFT=0.10
	{
		map $diffuse
	}
	{
		map textures/tr_snow
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#TOP=1#TOPAT=0.50#TOPSOFT=0.10
		{
			map $diffuse
			blendfunc add
		}
		{
			map textures/tr_snow
		}
	}
}

// red desert rock
tr_mesa
{
	program tremor_rock#RSCALE=224.0
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=224.0
		{
			map $diffuse
			blendfunc add
		}
	}
}

px_rock05
{
	program tremor_rock
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT
		{
			map $diffuse
			blendfunc add
		}
	}
}

tr_snow
{
	program tremor_rock#RSCALE=160.0
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=160.0
		{
			map $diffuse
			blendfunc add
		}
	}
}

tr_sod
{
	program tremor_rock#RSCALE=192.0
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=192.0
		{
			map $diffuse
			blendfunc add
		}
	}
}

// leaf masses
tr_leaf
{
	surfaceparm noshadows
	program tremor_rock#RSCALE=200.0#LEAFY=1
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=200.0#LEAFY=1
		{
			map $diffuse
			blendfunc add
		}
	}
}

tr_pine
{
	surfaceparm noshadows
	program tremor_rock#RSCALE=110.0#LEAFY=1
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=110.0#LEAFY=1
		{
			map $diffuse
			blendfunc add
		}
	}
}

tr_pines
{
	surfaceparm noshadows
	program tremor_rock#RSCALE=110.0#LEAFY=1
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=110.0#LEAFY=1
		{
			map $diffuse
			blendfunc add
		}
	}
}

// bark of the great trees: moss on the upper side of roots and limbs
tr_barkm
{
	diffusemap textures/tr_bark
	normalmap textures/tr_bark_norm
	program tremor_rock#MAPUV=1#TOP=1#TOPAT=0.88#TOPSOFT=0.24#TOPSCALE=150.0
	{
		map $diffuse
	}
	{
		map textures/tr_grass
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#MAPUV=1#TOP=1#TOPAT=0.88#TOPSOFT=0.24#TOPSCALE=150.0
		{
			map $diffuse
			blendfunc add
		}
		{
			map textures/tr_grass
		}
	}
}

rock_1b
{
	program tremor_rock#RSCALE=160.0
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=160.0
		{
			map $diffuse
			blendfunc add
		}
	}
}

cliff
{
	program tremor_rock
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT
		{
			map $diffuse
			blendfunc add
		}
	}
}

tr_sanddrift
{
	program tremor_rock#RSCALE=128.0
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=128.0
		{
			map $diffuse
			blendfunc add
		}
	}
}

tr_snowdrift
{
	program tremor_rock#RSCALE=160.0
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_rock#RTLIGHT#RSCALE=160.0
		{
			map $diffuse
			blendfunc add
		}
	}
}
