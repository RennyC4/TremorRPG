!!ver 100 450
!!permu FOG
!!samps diffuse normalmap hmap=1 shore=2
!!samps =REFRACT scene=3
!!samps =REFLECT reflectcube
// night skybox cubemap: the extra map pass sits at slot 3 on Medium, slot 4 on High (after s_scene);
// separate lines keep High from binding it at slot 3 before s_scene raises numsamplers to 4
!!samps !REFRACT =REFLECT nightcube:samplerCube=3
!!samps =REFRACT =REFLECT nightcube:samplerCube=4
!!cvarf tremor_sky_blend=0
!!cvar3f tremor_water_light=1 1 1
!!cvar3f tremor_water_sky=0.42 0.62 0.85
!!cvar3f tremor_water_sun=0.45 0.25 0.85
!!cvarf tremor_water_rough=0
!!cvarf tremor_water_wave=0.12
!!cvarf tremor_water_refl=0
!!cvarf tremor_water_alpha=0.6
!!cvarf tremor_water_sparkle=1
!!cvarf tremor_water_bands=1
!!cvarf tremor_water_phase=0
!!cvarf tremor_water_foamphase=0
!!cvarf tremor_water_time=0
!!cvar3f tremor_water_wavecenter=0 0 0
!!cvar3f tremor_water_rip0=0 0 -100
!!cvar3f tremor_water_rip1=0 0 -100
!!cvar3f tremor_water_rip2=0 0 -100
!!cvar3f tremor_water_rip3=0 0 -100
!!cvar3f tremor_water_rip4=0 0 -100
!!cvar3f tremor_water_rip5=0 0 -100
!!cvar3f tremor_water_rip6=0 0 -100
!!cvar3f tremor_water_rip7=0 0 -100
!!cvar3f tremor_water_rip8=0 0 -100
!!cvar3f tremor_water_rip9=0 0 -100
!!cvar3f tremor_water_rip10=0 0 -100
!!cvar3f tremor_water_rip11=0 0 -100
!!cvar3f tremor_water_rip12=0 0 -100
!!cvar3f tremor_water_rip13=0 0 -100
!!cvar3f tremor_water_rip14=0 0 -100
!!cvar3f tremor_water_rip15=0 0 -100
!!cvar3f tremor_water_rip16=0 0 -100
!!cvar3f tremor_water_rip17=0 0 -100
!!cvar3f tremor_water_rip18=0 0 -100
!!cvar3f tremor_water_rip19=0 0 -100
!!cvar3f tremor_water_rip20=0 0 -100
!!cvar3f tremor_water_rip21=0 0 -100
!!cvar3f tremor_water_rip22=0 0 -100
!!cvar3f tremor_water_rip23=0 0 -100
!!cvarf tremor_water_ripz0=4
!!cvarf tremor_water_ripz1=4
!!cvarf tremor_water_ripz2=4
!!cvarf tremor_water_ripz3=4
!!cvarf tremor_water_ripz4=4
!!cvarf tremor_water_ripz5=4
!!cvarf tremor_water_ripz6=4
!!cvarf tremor_water_ripz7=4
!!cvarf tremor_water_ripz8=4
!!cvarf tremor_water_ripz9=4
!!cvarf tremor_water_ripz10=4
!!cvarf tremor_water_ripz11=4
!!cvarf tremor_water_ripz12=4
!!cvarf tremor_water_ripz13=4
!!cvarf tremor_water_ripz14=4
!!cvarf tremor_water_ripz15=4
!!cvarf tremor_water_ripz16=4
!!cvarf tremor_water_ripz17=4
!!cvarf tremor_water_ripz18=4
!!cvarf tremor_water_ripz19=4
!!cvarf tremor_water_ripz20=4
!!cvarf tremor_water_ripz21=4
!!cvarf tremor_water_ripz22=4
!!cvarf tremor_water_ripz23=4
// BSP water rect. FTE's !!cvar4f uploads with glUniform3fv (gl_backend.c), so a vec4 uniform's .w
// never reaches the shader; two vec3s instead. The table is capped at 64 cvars, so the separate
// maxx and surface-z scalars share rectedge.
!!cvar3f tremor_water_rect=0 0 0
!!cvar3f tremor_water_rectedge=0 0 0
!!cvardf tremor_water_detail=2
// skybox orientation, shared with the engine's defaultskybox shader, so the cubemap reflection
// turns with the sky instead of sitting still while the skybox spins
!!cvard4 r_glsl_skybox_orientation=0 0 0 0
!!cvardf r_glsl_skybox_autorotate=1

