// glow round a potion shard (cl_shards.qc)
tremor_shardglow
{
	cull none
	nomipmaps
	{
		map textures/particles/circle_05.png
		blendfunc gl_src_alpha gl_one
		rgbgen vertex
		alphagen vertex
	}
}
