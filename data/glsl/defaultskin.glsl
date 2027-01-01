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
!!cvardf gl_affinemodels=0
!!cvardf r_tessellation_level=5
!!samps !EIGHTBIT diffuse normalmap specular fullbright upper lower reflectmask reflectcube
!!samps =EIGHTBIT paletted 1
!!samps =OCCLUDE occlusion
!!samps =USE_TRANSMISSION transmission	//only .r valid, multiplier for factor_transmission
!!samps =USE_VOLUME thickness			//only .g valid, multiplier for factor_volume_thickness, combined with factor_volume_rgb+factor_volume_distance(average distance travelled in metres)
!!samps =USE_CLEARCOAT clearcoat
!!samps =USE_CLEARCOATROUGH clearcoatrough
!!samps =USE_CLEARCOATNORMAL clearcoatnormal
!!samps =USE_SHEENCOLOR sheencolor
!!samps =USE_SHEENROUGH sheenrough
!!samps =USE_SPECULARCOLOR specularcolor
!!samps =USE_SPECULARSTRENGTH specularstrength
!!samps =USE_ANISOTROPY anisotropy
!!samps =USE_IRIDESCENCE iridescence
!!samps =USE_IRIDESCENCETHICK iridescencethick
!!samps =USE_DIFFUSETRANSMISSION diffusetransmission
!!samps =USE_DIFFUSETRANSMISSIONCOLOR diffusetransmissioncolor
!!samps =FAKESHADOWS shadowmap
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

#include "sys/defs.h"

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
affine varying vec2 tc1;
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
	tc1 = v_lmcoord;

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
affine in vec2 tc1[];
affine out vec2 t_tc1[];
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
	t_tc1[id] = tc1[id];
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
affine in vec2 t_tc1[];
affine out vec2 tc1;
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
	tc1 = LERP(t_tc1);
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

	gl_Position = m_modelviewprojection * vec4(w,1.0);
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
affine varying vec2 tc1;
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

#ifndef NORMSCALE
#define NORMSCALE 1.0
#endif
#ifndef BASEOX
#define BASEOX 0.0
#define BASEOY 0.0
#define BASESX 1.0
#define BASESY 1.0
#define BASEROT 0.0
#define BASET 0
#endif
#ifndef NORMOX
#define NORMOX 0.0
#define NORMOY 0.0
#define NORMSX 1.0
#define NORMSY 1.0
#define NORMROT 0.0
#define NORMT 0
#endif
#ifndef SPECOX
#define SPECOX 0.0
#define SPECOY 0.0
#define SPECSX 1.0
#define SPECSY 1.0
#define SPECROT 0.0
#define SPECT 0
#endif
#ifndef OCCOX
#define OCCOX 0.0
#define OCCOY 0.0
#define OCCSX 1.0
#define OCCSY 1.0
#define OCCROT 0.0
#define OCCT 0
#endif
#ifndef EMITOX
#define EMITOX 0.0
#define EMITOY 0.0
#define EMITSX 1.0
#define EMITSY 1.0
#define EMITROT 0.0
#define EMITT 0
#endif
#ifndef TRANOX
#define TRANOX 0.0
#define TRANOY 0.0
#define TRANSX 1.0
#define TRANSY 1.0
#define TRANROT 0.0
#define TRANT 0
#endif
#ifndef THICKOX
#define THICKOX 0.0
#define THICKOY 0.0
#define THICKSX 1.0
#define THICKSY 1.0
#define THICKROT 0.0
#define THICKT 0
#endif
#ifndef COATOX
#define COATOX 0.0
#define COATOY 0.0
#define COATSX 1.0
#define COATSY 1.0
#define COATROT 0.0
#define COATT 0
#endif
#ifndef COATROX
#define COATROX 0.0
#define COATROY 0.0
#define COATRSX 1.0
#define COATRSY 1.0
#define COATRROT 0.0
#define COATRT 0
#endif
#ifndef COATNOX
#define COATNOX 0.0
#define COATNOY 0.0
#define COATNSX 1.0
#define COATNSY 1.0
#define COATNROT 0.0
#define COATNT 0
#endif
#ifndef SHEENCOX
#define SHEENCOX 0.0
#define SHEENCOY 0.0
#define SHEENCSX 1.0
#define SHEENCSY 1.0
#define SHEENCROT 0.0
#define SHEENCT 0
#endif
#ifndef SHEENROX
#define SHEENROX 0.0
#define SHEENROY 0.0
#define SHEENRSX 1.0
#define SHEENRSY 1.0
#define SHEENRROT 0.0
#define SHEENRT 0
#endif
#ifndef SPECCOX
#define SPECCOX 0.0
#define SPECCOY 0.0
#define SPECCSX 1.0
#define SPECCSY 1.0
#define SPECCROT 0.0
#define SPECCT 0
#endif
#ifndef SPECSOX
#define SPECSOX 0.0
#define SPECSOY 0.0
#define SPECSSX 1.0
#define SPECSSY 1.0
#define SPECSROT 0.0
#define SPECST 0
#endif
#ifndef ANISOX
#define ANISOX 0.0
#define ANISOY 0.0
#define ANISSX 1.0
#define ANISSY 1.0
#define ANISROT 0.0
#define ANIST 0
#endif
#ifndef IRIDOX
#define IRIDOX 0.0
#define IRIDOY 0.0
#define IRIDSX 1.0
#define IRIDSY 1.0
#define IRIDROT 0.0
#define IRIDT 0
#endif
#ifndef IRIDTOX
#define IRIDTOX 0.0
#define IRIDTOY 0.0
#define IRIDTSX 1.0
#define IRIDTSY 1.0
#define IRIDTROT 0.0
#define IRIDTT 0
#endif
#ifndef DIFFTOX
#define DIFFTOX 0.0
#define DIFFTOY 0.0
#define DIFFTSX 1.0
#define DIFFTSY 1.0
#define DIFFTROT 0.0
#define DIFFTT 0
#endif
#ifndef DIFFCOX
#define DIFFCOX 0.0
#define DIFFCOY 0.0
#define DIFFCSX 1.0
#define DIFFCSY 1.0
#define DIFFCROT 0.0
#define DIFFCT 0
#endif

