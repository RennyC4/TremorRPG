//
// Water look (glsl/tremor_water.glsl, scripts/tremor_water.shader)
//
// The water shader has no lightmap, so it takes its lighting from cvars. This sets them from the
// time of day and the rain, and eases between them so dawn/dusk and showers don't snap.
// The cvars are only written when they've moved enough to see (at most 10 times a second):
// the shader reads them as uniforms, so changing them is free (no recompile).
//
// set tremor_water_auto 0 to stop this touching them and tune tremor_water_* by hand.
//

var float autocvar_tremor_water_auto = 1;
var float autocvar_tremor_underwater = 1; // underwater screen effect: 0 off, 1 default, 2 strong

// The terrain water plane. world.hmp has water at exactly this height in every section
// (_defaultwaterheight 4, and every .hms section stores 4), so it is one flat plane.
// The engine's own terrain water is hidden (scripts/tremor_water.shader, "water" is nodraw), because
// FTE re-queues it for every shadow-map pass and it ended up drawn several times over (flicker/stripes).
#define WATER_PLANE_Z 4
#define WATER_PLANE_CELL 4096   // quad size
#define WATER_PLANE_CELLS 4     // quads each way from the centre: 8x8 quads, +-16384 units

// High water detail adds geometric waves in a local tessellated patch around the player.
// The patch follows the player but its vertices sit on a fixed world grid, so the mesh doesn't
// slide over the world-anchored wave field as the player walks. It is made large enough to
// contain the whole 1024-unit wave radius; the shader fades the displacement and normals to
// zero by 1024 units from the player, and the flat boundary meets the coarse outer plane
// without a seam. Keep in sync with tremor_water.glsl.
//
// Framerate cook (2026-12-23): the patch used to be a uniform 64x64 grid of 32-unit cells =
// 4,096 polygon submissions every frame, everywhere, even deep inland where the plane is
// buried under the terrain (and its $currentrender framebuffer copy still ran at High).
// Now: 32-unit cells only within WATER_WAVE_INNER of the patch centre, 64-unit cells in the
// ring out to the edge (the shortest swell is 125 units long and small; the analytic normals
// in the fragment shader carry the detail), with the ring cells touching the inner square
// split into 3 triangles around the shared-edge midpoint so there are no T-junction cracks.
// ~1,920 polygons before the behind-camera cull in Water_DrawPlane, ~half that in practice.
// And when ground probes say there is no low ground (so no water surface) near the player,
// the patch is skipped, and when there is none within WATER_PROBE_PLANE_R either, the whole
// plane is skipped, which also skips the High framebuffer copy unless BSP water (fountain,
// mines pool) is drawn. See Water_ProbeUpdate.
#define WATER_WAVE_RADIUS 1024
#define WATER_WAVE_CELL 32      // inner cell size, snapped to world coordinates
#define WATER_WAVE_INNER 512    // half-size of the 32-unit-cell square; multiple of 64
#define WATER_PROBE_GROUND 96   // ground below this (water plane is 4) counts as "water may be here"
#define WATER_PROBE_PLANE_R 5120 // probe radius for skipping the whole plane
#define WATER_PROBE_PATCH_R 1024 // probe radius for skipping just the wave patch

// The sun and moon (cl_sky.qc, SkyOrb_Update, which runs before Water_Update every frame). Declared here
// because this file is compiled first and uses them.
vector sky_sun_dir;         // unit vector towards the sun
vector sky_moon_dir;        // unit vector towards the moon
float sky_sun_up;           // 0 .. 1, fades in and out at the horizon
float sky_moon_up;          // 0 .. 1, the same, and 0 in full daylight

vector water_light, water_sky, water_sun;   // current (eased) values
float water_rough;
float water_wave;           // wave energy 0..1 from wind/rain/storm (tremor_water_wave)
vector water_light_w, water_sky_w, water_sun_w; // last values written to the cvars
float water_rough_w;
float water_wave_w;
float water_snap;           // jump straight to the targets (map load)
float water_next_write;
float water_phase;          // wave scroll phase, seconds (tremor_water_phase: see Water_Update)

