// The sun and moon, drawn by cl_sky.qc (SkyOrb_Update) with glsl/tremor_sun.glsl and glsl/tremor_moon.glsl,
// and the sun's god rays (tremor_godrays, at the end).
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

// God rays from the sun: soft additive wedges drawn by cl_sky.qc (SkyOrb_DrawRays) as 2D polygons right after
// the main renderscene, coloured by vertex colour (premultiplied, so alpha isn't used). No program needed.
tremor_godrays
{
	cull disable
	{
		map $whiteimage
		rgbgen vertex
		alphagen vertex
		blendfunc add
		nodepthtest
	}
}
