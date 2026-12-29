#!/usr/bin/env python3
"""Hair styles for the bald player bodies (made by bald.py from dev/models/player_*_hair.glb).
Writes models/hair_<style>_<m|f>.glb, hair_<style>_<m|f>_h.glb (what shows under a helmet) and textures/tremor_hair_{m,f}.png.
Every style is skinned to the body's own skeleton (same nodes, same order), without animations: the client draws it with the
wearer's skeleton object, like the armor.
Usage: hair.py <bald models dir> <models out> <textures out> [style,style]"""
import sys,os
from bald import *
STY=['buzz','slick','tousled','bob','long','ponytail','topknot','braid','mohawk','pigtails']
EYE={'m':1.632,'f':1.578};TOP={'m':1.753,'f':1.700};XC={'m':0.,'f':.0045}
CHIN={'m':1.515,'f':1.470}
nz=lambda a:a/(np.linalg.norm(a,axis=-1,keepdims=True)+1e-12)
def HL(az):
    a=abs((az+180)%360-180);return np.interp(a,[0,24,38,50,58,66,76,86,98,110,122,138,158,180],[.66,.655,.61,.45,.22,-.02,-.10,.13,.16,.05,-.18,-.42,-.55,-.58])
class Head:
    def __init__(s,sex,d):
        ex=.0745 if sex=='m' else .066      # further out than this at ear height is ear
        s.sex=sex;s.g=Glb(f'{d}/player_{sex}.glb');v,n,u,T,_=pose(s.g)[0];s.v,s.n,s.T=v,n,T
        s.C=np.array([XC[sex],EYE[sex]+.012,.0 if sex=='m' else .008]);s.k=(TOP[sex]-EYE[sex])/.121
        B=np.array([[a,b,8-a-b] for a in range(9) for b in range(9-a)])/8.
        up=v[T].mean(1)[:,1]>1.05;P=np.einsum('kb,tbc->tkc',B,v[T[up]]).reshape(-1,3);N=nz(np.einsum('kb,tbc->tkc',B,n[T[up]])).reshape(-1,3)
        s.P,s.N=P,N;s.t=cKDTree(P)
        e=(P[:,1]>EYE[sex]-.045)&(P[:,1]<EYE[sex]+.036)&(abs(P[:,0]-XC[sex])>ex)
        s.noear=cKDTree(P[~e]);s.PE,s.NE=P[~e],N[~e]
        # scalp radius by direction (ears left out)
        D,F=ico(5);s.D=D;Tr=T[up];c=v[Tr].mean(1);ear=(abs(c[:,0]-XC[sex])>ex)&(c[:,1]>EYE[sex]-.05)&(c[:,1]<EYE[sex]+.036);Tr=Tr[~ear&(c[:,1]>1.45)&(np.linalg.norm(c-s.C,axis=1)<.155)&(abs(c[:,0]-XC[sex])<.095)]
        p=v[Tr]-s.C;e1=p[:,1]-p[:,0];e2=p[:,2]-p[:,0];R=np.zeros(len(D))
        for q in range(0,len(D),256):
            d_=D[q:q+256];h=np.cross(d_[:,None],e2[None]);dt=(h*e1[None]).sum(-1);iv=1/np.where(abs(dt)<1e-12,1e-12,dt);tv=-p[:,0];uu=(tv[None]*h).sum(-1)*iv;qq=np.cross(tv,e1);vv=(d_[:,None]*qq[None]).sum(-1)*iv;t=(e2*qq).sum(-1)[None]*iv
            ok=(uu>=-1e-5)&(vv>=-1e-5)&(uu+vv<=1+2e-5)&(t>0);R[q:q+256]=np.where(ok,t,0).max(1)
        g=R>.03;tt=cKDTree(D[g]);dd,jj=tt.query(D,k=8);R=(R[g][jj]*np.exp(-(dd/.05)**2)).sum(1)/(np.exp(-(dd/.05)**2).sum(1)+1e-12);s.R=R;s.tD=cKDTree(D)
        # under the ears: the scalp carried on, so locks lie over them evenly
        q=nz(np.random.RandomState(9).randn(40000,3));q=s.C+q*s.rad(q)[:,None];q=q[(abs(q[:,0]-XC[sex])>.055)&(q[:,1]>EYE[sex]-.055)&(q[:,1]<EYE[sex]+.045)&(abs(q[:,2])<.05)];s.PE=np.concatenate([s.PE,q]);s.NE=np.concatenate([s.NE,nz((q-s.C)*[1,.6,.8])]);s.noear=cKDTree(s.PE)
    def rad(s,d):
        ds,i=s.tD.query(d,k=6);w=np.exp(-(ds/.025)**2)+1e-12;return (s.R[i]*w).sum(-1)/w.sum(-1)
    def surf(s,az,H):
        """scalp point at azimuth (deg) and height fraction H (0 = eyes, 1 = crown)"""
        y=EYE[s.sex]+H*(TOP[s.sex]-EYE[s.sex]);a=np.radians(az);es=np.radians(np.linspace(89,-62,420));d=np.stack([np.sin(a)*np.cos(es),np.sin(es),np.cos(a)*np.cos(es)],1);p=s.C+d*s.rad(d)[:,None];k=np.flatnonzero(p[:,1]<y);return p[k[0]] if len(k) else p[-1]
    def sd(s,q,ear=True):
        """signed distance to the body and its outward normal"""
        t,P,N=(s.t,s.P,s.N) if ear else (s.noear,s.PE,s.NE);d,i=t.query(q,k=5);w=1/(d+.002)**2;n=nz((N[i]*w[...,None]).sum(-2));r=q-P[i[...,0]];return np.where((r*N[i[...,0]]).sum(-1)>-1e-4,d[...,0],-d[...,0]),n
    def az(s,p): q=p-s.C;return np.degrees(np.arctan2(q[...,0],q[...,2]))
    def H(s,p): return (p[...,1]-EYE[s.sex])/(TOP[s.sex]-EYE[s.sex])
    def scalp(s,n,seed,m=.03):
        r=np.random.RandomState(seed);D,_=ico(5);d=nz(D+r.randn(*D.shape)*.012);d=d[r.permutation(len(d))];p=s.C+d*s.rad(d)[:,None];p=p[(s.H(p)>HL(s.az(p))+m)&(s.H(p)>np.where(abs(s.az(p))<140,-.24,-.47))]
        # farthest point sampling: even cover
        ch=[0];dm=np.linalg.norm(p-p[0],axis=1)
        for _ in range(n-1): i=dm.argmax();ch.append(i);dm=np.minimum(dm,np.linalg.norm(p-p[i],axis=1))
        return p[ch]