// Tremor RPG water (scripts/tremor_water.shader).
//
// One pass, no extra scene renders. r_waterstyle 2+ draws the whole scene again for
// refraction/reflection every frame, which is what costs so much and what upsets particles.
// This fakes the look instead (at High it also copies the framebuffer once for refraction):
//  - two scrolling normal-map samples for the waves (one at tremor_water_detail 0, three at 2)
//  - fresnel mix between the water body colour and a sky colour (reflection)
//  - Medium/High: a reflection of the real skybox cubemap on top of that sky colour.
//    The day cubemap is the engine's fallback reflectcube (skyworld, the same texture the skybox
//    itself uses); the night cubemap (env/nightsky) is an extra map pass, and the two are
//    cross-faded by tremor_sky_blend (shared with glsl/tremor_skybox.glsl) rather than switching
//    envmaps. No extra scene render and one or two extra cubemap reads; Low keeps the program
//    without it.
//  - wind and weather (tremor_water_wave, set by cl_water.qc from tremor_wind, rain and storms):
//    stronger chop on the normal-map waves at every detail level, taller/faster swells on the
//    High-only geometric waves, and broken crest foam on those swells in strong weather. Calm
//    weather stays a light breeze; windy spells, rain and thunderstorms get visibly rougher.
//  - a sun/moon highlight
//  - the body colour comes from the surface's own texture (a blurred mip), so each water keeps its tint
// Lighting, sky colour and sun come from tremor_water_* cvars that cl_water.qc sets per time of day.
//
// tremor_water_detail (Settings > Water Detail; compile-time, changing it rebuilds the shaders):
//   0 = Low     one wave layer, no shore detail                                     ~2 texture reads
//   1 = Medium  two wave layers + near-camera detail, shore/edge foam, foam lines rolling in,
//               lighter and clearer shallows, a soft edge where the water meets the ground
//               (terrain shore textures / BSP rect), skybox reflection          ~11 reads near shore
//   2 = High    Medium + a third fine wave layer near the camera, rain ripples when it rains,
//               player wake ripples (below), distant sun/moon sparkle
//               (tremor_water_sparkle), screen-space refraction of the scene behind
//               above-water pixels, on ALL water (terrain plane, town fountain, mines pool),
//               and geometric wave displacement in a local tessellated patch (world-aligned
//               32-unit grid covering a 1024-unit radius around the player, with the swells
//               fixed to world space and fading to zero within 1024 units) on the terrain plane
//               (tremor_water_wave), skybox reflection                              ~19 reads
//               (the default)
//
// Distant sparkle (High): the main highlight above is Toksvig-widened so it does NOT sparkle.
// This adds the opposite on purpose, Mario Sunshine style: a fine normal layer sampled with a
// negative mip bias, so at distance each pixel picks a sharper mip than its footprint warrants
// and only the odd facet lines up with the sun/moon half-vector - sparse glints that twinkle as
// the layer scrolls, instead of a smooth sheen. Distance-banded (in 700-1800, out 9000-16000),
// calmed by rain, one extra texture read. tremor_water_sparkle 0 turns it off.
//
// Distance bands (tremor_water_bands, all detail levels, no extra reads): the other half of
// the Sunshine trick. There each mip level is a different texture, so mip selection acts as a
// distance sensor: empty near (clear water, see what's under you), medium, then a bright band
// faking sky reflection at grazing angles, and an alpha test discarding mid-brightness pixels
// far away so only sparse highlights survive ("saran wrap"). Here real distance does the job:
// near (<~650) alpha and surface detail ease off so the shallows read clear; mid (600-9000,
// peaking ~1800-4500) a sky/sun reflection boost that only shows at grazing angles and only
// where there is a sun/moon (sun length 0 in the mines, so the pool gets none; the fountain
// does); far (>~2500) the smooth Toksvig sheen is suppressed and the High sparkle glints are
// thresholded, so far water is mostly calm with sparse bright points instead of a broad sheen.
// No hard discard: smoothstep thresholds only, so no alpha-test popping. Foam and wakes are
// applied after/on top and are untouched. tremor_water_bands 0 = pre-band look, 2 = strong.
//
// Player wakes (High, all water): cl_water.qc drops ripple emitters where players move
// through the water (every 18 units travelled, on entry, and slowly while treading water) into
// 24 cvars, tremor_water_rip0..23 = "x y birth" on the tremor_water_time clock (cltime modulo an
// hour), plus tremor_water_ripz0..23 = estimated surface height, which height-gates each ring
// to its own surface. Each expands here into a fading ring that bends the normal and adds a
// little foam on its front, so a swimmer leaves a V-less trail of overlapping rings behind
// them. Below High the code is compiled out and CSQC stops feeding the cvars: zero cost.
// Edge foam/shallows/soft edge (Medium and High): terrain plane (program tremor_water#SHORE) uses the
// baked shore texture; BSP water uses the known rectangular surface cl_water.qc feeds as
// tremor_water_rect* (fountain, mines pool) and distance to its edge. Unknown BSP water
// gets waves/fresnel/glint/rain/wakes but no edge foam (no shore data for it).
// Refraction (High, all water): the engine's $currentrender pass copies the framebuffer once
// before the water draw; above-water pixels sample it at their screen position, bent by the wave
// normal in view space, and composite that scene under the water colour. No extra scene draw.
//
// The wave scroll and the foam lines run off two phase cvars (tremor_water_phase,
// tremor_water_foamphase) that cl_water.qc accumulates every frame, instead of e_time times a
// speed: a speed that changes while running (the waves move faster in rain) makes the whole
// pattern jump, and the jump grows with uptime. The phases advance at the current speed, so a
// speed change only changes how fast they advance, never where they are. The rain ripples are
// the exception: their timing is a pure function of e_time at fixed rates, and the rain only
// scales how strong they are, so they never jump either.
//
// The shore effects read two baked textures (passes 1 and 2 of the shader):
//   s_hmap   textures/tremor_grass_height.png  exact terrain heights (dev/tools/grass/grass_bake.py), for the
//            water depth at each pixel - the same texture the grass uses, so no extra memory
//   s_shore  textures/tremor_water_shore.png   distance to the shore (dev/tools/water/water_bake.py), blended here
// Both are loaded $nearest and read texel by texel, so they look the same whatever gl_texturemode is.
// The foam's breakup noise is computed (water_noise), not read from a texture, for the same reason.
// Rebuild both after editing the terrain.

#include "sys/defs.h"
#include "sys/fog.h"

uniform vec3 cvar_tremor_water_light;	// overall brightness/colour of the water (time of day)
uniform vec3 cvar_tremor_water_sky;		// colour reflected straight up
uniform vec3 cvar_tremor_water_sun;		// direction to the sun or moon, length = highlight strength
uniform float cvar_tremor_water_rough;	// 0 calm .. 1 storm (rain)
uniform float cvar_tremor_water_wave;	// 0 .. 1 wave energy from wind / rain / storm (cl_water.qc)
uniform float cvar_tremor_water_refl;	// 0 .. 1 skybox reflection weight (cl_water.qc; 0 until usable)
uniform float cvar_tremor_sky_blend;	// 0 .. 1 day/night cubemap cross-fade (cl_daynight.qc; shared with the skybox)
uniform float cvar_tremor_water_alpha;	// opacity when looking straight down
uniform float cvar_tremor_water_sparkle;	// distant sun/moon glints, High only: 0 off, 1 default, 2 strong
uniform float cvar_tremor_water_bands;	// Sunshine distance bands, all detail: 0 off, 1 default, 2 strong
uniform float cvar_tremor_water_phase;	// wave scroll phase, seconds, accumulated by cl_water.qc
uniform float cvar_tremor_water_foamphase;	// foam-line phase, seconds, accumulated by cl_water.qc
uniform float cvar_tremor_water_time;	// wake clock, cltime modulo an hour (cl_water.qc)
uniform vec3 cvar_tremor_water_wavecenter;	// xy centre of the local wave mask, the player (cl_water.qc)
uniform vec3 cvar_tremor_water_rip0;
uniform vec3 cvar_tremor_water_rip1;
uniform vec3 cvar_tremor_water_rip2;
uniform vec3 cvar_tremor_water_rip3;
uniform vec3 cvar_tremor_water_rip4;
uniform vec3 cvar_tremor_water_rip5;
uniform vec3 cvar_tremor_water_rip6;
uniform vec3 cvar_tremor_water_rip7;
uniform vec3 cvar_tremor_water_rip8;
uniform vec3 cvar_tremor_water_rip9;
uniform vec3 cvar_tremor_water_rip10;
uniform vec3 cvar_tremor_water_rip11;
uniform vec3 cvar_tremor_water_rip12;
uniform vec3 cvar_tremor_water_rip13;
uniform vec3 cvar_tremor_water_rip14;
uniform vec3 cvar_tremor_water_rip15;
uniform vec3 cvar_tremor_water_rip16;
uniform vec3 cvar_tremor_water_rip17;
uniform vec3 cvar_tremor_water_rip18;
uniform vec3 cvar_tremor_water_rip19;
uniform vec3 cvar_tremor_water_rip20;
uniform vec3 cvar_tremor_water_rip21;
uniform vec3 cvar_tremor_water_rip22;
uniform vec3 cvar_tremor_water_rip23;
uniform float cvar_tremor_water_ripz0;
uniform float cvar_tremor_water_ripz1;
uniform float cvar_tremor_water_ripz2;
uniform float cvar_tremor_water_ripz3;
uniform float cvar_tremor_water_ripz4;
uniform float cvar_tremor_water_ripz5;
uniform float cvar_tremor_water_ripz6;
uniform float cvar_tremor_water_ripz7;
uniform float cvar_tremor_water_ripz8;
uniform float cvar_tremor_water_ripz9;
uniform float cvar_tremor_water_ripz10;
uniform float cvar_tremor_water_ripz11;
uniform float cvar_tremor_water_ripz12;
uniform float cvar_tremor_water_ripz13;
uniform float cvar_tremor_water_ripz14;
uniform float cvar_tremor_water_ripz15;
uniform float cvar_tremor_water_ripz16;
uniform float cvar_tremor_water_ripz17;
uniform float cvar_tremor_water_ripz18;
uniform float cvar_tremor_water_ripz19;
uniform float cvar_tremor_water_ripz20;
uniform float cvar_tremor_water_ripz21;
uniform float cvar_tremor_water_ripz22;
uniform float cvar_tremor_water_ripz23;
uniform vec3 cvar_tremor_water_rect;		// BSP water rect minx miny maxy (cl_water.qc)
uniform vec3 cvar_tremor_water_rectedge;	// maxx surface z

