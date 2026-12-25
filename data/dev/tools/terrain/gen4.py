"""entities: move everything onto the new ground, forests, desert, snow, signs, caves, rewards"""
import re,os,math,pickle,json; from layout import *; from roads import *; from scipy.spatial import cKDTree
import mdl
from PIL import Image,ImageDraw,ImageFont
SRC='/home/claude/repo/r/data/area_ents/elderfen/'; UP='/mnt/user-data/uploads/TremorRPG/data/area_ents/elderfen/'; OUT='/home/claude/deliver/data/'; OE=OUT+'area_ents/elderfen/'
H=np.load('H.npy'); H0=np.load('g1.npz')['H0']; g=np.load('g3.npz'); g1=np.load('g1.npz'); RD=g['RD'];TD=g['TD'];B=g['B']; P=pickle.load(open('g3.pkl','rb')); MOVE,summit,PATHS,NEWP,NODES=[P[k] for k in('MOVE','summit','PATHS','NEWP','NODES')]; CV=pickle.load(open('caves.pkl','rb')); CAVES=CV['CAVES']
snowR=np.load('snowR.npy'); oas=np.load('oas.npy'); des=g1['des']; PK=g1['PK']; ice=g1['ice']; rng=np.random.default_rng(2612)
def gz(A,x,y):
    u=(x-OR)/DX;v=(y-OR)/DX;i,j=int(u),int(v);a,b=u-i,v-j; h00,h10,h01,h11=[float(q) for q in(A[j,i],A[j,i+1],A[j+1,i],A[j+1,i+1])]
    if abs(h00-h11)<abs(h10-h01): return h00+a*(h10-h00)+b*(h11-h10) if a>=b else h00+b*(h01-h00)+a*(h11-h01)
    return h00+a*(h10-h00)+b*(h01-h00) if a+b<=1 else h11+(1-a)*(h01-h11)+(1-b)*(h10-h11)
G=lambda x,y:gz(H,x,y)
gy,gx=np.gradient(H,DX); SL=np.hypot(gx,gy); at=lambda A,x,y:float(A[min(N-1,max(0,int(round((y-OR)/DX)))),min(N-1,max(0,int(round((x-OR)/DX))))])
wetd=edt(H>=4)*DX   # land: distance to water
PR=cKDTree(np.array([(v[1],v[2]) for v in MOVE.values()])); PRr=np.array([{'windmill':260,'sr_house':330,'sr_ruins':560,'vista_arch':700,'vista_spires':620,'vista_tree':520,'stonering':340,'obelisk':470,'icespires':160}[v[0]] for v in MOVE.values()])
mouths=cKDTree(np.array([c[k][:2] for c in CAVES for k in('mouth','mouth2') if k in c]))
def bad(x,y,sl=.55,rd=150,td=110,pr=1.,wet=14):
    if abs(x)>31000 or abs(y)>31000: return 9
    b=0
    if G(x,y)<wet: b+=3
    if at(SL,x,y)>sl: b+=1+at(SL,x,y)
    if at(RD,x,y)<rd: b+=1
    if at(TD,x,y)<td: b+=1
    d,i=PR.query((x,y))
    if d<PRr[i]*pr: b+=1.5
    if mouths.query((x,y))[0]<420: b+=1
    return b
def blocks(t): return re.finditer(r'\{([^{}]*)\}',t)
kv=lambda s:dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"',s))
fmt=lambda v:' '.join(str(int(round(q))) for q in v)
def setorg(b,o): return re.sub(r'("?origin"?\s+")[^"]*(")',lambda m:m[1]+fmt(o)+m[2],b)
ORG=lambda e:[float(q) for q in e['origin'].split()]
log={}
def settle(items,rad,**k):
    """items: list of (x,y). groups closer than rad move together to the nearest good ground -> list of new (x,y)"""
    X=np.array(items,float); par=list(range(len(X)))
    def f(a):
        while par[a]!=a: par[a]=par[par[a]]; a=par[a]
        return a
    for a,b in cKDTree(X).query_pairs(rad): par[f(a)]=f(b)
    out=X.copy(); grp={}
    for i in range(len(X)): grp.setdefault(f(i),[]).append(i)
    mv=0
    for m in grp.values():
        fixed=[i for i in m if at(B,*X[i])>.85]
        if fixed and len(fixed)>=len(m)*.5: continue
        best=None
        for r in list(range(0,3300,130)):
            for q in range(1 if r==0 else 12):
                a=q*math.pi/6+r*.01; d=(r*math.cos(a),r*math.sin(a)); s=np.mean([bad(X[i][0]+d[0],X[i][1]+d[1],**k) for i in m])+r*.00035
                if best is None or s<best[0]: best=(s,d)
            if best and best[0]<r*.00035+.25: break
        mv+=best[1]!=(0.,0.); 
        for i in m: 
            out[i]=X[i]+best[1]
            if bad(*out[i],**k)>1:   # a straggler: nudge it alone
                for r in range(60,900,60):
                    c=[(bad(out[i][0]+r*math.cos(a),out[i][1]+r*math.sin(a),**k),a) for a in np.arange(12)*math.pi/6]; s,a=min(c)
                    if s<.6: out[i]+=(r*math.cos(a),r*math.sin(a)); break
    return out,mv,len(grp)
