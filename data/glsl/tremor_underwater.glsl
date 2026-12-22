!!ver 100 450
!!samps scene=0
!!cvarf tremor_underwater_amt=0
!!cvarf tremor_underwater_wet=0
!!cvarf tremor_underwater_aspect=1.777
!!cvar3f tremor_water_light=1 1 1

// Underwater screen effect (scripts/tremor_underwater.shader), drawn by cl_water.qc
// (Underwater_Draw) as one fullscreen 2D quad over the finished 3D view, before the HUD.
//
// Metal Gear Solid 2 style, in the order it reads on screen:
//  - the whole view wobbles: two slow sine layers bend the $currentrender sample, stronger
//    towards the edges than the middle (MGS2's distortion is a lens, not a uniform shift)
//  - a slight blur (5 taps) so nothing underwater is ever quite sharp
//  - a teal grade: desaturated, reds eaten first, tinted by the time-of-day water light so
//    night and the mines pool stay dark instead of glowing tropical
//  - caustic shimmer and a light gradient from above, vignette darkening the corners
//  - a few procedural bubbles rising past the camera
//  - after surfacing (tremor_underwater_wet, fed by cl_water.qc): camera droplets that bend
//    the sample inside each drop, catch a bright rim, and streak downwards as they fade
//
// tremor_underwater_amt is the eased 0..1 submersion (times the tremor_underwater strength
// cvar, so 2 = strong); it is also the quad's alpha, so easing it in/out cross-fades the
// whole effect. The wet droplets draw at their own alpha once the amt has gone.

#include "sys/defs.h"

uniform float cvar_tremor_underwater_amt;
uniform float cvar_tremor_underwater_wet;
uniform float cvar_tremor_underwater_aspect;
uniform vec3 cvar_tremor_water_light;

varying vec2 tc;	// 0..1 across the screen, origin bottom-left ($currentrender UV)

#ifdef VERTEX_SHADER
void main ()
{
	tc = v_texcoord.st;
	gl_Position = ftetransform();
}
#endif

#ifdef FRAGMENT_SHADER
float uw_hash (vec2 p)
{
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main ()
{
	float amt = clamp(cvar_tremor_underwater_amt, 0.0, 1.0);
	float wet = clamp(cvar_tremor_underwater_wet, 0.0, 1.0);
	float t = e_time;
	vec2 uv = tc;
	vec2 centred = uv - 0.5;
	centred.x *= cvar_tremor_underwater_aspect;
	float edge = clamp(length(centred) * 1.35, 0.0, 1.0);	// 0 middle .. 1 corners

	// ---- wobble: two sine layers, lens-weighted -------------------------------------------
	vec2 off;
	off.x = sin(uv.y * 26.0 + t * 1.6) + 0.6 * sin(uv.y * 57.0 - t * 2.2);
	off.y = cos(uv.x * 22.0 - t * 1.25) + 0.6 * cos((uv.x + uv.y) * 39.0 + t * 1.85);
	off *= 0.0021 * amt * (0.35 + 0.65 * edge);

	// ---- camera droplets (surfacing): cells of drops bending the sample --------------------
	float drop_rim = 0.0;
	if (wet > 0.003)
	{
		vec2 grid = vec2(14.0 * cvar_tremor_underwater_aspect, 14.0);
		vec2 cell = floor(uv * grid);
		vec2 f = fract(uv * grid) - 0.5;
		float h = uw_hash(cell);
		// each drop sits at a hashed spot in its cell and slides down as the lens dries
		vec2 dp = vec2(h - 0.5, uw_hash(cell + 19.0) - 0.5) * 0.55;
		dp.y -= (1.0 - wet) * 0.35 * step(0.55, h);	// the bigger drops run first
		vec2 d = (f - dp) * vec2(1.0, 1.0 + 1.6 * (1.0 - wet) * step(0.55, h));	// streaking
		float r = length(d);
		float rad = 0.10 + 0.16 * h;
		float drop = 1.0 - smoothstep(rad * 0.75, rad, r);
		drop *= step(0.35, h);				// only some cells hold a drop
		off += d * drop * 0.055 * wet;			// the drop is a little lens
		drop_rim = drop * smoothstep(rad * 0.45, rad * 0.95, r) * wet;
	}

	vec2 suv = clamp(uv + off, vec2(0.002), vec2(0.998));

	// ---- slight blur: centre + 4 taps, radius grows with submersion ------------------------
	vec2 b = vec2(0.0016, 0.0024) * amt;
	vec3 col = texture2D(s_scene, suv).rgb * 0.36;
	col += texture2D(s_scene, clamp(suv + vec2(b.x, 0.0), vec2(0.002), vec2(0.998))).rgb * 0.16;
	col += texture2D(s_scene, clamp(suv - vec2(b.x, 0.0), vec2(0.002), vec2(0.998))).rgb * 0.16;
	col += texture2D(s_scene, clamp(suv + vec2(0.0, b.y), vec2(0.002), vec2(0.998))).rgb * 0.16;
	col += texture2D(s_scene, clamp(suv - vec2(0.0, b.y), vec2(0.002), vec2(0.998))).rgb * 0.16;

	// ---- teal grade -------------------------------------------------------------------------
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 graded = mix(col, vec3(lum), 0.28);			// desaturate
	graded *= vec3(0.55, 0.92, 1.02);			// reds eaten first
	vec3 deep = vec3(0.035, 0.20, 0.24) * cvar_tremor_water_light;
	graded = mix(graded, deep + lum * vec3(0.10, 0.42, 0.46) * cvar_tremor_water_light, 0.38);
	col = mix(col, graded, amt);

	// ---- light from above: gradient + caustic shimmer ---------------------------------------
	float caustic = sin(uv.x * 34.0 + t * 1.1 + sin(uv.y * 21.0 - t * 0.7) * 2.2)
		* sin(uv.y * 27.0 - t * 0.9 + sin(uv.x * 17.0 + t * 0.6) * 2.2);
	caustic = pow(max(caustic, 0.0), 3.0);
	float fromabove = smoothstep(0.15, 1.0, uv.y);
	col += vec3(0.35, 0.75, 0.80) * cvar_tremor_water_light
		* (caustic * 0.10 + fromabove * 0.045) * amt;

	// ---- bubbles rising past the camera ------------------------------------------------------
	{
		vec2 grid = vec2(9.0 * cvar_tremor_underwater_aspect, 9.0);
		vec2 p = uv * grid;
		p.y -= t * 0.55;				// rise
		vec2 cell = floor(p);
		vec2 f = fract(p) - 0.5;
		float h = uw_hash(cell + 7.0);
		vec2 bp = vec2(h - 0.5, uw_hash(cell + 31.0) - 0.5) * 0.6;
		bp.x += sin(t * 2.4 + h * 40.0) * 0.05;		// wobble on the way up
		float r = length(f - bp);
		float rad = 0.045 + 0.075 * h;
		float ring = smoothstep(rad, rad * 0.72, r) * smoothstep(rad * 0.30, rad * 0.72, r);
		float glint = smoothstep(rad * 0.55, 0.0, length(f - bp - vec2(-rad * 0.35, rad * 0.35)));
		col += vec3(0.75, 0.95, 1.0) * (ring * 0.20 + glint * 0.30)
			* step(0.62, h) * amt * cvar_tremor_water_light;
	}

	// ---- vignette + droplet rims --------------------------------------------------------------
	col *= 1.0 - edge * edge * 0.38 * amt;
	col += vec3(0.65, 0.85, 0.95) * drop_rim * 0.35;

	gl_FragColor = vec4(col, max(amt, wet * 0.9));
}
#endif