// Player wake ripples (High water detail only, all water: terrain plane, town fountain,
// mines pool): a ring buffer of ripple emitters fed to the shader through cvars,
// tremor_water_rip0..23 = "x y birth" (birth on the tremor_water_time clock, cltime modulo
// an hour) plus tremor_water_ripz0..23 = estimated surface height there, which height-gates
// each ring to its own surface. CSQC drops an emitter every WATER_WAKE_STEP units a player
// travels through the water (local and remote players alike: classname "player" entities,
// waterlevel is networked), plus one on entry and a slow one while treading water. The shader
// expands each into a fading ring; a faster swimmer leaves a denser trail, which is how speed
// reads without a per-emitter strength. On Low/Medium the shader is compiled without the wake
// code (tremor_water_detail is compile-time) and Water_WakeUpdate returns immediately after
// the rect update, so there is no wake cost at all below High.
//
// BSP edge foam/shallows/soft edge (Medium and High): the baked shore texture is Elderfen terrain
// only, so for the two known rectangular BSP surfaces this instead feeds the shader their rect +
// surface height (tremor_water_rect*): town fountain (town1.bsp prop at -2194 -2046 60, water
// brush local x -336..-112, y 48..272, top z 40) and mines pool (mines.map water brush
// x 1536..2112, y 1984..2432, top z -156). If those maps/props move, update Water_RectUpdate.
// Unknown BSP water still gets waves/fresnel/glint/rain/wakes, just no edge foam.
#define WATER_WAKE_COUNT 24
#define WATER_WAKE_STEP 18      // units travelled in water between emitters
#define WATER_WAKE_RANGE 2000   // only spawn for players this close to the local player
float water_wake_next;          // next ring-buffer slot
.vector wake_last;              // last tracked origin (per player entity)
.float wake_acc;                // units travelled in water since the last emitter
.float wake_next_time;          // earliest cltime for the treading-water emitter
.float wake_state;              // 0 untracked, 1 tracked dry, 2 tracked in water
float water_foamphase;      // foam-line phase, seconds (tremor_water_foamphase: see Water_Update)
float water_refl;           // eased skybox-reflection weight (tremor_water_refl), Medium/High
float water_refl_w;         // last value written to tremor_water_refl
float water_refl_next_write;
float water_envmap_set;     // FALSE until VF_ENVMAP has been cleared for this world

// Skybox reflection (Medium and High, glsl/tremor_water.glsl #REFLECT): the engine's default
// reflectcube is the map's forcedsky day cubemap ("skyworld"), so VF_ENVMAP stays empty all the
// time; the shader's extra env/nightsky pass is cross-faded with it by tremor_sky_blend
// (cl_daynight.qc), the same weight the skybox shader uses. Dungeons and custom skyboxes keep the
// reflection off: we can't tell whether a custom skybox loaded a cubemap or the six-face fallback,
// and a missing one samples as black and would just darken the water.
//
// Both cubemaps are loaded / queued at map load (skybox_skyworld), and the blend weight stays 0
// until env/nightsky has arrived, so no settle delay is needed: the reflection weight eases in
// when a usable skybox is active and snaps off when it isn't. When the weight is 0 the shader
// skips the cubemap samples entirely, so a loading/missing cubemap never shows.
#define WATER_REFL_FADE 0.9     // seconds to get half way to the target weight

void() Water_Init =
{
	// The shader registers these too, whichever runs first wins with the same defaults.
	registercvar("tremor_water_light", "1 1 1");
	registercvar("tremor_water_sky", "0.42 0.62 0.85");
	registercvar("tremor_water_sun", "0.45 0.25 0.85");
	registercvar("tremor_water_rough", "0");
	registercvar("tremor_water_wave", "0.12"); // wave energy from wind/rain/storm, 0..1
	registercvar("tremor_water_refl", "0"); // skybox reflection weight, Medium/High (0 until ready)
	// 2-arg registercvar can create an EMPTY cvar (see Grass_Cvar); force defaults
	registercvar("tremor_water_alpha", "0.6", 0);
	if (cvar_string("tremor_water_alpha") == "") cvar_set("tremor_water_alpha", "0.6");
	registercvar("tremor_water_sparkle", "1", 0); // distant glints (High): 0 off, 1 default, 2 strong
	if (cvar_string("tremor_water_sparkle") == "") cvar_set("tremor_water_sparkle", "1");
	registercvar("tremor_water_bands", "1", 0); // Sunshine distance bands: 0 off, 1 default, 2 strong
	if (cvar_string("tremor_water_bands") == "") cvar_set("tremor_water_bands", "1");
	registercvar("tremor_underwater", "1"); // underwater screen effect: 0 off, 1 default, 2 strong
	registercvar("tremor_underwater_amt", "0"); // eased 0..1, fed by Underwater_Draw
	registercvar("tremor_underwater_aspect", "1.777"); // width/height, for the vignette
	registercvar("tremor_water_phase", "0");
	registercvar("tremor_water_foamphase", "0");
	registercvar("tremor_water_time", "0");
	registercvar("tremor_water_wavecenter", "0 0 0"); // xy of the local wave patch (the player)
	{
		float i;
		for (i = 0; i < WATER_WAKE_COUNT; i++)
		{
			registercvar(sprintf("tremor_water_rip%g", i), "0 0 -100");
			registercvar(sprintf("tremor_water_ripz%g", i), "4");
		}
	}
	registercvar("tremor_water_rect", "0 0 0"); // minx miny maxy
	registercvar("tremor_water_rectedge", "0 0 0"); // maxx surface z
	water_wake_next = 0;

	water_snap = TRUE;
	water_next_write = 0;

	water_envmap_set = FALSE;
	water_refl = 0;
	water_refl_w = 0;
	water_refl_next_write = 0;
	water_wave = 0.12;
	water_wave_w = 0;
	if (autocvar_tremor_water_auto > 0)
		cvar_set("tremor_water_refl", "0");
};

