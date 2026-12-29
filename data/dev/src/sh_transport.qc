// Transport (2026-12-29): a long cast that takes you to a bonfire you have rested at. Shared by SSQC and CSQC.
// Server: server/sv_transport.qc. Window: client/cl_transport.qc.
// A character's known fires are bits of one number (bit = place in Fire_Table), so NEVER reorder the table: add new fires at the end,
// 20 at most (a float holds 24 bits exactly).

#define TRANSPORT_NAME "Transport"
#define TRANSPORT_MANA 50
#define TRANSPORT_CAST_TIME 8   // seconds
#define TRANSPORT_COOLDOWN 600  // seconds, real time (saved)
#define TRANSPORT_MAP "world.hmp" // all fires below are on it (the castle's hearth is left out: no way around its doors)

#define CSQC_TRANSPORT 66 // float: the fires you know, as bits
const float MENU_TRANSPORT = 19; // choice of bonfire (cl_transport.qc)

typedef struct
{
	string name;
	vector org; // area_ents/elderfen/bonfires.ent, dusk.ent
} fire_t;

#define TRANSPORT_FIRES 17
fire_t Fire_Table[TRANSPORT_FIRES] = {
	{"Elderfen", '-2986 -1825 90'},
	{"Elderfen Lake", '-2449 8673 489'},
	{"Sunken Reach", '16297 -1216 56'},
	{"Verdant Highlands", '-19387 16510 176'},
	{"Frostfall Alps", '18780 17194 218'},
	{"Mire Coast", '19565 -12467 89'},
	{"West Road", '-17834 -1884 119'},
	{"Far Sunscar", '-23392 -17535 457'},
	{"East Highlands", '7362 6853 80'},
	{"South Mire", '9139 -8967 449'},
	{"Dunewatch", '-17514 -10660 166'},
	{"Frosthaven", '15254 13660 326'},
	{"Stillmere Shore", '1480 -14300 55'},
	{"North Road", '-3156 21144 303'},
	{"Cinder Reach", '7640 -20324 76'},
	{"Duskmarch Watch", '27200 7900 133'},
	{"Harrow Inn", '42480 5940 215'}
};

// The bit of fire i
float(float i) Transport_Bit =
{
	float b = 1;
	for (; i > 0; i--)
		b *= 2;
	return b;
};

// Is fire i among the known ones?
float(float fires, float i) Transport_Knows =
{
	return ((fires & Transport_Bit(i)) != 0);
};
