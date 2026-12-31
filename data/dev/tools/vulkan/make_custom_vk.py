import re, struct, sys, subprocess, pathlib, os, json, shutil

ROOT = pathlib.Path(r'C:\Users\jsnip\AppData\Local\Temp\tremor_engine_final')
ENGINE = ROOT / 'upstream' / 'engine'
VULKAN_DIR = ENGINE / 'shaders' / 'vulkan'
GLSLANG = ROOT / 'glslang_tool' / 'bin' / 'glslang.exe'
ZIG = ROOT.parent / 'zigcomplete' / 'zig-windows-x86_64-0.13.0' / 'zig.exe'
BUILD = ROOT / 'customvk' / 'build'

S_BITS = {
    'shadowmap':0,'projectionmap':1,'diffuse':2,'normalmap':3,'specular':4,
    'upper':5,'lower':6,'fullbright':7,'paletted':8,'reflectcube':9,
    'reflectmask':10,'displacement':11,'occlusion':12,'transmission':13,
    'thickness':14,'lightmap':15,'deluxemap':16,'lightmap1':17,'lightmap2':18,
    'lightmap3':19,'deluxemap1':20,'deluxemap2':21,'deluxemap3':22,
}

def encode_name(name):
    out=[]
    for c in name.encode('utf-8'):
        if (48<=c<=57) or (65<=c<=90) or (97<=c<=122) or c in (45,46): # 0-9 A-Z a-z - .
            out.append(chr(c))
        else:
            out.append('_%02X'%c)
    return ''.join(out)

def tag_defines(name):
    if '#' not in name:
        return []
    defs=[]
    for part in name.split('#')[1:]:
        if not part:
            continue
        if '=' in part:
            n,v = part.split('=',1)
            n = n.upper()
            if not n:
                continue
            defs.append((n, v.upper()))
        else:
            n = part.upper()
            defs.append((n, '1'))
    return defs

