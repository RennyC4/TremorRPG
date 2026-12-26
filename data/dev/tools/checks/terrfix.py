"""lower the terrain under the town floors, fit Elderfen's to its paths and walls. Heights only, patched in place."""
import zipfile,struct,re,sys,io,math,numpy as np
sys.argv=[sys.argv[0]]
from mapgeo import *
from roadaudit import cobbles
sys.path.insert(0,R+'dev/tools/grass'); import grass_bake as gb
N=1024; HH=np.full((N+1,N+1),np.nan); LOC={}     # vertex -> list of (block, byte offset)
BL={}; PK={}
for p in('world.pk3','world2.pk3'):
    z=zipfile.ZipFile('orig/'+p)
    for n in z.namelist():
        PK.setdefault(p,[]).append(n); BL[n]=bytearray(z.read(n))
SEC=[]
for n,d in BL.items():
    m=re.search(r'block_([0-9a-f]+)_([0-9a-f]+)\.hms$',n)
    if not m: continue
    bx,by=gb.blockcoord(m[1]),gb.blockcoord(m[2]); fmt=struct.unpack_from('<I',d,4)[0]&0x7fffffff
    for k,o in enumerate(struct.unpack_from('<256I',d,8)):
        if not o: continue
        sx=bx*16+k%16; sy=by*16+k//16; fl=struct.unpack_from('<I',d,o)[0]
        if fmt==1: ho=o+4+128+64*64*4
        else: ho=o+4 if fl&4 else None
        i0=(sx+32)*16; j0=(sy+32)*16; SEC.append((n,fmt,o,ho,i0,j0,fl))
        if ho is None: HH[j0:j0+17,i0:i0+17]=struct.unpack_from('<f',d,o+4)[0]; continue
        HH[j0:j0+17,i0:i0+17]=np.frombuffer(bytes(d[ho:ho+17*17*4]),'<f4').reshape(17,17)
H1=HH.copy(); X=-32768+64*np.arange(N+1); XX,YY=np.meshgrid(X,X)
def bil(A,x,y):
    u=(np.asarray(x,float)+32768)/64;v=(np.asarray(y,float)+32768)/64;i=u.astype(int);j=v.astype(int);a=u-i;b=v-j
    return (A[j,i]*(1-a)+A[j,i+1]*a)*(1-b)+(A[j+1,i]*(1-a)+A[j+1,i+1]*a)*b
