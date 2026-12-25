"""small static GLB builder. Quake axes in, 1 unit = 1 quake unit. glTF: quake x=z, y=x, z=y, 30 units/m"""
import numpy as np,struct,json,io,math
from PIL import Image,ImageDraw,ImageFilter,ImageFont
class G:
    def __init__(s): s.p=[];s.u=[];s.n=[];s.i=[]
    def tri(s,P,U,N=None,I=((0,1,2),)):
        P=np.asarray(P,float); b=sum(len(x) for x in s.p)
        if N is None:
            N=np.zeros_like(P)
            for a,c,d in I: f=np.cross(P[c]-P[a],P[d]-P[a]); N[a]+=f;N[c]+=f;N[d]+=f
        N=np.asarray(N,float); N=N/np.maximum(np.linalg.norm(N,axis=1,keepdims=True),1e-9)
        s.p.append(P);s.u.append(np.asarray(U,float));s.n.append(N);s.i.append(np.asarray(I)+b)
    def quad(s,P,uv=(0,0,1,1),N=None,both=False):
        """P: 4 corners, u0v0(top-left) u1v0 u1v1 u0v1"""
        a,b,c,d=uv; s.tri(P,[(a,b),(c,b),(c,d),(a,d)],N,((0,3,2),(0,2,1)))
    def tube(s,path,rad,sides=8,uv=(0,0,1,1),vrep=1.,cap=True,sq=None):
        path=np.asarray(path,float); n=len(path); R=[];U=[];N=[]; T=np.gradient(path,axis=0); t0=T[0]/np.linalg.norm(T[0]); xp=np.cross(np.array([0,0,1.]) if abs(t0[2])<.9 else np.array([1.,0,0]),t0); a0,b0,a1,b1=uv
        L=np.r_[0,np.cumsum(np.linalg.norm(np.diff(path,axis=0),axis=1))]; 
        for k in range(n):
            t=T[k]/np.linalg.norm(T[k]); x=xp-t*(xp@t); x/=np.linalg.norm(x); xp=x; y=np.cross(t,x)
            for j in range(sides+1):
                q=2*math.pi*j/sides; d=x*math.cos(q)+y*math.sin(q); r=rad[k]*(1 if sq is None else sq(q,k)); R.append(path[k]+d*r); N.append(d); f=(L[k]/L[-1]*vrep)%1.0001; U.append((a0+(a1-a0)*j/sides,b0+(b1-b0)*f))
        I=[]
        for k in range(n-1):
            for j in range(sides): a=k*(sides+1)+j; b=a+sides+1; I+=[(a,a+1,b+1),(a,b+1,b)]
        s.tri(R,U,N,I)
        if cap and rad[-1]>.6:
            c=len(R); s.tri([path[-1]]+R[-(sides+1):],[((a0+a1)/2,b0)]*(sides+2),None,[(0,1+j,2+j) for j in range(sides)])
    def rock(s,c,r,seed,uv=(0,0,1,1),sq=(1,1,1),sub=1,rough=.28):
        rng=np.random.default_rng(seed); t=(1+5**.5)/2; V=[(-1,t,0),(1,t,0),(-1,-t,0),(1,-t,0),(0,-1,t),(0,1,t),(0,-1,-t),(0,1,-t),(t,0,-1),(t,0,1),(-t,0,-1),(-t,0,1)]; F=[(0,11,5),(0,5,1),(0,1,7),(0,7,10),(0,10,11),(1,5,9),(5,11,4),(11,10,2),(10,7,6),(7,1,8),(3,9,4),(3,4,2),(3,2,6),(3,6,8),(3,8,9),(4,9,5),(2,4,11),(6,2,10),(8,6,7),(9,8,1)]
        V=[np.array(v)/np.linalg.norm(v) for v in V]
        for _ in range(sub):
            M={};F2=[]
            def mid(a,b):
                k=(min(a,b),max(a,b))
                if k not in M: v=V[a]+V[b]; V.append(v/np.linalg.norm(v)); M[k]=len(V)-1
                return M[k]
            for a,b,q in F: x,y,z=mid(a,b),mid(b,q),mid(q,a); F2+=[(a,x,z),(b,y,x),(q,z,y),(x,y,z)]
            F=F2
        V=np.array(V); k=rng.normal(size=(7,3)); k/=np.linalg.norm(k,axis=1,keepdims=True); d=np.ones(len(V))
        for q in k: d=np.minimum(d,(.72+.25*rng.random())/np.maximum(V@q,1e-3))   # flat chipped faces
        d*=1+rough*(rng.random(len(V))-.5); P=V*d[:,None]*r*np.array(sq)+np.array(c)
        a0,b0,a1,b1=uv
        for f in F:
            q=P[list(f)]; nn=np.cross(q[1]-q[0],q[2]-q[0]); ax=int(np.argmax(np.abs(nn))); o=[i for i in range(3) if i!=ax]; w=(q[:,o]/ (r*2.2)); w=w-np.floor(w.min(0)); w=np.clip(w,0,1.5)/1.5; s.tri(q,np.c_[a0+(a1-a0)*w[:,0],b0+(b1-b0)*w[:,1]])
    def save(s,fn,img,alpha=False,name='mat',rough=.9,q=88):
        P=np.concatenate(s.p);U=np.concatenate(s.u);N=np.concatenate(s.n);I=np.concatenate(s.i).ravel(); sw=lambda A:A[:,[1,2,0]]
        P=sw(P)/30.;N=sw(N); b=io.BytesIO(); img.save(b,'PNG') if alpha else img.convert('RGB').save(b,'JPEG',quality=q); tb=b.getvalue(); B=[P.astype('<f4').tobytes(),N.astype('<f4').tobytes(),U.astype('<f4').tobytes(),I.astype('<u4').tobytes(),tb]; V=[];o=0;out=b''
        for x in B: V.append(dict(buffer=0,byteOffset=o,byteLength=len(x))); x+=b'\0'*(-len(x)%4); out+=x; o+=len(x)
        for k in(0,1,2): V[k]['target']=34962
        V[3]['target']=34963; m=dict(name=name,doubleSided=True,pbrMetallicRoughness=dict(baseColorTexture=dict(index=0),metallicFactor=0,roughnessFactor=rough))
        if alpha: m.update(alphaMode='MASK',alphaCutoff=.5)
        A=lambda v,c,t,n,**k:dict(bufferView=v,componentType=c,type=t,count=n,**k)
        j=dict(asset=dict(version='2.0',generator='tremor terrain props'),scene=0,scenes=[dict(nodes=[0])],nodes=[dict(mesh=0,name=name)],meshes=[dict(name=name,primitives=[dict(attributes=dict(POSITION=0,NORMAL=1,TEXCOORD_0=2),indices=3,material=0)])],materials=[m],textures=[dict(source=0,sampler=0)],samplers=[dict(magFilter=9729,minFilter=9987)],images=[dict(bufferView=4,mimeType='image/png' if alpha else 'image/jpeg',name=name)],
            accessors=[A(0,5126,'VEC3',len(P),min=P.min(0).tolist(),max=P.max(0).tolist()),A(1,5126,'VEC3',len(N)),A(2,5126,'VEC2',len(U)),A(3,5125,'SCALAR',len(I))],bufferViews=V,buffers=[dict(byteLength=len(out))])
        js=json.dumps(j,separators=(',',':')).encode(); js+=b' '*(-len(js)%4); open(fn,'wb').write(struct.pack('<4sII',b'glTF',2,28+len(js)+len(out))+struct.pack('<I4s',len(js),b'JSON')+js+struct.pack('<I4s',len(out),b'BIN\0')+out)
        return len(P),len(I)//3
def nz(h,w,s,seed,ax=(1,1)):
    from scipy.ndimage import gaussian_filter as g
    a=g(np.random.default_rng(seed).normal(size=(h,w)),(s*ax[0],s*ax[1]),mode='wrap'); return a/a.std()
def bleed(im):
    """fill the colour under transparent texels so mips don't show fringes"""
    a=np.asarray(im).astype(float); al=a[...,3:]/255; c=a[...,:3]*al; w=al.copy()
    from scipy.ndimage import gaussian_filter as g
    for s in(2,8,30): cc=np.dstack([g(c[...,k],s) for k in range(3)]); ww=g(w[...,0],s)[...,None]; f=cc/np.maximum(ww,1e-4); m=(w<.02)&(ww>.002); c=np.where(m,f,c); w=np.where(m,1,w)
    out=np.where(al>.3,a[...,:3],c/np.maximum(w,1e-3)); return Image.fromarray(np.dstack([np.clip(out,0,255),a[...,3]]).astype(np.uint8),'RGBA')
