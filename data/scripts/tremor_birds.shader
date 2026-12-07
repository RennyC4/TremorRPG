// Birds, drawn by cl_birds.qc (Birds_Draw) with glsl/tremor_bird.glsl.
// Opaque and depth tested (hills, trees and roofs hide them), two-sided, fogged like the world,
// no shadows, no dynamic lights, no decals. Coloured by vertex colour; no texture.
// FTE only reads shader scripts at startup / vid_reload, so restart the game after changing this file.
tremor_bird
{
	program tremor_bird
	cull disable
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $whiteimage
		rgbgen vertex
	}
}
