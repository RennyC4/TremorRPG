// The three giants that roam the world (2026-12-27). Shared by the server (server/sv_giants.qc) and the client (client/cl_giants.qc).
//
//   Grumhold, the Walking Hill      an ogre of seventeen metres        walks
//   Vharaxis the Cinderwing         a dragon                           flies from one resting place to the next
//   Ysmere, the Veil Between        a spirit                           drifts
//
// They follow a net of roads that dev/tools/giants/make_routes.py works out once: away from the towns, the beginners' land, bonfires
// and arrival points. Both sides read the same data/giants.txt, so while a giant roams the server only says "on road 41 since 12:03:07",
// about 14 bytes every minute or so, and every client works out for itself where it is (Giant_RoadPos). Only a fight sends positions.

#define GIANT_OGRE 0
#define GIANT_DRAGON 1
#define GIANT_SPIRIT 2
#define GIANTS 3

#define GIANT_SEND_DIST 6400 // how far away clients are told about them: beyond it the day fog hides everything
#define GIANT_UNIT 31.5      // units in a metre of the models (mod_gltf_scale)

// what a client is told (ENT_GIANT, first byte)
#define GF_INFO 1    // which one, level
#define GF_HEALTH 2  // health and the most it can have
#define GF_MOVE 4    // GM_*, with the road or the resting place
#define GF_POS 8     // where it stands, only in a fight
#define GF_ACT 16    // GA_*, since when, aimed where
#define GF_ALL 31

#define GM_REST 0    // at a node of the net
#define GM_ROAD 1    // along a road
#define GM_FREE 2    // told where it is (fights), on the ground
#define GM_AIR 3     // the same, in the air
#define GM_LINE 4    // from a place to a node, straight: the way back after a fight

// moves. Clip, length and the moment of the blow: Giant_Act
#define GA_NONE 0
#define GA_ROAR 1
#define GA_STUN 2
#define GA_DEATH 3
#define GA_SLAM 4
#define GA_SWEEP 5
#define GA_STOMP 6
#define GA_THROW 7
#define GA_BITE 8
#define GA_TAIL 9
#define GA_BREATH 10
#define GA_TAKEOFF 11
#define GA_SHOT 12
#define GA_LAND 13
#define GA_CAST 14
#define GA_PULSE 15
#define GA_WELL 16
#define GA_SWIPE 17
#define GA_VANISH 18
#define GA_APPEAR 19

#define GS_ROCK 0    // things in the air (ENT_GIANTSHOT)
#define GS_FIRE 1
#define GS_STAR 2

string ga_clip; // set by Giant_Act
float ga_len;   // seconds
float ga_hit;   // seconds until the blow lands

void(float act) Giant_Act =
{
	ga_clip = "Idle"; ga_len = 1; ga_hit = 0;
	if (act == GA_ROAR) { ga_clip = "Roar"; ga_len = 2.8; ga_hit = 0.8; }
	else if (act == GA_STUN) { ga_clip = "Stunned"; ga_len = 5; }
	else if (act == GA_DEATH) { ga_clip = "Death"; ga_len = 3.5; ga_hit = 2.4; }
	else if (act == GA_SLAM) { ga_clip = "Slam"; ga_len = 2.6; ga_hit = 1.15; }
	else if (act == GA_SWEEP) { ga_clip = "Sweep"; ga_len = 2.4; ga_hit = 1.0; }
	else if (act == GA_STOMP) { ga_clip = "Stomp"; ga_len = 2.2; ga_hit = 1.01; }
	else if (act == GA_THROW) { ga_clip = "Throw"; ga_len = 2.8; ga_hit = 1.55; }
	else if (act == GA_BITE) { ga_clip = "Bite"; ga_len = 1.9; ga_hit = 0.82; }
	else if (act == GA_TAIL) { ga_clip = "Tail"; ga_len = 2.3; ga_hit = 1.1; }
	else if (act == GA_BREATH) { ga_clip = "Breath"; ga_len = 3.6; ga_hit = 0.95; }
	else if (act == GA_TAKEOFF) { ga_clip = "TakeOff"; ga_len = 2.2; ga_hit = 0.9; }
	else if (act == GA_SHOT) { ga_clip = "Shot"; ga_len = 1.6; ga_hit = 0.83; }
	else if (act == GA_LAND) { ga_clip = "Land"; ga_len = 1.8; ga_hit = 0.85; }
	else if (act == GA_CAST) { ga_clip = "Cast"; ga_len = 2.4; ga_hit = 1.3; }
	else if (act == GA_PULSE) { ga_clip = "Pulse"; ga_len = 2.6; ga_hit = 1.3; }
	else if (act == GA_WELL) { ga_clip = "Well"; ga_len = 3.2; ga_hit = 2.4; }
	else if (act == GA_SWIPE) { ga_clip = "Swipe"; ga_len = 2.0; ga_hit = 0.84; }
	else if (act == GA_VANISH) { ga_clip = "Vanish"; ga_len = 0.9; ga_hit = 0.8; }
	else if (act == GA_APPEAR) { ga_clip = "Appear"; ga_len = 1.0; }
};

