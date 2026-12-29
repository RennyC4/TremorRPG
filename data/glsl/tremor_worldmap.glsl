!!ver 100 450
!!samps land=0 seen=1

// The world map (scripts/tremor_worldmap.shader): painted land where you have been, old blank paper everywhere else, with a torn, inked edge between.

#include "sys/defs.h"

varying vec2 tc;
varying vec4 vc;

#ifdef VERTEX_SHADER
void main ()
{
	tc = v_texcoord.st;
	vc = v_colour;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
#define CELLS vec2(96.0, 64.0)

float hash (vec2 p)
{
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise (vec2 p)
{
	vec2 i = floor(p), f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float seen (vec2 c)	// c in cells; four soft samples round off the squares
{
	vec2 t = vec2(c.x, CELLS.y - c.y) / CELLS;
	vec2 d = 0.5 / CELLS;
	return 0.25 * (texture2D(s_seen, t + d).r + texture2D(s_seen, t - d).r + texture2D(s_seen, t + vec2(d.x, -d.y)).r + texture2D(s_seen, t + vec2(-d.x, d.y)).r);
}

void main ()
{
	vec2 c = tc * CELLS;
	vec2 warp = vec2(noise(c * 1.3), noise(c * 1.3 + 41.0)) - 0.5 + 0.45 * (vec2(noise(c * 4.1 + 7.0), noise(c * 4.1 + 77.0)) - 0.5);
	float s = seen(c + warp * 1.5) + (noise(c * 9.0) - 0.5) * 0.10;

	vec3 land = texture2D(s_land, tc).rgb;

	// paper: a warm sheet with stains and fibres
	float stain = noise(c * 0.16) * 0.6 + noise(c * 0.5 + 9.0) * 0.3 + noise(c * 2.2) * 0.1;
	float fibre = noise(vec2(c.x * 2.0 + c.y * 9.0, c.y * 26.0)) * 0.5 + noise(c * 31.0) * 0.5;
	vec3 paper = mix(vec3(0.50, 0.41, 0.28), vec3(0.72, 0.61, 0.43), stain) * (0.95 + 0.10 * fibre);

	float in_ = smoothstep(0.40, 0.62, s);
	vec3 col = mix(paper, land, in_);
	col *= 1.0 - 0.50 * exp(-pow((s - 0.45) / 0.055, 2.0));	// the inked edge
	col *= 1.0 - 0.16 * smoothstep(0.12, 0.42, s) * (1.0 - in_);	// the paper darkens towards it
	vec2 e = abs(tc - 0.5) * 2.0;
	col *= 1.0 - 0.30 * pow(max(e.x, e.y), 10.0);

	gl_FragColor = vec4(col * vc.rgb, vc.a);
}
#endif
