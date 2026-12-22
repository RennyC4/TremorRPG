// Underwater screen effect, drawn by cl_water.qc (Underwater_Draw) as one fullscreen 2D quad
// over the finished 3D view with glsl/tremor_underwater.glsl: MGS2-style wobble, blur, teal
// grade, caustics, bubbles, and camera droplets after surfacing. The $currentrender pass copies
// the framebuffer once for the quad to sample (same mechanism as the High water refraction).
// tremor_underwater 0/1/2 = off / default / strong; the HUD draws after this and stays crisp.
tremor_underwater
{
	program tremor_underwater
	cull disable
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	{
		map $currentrender
		blendfunc blend
		nodepthtest
	}
}
