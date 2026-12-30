!!ver 100 300
!!cvar3f tremor_wind=0.8 0.6 0.25
!!cvarf tremor_sway_time=0
!!cvarf tremor_wind_speed=1.0
!!permu TESS
!!permu BUMP
!!permu FRAMEBLEND
!!permu SKELETAL
!!permu UPPERLOWER
!!permu FOG
!!permu REFLECTCUBEMASK
!!cvarf r_glsl_offsetmapping_scale
!!samps diffuse normalmap specular upper lower reflectcube reflectmask
!!samps =PCF shadowmap
!!samps =CUBE projectionmap
// Tremor RPG: FTE's rtlight.glsl (engine git master) with the same wind sway as tremor_foliage.glsl,
// so lanterns and other dynamic lights light the leaves where they are drawn. Only the wind lines differ.

#if defined(ORM) || defined(SG)
	#define PBR
#endif

#include "sys/defs.h"
// Trekker RPG material factors (matching scripts/tremor_body.shader / tremor_foliage.shader)
#define factor_base vec4(1.0, 1.0, 1.0, 1.0)
#define factor_spec vec4(1.0, 0.9, 0.0, 1.0)
#define factor_emit vec4(0.0, 0.0, 0.0, 1.0)


//this is the main shader responsible for realtime dlights.

//texture units:
//s0=diffuse, s1=normal, s2=specular, s3=shadowmap
//custom modifiers:
//PCF(shadowmap)
//CUBEPROJ(projected cubemap)
//SPOT(projected circle
//CUBESHADOW

#if 0 && defined(GL_ARB_texture_gather) && defined(PCF) 
#extension GL_ARB_texture_gather : enable
#endif

#ifdef UPPERLOWER
#define UPPER
#define LOWER
#endif

//if there's no vertex normals known, disable some stuff.
//FIXME: this results in dupe permutations.
#ifdef NOBUMP
#undef SPECULAR
#undef BUMP
#undef OFFSETMAPPING
#endif

#if !defined(TESS_CONTROL_SHADER)
	varying vec2 tcbase;
	varying vec3 lightvector;
	#if defined(VERTEXCOLOURS)
		varying vec4 vc;
	#endif
	#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
		varying vec3 eyevector;
	#endif
	#ifdef REFLECTCUBEMASK
		varying mat3 invsurface;
	#endif
	#if defined(PCF) || defined(CUBE) || defined(SPOT) || defined(ORTHO)
		varying vec4 vtexprojcoord;
	#endif
#endif


#ifdef VERTEX_SHADER
#ifdef TESS
varying vec3 vertex, normal;
#endif
#include "sys/skeletal.h"
// ---- Tremor RPG wind (scripts/tremor_foliage.shader) ----------------------------------------------
// Applied to the model-space position AFTER the skeletal transform (FTE loads gltf meshes as skeletal:
// the node's scale/orientation and mod_gltf_scale are in the bone matrix, so v_position itself is raw
// gltf metres). main() moves w and rebuilds gl_Position from it, so lighting, eye and rtlight vectors
// all use the swayed position.
//   tremor_wind "x y s"     x y = direction the wind blows towards, s = strength (0 = still, 0.25 = default)
//   tremor_wind_speed       time multiplier (1 = normal)
uniform vec3 cvar_tremor_wind;
uniform float cvar_tremor_wind_speed; uniform float cvar_tremor_sway_time; /* cl_wind.qc: this PC's own clock, e_time jumps with the connection */

