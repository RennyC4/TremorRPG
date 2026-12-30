// Vulkan PCF shadowmap helpers, matching FTE's Vulkan rtlight shadow filtering.
#if !defined(PCF) && !defined(FAKESHADOWS)
#define ShadowmapFilter(smap,proj) 1.0
#else
vec3 ShadowmapCoord(vec4 cubeproj)
{
#if defined(SPOT)
	return ((cubeproj.yxz-vec3(0.0,0.0,0.015))/cubeproj.w + vec3(1.0,-1.0,1.0)) * vec3(0.5,-0.5,0.5);
#elif defined(ORTHO) || defined(FAKESHADOWS)
	return ((cubeproj.xyz-vec3(0.0,0.0,0.015))/cubeproj.w + vec3(1.0,1.0,1.0)) * vec3(0.5,0.5,0.5);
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
	return s/9.0;
}
#endif
