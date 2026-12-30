!!ver 100 450
!!permu FOG
!!samps night:samplerCube=0 reflectcube
!!cvarf tremor_sky_blend=0
!!cvarf r_skyfog=0.5
!!cvarf tremor_sky_dusk=0
!!cvar3f tremor_sky_moon=0 0 1
!!cvar3f tremor_sky_dusk2=0 0 0
!!cvard4 r_glsl_skybox_orientation=0 0 0 0
!!cvardf r_glsl_skybox_autorotate=1
#include "sys/defs.h"
#include "sys/fog.h"

// Tremor RPG day / night skybox (scripts/tremor_sky.shader: skybox_skyworld).
//
// The engine's forcedsky shader is replaced by this program, so the sky never has to swap
// r_skybox mid-game. The day cubemap comes from the engine as the default reflectcube
// (skyworld, loaded synchronously at map load) and the night cubemap (env/nightsky) is the
// script pass below it (queued by the worker thread at map load). cl_daynight.qc writes their
// blend weight to tremor_sky_blend, smoothly cross-fading the two skies through dawn and dusk.
// Rotation and sky fog follow FTE's defaultskybox shader; r_skyfog is still the day value and
// is blended toward the darker night haze (0.12: a little haze, the stars still show).

uniform float cvar_tremor_sky_blend;
uniform float cvar_r_skyfog;
uniform float cvar_tremor_sky_dusk;	// 0 .. 1: the sky over the Duskmarch (client/cl_dusk.qc)
uniform vec3 cvar_tremor_sky_moon;	// where its moon stands
uniform vec3 cvar_tremor_sky_dusk2;	// x: how near the castle is, y: lightning, z: drift of the clouds

varying vec3 pos;
varying vec3 pos0;		// the same, not turned with the stars

#ifdef VERTEX_SHADER
mat3 rotateAroundAxis(vec4 axis) //xyz axis, with angle in w
{
	if (bool(r_glsl_skybox_autorotate))
		axis.w *= e_time;
	axis.w *= (3.14 / 180.0);
	axis.xyz = normalize(axis.xyz);
	float s = sin(axis.w);
	float c = cos(axis.w);
	float oc = 1.0 - c;

	return mat3(oc * axis.x * axis.x + c, oc * axis.x * axis.y - axis.z * s, oc * axis.z * axis.x + axis.y * s,
		oc * axis.x * axis.y + axis.z * s, oc * axis.y * axis.y + c, oc * axis.y * axis.z - axis.x * s,
		oc * axis.z * axis.x - axis.y * s, oc * axis.y * axis.z + axis.x * s, oc * axis.z * axis.z + c);
}
void main ()
{
	pos = v_position.xyz - e_eyepos;
	pos0 = pos;

	if (r_glsl_skybox_orientation.xyz != vec3(0.0))
		pos = pos * rotateAroundAxis(r_glsl_skybox_orientation);

	gl_Position = ftetransform();
	// always at the very back. The engine puts the box at 0.577 x the far clip plane (Settings, Draw Distance), and
	// everything beyond the box vanished behind the sky.
	gl_Position.z = gl_Position.w;
}
#endif

