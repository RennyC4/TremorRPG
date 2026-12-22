// The sun and moon, drawn by cl_sky.qc (SkyOrb_Update) with glsl/tremor_sun.glsl and glsl/tremor_moon.glsl,
// and the sun's god rays (tremor_godrays, at the end).
// Additive, no depth write (so they never hide anything), depth tested (so terrain, trees and roofs hide
// them), two-sided, unfogged (the programs have no fog permutation), no shadows, lights or decals.
//
// skybox_skyworld (at the end) overrides the engine's generated forcedsky shader for the map's
// skyworld cubemap, cross-fading the day cubemap and env/nightsky in glsl/tremor_skybox.glsl.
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

// Blended overworld skybox: the engine parses this instead of generating a defaultskybox shader
// when it sets up the map's forcedsky (worldspawn _sky "skyworld"). The day cubemap is injected as
// the default reflectcube, the night cubemap is the script pass below it. tcgen skybox keeps the
// map line from becoming the shader's default diffuse map, so the day reflectcube is still built.
skybox_skyworld
{
	sort sky
	program tremor_skybox
	{
		if !$unmaskedsky
			depthwrite
		endif
		tcgen skybox
		map "$cube:env/nightsky"
	}
	surfaceparm nodlight
	surfaceparm sky
}
