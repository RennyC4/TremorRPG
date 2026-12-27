"""texel maps + projection painting for player_m / player_f"""
import numpy as np,sys,io,json,struct
from view import *
D='/home/claude/rennyc4/tremorrpg/data/'
def raster(p,W,H,pad=1.5):
    uv=p['uv']*[W,H]; F=p['idx'].reshape(-1,3); tid=-np.ones((H,W),np.int32); B=np.zeros((H,W,3),'f4'); best=np.full((H,W),-9.,'f4')
    for t,(a,b,c) in enumerate(F):
        A,Bb,C=uv[a],uv[b],uv[c]; x0,x1=int(max(0,min(A[0],Bb[0],C[0])-pad)),int(min(W-1,max(A[0],Bb[0],C[0])+pad)); y0,y1=int(max(0,min(A[1],Bb[1],C[1])-pad)),int(min(H-1,max(A[1],Bb[1],C[1])+pad))
        if x1<x0 or y1<y0: continue
        d=(Bb[1]-C[1])*(A[0]-C[0])+(C[0]-Bb[0])*(A[1]-C[1])
        if abs(d)<1e-9: continue
        gx,gy=np.meshgrid(np.arange(x0,x1+1)+.5,np.arange(y0,y1+1)+.5)
        l0=((Bb[1]-C[1])*(gx-C[0])+(C[0]-Bb[0])*(gy-C[1]))/d; l1=((C[1]-A[1])*(gx-C[0])+(A[0]-C[0])*(gy-C[1]))/d; l2=1-l0-l1
        # distance outside in texels, via edge heights
        e=[np.hypot(*(Bb-C)),np.hypot(*(A-C)),np.hypot(*(A-Bb))]; q=np.minimum(np.minimum(l0*abs(d)/max(e[0],1e-6),l1*abs(d)/max(e[1],1e-6)),l2*abs(d)/max(e[2],1e-6))
        s=best[y0:y1+1,x0:x1+1]; m=(q>-pad)&(q>s)
        m&=(s<0)|(q>=0)
        s[m]=np.minimum(q[m],0.) if False else np.where(q[m]>=0,1.,q[m]); tid[y0:y1+1,x0:x1+1][m]=t; k=B[y0:y1+1,x0:x1+1]; k[m]=np.stack([l0,l1,l2],-1)[m]
    return tid,B,best
class Body:
    def __init__(s,g,path=None):
        s.g=g; s.j,pp=load(path or D+f'models/player_{g}.glb'); s.p=pp[0]; s.tex=np.asarray(s.p['tex'].convert('RGB')).astype('f4')/255; H,W=s.tex.shape[:2]
        fn=f'/tmp/ras_{g}.npz'
        try: z=np.load(fn); s.tid,s.B,s.best=z['t'],z['b'],z['q']
        except Exception: s.tid,s.B,s.best=raster(s.p,W,H); np.savez(fn,t=s.tid,b=s.B,q=s.best)
        F=s.p['idx'].reshape(-1,3); s.cov=s.tid>=0; f=F[s.tid[s.cov]]; b=s.B[s.cov][...,None]
        s.P=np.zeros((H,W,3),'f4'); s.N=np.zeros((H,W,3),'f4'); s.P[s.cov]=(s.p['pos'][f]*b).sum(1); n=(s.p['nor'][f]*b).sum(1); s.N[s.cov]=n/np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-6)
        s.mask=np.asarray(Image.open(D+f'textures/tremor_body_mask_{g}.png').convert('RGB')).astype('f4')/255
