#!/usr/bin/env python3
"""Icons of the Duskmarch gear: the real models, drawn onto the usual plate. Run: python3 make_dusk.py ../../../gfx/icons ../../../models   (needs moderngl)
The capes' come from tools/cloth/make_capes.py."""
import os, sys, io, json, struct, numpy as np, moderngl
from PIL import Image, ImageDraw, ImageFilter
import make_icons as K
T = 720; ctx = moderngl.create_standalone_context(backend='egl'); fbo = ctx.framebuffer([ctx.renderbuffer((T, T), 4)], ctx.depth_renderbuffer((T, T))); ctx.enable(moderngl.DEPTH_TEST)
pr = ctx.program(vertex_shader='#version 330\nin vec3 p;in vec3 n;in vec2 t;uniform mat4 m;out vec3 N;out vec2 U;void main(){gl_Position=m*vec4(p,1);N=n;U=t;}',
    fragment_shader='#version 330\nin vec3 N;in vec2 U;uniform sampler2D s;uniform vec3 b;uniform vec3 e;uniform vec3 L;uniform vec3 E;out vec4 o;void main(){vec3 n=normalize(N);if(dot(n,E)<0.)n=-n;vec3 K=b*texture(s,U).rgb;float d=max(dot(n,L),0.);float h=pow(max(dot(n,normalize(L+E)),0.),24.);float r=pow(1.-max(dot(n,E),0.),3.);o=vec4(K*(.62+1.05*d)+h*.42*(K+.25)+r*vec3(.20,.24,.32)+e*.5,1);}')
CT = {5121: 'u1', 5123: 'u2', 5125: 'u4', 5126: 'f4'}; W = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
def load(f):
    b = open(f, 'rb').read(); l = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + l]); B = b[28 + l:]; out = []
    def acc(i):
        a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]; o = v.get('byteOffset', 0) + a.get('byteOffset', 0); w = W[a['type']]; t = np.dtype(CT[a['componentType']]); st = v.get('byteStride', 0) or w * t.itemsize
        return np.ndarray((a['count'], w), t, B, o, (st, t.itemsize)).copy()
    for m in j['meshes']:
        for p in m['primitives']:
            M = j['materials'][p.get('material', 0)]; mt = M.get('pbrMetallicRoughness', {}); at = p['attributes']; P, N, I = acc(at['POSITION']), acc(at['NORMAL']), acc(p['indices']).ravel().astype(int); U = acc(at['TEXCOORD_0']) if 'TEXCOORD_0' in at else np.zeros((len(P), 2)); im = Image.new('RGB', (4, 4), (255, 255, 255))
            if 'baseColorTexture' in mt: v = j['bufferViews'][j['images'][j['textures'][mt['baseColorTexture']['index']]['source']]['bufferView']]; o = v.get('byteOffset', 0); im = Image.open(io.BytesIO(B[o:o + v['byteLength']])).convert('RGB')
            out.append((np.hstack([P, N, U])[I].astype('f4'), np.array(mt.get('baseColorFactor', [1, 1, 1, 1])[:3], float) ** (1 / 2.2), M.get('emissiveFactor', [0, 0, 0]), im))
    return out
def draw(path, f, up, side=0):
    G = load(path); f = np.array(f, float); f /= np.linalg.norm(f); r = np.cross(f, np.array(up, float)); r /= np.linalg.norm(r); u = np.cross(r, f); R = np.stack([r, u, f])
    if side: G = [(g[0].reshape(-1, 3, 8)[(g[0].reshape(-1, 3, 8)[:, :, 0] * side > 0).all(1)].reshape(-1, 8), *g[1:]) for g in G]
    A = np.concatenate([g[0] for g in G])[:, :3] @ R.T; c = (A.max(0) + A.min(0)) / 2; s = .95 / np.abs((A - c)[:, :2]).max(); z = .9 / np.abs((A - c)[:, 2]).max(); M = np.eye(4); M[:3, :3] = np.diag([s, s, z]) @ R; M[:3, 3] = -np.array([s, s, z]) * c
    pr['m'].write(M.T.astype('f4').tobytes()); L = -f * .75 + u * .65 - r * .45; pr['L'] = tuple(L / np.linalg.norm(L)); pr['E'] = tuple(-f); fbo.use(); ctx.clear(0, 0, 0, 0)
    for V, b, e, im in G:
        if not len(V): continue
        t = ctx.texture(im.size, 3, im.tobytes()); t.build_mipmaps(); t.anisotropy = 8; t.use(0); pr['b'] = tuple(b); pr['e'] = tuple(e); ctx.vertex_array(pr, [(ctx.buffer(V.tobytes()), '3f 3f 2f', 'p', 'n', 't')]).render()
    return Image.frombytes('RGBA', (T, T), fbo.read(components=4)).transpose(Image.FLIP_TOP_BOTTOM)