def reseat(fn,src,rad,k,zf,skip=lambda e:False):
    t=open(src).read(); L=[(m,kv(m[1])) for m in blocks(t)]; idx=[i for i,(m,e) in enumerate(L) if 'origin' in e and not skip(e) and at(B,*ORG(e)[:2])<=.98]
    new,mv,ng=settle([ORG(L[i][1])[:2] for i in idx],rad,**k) if idx else ([],0,0); N_={i:n for i,n in zip(idx,new)}; o='';p=0
    for i,(m,e) in enumerate(L):
        o+=t[p:m.start()]; p=m.end(); b=m[0]
        if i in N_: x,y=N_[i]; b=setorg(b,(x,y,zf(e,x,y)))
        o+=b
    print(fn,'entities',len(L),'reseated',len(idx),'groups moved',mv,'/',ng); return o+t[p:]
os.makedirs(OE,exist_ok=True); W=lambda f,t:open(OE+f,'w',newline='\n').write(t)
top=lambda x,y,r=20:max(G(x+a,y+b) for a in(-r,0,r) for b in(-r,0,r))
# ---------------- structs
t=open(SRC+'structs.ent').read(); o='';p=0; new_=set()
for m in blocks(t):
    e=kv(m[1]); o+=t[p:m.start()]; p=m.end(); b=m[0]
    if 'origin' in e:
        O=e['origin']; x,y,z=ORG(e)
        if O in MOVE: b=setorg(b,MOVE[O][1:4])
        elif O=='17600 -3400 1200': b=setorg(b,(21880,-1970,1200)).replace('vista_isle1.bsp','vista_isle1b.bsp')     # its fall lands in the Reach Mouth
        elif 'vista_isle3' in e.get('model',''): b=setorg(b,(-21600,17202,1500))     # both falls land in the Highland Tarn
        elif 'vista_isle' in e.get('model','') : 
            r=[G(x+a,y+c) for a in(-600,0,600) for c in(-600,0,600)]; b=setorg(b,(x,y,max(z,max(r)+700)))
        elif at(B,x,y)<=.98 and 'aetherion' not in e.get('model','') and abs(y+2050)>3 and 'aetherion' not in e.get('targetname','')+'' or e.get('targetname')=='aetherion_down' or O.startswith('450 '): b=setorg(b,(x,y,G(x,y)+{'misc_model':2,'trigger_teleport':42,'info_teleport_destination':34}.get(e['classname'],z-gz(H0,x,y))))
    o+=b
o+=t[p:]
Q=lambda c,**k:'{\n"classname" "%s"\n'%c+''.join('"%s" "%s"\n'%(a,v if isinstance(v,str) else (fmt(v) if isinstance(v,(tuple,list)) else ('%g'%v))) for a,v in k.items())+'}\n'
add='\n// ---- world overhaul 2026-12-25: bridges, landmarks, cave mouths (generated by dev/tools/terrain/gen4.py) ----\n'
for n,x,y,yaw in BRIDGES[1:]: add+='// '+n+'\n'+Q('set_prop',model='bsps/bridge1.bsp',origin=(x,y,55),angles='0 %d 0'%yaw)
for m,x,y,z,yaw in NEWP: add+=Q('set_prop',model='bsps/%s.bsp'%m,origin=(x,y,z),angles='0 %d 0'%yaw)
wm={v[1:3] for v in MOVE.values() if v[0]=='windmill'}
for n,(x,y,z) in summit.items():
    if (x,y) in wm: continue
    add+='// summit of '+n+'\n'+Q('set_prop',model='bsps/summit.bsp',origin=(x,y,z),angles='0 %d 0'%rng.integers(0,360))
for c in CAVES:
    for k,s in(('mouth',1),('mouth2',-1)):
        if k not in c: continue
        x,y,z=c[k]; dx,dy=c['dir'][0]*s,c['dir'][1]*s; mm='cavemouth_d' if at(des,x,y)>.5 else 'cavemouth_s' if at(snowR,x,y)>.4 else 'cavemouth'
        add+='// '+c['name']+'\n'+Q('set_prop',model='bsps/%s.bsp'%mm,origin=(x,y,z),angles='0 %d 0'%(round(math.degrees(math.atan2(dy,dx)))-90))
