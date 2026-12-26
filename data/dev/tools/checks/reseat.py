"""Nothing floats, nothing grows in a rock, nothing stands on a road, no monster within 2500 of a bonfire (2026-12-26).
Reads the .ent files at git HEAD, writes the fixed ones. Only origins (and a few yaws) change; what can't be seated is removed."""
import subprocess,collections
from mapgeo import *
import mapgeo
from models_audit import pieces,comps,gap
sys.path.insert(0,R+'dev/tools/grass'); import grass_bake as gb
from scipy.spatial import cKDTree
E_=R+'area_ents/elderfen/'; HEAD=lambda f:subprocess.run(['git','-C',R,'show','HEAD:data/area_ents/elderfen/'+f],capture_output=True).stdout.decode('latin1').replace('\r','')
rng=np.random.default_rng(77); log=collections.Counter()
# ---- paths painted on the ground, 16 unit raster
if os.path.exists('path.npy'): PATH=np.load('path.npy')
else:
    S,_=gb.load_sections(gb.DataFS(R[:-1]),'world',1024); PATH=np.zeros((4096,4096),np.float32)
    for (sx,sy),s in S.items():
        for i,t in enumerate(s.texname):
            if t in('dirt','tr_scree','tr_snowpath','desert_rock'): j0=(sy+32)*64;i0=(sx+32)*64; PATH[j0:j0+64,i0:i0+64]+=np.clip(s.weights[i],0,1)
    np.save('path.npy',PATH)
def path(x,y): return float(PATH[min(4095,max(0,int((y+32768)/16))),min(4095,max(0,int((x+32768)/16)))])
gy,gx=np.gradient(H,64.); SL=np.hypot(gx,gy)
def slope(x,y): return float(SL[min(1023,max(0,int(round((y+32768)/64)))),min(1023,max(0,int(round((x+32768)/64))))])
T=lambda x,y:float(terr(x,y))
BK=re.compile(r'\{([^{}]*)\}')
class F:
    def __init__(s,f): s.f=f; s.t=HEAD(f); s.L=[[m.start(),m.end(),m[0],kvre(re.sub(r'//[^\n]*','',m[1]))] for m in BK.finditer(s.t)]
    def org(s,i): return np.array([float(q) for q in s.L[i][3]['origin'].split()])
    def put(s,i,o,yaw=None):
        o=' '.join(str(int(round(v))) for v in o); s.L[i][2]=re.sub(r'("?\borigin"?\s+")[^"]*(")',lambda m:m[1]+o+m[2],s.L[i][2],count=1); s.L[i][3]['origin']=o
        if yaw is not None: a=s.L[i][3].get('angles','0 0 0').split(); a[1]=str(int(round(yaw))%360); a=' '.join(a); s.L[i][2]=re.sub(r'("?\bangles"?\s+")[^"]*(")',lambda m:m[1]+a+m[2],s.L[i][2],count=1); s.L[i][3]['angles']=a
    def drop(s,i): s.L[i][2]=''
    def save(s):
        o='';p=0
        for a,b,t,_ in s.L: o+=s.t[p:a]+t; p=b
        open(E_+s.f,'w',newline='\n',encoding='latin1').write(o+s.t[p:])
D,ST,TR,MO,MI,BF,FI=[F(f) for f in('decor.ent','structs.ent','trees.ent','monsters.ent','mining.ent','bonfires.ent','fish.ent')]
# ---- town furniture that stood on the streets (positions local to the town)
def mv(f,cls,old,new):
    for i in range(len(f.L)):
        e=f.L[i][3]
        if e.get('origin')==old: f.put(i,new); log['town prop moved']+=1; return
    raise SystemExit('not found '+old)
