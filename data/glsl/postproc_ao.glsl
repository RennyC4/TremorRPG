!!ver 100 450
!!cvarf r_ssao=0
!!cvarf r_ssao_radius=48
!!cvarf r_ssao_intensity=1.0
!!cvarf r_fog_linear=0
!!cvarf r_fog_exp2=1
!!samps 2
// Tremor RPG: depth-only screen-space ambient occlusion (SSAO / GTAO).
// r_ssao: 0 off, 1 normal SSAO, 2 GTAO (horizon-based, cosine-weighted).
// Normals are reconstructed from depth neighbours, so there is no normal buffer
// dependency; it works identically with GL deferred/forward and Vulkan forward.
// s_t0 = scene colour, s_t1 = scene depth.

uniform float cvar_r_ssao;
uniform float cvar_r_ssao_radius;
uniform float cvar_r_ssao_intensity;
uniform float cvar_r_fog_linear;
uniform float cvar_r_fog_exp2;
uniform vec2 e_sourcesize;
uniform mat4 e_ao_projection;
uniform mat4 e_ao_invprojection;

#include "sys/defs.h"

varying vec2 screenUV;

#ifdef VERTEX_SHADER
void main()
{
	screenUV = v_texcoord;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
#define sourceSize e_sourcesize

vec2 toTexUV(vec2 suv)
{
	return vec2(suv.x, 1.0 - suv.y);
}

vec3 viewPos(vec2 suv)
{
	vec2 uv = toTexUV(suv);
	float d = texture2D(s_t1, uv).r;
	vec2 ndc = vec2(suv.x * 2.0 - 1.0, 1.0 - suv.y * 2.0);
	vec4 p = e_ao_invprojection * vec4(ndc, d * 2.0 - 1.0, 1.0);
	return p.xyz / p.w;
}


float aoFogVisibility(float sceneDepth, vec4 clip)
{
	// Match sys/fog.h so AO fades with the same fog as the scene instead of
	// leaving dark outlines on surfaces that the fog has already swallowed.
	float density = w_fog[1].x;
	if (density <= 0.0)
		return 1.0;
	float fogz = sceneDepth * clip.w;
	float fac;
	if (cvar_r_fog_linear > 0.5)
	{
		float denom = density - w_fog[1].y;
		fac = (abs(denom) > 1e-6) ? (density - fogz) / denom : (fogz <= density ? 1.0 : 0.0);
	}
	else
	{
		float z = max(0.0, density * fogz - w_fog[1].y);
		if (cvar_r_fog_exp2 > 0.5)
			z *= z;
		fac = exp2(-(z * 1.442695));
	}
	float alpha = clamp(w_fog[0].a, 0.0, 1.0);
	fac = (1.0 - alpha) + clamp(fac, 0.0, 1.0) * alpha;
	return clamp(fac, 0.0, 1.0);
}

vec3 reconstructNormal(vec2 suv, vec3 P)
{
	vec2 px = 1.0 / max(sourceSize, vec2(1.0));
	vec3 L = viewPos(suv - vec2(px.x, 0.0));
	vec3 R = viewPos(suv + vec2(px.x, 0.0));
	vec3 U = viewPos(suv - vec2(0.0, px.y));
	vec3 D = viewPos(suv + vec2(0.0, px.y));
	vec3 dx = (abs(L.z - P.z) < abs(R.z - P.z)) ? (P - L) : (R - P);
	vec3 dy = (abs(U.z - P.z) < abs(D.z - P.z)) ? (P - U) : (D - P);
	vec3 n = cross(dx, dy);
	float l = length(n);
	if (l < 1e-6)
		return vec3(0.0, 0.0, 1.0);
	n /= l;
	if (dot(n, P) > 0.0)
		n = -n;
	return n;
}

float computeAO(vec2 suv, vec3 P, vec3 N, float gate)
{
	float radius = max(cvar_r_ssao_radius, 1.0);
	vec2 px = 1.0 / max(sourceSize, vec2(1.0));
	vec2 centerPx = suv * sourceSize;

	// Project the world-space radius through the saved camera projection so the
	// screen-space search radius tracks perspective (and works for ortho too).
	vec4 c0 = e_ao_projection * vec4(P, 1.0);
	vec4 cR = e_ao_projection * vec4(P + N * radius, 1.0);
	float radiusPx;
	if (abs(c0.w) < 1e-5 || abs(cR.w) < 1e-5 || c0.w <= 0.0 || cR.w <= 0.0)
		radiusPx = 16.0;
	else
	{
		vec2 ndc0 = c0.xy / c0.w;
		vec2 ndcR = cR.xy / cR.w;
		vec2 s0 = vec2(ndc0.x * 0.5 + 0.5, 0.5 - ndc0.y * 0.5);
		vec2 sR = vec2(ndcR.x * 0.5 + 0.5, 0.5 - ndcR.y * 0.5);
		radiusPx = length((sR - s0) * sourceSize);
	}
	float maxPx = min(sourceSize.x, sourceSize.y) * 0.25;
	if (!(radiusPx > 0.0))
		radiusPx = 16.0;
	radiusPx = clamp(radiusPx, 2.0, maxPx);
	vec2 centerUV = suv;
	vec2 centerScreen = centerPx;

	float intensity = clamp(cvar_r_ssao_intensity, 0.0, 2.0) * clamp(gate, 0.0, 1.0);
	if (intensity <= 0.0)
		return 1.0;

	if (cvar_r_ssao < 1.5)
	{
		// Normal SSAO: sample a golden-angle spiral around the pixel and compare
		// each reconstructed neighbour with the tangent plane at P.
		const int SSAO_SAMPLES = 12;
		float occ = 0.0;
		for (int i = 0; i < SSAO_SAMPLES; i++)
		{
			float fi = float(i);
			float ang = fi * 2.39996323;
			float rr = sqrt((fi + 0.5) / float(SSAO_SAMPLES)) * radiusPx;
			vec2 suv2 = centerUV + vec2(cos(ang), sin(ang)) * rr * px;
			if (suv2.x < 0.0 || suv2.x > 1.0 || suv2.y < 0.0 || suv2.y > 1.0)
				continue;
			vec2 uv2 = toTexUV(suv2);
			float d2 = texture2D(s_t1, uv2).r;
			if (d2 >= 0.9999)
				continue;
			vec3 Q = viewPos(suv2);
			vec3 delta = Q - P;
			float dist = length(delta);
			if (dist <= 0.001 || dist > radius)
				continue;
			float nd = dot(N, delta / dist);
			if (nd <= 0.03)
				continue;
			float falloff = 1.0 - dist / radius;
			occ += (nd - 0.03) * falloff;
		}
		float ao = clamp(1.0 - occ * (1.6 / float(SSAO_SAMPLES)) * intensity, 0.20, 1.0);
		return ao;
	}
	else
	{
		// GTAO: integrate cosine-weighted hemisphere visibility from the horizon
		// found along several screen-space slices, both directions per slice.
		const int SLICES = 6;
		const int STEPS = 5;
		float avg = 0.0;
		for (int s = 0; s < SLICES; s++)
		{
			float phi = (float(s) + 0.5) * (3.14159265 / float(SLICES));
			vec2 dir = vec2(cos(phi), sin(phi));
			float sinPos = 0.0;
			float sinNeg = 0.0;
			for (int i = 1; i <= STEPS; i++)
			{
				float off = radiusPx * (float(i) / float(STEPS));
				vec2 dpx = dir * off;
				for (int side = 0; side < 2; side++)
				{
					vec2 suv2 = centerUV + dpx * px * ((side == 0) ? 1.0 : -1.0);
					if (suv2.x < 0.0 || suv2.x > 1.0 || suv2.y < 0.0 || suv2.y > 1.0)
						continue;
					vec2 uv2 = toTexUV(suv2);
					float d2 = texture2D(s_t1, uv2).r;
					if (d2 >= 0.9999)
						continue;
					vec3 Q = viewPos(suv2);
					vec3 delta = Q - P;
					float dist = length(delta);
					if (dist <= 0.001 || dist > radius)
						continue;
					float nd = dot(N, delta);
					float td = sqrt(max(0.0, dist * dist - nd * nd));
					if (nd <= 0.0 || td <= 1e-4)
						continue;
					float sinH = nd / sqrt(nd * nd + td * td);
					float fade = 1.0 - smoothstep(0.72 * radius, radius, dist);
					sinH *= fade;
					if (side == 0)
						sinPos = max(sinPos, sinH);
					else
						sinNeg = max(sinNeg, sinH);
				}
			}
			avg += 0.5 * (sinPos + sinNeg);
		}
		avg /= float(SLICES);
		float ao = clamp(1.0 - avg * 0.95 * intensity, 0.12, 1.0);
		return ao;
	}
}

void main()
{
	vec2 uv = toTexUV(screenUV);
	vec4 col = texture2D(s_t0, uv);
	// Grass writes a zero alpha marker in its normal pass: leave it untouched
	// here; it gets its shadows from the sun shadow map instead.
	if (col.a < 0.5)
	{
		gl_FragColor = vec4(col.rgb, 1.0);
		return;
	}
	float d = texture2D(s_t1, uv).r;
	if (d >= 0.9999 || d <= 0.00001)
	{
		gl_FragColor = col;
		return;
	}
	vec3 P = viewPos(screenUV);
	float fog = aoFogVisibility(d, e_ao_projection * vec4(P, 1.0));
	float gate = fog * fog;
	if (gate <= 0.01)
	{
		gl_FragColor = vec4(col.rgb, 1.0);
		return;
	}
	vec3 N = reconstructNormal(screenUV, P);
	float ao = computeAO(screenUV, P, N, gate);
	gl_FragColor = vec4(col.rgb * ao, 1.0);
}
#endif