class Mesh:
    def __init__(s): s.V=[];s.N=[];s.U=[];s.T=[];s.G=[];s.n=0
    def add(s,V,N,U,T,g): s.V.append(V);s.N.append(N);s.U.append(U);s.T.append(np.asarray(T)+s.n);s.G.append(np.full(len(T),g));s.n+=len(V)
    def get(s): return [np.concatenate(x) for x in (s.V,s.N,s.U,s.T,s.G)]
VAR=6
def cap(M,h,pole,thick,H0=0.,part=None,g=0,NA=72,NR=11,edge=None,wave=1.):
    """hair lying on the scalp, from the hairline to 'pole' (crown, or where the hair is tied)"""
    az=np.arange(NA)*360/NA;r=np.random.RandomState(3);j=(r.rand(NA)-.5)*.05*wave
    E=np.stack([h.surf(a,(HL(a) if edge is None else edge(a))+q-.02) for a,q in zip(az,j)]);de=nz(E-h.C);dp=nz(pole-h.C)
    V=[];N=[];U=[]
    for i in range(NR+1):
        t=i/NR;o=np.arccos(np.clip(de@dp,-1,1))[:,None];tt=t*.9995;d=(np.sin((1-tt)*o)*de+np.sin(tt*o)*dp)/np.sin(o);d=nz(d);p=h.C+d*h.rad(d)[:,None];_,n=h.sd(p,False);n=nz(n*.6+d*.4)
        th=thick*np.interp(t,[0,.12,.3,1],[.25,.75,1,1]);V.append(p+n*th);N.append(n);k=np.arange(NA)%12;k=np.where(k>6,12-k,k)/6;U.append(np.stack([.752+k*.246,np.full(NA,.985-t*.90)],1))
    V=np.concatenate(V);T=[]
    for i in range(NR):
        for k in range(NA): a,b=i*NA+k,i*NA+(k+1)%NA;T+=[[a,b,b+NA],[a,b+NA,a+NA]]
    M.add(V,np.concatenate(N),np.concatenate(U),T,g)
def lock(M,h,pts,nrm,w,var,bow=.22,g=1,v0=0.,v1=1.,prof=None,blend=.55,ctr=None,flip=False):
    """a ribbon along pts, nrm = which way is out"""
    pts=np.asarray(pts);n=len(pts);t=np.gradient(pts,axis=0);t=nz(t);N=nz(nrm-(nrm*t).sum(1)[:,None]*t);b=np.cross(t,N);s=np.linspace(0,1,n)
    p=np.interp(s,[0,.15,.45,.8,1],[.55,.9,1,.8,.38]) if prof is None else prof(s);hw=(w*p/2)[:,None];c=(bow*w*p)[:,None]
    V=np.stack([pts-b*hw-N*c*.6,pts+N*c*.4,pts+b*hw-N*c*.6],1);nn=np.stack([nz(N-b*.75),N,nz(N+b*.75)],1)
    u0=(var%VAR)*.125+.004;uu=np.array([0,.5,1])*.117+u0
    if flip: uu=uu[::-1]
    U=np.stack([np.broadcast_to(uu,(n,3)),np.broadcast_to((v0+(v1-v0)*s)[:,None],(n,3))],-1);T=[]
    for i in range(n-1):
        for k in range(2): a=i*3+k;T+=[[a,a+1,a+4],[a,a+4,a+3]]
    M.add(V.reshape(-1,3),nn.reshape(-1,3),U.reshape(-1,2),T,g)
def grow(h,p,d,L,n,field,hgt,k=.45,ear=True,pull=.6):
    """march a lock from p: field(q,s) = wanted direction, hgt(s) = least height over the skin"""
    ds=L/(n-1);P=[p];_,nn=h.sd(p[None],False);Ns=[nn[0]];d=nz(d)
    for i in range(1,n):
        s=i/(n-1);f=field(p,s);d=nz(d*(1-k)+nz(f)*k);q=p+d*ds
        for _ in range(3):
            sd,nn=h.sd(q[None],False);g=hgt(s)
            if sd[0]<g: q=q+nn[0]*(g-sd[0])
            elif pull and sd[0]>g*1.15: q=q-nn[0]*min(sd[0]-g*1.15,.02)*pull*np.clip((q[1]-CHIN[h.sex]+.02)/.06,0,1)
        d=nz(q-p);p=q;P.append(p);Ns.append(nz(nn[0]*.7+Ns[-1]*.3))
    P=np.array(P);P[1:-1]=.5*P[1:-1]+.25*(P[2:]+P[:-2]);return P,np.array(Ns)
