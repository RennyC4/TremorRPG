!!ver 100 300
!!permu FOG
!!permu FAKESHADOWS
!!cvarf r_shadows_active=0
//RTLIGHT (+PCF,CUBE,SPOT,etc)
!!samps tr=0 tg=1 tb=2 tx=3 //the four ground textures
!!samps mix=4	//how the ground is blended, alpha = baked light
!!samps !RTLIGHT hmap=5	//terrain heights (textures/tremor_grass_height.png)
!!samps =PCF shadowmap
!!samps =FAKESHADOWS shadowmap
!!samps =CUBE projectionmap
!!cvar3f tremor_water_sun=0.45 0.25 0.85
!!cvarf tremor_terrain_relief=1
!!cvarf tremor_terrain_caves=0.16

// Tremor RPG terrain (2026-12-25), based on FTE's own terrain.glsl.
//  - steep ground is textured from the side, so cliffs don't smear
//  - slopes are lit by the sun / moon (tremor_water_sun, set by cl_water.qc: direction x strength)
//  - far ground reads the textures at a larger scale and a slow light / dark drift hides the tiling
//  - textures meet along their own detail (stones poke through the grass) instead of a flat cross-fade
//  - anything under the heightmap surface (carved caves) goes dark, so only lanterns and torches light it
// tremor_terrain_relief 0..2: strength of the sun shading.  tremor_terrain_caves 0..1: light left inside caves.

#include "sys/fog.h"
varying vec2 lm;
varying vec4 vc;
varying vec3 wpos;
varying vec4 wnorm;		// xyz = smooth normal from the height texture, w = depth under the surface
varying float vdist;

#ifdef RTLIGHT
	varying vec3 lightvector;
	#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
		varying vec4 vtexprojcoord;
	#endif
#endif

#ifdef FAKESHADOWS
varying vec4 vshadowcoord;
#endif

#ifdef VERTEX_SHADER
uniform vec3 e_eyepos;
#ifdef RTLIGHT
	uniform vec3 l_lightposition;
	#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
		uniform mat4 l_cubematrix;
	#endif
#else
	#if __VERSION__ >= 130
		#define HTEX(uv) textureLod(s_hmap, uv, 0.0)
	#else
		#define HTEX(uv) texture2DLod(s_hmap, uv, 0.0)
	#endif
	#ifdef FIELD	// the battlefields of the War Games (dev/tools/terrain/wargames.py)
		#define HMAP_ORIGIN vec2(-16384.0, -57344.0)
		#define HMAP_SIZE vec2(512.0, 256.0)
	#else
		#define HMAP_ORIGIN vec2(-32768.0)
		#define HMAP_SIZE vec2(1536.0, 1024.0)
	#endif
	// must match HEIGHT_BASE in dev/tools/grass/grass_bake.py
	float hgt(vec2 c)
	{
		vec3 t = floor(HTEX((c + 0.5) / HMAP_SIZE).rgb * 255.0 + 0.5);
		return (t.r * 256.0 + t.g) * 0.125 - 2048.0;
	}
#endif

attribute vec2 v_texcoord;
attribute vec2 v_lmcoord;
attribute vec4 v_colour;

// The engine's cave mesh reaches a little past the edge of its 1024 unit section, where v_lmcoord runs into a
// neighbour's square of the lightmap atlas (8 x 8 squares of 64 texels): stripes of the wrong texture along the
// seams. This finds the points that are outside and holds them at the edge. Points inside don't change.
float lmedge(float l, float w)
{
	float f = fract(w / 1024.0);
	float t = l * 8.0 - 0.0078125 - f * 0.984375;
	float n = floor(t + 0.5);
	if (t - n > 0.008)
		return (n + 1.0 + 0.0078125) / 8.0;		// before the first texel
	if (n - t > 0.008)
		return (n - 1.0 + 0.9921875) / 8.0;		// past the last one
	return l;
}