o_struct=o+add; W('structs.ent',o_struct)
# ---------------- decor: things that stand by a moved building go with it
t=open(UP+'decor.ent').read(); T=[]
for m in blocks(t):
    e=kv(m[1])
    if e.get('origin') in MOVE: v=MOVE[e['origin']]; t=t.replace(m[0],setorg(m[0],v[1:4]),1)
def dz(e,x,y):
    ox,oy,oz=ORG(e); d=oz-gz(H0,ox,oy)
    if 'rocks1' in e.get('model',''): return min(G(x+a,y+b) for a in(-60,60) for b in(-60,60))+min(d,4)
    if e.get('classname')=='set_chest': return top(x,y)+6
    return G(x,y)+(d if 0<=d<70 else 2)
isr=lambda e:'rocks1' in e.get('model','')
newo={fmt(v[1:4]) for v in MOVE.values()}
D=reseat('decor',None or (open('/tmp/_d.ent','w').write(t) and '/tmp/_d.ent'),330,dict(sl=.5,pr=.0),dz,skip=lambda e:e['origin'] in newo or isr(e) or e.get('model','').endswith('sign.glb'))
open('/tmp/_d.ent','w').write(D); D=reseat('rocks',"/tmp/_d.ent",40,dict(sl=1.3,rd=760,td=680,pr=1.5,wet=18),dz,skip=lambda e:not isr(e))
# no boulder may sit on a road
def clear_(m):
    e=kv(m[1])
    if not isr(e): return m[0]
    x,y=ORG(e)[:2]; ex=[at(np.minimum(RD,TD),x+a,y+c) for a in range(-520,641,116) for c in range(-390,561,95)]; return '' if min(ex)<125 or mouths.query((x,y))[0]<900 or G(x,y)<8 and at(B,x,y)<.5 else m[0]
n0=D.count('rocks1.bsp'); D=re.sub(r'\{([^{}]*)\}\n?',lambda m:clear_(m) or '',D); print('boulders dropped',n0-D.count('rocks1.bsp'))
# boulders wear the biome they stand in
def swap(m):
    e=kv(m[1])
    if not isr(e): return m[0]
    x,y,z=ORG(e); n='crag_snow' if at(snowR,x,y)>.45 or G(x,y)>2700 else 'crag_sand' if at(des,x,y)>.5 else None
    return m[0].replace('rocks1.bsp',n+'.bsp') if n else m[0]
D=re.sub(r'\{([^{}]*)\}',swap,D)
# the old blank signs are replaced by the new signposts
k0=len(D); D=re.sub(r'\{[^{}]*models/sign\.glb[^{}]*\}\n?','',D)
# ---------------- monsters / mining / bonfires / fish
mz=lambda e,x,y:top(x,y,16)+34
M=reseat('monsters',SRC+'monsters.ent',560,dict(sl=.5,rd=170,td=130),mz); 
ML=[kv(m[1]) for m in blocks(M)]; MB=[m[0] for m in blocks(M)]
MI=reseat('mining',SRC+'mining.ent',60,dict(sl=.95,rd=170,td=130),lambda e,x,y:G(x,y)+(ORG(e)[2]-gz(H0,*ORG(e)[:2]) if abs(ORG(e)[2]-gz(H0,*ORG(e)[:2]))<40 else 10))
BF=reseat('bonfires',SRC+'bonfires.ent',60,dict(sl=.3,rd=210,td=150),lambda e,x,y:top(x,y)+8)
for nm,x,y in(('Stillmere north shore (world overhaul)',*NODES['STILL_N']),('North road (world overhaul)',*NODES['N_J'])):
    for r in range(220,900,40):
        c=[(bad(x+r*math.cos(a),y+r*math.sin(a),sl=.25,rd=200,td=150),a) for a in np.arange(16)*math.pi/8]; s,a=min(c)
        if s<.3: break
    X,Y=x+r*math.cos(a),y+r*math.sin(a); BF+='\n\n// '+nm+'\n'+Q('set_bonfire',origin=(X,Y,top(X,Y)+8),angles='0 0 0')
W('bonfires.ent',BF)
shore=edt(H<4)*DX; deep=H<-14
def fishat(x,y,rad):
    m=(np.hypot(XX-x,YY-y)<rad)&deep&(shore>=230)&(shore<=400)&(RD>400); s=np.where(m,np.hypot(XX-x,YY-y),1e9); j=int(s.argmin()); return (float(XX.flat[j]),float(YY.flat[j])) if s.flat[j]<1e8 else None
t=open(SRC+'fish.ent').read(); o='';p=0; used=[];kept=0
for m in blocks(t):
    e=kv(m[1]); o+=t[p:m.start()]; p=m.end(); x,y,z=ORG(e); c=(x,y) if at(H,x,y)<-14 and 200<at(shore,x,y)<470 else None; kept+=c is not None
    c=c or fishat(x,y,6000) or fishat(x,y,20000); used.append(c); o+=setorg(m[0],(c[0],c[1],-16))
