import struct,sys,os,math,numpy as np
from paths import *
try: import moderngl      # only needed for the previewer
except ImportError: moderngl=None
from PIL import Image
Image.MAX_IMAGE_PIXELS=None
T=EX=TEX
PAL=None
def pal():
    global PAL
    if PAL is None:
        PAL=np.frombuffer(open(os.path.join(HERE,'pal.lmp'),'rb').read(),np.uint8).reshape(256,3)
    return PAL
class Bsp:
    def __init__(s,p):
        d=s.d=open(p,'rb').read(); s.two=d[:4]==b'BSP2'
        s.L=L=[struct.unpack_from('<ii',d,4+8*i) for i in range(15)]
        def arr(i,dt): return np.frombuffer(d,dt,L[i][1]//np.dtype(dt).itemsize,L[i][0])
        s.v=arr(3,'<3f4').reshape(-1,3)
        s.pl=arr(1,np.dtype([('n','<3f4'),('d','<f4'),('t','<i4')]))
        s.ti=arr(6,np.dtype([('s','<4f4'),('t','<4f4'),('m','<i4'),('f','<i4')]))
        if s.two: s.f=arr(7,np.dtype([('p','<i4'),('side','<i4'),('fe','<i4'),('ne','<i4'),('ti','<i4'),('st','u1',4),('lo','<i4')])); s.e=arr(12,'<u4').reshape(-1,2)
        else: s.f=arr(7,np.dtype([('p','<u2'),('side','<u2'),('fe','<i4'),('ne','<u2'),('ti','<u2'),('st','u1',4),('lo','<i4')])); s.e=arr(12,'<u2').reshape(-1,2)
        s.se=arr(13,'<i4'); s.lm=np.frombuffer(d,np.uint8,L[8][1],L[8][0]); s.rgb=False
        s.m=arr(14,np.dtype([('mn','<3f4'),('mx','<3f4'),('o','<3f4'),('h','<4i4'),('vl','<i4'),('ff','<i4'),('nf','<i4')]))
        end=(max(o+n for o,n in L)+3)&~3; s.x={}
        if d[end:end+4]==b'BSPX':
            for i in range(struct.unpack_from('<i',d,end+4)[0]):
                nm,o,l=struct.unpack_from('<24sii',d,end+8+32*i); s.x[nm.strip(b'\0').decode()]=d[o:o+l]
        if 'RGBLIGHTING' in s.x: s.lm=np.frombuffer(s.x['RGBLIGHTING'],np.uint8); s.rgb=True
        s.shift=np.frombuffer(s.x['LMSHIFT'],np.uint8) if 'LMSHIFT' in s.x else None
        s.ents=d[L[0][0]:L[0][0]+L[0][1]].decode('latin1')
        o=L[2][0]; s.mt=[]
        for i in range(struct.unpack_from('<i',d,o)[0]):
            q=struct.unpack_from('<i',d,o+4+4*i)[0]
            if q<0: s.mt.append(('',64,64,None)); continue
            nm,w,h,m=struct.unpack_from('<16sIII',d,o+q); nm=nm.split(b'\0')[0].decode('latin1')
            s.mt.append((nm,w,h,np.frombuffer(d,np.uint8,w*h,o+q+m).reshape(h,w) if m else None))
_tc={};_gl={}
def gettex(ctx,b,base,i,mark):
    nm,w,h,px=b.mt[i]; k=(nm,base,mark)
    if k in _tc: return _tc[k]
    im=None
    for D in (EX,T):
        for sub in (base+'/',''):
            for e in ('.jpg','.png','.tga','.jpeg'):
                p=D+sub+nm.replace('*','#')+e
                if os.path.exists(p) and im is None: im=Image.open(p).convert('RGBA' if nm[:1]=='{' else 'RGB')
    if im is None and nm.startswith('*'): im=Image.new('RGB',(4,4),(45,85,95))
    miss=im is None
    if im is None:
        im=Image.fromarray(pal()[px].astype(np.uint8)) if px is not None else Image.new('RGB',(4,4),(255,0,255))
        if mark: im=Image.blend(im,Image.new('RGB',im.size,(255,0,255)),.35)
    if max(im.size)>1024: im=im.resize((min(1024,im.width),min(1024,im.height)),Image.LANCZOS)
    t=ctx.texture(im.size,len(im.getbands()),im.tobytes(),alignment=1); t.build_mipmaps(); t.anisotropy=8
    if miss: t.filter=(moderngl.NEAREST_MIPMAP_LINEAR,moderngl.NEAREST)
    _tc[k]=t; return t
ctx=None
VS='''#version 330
uniform mat4 M; in vec3 p; in vec2 uv; in vec2 lv; in vec3 n; out vec2 u,l; out vec3 w,N; void main(){gl_Position=M*vec4(p,1);u=uv;l=lv;w=p;N=n;}'''
FS='''#version 330
uniform sampler2D t,lm; uniform vec3 eye,fogc; uniform float fog,gain,alpha; uniform int full; in vec2 u,l; in vec3 w,N; out vec4 o;
void main(){vec4 q=texture(t,u); if(q.a<.5)discard; vec3 c=q.rgb; vec3 L=texture(lm,l).rgb*2.*gain; if(full==1)L=vec3(.35+.65*max(0.,dot(N,normalize(vec3(-.45,-.5,.75))))); if(full==2)L=vec3(1); c=c*L; float d=length(w-eye); c=mix(fogc,c,exp(-pow(d*fog,2.)));o=vec4(c,alpha);}'''
class Scene:
    def __init__(s,path,mark=False,skipm=()):
        global ctx
        if ctx is None: ctx=moderngl.create_standalone_context(backend='egl')
        s.prog=ctx.program(VS,FS); b=s.b=Bsp(path); base=os.path.basename(path)[:-4]
        A=4096; AH=12288; at=np.zeros((AH,A,3),np.uint8); cx=cy=rh=0; at[0:2,0:2]=0; cx=4;rh=4
        G={}
        own=np.zeros(len(b.f),int)
        ents=[]
        for mi,m in enumerate(b.m): own[m['ff']:m['ff']+m['nf']]=mi
        import re
        blk=re.findall(r'\{([^}]*)\}',b.ents); off={}; hide=set()
        for q in blk:
            kv=dict(re.findall(r'"([^"]+)" "([^"]*)"',q))
            if kv.get('model','').startswith('*'):
                i=int(kv['model'][1:]); 
                if 'trigger' in kv.get('classname',''): hide.add(i)
                off[i]=np.array([float(x) for x in kv.get('origin','0 0 0').split()])
        s.kv=[dict(re.findall(r'"([^"]+)" "([^"]*)"',q)) for q in blk]
        for fi,f in enumerate(b.f):
            if own[fi] in hide: continue
            ti=b.ti[f['ti']]; nm,w,h,_=b.mt[ti['m']]
            if nm in('skip','clip','trigger','origin','hint','null'): continue
            se=b.se[f['fe']:f['fe']+f['ne']]; ed=b.e[np.abs(se)]; vi=np.where(se>=0,ed[:,0],ed[:,1]); P=b.v[vi].astype(float)
            S=P@ti['s'][:3]+ti['s'][3]; Tt=P@ti['t'][:3]+ti['t'][3]
            n=b.pl[f['p']]['n']*(-1 if f['side'] else 1)
            sc=16 if b.shift is None else 1<<int(b.shift[fi])
            lo=f['lo']; 
            smin=math.floor(round(S.min(),3)/sc);tmin=math.floor(round(Tt.min(),3)/sc);sw=math.ceil(round(S.max(),3)/sc)-smin+1;th=math.ceil(round(Tt.max(),3)/sc)-tmin+1
            if lo<0 or f['st'][0]==255:
                lu=np.full((len(P),2),.5); 
                if nm.startswith('*'): lu[:]=-1
            else:
                if cx+sw+1>A: cx=0;cy+=rh+1;rh=0
                if cy+th<AH:
                    if b.rgb: px=b.lm[lo*3:lo*3+sw*th*3]; px=px.reshape(th,sw,3) if len(px)==sw*th*3 else 0
                    else: px=b.lm[lo:lo+sw*th]; px=px.reshape(th,sw,1) if len(px)==sw*th else 0
                    at[cy:cy+th,cx:cx+sw]=px
                lu=np.stack([S/sc-smin+cx+.5,Tt/sc-tmin+cy+.5],1); cx+=sw+1; rh=max(rh,th)
            P=P+off.get(own[fi],0)
            V=np.concatenate([P,np.stack([S/w,Tt/h],1),lu/[A,AH],np.tile(n,(len(P),1))],1).astype('f4')
            g=G.setdefault(ti['m'],[])
            for i in range(1,len(P)-1): g+= [V[0],V[i],V[i+1]]
        if cy>=AH: print('atlas overflow',cy)
        s.at=ctx.texture((A,AH),3,at.tobytes(),alignment=1)
        s.g=[]
        for m,g in G.items():
            vb=ctx.buffer(np.array(g,'f4').tobytes()); s.g.append((b.mt[m][0],gettex(ctx,b,base,m,mark),ctx.vertex_array(s.prog,vb,'p','uv','lv','n')))
        s.g.sort(key=lambda x:x[0].startswith('*'))
        s.models(path)
        s.mn=b.m[0]['mn'];s.mx=b.m[0]['mx']
    def models(s,path):
        import glb,re,io
        L=[]
        for kv in s.kv:
            c=kv.get('classname');mn={'misc_model':kv.get('model','')[7:],'misc_walltorch1':'walltorch1.glb','misc_walltorch2':'walltorch2.glb','misc_barrel':'barrel.glb','misc_tree':'tree.glb','misc_tree2':'tree2.glb'}.get(c)
            if mn and os.path.exists(glb.M+mn): L.append((mn,[float(x) for x in kv['origin'].split()],float(kv.get('angles','0 0 0').split()[1]) or float(kv.get('angle',0)),float(kv.get('scale',1))))
        s.placed=L
        for mn,o,yaw,sc in L:
            if mn not in _gl:
                _gl[mn]=[]
                for P,UV,I,im,col in glb.load(mn):
                    q=np.stack([P[:,2],P[:,0],P[:,1]],1)*30; tx=Image.open(io.BytesIO(im)).convert('RGBA') if im else Image.new('RGBA',(4,4),tuple(int(255*x) for x in col[:3])+(255,))
                    tx.thumbnail((512,512)); t=ctx.texture(tx.size,4,tx.tobytes(),alignment=1); t.build_mipmaps(); T=q[I].reshape(-1,3,3); n=np.cross(T[:,1]-T[:,0],T[:,2]-T[:,0]); n/=np.linalg.norm(n,axis=1,keepdims=True)+1e-9; _gl[mn].append((q[I],UV[I],np.repeat(n,3,0),t))
            a=math.radians(yaw);R=np.array([[math.cos(a),-math.sin(a),0],[math.sin(a),math.cos(a),0],[0,0,1]])
            for q,uv,n,t in _gl[mn]:
                V=np.concatenate([q@R.T*sc+o,uv,np.full((len(q),2),-1.),n@R.T],1).astype('f4'); s.g.append(('~'+mn,t,ctx.vertex_array(s.prog,ctx.buffer(V.tobytes()),'p','uv','lv','n')))
    def shot(s,eye,at,size=(960,600),fov=75,full=0,gain=1.,fog=0,sky=(.62,.7,.78),cull=True,ortho=None):
        W,H=size; fb=ctx.framebuffer(ctx.texture(size,3,samples=0),ctx.depth_renderbuffer(size)); fb.use(); fb.clear(*sky); ctx.enable(moderngl.DEPTH_TEST)
        ctx.enable(moderngl.BLEND); 
        if cull: ctx.enable(moderngl.CULL_FACE); ctx.front_face='cw'
        else: ctx.disable(moderngl.CULL_FACE)
        e=np.array(eye,float);f=np.array(at,float)-e;f/=np.linalg.norm(f);up=np.array([0,0,1.]) if abs(f[2])<.999 else np.array([0,1.,0])
        r=np.cross(f,up);r/=np.linalg.norm(r);u=np.cross(r,f)
        V=np.eye(4);V[0,:3]=r;V[1,:3]=u;V[2,:3]=-f;V[:3,3]=-V[:3,:3]@e
        n,fa=4.,20000.
        if ortho: P=np.diag([2/ortho,2/ortho*W/H,-2/(fa-n),1.]);P[2,3]=-(fa+n)/(fa-n)
        else:
            q=1/math.tan(math.radians(fov)/2);P=np.zeros((4,4));P[0,0]=q;P[1,1]=q*W/H;P[2,2]=-(fa+n)/(fa-n);P[2,3]=-2*fa*n/(fa-n);P[3,2]=-1
        s.prog['M'].write((P@V).T.astype('f4').tobytes())
        def U(k,v):
            if k in s.prog: s.prog[k]=v
        U('eye',tuple(e));U('fogc',tuple(sky));U('fog',fog);U('gain',gain);U('t',0);U('lm',1);s.at.use(1)
        for nm,t,va in s.g:
            t.use(0);w=nm.startswith('*');U('full',2 if w else 1 if nm[0]=='~' else full); ctx.disable(moderngl.CULL_FACE) if nm[0] in '~*{' else (ctx.enable(moderngl.CULL_FACE) if cull else None);U('alpha',.65 if w else 1.);va.render()
        im=Image.frombytes('RGB',size,fb.read(components=3,alignment=1)).transpose(1); fb.release(); return im
def sheet(ims,cols,path):
    w,h=ims[0].size;R=(len(ims)+cols-1)//cols;o=Image.new('RGB',(w*cols,h*R))
    for i,m in enumerate(ims): o.paste(m,(i%cols*w,i//cols*h))
    o.save(path,quality=88)
def orbit(s,az,el,k=1.25,**kw):
    c=(s.mn+s.mx)/2;r=np.linalg.norm(s.mx-s.mn)/2*k*1.15;a,e=math.radians(az),math.radians(el)
    return s.shot(c+r*np.array([math.cos(a)*math.cos(e),math.sin(a)*math.cos(e),math.sin(e)]),c,**kw)
