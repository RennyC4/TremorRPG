//
// The flags on the mountain tops (2027-01-01): real cloth. Before, each was a stiff wedge in bsps/summit.bsp.
//
// A flag is a net of FLAG_COLS x FLAG_ROWS points held together by links (along, down and across), moved with Verlet steps of a fixed length.
// The column at the pole is pinned. Every point is pushed by the air that blows through the cloth there: the wind of the trees (tremor_wind,
// cl_wind.qc: stronger in rain and storms) plus eddies that run along the flag from the pole, which is what makes it flap, and gravity.
// Same idea as the capes (cl_cloth.qc), without a skeleton: the net itself is drawn, with R_BeginPolygon.
//
// The summits are far apart, so only the nearest flag is ever simulated and drawn, and only within FLAG_DIST.
// The pole stands in the map (dev/tools/maps/world2.py summit()); FLAG_POLE is where the flag's upper corner hangs on it.
//
// New flag: a line in Flag_Table and FLAGS + 1.
//
// Console: tremor_flags 1 = on (default), 0 = none
//

var float autocvar_tremor_flags = 1;

#define FLAGS 11
#define FLAG_COLS 11
#define FLAG_ROWS 6
#define FLAG_POINTS 66          // FLAG_COLS * FLAG_ROWS
#define FLAG_W 100              // along the wind, units
#define FLAG_H 52
#define FLAG_POLE '0 44 292'    // upper corner at the pole, in bsps/summit.bsp
#define FLAG_DIST 5000          // drawn this close ...
#define FLAG_FADE 1200          // ... and faded out over the last stretch
#define FLAG_SIMDIST 3000       // further away it holds still
#define FLAG_STEP 0.0166667     // seconds
#define FLAG_MAXSTEPS 3         // a frame; slower than that and it moves in slow motion instead of blowing up
#define FLAG_ITER 6             // link passes a step
#define FLAG_GRAVITY 300        // 9.8 m/s^2 in units
#define FLAG_DAMP 0.992
#define FLAG_AERO 3.2           // push of the air across the cloth
#define FLAG_DRAG 0.55          // and along it
#define FLAG_WIND 130           // it always blows up here, units a second ...
#define FLAG_WIND_ADD 380       // ... and this much more for each unit of tremor_wind's strength

typedef struct
{
	vector org;                 // of the summit prop, area_ents/elderfen/structs.ent
	float yaw;
} flag_t;
flag_t Flag_Table[FLAGS] =
{
	{'16320 25792 4675', 133},  // Rimefang
	{'22016 21248 2094', 181},  // Hoarhorn
	{'-10688 12928 2444', 3},   // Westrim
	{'-9536 24960 4403', 136},  // Crown Peak
	{'-16384 26048 3084', 52},  // Old Shepherd
	{'12480 -17664 5195', 120}, // The Titan
	{'-25856 -2752 3598', 92},  // The Anvil
	{'-23168 -21632 2061', 97}, // Red Throne
	{'9152 -3584 1569', 91},    // Heartwood
	{'12992 6208 1199', 277},   // Midlands
	{'5312 25024 3698', 240}    // Greywatch
};

vector flag_pos[FLAG_POINTS];
vector flag_old[FLAG_POINTS];
vector flag_acc[FLAG_POINTS];
vector flag_nrm[FLAG_POINTS];
var float flag_now = -1;        // the flag in the net, -1 = none
float flag_left;                // time not simulated yet
float flag_lasttime;
float flag_clock;               // runs with the steps, for the eddies
float flag_shader;

vector(float i) Flag_Corner =
{
	float a = Flag_Table[i].yaw * (M_PI / 180), c = cos(a), s = sin(a);
	vector l = FLAG_POLE;
	return Flag_Table[i].org + [l_x * c - l_y * s, l_x * s + l_y * c, l_z];
};

static vector() Flag_WindDir =
{
	vector w = stov(cvar_string("tremor_wind"));
	w_z = 0;
	return (vlen(w) < 0.01) ? '0.8 0.6 0' : normalize(w);
};