o+=t[p:]+'\n// world overhaul 2026-12-25: the new rivers and lakes\n'
for x,y,l in[(200,-15600,1),(3300,-18000,1),(1500,-19000,1),(-4300,-7600,0),(-15500,6300,1),(-23000,8000,1),(10300,2500,0),(8800,8900,1),(23000,-2600,3),(-14900,-7700,0),(-21700,-15600,1),(13600,9700,1),(22500,-12000,2),(-22300,17600,0)]:
    c=fishat(x,y,2600)
    if c and min(math.hypot(c[0]-a,c[1]-b) for a,b in used)>700: used.append(c); o+=Q('misc_fishing_node',level=str(l),origin=(*c,-16))
W('fish.ent',o); print('fish kept',kept,'total',len(used))
# ---------------- new scenery
S=['\n// ---- world overhaul 2026-12-25: desert, shores, meadows, snow, caves (generated) ----\n']; placed=[]
def put(m,x,y,dz=-2,scale=None,yaw=None,pitch=None,z=None):
    kw=dict(model='models/%s.glb'%m,origin=(x,y,(G(x,y)+dz) if z is None else z),angles='%d %d 0'%(pitch or 0,rng.integers(0,360) if yaw is None else yaw))
    if scale: kw['scale']='%.2f'%scale
    S.append(Q('misc_model',**kw)); placed.append((m,x,y))
def scatter(models,n,mask,sep,sl=.45,rd=170,td=120,sc=(.85,1.25),dz=-2,tries=60,pr=1.):
    m=np.where(mask>0,mask,0).ravel().astype(float); m[:]=np.where(np.isfinite(m),m,0); c=np.cumsum(m); pts=[]; k=0
    for _ in range(n*tries):
        if len(pts)>=n: break
        j=int(np.searchsorted(c,rng.random()*c[-1])); x=float(XX.flat[j])+rng.uniform(-32,32); y=float(YY.flat[j])+rng.uniform(-32,32)
        if pts and min((x-a)**2+(y-b)**2 for a,b in pts[-400:])<sep*sep: continue
        if at(B,x,y)>.55 or bad(x,y,sl=sl,rd=rd,td=td,pr=pr)>.5: continue
        pts.append((x,y)); put(models[rng.integers(len(models))],x,y,dz,rng.uniform(*sc))
    print(models[0],len(pts)); return pts
