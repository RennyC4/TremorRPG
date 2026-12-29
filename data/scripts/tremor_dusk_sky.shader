// Ground mist of the Duskmarch: client/cl_dusk.qc, glsl/tremor_mist.glsl
tremor_mist
{
	program tremor_mist
	cull disable
	sort additive
	nopicmip
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
		blendfunc blend
	}
}

// Castle Dracula from far away: client/cl_dusk.qc, glsl/tremor_far.glsl
tremor_dusk_far_castle
{
	program tremor_far
	cull disable
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map textures/castle_far
	}
	{
		map textures/castle_far_glow
	}
}
tremor_dusk_far_rock
{
	program tremor_far
	cull disable
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map textures/tr_duskrock
	}
	{
		map textures/tr_black
	}
}