static float(vector a, vector b) Water_Diff =
{
	vector d = a - b;
	return max(fabs(d_x), max(fabs(d_y), fabs(d_z)));
};

static string(vector v) Water_Vec =
{
	return sprintf("%.3f %.3f %.3f", v_x, v_y, v_z);
};

static float() Water_DetailLevel =
{
	string ds = cvar_string("tremor_water_detail");
	return (ds == "") ? 2 : stof(ds); // unset = the shader's High default
};

// Behind-camera cull for the main view (local_waves): a quad whose centre is
// further behind the camera plane than its own radius can't be visible.
// Water casts no shadows and isn't reflected, so nothing else needs it.
// The minimap view passes local_waves FALSE and never culls (its "camera"
// is overhead and the flat plane is the map's water).
vector water_cam;       // main-view camera origin, set by Water_DrawPlane
vector water_fwd;       // main-view forward, same
float water_cull;       // TRUE only for the main view

static float(float cx, float cy, float radius) Water_Behind =
{
	if (!water_cull)
		return FALSE;
	// centre relative to the camera, at the water plane's height
	float dx = cx - water_cam_x;
	float dy = cy - water_cam_y;
	float dz = WATER_PLANE_Z - water_cam_z;
	return (dx * water_fwd_x + dy * water_fwd_y + dz * water_fwd_z < -radius - 64);
};

// One flat water quad inside an already-begun R_BeginPolygon batch.
// texcoords = world / 64, the same as the engine's terrain water.
static void(float x0, float y0, float x1, float y1) Water_Quad =
{
	if (Water_Behind((x0 + x1) * 0.5, (y0 + y1) * 0.5,
		sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)) * 0.5))
		return;
	R_PolygonVertex([x0, y0, WATER_PLANE_Z], [x0 / 64, y0 / 64, 0], '1 1 1', 1);
	R_PolygonVertex([x1, y0, WATER_PLANE_Z], [x1 / 64, y0 / 64, 0], '1 1 1', 1);
	R_PolygonVertex([x1, y1, WATER_PLANE_Z], [x1 / 64, y1 / 64, 0], '1 1 1', 1);
	R_PolygonVertex([x0, y1, WATER_PLANE_Z], [x0 / 64, y1 / 64, 0], '1 1 1', 1);
	R_EndPolygon();
};

// One flat water triangle inside an already-begun batch (patch ring transition).
static void(float x0, float y0, float x1, float y1, float x2, float y2) Water_Tri =
{
	if (Water_Behind((x0 + x1 + x2) / 3, (y0 + y1 + y2) / 3, 64))
		return;
	R_PolygonVertex([x0, y0, WATER_PLANE_Z], [x0 / 64, y0 / 64, 0], '1 1 1', 1);
	R_PolygonVertex([x1, y1, WATER_PLANE_Z], [x1 / 64, y1 / 64, 0], '1 1 1', 1);
	R_PolygonVertex([x2, y2, WATER_PLANE_Z], [x2 / 64, y2 / 64, 0], '1 1 1', 1);
	R_EndPolygon();
};

// Inland check (framerate cook, 2026-12-23): is there low ground - so possibly
// a water surface - near the player? Cached ground probes: tracelines straight
// down on a grid, refreshed at most every 0.75 s and only after moving 384
// units, so ~150 traces a second at most while travelling, none standing
// still. A probe that hits a roof or a bridge reads high, which only matters
// if every probe around a real shore does; the 512-unit patch grid and the
// WATER_PROBE_GROUND threshold (92 units above the plane) leave wide margins,
// and a missed patch only loses the geometric waves - the flat plane still
// draws whenever water is anywhere within WATER_PROBE_PLANE_R. BSP water
// (town fountain, mines pool) is drawn by the engine and never touched here.
// Low camera (shore, swimming, underwater) and very high camera (vistas,
// Aetherion: distant sea on the horizon) always keep the plane.
float water_probe_next;
vector water_probe_centre;
float water_patch_needed;   // set by the first Water_ProbeUpdate, which always runs on the first draw
float water_plane_needed;

static float(float x, float y) Water_ProbeGround =
{
	traceline([x, y, 4096], [x, y, -512], MOVE_NOMONSTERS, world);
	return trace_endpos_z; // -512 (no hit) counts as low, the safe side
};

