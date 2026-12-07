//
// Sun and moon (2026-12-07)
//
// Both follow the day / night clock (sh_daynight.qc) and are worked out on the client every frame from the
// hour it already has (dn_hour, cl_daynight.qc). Nothing new is sent over the network: no stats, no
// packets, no entities.
//
// The path: the sun rises from the south at sunrise (DN_DAWN_PEAK, 5:45), crosses the sky and sets in the
// north at sunset (DN_DUSK_PEAK, 18:45), the same hours the dawn and sunset colours peak. The moon rises from
// the south as the sun sets and sets in the north as the sun rises, on the same arc.
//
// Directions follow the compass on the HUD (cl_compass.qc): standing still and turning, the "S" on the
// compass ring is at the top while you face +Y, so south = +Y, north = -Y, and east (the side the arc leans
// to with tremor_sun_tilt > 0) = +X.
//
// Drawing: each body is one camera-facing quad (R_BeginPolygon), SKYORB_DIST in front of the camera along its
// direction, with an additive, unfogged program (glsl/tremor_sun.glsl, glsl/tremor_moon.glsl). Being that
// far away, terrain, trees and buildings in front of it hide it through the normal depth test, and so does a
// roof when you're indoors. The disc and glow are worked out in the shader, so there are no textures.
// Rain and storms dim both (they're hidden behind the clouds), the moon fades out in daylight, and both fade
// in and out at the horizon.
//
// Cost: two quads and about twenty floating point operations a frame; nothing at all in dungeons.
//
// cl_water.qc uses the same directions for the sun / moon glint on the water (sky_sun_dir etc. are declared
// there, because it is compiled first).
//
// Client cvars:
//   tremor_skyorbs     1 = draw the sun and moon (default), 0 = don't (the water glint still follows them)
//   tremor_sun_yaw     the compass direction the sun and moon rise from, as a yaw: 90 (+Y) = south on the
//                      HUD compass (default). 270 swaps it (rise in the north, set in the south).
//   tremor_sun_tilt    degrees the arc leans east (+) or west (-) at its top; 0 = straight overhead (default)
//   tremor_sun_size    size of the sun's quad in degrees (default 10, the disc itself is about 1.2 degrees)
//   tremor_moon_size   size of the moon's quad in degrees (default 4, the disc is half of it)
//

var float autocvar_tremor_skyorbs = 1;
var float autocvar_tremor_sun_yaw = 90;
var float autocvar_tremor_sun_tilt = 0;
var float autocvar_tremor_sun_size = 10;
var float autocvar_tremor_moon_size = 4;

#define SKYORB_DIST 16000           // how far in front of the camera the quads are: behind the visible terrain
#define SKYORB_DIST_MIN 2048        // nearest they're ever put, if gl_maxdist is set low
#define SKYORB_SUN_RISE DN_DAWN_PEAK    // sun on the southern horizon
#define SKYORB_SUN_SET DN_DUSK_PEAK     // sun on the northern horizon
#define SKYORB_SUN_RGB '1 0.95 0.82'    // high in the sky
#define SKYORB_SUN_LOW_RGB '1 0.5 0.2'  // on the horizon
#define SKYORB_MOON_RGB '0.86 0.9 1'

float skyorb_dist;
float skyorb_next_check;
vector skyorb_rise;     // horizontal, towards where they rise (south)
vector skyorb_side;     // horizontal, 90 degrees clockwise from that (east)
vector skyorb_top;      // the top of the arc

// From CSQC_WorldLoaded
void() SkyOrb_Init =
{
	registercvar("tremor_skyorbs", "1");
	registercvar("tremor_sun_yaw", "90");
	registercvar("tremor_sun_tilt", "0");
	registercvar("tremor_sun_size", "10");
	registercvar("tremor_moon_size", "4");
	skyorb_dist = SKYORB_DIST;
	skyorb_next_check = 0;
};

// Direction on the arc: 0 degrees = rising horizon (south), 90 = top, 180 = setting horizon (north).
// Outside 0 .. 180 it is below the horizon.
vector(float angdeg) SkyOrb_ArcDir =
{
	float ar = angdeg * (M_PI / 180);
	return skyorb_rise * cos(ar) + skyorb_top * sin(ar);
};

// 0 well below the horizon .. 1 a few degrees above it (about -2 to +3 degrees)
float(vector d) SkyOrb_Horizon =
{
	return DN_Smooth((d * '0 0 1' + 0.035) / 0.085); // d * '0 0 1' = its height (dot product)
};

