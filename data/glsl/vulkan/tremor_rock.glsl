!!ver 130 150
!!permu FOG
!!permu FAKESHADOWS
!!cvarf r_shadows_active=0
!!permu LIGHTSTYLED
!!permu BUMP
!!samps diffuse
!!samps =TOP toplayer=1
!!samps !RTLIGHT lightmap
!!samps !RTLIGHT =LIGHTSTYLED lightmap1 lightmap2 lightmap3
!!samps =RTLIGHT =BUMP normalmap
!!samps =PCF shadowmap
!!samps =FAKESHADOWS shadowmap
!!samps =CUBE projectionmap
#include "sys/defs.h"
// Tremor RPG: natural rock, snow, sod and leaf masses that are part of a .bsp (2026-12-27), see scripts/tremor_rock.shader.
//
// The picture isn't taken from the brush faces' own texture coordinates: it is projected from three sides at once and blended by the
// surface's smooth normal. So it runs on over every edge, however the rock is built. With #TOP a second layer (grass, moss, snow, sand)
// lies on whatever faces up, with a soft ragged edge instead of ending where a face ends.
// The smooth normals come from the FACENORMALS lump (light -wrnormals, _phong on the brushes, dev/tools/maps/bl.py).
//
//   RSCALE    world units per repeat (default 256)
//   TOP       second texture stage lies on top; TOPAT = how flat it has to be there (1 = level, 0 = upright), TOPSOFT = width of the edge,
//             TOPSCALE its units per repeat
//   RTLIGHT   pass for one dynamic light (+PCF / SPOT / CUBE / ORTHO)
//   MAPUV     the first layer does use the map's texture coordinates (bark, which has a direction); only the top layer is projected
//   LEAFY     lights wrap round softly, like the leaves in tremor_plant_rtlight.glsl

#ifndef RSCALE
#define RSCALE 256.0
#endif
#ifndef TOPAT
#define TOPAT 0.62
#endif
#ifndef TOPSOFT
#define TOPSOFT 0.16
#endif
#ifndef TOPSCALE
#define TOPSCALE 192.0
#endif

varying vec3 rpos;		// position in the map's own space: every copy of a prop looks the same, and nothing swims
varying vec3 rnrm;
#ifdef MAPUV
	varying vec2 tc;
	#ifdef RTLIGHT
		varying vec3 rsv, rtv;
	#endif
#endif
#ifdef RTLIGHT
	varying vec3 lightvector;	// world units, not normalised
	#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
		varying vec4 vtexprojcoord;
	#endif
#else
	#ifdef LIGHTSTYLED
		varying vec2 lm0, lm1, lm2, lm3;
	#else
		varying vec2 lm0;
	#endif
#endif

#ifdef FAKESHADOWS
varying vec4 vshadowcoord;
#endif

#ifdef VERTEX_SHADER
void main ()
{
	gl_Position = ftetransform();
	rpos = v_position.xyz;
	rnrm = v_normal;
#ifdef MAPUV
	tc = v_texcoord;
	#ifdef RTLIGHT
		rsv = v_svector;
		rtv = v_tvector;
	#endif
#endif
#ifdef RTLIGHT
	#ifdef ORTHO
		lightvector = -(mat3(m_modelinv) * l_lightdirection);
	#else
		lightvector = (m_modelinv * vec4(l_lightposition, 1.0)).xyz - v_position.xyz;
	#endif
	#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
		vtexprojcoord = (l_cubematrix * m_model * vec4(v_position.xyz, 1.0));
	#endif
#else
	lm0 = v_lmcoord;
	#ifdef LIGHTSTYLED
		lm1 = v_lmcoord2;
		lm2 = v_lmcoord3;
		lm3 = v_lmcoord4;
	#endif
#endif
#ifdef FAKESHADOWS
	vshadowcoord = l_cubematrix * m_model * vec4(v_position.xyz, 1.0);
#endif
}
#endif

#ifdef FRAGMENT_SHADER
#include "sys/fog.h"
#include "sys/pcf.h"

// the three projections: x and y keep the picture upright (strata stay level), z looks down
#define PROJX(p) vec2(p.y, -p.z)
#define PROJY(p) vec2(p.x, -p.z)
#define PROJZ(p) vec2(p.x, -p.y)

vec3 tri_sample(sampler2D s, vec3 p, vec3 w, vec3 dx, vec3 dy)
{
	vec3 c = vec3(0.0);
	if (w.x > 0.0) c += w.x * textureGrad(s, PROJX(p), PROJX(dx), PROJX(dy)).rgb;
	if (w.y > 0.0) c += w.y * textureGrad(s, PROJY(p) + vec2(0.37, 0.0), PROJY(dx), PROJY(dy)).rgb;
	if (w.z > 0.0) c += w.z * textureGrad(s, PROJZ(p), PROJZ(dx), PROJZ(dy)).rgb;
	return c;
}

