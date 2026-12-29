#!/usr/bin/env python3
"""Writes glsl/tremor_body.glsl and glsl/tremor_body_rtlight.glsl from FTE's own defaultskin.glsl / rtlight.glsl
(engine/shaders/glsl in the FTE source; tremor_foliage*.glsl are the same files plus wind).

Usage: python3 make_body_shaders.py <fte engine/shaders/glsl dir> <data/glsl out dir>

The only changes to FTE's files are:
  * a BODYTINT permutation with one extra texture (bmask, pass 1 of the script shader = textures/tremor_body_mask_*.png:
    R = skin, G = hair) and the recolour code right after the diffuse texture is read;
  * the palette (BODY_SKIN / BODY_HAIR below), which MUST match Appearance_SkinRGB / Appearance_HairRGB in enums.qc
    (dev/tools/appearance/check_palette.py compares the two);
  * FEMALE selects the reference colours of the female body texture.
Which colours a player uses arrives in e_glowmod (.glowmod of the entity): x = skin index + 1, y = hair index + 1.
An entity without .glowmod has (1,1,1) = skin 0, hair 0 = the original look, so every other model is untouched.
"""
import sys, os, re

# index 0 is "natural" (the texture as painted) and has no entry here
SKIN = [  # name, r, g, b  (average colour of the skin; the painted detail is kept around it)
    ("Porcelain", .93, .80, .72), ("Fair", .88, .70, .60), ("Light", .82, .63, .51), ("Golden", .79, .58, .40),
    ("Tan", .70, .49, .35), ("Olive", .62, .47, .31), ("Bronze", .57, .38, .26), ("Copper", .50, .32, .22),
    ("Brown", .40, .26, .18), ("Dark", .30, .19, .14), ("Ebony", .22, .14, .11)]
HAIR = [
    ("Black", .050, .045, .045), ("Dark Brown", .16, .10, .07), ("Brown", .28, .17, .10), ("Chestnut", .38, .21, .11),
    ("Auburn", .45, .18, .10), ("Ginger", .62, .27, .10), ("Strawberry", .72, .40, .24), ("Golden Brown", .50, .36, .18),
    ("Dark Blond", .60, .46, .24), ("Blond", .80, .67, .38), ("Platinum", .92, .87, .74), ("Grey", .55, .55, .56),
    ("White", .90, .90, .92), ("Midnight Blue", .12, .17, .38), ("Crimson", .55, .08, .10)]
EYES = [  # average colour of the iris; the painted pupil, ring and glint are kept around it
    ("Dark Brown", .16, .10, .07), ("Brown", .32, .20, .12), ("Amber", .56, .37, .16), ("Hazel", .42, .36, .20),
    ("Green", .30, .43, .26), ("Emerald", .17, .48, .33), ("Teal", .20, .46, .48), ("Blue", .22, .36, .58),
    ("Ice Blue", .50, .66, .76), ("Grey", .47, .50, .53), ("Violet", .43, .31, .57)]
# colour of the painted iris without its pupil (cleanup_v7/clean.py IRIS)
EYEREF = {'m': (.420, .470, .485), 'f': (.365, .385, .335)}
# measured on the shipped player_m / player_f textures, only the masked texels (cleanup_v7/lids.py prints them). The female skin
# value sits between her face (darker) and her neck and arms, so neither clips on pale or dark tones
SKINREF = {'m': (0.7710, 0.5372, 0.4431), 'f': (0.6400, 0.4900, 0.4000)}
HAIRLUM = {'m': 0.0337, 'f': 0.5108}

def chain(fn, table):
    out = ["vec3 %s(float i)\n{" % fn]
    for k, (n, r, g, b) in enumerate(table):
        out.append("\tif (i < %.1f) return vec3(%.3f, %.3f, %.3f);\t// %d %s" % (k + 1.5, r, g, b, k + 1, n))
    n, r, g, b = table[-1]
    out.append("\treturn vec3(%.3f, %.3f, %.3f);\n}" % (r, g, b))
    return "\n".join(out)