void main (void)
{
	lm = vec2(lmedge(v_lmcoord.s, v_position.x), lmedge(v_lmcoord.t, v_position.y));
	vc = v_colour;
	wpos = v_position.xyz;
	vdist = distance(e_eyepos, v_position.xyz);
	gl_Position = ftetransform();

	#ifdef RTLIGHT
		wnorm = vec4(0.0, 0.0, 1.0, 0.0);
		lightvector = l_lightposition - v_position.xyz;
		#if defined(PCF) || defined(SPOT) || defined(CUBE)
			vtexprojcoord = (l_cubematrix*vec4(v_position.xyz, 1.0));
		#endif
	#else
		vec2 g = (v_position.xy - HMAP_ORIGIN) / 64.0;
		vec2 c = floor(g + 0.5);
		float l = hgt(c - vec2(1.0, 0.0)), r = hgt(c + vec2(1.0, 0.0));
		float d = hgt(c - vec2(0.0, 1.0)), u = hgt(c + vec2(0.0, 1.0));
		// How deep under the surface: under the LOWEST ground within two cells all round. On a cliff the mesh and the height texture can be hundreds
		// of units apart, and measured against the nearest point alone its steep faces had black blotches (2026-12-27)
		float low = min(min(hgt(c), min(l, r)), min(d, u));
		low = min(low, min(min(hgt(c + vec2(1.0, 1.0)), hgt(c + vec2(-1.0, 1.0))), min(hgt(c + vec2(1.0, -1.0)), hgt(c - vec2(1.0, 1.0)))));
		low = min(low, min(min(hgt(c + vec2(2.0, 0.0)), hgt(c - vec2(2.0, 0.0))), min(hgt(c + vec2(0.0, 2.0)), hgt(c - vec2(0.0, 2.0)))));
		low = min(low, min(min(hgt(c + vec2(2.0, 2.0)), hgt(c + vec2(-2.0, 2.0))), min(hgt(c + vec2(2.0, -2.0)), hgt(c - vec2(2.0, 2.0)))));
		wnorm = vec4(normalize(vec3(l - r, d - u, 128.0)), low - v_position.z);
	#endif
#ifdef FAKESHADOWS
	vshadowcoord = l_cubematrix * m_model * vec4(v_position.xyz, 1.0);
#endif
}
#endif


#ifdef FRAGMENT_SHADER
#if defined(PCF) || defined(FAKESHADOWS)
	#include "sys/pcf.h"
#endif

uniform vec4 e_lmscale;
uniform vec3 cvar_tremor_water_sun;
uniform float cvar_tremor_terrain_relief;
uniform float cvar_tremor_terrain_caves;

#ifdef RTLIGHT
	uniform float l_lightradius;
	uniform vec3 l_lightcolour;
	uniform vec3 l_lightcolourscale;
#endif

float vhash(vec2 p) { p = mod(p, 289.0); vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float vnoise(vec2 p)
{
	vec2 i = floor(p), f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(vhash(i), vhash(i + vec2(1.0, 0.0)), f.x), mix(vhash(i + vec2(0.0, 1.0)), vhash(i + 1.0), f.x), f.y);
}

// The Cinder Reach (x: ash) and the Greymoor (y: bleak moor), 2026-12-27: how much of each at a world position. The rectangles are the ones of
// CoordZone_At (server/sv_triggers.qc) with ragged edges. The same function is in tremor_grass.glsl.
float landbox(vec2 q, vec2 c, vec2 h) { vec2 d = abs(q - c) - h; return 1.0 - smoothstep(-700.0, 350.0, max(d.x, d.y)); }
vec2 lands(vec2 p)
{
	if (p.y > 17000.0 ? (p.y > 30000.0 || p.x < -6500.0 || p.x > 9500.0) : (p.y > -13500.0 || p.x < 2000.0 || p.x > 15500.0 || p.y < -27500.0))
		return vec2(0.0);
	vec2 q = p + (vec2(vnoise(p / 760.0), vnoise(p / 760.0 + 17.3)) - 0.5) * 1500.0;
	if (p.y > 0.0)
		return vec2(0.0, landbox(q, vec2(1450.0, 23600.0), vec2(6150.0, 4800.0)));
	return vec2(max(landbox(q, vec2(7750.0, -18600.0), vec2(2250.0, 3300.0)), landbox(q, vec2(8650.0, -23000.0), vec2(4900.0, 2900.0))), 0.0);
}

#if __VERSION__ >= 130
	#define GTEX(s, uv, k) textureGrad(s, (uv) * (k), dpx * (k), dpy * (k))
#else
	#define GTEX(s, uv, k) texture2D(s, (uv) * (k))
#endif

