import ctypes,time,pickle; from layout import *; from roads import *
from scipy.ndimage import maximum_filter, map_coordinates as mc
L=ctypes.CDLL('./sp.so'); F=lambda a:a.ctypes.data_as(ctypes.c_void_p)
g=np.load('g1.npz'); h=g['h'].copy(); H0=g['H0'];K=g['K'];keepw=g['keepw'];coast=g['coast'];PK=g['PK'];des=g['des'];rd=g['rd'];ice=g['ice']
cell=lambda x,y:(int(round((x-OR)/DX)),int(round((y-OR)/DX)))
Hat=lambda A,x,y:float(mc(A,[[(y-OR)/DX],[(x-OR)/DX]],order=1,mode='nearest')[0])
wet0=(h<4); wd=edt(~wet0)*DX   # distance to water
calm=smooth(100,1100,wd)
# warp the steep ground so no ridge runs straight, and take the solver's grain off the plains
hi=smooth(.05,.5,PK); wm=smooth(0,.35,PK)*np.clip(wd/1200,0,1)*smooth(0,900,np.min([np.hypot(XX-x,YY-y)-r for n,x,y,r in KEEP],0))
wax=(noise(2600,65,3)*330+noise(900,66,2)*110)*wm; way=(noise(2600,67,3)*330+noise(900,68,2)*110)*wm
yy,xx=np.mgrid[0:N,0:N].astype(np.float32); hw=mc(h,[yy+way/DX,xx+wax/DX],order=1,mode='nearest'); h=np.where(wet0,h,np.where(hw<14,h,hw))
hs=gf(h,1.7); h=np.where(wet0,h,hi*h+(1-hi)*np.maximum(hs,14))
# mid-scale crags on steep ground, soft hills on the plains
hi=smooth(.05,.5,PK)
h+=np.where(wet0,0,hi*(noise(900,61,3,ridge=True)*150+noise(380,62,2)*60)*smooth(150,900,h)*calm)
h+=np.where(wet0,0,(1-hi)*calm*(np.clip(noise(2300,63,3)+.25,0,1)**1.4*260*(1-.55*des)+noise(700,64,2)*22))
# desert: dunes in the open, terraces on the rock
wx=(XX*.82+YY*.57)+noise(3200,71)*900+noise(900,72)*120; ph=(wx/1050)%1; dune=np.where(ph<.72,(ph/.72)**1.5,((1-ph)/.28))*(.45+.55*np.clip(noise(3000,73)+.5,0,1))
erg=des*(1-smooth(.02,.15,PK))*smooth(150,1100,wd); h+=dune*190*erg
S=430.; hj=h+noise(1300,74)*110; q=hj/S; f=q-np.floor(q); tz=S*(np.floor(q)+smooth(.5,.95,f))+ (h-hj)*.6
tw=des*smooth(120,420,h)*.85; h=h*(1-tw)+tz*tw
for x,y,r,cap in((-26300,-2300,3600,3650),(-24300,-22000,3300,3150)): 
    c=cap+noise(900,75)*60; w=smooth(r+900,r,np.hypot(XX-x,YY-y)); h=np.where(h>c,(h-c)*.08*w+(h-c)*(1-w)+c,h)
# settlement edges
B=np.zeros((N,N),np.float32)
for n,x,y,r in KEEP:
    d=np.hypot(XX-x,YY-y); w=1-smooth(r*.8,r+650,d); w=np.where((rd<60)&~keepw&(d>r*.9),0,w); h=h*(1-w)+H0*w; B=np.maximum(B,w)
