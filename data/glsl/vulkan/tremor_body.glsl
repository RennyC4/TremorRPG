!!ver 100 150
!!permu TESS
!!permu FULLBRIGHT
!!permu UPPERLOWER
!!permu FRAMEBLEND
!!permu SKELETAL
!!permu FOG
!!permu BUMP
!!permu REFLECTCUBEMASK
!!permu FAKESHADOWS
!!cvarf r_glsl_offsetmapping_scale
!!cvarf gl_specular
!!cvarf r_shadows_active=0
!!samps !EIGHTBIT diffuse normalmap specular fullbright upper lower reflectmask reflectcube
!!samps =EIGHTBIT paletted 1
!!samps =OCCLUDE occlusion
!!samps =USE_TRANSMISSION transmission	//only .r valid, multiplier for factor_transmission
!!samps =USE_VOLUME thickness			//only .g valid, multiplier for factor_volume_thickness, combined with factor_volume_rgb+factor_volume_distance(average distance travelled in metres)
!!samps =FAKESHADOWS shadowmap
!!samps bmask=1
//!!permu VC			// adds rgba vertex colour multipliers
//!!permu SPECULAR		// auto-added when gl_specular>0
//!!permu OFFSETMAPPING	// auto-added when r_glsl_offsetmapping is set
//!!permu NONORMALS		// states that there's no normals available, which affects lighting.
//!!permu ORM			// specularmap is r:Occlusion, g:Roughness, b:Metalness
//!!permu SG			// specularmap is rgb:F0, a:Roughness (instead of exponent)
//!!permu PBR			// an attempt at pbr logic (enabled from ORM or SG)
//!!permu NOOCCLUDE		// ignores the use of ORM's occlusion... yeah, stupid.
//!!permu OCCLUDE		// use an explicit occlusion texturemap (separate from roughness+metalness).
//!!permu EIGHTBIT		// uses software-style paletted colourmap lookups
//!!permu ALPHATEST		// if defined, this is the required alpha level (more versatile than doing it at the q3shader level)

// Tremor RPG: FTE's defaultskin.glsl with the skin / hair recolour (BODYTINT) added. Used by scripts/tremor_body.shader.
// Everything outside the marked BODYTINT / Tremor RPG parts is FTE's file unchanged.

#include "sys/defs.h"
// Trekker RPG material factors (matching scripts/tremor_body.shader / tremor_foliage.shader)
#define factor_base vec4(1.0, 1.0, 1.0, 1.0)
#define factor_spec vec4(1.0, 0.75, 0.0, 1.0)
#define factor_emit vec4(0.0, 0.0, 0.0, 1.0)


//standard shader used for models.
//must support skeletal and 2-way vertex blending or Bad Things Will Happen.
//the vertex shader is responsible for calculating lighting values.

#if gl_affinemodels==1 && __VERSION__ >= 130 && !defined(GL_ES)
#define affine noperspective
#else
#define affine
#endif

#if defined(ORM) || defined(SG)
	#define PBR
#endif

#ifdef NONORMALS	//lots of things need normals to work properly. make sure nothing breaks simply because they added an extra texture.
	#undef BUMP
	#undef SPECULAR
	#undef OFFSETMAPPING
	#undef REFLECTCUBEMASK
#endif




#ifdef VERTEX_SHADER
#include "sys/skeletal.h"

affine varying vec2 tc;
varying vec4 light;
#ifdef FAKESHADOWS
varying vec4 vshadowcoord;
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
varying vec3 eyevector;
#endif
#if defined(PBR)||defined(REFLECTCUBEMASK)
	varying mat3 invsurface;
#endif
#ifdef TESS
varying vec3 vertex;
varying vec3 normal;
#endif

