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
//   tremor_godrays     strength of the sun's glare and rays (default 1, 0 = off, up to 4)
//   tremor_godrays_hz  how often the sun-visibility sample (17 traces + the tree-crown
//                      scan) re-runs (default 30, 0 = every frame, the old behaviour)
//
// Sun glare, Halo 1 style (2026-12-07, fourth version of the "god rays"):
//   - A soft glow round the sun, a starburst of thin rays and a few lens-flare ghosts along the line from
//     the sun through the middle of the screen. The rays and ghosts keep the same angles on the screen
//     (they never turn as the camera moves); only their brightness changes.
//   - How much of the sun is showing: 17 tracelines per sample (tremor_godrays_hz, default 30 a
//     second; it was every frame) from the camera, to the sun's centre and two
//     rings of 8 points around it (about 0.7 and 2 degrees out, fixed to the sky, not to the camera),
//     against terrain and buildings, plus the tree crowns near that line (trees are non-solid CSQC
//     entities; each crown is a sphere from the model's bounds). The fraction showing eases at
//     SKYORB_RAYS_EASE a second, so the glare fades smoothly as the sun goes behind something and is
//     gone when it's fully hidden.
//   - Brighter the nearer the sun is to the middle of the screen. The ghosts only show with the sun on
//     screen.
//   - Drawn by SkyOrb_DrawRays, right after the main renderscene and before any HUD, as additive 2D
//     polygons (shader tremor_godrays). It never reads the screen and never touches the view, so project()
//     afterwards (monster plaques, NPC markers) is unaffected. (Version 1 used r_postprocshader and moved
//     the plaques; version 2 read $currentrender and got a stale screen; version 3 had one ray per
//     camera-relative direction, so the pattern turned with the camera.)
//   - Only while the sun is drawn (up, not clouded over, not in a dungeon, tremor_skyorbs 1) and in front
//     of the camera. Nothing networked.
//

var float autocvar_tremor_skyorbs = 1;
var float autocvar_tremor_sun_yaw = 90;
var float autocvar_tremor_sun_tilt = 0;
var float autocvar_tremor_sun_size = 10;
var float autocvar_tremor_moon_size = 4;
var float autocvar_tremor_godrays = 1;
var float autocvar_tremor_godrays_hz = 30; // FPS round 2: sample gate, see SkyOrb_DrawRays

#define SKYORB_DIST 16000           // how far in front of the camera the quads are: behind the visible terrain
#define SKYORB_DIST_MIN 2048        // nearest they're ever put, if gl_maxdist is set low
#define SKYORB_SUN_RISE DN_DAWN_PEAK    // sun on the southern horizon
#define SKYORB_SUN_SET DN_DUSK_PEAK     // sun on the northern horizon
#define SKYORB_SUN_RGB '1 0.95 0.82'    // high in the sky
#define SKYORB_SUN_LOW_RGB '1 0.5 0.2'  // on the horizon
#define SKYORB_MOON_RGB '0.86 0.9 1'
#define SKYORB_RAYS_SHADER "tremor_godrays" // scripts/tremor_sky.shader
#define SKYORB_RAYS_OLDPP "tremor_godrays"  // r_postprocshader value the first version set
#define SKYORB_RAYS_FACING 0.1      // no rays with the sun this far round or more (cos of the angle off the view)
#define SKYORB_RAYS_EDGE 0.5        // fade out as the sun goes this far off the edge of the screen (screen widths)
#define SKYORB_RAYS_RING1 0.012     // inner sample ring round the sun, tan of its angle (about 0.7 degrees)
#define SKYORB_RAYS_RING2 0.035     // outer sample ring (about 2 degrees)
#define SKYORB_RAYS_OUT SKYORB_RAYS_RING2 // widest sample, for picking the tree crowns to test
#define SKYORB_RAYS_TRACE 12000     // how far the occlusion traces go
#define SKYORB_RAYS_EASE 8          // how fast the glare follows the sun showing / hiding (per second)
#define SKYORB_GLARE_GLOW 0.16      // glow radius, screen heights
#define SKYORB_GLARE_CORE 0.045     // bright core radius, screen heights
#define SKYORB_GLARE_RAYLEN 0.5     // longest starburst ray, screen heights
#define SKYORB_GLARE_RAYW 0.004     // starburst ray half width at the sun, screen heights
#define SKYORB_GLARE_TILT 0.35      // starburst angle on the screen, radians (fixed)
#define SKYORB_GLARE_B_GLOW 0.1     // brightness of each part at tremor_godrays 1, times the sun's colour
#define SKYORB_GLARE_B_CORE 0.1
#define SKYORB_GLARE_B_RAYS 0.16
#define SKYORB_GLARE_B_GHOST 0.05
#define SKYORB_RAYS_MAXTREES 48     // tree crowns tested per frame, at most

