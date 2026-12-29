// The patch under players, monsters and people (2026-12-29). The engine's own is a hard black disc; this one is soft at the edge and lets the ground
// through. Name and vertex colors are the engine's (CLQ1_AddShadow), the picture comes from dev/tools/hud/shadow.py.
shadowshader
{
	polygonoffset
	{
		map $clamp:textures/tremor_shadow
		blendfunc blend
		rgbgen vertex
		alphagen vertex
	}
}
