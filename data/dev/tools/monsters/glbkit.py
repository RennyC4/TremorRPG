"""Small GLB reader / writer and preview renderer shared by the ore and monster model tools.
Needs numpy and Pillow."""
import io, json, struct
import numpy as np
from PIL import Image
CT = {5120:'i1',5121:'u1',5122:'<i2',5123:'<u2',5125:'<u4',5126:'<f4'}
NC = {'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}

class Glb:
    def __init__(s, path=None):
        s.j = {'asset':{'version':'2.0','generator':'tremor glbkit'},'accessors':[],'bufferViews':[],'buffers':[{}]}; s.b = bytearray()
        if path:
            d = open(path,'rb').read(); n = struct.unpack('<I',d[12:16])[0]
            s.j = json.loads(d[20:20+n]); o = 20+n; m = struct.unpack('<I',d[o:o+4])[0]; s.b = bytearray(d[o+8:o+8+m])
    def get(s, i):
        a = s.j['accessors'][i]; v = s.j['bufferViews'][a['bufferView']]; t = np.dtype(CT[a['componentType']]); c = NC[a['type']]
        o = v.get('byteOffset',0)+a.get('byteOffset',0); st = v.get('byteStride',0) or t.itemsize*c
        r = np.frombuffer(bytes(s.b[o:o+st*(a['count']-1)+t.itemsize*c]),'u1')
        idx = np.arange(a['count'])[:,None]*st+np.arange(t.itemsize*c)[None]
        return r[idx].reshape(-1).view(t).reshape(a['count'],c)
    def view(s, data, target=None):
        while len(s.b)%4: s.b.append(0)
        v = {'buffer':0,'byteOffset':len(s.b),'byteLength':len(data)}
        if target: v['target'] = target
        s.b += data; s.j['bufferViews'].append(v); return len(s.j['bufferViews'])-1
    def add(s, arr, kind, target=34962):
        arr = np.ascontiguousarray(arr); ct = {v:k for k,v in CT.items()}[{'uint8':'u1','uint16':'<u2','uint32':'<u4','float32':'<f4'}[arr.dtype.name]]
        a = {'bufferView':s.view(arr.tobytes(),target),'componentType':ct,'count':len(arr),'type':kind}
        if kind=='VEC3': a['min']=arr.min(0).tolist(); a['max']=arr.max(0).tolist()
        s.j['accessors'].append(a); return len(s.j['accessors'])-1
    def texture(s, im, name, q=90):
        f = io.BytesIO(); im.convert('RGB').save(f,'JPEG',quality=q)
        s.j.setdefault('images',[]).append({'name':name,'mimeType':'image/jpeg','bufferView':s.view(f.getvalue())})
        s.j.setdefault('samplers',[]).append({'magFilter':9729,'minFilter':9987,'wrapS':10497,'wrapT':10497})
        s.j.setdefault('textures',[]).append({'source':len(s.j['images'])-1,'sampler':len(s.j['samplers'])-1}); return len(s.j['textures'])-1
    def image(s, i):
        v = s.j['bufferViews'][s.j['images'][i]['bufferView']]; o = v.get('byteOffset',0)
        return Image.open(io.BytesIO(bytes(s.b[o:o+v['byteLength']]))).convert('RGB')
    def material(s, tex, name, rough=.85):
        s.j.setdefault('materials',[]).append({'name':name,'doubleSided':True,'pbrMetallicRoughness':{'baseColorTexture':{'index':tex},'metallicFactor':0,'roughnessFactor':rough}}); return len(s.j['materials'])-1
    def compact(s):
        """drop buffer views nothing uses any more"""
        used = set(a['bufferView'] for a in s.j['accessors'] if a) | set(i['bufferView'] for i in s.j.get('images',[]))
        nb = bytearray(); m = {}; nv = []
        for k in sorted(used):
            v = dict(s.j['bufferViews'][k]); o = v.get('byteOffset',0)
            while len(nb)%4: nb.append(0)
            v['byteOffset'] = len(nb); nb += s.b[o:o+v['byteLength']]; m[k] = len(nv); nv.append(v)
        for a in s.j['accessors']: a['bufferView'] = m[a['bufferView']]
        for i in s.j.get('images',[]): i['bufferView'] = m[i['bufferView']]
        s.j['bufferViews'] = nv; s.b = nb
    def drop_accessors(s, dead):
        keep = [i for i in range(len(s.j['accessors'])) if i not in dead]; m = {k:i for i,k in enumerate(keep)}
        s.j['accessors'] = [s.j['accessors'][k] for k in keep]
        for me in s.j['meshes']:
            for p in me['primitives']: p['attributes'] = {k:m[v] for k,v in p['attributes'].items()}; p['indices'] = m[p['indices']]
        for sk in s.j.get('skins',[]): sk['inverseBindMatrices'] = m[sk['inverseBindMatrices']]
        for an in s.j.get('animations',[]):
            for sa in an['samplers']: sa['input'] = m[sa['input']]; sa['output'] = m[sa['output']]
    def save(s, path):
        s.compact()
        while len(s.b)%4: s.b.append(0)
        s.j['buffers'] = [{'byteLength':len(s.b)}]; js = json.dumps(s.j,separators=(',',':')).encode(); js += b' '*(-len(js)%4)
        open(path,'wb').write(struct.pack('<4sII',b'glTF',2,28+len(js)+len(s.b))+struct.pack('<I4s',len(js),b'JSON')+js+struct.pack('<I4s',len(s.b),b'BIN\0')+s.b)

def trs(n):
    if 'matrix' in n: return np.array(n['matrix'],float).reshape(4,4).T
    x,y,z,w = n.get('rotation',[0,0,0,1]); M = np.eye(4)
    M[:3,:3] = np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])@np.diag(n.get('scale',[1,1,1]))
    M[:3,3] = n.get('translation',[0,0,0]); return M