float skyorb_dist;
float skyorb_next_check;
vector skyorb_rise;     // horizontal, towards where they rise (south)
vector skyorb_side;     // horizontal, 90 degrees clockwise from that (east)
vector skyorb_top;      // the top of the arc
float skyorb_rays_a;    // god ray strength this frame (SkyOrb_Update), 0 = none
vector skyorb_rays_col; // and their colour, the sun's
float skyorb_glare_vis;  // eased fraction of the sun showing, 0 .. 1
float skyorb_glare_live; // skyorb_glare_vis is current (the glare was on last frame)
float skyorb_glare_sample; // last raw SkyOrb_GlareSample result, held between samples
float skyorb_glare_next;   // cltime of the next sample (tremor_godrays_hz)
vector skyorb_tree_d[SKYORB_RAYS_MAXTREES]; // crowns near the sun's direction: centre relative to the camera
float skyorb_tree_r[SKYORB_RAYS_MAXTREES];  // and radius
float skyorb_tree_n;
entity skyorb_probe;     // scratch entity for reading a model's bounds

.float sky_crown_mi;     // tree crown, worked out from the model (SkyOrb_CrownSize): for this modelindex,
.float sky_crown_z;      // height of its centre above the origin (unscaled)
.float sky_crown_r;      // and radius (unscaled), 0 = not a tree

// From CSQC_WorldLoaded
void() SkyOrb_Init =
{
	registercvar("tremor_skyorbs", "1");
	registercvar("tremor_sun_yaw", "90");
	registercvar("tremor_sun_tilt", "0");
	registercvar("tremor_sun_size", "10");
	registercvar("tremor_moon_size", "4");
	registercvar("tremor_godrays", "1");
	registercvar("tremor_godrays_hz", "30");
	skyorb_dist = SKYORB_DIST;
	skyorb_next_check = 0;
	skyorb_rays_a = 0;
	skyorb_glare_live = FALSE;
	skyorb_glare_next = 0;
	if (cvar_string("r_postprocshader") == SKYORB_RAYS_OLDPP)
		cvar_set("r_postprocshader", ""); // the first version of the rays used it; never leave it on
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

	skyorb_rays_a = 0; // no god rays unless the sun is drawn below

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
	if (dusk_w > 0.6)
	{	// the Duskmarch has a moon of its own (cl_dusk.qc, drawn by the sky): only the glint on the water comes from here
		sky_moon_dir = dusk_moon;
		sky_moon_up = 1;
	}

	if (autocvar_tremor_skyorbs <= 0 || !dn_clock_valid)
		return;

	// the quads must stay inside the far clip plane. FTE's is infinitely far unless gl_maxdist is set.
	if (cltime >= skyorb_next_check)
	{
		skyorb_next_check = cltime + 1;
		a = cvar("gl_maxdist");
		if (DrawDistance() > 0)
			skyorb_dist = max(SKYORB_DIST_MIN, min(DrawDistance() * 0.98, SKYORB_DIST)); // Settings, Draw Distance (cl_customdefs.qc)
		else if (a > 0)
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

		skyorb_rays_a = a * bound(0, autocvar_tremor_godrays, 4);
		skyorb_rays_col = col;
	}

	a = sky_moon_up * wx * (1 - dusk_sky_w);
	if (a > 0.004)
		SkyOrb_Quad("tremor_moon", sky_moon_dir, autocvar_tremor_moon_size, SKYORB_MOON_RGB, a, cam);
};

//
// God rays
//

