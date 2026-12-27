from tex import *
import cv2
from PIL import ImageDraw
class Chart:
    """2D chart of part of the body. f(P)->(u 0..1 periodic if per, v 0..1, depth: larger = nearer)"""
    def __init__(s,b,f,W,H,per=True,sel=None,inner=None,nohair=None):
        s.b=b;s.f=f;s.W=W;s.H=H;s.per=per
        F=b.p['idx'].reshape(-1,3); P=b.p['pos']
        if sel is not None: F=F[sel(P[F].mean(1))]
        if nohair is not None:
            u=b.p['uv'][F].mean(1); H_,W_=nohair.shape[:2]; F=F[nohair[(u[:,1]*H_).astype(int).clip(0,H_-1),(u[:,0]*W_).astype(int).clip(0,W_-1),1]<.5]
        if inner is not None: # farthest outward-facing surface instead of the nearest
            m=P[F].mean(1); n=b.p['nor'][F].mean(1); F=F[(n*inner(m)).sum(1)>.15*np.linalg.norm(n,axis=1)*np.linalg.norm(inner(m),axis=1)]; ff=f; f=lambda q:ff(q)*[1,1,-1]
        c=f(P)[F].copy(); uv=b.p['uv'][F]; pos=P[F]
        if per:
            d=c[:,:,0]-c[:,:1,0]; c[:,:,0]-=np.round(d)
            c=np.concatenate([c+[k,0,0] for k in(-1,0,1)]); uv=np.tile(uv,(3,1,1)); pos=np.tile(pos,(3,1,1))
        s.vb=np.concatenate([c,uv,pos],-1).astype('f4').reshape(-1,8)
    def view(s,img,filt=True):
        size=(s.W,s.H)
        pg=ctx.program(vertex_shader='#version 330\nin vec3 c; in vec2 t; in vec3 p; out vec2 U; out vec3 Q; void main(){U=t;Q=p;gl_Position=vec4(c.x*2.-1.,c.y*2.-1.,-c.z,1);}',fragment_shader='#version 330\nuniform sampler2D s; in vec2 U; in vec3 Q; layout(location=0) out vec4 o; layout(location=1) out vec4 q; void main(){o=texture(s,U);q=vec4(Q,1);}')
        a=ctx.texture(size,4,dtype='f4'); q=ctx.texture(size,4,dtype='f4'); fb=ctx.framebuffer([a,q],ctx.depth_renderbuffer(size)); fb.use(); fb.clear(0,0,0,0); ctx.enable(moderngl.DEPTH_TEST); pg['s']=0
        H,W=img.shape[:2]; t=ctx.texture((W,H),3,img.astype('f4').tobytes(),dtype='f4'); t.filter=(moderngl.LINEAR if filt else moderngl.NEAREST,)*2; t.use(0)
        ctx.vertex_array(pg,[(ctx.buffer(s.vb.tobytes()),'3f 2f 3f','c','t','p')]).render()
        g=lambda x: np.frombuffer(x.read(),'f4').reshape(s.H,s.W,4)[::-1].copy()
        A,Q=g(a),g(q); s.Q=Q; r=A[...,:3].copy(); r[A[...,3]==0]=0; s.alpha=A[...,3]>0
        return r
    def back(s,tex,new,W,tol=.004):
        """write chart image new into the texture where weight W (0..1) > 0, visible texels only"""
        b=s.b; H,Wd=b.cov.shape; c=np.zeros((H,Wd,3),'f4'); m=b.cov; c[m]=s.f(b.P[m]); x=((c[...,0]%1) if s.per else c[...,0])*s.W-.5; y=(1-c[...,1])*s.H-.5
        x=x.astype('f4'); y=y.astype('f4'); ok=m&(y>=0)&(y<s.H-1)&(x>-1)&(x<s.W); bm=cv2.BORDER_WRAP if s.per else cv2.BORDER_REPLICATE
        smp=lambda I,q=cv2.INTER_LINEAR: cv2.remap(I.astype('f4'),x,y,q,borderMode=bm)
        Q=smp(np.where(s.alpha[...,None],s.Q[...,:3],9),cv2.INTER_NEAREST); ok&=np.linalg.norm(Q-b.P,axis=2)<tol
        w=(smp(W)*ok)[...,None]; tex[:]=tex*(1-w)+smp(new)*w; return tex
def head(b,W,H,inner=False,nohair=None):
    yr,c=dict(m=((1.42,1.76),(0,.01)),f=((1.36,1.72),(0,.01)))[b.g]
    def f(P):
        x,z=P[...,0]-c[0],P[...,2]-c[1]; return np.stack([np.arctan2(x,z)/(2*np.pi)+.5,(P[...,1]-yr[0])/(yr[1]-yr[0]),np.hypot(x,z)*4-.5],-1)
    return Chart(b,f,W,H,inner=(lambda m:np.stack([m[:,0]-c[0],0*m[:,0],m[:,2]-c[1]],1)) if inner else None,nohair=nohair)
def arm(b,sd,W,H,x0,x1):
    P=b.p['pos']; q=P[(P[:,0]*sd>x0)&(P[:,0]*sd<x1)]; k=np.stack([np.polyfit(q[:,0]*sd,q[:,i],1) for i in(1,2)])
    def f(P):
        x=P[...,0]*sd; y=P[...,1]-np.polyval(k[0],x); z=P[...,2]-np.polyval(k[1],x)
        return np.stack([np.arctan2(y,z)/(2*np.pi)+.5,1-(x-x0)/(x1-x0),np.hypot(y,z)*4-.5],-1)
    return Chart(b,f,W,H,sel=lambda c:c[:,0]*sd>x0-.05)
def save(a,fn,s=1,grid=True):
    im=Image.fromarray((a[...,:3].clip(0,1)*255).astype('u1'))
    if grid:
        d=ImageDraw.Draw(im)
        for x in range(0,im.width,200): d.line([(x,0),(x,im.height)],fill=(0,255,255)); d.text((x+2,2),str(x),fill=(255,255,0))
        for y in range(0,im.height,100): d.line([(0,y),(im.width,y)],fill=(0,255,255)); d.text((2,y+2),str(y),fill=(255,255,0))
    im.save(fn)
if __name__=='__main__':
    for g,r in(('m',(.15,.75)),('f',(.45,.62))):
        b=Body(g); o=[]
        for sd in(1,-1):
            c=arm(b,sd,1000,1000,*r); a=c.view(b.tex); m=c.view(b.mask); save(a,'/tmp/t1.png'); save((a+m)/2,'/tmp/t2.png'); o+=[Image.open('/tmp/t1.png').copy(),Image.open('/tmp/t2.png').copy()]
        sheet(o,4).resize((2000,500)).save(f'/tmp/arm_{g}.png')
