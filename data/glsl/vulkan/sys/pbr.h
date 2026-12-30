// Vulkan PBR helper functions, ported from FTE's GL SL sys/pbr.h
#ifdef PBR
const float PI = 3.141592653589793;
vec3 diffuse_pbr(vec3 diffuseColor)
{
	return diffuseColor / PI;
}
vec3 specularReflection(vec3 reflectance0, vec3 reflectance90, float VdotH)
{
	return reflectance0 + (reflectance90 - reflectance0) * pow(clamp(1.0 - VdotH, 0.0, 1.0), 5.0);
}
float geometricOcclusion(float NdotL, float NdotV, float r)
{
	float attenuationL = 2.0 * NdotL / (NdotL + sqrt(r * r + (1.0 - r * r) * (NdotL * NdotL)));
	float attenuationV = 2.0 * NdotV / (NdotV + sqrt(r * r + (1.0 - r * r) * (NdotV * NdotV)));
	return attenuationL * attenuationV;
}
float microfacetDistribution(float alphaRoughness, float NdotH)
{
	float roughnessSq = alphaRoughness * alphaRoughness;
	float f = (NdotH * roughnessSq - NdotH) * NdotH + 1.0;
	return roughnessSq / (PI * f * f);
}
vec3 DoPBR(vec3 n, vec3 v, vec3 l, float perceptualRoughness, vec3 diffuseColor, vec3 specularColor, vec3 scales)
{
	float reflectance = max(max(specularColor.r, specularColor.g), specularColor.b);
	float alphaRoughness = perceptualRoughness * perceptualRoughness;
	float reflectance90 = clamp(reflectance * 25.0, 0.0, 1.0);
	vec3 specularEnvironmentR0 = specularColor.rgb;
	vec3 specularEnvironmentR90 = vec3(1.0, 1.0, 1.0) * reflectance90;
	vec3 h = normalize(l+v);
	vec3 reflection = -normalize(reflect(v, n));
	float NdotL = clamp(dot(n, l), 0.001, 1.0);
	float NdotV = clamp(abs(dot(n, v)), 0.001, 1.0);
	float NdotH = clamp(dot(n, h), 0.0, 1.0);
	float LdotH = clamp(dot(l, h), 0.0, 1.0);
	float VdotH = clamp(dot(v, h), 0.0, 1.0);
	vec3 F = specularReflection(specularEnvironmentR0, specularEnvironmentR90, VdotH);
	float G = geometricOcclusion(NdotL, NdotV, alphaRoughness);
	float D = microfacetDistribution(alphaRoughness, NdotH);
	vec3 diffuseContrib = (1.0 - F) * diffuse_pbr(diffuseColor) * scales.y;
	vec3 specContrib = F * G * D / (4.0 * NdotL * NdotV) * scales.z;
	return NdotL * (diffuseContrib + specContrib);
}
vec3 DoSheen(vec3 n, vec3 v, vec3 l, float sheenRoughness, vec3 sheenColor, vec3 scales)
{
	float NdotL = clamp(dot(n,l), 0.001, 1.0);
	float NdotV = clamp(abs(dot(n,v)), 0.001, 1.0);
	vec3 h = normalize(l+v);
	float NdotH = clamp(dot(n,h), 0.0, 1.0);
	float alpha = max(sheenRoughness*sheenRoughness, 0.0001);
	float inv_r = 1.0 / alpha;
	float cos2h = NdotH * NdotH;
	float sin2h = max(1.0 - cos2h, 0.0001);
	float D = (2.0 + inv_r) * pow(sin2h, inv_r * 0.5) / (2.0 * PI);
	float vis = 1.0 / (4.0 * (NdotL + NdotV - NdotL * NdotV));
	return NdotL * sheenColor * D * vis * scales.z;
}
#endif