void main ()
{
	light.rgba = vec4(e_light_ambient, 1.0);

#ifdef NONORMALS
	vec3 n, w;
	gl_Position = skeletaltransform_w(w);
	n = vec3(0.0);
#else
	vec3 n, s, t, w;
	gl_Position = skeletaltransform_wnst(w,n,s,t);
	n = normalize(n);
	s = normalize(s);
	t = normalize(t);
	#ifndef PBR
		#ifdef EIGHTBIT
			//doesn't darken in the shade, only gets brighter in the light (overbrighting)
			light.rgb += max(0.0,dot(n,e_light_dir)) * e_light_mul;
		#else
			//_DOES_ get darker in the shade, despite the light not lighting it at all....
			float d = dot(n,e_light_dir);
			if (d < 0.0)
				d *= 13.0/44.0;	//a wtfery factor to approximate glquake's anorm_dots.h
			light.rgb += d * e_light_mul;
		#endif
	#else
		light.rgb = vec3(1.0);
	#endif
#endif

#if defined(SPECULAR)||defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
	vec3 eyeminusvertex = e_eyepos - w.xyz;
	eyevector.x = dot(eyeminusvertex, s.xyz);
	eyevector.y = dot(eyeminusvertex, t.xyz);
	eyevector.z = dot(eyeminusvertex, n.xyz);
#endif
#if defined(PBR) || defined(REFLECTCUBEMASK)
	invsurface = mat3(s, t, n);
#endif

	tc = v_texcoord;

#ifdef VC
	light *= v_colour;
#endif

//FIXME: Software rendering imitation should possibly push out normals by half a pixel or something to approximate software's over-estimation of distant model sizes (small models are drawn using JUST their verticies using the nearest pixel, which results in larger meshes)

#ifdef FAKESHADOWS
	vshadowcoord = l_cubematrix * m_model * vec4(w, 1.0);
#endif
#ifdef TESS
	normal = n;
	vertex = w;
#endif
}
#endif










#if defined(TESS_CONTROL_SHADER)
layout(vertices = 3) out;

