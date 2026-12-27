// Lava, drawn by glsl/tremor_lava.glsl (2026-12-27, the Titan's Forge). Texture names in the maps: *lava_forge = pools (a real liquid: burns,
// server/sv_dungeon.qc Lava_Burn), tr_lavafall = curtains (func_illusionary, only to look at).

*lava_forge
{
	program tremor_lava
	surfaceparm nodlight
	surfaceparm nomarks
	{
		map textures/tr_lava
	}
}

tr_lavafall
{
	program tremor_lava#FALL
	surfaceparm nodlight
	surfaceparm nomarks
	{
		map textures/tr_lava
	}
}