if __name__=='__main__':
    # ---- walled towns: a 12-gon, corners at radius 1205
    for nme,o,z in(('dunewatch',(-17664,-10240),70+16),('frosthaven',(15104,14080),230+16)):
        x,y=XX-o[0],YY-o[1]; ang=[-math.pi/2+math.pi/6*k for k in range(12)]; d=np.max([x*math.cos(a)+y*math.sin(a) for a in ang],0)
        k=(d<1184)&(H1>z-30); H1[k]=z-30; print(nme,'lowered',k.sum())
        g=np.arange(-1160,1161,16); gx,gy=np.meshgrid(g,g); dd=np.max([gx*math.cos(a)+gy*math.sin(a) for a in ang],0); s=dd<1142; t=bil(H1,gx[s]+o[0],gy[s]+o[1])-z; print('  terrain above floor inside:',(t>-2).sum(),'max',t.max())
        # a last few cells at the foot of the wall
        for _ in range(60):
            t=bil(H1,gx[s]+o[0],gy[s]+o[1])-z; b=t>-3
            if not b.any(): break
            for px,py,e in zip(gx[s][b]+o[0],gy[s][b]+o[1],t[b]):
                i=int((px+32768)//64);j=int((py+32768)//64); q=np.unravel_index(np.argmax(H1[j:j+2,i:i+2]),(2,2)); H1[j+q[0],i+q[1]]-=max(4,e*.5)
        t=bil(H1,gx[s]+o[0],gy[s]+o[1])-z; print('  after:',(t>-2).sum())
    # ---- summits: a small level top under the cairn and its wind wall. The trail itself keeps its slope
    PATH=np.load('path.npy') if os.path.exists('path.npy') else np.zeros((4096,4096)); far=np.zeros(H1.shape,bool)
    for n,o,a in placements():
        if n!='summit': continue
        d=np.hypot(XX-o[0],YY-o[1]); j,i=np.nonzero(d<330)
        for J_,I_ in zip(j,i):
            r=d[J_,I_]; want=o[2]-6 if r<170 else o[2]-6-(r-170)*.75
            onp=PATH[min(4095,J_*4),min(4095,I_*4)]>.4 and r>120
            if H1[J_,I_]<want and not onp: H1[J_,I_]=want
        t=[float(bil(H1,o[0]+108*math.cos(q),o[1]+108*math.sin(q))-o[2]) for q in np.arange(24)*math.pi/12]; print('summit',o.astype(int).tolist(),'ground at the wall, lowest',round(min(t)))
    # ---- Elderfen: paths and wall feet; mill foundation
    WIN=((np.abs(XX+2194)<2600)&(np.abs(YY+2600)<3200))
    def fit(o,up,lo_,hi_,it=1600):
        """samples: (x,y,min,max) world heights the ground has to keep between"""
        P=np.array(up,float); u=(P[:,0]+32768)/64;v=(P[:,1]+32768)/64;i=u.astype(int);j=v.astype(int);a=u-i;b=v-j; W=np.stack([(1-a)*(1-b),a*(1-b),(1-a)*b,a*b],1); J=np.stack([j,j,j+1,j+1],1); I=np.stack([i,i+1,i,i+1],1); n2=(W**2).sum(1); own_=0
        # the smallest change (least squares, plus a little smoothness of the change) that satisfies every sample
        import osqp,scipy.sparse as sp
        key=J*(N+1)+I; V,inv=np.unique(key,return_inverse=True); inv=inv.reshape(key.shape); n=len(V); m=len(P)
        A=sp.csc_matrix((W.ravel(),(np.repeat(np.arange(m),4),inv.ravel())),(m,n)); h0=HH.ravel()[V]
        L=[]; pos={v:k for k,v in enumerate(V)}
        for v,k in pos.items():
            for d in(1,N+1):
                if v+d in pos: L.append((k,pos[v+d]))
        L=np.array(L); G=sp.csc_matrix((np.r_[np.ones(len(L)),-np.ones(len(L))],(np.r_[np.arange(len(L)),np.arange(len(L))],np.r_[L[:,0],L[:,1]])),(len(L),n))
        # minimise |d|^2 + 2|Gd|^2 + 400*slack^2,  l <= A(h0+d)+slack <= u
        Pq=sp.block_diag([sp.eye(n)+2*G.T@G,400*sp.eye(m)],format='csc'); Aq=sp.hstack([A,sp.eye(m)],format='csc'); q=osqp.OSQP(); q.setup(Pq*2,np.zeros(n+m),Aq,P[:,2]-A@h0,P[:,3]-A@h0,verbose=False,eps_abs=.01,eps_rel=1e-4,max_iter=20000); r_=q.solve(); print('  ',r_.info.status); H1.ravel()[V]=h0+r_.x[:n]; _=r_.info.iter; print('   largest change',np.abs(r_.x[:n]).max().round(1))
        t=(H1[J,I]*W).sum(1); e=np.where(t<P[:,2],P[:,2]-t,np.where(t>P[:,3],t-P[:,3],0)); print('  samples',len(P),'violations >1:',(e>1).sum(),'max',e.max().round(1),'iterations',_)
    from matplotlib.path import Path
    B,E,C=load('town1'); O=np.array((-2194,-2046,60)); S=[]; V0=H1.copy()
    for z,q in cobbles(B):
        mn,mx=q.min(0)-9,q.max(0)+9; P=Path(q); c=q.mean(0)
        for x in np.arange(mn[0],mx[0]+1,8):
            for y in np.arange(mn[1],mx[1]+1,8):
                ins=P.contains_point((x,y)); near=ins or P.contains_point((x,y),radius=10) or P.contains_point((x,y),radius=-10)
                if near: S.append((x+O[0],y+O[1],z+O[2]-8,z+O[2]-(3 if ins else 1.5)))
    # walls that end in the open
    for b in B:
        if b['kv'].get('classname')=='func_illusionary' or b['mn'][2]>4 or b['mx'][2]<10: continue
        if max(b['mx'][:2]-b['mn'][:2])<20 or set(b['tex'])&{'tr_cobble'}: continue
        v=np.unique(b['V'][b['V'][:,2]<b['mn'][2]+1][:,:2],axis=0)
        if len(v)<3: continue
        from scipy.spatial import ConvexHull
        v=v[ConvexHull(v).vertices]; c=v.mean(0)
        for i in range(len(v)):
            a,e=v[i],v[(i+1)%len(v)]; L=np.linalg.norm(e-a)
            for t in np.arange(0,1.001,16/max(L,16)): p=a+(e-a)*t; S.append((p[0]+O[0],p[1]+O[1],b['mn'][2]+O[2]+1.5,(b['mx'][2]-1.5+O[2]) if b['mx'][2]<40 else 1e4))
        if b['mx'][2]<40:       # a floor: the ground stays under it
            for x in np.arange(b['mn'][0]+4,b['mx'][0],16):
                for y in np.arange(b['mn'][1]+4,b['mx'][1],16):
                    if (b['N'][:,:2]@(x,y)<=b['D']-b['N'][:,2]*(b['mx'][2]-.5)).all(): S.append((x+O[0],y+O[1],b['mn'][2]+O[2]+1,b['mx'][2]+O[2]-3))
    print('town1'); fit(O,S,0,0)
    B,E,C=load('mill'); O=np.array((-2142,-4028,70)); S=[]
    for x0,y0,x1,y1,l,h in((-336,-376,-80,472,-7,-1.2),(72,208,408,480,-7,-1.2),(80,-152,96,-136,-6,20),(80,-376,96,-360,-6,20)):
        for x in np.arange(x0,x1+1,8):
            for y in np.arange(y0,y1+1,8): S.append((x+O[0],y+O[1],l+O[2],h+O[2]))
    print('mill'); fit(O,S,0,0)
    ch=np.abs(H1-HH)>.01; print('vertices changed',ch.sum(),'max change',np.nanmax(np.abs(H1-HH)))
    # ---- write back
    for n,fmt,o,ho,i0,j0,fl in SEC:
        c=ch[j0:j0+17,i0:i0+17]
        if not c.any(): continue
        assert ho is not None
        h=H1[j0:j0+17,i0:i0+17].astype('<f4'); BL[n][ho:ho+17*17*4]=h.tobytes()
        if fmt==1: struct.pack_into('<ff',BL[n],ho+17*17*4+8,float(h.min()),float(h.max()))
    for p,L in PK.items():
        zi=zipfile.ZipFile('orig/'+p)
        with zipfile.ZipFile(R+p,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
            for n in L: (lambda q:z.writestr(q,bytes(BL[n]),compress_type=zipfile.ZIP_DEFLATED,compresslevel=6))(zipfile.ZipInfo(n,zi.getinfo(n).date_time))
        print(p,os.path.getsize(R+p),'same' if all(zi.read(n)==bytes(BL[n]) for n in L) else 'changed')
    np.save('H1.npy',H1)
