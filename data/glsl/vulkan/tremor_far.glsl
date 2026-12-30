!!ver 100 450
!!samps pic=0 glow=1
!!cvar3f tremor_far_look=1 0.3 0
!!cvar3f tremor_sky_dusk2=0 0 0
#include "sys/defs.h"

// Castle Dracula and its mountain from far away (2026-12-28, client/cl_dusk.qc, models/dusk_far.iqm): a dark shape against the sky with lit windows.
// Not touched by the engine's fog, which would swallow it: the air in between is worked out here and is thickest at the foot.
// tremor_far_look: x = how solid (fades by leaving pixels out, so it never has to be sorted), y = how much air lies in between, z = not used.

uniform vec3 cvar_tremor_far_look;
uniform vec3 cvar_tremor_sky_dusk2;		// x: how near, y: lightning (tremor_skybox.glsl)
varying vec2 tc;
varying vec3 fp;		// height, light from the sky, light from the flash
#ifdef VERTEX_SHADER
void main()
{
	tc = v_texcoord;
	fp = vec3(v_position.z, 0.5 + 0.5 * v_normal.z, clamp(dot(v_normal, vec3(-0.75, -0.35, 0.55)), 0.0, 1.0));
	gl_Position = ftetransform();
}
#endif
#ifdef FRAGMENT_SHADER
void main()
{
	float d = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
	if (d >= cvar_tremor_far_look.x)
		discard;
	vec3 t = texture2D(s_pic, tc).rgb;
	vec3 c = t * (vec3(0.050, 0.046, 0.085) * (0.45 + fp.y) + vec3(0.55, 0.60, 0.85) * cvar_tremor_sky_dusk2.y * (0.15 + 0.85 * fp.z));
	vec3 haze = vec3(0.040, 0.035, 0.066) + vec3(0.045, 0.008, 0.010) * cvar_tremor_sky_dusk2.x;
	c = mix(c, haze, clamp(cvar_tremor_far_look.y * (0.35 + 1.15 * exp(-max(fp.x, 0.0) / 1500.0)), 0.0, 0.97));
	c += texture2D(s_glow, tc).rgb * (1.25 - 0.6 * cvar_tremor_far_look.y);
	gl_FragColor = vec4(c, 1.0);
}
#endif
