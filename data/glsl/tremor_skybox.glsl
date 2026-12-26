!!ver 100 450
!!permu FOG
!!samps night:samplerCube=0 reflectcube
!!cvarf tremor_sky_blend=0
!!cvarf r_skyfog=0.5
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

varying vec3 pos;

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

	if (r_glsl_skybox_orientation.xyz != vec3(0.0))
		pos = pos * rotateAroundAxis(r_glsl_skybox_orientation);

	gl_Position = ftetransform();
	// always at the very back. The engine puts the box at 0.577 x the far clip plane (Settings, Draw Distance), and
	// everything beyond the box vanished behind the sky.
	gl_Position.z = gl_Position.w;
}
#endif

#ifdef FRAGMENT_SHADER
void main ()
{
	float blend = clamp(cvar_tremor_sky_blend, 0.0, 1.0);
	vec4 day = textureCube(s_reflectcube, pos);
	vec4 night = textureCube(s_night, pos);
	vec4 skybox = mix(day, night, blend);

#ifdef FOG
	// flat sky fog ignoring actual geometry (as defaultskybox), stronger by day than at night
	float skyfog = mix(cvar_r_skyfog, 0.12, blend);
	skybox.rgb = mix(skybox.rgb, w_fogcolour, skyfog * w_fogalpha);
#endif
	gl_FragColor = skybox;
}
#endif