// Hang it out straight with the wind, then let it run in
static void(float i) Flag_Start =
{
	vector top = Flag_Corner(i), dir = Flag_WindDir();
	float r, c, k;
	for (r = 0; r < FLAG_ROWS; r++)
	{
		for (c = 0; c < FLAG_COLS; c++)
		{
			k = r * FLAG_COLS + c;
			flag_pos[k] = top + dir * (c * FLAG_W / (FLAG_COLS - 1)) - [0, 0, r * FLAG_H / (FLAG_ROWS - 1)];
			flag_old[k] = flag_pos[k];
		}
	}
	flag_now = i;
	flag_left = 0;
	flag_lasttime = cltime;
};

// keep points a and b at distance len; the first column doesn't move
static void(float a, float b, float len) Flag_Link =
{
	float pa = (a % FLAG_COLS == 0), pb = (b % FLAG_COLS == 0);
	if (pa && pb)
		return;
	vector d = flag_pos[b] - flag_pos[a];
	float l = vlen(d);
	if (l < 0.001)
		return;
	d = d * ((l - len) / l);
	if (pa)
		flag_pos[b] = flag_pos[b] - d;
	else if (pb)
		flag_pos[a] = flag_pos[a] + d;
	else
	{
		flag_pos[a] = flag_pos[a] + d * 0.5;
		flag_pos[b] = flag_pos[b] - d * 0.5;
	}
};

static void() Flag_Normals =
{
	float r, c, k;
	vector e, f, n;
	for (r = 0; r < FLAG_ROWS; r++)
	{
		for (c = 0; c < FLAG_COLS; c++)
		{
			k = r * FLAG_COLS + c;
			e = flag_pos[r * FLAG_COLS + min(c + 1, FLAG_COLS - 1)] - flag_pos[r * FLAG_COLS + max(c - 1, 0)];
			f = flag_pos[min(r + 1, FLAG_ROWS - 1) * FLAG_COLS + c] - flag_pos[max(r - 1, 0) * FLAG_COLS + c];
			n = crossproduct(e, f);
			flag_nrm[k] = (vlen(n) < 0.001) ? '0 0 1' : normalize(n);
		}
	}
};

static void(vector dir, float speed) Flag_Step =
{
	float r, c, k, i, ph, dx = FLAG_W / (FLAG_COLS - 1), dz = FLAG_H / (FLAG_ROWS - 1);
	float dd = sqrt(dx * dx + dz * dz);
	vector side = [0 - dir_y, dir_x, 0], rel, n, p;

	flag_clock += FLAG_STEP;
	Flag_Normals();
	for (r = 0; r < FLAG_ROWS; r++)
	{
		for (c = 1; c < FLAG_COLS; c++)
		{
			k = r * FLAG_COLS + c;
			ph = flag_clock * speed * 0.055 - c * 0.9; // the eddies leave the pole and run outwards
			rel = dir * speed;
			rel = rel + side * (speed * (0.34 * sin(ph + r * 0.35) + 0.16 * sin(ph * 1.83 + r * 0.9 + 2)));
			rel_z = rel_z + speed * 0.1 * sin(ph * 0.7 + 1);
			rel = rel - (flag_pos[k] - flag_old[k]) * (1 / FLAG_STEP);
			n = flag_nrm[k];
			flag_acc[k] = n * ((rel * n) * FLAG_AERO) + rel * FLAG_DRAG - [0, 0, FLAG_GRAVITY];
		}
	}
	for (r = 0; r < FLAG_ROWS; r++)
	{
		for (c = 1; c < FLAG_COLS; c++)
		{
			k = r * FLAG_COLS + c;
			p = flag_pos[k];
			flag_pos[k] = p + (p - flag_old[k]) * FLAG_DAMP + flag_acc[k] * (FLAG_STEP * FLAG_STEP);
			flag_old[k] = p;
		}
	}
	for (i = 0; i < FLAG_ITER; i++)
	{
		for (r = 0; r < FLAG_ROWS; r++)
			for (c = 0; c < FLAG_COLS - 1; c++)
				Flag_Link(r * FLAG_COLS + c, r * FLAG_COLS + c + 1, dx);
		for (r = 0; r < FLAG_ROWS - 1; r++)
		{
			for (c = 0; c < FLAG_COLS; c++)
			{
				k = r * FLAG_COLS + c;
				Flag_Link(k, k + FLAG_COLS, dz);
				if (c < FLAG_COLS - 1)
				{
					Flag_Link(k, k + FLAG_COLS + 1, dd);
					Flag_Link(k + 1, k + FLAG_COLS, dd);
				}
			}
		}
	}
};