// The crown of a tree model as a sphere, from the model's bounds. Not a tree (ore rocks etc.): radius 0.
void(entity e) SkyOrb_CrownSize =
{
	vector mn, mx;
	float h, w;

	e.sky_crown_mi = e.modelindex;
	e.sky_crown_z = 0;
	e.sky_crown_r = 0;
	if (strstrofs(modelnameforindex(e.modelindex), "tree", 0) < 0)
		return;

	if (!skyorb_probe)
		skyorb_probe = spawn();
	setmodelindex(skyorb_probe, e.modelindex);
	mn = skyorb_probe.mins;
	mx = skyorb_probe.maxs;
	setmodelindex(skyorb_probe, 0);

	h = mx_z - mn_z;
	w = max(mx_x - mn_x, mx_y - mn_y);
	if (h < 64 || w < 16)
	{	// bounds not known: about the size of tree.glb
		mn = '0 0 0';
		h = 400;
		w = 300;
	}
	e.sky_crown_z = mn_z + 0.62 * h;
	e.sky_crown_r = min(0.4 * w, 0.32 * h);
};

// The standing trees whose crown is near the line to the sun, for SkyOrb_RaysOpen
void(vector cam) SkyOrb_RaysTrees =
{
	entity e;
	vector d;
	float sc, t, r;

	skyorb_tree_n = 0;
	for (e = world; (e = find(e, classname, "resnode")); )
	{
		if (e.rn_state != RN_STANDING || !e.modelindex)
			continue;
		if (e.sky_crown_mi != e.modelindex)
			SkyOrb_CrownSize(e);
		if (e.sky_crown_r <= 0)
			continue;

		sc = e.scale;
		if (sc <= 0)
			sc = 1;
		r = e.sky_crown_r * sc;
		d = e.origin + [0, 0, e.sky_crown_z * sc] - cam;
		t = d * sky_sun_dir; // how far along the line to the sun
		if (t <= 0 || t > SKYORB_RAYS_TRACE)
			continue;
		if (vlen(d - sky_sun_dir * t) > r + t * SKYORB_RAYS_OUT * 1.2)
			continue; // too far to the side to cover any of the sample directions

		skyorb_tree_d[skyorb_tree_n] = d;
		skyorb_tree_r[skyorb_tree_n] = r;
		skyorb_tree_n = skyorb_tree_n + 1;
		if (skyorb_tree_n >= SKYORB_RAYS_MAXTREES)
			return;
	}
};

// 1 if the sky is open from the camera along dir (a unit vector), 0 if terrain, a building or a tree is in the way
float(vector cam, vector dir) SkyOrb_RaysOpen =
{
	float i, t, r;
	vector d;

	traceline(cam, cam + dir * SKYORB_RAYS_TRACE, TRUE, world); // terrain and buildings (not monsters, players)
	if (trace_fraction < 1)
		return 0;

	for (i = 0; i < skyorb_tree_n; i++)
	{
		d = skyorb_tree_d[i];
		r = skyorb_tree_r[i];
		t = d * dir;
		if (t > 0 && d * d - t * t < r * r)
			return 0;
	}
	return 1;
};

// The 2D shapes below are additive polygons in screen (virtual pixel) coordinates, coloured by vertex
// colour (premultiplied). R_BeginPolygon(SKYORB_RAYS_SHADER, 0, TRUE) must have been called.

// a soft disc: col in the middle, fading to nothing at radius r
void(vector c, float r, vector col) SkyOrb_GlareDisc =
{
	float i, a0, a1;
	for (i = 0; i < 20; i++)
	{
		a0 = i * (2 * M_PI / 20);
		a1 = (i + 1) * (2 * M_PI / 20);
		R_PolygonVertex(c, '0 0 0', col, 1);
		R_PolygonVertex(c + [cos(a0), sin(a0), 0] * r, '0 0 0', '0 0 0', 1);
		R_PolygonVertex(c + [cos(a1), sin(a1), 0] * r, '0 0 0', '0 0 0', 1);
		R_EndPolygon();
	}
};

// a soft ring: col at radius r, fading to nothing at r - w and r + w
void(vector c, float r, float w, vector col) SkyOrb_GlareRing =
{
	float i, a0, a1, ri;
	vector d0, d1;
	ri = max(r - w, 0);
	for (i = 0; i < 28; i++)
	{
		a0 = i * (2 * M_PI / 28);
		a1 = (i + 1) * (2 * M_PI / 28);
		d0 = [cos(a0), sin(a0), 0];
		d1 = [cos(a1), sin(a1), 0];
		R_PolygonVertex(c + d0 * ri, '0 0 0', '0 0 0', 1);
		R_PolygonVertex(c + d0 * r, '0 0 0', col, 1);
		R_PolygonVertex(c + d1 * r, '0 0 0', col, 1);
		R_PolygonVertex(c + d1 * ri, '0 0 0', '0 0 0', 1);
		R_EndPolygon();
		R_PolygonVertex(c + d0 * r, '0 0 0', col, 1);
		R_PolygonVertex(c + d0 * (r + w), '0 0 0', '0 0 0', 1);
		R_PolygonVertex(c + d1 * (r + w), '0 0 0', '0 0 0', 1);
		R_PolygonVertex(c + d1 * r, '0 0 0', col, 1);
		R_EndPolygon();
	}
};

