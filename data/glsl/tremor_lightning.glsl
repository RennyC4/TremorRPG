!!ver 100 450

// Lightning bolts (scripts/tremor_lightning.shader), drawn by cl_storm.qc as camera-facing strips.
//
// No "!!permu FOG" on purpose: a bolt is a light source, and with the storm fog a strike a couple of
// thousand units away would otherwise be fogged to nothing at night.
// Additive. The strip's texcoord s runs 0 .. 1 across its width; brightness falls off from the middle,
// so the glow strip reads as a soft halo and the core as a hot line.

#include "sys/defs.h"

varying vec4 vc;
varying float across;

#ifdef VERTEX_SHADER
void main ()
{
	vc = v_colour;
	across = v_texcoord.s * 2.0 - 1.0;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
void main ()
{
	float f = 1.0 - abs(across);
	f = f * f;
	gl_FragColor = vec4(vc.rgb * (vc.a * f), 1.0);
}
#endif
