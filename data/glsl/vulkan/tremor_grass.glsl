!!ver 100 150
!!permu FOG
!!permu FAKESHADOWS
!!cvarf r_shadows_active=0
!!cvarf r_ssao=0
!!samps blades=0 hmap=1 gmask=2
!!samps =PCF shadowmap
!!samps =FAKESHADOWS shadowmap
!!samps =CUBE projectionmap
!!cvarf tremor_grass_density=1.0
!!cvarf tremor_grass_distance=1024
!!cvarf tremor_grass_autoscale=1
!!cvar3f tremor_grass_tint=0.31 0.31 0.11
!!cvar3f tremor_grass_tint2=0.57 0.53 0.36
!!cvar3f tremor_wind=0.8 0.6 0.25
!!cvarf tremor_sway_time=0
!!cvarf tremor_wind_speed=1.0
!!cvar3f tremor_glight0=0 0 0
!!cvar3f tremor_glightc0=0 0 0
!!cvar3f tremor_glight1=0 0 0
!!cvar3f tremor_glightc1=0 0 0
!!cvar3f tremor_glight2=0 0 0
!!cvar3f tremor_glightc2=0 0 0
!!cvar3f tremor_glight3=0 0 0
!!cvar3f tremor_glightc3=0 0 0
!!cvar3f tremor_glight4=0 0 0
!!cvar3f tremor_glightc4=0 0 0
!!cvar3f tremor_glight5=0 0 0
!!cvar3f tremor_glightc5=0 0 0
!!cvar3f tremor_glightr0=0 0 0
!!cvar3f tremor_glightr1=0 0 0
!!cvarf tremor_grass_debug=0
!!cvarf tremor_grass_preview=0
!!cvar4f tremor_grass_stroke0=0 0 0 0
!!cvar4f tremor_grass_stroke1=0 0 0 0
!!cvar4f tremor_grass_stroke2=0 0 0 0
!!cvar4f tremor_grass_stroke3=0 0 0 0
!!cvar4f tremor_grass_stroke4=0 0 0 0
!!cvar4f tremor_grass_stroke5=0 0 0 0
!!cvar4f tremor_grass_stroke6=0 0 0 0
!!cvar4f tremor_grass_stroke7=0 0 0 0
!!cvar4f tremor_grass_stroke8=0 0 0 0
!!cvar4f tremor_grass_stroke9=0 0 0 0
!!cvar4f tremor_grass_stroke10=0 0 0 0
!!cvar4f tremor_grass_stroke11=0 0 0 0
!!cvar4f tremor_grass_stroke12=0 0 0 0
!!cvar4f tremor_grass_stroke13=0 0 0 0
!!cvar4f tremor_grass_stroke14=0 0 0 0
!!cvar4f tremor_grass_stroke15=0 0 0 0
!!cvar4f tremor_grass_stroke16=0 0 0 0
!!cvar4f tremor_grass_stroke17=0 0 0 0
!!cvar4f tremor_grass_stroke18=0 0 0 0
!!cvar4f tremor_grass_stroke19=0 0 0 0
!!cvar4f tremor_grass_stroke20=0 0 0 0
!!cvar4f tremor_grass_stroke21=0 0 0 0
!!cvar4f tremor_grass_stroke22=0 0 0 0
!!cvar4f tremor_grass_stroke23=0 0 0 0
!!cvar4f tremor_grass_stroke24=0 0 0 0
!!cvar4f tremor_grass_stroke25=0 0 0 0
!!cvar4f tremor_grass_stroke26=0 0 0 0
!!cvar4f tremor_grass_stroke27=0 0 0 0
!!cvar4f tremor_grass_stroke28=0 0 0 0
!!cvar4f tremor_grass_stroke29=0 0 0 0
!!cvar4f tremor_grass_stroke30=0 0 0 0
!!cvar4f tremor_grass_stroke31=0 0 0 0