void main ()
{
	vec3 n = normalize(rnrm);
	vec3 w = pow(abs(n), vec3(6.0));
	w /= (w.x + w.y + w.z);
	w = max(w - 0.02, 0.0);			// a side that hardly counts isn't looked up at all: one or two pictures for most pixels, not three
	w /= (w.x + w.y + w.z);
	vec3 p = rpos / RSCALE;
	vec3 dx = dFdx(p), dy = dFdy(p);
#ifdef MAPUV
	vec2 tcx = dFdx(tc), tcy = dFdy(tc);
#endif

#ifdef RTLIGHT
	// how much of the light gets here; most of the screen that a light might touch lies outside of it, so that comes first
	#ifdef ORTHO
		float s = 1.0;
	#else
		float s = max(1.0 - (dot(lightvector, lightvector)/(l_lightradius*l_lightradius)), 0.0);
	#endif
	#if defined(SPOT)
		if (vtexprojcoord.w < 0.0) discard;
		vec2 spot = ((vtexprojcoord.st)/vtexprojcoord.w);
		s *= max(1.0-(dot(spot,spot)), 0.0);
	#endif
	if (s <= 0.0)
	{
		gl_FragColor = vec4(0.0, 0.0, 0.0, 1.0);
		return;
	}
	#ifdef PCF
		s *= ShadowmapFilter(s_shadowmap, vtexprojcoord);
	#endif
#endif

#ifdef MAPUV
	vec3 col = textureGrad(s_diffuse, tc, tcx, tcy).rgb;
#else
	vec3 col = tri_sample(s_diffuse, p, w, dx, dy);
#endif

	// the same picture, very large: lighter and darker regions, so that the repeat doesn't show on a big rock
#if !defined(RTLIGHT) || defined(TOP)
	float big = dot(tri_sample(s_diffuse, p * 0.137 + 0.21, w, dx * 0.137, dy * 0.137), vec3(0.333));
#endif

#ifdef TOP
	float lum = dot(col, vec3(0.333));
	float cover = smoothstep(TOPAT - TOPSOFT, TOPAT + TOPSOFT, n.z + (big - 0.42) * 0.55 + (0.42 - lum) * 0.55);
	vec3 pt = rpos / TOPSCALE;
	float ptk = RSCALE / TOPSCALE;
	vec3 tcol = (cover > 0.0) ? tri_sample(s_toplayer, pt, w, dx * ptk, dy * ptk) : vec3(0.0);
#endif
#ifdef LEAFY
	// the heart of a clump of leaves: gaps between them, and dark below
	float gaps = dot(tri_sample(s_diffuse, p * 0.43 + 0.37, w, dx * 0.43, dy * 0.43), vec3(0.333));
	col *= (0.62 + 1.60 * gaps) * (0.84 + 0.16 * n.z);
#elif !defined(RTLIGHT) || defined(TOP)
	col *= 0.72 + 0.66 * big;
#endif
#ifdef TOP
	col = mix(col, tcol, cover);
#endif

#ifdef RTLIGHT
	vec3 bn = n;
	#ifdef BUMP
	{
		vec3 b = vec3(0.0), t;
		#ifdef MAPUV
			t = textureGrad(s_normalmap, tc, tcx, tcy).rgb - 0.5;
			b = normalize(rsv) * t.x + normalize(rtv) * t.y;
		#else
		if (w.x > 0.0) { t = textureGrad(s_normalmap, PROJX(p), PROJX(dx), PROJX(dy)).rgb - 0.5; b += w.x * vec3(0.0, t.x, t.y); }
		if (w.y > 0.0) { t = textureGrad(s_normalmap, PROJY(p) + vec2(0.37, 0.0), PROJY(dx), PROJY(dy)).rgb - 0.5; b += w.y * vec3(t.x, 0.0, t.y); }
		if (w.z > 0.0) { t = textureGrad(s_normalmap, PROJZ(p), PROJZ(dx), PROJZ(dy)).rgb - 0.5; b += w.z * vec3(t.x, t.y, 0.0); }
		#endif
		#ifdef TOP
			b *= 1.0 - 0.7 * cover;
		#endif
		bn = normalize(n + b * 2.0);
	}
	#endif
	float d = dot(bn, normalize(lightvector));
	#ifdef LEAFY
		d = 0.5 + 0.5 * d;
		d = 0.12 + 0.62 * d * d;
	#else
		d = max(d, 0.0);
	#endif
	col *= l_lightcolourscale.x + l_lightcolourscale.y * d;
	#ifdef CUBE
		col *= textureCube(s_projectionmap, vtexprojcoord.xyz).rgb;
	#endif
	col *= s * l_lightcolour;
	gl_FragColor = vec4(fog3additive(col), 1.0);
#else
	#ifdef LIGHTSTYLED
		vec3 lightmaps;
		lightmaps  = texture2D(s_lightmap0, lm0).rgb * e_lmscale[0].rgb;
		lightmaps += texture2D(s_lightmap1, lm1).rgb * e_lmscale[1].rgb;
		lightmaps += texture2D(s_lightmap2, lm2).rgb * e_lmscale[2].rgb;
		lightmaps += texture2D(s_lightmap3, lm3).rgb * e_lmscale[3].rgb;
	#else
		vec3 lightmaps = (texture2D(s_lightmap, lm0) * e_lmscale).rgb;
	#endif
#ifdef FAKESHADOWS
	#ifdef TREMOR_RUNTIME_SHADOWS
	if (cvar_r_shadows_active > 0.5)
	#endif
		col *= ShadowmapFilter(s_shadowmap, vshadowcoord);
#endif
	gl_FragColor = fog4(vec4(col * lightmaps, 1.0) * e_colourident);
#endif
}
#endif
