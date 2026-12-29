//
// The Duskmarch (2026-12-28): where it is, shared between server and client.
//
// East of the old coast the sun never gets through. Dusk_At is how far the night has closed in at a place: 0 in the old world, rising through the pass,
// 1 from the Thorn Gate on, whatever the clock says. Dusk_Near is how near the castle on its mountain is, 0 .. 1. Both are plain arithmetic on the
// position, so nothing about them is ever sent over the network. The land itself: dev/tools/terrain/dusk.py.
//

#define DUSK_CASTLE '55500 19500 3600'  // middle of the castle's plateau
#define DUSK_CASTLE_YAW 20              // the way you look when you walk in through the broken gate
#define DUSK_X0 23700                   // daylight up to here ...
#define DUSK_X1 30900                   // ... night from here on

float(float a, float b, float v) Dusk_Smooth =
{
	v = bound(0, (v - a) / (b - a), 1);
	return v * v * (3 - 2 * v);
};

float(vector o) Dusk_At =
{
	if (o_x <= DUSK_X0)
		return 0;
	float w = Dusk_Smooth(DUSK_X0, DUSK_X1, o_x);
	if (o_x < 29500) // the old world's own coast north and south of the pass keeps its daylight
	{
		float in_pass = Dusk_Smooth(3300, 4700, o_y) * (1 - Dusk_Smooth(11600, 13400, o_y));
		w = w * max(in_pass, Dusk_Smooth(27800, 29500, o_x));
	}
	return w;
};

float(vector o) Dusk_Near =
{
	if (o_x < 38000)
		return 0;
	vector d = o - DUSK_CASTLE;
	d_z = 0;
	return 1 - Dusk_Smooth(5200, 15500, vlen(d));
};

// The hour it looks like at a place: the clock runs ahead into the night, so on the way through the pass the sun goes down
float(float h, float w) Dusk_Hour =
{
	if (w <= 0)
		return h;
	if (h < 5) // before dawn it is night anyway
		return h * (1 - w);
	h = h + (24 - h) * w;
	if (h >= 24)
		h = 0;
	return h;
};