def tail(M,h,c0,path,rad,nl,seed,g=2,nseg=12,w=.022,free=1.):
    """a bunch of locks round a centre line; path: points, rad(s): radius"""
    r=np.random.RandomState(seed);c=np.asarray(path);s=np.linspace(0,1,len(c));S=np.linspace(0,1,nseg);C=np.stack([np.interp(S,s,c[:,k]) for k in range(3)],1)
    for _ in range(2): C[1:-1]=.5*C[1:-1]+.25*(C[2:]+C[:-2])
    t=nz(np.gradient(C,axis=0));u=nz(np.cross(t,[1.,0,0.001]));u=np.where((u@u[0])[:,None]<0,-u,u);b=np.cross(t,u)
    for i in range(nl):
        inner=i%4==3;a=2*np.pi*i/nl+r.randn()*.12;tw=(r.rand()-.5)*.9;R=np.array([rad(x) for x in S])*(.45 if inner else 1)*(.92+.16*r.rand());ang=a+tw*S
        o=u*np.cos(ang)[:,None]+b*np.sin(ang)[:,None];P=C+o*R[:,None];cut=1-.16*r.rand()*free;m=max(6,int(round(nseg*cut)))
        lock(M,h,P[:m],o[:m],w*(1.1 if not inner else .9)*(1+.25*r.rand()),r.randint(VAR),bow=.18,g=g,prof=lambda x:np.interp(x,[0,.12,.4,.8,1],[.5,.85,1,.85,.4]))
def band(M,h,c,axis,r,g=2,wid=.010):
    """the tie: a dark ring of hair wound round"""
    F=frame(axis);n=14;a=np.arange(n+1)*2*np.pi/n;o=np.cos(a)[:,None]*F[0]+np.sin(a)[:,None]*F[1];V=[];N=[];U=[];T=[]
    for q,(z,k) in enumerate([(-wid/2,.86),(0,1.),(wid/2,.86)]): V.append(c+F[2]*z+o*r*k);N.append(nz(o+F[2]*z/wid));U.append(np.stack([np.full(n+1,.80+q*.05),.05+.1*np.linspace(0,1,n+1)],1))
    for q in range(2):
        for i in range(n): x=q*(n+1)+i;T+=[[x,x+1,x+n+2],[x,x+n+2,x+n+1]]
    M.add(np.concatenate(V),np.concatenate(N),np.concatenate(U),T,g)
from glbkit import frame
def tight(M,h,tie,n,seed,hgt,w=.024,skip=None,L=1.,side=None):
    """combed flat to a tie point"""
    r=np.random.RandomState(seed);pr=h.scalp(n,seed,.0)
    for p in pr:
        if side is not None and side*(p[0]-h.C[0])<.001: continue
        dst=np.linalg.norm(tie-p)
        if dst<.03: continue
        P=[];N=[];de=nz(p-h.C);dt=nz(tie-h.C);o=np.arccos(np.clip(de@dt,-1,1));m=max(5,int(o/.16)+3)
        for t in np.linspace(0,.97,m):
            d=nz((np.sin((1-t)*o)*de+np.sin(t*o)*dt)/np.sin(o));q=h.C+d*h.rad(d);_,nn=h.sd(q[None],False);nn=nz(nn[0]*.5+d*.5);P.append(q+nn*(.001+hgt*np.interp(t,[0,.25,1],[.3,1,1.25]))*(.75+.5*r.rand()*0+.25*np.sin(p[0]*200)));N.append(nn)
        lock(M,h,P,np.array(N),w*(.85+.4*r.rand()),r.randint(VAR),bow=.16,g=1,v0=.965,v1=.22,prof=lambda x:np.interp(x,[0,.2,.6,1],[.85,1,.9,.5]))
