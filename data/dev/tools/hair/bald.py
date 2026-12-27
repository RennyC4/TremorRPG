#!/usr/bin/env python3
"""Bald bodies: takes the hair off player_m / player_f (originals with hair: dev/models/player_*_hair.glb).
Male: the hair is only painted, so its texels are repainted as skin. Female: the modelled hair is cut off and a scalp fitted to
the skin that is left is added, with its own patch in a free part of the texture. Nodes, skin and animations are untouched.
Also writes the body masks (hair -> skin), so hair colours no longer tint the body.
Usage: bald.py <out dir> [mf]"""
import sys,os
import numpy as np
from PIL import Image
HERE=os.path.dirname(os.path.abspath(__file__));DATA=os.path.normpath(os.path.join(HERE,'..','..','..'))
sys.path.insert(0,os.path.join(HERE,'..','monsters'))
from glbkit import Glb,pose,ico,noise
import scipy.sparse as sp, scipy.sparse.linalg as sl, cv2, io
from scipy.spatial import cKDTree
SRC=os.path.join(DATA,'dev','models','')      # the bodies with their old hair, and the masks that go with them
MASKSRC=SRC
C0={'m':np.array([0,1.635,-.005]),'f':np.array([.0045,1.575,.015])}
XM=.0045   # her head sits this far off the middle and is turned by 3 degrees: her own mirror plane, fitted to the bare skin
def MIR(V,o=1):
    m=V*[-1,1,1];return np.stack([m[...,0]+o*.0088275+.107129*(m[...,2])+.0058033*(m[...,1]-1.57*o),m[...,1]-.0058033*m[...,0],m[...,2]-.107129*m[...,0]],-1)
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
def weld(v):
    k=np.round(v*20000).astype(np.int64);_,i=np.unique(k,axis=0,return_inverse=True);return i.ravel()
def comps(T,w):
    t=w[T];n=w.max()+1
    r=np.concatenate([t[:,0],t[:,1]]);c=np.concatenate([t[:,1],t[:,2]])
    return connected_components(coo_matrix((np.ones(len(r)),(r,c)),shape=(n,n)),directed=False)[1][t[:,0]]
def trimask(s,u,T,ch=1):
    m=np.asarray(Image.open(f'{MASKSRC}tremor_body_mask_{s}_hair.png').convert('RGB'))[...,ch].astype(float)/255
    B=np.array([[a,b,6-a-b] for a in range(1,5) for b in range(1,6-a) if 6-a-b>0])/6.
    uv=np.einsum('kb,tbc->tkc',B,u[T]); H,W=m.shape
    return m[(uv[...,1]%1*H).astype(int)%H,(uv[...,0]%1*W).astype(int)%W].mean(1)
def bary(uv,T,size):
    """texel -> (triangle, barycentric) map, triangles grown a little so filtering never reads outside"""
    tri=np.full((size,size),-1,np.int32); 
    for k,t in enumerate(T):
        p=uv[t]*size
        cv2.fillConvexPoly(tri,np.round(p*16).astype(np.int32),k,lineType=4,shift=4)
    return tri
def bcoords(uv,T,tri,size):
    yy,xx=np.nonzero(tri>=0);k=tri[yy,xx];p=uv[T[k]]*size;q=np.stack([xx+.5,yy+.5],1)
    a,b,c=p[:,0],p[:,1],p[:,2];d=(b[:,0]-a[:,0])*(c[:,1]-a[:,1])-(c[:,0]-a[:,0])*(b[:,1]-a[:,1]);d=np.where(abs(d)<1e-9,1e-9,d)
    b1=((q[:,0]-a[:,0])*(c[:,1]-a[:,1])-(c[:,0]-a[:,0])*(q[:,1]-a[:,1]))/d;b2=((b[:,0]-a[:,0])*(q[:,1]-a[:,1])-(q[:,0]-a[:,0])*(b[:,1]-a[:,1]))/d
    B=np.clip(np.stack([1-b1-b2,b1,b2],1),0,1);return yy,xx,k,B/B.sum(1,keepdims=True)
def samp(tx,u):
    H,W=tx.shape[:2];return cv2.remap(tx.astype(np.float32),((u[:,0]%1)*W-.5).astype(np.float32)[None],((u[:,1]%1)*H-.5).astype(np.float32)[None],cv2.INTER_LINEAR,borderMode=cv2.BORDER_REPLICATE)[0]
