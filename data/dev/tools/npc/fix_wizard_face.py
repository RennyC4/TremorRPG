#!/usr/bin/env python3
"""Rebuild the face of wizard_f.glb (Sarzac). The original had eyes at different heights, a caved-in cheek and a
blurry face texture. The clear half of player_f.glb's face is mirrored, fitted to the witch's skull, recoloured to
her skin. Hair, hat, body, skeleton and animations are untouched.
python3 fix_wizard_face.py <original wizard_f.glb> <player_f.glb> <out.glb>"""
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
sys.path.insert(0,os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','monsters'))
from glbkit import *
XC = .0065; SCALE = .97; SRC_EYE = np.array([XC,1.579]); DST_EYE = np.array([.003,1.7035])

def main(wiz, ply, out):
    p = Glb(ply); v,n,u,T,_ = pose(p)[0]; tex = np.asarray(p.image(0)).astype(float); S = tex.shape[0]
    key = np.unique(v.round(5),axis=0,return_inverse=True)[1].ravel(); t = key[T]; e = np.concatenate([t[:,[0,1]],t[:,[1,2]]]); N = key.max()+1
    comp = connected_components(coo_matrix((np.ones(len(e)),(e[:,0],e[:,1])),(N,N)))[1][t[:,0]]
    c = v[T].mean(1); fn = np.cross(v[T[:,1]]-v[T[:,0]],v[T[:,2]]-v[T[:,0]]); fn /= np.linalg.norm(fn,axis=1,keepdims=True)+1e-12
    col = np.stack([tex[(u[T][:,k,1]*S).astype(int)%S,(u[T][:,k,0]*S).astype(int)%S] for k in range(3)]).mean(0)
    main_ = comp==comp[np.argmin(np.linalg.norm(c-[XC,1.535,.11],axis=1))]
    eyes = np.zeros(len(T),bool)
    for k in np.unique(comp):
        m = comp==k
        if m.sum()<400:
            q = v[T[m]].reshape(-1,3).mean(0)
            if 1.55<q[1]<1.6 and q[0]<XC: eyes |= m
    # skin: flood out from the nose, up to the hairline (a straight line on this side of the forehead)
    hairish = c[:,1]>1.603+(c[:,0]+.0575)*.73
    ok = main_&(c[:,0]<XC+.006)&(c[:,1]>1.462)&(c[:,1]<1.655)&(c[:,2]>.0)&~hairish
    idx = np.nonzero(ok)[0]; ed = {}; r=[];q_=[]
    for i in idx:
        for a,b in ((0,1),(1,2),(2,0)):
            k = tuple(sorted((t[i,a],t[i,b])))
            if k in ed: r.append(ed[k]); q_.append(i)
            else: ed[k] = i
    lab = connected_components(coo_matrix((np.ones(len(r)),(r,q_)),(len(T),len(T))))[1]
    seed = idx[np.argmin(np.linalg.norm(c[idx]-[XC-.003,1.545,.11],axis=1))]
    face = ok&(lab==lab[seed]); sel = np.nonzero(face|eyes)[0]; print('face',face.sum(),'eye',eyes.sum(),'z max',v[T[face]].reshape(-1,3).max(0),'min',v[T[face]].reshape(-1,3).min(0))
    # clip at the middle, then mirror
    P=[];NN=[];UV=[]
    for i in sel:
        poly = [(np.concatenate([v[k],n[k],u[k]])) for k in T[i]]; o=[]
        for a in range(3):
            A,B = poly[a],poly[(a+1)%3]; ia,ib = A[0]<=XC,B[0]<=XC
            if ia: o.append(A)
            if ia!=ib: s=(XC-A[0])/(B[0]-A[0]); o.append(A+(B-A)*s)
        for a in range(1,len(o)-1):
            q=np.array([o[0],o[a],o[a+1]]); P.append(q[:,:3]); NN.append(q[:,3:6]); UV.append(q[:,6:])
            q=q[::-1].copy(); q[:,0]=2*XC-q[:,0]; q[:,3]*=-1; P.append(q[:,:3]); NN.append(q[:,3:6]); UV.append(q[:,6:])
    P=np.concatenate(P); NN=np.concatenate(NN); UV=np.concatenate(UV)
    mid=np.abs(P[:,0]-XC)<1e-6; NN[mid,0]=0; NN/=np.linalg.norm(NN,axis=1,keepdims=True)
    w = Glb(wiz); A = w.j['meshes'][0]['primitives'][0]; at = A['attributes']; wv = w.get(at['POSITION']).astype(float); wT = w.get(A['indices']).reshape(-1,3).astype(int); wu = w.get(at['TEXCOORD_0'])
    wt = np.asarray(w.image(0)).astype(float); WS=wt.shape[0]; wc = wv[wT].mean(1); wcol = np.stack([wt[(wu[wT][:,k,1]*WS).astype(int)%WS,(wu[wT][:,k,0]*WS).astype(int)%WS] for k in range(3)]).mean(0)
    # witch face triangles: in front, between the chin and the hat, skin / eye coloured rather than hair
    fz = np.cross(wv[wT[:,1]]-wv[wT[:,0]],wv[wT[:,2]]-wv[wT[:,0]]); fz = fz[:,2]/(np.linalg.norm(fz,axis=1)+1e-12)
    x,y,z = wc.T; reg = (np.abs(x-.003)<.066)&(y>1.613)&(y<1.765)&(wcol[:,2]<wcol[:,0]*1.02+4)&(z>.045)&(z<.124)
    skin = wcol[:,0]>95; near = (np.abs(x-.003)<.040)&(y>1.64)&(y<1.73)&(fz>.2)
    dead = reg&(skin|near); print('removed',dead.sum())
    tip = P[(P[:,1]<1.56)&(P[:,1]>1.53)][:,2].max(); wtip = wv[(np.abs(wv[:,0]-.003)<.02)&(wv[:,1]>1.655)&(wv[:,1]<1.69)][:,2].max(); print('nose',tip,wtip)
    Q=np.empty_like(P); Q[:,0]=(P[:,0]-SRC_EYE[0])*SCALE+DST_EYE[0]; Q[:,1]=(P[:,1]-SRC_EYE[1])*SCALE+DST_EYE[1]; Q[:,2]=(P[:,2]-tip)*SCALE+wtip+ZOFF
    Q[:,2]-=1.1*np.clip(np.abs(Q[:,0]-DST_EYE[0])-.050,0,None) # tuck the edges under her hair
    # texture: crop of the player's, colour matched to the witch's skin
    lo=np.floor(UV.min(0)*S).astype(int)-8; hi=np.ceil(UV.max(0)*S).astype(int)+8; lo=np.maximum(lo,0); hi=np.minimum(hi,S); print('uv box',lo,hi)
    crop=tex[lo[1]:hi[1],lo[0]:hi[0]]; UV2=(UV*S-lo)/(hi-lo)
    target=np.median(wcol[dead&(wcol[:,0]>150)],0); px=np.clip((UV*S).astype(int),0,S-1); cs=tex[px[:,1],px[:,0]]; mean=np.median(cs[cs[:,0]>120],0); print('skin',mean,'->',target)
    out_=np.clip(crop,0,255)/255; g=np.log(np.clip(target*1.04,1,250)/255)/np.log(mean/255); k=np.clip((out_.mean(-1,keepdims=True)-.16)/.26,0,1); k=k*k*(3-2*k); out_=out_**g*k+out_**1.12*(1-k) # skin gets her tone; brows, lashes and eyes stay dark
    lum=out_.mean(-1,keepdims=True); out_=lum+(out_-lum)*.92
    im=Image.fromarray((np.clip(out_,0,1)*255).astype('u1')); im=im.resize((1536,int(1536*im.size[1]/im.size[0])//4*4),Image.LANCZOS)
    head=[w.j['nodes'][k]['name'].split(':')[-1] for k in w.j['skins'][0]['joints']].index('Head')
    B={'POSITION':w.add(Q.astype('f4'),'VEC3'),'NORMAL':w.add(NN.astype('f4'),'VEC3'),'TEXCOORD_0':w.add(UV2.astype('f4'),'VEC2'),
       'JOINTS_0':w.add(np.tile(np.array([[head,0,0,0]],'u1'),(len(Q),1)),'VEC4'),'WEIGHTS_0':w.add(np.tile(np.array([[1,0,0,0]],'f4'),(len(Q),1)),'VEC4')}
    mat=w.material(w.texture(im,'witch_face',92),'witch_face',.82)
    # two locks of hair framing the face: they cover the old, ragged hair edge
    hc=np.median(wcol[(np.abs(x)<.12)&(y>1.5)&(y<1.7)&(z>.0)&(wcol[:,0]>30)&(wcol[:,0]<90)&(wcol[:,0]>wcol[:,2])],0); print('hair',hc)
    hv=[];hn=[];hu=[]
    for sd in (-1,1):
        for dx,dz,rr in ((0,0,1),(.010,-.008,1.05)):
            pts=np.array([(.004,1.772,.094),(.028,1.757,.101),(.046,1.732,.095),(.0555,1.697,.083),(.0580,1.655,.078),(.0575,1.61,.074),(.062,1.565,.078),(.066,1.52,.086),(.060,1.47,.094)])
            pts=np.array([[sd*(a+dx+.0022*np.sin(b*38))+(.003 if sd<0 else -.001),b,c_+dz] for a,b,c_ in pts]); q=[]
            for i in range(len(pts)-1): q+= [pts[i],(pts[i]+pts[i+1])/2]
            q=np.array(q+[pts[-1]]); m=len(q); rad=np.interp(np.arange(m)/(m-1),[0,.15,.5,.85,1],[.009,.0135,.0125,.010,.001])*rr
            V,F=curve(q,rad,10,.75); hvn=np.zeros_like(V); fnn=np.cross(V[F[:,1]]-V[F[:,0]],V[F[:,2]]-V[F[:,0]])
            for a in range(3): np.add.at(hvn,F[:,a],fnn)
            hvn/=np.linalg.norm(hvn,axis=1,keepdims=True)+1e-12; ctr=np.concatenate([np.repeat(q,10,0),[q[0],q[-1]]])
            if ((V-ctr)*hvn).sum()<0: hvn=-hvn
            uu=np.concatenate([np.stack([np.tile(np.arange(10)/10,m),np.repeat(np.arange(m)/(m-1),10)],1),[[0,0],[0,1]]]); hv.append(V[F].reshape(-1,3)); hn.append(hvn[F].reshape(-1,3)); fu=uu[F]; wr=(fu[:,:,0].max(1)-fu[:,:,0].min(1))>.5; fu[wr,:,0]=np.where(fu[wr,:,0]<.5,fu[wr,:,0]+1,fu[wr,:,0]); hu.append(fu.reshape(-1,2))
    hv=np.concatenate(hv);hn=np.concatenate(hn);hu=np.concatenate(hu); R=np.random.RandomState(4); st=np.interp(np.linspace(0,64,256,endpoint=False),np.arange(65),np.append(R.rand(64),0)); st=np.tile(st[None],(256,1)); st=(st+noise(256,256,8,3)*.8)/1.8; strand=np.clip(np.array(hc)*(.25+.85*st[...,None]),0,255)
    hm=w.material(w.texture(Image.fromarray(strand.astype('u1')),'witch_hair'),'witch_hair',.7)
    HB={'POSITION':w.add(hv.astype('f4'),'VEC3'),'NORMAL':w.add(hn.astype('f4'),'VEC3'),'TEXCOORD_0':w.add(hu.astype('f4'),'VEC2'),'JOINTS_0':w.add(np.tile(np.array([[head,0,0,0]],'u1'),(len(hv),1)),'VEC4'),'WEIGHTS_0':w.add(np.tile(np.array([[1,0,0,0]],'f4'),(len(hv),1)),'VEC4')}
    w.j['meshes'][0]['primitives'].append({'attributes':HB,'indices':w.add(np.arange(len(hv)).reshape(-1,1).astype('u2'),'SCALAR',34963),'material':hm,'mode':4})
    keep=wT[~dead].reshape(-1,1); old=A['indices']; A['indices']=w.add(keep.astype('u2' if keep.max()<65536 else 'u4'),'SCALAR',34963)
    w.j['meshes'][0]['primitives'].append({'attributes':B,'indices':w.add(np.arange(len(Q)).reshape(-1,1).astype('u2'),'SCALAR',34963),'material':mat,'mode':4})
    w.drop_accessors({old}); w.save(out)
ZOFF=-.004
if __name__=='__main__': main(*sys.argv[1:4])