def build(style,h):
    M=Mesh();r=np.random.RandomState(sum(map(ord,style)));C=h.C;k=h.k;x0=XC[h.sex];crown=h.surf(180,.93);fem=h.sex=='f'
    down=np.array([0,-1.,0]);back=np.array([0,0,-1.]);side=lambda p:np.sign(p[0]-x0) or 1.
    if style=='buzz':
        cap(M,h,crown,.0022,NR=12,wave=.6)
    if style=='slick':
        cap(M,h,h.surf(180,.30),.004,NR=14)
        for p in h.scalp(210,1,.0):
            H=h.H(p);a=abs(h.az(p));top=np.clip((H-.45)/.4,0,1)
            f=lambda q,s:back*1.+down*np.interp(q[2],[-.09,-.02,.05],[1.6,.35,.05])*(1.3 if q[1]<EYE[h.sex] else 1)+np.array([-(q[0]-x0)*2.5 if q[2]<-.03 else 0,0,0])
            L=k*(.085+.05*top+.03*r.rand());hh=.004+.010*top*np.clip(a<70,0,1)+.004*r.rand()
            P,N=grow(h,p+h.sd(p[None],False)[1][0]*.002,back*.6+np.array([0,.9*top,.0]),L,8,f,lambda s:hh*np.interp(s,[0,.3,.7,1],[.5,1.15,1,.55]),ear=False)
            m_=max(4,int((P[:,1]>EYE[h.sex]-.088*k).sum()));P,N=P[:m_],N[:m_]
            lock(M,h,P,N,k*(.026+.008*r.rand()),r.randint(VAR),v0=.02)
    if style=='tousled':
        cap(M,h,crown,.006)
        for p in h.scalp(235,2,.01):
            H=h.H(p);a=h.az(p)
            if H<-.02 and abs(a)<142: continue
            n0=h.sd(p[None],False)[1][0];sw=nz(np.array([.55*np.sin(a*.07+p[2]*60)+(r.rand()-.5)*1.3,-.35,.35 if abs(a)<100 else -.4])+r.randn(3)*.35)
            hi=np.clip((H-.15)/.5,0,1);L=k*(.034+.030*hi+.016*r.rand());up=.35+.55*hi
            f=lambda q,s:sw*(.55+s)+n0*up*(1-s)+down*(.55 if hi<.4 else .2+.6*s)
            hh=.004+.008*r.rand();P,N=grow(h,p,n0*up+sw*.6,L,7,f,lambda s:hh*(.5+.8*s),ear=False,pull=.12)
            # a lock that ended on the cheek or the neck looked like a stray beard (2026-12-28): how far down it may hang, by the way it points
            tp=np.asarray(P)[-1];ta=abs((h.az(tp)+180)%360-180)
            if h.H(tp)<np.interp(ta,[0,55,75,105,140,180],[.42,.06,-.20,-.16,-.46,-.74]) or np.asarray(P)[:,1].min()<EYE[h.sex]-.095: continue
            lock(M,h,P,N,k*(.024+.010*r.rand()),r.randint(VAR),bow=.3,prof=lambda x:np.interp(x,[0,.25,.6,1],[.75,1,.75,.14]))
    if style in('bob','long'):
        lng=style=='long';pz=.35;cap(M,h,h.surf(180,.88),.006,NR=12)
        yend=CHIN[h.sex]+(.012 if fem else .02)
        px=x0+(-.012 if lng else .016)          # the parting
        rows=[(210 if lng else 190,.010),(0,0)]
        for p in np.concatenate([h.scalp(rows[0][0],3 if lng else 4,.0),[h.surf(a_,.665) for a_ in (-16,-8,2,10,18)]]+([[h.surf(a_,q_) for a_ in (171,177,183,189) for q_ in (.62,.30,.02,-.22)]] if lng else [])):
            H=h.H(p);a=h.az(p);n0=h.sd(p[None],False)[1][0];sg=1. if p[0]>px else -1.;front=np.clip((75-abs(a))/50,0,1);topq=np.clip((H-.5)/.4,0,1)
            out=np.array([sg,.0,0])
            if lng: f=lambda q,s:(out*(1.1*np.clip((q[1]-EYE[h.sex]-.02)/.08,0,1)*np.interp(q[2],[-.065,-.02],[0,1]))+down*np.interp(q[1],[EYE[h.sex],TOP[h.sex]],[1.5,.35])+back*(np.interp(q[2],[-.06,.06],[.0,1.25])*np.interp(q[1],[CHIN[h.sex]-.05,TOP[h.sex]-.03],[1.5,.55]))+(np.array([-np.sign(q[0]-x0)*np.clip((abs(q[0]-x0)-.055)*25,0,1.6),0,-3.*np.clip((q[2]+.075)*20,0,1)]) -(q[0]-x0)*np.array([5.,0,0])*(q[1]<EYE[h.sex]-.04) if q[1]<EYE[h.sex]-.02 else 0))
            else: f=lambda q,s:(out*(1.2*np.clip((q[1]-EYE[h.sex]-.02)/.08,0,1)*np.interp(q[2],[-.065,-.02],[0,1]))+down*np.interp(q[1],[EYE[h.sex],TOP[h.sex]],[1.6,.4])+back*(np.interp(q[2],[.0,.07],[0,.75])*np.clip((q[1]-EYE[h.sex]+.03)/.1,0,1)))
            if lng:
                ye=1.27*k/1.0*0+ (EYE[h.sex]-.36*k) +.05*r.rand()*k;L=(p[1]-ye)*1.0+.05*topq*k+.03*front*k;ns=13
                hh=.007+.007*r.rand();hf=lambda s:np.interp(s,[0,.25,.45,.6,1],[.004,hh,hh+.006,hh+.012,hh+.018])
            else:
                L=(p[1]-yend)*1.05+.045*topq*k+.025*front*k+.012*r.rand();ns=10;hh=.008+.009*r.rand();hf=lambda s:np.interp(s,[0,.3,.75,1],[.004,hh,hh+.010,hh+.002])
            bk=p[2]<-.05
            if L<.045*k: continue
            P,N=grow(h,p+n0*.002,out*(.15 if bk else .7)+n0*.35+np.array([0,.1,.1 if a<40 else 0]),L,ns,f,hf,k=.5)
            fr_=(P[:,2]>C[2]+.040*k)&(P[:,1]<EYE[h.sex]-.012);m_=int(fr_.argmax()) if fr_.any() else len(P)     # nothing hangs into the face
            if m_<4: continue
            P,N=P[:m_],N[:m_]
            lock(M,h,P,N,k*(.031+.010*r.rand()),r.randint(VAR),bow=.2,prof=(lambda x:np.interp(x,[0,.12,.5,.85,1],[.6,.95,1,.85,.5])) if lng else (lambda x:np.interp(x,[0,.15,.6,.9,1],[.6,.95,1.05,.95,.7])))
    def tailpath(tie,dirv,L,out=.05,sidev=0.):
        # leaves the head along dirv, then falls, held off the back
        P=[tie];d=nz(dirv);p=tie;n=16
        for i in range(n):
            s=i/n;d=nz(d+down*(.34+.25*s));p=p+d*L/n
            for _ in range(2):
                sd,nn=h.sd(p[None]);m=out*np.interp(s,[0,.25,1],[.35,.9,1]);
                if sd[0]<m: p=p+nn[0]*(m-sd[0])*.8
            P.append(p)
        P=np.array(P)
        for _ in range(2): P[1:-1]=.5*P[1:-1]+.25*(P[2:]+P[:-2])
        return P
    if style=='ponytail':
        t0=h.surf(180,.50);tie=t0+nz(t0-C)*.010;cap(M,h,t0,.006,NR=14);tight(M,h,t0,150,5,.008)
        ax=nz(np.array([0,.25,-1.]));c=tie+ax*.008;band(M,h,c,ax,.017*k);P=tailpath(c,ax,.30*k,.045)
        tail(M,h,c,P,lambda s:k*np.interp(s,[0,.08,.3,.7,1],[.013,.021,.030,.026,.010]),26,6,w=k*.026)
    if style=='topknot':
        t0=h.surf(180,.90);cap(M,h,t0,.006,NR=14);tight(M,h,t0,150,7,.008);ax=nz(t0-C+np.array([0,.03,0]));c=t0+ax*.012;band(M,h,c-ax*.004,ax,.017*k);F=frame(ax);c=c+ax*.011*k
        for i in range(26):        # wound locks
            a0=r.rand()*6.28;la=(r.rand()*2-1)*.95;tl=(r.rand()-.5)*.7;S=np.linspace(0,1,9);a=a0+S*2.4;z=np.clip(la+tl*(S-.5),-1,1.1);rr=k*.029*np.sqrt(np.maximum(.08,1-(.86*z)**2));o=np.cos(a)[:,None]*F[0]+np.sin(a)[:,None]*F[1];P=c+o*rr[:,None]+ax*(z*k*.021)[:,None];lock(M,h,P,nz(P-c),k*.019,r.randint(VAR),bow=.25,g=2,v1=.8,prof=lambda x:np.interp(x,[0,.2,.8,1],[.5,1,1,.5]))
        for i in range(12): a=i*.5236;o=np.cos(a)*F[0]+np.sin(a)*F[1];S=np.linspace(0,1.35,6)[:,None];P=c+(o*np.sin(S)+ax*np.cos(S))*k*.0235;lock(M,h,P,nz(P-c),k*.017,i,bow=.2,g=2,v1=.7)
    def braid(tie,path,rad,g=2):
        c=np.asarray(path);n=len(c);S=np.linspace(0,1,40);C_=np.stack([np.interp(S,np.linspace(0,1,n),c[:,q]) for q in range(3)],1);t=nz(np.gradient(C_,axis=0));u=nz(np.cross(t,back*1.+np.array([0,.01,0])));o=np.cross(t,u);o=np.where((o@np.array([0,0,-1.]))[:,None]<0,-o,o);L=np.linalg.norm(np.diff(c,axis=0),axis=1).sum();w0=L/(.062*k)
        for q in range(3):
            ph=2*np.pi*(S*w0+q/3);R=np.array([rad(s) for s in S]);P=C_+u*(np.sin(ph)*R)[:,None]+o*(np.sin(2*ph)*R*.42)[:,None]
            for sgn in(1,-1):      # front and back half of each strand
                lock(M,h,P+o*(sgn*R*.12)[:,None],o*sgn,k*.030,q*2+(sgn>0),bow=.34,g=g,v1=.86,prof=lambda x:np.array([rad(y) for y in x])/(.0145*k))
        return C_[-1],t[-1],o[-1]
    if style=='braid':
        t0=h.surf(180,-.20);cap(M,h,t0,.006,NR=15);tight(M,h,t0,165,8,.009);ax=nz(np.array([0,-.55,-1.]));c=t0+nz(t0-C)*.012
        P=tailpath(c,ax,.31*k,.036);e,t,o=braid(c,P,lambda s:k*np.interp(s,[0,.06,.3,.9,1],[.009,.0135,.0155,.011,.009]));band(M,h,e,t,.0095*k)
        tail(M,h,e,np.array([e+t*x for x in np.linspace(0,.05*k,6)]),lambda s:k*np.interp(s,[0,.4,1],[.006,.012,.006]),9,9,nseg=6,w=k*.015)
        for sg in ((-1,1) if fem else ()):
            p=h.surf(sg*30,.63);P,N=grow(h,p,np.array([sg*.9,.2,.4]),.12,10,lambda q,s:np.array([sg*.3*(1-s),-1.,.2*(.4-s)]),lambda s:.005+.006*s,ear=False);lock(M,h,P,N,.014,sg+2)
    if style=='pigtails':
        for sg in(-1,1):
            t0=h.surf(sg*118,.42);tight(M,h,t0,190,10,.008,side=sg);ax=nz(np.array([sg*1.,.25,-.45]));c=t0+ax*.012;band(M,h,c,ax,.014*k);P=tailpath(c,ax,.25*k,.040)
            tail(M,h,c,P,lambda s:k*np.interp(s,[0,.1,.35,.75,1],[.011,.019,.026,.022,.008]),18,11+sg,w=k*.024)
        cap(M,h,h.surf(180,.80),.005)
        for i in range(9):          # fringe
            a=np.linspace(-34,34,9)[i];p=h.surf(a,.74);P,N=grow(h,p,np.array([a*.012,.1,1.]),k*(.058+.008*r.rand()),7,lambda q,s:np.array([a*.012,-1.,.25*(1-s)]),lambda s:.004+.004*np.sin(s*3.14),ear=False);lock(M,h,P,N,k*.021,r.randint(VAR),prof=lambda x:np.interp(x,[0,.3,.7,1],[.8,1,.8,.3]))
    if style=='mohawk':
        a0=nz(h.surf(0,.67)-C);a1=nz(h.surf(180,-.40)-C);up=nz(h.surf(180,.98)-C)
        def ridge(q):
            # forehead -> crown -> nape along the middle
            a,b,t=(a0,up,q/.36) if q<.36 else (up,a1,(q-.36)/.64);o=np.arccos(np.clip(a@b,-1,1));d=nz((np.sin((1-t)*o)*a+np.sin(t*o)*b)/np.sin(o));return C+d*h.rad(d),d
        W=np.array([-1.,-.33,.33,1.])*.0165*k
        for q in np.linspace(0,1,24):
            for sx in W:
                p,d=ridge(q);p=p+np.array([sx,0,0]);sd,nn=h.sd(p[None],False);p=p-nn[0]*sd[0];fw=np.interp(q,[0,.12,1],[.55,1,1])
                n0=nz(d+np.array([-sx*9*.6,0,0]));L=k*np.interp(q,[0,.15,.45,.8,1],[.040,.060,.058,.040,.022])*(.88+.24*r.rand())*(.86 if abs(sx)>.01*k else 1);tn=nz(np.cross(np.array([1.,0,0]),d));tn=-tn if tn[2]>0 and q<.6 else tn;tn=tn if (q<.36 and tn[2]<0) or (q>=.36 and tn[1]<0) or q<.36 else -tn;lean=np.interp(q,[0,.3,1],[-.1,.45,.6])
                S=np.linspace(0,1,6)[:,None];P=p-n0*.003+(n0*S+tn*lean*S**1.6)*L;o=np.array([np.sign(sx),0,0])+r.randn(3)*.2
                lock(M,h,P,np.repeat(nz(o)[None],6,0),k*(.027+.008*r.rand()),r.randint(VAR),bow=.2,prof=lambda x:np.interp(x,[0,.3,.7,1],[1,1.05,.8,.3]))
        for sx in np.linspace(-1,1,4)*.0165*k:
            P=[];N=[]
            for q in np.linspace(-.03,1.03,18):
                p,d=ridge(q);p=p+np.array([sx,0,0]);sd,nn=h.sd(p[None],False);P.append(p-nn[0]*(sd[0]-.0025));N.append(nn[0])
            lock(M,h,np.array(P)[::-1],np.array(N)[::-1],.019*k,int(sx*900)%6,bow=.05,v0=.2,v1=.9,prof=lambda x:np.interp(x,[0,.05,.95,1],[.7,1,1,.8]))
    return M.get()
