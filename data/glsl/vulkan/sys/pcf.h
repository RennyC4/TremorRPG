// Vulkan PCF shadowmap helpers, matching FTE's Vulkan rtlight shadow filtering.
#if !defined(PCF) && !defined(FAKESHADOWS)
#define ShadowmapFilter(smap,proj) 1.0
#else
vec3 ShadowmapCoord(vec4 cubeproj)
{
#if defined(SPOT)
	return ((cubeproj.yxz-vec3(0.0,0.0,0.015))/cubeproj.w + vec3(1.0,-1.0,1.0)) * vec3(0.5,-0.5,0.5);
#elif defined(ORTHO) || defined(FAKESHADOWS)
	// Vulkan's fteproject flips clip-space Y when rendering, so the depth map is
	// mirrored vertically relative to the CPU-side projection matrix. Flip Y here
	// to sample the texel that was actually rasterised for this world position.
	vec3 coord = ((cubeproj.xyz-vec3(0.0,0.0,0.015))/cubeproj.w + vec3(1.0,1.0,1.0)) * vec3(0.5,0.5,0.5);
	coord.y = 1.0 - coord.y;
	return coord;
#else
	vec3 dir = abs(cubeproj.xyz);
	vec3 t = cubeproj.xyz;
	float ma = dir.z;
	vec3 axis = vec3(0.5/3.0, 0.5/2.0, 0.5);
	if (dir.x > ma)
	{
		ma = dir.x;
		t = cubeproj.zyx;
		axis.x = 0.5;
	}
	if (dir.y > ma)
	{
		ma = dir.y;
		t = cubeproj.xzy;
		axis.x = 2.5/3.0;
	}
	if (t.z > 0.0)
	{
		axis.y = 1.5/2.0;
		t.z = -t.z;
	}
	return axis + ((l_shadowmapproj.xyz*t.xyz + vec3(0.0,0.0,l_shadowmapproj.w)) / -t.z);
#endif
}
float ShadowmapFilter(sampler2DShadow smap, vec4 cubeproj)
{
	vec3 shadowcoord = ShadowmapCoord(cubeproj);
	#define dosamp(x,y) texture(smap, shadowcoord.xyz + (vec3(x,y,0.0)*l_shadowmapscale.xyx))
	float s = 0.0;
	s += dosamp(-1.0, -1.0);
	s += dosamp(-1.0, 0.0);
	s += dosamp(-1.0, 1.0);
	s += dosamp(0.0, -1.0);
	s += dosamp(0.0, 0.0);
	s += dosamp(0.0, 1.0);
	s += dosamp(1.0, -1.0);
	s += dosamp(1.0, 0.0);
	s += dosamp(1.0, 1.0);
	#undef dosamp
	s /= 9.0;
#if defined(FAKESHADOWS) || defined(ORTHO)
	float d = shadowcoord.z;
	d = max(d, shadowcoord.x);
	d = max(d, 1.0-shadowcoord.x);
	d = max(d, shadowcoord.y);
	d = max(d, 1.0-shadowcoord.y);
	if (d > 0.7)
		s = mix(s, 1.0, min(1.0, 10.0*(d-0.7)));
#endif
#ifdef FAKESHADOWS
	s = s*0.5+0.5;
#endif
	return s;
}
#endif
