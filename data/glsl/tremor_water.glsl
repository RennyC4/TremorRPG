!!ver 100 450
!!permu FOG
!!samps diffuse normalmap
!!cvar3f tremor_water_light=1 1 1
!!cvar3f tremor_water_sky=0.42 0.62 0.85
!!cvar3f tremor_water_sun=0.45 0.25 0.85
!!cvarf tremor_water_rough=0
!!cvarf tremor_water_alpha=0.6
!!cvardf r_tremor_water_detail=1

// Tremor RPG water (scripts/tremor_water.shader).
//
// One pass, no extra scene renders. r_waterstyle 2+ draws the whole scene again for
// refraction/reflection every frame, which is what costs so much and what upsets particles.
// This fakes the look instead:
//  - two scrolling normal-map samples for the waves (one at r_tremor_water_detail 0)
//  - fresnel mix between the water body colour and a sky colour (reflection)
//  - a sun/moon highlight
//  - the body colour comes from the surface's own texture (a blurred mip), so each water keeps its tint
// Lighting, sky colour and sun come from tremor_water_* cvars that cl_water.qc sets per time of day.
//
// Cost: 2-4 texture reads and some ALU per pixel, about the same as a lightmapped wall.

#include "sys/defs.h"
#include "sys/fog.h"

uniform vec3 cvar_tremor_water_light;	// overall brightness/colour of the water (time of day)
uniform vec3 cvar_tremor_water_sky;		// colour reflected straight up
uniform vec3 cvar_tremor_water_sun;		// direction to the sun or moon, length = highlight strength
uniform float cvar_tremor_water_rough;	// 0 calm .. 1 storm (rain)
uniform float cvar_tremor_water_alpha;	// opacity when looking straight down

varying vec3 wpos;	// world-space position
varying vec2 tc;

#ifdef VERTEX_SHADER
void main ()
{
	// terrain water is in world space already; set_prop BSP water is moved by its entity
	wpos = (m_model * vec4(v_position.xyz, 1.0)).xyz;
	tc = v_texcoord.st;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
void main ()
{
	vec3 eye = v_eyepos - wpos;
	float dist = length(eye);
	vec3 V = eye / max(dist, 0.001);
	bool below = V.z < 0.0;	// camera is under the surface, looking up

	// Scroll offsets are wrapped with fract() so precision doesn't degrade after hours of uptime.
	float t = e_time;
	vec2 p = wpos.xy;
	float rough = clamp(cvar_tremor_water_rough, 0.0, 1.0);
	float speed = 1.0 + rough * 0.8;

	// Fade the waves out with distance: less shimmer and aliasing, and a calmer look far away.
	float nearf = 1.0 - smoothstep(500.0, 4000.0, dist);

	vec2 uv1 = p * (1.0 / 420.0) + fract(t * speed * vec2(0.011, 0.007));
	vec3 n1 = texture2D(s_normalmap, uv1).xyz * 2.0 - 1.0;
#if r_tremor_water_detail > 0
	// second layer: smaller, rotated, moving the other way, so the tiling never lines up
	vec2 uv2 = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) * (1.0 / 190.0) + fract(t * speed * vec2(-0.016, 0.021));
	vec3 n2 = texture2D(s_normalmap, uv2).xyz * 2.0 - 1.0;
	vec2 slope = n1.xy / max(n1.z, 0.2) + n2.xy / max(n2.z, 0.2) * 0.7;
	float nlen = min(length(n1), length(n2));
#else
	vec2 slope = n1.xy / max(n1.z, 0.2) * 1.3;
	float nlen = length(n1);
#endif
	// Mipmapping averages the normals of a pixel's footprint, so they get shorter where there is more
	// detail than pixels. Toksvig: use that to widen the highlight, so it doesn't sparkle and shimmer.
	nlen = clamp(nlen, 0.05, 1.0);
	float strength = mix(0.12, 0.42, nearf) * (1.0 + rough * 1.5);
	vec3 N = normalize(vec3(slope * strength, 1.0));
	if (below)
		N = vec3(N.xy, -N.z);

	float ndv = max(dot(N, V), 0.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// Body colour: the texture's average colour (a high mip, cheap and stable), darkened like deep water.
	vec2 dtc = tc + slope * 0.02;
	vec3 tint = texture2D(s_diffuse, dtc * 0.25, 6.0).rgb;
	vec3 body = tint * 0.55 + vec3(0.01, 0.025, 0.03);
#if r_tremor_water_detail > 0
	// a faint pass of the actual texture near the camera (caustic-ish shimmer)
	body += texture2D(s_diffuse, dtc).rgb * 0.22 * nearf * (1.0 - fresnel);
#endif

	vec3 light = cvar_tremor_water_light;
	body *= light;

	// "Reflection": the sky colour overhead, blending to the fog/horizon colour at grazing angles.
	vec3 R = reflect(-V, N);
	vec3 zenith = cvar_tremor_water_sky;
#ifdef FOG
	vec3 horizon = mix(zenith * 1.15, w_fogcolour, 0.6);
#else
	vec3 horizon = zenith * 1.15;
#endif
	vec3 sky = mix(horizon, zenith, clamp(abs(R.z) * 1.6, 0.0, 1.0));
	sky = mix(sky, sky * 0.6, rough);	// rain: duller reflections

	vec3 col;
	float alpha;
	if (below)
	{	// from underneath: mostly the surface's own colour, a bright window looking up
		col = mix(body * 1.6 + zenith * 0.35, body * 0.7, fresnel);
		alpha = mix(0.55, 0.9, fresnel);
	}
	else
	{
		col = mix(body, sky, fresnel);
		alpha = mix(cvar_tremor_water_alpha, 1.0, fresnel);

		// sun / moon highlight
		float sunlen = length(cvar_tremor_water_sun);
		if (sunlen > 0.001)
		{
			vec3 L = cvar_tremor_water_sun / sunlen;
			vec3 H = normalize(L + V);
			float shine = mix(600.0, 90.0, rough) * mix(0.25, 1.0, nearf);
			float ft = nlen / (nlen + shine * (1.0 - nlen));	// Toksvig factor
			float spec = pow(max(dot(N, H), 0.0), shine * ft) * ft * sunlen * mix(4.0, 1.0, rough);
			spec = min(spec, 2.0);
			col += spec * light;
			alpha = min(1.0, alpha + spec);
		}
	}

	gl_FragColor = vec4(col, alpha) * e_colourident;

#ifdef FOG
	gl_FragColor = fog4blend(gl_FragColor);
#endif
}
#endif