land=(H>16).astype(float); near=lambda a,b:((wetd>a)&(wetd<b)).astype(float); D_=des>.6
palms=scatter(['palm1','palm2','palm3','palm1'],105,oas**1.5*land*(oas>.12),105,rd=130,sc=(.85,1.3),dz=-4); scatter(['palm1','palm2'],26,D_*near(40,420)*(oas<.1),260,dz=-4)
scatter(['reeds'],70,oas*near(0,130)*(H>5),50,rd=90,sc=(.8,1.2)); scatter(['fern','flowers1','drygrass'],60,oas*land*(oas>.5),60,rd=110)
flat=(PK<.12); scatter(['cactus1','cactus2','cactus1','cactus3'],190,D_*flat*land*(oas<.1)*np.clip(noise(3000,301)+.35,0,1),240,sc=(.8,1.45),dz=-3); scatter(['cactus3','shrub_dry','shrub_dry','drygrass'],230,D_*land*(oas<.4)*np.clip(noise(2300,302)+.4,0,1),130,sl=.6)
scatter(['bones_small'],22,D_*flat*land,900,sc=(1,1.6),dz=1); scatter(['bones_giant'],6,D_*flat*land*(oas<.05),3500,sl=.2,rd=330,sc=(1.2,2.1),dz=-14)
T_=(des<.3)&(snowR<.25)
scatter(['reeds'],150,T_*near(0,110)*(H>5)*(H<60),70,rd=110,sl=.8); scatter(['fern'],110,T_*land*(H<1500)*np.clip(noise(2600,311)-.05,0,1),130); scatter(['flowers1','flowers2','flowers2'],150,T_*land*(H<1700)*np.clip(-noise(2600,311)-.1,0,1),110,sl=.35)
F_=snowR>.6; scatter(['pine_small'],150,F_*land*(H<2600),170,sl=.8,sc=(.6,1.5),dz=-5); 
rim=np.abs(ice)<170; scatter(['ice_crystals'],34,F_*rim*(H>7),170,sc=(.5,1.3),sl=.7,dz=-4); scatter(['ice_crystals'],30,F_*(SL>.5)*(H>300),500,sl=1.2,sc=(.7,1.9),dz=-10)
# ---------------- caves: denizens, ore, light sources, treasure
cave=CV['cave']; floor={}
for i,j,k in cave: floor.setdefault((i,j),[]).append(k)
def fz(x,y):
    c=floor.get((int((x-OR)//DX),int((y-OR)//DX))); return None if not c else min(c)*64-4096
def open_(x,y,r=44): return all(fz(x+a,y+b) is not None for a in(-r,r) for b in(-r,r))
TEMPL={}
for e,b in zip(ML,MB): TEMPL.setdefault(e.get('displayname'),b)
WHO={'Rime Hollow':'Frost Skeleton',"Titan's Throat":'Mire Spider','Sunken Vault':'Ember Marauder','Crown Hollow':'Highland Goblin','Anvil Cistern':'Ember Marauder','Heartwood Den':'Dire Wolf','Westrim Grotto':'Bandit',"Smugglers' Cut":'Bandit'}
LT={'Rime Hollow':('frostfall',800,350,3),"Titan's Throat":('mire',600,250,3),'Sunken Vault':('ember',900,400,4),'Crown Hollow':('verdant',500,200,2),'Anvil Cistern':('ember',800,350,4),'Heartwood Den':('sunken',450,180,2),'Westrim Grotto':('verdant',350,150,2),"Smugglers' Cut":('verdant',300,120,1)}
chests='';extraM='';extraO='';nm_=0;no=0
for c in CAVES:
    lt=LT[c['name']]; rooms=c['rooms']; big=max(rooms,key=lambda r:r[3])
    for ri,(x,y,z,r) in enumerate(rooms):
        for k in range(3 if r>300 else 2):
            for _ in range(40):
                a=rng.uniform(0,6.28); q=rng.uniform(0,.55)*r; X,Y=x+q*math.cos(a),y+q*math.sin(a)
                if open_(X,Y): extraM+='// '+c['name']+'\n'+setorg(TEMPL[WHO[c['name']]],(X,Y,fz(X,Y)+36))+'\n'; nm_+=1; break
        # wall dressing
        for k in range(14):
            a=k*.449+rng.uniform(-.1,.1)
            for q in range(int(r*1.3),40,-12):
                X,Y=x+q*math.cos(a),y+q*math.sin(a)
                if open_(X,Y,26): break
            else: continue
            if min([math.hypot(X-p_[1],Y-p_[2]) for p_ in placed[-60:]] or [999])<48: continue
            u=rng.random(); zz=fz(X,Y)
            if k%5==2: extraO+=Q('misc_ore_copper',**({'level':str(lt[3])} if lt[3]>1 else {}),origin=(X,Y,zz+14)); no+=1; placed.append(('ore',X,Y))
            elif u<.42: put('stalagmites',X,Y,z=zz-1,scale=rng.uniform(.8,1.7))
            elif u<.75: put('ice_crystals' if c['name']=='Rime Hollow' else ('crystal_violet','crystal_teal')[ri%2],X,Y,z=zz-2,scale=rng.uniform(.35,.6) if c['name']=='Rime Hollow' else rng.uniform(.8,1.5)); S[-1]=S[-1].replace('}\n','"effects" "512"\n}\n')
            else: put('mushrooms_glow',X,Y,z=zz,scale=rng.uniform(.8,1.5)); S[-1]=S[-1].replace('}\n','"effects" "512"\n}\n')
    x,y,z,r=rooms[-1] if len(rooms)>1 else big
    chests+='// '+c['name']+'\n'+Q('set_chest',origin=(x,y,z+4),angles='0 %d 0'%rng.integers(0,360),gold=str(lt[1]),gold_min=str(lt[2]),loottable=lt[0],respawn_finished='1800')
for n,(x,y,z) in summit.items():
    if (x,y) in wm: continue
    lt='ember' if at(des,x,y)>.5 else 'frostfall' if at(snowR,x,y)>.4 or z>3000 else 'mire' if y<-9000 else 'verdant'; chests+='// summit: '+n+'\n'+Q('set_chest',origin=(x-60,y+20,z+6),angles='0 200 0',gold=str(int(200+z*.2)),gold_min=str(int(80+z*.08)),loottable=lt,respawn_finished='1800')
print('cave monsters',nm_,'ore',no)
W('monsters.ent',M.rstrip()+'\n\n// ---- world overhaul 2026-12-25: cave dwellers ----\n'+extraM); W('mining.ent',MI.rstrip()+'\n\n// ---- world overhaul 2026-12-25: ore in the caves ----\n'+extraO)
# ---------------- signposts
FT='/usr/share/texmf/fonts/opentype/public/tex-gyre/texgyrebonum-bold.otf'
PL={'ELD_N':'Elderfen','ELD_E':'Elderfen','ELD_S':'Elderfen','MINE':'Elderfen Mines','CAMP':'Bandit Camp','CAL_E':'Elderfen Lake','FROST_S':'Frosthaven','FROST_N':'Frosthaven','DUNE_E':'Dunewatch','DUNE_N':'Dunewatch','DUNE_S':'Dunewatch','REACH':'Sunken Reach','MIRE':'Mire Coast','VERD':'Verdant Highlands','STILL_N':'Stillmere','OASIS':'Oasis','HID_OAS':'Hidden Oasis','NOR_OAS':'North Oasis','BR_S':None}
import heapq
E={}
for (a,b),q in PATHS.items():
    if b[0]=='^': continue
    l=float(np.hypot(*np.diff(q[:,:2],axis=0).T).sum()); E.setdefault(a,[]).append((b,l,q)); E.setdefault(b,[]).append((a,l,q[::-1]))
def link(a,b): p=np.array([NODES[a],NODES[b]]); l=float(math.hypot(*(p[0]-p[1]))); E.setdefault(a,[]).append((b,l,p)); E.setdefault(b,[]).append((a,l,p[::-1]))
for a,b in [('ELD_N','ELD_E'),('ELD_N','ELD_S'),('ELD_E','ELD_S'),('BR_S','BR_N'),('FROST_S','FROST_N'),('DUNE_E','DUNE_N'),('DUNE_E','DUNE_S'),('CALB_W','CALB_E'),('FMB_S','FMB_N'),('LWB_N','LWB_S'),('MWB_N','MWB_S'),('WB_E','WB_W'),('HLB_S','HLB_N'),('DB_E','DB_W'),('MB_E','MB_W')]: link(a,b)
def reach(start,first):
    """nearest places when leaving start by the edge to 'first'"""
    b,l,q=first; dist={b:l}; h=[(l,b)]; out={}; full={start:0.}; hh=[(0.,start)]
    while hh:
        d,u=heapq.heappop(hh)
        if d>full[u]: continue
        for v,w,_ in E[u]:
            if d+w<full.get(v,1e18): full[v]=d+w; heapq.heappush(hh,(d+w,v))
    while h:
        d,u=heapq.heappop(h)
        if d>dist[u]: continue
        if u!=start and PL.get(u) and d<=full.get(u,1e18)+1: out.setdefault(PL[u],d)
        for v,w,_ in E[u]:
            if v!=start and d+w<dist.get(v,1e18): dist[v]=d+w; heapq.heappush(h,(d+w,v))
    return sorted(out.items(),key=lambda z:z[1])
def heading(q,x,y):
    l=np.r_[0,np.cumsum(np.hypot(*np.diff(q[:,:2],axis=0).T))]; i=min(len(q)-1,int(np.searchsorted(l,520))); return math.degrees(math.atan2(q[i][1]-y,q[i][0]-x))
wood=mdl.nz(1024,512,2,9,(1,14)); grain=mdl.nz(1024,512,6,10,(1,20))
def signmodel(fn,arms):
    """arms: (text, yaw in degrees, trail?)"""
    n=len(arms); TW,TH=512,1024; base=np.clip(np.array((126,92,58))[None,None]+(wood*13+grain*10)[...,None],0,255).astype(np.uint8); im=Image.fromarray(base); d=ImageDraw.Draw(im); rows=8; rh=TH//rows
    for i,(t,a,tr) in enumerate(arms):
        y=i*rh; d.rectangle([0,y,TW,y+rh-1],outline=(58,38,22),width=5)
        for x in(16,TW-26): d.ellipse([x,y+rh/2-6,x+12,y+rh/2+6],fill=(48,44,42))
        s=74
        while True:
            f=ImageFont.truetype(FT,s); w=d.textlength(t,font=f)
            if w<TW-84: break
            s-=2
        for o,c in((2,(196,160,112)),(0,(255,240,205) if not tr else (190,226,240))): d.text((TW/2+o,y+rh/2+o),t,font=f,fill=(30,18,10) if o else c,anchor='mm')
    d.rectangle([0,7*rh,TW,TH],fill=None); post=(0,7*rh/TH+.004,1,1); g=mdl.G(); top_=78+n*25
    g.tube([(0,0,-40),(0,0,top_-6),(0,0,top_)],[6.4,5.6,3.4],8,(0,7*rh/TH+.01,.25,.99),vrep=1)
    for k in range(6): q=k*1.05; g.rock((13*math.cos(q),13*math.sin(q),0),8,k,(.3,7*rh/TH+.02,.9,.98),sub=0)
    for i,(t,a,tr) in enumerate(arms):
        z=top_-18-i*25; q=math.radians(a); u=np.array([math.cos(q),math.sin(q),0]); s=np.array([-math.sin(q),math.cos(q),0]); L=122; hh=10.5; th=1.7; x0=4; f=6.2; v0,v1=(i*rh+5)/TH,((i+1)*rh-5)/TH
        for sd in(1,-1):
            o=s*sd*th+s*f*0; # board through the post line, text on both faces, reading left to right
            P=[u*x0+np.array([0,0,z+hh])+o,u*L+np.array([0,0,z+hh])+o,u*L+np.array([0,0,z-hh])+o,u*x0+np.array([0,0,z-hh])+o]; tip=u*(L+17)+np.array([0,0,z])+o
            # seen from +s side the arm runs right-to-left
            U=[(1,v0),(0,v0),(0,v1),(1,v1)] if sd>0 else [(0,v0),(1,v0),(1,v1),(0,v1)]
            g.tri(P,U,[s*sd]*4,((0,3,2),(0,2,1)) if sd>0 else ((0,1,2),(0,2,3))); e=.004; g.tri([P[1],tip,P[2]],[(.02,(v0+v1)/2-.01),(.03,(v0+v1)/2),(.02,(v0+v1)/2+.01)],[s*sd]*3)
        for (pa,pb) in(((x0,hh),(L,hh)),((x0,-hh),(L,-hh)),((L,hh),(L+17,0)),((L,-hh),(L+17,0)),((x0,hh),(x0,-hh))):
            A=u*pa[0]+np.array([0,0,z+pa[1]]);C=u*pb[0]+np.array([0,0,z+pb[1]]); g.quad([A+s*th,C+s*th,C-s*th,A-s*th],(.3,7*rh/TH+.02,.9,7*rh/TH+.04))
    return g.save(fn,im,name='signpost',q=86)
# no signpost (arms reach 140) may touch a building or a boulder
import struct
def bbox(m):
    f=next(p for p in(OUT+m,'/home/claude/out/'+m[5:],'/home/claude/repo/r/data/'+m) if os.path.exists(p)); b=open(f,'rb').read(224); q=struct.unpack_from('<ii',b,4+14*8); b=open(f,'rb').read(); return struct.unpack_from('<6f',b,q[0])
SOL=[('bsps/enter_dun1.bsp',(-2096,8145,458),0)]
for TX in(o_struct,D):
    for m in blocks(TX):
        e=kv(m[1])
        if e.get('classname')=='set_prop': SOL.append((e['model'],ORG(e),0 if 'rocks1' in e['model'] else float(e.get('angles','0 0 0').split()[1])))
BB={m:bbox(m) for m,_,_ in SOL}
def hits(X,Y,pad=145):
    for m,p,a in SOL:
        if abs(X-p[0])>1800 or abs(Y-p[1])>1800: continue
        q=BB[m]; t=math.radians(-a); dx,dy=X-p[0],Y-p[1]; u,v=dx*math.cos(t)-dy*math.sin(t),dx*math.sin(t)+dy*math.cos(t)
        if q[0]-pad<u<q[3]+pad and q[1]-pad<v<q[4]+pad and p[2]+q[2]-60<G(X,Y)<p[2]+q[5]: return True
    return False
SN=[];sg=0; SG='\n// ---- signposts 2026-12-25: every arm points the way the road leaves ----\n'
for f in os.listdir(OUT+'models'):
    if f.startswith('sign_'): os.remove(OUT+'models/'+f)
tstart={}
for (a,b),q in PATHS.items():
    if b[0]=='^': tstart.setdefault(a,[]).append((b[1:],q))
want=[n for n in NODES if n in E and (sum(1 for z in E[n] if len(z[2])>2)>=3 or n in tstart or PL.get(n) or n in('CAL_GATE','WB_W','SUN_PASS','SOUTH_J','BR_S','LWB_S','CALB_E','NW_J','N_J','NE_J','SW_J','TITAN_FT','MIRE_J','HEART'))]
for n in want:
    x,y=NODES[n]; arms=[];seen=set()
    for ed in sorted(E[n],key=lambda z:z[1]):
        for i,(t,dst) in enumerate([z for z in reach(n,ed) if z[0]!=PL.get(n)][:2]):
            if t in seen: continue
            seen.add(t); arms.append((dst+i*9000,t,heading(ed[2],x,y),False))
    arms=[a[1:] for a in sorted(arms)[:5]]
    for t,q in tstart.get(n,[])[:2]: arms.append(((t+' Summit') if t not in('Westwatch','Eastwatch','Heartwood','Midlands','Southmoor','Mire Hills','Highland Wall','Sunfall') else t+' Mill' if t not in('Heartwood','Midlands') else t+' Lookout',heading(q,x,y),True))
    if not arms: continue
    # a clear spot beside the junction
    best=None
    for r in(170,200,240,300,380,470):
        for k in range(24):
            a=k*math.pi/12; X,Y=x+r*math.cos(a),y+r*math.sin(a)
            if hits(X,Y): continue
            s=min(at(RD,X,Y),260)+min(at(TD,X,Y),260)*.6-400*at(SL,X,Y)-r*.3-(900 if G(X,Y)<18 else 0)-(500 if at(RD,X,Y)<140 else 0)
            if best is None or s>best[0]: best=(s,X,Y)
    _,X,Y=best; fn='sign_%s.glb'%n.lower(); signmodel(OUT+'models/'+fn,arms); SG+='// %s: %s\n'%(n,', '.join(a[0] for a in arms))+Q('misc_model',model='models/'+fn,origin=(X,Y,G(X,Y)),angles='0 0 0'); sg+=1; SN.append((n,X,Y,arms))
for n,q in P['SPUR'].items():     # a small sign where each cave path leaves the road
    x,y=q[0][:2]; hd=heading(q,x,y); best=None
    for r in(150,190,230,300,380):
        for k in range(24):
            a=k*math.pi/12; X,Y=x+r*math.cos(a),y+r*math.sin(a)
            if hits(X,Y): continue
            s=min(at(RD,X,Y),200)+min(at(TD,X,Y),160)-400*at(SL,X,Y)-r*.3
            if best is None or s>best[0]: best=(s,X,Y)
    _,X,Y=best; fn='sign_cave_%s.glb'%re.sub(r'[^a-z]','',n.lower())+''; fn=fn if n[-1]!=' ' else fn[:-4]+'2.glb'; signmodel(OUT+'models/'+fn,[(n.strip(),hd,True)]); SG+=Q('misc_model',model='models/'+fn,origin=(X,Y,G(X,Y)),angles='0 0 0'); sg+=1
print('signs',sg); json.dump([(n,X,Y,[(t,round(a)) for t,a,_ in ar]) for n,X,Y,ar in SN],open('signs.json','w'),indent=0)
W('decor.ent',D.rstrip()+'\n'+SG+''.join(S)+'\n// ---- world overhaul 2026-12-25: treasure in the caves and on the summits ----\n'+chests); print('new scenery',len(S)-1)
# ---------------- forests
old=[kv(m[1]) for m in blocks(open(SRC+'trees.ent').read())]; ox=np.array([ORG(e)[:2] for e in old]); live=[(ORG(e)[:2],e.get('level')) for e in old if e['classname']=='misc_tree' and e.get('level')!='4']; LK=cKDTree(np.array([a for a,_ in live])); TT=[];cnt={}
def tree(cls,x,y,lv=None):
    TT.append('{\n"classname" "%s"\n"origin" "%s"\n"angles" "0 %d 0"\n%s}\n'%(cls,fmt((x,y,G(x,y))),rng.integers(-180,180),'"level" "%s"\n'%lv if lv else '')); cnt[(cls,lv)]=cnt.get((cls,lv),0)+1
kp=0
for e in old:     # settlements keep the trees they had
    x,y=ORG(e)[:2]
    if at(B,x,y)>.7 and bad(x,y,sl=1.2,rd=160,td=110,pr=0)<.5: tree(e['classname'],x,y,e.get('level')); kp+=1
f1=noise(3600,401,4); f2=noise(1100,402,3); dens=np.clip((f1+.42*f2)*2.1+.18,0,1)
def forest(n,mask,sep,cls):
    m=np.clip(mask,0,None).ravel().astype(float); c=np.cumsum(m); grid={}; k=0
    for _ in range(n*30):
        if k>=n: break
        j=int(np.searchsorted(c,rng.random()*c[-1])); x=float(XX.flat[j])+rng.uniform(-32,32); y=float(YY.flat[j])+rng.uniform(-32,32); s=sep*(1.35-.6*float(dens.flat[j])); gk=(int(x//220),int(y//220))
        if any((x-a)**2+(y-b)**2<s*s for i in(-1,0,1) for q in(-1,0,1) for a,b in grid.get((gk[0]+i,gk[1]+q),())): continue
        if at(B,x,y)>.7 or bad(x,y,sl=.85,rd=185,td=125,pr=1.05,wet=20)>.5: continue
        grid.setdefault(gk,[]).append((x,y)); k+=1; cls(x,y)
    print('forest',k)
mire=((XX>14000)&(YY<-6000))
def temperate(x,y):
    if rng.random()<(.35 if (x>14000 and y<-6000) else .10): tree('misc_tree2',x,y)
    else: tree('misc_tree',x,y,live[LK.query((x,y))[1]][1])
forest(3750-kp//2,T_*land*(H<2500)*(dens**1.3),165,temperate)
forest(1150,(snowR>.35)*land*(H<2700)*np.clip(dens+.1,0,1),175,lambda x,y:tree('misc_tree',x,y,'4'))
forest(150,D_*land*flat*(oas<.05)*np.clip(noise(2600,411),0,1),420,lambda x,y:tree('misc_tree2',x,y))
W('trees.ent',''.join(TT)); print('trees',len(TT),'kept',kp,cnt)
