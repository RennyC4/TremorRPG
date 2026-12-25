import ctypes,sys,time; from layout import *
L=ctypes.CDLL('./sp.so'); F=lambda a:a.ctypes.data_as(ctypes.c_void_p)
def sp(h,U,fx,tal,dx,m,K,dt,it): L.sp(F(h),F(U),F(fx),F(tal),h.shape[0],ctypes.c_float(dx),ctypes.c_float(m),ctypes.c_float(K),ctypes.c_float(dt),it,7)
def thermal(h,fx,tal,dx,it): L.thermal(F(h),F(fx),F(tal),h.shape[0],ctypes.c_float(dx),it)
t0=time.time()
H0=np.load('H0.npy')[:N,:N]; H0=np.nan_to_num(H0,nan=-120.)
wob=(noise(5000,1)*1100+noise(1400,2)*350,noise(5000,3)*1100+noise(1400,4)*350); wr=(noise(2600,5)*420,noise(2600,6)*420)
# land
q=(np.abs((XX+2050)/27700)**5+np.abs((YY-2050)/27700)**5)**.2; coast=(1-q)*27700+noise(6500,11,5)*2300+500
land=coast>0
# uplift
U=np.full((N,N),.16,np.float32)+.12*np.clip(noise(5200,12),-.6,1); PK=np.zeros((N,N),np.float32)
for n,p,w,s in RANGES:
    d,t=seg(p,wob=wob); v=np.clip(1-d/(w*(1+.25*noise(4000,hash(n)%1000 if 0 else sum(map(ord,n))))),0,1); v=v**1.15*s; PK=np.maximum(PK,v)
for n,x,y,r,s in SUMMITS:
    d=np.hypot(XX+wob[0]*.5-x,YY+wob[1]*.5-y)/r; PK=np.maximum(PK,np.clip(1-d*(1+.2*noise(2500,int(abs(x)))),0,1)**.9*s)
skirt=gf(PK,22); U+=10.5*PK**1.1*(1+.45*noise(3400,21,3))+1.0*skirt+.55*np.clip(noise(4200,14,3),0,1)**1.5
np.save('PK.npy',PK)
U*=smooth(0,1800,coast)*.93+.07
# water
W=np.zeros((N,N),bool); bed=np.zeros((N,N),np.float32); rd=np.full((N,N),1e9,np.float32)
for n,p,w in RIVERS:
    d,t=seg(p,wob=wr); d=d-w*(1+.35*noise(1500,sum(map(ord,n)))); rd=np.minimum(rd,d)
for n,x,y,a,b in LAKES:
    d=(np.hypot((XX+wr[0]*.6-x)/a,(YY+wr[1]*.6-y)/b)-1)*min(a,b); rd=np.minimum(rd,d)
ice=np.full((N,N),1e9,np.float32)
for n,x,y,a,b in ICE: ice=np.minimum(ice,(np.hypot((XX+wr[0]*.6-x)/a,(YY+wr[1]*.6-y)/b)-1)*min(a,b))
# old water kept: caldera lake, the E-W river, town pond, falls lake
from scipy.ndimage import label
ow=H0<4; box=(XX>-8300)&(XX<7700)&(YY>-3200)&(YY<15300)|(np.hypot(XX-18300,YY-300)<2500); keepw=ow&box
keepw|=(H0<30)&box&(edt(~keepw)*DX<130)
K=np.zeros((N,N),bool)
for n,x,y,r in KEEP: K|=np.hypot(XX-x,YY-y)<r*(1+.12*noise(900,33))
rivermask=(rd<0)&~K; 
fx=np.zeros((N,N),np.uint8); h=np.where(land,60+40*noise(800,13),-200).astype(np.float32)
RB=np.where(rd<0,np.clip(rd*.45,-190,0)-6,0)
h[~land]=8; fx[~land]=1
h[rivermask]=8; fx[rivermask]=1
h[(ice<0)&~K]=9; fx[(ice<0)&~K]=1
h[keepw|K]=np.maximum(H0,8)[keepw|K]; fx[keepw|K]=1
# talus by region
des=smooth(-1500,1500,-(XX+8800)+noise(3500,41)*1600)*smooth(-900,900,(5900-YY)+noise(3000,42)*900); np.save('des.npy',des)
tal=.8+.35*np.clip(noise(1600,51),-1,1)+.95*np.clip(PK,0,1.2)+.25*des; tal=tal.astype(np.float32)
# multigrid erosion
def run(k,it,h):
    s=slice(k//2,None,k); hh=np.ascontiguousarray(h[s,s]) if k>1 else h; f=np.ascontiguousarray(fx[s,s]);u=np.ascontiguousarray(U[s,s]);t=np.ascontiguousarray(tal[s,s])
    sp(hh,u*DX,f,t,DX*k,.33,1.,.25*k**.0,it) if 0 else sp(hh,(u*DX*k).astype(np.float32),f,t,DX*k,.33,1.0,.6,it); return hh
h4=run(4,200,h); h2=np.where(fx,h,zoom(h4,4,order=1)).astype(np.float32); print('l4',h4.max(),time.time()-t0)
h2b=run(2,70,h2); h1=np.where(fx,h,zoom(h2b,2,order=1)).astype(np.float32); print('l2',h2b.max(),time.time()-t0)
h1=run(1,40,h1); print('l1',h1.max(),time.time()-t0)
thermal(h1,fx,(tal*1.05).astype(np.float32),DX,12)
SB=np.maximum(-14+coast*.16,-420); h1=np.where(~land,SB,h1); h1=np.where(rivermask,RB,h1); h1=np.where(keepw|K,H0,h1).astype(np.float32)
np.savez('g1.npz',h=h1,fx=fx,K=K,keepw=keepw,coast=coast,rd=rd,ice=ice,land=land,H0=H0,PK=PK,des=des); print(np.percentile(h1[land],[1,10,25,50,75,90,99,100]),time.time()-t0)
