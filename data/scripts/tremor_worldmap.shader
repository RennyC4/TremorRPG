// The world map (client/cl_worldmap.qc): the painted land, and blank paper over what you haven't seen (glsl/tremor_worldmap.glsl).
// worldmap_seen is made in the game: 96 x 64 cells, white = seen, the south in row 0.
tremor_worldmap
{
	nomipmaps
	nopicmip
	program tremor_worldmap
	{
		map $clamp:gfx/worldmap
	}
	{
		map $rt:worldmap_seen
	}
}
