!!ver 100 300
!!permu FOG
!!samps diffuse
!!samps =PCF shadowmap
!!samps =CUBE projectionmap
#include "sys/defs.h"
// Tremor RPG (2026-12-26): bonfires, torches and lanterns on the plants that are part of a building's .bsp
// (palm fronds, ivy, leaf cards, bushes, pine boughs), see scripts/tremor_plants.shader.
// FTE's own rtlight.glsl has no alpha test, so every light drew the whole card: glowing see-through rectangles
// around the Dunewatch palms. It also lights by the face's plane, which made the leaf clumps look like cut stone.
// Here the holes stay holes, and light wraps around the leaves (some passes through, like real foliage).
//   ALPHATEST   e.g. #ALPHATEST=>=0.666, only for the textures with holes

varying vec2 tcbase;
varying vec3 lightvector;	// world units, not normalised
varying vec3 nrm;
#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
varying vec4 vtexprojcoord;
#endif

#ifdef VERTEX_SHADER
void main ()
{
	gl_Position = ftetransform();
	tcbase = v_texcoord;
	nrm = v_normal;
#ifdef ORTHO
	lightvector = -(mat3(m_modelinv) * l_lightdirection);
#else
	lightvector = (m_modelinv * vec4(l_lightposition, 1.0)).xyz - v_position.xyz;
#endif
#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
	vtexprojcoord = (l_cubematrix * m_model * vec4(v_position.xyz, 1.0));
#endif
}
#endif

#ifdef FRAGMENT_SHADER
#include "sys/fog.h"
#include "sys/pcf.h"
void main ()
{
	vec4 bases = texture2D(s_diffuse, tcbase);
#ifdef ALPHATEST
	if (!(bases.a ALPHATEST))
		discard;
#endif
#ifdef ORTHO
	float s = 1.0;
#else
	float s = max(1.0 - (dot(lightvector, lightvector)/(l_lightradius*l_lightradius)), 0.0);
#endif
#ifdef PCF
	s *= ShadowmapFilter(s_shadowmap, vtexprojcoord);
#endif
#if defined(SPOT)
	if (vtexprojcoord.w < 0.0) discard;
	vec2 spot = ((vtexprojcoord.st)/vtexprojcoord.w);
	s *= 1.0-(dot(spot,spot));
#endif
	float d = dot(normalize(nrm), normalize(lightvector));
#ifdef ALPHATEST
	d = 0.38 + 0.34 * abs(d);		// a thin leaf: both sides catch the light
#else
	d = 0.5 + 0.5 * d;			// a leafy clump: soft falloff round to the back
	d = 0.12 + 0.62 * d * d;
#endif
	vec3 diff = bases.rgb * (l_lightcolourscale.x + l_lightcolourscale.y * d);
#ifdef CUBE
	diff *= textureCube(s_projectionmap, vtexprojcoord.xyz).rgb;
#endif
	diff *= s*l_lightcolour;
	gl_FragColor = vec4(fog3additive(diff), 1.0);
}
#endif
