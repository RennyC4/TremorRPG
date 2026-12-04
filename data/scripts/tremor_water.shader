// Tremor RPG water, drawn by glsl/tremor_water.glsl.
//
// One pass with no refraction or reflection renders, so it doesn't depend on r_waterstyle
// (these scripts override FTE's built-in water shaders for these names).
//
// depthwrite + sort underwater: the water is drawn before blended/additive particles and writes depth,
// so particles above the surface draw over it cleanly and particles below it are hidden rather than
// smeared across it. That is the particle mixup r_waterstyle caused.

// Tuning cvars (set by cl_water.qc from the time of day and rain; set tremor_water_auto 0 to tune by hand):
//   tremor_water_light "r g b"   overall water brightness/colour
//   tremor_water_sky   "r g b"   colour reflected from overhead
//   tremor_water_sun   "x y z"   direction to the sun/moon, length = highlight strength
//   tremor_water_rough 0..1      calm .. stormy
//   tremor_water_alpha 0..1      opacity looking straight down (default 0.6)
//   r_tremor_water_detail 0/1    0 = cheaper (one normal map read, no detail layer); recompiles shaders

// Terrain water (world.hmp: _defaultwatertexture "water") is NOT drawn by the engine any more.
// FTE adds terrain water to its scene-polygon list during every terrain walk, including the ones made for
// shadow maps, and those land on the main view's water entry (Terr_DrawTerrainWater merges with the last
// entry). With shadowed lights the water got drawn 2-6 times, which showed as flickering, striped, too-opaque
// patches. Every section has water at height 4, so cl_water.qc draws that plane itself with the shader below.
// Contents (swimming, splashes, rain ripples) still come from the terrain and are unaffected.
water
{
	surfaceparm nodraw
	surfaceparm nodlight
	surfaceparm nomarks
}

// The water plane drawn by cl_water.qc (Water_DrawPlane). Two-sided so it's visible when swimming underneath.
tremor_water_plane
{
	program tremor_water
	diffusemap textures/water
	normalmap textures/water_norm
	surfaceparm nodlight
	surfaceparm nomarks
	surfaceparm noshadows
	cull disable
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
}

// BSP water (town1.bsp, mines.bsp). Uses the BSP's own texture for the colour.
// One-sided: Quake BSP water already has faces for both sides.
*swater4
{
	program tremor_water
	normalmap textures/water_norm
	surfaceparm nodlight
	surfaceparm nomarks
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
}

*water7_3
{
	program tremor_water
	normalmap textures/water_norm
	surfaceparm nodlight
	surfaceparm nomarks
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
}
