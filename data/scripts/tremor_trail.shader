// Weapon swing trails, drawn by cl_trail.qc (Trail_Draw) as world-space ribbons following the
// weapon's arc. Additive, coloured by vertex colour (premultiplied by the fade, so alpha isn't
// used, like tremor_godrays), depth tested so walls hide the trail, no depth write so it never
// hides anything, two-sided, no shadows, lights or decals. No GLSL program needed; unlike the
// birds it is unfogged, which the short draw distance in cl_trail.qc keeps unnoticeable.
// FTE only reads shader scripts at startup / vid_reload, so restart the game after changing this file.
tremor_trail
{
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