def brim(h,V):
    """TRUE where hair shows below every helmet's rim"""
    return V[:,1]<EYE[h.sex]+h.k*np.interp(V[:,2]-h.C[2],[-.10,-.02,.09],[-.075,-.045,.012])
def weights(h,V):
    A=h.g.j['meshes'][0]['primitives'][0]['attributes'];J=h.g.get(A['JOINTS_0']);W=h.g.get(A['WEIGHTS_0']).astype(float);js=h.g.j['skins'][0]['joints'];nm=[h.g.j['nodes'][q]['name'] for q in js];hd=nm.index('mixamorig:Head')
    D=np.zeros((len(h.v),len(js)));np.add.at(D,(np.repeat(np.arange(len(J)),4),J.ravel()),W.ravel());arm=[i for i,q in enumerate(nm) if 'Arm' in q or 'Hand' in q];D[:,arm]=0;D/=D.sum(1,keepdims=True)+1e-9
    keep=np.flatnonzero((D.sum(1)>.5)&(h.v[:,1]>1.05));d,i=cKDTree(h.v[keep]).query(V,k=24);w=1/(d+.02)**2;B=(D[keep][i]*w[...,None]).sum(1)/w.sum(1)[:,None]
    t=np.clip((CHIN[h.sex]+.03-V[:,1])/.13,0,1);t=(t*t*(3-2*t))[:,None];B=B*t;B[:,hd]+=1-t[:,0];o=np.argsort(-B,1)[:,:4];w=np.take_along_axis(B,o,1);w/=w.sum(1,keepdims=True)
    q=np.round(w*255).astype(int);q[:,0]+=255-q.sum(1);return o.astype(np.uint8),q.astype(np.uint8)