def skinfield(P,tx,mk,yy,xx,X):
    """smooth skin colour at any 3D point of the head, from the pure skin texels near it (X: 3D pos of texels yy,xx)"""
    good=(mk[yy,xx,0]>.98)&(cv2.dilate(mk[...,1].astype(np.float32),np.ones((13,13)))[yy,xx]<.02)&(X[:,1]>P['ylo'])&(~P['bad'](X))
    i=np.flatnonzero(good);c=cv2.GaussianBlur(tx,(0,0),4)[yy[i],xx[i]].astype(float);l=c.sum(1);ok=(l>np.percentile(l,P.get('lo',25)))&(c[:,0]-c[:,2]<np.percentile(c[:,0]-c[:,2],90));i=i[ok];c=c[ok]
    q=np.random.RandomState(1).permutation(len(i))[:2500];Xr=X[i[q]];c=c[q];mean=c.mean(0)
    def f(Q):
        o=np.empty((len(Q),3))
        for s_ in range(0,len(Q),4000):
            d2=((Q[s_:s_+4000,None]-Xr[None])**2).sum(-1);w=1/(d2+.012**2)**1.6;o[s_:s_+4000]=((c[None]*w[...,None]).sum(1)+mean*3e4)/(w.sum(1)[:,None]+3e4)
        return o
    return f
def male():
    g=Glb(SRC+'player_m_hair.glb');v,n,u,T,m=pose(g)[0];tx=np.asarray(g.image(0)).copy();S=tx.shape[0]
    mk=np.asarray(Image.open(MASKSRC+'tremor_body_mask_m_hair.png').convert('RGB')).astype(np.float32)/255
    tri=bary(u,T,S);yy,xx,k,B=bcoords(u,T,tri,S);X=np.einsum('nk,nkc->nc',B,v[T[k]])
    # the neck collar has a few skin texels tinted by the cloth, brows / eyes / lips are no reference for a scalp either
    P={'ylo':1.53,'lo':30,'bad':lambda X:((X[:,2]>.05)&(X[:,1]<1.672))|(abs(X[:,0])>.074)}
    f=skinfield(P,tx,mk,yy,xx,X)
    hair=cv2.GaussianBlur(cv2.dilate((mk[...,1]>.03).astype(np.float32),np.ones((9,9))),(0,0),3)
    a=hair[yy,xx];i=np.flatnonzero((a>.004)&(X[:,1]>1.5));out=tx.astype(np.float32)
    # evaluated on the welded vertices, then spread over the texels
    vc=f(v[np.unique(T[k[i]])]);full=np.zeros((len(v),3));full[np.unique(T[k[i]])]=vc
    w=weld(v);acc=np.zeros((w.max()+1,3));cnt=np.zeros(w.max()+1);used=np.unique(T[k[i]]);np.add.at(acc,w[used],full[used]);np.add.at(cnt,w[used],1);full[used]=(acc/np.maximum(cnt,1)[:,None])[w[used]]
    col=np.einsum('nk,nkc->nc',B[i],full[T[k[i]]])
    r=np.random.RandomState(4);det=cv2.GaussianBlur(r.randn(S,S).astype(np.float32),(0,0),1.1);det/=det.std();lo=cv2.GaussianBlur(r.randn(S,S).astype(np.float32),(0,0),9);lo/=lo.std()
    # a trace of shaved roots where hair grows
    col=col*(1+.012*det[yy[i],xx[i]]+.014*lo[yy[i],xx[i]])[:,None]
    aa=a[i][:,None];out[yy[i],xx[i]]=out[yy[i],xx[i]]*(1-aa)+col*aa
    nm=mk.copy();sel=(nm[...,1]>.004);nm[...,0]=np.maximum(nm[...,0],np.where(cv2.dilate(sel.astype(np.uint8),np.ones((9,9)))>0,np.minimum(1,hair*2+nm[...,0]),0));nm[...,1]=0
    # bleed outside the islands
    out=spill(out,tri>=0,cv2.dilate(sel.astype(np.uint8),np.ones((25,25)))>0)
    return g,np.clip(out,0,255).astype(np.uint8),(np.clip(nm,0,1)*255+.5).astype(np.uint8)
def spill(im,ins,zone):
    """repaint texels outside the uv islands, near the changed ones, with the nearest inside colour"""
    from scipy.ndimage import distance_transform_edt
    o=(~ins)&zone
    j=distance_transform_edt(~ins,return_distances=False,return_indices=True);im=im.copy();im[o]=im[j[0][o],j[1][o]];return im

# ---- female scalp
def edge_y(az):
    """height of the scalp patch's lower edge by azimuth (0 = front, 180 = back), just inside skin that was never under hair"""
    a=abs((az+180)%360-180);return np.interp(a,[0,22,33,38,45,50,62,80,100,118,135,155,180],[1.629,1.625,1.612,1.604,1.592,1.580,1.561,1.546,1.531,1.518,1.499,1.488,1.485])
