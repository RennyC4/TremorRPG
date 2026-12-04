// Lightning bolts, drawn by cl_storm.qc (Storm_DrawBolts) with glsl/tremor_lightning.glsl.
// Additive, no depth write, two-sided, unfogged (the program has no fog permutation), no shadows or decals.
tremor_lightning
{
	program tremor_lightning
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