// Tremor RPG ground clutter: wind-swept grass on the grass-painted terrain (scripts/tremor_grass.shader).
//
// cl_grass.qc draws one model (models/tremor_grass.iqm): a repeating field of crossed-quad tufts around the
// camera, out to GRASS_NEARDIST. When tremor_grass_distance is further than that it also draws
// models/tremor_grass_far.iqm, a ring from GRASS_NEARDIST to GRASS_MAXDIST that only has every 4th tuft (every
// other row and column). Both entities are moved in the same GRASS_TILE steps, never rotated or scaled, and
// never hold the same tuft. All placement happens here:
//  - every vertex is put on the terrain, using an exact copy of the terrain's heights and triangle split
//    (textures/tremor_grass_height.png, made by dev/tools/grass/grass_bake.py)
//  - tufts only appear where the terrain is painted with grass / grass2, and not on steep slopes, under water,
//    in holes or inside buildings (R of textures/tremor_grass_mask.png)
//  - they shrink into the ground towards tremor_grass_distance, and sway with tremor_wind like the trees
//  - with the far ring on, from GRASS_LOD0 to GRASS_LOD1 the tufts the far ring doesn't have shrink away and
//    the ones it has grow (GRASS_LODGROW_XY / _Z) to fill in, so there's no seam where the two models meet
//  - they're lit like the ground under them (G of the mask = the terrain's light, times e_lmscale) and tinted
//    with the average colour of the grass texture under them (B of the mask picks grass or grass2)
//  - wide patches of the field are a little drier (yellower) than others, and every tuft varies a bit
//    (GRASS_DRYNESS, GRASS_DRY_TINT)
//  - the blade texture is an atlas of 8 different clumps; the model picks one per tuft (grass_assets.py)
// Each tuft makes the same decisions for all of its vertices (they're all based on the tuft's anchor),
// and a hidden tuft is moved outside the view, so it costs no pixels.
//
// Permutations: (none) = normal pass, RTLIGHT (+PCF/SPOT/CUBE) = dynamic lights, DEPTHONLY, CREPUSCULAR.
// All of them compute gl_Position the same way (invariant), so the light passes line up exactly.
//
// Cvars (uniforms, so changes apply at once):
//   tremor_grass_density   0..1   fraction of tufts drawn (default 1)
//   tremor_grass_distance  how far grass is drawn, up to 4096 (default 1024); it shrinks away from 70% of this.
//                          Above 1280 the far ring is drawn too (Settings menu: Grass Distance)
//   tremor_grass_tint      colour of grass on the "grass" texture   (average colour of textures/grass.jpg)
//   tremor_grass_tint2     colour of grass on the "grass2" texture  (average colour of textures/grass2.jpg)
//   tremor_wind, tremor_wind_speed   shared with the trees (cl_wind.qc)
//   tremor_grass_preview   CSAddon editor only: number of live grass brush strokes (0 for players).
//                          tremor_grass_stroke0..31 = "x y radius strength": radius negative = grass2,
//                          strength positive = add toward that amount, negative = remove. The editor
//                          (editor_terrain.qc) sets these; grass_bake.py applies the same strokes
//                          permanently from grass_strokes.txt. Falloff must match the bake.
//   tremor_grass_debug     diagnostics: 1 = all tufts within 600 units, no mask; 2 = also flat at eye height;
//                          3 = flat, coloured by the raw mask; 4 = flat, coloured by density / world light / tint

// ---- texture layout, must match dev/tools/grass/grass_bake.py ----
#ifdef FIELD	// the battlefields of the War Games have pictures of their own (dev/tools/terrain/wargames.py)
	#define GRASS_ORIGIN vec2(-16384.0, -57344.0)
	#define HMAP_SIZE vec2(512.0, 256.0)
	#define MASK_SIZE vec2(1024.0, 512.0)
#else
	#define GRASS_ORIGIN vec2(-32768.0)	// world x/y of texel 0 in both textures
	#define HMAP_SIZE vec2(1536.0, 1024.0)
	#define MASK_SIZE vec2(3072.0, 2048.0)
#endif
#define HMAP_STEP 64.0			// one texel per terrain vertex (1024 unit sections, 16 quads each)
#define HEIGHT_BASE -2048.0
#define MASK_STEP 32.0
// ---- must match dev/tools/grass/grass_assets.py and cl_grass.qc ----
#define GRASS_TILE 256.0		// the pattern's repeat
#define GRASS_CELL 25.6			// GRASS_TILE / TUFTS_PER_SIDE: each tuft sits inside its own cell of the tile
#define GRASS_NEARDIST 1280.0	// the near field model holds tufts out to this distance (GRASS_RADIUS)
#define GRASS_MAXDIST 4096.0	// the far ring model holds tufts out to this distance (FAR_RADIUS)
// ---- the change from the near field to the far ring (only while the far ring is drawn) ----
#define GRASS_LOD0 800.0		// tufts start to change here
#define GRASS_LOD1 1200.0		// and are done here; must stay below GRASS_NEARDIST
#define GRASS_LODGROW_XY 1.6	// the kept tufts get this much wider
#define GRASS_LODGROW_Z 1.25	// and this much taller
// ---- colour variety ----
#define GRASS_DRYNESS 0.5		// how far the driest grass goes towards GRASS_DRY_TINT (0 = off)
#define GRASS_DRY_TINT vec3(1.16, 1.04, 0.66)	// colour multiplier of fully dry grass