vec3 tremor_wind(vec3 p)
{
	float str = cvar_tremor_wind.z;
	if (str <= 0.0)
		return p;

	vec3 r0 = m_model[0].xyz;				// entity rotation * uniform scale (no mat3(mat4) in GLSL 1.10)
	vec3 r1 = m_model[1].xyz;
	vec3 r2 = m_model[2].xyz;
	float s2 = max(dot(r0, r0), 1e-6);
	float sc = sqrt(s2);
	vec3 wp = (m_model * vec4(p, 1.0)).xyz;	// world position

	// How high up the tree this vertex is (0 at the base, 1 at the top of tree.glb, ~400 units at scale 1).
	// Lower leaves near the trunk barely move, the crown moves most. A felled tree lies flat, so it stops.
	float hn = (wp.z - e_origin.z) / (400.0 * sc);
	float bend = smoothstep(0.05, 0.95, hn);
	float flut = smoothstep(0.0, 0.5, hn);

	vec2 dir = cvar_tremor_wind.xy;
	float dl = length(dir);
	dir = (dl > 0.001) ? dir / dl : vec2(0.7071, 0.7071);

	float t = cvar_tremor_sway_time * cvar_tremor_wind_speed;
	float ph = dot(e_origin.xy, vec2(0.0123, 0.0171));	// per-tree phase so the forest doesn't move in lockstep

	// Slow sway of the whole crown, mostly leaning downwind, with gusts that come and go.
	float gust = 0.65 + 0.35 * sin(t * 0.37 + ph * 0.7) * sin(t * 0.13 + ph);
	float sway = (0.35 + 0.65 * (0.5 + 0.5 * sin(t * 1.05 + ph))) * gust;
	float side = sin(t * 0.83 + ph * 1.3) * 0.25;		// a little cross-wind wobble
	vec2 lean = dir * sway + vec2(-dir.y, dir.x) * side * gust;

	// Fast, small flutter that differs per leaf cluster.
	float fp = dot(wp, vec3(0.071, 0.053, 0.089));
	vec3 flutter = vec3(sin(t * 5.3 + fp), sin(t * 4.7 + fp * 1.31), sin(t * 6.1 + fp * 0.73));

	vec3 off = vec3(lean * (14.0 * bend), -1.5 * bend * sway)	// world units at scale 1
	         + flutter * (2.2 * flut * gust);
	off *= str * sc;

	// world offset -> model space
	return p + vec3(dot(off, r0), dot(off, r1), dot(off, r2)) / s2;
}
// ----------------------------------------------------------------------------------------------------

void main ()
{
	vec3 n, s, t, w;
	gl_Position = skeletaltransform_wnst(w,n,s,t);
#ifndef MATTE
	w = tremor_wind(w);	// Tremor RPG wind
	gl_Position = fteproject(w);
#endif
n = normalize(n);
s = normalize(s);
t = normalize(t);
	tcbase = v_texcoord;	//pass the texture coords straight through
#ifdef ORTHO
	vec3 lightminusvertex = -(mat3(m_modelinv) * l_lightdirection);
	lightvector.x = dot(lightminusvertex, s.xyz);
	lightvector.y = dot(lightminusvertex, t.xyz);
	lightvector.z = dot(lightminusvertex, n.xyz);
#else
	vec3 lightminusvertex = (m_modelinv * vec4(l_lightposition, 1.0)).xyz - w.xyz;
	#ifdef NOBUMP
		//the only important thing is distance
		lightvector = lightminusvertex;
	#else
		//the light direction relative to the surface normal, for bumpmapping.
		lightvector.x = dot(lightminusvertex, s.xyz);
		lightvector.y = dot(lightminusvertex, t.xyz);
		lightvector.z = dot(lightminusvertex, n.xyz);
	#endif
#endif
#if defined(VERTEXCOLOURS)
	vc = v_colour;
#endif
#if defined(SPECULAR)||defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
	vec3 eyeminusvertex = e_eyepos - w.xyz;
	eyevector.x = dot(eyeminusvertex, s.xyz);
	eyevector.y = dot(eyeminusvertex, t.xyz);
	eyevector.z = dot(eyeminusvertex, n.xyz);
#endif
#ifdef REFLECTCUBEMASK
	invsurface = mat3(v_svector, v_tvector, v_normal);
#endif
#if defined(PCF) || defined(SPOT) || defined(CUBE) || defined(ORTHO)
	//for texture projections/shadowmapping on dlights
	vtexprojcoord = (l_cubematrix * m_model * vec4(w.xyz, 1.0));
#endif

#ifdef TESS
	vertex = w;
	normal = n;
#endif
}
#endif






#if defined(TESS_CONTROL_SHADER)
layout(vertices = 3) out;