#ifdef FRAGMENT_SHADER
// The sky over the Duskmarch (2026-12-28): a huge pale moon that always stands behind the castle, and torn clouds that turn slowly round it, their edges lit
// by the moon and their undersides by the lightning. All worked out here, no pictures.
float dk_h(vec2 p) { vec3 q = fract(vec3(mod(p, 289.0).xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float dk_n(vec2 p) { vec2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f); return mix(mix(dk_h(i), dk_h(i + vec2(1.0, 0.0)), f.x), mix(dk_h(i + vec2(0.0, 1.0)), dk_h(i + 1.0), f.x), f.y); }
float dk_f(vec2 p) { float s = 0.0, a = 0.5; for (int i = 0; i < 6; i++) { s += a * dk_n(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p + 3.1; a *= 0.5; } return s; }
vec3 dusksky(vec3 d, vec3 stars)
{
	vec3 m = normalize(cvar_tremor_sky_moon);
	float near = cvar_tremor_sky_dusk2.x, flash = cvar_tremor_sky_dusk2.y, t = cvar_tremor_sky_dusk2.z;
	float up = max(d.z, 0.0);
	vec3 sx = normalize(cross(m, vec3(0.0, 0.0, 1.0))), sy = cross(sx, m);	// the plane of the moon's face
	vec2 q = vec2(dot(d, sx), dot(d, sy)); float c = dot(d, m), a = acos(clamp(c, -1.0, 1.0));
	vec3 col = mix(vec3(0.050, 0.040, 0.085), vec3(0.008, 0.009, 0.026), smoothstep(0.0, 0.6, up));
	col += vec3(0.115, 0.022, 0.026) * near * pow(1.0 - up, 5.0) * smoothstep(-0.2, 1.0, c);	// blood low in the sky behind the castle
	col += stars * 0.55;
	// clouds: a flat layer overhead, twisted round the moon
	float tw = (0.35 + 1.5 * near) * exp(-a * 1.7) + t * 0.05;
	vec2 p = d.xy / (up + 0.16); vec2 pm = m.xy / (max(m.z, 0.0) + 0.16); vec2 r = p - pm; r = mat2(cos(tw), sin(tw), -sin(tw), cos(tw)) * r;
	vec2 w = r * 0.62; float warp = dk_f(w * 0.8 + t * 0.21); float n = dk_f(w + warp * 1.3 + vec2(t * 0.33, t * 0.12)); float n2 = dk_f(w * 2.7 - warp + vec2(t * 0.6, 0.0));
	float cover = smoothstep(0.42 - 0.04 * near, 0.66, n * 0.74 + n2 * 0.30);
	cover = mix(cover, cover * smoothstep(0.06, 0.26, a), 0.66);				// the clouds tear open in front of the moon
	// the moon
	float R = 0.078 + 0.050 * near, e = 0.0022; float disc = 1.0 - smoothstep(R - e, R + e, a);
	vec2 mq = q / R; float mare = smoothstep(0.42, 0.66, dk_f(mq * 1.55 + 7.7)), pit = dk_f(mq * 6.0 + 2.0);
	vec3 mc = mix(vec3(0.98, 0.95, 0.86), vec3(1.0, 0.80, 0.62), 0.55 * near) * (0.92 - 0.30 * mare - 0.16 * (pit - 0.5)) * (1.0 - 0.32 * smoothstep(0.55, 1.0, length(mq)));
	vec3 halo = mix(vec3(0.42, 0.47, 0.72), vec3(0.62, 0.36, 0.30), 0.6 * near);
	col += halo * (0.36 * exp(-max(a - R, 0.0) * 13.0) + 0.13 * exp(-a * 4.2));
	col = mix(col, mc, disc);
	// their light: dark bodies, silver edges near the moon
	float rim = cover * (1.0 - cover) * 4.0, lit = exp(-a * 3.4);
	vec3 body = mix(vec3(0.030, 0.026, 0.050), vec3(0.075, 0.020, 0.026), near * 0.55 * smoothstep(0.55, 0.0, up)) * (0.35 + 2.1 * n2 * n2) * 1.35 + halo * (lit * (0.03 + 0.30 * n2 * n2) + 0.045 * n2 * n2);
	body += vec3(0.50, 0.53, 0.75) * flash * (0.25 + 0.9 * n2 * n2);
	col = mix(col, body, cover * 0.94) + halo * rim * (0.07 + 0.70 * lit);
	return mix(col, vec3(0.034, 0.030, 0.056) + vec3(0.05, 0.008, 0.008) * near, smoothstep(0.10, -0.06, d.z) * 0.85);
}
void main ()
{
	float blend = clamp(cvar_tremor_sky_blend, 0.0, 1.0);
	vec4 day = textureCube(s_reflectcube, pos);
	vec4 night = textureCube(s_night, pos);
	vec4 skybox = mix(day, night, blend);
	if (cvar_tremor_sky_dusk > 0.002)
		skybox.rgb = mix(skybox.rgb, dusksky(normalize(pos0), night.rgb), cvar_tremor_sky_dusk);

#ifdef FOG
	// flat sky fog ignoring actual geometry (as defaultskybox), stronger by day than at night
	float skyfog = mix(cvar_r_skyfog, 0.12, blend) * (1.0 - cvar_tremor_sky_dusk);
	skybox.rgb = mix(skybox.rgb, w_fogcolour, skyfog * w_fogalpha);
#endif
	gl_FragColor = skybox;
}
#endif
