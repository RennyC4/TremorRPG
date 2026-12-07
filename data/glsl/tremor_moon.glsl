!!ver 100 450

// The moon (scripts/tremor_sky.shader), drawn by cl_sky.qc as one camera-facing quad.
//
// No texture: the disc, a few darker "seas" at fixed places (so it always shows the same face), a little limb
// darkening and a faint halo are worked out from the quad's texcoords.
// No "!!permu FOG", like the sun: cl_sky.qc dims it for rain and storms and fades it out in daylight.
// Additive: on the night sky it reads as a pale disc. The vertex colour is its tint, the alpha its strength.

#include "sys/defs.h"

varying vec4 vc;
varying vec2 tc;	// -1 .. 1 across the quad, 0 in the middle

#ifdef VERTEX_SHADER
void main ()
{
	vc = v_colour;
	tc = v_texcoord.st * 2.0 - 1.0;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
// a soft round blob centred on c, k = how tight
float blob (vec2 p, vec2 c, float k)
{
	vec2 d = p - c;
	return exp(-dot(d, d) * k);
}

void main ()
{
	float R = 0.5;			// disc radius, in the quad's half widths
	float r = length(tc);
	float disc = 1.0 - smoothstep(R - 0.03, R, r);

	vec2 p = tc / R;		// -1 .. 1 across the disc
	float m = blob(p, vec2(-0.28, 0.30), 7.0) * 0.55
		+ blob(p, vec2(0.25, 0.38), 10.0) * 0.45
		+ blob(p, vec2(0.10, -0.05), 12.0) * 0.40
		+ blob(p, vec2(-0.35, -0.35), 14.0) * 0.30
		+ blob(p, vec2(0.40, -0.40), 20.0) * 0.25;
	float shade = 1.0 - 0.42 * clamp(m, 0.0, 1.0);
	float limb = 1.0 - 0.25 * dot(p, p);

	float halo = exp(-max(r - R, 0.0) * 9.0) * 0.16 * (1.0 - smoothstep(0.7, 1.0, r)) * (1.0 - disc);

	gl_FragColor = vec4(vc.rgb * ((disc * shade * limb + halo) * vc.a), 1.0);
}
#endif
