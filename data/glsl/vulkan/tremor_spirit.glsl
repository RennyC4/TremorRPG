!!ver 100 150
!!permu FRAMEBLEND
!!permu SKELETAL
!!permu FOG
!!cvarf r_shadows_active=0
!!permu FAKESHADOWS
!!samps diffuse fullbright
!!samps =FAKESHADOWS shadowmap

// Ysmere, the Veil Between (2026-12-27, dev/tools/giants/spirit.py): cloth that is only half there.
// diffuse = the painted cloth, fullbright = its own light (stars, eyes, halo, finger tips). Where there is light it is solid,
// where the surface turns away from the eye it glows (rim), and down at the hem it thins out into nothing.
// Lit by the day only a little: it brings its own light along. e_colourident.a = how far it has faded (distance, blinking away).

#include "sys/defs.h"
#include "sys/fog.h"
#ifdef FAKESHADOWS
#include "sys/pcf.h"
#endif

varying vec2 tc;
varying vec3 vn;
varying vec3 ve;
varying vec3 vw;
varying float vh;
#ifdef FAKESHADOWS
varying vec4 vshadowcoord;
#endif

#ifdef VERTEX_SHADER
#include "sys/skeletal.h"
void main ()
{
	vec3 n, s, t, w;
	gl_Position = skeletaltransform_wnst(w, n, s, t);
#ifdef FAKESHADOWS
	vshadowcoord = l_cubematrix * m_model * vec4(w, 1.0);
#endif
	tc = v_texcoord;
	vn = n;
	vw = w;
	ve = e_eyepos - w;
#ifdef SKELETAL
	vh = v_position.y; // height in the resting pose: the model's own metres, y up
#else
	vh = v_position.z / 31.5;
#endif
}
#endif

#ifdef FRAGMENT_SHADER
void main ()
{
	vec3 base = texture2D(s_diffuse, tc).rgb;
	vec3 own = texture2D(s_fullbright, tc).rgb;
	float k = max(own.r, max(own.g, own.b));
	vec3 n = normalize(vn);
	vec3 e = normalize(ve);
	float rim = 1.0 - abs(dot(n, e));
	rim *= rim;

	// slow bands of light that climb through the cloth
	float wave = sin(vw.z * 0.045 - e_time * 1.3 + sin(vw.x * 0.021 + e_time * 0.4) * 2.0 + sin(vw.y * 0.019 - e_time * 0.3) * 2.0);
	wave = smoothstep(0.55, 1.0, wave);
	float twinkle = 0.65 + 0.35 * sin(e_time * 3.1 + tc.x * 180.0 + tc.y * 130.0);

	vec3 day = clamp(e_light_ambient + e_light_mul * 0.4, 0.25, 0.72);
#ifdef FAKESHADOWS
#ifdef TREMOR_RUNTIME_SHADOWS
	if (cvar_r_shadows_active > 0.5)
#endif
		day *= ShadowmapFilter(s_shadowmap, vshadowcoord);
#endif
	vec3 col = base * day * 0.9;
	col += own * (0.8 + 0.6 * twinkle);
	col += vec3(0.30, 0.62, 1.00) * rim * 0.62;
	col += vec3(0.20, 0.45, 0.85) * wave * 0.22;

	float a = 0.52 + 0.45 * rim + 0.6 * k + 0.12 * wave;
	a *= smoothstep(1.0, 6.0, vh);
	a = clamp(a, 0.0, 0.97) * e_colourident.a;
	gl_FragColor = fog4blend(vec4(col, a));
}
#endif
