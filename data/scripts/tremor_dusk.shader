// Tremor RPG: the Duskmarch and Castle Dracula (2026-12-27). Pictures: dev/tools/maps/mktex_dusk.py.
//
// The three pictures with holes: wrought iron, briars, gear wheels. Without a block of their own every lamp would draw the whole card (see
// tremor_plants.shader). The bars are thin, so the hole starts at a lower alpha than leaves have it, or they vanish in the distance.
// The windows and the clock (tr_gothwin, tr_gothrose, tr_clockface) glow by their _luma pictures and need no block.
// FTE reads shader scripts at startup only.

{tr_ironfence
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.40#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.40
		{
			map $diffuse
			blendfunc add
		}
	}
}

{tr_thorns
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.40#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.40
		{
			map $diffuse
			blendfunc add
		}
	}
}

{tr_gear
{
	cull disable
	surfaceparm noshadows
	program defaultwall#MASK=0.50#MASKLT
	{
		map $diffuse
	}
	bemode rtlight
	{
		program tremor_plant_rtlight#ALPHATEST=>=0.50
		{
			map $diffuse
			blendfunc add
		}
	}
}

// the eyes of a portrait that follow you (client/cl_castle.qc): plain discs in the colour of the light that falls on them
tremor_dusk_eye
{
	cull disable
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $whiteimage
		blendfunc blend
		rgbgen vertex
		alphagen vertex
	}
}
