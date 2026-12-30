!!ver 100 300
!!permu FOG
!!samps diffuse
!!cvar3f tremor_water_light=1 1 1

// Waterfalls off the floating islands (scripts/tremor_falls.shader, built by wfall() in dev/tools/maps/vistas.py).
//   default  the curtain: texcoord x runs once across the sheet, the flow follows the world position
//   #FOAM    the patch of foam on the water, #MIST the cards of spray above it (texcoords 0..1)
// Lit by the water's light level (tremor_water_light), so it darkens at night with the rest of the island. e_time only, nothing to feed from QC.

#include "sys/defs.h"
#include "sys/fog.h"
varying vec2 tc;
varying vec3 wp;

#ifdef VERTEX_SHADER
void main ()
{
	tc = v_texcoord.st;
	wp = v_position.xyz;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
uniform vec3 cvar_tremor_water_light;	// time of day, the same value the lakes use (cl_water.qc)
float hash(vec2 p) { p = mod(p, 251.0); vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float noise(vec2 p)
{
	vec2 i = floor(p), f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + 1.0), f.x), f.y);
}
void main ()
{
	vec2 uv = fract(tc);
	vec3 light = cvar_tremor_water_light * 0.80;	// not the lightmap: a second pass would write depth
	vec4 c;
	float t = mod(e_time, 1000.0);
#if defined(FOAM)
	vec2 d = (uv - 0.5) * 2.0;
	float r = length(d);
	float n = noise(d * 7.0 + vec2(0.0, t * 0.35)) * 0.6 + noise(d * 17.0 - vec2(t * 0.5, 0.0)) * 0.4;
	float rings = 0.5 + 0.5 * sin(r * 26.0 - t * 5.0 + n * 5.0);
	float a = smoothstep(1.0, 0.25, r) * smoothstep(0.30 + r * 0.28, 0.75, n * 0.72 + rings * 0.24 + (1.0 - r) * 0.42);
	c = vec4(0.93, 0.97, 1.0, a * 0.92);
#elif defined(MIST)
	vec2 d = vec2((uv.x - 0.5) * 2.0, 1.0 - uv.y);
	float n = noise(vec2(uv.x * 5.0, uv.y * 3.6 + t * 0.55)) * 0.62 + noise(vec2(uv.x * 12.0 + 9.0, uv.y * 9.0 + t * 1.1)) * 0.38;
	float a = smoothstep(1.0, 0.1, abs(d.x)) * smoothstep(1.0, 0.0, d.y) * smoothstep(0.0, 0.10, d.y + 0.03);
	c = vec4(0.94, 0.97, 1.0, a * smoothstep(0.18, 0.95, n) * 0.62);
#elif defined(CASC)
	// The cascade of vista_falls.bsp (2026-12-28): closed blocks of water, so nothing comes from the texcoords. It runs towards -y and down; along
	// that way both flat steps and drops move on without a break. White where it drops, on the lips and at the foot, clear and quick in between
	vec3 fn = normalize(cross(dFdx(wp), dFdy(wp)));
	float steep = 1.0 - abs(fn.z);
	float s = wp.y + wp.z * 1.15;				// gets smaller downstream
	float x = wp.x;
	float bend = noise(vec2(x / 46.0, s / 190.0)) * 26.0;
	float fast = mix(150.0, 430.0, smoothstep(0.15, 0.75, steep));
	float n1 = noise(vec2((x + bend) / 15.0, (s + t * fast) / 92.0));
	float n2 = noise(vec2((x - bend) / 5.5, (s + t * fast * 1.35) / 47.0));
	float n3 = noise(vec2(x / 2.6 + 40.0, (s + t * fast * 1.7) / 26.0));
	float strands = n1 * 0.50 + n2 * 0.32 + n3 * 0.18;
	float boil = noise(vec2(x, s) / 13.0 + vec2(t * 1.7, t * 2.6)) * 0.55 + noise(vec2(x, wp.z) / 6.0 - vec2(t * 1.1, -t * 3.1)) * 0.45;
	float white = mix(smoothstep(0.58, 0.86, strands * 0.7 + boil * 0.3), smoothstep(0.26, 0.66, strands), smoothstep(0.10, 0.70, steep));
	white = max(white, smoothstep(0.50, 0.80, boil) * smoothstep(0.02, 0.20, steep) * (1.0 - smoothstep(0.30, 0.60, steep)));
#ifdef BOIL
	white = mix(0.55, 1.0, smoothstep(0.25, 0.65, boil));
#endif
	c = vec4(mix(mix(vec3(0.10, 0.25, 0.32), vec3(0.24, 0.45, 0.55), strands), vec3(0.93, 0.98, 1.0), white * 0.92), mix(0.86, 0.97, white));
	c.rgb *= 0.90 + 0.25 * n1;
#else
	// along the flow: outwards on the island, then down
	float s = length(wp.xy) - wp.z;
	float x = uv.x * 4.0;
	float n1 = noise(vec2(x * 5.0, s * 0.0105 - t * 3.1));
	float n2 = noise(vec2(x * 11.0 + 31.0, s * 0.021 - t * 5.3));
	float streak = texture2D(s_diffuse, vec2(uv.x * 0.9, s / 640.0 - t * 0.62)).g;
	float edge = min(uv.x, 1.0 - uv.x) * 2.0;		// 0 at the sides
	float body = smoothstep(0.02, 0.42, edge + (n1 - 0.5) * 0.34);
	float a = body * mix(0.42, 1.0, smoothstep(0.30, 0.70, n1 * 0.55 + n2 * 0.25 + streak * 0.35));
	c = vec4(mix(vec3(0.40, 0.60, 0.74), vec3(0.95, 0.99, 1.0), smoothstep(0.30, 0.78, streak * 0.6 + n2 * 0.45)), a * 0.80);
#endif
	c.rgb *= light;
	gl_FragColor = fog4blend(c);
}
#endif