// One camera-facing quad in the sky, 'degs' degrees across
void(string shad, vector d, float degs, vector col, float a, vector cam) SkyOrb_Quad =
{
	vector ax, ay, c;
	float hr, hs;

	// lined up with the arc, so the moon always shows the same face the same way up
	ax = skyorb_side - d * (skyorb_side * d);
	if (vlen(ax) < 0.01)
		return; // can't happen with |tilt| <= 80, but never divide by nothing
	ax = normalize(ax);
	ay = crossproduct(d, ax);

	hr = bound(0.5, degs, 45) * (M_PI / 360); // half the angle, in radians
	hs = skyorb_dist * sin(hr) / cos(hr); // half the quad's width
	ax = ax * hs;
	ay = ay * hs;
	c = cam + d * skyorb_dist;

	R_BeginPolygon(shad, 0, FALSE);
	R_PolygonVertex(c - ax - ay, '0 0 0', col, a);
	R_PolygonVertex(c + ax - ay, '1 0 0', col, a);
	R_PolygonVertex(c + ax + ay, '1 1 0', col, a);
	R_PolygonVertex(c - ax + ay, '0 1 0', col, a);
	R_EndPolygon();
};

//
// Every frame, from CSQC_UpdateView: after DayNight_Update (dn_hour, dn_w_*) and once the camera is final,
// before Water_Update (which reads sky_sun_dir etc.) and renderscene.
//
void() SkyOrb_Update =
{
	float yr, tr, sa, mh, ma, wx, warm, a;
	vector cam, col;

	if (substring(world.model, -3, 3) != "hmp")
	{	// dungeons: no sky
		sky_sun_up = 0;
		sky_moon_up = 0;
		return;
	}

	yr = autocvar_tremor_sun_yaw * (M_PI / 180);
	tr = bound(-80, autocvar_tremor_sun_tilt, 80) * (M_PI / 180);
	skyorb_rise = [cos(yr), sin(yr), 0];
	skyorb_side = [sin(yr), 0 - cos(yr), 0];
	skyorb_top = '0 0 1' * cos(tr) + skyorb_side * sin(tr);

	// sun: 0 degrees at sunrise, 180 at sunset. dn_hour is 0 .. 24, so this stays inside -80 .. 253 degrees,
	// below the horizon whenever it's outside 0 .. 180.
	sa = 180 * (dn_hour - SKYORB_SUN_RISE) / (SKYORB_SUN_SET - SKYORB_SUN_RISE);
	sky_sun_dir = SkyOrb_ArcDir(sa);
	sky_sun_up = SkyOrb_Horizon(sky_sun_dir);

	// moon: 0 degrees at sunset, 180 at sunrise. Hours since sunset, -4 .. 20, so -65 .. 327 degrees.
	mh = DN_WrapHour(dn_hour - SKYORB_SUN_SET + 4) - 4;
	ma = 180 * mh / (24 - (SKYORB_SUN_SET - SKYORB_SUN_RISE));
	sky_moon_dir = SkyOrb_ArcDir(ma);
	sky_moon_up = SkyOrb_Horizon(sky_moon_dir) * (1 - dn_w_day); // gone in full daylight

	if (autocvar_tremor_skyorbs <= 0 || !dn_clock_valid)
		return;

	// the quads must stay inside the far clip plane. FTE's is infinitely far unless gl_maxdist is set.
	if (cltime >= skyorb_next_check)
	{
		skyorb_next_check = cltime + 1;
		a = cvar("gl_maxdist");
		if (a > 0)
			skyorb_dist = bound(SKYORB_DIST_MIN, a * 0.9, SKYORB_DIST);
		else
			skyorb_dist = SKYORB_DIST;
	}

	// clouds: rain and storms hide them (rain only counts when its fog is on, like cl_daynight.qc)
	wx = 0;
	if (autocvar_tremor_rain > 0 && autocvar_tremor_rain_fog > 0)
		wx = weather_level;
	wx = 1 - 0.92 * bound(0, max(wx, storm_level), 1);

	cam = getproperty(VF_ORIGIN);

	a = sky_sun_up * wx;
	if (a > 0.004)
	{
		warm = 1 - DN_Smooth(sky_sun_dir_z / 0.3); // orange low down, white-yellow higher up
		col = SKYORB_SUN_RGB + (SKYORB_SUN_LOW_RGB - SKYORB_SUN_RGB) * warm;
		SkyOrb_Quad("tremor_sun", sky_sun_dir, autocvar_tremor_sun_size, col, a, cam);
	}

	a = sky_moon_up * wx;
	if (a > 0.004)
		SkyOrb_Quad("tremor_moon", sky_moon_dir, autocvar_tremor_moon_size, SKYORB_MOON_RGB, a, cam);
};