def pose(g, anim=None, t=0):
    """[(verts, normals, uv, tris, material)] in world space, skinned at time t (fraction) of an animation"""
    j = g.j; N = [dict(n) for n in j['nodes']]
    if anim is not None:
        a = next(x for x in j['animations'] if x['name']==anim)
        for c in a['channels']:
            sa = a['samplers'][c['sampler']]; T = g.get(sa['input'])[:,0]; O = g.get(sa['output'])
            k = np.searchsorted(T,T[0]+(T[-1]-T[0])*t); k = min(k,len(T)-1); N[c['target']['node']][c['target']['path']] = O[k].astype(float)
    W = {}
    def walk(i,P):
        W[i] = P@trs(N[i])
        for c in N[i].get('children',[]): walk(c,W[i])
    for r in j['scenes'][0]['nodes']: walk(r,np.eye(4))
    out = []
    for i,n in enumerate(N):
        if 'mesh' not in n: continue
        for p in j['meshes'][n['mesh']]['primitives']:
            A = p['attributes']; v = g.get(A['POSITION']).astype(float); nn = g.get(A['NORMAL']).astype(float)
            if 'skin' in n:
                sk = j['skins'][n['skin']]; I = g.get(sk['inverseBindMatrices']).astype(float).reshape(-1,4,4).transpose(0,2,1)
                S = np.array([W[k]@I[q] for q,k in enumerate(sk['joints'])]); w = g.get(A['WEIGHTS_0']).astype(float); w /= w.sum(1,keepdims=True); J = g.get(A['JOINTS_0'])
                M = (S[J]*w[...,None,None]).sum(1)
            else: M = np.repeat(W[i][None],len(v),0)
            out.append(((M[:,:3,:3]@v[...,None])[...,0]+M[:,:3,3],(M[:,:3,:3]@nn[...,None])[...,0],g.get(A['TEXCOORD_0']).astype(float) if 'TEXCOORD_0' in A else np.zeros((len(v),2)),g.get(p['indices']).reshape(-1,3).astype(int),p.get('material',0)))
    return out

