// The sun and moon, drawn by cl_sky.qc (SkyOrb_Update) with glsl/tremor_sun.glsl and glsl/tremor_moon.glsl.
// Additive, no depth write (so they never hide anything), depth tested (so terrain, trees and roofs hide
// them), two-sided, unfogged (the programs have no fog permutation), no shadows, lights or decals.
tremor_sun
{
	program tremor_sun
	cull disable
	sort additive
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $whiteimage
		blendfunc add
		rgbgen vertex
		alphagen vertex
	}
}

tremor_moon
{
	program tremor_moon
	cull disable
	sort additive
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $whiteimage
		blendfunc add
		rgbgen vertex
		alphagen vertex
	}
}