// a corner of the net: where it lies in the picture and how light it is there
static void(float r, float c, float light, float vis) Flag_Vertex =
{
	float k = r * FLAG_COLS + c, l;
	vector n = flag_nrm[k];
	l = light * (0.58 + 0.42 * fabs(n * '0.3 0.77 0.56')); // both sides take the light
	R_PolygonVertex(flag_pos[k], [c / (FLAG_COLS - 1), 0.18 + 0.64 * r / (FLAG_ROWS - 1), 0], [l, l, l], vis);
};

// Once per frame, before renderscene()
void(vector cam) Flag_Draw =
{
	float i, d, best = FLAG_DIST, near = -1, r, c, light, vis, speed;
	vector dir;

	if (!autocvar_tremor_flags || !Map_IsWorld())
	{
		flag_now = -1;
		return;
	}
	for (i = 0; i < FLAGS; i++)
	{
		d = vlen(Flag_Table[i].org + '0 0 260' - cam);
		if (d < best)
		{
			best = d;
			near = i;
		}
	}
	if (near < 0)
	{
		flag_now = -1;
		return;
	}
	if (near != flag_now || cltime < flag_lasttime)
		Flag_Start(near);

	if (best < FLAG_SIMDIST)
	{
		dir = Flag_WindDir();
		speed = stov(cvar_string("tremor_wind")) * '0 0 1';
		speed = (FLAG_WIND + FLAG_WIND_ADD * bound(0, speed, 1.5)) * (0.8 + 0.2 * sin(cltime * 1.13) * sin(cltime * 0.41 + 1.7));
		flag_left = min(flag_left + (cltime - flag_lasttime), FLAG_STEP * FLAG_MAXSTEPS);
		while (flag_left >= FLAG_STEP)
		{
			Flag_Step(dir, speed);
			flag_left -= FLAG_STEP;
		}
	}
	flag_lasttime = cltime;
	Flag_Normals();

	if (!flag_shader)
	{
		shaderforname("tremor_flag", "{\n cull disable\n surfaceparm noshadows\n {\n map textures/tr_bansun.jpg\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n depthwrite\n }\n}");
		flag_shader = TRUE;
	}
	vis = bound(0, (FLAG_DIST - best) / FLAG_FADE, 1);
	light = DN_Mix(0.72, 1, 0.66, 0.17) * (1 - 0.3 * bound(0, weather_level, 1) - 0.3 * bound(0, storm_level, 1)); // as the birds are lit
	R_BeginPolygon("tremor_flag", 0, FALSE);
	for (r = 0; r < FLAG_ROWS - 1; r++)
	{
		for (c = 0; c < FLAG_COLS - 1; c++)
		{	// two triangles: the four corners don't lie in one plane
			Flag_Vertex(r, c, light, vis);
			Flag_Vertex(r, c + 1, light, vis);
			Flag_Vertex(r + 1, c + 1, light, vis);
			R_EndPolygon();
			Flag_Vertex(r, c, light, vis);
			Flag_Vertex(r + 1, c + 1, light, vis);
			Flag_Vertex(r + 1, c, light, vis);
			R_EndPolygon();
		}
	}
};