vec3 axw;			// projection weights: x wall, y wall, ground
float farmix;		// 0 near .. 1 far texture scale
vec2 uvx, uvy, uvz;
vec2 dxx, dyx, dxy, dyy, dxz, dyz;

#if __VERSION__ >= 130
	#define ONE(s, uv, a, b, k) textureGrad(s, (uv) * (k), (a) * (k), (b) * (k)).rgb
#else
	#define ONE(s, uv, a, b, k) texture2D(s, (uv) * (k)).rgb
#endif
#define FARK 0.21
#define SAMPLE(s, uv, a, b) ((farmix <= 0.0) ? ONE(s, uv, a, b, 1.0) : ((farmix >= 1.0) ? ONE(s, uv, a, b, FARK) : mix(ONE(s, uv, a, b, 1.0), ONE(s, uv, a, b, FARK), farmix)))
#define GROUND(s, res) { \
	res = vec3(0.0); \
	if (axw.z > 0.0) res += axw.z * SAMPLE(s, uvz, dxz, dyz); \
	if (axw.x > 0.0) res += axw.x * SAMPLE(s, uvx, dxx, dyx); \
	if (axw.y > 0.0) res += axw.y * SAMPLE(s, uvy, dxy, dyy); }

void main (void)
{
	vec4 m = texture2D(s_mix, lm);
	vec3 pdx = dFdx(wpos), pdy = dFdy(wpos);
	// Vulkan viewport Y is flipped by fteproject, so dFdy points the other way: flip the normal cross product
	vec3 gn = -cross(pdx, pdy);
	gn = normalize(gn + vec3(0.0, 0.0, 1e-5));
	#ifdef RTLIGHT
		float under = 0.0;
		vec3 n = gn;
	#else
		float under = smoothstep(24.0, 110.0, wnorm.w);
		// The smooth normal belongs to the open ground. Only where the face really looks another way (cave roofs, arches) or lies deep under it
		// the triangle's own one counts. Measured by depth alone, every slope steeper than 1 in 5 fell back to flat triangles (2026-12-28)
		vec3 sn = normalize(wnorm.xyz);
		vec3 n = normalize(mix(sn, gn, max(1.0 - smoothstep(0.30, 0.62, dot(sn, gn)), smoothstep(60.0, 110.0, wnorm.w))));
	#endif

	// projections: straight down on walkable ground, from the side on rock faces
	// by the real direction of the face wherever the smooth one is more than a little off: a cave mouth painted from above was all stripes (2026-12-28)
	#ifdef RTLIGHT
		vec3 an = abs(gn);
	#else
		vec3 an = abs(normalize(mix(sn, gn, 1.0 - smoothstep(0.74, 0.93, dot(sn, gn)))));
	#endif
	axw = max(an - vec3(0.42, 0.42, 0.30), 0.0);
	axw = axw * axw * axw;
	axw /= max(axw.x + axw.y + axw.z, 1e-6);
	axw = max(axw - 0.02, 0.0); axw /= (axw.x + axw.y + axw.z);
	vec3 p = wpos / 128.0; vec3 px = pdx / 128.0, py = pdy / 128.0;
	uvz = p.xy; dxz = px.xy; dyz = py.xy;
	uvx = vec2(p.y, -p.z); dxx = vec2(px.y, -px.z); dyx = vec2(py.y, -py.z);
	uvy = vec2(p.x, -p.z); dxy = vec2(px.x, -px.z); dyy = vec2(py.x, -py.z);
	farmix = smoothstep(500.0, 1700.0, vdist);

	vec4 w = vec4(m.r, m.g, m.b, max(1.0 - (m.r + m.g + m.b), 0.0));
	vec3 c0 = vec3(0.0), c1 = vec3(0.0), c2 = vec3(0.0), c3 = vec3(0.0);
	if (w.x > 0.01) GROUND(s_tr, c0)
	if (w.y > 0.01) GROUND(s_tg, c1)
	if (w.z > 0.01) GROUND(s_tb, c2)
	if (w.w > 0.01) GROUND(s_tx, c3)
	// let the brighter detail of each texture win at the seams
	const vec3 lum = vec3(0.35, 0.45, 0.2);
	vec4 l4 = vec4(dot(c0, lum), dot(c1, lum), dot(c2, lum), dot(c3, lum));
	w = max(w + (l4 - dot(w, l4)) * w * (1.0 - w) * 5.0, 0.0);
	w = w * w; w /= max(w.x + w.y + w.z + w.w, 1e-4);
	vec4 r = vec4(c0 * w.x + c1 * w.y + c2 * w.z + c3 * w.w, 1.0);

	float drift = vnoise(wpos.xy / 1900.0) * 0.6 + vnoise(wpos.xy / 430.0) * 0.4;
	r.rgb *= 0.86 + 0.28 * drift;
	vec2 land = lands(wpos.xy) * (1.0 - under);
	float heat = 0.0;
	if (land.x > 0.0)
	{	// ash: grey and dark, with glowing cracks where the ground is hottest
		float g = dot(r.rgb, vec3(0.32, 0.48, 0.20));
		float soot = vnoise(wpos.xy / 210.0) * 0.6 + vnoise(wpos.xy / 47.0) * 0.4;
		r.rgb = mix(r.rgb, g * mix(vec3(0.44, 0.40, 0.40), vec3(0.98, 0.93, 0.90), soot), land.x * 0.92);
		if (vdist < 2600.0)
		{
			float vein = abs(vnoise(wpos.xy / 120.0 + vnoise(wpos.xy / 39.0) * 0.9) - 0.5);
			heat = smoothstep(0.034, 0.006, vein) * smoothstep(0.60, 0.74, vnoise(wpos.xy / 640.0 + 40.0)) * land.x * axw.z * smoothstep(2600.0, 1400.0, vdist);
			r.rgb *= 1.0 - 0.7 * heat;
		}
	}
	if (land.y > 0.0)
	{	// moor: the green washed out, heather in patches
		float g = dot(r.rgb, vec3(0.32, 0.48, 0.20));
		r.rgb = mix(r.rgb, g * vec3(0.95, 0.90, 0.80), land.y * 0.58);
		float heather = smoothstep(0.50, 0.78, vnoise(wpos.xy / 330.0) * 0.7 + vnoise(wpos.xy / 61.0) * 0.3) * axw.z;
		heather *= 1.0 - smoothstep(0.42, 0.60, g);		// nothing grows through snow: it had turned pink (2026-12-28)
		r.rgb = mix(r.rgb, g * vec3(0.92, 0.72, 0.82), land.y * heather * 0.38);
	}
	r *= vc;

#ifdef RTLIGHT
	vec3 nl = normalize(lightvector);
	float colorscale = max(1.0 - (dot(lightvector, lightvector)/(l_lightradius*l_lightradius)), 0.0);
	// soft wrap: no hard facets on cave walls, no light through the back of a wall
	colorscale *= l_lightcolourscale.x + l_lightcolourscale.y * (0.62 + 0.38 * dot(gn, nl)) * smoothstep(-0.55, 0.05, dot(gn, nl));
	#if defined(SPOT)
		if (vtexprojcoord.w < 0.0) discard;
		vec2 spot = ((vtexprojcoord.st)/vtexprojcoord.w);
		colorscale *= 1.0-(dot(spot,spot));
	#endif
	#ifdef PCF
		colorscale *= ShadowmapFilter(s_shadowmap, vtexprojcoord);
	#endif
	r.rgb *= colorscale * l_lightcolour;
	#ifdef CUBE
		r.rgb *= textureCube(s_projectionmap, vtexprojcoord.xyz).rgb;
	#endif
	gl_FragColor = fog4additive(r);
#else
	// sun / moon on the slopes, relative to flat ground so the plains keep the brightness they had
	float sun = clamp(1.0 + 0.85 * cvar_tremor_terrain_relief * (dot(n, cvar_tremor_water_sun) - cvar_tremor_water_sun.z), 0.48, 1.6);
	r.rgb *= mix(sun, 1.0, under) * mix(1.0, cvar_tremor_terrain_caves, under);
#ifdef FAKESHADOWS
	#ifdef TREMOR_RUNTIME_SHADOWS
	if (cvar_r_shadows_active > 0.5)
	#endif
		r.rgb *= ShadowmapFilter(s_shadowmap, vshadowcoord);
#endif
	r *= e_lmscale*vec4(m.aaa,1.0);
	r.rgb += vec3(1.0, 0.30, 0.05) * heat * 0.9;
	gl_FragColor = fog4(r);
#endif
}
#endif