#include "sys/fog.h"

varying vec2 tc;
varying vec4 gdata;		// x = 0 at a blade's foot .. 1 at its tip, y = ground light, z = grass2 share, w = random
varying float gdry;		// 0 = fresh .. 1 = dry (patches + per tuft)
varying vec3 gland;		// x = ash of the Cinder Reach, y = the Greymoor, z = the Duskmarch
varying vec3 glamp;		// light from the lamps nearby
#ifdef RTLIGHT
	varying vec3 lightvector;
	#if defined(PCF) || defined(CUBE) || defined(SPOT)
		varying vec4 vtexprojcoord;
	#endif
#endif

#ifdef FAKESHADOWS
varying vec4 vshadowcoord;
#endif

#ifdef VERTEX_SHADER
#if __VERSION__ >= 130
	#define GRASS_TEX texture		// texture2D isn't in core profiles
#else
	#define GRASS_TEX texture2D
#endif

attribute vec2 v_texcoord;
attribute vec4 v_colour;	// x y = tuft anchor (model space), z = foot 0 .. tip 1, w = random
uniform vec3 e_origin;
uniform vec3 e_eyepos;		// model space
uniform float e_time;
uniform float cvar_tremor_grass_density;
uniform float cvar_tremor_grass_distance;
uniform float cvar_tremor_grass_autoscale; // Settings, Draw Distance: Auto (cl_customdefs.qc, DrawAuto_Frame), 1 = as set
uniform vec3 cvar_tremor_wind;
uniform float cvar_tremor_wind_speed; uniform float cvar_tremor_sway_time; /* cl_wind.qc: this PC's own clock, e_time jumps with the connection */
uniform float cvar_tremor_grass_debug;	// 1 = every tuft, ignore the mask; 2 = also ignore the height texture
// Lamps, bonfires and lanterns near the player (GroundLight_*, cl_customdefs.qc): position, colour,
// and the radii of 0-2 and 3-5. (Not !!cvar4f: the engine uploads those as 3 floats, so they stay 0.)
// Added up here, once per vertex, instead of the engine drawing the whole field again for every light.
uniform vec3 cvar_tremor_glight0;
uniform vec3 cvar_tremor_glightc0;
uniform vec3 cvar_tremor_glight1;
uniform vec3 cvar_tremor_glightc1;
uniform vec3 cvar_tremor_glight2;
uniform vec3 cvar_tremor_glightc2;
uniform vec3 cvar_tremor_glight3;
uniform vec3 cvar_tremor_glightc3;
uniform vec3 cvar_tremor_glight4;
uniform vec3 cvar_tremor_glightc4;
uniform vec3 cvar_tremor_glight5;
uniform vec3 cvar_tremor_glightc5;
uniform vec3 cvar_tremor_glightr0;
uniform vec3 cvar_tremor_glightr1;
uniform float cvar_tremor_grass_preview;
uniform vec4 cvar_tremor_grass_stroke0;
uniform vec4 cvar_tremor_grass_stroke1;
uniform vec4 cvar_tremor_grass_stroke2;
uniform vec4 cvar_tremor_grass_stroke3;
uniform vec4 cvar_tremor_grass_stroke4;
uniform vec4 cvar_tremor_grass_stroke5;
uniform vec4 cvar_tremor_grass_stroke6;
uniform vec4 cvar_tremor_grass_stroke7;
uniform vec4 cvar_tremor_grass_stroke8;
uniform vec4 cvar_tremor_grass_stroke9;
uniform vec4 cvar_tremor_grass_stroke10;
uniform vec4 cvar_tremor_grass_stroke11;
uniform vec4 cvar_tremor_grass_stroke12;
uniform vec4 cvar_tremor_grass_stroke13;
uniform vec4 cvar_tremor_grass_stroke14;
uniform vec4 cvar_tremor_grass_stroke15;
uniform vec4 cvar_tremor_grass_stroke16;
uniform vec4 cvar_tremor_grass_stroke17;
uniform vec4 cvar_tremor_grass_stroke18;
uniform vec4 cvar_tremor_grass_stroke19;
uniform vec4 cvar_tremor_grass_stroke20;
uniform vec4 cvar_tremor_grass_stroke21;
uniform vec4 cvar_tremor_grass_stroke22;
uniform vec4 cvar_tremor_grass_stroke23;
uniform vec4 cvar_tremor_grass_stroke24;
uniform vec4 cvar_tremor_grass_stroke25;
uniform vec4 cvar_tremor_grass_stroke26;
uniform vec4 cvar_tremor_grass_stroke27;
uniform vec4 cvar_tremor_grass_stroke28;
uniform vec4 cvar_tremor_grass_stroke29;
uniform vec4 cvar_tremor_grass_stroke30;
uniform vec4 cvar_tremor_grass_stroke31;
#ifdef RTLIGHT
	uniform vec3 l_lightposition;	// model space
	#if defined(PCF) || defined(CUBE) || defined(SPOT)
		uniform mat4 l_cubematrix;
	#endif