varying vec3 wpos;	// world-space position
varying vec2 tc;
#ifdef REFRACT
varying vec4 refr_clip;	// clip-space position for the refracted screen sample
#endif

#ifdef WAVE
// ---- local geometric wave patch (High only, tremor_water_wave) --------------------------------
// cl_water.qc draws this material over a world-aligned grid covering at least a 1024-unit radius
// around the player, 32-unit cells displaced here in the vertex shader. The swells are evaluated
// in world space (so they stay fixed to the water as the player moves); only the radial mask
// follows the player and fades both displacement and analytic normal to zero by 1024 units.
// Displacement also fades out in shallows using the terrain height texture, so crests don't lift
// the plane through the shoreline. Temporal rates are integer cycles per 1000 accumulated phase
// units (cl_water.qc wraps the phase at 1000), so speed changes and the phase wrap never make
// the waves jump. Keep these in sync with cl_water.qc.
#define WATER_WAVE_RADIUS 1024.0
#define WATER_WAVE_FADE_START 840.0
#define WATER_PLANE_Z 4.0
#define WATER_WAVE_SHORE_LO 1.0
#define WATER_WAVE_SHORE_HI 16.0
#define WATER_WAVE_NORMAL 2.8
#define WATER_WAVE_SUM 10.6

float water_wave_amp()
{
	// 0 = light calm breeze, 1 = storm: winds, rain and thunderstorms raise this (cl_water.qc)
	return mix(0.75, 1.55, clamp(cvar_tremor_water_wave, 0.0, 1.0));
}

vec3 water_wave(vec2 p)
{
	vec2 d = p - cvar_tremor_water_wavecenter.xy;
	float r = length(d);
	float mask = 1.0 - smoothstep(WATER_WAVE_FADE_START, WATER_WAVE_RADIUS, r);
	if (mask <= 0.0)
		return vec3(0.0);
	mask *= mask;

	float amp = water_wave_amp();
	float ph = cvar_tremor_water_phase;
	vec3 acc = vec3(0.0);

	// Four swells of different length/direction: height plus analytic gradient (dh/dx, dh/dy).
	// The shorter waves are sized to read as visible crests on the 32-unit patch mesh.
	const vec2 dir0 = vec2(0.943858, 0.330350);
	float k0 = 6.2831853 / 420.0;
	float a0 = dot(dir0, p) * k0 + ph * (6.2831853 * 52.0 / 1000.0) + 0.7;
	acc.x += 5.4 * sin(a0);
	acc.yz += dir0 * (5.4 * k0 * cos(a0));

	const vec2 dir1 = vec2(-0.481919, 0.876216);
	float k1 = 6.2831853 / 260.0;
	float a1 = dot(dir1, p) * k1 + ph * (6.2831853 * -74.0 / 1000.0) + 2.1;
	acc.x += 2.9 * sin(a1);
	acc.yz += dir1 * (2.9 * k1 * cos(a1));

	const vec2 dir2 = vec2(0.707107, -0.707107);
	float k2 = 6.2831853 / 165.0;
	float a2 = dot(dir2, p) * k2 + ph * (6.2831853 * 105.0 / 1000.0) + 4.3;
	acc.x += 1.4 * sin(a2);
	acc.yz += dir2 * (1.4 * k2 * cos(a2));

	const vec2 dir3 = vec2(0.351123, -0.936329);
	float k3 = 6.2831853 / 125.0;
	float a3 = dot(dir3, p) * k3 + ph * (6.2831853 * -128.0 / 1000.0) + 1.4;
	acc.x += 0.9 * sin(a3);
	acc.yz += dir3 * (0.9 * k3 * cos(a3));

	return acc * (amp * mask);
}

#ifdef VERTEX_SHADER
#ifdef FIELD	// the battlefields of the War Games (dev/tools/terrain/wargames.py)
	#define HMAP_ORIGIN vec2(-16384.0, -57344.0)
	#define HMAP_SIZE vec2(512.0, 256.0)
#else
	#define HMAP_ORIGIN vec2(-32768.0)
	#define HMAP_SIZE vec2(1536.0, 1024.0)
#endif
#if __VERSION__ >= 130
#define WATER_VTEX texture
#else
#define WATER_VTEX texture2D
#endif
// Terrain height at a vertex for shore damping (same layout/triangulation as HQ_SHORE's
// water_ground in the fragment shader). s_hmap is $nearest, so a plain sample is exact.
vec2 water_vfetch(vec2 cell)
{
	vec3 t = floor(WATER_VTEX(s_hmap, (cell + 0.5) / HMAP_SIZE).rgb * 255.0 + 0.5);
	return vec2((t.r * 256.0 + t.g) * 0.125 - 2048.0, t.b);
}
float water_vground(vec2 w)
{
	vec2 g = (w - HMAP_ORIGIN) / 64.0;
	vec2 i = floor(g);
	vec2 f = g - i;
	vec2 a = water_vfetch(i);
	if (a.y >= 96.0)
		return -2048.0;
	float h00 = a.x;
	float h10 = water_vfetch(i + vec2(1.0, 0.0)).x;
	float h01 = water_vfetch(i + vec2(0.0, 1.0)).x;
	float h11 = water_vfetch(i + vec2(1.0, 1.0)).x;
	float h;
	if (a.y >= 32.0)
	{
		if (f.x >= f.y)
			h = h00 + f.x * (h10 - h00) + f.y * (h11 - h10);
		else
			h = h00 + f.y * (h01 - h00) + f.x * (h11 - h01);
	}
	else
	{
		if (f.x + f.y <= 1.0)
			h = h00 + f.x * (h10 - h00) + f.y * (h01 - h00);
		else
			h = h11 + (1.0 - f.x) * (h01 - h11) + (1.0 - f.y) * (h10 - h11);
	}
	return h;
}
#endif
#endif