def render(g, size=420, yaw=30, pitch=12, anim=None, t=0, bg=(92,100,112), box=None):
    a = np.radians(yaw); e = np.radians(pitch)
    R = np.array([[1,0,0],[0,np.cos(e),-np.sin(e)],[0,np.sin(e),np.cos(e)]])@np.array([[np.cos(a),0,-np.sin(a)],[0,1,0],[np.sin(a),0,np.cos(a)]])
    P = pose(g,anim,t); allv = np.concatenate([p[0] for p in P])@R.T
    lo,hi = (allv.min(0),allv.max(0)) if box is None else box; c = (lo+hi)/2; sc = size*.9/max((hi-lo)[:2])
    img = np.zeros((size,size,3),float)+bg; zb = np.full((size,size),-1e9); L = np.array([.4,.7,.6]); L /= np.linalg.norm(L)
    for v,n,uv,T,m in P:
        v = v@R.T; n = n@R.T; n /= np.linalg.norm(n,axis=1,keepdims=True)+1e-9
        mt = g.j['materials'][m]; pb = mt['pbrMetallicRoughness']
        tex = np.asarray(g.image(g.j['textures'][pb['baseColorTexture']['index']]['source'])).astype(float) if 'baseColorTexture' in pb else None
        col = np.array(pb.get('baseColorFactor',[1,1,1,1])[:3])**(1/2.2)*255
        s = np.stack([size/2+(v[:,0]-c[0])*sc,size/2-(v[:,1]-c[1])*sc,v[:,2]],1)
        for tri in T:
            p = s[tri]; x0,y0 = np.floor(p[:,:2].min(0)).astype(int); x1,y1 = np.ceil(p[:,:2].max(0)).astype(int)
            x0,y0 = max(x0,0),max(y0,0); x1,y1 = min(x1,size-1),min(y1,size-1)
            if x1<x0 or y1<y0: continue
            d = (p[1,0]-p[0,0])*(p[2,1]-p[0,1])-(p[2,0]-p[0,0])*(p[1,1]-p[0,1])
            if abs(d)<1e-9: continue
            Y,X = np.mgrid[y0:y1+1,x0:x1+1]; X = X+.5; Y = Y+.5
            b1 = ((X-p[0,0])*(p[2,1]-p[0,1])-(p[2,0]-p[0,0])*(Y-p[0,1]))/d; b2 = ((p[1,0]-p[0,0])*(Y-p[0,1])-(X-p[0,0])*(p[1,1]-p[0,1]))/d; b0 = 1-b1-b2
            z = b0*p[0,2]+b1*p[1,2]+b2*p[2,2]; ok = (b0>=0)&(b1>=0)&(b2>=0)&(z>zb[y0:y1+1,x0:x1+1])
            if not ok.any(): continue
            B = np.stack([b0,b1,b2],-1)[ok]; nn = B@n[tri]; li = .45+.75*np.abs(nn@L)
            if tex is not None:
                q = B@uv[tri]; H,Wd = tex.shape[:2]; cc = tex[(q[:,1]*H).astype(int)%H,(q[:,0]*Wd).astype(int)%Wd]
            else: cc = col
            yy,xx = np.nonzero(ok); img[yy+y0,xx+x0] = np.clip(cc*li[:,None],0,255); zb[yy+y0,xx+x0] = z[ok]
    return Image.fromarray(img.astype('u1'))

# ---- noise and shapes
def noise(h, w, cells, seed, octaves=5, tile=True):
    r = np.random.RandomState(seed); out = np.zeros((h,w)); amp = 1; tot = 0
    for o in range(octaves):
        n = cells*2**o
        if n > min(h,w)//2: break
        g = r.rand(n,n); g = np.pad(g,((0,1),(0,1)),'wrap'); y = np.linspace(0,n,h,endpoint=False); x = np.linspace(0,n,w,endpoint=False)
        yi = y.astype(int); xi = x.astype(int); fy = y-yi; fx = x-xi; fy = (fy*fy*(3-2*fy))[:,None]; fx = (fx*fx*(3-2*fx))[None]
        a = g[np.ix_(yi,xi)]*(1-fx)+g[np.ix_(yi,xi+1)]*fx; b = g[np.ix_(yi+1,xi)]*(1-fx)+g[np.ix_(yi+1,xi+1)]*fx
        out += amp*(a*(1-fy)+b*fy); tot += amp; amp *= .55
    return out/tot

def ramp(x, stops):
    xs = [s[0] for s in stops]; return np.stack([np.interp(x,xs,[s[1][k] for s in stops]) for k in range(3)],-1)