def female():
    g=Glb(SRC+'player_f_hair.glb');gm=Glb(SRC+'player_m_hair.glb')
    j=g.j;pr=j['meshes'][0]['primitives'][0];A=pr['attributes'];v,n,u,T,m=pose(g)[0];tx=np.asarray(g.image(0)).copy();S=2048
    mk=np.asarray(Image.open(MASKSRC+'tremor_body_mask_f_hair.png').convert('RGB')).astype(np.float32)/255
    w=weld(v);c=comps(T,w);h=trimask('f',u,T);C=C0['f'];cen=v[T].mean(1);eye=np.isin(c,[2,3,4,5])
    clean=(h<.01)&~eye&(c==0)&(cen[:,1]>1.45)
    # the hair's underside folds back into the neck: skin coloured, but no skin
    ax=(cen-[.005,0,.0])*[1,0,1];ax/=np.linalg.norm(ax,axis=1,keepdims=True);fold=((n[T].mean(1)*ax).sum(1)<.15)&(cen[:,2]<.0)&(cen[:,1]>1.484)&(cen[:,1]<1.57)&(abs(cen[:,0]-.005)<.058)
    clean&=~fold;q=cen-C;q/=np.linalg.norm(q,axis=1,keepdims=True);clean&=~(((n[T].mean(1)*q).sum(1)<.35)&(cen[:,1]>1.6))
    # --- shape: a male skull of her size, bent to go through her own skin
    vm=pose(gm)[0];Vm,Tm=vm[0],vm[3];cm=C0['m']
    D,F=ico(5)
    def ray(V,Tr,C,D,far=True):
        p=V[Tr]-C;e1=p[:,1]-p[:,0];e2=p[:,2]-p[:,0];R=np.zeros(len(D))
        for s in range(0,len(D),256):
            d=D[s:s+256];q=np.cross(d[:,None],e2[None]);dt=(q*e1[None]).sum(-1);iv=1/np.where(abs(dt)<1e-12,1e-12,dt);tv=-p[:,0];uu=(tv[None]*q).sum(-1)*iv
            qq=np.cross(tv,e1);vv=(d[:,None]*qq[None]).sum(-1)*iv;t=(e2*qq).sum(-1)[None]*iv
            ok=(uu>=-1e-6)&(vv>=-1e-6)&(uu+vv<=1+1e-6)&(t>0);R[s:s+256]=np.where(ok,t,0).max(1)
        return R
    hm=trimask('m',vm[2],Tm);Tmh=Tm[(Vm[Tm].mean(1)[:,1]>1.45)]
    q=Vm[Tmh].mean(1);earm=(abs(q[:,0])>.073)&(q[:,1]>1.565)&(q[:,1]<1.668)&(q[:,2]<.04)&(q[:,2]>-.05);Tmh=Tmh[~earm]
    # by hand from both heads' profiles: temples, forehead, crown under the hair, back of the head under the hair
    def xf(V): return np.stack([V[:,0]*.90+XM,1.578+(V[:,1]-1.632)*.965,V[:,2]*.87+.016],1)
    rm=ray(xf(Vm),Tmh,C,D)
    N=len(D);e=np.concatenate([F[:,[0,1]],F[:,[1,2]],F[:,[2,0]]]);Ad=sp.coo_matrix((np.ones(len(e)*2),(np.r_[e[:,0],e[:,1]],np.r_[e[:,1],e[:,0]])),shape=(N,N)).tocsr();Ad.data[:]=1
    L=sp.diags(np.asarray(Ad.sum(1)).ravel())-Ad
    # where his ears stick out: bridged smoothly
    qd=xf(Vm)[Tmh]-C;hole=np.zeros(N,bool);qe=xf(Vm[Tm[(abs(Vm[Tm].mean(1)[:,0])>.073)&(abs(Vm[Tm].mean(1)[:,1]-1.617)<.052)&(Vm[Tm].mean(1)[:,2]<.04)&(Vm[Tm].mean(1)[:,2]>-.05)]].reshape(-1,3))-C;qe/=np.linalg.norm(qe,axis=1,keepdims=True)
    hole=(cKDTree(qe).query(D)[0]<.09)|(rm<=0);lr=np.where(hole,0,np.log(np.maximum(rm,1e-3)));Wm=sp.diags((~hole)*1e3)
    rm=np.exp(sl.spsolve((Wm+L@L+1e-5*sp.eye(N)).tocsc(),Wm@lr))
    # data from her skin: rays that hit clean skin, not the ears, mirrored so the side the big lock covered gets the other side's
    ear=(abs(cen[:,0]-XM)>.062)&(cen[:,1]>1.53)&(cen[:,1]<1.635)&(cen[:,2]<.036)&(cen[:,2]>-.045)
    cl=clean&~ear;Vc=v[T[cl]].reshape(-1,3);Tc=np.arange(len(Vc)).reshape(-1,3)
    Vc2=None
    r1=ray(Vc,Tc,C,D);r2=ray(MIR(Vc),Tc[:,::-1],C,D);P1=C+D*r1[:,None];P2=C+D*r2[:,None];lf=((D[:,0]-.1*D[:,2])>.12)&(D[:,2]>.15)&(r2>0)&(P2[:,1]>1.55);rd=np.where((r1>0)&~lf,r1,r2)
    az=np.degrees(np.arctan2(D[:,0],D[:,2]));P=C+D*rd[:,None]
    has=(rd>0)&(P[:,1]>edge_y(az)-.05)
    # hair roots right at the front still bulge, only trust the forehead up to 1.655
    prior=np.log(np.maximum(rm,1e-3));has&=(abs(P[:,0]-XM)<.069)&~((abs(P[:,0]-XM)>.056)&(P[:,2]<.03)&(P[:,2]>-.04)&(P[:,1]>1.548));has&=abs(np.log(np.maximum(rd,1e-3))-prior)<np.where((P[:,2]<.0)&(P[:,1]<1.56),.6,.13);scale=0;prior=prior+scale;y=np.where(has,np.log(np.maximum(rd,1e-3))-prior,0)
    W=sp.diags(has*4.0);x=sl.spsolve((W+2*(L@L)+.02*L+1e-4*sp.eye(N)).tocsc(),W@y);R=np.exp(prior+x)
    # soften the male skull's own small shapes on top
    Rr=R.copy()
    for _ in range(12): Rr=np.where(has,R,.5*Rr+.5*(Ad@Rr)/np.asarray(Ad.sum(1)).ravel())
    tD=cKDTree(D)
    def rad(d):
        ds,i=tD.query(d,k=6);w_=np.exp(-(ds/.02)**2)+1e-12;return (Rr[i]*w_).sum(1)/w_.sum(1)
    print('scale',np.exp(scale),'fit mm',1000*np.abs(R-rd)[has].mean())
    # --- patch mesh: azimuth x rings from the lower edge to the crown
    NA,NR=72,20;az=np.arange(NA)*360/NA;V=[];Q=[]
    pole=np.array([0,1,-.25]);pole/=np.linalg.norm(pole)
    a=np.radians(az);ey=edge_y(az);bd=np.stack([np.sin(a),np.zeros(NA),np.cos(a)],1)
    # elevation where the surface has the edge height
    el=np.zeros(NA)
    for q in range(NA):     # from the crown down to the first crossing
        es=np.radians(np.linspace(80,-75,400));d=np.stack([np.sin(a[q])*np.cos(es),np.sin(es),np.cos(a[q])*np.cos(es)],1);yy_=C[1]+d[:,1]*rad(d);k=np.flatnonzero(yy_<ey[q]);el[q]=es[k[0]] if len(k) else es[np.argmin(yy_)]
    ed=np.stack([np.sin(a)*np.cos(el),np.sin(el),np.cos(a)*np.cos(el)],1)
    t=np.linspace(0,1,NR+1)[:-1]
    def slerp(p,q,t):
        o=np.arccos(np.clip(p@q,-1,1))[:,None];return (np.sin((1-t)*o)*p+np.sin(t*o)*q)/np.sin(o)
    d=np.concatenate([slerp(ed,pole,s) for s in t]+[pole[None]]);V=C+d*rad(d)[:,None]
    # below the ears and at the back the patch runs down onto the neck: her neck's own radius at the edge, blended up into the skull
    A0=np.array([.005,0,0.]);cv=v[T[clean&~ear]];ca=np.abs((np.degrees(np.arctan2(V[:,0]-C[0],V[:,2]-C[2]))+180)%360-180)
    hd_=V-A0;ha=np.arctan2(hd_[:,0],hd_[:,2]);hr=np.hypot(hd_[:,0],hd_[:,2]);ey_=edge_y(np.degrees(np.arctan2(V[:,0]-C[0],V[:,2]-C[2])))
    dirs=np.stack([np.sin(ha),0*ha,np.cos(ha)],1);nr_=np.zeros(len(V));pv=cv.reshape(-1,3);pt=np.arange(len(pv)).reshape(-1,3)
    todo=np.flatnonzero((ca>84)&(V[:,1]<1.575))
    for q in todo:
        o=np.array([A0[0],ey_[q]-.004,A0[2]])
        for dy in (0,-.005,-.010,-.016):
            nr_[q]=ray(pv,pt,o+[0,dy,0],dirs[q:q+1])[0]
            if nr_[q]>0: break
    top_=ey_+.062;s_=np.clip((top_-V[:,1])/(top_-ey_-.006),0,1);s_=s_*s_*(3-2*s_)*np.clip((ca-84)/16,0,1)*(nr_>0)
    nr2=np.where(nr_>0,hr*(1-s_)+nr_*s_,hr);V=A0*[1,0,1]+dirs*nr2[:,None]+V*[0,1,0]
    # a little smoothing along and up the neck
    Vg=V[:-1].reshape(NR,NA,3)
    for _ in range(10):
        Vs=Vg.copy();Vs[1:-1]=.5*Vg[1:-1]+.125*(np.roll(Vg[1:-1],1,1)+np.roll(Vg[1:-1],-1,1)+Vg[2:]+Vg[:-2]);m_=((ca[:-1].reshape(NR,NA)>62)&(Vg[...,1]<1.606))[...,None];Vg=np.where(m_,Vs,Vg)
    V[:-1]=Vg.reshape(-1,3)
    TT=[]
    for i in range(NR-1):
        for k in range(NA): p,q=i*NA+k,i*NA+(k+1)%NA;TT+=[[p,q,q+NA],[p,q+NA,p+NA]]
    for k in range(NA): TT.append([(NR-1)*NA+k,(NR-1)*NA+(k+1)%NA,NR*NA])
    TT=np.array(TT);nf=np.cross(V[TT[:,1]]-V[TT[:,0]],V[TT[:,2]]-V[TT[:,0]])
    if (nf*(V[TT[:,0]]-C)).sum()<0: TT=TT[:,::-1];nf=-nf
    vn=np.zeros_like(V);[np.add.at(vn,TT[:,q],nf) for q in range(3)];vn/=np.linalg.norm(vn,axis=1,keepdims=True)
    ring=np.r_[np.repeat(np.arange(NR),NA),NR]
    # the first rings take the normals of the skin they lie on; the very edge sinks a hair under it
    tc=cKDTree(v[np.unique(T[cl])]);ci=np.unique(T[cl]);dd,jj=tc.query(V,k=4);ww=1/(dd+.002)**2;sn=(n[ci[jj]]*ww[...,None]).sum(1);sn/=np.linalg.norm(sn,axis=1,keepdims=True)
    caz=np.abs((np.degrees(np.arctan2(V[:,0]-C[0],V[:,2]-C[2]))+180)%360-180);bl=(np.clip(1-ring/3,0,1)*(dd[:,0]<.012)*(1-.85*np.clip((caz-56)/8,0,1)*np.clip((112-caz)/8,0,1)))[:,None];vn=vn*(1-bl)+sn*bl;vn/=np.linalg.norm(vn,axis=1,keepdims=True)
    V=V+vn*np.where(ring==0,-.0004,np.where(ring==1,.0004,.0005))[:,None]
    # a hollow behind the ears, or the scalp would fill them
    e2=np.where(V[:,0]>XM,((V[:,2]-.004)/.0165)**2+((V[:,1]-1.569)/.028)**2,((V[:,2]-.0065)/.0145)**2+((V[:,1]-1.570)/.026)**2);V=V-vn*(.0075*np.clip((1.1-e2)/.7,0,1)*(abs(V[:,0]-XM)>.05))[:,None]
    # --- cut the hair
    def inside(P,mar):
        q=P-C;azp=np.degrees(np.arctan2(q[:,0],q[:,2]));return P[:,1]>edge_y(azp)+mar
    vkeep=(h<=.35)|eye
    q=cen-C;rr=np.linalg.norm(q,axis=1);dep=rr-rad(q/rr[:,None])     # height over the scalp
    head=cen[:,1]>1.44;azc=abs(np.degrees(np.arctan2(q[:,0],q[:,2])))
    vv=v[T];lft=(cen[:,0]>XM)[:,None];el_=np.where(lft,((vv[...,2]-.003)/.0195)**2+((vv[...,1]-1.571)/.032)**2,((vv[...,2]-.0065)/.0165)**2+((vv[...,1]-1.572)/.029)**2)
    ears=ear&(el_<1.35).all(1)&(dep>-.008)&~((h>.9)&((n[T].mean(1)*q/rr[:,None]).sum(1)>.8)&(dep<.012))&(dep<.05)
    drop=head&~eye&~ears&(((h>.35)&(cen[:,1]>1.44))|inside(v[T].reshape(-1,3),.001).reshape(-1,3).all(1)|((h>.02)&(cen[:,1]<1.66)&inside(cen,-.006))|(inside(cen,-.016)&(abs(dep)>.005)&(azc>52)&(azc<100)&(cen[:,1]>1.56)))
    drop|=head&~eye&~ears&(abs(cen[:,0]-XM)>.045)&(cen[:,2]<.022)&(cen[:,2]>-.03)&(cen[:,1]>1.522)&(cen[:,1]<1.56)&(dep>.0012)&inside(cen,-.012)
    fn=np.cross(v[T[:,1]]-v[T[:,0]],v[T[:,2]]-v[T[:,0]]);fn/=np.linalg.norm(fn,axis=1,keepdims=True)+1e-12;sg=np.sign((fn*n[T].mean(1)).sum(1).sum())
    drop|=head&~eye&~ears&inside(cen,-.014)&(((sg*fn*q/rr[:,None]).sum(1)<.1)|((n[T].mean(1)*q/rr[:,None]).sum(1)<.25))&(cen[:,1]>1.53)          # undersides of the locks
    drop|=fold&~ears;drop|=head&~eye&~ears&(azc>100)&((h>.002)&inside(cen,-.012)|inside(cen,.007))
    # the temple the big lock lay on has no skin at all: the other temple, mirrored
    side=lambda p:(p-MIR(p))[:,0]/2
    zone=lambda p:(side(p)>.022)&(p[:,1]>np.where(side(p)>.05,1.535,1.552))&(p[:,2]>.024)
    kl=~drop&~zone(cen)|eye;mc_=MIR(cen);kr=~drop&~eye&(c==0)&zone(mc_);lt=T[kl];rt=T[kr]
    lv=np.unique(lt[cen[kl][:,1]>1.45]);rv=np.unique(rt);mv=MIR(v[rv]);mn=MIR(n[rv],0);ds,ji=cKDTree(v[lv]).query(mv)
    sn_=ds<.0022;mv[sn_]=v[lv[ji[sn_]]];mn[sn_]=n[lv[ji[sn_]]];print('mirrored temple: tris',len(rt),'verts',len(rv),'snapped',sn_.sum())
    N0=len(v);re=np.full(N0,-1);re[rv]=N0+np.arange(len(rv));v=np.concatenate([v,mv]);n=np.concatenate([n,mn/np.linalg.norm(mn,axis=1,keepdims=True)]);u=np.concatenate([u,u[rv]]);u_src=rv
    T=np.concatenate([T,re[rt][:,::-1]]);drop=np.r_[~kl,np.zeros(len(rt),bool)];w=weld(v);eye=np.r_[eye,np.zeros(len(rt),bool)];ears=np.r_[ears,np.zeros(len(rt),bool)]
    K=T[~drop];k2=comps(K,w);cn=np.bincount(k2);kc=eye[~drop]
    K=K[(cn[k2]>300)|(np.flatnonzero(~drop)>=len(kl))|kc|ears[~drop]]
    # blue specks: the lock's tip under the chin
    # ears: their cut rim is drawn onto the scalp, so nothing is left open
    kw=w[K];ed=np.sort(np.concatenate([kw[:,[0,1]],kw[:,[1,2]],kw[:,[2,0]]]),1);uq,cn_=np.unique(ed,axis=0,return_counts=True);bw=np.unique(uq[cn_==1])
    ew=np.unique(w[K[ears[~drop][np.isin(np.arange((~drop).sum()),np.arange((~drop).sum()))]]]) if len(K)==(~drop).sum() else np.unique(w[T[ears&~drop]])
    vi=np.flatnonzero(np.isin(w,np.intersect1d(bw,ew)));q=v[vi]-C;ra=np.linalg.norm(q,axis=1);up=v[vi][:,1]>edge_y(np.degrees(np.arctan2(q[:,0],q[:,2])))-.004;vi=vi[up];q=q[up]/ra[up][:,None]
    dv=ra[up]-rad(q);near=dv<.008;v=v.copy();v[vi[near]]=C+q[near]*(rad(q[near])-.0015)[:,None];print('ear rim verts',near.sum(),'of',len(near))
    # skin next to the patch's edge is shaded like the patch
    q=v-C;ii_=np.flatnonzero(inside(v,-.009)&(np.linalg.norm(q,axis=1)-rad(q/np.linalg.norm(q,axis=1)[:,None])<.004)&(v[:,1]>1.46)&~np.isin(w,ew));dz,jz=cKDTree(V).query(v[ii_]);gd=dz<.008;n=n.copy();n[ii_[gd]]=vn[jz[gd]]
    # --- texture: skin field, scalp patch in free space
    T0=T[:len(kl)]
    tri=bary(u,T0,S);yy,xx,kk,B=bcoords(u,T0,tri,S);X=np.einsum('nk,nkc->nc',B,v[T0[kk]])
    hd=(X[:,1]>1.45)&~eye[kk]
    Pm={'ylo':1.49,'lo':25,'bad':lambda X:((X[:,2]>.045)&(X[:,1]<1.612))|(abs(X[:,0])>.066)|(X[:,0]>.03)}
    nr=(X[:,1]>1.45)&~eye[kk]&(abs(X[:,0])<.12)&(X[:,2]>-.12)
    f=skinfield(Pm,tx,mk,yy[nr],xx[nr],X[nr])
    out=tx.astype(np.float32);triK=bary(u,K,S);kept=triK>=0
    hz=cv2.GaussianBlur(cv2.dilate((mk[...,1]>.03).astype(np.float32),np.ones((7,7))),(0,0),2)
    et=ears[:len(kl)][kk];hz_=np.where(et,np.clip((mk[yy,xx,1]-.25)*3,0,1),hz[yy,xx])
    i=np.flatnonzero((hz_>.004)&hd&kept[yy,xx]&(inside(X,-.012)|(abs(X[:,0])>.06)));al=hz_[i][:,None];out[yy[i],xx[i]]=out[yy[i],xx[i]]*(1-al)+f(X[i])*al
    # the cheek under the big lock has its shadow painted on: take the other cheek's colour there
    sm=lambda x,a,b:(lambda t:t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1))
    al=sm(X[:,0],.028,.042)*sm(X[:,1],1.455,1.475)*1*sm(X[:,2],-.02,-.005)*nr
    src=np.flatnonzero(nr&(X[:,0]<-.02)&(mk[yy,xx,1]<.02)&(mk[yy,xx,0]>.9));kt=cKDTree(MIR(X[src]));i=np.flatnonzero((al>.004)&kept[yy,xx]&~((abs(X[:,0])>.066)));dq,jq=kt.query(X[i],k=4)
    wq=1/(dq+.0004)**2;mc=(out[yy[src][jq],xx[src][jq]]*wq[...,None]).sum(1)/wq.sum(1)[:,None];al=(al[i]*np.clip((.012-dq[:,0])/.006,0,1))[:,None];out[yy[i],xx[i]]=out[yy[i],xx[i]]*(1-al)+mc*.87*al
    # both sides of the patch's edge get the same plain skin, fading into the painted face over 14 mm
    q=X-C;azp=np.degrees(np.arctan2(q[:,0],q[:,2]));al=sm(X[:,1]-edge_y(azp),-.014,-.002)*nr*kept[yy,xx]*(mk[yy,xx,2]<.01)*(~et);i=np.flatnonzero(al>.004);al=al[i][:,None];out[yy[i],xx[i]]=out[yy[i],xx[i]]*(1-al)+f(X[i])*al
    PS=400
    ii=cv2.integral((cv2.dilate(kept.astype(np.uint8),np.ones((9,9)))).astype(np.uint8));best=ii[PS:,PS:]-ii[:-PS,PS:]-ii[PS:,:-PS]+ii[:-PS,:-PS]
    fy,fx=np.argwhere(best==0)[0];print('free at',fx,fy)
    rr_=np.where(ring==NR,0,(1-ring/NR));aa=np.radians(np.r_[np.tile(az,NR),0]);pu=np.stack([fx+PS/2+np.sin(aa)*rr_*(PS/2-8),fy+PS/2+np.cos(aa)*rr_*(PS/2-8)],1)/S
    tp=bary(pu,TT,S);y2,x2,k2,B2=bcoords(pu,TT,tp,S);X2=np.einsum('nk,nkc->nc',B2,V[TT[k2]]);col=f(X2)
    r=np.random.RandomState(4);det=cv2.GaussianBlur(r.randn(S,S).astype(np.float32),(0,0),.9);det/=det.std();lo=cv2.GaussianBlur(r.randn(S,S).astype(np.float32),(0,0),7);lo/=lo.std()
    # the mirrored temple: own texels, the other temple's detail with this side's painted light
    PM=220;occ=cv2.dilate((kept|(tp>=0)).astype(np.uint8),np.ones((9,9)));ii=cv2.integral(occ);best=ii[PM:,PM:]-ii[:-PM,PM:]-ii[PM:,:-PM]+ii[:-PM,:-PM];my,mx=np.argwhere(best==0)[0];print('temple at',mx,my)
    MT=T[len(kl):];mi=np.unique(MT);e1=np.array([1,0,-1.1])/np.hypot(1,1.1);pq=np.stack([v[mi]@e1,-v[mi][:,1]],1);lo_=pq.min(0);sc=(PM-14)/(pq.max(0)-lo_).max();u_old=u.copy();u=u.copy();u[mi]=((pq-lo_)*sc+7+[mx,my])/S
    tm_=bary(u,MT,S);y3,x3,k3,B3=bcoords(u,MT,tm_,S);X3=np.einsum('nk,nkc->nc',B3,v[MT[k3]]);uo=np.einsum('nk,nkc->nc',B3,u_old[MT[k3]])
    src_=out.copy();lowf=cv2.GaussianBlur(src_,(0,0),3)
    mc3=samp(src_,uo)
    # ratio left / right, read on the bare left skin round the patch
    lk=np.isin(kk,np.flatnonzero(kl&(h[:len(kl)]<.005)&~eye[:len(kl)]))&nr&(X[:,1]>1.50)&(X[:,2]>.0)&(mk[yy,xx,2]<.01)&(mk[yy,xx,0]>.95);dn,_=cKDTree(X3).query(X);lk&=(dn<.006);li=np.flatnonzero(lk)
    Xm=MIR(X[li]);rk=np.flatnonzero(nr&(X[:,0]<0)&(mk[yy,xx,0]>.95)&(mk[yy,xx,1]<.02));dr,jr=cKDTree(X[rk]).query(Xm,k=3);ok3=dr[:,0]<.003;li=li[ok3];jr=jr[ok3]
    rat=np.clip((lowf[yy[li],xx[li]]+4)/(lowf[yy[rk][jr],xx[rk][jr]].mean(1)+4),.55,1.6);pk=np.random.RandomState(2).permutation(len(li))[:3000]
    rr3=np.empty((len(X3),3))
    for a_ in range(0,len(X3),3000):
        d2=((X3[a_:a_+3000,None]-X[li[pk]][None])**2).sum(-1);w3=1/(d2+.0015**2)**1.7;rr3[a_:a_+3000]=((rat[pk][None]*w3[...,None]).sum(1))/(w3.sum(1)[:,None])
    q=X3-C;azp=np.degrees(np.arctan2(q[:,0],q[:,2]));al3=sm(X3[:,1]-edge_y(azp),-.014,-.002)[:,None]
    out[y3,x3]=np.clip(mc3*rr3,0,255)*(1-al3)+f(X3)*al3
    print('seam ratio',rat.mean(0).round(2),len(li))
    out[y2,x2]=(col*(1+.012*det[y2,x2]+.012*lo[y2,x2])[:,None])
    ins=kept|(tp>=0)|(tm_>=0);zone=np.zeros((S,S),bool);zone[my:my+PM,mx:mx+PM]=1;zone[fy:fy+PS,fx:fx+PS]=1;zone|=cv2.dilate((mk[...,1]>.01).astype(np.uint8),np.ones((21,21)))>0;out=spill(out,ins,zone)
    nm=mk.copy();nm[...,0]=np.where(hz>.004,np.minimum(1,nm[...,0]+hz*2),nm[...,0]);nm[...,1]=0;zz=np.zeros((S,S),bool);zz[fy:fy+PS,fx:fx+PS]=1;zz[my:my+PM,mx:mx+PM]=1;nm[zz]=[1,0,0]
    # --- mesh: old vertices still used + patch, weights all on the head (nape: the skin's)
    used=np.unique(K);mp=np.full(len(v),-1);mp[used]=np.arange(len(used));raw=lambda a:g.get(A[a])
    Jt,Wt=raw('JOINTS_0'),raw('WEIGHTS_0').astype(np.float32);Jt=np.concatenate([Jt,Jt[u_src]]);Wt=np.concatenate([Wt,Wt[u_src]]);assert Wt.max()<=1.01
    j4=Jt[ci[jj[:,0]]];w4=Wt[ci[jj[:,0]]];hj=list(j['skins'][0]['joints']).index(0);nh=ring>=2
    fr=np.clip(ring/3,0,1)[:,None];NJ=np.zeros((len(V),4),Jt.dtype);NW=np.zeros((len(V),4),np.float32)
    for q in range(len(V)):
        dct={}
        for jt,wt in zip(j4[q],w4[q]): dct[int(jt)]=dct.get(int(jt),0)+float(wt)*(1-fr[q,0])
        dct[hj]=dct.get(hj,0)+fr[q,0];it=sorted(dct.items(),key=lambda z:-z[1])[:4];s_=sum(z[1] for z in it)
        for e_,(jt,wt) in enumerate(it): NJ[q,e_]=jt;NW[q,e_]=wt/s_
    Pn=np.concatenate([v[used],V]).astype(np.float32);Nn=np.concatenate([n[used],vn]).astype(np.float32);Un=np.concatenate([u[used],pu]).astype(np.float32)
    assert np.median(np.abs(g.get(A['POSITION'])-v[:N0]))<1e-4,'bind pose is not the mesh space'
    Tn=np.concatenate([mp[K],TT+len(used)])
    new={'POSITION':g.add(Pn,'VEC3'),'NORMAL':g.add(Nn,'VEC3'),'TEXCOORD_0':g.add(Un,'VEC2'),'JOINTS_0':g.add(np.concatenate([Jt[used],NJ]),'VEC4'),'WEIGHTS_0':g.add(np.concatenate([Wt[used],NW]),'VEC4')}
    ix=g.add(Tn.astype(np.uint16 if len(Pn)<65535 else np.uint32).reshape(-1),'SCALAR',34963);dead=set(A.values())|{pr['indices']};pr['attributes']=new;pr['indices']=ix;g.drop_accessors(dead)
    print('tris',len(T),'->',len(Tn))
    return g,np.clip(out,0,255).astype(np.uint8),(np.clip(nm,0,1)*255+.5).astype(np.uint8)
def put(g,tx,path):
    f=io.BytesIO();Image.fromarray(tx).save(f,'PNG');im=g.j['images'][0];im['bufferView']=g.view(f.getvalue());im['mimeType']='image/png';g.save(path)
if __name__=='__main__':
    out=sys.argv[1]
    for s in sys.argv[2] if len(sys.argv)>2 else 'mf':
        g,tx,mk=(male if s=='m' else female)();put(g,tx,f'{out}/player_{s}.glb');Image.fromarray(mk).save(f'{out}/tremor_body_mask_{s}.png')
