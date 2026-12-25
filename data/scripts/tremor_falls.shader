// Tremor RPG: the waterfalls off the floating islands (2026-12-25), glsl/tremor_falls.glsl.
// tr_wfall = the curtain, tr_wfoam = foam where it hits the water, tr_wmist = spray. Texture names in the vista_isle*.bsp maps.

tr_wfall
{
	program tremor_falls
	cull disable
	sort additive
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $diffuse
		blendfunc blend
	}
}

tr_wfoam
{
	program tremor_falls#FOAM
	cull disable
	sort additive
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $diffuse
		blendfunc blend
	}
}

tr_wmist
{
	program tremor_falls#MIST
	cull disable
	sort additive
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $diffuse
		blendfunc blend
	}
}