def flat(v, f):
    """split vertices so every face is flat shaded -> verts, normals, tris"""
    f = np.asarray(f); f = f[np.linalg.norm(np.cross(v[f[:,1]]-v[f[:,0]],v[f[:,2]]-v[f[:,0]]),axis=1)>1e-9]
    p = v[f].reshape(-1,3); n = np.cross(v[f[:,1]]-v[f[:,0]],v[f[:,2]]-v[f[:,0]]); n /= np.linalg.norm(n,axis=1,keepdims=True)+1e-12
    return p,np.repeat(n,3,0),np.arange(len(p)).reshape(-1,3)

def ico(sub):
    t = (1+5**.5)/2; v = np.array([[-1,t,0],[1,t,0],[-1,-t,0],[1,-t,0],[0,-1,t],[0,1,t],[0,-1,-t],[0,1,-t],[t,0,-1],[t,0,1],[-t,0,-1],[-t,0,1]],float)
    f = np.array([[0,11,5],[0,5,1],[0,1,7],[0,7,10],[0,10,11],[1,5,9],[5,11,4],[11,10,2],[10,7,6],[7,1,8],[3,9,4],[3,4,2],[3,2,6],[3,6,8],[3,8,9],[4,9,5],[2,4,11],[6,2,10],[8,6,7],[9,8,1]])
    v /= np.linalg.norm(v,axis=1,keepdims=True)
    for _ in range(sub):
        m = {}; v = list(v); nf = []
        def mid(a,b):
            k = (min(a,b),max(a,b))
            if k not in m: q = v[a]+v[b]; m[k] = len(v); v.append(q/np.linalg.norm(q))
            return m[k]
        for a,b,c in f: x,y,z = mid(a,b),mid(b,c),mid(c,a); nf += [[a,x,z],[b,y,x],[c,z,y],[x,y,z]]
        f = np.array(nf); v = np.array(v)
    return v,f

def frame(d):
    d = np.asarray(d,float); d = d/np.linalg.norm(d); u = np.cross(d,[0,0,1] if abs(d[2])<.9 else [1,0,0]); u /= np.linalg.norm(u); return np.stack([u,np.cross(d,u),d])

def prism(base, d, length, r0, r1, sides=6, tip=.25, twist=0., squash=1.):
    """crystal / horn / spike: a tapered prism from base along d that ends in a point"""
    F = frame(d); a = np.arange(sides)*2*np.pi/sides+twist; ring = np.stack([np.cos(a),np.sin(a)*squash],1); base = np.asarray(base,float)
    v = np.concatenate([base+(ring*r0)@F[:2],base+(ring*r1)@F[:2]+F[2]*length*(1-tip),[base+F[2]*length],[base]]); f = []
    for i in range(sides):
        k = (i+1)%sides; f += [[i,k,sides+k],[i,sides+k,sides+i],[sides+i,sides+k,2*sides],[k,i,2*sides+1]]
    return v,np.array(f)

def curve(pts, radii, sides=8, squash=1.):
    """tube through points with a radius at each: curved horns, tusks, straps"""
    pts = np.asarray(pts,float); V = []; f = []; n = len(pts)
    F = None
    for i in range(n):
        d = pts[min(i+1,n-1)]-pts[max(i-1,0)]; d /= np.linalg.norm(d)
        u = frame(d)[0] if F is None else F-d*(F@d); u /= np.linalg.norm(u); F = u; w = np.cross(d,u); a = np.arange(sides)*2*np.pi/sides
        V.append(pts[i]+radii[i]*(np.cos(a)[:,None]*u+squash*np.sin(a)[:,None]*w))
    V = np.concatenate(V+[[pts[0]],[pts[-1]]])
    for i in range(n-1):
        for k in range(sides): a,b = i*sides+k,i*sides+(k+1)%sides; f += [[a,b,b+sides],[a,b+sides,a+sides]]
    for k in range(sides): f += [[(k+1)%sides,k,n*sides],[(n-1)*sides+k,(n-1)*sides+(k+1)%sides,n*sides+1]]
    return V,np.array(f)
