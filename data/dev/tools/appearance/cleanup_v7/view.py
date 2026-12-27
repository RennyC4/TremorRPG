import moderngl,numpy as np,struct,json,io,sys
from PIL import Image
ctx=moderngl.create_standalone_context(backend='egl')
def load(f):
    b=open(f,'rb').read(); n=struct.unpack('<I',b[12:16])[0]; j=json.loads(b[20:20+n]); off=20+n+8
    def acc(i):
        a=j['accessors'][i]; bv=j['bufferViews'][a['bufferView']]; dt={5126:'f4',5123:'u2',5125:'u4',5121:'u1'}[a['componentType']]; nc={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]
        o=off+bv.get('byteOffset',0)+a.get('byteOffset',0); st=bv.get('byteStride',0); sz=np.dtype(dt).itemsize*nc
        if st and st!=sz: return np.stack([np.frombuffer(b,dt,nc,o+k*st) for k in range(a['count'])])
        return np.frombuffer(b,dt,a['count']*nc,o).reshape(a['count'],nc)
    def img(ti):
        im=j['images'][j['textures'][ti]['source']]; bv=j['bufferViews'][im['bufferView']]
        return Image.open(io.BytesIO(b[off+bv.get('byteOffset',0):][:bv['byteLength']])).convert('RGBA')
    pr=[]
    for m in j['meshes']:
        for p in m['primitives']:
            a=p['attributes']; mt=j['materials'][p['material']]; t=mt.get('pbrMetallicRoughness',{}).get('baseColorTexture')
            pr.append(dict(pos=acc(a['POSITION']).astype('f4'),nor=acc(a['NORMAL']).astype('f4'),uv=acc(a['TEXCOORD_0']).astype('f4'),idx=acc(p['indices']).astype('u4').ravel(),tex=img(t['index']) if t else None,mat=mt))
    return j,pr
VS='''#version 330
uniform mat4 mvp; in vec3 p; in vec3 n; in vec2 t; out vec3 N; out vec2 T; void main(){N=n;T=t;gl_Position=mvp*vec4(p,1);}'''
FS='''#version 330
uniform sampler2D s; uniform sampler2D mk; uniform vec3 L; uniform float amb; uniform float cut; in vec3 N; in vec2 T; out vec4 o; //RECOL
void main(){vec4 c=texture(s,T); if(c.a<cut) discard; c.rgb=recol(c.rgb,T); vec3 n=normalize(N); if(!gl_FrontFacing) n=-n; float d=max(dot(n,L),0.); o=vec4(c.rgb*(amb+(1.-amb)*d),1);}'''
def look(eye,at,fov,asp,near=.01,far=200):
    eye=np.array(eye,float);at=np.array(at,float); f=at-eye; f/=np.linalg.norm(f); s=np.cross(f,[0,1,0]); s/=np.linalg.norm(s); u=np.cross(s,f)
    V=np.eye(4); V[0,:3]=s;V[1,:3]=u;V[2,:3]=-f; V[:3,3]=-V[:3,:3]@eye
    k=1/np.tan(np.radians(fov)/2); P=np.zeros((4,4)); P[0,0]=k/asp;P[1,1]=k;P[2,2]=(far+near)/(near-far);P[2,3]=2*far*near/(near-far);P[3,2]=-1
    return (P@V).astype('f4')
def render(prs,eye,at,fov=30,size=(700,700),bg=(.55,.62,.7),L=(.4,.6,.7),amb=.55,cut=0.,recol='vec3 recol(vec3 c,vec2 u){return c;}',mask=None,xf=None):
    pg=ctx.program(vertex_shader=VS,fragment_shader=FS.replace('//RECOL','\n'+recol+'\n'))
    fb=ctx.framebuffer([ctx.renderbuffer(size,4,samples=4)],ctx.depth_renderbuffer(size,samples=4)); fb.use(); ctx.enable(moderngl.DEPTH_TEST); fb.clear(*bg)
    pg['mvp'].write(look(eye,at,fov,size[0]/size[1]).T.tobytes()); L=np.array(L)/np.linalg.norm(L); pg['L']=tuple(L); pg['amb']=amb; pg['cut']=cut
    if mask is not None and 'mk' in pg:
        mt=ctx.texture(mask.size,3,mask.convert('RGB').tobytes()); mt.build_mipmaps(); mt.anisotropy=8; mt.use(1); pg['mk']=1
    for p in prs:
        t=ctx.texture(p['tex'].size,4,p['tex'].tobytes()); t.build_mipmaps(); t.anisotropy=8; t.use(0); pg['s']=0
        vb=ctx.buffer(np.hstack([p['pos'],p['nor'],p['uv']]).astype('f4').tobytes()); ib=ctx.buffer(p['idx'].tobytes())
        ctx.vertex_array(pg,[(vb,'3f 3f 2f','p','n','t')],ib).render()
    r=ctx.framebuffer([ctx.renderbuffer(size,4)]); ctx.copy_framebuffer(r,fb)
    return Image.frombytes('RGB',size,r.read(components=3,alignment=1)).transpose(Image.FLIP_TOP_BOTTOM)
def sheet(ims,cols):
    w,h=ims[0].size; rows=-(-len(ims)//cols); o=Image.new('RGB',(w*cols,h*rows))
    for i,m in enumerate(ims): o.paste(m,(i%cols*w,i//cols*h))
    return o