string(float kind) Giant_Name =
{
	if (kind == GIANT_OGRE)
		return "Grumhold, the Walking Hill";
	if (kind == GIANT_DRAGON)
		return "Vharaxis the Cinderwing";
	return "Ysmere, the Veil Between";
};

string(float kind) Giant_Model =
{
	if (kind == GIANT_OGRE)
		return "models/giant_ogre.glb";
	if (kind == GIANT_DRAGON)
		return "models/giant_dragon.glb";
	return "models/giant_spirit.glb";
};

// the box players bump into and arrows hit. Swords reach the rest too (Giant_Nearest)
float(float kind) Giant_Half =
{
	if (kind == GIANT_OGRE)
		return 76;
	if (kind == GIANT_DRAGON)
		return 104;
	return 52;
};
float(float kind) Giant_Height =
{
	if (kind == GIANT_OGRE)
		return 460;
	if (kind == GIANT_DRAGON)
		return 250;
	return 440;
};

// units a second while roaming, and the seconds they take to get going and to come to rest
float(float kind) Giant_RoamSpeed =
{
	if (kind == GIANT_OGRE)
		return 112;
	if (kind == GIANT_DRAGON)
		return 430;
	return 95;
};
float(float kind) Giant_RoamEase =
{
	if (kind == GIANT_DRAGON)
		return 6;
	return 2;
};

// ---- the net of roads
#define GIANT_MAXNODES 128
#define GIANT_MAXROADS 256
#define GIANT_MAXPOINTS 5200

float giant_nodes;
vector giant_node[GIANT_MAXNODES];
float giant_node_net[GIANT_MAXNODES]; // 0 on foot, 1 for the dragon
float giant_roads;
float giant_road_a[GIANT_MAXROADS];
float giant_road_b[GIANT_MAXROADS];
float giant_road_len[GIANT_MAXROADS];
float giant_road_first[GIANT_MAXROADS];
float giant_road_count[GIANT_MAXROADS];
float giant_points;
vector giant_point[GIANT_MAXPOINTS];
float giant_net_ok;

void() Giant_LoadRoads =
{
	float fh, n, i;
	string l;

	giant_nodes = giant_roads = giant_points = 0;
	giant_net_ok = FALSE;
	fh = fopen("data/giants.txt", FILE_READ);
	if (fh < 0)
		return;
	while ((l = fgets(fh)))
	{
		n = tokenize(l);
		if (n < 4)
			continue;
		if (argv(0) == "P")
		{
			if (giant_points < GIANT_MAXPOINTS)
			{
				giant_point[giant_points] = [stof(argv(1)), stof(argv(2)), stof(argv(3))];
				giant_points++;
			}
		}
		else if (argv(0) == "N")
		{
			i = stof(argv(1));
			if (i < GIANT_MAXNODES)
			{
				giant_node_net[i] = stof(argv(2));
				giant_node[i] = [stof(argv(3)), stof(argv(4)), stof(argv(5))];
				giant_nodes = max(giant_nodes, i + 1);
			}
		}
		else if (argv(0) == "E")
		{
			i = stof(argv(1));
			if (i < GIANT_MAXROADS)
			{
				giant_road_a[i] = stof(argv(3));
				giant_road_b[i] = stof(argv(4));
				giant_road_len[i] = max(1, stof(argv(5)));
				giant_road_count[i] = stof(argv(6));
				giant_road_first[i] = giant_points;
				giant_roads = max(giant_roads, i + 1);
			}
		}
	}
	fclose(fh);
	giant_net_ok = (giant_roads > 0 && giant_points > 1);
};