h=np.where(keepw,H0,h)
# river banks: shelve down to the water, never a wall
new=(rd<0)&~K&~keepw; bankr=np.where(rd>0,rd,0); bank=(rd<750)&~wet0&(B<.3)&(rd>=0); lim=14+bankr*.16+np.clip(bankr-260,0,None)*.75; h=np.where(bank,np.minimum(h,np.maximum(lim,14)),h)
# pads for the free-standing props
import re
E=[dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"',b)) for b in re.findall(r'\{([^}]*)\}',open('../repo/r/data/area_ents/elderfen/structs.ent').read()+open('/mnt/user-data/uploads/TremorRPG/data/area_ents/elderfen/decor.ent').read())]
PAD={'sr_house':(330,650),'sr_ruins':(600,700),'windmill':(280,420),'vista_arch':(620,700),'vista_spires':(520,800),'vista_tree':(560,900)}
MOVE={}  # old origin -> new origin
WM=iter([(-6080,-500,'Westwatch'),(-27264,16512,'Highland Wall'),(6976,15616,'Calder Crest'),(-12224,-8960,'Sunfall'),(18112,-17344,'Mire Hills'),(23232,2304,'Eastwatch'),(-6464,-22720,'Southmoor')])
TR={t[1]:t for t in TRAILS}; summit={}
def snap(x,y,r):
    m=np.where(np.hypot(XX-x,YY-y)<r,h,-1e9); j=int(m.argmax()); return float(XX.flat[j]),float(YY.flat[j])
def pad(x,y,r,fall,z=None):
    global h
    d=np.hypot(XX-x,YY-y)+noise(700,81)*60*(r>300); 
    if z is None: z=float(np.percentile(h[d<r],55))
    w=1-smooth(r,r+fall,d); w=np.where(wet0,0,w); h=h*(1-w)+z*w; return z
for t in TRAILS:
    x,y=snap(*t[2:]); z=pad(x,y,250,330,float(h[cell(x,y)[1],cell(x,y)[0]])-70); summit[t[1]]=(x,y,z)
for e in E:
    if e.get('classname')!='set_prop': continue
    m=e['model'].split('/')[-1][:-4]
    if m not in PAD: continue
    x,y,z=map(float,e['origin'].split()); off=z-Hat(H0,x,y); nx,ny=x,y
    if m=='windmill':
        s=next(w[2] for w in [(-6080,-500,'Westwatch'),(-27264,16512,'Highland Wall'),(6976,15616,'Calder Crest'),(-12224,-8960,'Sunfall'),(18112,-17344,'Mire Hills'),(23232,2304,'Eastwatch'),(-6464,-22720,'Southmoor')] if w[0]==x)
        nx,ny,nz=summit[s]
    elif B[cell(x,y)[1],cell(x,y)[0]]>.9: nz=Hat(h,x,y)
    else: nz=pad(x,y,*PAD[m],z=max(30,float(np.percentile(h[np.hypot(XX-x,YY-y)<PAD[m][0]],55))))
    off=off if B[cell(x,y)[1],cell(x,y)[0]]>.9 else {'sr_house':-10,'sr_ruins':-10,'windmill':0,'vista_tree':2,'vista_arch':50,'vista_spires':30}[m]; MOVE[e['origin']]=(m,nx,ny,nz+off,off)
for k,v in MOVE.items(): print(k,'->',v[0],[round(q) for q in v[1:]])
NEWP=[]
for m,x,y,yaw,r,f in [('stonering',-23600,13100,0,360,600),('stonering',6300,-8300,40,360,600),('stonering',-700,22900,75,360,600),('obelisk',-21900,-7000,0,480,800),('obelisk',-14300,-17300,45,480,800),
  ('icespires',12500,15700,0,130,300),('icespires',20600,12600,70,130,300),('icespires',10400,20300,140,130,300),('icespires',21600,17800,200,130,300)]:
    z=pad(x,y,r,f,z=max(30,float(np.percentile(h[np.hypot(XX-x,YY-y)<r],55)))); NEWP.append((m,x,y,z,yaw)); PAD[m]=(r,f); MOVE['new %d %d'%(x,y)]=(m,x,y,z,0)
# bridges
import math
for n,x,y,yaw in BRIDGES[1:]:
    a=math.radians(yaw); u=(XX-x)*-math.sin(a)+(YY-y)*math.cos(a); v=(XX-x)*math.cos(a)+(YY-y)*math.sin(a)
    au=np.abs(u); near=(np.abs(v)<650); wv=1-smooth(260,650,np.abs(v))
    prof=np.where(au<340,np.clip((au-340)*.8,-170,0)-8, np.where(au<470,-8+(au-340)/130*62,55)); wu=1-smooth(620,1200,au)
    w=wv*wu; h=h*(1-w)+prof*w
    print(n,'centre',Hat(h,x,y))
# a shallow ford where the lake runs out, so the north shore can be reached
fd=(np.abs(XX-4350)<150)&(np.abs(YY-12000)<900)&(h<4); h=np.where(fd,np.maximum(h,-7),h)
# roads
wet=(h<6)&~((np.abs(XX-4350)<110)&(np.abs(YY-12000)<900)); bridgecost=np.where(wet,1e9,1).astype(np.float32); nearw=edt(~wet)*DX
base=np.where(nearw<130,3.,1.)+np.where((ice<60)&~K,6.,0)+1.2*np.clip(noise(1800,91),0,1); base[wet]=1e9
for n,x,y,r in KEEP:
    if n in('town1','camp','dunewatch','frosthaven','mill','enter_dun1','falls'): 
        rr=dict(town1=1500,camp=600,dunewatch=1300,frosthaven=1300,mill=520,enter_dun1=420,falls=750)[n]; base=np.where(np.hypot(XX-x,YY-y)<rr,8,base)
for k,v in MOVE.items():
    if v[0]!='windmill': base=np.where(np.hypot(XX-v[1],YY-v[2])<PAD[v[0]][0]*1.15+60,np.maximum(base,60),base)
for n,x,y,yaw in BRIDGES:
    a=math.radians(yaw); u=(XX-x)*-math.sin(a)+(YY-y)*math.cos(a); v=(XX-x)*math.cos(a)+(YY-y)*math.sin(a); base=np.where((np.abs(v)<90)&(np.abs(u)>540)&(np.abs(u)<1000),1.,base); base=np.where((np.abs(v)>=90)&(np.abs(v)<420)&(np.abs(u)<620)&~wet,30.,base)
for n,(x,y) in list(NODES.items()):
    if n in BNODES: continue
    ok=(~wet)&(nearw>150); d=np.where(ok,np.hypot(XX-x,YY-y),1e9); j=int(d.argmin())
    if d.flat[j]>70: print('node',n,'moved',round(float(d.flat[j]))); NODES[n]=(float(XX.flat[j]),float(YY.flat[j]))
base[:3]=base[-3:]=1e9; base[:,:3]=base[:,-3:]=1e9; base=base.astype(np.float32)
buf=np.zeros(8192,np.int32)
def route(a,b,maxg,pen,cost,hh,trail=False):
    ax,ay=cell(*a);bx,by=cell(*b); cost=cost.copy()
    for X,Y in((ax,ay),(bx,by)): cost[Y-1:Y+2,X-1:X+2]=np.minimum(cost[Y-1:Y+2,X-1:X+2],3)
    hs=np.ascontiguousarray(hh.astype(np.float32)); n=L.astar2(F(hs),F(np.ascontiguousarray(cost)),N,ctypes.c_float(DX),ay*N+ax,by*N+bx,ctypes.c_float(maxg),ctypes.c_float(pen),ctypes.c_float(.35),F(buf),8192) if trail else L.astar(F(hs),F(np.ascontiguousarray(cost)),N,ctypes.c_float(DX),ay*N+ax,by*N+bx,ctypes.c_float(maxg),ctypes.c_float(pen),F(buf),8192)
    if not n: return None
    p=buf[:n][::-1]; P=np.stack([p%N*DX+OR,p//N*DX+OR],1).astype(float); P[0]=a;P[-1]=b; return P
def resample(P,step=32.):
    l=np.r_[0,np.cumsum(np.hypot(*np.diff(P,axis=0).T))]; k=max(2,int(l[-1]/step)); t=np.linspace(0,l[-1],k); return np.stack([np.interp(t,l,P[:,i]) for i in(0,1)],1)
def fair(P,s):
    from scipy.ndimage import gaussian_filter1d as g1
    Q=resample(P); n=len(Q); A=np.vstack([2*Q[0]-Q[1:min(n,40)][::-1],Q,2*Q[-1]-Q[-min(n,40):-1][::-1]]); k=min(n,40)-1; return resample(g1(A,s,axis=0)[k:k+n])
def carve(P,hw,grade,zs=None,ze=None,cut=1.3,fallk=.9,fmax=520):
    """bench a path into h; returns the 3d path"""
    global h
    from scipy.ndimage import gaussian_filter1d as g1
    z=mc(h,[(P[:,1]-OR)/DX,(P[:,0]-OR)/DX],order=1); z=g1(z,7,mode='nearest'); 
    if zs is not None: z[0]=zs
    if ze is not None: z[-1]=ze
    st=np.r_[0,np.hypot(*np.diff(P,axis=0).T)]*grade; up=z.copy(); dn=z.copy()
    for i in range(1,len(z)): up[i]=min(up[i],up[i-1]+st[i]); dn[i]=max(dn[i],dn[i-1]-st[i])
    for i in range(len(z)-2,-1,-1): up[i]=min(up[i],up[i+1]+st[i+1]); dn[i]=max(dn[i],dn[i+1]-st[i+1])
    z=np.maximum(g1((up+dn)/2,3,mode='nearest'),22)
    T=np.full((N,N),np.nan,np.float32); D=np.full((N,N),1e9,np.float32); R=11
    for (x,y),zz in zip(P,z):
        cx,cy=int((x-OR)/DX),int((y-OR)/DX); s=(slice(cy-R,cy+R+1),slice(cx-R,cx+R+1)); d=np.hypot(XX[s]-x,YY[s]-y); m=d<D[s]; D[s][m]=d[m]; T[s][m]=zz
    dh=np.abs(np.nan_to_num(T)-h); fall=np.clip(90+dh*fallk,120,fmax); w=np.where(D<1e8,1-smooth(hw,hw+fall,D),0); w=np.where((h<4),0,w)
    h=np.where(w>0,h*(1-w)+np.nan_to_num(T)*w,h).astype(np.float32); return np.c_[P,z],D
PATHS={}; RD=np.full((N,N),1e9,np.float32); TD=RD.copy(); t0=time.time()
for a,b in ROADS:
    c=np.where(RD<100,base*.35,base).astype(np.float32); P=route(NODES[a],NODES[b],.16,1.5,c,gf(h,1.5))
    if P is None: print('NO ROUTE',a,b); continue
    P=fair(P,5); zb=lambda n:57. if n in BNODES else None; Q,D=carve(P,120,.2,zs=zb(a),ze=zb(b)); RD=np.minimum(RD,D); PATHS[a,b]=Q
print('roads',time.time()-t0)
for s,n,*_ in TRAILS:
    x,y,z=summit[n]; tc=np.where(RD<100,base*.5,base*(1+.0*h)).astype(np.float32); tc=np.where(TD<330,np.maximum(tc,3),tc).astype(np.float32)
    P=route(NODES[s],(x,y),.27,1.0,tc,gf(h,1.2),True)
    if P is None: print('NO TRAIL',n); continue
    P=fair(P,2); rs=330 if any(v[0]=='windmill' and abs(v[1]-x)<1 for v in MOVE.values()) else 200; P=P[np.hypot(P[:,0]-x,P[:,1]-y)>rs]; Q,D=carve(P,100,.34,zs=57. if s in BNODES else None,ze=z); TD=np.minimum(TD,D); PATHS[s,'^'+n]=Q; g=np.abs(np.diff(Q[:,2]))/32; print(n,'summit',round(z),'trail',len(Q)*32,'max grade %.2f'%g.max())
print('trails',time.time()-t0)
h=np.where(keepw,H0,h)
h=np.where(~wet0&~(ice<0),np.maximum(h,11),h); ed=np.minimum.reduce([XX+31744,27648-XX,YY+27648,31744-YY]); h=np.where((coast<0),np.maximum(-14+coast*.16,-420)*np.clip(ed/2600,0,1),h)
np.savez('g2.npz',h=h.astype(np.float32),RD=RD,TD=TD,B=B,wet0=wet0,base=base); pickle.dump(dict(PATHS=PATHS,MOVE=MOVE,summit=summit,NEWP=NEWP,NODES=NODES),open('g2.pkl','wb')); print('h',h.min(),h.max())