CODE = """
// ---- Tremor RPG skin / hair colour (scripts/tremor_body.shader) --------------------------------------
// e_glowmod.x = skin index + 1, .y = hair index + 1, .z = eye index + 1 (QC: Appearance_Glowmod). 1 = natural = unchanged.
// bmask (script pass 1) is R = skin, G = hair, B = iris, baked by dev/tools/appearance/body_mask_bake.py.
// Skin keeps the painted detail by scaling the target colour with texel / average skin colour, hair with
// its brightness relative to the average hair brightness.
#ifdef FEMALE
#define BODY_SKINREF vec3(%(sf)s)
#define BODY_HAIRLUM %(hf)s
#else
#define BODY_SKINREF vec3(%(sm)s)
#define BODY_HAIRLUM %(hm)s
#endif
%(skin)s

%(hair)s

#ifndef CLOTHDYE
#ifdef FEMALE
#define BODY_EYELUM %(ef)s
#else
#define BODY_EYELUM %(em)s
#endif
%(eyes)s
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
"""

def lum(c): return .2126 * c[0] + .7152 * c[1] + .0722 * c[2]

def fmt(v): return "%.4f, %.4f, %.4f" % v

def build(src, kind):
    s = open(src, 'rb').read().decode('utf-8').replace('\r\n', '\n')
    code = CODE % dict(sf=fmt(SKINREF['f']), sm=fmt(SKINREF['m']), hf="%.4f" % HAIRLUM['f'], hm="%.4f" % HAIRLUM['m'],
                       eyes=chain("body_eye", EYES), ef="%.4f" % lum(EYEREF['f']), em="%.4f" % lum(EYEREF['m']),
                       skin=chain("body_skin", SKIN), hair=chain("body_hair", HAIR))
    # 1. the extra texture: pass 1 of the script shader
    marker = "!!samps =USE_VOLUME" if kind == 'defaultskin.glsl' else "!!samps =CUBE projectionmap"
    i = s.index(marker); j = s.index("\n", i) + 1
    s = s[:j] + "!!samps bmask=1\n" + s[j:]
    # 2. banner
    s = s.replace("#include \"sys/defs.h\"", "// Tremor RPG: FTE's %s with the skin / hair recolour (BODYTINT) added. Used by scripts/tremor_body.shader.\n// Everything outside the marked BODYTINT / Tremor RPG parts is FTE's file unchanged.\n\n#include \"sys/defs.h\"" % kind, 1)
    # 3. palette + function before the fragment main()
    fi = s.index("#ifdef FRAGMENT_SHADER")
    mi = s.index("void main ()", fi)
    s = s[:mi] + "#ifdef BODYTINT" + code + "#endif\n\n" + s[mi:]
    # 4. use it right after the diffuse texture is read
    if kind == 'defaultskin.glsl':
        old = "\tcol = texture2D(s_diffuse, tc);\n"
        assert s.count(old) == 1
        s = s.replace(old, old + "#ifdef BODYTINT\n\tcol.rgb = body_recolour(col.rgb, tc);\t// Tremor RPG\n#endif\n#ifdef HAIRONLY\n\tif (col.a < 0.5) discard;\t// between the strands\n\tcol.a = 1.0;\n#endif\n")
        old = "\tcol *= light * e_colourident;\n"
        assert s.count(old) == 1
        s = s.replace(old, old + "#ifdef BODY_NIGHT\n\tcol.rgb += body_glow;\t// Tremor RPG: eyes that burn\n#endif\n")
    else:
        old = "\tvec4 bases = texture2D(s_diffuse, tcbase);\n"
        assert s.count(old) == 1
        s = s.replace(old, old + "#ifdef BODYTINT\n\tbases.rgb = body_recolour(bases.rgb, tcbase);\t// Tremor RPG\n#endif\n#ifdef HAIRONLY\n\tif (bases.a < 0.5) discard;\t// between the strands\n\tbases.a = 1.0;\n#endif\n")
    return s

if __name__ == '__main__':
    eng, out = sys.argv[1], sys.argv[2]
    for src, dst, kind in (('defaultskin.glsl', 'tremor_body.glsl', 'defaultskin.glsl'), ('rtlight.glsl', 'tremor_body_rtlight.glsl', 'rtlight.glsl')):
        open(os.path.join(out, dst), 'w', newline='\n').write(build(os.path.join(eng, src), kind))
        print('wrote', dst)