// How far a giant has come t seconds after setting off on a way of that length: it gets going and stops gently
float(float t, float len, float speed, float ease) Giant_Travelled =
{
	float all = len / speed + ease; // both ramps cost half their time
	if (t <= 0)
		return 0;
	if (t >= all)
		return len;
	if (t < ease)
		return speed * t * t / (2 * ease);
	if (t > all - ease)
	{
		t = all - t;
		return len - speed * t * t / (2 * ease);
	}
	return speed * (t - ease * 0.5);
};
float(float len, float speed, float ease) Giant_TravelTime =
{
	return len / speed + ease;
};
// ... and when it is there: the other way round, for setting off in the middle of a road
float(float dist, float len, float speed, float ease) Giant_TimeAt =
{
	float ramp = speed * ease * 0.5;
	if (dist < ramp)
		return sqrt(max(0, dist) * 2 * ease / speed);
	if (dist > len - ramp)
		return len / speed + ease - sqrt(max(0, len - dist) * 2 * ease / speed);
	return dist / speed + ease * 0.5;
};

vector giant_way; // set by Giant_RoadPos: the direction of travel, length 1

// The place dist units along road r, from its far end if back is set. A smooth curve through the points (Catmull-Rom)
vector(float r, float back, float dist) Giant_RoadPos =
{
	float n = giant_road_count[r];
	float f = giant_road_first[r];
	float u, i, q;
	vector p0, p1, p2, p3, a, b, c;

	if (back)
		dist = giant_road_len[r] - dist;
	u = bound(0, dist / giant_road_len[r], 1) * (n - 1);
	i = min(floor(u), n - 2);
	q = u - i;
	p1 = giant_point[f + i];
	p2 = giant_point[f + i + 1];
	if (i > 0)
		p0 = giant_point[f + i - 1];
	else
		p0 = p1 * 2 - p2;
	if (i + 2 < n)
		p3 = giant_point[f + i + 2];
	else
		p3 = p2 * 2 - p1;
	a = (p2 - p0) * 0.5;
	b = p0 - p1 * 2.5 + p2 * 2 - p3 * 0.5;
	c = (p3 - p0) * 0.5 + (p1 - p2) * 1.5;
	giant_way = normalize(a + b * (2 * q) + c * (3 * q * q));
	if (back)
		giant_way = giant_way * -1;
	return p1 + a * q + b * (q * q) + c * (q * q * q);
};

// The straight way home (GM_LINE): only the dragon is high up on it
vector(float kind, vector from, vector to, float len, float dist) Giant_LinePos =
{
	float u = bound(0, dist / len, 1);
	vector p = from + (to - from) * u;
	giant_way = to - from;
	if (kind == GIANT_DRAGON)
	{
		float up = bound(0, min(dist, len - dist) / 1800, 1);
		p_z = from_z + (to_z - from_z) * u + up * up * (3 - 2 * up) * 1100;
	}
	giant_way = normalize(giant_way);
	return p;
};

// The nearest place of a giant's body to p: what "is it in reach" means for something this big. Lines through trunk, neck, head and tail
// with their thickness; org and yaw as on this side
vector(float kind, vector org, float yaw, vector p) Giant_Nearest =
{
	vector best, a, b, d, q;
	float i, parts, r, t, dist, bestdist = 999999;

	makevectors([0, yaw, 0]);
	best = org;
	parts = (kind == GIANT_DRAGON) ? 5 : 2;
	for (i = 0; i < parts; i++)
	{
		if (kind == GIANT_DRAGON)
		{
			if (i == 0) { a = v_forward * 95 + v_up * 160; b = v_forward * -150 + v_up * 165; r = 66; }        // trunk
			else if (i == 1) { a = v_forward * 85 + v_up * 20; b = v_forward * 75 + v_up * 150; r = 78; }      // front legs
			else if (i == 2) { a = v_forward * -100 + v_up * 20; b = v_forward * -95 + v_up * 150; r = 78; }   // hind legs
			else if (i == 3) { a = v_forward * 130 + v_up * 215; b = v_forward * 330 + v_up * 330; r = 36; }   // neck and head
			else { a = v_forward * -160 + v_up * 140; b = v_forward * -560 + v_up * 28; r = 26; }              // tail
		}
		else if (kind == GIANT_OGRE)
		{
			if (!i) { a = v_right * 66 + v_up * 20; b = v_right * -66 + v_up * 20; r = 42; }                   // feet
			else { a = v_up * 60; b = v_up * 400; r = 74; }
		}
		else
		{
			if (!i) { a = v_up * 30; b = v_up * 200; r = 66; }
			else { a = v_up * 200; b = v_up * 400; r = 46; }
		}
		a = a + org;
		b = b + org;
		d = b - a;
		t = bound(0, ((p - a) * d) / max(1, d * d), 1);
		q = a + d * t;
		d = p - q;
		dist = vlen(d);
		if (dist > r)
			q = q + d * (r / dist);
		else
			q = p;
		dist = vlen(p - q);
		if (dist < bestdist)
		{
			bestdist = dist;
			best = q;
		}
	}
	return best;
};