static void(vector centre) Water_ProbeUpdate =
{
	float dx = centre_x - water_probe_centre_x;
	float dy = centre_y - water_probe_centre_y;
	if (cltime < water_probe_next)
	if (dx * dx + dy * dy < 384 * 384)
		return;
	water_probe_next = cltime + 0.75;
	water_probe_centre = centre;

	float px = vPlayerOrigin_x;
	float py = vPlayerOrigin_y;
	float patch = FALSE;
	float plane = FALSE;
	float gx, gy;
	// patch grid: 512 spacing over the patch square
	for (gy = -WATER_PROBE_PATCH_R; gy <= WATER_PROBE_PATCH_R; gy += 512)
	for (gx = -WATER_PROBE_PATCH_R; gx <= WATER_PROBE_PATCH_R; gx += 512)
	{
		if (Water_ProbeGround(px + gx, py + gy) < WATER_PROBE_GROUND)
			patch = TRUE;
	}
	// plane grid: 1024 spacing out to WATER_PROBE_PLANE_R (the inner probes
	// above already cover the middle, but repeating a few is cheaper than
	// the bookkeeping to skip them)
	for (gy = -WATER_PROBE_PLANE_R; gy <= WATER_PROBE_PLANE_R; gy += 1024)
	for (gx = -WATER_PROBE_PLANE_R; gx <= WATER_PROBE_PLANE_R; gx += 1024)
	{
		if (gx * gx + gy * gy > WATER_PROBE_PLANE_R * WATER_PROBE_PLANE_R)
			continue;
		if (Water_ProbeGround(px + gx, py + gy) < WATER_PROBE_GROUND)
			plane = TRUE;
	}
	if (patch)
		plane = TRUE;
	// the wave patch is 1024 units of geometric detail at z=4: from high
	// above the plane it is invisible even over a lake
	if (vPlayerOrigin_z > 768)
		patch = FALSE;
	water_patch_needed = patch;
	water_plane_needed = plane;
};