def parse_header(lines, static_defs):
    defaulttextures = 0
    numtextures = 0
    customsamplerlines = ['' for _ in range(16)]
    cvars = []
    args = []
    out_lines = []
    inheader = True
    for raw in lines:
        line = raw.rstrip('\r\n')
        stripped = line.lstrip()
        if stripped.startswith('!!'):
            cmd = stripped
            if cmd.startswith('!!samps'):
                rest = cmd[7:]
                rest = rest.split('//',1)[0]
                toks = [x for x in re.split(r'[ ,\r\n\t]+', rest) if x]
                ignore = False
                for tok in toks:
                    if tok[0] in '=!':
                        nm = tok[1:]
                        present = nm in static_defs
                        expected = '!' if present else '='
                        if tok[0] == expected:
                            ignore = True
                        continue
                    if ignore:
                        continue
                    low = tok.lower()
                    if low in S_BITS:
                        defaulttextures |= 1 << S_BITS[low]
                    elif re.fullmatch(r'\d+', tok):
                        i = int(tok)
                        if i > numtextures: numtextures = i
                    else:
                        m = re.match(r'^([^:=]+)(?::([^=]+))?(?:=(\d+))?$', tok)
                        if not m:
                            raise SystemExit('bad samps token %r in %s' % (tok, cmd))
                        name, typ, idxs = m.groups()
                        idx = int(idxs) if idxs else numtextures
                        typ = typ or '2D'
                        if not typ.startswith('sampler'):
                            typ = 'sampler' + typ
                        if idx < 16:
                            customsamplerlines[idx] = 'uniform %s s_%s;\n' % (typ, name)
                            if numtextures < idx+1: numtextures = idx+1
                        else:
                            raise SystemExit('sampler index too high '+tok)
            elif cmd.startswith('!!cvar'):
                m = re.match(r'!!(cvar\w*)\s+([A-Za-z0-9_]+)(?:\s*=\s*(.*))?$', cmd.split('//',1)[0].rstrip())
                if not m:
                    raise SystemExit('bad cvar directive '+cmd)
                kind, name, vals = m.groups()
                if name in static_defs:
                    continue
                if kind in ('cvarf','cvarb','cvari','cvardf','cvardf_srgb'):
                    comps = 1; ctype = 'p'
                elif kind in ('cvar3f','cvarv','cvard3'):
                    comps = 3; ctype = 'q'
                elif kind in ('cvar4f','cvard4'):
                    comps = 4; ctype = 'r'
                else:
                    raise SystemExit('unsupported cvar kind '+kind)
                vals = (vals or '').strip().split() if vals else []
                nums=[]
                for i in range(comps):
                    v = vals[i] if i < len(vals) else '0'
                    if v.lower() == 'true': nums.append(1.0)
                    elif v.lower() == 'false': nums.append(0.0)
                    else: nums.append(float(v))
                is_cvard = kind.startswith('cvard')
                macro_prefix = '' if is_cvard else 'cvar_'
                cvars.append({'name':name,'comps':comps,'ctype':ctype,'vals':nums,'kind':kind,'macro_prefix':macro_prefix})
            elif cmd.startswith('!!arg'):
                m = re.match(r'!!arg([bif]|[34][if])\s+([A-Za-z0-9_]+)(?:\s*=\s*(.*))?$', cmd.split('//',1)[0].rstrip())
                if not m:
                    raise SystemExit('bad arg directive '+cmd)
                typ, name, vals = m.groups()
                default = (vals or '0').strip()
                if isinstance(static_defs, dict):
                    raw = static_defs.get(name.upper(), default)
                else:
                    raw = default
                if typ == 'b':
                    try:
                        truth = float(raw.split()[0]) != 0.0
                    except Exception:
                        truth = raw.strip().lower() in ('true','1')
                    val = 'true' if truth else 'false'
                elif typ == 'i':
                    val = str(int(float(raw.split()[0])))
                elif typ == 'f':
                    val = str(float(raw.split()[0]))
                else:
                    comps = int(typ[0])
                    parts = default.split()
                    if isinstance(static_defs, dict) and name.upper() in static_defs:
                        parts = [static_defs[name.upper()]] + parts[1:]
                    parts = (parts + ['0']*comps)[:comps]
                    val = 'vec%d(%s)' % (comps, ', '.join(parts))
                args.append((name, val))
            elif cmd.startswith('!!ver') or cmd.startswith('!!permu') or cmd.startswith('!!tess') or cmd.startswith('!!geom') or cmd.startswith('!!rayquery'):
                pass
            elif cmd.startswith('!!'):
                raise SystemExit('unsupported header directive: '+cmd)
            continue
        if inheader and (stripped.startswith('//') or stripped == ''):
            out_lines.append(line)
            continue
        inheader = False
        out_lines.append(line)
    return defaulttextures, numtextures, customsamplerlines, cvars, args, out_lines