#ifdef REFLECT
#ifdef FRAGMENT_SHADER
// Same rotation the defaultskybox shader applies to the skybox directions (r_bishaders.h): the
// reflection vector has to go through it too or the reflected clouds/stars stay still while the
// skybox turns. axis.xyz = spin axis, axis.w = degrees per second when autorotate is on.
mat3 water_skyrot(vec4 axis)
{
	if (bool(r_glsl_skybox_autorotate))
		axis.w *= e_time;
	axis.w *= (3.14159265 / 180.0);
	axis.xyz = normalize(axis.xyz);
	float s = sin(axis.w);
	float c = cos(axis.w);
	float oc = 1.0 - c;
	return mat3(oc * axis.x * axis.x + c, oc * axis.x * axis.y - axis.z * s, oc * axis.z * axis.x + axis.y * s,
		oc * axis.x * axis.y + axis.z * s, oc * axis.y * axis.y + c, oc * axis.y * axis.z - axis.x * s,
		oc * axis.z * axis.x - axis.y * s, oc * axis.y * axis.z + axis.x * s, oc * axis.z * axis.z + c);
}
#endif
#endif

#ifdef VERTEX_SHADER
void main ()
{
	// terrain water is in world space already; set_prop BSP water is moved by its entity
	wpos = (m_model * vec4(v_position.xyz, 1.0)).xyz;
	tc = v_texcoord.st;
#ifdef WAVE
	float wavez = water_wave(wpos.xy).x;
	float vdepth = WATER_PLANE_Z - water_vground(wpos.xy);
	wavez *= smoothstep(WATER_WAVE_SHORE_LO, WATER_WAVE_SHORE_HI, vdepth);
	// Keep the displacement within the water depth so big storm swells don't push the
	// troughs under the terrain in shallows.
	float wcap = max(0.0, (vdepth - 1.0) * 0.8);
	wavez = clamp(wavez, -wcap, wcap);
	wpos.z += wavez;
	// the wave material is only used on the world-space terrain plane (identity model)
	vec3 localpos = v_position.xyz + vec3(0.0, 0.0, wavez);
	vec4 pos = m_modelviewprojection * vec4(localpos, 1.0);
#else
	vec4 pos = ftetransform();
#endif
#ifdef REFRACT
	refr_clip = pos;
#endif
	gl_Position = pos;
}
#endif

#ifdef FRAGMENT_SHADER

#if tremor_water_detail > 0
#define HQ_SHORE_FX
#if defined(SHORE)
#define HQ_SHORE
#endif
#endif
#if tremor_water_detail > 1
#define HQ_WAKE
#endif

