#!/usr/bin/env python3
"""Iron, Mithril, Sunstone and Titan ore nodes. python3 make_ores.py <models dir> [preview.png]
Same footprint and origin as ore_copper.glb (about 66 units wide, 50 above the ground, 11 below it). One
texture per model: left half rock, right half metal / crystal."""
import os, sys
import numpy as np
from PIL import Image
sys.path.insert(0,os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','monsters'))
from glbkit import *
U = 1/30. # one game unit in glTF metres

def boulder(c, r, seed, sub=3, rough=.22, cuts=9, squash=(1,1,1)):
    v,f = ico(sub); R = np.random.RandomState(seed)
    for _ in range(cuts): # chop planes off a sphere: broken rock faces
        n = R.normal(size=3); n /= np.linalg.norm(n); d = R.uniform(.62,.86); k = v@n; v = v-np.clip(k-d,0,None)[:,None]*n
    v = v*(1+rough*(np.sin(v@R.normal(size=3)*4+R.rand()*6)*.25+np.sin(v@R.normal(size=3)*9)*.10))[:,None]
    return v*np.array(squash)*r+np.array(c),f

def build(name, rock, metal, out, seed):
    R = np.random.RandomState(seed); parts = [] # (verts, faces, half)
    def put(vf,h): parts.append((vf[0],vf[1],h))
    if name == 'iron': # heavy angular blocks with thick bands and cubes of raw iron
        put(boulder((0,15,0),24,1,cuts=16,squash=(1.12,.98,.95)),0); put(boulder((19,7,9),15,2,cuts=14),0); put(boulder((-20,6,-6),15,3,cuts=14),0); put(boulder((5,6,-20),13,4,cuts=14),0); put(boulder((-7,34,3),11,5,cuts=12),0)
        for i in range(17):
            a = R.uniform(0,6.28); h = R.uniform(.05,.95); d = np.array([np.cos(a)*np.cos(h),np.sin(h),np.sin(a)*np.cos(h)]); c = np.array([0,15,0])+d*np.array([23,20,19]); s = R.uniform(2.4,4.8)
            F = frame(d+R.normal(size=3)*.35); q = np.array([[x,y,z] for x in(-1,1) for y in(-1,1) for z in(-1,1)],float)@F*s+c
            put((q,np.array([[0,1,3],[0,3,2],[4,6,7],[4,7,5],[0,4,5],[0,5,1],[2,3,7],[2,7,6],[0,2,6],[0,6,4],[1,5,7],[1,7,3]])),1)
    if name == 'mithril': # low slate base, tall fans of slim blue-silver crystals
        put(boulder((0,6,0),24,11,cuts=14,squash=(1.2,.7,1.1)),0); put(boulder((18,4,-10),13,12,cuts=12),0); put(boulder((-18,4,10),14,13,cuts=12),0)
        for c,n,l in (((-3,14,0),9,38),((15,8,8),6,24),((-15,8,-9),6,24)):
            for i in range(n):
                a = i*2.4+R.rand(); t = R.uniform(.08,.62)*(i>0); d = [np.sin(t)*np.cos(a),np.cos(t),np.sin(t)*np.sin(a)]; L = l*R.uniform(.55,1)*(1.0 if i else 1.12); r = R.uniform(2.2,3.9)
                put(prism(np.array(c)+np.array([np.cos(a),-.6,np.sin(a)])*3.2*(i>0),d,L,r,r*.8,6,.28,R.rand()),1)
    if name == 'sunstone': # split sandstone geode, short fat glowing crystals bursting out of the crack
        put(boulder((-15,13,0),20,21,cuts=12,squash=(.85,1.15,1.1)),0); put(boulder((16,11,3),18,22,cuts=12,squash=(.9,1.05,1.1)),0); put(boulder((0,3,-14),14,23,cuts=12),0); put(boulder((3,2,17),11,24,cuts=12),0); put(boulder((0,2,0),18,25,cuts=6,squash=(1,.6,1)),0)
        for i in range(26):
            z = R.uniform(-15,16); t = R.uniform(-.65,.65); L = R.uniform(17,34)*(1-abs(z)/40); r = R.uniform(3.2,5.6)
            put(prism([R.uniform(-3,3),7,z],[np.sin(t),np.cos(t),R.uniform(-.3,.3)+z*.018],L,r*.8,r,5,.34,R.rand()*2),1)
        for s in range(0):
            a = R.uniform(0,6.28); sd = R.choice([-1,1]); c = np.array([sd*15,13,0])+np.array([sd*abs(np.cos(a))*15,abs(np.sin(a))*17,R.uniform(-14,14)]); put(prism(c-np.array([sd*2,2,0]),[sd*.8,.7,R.uniform(-.4,.4)],R.uniform(7,11),2.2,2.6,5,.4),1)
    if name == 'titan': # squat basalt columns broken off at an angle, molten metal welling up between them
        put(boulder((0,3,0),25,31,cuts=12,squash=(1.15,.55,1.1)),0)
        for i in range(19):
            a = i*2.4; q = 4.6*np.sqrt(i); H_ = max(8,33-q*1.05)*R.uniform(.72,1.15); put(prism([np.cos(a)*q,-6,np.sin(a)*q],[np.cos(a)*q*.010,1,np.sin(a)*q*.010],H_+8,5.4,5.0,6,.95,R.rand()*.4),0)
        for i in range(15):
            a = i*2.4+1.1; q = 4.8*np.sqrt(i+.7); H_ = max(7,33-q*1.0)*R.uniform(.62,.95); put(prism([np.cos(a)*q,-2,np.sin(a)*q],[np.cos(a)*.18,1,np.sin(a)*.18],H_,3.2,3.4,5,.30,R.rand()),1)
        for i in range(6): a = R.uniform(0,6.28); put(boulder((np.cos(a)*25,0,np.sin(a)*24),R.uniform(4,8),40+i,cuts=10),0)
    P=[];N=[];UV=[]
    for v,f,h in parts:
        p,n,t = flat(v,f); P.append(p); N.append(n); q = np.zeros((len(p),2)); ax = np.abs(n).argmax(1)
        for k,(a,b) in enumerate(((2,1),(0,2),(0,1))): m = ax==k; q[m] = p[m][:,[a,b]]
        if h: # one crystal face = one patch of the metal half, brighter towards the tip
            y = p[:,1]; q = np.stack([(p[:,0]*.9+p[:,2]*.7)/90,1-np.clip((y-0)/50,0,1)*.96-.02],1); q[:,0] = .52+(q[:,0]%1)*0+np.clip(.23+q[:,0]*.6,.01,.45)
        else: q = q/90+np.array([.5,.5]); q[:,0] = .01+np.clip(q[:,0],0,1)*.47; q[:,1] = np.clip(q[:,1],.01,.99)
        UV.append(q)
    P=np.concatenate(P)*U; N=np.concatenate(N); UV=np.concatenate(UV); T=np.arange(len(P)).reshape(-1,3)
    S=1024; im=np.zeros((S,S,3)); n1=noise(S,S//2,4,seed); n2=noise(S,S//2,24,seed+1,4); im[:,:S//2]=ramp(n1*.6+n2*.4,rock)
    if name=='iron': # rust seams across the rock
        yy=np.arange(S)[:,None]/S; seam=np.exp(-((np.sin((yy*5+n1*1.4)*np.pi*2)-.85)/.22)**2)[...,None]; im[:,:S//2]=im[:,:S//2]*(1-seam*.8)+np.array([136,62,34])*seam*.8*(.7+n2[...,None]*.6)
    if name=='sunstone':
        yy=np.arange(S)[:,None]/S; im[:,:S//2]*=(1+.16*np.sin((yy*16+n1*2)*6.283))[...,None]
    y=np.linspace(1,0,S)[:,None]; g=np.clip(y*.75+n1*.35+(n2-.5)*.35,0,1); im[:,S//2:]=ramp(g,metal)
    if name!='iron':
        fac=np.abs(np.sin((np.arange(S//2)[None]/S*46+n1*2)))**10; im[:,S//2:]+=fac[...,None]*38
    else: im[:,S//2:]*=(.78+.44*n2)[...,None]
    g_=Glb(); G=g_; tex=G.texture(Image.fromarray(np.clip(im,0,255).astype('u1')),'ore_'+name,88); mt=G.material(tex,'ore_'+name,.6)
    A={'POSITION':G.add(P.astype('f4'),'VEC3'),'NORMAL':G.add(N.astype('f4'),'VEC3'),'TEXCOORD_0':G.add(UV.astype('f4'),'VEC2')}
    G.j.update(meshes=[{'name':'ore_'+name,'primitives':[{'attributes':A,'indices':G.add(T.reshape(-1,1).astype('u2'),'SCALAR',34963),'material':mt,'mode':4}]}],nodes=[{'name':'ore_'+name,'mesh':0}],scenes=[{'nodes':[0]}],scene=0)
    G.save(out); print(name,len(T),'tris',np.round(P.min(0)*30),np.round(P.max(0)*30),os.path.getsize(out)); return G
if __name__=='__main__':
    d=sys.argv[1]
    X=[build('iron',[(.2,(38,38,44)),(.5,(74,74,82)),(.8,(118,114,114))],[(0,(58,56,62)),(.45,(112,108,112)),(.8,(176,172,172)),(1,(222,216,208))],d+'/ore_iron.glb',5),
       build('mithril',[(.2,(44,50,64)),(.5,(84,94,112)),(.8,(140,152,168))],[(0,(44,84,132)),(.35,(92,156,206)),(.7,(168,220,244)),(1,(238,250,255))],d+'/ore_mithril.glb',6),
       build('sunstone',[(.2,(92,56,36)),(.5,(150,98,62)),(.8,(204,152,100))],[(0,(150,38,8)),(.3,(232,96,12)),(.65,(255,176,40)),(1,(255,244,170))],d+'/ore_sunstone.glb',7),
       build('titan',[(.2,(20,18,22)),(.5,(46,42,48)),(.8,(84,76,80))],[(0,(120,20,4)),(.3,(224,70,10)),(.65,(255,140,40)),(1,(255,226,150))],d+'/ore_titan.glb',8)]
    if len(sys.argv)>2:
        L=[Glb(d+'/ore_copper.glb')]+[Glb(d+f'/ore_{n}.glb') for n in('iron','mithril','sunstone','titan')]; W=Image.new('RGB',(2100,840))
        for i,g in enumerate(L): W.paste(render(g,yaw=25,pitch=18),(i*420,0)); W.paste(render(g,yaw=140,pitch=30),(i*420,420))
        W.save(sys.argv[2])