in vec3 vertex[];
out vec3 t_vertex[];
in vec3 normal[];
out vec3 t_normal[];
in vec2 tcbase[];
out vec2 t_tcbase[];
in vec3 lightvector[];
out vec3 t_lightvector[];
#if defined(VERTEXCOLOURS)
in vec4 vc[];
out vec4 t_vc[];
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
in vec3 eyevector[];
out vec3 t_eyevector[];
#endif
void main()
{
	//the control shader needs to pass stuff through
#define id gl_InvocationID
	t_vertex[id] = vertex[id];
	t_normal[id] = normal[id];
	t_tcbase[id] = tcbase[id];
	t_lightvector[id] = lightvector[id];
#if defined(VERTEXCOLOURS)
	t_vc[id] = vc[id];
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
	t_eyevector[id] = eyevector[id];
#endif

	gl_TessLevelOuter[0] = float(r_tessellation_level);
	gl_TessLevelOuter[1] = float(r_tessellation_level);
	gl_TessLevelOuter[2] = float(r_tessellation_level);
	gl_TessLevelInner[0] = float(r_tessellation_level);
}
#endif









#if defined(TESS_EVALUATION_SHADER)
layout(triangles) in;

in vec3 t_vertex[];
in vec3 t_normal[];
in vec2 t_tcbase[];
in vec3 t_lightvector[];
#if defined(VERTEXCOLOURS)
in vec4 t_vc[];
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
in vec3 t_eyevector[];
#endif

#define LERP(a) (gl_TessCoord.x*a[0] + gl_TessCoord.y*a[1] + gl_TessCoord.z*a[2])
void main()
{
#define factor 1.0
	tcbase = LERP(t_tcbase);
	vec3 w = LERP(t_vertex);

	vec3 t0 = w - dot(w-t_vertex[0],t_normal[0])*t_normal[0];
	vec3 t1 = w - dot(w-t_vertex[1],t_normal[1])*t_normal[1];
	vec3 t2 = w - dot(w-t_vertex[2],t_normal[2])*t_normal[2];
	w = w*(1.0-factor) + factor*(gl_TessCoord.x*t0+gl_TessCoord.y*t1+gl_TessCoord.z*t2);

#if defined(PCF) || defined(SPOT) || defined(CUBE) || defined(ORTHO)
	//for texture projections/shadowmapping on dlights
	vtexprojcoord = (l_cubematrix * m_model * vec4(w.xyz, 1.0));
#endif

	//FIXME: we should be recalcing these here, instead of just lerping them
	lightvector = LERP(t_lightvector);
#if defined(VERTEXCOLOURS)
	vc = LERP(t_vc);
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
	eyevector = LERP(t_eyevector);
#endif

	gl_Position = fteproject(w);
}
#endif











#ifdef FRAGMENT_SHADER

#include "sys/fog.h"
#include "sys/pcf.h"
#ifdef OFFSETMAPPING
#include "sys/offsetmapping.h"
#endif

#include "sys/pbr.h"