def save(h,V,N,U,T,path,mat,wts=None):
    g=Glb();b=h.g.j;g.j['nodes']=[{k:v for k,v in n.items()} for n in b['nodes']];g.j['scenes']=b['scenes'];g.j['scene']=b.get('scene',0);sk=dict(b['skins'][0]);g.j['skins']=[sk]
    used=np.unique(T);mp=np.full(len(V),-1);mp[used]=np.arange(len(used));V,N,U,T=V[used],N[used],U[used],mp[T];J,W=wts if wts else weights(h,V)
    if wts: J,W=J[used],W[used]
    sk['inverseBindMatrices']=g.add(h.g.get(h.g.j['skins'][0]['inverseBindMatrices']),'MAT4',None)
    at={'POSITION':g.add(V.astype(np.float32),'VEC3'),'NORMAL':g.add(N.astype(np.float32),'VEC3'),'TEXCOORD_0':g.add(U.astype(np.float32),'VEC2'),'JOINTS_0':g.add(J,'VEC4'),'WEIGHTS_0':g.add(W,'VEC4')};g.j['accessors'][at['WEIGHTS_0']]['normalized']=True
    g.j['materials']=[{'name':mat,'doubleSided':True,'pbrMetallicRoughness':{'metallicFactor':0,'roughnessFactor':.75}}]
    g.j['meshes']=[{'name':'Mesh_0','primitives':[{'attributes':at,'indices':g.add(T.astype(np.uint16).reshape(-1),'SCALAR',34963),'material':0}]}];g.save(path);return len(T),os.path.getsize(path)
