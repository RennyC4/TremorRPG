!!ver 100 450
!!permu FOG

// Birds (scripts/tremor_birds.shader), drawn by cl_birds.qc as a few small polygons per bird.
//
// The colour is worked out in QC per polygon (feather colour x time of day x weather, lighter on the side
// facing up, darker underneath) and comes in as the vertex colour. All this does is apply the world's fog,
// so far-off birds fade into the haze exactly like the terrain behind them.
// Opaque, no texture.

#include "sys/defs.h"
#include "sys/fog.h"

varying vec4 vc;

#ifdef VERTEX_SHADER
void main ()
{
	vc = v_colour;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
void main ()
{
	gl_FragColor = fog4(vec4(vc.rgb, 1.0));
}
#endif