// one starburst ray through the sun: thin, col at the sun, fading to nothing at both tips (len each way)
void(vector c, float a, float len, float w, vector col) SkyOrb_GlareRay =
{
	vector dir, side;
	dir = [cos(a), sin(a), 0];
	side = [0 - sin(a), cos(a), 0];
	// a thin diamond as four triangles from the centre
	R_PolygonVertex(c, '0 0 0', col, 1);
	R_PolygonVertex(c + side * w, '0 0 0', '0 0 0', 1);
	R_PolygonVertex(c + dir * len, '0 0 0', '0 0 0', 1);
	R_EndPolygon();
	R_PolygonVertex(c, '0 0 0', col, 1);
	R_PolygonVertex(c + dir * len, '0 0 0', '0 0 0', 1);
	R_PolygonVertex(c - side * w, '0 0 0', '0 0 0', 1);
	R_EndPolygon();
	R_PolygonVertex(c, '0 0 0', col, 1);
	R_PolygonVertex(c - side * w, '0 0 0', '0 0 0', 1);
	R_PolygonVertex(c - dir * len, '0 0 0', '0 0 0', 1);
	R_EndPolygon();
	R_PolygonVertex(c, '0 0 0', col, 1);
	R_PolygonVertex(c - dir * len, '0 0 0', '0 0 0', 1);
	R_PolygonVertex(c + side * w, '0 0 0', '0 0 0', 1);
	R_EndPolygon();
};

// How much of the sun is showing right now, 0 .. 1 (not eased): its centre counts 3, each ring point 1
float(vector cam) SkyOrb_GlareSample =
{
	vector t1, t2, o;
	float k, a, open;

	// two directions across the sun, fixed to the sky (not the camera), so the samples don't turn
	t1 = crossproduct(sky_sun_dir, '0 0 1');
	if (vlen(t1) < 0.01)
		t1 = '1 0 0'; // sun straight overhead
	t1 = normalize(t1);
	t2 = crossproduct(t1, sky_sun_dir);

	SkyOrb_RaysTrees(cam);
	open = 3 * SkyOrb_RaysOpen(cam, sky_sun_dir);
	for (k = 0; k < 8; k++)
	{
		a = k * (M_PI / 4);
		o = t1 * cos(a) + t2 * sin(a);
		open = open + SkyOrb_RaysOpen(cam, normalize(sky_sun_dir + o * SKYORB_RAYS_RING1));
		a = a + M_PI / 8; // outer ring halfway between the inner ones
		o = t1 * cos(a) + t2 * sin(a);
		open = open + SkyOrb_RaysOpen(cam, normalize(sky_sun_dir + o * SKYORB_RAYS_RING2));
	}
	return open / 19;
};