def texture(sex,mean):
    """strands: six lock columns of 128 px (alpha at the sides and tips) and one 256 px sheet for the scalp"""
    S=1024;r=np.random.RandomState(5);k=np.zeros((S,S));al=np.ones((S,S));y=np.arange(S)/S
    def strands(w,seed):
        q=np.random.RandomState(seed);x=np.arange(w);a=np.zeros((S,w));off=6*np.sin(y*5+q.rand()*6)+3*np.sin(y*13+q.rand()*6)
        for sc,am in((.8,.55),(1.8,.7),(5,.65),(14,.5)):
            n1=cv2.GaussianBlur(q.randn(1,w*3).astype(np.float32),(0,0),sc)[0];n1/=n1.std();n2=cv2.GaussianBlur(q.randn(1,w*3).astype(np.float32),(0,0),sc)[0];n2/=n2.std();m=(.5+.5*np.sin(y*4+q.rand()*6))[:,None];xx=x[None]+w+off[:,None]*(1 if sc<10 else .6);i=np.clip(xx.astype(int),0,3*w-2);f=xx-i;a+=am*((n1[i]*(1-f)+n1[i+1]*f)*(1-m)+(n2[i]*(1-f)+n2[i+1]*f)*m)
        return a/1.3
    for c in range(6):
        a=strands(128,10+c);x=(np.arange(128)-63.5)/64;q=np.random.RandomState(40+c);j=lambda s:cv2.GaussianBlur(q.randn(1,128).astype(np.float32),(0,0),s)[0]
        tip=j(1.6);tip/=tip.std();tip2=j(6);tip2/=tip2.std();ln=.955-.075*np.clip(tip*.5+tip2*.6+.6,0,2.2)-.10*abs(x)**3
        A=np.clip((ln[None]-y[:,None])*60,0,1)
        ed=.93-.05*np.sin(y*23+c)-.04*np.sin(y*57+c*2)-.05*np.sin(y*9+c);A*=np.clip((ed[:,None]-abs(x)[None])*18,0,1)
        k[:,c*128:c*128+128]=a-.55*abs(x)[None]**2;al[:,c*128:c*128+128]=A
    a=strands(256,31);q=np.random.RandomState(77);e=cv2.GaussianBlur(q.randn(1,256).astype(np.float32),(0,0),1.3)[0];e/=e.std();e2=cv2.GaussianBlur(q.randn(1,256).astype(np.float32),(0,0),7)[0];e2/=e2.std();ln=.955-.022*np.clip(e+e2+1,0,3.5);k[:,768:]=a*.8;al[:,768:]=np.clip((ln[None]-y[:,None])*60,0,1)
    root=np.ones((S,S));root[:,:768]=np.interp(y,[0,.10,.30,.75,1],[.62,.80,1.05,1.0,1.10])[:,None]
    amp=.17 if sex=='f' else .40;L=np.exp(np.clip(k,-2.4,2.4)*amp-.04)*root;L/=L[al>.5].mean();im=np.asarray(mean)[None,None]*L[...,None]
    if sex=='m': im=im+np.array([7,5.5,4.5])*np.clip(L-1.15,0,1.5)[...,None]
    out=np.concatenate([np.clip(im,0,255),al[...,None]*255],2).astype(np.uint8);return out
