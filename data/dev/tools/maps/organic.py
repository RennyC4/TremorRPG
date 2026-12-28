"""Things that grow: rock spans, trunks, roots, limbs, leaf canopies, hanging ivy (2026-12-27). Everything is one continuous surface (M.skin),
and what hangs or stands on it is placed on the surface itself (Surf), never by eye."""
import math, zlib, numpy as np
from bl import M, unit, TS
def lattice(seed):
    g=np.random.default_rng(seed).random((16,16,16))*2-1
    def f(p):
        p=np.asarray(p,float); i=np.floor(p).astype(int); t=p-i; t=t*t*(3-2*t); v=0
        for a in(0,1):
            for b in(0,1):
                for c in(0,1): v=v+g[(i[...,0]+a)%16,(i[...,1]+b)%16,(i[...,2]+c)%16]*(t[...,0] if a else 1-t[...,0])*(t[...,1] if b else 1-t[...,1])*(t[...,2] if c else 1-t[...,2])
        return v
    return f
class Surf:
    """closed rings (as M.skin takes them) as a surface to stand on"""
    def __init__(s): s.T=[]
    def add(s,R):
        for A,B in zip(R,R[1:]):
            n=len(A)
            for i in range(n): j=(i+1)%n; s.T+=[(A[i],A[j],B[i]),(A[j],B[j],B[i])]
        s.A=np.array(s.T,float); return R
    def ray(s,o,d):
        """distances along d where the ray from o meets the surface, sorted"""
        o=np.asarray(o,float); d=np.asarray(d,float); a,b,c=s.A[:,0],s.A[:,1],s.A[:,2]; e1,e2=b-a,c-a; p=np.cross(d,e2); q=(e1*p).sum(1); ok=np.abs(q)>1e-9; q=np.where(ok,q,1); t=o-a; u=(t*p).sum(1)/q; r=np.cross(t,e1); v=(r@d)/q; k=(e2*r).sum(1)/q
        return np.sort(k[ok&(u>=-1e-6)&(v>=-1e-6)&(u+v<=1+1e-6)&(k>1e-6)])
    def under(s,x,y,z0=-4000):
        """height of the lowest surface over (x,y)"""
        h=s.ray((x,y,z0),(0,0,1.)); return z0+h[0] if len(h) else None
    def top(s,x,y,z0=6000): h=s.ray((x,y,z0),(0,0,-1.)); return z0-h[0] if len(h) else None
def ringed(m,rings,mat,sc,surf=None,**k):
    if surf is not None: surf.add([np.asarray(q,float) for q in rings])
    return m.skin(rings,mat,sc,**k)
def limb(m,surf,path,rad,mat='tr_barkm',sc=1.,**k):
    """M.limb, but remembered by surf"""
    keep=m.skin
    def sk(R,*a,**q): surf is not None and surf.add([np.asarray(x,float) for x in R]); return keep(R,*a,**q)
    m.skin=sk
    try: return m.limb(path,rad,mat,sc,**k)
    finally: del m.skin
def bend(p,q,sag=0.,side=0.,n=5):
    """points from p to q on a gentle curve: sag down in the middle, side = sideways"""
    p,q=np.asarray(p,float),np.asarray(q,float); d=q-p; w=np.cross(d,(0,0,1.)); w=w/(np.linalg.norm(w) or 1); return [p+d*t+np.array([0,0,-1.])*sag*4*t*(1-t)+w*side*4*t*(1-t) for t in np.linspace(0,1,n)]
def curtain(m,surf,x,y,yaw,w,h,strip=46,bite=12,fringe=True,mat='{tr_ivy'):
    """ivy hanging from the underside of surf, width w along yaw: narrow strips, each one starting inside the rock right above it"""
    g=m.cur; r=m.r; a=math.radians(yaw); d=np.array([math.cos(a),math.sin(a)]); nr=np.array([-d[1],d[0]]); n=max(2,round(w/strip)); m.group('func_detail_illusionary'); u0=r.random()
    for i in range(n):
        q=(i+.5)/n-.5; o=r.uniform(-4,4); px,py=x+d[0]*w*q+nr[0]*o,y+d[1]*w*q+nr[1]*o; zs=[surf.under(px+d[0]*w/n*k,py+d[1]*w/n*k) for k in(-.5,0,.5)]; zs=[z for z in zs if z is not None]
        if len(zs)<3: continue
        z=max(zs)+bite; H=h*(1-1.1*abs(q))*r.uniform(.72,1.1)+(max(zs)-min(zs)); m.strip((px,py,z-H/2),(d[0],d[1],0),w/n*1.12,H,mat,(u0+i/n*max(1,w/170))%1,1/n*max(1,w/170))
        if fringe: m.card((px+nr[0]*1.5,py+nr[1]*1.5,min(zs)-4),(d[0],d[1],r.uniform(-.2,.2)),(0,0,1),w/n*r.uniform(1.7,2.3),r.uniform(34,56),'{tr_ivyt',.3)
    m.cur=g
