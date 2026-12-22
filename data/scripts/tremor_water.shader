// Tremor RPG water, drawn by glsl/tremor_water.glsl.
//
// One pass with no extra scene renders (High copies the framebuffer once via $currentrender for
// screen-space refraction), so it doesn't depend on r_waterstyle. These scripts override FTE's
// built-in water shaders for these names.
//
// depthwrite + sort underwater: the water is drawn before blended/additive particles and writes depth,
// so particles above the surface draw over it cleanly and particles below it are hidden rather than
// smeared across it. That is the particle mixup r_waterstyle caused.

// Tuning cvars (set by cl_water.qc from the time of day and rain; set tremor_water_auto 0 to tune by hand):
//   tremor_water_light "r g b"   overall water brightness/colour
//   tremor_water_sky   "r g b"   colour reflected from overhead
//   tremor_water_refl  0..1      skybox reflection weight, Medium/High (default 0; cl_water.qc
//                                raises it when the skybox cubemaps are usable)
//   tremor_sky_blend   0..1      day/night skybox cross-fade, shared with the sky shader
//                                (cl_daynight.qc; 0 day .. 1 night)
//   tremor_water_sun   "x y z"   direction to the sun/moon, length = highlight strength
//   tremor_water_rough 0..1      calm .. stormy (rain)
//   tremor_water_wave  0..1      wave energy from wind/rain/storm (default 0.12; cl_water.qc
//                                raises it for windy spells, showers and thunderstorms)
//   tremor_water_alpha 0..1      opacity looking straight down (default 0.6)
//   tremor_water_sparkle 0..3    distant sun/moon glints, High only (default 1, 0 off)
//   tremor_water_bands 0..2      Sunshine distance bands: clear near, reflection band mid,
//                                thresholded sparkle far (default 1, 0 off, 2 strong)
//   r_tremor_water_detail 0/1/2  Settings > Water Detail: 0 Low, 1 Medium, 2 High (default); recompiles shaders
//
// High only: cl_water.qc draws a local tessellated water patch (world-aligned 32-unit grid,
// vertex-displaced geometric waves, radius 2048 around the player; main view only) with
// tremor_water_wave. The rest of the terrain plane stays the flat 8x8 grid, so the wave cost is
// confined to the player's neighbourhood. Swell height, speed, analytic normals and storm-crest
// foam scale with tremor_water_wave, which follows the wind and weather (cl_water.qc); every
// detail level also gets stronger normal-map chop as that rises.
//
// The extra map passes of the program shaders below are extra textures for the program (s_hmap,
// s_shore, at Medium/High the night skybox cubemap s_nightcube, and at High s_scene), not extra draws.
// Medium and High use the shore textures on the terrain water plane (tremor_water#SHORE); BSP water
// gets the same shore effects via the rect cl_water.qc feeds (tremor_water_rect*):
//   textures/tremor_grass_height   terrain heights (dev/tools/grass/grass_bake.py), shared with the grass
//   textures/tremor_water_shore    distance to the shore (dev/tools/water/water_bake.py)
// Both are $nearest and read texel by texel; the shader does its own smooth blending, so Texture Filtering
// (gl_texturemode) can't turn the shore into hard 32-unit blocks.
// At High (r_tremor_water_detail > 1) each program switches to its #REFRACT variant and adds the
// $currentrender pass (s_scene) that copies the framebuffer once for screen-space refraction. Below High
// the script leaves that pass out.
// Medium and High also switch to #REFLECT: the engine's default reflectcube (the map's forcedsky
// cubemap, skyworld) stays the day cubemap, and the extra pass below it maps env/nightsky (s_nightcube)
// so glsl/tremor_water.glsl can cross-fade the two with tremor_sky_blend. Low leaves #REFLECT and the
// night pass out so its program and sampler layout stay as before.
// The BSP waters list the shore textures too so every user of the program has the same texture slots.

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
// #SHORE: Medium and High add shore foam/shallows/soft waterline from the baked textures here; BSP water
// below gets the same from its rect, plus wakes/rain/waves/fresnel/glint on every water.
// #REFRACT: High only; adds the $currentrender sampler pass at slot 3.
// #REFLECT: Medium and High; the engine binds the default reflectcube (day) and the script adds the
// env/nightsky pass at slot 3 (Medium) / 4 (High, after $currentrender) for the cross-fade.
tremor_water_plane
{
if r_tremor_water_detail > 1
	program tremor_water#SHORE#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#SHORE#REFLECT
else
	program tremor_water#SHORE
endif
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
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}

// Local tessellated water patch around the player, High only (drawn by cl_water.qc).
// Same look as tremor_water_plane, plus the #WAVE vertex displacement / wave normals.
tremor_water_wave
{
if r_tremor_water_detail > 1
	program tremor_water#WAVE#SHORE#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#SHORE#REFLECT
else
	program tremor_water#SHORE
endif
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
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}

tremor_water_wave4
{
if r_tremor_water_detail > 1
	program tremor_water#WAVE#SHORE#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#SHORE#REFLECT
else
	program tremor_water#SHORE
endif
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
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}

tremor_water_wave3
{
if r_tremor_water_detail > 1
	program tremor_water#WAVE#SHORE#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#SHORE#REFLECT
else
	program tremor_water#SHORE
endif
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
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}

tremor_water_wave2
{
if r_tremor_water_detail > 1
	program tremor_water#WAVE#SHORE#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#SHORE#REFLECT
else
	program tremor_water#SHORE
endif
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
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}

// BSP water (town1.bsp, mines.bsp). Uses the BSP's own texture for the colour.
// One-sided: Quake BSP water already has faces for both sides.
*swater4
{
if r_tremor_water_detail > 1
	program tremor_water#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#REFLECT
else
	program tremor_water
endif
	normalmap textures/water_norm
	surfaceparm nodlight
	surfaceparm nomarks
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}

*water7_3
{
if r_tremor_water_detail > 1
	program tremor_water#REFRACT#REFLECT
elif r_tremor_water_detail > 0
	program tremor_water#REFLECT
else
	program tremor_water
endif
	normalmap textures/water_norm
	surfaceparm nodlight
	surfaceparm nomarks
	sort underwater
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_grass_height
	}
	{
		map $nearest:$clamp:$nosrgb:textures/tremor_water_shore
	}
if r_tremor_water_detail > 1
	{
		map $currentrender
	}
endif
if r_tremor_water_detail > 0
	{
		tcgen skybox
		map "$cube:env/nightsky"
	}
endif
}
