#!/usr/bin/env python3
"""Re-rig skeleton_m.glb. The mesh hangs its arms while the skeleton it was bound to is in a T pose, so automatic
weights tied the skull to the hips and the hands to the thighs: arms came off and the skull stretched in every
animation. Here each separate bone of the mesh follows one joint, and the arms are first turned to the T pose.
python3 fix_skeleton.py <original skeleton_m.glb> <out.glb>"""
import os, sys
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from glbkit import *
def fr(a,b):
    a=np.array(a,float); a/=np.linalg.norm(a); b=np.array(b,float); b-=a*(a@b); b/=np.linalg.norm(b); return np.stack([a,b,np.cross(a,b)])
def main(src,out):
    g=Glb(src); j=g.j; pr=j['meshes'][0]['primitives'][0]; A=pr['attributes']; v=g.get(A['POSITION']).astype(float); n=g.get(A['NORMAL']).astype(float); T=g.get(pr['indices']).reshape(-1,3).astype(int)
    names=[j['nodes'][k]['name'].split(':')[-1] for k in j['skins'][0]['joints']]; I=g.get(j['skins'][0]['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1); J={a:np.linalg.inv(m)[:3,3] for a,m in zip(names,I)}
    k=np.unique(v.round(5),axis=0,return_inverse=True)[1].ravel(); t=k[T]; m=k.max()+1; e=np.concatenate([t[:,[0,1]],t[:,[1,2]]]); L=connected_components(coo_matrix((np.ones(len(e)),(e[:,0],e[:,1])),(m,m)))[1][k]
    bone=np.zeros(len(v),int); V=v.copy(); N=n.copy(); thumb=np.array([.045,.03,.045])
    # landmarks of the hanging arm: shoulder, elbow, wrist, finger tips
    S,E,W,F=[np.array(x) for x in((.163,1.392,-.024),(.216,1.112,-.020),(.302,.880,.022),(.325,.795,.030))]
    for c in range(L.max()+1):
        q=L==c; lo,hi=v[q].min(0),v[q].max(0); mid=(lo+hi)/2; s=1 if mid[0]>=0 else -1; sd='Left' if s>0 else 'Right'; x=abs(mid[0]); y=mid[1]; arm=None
        if x<.012: b='Hips' if y<1.03 else 'Spine' if y<1.12 else 'Spine1' if y<1.22 else 'Spine2' if y<1.45 else 'Neck' if y<1.535 else 'Head'
        elif y>1.5: b='Head'
        elif y>1.2 and hi[1]>1.4 and hi[1]-lo[1]>.25 and x>.15: b='Arm'; arm=(S,E,'Arm','ForeArm')
        elif x>.17 and hi[1]>1.05 and lo[1]<.95: b='ForeArm'; arm=(E,W,'ForeArm','Hand')
        elif x>.22 and y<.96: b='Hand'; arm=(W,F,'Hand',None)
        elif y>1.09 and ((x>.10 and hi[1]-lo[1]>.15 and lo[2]<-.12) or (x>.08 and y>1.42 and hi[0]-lo[0]>.12)): b='Shoulder'
        elif y>1.05: b='Spine2'
        elif y>.7: b='UpLeg' if hi[1]-lo[1]>.3 else 'Hips'
        elif y>.6: b='UpLeg'
        elif y>.135: b='Leg'
        else: b='Foot' if mid[2]<.03 else 'ToeBase'
        if b in('Arm','ForeArm','Hand','Shoulder','UpLeg','Leg','Foot','ToeBase'): b=sd+b
        bone[q]=names.index(b); mir=np.array([s,1,1])
        if arm:
            a,bb,j0,j1=arm; p=v[q]*mir; nn=n[q]*mir; R0=fr(bb-a,thumb); A0=J[sd+j0]*mir; B0=J[sd+j1]*mir if j1 else A0+np.array([1,0,0])*.09; R1=fr(B0-A0,(0,0,1)); sc=np.linalg.norm(B0-A0)/np.linalg.norm(bb-a) if j1 else 1.
            V[q]=(((p-a)@R0.T)*[sc,1,1]@R1+A0)*mir; N[q]=((nn@R0.T)@R1)*mir
        elif 'Shoulder' in b: V[q,0]=v[q,0]*1.36; V[q,2]-=.018
    lengths={names[i]:int((bone==i).sum()) for i in np.unique(bone)}; print(lengths)
    jj=np.zeros((len(v),4),'u1'); jj[:,0]=bone; ww=np.zeros((len(v),4),'f4'); ww[:,0]=1; dead={A[x] for x in('POSITION','NORMAL','JOINTS_0','WEIGHTS_0')}
    A.update(POSITION=g.add(V.astype('f4'),'VEC3'),NORMAL=g.add(N.astype('f4'),'VEC3'),JOINTS_0=g.add(jj,'VEC4'),WEIGHTS_0=g.add(ww,'VEC4')); g.drop_accessors(dead); g.save(out)
if __name__=='__main__': main(*sys.argv[1:3])