// Queue the water plane around 'centre'. Call after clearscene() and before renderscene(),
// for every view that should show water. local_waves adds the High-only tessellated wave patch
// around the player; the tremor_minimap passes FALSE and keeps the flat plane.
void(vector centre, float local_waves) Water_DrawPlane =
{
	float x, y, x0, y0, x1, y1;
	float cx = floor(centre_x / WATER_PLANE_CELL) * WATER_PLANE_CELL;
	float cy = floor(centre_y / WATER_PLANE_CELL) * WATER_PLANE_CELL;

	if (substring(world.model, -3, 3) != "hmp")
		return; // only the terrain world has the plane; BSP water draws itself

	water_cull = local_waves;
	if (local_waves)
	{
		water_cam = centre;
		makevectors(getproperty(VF_ANGLES));
		water_fwd = v_forward;
		Water_ProbeUpdate(centre);
		// no water anywhere near: skip the plane and, at High, the
		// $currentrender framebuffer copy its material would trigger.
		// Shore/swim/underwater (low camera) and vista heights keep it.
		if (!water_plane_needed)
		if (centre_z >= 160)
		if (centre_z <= 1536)
			return;
	}

	// High main view only: a graded world-aligned mesh around the player (the local wave
	// patch) and four coarse flat quads covering the rest of the world plane around it.
	// The patch moves with the player and never tessellates the distant water.
	if (local_waves)
	if (water_patch_needed)
	{
		if (Water_DetailLevel() >= 2)
		{
			float px = vPlayerOrigin_x;
			float py = vPlayerOrigin_y;
			// The shader's radial wave mask follows the player (the patch itself is world-aligned).
			cvar_set("tremor_water_wavecenter", sprintf("%.2f %.2f 0", px, py));
			// patch square snapped to the 64-unit ring grid, so the inner
			// 32-unit square and the ring share exact edges
			float pcx = floor(px / 64) * 64;
			float pcy = floor(py / 64) * 64;
			float gx0 = pcx - WATER_WAVE_RADIUS, gx1 = pcx + WATER_WAVE_RADIUS;
			float gy0 = pcy - WATER_WAVE_RADIUS, gy1 = pcy + WATER_WAVE_RADIUS;
			float outer = WATER_PLANE_CELL * WATER_PLANE_CELLS;
			float ox0 = min(centre_x, px) - outer;
			float ox1 = max(centre_x, px) + outer;
			float oy0 = min(centre_y, py) - outer;
			float oy1 = max(centre_y, py) + outer;

			// Four flat rectangles around the patch square (no overlap, no hole).
			R_BeginPolygon("tremor_water_plane", 0, FALSE);
			Water_Quad(ox0, oy0, ox1, gy0);
			Water_Quad(ox0, gy1, ox1, oy1);
			Water_Quad(ox0, gy0, gx0, gy1);
			Water_Quad(gx1, gy0, ox1, gy1);

			R_BeginPolygon("tremor_water_wave", 0, FALSE);
			// inner square: 32-unit cells
			for (y = -WATER_WAVE_INNER; y < WATER_WAVE_INNER; y += WATER_WAVE_CELL)
			for (x = -WATER_WAVE_INNER; x < WATER_WAVE_INNER; x += WATER_WAVE_CELL)
				Water_Quad(pcx + x, pcy + y, pcx + x + WATER_WAVE_CELL, pcy + y + WATER_WAVE_CELL);
			// ring: 64-unit cells out to the patch edge. Cells touching the
			// inner square are split into 3 triangles fanned from the
			// midpoint of the shared edge, matching the inner cells' edge
			// vertices exactly (no T-junction cracks in the displaced mesh).
			float i, j;
			for (j = -WATER_WAVE_RADIUS / 64; j < WATER_WAVE_RADIUS / 64; j += 1)
			for (i = -WATER_WAVE_RADIUS / 64; i < WATER_WAVE_RADIUS / 64; i += 1)
			{
				float in_i = (i >= -WATER_WAVE_INNER / 64) && (i < WATER_WAVE_INNER / 64);
				float in_j = (j >= -WATER_WAVE_INNER / 64) && (j < WATER_WAVE_INNER / 64);
				if (in_i && in_j)
					continue; // inner square, drawn above
				x0 = pcx + i * 64;
				x1 = x0 + 64;
				y0 = pcy + j * 64;
				y1 = y0 + 64;
				if (i == -WATER_WAVE_INNER / 64 - 1 && in_j)
				{	// left of the inner square: shared edge is x1
					Water_Tri(x1, (y0 + y1) * 0.5, x0, y0, x1, y0);
					Water_Tri(x1, (y0 + y1) * 0.5, x0, y1, x0, y0);
					Water_Tri(x1, (y0 + y1) * 0.5, x1, y1, x0, y1);
				}
				else if (i == WATER_WAVE_INNER / 64 && in_j)
				{	// right: shared edge is x0
					Water_Tri(x0, (y0 + y1) * 0.5, x1, y0, x0, y0);
					Water_Tri(x0, (y0 + y1) * 0.5, x1, y1, x1, y0);
					Water_Tri(x0, (y0 + y1) * 0.5, x0, y1, x1, y1);
				}
				else if (j == -WATER_WAVE_INNER / 64 - 1 && in_i)
				{	// below: shared edge is y1
					Water_Tri((x0 + x1) * 0.5, y1, x0, y1, x0, y0);
					Water_Tri((x0 + x1) * 0.5, y1, x1, y0, x0, y0);
					Water_Tri((x0 + x1) * 0.5, y1, x1, y1, x1, y0);
				}
				else if (j == WATER_WAVE_INNER / 64 && in_i)
				{	// above: shared edge is y0
					Water_Tri((x0 + x1) * 0.5, y0, x0, y0, x1, y0);
					Water_Tri((x0 + x1) * 0.5, y0, x1, y1, x1, y0);
					Water_Tri((x0 + x1) * 0.5, y0, x0, y1, x1, y1);
				}
				else
					Water_Quad(x0, y0, x1, y1);
			}
			return;
		}
	}

	R_BeginPolygon("tremor_water_plane", 0, FALSE);
	for (y = -WATER_PLANE_CELLS; y < WATER_PLANE_CELLS; y++)
	{
		y0 = cy + y * WATER_PLANE_CELL;
		y1 = y0 + WATER_PLANE_CELL;
		for (x = -WATER_PLANE_CELLS; x < WATER_PLANE_CELLS; x++)
		{
			x0 = cx + x * WATER_PLANE_CELL;
			x1 = x0 + WATER_PLANE_CELL;
			Water_Quad(x0, y0, x1, y1);
		}
	}
};

// Feed the shader the known BSP water rect for this map (see the note above). Cheap string
// compares, only writes cvars when the map actually changes.
string water_rect_model;
static void() Water_RectUpdate =
{
	if (world.model == water_rect_model)
		return;
	water_rect_model = world.model;
	if (substring(world.model, -3, 3) == "hmp")
	{	// town fountain surface (world coords): rect minx miny maxy, edge maxx surface z
		cvar_set("tremor_water_rect", "-2530 -1998 -1774");
		cvar_set("tremor_water_rectedge", "-2306 100 0");
	}
	else if (strstrofs(world.model, "mines", 0) >= 0)
	{	// mines pool surface: rect minx miny maxy, edge maxx surface z
		cvar_set("tremor_water_rect", "1536 1984 2432");
		cvar_set("tremor_water_rectedge", "2112 -156 0");
	}
	else
	{
		cvar_set("tremor_water_rect", "0 0 0");
		cvar_set("tremor_water_rectedge", "0 0 0");
	}
};