in vec3 vertex[];
out vec3 t_vertex[];
in vec3 normal[];
out vec3 t_normal[];
affine in vec2 tc[];
affine out vec2 t_tc[];
in vec4 light[];
out vec4 t_light[];
#ifdef FAKESHADOWS
in vec4 vshadowcoord[];
out vec4 t_vshadowcoord[];
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
in vec3 eyevector[];
out vec3 t_eyevector[];
#endif
#ifdef REFLECTCUBEMASK
in mat3 invsurface[];
out mat3 t_invsurface[];
#endif
void main()
{
	//the control shader needs to pass stuff through
#define id gl_InvocationID
	t_vertex[id] = vertex[id];
	t_normal[id] = normal[id];
	t_tc[id] = tc[id];
	t_light[id] = light[id];
#ifdef FAKESHADOWS
	t_vshadowcoord[id] = vshadowcoord[id];
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
	t_eyevector[id] = eyevector[id];
#endif
#ifdef REFLECTCUBEMASK
	t_invsurface[id][0] = invsurface[id][0];
	t_invsurface[id][1] = invsurface[id][1];
	t_invsurface[id][2] = invsurface[id][2];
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
affine in vec2 t_tc[];
affine out vec2 tc;
in vec4 t_light[];
out vec4 light;
#ifdef FAKESHADOWS
in vec4 t_vshadowcoord[];
out vec4 vshadowcoord;
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
in vec3 t_eyevector[];
out vec3 eyevector;
#endif
#ifdef REFLECTCUBEMASK
in mat3 t_invsurface[];
out mat3 invsurface;
#endif

#define LERP(a) (gl_TessCoord.x*a[0] + gl_TessCoord.y*a[1] + gl_TessCoord.z*a[2])
void main()
{
#define factor 1.0
	tc = LERP(t_tc);
	vec3 w = LERP(t_vertex);

	vec3 t0 = w - dot(w-t_vertex[0],t_normal[0])*t_normal[0];
	vec3 t1 = w - dot(w-t_vertex[1],t_normal[1])*t_normal[1];
	vec3 t2 = w - dot(w-t_vertex[2],t_normal[2])*t_normal[2];
	w = w*(1.0-factor) + factor*(gl_TessCoord.x*t0+gl_TessCoord.y*t1+gl_TessCoord.z*t2);

	//FIXME: we should be recalcing these here, instead of just lerping them
	light = LERP(t_light);
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
	eyevector = LERP(t_eyevector);
#endif
#ifdef REFLECTCUBEMASK
	invsurface[0] = LERP(t_invsurface[0]);
	invsurface[1] = LERP(t_invsurface[1]);
	invsurface[2] = LERP(t_invsurface[2]);
#endif

	gl_Position = fteproject(w);
#ifdef FAKESHADOWS
	vshadowcoord = l_cubematrix * m_model * vec4(w, 1.0);
#endif
}
#endif










#ifdef FRAGMENT_SHADER

#include "sys/fog.h"
#ifdef FAKESHADOWS
#include "sys/pcf.h"
#endif

#if defined(SPECULAR)
uniform float cvar_gl_specular;
#endif

#ifdef OFFSETMAPPING
#include "sys/offsetmapping.h"
#endif

#ifdef EIGHTBIT
#define s_colourmap s_t0
#endif

affine varying vec2 tc;
varying vec4 light;
#ifdef FAKESHADOWS
varying vec4 vshadowcoord;
#endif
#if defined(SPECULAR) || defined(OFFSETMAPPING) || defined(REFLECTCUBEMASK) || defined(PBR)
varying vec3 eyevector;
#endif
#if defined(PBR) || defined(REFLECTCUBEMASK)
	varying mat3 invsurface;
#endif

#ifdef PBR
#include "sys/pbr.h"
#if 0
vec3 getIBLContribution(PBRInfo pbrInputs, vec3 n, vec3 reflection)
{
    float mipCount = 9.0; // resolution of 512x512
    float lod = (pbrInputs.perceptualRoughness * mipCount);
    // retrieve a scale and bias to F0. See [1], Figure 3
    vec3 brdf = texture2D(u_brdfLUT, vec2(pbrInputs.NdotV, 1.0 - pbrInputs.perceptualRoughness)).rgb;
    vec3 diffuseLight = textureCube(u_DiffuseEnvSampler, n).rgb;

#ifdef USE_TEX_LOD
    vec3 specularLight = textureCubeLodEXT(u_SpecularEnvSampler, reflection, lod).rgb;
#else
    vec3 specularLight = textureCube(u_SpecularEnvSampler, reflection).rgb;
#endif

    vec3 diffuse = diffuseLight * pbrInputs.diffuseColor;
    vec3 specular = specularLight * (pbrInputs.specularColor * brdf.x + brdf.y);

    // For presentation, this allows us to disable IBL terms
    diffuse *= u_ScaleIBLAmbient.x;
    specular *= u_ScaleIBLAmbient.y;

    return diffuse + specular;
}
#endif
#endif


#ifdef BODYTINT
// ---- Tremor RPG skin / hair colour (scripts/tremor_body.shader) --------------------------------------
// e_glowmod.x = skin index + 1, .y = hair index + 1, .z = eye index + 1 (QC: Appearance_Glowmod). 1 = natural = unchanged.
// bmask (script pass 1) is R = skin, G = hair, B = iris, baked by dev/tools/appearance/body_mask_bake.py.
// Skin keeps the painted detail by scaling the target colour with texel / average skin colour, hair with
// its brightness relative to the average hair brightness.
#ifdef FEMALE
#define BODY_SKINREF vec3(0.6400, 0.4900, 0.4000)
#define BODY_HAIRLUM 0.5108
#else
#define BODY_SKINREF vec3(0.7710, 0.5372, 0.4431)
#define BODY_HAIRLUM 0.0337
#endif
vec3 body_skin(float i)
{
	if (i < 1.5) return vec3(0.930, 0.800, 0.720);	// 1 Porcelain
	if (i < 2.5) return vec3(0.880, 0.700, 0.600);	// 2 Fair
	if (i < 3.5) return vec3(0.820, 0.630, 0.510);	// 3 Light
	if (i < 4.5) return vec3(0.790, 0.580, 0.400);	// 4 Golden
	if (i < 5.5) return vec3(0.700, 0.490, 0.350);	// 5 Tan
	if (i < 6.5) return vec3(0.620, 0.470, 0.310);	// 6 Olive
	if (i < 7.5) return vec3(0.570, 0.380, 0.260);	// 7 Bronze
	if (i < 8.5) return vec3(0.500, 0.320, 0.220);	// 8 Copper
	if (i < 9.5) return vec3(0.400, 0.260, 0.180);	// 9 Brown
	if (i < 10.5) return vec3(0.300, 0.190, 0.140);	// 10 Dark
	if (i < 11.5) return vec3(0.220, 0.140, 0.110);	// 11 Ebony
	return vec3(0.220, 0.140, 0.110);
}

vec3 body_hair(float i)
{
	if (i < 1.5) return vec3(0.050, 0.045, 0.045);	// 1 Black
	if (i < 2.5) return vec3(0.160, 0.100, 0.070);	// 2 Dark Brown
	if (i < 3.5) return vec3(0.280, 0.170, 0.100);	// 3 Brown
	if (i < 4.5) return vec3(0.380, 0.210, 0.110);	// 4 Chestnut
	if (i < 5.5) return vec3(0.450, 0.180, 0.100);	// 5 Auburn
	if (i < 6.5) return vec3(0.620, 0.270, 0.100);	// 6 Ginger
	if (i < 7.5) return vec3(0.720, 0.400, 0.240);	// 7 Strawberry
	if (i < 8.5) return vec3(0.500, 0.360, 0.180);	// 8 Golden Brown
	if (i < 9.5) return vec3(0.600, 0.460, 0.240);	// 9 Dark Blond
	if (i < 10.5) return vec3(0.800, 0.670, 0.380);	// 10 Blond
	if (i < 11.5) return vec3(0.920, 0.870, 0.740);	// 11 Platinum
	if (i < 12.5) return vec3(0.550, 0.550, 0.560);	// 12 Grey
	if (i < 13.5) return vec3(0.900, 0.900, 0.920);	// 13 White
	if (i < 14.5) return vec3(0.120, 0.170, 0.380);	// 14 Midnight Blue
	if (i < 15.5) return vec3(0.550, 0.080, 0.100);	// 15 Crimson
	return vec3(0.550, 0.080, 0.100);
}

#ifndef CLOTHDYE
#ifdef FEMALE
#define BODY_EYELUM 0.3771
#else
#define BODY_EYELUM 0.4605
#endif
vec3 body_eye(float i)
{
	if (i < 1.5) return vec3(0.160, 0.100, 0.070);	// 1 Dark Brown
	if (i < 2.5) return vec3(0.320, 0.200, 0.120);	// 2 Brown
	if (i < 3.5) return vec3(0.560, 0.370, 0.160);	// 3 Amber
	if (i < 4.5) return vec3(0.420, 0.360, 0.200);	// 4 Hazel
	if (i < 5.5) return vec3(0.300, 0.430, 0.260);	// 5 Green
	if (i < 6.5) return vec3(0.170, 0.480, 0.330);	// 6 Emerald
	if (i < 7.5) return vec3(0.200, 0.460, 0.480);	// 7 Teal
	if (i < 8.5) return vec3(0.220, 0.360, 0.580);	// 8 Blue
	if (i < 9.5) return vec3(0.500, 0.660, 0.760);	// 9 Ice Blue
	if (i < 10.5) return vec3(0.470, 0.500, 0.530);	// 10 Grey
	if (i < 11.5) return vec3(0.430, 0.310, 0.570);	// 11 Violet
	return vec3(0.430, 0.310, 0.570);
}
#endif

#ifdef CLOTHDYE
// Townsfolk (scripts/tremor_folk.shader): the blue channel of the mask is a garment painted in grey, e_glowmod.z = dye index + 1
vec3 body_dye(float i)
{
	if (i < 0.5) return vec3(0.62, 0.56, 0.46);	// 0 Undyed
	if (i < 1.5) return vec3(0.52, 0.17, 0.14);	// 1 Madder
	if (i < 2.5) return vec3(0.17, 0.28, 0.44);	// 2 Woad
	if (i < 3.5) return vec3(0.28, 0.36, 0.18);	// 3 Moss
	if (i < 4.5) return vec3(0.34, 0.22, 0.13);	// 4 Walnut
	if (i < 5.5) return vec3(0.62, 0.44, 0.15);	// 5 Mustard
	if (i < 6.5) return vec3(0.36, 0.18, 0.30);	// 6 Plum
	if (i < 7.5) return vec3(0.13, 0.36, 0.36);	// 7 Teal
	if (i < 8.5) return vec3(0.34, 0.38, 0.43);	// 8 Slate
	if (i < 9.5) return vec3(0.56, 0.28, 0.12);	// 9 Rust
	if (i < 10.5) return vec3(0.12, 0.26, 0.17);	// 10 Forest
	if (i < 11.5) return vec3(0.60, 0.36, 0.36);	// 11 Rose
	if (i < 12.5) return vec3(0.76, 0.70, 0.58);	// 12 Cream
	if (i < 13.5) return vec3(0.17, 0.17, 0.18);	// 13 Charcoal
	return vec3(0.62, 0.56, 0.46);
}
#endif

#define BODY_NIGHT
vec3 body_glow = vec3(0.0);	// light of its own: the eyes of the Nightborn, added after the lighting
vec3 body_recolour(vec3 c, vec2 uv)
{
#ifdef HAIRONLY
	vec3 m = vec3(0.0, 1.0, 0.0);	// a hair style model (scripts/tremor_hair.shader): all of it is hair, no mask
#else
	vec4 mk = texture2D(s_bmask, uv);
	vec3 m = mk.rgb;
#endif
	// Steepen the soft mask ramp (boundary stays at 0.5): edge texels fully recolour, clothes/eyes protected.
	m.r = smoothstep(0.25, 0.75, m.r);
	m.g = smoothstep(0.25, 0.75, m.g);
	// v2: exclusive weights, and both colours from the original texel (hair luminance used to
	// read the already skin-recoloured colour, tinting hair edges with the skin colour).
	float tot = m.r + m.g;
	if (tot > 1.0) { m.r /= tot; m.g /= tot; }
	vec3 orig = c;
#ifdef CLOTHDYE
	c = mix(c, min(body_dye(floor(e_glowmod.z + 0.5) - 1.0) * dot(orig, vec3(0.2126, 0.7152, 0.0722)) * 1.99, vec3(1.0)), smoothstep(0.25, 0.75, m.b));
#endif
#ifndef CLOTHDYE
	// Iris: the target colour with the painted light and dark (pupil, limbal ring, glint) kept around it. Not steepened:
	// the iris is a few texels wide and needs its soft edge.
	float ei = floor(e_glowmod.z + 0.5) - 1.0;
	float nb = floor(ei / 64.0);	// QC Vamp_EyeFlag: 1 pale with fever, 2 one of the Nightborn, 3 a thirsty one
	ei -= nb * 64.0;
	if (ei > 0.5 && m.b > 0.0)
	{
		float l = dot(orig, vec3(0.2126, 0.7152, 0.0722));
		c = mix(c, min(body_eye(ei) * clamp(l / BODY_EYELUM, 0.15, 2.0), vec3(1.0)), m.b);
	}
#endif
	float si = floor(e_glowmod.x + 0.5) - 1.0;
	float hi = floor(e_glowmod.y + 0.5) - 1.0;
	if (si > 0.5 && m.r > 0.0)
	{
		vec3 k = clamp(pow(orig / BODY_SKINREF, vec3(0.5)), 0.55, 1.3);   // v2: compressed detail gain; painted chest is ~1.4x face brightness and clipped pale tones to white
		c = mix(c, min(body_skin(si) * k, vec3(1.0)), m.r);
	}
	if (hi > 0.5 && m.g > 0.0)
	{
		float l = dot(orig, vec3(0.2126, 0.7152, 0.0722));
		float k = clamp(pow(max(l, 0.004) / BODY_HAIRLUM, 0.45), 0.4, 1.6);   // v2: gentler hair detail (male near-black hair hit both clamps)
		c = mix(c, min(body_hair(hi) * k, vec3(1.0)), m.g);
	}
#if !defined(CLOTHDYE) && !defined(HAIRONLY)
	if (nb > 0.5)
	{
		// the warmth leaves the skin: light skin turns to wax, dark skin to ash
		float gl = dot(c, vec3(0.2126, 0.7152, 0.0722));
		vec3 wax = mix(gl * vec3(0.96, 1.0, 1.07), vec3(0.72, 0.75, 0.82), 0.28);
		c = mix(c, wax, m.r * (nb < 1.5 ? 0.42 : 0.74));
		if (nb > 1.5)
		{
			// alpha of the mask (dev/tools/dusk/make_vampire_mask.py): 1..0.5 rings round the eyes and dark lips, below that the teeth
			float dk = clamp((1.0 - mk.a) * 2.0, 0.0, 1.0) * (1.0 - m.b);
			c *= mix(vec3(1.0), vec3(0.46, 0.25, 0.30), dk);
			c = mix(c, vec3(0.94, 0.92, 0.85), clamp(1.0 - mk.a * 2.0, 0.0, 1.0));
			float il = dot(orig, vec3(0.2126, 0.7152, 0.0722)) / BODY_EYELUM;
			c = mix(c, vec3(0.70, 0.05, 0.03) * clamp(il * il, 0.10, 1.7), m.b);
			body_glow = (nb < 2.5 ? vec3(0.34, 0.02, 0.01) : vec3(0.95, 0.17, 0.05)) * m.b * clamp(il * il, 0.15, 1.6);
		}
	}
#endif
	return c;
}
// ----------------------------------------------------------------------------------------------------
#endif

void main ()
{
	vec4 col, sp;

#ifdef OFFSETMAPPING
	vec2 tcoffsetmap = offsetmap(s_normalmap, tc, eyevector);
#define tc tcoffsetmap
#endif

#ifdef EIGHTBIT
	vec3 lightlev = light.rgb;
	//FIXME: with this extra flag, half the permutations are redundant.
	lightlev *= 0.5;	//counter the fact that the colourmap contains overbright values and logically ranges from 0 to 2 intead of to 1.
	float pal = texture2D(s_paletted, tc).r;	//the palette index. hopefully not interpolated.
//	lightlev -= 1.0 / 128.0;	//software rendering appears to round down, so make sure we favour the lower values instead of rounding to the nearest
	col.r = texture2D(s_colourmap, vec2(pal, 1.0-lightlev.r)).r;	//do 3 lookups. this is to cope with lit files, would be a waste to not support those.
	col.g = texture2D(s_colourmap, vec2(pal, 1.0-lightlev.g)).g;	//its not very softwarey, but re-palettizing is ugly.
	col.b = texture2D(s_colourmap, vec2(pal, 1.0-lightlev.b)).b;	//without lits, it should be identical.
	col.a = (pal<1.0)?light.a:0.0;
#else
	col = texture2D(s_diffuse, tc);
#ifdef BODYTINT
	col.rgb = body_recolour(col.rgb, tc);	// Tremor RPG
#endif
#ifdef HAIRONLY
	if (col.a < 0.5) discard;	// between the strands
	col.a = 1.0;
#endif
	#ifdef UPPER
		vec4 uc = texture2D(s_upper, tc);
		col.rgb += uc.rgb*e_uppercolour*uc.a;
	#endif
	#ifdef LOWER
		vec4 lc = texture2D(s_lower, tc);
		col.rgb += lc.rgb*e_lowercolour*lc.a;
	#endif

	col *= factor_base;

    #ifndef IOR
        #define IOR 1.5 //Index Of Reflection.
    #endif
    #define dielectricSpecular pow(((IOR - 1.0)/(IOR + 1.0)),2.0)
	#ifdef SPECULAR
		vec4 specs = texture2D(s_specular, tc)*factor_spec;
		#ifdef ORM
			#define occlusion specs.r
			#define roughness clamp(specs.g, 0.04, 1.0)
			#define metalness specs.b
			#define gloss 1.0 //sqrt(1.0-roughness)
			#define ambientrgb (specrgb+col.rgb)
			vec3 specrgb = mix(vec3(dielectricSpecular), col.rgb, metalness);
			col.rgb = col.rgb * (1.0 - dielectricSpecular) * (1.0-metalness);
		#elif defined(SG) //pbr-style specular+glossiness, without occlusion
			//occlusion needs to be baked in. :(
			#define roughness (1.0-specs.a)
			#define gloss (specs.a)
			#define specrgb specs.rgb
			#define ambientrgb (specrgb+col.rgb)
		#else	//blinn-phong
			#define roughness (1.0-specs.a)
			#define gloss specs.a
			#define specrgb specs.rgb
			#define ambientrgb col.rgb
		#endif
	#else
		#define roughness 0.3
		#define specrgb vec3(1.0) //vec3(dielectricSpecular)
		#define ambientrgb col.rgb
	#endif

	#ifdef BUMP
		#ifdef PBR	//to modelspace
			vec3 bumps = normalize(invsurface * (texture2D(s_normalmap, tc).rgb*2.0 - 1.0));
		#else	//stay in tangentspace
			vec3 bumps = normalize(vec3(texture2D(s_normalmap, tc)) - 0.5);
		#endif
	#else
		#ifdef PBR	//to modelspace
			#define bumps normalize(invsurface[2])
		#else	//tangent space
			#define bumps vec3(0.0, 0.0, 1.0)
		#endif
	#endif

	#ifdef PBR
		//move everything to model space
		col.rgb = DoPBR(bumps, normalize(eyevector), -e_light_dir, roughness, col.rgb, specrgb, vec3(0.0,1.0,1.0))*e_light_mul + e_light_ambient*.25*ambientrgb;
	#elif defined(gloss)
		vec3 halfdir = normalize(normalize(eyevector) - e_light_dir);
		float specmag = pow(max(dot(halfdir, bumps), 0.0), FTE_SPECULAR_EXPONENT * gloss);
		col.rgb += FTE_SPECULAR_MULTIPLIER * specmag * specrgb;
	#endif

	#ifdef REFLECTCUBEMASK
		vec3 rtc = reflect(-eyevector, bumps);
		#ifndef PBR
			rtc = rtc.x*invsurface[0] + rtc.y*invsurface[1] + rtc.z*invsurface[2];
		#endif
		rtc = (m_model * vec4(rtc.xyz,0.0)).xyz;
		col.rgb += texture2D(s_reflectmask, tc).rgb * textureCube(s_reflectcube, rtc).rgb;
	#endif

#ifdef OCCLUDE
	col.rgb *= texture2D(s_occlusion, tc).r;	
#elif defined(occlusion) && !defined(NOOCCLUDE)
	col.rgb *= occlusion;
#endif
	col *= light * e_colourident;
#ifdef FAKESHADOWS
#ifdef TREMOR_RUNTIME_SHADOWS
	if (cvar_r_shadows_active > 0.5)
#endif
		col.rgb *= ShadowmapFilter(s_shadowmap, vshadowcoord);
#endif
#ifdef BODY_NIGHT
	col.rgb += body_glow;	// Tremor RPG: eyes that burn
#endif

	#ifdef FULLBRIGHT
		vec4 fb = texture2D(s_fullbright, tc);
//		col.rgb = mix(col.rgb, fb.rgb, fb.a);
		col.rgb += fb.rgb * fb.a * e_glowmod.rgb * factor_emit.rgb;
	#elif defined(PBR)
		col.rgb += e_glowmod.rgb * factor_emit.rgb;
	#endif
#endif

#ifdef ALPHATEST
    if (!(col.a ALPHATEST))
        discard;
#elif defined(MASK)
	#if defined(MASKLT)
		if (col.a < MASK)
			discard;
	#else
		if (col.a >= MASK)
			discard;
	#endif
    col.a = 1.0;    //alpha blending AND alpha testing usually looks stupid, plus it screws up our fog.
#endif

	gl_FragColor = fog4(col);
}
#endif

