!!ver 100 450

// The sun (scripts/tremor_sky.shader), drawn by cl_sky.qc as one camera-facing quad.
//
// No texture: the disc and its glow are worked out from the quad's texcoords.
// No "!!permu FOG" on purpose: the sun is a light source behind the fog. cl_sky.qc dims it for rain and
// storms instead.
// Additive. The vertex colour is the sun's colour (orange low down, white-yellow high up) and the vertex
// alpha its strength (horizon fade, clouds).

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
void main ()
{
	float r = length(tc);

	// the disc: 0.12 of the quad's half width, with a soft edge so it doesn't shimmer
	float disc = 1.0 - smoothstep(0.105, 0.125, r);

	// a tight bright corona and a wide soft haze, faded to nothing before the quad's edge
	float edge = 1.0 - smoothstep(0.6, 1.0, r);
	float glow = (exp(-r * 18.0) * 0.9 + exp(-r * 5.0) * 0.35) * edge;

	gl_FragColor = vec4(vc.rgb * ((disc * 1.6 + glow) * vc.a), 1.0);
}
#endif