// Every frame from Water_Update: keep VF_ENVMAP on the map's forcedsky cubemap and ease the
// reflection weight. The day / night cubemap cross-fade itself is in the shader (tremor_sky_blend).
static void() Water_ReflectionUpdate =
{
	float allow;
	string skybox = cvar_string("r_skybox");

	// VF_ENVMAP empty => the engine's reflectcube is the map's forcedsky day cubemap (skyworld),
	// which skybox_skyworld also draws as its day cube. It never changes at night now: the shader
	// blends env/nightsky in on top using the shared sky blend weight.
	if (!water_envmap_set)
	{
		water_envmap_set = TRUE;
		setproperty(VF_ENVMAP, "");
	}

	// Only the overworld's own skybox ("" => skyworld) has a known cubemap; dungeons and custom or
	// legacy six-face skies keep the reflection off.
	allow = ((substring(world.model, -3, 3) == "hmp") && skybox == "") ? 1 : 0;

	if (autocvar_tremor_water_auto <= 0)
	{	// hand-tuned: don't touch tremor_water_refl; follow it so auto picks up from here
		water_refl = bound(0, stof(cvar_string("tremor_water_refl")), 1);
		water_refl_w = water_refl;
		return;
	}

	if (!allow)
	{	// no usable cubemap: drop the reflection at once instead of sampling a missing one
		if (water_refl != 0 || water_refl_w != 0)
		{
			water_refl = 0;
			water_refl_w = 0;
			cvar_set("tremor_water_refl", "0");
		}
		return;
	}

	float dt = bound(0, frametime, 0.25);
	float k = 1 - pow(0.5, dt / WATER_REFL_FADE);
	water_refl += (1 - water_refl) * k;
	if (water_refl > 0.998)
		water_refl = 1;

	if (cltime >= water_refl_next_write && fabs(water_refl - water_refl_w) > 0.004)
	{
		water_refl_next_write = cltime + 0.1;
		cvar_set("tremor_water_refl", sprintf("%.3f", water_refl));
		water_refl_w = water_refl;
	}
};

// Drop one wake emitter at xy (surface height surfz) into the ring buffer.
static void(vector org, float surfz, float now) Water_WakeSpawn =
{
	cvar_set(sprintf("tremor_water_rip%g", water_wake_next),
		sprintf("%.1f %.1f %.3f", org_x, org_y, now));
	cvar_set(sprintf("tremor_water_ripz%g", water_wake_next), sprintf("%.1f", surfz));
	water_wake_next += 1;
	if (water_wake_next >= WATER_WAKE_COUNT)
		water_wake_next = 0;
};

// Every frame from Water_Update: BSP shore rect at Medium and High, player wake emitters at High.
static void() Water_WakeUpdate =
{
	float detail = Water_DetailLevel();
	Water_RectUpdate(); // Medium+ shore effects on BSP water (harmless below Medium)
	if (detail < 2)
		return;
	float ishmp = (substring(world.model, -3, 3) == "hmp");

	float now = cltime - floor(cltime / 3600) * 3600;
	cvar_set("tremor_water_time", sprintf("%.3f", now));

	entity e;
	float spawns = 0;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.modelindex || e.health <= 0)
		{	// login/select ghost or dead: forget it, so respawn doesn't streak a trail
			e.wake_state = 0;
			continue;
		}
		vector d = e.origin - e.wake_last;
		float moved = sqrt(d_x * d_x + d_y * d_y);
		if (!e.wake_state || moved > 300)
		{	// first sighting or a teleport/transfer: start tracking from here
			e.wake_last = e.origin;
			e.wake_acc = 0;
			e.wake_state = 1;
			continue;
		}
		e.wake_last = e.origin;

		// In the surface layer: waterlevel is networked for every player. On the terrain
		// plane the z window keeps deep divers (and anyone levitating just above the
		// surface) from rippling it. On BSP water the surface height is not known here, so
		// estimate it from the waterlevel (hull is 56 tall: feet wet = surface within
		// ~14 of the feet, waist = ~40, head under = at least ~56) and let the shader's
		// height gate fade rings whose estimate is far from the actual surface (deep
		// divers estimate well below it, so their rings fade out).
		float surfz;
		float inwater;
		if (ishmp)
		{
			surfz = WATER_PLANE_Z;
			inwater = (e.waterlevel >= 1 && e.origin_z < WATER_PLANE_Z + 24 && e.origin_z > WATER_PLANE_Z - 52);
		}
		else
		{
			inwater = (e.waterlevel >= 1);
			if (e.waterlevel >= 3)
				surfz = e.origin_z + 56;
			else if (e.waterlevel == 2)
				surfz = e.origin_z + 40;
			else
				surfz = e.origin_z + 14;
		}
		if (!inwater)
		{
			e.wake_state = 1;
			e.wake_acc = 0;
			continue;
		}
		if (vlen(e.origin - vPlayerOrigin) > WATER_WAKE_RANGE || spawns >= 4)
		{
			e.wake_state = 2;
			continue;
		}
		if (e.wake_state != 2)
		{	// just got in: an entry ring right away, then the trail takes over
			Water_WakeSpawn(e.origin, surfz, now);
			spawns += 1;
			e.wake_acc = 0;
			e.wake_next_time = cltime + 0.9;
		}
		e.wake_state = 2;
		e.wake_acc += moved;
		if (e.wake_acc >= WATER_WAKE_STEP)
		{
			Water_WakeSpawn(e.origin, surfz, now);
			spawns += 1;
			e.wake_acc = 0;
			e.wake_next_time = cltime + 0.9;
		}
		else if (cltime >= e.wake_next_time)
		{	// treading water: a slow ring so a still swimmer still disturbs the surface
			Water_WakeSpawn(e.origin, surfz, now);
			spawns += 1;
			e.wake_next_time = cltime + 0.9;
		}
	}
};