dw=lambda x,y,z:(-17664+x,-10240+y,z); fh=lambda x,y,z:(15104+x,14080+y,z)
mv(BF,'',"-17664 -10640 166",dw(150,-420,166)); mv(BF,'',"15104 13680 326",fh(150,-420,326))
mv(D,'','-17144 -9810 86',dw(555,300,86)); mv(D,'','15624 14510 246',fh(545,320,246))
# the far Sunscar fire burned right above the Sunken Vault, 1300 units from its marauders: the camp moves, not the cave
def movecamp(old):
    i=[k for k in range(len(BF.L)) if BF.L[k][3].get('origin')==old][0]; o=BF.org(i); cv=[MO.org(k) for k in range(len(MO.L))]; cv=np.array([c for c in cv if c[2]<T(c[0],c[1])-90]); CAMP=[k for k in range(len(D.L)) if 'origin' in D.L[k][3] and D.L[k][3].get('classname')!='set_prop' and math.hypot(*(D.org(k)[:2]-o[:2]))<420 and abs(D.org(k)[2]-T(*D.org(k)[:2]))<90 and os.path.basename(D.L[k][3].get('model','barrel.glb')) in('barrel.glb','lantern.glb','table1.glb','chair1.glb','prop_crate.glb','bed.glb')]
    for r in range(0,5000,60):
        for q in range(36):
            t=q*math.pi/18; x,y=o[0]+r*math.cos(t),o[1]+r*math.sin(t)
            if abs(x)>30500 or abs(y)>30500 or T(x,y)<25 or max(slope(x+u,y+v) for u in(-128,0,128) for v in(-128,0,128))>.42 or path(x,y)>.3: continue
            if np.hypot(cv[:,0]-x,cv[:,1]-y).min()<2620: continue
            d=np.array((x,y))-o[:2]; BF.put(i,(x,y,T(x,y)+10)); print('camp moved',r,(round(x),round(y),round(T(x,y))),'props',len(CAMP))
            for k in CAMP: p=D.org(k); X,Y=p[0]+d[0],p[1]+d[1]; D.put(k,(X,Y,p[2]-T(p[0],p[1])+T(X,Y)))
            return
movecamp('-24726 -21200 459')
# ---- solid brushes of everything that is placed
SOL=[]     # (prop index, world aabb, N, D, origin, yaw)
KEYS=('rocks1','crag_sand','crag_snow')
def solids(n,o,a):
    t=math.radians(a); M_=np.array([[math.cos(t),math.sin(t),0],[-math.sin(t),math.cos(t),0],[0,0,1.]])
    r=[]
    for b in load(n)[0]:
        if b['kv'].get('classname')=='func_illusionary': continue
        W=b['V']@M_+o; N=b['N']@M_; r.append((W.min(0),W.max(0),N,b['D']+N@o))
    return r