def build(srcpath, outpath, progname, extra_defines=None, material_factors=False):
    srcpath = pathlib.Path(srcpath)
    outpath = pathlib.Path(outpath)
    extra_defines = dict(extra_defines or {})
    defs = {}
    for k,v in extra_defines.items():
        defs[k] = str(v)
    for k,v in tag_defines(progname):
        defs[k] = v
    static_set = set(defs.keys())
    static_set.update(['FOG','SPECULAR','OFFSETMAPPING'])
    raw_lines = srcpath.read_text(encoding='utf-8', errors='replace').splitlines()
    raw_text = '\n'.join(raw_lines)
    defaulttextures, numtextures, customsamplerlines, cvars, args, lines = parse_header(raw_lines, defs)
    # fog helpers need the two runtime fog mode cvars when the shader uses fog
    if 'sys/fog.h' in raw_text or 'w_fog' in raw_text or 'fog3' in raw_text or 'fog4' in raw_text:
        have_cvars = set(c['name'] for c in cvars)
        for fname, fval in (('r_fog_exp2', 1.0), ('r_fog_linear', 0.0)):
            if fname not in have_cvars:
                cvars.append({'name':fname,'comps':1,'ctype':'p','vals':[fval],'kind':'cvarb','macro_prefix':'cvar_'})
                have_cvars.add(fname)

    engine_uniforms = {
        'e_origin','e_eyepos','e_time','e_lmscale','e_lmscales','l_lightposition','l_cubematrix',
        'l_lightradius','l_lightcolour','l_lightcolourscale','l_shadowmapproj','l_shadowmapscale',
        'e_colourident','e_light_dir','e_light_mul','e_light_ambient','e_uppercolour','e_lowercolour',
        'e_glowmod','l_lightdirection','l_lightscreen','l_colour','e_colour','m_model','m_modelview','m_modelviewproj',
        'm_projection','m_view','m_modelinv','v_eyepos','w_fog','e_rendertexturescale'
    }
    cleaned=[]
    for line in lines:
        s = line.lstrip()
        if s.startswith('uniform '):
            decl = s.split('//',1)[0]
            decl = re.sub(r'/\*.*?\*/', '', decl).strip()
            ok = True
            have = False
            for part in [x.strip() for x in decl.split(';') if x.strip()]:
                m = re.match(r'uniform\s+\w+\s+(.*)$', part)
                if not m:
                    ok = False
                    break
                names = [x.strip().split('[')[0].strip() for x in m.group(1).split(',')]
                if not names or not all((n.startswith('cvar_') or n in engine_uniforms) for n in names):
                    ok = False
                    break
                have = True
            if ok and have:
                continue
        if s.startswith('attribute '):
            decl = s.split('//',1)[0].strip()
            m = re.match(r'attribute\s+\w+\s+(\w+)\s*;$', decl)
            if m and m.group(1) in ('v_position','v_texcoord','v_colour','v_lmcoord','v_normal','v_svector','v_tvector'):
                continue
        cleaned.append(line)
    lines = [ln for ln in cleaned if not re.match(r'^\s*#include\s+"sys/defs\.h"', ln)]

    vary_map = {}
    next_loc = 0
    def varying_size(t):
        if t == 'mat2': return 2
        if t == 'mat3': return 3
        if t == 'mat4': return 4
        if t == 'dmat2': return 4
        if t == 'dmat3': return 6
        if t == 'dmat4': return 8
        return 1
    out=[]
    var_re = re.compile(r'^(\s*)((?:affine\s+)?(?:flat\s+|smooth\s+|noperspective\s+)?varying\s+)([A-Za-z0-9_]+)\s+([^;]+);(.*)$')
    for line in lines:
        m = var_re.match(line)
        if m:
            indent, kw, typ, names, rest = m.groups()
            sz = varying_size(typ)
            parts=[]
            for name in [x.strip() for x in names.split(',') if x.strip()]:
                if name in vary_map:
                    loc, oldtyp = vary_map[name]
                    if oldtyp != typ:
                        raise SystemExit('varying %s type mismatch %s vs %s in %s' % (name, oldtyp, typ, srcpath))
                else:
                    loc = next_loc
                    next_loc += sz
                    vary_map[name] = (loc, typ)
                parts.append(f'{indent}layout(location={loc}) {kw}{typ} {name};{rest}')
            out.extend(parts)
        else:
            out.append(line)
    lines = out

    prelude=[]
    for k,v in defs.items():
        prelude.append(f'#define {k} {v}\n')
    prelude.append('#include "sys/defs.h"\n')
    for name,val in args:
        prelude.append(f'#define arg_{name} {val}\n')
    prelude.append('#define s_deluxmap s_deluxemap\n')
    alltext = '\n'.join(lines)
    cvarnames = [c['name'] for c in cvars]
    if 'OFFSETMAPPING' in alltext and 'OFFSETMAPPING' not in defs:
        if 'r_glsl_offsetmapping' not in cvarnames:
            cvars.append({'name':'r_glsl_offsetmapping','comps':1,'ctype':'p','vals':[0.0],'kind':'cvarf','macro_prefix':'cvar_'})
            cvarnames.append('r_glsl_offsetmapping')
        prelude.append('#define OFFSETMAPPING (cvar_r_glsl_offsetmapping > 0.0)\n')
    if 'SPECULAR' in alltext and 'SPECULAR' not in defs:
        if 'gl_specular' in cvarnames:
            prelude.append('#define SPECULAR (cvar_gl_specular > 0.0)\n')
        else:
            prelude.append('#define SPECULAR 1\n')

    binding = 2
    specialnames = [
        'uniform sampler2DShadow s_shadowmap;\n',
        'uniform samplerCube s_projectionmap;\n',
        'uniform sampler2D s_diffuse;\n',
        'uniform sampler2D s_normalmap;\n',
        'uniform sampler2D s_specular;\n',
        'uniform sampler2D s_upper;\n',
        'uniform sampler2D s_lower;\n',
        'uniform sampler2D s_fullbright;\n',
        'uniform sampler2D s_paletted;\n',
        'uniform samplerCube s_reflectcube;\n',
        'uniform sampler2D s_reflectmask;\n',
        'uniform sampler2D s_displacement;\n',
        'uniform sampler2D s_occlusion;\n',
        'uniform sampler2D s_transmission;\n',
        'uniform sampler2D s_thickness;\n',
        'uniform sampler2D s_lightmap;\n#define s_lightmap0 s_lightmap\n',
        'uniform sampler2D s_deluxemap;\n#define s_deluxemap0 s_deluxemap\n',
        'uniform sampler2D s_lightmap1;\n',
        'uniform sampler2D s_lightmap2;\n',
        'uniform sampler2D s_lightmap3;\n',
        'uniform sampler2D s_deluxmap1;\n',
        'uniform sampler2D s_deluxmap2;\n',
        'uniform sampler2D s_deluxmap3;\n',
    ]
    for i,s in enumerate(specialnames):
        if defaulttextures & (1<<i):
            prelude.append(f'layout(set=0, binding={binding}) {s}')
            binding += 1
    for i in range(numtextures):
        prelude.append(f'layout(set=0, binding={binding}) ')
        if customsamplerlines[i]:
            prelude.append(customsamplerlines[i])
        else:
            prelude.append(f'uniform sampler2D s_t{i};\n')
        binding += 1

    factor_base_index = None
    if material_factors:
        factor_base_index = len(cvars)
        for i in range(10):
            cvars.append({'name':f'fte_factor{i}','comps':4,'ctype':'m','vals':[0.0,0.0,0.0,0.0],'kind':'factor','macro_prefix':''})

    if cvars:
        prelude.append(f'layout(std140, binding={binding}) uniform fte_custom_cvars {{ vec4 fte_cvar[{len(cvars)}]; }};\n')
        for idx,c in enumerate(cvars):
            if c['kind'] == 'factor':
                continue
            comp = {1:'.x',3:'.xyz',4:''}[c['comps']]
            val = f'fte_cvar[{idx}]{comp}'
            if c['kind'] == 'cvarb':
                val = f'({val} != 0.0)'
            elif c['comps'] == 1:
                val = f'({val})'
            macro = c['macro_prefix'] + c['name']
            prelude.append(f'#define {macro} {val}\n')
        if material_factors:
            b = factor_base_index
            prelude.append(f'#define factor_base fte_cvar[{b+0}]\n')
            prelude.append(f'#define factor_spec fte_cvar[{b+1}]\n')
            prelude.append(f'#define factor_emit fte_cvar[{b+2}]\n')
            prelude.append(f'#define factor_transmission fte_cvar[{b+3}].r\n')
            prelude.append(f'#define factor_volume_distance fte_cvar[{b+3}].g\n')
            prelude.append(f'#define factor_dispersion fte_cvar[{b+3}].b\n')
            prelude.append(f'#define factor_anisotropyrotation fte_cvar[{b+3}].a\n')
            prelude.append(f'#define factor_volume_rgb fte_cvar[{b+4}].xyz\n')
            prelude.append(f'#define factor_volume_thickness fte_cvar[{b+4}].a\n')
            prelude.append(f'#define factor_specular fte_cvar[{b+5}]\n')
            prelude.append(f'#define factor_clearcoat fte_cvar[{b+6}]\n')
            prelude.append(f'#define factor_sheen fte_cvar[{b+7}]\n')
            prelude.append(f'#define factor_iridescence fte_cvar[{b+8}]\n')
            prelude.append(f'#define factor_diffusetransmission fte_cvar[{b+9}]\n')

    cvardata = bytearray()
    for idx,c in enumerate(cvars):
        cid = 256 + idx
        cvardata += struct.pack('>H', cid)
        cvardata += bytes([ord(c['ctype']), ord('0')+c['comps']])
        cvardata += c['name'].encode() + b'\0'
        for v in c['vals']:
            cvardata += struct.pack('>f', float(v))

    BUILD.mkdir(parents=True, exist_ok=True)
    srcfile = BUILD / 'temp.src'
    vbody = BUILD / 'temp.vert.body'
    fbody = BUILD / 'temp.frag.body'
    vfile = BUILD / 'temp.vert'
    ffile = BUILD / 'temp.frag'
    for f in BUILD.glob('*.spv'):
        f.unlink()
    srcfile.write_text(''.join(prelude) + '\n'.join(lines) + '\n', encoding='utf-8')
    inc_dirs = [ROOT/'customvk', VULKAN_DIR]
    for stage, outfile in [('VERTEX_SHADER', vbody), ('FRAGMENT_SHADER', fbody)]:
        cppcmd = [str(ZIG), 'cc', '-E', '-x', 'c', '-P', '-DVULKAN', f'-D{stage}', '-U__VERSION__', '-D__VERSION__=460']
        for inc in inc_dirs:
            cppcmd.append(f'-I{inc}')
        cppcmd += [str(srcfile), '-o', str(outfile)]
        rr = subprocess.run(cppcmd, capture_output=True)
        if rr.returncode != 0:
            print('cpp failed:', rr.stderr.decode(errors='replace')[:3000])
            raise SystemExit(1)
    vfile.write_text('#version 460 core\n' + vbody.read_text(encoding='utf-8'), encoding='utf-8')
    ffile.write_text('#version 460 core\n' + fbody.read_text(encoding='utf-8'), encoding='utf-8')
    cmd = [str(GLSLANG), '-g0', '-V', '-l', '-d', str(vfile), str(ffile)]
    r = subprocess.run(cmd, cwd=str(BUILD), capture_output=True)
    if r.returncode != 0:
        print('glslang stdout:', r.stdout.decode(errors='replace')[:4000])
        print('glslang stderr:', r.stderr.decode(errors='replace')[:4000])
        print('--- preprocessed vertex head ---')
        print('\n'.join(vfile.read_text().splitlines()[:120]))
        print('--- preprocessed fragment head ---')
        print('\n'.join(ffile.read_text().splitlines()[:120]))
        raise SystemExit('glslang failed')
    vpath = BUILD / 'vert.spv'
    fpath = BUILD / 'frag.spv'
    if not vpath.exists() or not fpath.exists():
        print('outputs', list(BUILD.glob('*.spv')))
        raise SystemExit('missing spv outputs')
    vbytes = vpath.read_bytes(); fbytes = fpath.read_bytes()
    cvarlen = (len(cvardata) + 3) & ~3
    vertoffset = 44 + cvarlen
    fragoffset = vertoffset + len(vbytes)
    permutations = 0
    if 'SKELETAL' in defs and str(defs['SKELETAL']).lower() not in ('0','false'):
        permutations |= 1 << 4  # PERMUTATION_SKELETAL
    header = bytearray()
    header += b'\xffSPV'
    header += struct.pack('<IIIIIIIIII', 1, defaulttextures, numtextures, permutations,
                          44, len(cvardata), vertoffset, len(vbytes), fragoffset, len(fbytes))
    assert len(header)==44
    blob = header + cvardata + b'\0'*(cvarlen-len(cvardata)) + vbytes + fbytes
    outpath.parent.mkdir(parents=True, exist_ok=True)
    outpath.write_bytes(blob)
    print('built', outpath.name, 'prog', progname, 'size', len(blob), 'dt', hex(defaulttextures), 'nt', numtextures, 'cvars', len(cvars), 'bind', binding)

if __name__ == '__main__':
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('out')
    ap.add_argument('progname')
    ap.add_argument('--define', action='append', default=[])
    args = ap.parse_args()
    extra = {}
    for d in args.define:
        k,v = d.split('=',1)
        extra[k]=v
    build(args.src, args.out, args.progname, extra)