#endif

// one light at world position p, on a surface facing n: the falloff the engine's own dynamic lights have
vec3 ground_light(vec3 l, float r, vec3 c, vec3 p, vec3 n)
{
	if (r < 1.0)
		return vec3(0.0);	// slot not in use
	vec3 d = l - p;
	float dd = dot(d, d);
	float a = max(1.0 - dd / (r * r), 0.0);
	return c * (a * max(dot(n, d) / sqrt(max(dd, 1.0)), 0.0));
}

vec3 ground_lights(vec3 p, vec3 n)
{
	return ground_light(cvar_tremor_glight0, cvar_tremor_glightr0.x, cvar_tremor_glightc0, p, n)
		+  ground_light(cvar_tremor_glight1, cvar_tremor_glightr0.y, cvar_tremor_glightc1, p, n)
		+  ground_light(cvar_tremor_glight2, cvar_tremor_glightr0.z, cvar_tremor_glightc2, p, n)
		+  ground_light(cvar_tremor_glight3, cvar_tremor_glightr1.x, cvar_tremor_glightc3, p, n)
		+  ground_light(cvar_tremor_glight4, cvar_tremor_glightr1.y, cvar_tremor_glightc4, p, n)
		+  ground_light(cvar_tremor_glight5, cvar_tremor_glightr1.z, cvar_tremor_glightc5, p, n);
}