vec2 gltf_uv(vec2 uv0, vec2 uv1, int set, float ox, float oy, float sx, float sy, float rot)
{
	vec2 uv = (set == 1) ? uv1 : uv0;
	float c = cos(rot);
	float s = sin(rot);
	uv *= vec2(sx, sy);
	return vec2(uv.x*c - uv.y*s, uv.x*s + uv.y*c) + vec2(ox, oy);
}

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


void main ()
{
	vec4 col, sp;

	vec2 uv_base = gltf_uv(tc, tc1, BASET, BASEOX, BASEOY, BASESX, BASESY, BASEROT);
	vec2 uv_norm = gltf_uv(tc, tc1, NORMT, NORMOX, NORMOY, NORMSX, NORMSY, NORMROT);
	vec2 uv_spec = gltf_uv(tc, tc1, SPECT, SPECOX, SPECOY, SPECSX, SPECSY, SPECROT);
	vec2 uv_occ = gltf_uv(tc, tc1, OCCT, OCCOX, OCCOY, OCCSX, OCCSY, OCCROT);
	vec2 uv_emit = gltf_uv(tc, tc1, EMITT, EMITOX, EMITOY, EMITSX, EMITSY, EMITROT);
	vec2 uv_trans = gltf_uv(tc, tc1, TRANT, TRANOX, TRANOY, TRANSX, TRANSY, TRANROT);
	vec2 uv_thick = gltf_uv(tc, tc1, THICKT, THICKOX, THICKOY, THICKSX, THICKSY, THICKROT);
	vec2 uv_coat = gltf_uv(tc, tc1, COATT, COATOX, COATOY, COATSX, COATSY, COATROT);
	vec2 uv_coatr = gltf_uv(tc, tc1, COATRT, COATROX, COATROY, COATRSX, COATRSY, COATRROT);
	vec2 uv_coatn = gltf_uv(tc, tc1, COATNT, COATNOX, COATNOY, COATNSX, COATNSY, COATNROT);
	vec2 uv_sheenc = gltf_uv(tc, tc1, SHEENCT, SHEENCOX, SHEENCOY, SHEENCSX, SHEENCSY, SHEENCROT);
	vec2 uv_sheenr = gltf_uv(tc, tc1, SHEENRT, SHEENROX, SHEENROY, SHEENRSX, SHEENRSY, SHEENRROT);
	vec2 uv_specc = gltf_uv(tc, tc1, SPECCT, SPECCOX, SPECCOY, SPECCSX, SPECCSY, SPECCROT);
	vec2 uv_specs = gltf_uv(tc, tc1, SPECST, SPECSOX, SPECSOY, SPECSSX, SPECSSY, SPECSROT);
	vec2 uv_aniso = gltf_uv(tc, tc1, ANIST, ANISOX, ANISOY, ANISSX, ANISSY, ANISROT);
	vec2 uv_irid = gltf_uv(tc, tc1, IRIDT, IRIDOX, IRIDOY, IRIDSX, IRIDSY, IRIDROT);
	vec2 uv_iridt = gltf_uv(tc, tc1, IRIDTT, IRIDTOX, IRIDTOY, IRIDTSX, IRIDTSY, IRIDTROT);
	vec2 uv_difft = gltf_uv(tc, tc1, DIFFTT, DIFFTOX, DIFFTOY, DIFFTSX, DIFFTSY, DIFFTROT);
	vec2 uv_diffc = gltf_uv(tc, tc1, DIFFCT, DIFFCOX, DIFFCOY, DIFFCSX, DIFFCSY, DIFFCROT);
#ifdef OFFSETMAPPING
	uv_base = offsetmap(s_normalmap, uv_norm, eyevector);
#endif

#ifdef EIGHTBIT
	vec3 lightlev = light.rgb;
	//FIXME: with this extra flag, half the permutations are redundant.
	lightlev *= 0.5;	//counter the fact that the colourmap contains overbright values and logically ranges from 0 to 2 intead of to 1.
	float pal = texture2D(s_paletted, uv_base).r;	//the palette index. hopefully not interpolated.
//	lightlev -= 1.0 / 128.0;	//software rendering appears to round down, so make sure we favour the lower values instead of rounding to the nearest
	col.r = texture2D(s_colourmap, vec2(pal, 1.0-lightlev.r)).r;	//do 3 lookups. this is to cope with lit files, would be a waste to not support those.
	col.g = texture2D(s_colourmap, vec2(pal, 1.0-lightlev.g)).g;	//its not very softwarey, but re-palettizing is ugly.
	col.b = texture2D(s_colourmap, vec2(pal, 1.0-lightlev.b)).b;	//without lits, it should be identical.
	col.a = (pal<1.0)?light.a:0.0;
#else
	col = texture2D(s_diffuse, uv_base);
	#ifdef UPPER
		vec4 uc = texture2D(s_upper, uv_base);
		col.rgb += uc.rgb*e_uppercolour*uc.a;
	#endif
	#ifdef LOWER
		vec4 lc = texture2D(s_lower, uv_base);
		col.rgb += lc.rgb*e_lowercolour*lc.a;
	#endif

	col *= factor_base;

    #ifndef IOR
        #define IOR 1.5 //Index Of Reflection.
    #endif
    #define dielectricSpecular pow(((IOR - 1.0)/(IOR + 1.0)),2.0)
	#ifdef SPECULAR
		vec4 specs = texture2D(s_specular, uv_spec)*factor_spec;
		#ifdef ORM
			#define occlusion specs.r
			#define roughness clamp(specs.g, 0.04, 1.0)
			#define metalness clamp(specs.b, 0.0, 1.0)
			#define gloss 1.0 //sqrt(1.0-roughness)
			vec3 specColorFactor = factor_specular.rgb;
			#ifdef USE_SPECULARCOLOR
				specColorFactor *= texture2D(s_specularcolor, uv_specc).rgb;
			#endif
			float specStrength = factor_specular.a;
			#ifdef USE_SPECULARSTRENGTH
				specStrength *= texture2D(s_specularstrength, uv_specs).a;
			#endif
			specStrength = clamp(specStrength, 0.0, 1.0);
			vec3 dielectricF0 = min(vec3(dielectricSpecular) * specColorFactor, vec3(1.0)) * specStrength;
			float dielectricMax = max(max(dielectricF0.r, dielectricF0.g), dielectricF0.b);
			vec3 specrgb = mix(dielectricF0, col.rgb, metalness);
			col.rgb = col.rgb * (1.0 - metalness) * (1.0 - dielectricMax);
			#define ambientrgb (specrgb+col.rgb)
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
			vec3 ntex = texture2D(s_normalmap, uv_norm).rgb*2.0 - 1.0;
			ntex.xy *= NORMSCALE;
			vec3 bumps = normalize(invsurface * ntex);
		#else	//stay in tangentspace
			vec3 ntex = texture2D(s_normalmap, uv_norm).rgb*2.0 - 1.0;
			ntex.xy *= NORMSCALE;
			vec3 bumps = normalize(ntex);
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
		vec3 pbrrgb;
		float pbrrough = roughness;
		{
			#ifdef ORM
				float anisoStrength = factor_clearcoat.a;
				#ifdef USE_ANISOTROPY
					vec4 atex = texture2D(s_anisotropy, uv_aniso);
					vec2 adir = atex.rg * 2.0 - 1.0;
					anisoStrength *= atex.b;
					//approximate anisotropic lobe by slightly modulating roughness along the texture direction
					pbrrough = clamp(pbrrough + anisoStrength * 0.08 * abs(adir.x + adir.y), 0.04, 1.0);
				#endif
			#endif
			pbrrgb = DoPBR(bumps, normalize(eyevector), -e_light_dir, pbrrough, col.rgb, specrgb, vec3(0.0,1.0,1.0));
		}
		#ifdef ORM
			//KHR_materials_clearcoat
			float coat = factor_clearcoat.x;
			float coatRough = factor_clearcoat.y;
			#ifdef USE_CLEARCOAT
				coat *= texture2D(s_clearcoat, uv_coat).r;
			#endif
			#ifdef USE_CLEARCOATROUGH
				coatRough *= texture2D(s_clearcoatrough, uv_coatr).g;
			#endif
			if (coat > 0.0)
			{
				vec3 coatNormal = bumps;
				#ifdef USE_CLEARCOATNORMAL
					vec3 cnt = texture2D(s_clearcoatnormal, uv_coatn).xyz*2.0 - 1.0;
					cnt.xy *= factor_clearcoat.z;
					coatNormal = normalize(invsurface * cnt);
				#endif
				pbrrgb += coat * DoPBR(coatNormal, normalize(eyevector), -e_light_dir, clamp(coatRough, 0.04, 1.0), vec3(0.0), vec3(0.04), vec3(0.0,0.0,1.0));
			}
			//KHR_materials_sheen
			vec3 sheenColor = factor_sheen.gba;
			float sheenRough = factor_sheen.r;
			#ifdef USE_SHEENCOLOR
				sheenColor *= texture2D(s_sheencolor, uv_sheenc).rgb;
			#endif
			#ifdef USE_SHEENROUGH
				sheenRough *= texture2D(s_sheenrough, uv_sheenr).a;
			#endif
			if (max(max(sheenColor.r, sheenColor.g), sheenColor.b) > 0.0)
				pbrrgb += DoSheen(bumps, normalize(eyevector), -e_light_dir, clamp(sheenRough, 0.0, 1.0), sheenColor, vec3(0.0,1.0,1.0));
			//KHR_materials_iridescence (cheap thin-film hue approximation)
			float irid = factor_iridescence.x;
			#ifdef USE_IRIDESCENCE
				irid *= texture2D(s_iridescence, uv_irid).r;
			#endif
			if (irid > 0.0)
			{
				float thick = factor_iridescence.w;
				#ifdef USE_IRIDESCENCETHICK
					thick = mix(factor_iridescence.z, factor_iridescence.w, texture2D(s_iridescencethick, uv_iridt).g);
				#endif
				float phase = thick * 0.015 * factor_iridescence.y * (1.0 + dot(bumps, normalize(eyevector)));
				vec3 iridColor = vec3(0.5 + 0.5*cos(phase), 0.5 + 0.5*cos(phase + 2.094), 0.5 + 0.5*cos(phase + 4.189));
				pbrrgb *= mix(vec3(1.0), iridColor * 2.0, irid);
			}
		#endif
		col.rgb = pbrrgb*e_light_mul + e_light_ambient*.25*ambientrgb;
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
		col.rgb += texture2D(s_reflectmask, uv_base).rgb * textureCube(s_reflectcube, rtc).rgb;
	#endif

#ifdef OCCLUDE
	col.rgb *= texture2D(s_occlusion, uv_occ).r;	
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

	#ifdef FULLBRIGHT
		vec4 fb = texture2D(s_fullbright, uv_emit);
//		col.rgb = mix(col.rgb, fb.rgb, fb.a);
		col.rgb += fb.rgb * fb.a * e_glowmod.rgb * factor_emit.rgb;
	#endif
#endif

#if defined(USE_TRANSMISSION) && defined(PBR)
	{
		float trans = clamp(factor_transmission, 0.0, 1.0);
		#if defined(ORM) && defined(metalness)
			trans *= clamp(1.0 - metalness, 0.0, 1.0);
		#endif
		if (trans > 0.0)
		{
			#ifdef USE_VOLUME
				float thick = factor_volume_thickness * texture2D(s_thickness, uv_thick).g;
				vec3 atten = vec3(1.0);
				if (factor_volume_distance > 0.0001 && factor_volume_distance < 1.0e30)
				{
					float depth = thick / max(abs(dot(normalize(bumps), normalize(eyevector))), 0.001);
					atten = pow(clamp(factor_volume_rgb, 0.001, 1.0), vec3(depth / factor_volume_distance));
				}
				col.rgb *= mix(vec3(1.0), atten, trans);
			#endif
			col.a *= 1.0 - trans;
		}
	}
#endif
#if (defined(USE_DIFFUSETRANSMISSION) || defined(USE_DIFFUSETRANSMISSIONCOLOR)) && defined(PBR)
	{
		float dtrans = clamp(factor_diffusetransmission.x, 0.0, 1.0);
		#ifdef USE_DIFFUSETRANSMISSION
			dtrans *= texture2D(s_diffusetransmission, uv_difft).a;
		#endif
		vec3 dcolor = factor_diffusetransmission.yzw;
		#ifdef USE_DIFFUSETRANSMISSIONCOLOR
			dcolor *= texture2D(s_diffusetransmissioncolor, uv_diffc).rgb;
		#endif
		if (dtrans > 0.0)
		{
			col.rgb = mix(col.rgb, col.rgb * dcolor, dtrans);
			col.a *= 1.0 - dtrans;
		}
	}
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