class Sol:
    def __init__(s): s.B=[]; s.g=collections.defaultdict(list); s.dead=set()
    def add(s,n,o,a):
        ids=[]
        for b in solids(n,o,a):
            k=len(s.B); s.B.append(b); ids.append(k)
            for i in range(int(b[0][0]//256),int(b[1][0]//256)+1):
                for j in range(int(b[0][1]//256),int(b[1][1]//256)+1): s.g[i,j].append(k)
        return ids
    def hit(s,p,q):
        p=np.asarray(p,float)
        for i in {int((p[0]-q)//256),int((p[0]+q)//256)}:
            for j in {int((p[1]-q)//256),int((p[1]+q)//256)}:
                for k in s.g.get((i,j),()):
                    if k in s.dead: continue
                    mn,mx,N,D_=s.B[k]
                    if (p>mn-q).all() and (p<mx+q).all() and (N@p<=D_+q).all(): return True
        return False
S0=Sol(); BIG=[]
for f in(ST,D):
    for i,(_,_,_,e) in enumerate(f.L):
        if e.get('classname')=='set_prop':
            n=os.path.basename(e['model'])[:-4]
            if n in KEYS: continue
            o=f.org(i); a=float(e.get('angles','0 0 0').split()[1]); S0.add(n,o,a); B=load(n)[0]; mn=np.min([b['mn'] for b in B],0); mx=np.max([b['mx'] for b in B],0); BIG.append((o[0],o[1],float(np.hypot(*np.maximum(np.abs(mn[:2]),np.abs(mx[:2])))),o[2]+mx[2],n))
S0.add('enter_dun1',np.array((-2096,8145,458.)),0); BIG.append((-2096,8145,700,2000,'enter_dun1'))
def nearbig(x,y,pad): return any(math.hypot(x-a,y-b)<r*(.8 if n not in('town1','dunewatch','frosthaven') else 1.)+pad for a,b,r,_,n in BIG if 'isle' not in n and 'aetherion' not in n)
# things a boulder may not land on
PT=[]
for f in(TR,MO,MI,BF): PT+=[f.org(i)[:2] for i in range(len(f.L)) if 'origin' in f.L[i][3]]
for i,(_,_,_,e) in enumerate(D.L):
    if e.get('classname')!='set_prop' and 'origin' in e: PT.append(D.org(i)[:2])
PT=cKDTree(np.array(PT))
# ================================================================ boulders
SEC_=None
def biome(x,y): return 2 if y>4000 and x>7000 or T(x,y)>2600 else 1 if x<-9500 and y<1500 else 0
class Rk:
    def __init__(s,n):
        B=[b for b in load(n)[0] if b['kv'].get('classname')!='func_illusionary' and 'tr_snow' not in b['tex']]; s.n=n      # snow caps rest on the rocks
        root=170 if n!='rocks1' else 0; s.b=[]
        for b in B:
            V=b['V']; lo=V[V[:,2]<b['mn'][2]+ (4 if n=='rocks1' else 60)]; hh=b['mx'][2]-max(b['mn'][2],-70); lo=lo+(0,0,max(0,(root if (b['mx']-b['mn'])[0]>70 else root-50)-40)); s.b.append((lo,V[:,:2].mean(0),b['mx'][2],hh,(b['mx']-b['mn'])[0]))
        s.big=[k for k,x in enumerate(s.b) if x[4]>150 or n=='rocks1']; s.V=np.concatenate([b['V'] for b in B])
    def seat(s,x,y,a,zwant):
        """highest z (<= zwant) at which no rock shows its underside; and how well it stands out"""
        t=math.radians(a); M_=np.array([[math.cos(t),math.sin(t),0],[-math.sin(t),math.cos(t),0],[0,0,1.]]); z=zwant
        for lo,c,*_ in s.b: W=lo@M_; z=min(z,float((terr(W[:,0]+x,W[:,1]+y)-W[:,2]).min())-2)
        up=[]
        for k in s.big: lo,c,top,hh,_=s.b[k]; C=np.r_[c,0]@M_; up.append((z+top-T(x+C[0],y+C[1]))/hh)
        return z,min(up),max(up)
    def onpath(s,x,y,a):
        t=math.radians(a); W=s.V@np.array([[math.cos(t),math.sin(t),0],[-math.sin(t),math.cos(t),0],[0,0,1.]]); return max(path(x+p[0],y+p[1]) for p in W[::3])
RK={n:Rk(n) for n in KEYS}; SR=Sol(); kept=[]; RL=[]
for i,(_,_,_,e) in enumerate(D.L):
    if e.get('classname')!='set_prop': continue
    n=os.path.basename(e['model'])[:-4]
    if n in KEYS: RL.append((i,n))
for i,n in RL:
    k=RK[n]; o=D.org(i); a0=0. if n=='rocks1' else float(D.L[i][3].get('angles','0 0 0').split()[1]); base=T(o[0],o[1])
    zw=min(o[2],base+40) if n=='rocks1' else o[2]
    z,lo,hi=k.seat(o[0],o[1],a0,zw)
    if z>o[2]-1.5 or (z>o[2]-60 and lo>.12 and hi>.35):
        if z<o[2]-1.5: D.put(i,(o[0],o[1],z)); log[n+' lowered']+=1
        else: log[n+' fine']+=1
        f=(o[0],o[1],min(z,o[2]),a0)
    else:
        f=None
        for r in range(0,3600,90):
            m_=1 if r==0 else max(12,int(r/45)); 
            for q in range(m_):
                t=q*2*math.pi/m_+r*.013; x,y=o[0]+r*math.cos(t),o[1]+r*math.sin(t)
                if abs(x)>31500 or abs(y)>31500 or T(x,y)<20: continue
                if r and (slope(x,y)>(.95 if n=='crag_snow' else .75) or (n!='rocks1' and T(x,y)<40) or biome(x,y)!=biome(o[0],o[1]) or nearbig(x,y,420) or any(math.hypot(x-u,y-v)<620 for u,v in kept)): continue
                for a in([0.] if n=='rocks1' else [a0+w for w in range(0,360,45)]):
                    zz,lo,hi=k.seat(x,y,a,T(x,y)+(-10 if n=='rocks1' else -6))
                    if lo<.22 or hi<.42: continue
                    if r:
                        if k.onpath(x,y,a)>.35 or len(PT.query_ball_point((x,y),330))>0: continue
                    f=(x,y,zz,a); break
                if f: break
            if f: break
        if f is None: D.drop(i); log[n+' removed']+=1; continue
        D.put(i,f[:3],None if n=='rocks1' else f[3]); log[n+' moved']+=1
    kept.append(f[:2]); SR.add(n,np.array(f[:3]),f[3])
inside=lambda x,y,z,q:S0.hit((x,y,z),q) or SR.hit((x,y,z),q)
# ================================================================ scenery models, trees, ore, chests
PLANT={'reeds':16,'fern':18,'flowers1':16,'flowers2':16,'drygrass':16,'shrub_dry':18,'cactus1':14,'cactus2':14,'cactus3':20,'palm1':16,'palm2':16,'palm3':16,'pine_small':16,'ice_crystals':30,'bones_small':20,'bones_giant':30}
def clear(x,y,q,lift=12): z=T(x,y); return not inside(x,y,z+lift,q) and not inside(x,y,z+lift+26,q*.8)
allm=[]
def find(x,y,q,test,far=700,minr=0,wet=None):
    for r in range(minr,far,24):
        for k in range(1 if r==0 else 16):
            t=k*math.pi/8+r*.02; X,Y=x+r*math.cos(t),y+r*math.sin(t)
            if clear(X,Y,q) and test(X,Y): return X,Y
    return None
for i,(_,_,_,e) in enumerate(D.L):
    c=e.get('classname')
    if c not in('misc_model','misc_barrel','set_chest') or 'origin' not in e: continue
    m=os.path.basename(e.get('model','')) if c=='misc_model' else 'barrel.glb' if c=='misc_barrel' else 'chest.glb'; n=m[:-4]; o=D.org(i); t=T(o[0],o[1]); sc=float(e.get('scale',1)); A=[float(v) for v in e.get('angles','0 0 0').split()]
    if o[2]<t-90 or n.startswith('sign_'): continue          # caves; signposts were placed clear of everything
    if n in PLANT:
        q=PLANT[n]*max(sc,.8); hgt=max(p[:,2].max() for p in comps(m))*sc; lim=.22*hgt+4; bad=not clear(o[0],o[1],q)
        g=gap(m,o,A[1],sc)
        if not bad and g<=1.5: continue
        if not bad and g+1<=lim: D.put(i,(o[0],o[1],o[2]-g-1)); log['plant sunk '+n]+=1; continue
        low=T(o[0],o[1]); 
        def ok(X,Y):
            if n=='reeds' and T(X,Y)>60 or T(X,Y)<5: return False
            if path(X,Y)>.45 and path(o[0],o[1])<=.45: return False
            return gap(m,(X,Y,T(X,Y)-2),A[1],sc)<=lim-1
        p=find(o[0],o[1],q+6,ok)
        if p is None: D.drop(i); log['plant removed '+n]+=1; continue
        g=gap(m,(*p,T(*p)-2),A[1],sc); D.put(i,(*p,T(*p)-2-max(0,g+1))); log['plant moved '+n+(' (was in rock)' if bad else ' (floated)')]+=1
    elif n in('barrel','prop_crate','table1','chest','treasure_chest','prop_anvil','prop_cauldron','prop_dummy','prop_weaponstand','lantern','chair1'):
        P=np.concatenate(comps(m)); lo=P[:,2].min()*sc; bz=o[2]+lo
        if inside(o[0],o[1],bz-4,0): continue           # on a floor or a platform
        W=xf(P[P[:,2]<P[:,2].min()+3]*sc,o,A[1]); G=terr(W[:,0],W[:,1]); g=float((W[:,2]-G).max())
        if n=='lantern' and g>9: continue               # on a table or a post
        if inside(o[0],o[1],o[2]+16,2) or not clear(o[0],o[1],10):
            p=find(o[0],o[1],22,lambda X,Y:slope(X,Y)<.4 and path(X,Y)<.45)
            if p: o=np.array((*p,0.)); W=xf(P[P[:,2]<P[:,2].min()+3]*sc,o,A[1]); G=terr(W[:,0],W[:,1]); D.put(i,(o[0],o[1],G.min()-lo+.5)); log['prop out of rock '+n]+=1; continue
        if g>2.5: D.put(i,(o[0],o[1],float(G.min())-lo+.6)); log['prop lowered '+n]+=1
for i,(_,_,_,e) in enumerate(TR.L):
    o=TR.org(i); 
    if o[2]<T(o[0],o[1])-90: continue
    if clear(o[0],o[1],20): continue
    lv=e.get('level'); s0=float(o[2])
    p=find(o[0],o[1],34,lambda X,Y:slope(X,Y)<.85 and path(X,Y)<.4 and T(X,Y)>14,900)
    if p is None: TR.drop(i); log['tree removed']+=1
    else: TR.put(i,(*p,T(*p))); log['tree out of rock/wall']+=1
for i,(_,_,_,e) in enumerate(MI.L):
    o=MI.org(i); t=T(o[0],o[1])
    if o[2]<t-90: continue
    if inside(o[0],o[1],t+26,-6):
        p=find(o[0],o[1],14,lambda X,Y:slope(X,Y)<1. and path(X,Y)<.45,500)
        if p: MI.put(i,(*p,T(*p)+(o[2]-t if abs(o[2]-t)<40 else 10))); log['ore out of rock']+=1
# ================================================================ bonfires: no monster within 2500 (plus how far it wanders)
FIRE=np.array([BF.org(i)[:2] for i in range(len(BF.L)) if 'origin' in BF.L[i][3]]); FZ=np.array([BF.org(i)[2] for i in range(len(BF.L))])
fd=lambda x,y:float(np.hypot(FIRE[:,0]-x,FIRE[:,1]-y).min())
MP=[MO.org(i) for i in range(len(MO.L))]; pos=[tuple(p[:2]) for p in MP]; todo=[]
for i,o in enumerate(MP):
    if fd(o[0],o[1])<2500+40: todo.append(i)
near0=sum(fd(o[0],o[1])<2500 for o in MP); cave=[i for i in todo if MP[i][2]<T(*MP[i][:2])-90]; print('monsters',len(MP),'within 2500 of a bonfire',near0,'of them in caves',len(cave),[ (MO.L[i][3].get('displayname'),MP[i].astype(int).tolist(),round(fd(*MP[i][:2]))) for i in cave][:8])
def okm(x,y,i):
    if abs(x)>30800 or abs(y)>30800 or T(x,y)<20 or slope(x,y)>.5 or path(x,y)>.5: return False
    if fd(x,y)<2500+float(MO.L[i][3].get('ai_move_dist',256) or 256)+40: return False
    if any(math.hypot(x-a,y-b)<r+200 for a,b,r,_,n in BIG if n in('town1','dunewatch','frosthaven','mill')): return False
    if any((x-a)**2+(y-b)**2<190**2 for k,(a,b) in enumerate(pos) if k!=i): return False
    return clear(x,y,34,30)
for i in sorted(todo,key=lambda i:-fd(*pos[i])):
    if i in cave: continue
    x,y=pos[i]; best=None
    for r in range(0,5200,90):
        n=1 if r==0 else max(12,int(2*math.pi*r/260))
        for k in range(n):
            t=2*math.pi*(k+.37*(r%7))/n; X,Y=x+r*math.cos(t),y+r*math.sin(t)
            if fd(X,Y)>2500 and okm(X,Y,i): best=(X,Y); break
        if best: break
    if best is None: print('no place for',MO.L[i][3].get('displayname'),x,y); MO.drop(i); log['monster removed']+=1; continue
    z=max(T(best[0]+a,best[1]+b) for a in(-16,0,16) for b in(-16,0,16))+34; pos[i]=best; MO.put(i,(*best,z)); log['monster moved away from a bonfire']+=1
# monsters stuck in a boulder
for i,(_,_,b_,e) in enumerate(MO.L):
    if not b_: continue
    o=MO.org(i); t=T(o[0],o[1])
    if o[2]<t-90 or clear(o[0],o[1],18,30): continue
    p=find(o[0],o[1],36,lambda X,Y:slope(X,Y)<.5 and T(X,Y)>14 and fd(X,Y)>2500,900)
    if p: MO.put(i,(*p,max(T(p[0]+a,p[1]+b) for a in(-16,16) for b in(-16,16))+34)); log['monster out of rock']+=1
for f in(D,TR,MO,MI,BF): f.save()
for k,v in sorted(log.items()): print(f'{v:5d} {k}')