float grass_hash(vec2 p)
{
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float grass_noise(vec2 p)
{
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float a = grass_hash(i);
	float b = grass_hash(i + vec2(1.0, 0.0));
	float c = grass_hash(i + vec2(0.0, 1.0));
	float d = grass_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
// The Cinder Reach (x: ash) and the Greymoor (y: bleak moor), 2026-12-27: how much of each at a world position. The rectangles are the ones of
// CoordZone_At (server/sv_triggers.qc) with ragged edges. The same function is in terrain.glsl.
float landbox(vec2 q, vec2 c, vec2 h) { vec2 d = abs(q - c) - h; return 1.0 - smoothstep(-700.0, 350.0, max(d.x, d.y)); }
vec2 lands(vec2 p)
{
	if (p.y > 17000.0 ? (p.y > 30000.0 || p.x < -6500.0 || p.x > 9500.0) : (p.y > -13500.0 || p.x < 2000.0 || p.x > 15500.0 || p.y < -27500.0))
		return vec2(0.0);
	vec2 q = p + (vec2(grass_noise(p / 760.0), grass_noise(p / 760.0 + 17.3)) - 0.5) * 1500.0;
	if (p.y > 0.0)
		return vec2(0.0, landbox(q, vec2(1450.0, 23600.0), vec2(6150.0, 4800.0)));
	return vec2(max(landbox(q, vec2(7750.0, -18600.0), vec2(2250.0, 3300.0)), landbox(q, vec2(8650.0, -23000.0), vec2(4900.0, 2900.0))), 0.0);
}

// 1 for the tufts the far ring also has (every other row and column of the tile: FAR_EVERY in grass_assets.py),
// 0 for the others. Tufts are jittered at most 0.42 of a cell from its centre, so the cell is exact.
float grass_lodkeep(vec2 anchor)
{
	vec2 c = floor(mod(anchor, GRASS_TILE) / GRASS_CELL);
	vec2 odd = mod(c, 2.0);
	return (odd.x < 0.5 && odd.y < 0.5) ? 1.0 : 0.0;
}

// height of the terrain vertex at grid cell 'cell' (integer), and the flags of the quad it starts
vec2 grass_hfetch(vec2 cell)
{
	vec3 t = floor(GRASS_TEX(s_hmap, (cell + 0.5) / HMAP_SIZE).rgb * 255.0 + 0.5);
	return vec2((t.r * 256.0 + t.g) * 0.125 + HEIGHT_BASE, t.b);
}

// grass mask at world x/y, blended between the 4 nearest samples here instead of by the texture unit:
// filtered (linear + mipmapped + anisotropic) textures read back as zero in NVIDIA vertex shaders, so the mask
// is loaded $nearest like the height map and only ever read at texel centres.
vec4 grass_mask(vec2 w)
{
	vec2 g = (w - GRASS_ORIGIN) / MASK_STEP;
	vec2 i = floor(g);
	vec2 f = g - i;
	vec4 a = GRASS_TEX(s_gmask, (i + 0.5) / MASK_SIZE);
	vec4 b = GRASS_TEX(s_gmask, (i + vec2(1.5, 0.5)) / MASK_SIZE);
	vec4 c = GRASS_TEX(s_gmask, (i + vec2(0.5, 1.5)) / MASK_SIZE);
	vec4 d = GRASS_TEX(s_gmask, (i + 1.5) / MASK_SIZE);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// terrain height at world x/y, split into triangles the same way as the engine's terrain mesh
float grass_ground(vec2 w)
{
	vec2 g = (w - GRASS_ORIGIN) / HMAP_STEP;
	vec2 i = floor(g);
	vec2 f = g - i;
	vec2 a = grass_hfetch(i);
	float h00 = a.x;
	float h10 = grass_hfetch(i + vec2(1.0, 0.0)).x;
	float h01 = grass_hfetch(i + vec2(0.0, 1.0)).x;
	float h11 = grass_hfetch(i + vec2(1.0, 1.0)).x;
	float flags = a.y - (a.y >= 96.0 ? 128.0 : 0.0);	// 128 = hole (the mask already keeps grass out of holes)
	float h;
	if (flags >= 32.0)
	{	// split 00-11
		if (f.x >= f.y)
			h = h00 + f.x * (h10 - h00) + f.y * (h11 - h10);
		else
			h = h00 + f.y * (h01 - h00) + f.x * (h11 - h01);
	}
	else
	{	// split 10-01
		if (f.x + f.y <= 1.0)
			h = h00 + f.x * (h10 - h00) + f.y * (h01 - h00);
		else
			h = h11 + (1.0 - f.x) * (h01 - h11) + (1.0 - f.y) * (h10 - h11);
	}
	return h;
}

// how far the wind pushes a vertex (world units); feet stay put, tips move most
vec3 grass_wind(vec2 aw, float tip)
{
	float str = cvar_tremor_wind.z;
	vec2 dir = cvar_tremor_wind.xy;
	float dl = length(dir);
	dir = (dl > 0.001) ? dir / dl : vec2(0.7071, 0.7071);

	float t = cvar_tremor_sway_time * cvar_tremor_wind_speed;
	float along = dot(aw, dir);
	float wave = 0.5 + 0.5 * sin(along * 0.012 - t * 1.6);	// bands of wind rolling downwind over the field
	float gust = 0.6 + 0.4 * sin(t * 0.37 + along * 0.002) * sin(t * 0.13 + 1.7);
	float ph = dot(aw, vec2(0.071, 0.053));
	float flutter = sin(t * 4.3 + ph) * 0.6 + sin(t * 6.7 + ph * 1.7) * 0.4;

	float lean = (0.3 + 0.7 * wave) * gust;
	vec2 xy = dir * (lean * 11.0 + flutter * 1.4) + vec2(-dir.y, dir.x) * (flutter * 0.9);
	xy *= max(str, 0.0) * tip * tip;
	return vec3(xy, -0.3 * length(xy));	// bending lowers the tip a little
}

void main ()
{
	vec2 anchor = v_colour.xy;
	float tip = v_colour.z;
	glamp = vec3(0.0);	// every culled tuft leaves it at this
	vec2 aw = e_origin.xy + anchor;			// exact (1/16 unit steps, origin in GRASS_TILE steps)

	// Cheap culls first (2026-12-23 framerate cook): past the fade, density-
	// culled, LOD-shrunk (the 3/4 of near tufts the far ring replaces) or
	// behind the camera, the tuft is culled below anyway, so don't pay the
	// mask fetch, preview strokes or noise for it. All exact (they only cull
	// what the keep/scale test at the bottom culled) apart from the frustum
	// one, which uses the tuft's xy at eye height with wide margins. Debug
	// mode overrides keep/scale, so it keeps the full path. Preview strokes
	// only change the mask, so they don't affect these tests either.
	float dist = length(anchor - e_eyepos.xy);
	float maxd = clamp(cvar_tremor_grass_distance * clamp(cvar_tremor_grass_autoscale, 0.25, 1.0), 64.0, GRASS_MAXDIST);
	float fade = 1.0 - smoothstep(maxd * 0.7, maxd, dist);
	// far ring drawn (cl_grass.qc draws it exactly when the distance is past GRASS_NEARDIST): blend towards
	// its thinner, bigger tufts. Tufts it doesn't have are gone by GRASS_LOD1, before the near field ends.
	float lod = (maxd > GRASS_NEARDIST) ? smoothstep(GRASS_LOD0, GRASS_LOD1, dist) : 0.0;
	float lodkeep = grass_lodkeep(anchor);
	float lodshrink = mix(1.0 - lod, 1.0, lodkeep);
	float r1 = grass_hash(aw);

	if (cvar_tremor_grass_debug <= 0.5)
	{
		// keep <= density; scale = fade * lodshrink * (<=1.35) * (<=1) * (<=1.15).
		// The density test is what makes tremor_grass_density cut vertex work.
		bool culled = (fade <= 0.0)
			|| (r1 >= clamp(cvar_tremor_grass_density, 0.0, 1.0))
			|| (fade * lodshrink * 1.5525 < 0.05);
		if (!culled && dist > 320.0)
		{	// behind / well outside the view (in a light pass: outside that
			// light's frustum, where the tuft contributes nothing either)
			vec4 clip = fteproject(vec3(anchor, e_eyepos.z));
			culled = (clip.w < -384.0)
				|| (abs(clip.x) > 1.6 * clip.w + 256.0)
				|| (abs(clip.y) > 1.6 * clip.w + 256.0);
		}
		if (culled)
		{
			tc = v_texcoord;
			gdata = vec4(tip, 0.0, 0.0, 0.0);
			gdry = 0.0;
			gl_Position = vec4(2.0, 2.0, 2.0, 1.0);	// clipped, same as the keep/scale cull below
			#ifdef RTLIGHT
				lightvector = vec3(0.0);
				#if defined(PCF) || defined(SPOT) || defined(CUBE)
					vtexprojcoord = vec4(0.0);
				#endif
			#endif
			return;
		}
	}

	vec4 m = grass_mask(aw);
	if (cvar_tremor_grass_preview > 0.5)
	{	// CSAddon live preview: apply brush strokes over the baked mask, in order.
		// Uniform branch: players (preview 0) pay nothing. Bake still excludes
		// water/holes/steep/props, so preview add is gated near water level here.
		vec4 strokes[32];
		strokes[0] = cvar_tremor_grass_stroke0;
		strokes[1] = cvar_tremor_grass_stroke1;
		strokes[2] = cvar_tremor_grass_stroke2;
		strokes[3] = cvar_tremor_grass_stroke3;
		strokes[4] = cvar_tremor_grass_stroke4;
		strokes[5] = cvar_tremor_grass_stroke5;
		strokes[6] = cvar_tremor_grass_stroke6;
		strokes[7] = cvar_tremor_grass_stroke7;
		strokes[8] = cvar_tremor_grass_stroke8;
		strokes[9] = cvar_tremor_grass_stroke9;
		strokes[10] = cvar_tremor_grass_stroke10;
		strokes[11] = cvar_tremor_grass_stroke11;
		strokes[12] = cvar_tremor_grass_stroke12;
		strokes[13] = cvar_tremor_grass_stroke13;
		strokes[14] = cvar_tremor_grass_stroke14;
		strokes[15] = cvar_tremor_grass_stroke15;
		strokes[16] = cvar_tremor_grass_stroke16;
		strokes[17] = cvar_tremor_grass_stroke17;
		strokes[18] = cvar_tremor_grass_stroke18;
		strokes[19] = cvar_tremor_grass_stroke19;
		strokes[20] = cvar_tremor_grass_stroke20;
		strokes[21] = cvar_tremor_grass_stroke21;
		strokes[22] = cvar_tremor_grass_stroke22;
		strokes[23] = cvar_tremor_grass_stroke23;
		strokes[24] = cvar_tremor_grass_stroke24;
		strokes[25] = cvar_tremor_grass_stroke25;
		strokes[26] = cvar_tremor_grass_stroke26;
		strokes[27] = cvar_tremor_grass_stroke27;
		strokes[28] = cvar_tremor_grass_stroke28;
		strokes[29] = cvar_tremor_grass_stroke29;
		strokes[30] = cvar_tremor_grass_stroke30;
		strokes[31] = cvar_tremor_grass_stroke31;
		float ground0 = grass_ground(aw);
		for (int i = 0; i < 32; i++)
		{
			if (float(i) >= cvar_tremor_grass_preview)
				break;
			vec4 st = strokes[i];
			float r = abs(st.z);
			if (r < 1.0)
				continue;
			float f = 1.0 - smoothstep(0.55, 1.0, length(aw - st.xy) / r);
			if (f <= 0.0)
				continue;
			if (st.w > 0.0)
			{	// add: amount toward strength, share toward grass (0) or grass2 (1)
				if (ground0 < 6.0)
					continue;	// bake keeps grass out of/near water (water z=4)
				float target = st.w * f;
				if (target > m.r)
				{
					float share = (st.z < 0.0) ? 1.0 : 0.0;
					m.b = (m.b * m.r + share * (target - m.r)) / max(target, 0.001);
					m.r = target;
				}
			}
			else
				m.r *= 1.0 - f * min(-st.w, 1.0);	// remove
		}
	}
	if (cvar_tremor_grass_debug <= 0.5 && m.r <= 0.12)
	{	// amount = m.r * (0.75 + 0.5 * patches <= 1.25) stays <= 0.15, so
		// keep is 0: no grass here (paths, sand, rock, water, buildings).
		// After the preview strokes, which can raise m.r.
		tc = v_texcoord;
		gdata = vec4(tip, 0.0, 0.0, 0.0);
		gdry = 0.0;
		gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
		#ifdef RTLIGHT
			lightvector = vec3(0.0);
			#if defined(PCF) || defined(SPOT) || defined(CUBE)
				vtexprojcoord = vec4(0.0);
			#endif
		#endif
		return;
	}
	float r2 = grass_hash(aw + vec2(37.0, 17.0));
	float patches = grass_noise(aw * (1.0 / 380.0));

	float growxy = mix(1.0, GRASS_LODGROW_XY, lod * lodkeep);
	float growz = mix(1.0, GRASS_LODGROW_Z, lod * lodkeep);

	gland.xy = lands(aw);
	gland.z = smoothstep(24200.0, 26600.0, aw.x + (patches - 0.5) * 1300.0);	// the Duskmarch (2026-12-28): dead grass, here and there a wine red tuft
	float amount = m.r * (0.75 + 0.5 * patches) * (1.0 - 0.80 * gland.x) * (1.0 - 0.30 * gland.z);			// thinner and thicker patches, hardly any in the ash
	float keep = clamp(cvar_tremor_grass_density, 0.0, 1.0) * smoothstep(0.15, 0.45, amount);	// half-grass ground still gets grass
	float scale = fade * lodshrink * mix(0.65, 1.35, r2) * mix(0.6, 1.0, smoothstep(0.2, 0.6, amount)) * mix(0.8, 1.15, patches);

	tc = v_texcoord;
	gdata = vec4(tip, m.g, m.b, r2);
	gdry = 0.0;	// filled in below, only for tufts that are actually drawn
	if (cvar_tremor_grass_debug > 2.5)	// diagnostics: show the raw mask (3) or the cvar uniforms (4) as colours
		gdata = (cvar_tremor_grass_debug < 3.5) ? vec4(m.rgb, 1.0) : vec4(cvar_tremor_grass_density, cvar_tremor_grass_distance / 1024.0, 0.0, 1.0);

	if (cvar_tremor_grass_debug > 0.5)
	{	// diagnostics: draw every tuft near the camera at full size
		keep = 2.0;
		scale = (dist < 600.0) ? 1.0 : 0.0;
	}

	vec3 mp;
	if (r1 >= keep || scale < 0.05)
	{
		mp = vec3(0.0);
		gl_Position = vec4(2.0, 2.0, 2.0, 1.0);	// not drawn: outside the view volume, so it's clipped
	}
	else
	{
		// drier patches a few hundred units across, and a little of it per tuft
		gdry = clamp(smoothstep(0.35, 0.8, grass_noise(aw * (1.0 / 700.0) + vec2(19.0, 7.0))) * 0.75
				+ grass_hash(aw + vec2(71.0, 3.0)) * 0.35, 0.0, 1.0);
		vec2 xy = anchor + (v_position.xy - anchor) * (scale * growxy);	// model space x/y at rest
		float ground = grass_ground(e_origin.xy + xy);
		if (cvar_tremor_grass_debug > 1.5)
			ground = e_origin.z + e_eyepos.z - 40.0;	// a flat field just below the eye
		float up = v_position.z * mix(1.0, scale * growz, tip);	// the sunk foot keeps its depth
		vec3 wind = grass_wind(aw, tip) * (scale * growz);
		mp = vec3(xy + wind.xy, ground - e_origin.z + up + wind.z);
		gl_Position = fteproject(mp);
		#if !defined(RTLIGHT) && !defined(DEPTHONLY) && !defined(CREPUSCULAR)
			glamp = ground_lights(e_origin + mp, vec3(0.0, 0.0, 1.0));	// an upward normal, like the terrain
		#endif
	}

#ifdef RTLIGHT
	lightvector = (m_modelinv * vec4(l_lightposition, 1.0)).xyz - mp;
	#if defined(PCF) || defined(SPOT) || defined(CUBE)
		vtexprojcoord = l_cubematrix * m_model * vec4(mp, 1.0);
	#endif
#endif
#ifdef FAKESHADOWS
	vshadowcoord = l_cubematrix * m_model * vec4(mp, 1.0);
#endif
}
#endif



#ifdef FRAGMENT_SHADER
#if defined(PCF) || defined(FAKESHADOWS)
	#include "sys/pcf.h"
#endif

uniform vec4 e_lmscale;
uniform float cvar_tremor_grass_debug;
uniform vec3 cvar_tremor_grass_tint;
uniform vec3 cvar_tremor_grass_tint2;
#ifdef RTLIGHT
	uniform float l_lightradius;
	uniform vec3 l_lightcolour;
	uniform vec3 l_lightcolourscale;
#endif

void main ()
{
	vec4 b = texture2D(s_blades, tc);
	if (b.a < 0.5)
		discard;

#if defined(DEPTHONLY) || defined(CREPUSCULAR)
	gl_FragColor = vec4(0.0, 0.0, 0.0, 1.0);
#else
	if (cvar_tremor_grass_debug > 2.5)
	{	// 3: red = grass amount, green = ground light, blue = grass2 share
		// 4: red = tremor_grass_density, green = e_lmscale (world light), blue = tremor_grass_tint green x 3
		#ifdef RTLIGHT
			discard;
		#else
			if (cvar_tremor_grass_debug < 3.5)
				gl_FragColor = vec4(gdata.xyz, 1.0);
			else
				gl_FragColor = vec4(gdata.x, e_lmscale.r, cvar_tremor_grass_tint.g * 3.0, 1.0);
			return;
		#endif
	}
	vec3 col = b.rgb * mix(cvar_tremor_grass_tint, cvar_tremor_grass_tint2, gdata.z);
	col *= 2.0 * mix(0.85, 1.12, gdata.w);	// the texture is about half brightness; a little variety per tuft
	col *= mix(0.55, 1.0, gdata.x);			// darker down in the grass
	col *= mix(vec3(1.0), GRASS_DRY_TINT, gdry * GRASS_DRYNESS);	// drier patches
	float glum = dot(col, vec3(0.32, 0.48, 0.20));
	col = mix(col, glum * vec3(0.82, 0.70, 0.62), gland.x * 0.85);
	col = mix(col, glum * mix(vec3(1.04, 0.96, 0.74), vec3(1.10, 0.62, 0.92), step(0.72, gdata.w) * gdata.x), gland.y * 0.62);	// moor grass, every fourth tuft heather
	col = mix(col, glum * mix(vec3(0.98, 0.88, 0.80), vec3(1.05, 0.30, 0.34), step(0.86, gdata.w) * gdata.x), gland.z * 0.82);

	#ifdef RTLIGHT
		// the same lighting the terrain gets from dynamic lights (terrain.glsl): distance falloff, an upward normal
		vec3 nl = normalize(lightvector);
		float colorscale = max(1.0 - (dot(lightvector, lightvector) / (l_lightradius * l_lightradius)), 0.0);
		colorscale *= (l_lightcolourscale.x + l_lightcolourscale.y * max(nl.z, 0.0));
		#if defined(SPOT)
			if (vtexprojcoord.w < 0.0)
				discard;
			vec2 spot = ((vtexprojcoord.st) / vtexprojcoord.w);
			colorscale *= 1.0 - (dot(spot, spot));
		#endif
		#ifdef PCF
			colorscale *= ShadowmapFilter(s_shadowmap, vtexprojcoord);
		#endif
		col *= colorscale * l_lightcolour;
		#ifdef CUBE
			col *= textureCube(s_projectionmap, vtexprojcoord.xyz).rgb;
		#endif
		gl_FragColor = fog4additive(vec4(col, 1.0));
	#else
		// lit like the ground under it: the terrain's own light (mask G) times the world light scale, plus lamps
		vec3 lit = gdata.y * e_lmscale.rgb;
#ifdef FAKESHADOWS
		#ifdef TREMOR_RUNTIME_SHADOWS
		if (cvar_r_shadows_active > 0.5)
		#endif
			lit *= ShadowmapFilter(s_shadowmap, vshadowcoord);
#endif
		col *= lit + glamp;
		// A zero alpha marker lets the AO pass skip grass; grass keeps its sun shadow map.
		gl_FragColor = fog4(vec4(col, 1.0));
		gl_FragColor.a = (cvar_r_ssao > 0.5) ? 0.0 : 1.0;
	#endif
#endif
}
#endif