void main ()
{
#ifdef ORTHO
	float colorscale = 1.0;
#else
	float colorscale = max(1.0 - (dot(lightvector, lightvector)/(l_lightradius*l_lightradius)), 0.0);
#endif
#ifdef PCF
	/*filter the light by the shadowmap. logically a boolean, but we allow fractions for softer shadows*/
	colorscale *= ShadowmapFilter(s_shadowmap, vtexprojcoord);
#endif
#if defined(SPOT)
	/*filter the colour by the spotlight. discard anything behind the light so we don't get a mirror image*/
	if (vtexprojcoord.w < 0.0) discard;
	vec2 spot = ((vtexprojcoord.st)/vtexprojcoord.w);
	colorscale*=1.0-(dot(spot,spot));
#endif

//read raw texture samples (offsetmapping munges the tex coords first)
#ifdef OFFSETMAPPING
	vec2 tcoffsetmap = offsetmap(s_normalmap, tcbase, eyevector);
#define tcbase tcoffsetmap
#endif
#if defined(FLAT)
	vec4 bases = vec4(FLAT, FLAT, FLAT, 1.0);
#else
	vec4 bases = texture2D(s_diffuse, tcbase);
	#ifdef VERTEXCOLOURS
		bases.rgb *= bases.a;
	#endif
#endif
#ifdef ALPHATEST
	//Tremor: the leaves are alpha tested, so light only the parts the base pass drew.
	if (!(bases.a ALPHATEST))
		discard;
#endif
#ifdef UPPER
	vec4 uc = texture2D(s_upper, tcbase);
	bases.rgb += uc.rgb*e_uppercolour*uc.a;
#endif
#ifdef LOWER
	vec4 lc = texture2D(s_lower, tcbase);
	bases.rgb += lc.rgb*e_lowercolour*lc.a;
#endif
#if defined(BUMP) || defined(SPECULAR) || defined(REFLECTCUBEMASK) || defined(PBR)
	vec3 bumps = normalize(vec3(texture2D(s_normalmap, tcbase)) - 0.5);
#elif defined(REFLECTCUBEMASK)
	vec3 bumps = vec3(0.0,0.0,1.0);
#endif
#ifdef SPECULAR
	vec4 specs = texture2D(s_specular, tcbase)*factor_spec; // Tremor: match base pass (ORM factor was ignored here)
#endif

	#define dielectricSpecular 0.0	// Tremor (2026-12-26, was 0.04): bark and leaves have no highlight at all, not even a white glint at a flat angle
	#ifdef SPECULAR
		#ifdef ORM	//pbr-style occlusion+roughness+metalness
			#define occlusion specs.r
			#define roughness clamp(max(specs.g, 0.85), 0.04, 1.0) // Tremor foliage: matte leaves, no sun sparkle even if specular tex is black
			#define metalness specs.b
			#define gloss 1.0 //sqrt(1.0-roughness)
			#define ambientrgb (specrgb+col.rgb)
			vec3 specrgb = mix(vec3(dielectricSpecular), bases.rgb, metalness);
			bases.rgb = bases.rgb * (1.0 - dielectricSpecular) * (1.0-metalness);
		#elif defined(SG) //pbr-style specular+glossiness
			//occlusion needs to be baked in. :(
			#define roughness (1.0-specs.a)
			#define gloss specs.a
			#define specrgb specs.rgb
			#define ambientrgb (specs.rgb+col.rgb)
		#else   //blinn-phong
			#define roughness (1.0-specs.a)
			#define gloss specs.a
			#define specrgb specs.rgb
			#define ambientrgb col.rgb
		#endif
	#else
		#define roughness 0.3
		#define specrgb bases.rgb //vec3(dielectricSpecular)
	#endif

#ifdef MATTE
	vec3 diff = bases.rgb * (l_lightcolourscale.x + l_lightcolourscale.y * max(dot(bumps, normalize(lightvector)), 0.0));
#elif defined(PBR)
	vec3 diff = DoPBR(bumps, normalize(eyevector), normalize(lightvector), roughness, bases.rgb, specrgb, l_lightcolourscale);
#else
	vec3 diff;
	#ifdef NOBUMP
		//surface can only support ambient lighting, even for lights that try to avoid it.
		diff = bases.rgb * (l_lightcolourscale.x+l_lightcolourscale.y);
	#else
		vec3 nl = normalize(lightvector);
		#ifdef BUMP
			diff = bases.rgb * (l_lightcolourscale.x + l_lightcolourscale.y * max(dot(bumps, nl), 0.0));
		#else
			//we still do bumpmapping even without bumps to ensure colours are always sane. light.exe does it too.
			diff = bases.rgb * (l_lightcolourscale.x + l_lightcolourscale.y * max(dot(vec3(0.0, 0.0, 1.0), nl), 0.0));
		#endif
	#endif
	#ifdef SPECULAR
		vec3 halfdir = normalize(normalize(eyevector) + nl);
		float spec = pow(max(dot(halfdir, bumps), 0.0), FTE_SPECULAR_EXPONENT * gloss)*float(SPECMUL);
		diff += l_lightcolourscale.z * spec * specrgb;
	#endif
#endif

#ifdef REFLECTCUBEMASK
	vec3 rtc = reflect(-eyevector, bumps);
	rtc = rtc.x*invsurface[0] + rtc.y*invsurface[1] + rtc.z*invsurface[2];
	rtc = (m_model * vec4(rtc.xyz,0.0)).xyz;
	diff += texture2D(s_reflectmask, tcbase).rgb * textureCube(s_reflectcube, rtc).rgb;
#endif

#ifdef CUBE
	/*filter the colour by the cubemap projection*/
	diff *= textureCube(s_projectionmap, vtexprojcoord.xyz).rgb;
#endif

#if defined(PROJECTION)
	/*2d projection, not used*/
//	diff *= texture2d(s_projectionmap, shadowcoord);
#endif
#if defined(occlusion) && !defined(NOOCCLUDE)
	diff *= occlusion;
#endif
#if defined(VERTEXCOLOURS)
	diff *= vc.rgb * vc.a;
#endif

	diff *= colorscale*l_lightcolour;
	gl_FragColor = vec4(fog3additive(diff), 1.0);
}
#endif