// Every frame, from CSQC_UpdateView (after Weather_Update, which sets weather_level)
void() Water_Update =
{
	vector light, sky, sun;
	float rough, k, grey;

	// The wave phase (2026-12-08): the shader used to scroll the waves with fract(e_time * speed),
	// where speed rose with the rain — but changing a time multiplier while running makes the whole
	// pattern jump (the tremor_wind_speed note in cl_wind.qc says the same for the leaves), and the
	// jump grows with uptime because e_time is in the thousands after an hour. So the phase is
	// accumulated here instead: it advances at the current speed, so a speed change only changes how
	// fast it advances, never where it is. It wraps at 1000, which is invisible because 1000 times
	// every scroll rate the shader uses (0.011, 0.007, -0.016, 0.021, 0.027, -0.019) is a whole
	// number of cycles. The foam lines get their own phase for the same reason (their rate also rose
	// with the rain). Both advance every frame, even with tremor_water_auto 0, so a hand-tuner's
	// waves keep moving; the rate then comes from the tremor_water_rough cvar they set by hand.
	// Written every frame, not through the 10 Hz throttle below: the shader needs them at frame rate.
	float rough_now;
	float wave_now;
	if (autocvar_tremor_water_auto > 0)
	{
		rough_now = water_rough; // eased, updated below (a frame behind: unnoticeable)
		wave_now = water_wave;
	}
	else
	{
		rough_now = bound(0, stof(cvar_string("tremor_water_rough")), 1);
		wave_now = bound(0, stof(cvar_string("tremor_water_wave")), 1);
	}
	float pdt = bound(0, frametime, 0.25);
	water_phase += pdt * (1.0 + rough_now * 0.4 + wave_now * 1.1);
	if (water_phase >= 1000)
		water_phase -= 1000;
	water_foamphase += pdt * (0.28 + 0.14 * rough_now);
	cvar_set("tremor_water_phase", sprintf("%.3f", water_phase));
	cvar_set("tremor_water_foamphase", sprintf("%.3f", water_foamphase));
	Water_WakeUpdate(); // BSP shore rect (Medium+) and player wake emitters (High only)
	Water_ReflectionUpdate(); // skybox reflection weight (Medium+ shader; VF_ENVMAP cleared every map)

	if (autocvar_tremor_water_auto <= 0)
		return;

	if (substring(world.model, -3, 3) != "hmp")
	{	// dungeons / interiors: dim, no sky, no sun
		light = '0.35 0.4 0.45';
		sky = '0.05 0.06 0.07';
		sun = '0 0 0';
	}
	else
	{	// blend dawn / day / dusk / night with the time-of-day weights (DayNight_Update sets dn_w_* each frame)
		light = DN_MixV('0.8 0.72 0.7', '1 1 1', '0.75 0.5 0.38', '0.16 0.18 0.28');
		sky = DN_MixV('0.55 0.55 0.65', '0.42 0.62 0.85', '0.6 0.4 0.35', '0.05 0.07 0.13');
		// the glint comes from where the sun and moon really are (cl_sky.qc). Each fades out at the horizon
		// on its own, so at sunset the sun's glint dies away in the north while the moon's starts in the south.
		sun = sky_sun_dir * (DN_Mix(0.8, 1, 0.9, 0.9) * sky_sun_up)
			+ sky_moon_dir * (0.35 * sky_moon_up);
	}

	// rain: darker, greyer, rougher, sun mostly hidden
	rough = bound(0, max(weather_level, storm_level), 1); // storm: rough even before the rain is at its heaviest
	if (rough > 0)
	{
		light = light * (1 - 0.25 * rough);
		grey = (sky_x + sky_y + sky_z) * (0.45 / 3);
		sky = sky + ([grey, grey, grey] - sky) * (0.6 * rough);
		sun = sun * (1 - 0.85 * rough);
	}
	if (storm_level > 0)
		light = light * (1 - 0.25 * storm_level); // thunderstorm: darker still

	// How big the waves are: a light calm baseline plus the wind strength (cl_wind.qc writes
	// tremor_wind "x y strength"; read here because cl_wind.qc is compiled after this file and
	// runs after Water_Update, so this is last frame's value), rain, and thunderstorms.
	// Storms and windy spells make the swells taller and faster (High geometric waves scale by
	// this in tremor_water.glsl, and the normal-map chop grows with it on every detail level).
	vector windv = stov(cvar_string("tremor_wind"));
	float wind01 = bound(0, (windv_z - 0.25) / 1.25, 1); // 0 at calm breeze, 1 in strong storm wind
	float wave = bound(0, 0.12 + 0.55 * wind01 + 0.28 * weather_level + 0.35 * storm_level, 1);

	if (water_snap)
	{
		water_light = light;
		water_sky = sky;
		water_sun = sun;
		water_rough = rough;
		water_wave = wave;
	}
	else
	{	// ease over a couple of seconds
		k = 1 - pow(0.5, bound(0, frametime, 0.25) / 1.4); // half way every 1.4 s
		water_light = water_light + (light - water_light) * k;
		water_sky = water_sky + (sky - water_sky) * k;
		water_sun = water_sun + (sun - water_sun) * k;
		water_rough = water_rough + (rough - water_rough) * k;
		water_wave = water_wave + (wave - water_wave) * k;
	}

	if (!water_snap && cltime < water_next_write)
		return;
	water_next_write = cltime + 0.1;

	if (water_snap || Water_Diff(water_light, water_light_w) > 0.004)
	{
		cvar_set("tremor_water_light", Water_Vec(water_light));
		water_light_w = water_light;
	}
	if (water_snap || Water_Diff(water_sky, water_sky_w) > 0.004)
	{
		cvar_set("tremor_water_sky", Water_Vec(water_sky));
		water_sky_w = water_sky;
	}
	if (water_snap || Water_Diff(water_sun, water_sun_w) > 0.004)
	{
		cvar_set("tremor_water_sun", Water_Vec(water_sun));
		water_sun_w = water_sun;
	}
	if (water_snap || fabs(water_rough - water_rough_w) > 0.01)
	{
		cvar_set("tremor_water_rough", sprintf("%.3f", water_rough));
		water_rough_w = water_rough;
	}
	if (water_snap || fabs(water_wave - water_wave_w) > 0.004)
	{
		cvar_set("tremor_water_wave", sprintf("%.3f", water_wave));
		water_wave_w = water_wave;
	}
	water_snap = FALSE;
};