def classic(sex,bald):
    """the hair the bodies had before, as a style of its own: same mesh, same paint, cut out with the old hair mask"""
    g=Glb(SRC+f'player_{sex}_hair.glb');v,n,u,T,_=pose(g)[0];tx=np.asarray(g.image(0));S=2048;mk=np.asarray(Image.open(MASKSRC+f'tremor_body_mask_{sex}_hair.png').convert('RGB'))[...,1]
    w=weld(v);c=comps(T,w);hh=trimask(sex,u,T);cen=v[T].mean(1);sel=(hh>.012)&(cen[:,1]>1.44)&(c==0 if sex=='m' else np.isin(c,[0,1]))
    if sex=='f': sel&=~((cen[:,2]>.075)&(cen[:,1]<1.60)&(abs(cen[:,0])<.045)&(hh<.5))
    H=T[sel];isl=comps(H,np.arange(len(v)));boxes=[]
    for k in np.unique(isl): q=u[np.unique(H[isl==k])]*S;lo=np.floor(q.min(0)).astype(int)-3;hi=np.ceil(q.max(0)).astype(int)+3;boxes.append((hi[1]-lo[1],hi[0]-lo[0],k,lo))
    boxes.sort(key=lambda b:-b[0]);A=1024;out=np.zeros((A,A,4),np.uint8);x=y=rowh=0;U=u.copy();al=(np.clip((mk.astype(np.float32)/255-.25)*2,0,1)*255).astype(np.uint8);NV=[];NN=[];NU=[];NT=[];cnt=0
    for bh,bw,k,lo in boxes:
        if x+bw>A: x=0;y+=rowh;rowh=0
        assert y+bh<=A,'atlas full';yy=np.arange(lo[1],lo[1]+bh)%S;xx=np.arange(lo[0],lo[0]+bw)%S;out[y:y+bh,x:x+bw,:3]=tx[np.ix_(yy,xx)];out[y:y+bh,x:x+bw,3]=al[np.ix_(yy,xx)]
        t=H[isl==k];iv=np.unique(t);mp={q:cnt+i for i,q in enumerate(iv)};NV.append(iv);NU.append((u[iv]*S-lo+[x,y])/A);NT.append(np.vectorize(mp.get)(t));cnt+=len(iv);x+=bw;rowh=max(rowh,bh)
    iv=np.concatenate(NV);V=v[iv].copy();N=n[iv];U=np.concatenate(NU);T2=np.concatenate(NT)
    # never closer to the new skin than this
    m=.0022 if sex=='f' else .0030;ears=(abs(V[:,0]-XC[sex])>.07)&(V[:,1]<EYE[sex]+.036)
    for _ in range(3): sd,nn=bald.sd(V,False);V+=nn*(np.clip(m-sd,0,.012)*(~ears))[:,None]
    V+=N*(.0008*ears)[:,None]
    A_=g.j['meshes'][0]['primitives'][0]['attributes'];J=g.get(A_['JOINTS_0'])[iv].astype(np.uint8);W=g.get(A_['WEIGHTS_0'])[iv].astype(float);W/=W.sum(1,keepdims=True);q=np.round(W*255).astype(int);am=q.argmax(1);q[np.arange(len(q)),am]+=255-q.sum(1)
    # spill colour under the transparent texels, so the edge doesn't pick up black
    inn=out[...,3]>128;out[...,:3]=spill(out[...,:3],inn,np.ones((A,A),bool));mean=out[inn][:,:3].mean(0);print(sex,'classic: tris',len(T2),'mean',mean.round(1),'atlas used to',y+rowh)
    return V,N,U,T2,(J,q.astype(np.uint8)),out,mean
HANGS=('bob','long','ponytail','braid','pigtails')
def shader(path):
    o=['// Hair styles (written by dev/tools/hair/hair.py): coloured like the body, see tremor_body.shader. .glowmod y = hair index + 1.',
       '// #HAIRONLY: the whole model is hair (no mask), and texels with alpha under 0.5 are holes, in the light pass too.','']
    for s in ['classic']+STY:
        for x in 'mf':
            for v in ['','_h'] if s in HANGS else ['']:
                t=f"textures/tremor_hair_{'classic_' if s=='classic' else ''}{x}";F='#FEMALE' if x=='f' else ''
                f='fte_basefactor 1 1 1 1\n\tfte_specularfactor 1 0.75 0 1\n\tfte_fullbrightfactor 0 0 0 1'
                o.append(f'models/hair_{s}_{x}{v}.glb/0/Hair\n{{\n\tcull disable\n\tdiffusemap {t}\n\tprogram tremor_body#ORM#VC#IOR=1.00#NOOCCLUDE#BODYTINT#HAIRONLY{F}\n\t{{\n\t\tmap $diffuse\n\t}}\n\t{f}\n\tbemode rtlight\n\t{{\n\t\tprogram tremor_body_rtlight#ORM#BODYTINT#HAIRONLY{F}\n\t\t{{\n\t\t\tmap $diffuse\n\t\t\tblendfunc add\n\t\t}}\n\t\t'+f.replace('\n\t','\n\t\t')+'\n\t}\n}\n')
    open(path,'w',newline='\n').write('\n'.join(o))
def main():
    d,om,ot=sys.argv[1:4];st=sys.argv[4].split(',') if len(sys.argv)>4 else STY
    for sex in 'mf':
        h=Head(sex,d);V,N,U,T,w,tx,mean=classic(sex,h);print(sex,'classic',save(h,V,N,U,T,f'{om}/hair_classic_{sex}.glb','Hair',w));Image.fromarray(tx).save(f'{ot}/tremor_hair_classic_{sex}.png')
        Image.fromarray(texture(sex,mean)).save(f'{ot}/tremor_hair_{sex}.png')
        for s in st:
            V,N,U,T,G=build(s,h);a=save(h,V,N,U,T,f'{om}/hair_{s}_{sex}.glb','Hair');lo=brim(h,V)[T].all(1);n_=((G>0)&lo).sum()
            if s in HANGS:
                # the scalp layer (thin, fits under every helmet) and what hangs out below the rim
                capm=Mesh();cap(capm,h,h.surf(180,.88),.003,NR=9);cv,cn,cu,ct,_=capm.get();q=(G>0)&lo;print('  under helmet',save(h,np.concatenate([V,cv]),np.concatenate([N,cn]),np.concatenate([U,cu]),np.concatenate([T[q],ct+len(V)]),f'{om}/hair_{s}_{sex}_h.glb','Hair'))
            print(sex,s,a)
if __name__=='__main__': main();shader(os.path.join(DATA,'scripts','tremor_hair.shader'))