#ifdef HQ_SHORE_FX
// Small hash, shared by the foam noise below and the rain ripples in main(): a pure function
// of its input, so a pattern built from it never jumps when the weather changes.
float water_hash(vec2 q)
{
	vec3 p3 = fract(vec3(q.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
#endif

#ifdef HQ_WAKE
// ---- rain ripples (High only, see main): one drop per grid cell per cycle, an expanding ring ----
// A ring from a drop in a neighbouring cell can reach this fragment, so main() calls the cell
// below for its own cell and the eight around it (unrolled: this shader uses no for loops).
// Cell 16 units, ring up to 14, life 1.5 s: a drop two cells away is at least 16 units off,
// and a ring reaches 14 plus a ~2 unit band, so the 3x3 neighbourhood is enough (only the
// ring's invisible tail could cross). Density checked by simulation: about 0.9 rings visible
// per point at any moment, so the surface reads as rippled without turning into a solid mess.
#define RIPPLE_CELL 16.0
#define RIPPLE_LIFE 1.5
#define RIPPLE_MAXR 14.0

// One grid cell's raindrop ring. p: fragment world xy. c: cell coords. t: seconds.
// Returns the ring's slope contribution (radial, 0 when no ring from this cell reaches p).
vec2 water_ripple_cell(vec2 p, vec2 c, float t)
{
	// each cell drops at its own phase, so the rings aren't in lockstep
	float off = water_hash(c * 0.371);
	float ct = t / RIPPLE_LIFE + off;
	float age = fract(ct); // 0..1 through this drop's life
	// the drop lands somewhere new in the cell each cycle
	float cyc = floor(ct);
	vec2 d = (c + vec2(water_hash(c + cyc * 0.131), water_hash(c + cyc * 0.297))) * RIPPLE_CELL;
	vec2 dv = p - d;
	float dist = length(dv);
	float r = age * RIPPLE_MAXR;
	float dd = dist - r;
	// a couple of oscillations around the expanding front, fading with age (to nothing by the
	// end of the drop's life, so the next cycle's drop landing elsewhere never pops in)
	float prof = sin(dd * 2.0) * exp(-dd * dd * 0.15) * (1.0 - age);
	if (dist < 0.001)
		return vec2(0.0);
	return dv / dist * prof;
}
#endif

#ifdef HQ_SHORE
// ---- height texture layout, must match dev/tools/grass/grass_bake.py (and glsl/tremor_grass.glsl) ----
#ifdef FIELD	// the battlefields of the War Games (dev/tools/terrain/wargames.py)
	#define HMAP_ORIGIN vec2(-16384.0, -57344.0)
	#define HMAP_SIZE vec2(512.0, 256.0)
#else
	#define HMAP_ORIGIN vec2(-32768.0)
	#define HMAP_SIZE vec2(1536.0, 1024.0)
#endif
#define HMAP_STEP 64.0
#define HEIGHT_BASE -2048.0
// ---- shore texture layout, must match dev/tools/water/water_bake.py ----
#define SHORE_ORIGIN vec2(-32768.0, -28672.0)
#define SHORE_SIZE vec2(3072.0, 1920.0)
#define SHORE_STEP 32.0

// the height texture is loaded $nearest and has to be read at full resolution (exact texel values)
#if __VERSION__ >= 130
	#define WATER_TEXLOD0(s, uv) textureLod(s, uv, 0.0)
#else
	#define WATER_TEXLOD0(s, uv) texture2D(s, uv, -16.0)
#endif

#endif
#ifdef HQ_SHORE_FX
// Smooth value noise for the foam. Computed, not read from a texture, so it stays smooth whatever
// gl_texturemode is (with Texture Filtering off, textures are read in hard-edged texels).
// (water_hash lives above, shared with the rain ripples.)
float water_noise(vec2 q)
{
	vec2 i = floor(q);
	vec2 f = q - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(water_hash(i), water_hash(i + vec2(1.0, 0.0)), f.x),
		mix(water_hash(i + vec2(0.0, 1.0)), water_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

#endif
#ifdef HQ_SHORE
// height of the terrain vertex at grid cell 'cell' (integer), and the flags of the quad it starts
vec2 water_hfetch(vec2 cell)
{
	vec3 t = floor(WATER_TEXLOD0(s_hmap, (cell + 0.5) / HMAP_SIZE).rgb * 255.0 + 0.5);
	return vec2((t.r * 256.0 + t.g) * 0.125 + HEIGHT_BASE, t.b);
}

// distance to the shore at world x/y (+ in the water, - on land), in units.
// Read as 4 exact texels and blended here: the texture stores 2 units per step, and the GPU's own filtering
// of 8-bit textures can round to those steps (stair-stepped foam), or be nearest with Texture Filtering off.
float water_shoredist(vec2 w)
{
	vec2 g = (w - SHORE_ORIGIN) / SHORE_STEP;
	vec2 i = floor(g);
	vec2 f = g - i;
	float a = WATER_TEXLOD0(s_shore, (i + 0.5) / SHORE_SIZE).r;
	float b = WATER_TEXLOD0(s_shore, (i + vec2(1.5, 0.5)) / SHORE_SIZE).r;
	float c = WATER_TEXLOD0(s_shore, (i + vec2(0.5, 1.5)) / SHORE_SIZE).r;
	float d = WATER_TEXLOD0(s_shore, (i + 1.5) / SHORE_SIZE).r;
	float v = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
	return (v * 255.0 - 32.0) * 2.0;
}

// terrain height at world x/y, split into triangles the same way as the engine's terrain mesh
// (a copy of grass_ground in tremor_grass.glsl). Holes count as very deep, so they get no shore effects.
float water_ground(vec2 w)
{
	vec2 g = (w - HMAP_ORIGIN) / HMAP_STEP;
	vec2 i = floor(g);
	vec2 f = g - i;
	vec2 a = water_hfetch(i);
	if (a.y >= 96.0)
		return HEIGHT_BASE;	// hole
	float h00 = a.x;
	float h10 = water_hfetch(i + vec2(1.0, 0.0)).x;
	float h01 = water_hfetch(i + vec2(0.0, 1.0)).x;
	float h11 = water_hfetch(i + vec2(1.0, 1.0)).x;
	float h;
	if (a.y >= 32.0)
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
#endif

#ifdef HQ_WAKE
// ---- player wake ripples (High, all water): see the header note ----
// One emitter: rip.xy = where the player disturbed the surface, rip.z = birth on the
// tremor_water_time clock, ripz = estimated surface height there. Returns
// vec3(slope.xy, foam): an expanding ring, ~52 units/s, 1.8 s life, a couple of
// oscillations around the front like the rain rings but bigger. Height-gated so a
// wake in the fountain/pool/terrain lake only shows on that surface, not on water
// above or below it (or the vertical side faces of a BSP water brush).
vec3 water_wake(vec2 p, float fragz, vec3 rip, float ripz, float now)
{
	float hgate = 1.0 - smoothstep(20.0, 48.0, abs(fragz - ripz));
	if (hgate <= 0.0)
		return vec3(0.0);
	float age = now - rip.z;
	if (age < 0.0)
		age += 3600.0;	// the clock wraps hourly
	if (age > 1.8)
		return vec3(0.0);
	vec2 dv = p - rip.xy;
	float r = 6.0 + age * 52.0;
	float reach = r + 36.0;
	float d2 = dot(dv, dv);
	if (d2 > reach * reach)
		return vec3(0.0);
	float dist = sqrt(d2);
	float dd = dist - r;
	float fade = 1.0 - age / 1.8;
	fade *= fade * smoothstep(0.0, 0.08, age);	// no pop as the ring is born
	float prof = sin(dd * 0.45) * exp(-dd * dd * 0.004) * fade;
	float foam = exp(-dd * dd * 0.010) * fade;
	if (dist < 0.001)
		return vec3(0.0, 0.0, foam * hgate);
	return vec3(dv / dist * prof * 1.4, foam) * hgate;
}
#endif

void main ()
{
	vec3 eye = v_eyepos - wpos;
	float dist = length(eye);
	vec3 V = eye / max(dist, 0.001);
	bool below = V.z < 0.0;	// camera is under the surface, looking up

	// Scroll offsets are wrapped with fract() so precision doesn't degrade after hours of uptime.
	// The scroll runs off cvar_tremor_water_phase, accumulated by cl_water.qc at the current speed
	// (faster in rain), NOT e_time times that speed: changing a time multiplier while running makes
	// the whole pattern jump, and the jump grows with uptime. e_time is only used below at fixed
	// rates, where it can't jump anything.
	float t = e_time;
	float ph = cvar_tremor_water_phase;
	vec2 p = wpos.xy;
	float rough = clamp(cvar_tremor_water_rough, 0.0, 1.0);
	float wave_amt = clamp(cvar_tremor_water_wave, 0.0, 1.0);

	// Fade the waves out with distance: less shimmer and aliasing, and a calmer look far away.
	float nearf = 1.0 - smoothstep(500.0, 4000.0, dist);

	// Distance bands (see header). band_amt scales strength; the 0..1 copies drive blends
	// that must not overshoot at the "strong" setting.
	float band_amt = clamp(cvar_tremor_water_bands, 0.0, 2.0);
	float band01 = min(band_amt, 1.0);
	float band_near = (1.0 - smoothstep(120.0, 650.0, dist)) * band01;	// clear near water
	float band_mid = smoothstep(600.0, 1800.0, dist)
		* (1.0 - smoothstep(4500.0, 9000.0, dist)) * band01;		// reflection band
	float band_far = smoothstep(2500.0, 6000.0, dist)
		* (1.0 - smoothstep(12000.0, 20000.0, dist)) * band01;		// saran-wrap far water

	vec2 uv1 = p * (1.0 / 420.0) + fract(ph * vec2(0.011, 0.007));
	vec3 n1 = texture2D(s_normalmap, uv1).xyz * 2.0 - 1.0;
#if tremor_water_detail > 0
	// second layer: smaller, rotated, moving the other way, so the tiling never lines up
	vec2 uv2 = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) * (1.0 / 190.0) + fract(ph * vec2(-0.016, 0.021));
	vec3 n2 = texture2D(s_normalmap, uv2).xyz * 2.0 - 1.0;
	vec2 slope = n1.xy / max(n1.z, 0.2) + n2.xy / max(n2.z, 0.2) * 0.7;
	float nlen = min(length(n1), length(n2));
#ifdef REFRACT
	vec2 refr_slope = n1.xy / max(n1.z, 0.2) + n2.xy / max(n2.z, 0.2) * 0.3;	// what the refraction follows, see there
#endif
#else
	vec2 slope = n1.xy / max(n1.z, 0.2) * 1.3;
	float nlen = length(n1);
#endif
#if tremor_water_detail > 1
	// High: a third, fine layer of ripples close to the camera (rotated the other way, faster)
	vec2 uv3 = vec2(p.x * 0.6 + p.y * 0.8, p.y * 0.6 - p.x * 0.8) * (1.0 / 72.0) + fract(ph * vec2(0.027, -0.019));
	vec3 n3 = texture2D(s_normalmap, uv3).xyz * 2.0 - 1.0;
	float near3 = 1.0 - smoothstep(200.0, 1400.0, dist);
	slope += n3.xy / max(n3.z, 0.2) * (0.45 * near3);
	nlen = min(nlen, mix(1.0, length(n3), near3));

	// High: rain ripples. Expanding rings where drops hit, one per grid cell, fading in with the
	// rain (rough) and out with distance (same range as the fine layer above). The timing is a pure
	// function of e_time at fixed rates, so the rain starting or stopping never jumps the pattern —
	// rough only scales how strong the rings are. The block is skipped entirely when it's dry.
	if (rough > 0.01 && near3 > 0.01)
	{
		vec2 cell = floor(p / RIPPLE_CELL);
		vec2 rip = vec2(0.0);
		rip += water_ripple_cell(p, cell + vec2(-1.0, -1.0), t);
		rip += water_ripple_cell(p, cell + vec2( 0.0, -1.0), t);
		rip += water_ripple_cell(p, cell + vec2( 1.0, -1.0), t);
		rip += water_ripple_cell(p, cell + vec2(-1.0,  0.0), t);
		rip += water_ripple_cell(p, cell + vec2( 0.0,  0.0), t);
		rip += water_ripple_cell(p, cell + vec2( 1.0,  0.0), t);
		rip += water_ripple_cell(p, cell + vec2(-1.0,  1.0), t);
		rip += water_ripple_cell(p, cell + vec2( 0.0,  1.0), t);
		rip += water_ripple_cell(p, cell + vec2( 1.0,  1.0), t);
		slope += rip * (rough * near3 * 0.6);
	}
#endif
#ifdef HQ_SHORE_FX
	float wake_foam = 0.0;
#ifdef HQ_WAKE
	// Player wakes (High): 24 emitter rings, only evaluated within 1700 units of the camera (the
	// branch is coherent across the water on screen, and far water is flat anyway). The slope
	// bends the normal like the rain rings; the foam rides the ring fronts (used below).
	if (dist < 1700.0)
	{
		vec3 wake = vec3(0.0);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip0, cvar_tremor_water_ripz0, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip1, cvar_tremor_water_ripz1, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip2, cvar_tremor_water_ripz2, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip3, cvar_tremor_water_ripz3, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip4, cvar_tremor_water_ripz4, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip5, cvar_tremor_water_ripz5, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip6, cvar_tremor_water_ripz6, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip7, cvar_tremor_water_ripz7, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip8, cvar_tremor_water_ripz8, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip9, cvar_tremor_water_ripz9, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip10, cvar_tremor_water_ripz10, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip11, cvar_tremor_water_ripz11, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip12, cvar_tremor_water_ripz12, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip13, cvar_tremor_water_ripz13, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip14, cvar_tremor_water_ripz14, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip15, cvar_tremor_water_ripz15, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip16, cvar_tremor_water_ripz16, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip17, cvar_tremor_water_ripz17, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip18, cvar_tremor_water_ripz18, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip19, cvar_tremor_water_ripz19, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip20, cvar_tremor_water_ripz20, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip21, cvar_tremor_water_ripz21, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip22, cvar_tremor_water_ripz22, cvar_tremor_water_time);
		wake += water_wake(p, wpos.z, cvar_tremor_water_rip23, cvar_tremor_water_ripz23, cvar_tremor_water_time);
		float wake_fade = 1.0 - smoothstep(900.0, 1700.0, dist);
		slope += wake.xy * wake_fade;
#ifdef REFRACT
		refr_slope += wake.xy * (wake_fade * 0.15);
#endif
		wake_foam = clamp(wake.z, 0.0, 1.0) * wake_fade;
	}
#endif
#endif
	// Mipmapping averages the normals of a pixel's footprint, so they get shorter where there is more
	// detail than pixels. Toksvig: use that to widen the highlight, so it doesn't sparkle and shimmer.
	nlen = clamp(nlen, 0.05, 1.0);
	float strength = mix(0.12, 0.42, nearf) * (1.0 + rough * 1.2 + wave_amt * 1.0);
	vec2 nslope = slope * strength;
#ifdef REFRACT
	refr_slope *= strength;
#endif
#ifdef WAVE
	// geometric swell: analytic normal of the local wave-height field (the surface z = h(x, y)
	// has normal (-dh/dx, -dh/dy, 1)), with the same radial mask and shore fade as the vertex
	// displacement. Applied on top of the normal-map slope so the swell reads clearly.
	vec2 wgrad = water_wave(p).yz;
#ifdef HQ_SHORE
	float wdepth = WATER_PLANE_Z - water_ground(p);
	wgrad *= smoothstep(WATER_WAVE_SHORE_LO, WATER_WAVE_SHORE_HI, wdepth);
	wgrad *= clamp((wdepth - 1.0) / 8.0, 0.0, 1.0);
#endif
	nslope -= wgrad * WATER_WAVE_NORMAL;
#ifdef REFRACT
	refr_slope -= wgrad * (WATER_WAVE_NORMAL * 0.6);
#endif
#endif
	vec3 N = normalize(vec3(nslope, 1.0));
	if (below)
		N = vec3(N.xy, -N.z);

	float ndv = max(dot(N, V), 0.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// Body colour: the texture's average colour (a high mip, cheap and stable), darkened like deep water.
	vec2 dtc = tc + slope * 0.02;
	vec3 tint = texture2D(s_diffuse, dtc * 0.25, 6.0).rgb;
	vec3 body = tint * 0.55 + vec3(0.01, 0.025, 0.03);
#if tremor_water_detail > 0
	// a faint pass of the actual texture near the camera (caustic-ish shimmer)
	body += texture2D(s_diffuse, dtc).rgb * 0.22 * nearf * (1.0 - fresnel) * (1.0 - 0.45 * band_near);
#endif

	vec3 light = cvar_tremor_water_light;
	body *= light;
	// the Red Mere in the Duskmarch (2026-12-28; the same place as Dusk_Mere in client/cl_dusk.qc): the lake is red and nobody says why
	float mere = p.x > 46000.0 ? 1.0 - smoothstep(0.98, 1.6, length((p - vec2(50500.0, 6500.0)) / vec2(2250.0, 1560.0))) : 0.0;
	body = mix(body, vec3(0.46, 0.014, 0.024) * (0.34 + 0.66 * dot(light, vec3(0.3333))), mere * 0.94);

	// "Reflection": the sky colour overhead, blending to the fog/horizon colour at grazing angles.
	vec3 R = reflect(-V, N);
	vec3 zenith = mix(cvar_tremor_water_sky, dot(cvar_tremor_water_sky, vec3(0.3333)) * vec3(1.35, 0.55, 0.62), mere * 0.7);
#ifdef FOG
	vec3 horizon = mix(zenith * 1.15, w_fogcolour, 0.6);
#else
	vec3 horizon = zenith * 1.15;
#endif
	vec3 sky = mix(horizon, zenith, clamp(abs(R.z) * 1.6, 0.0, 1.0));
	sky = mix(sky, sky * 0.6, rough);	// rain: duller reflections
#ifdef REFLECT
	// Skybox reflection (Medium/High): replace a small part of the fake sky colour with the real
	// cubemap, so the water mirrors the clouds / sun glow / stars that are actually up there.
	// The day cubemap is the engine's default reflectcube (forcedsky skyworld) and env/nightsky is
	// the extra pass below it; tremor_sky_blend (cl_daynight.qc, shared with the skybox) cross-fades
	// them through dawn / dusk. cl_water.qc keeps tremor_water_refl at 0 while the reflection is
	// unavailable, and when it is 0 the samples are skipped altogether. Noticeable but still soft:
	// about half the sky colour at a grazing angle, less in rain, and scaled down when looking
	// steeply down.
	float refl = clamp(cvar_tremor_water_refl, 0.0, 1.0);
	if (refl > 0.001)
	{
		vec3 rc = vec3(R.x, R.y, abs(R.z));	// keep sampling the sky half when seen from below
		if (r_glsl_skybox_orientation.xyz != vec3(0.0))
			rc = rc * water_skyrot(r_glsl_skybox_orientation);
		vec3 skycube = textureCube(s_reflectcube, rc).rgb;
		float blend = clamp(cvar_tremor_sky_blend, 0.0, 1.0);
		if (blend > 0.001)
			skycube = mix(skycube, textureCube(s_nightcube, rc).rgb, blend);
		float refl_amt = refl * mix(0.56, 0.32, rough) * mix(0.72, 1.0, fresnel);
		sky = mix(sky, skycube, refl_amt);
	}
#endif

	vec3 col;
	float alpha;
#ifdef REFRACT
	vec3 refr_scene = vec3(0.0);
#endif
	if (below)
	{	// from underneath: mostly the surface's own colour, a bright window looking up
		col = mix(body * 1.6 + zenith * 0.35, body * 0.7, fresnel);
		alpha = mix(0.55, 0.9, fresnel);
	}
	else
	{
#ifdef HQ_SHORE_FX
		// how far it is to the shore (+ in the water, - under the ground near the waterline), and how deep the
		// water is (the plane is flat, the ground comes from the height texture). The depth is only needed right
		// at the waterline, so open water skips those 4 reads (explicit-LOD reads, fine inside a branch).
#ifdef HQ_SHORE
		float shoredist = water_shoredist(p);
		float depth = 1000.0;
		if (shoredist < 64.0)
			depth = wpos.z - water_ground(p);
#else
		// BSP water: no baked shore texture (that is Elderfen terrain only, and would be
		// wrong in the mines / at the town fountain). cl_water.qc instead gives the known
		// rectangular surface (fountain, mines pool) as a rect + height; distance to its
		// edge plays the shoredist role for foam/shallows/soft edge. Unknown BSP water
		// (rect unset, or a different height) gets none of those, wakes/rain/waves only.
		float shoredist = 1000.0;
		float depth = 1000.0;
		if (cvar_tremor_water_rectedge.x > cvar_tremor_water_rect.x &&
		    abs(wpos.z - cvar_tremor_water_rectedge.y) < 20.0)
		{
			shoredist = min(min(p.x - cvar_tremor_water_rect.x, cvar_tremor_water_rectedge.x - p.x),
			                min(p.y - cvar_tremor_water_rect.y, cvar_tremor_water_rect.z - p.y));
			depth = shoredist;
		}
#endif

		// shallows: lighter and clearer close to the shore
		float shallow = 1.0 - smoothstep(0.0, 160.0, shoredist);
		body = mix(body, body * 1.45 + vec3(0.025, 0.04, 0.03) * light, shallow * 0.75);
#endif
		col = mix(body, sky, fresnel);
		alpha = mix(cvar_tremor_water_alpha, 1.0, fresnel);
		// Bands: near water clearer (looking down through it; grazing fresnel still wins),
		// then the mid reflection band at grazing angles. Gated on sun/moon length so
		// sunless interiors (mines pool) get no sky band; rain dulls it like the sky mix.
		alpha *= 1.0 - 0.22 * band_amt * band_near * (1.0 - fresnel);
		float band_sun = smoothstep(0.02, 0.25, length(cvar_tremor_water_sun));
		float band_graze = pow(1.0 - ndv, 3.0);
		float band_boost = band_mid * band_graze * band_sun * (1.0 - rough * 0.6);
		col = mix(col, sky * 1.18 + light * 0.08, band_boost * 0.35 * band_amt);
		alpha = mix(alpha, 1.0, band_boost * 0.25 * band_amt);
#ifdef HQ_SHORE_FX
		alpha *= 1.0 - 0.4 * shallow * (1.0 - fresnel);
#endif

		// sun / moon highlight
		float sunlen = length(cvar_tremor_water_sun);
		if (sunlen > 0.001)
		{
			vec3 L = cvar_tremor_water_sun / sunlen;
			vec3 H = normalize(L + V);
			float shine = mix(600.0, 90.0, rough) * mix(0.25, 1.0, nearf);
			float ft = nlen / (nlen + shine * (1.0 - nlen));	// Toksvig factor
			float spec = pow(max(dot(N, H), 0.0), shine * ft) * ft * sunlen * mix(4.0, 1.0, rough);
			// Far band: drop the broad mid-brightness sheen (Sunshine's alpha test, softened
			// to a scale) so only the thresholded sparkle points below survive far away.
			spec *= 1.0 - 0.4 * band_amt * band_far;
			spec = min(spec, 2.0);
#if tremor_water_detail > 1
			// Distant sparkle (see header): fine normals, negative mip bias, tight power.
			// Simulated against water_norm.png: ~1-3.5% of pixels glint above 0.1 depending
			// on sun height, mean contribution ~0.01 - sparse twinkle, not noise. Scroll
			// rates are whole cycles at the phase wrap (1000 * rate is an integer).
			float sparkle_amt = clamp(cvar_tremor_water_sparkle, 0.0, 3.0);
			if (sparkle_amt > 0.001)
			{
				float band = smoothstep(700.0, 1800.0, dist) * (1.0 - smoothstep(9000.0, 16000.0, dist));
				if (band > 0.001)
				{
					vec2 uvsp = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6) * (1.0 / 36.0)
						+ fract(ph * vec2(0.043, -0.031));
					vec3 nsp = texture2D(s_normalmap, uvsp, -3.0).xyz * 2.0 - 1.0;
					vec3 Nsp = normalize(vec3(nsp.xy / max(nsp.z, 0.2) * 0.8, 1.0));
					float glint = pow(max(dot(Nsp, H), 0.0), 600.0);
					// Far band threshold: mid glints are eased out, only bright facets
					// remain, slightly boosted - sparse points, not a sheen. Smoothstep,
					// not a discard, so nothing pops as facets scroll through the gate.
					glint = mix(glint, smoothstep(0.25, 0.9, glint) * 1.4, band_far);
					spec += glint * band * sparkle_amt * sunlen
						* mix(0.35, 1.0, fresnel) * (1.0 - rough * 0.7) * 1.2;
					spec = min(spec, 2.5);
				}
			}
#endif
			col += spec * light;
			alpha = min(1.0, alpha + spec);
			if (mere > 0.01)
			{	// the moon's road across the Red Mere: a broad band of broken light towards the moon behind the castle
				vec2 la = normalize(L.xy + vec2(0.0001));
				vec2 va = normalize(vec2(0.0001) - V.xy);
				float across = va.x * la.y - va.y * la.x + dot(N.xy, vec2(-la.y, la.x)) * 0.35;
				float road = max(dot(va, la), 0.0) * exp(-across * across * 85.0) * smoothstep(60.0, 700.0, dist);
				float rip = clamp(0.30 + dot(N.xy, la) * 5.0, 0.0, 1.0);
				col += vec3(0.95, 0.66, 0.66) * (road * rip * rip * mere * sunlen * 1.7);
			}
		}

#ifdef HQ_SHORE_FX
		// Foam. Breakup noise at two scales, drifting slowly (0..1, about 0.5 +- 0.15).
		// (no fract() on the drift: a wrap would make the foam jump; the values stay small enough for hours)
		float fn = water_noise(p * (1.0 / 41.0) + t * vec2(0.25, -0.18));
		float fn2 = water_noise(p * (1.0 / 15.0) - t * vec2(0.21, 0.33));
		float noise = fn * 0.65 + fn2 * 0.35;
		float wobble = (noise - 0.5) * 2.0;		// about -0.5 .. 0.5

		// a band of foam along the waterline, ragged and breathing a little
		float surge = 0.5 + 0.5 * sin(t * 0.9 + p.x * 0.004 + p.y * 0.003);
		float band = 1.0 - smoothstep(4.0, 20.0 + 10.0 * surge + 5.0 * rough, shoredist + wobble * 16.0);
		band *= smoothstep(0.28, 0.50, noise + 0.3 * band);

		// lines of foam rolling in to the beach: phase grows with distance from the shore, so as time
		// goes on each line moves shorewards; a sharp front on the shore side, fading out behind it.
		// The phase is cvar_tremor_water_foamphase, accumulated by cl_water.qc: the old t * (0.28 +
		// 0.14 * rough) jumped the lines every time the rain changed, the same warping as the waves.
		float fph = fract(shoredist * (1.0 / 30.0) + cvar_tremor_water_foamphase + wobble * 0.3);
		float lines = smoothstep(0.0, 0.04, fph) * (1.0 - smoothstep(0.04, 0.45, fph));
		lines *= smoothstep(4.0, 14.0, shoredist) * (1.0 - smoothstep(40.0, 110.0, shoredist));	// only close in
		lines *= smoothstep(0.36, 0.58, noise);				// broken up, not complete rings
		lines *= 0.85 * (1.0 - smoothstep(1500.0, 3000.0, dist));	// thinner than a pixel further out

		float foam = max(band, lines) * mix(0.55, 1.0, nearf);
		foam = max(foam, wake_foam * 0.55);	// wake ring fronts foam a little
#ifdef WAVE
		// Wind-blown crests: broken foam on the highest swell peaks once wind/rain/storm
		// build up, so rough weather reads as whitecaps as well as taller, faster swells.
		float wnorm = water_wave(p).x / (WATER_WAVE_SUM * water_wave_amp());
		float crest = smoothstep(0.35, 0.85, wnorm) * smoothstep(0.32, 0.80, wave_amt);
		crest *= smoothstep(0.40, 0.72, noise) * 0.8;
		foam = max(foam, crest);
#endif
		foam = clamp(foam * (1.0 + 0.3 * rough), 0.0, 1.0);

		// soft edge where the water meets the ground, instead of a hard line (the foam runs closer in)
		alpha *= smoothstep(0.0, 1.5, depth);
		vec3 foamcol = vec3(0.90, 0.94, 0.96) * light + zenith * 0.08;
		col = mix(col, foamcol, foam);
		alpha = max(alpha, foam * 0.92 * smoothstep(0.0, 0.4, depth));
#endif
#ifdef REFRACT
		// Screen-space refraction (High, above water only): sample the scene behind the water at a
		// screen position bent by the wave normal, and let the water colour/foam composite over it
		// below. The sample is taken from the $currentrender copy the shader binds before the draw.
		// One texel of bend per ~view distance, projected through the actual view/projection, so
		// it stays subtle far away and stronger close in without a separate distance fade.
		vec2 screen = refr_clip.xy / max(refr_clip.w, 0.001) * 0.5 + 0.5;
		// The bend follows the broad waves only (refr_slope, 2026-12-26). It used the full normal before, with the
		// fine layer, the rain rings and the wake rings in it. Those are strongest right round a swimmer, so the body
		// under the water broke up into noise. It also bent as much in ankle deep water as over the deep, and pulled
		// the part of the body above the water into the part below: now it grows with the depth, and close to the
		// player (tremor_water_wavecenter) it is mostly calm.
		vec2 rn = refr_slope / sqrt(1.0 + dot(refr_slope, refr_slope));
		float calm = mix(0.30, 1.0, smoothstep(28.0, 180.0, length(p - cvar_tremor_water_wavecenter.xy)));
#ifdef HQ_SHORE_FX
		calm *= clamp(depth / 44.0, 0.10, 1.0);
#endif
		vec3 nview = (m_view * vec4(rn, 0.0, 0.0)).xyz;
		vec2 proj = vec2(m_projection[0][0], m_projection[1][1]);
		vec2 off = nview.xy * proj * (28.0 / max(refr_clip.w, 1.0));
		off = clamp(off, vec2(-0.05), vec2(0.05)) * calm;
		vec2 ruv = clamp(screen + off * 0.5, vec2(0.002), vec2(0.998));
		// FTE's e_rendertexturescale uniform reads back as (0,0) here (so ruv * scale collapses to one
		// texel: flat water, no refraction). The $currentrender copy is at full framebuffer size when
		// NPOT textures are supported, so the scale is 1; keep it only if the engine gives a sane value.
		vec2 rscale = e_rendertexturescale.xy;
		if (rscale.x <= 0.0 || rscale.y <= 0.0)
			rscale = vec2(1.0);
		refr_scene = texture2D(s_scene, ruv * rscale).rgb;
#endif
	}

#ifdef REFRACT
	if (!below)
	{	// The sampled scene already includes its own colour/fog and entity colours. Fog only the
		// water layer (same factors as the normal fog4blend + blendfunc blend path), then composite
		// it over the refracted scene and replace the framebuffer (alpha 1, no further fog pass).
#ifdef FOG
		vec4 fogged = fog4blend(vec4(col, alpha) * e_colourident);
		gl_FragColor = vec4(mix(refr_scene, fogged.rgb, fogged.a), 1.0);
#else
		vec3 watercol = col * e_colourident.rgb;
		float wateralpha = clamp(alpha * e_colourident.a, 0.0, 1.0);
		gl_FragColor = vec4(mix(refr_scene, watercol, wateralpha), 1.0);
#endif
	}
	else
	{
		gl_FragColor = vec4(col, alpha) * e_colourident;
#ifdef FOG
		gl_FragColor = fog4blend(gl_FragColor);
#endif
	}
#else
	gl_FragColor = vec4(col, alpha) * e_colourident;
#ifdef FOG
	gl_FragColor = fog4blend(gl_FragColor);
#endif
#endif
}
#endif
