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

// the cascade in the hills (bsps/vista_falls.bsp): closed blocks, so it writes depth
tr_wcasc
{
	program tremor_falls#CASC
	surfaceparm nodlight
	surfaceparm nomarks
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
}

// the churning water at the foot of every drop
tr_wboil
{
	program tremor_falls#CASC#BOIL
	surfaceparm nodlight
	surfaceparm nomarks
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
}