//
// cl_main.qc calls this right after the main renderscene, before the plaques and the HUD.
// width, height: the screen in virtual pixels (CSQC_UpdateView's), the same units as project() and drawing.
//
void(float width, float height) SkyOrb_DrawRays =
{
	vector ang, fwd, cam, p, sc, mid, col;
	float pr, yr, facing, u, v, off, onscr, s, vis, centre, k, a, len, b;

	if (skyorb_rays_a <= 0.004 || width < 1 || height < 1)
	{
		skyorb_glare_live = FALSE; // sun down, clouded over, off, in a dungeon, or tremor_godrays 0
		return;
	}

	// is the sun in front? (forward from the angles, without makevectors, so v_forward etc. aren't touched)
	ang = getproperty(VF_ANGLES);
	pr = ang_x * (M_PI / 180);
	yr = ang_y * (M_PI / 180);
	fwd = [cos(pr) * cos(yr), cos(pr) * sin(yr), 0 - sin(pr)];
	facing = sky_sun_dir * fwd; // dot product
	if (facing <= SKYORB_RAYS_FACING)
	{
		skyorb_glare_live = FALSE;
		return;
	}

	// the sun on the screen
	cam = getproperty(VF_ORIGIN);
	p = project(cam + sky_sun_dir * 1000); // any distance along it gives the same point
	sc = [p_x, p_y, 0];
	u = p_x / width;
	v = p_y / height;
	off = max(max(0 - u, u - 1), max(0 - v, v - 1));
	onscr = 1 - DN_Smooth(off / SKYORB_RAYS_EDGE);
	s = skyorb_rays_a * onscr * DN_Smooth((facing - SKYORB_RAYS_FACING) / 0.2);
	if (s <= 0.004)
	{
		skyorb_glare_live = FALSE;
		return;
	}

	// How much of it is showing, eased (straight to it on the first frame). FPS round 2: the
	// sample itself (17 tracelines + a find() scan of every standing tree) re-runs at
	// tremor_godrays_hz (default 30/s, 0 = every frame as before) and is held between
	// samples; the easing below still runs every frame toward the held sample, so the
	// glare moves exactly as smoothly as before -- it can only notice the sun going
	// behind something up to one sample interval (33ms) later, under an ease that
	// already takes ~125ms. First frame / re-entry always samples at once.
	if (!skyorb_glare_live || autocvar_tremor_godrays_hz <= 0 || cltime >= skyorb_glare_next)
	{
		skyorb_glare_sample = SkyOrb_GlareSample(cam);
		if (autocvar_tremor_godrays_hz > 0)
			skyorb_glare_next = cltime + 1 / autocvar_tremor_godrays_hz;
	}
	vis = skyorb_glare_sample;
	if (skyorb_glare_live)
		vis = skyorb_glare_vis + (vis - skyorb_glare_vis) * min(1, frametime * SKYORB_RAYS_EASE);
	skyorb_glare_vis = vis;
	skyorb_glare_live = TRUE;

	// brighter the nearer it is to the middle of the screen
	mid = [width * 0.5, height * 0.5, 0];
	centre = 1 - min(1, vlen(sc - mid) / (height * 0.9));
	s = s * vis * (0.45 + 0.55 * centre);
	if (s <= 0.003)
		return;
	col = skyorb_rays_col * s;

	R_BeginPolygon(SKYORB_RAYS_SHADER, 0, TRUE);

	// glow and core
	SkyOrb_GlareDisc(sc, SKYORB_GLARE_GLOW * height, col * SKYORB_GLARE_B_GLOW);
	SkyOrb_GlareDisc(sc, SKYORB_GLARE_CORE * height, col * SKYORB_GLARE_B_CORE);

	// starburst: 3 long and 3 short rays through the sun (6 lines, 12 spokes), fixed angles on the screen
	for (k = 0; k < 6; k++)
	{
		a = SKYORB_GLARE_TILT + k * (M_PI / 6);
		if (k & 1)
			len = 0.45;
		else
			len = 1;
		len = len * SKYORB_GLARE_RAYLEN * height * (0.8 + 0.2 * centre);
		SkyOrb_GlareRay(sc, a, len, SKYORB_GLARE_RAYW * height, col * SKYORB_GLARE_B_RAYS);
	}

	// lens-flare ghosts on the line from the sun through the middle of the screen (t = 1 is the middle):
	// only with the sun on screen, faded towards the edges
	b = onscr * (0.35 + 0.65 * centre);
	if (b > 0.01)
	{
		col = col * (SKYORB_GLARE_B_GHOST * b);
		SkyOrb_GlareDisc(sc + (mid - sc) * 0.55, 0.035 * height, [col_x * 1.0, col_y * 0.9, col_z * 0.6]);
		SkyOrb_GlareRing(sc + (mid - sc) * 0.85, 0.07 * height, 0.012 * height, [col_x * 0.6, col_y * 0.9, col_z * 1.0]);
		SkyOrb_GlareDisc(sc + (mid - sc) * 1.3, 0.025 * height, [col_x * 0.7, col_y * 1.0, col_z * 0.7]);
		SkyOrb_GlareDisc(sc + (mid - sc) * 1.65, 0.07 * height, [col_x * 0.9, col_y * 0.7, col_z * 1.0]);
		SkyOrb_GlareRing(sc + (mid - sc) * 2.0, 0.11 * height, 0.02 * height, [col_x * 1.0, col_y * 0.8, col_z * 0.6]);
	}
};
