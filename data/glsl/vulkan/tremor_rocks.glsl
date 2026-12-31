!!ver 100 150
!!permu FOG
!!permu FAKESHADOWS
!!cvarf r_shadows_active=0
!!samps hmap=0 rmask=1
!!samps =PCF shadowmap
!!samps =FAKESHADOWS shadowmap
!!samps =CUBE projectionmap
!!cvarf tremor_rocks_density=1.0
!!cvarf tremor_rocks_distance=1536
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
!!cvarf tremor_rocks_debug=0

// Tremor RPG ground clutter: stones, pebbles and gravel on sandy and barren ground (scripts/tremor_rocks.shader).
//
// cl_rocks.qc draws one model (models/tremor_rocks.iqm, made by dev/tools/rocks/rocks_assets.py): a repeating
// field of small low-poly stones around the camera, moved in ROCK_TILE steps, never rotated or scaled.
// All placement happens here, the same way as the grass (tremor_grass.glsl):
//  - every vertex is put on the terrain, using the exact copy of the terrain's heights and triangle split
//    that the grass uses (textures/tremor_grass_height.png, made by dev/tools/grass/grass_bake.py)
//  - stones only appear where the terrain is painted with dirt, sand or rock, and not on steep slopes, under
//    water, in holes or inside buildings (R of textures/tremor_rocks_mask.png, made by rocks_bake.py)
//  - they lie in clumps (noise), bigger stones are rarer, and smaller ones sink away nearer the camera
//  - they're lit like the ground under them (G of the mask = the terrain's light, times e_lmscale), shaded by
//    their own faces, and coloured like stone that fits the ground (B of the mask: soil, red rock or sand)
// Each stone makes the same decisions for all of its vertices (they're based on its centre), and a hidden
// stone is moved outside the view, so it costs no pixels.
//
// Permutations: (none) = normal pass, RTLIGHT (+PCF/SPOT/CUBE) = dynamic lights, DEPTHONLY, CREPUSCULAR.
// All of them compute gl_Position the same way (invariant), so the light passes line up exactly.
//
// Cvars (uniforms, so changes apply at once):
//   tremor_rocks_density   0..1   fraction of stones drawn (default 1)
//   tremor_rocks_distance  how far stones are drawn, 64 .. 1536 (default 1536); gravel and pebbles stop sooner
//   tremor_rocks_debug     1 = every stone within 600 units, no mask
//
// Vertex data (rocks_assets.py): colour xy = the stone's centre (model space), z = class (0 gravel, 1 pebble,
// 2 stone, 3 rock), w = 0 at the sunk bottom ring .. 1 at the top; texcoord = normal x y (z >= 0).

// ---- texture layout, must match dev/tools/grass/grass_bake.py and dev/tools/rocks/rocks_bake.py ----
#define ROCK_ORIGIN -32768.0	// world x/y of texel 0 in both textures
#define HMAP_SIZE vec2(1536.0, 1024.0)
#define HMAP_STEP 64.0
#define HEIGHT_BASE -2048.0
#define MASK_SIZE vec2(3072.0, 2048.0)
#define MASK_STEP 32.0
// ---- must match REACH in dev/tools/rocks/rocks_assets.py ----
#define ROCK_REACH0 448.0		// gravel
#define ROCK_REACH1 640.0		// pebbles
#define ROCK_REACH2 1024.0		// stones
#define ROCK_MAXDIST 1536.0		// rocks (and the most tremor_rocks_distance can be)
// ---- look ----
#define ROCK_SOIL vec3(0.55, 0.53, 0.50)	// stone colour on soil (mask B = 0)
#define ROCK_WARM vec3(0.62, 0.47, 0.34)	// stone colour on red / orange rock ground (mask B = 0.5)
#define ROCK_SAND vec3(0.74, 0.68, 0.58)	// stone colour on sand, paler (mask B = 1)
#define ROCK_FACETS 0.65	// how much of the stones' shading comes from their flat faces (0 = smooth pebbles)
#define ROCK_KEY vec3(0.42, 0.28, 0.86)	// a soft light from one side, so the faces read (normalised)
#define ROCK_RUST vec3(0.58, 0.44, 0.33)	// some stones are iron-stained
#define ROCK_SLATE vec3(0.41, 0.41, 0.42)	// and some are dark grey

