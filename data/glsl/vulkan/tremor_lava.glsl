!!ver 100 300
!!permu FOG
!!samps diffuse

// Lava (scripts/tremor_lava.shader), made for the Titan's Forge (2026-12-27).
//   default  a pool: dark plates drifting over glowing rock, seen from above, by world position
//   #FALL    a curtain of it, running down
// textures/tr_lava: r = seams between the plates, g = soft noise, b = crust (dev/tools/maps/mktex_forge.py). It shines by itself: no lightmap.
// e_time only, nothing to feed from QC.

#include "sys/defs.h"
#include "sys/fog.h"
varying vec3 wp;
varying vec3 nn;

#ifdef VERTEX_SHADER
void main ()
{
	wp = v_position.xyz;
	nn = v_normal;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
void main ()
{
	float t = mod(e_time, 2048.0);
#ifdef FALL
	float side = (abs(nn.x) > abs(nn.y)) ? wp.y : wp.x;
	vec2 uv = vec2(side / 190.0, wp.z / 520.0 + t * 0.19);
	vec2 w = texture2D(s_diffuse, uv * vec2(0.7, 0.5)).gb - 0.5;
	vec3 a = texture2D(s_diffuse, uv + w * 0.16).rgb;
	vec3 b = texture2D(s_diffuse, uv * vec2(1.9, 0.8) + vec2(0.37, t * 0.11) + w * 0.10).rgb;
	float heat = clamp(0.44 + a.r * 0.55 + (b.g - 0.45) * 1.1 - a.b * 0.35, 0.0, 1.0);
#else
	vec2 uv = wp.xy / 420.0;
	vec2 flow = vec2(t * 0.0105, t * 0.0065);
	vec2 w = texture2D(s_diffuse, uv * 0.45 - flow * 0.6).gb - 0.5;	// slow warp, so the plates turn and squeeze
	vec3 a = texture2D(s_diffuse, uv + flow + w * 0.13).rgb;
	vec3 b = texture2D(s_diffuse, uv * 2.3 - flow * 1.4 + w * 0.10).rgb;
	float breath = 0.90 + 0.10 * sin(t * 0.8 + a.g * 9.0);
	float heat = clamp((a.r * 0.95 + b.r * 0.34 + (a.g - 0.46) * 0.75 - a.b * 0.16) * breath, 0.0, 1.0);
#endif
	// black crust, dull red, orange, yellow-white
	vec3 c = mix(vec3(0.050, 0.022, 0.018) + a.b * vec3(0.10, 0.045, 0.030), vec3(0.62, 0.075, 0.010), smoothstep(0.10, 0.42, heat));
	c = mix(c, vec3(1.0, 0.33, 0.035), smoothstep(0.36, 0.68, heat));
	c = mix(c, vec3(1.0, 0.80, 0.36), smoothstep(0.66, 1.0, heat));
	gl_FragColor = vec4(fog3(c), 1.0);
}
#endif