def icon(im, path, turn=0, size=236):
    im = im.rotate(turn, Image.BICUBIC, expand=True); im = im.crop(im.getbbox()); k = size / max(im.size); im = im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))), Image.LANCZOS); g = K.new(); o = ((256 - im.width) // 2, (256 - im.height) // 2); a = Image.new('L', (256, 256), 0); a.paste(im.split()[3], o)
    e = a.filter(ImageFilter.MaxFilter(11)).filter(ImageFilter.GaussianBlur(.8)); g.paste(Image.new('RGBA', (256, 256), K.OUTLINE), (0, 0), e); t = K.new(); t.paste(im, o); g = Image.alpha_composite(g, t); K.finish(K.drop_shadow(g), path)
if __name__ == '__main__':
    p = lambda n: os.path.join(sys.argv[1], 'item_' + n + '.png'); m = lambda n: os.path.join(sys.argv[2], n + '.glb'); w = ((.3, 1, 0), (0, 0, 1)); f = ((.28, -.12, -1), (0, 1, 0)); h = ((-1, -.12, -.55), (0, 1, 0))
    for t in ('nightsteel', 'bloodforged'):
        for k in ('sword', 'dagger', 'maul', 'bow'): icon(draw(m(f'{k}_{t}'), *w), p(t + k), -45 if k != 'bow' else -38, 262)
        icon(draw(m('whip_' + t), *w), p(t + 'whip'), -20, 232); icon(draw(m('shield_' + t), (.3, 1, -.05), (0, 0, -1)), p(t + 'shield')); icon(draw(m('helmet_' + t), *h), p(t + 'helmet'), 0, 226); icon(draw(m('armor_' + t), *f), p(t + 'armor'), 0, 226); icon(draw(m('greaves_' + t), *f), p(t + 'greaves'), 0, 226)
        icon(draw(m('boots_' + t), (-.9, -.25, -1), (0, 1, 0)), p(t + 'boots'), 0, 220); icon(draw(m('shoulders_' + t), (-.35, -.35, -1), (0, 1, 0), 1), p(t + 'shoulders'), 0, 226); icon(draw(m('gloves_' + t), (0, -1, -.25), (0, 0, 1), 1), p(t + 'gloves'), 60, 236)
    icon(draw(m('gloves_stitched'), (0, -1, -.25), (0, 0, 1), 1), p('stitchedgloves'), 60, 236)
    for s, n in (('sword_minutehand', 'minutehand'), ('dagger_mircalla', 'mircalladagger'), ('maul_gatekeeper', 'gatekeepermaul'), ('maul_firebeard', 'firebeardmaul')): icon(draw(m(s), *w), p(n), -45, 262)
    icon(draw(m('whip_bloodline'), *w), p('bloodlinewhip'), -20, 232); icon(draw(m('shield_stakewall'), (.3, 1, -.05), (0, 0, -1)), p('stakewallshield')); icon(draw(m('helmet_ilona'), (-1, -.42, -.35), (0, 1, 0)), p('lexxicrown'), 0, 232)
    c = lambda *q: (*q, 255)
    K.jewel_ring(p('kindredring'), c(120, 112, 116), c(196, 24, 34), 'round'); K.jewel_ring(p('oathkeeperring'), c(150, 156, 166), c(120, 170, 230), 'square', True); K.jewel_ring(p('porterring'), c(176, 128, 62), c(236, 200, 96), 'square'); K.jewel_ring(p('signetofthecount'), c(200, 154, 72), c(30, 22, 28), 'square', True)
    K.jewel_neck(p('redthread'), c(176, 26, 32), 'drop', c(224, 214, 196)); K.jewel_neck(p('huntsmantally'), c(104, 80, 54), 'bones', c(206, 190, 158)); K.jewel_neck(p('mereglass'), c(104, 104, 112), 'drop', c(130, 14, 28)); K.jewel_neck(p('ninthchapter'), c(188, 194, 204), 'shield', c(226, 210, 170))
    # a clock without a face, four minutes to sunrise
    K.jewel_neck(p('heartofthenight'), c(70, 60, 74), 'round', c(44, 14, 24)); im = Image.open(p('heartofthenight')).convert('RGBA'); s = im.width / 256; x, y = 128 * s, 178 * s; d = ImageDraw.Draw(im); g = c(226, 184, 96); d.line([(x, y), (x - 6 * s, y - 20 * s)], fill=g, width=max(1, int(5 * s))); d.line([(x, y), (x + 11 * s, y + 6 * s)], fill=g, width=max(1, int(5 * s))); im.save(p('heartofthenight'))