#include "sys/fog.h"

varying vec3 rnorm;		// the stone's normal (model space = world axes)
varying vec4 rdata;		// x = 0 bottom .. 1 top, y = ground light, z = stone colour (0 soil, 0.5 red rock, 1 sand), w = random
varying vec3 rlamp;		// light from the lamps nearby
varying vec3 rpos;		// position on the stone (its own, small numbers), for the surface grain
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
	#define ROCK_TEX texture		// texture2D isn't in core profiles
#else
	#define ROCK_TEX texture2D
#endif

attribute vec2 v_texcoord;	// normal x y
attribute vec4 v_colour;	// x y = stone centre (model space), z = class, w = bottom 0 .. top 1
uniform vec3 e_origin;
uniform vec3 e_eyepos;		// model space
uniform float cvar_tremor_rocks_density;
uniform float cvar_tremor_rocks_distance;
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
uniform float cvar_tremor_rocks_debug;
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

float rock_hash(vec2 p)
{
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float rock_noise(vec2 p)
{
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float a = rock_hash(i);
	float b = rock_hash(i + vec2(1.0, 0.0));
	float c = rock_hash(i + vec2(0.0, 1.0));
	float d = rock_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// height of the terrain vertex at grid cell 'cell' (integer), and the flags of the quad it starts
vec2 rock_hfetch(vec2 cell)
{
	vec3 t = floor(ROCK_TEX(s_hmap, (cell + 0.5) / HMAP_SIZE).rgb * 255.0 + 0.5);
	return vec2((t.r * 256.0 + t.g) * 0.125 + HEIGHT_BASE, t.b);
}

// mask at world x/y, blended between the 4 nearest samples here (the texture is $nearest: filtered textures
// read back as zero in NVIDIA vertex shaders, see tremor_grass.glsl)
vec4 rock_mask(vec2 w)
{
	vec2 g = (w - ROCK_ORIGIN) / MASK_STEP;
	vec2 i = floor(g);
	vec2 f = g - i;
	vec4 a = ROCK_TEX(s_rmask, (i + 0.5) / MASK_SIZE);
	vec4 b = ROCK_TEX(s_rmask, (i + vec2(1.5, 0.5)) / MASK_SIZE);
	vec4 c = ROCK_TEX(s_rmask, (i + vec2(0.5, 1.5)) / MASK_SIZE);
	vec4 d = ROCK_TEX(s_rmask, (i + 1.5) / MASK_SIZE);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// terrain height at world x/y, split into triangles the same way as the engine's terrain mesh
float rock_ground(vec2 w)
{
	vec2 g = (w - ROCK_ORIGIN) / HMAP_STEP;
	vec2 i = floor(g);
	vec2 f = g - i;
	vec2 a = rock_hfetch(i);
	float h00 = a.x;
	float h10 = rock_hfetch(i + vec2(1.0, 0.0)).x;
	float h01 = rock_hfetch(i + vec2(0.0, 1.0)).x;
	float h11 = rock_hfetch(i + vec2(1.0, 1.0)).x;
	float flags = a.y - (a.y >= 96.0 ? 128.0 : 0.0);	// 128 = hole (the mask already keeps stones out of holes)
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

void main ()
{
	vec2 centre = v_colour.xy;
	rlamp = vec3(0.0);	// every culled stone leaves it at this
	float cls = floor(v_colour.z + 0.5);
	vec2 aw = e_origin.xy + centre;			// exact (1/16 unit steps, origin in ROCK_TILE steps)

	// Early-outs first (2026-12-23 framerate cook): most of the field is
	// beyond its class reach, behind the camera or density-culled, and it
	// used to pay the mask fetch (4 texels), two hashes and two noises
	// (8 more hashes) before finding that out. The checks below are exact
	// (they only cull what the keep/scale test at the bottom culled), apart
	// from the frustum one, which uses the stone's xy at eye height with
	// wide margins. Debug mode overrides keep/scale, so it skips them all.
	// each class has its own reach; tremor_rocks_distance scales them all down together
	float reach = (cls < 0.5) ? ROCK_REACH0 : (cls < 1.5) ? ROCK_REACH1 : (cls < 2.5) ? ROCK_REACH2 : ROCK_MAXDIST;
	reach *= clamp(cvar_tremor_rocks_distance, 64.0, ROCK_MAXDIST) / ROCK_MAXDIST;
	float dist = length(centre - e_eyepos.xy);
	float fade = 1.0 - smoothstep(reach * 0.6, reach, dist);
	// how many of each class show where the ground is fully stony: all the gravel and pebbles, most stones,
	// a few big rocks (and those only where it's quite stony)
	float share = (cls < 0.5) ? 1.0 : (cls < 1.5) ? 0.85 : (cls < 2.5) ? 0.6 : 0.16;
	float r1 = rock_hash(aw);

	if (cvar_tremor_rocks_debug <= 0.5)
	{
		// scale = fade * (<=1.2) * (<=1), so fade <= 0.04 always ends scale < 0.05;
		// keep <= density * share, so r1 past that always ends r1 >= keep.
		// The density test is what makes tremor_rocks_density cut vertex work.
		bool culled = (fade <= 0.04)
			|| (r1 >= clamp(cvar_tremor_rocks_density, 0.0, 1.0) * share);
		if (!culled && dist > 320.0)
		{	// behind / well outside the view (in a light pass: outside that
			// light's frustum, where the stone contributes nothing either)
			vec4 clip = fteproject(vec3(centre, e_eyepos.z));
			culled = (clip.w < -320.0)
				|| (abs(clip.x) > 1.6 * clip.w + 192.0)
				|| (abs(clip.y) > 1.6 * clip.w + 192.0);
		}
		if (culled)
		{
			rnorm = vec3(0.0, 0.0, 1.0);
			rdata = vec4(0.0);
			rpos = vec3(0.0);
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

	vec4 m = rock_mask(aw);
	if (cvar_tremor_rocks_debug <= 0.5 && m.r <= 0.057)
	{	// amount = m.r * (0.55 + clumps <= 1.2) stays <= 0.1, so keep is 0:
		// no stone here whatever the clump noise says (grass/dirt-free ground)
		rnorm = vec3(0.0, 0.0, 1.0);
		rdata = vec4(0.0);
		rpos = vec3(0.0);
		gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
		#ifdef RTLIGHT
			lightvector = vec3(0.0);
			#if defined(PCF) || defined(SPOT) || defined(CUBE)
				vtexprojcoord = vec4(0.0);
			#endif
		#endif
		return;
	}
	float r2 = rock_hash(aw + vec2(53.0, 29.0));
	// stones lie in clumps: big soft patches, and smaller clusters inside them
	float clumps = rock_noise(aw * (1.0 / 420.0)) * 0.6 + rock_noise(aw * (1.0 / 90.0) + vec2(7.0, 3.0)) * 0.6;

	float amount = m.r * (0.55 + clumps);
	if (cls > 2.5)
		amount *= smoothstep(0.45, 0.8, m.r);
	float keep = clamp(cvar_tremor_rocks_density, 0.0, 1.0) * share * smoothstep(0.1, 0.6, amount);
	float scale = fade * mix(0.75, 1.2, r2) * mix(0.7, 1.0, smoothstep(0.2, 0.7, amount));

	if (cvar_tremor_rocks_debug > 0.5)
	{	// diagnostics: draw every stone near the camera at full size
		keep = 2.0;
		scale = (dist < 600.0) ? 1.0 : 0.0;
	}

	rnorm = vec3(v_texcoord, sqrt(max(1.0 - dot(v_texcoord, v_texcoord), 0.0)));
	rdata = vec4(v_colour.w, m.g, m.b, r2);
	if (cvar_tremor_rocks_debug > 0.5)
		rdata.y = max(rdata.y, 0.5);	// lit even off the stony ground

	vec3 mp;
	if (r1 >= keep || scale < 0.05)
	{
		mp = vec3(0.0);
		gl_Position = vec4(2.0, 2.0, 2.0, 1.0);	// not drawn: outside the view volume, so it's clipped
	}
	else
	{
		vec2 xy = centre + (v_position.xy - centre) * scale;
		float ground = rock_ground(e_origin.xy + xy);
		// the bottom ring keeps its depth so the stone never floats; the rest shrinks with it
		float up = (v_position.z < 0.0) ? v_position.z : v_position.z * scale;
		mp = vec3(xy, ground - e_origin.z + up);
		gl_Position = fteproject(mp);
		#if !defined(RTLIGHT) && !defined(DEPTHONLY) && !defined(CREPUSCULAR)
			rlamp = ground_lights(e_origin + mp, normalize(rnorm + vec3(0.0, 0.0, 0.35)));
		#endif
	}
	// the grain is fixed to the stone: its own unscaled shape, offset per stone (small numbers, so no
	// precision trouble in mediump fragment shaders, and it doesn't change when the field moves)
	rpos = vec3(v_position.xy - centre, v_position.z) + vec3(r2 * 97.0, r1 * 59.0, 0.0);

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
#ifdef RTLIGHT
	uniform float l_lightradius;
	uniform vec3 l_lightcolour;
	uniform vec3 l_lightcolourscale;
#endif

float rock_fhash(vec3 p)
{
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void main ()
{
#if defined(DEPTHONLY) || defined(CREPUSCULAR)
	gl_FragColor = vec4(0.0, 0.0, 0.0, 1.0);
#else
	vec3 n = normalize(rnorm);
	#if !defined(GL_ES) || __VERSION__ >= 300
		// flat faces (from the screen-space slope of the stone's own shape) read as chipped rock rather than
		// smooth blobs; turned to agree with the smooth normal, whichever way the screen axes run
		vec3 fn = cross(dFdx(rpos), dFdy(rpos));
		float fl = length(fn);
		if (fl > 1e-6)
		{
			fn /= fl;
			if (dot(fn, n) < 0.0)
				fn = -fn;
			n = normalize(mix(n, fn, ROCK_FACETS));
		}
	#endif
	float r = rdata.w;

	// the stone's colour: fits the ground (soil, red rock or sand), and some are rusty or slate grey
	vec3 col = (rdata.z < 0.5) ? mix(ROCK_SOIL, ROCK_WARM, rdata.z * 2.0) : mix(ROCK_WARM, ROCK_SAND, rdata.z * 2.0 - 1.0);
	col = mix(col, ROCK_RUST, smoothstep(0.80, 0.92, r) * 0.7);
	col = mix(col, ROCK_SLATE, (1.0 - smoothstep(0.04, 0.14, r)) * 0.7);
	col *= mix(0.82, 1.1, fract(r * 7.31));		// lighter and darker stones

	// surface grain: fine speckles (no texture needed)
	float grain = rock_fhash(floor(rpos * 3.0)) * 0.5 + rock_fhash(floor(rpos * 1.1) + 17.0) * 0.5;
	col *= mix(0.86, 1.08, grain);

	#ifdef RTLIGHT
		// dynamic lights (lanterns, torches): distance falloff, the stone's own normal
		vec3 nl = normalize(lightvector);
		float colorscale = max(1.0 - (dot(lightvector, lightvector) / (l_lightradius * l_lightradius)), 0.0);
		colorscale *= (l_lightcolourscale.x + l_lightcolourscale.y * max(dot(n, nl), 0.0));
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
		// lit like the ground under it (mask G = the terrain's light, times the world light scale), with the
		// tops brighter than the sides, one side a little brighter, and darker where the stone meets the ground
		float sky = 0.60 + 0.22 * n.z + 0.30 * max(dot(n, normalize(ROCK_KEY)), 0.0);
		float ao = mix(0.55, 1.0, smoothstep(0.0, 0.6, rdata.x));
		vec3 lit = sky * ao * rdata.y * e_lmscale.rgb;
#ifdef FAKESHADOWS
		#ifdef TREMOR_RUNTIME_SHADOWS
		if (cvar_r_shadows_active > 0.5)
		#endif
			lit *= ShadowmapFilter(s_shadowmap, vshadowcoord);
#endif
		col *= lit + rlamp;
		gl_FragColor = fog4(vec4(col, 1.0));
	#endif
#endif
}
#endif
