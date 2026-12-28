// Ysmere, the Veil Between (2026-12-27): glsl/tremor_spirit.glsl. "<model>/<material index>/<material name>", see tremor_matte.shader.
models/giant_spirit.glb/0/skin
{
	cull disable
	surfaceparm nodlight
	program tremor_spirit
	{
		map $diffuse
		blendfunc blend
		depthwrite
	}
}
