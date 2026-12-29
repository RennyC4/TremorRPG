!!ver 100 450
!!permu FOG
!!samps hmap=0
!!cvarf tremor_mist_a=0
!!cvar3f tremor_mist_rgb=0.2 0.2 0.26
!!cvar3f tremor_mist_move=0 0 0
#include "sys/defs.h"
#include "sys/fog.h"

// Ground mist of the Duskmarch (2026-12-28, client/cl_dusk.qc). A flat disc in four layers (models/mist_field.iqm, dev/tools/dusk/make_mist.py) that follows
// the player; every vertex is put on the terrain here with the height picture the grass uses, a little higher for each layer. The mist lies in hollows and
// over water, thins out on slopes and near the camera, and drifts in two directions at once so that it never looks like a sliding picture.
// tremor_mist_a: how thick (0 = the disc isn't drawn at all). tremor_mist_move: how far it has drifted (x, y), z = lightning.

uniform float cvar_tremor_mist_a;
uniform vec3 cvar_tremor_mist_rgb;
uniform vec3 cvar_tremor_mist_move;
varying vec4 mw;		// world x, y; layer; how much lies here
varying vec3 mv;		// distance to the camera, edge of the disc, height

#define HMAP_SIZE vec2(1536.0, 1024.0)
#if __VERSION__ >= 130
	#define MIST_TEX(uv) textureLod(s_hmap, uv, 0.0)
#else
	#define MIST_TEX(uv) texture2DLod(s_hmap, uv, 0.0)
#endif
float hf(vec2 c) { vec3 t = floor(MIST_TEX((c + 0.5) / HMAP_SIZE).rgb * 255.0 + 0.5); return max((t.r * 256.0 + t.g) * 0.125 - 2048.0, 4.0); }
float ground(vec2 w)
{
	vec2 g = (w + 32768.0) / 64.0, i = floor(g), f = g - i;
	return mix(mix(hf(i), hf(i + vec2(1.0, 0.0)), f.x), mix(hf(i + vec2(0.0, 1.0)), hf(i + 1.0), f.x), f.y);
}
#ifdef VERTEX_SHADER
void main()
{
	vec3 p = (m_model * vec4(v_position.xyz, 1.0)).xyz;
	float layer = v_texcoord.x, h = ground(p.xy);
	float l = ground(p.xy - vec2(224.0, 0.0)), r = ground(p.xy + vec2(224.0, 0.0)), d = ground(p.xy - vec2(0.0, 224.0)), u = ground(p.xy + vec2(0.0, 224.0));
	float hollow = (l + r + d + u) * 0.25 - h;								// above 0: the ground lies lower than round about
	float slope = length(vec2(r - l, u - d)) / 448.0;
	float lies = clamp(0.62 + hollow / 90.0, 0.12, 1.35) * (1.0 - smoothstep(0.35, 0.95, slope));
	float up = 9.0 + layer * 21.0 + layer * layer * 3.0;
	p.z = max(h, mix(h, (l + r + d + u) * 0.25, 0.45)) + up;				// smoother than the ground itself
	mw = vec4(p.xy, layer, lies);
	vec3 lp = vec3(v_position.xy, p.z);									// the disc only gets moved, never turned; the eye and the matrix are in its own space
	mv = vec3(distance(lp, e_eyepos), 1.0 - v_texcoord.y, p.z);
	gl_Position = m_modelviewprojection * vec4(lp, 1.0);
}
#endif
#ifdef FRAGMENT_SHADER
float h21(vec2 p) { vec3 q = fract(vec3(mod(p, 289.0).xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float n2(vec2 p) { vec2 i = floor(p), f = p - i; f = f * f * (3.0 - 2.0 * f); return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + 1.0), f.x), f.y); }
void main()
{
	vec2 w = mw.xy, m = cvar_tremor_mist_move.xy;
	float a = n2((w + m) / 520.0 + mw.z * 7.3) * 0.5 + n2((w - m * 0.62 + mw.z * 90.0) / 210.0) * 0.32 + n2((w + m.yx * 1.6) / 76.0) * 0.18;
	a = smoothstep(0.32 + 0.06 * mw.z, 0.74, a) * mw.w;
	a *= smoothstep(0.0, 0.35, mv.y) * smoothstep(20.0, 170.0, mv.x) * (1.25 - 0.20 * mw.z);
	if (mv.x < 1500.0)
		a *= mix(smoothstep(0.0, 26.0 + 5.0 * mw.z, mv.z - ground(w)), 1.0, smoothstep(1000.0, 1500.0, mv.x));	// no hard line where a rise in the ground comes through
	vec3 c = cvar_tremor_mist_rgb * (1.35 + 0.45 * mw.w) + vec3(0.42, 0.45, 0.6) * cvar_tremor_mist_move.z;
	gl_FragColor = vec4(c, clamp(a * cvar_tremor_mist_a, 0.0, 0.85));
}
#endif
