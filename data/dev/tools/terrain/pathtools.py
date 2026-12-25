import ctypes; from layout import *; from scipy.ndimage import map_coordinates as mc
L=ctypes.CDLL('./sp.so'); F=lambda a:a.ctypes.data_as(ctypes.c_void_p)
cell=lambda x,y:(int(round((x-OR)/DX)),int(round((y-OR)/DX)))
h=None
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