def climber(m,rings,i0,i1,k0,k1,off=1.6,mat='{tr_ivy'):
    """ivy climbing a skin: over the sides i0..i1 from ring k0 up to about k1, thick at the foot and ragged at the top; follows the bark exactly"""
    g=m.cur; m.group('func_detail_illusionary'); R=[np.asarray(q,float) for q in rings]; n=len(R[0]); W_=i1-i0
    for x,i in enumerate(range(i0,i1)):
        e=abs((x+.5)/W_-.5)*2; k_=max(k0+1,round(k1-(k1-k0)*.55*e*e-m.r.random()*1.4)); K=range(k0,k_); L=[0]
        for k in K: L.append(L[-1]+float(np.linalg.norm(R[k+1]-R[k],axis=1).mean()))
        for y,k in enumerate(K):
            A,B=R[k],R[k+1]; j=(i+1)%n; i_=i%n; c0,c1=A.mean(0),B.mean(0); out=lambda p,c:p+unit(p-c)*off; q=[out(A[i_],c0),out(A[j],c0),out(B[j],c1),out(B[i_],c1)]; N=unit(np.cross(q[1]-q[0],q[3]-q[0])); N=N if N@(q[0]-c0)>0 else -N
            u=(x/W_*.98+.01,(x+1)/W_*.98+.01); v=[.02+l/L[-1]*.97 for l in(L[y],L[y+1])]; W=[(u[0],v[0]),(u[1],v[0]),(u[1],v[1]),(u[0],v[1])]
            for t in((0,1,2),(0,2,3)): m._card=(x+y)%3; m.hull([q[p]+N*o for p in t for o in(0,.5)],lambda s_,N=N:mat if s_@N>.8 else 'skip',1.,uv=[W[p] for p in t for o in(0,.5)]); m._card=None
    m.cur=g
def crown(m,balls,mat='tr_leaf',cards=13,size=1.12,heart=.86,sq=(1.06,1.06,.8),low=-.95,parts=4):
    """a canopy out of clumps (centre, radius): each has a dark round heart, and leaf cards lie all over it like scales. Whatever would sit
    inside another clump is left out"""
    g=m.cur; q=m.r; sq=np.asarray(sq,float); B=[(np.asarray(c,float),float(r)) for c,r in balls]; C=np.array([b[0] for b in B]); Rr=np.array([b[1] for b in B]); hid=lambda p,i,f:any(j!=i and np.linalg.norm((p-C[j])/sq)<Rr[j]*f for j in range(len(B)))
    for i,(c,r) in enumerate(B):
        m.group('func_detail_illusionary',89,_tr_part='L%d'%(i%parts)); m.rock(c,r*heart,mat,1.8,18,sq,.15)
    m.group('func_detail_illusionary'); left=0
    for i,(c,r) in enumerate(B):
        a0=q.random()*6.28; n_=max(4,round(cards))
        for k in range(n_):
            e=low+(1.-low)*((k+.5)/n_); a=a0+k*2.39996+q.uniform(-.22,.22); rr=math.sqrt(max(0,1-e*e)); n=np.array([rr*math.cos(a),rr*math.sin(a),e]); p=c+n*sq*r*.90; tilt=q.normal(size=3)*.24; sz=r*size*q.uniform(.85,1.2),r*size*q.uniform(.85,1.15); w=q.uniform(-.6,.6)
            if hid(p,i,.86): left+=1; continue
            n2=unit(n+tilt); t=np.cross((0,0,1.),n2); t=unit(t) if np.linalg.norm(t)>.1 else np.array([1.,0,0]); up=np.cross(n2,t); m.card(p,t*math.cos(w)+up*math.sin(w),up*math.cos(w)-t*math.sin(w),*sz,'{tr_leafd',.4)
    m.cur=g; return left
def leafball(m,c,r,mat='tr_leaf',**k): crown(m,[(c,r)],mat,**k)
def rockring(c,t,rad,n,f,up=(0,1.,0),amp=(.20,.09),wl=(260,95),squash=1.,shift=0.):
    """one ring of eroded rock round c, square to t: f = noise of the place itself, so neighbouring rings belong together"""
    c=np.asarray(c,float); t=unit(t); b=unit(np.asarray(up,float)-t*np.dot(up,t)); a=np.cross(b,t); D=np.array([a*math.cos(2*math.pi*(i+shift)/n)+b*math.sin(2*math.pi*(i+shift)/n)*squash for i in range(n)]); P=c+D*rad; k=1+amp[0]*f(P/wl[0]+3.3)+amp[1]*(1-3.2*np.abs(f(P/wl[1]+7.7)))      # the fine part is creased, not round
    return c+D*(rad*k)[:,None]