// ---- Underwater screen effect (glsl/tremor_underwater.glsl) ----------------------------------
// Metal Gear Solid 2 style: while the CAMERA is under water the finished 3D view is redrawn
// through a fullscreen quad that samples $currentrender (the same framebuffer copy the High
// water refraction uses) with a slow two-layer wobble, a slight blur, a teal grade, a vignette
// and caustic shimmer from above. Camera-based, not player-based: in third person the camera
// is often above the surface while the player is under, and the effect must match what the
// camera sees. Drawn after the god rays and before the plaques/HUD, so the HUD stays crisp
// and project() is untouched. tremor_underwater 0 turns it off (the engine's own
// v_cshift_water tint still applies, as before).
float underwater_amt;       // eased 0..1, how submerged the effect is

void(float width, float height) Underwater_Draw =
{
	float strength = bound(0, autocvar_tremor_underwater, 2);
	float target = 0;
	if (strength > 0 && getstatf(STAT_HEALTH) > 0)
	{
		if (pointcontents(getproperty(VF_ORIGIN)) == CONTENT_WATER)
			target = 1;
	}
	float dt = bound(0, frametime, 0.25);
	// ease in a touch slower than out: dipping under reads as sinking in, surfacing as a blink
	float rate = (target > underwater_amt) ? 5 : 9;
	underwater_amt += (target - underwater_amt) * min(1, dt * rate);
	if (fabs(target - underwater_amt) < 0.002)
		underwater_amt = target;

	if (underwater_amt <= 0.003)
		return;
	if (width < 1 || height < 1)
		return;
	cvar_set("tremor_underwater_amt", sprintf("%.3f", underwater_amt * strength));
	cvar_set("tremor_underwater_aspect", sprintf("%.4f", width / height));
	// texcoords match $currentrender's UV (origin bottom-left), screen coords are y-down
	R_BeginPolygon("tremor_underwater", 0, TRUE);
	R_PolygonVertex([0, 0, 0], [0, 1, 0], '1 1 1', 1);
	R_PolygonVertex([width, 0, 0], [1, 1, 0], '1 1 1', 1);
	R_PolygonVertex([width, height, 0], [1, 0, 0], '1 1 1', 1);
	R_PolygonVertex([0, height, 0], [0, 0, 0], '1 1 1', 1);
	R_EndPolygon();
};
