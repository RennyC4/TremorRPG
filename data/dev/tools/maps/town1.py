"""Elderfen (town1): keeps every brush, door, NPC, trigger and zone of dev/bsps/town1.map; new textures and light, dressing added.
Reads the map before the pass (town1_base.map), writes town1.map. Local z: terrain about 3, paths 16."""
import re,sys,os,math,shutil; from bl import *; import bl; from parts import *; from towns import merlons,tower,stall,lamp,pots
R_=os.path.abspath(os.path.dirname(os.path.abspath(__file__))+'/../../..')+'/'; BASE=R_+'dev/bsps/town1_base.map'
def textures():
    """timber frame wall in the layout of the old buildwall6: 128 units, post on the right 14, rail at the bottom 16"""
    from PIL import Image
    L=lambda n:np.asarray(Image.open(bl.NT+n).convert('RGB').resize((1024,1024)),np.float32); pl,wd=L('tr_plaster.jpg'),L('tr_boards.jpg'); pn,wn=L('tr_plaster_norm.jpg'),L('tr_boards_norm.jpg'); c=pl*1.02; n=pn.copy()
    vx=np.arange(1024); px=112; rz=128
    c[:,1024-px:]=wd[:,40:40+px]*.92; n[:,1024-px:]=wn[:,40:40+px]
    rw,rn=np.rot90(wd),np.rot90(wn); c[1024-rz:]=rw[40:40+rz]*.92; n[1024-rz:]=np.dstack([rn[40:40+rz,:,1],255-rn[40:40+rz,:,0],rn[40:40+rz,:,2]])
    # shadow and bevel where the timber stands proud
    for k in range(20):
        s=.62+.38*k/20; c[:1024-rz,1024-px-1-k]*=s; c[1024-rz-1-k,:1024-px]*=s; c[:1024-rz,k]*=s
    for a in(1024-px,1023): c[:1024-rz,max(0,a-3):a+3]*=.55
    c[1024-rz:1024-rz+5]*=.5; c[-5:]*=.6; n[:1024-rz,1024-px:1024-px+8]=(60,128,215); n[:1024-rz,-8:]=(196,128,215)
    Image.fromarray(np.clip(c,0,255).astype(np.uint8)).save(bl.NT+'tr_frame.jpg',quality=92); Image.fromarray(np.clip(n,0,255).astype(np.uint8)).save(bl.NT+'tr_frame_norm.jpg',quality=90)
# old name -> new name, texture units per tile (None: keep the old tiling)
MAP={'buildwall6':('tr_frame',None),'buildwall5':('tr_boards',1.),'dlv_woodgen2':('tr_shingle',1.),'dlv_stonebrk6a':('tr_graystone',1.),'cobble13':('tr_cobble',1.),'dlv_stonebrk4c':('tr_flag',.8),'bricks1':('tr_field',.9),
 'dlv_metalgen2':('tr_boards',.6),'sign-mnts-wood':('tr_boards',.8),'sign-vlg-wood':('tr_boards',.7),'dlv_wood1a':('tr_boards',.6),'dlv_woodstp1a':('dlv_wood1c',1.),'dlv_woodstp1b':('dlv_wood1c',1.),'dlv_woodgen1':('tr_boards',.8),'dlv_wood2a':('dlv_wood1c',1.),
 'wdcord0':('tr_logs',.6),'dlv_stoneflr2a':('tr_flag',.6),'dlv_slategen2':('tr_flags',1.),'dr_met0':('tr_iron',.5),'kmetr_16h':('tr_iron',.5),'carpet1':('tr_rug','fit'),'cix254':('tr_window','fit'),'cix000':('tr_boards',.7),'cix202':('tr_boards',.7),'cix204':('tr_boards',.7),
 'med_door1c':('tr_gothdoor',None),'door':('tr_studded',None),'wddoor04cath':('tr_irondoor',None)}      # mktex_elder.py
SC={nm_ for nm_,k_ in MAP.values() if isinstance(k_,float) and (nm_ in ROWS or nm_ in PLANK)}      # pictures that align() may lay again
OLDW={'buildwall6':(128,128),'buildwall5':(64,128),'med_door1c':(256,512),'door':(64,64),'wddoor04cath':(64,128)}
def split(t):
    E=[];d=0;c=[]
    for l in t.split('\n'):
        s=l.strip()
        if not s or s.startswith('//'): continue
        if s=='{': d+=1
        c.append(s)
        if s=='}':
            d-=1
            if d==0: E.append(c); c=[]
    return E
FR=re.compile(r'\( (\S+) (\S+) (\S+) \) \( (\S+) (\S+) (\S+) \) \( (\S+) (\S+) (\S+) \) (\S+) \[ (\S+) (\S+) (\S+) (\S+) \] \[ (\S+) (\S+) (\S+) (\S+) \] (\S+) (\S+) (\S+)')
def brush(L):
    F=[]
    for l in L:
        g=FR.match(l); v=[float(x) for x in g.groups()[:9]]; F.append([np.array(v).reshape(3,3),g[10],[float(g[i]) for i in(11,12,13,14)],[float(g[i]) for i in(15,16,17,18)],float(g[20]),float(g[21])])
    # vertices (for the textures that are fitted to a face)
    P=[]; 
    for p,*_ in F: n=np.cross(p[2]-p[0],p[1]-p[0]); n=n/np.linalg.norm(n); P.append((n,n@p[0]))
    V=[]
    from itertools import combinations
    for a,b,c in combinations(range(len(P)),3):
        A=np.array([P[a][0],P[b][0],P[c][0]])
        if abs(np.linalg.det(A))<1e-6: continue
        x=np.linalg.solve(A,[P[a][1],P[b][1],P[c][1]])
        if all(n@x<=d+.05 for n,d in P): V.append(x)
    V=np.array(V); o=[]; big=(V.max(0)-V.min(0)) if len(V) else 0
    for (p,t,u,v,su,sv),(n,d) in zip(F,P):
        if t in MAP:
            nm,k=MAP[t]; on=V[np.abs(V@n-d)<.1] if len(V) else V
            if k=='fit' and len(on):
                U,W=np.array(u[:3]),np.array(v[:3]); 
                if abs(n[2])<.5: W=np.array([0,0,-1.]); U=np.cross(W,n); 
                a,b=on@U,on@W; su=max(a.max()-a.min(),1)/bl.TS; sv=max(b.max()-b.min(),1)/bl.TS; u=[*U,-a.min()/su]; v=[*W,-b.min()/sv]
            elif k is None: w,h=OLDW[t]; u[3]*=bl.TS/w; v[3]*=bl.TS/h; su*=w/bl.TS; sv*=h/bl.TS
            elif k!='fit':
                k=float(k); U,W=np.array(u[:3]),np.array(v[:3])
                # timber: grain along the longest side
                if nm in('tr_boards','tr_logs') and len(on)>2:
                    T=[x for x in np.eye(3) if abs(x@n)<.9]; ext=[(on@x).max()-(on@x).min() for x in T]; ln=T[int(np.argmax(ext))]; ln=ln-n*(ln@n); ln/=np.linalg.norm(ln); W=np.cross(ln,n); u=[*W,0.]; v=[*ln,0.]
                su=k*(np.sign(su) or 1); sv=k*(np.sign(sv) or 1); u[3]=u[3]%bl.TS; v[3]=v[3]%bl.TS
            t=nm
            if nm=='tr_shingle' and (n[2]<-.2 or n[2]>.95): t='tr_boards'      # the inside of a roof is boarded
        o.append((p,t,u,v,su,sv))
    return o,V
def carve(B,lo,hi,mats):
    """brush B (faces as brush() makes them) minus the box lo..hi: a list of brushes. mats = pictures for the new faces: floor, ceiling, walls"""
    lo,hi=np.array(lo,float),np.array(hi,float); nd=lambda p:(lambda n:(n,n@p[0]))((lambda v:v/np.linalg.norm(v))(np.cross(p[2]-p[0],p[1]-p[0])))
    from itertools import combinations
    def verts(F):
        P=[nd(f[0]) for f in F]; V=[]
        for a,b,c in combinations(range(len(P)),3):
            A=np.array([P[a][0],P[b][0],P[c][0]])
            if abs(np.linalg.det(A))<1e-6: continue
            x=np.linalg.solve(A,[P[a][1],P[b][1],P[c][1]])
            if all(n@x<=d+.02 for n,d in P): V.append(x)
        return np.array(V)
    def tidy(F):                                                        # without the faces that lost all their area
        V=verts(F)
        if len(V)<4 or (np.ptp(V,axis=0)<.05).any(): return None
        return [f for f in F if (lambda n,d:len(np.unique(np.round(V[np.abs(V@n-d)<.03],2),axis=0))>=3)(*nd(f[0]))]
    def cut(ax,at,s):                                                   # face with its outside towards s along ax
        n=np.zeros(3); n[ax]=s; u=np.zeros(3); u[(ax+1)%3]=1; v=np.cross(n,u); p0=n*0; p0[ax]=at; P=np.array([p0,p0+64*v,p0+64*u]); 
        if nd(P)[0]@n<0: P=P[[0,2,1]]
        t=mats[0] if ax==2 and s>0 else mats[1] if ax==2 else mats[2]; U,W=((1,0,0),(0,-1,0)) if ax==2 else ((0,1,0),(0,0,-1)) if ax==0 else ((1,0,0),(0,0,-1))
        return (P,t,[*map(float,U),0.],[*map(float,W),0.],.8,.8)
    V=verts(B)
    if not len(V) or (V.max(0)<=lo+.01).any() or (V.min(0)>=hi-.01).any(): return [B]
    out=[]; rest=B
    for ax in(2,0,1):
        for at,s in((lo[ax],1),(hi[ax],-1)):                            # the piece on the far side of this plane, then go on with what is left
            q=tidy(rest+[cut(ax,at,s)]); 
            if q: out.append(q)
            rest=tidy(rest+[cut(ax,at,-s)])
            if rest is None: return out
    return out
def align(BR):
    """the old brushes get the picture laid on them the way bl.hull() does it: courses that run on round corners and from brush to brush, whole courses
    on pieces that stand alone, one board along a post. BR: {key: (faces, vertices)}, changed in place; planes stay as they are"""
    S=M('x'); KEEP={nm for nm,k in MAP.values() if not isinstance(k,float)}|{'tr_window','tr_frame'}; n=0
    for q,(B,V) in BR.items():
        if len(V)<4 or all(f[1] in KEEP or f[1] not in SC for f in B): continue
        N=[]; 
        for p,*_ in B: v=np.cross(p[2]-p[0],p[1]-p[0]); N.append(v/np.linalg.norm(v))
        N=np.array(N); d=np.ptp(V,axis=0); box_=len(B)==6 and all(np.abs(x).max()>.9999 for x in N); wood={f[1] for f in B if f[1] in PLANK}
        def mat(n): f=B[int(np.argmax(N@n))]; return (f[1],abs(f[4])) if f[1] in SC else 'skip'
        kw={}
        if box_ and wood: kw=S._timber(wood.pop(),d,{}); kw.pop('ends',None)
        S.cur=('func_detail',0,('id',str(q))); S.kv[S.cur]={}; S.hull(V,mat,1.,trim=box_ and not kw,**kw)
    S.settle()
    for q,(B,V) in BR.items():
        L=S.grp.get(('func_detail',0,('id',str(q))))
        if not L: continue
        G=[(lambda v:v/np.linalg.norm(v))(np.cross(f[2]-f[0],f[1]-f[0])) for f in L[0]]; post=any(f[3] in PLANK for f in L[0]) and len(B)==6 and np.sort(np.ptp(V,axis=0))[1]<=30
        for i,(p,nm,u,v,su,sv) in enumerate(B):
            if nm not in SC or (nm in PLANK and not post): continue
            x=np.cross(p[2]-p[0],p[1]-p[0]); x=x/np.linalg.norm(x); j=int(np.argmax([x@g for g in G])); f=L[0][j]
            if x@G[j]<.9999 or f[3]!=nm: continue
            B[i]=(p,nm,[*f[4],f[5]],[*f[6],f[7]],f[8],f[9]); n+=1
    print('faces aligned',n,'trims',S.trims)
# The smithy (2026-12-29): a room cut into the solid house just inside the north gate, open towards the road, like the bank and the barber. It stood in the
# alley behind Keldran's store. Floor at 38 because the ground comes up to 37 there: under the back wall it must stay below the floor.
FX0,FX1,FY0,FY1,FZ0,FZ1=268,448,642,870,38,174
FORGE=[((FX0,FY0,FZ0),(FX1,FY1,FZ1)),((250,FY0+12,FZ0),(FX0+1,FY1-12,FZ0+116))]
def smithy_room(m):
    import trades; t=trades.TH['e']; li=m.light; w,d,h=FY1-FY0,FX1-FX0,FZ1-FZ0
    m.light=lambda p,v,**k: li(p,v*.56,**{**k,'style':21})                  # lit by its own fire, day and night
    with m.push((FX0+FX1)/2,(FY0+FY1)/2,FZ0,-90):                       # local: front = -y = the road (west), +x = south
        trades.fittings(m,t,w,d,h,lambda y:h,room=h); X,Y=w/2,d/2
        # the front: posts, a heavy lintel with braces, ceiling beams
        m.group(); f=-(FX0+FX1)/2+256                                   # the house's own wall face
        for s in(-1,1): m.box(min(s*(X-12),s*(X-24)),f-4,-4,max(s*(X-12),s*(X-24)),f+14,116,'tr_boards',.45); m.beam((s*(X-22),f+5,78),(s*(X-54),f+5,114),8,8,'tr_boards',.45)
        m.box(-X+6,f-6,112,X-6,f+15,128,'tr_boards',.45)
        for y in(-Y+34,-Y+86,-Y+138): m.beam((-X,y,h-6),(X,y,h-6),10,11,'tr_boards',.45)
        # a stone step along the low side, and the threshold
        m.box(-X+12,f-8,-30,X-12,f+13,0,{'top':'tr_flags','side':'tr_field'},.8); m.box(-X+20,f-40,-34,X-4,f-8,-13,{'top':'tr_flags','side':'tr_field'},.8)
        trades.sign(m,t,-X+34,f-5,130,'anvil')
        m.prop('lanternceil',(20,-Y+34,h-12)); m.light((20,-Y+34,h-40),260,wait=1.2); m.light((-40,10,96),190,col='1 0.74 0.48',wait=1.1); m.light((0,f-40,84),150,wait=1.2)
    m.light=li
def town():
    m=M('town1',77); m.sky(up=88,key=44,minl=17); r=m.r
    # Lamps are baked on lightstyle 20 (outdoors) and 21 (rooms). cl_daynight.qc raises those styles as the night dims
    # the lightmaps, so they stay bright after dark without being dynamic lights. Stored as HDR light, as the styles go up to 10x.
    li=m.light; m.light=lambda p,v,**k: li(p,v,**{'style':20,**k}); IN=((-200,-392),(-1216,-520),(684,316),(720,-400),(-232,-680),(744,-504),(-512,-696));  E=split(open(BASE,encoding='latin1').read().replace('\r','')); EXTRA=[]; world=[]; BX=[]; FLAGS=[]
    f3=lambda x:f'{x:.4f}'.rstrip('0').rstrip('.')
    def emit(B): 
        return ['{']+[f"( {' '.join(map(f3,p[0]))} ) ( {' '.join(map(f3,p[1]))} ) ( {' '.join(map(f3,p[2]))} ) {t} [ {' '.join(f3(q) for q in u)} ] [ {' '.join(f3(q) for q in v)} ] 0 {su:.6f} {sv:.6f}" for p,t,u,v,su,sv in B]+['}']
    BR={}
    for e in E:
        cur=None
        for i_,l in enumerate(e[1:-1]):
            if l=='{': cur=[]
            elif l=='}': BR[id(e),len([1 for q in BR if q[0]==id(e)])]=brush(cur); cur=None
            elif cur is not None: cur.append(l)
    align(BR)
    for e in E:
        kv=[];bs=[];cur=None
        for l in e[1:-1]:
            if l=='{': cur=[]
            elif l=='}': bs.append(cur); cur=None
            elif cur is not None: cur.append(l)
            else: g=re.match(r'"([^"]*)" "([^"]*)"',l); kv.append([g[1],g[2]])
        k=dict(kv); c=k['classname']
        if c=='light': continue
        out=[]
        for bi,b in enumerate(bs):
            B,V=BR[id(e),bi]
            if any(t=='clip' for _,t,*_ in B): B=[(p,'clip',u,v,a,s) for p,t,u,v,a,s in B]
            if len(V) and any(x[1].startswith('{dlv_tapestry') for x in B): FLAGS.append((V.min(0),V.max(0))); continue      # replaced by a new banner on a pole
            if c=='worldspawn' and len(V) and not any(t=='clip' for _,t,*_ in B):
                L=[B]
                for lo_,hi_ in FORGE: L=[q for x in L for q in carve(x,lo_,hi_,('tr_flags','tr_boards','tr_field'))]
                for q in L: out+=emit(q)
            else: out+=emit(B)
            if len(V) and c in('worldspawn','func_group'): BX.append((B[0][1],V.min(0),V.max(0)))
        if c in('worldspawn','func_group'): world+=out; continue
        if c=='set_dlight':
            o=[float(q) for q in k['origin'].split()]; lev=float(k['light_lev'])
            m.light(o,{600:420}.get(int(lev),max(170,lev*1.1)),wait=1.2,style=21 if (int(o[0]),int(o[1])) in IN else 20)     # the steady part is baked
            # only the lamps stay dynamic, smaller, warm and without shadow maps (each shadowed one redrew the town up to six times)
            if lev<200: continue
            kv=[[a,{'light_lev':str(int(lev*1.5)) if lev==600 else b,'color':'1 0.6 0.3','spawnflags':'1'}.get(a,b)] for a,b in kv]
            if 'spawnflags' not in k: kv.append(['spawnflags','1'])
        if c=='misc_model' and k.get('model','').split('/')[-1] in('candle.glb','candelabra.glb','lanternceil.glb'): o=[float(q) for q in k['origin'].split()]; m.light((o[0],o[1],o[2]+(14 if 'ceil' not in k['model'] else -22)),150 if 'candle.' in k['model'] else 200,wait=1.6,style=21)
        if c=='part_fountain': kv=[[a,'-224 160 150' if a=='origin' else b] for a,b in kv]
        if bs and not out: continue
        EXTRA+=['{']+[f'"{a}" "{b}"' for a,b in kv if not a.startswith('_tb')]+out+['}']
    # rooms: soft warm fill, so no wall inside is ever black
    for x,y,z,l in((250,-460,170,300),(-620,-430,190,300),(-620,-720,190,300),(-330,-720,190,300),(-330,-430,190,300),(30,-700,190,300),(60,-420,190,260),(-560,-520,420,300),(-160,-520,420,300),(120,-520,420,260),(420,-470,180,300),(700,-440,180,320),(390,330,140,260),(690,90,150,260),(690,330,150,300),
      (-1216,-200,150,240),(-1216,-560,170,320),(-1216,-860,150,240),(-1216,-560,240,150),(1216,-560,170,320),(1216,-300,150,240),(1216,-860,150,240),(1216,0,150,240),(1216,400,150,240),(640,750,150,280),(640,750,220,220),(-560,740,150,280),(-1000,560,120,260),
      (400,-430,400,330),(400,-610,400,300),(690,-450,400,320),(600,-620,400,260),(-560,-770,420,240),(-160,-770,420,240),(120,-770,420,220)): m.light((x,y,z),l*.66,col='1 0.80 0.58',wait=.7,style=21)
    # upstairs over Keldran's side of the square: it had no light of its own, only what the big street lamp outside threw through the wall (2027-01-01)
    m.prop('chainceil',(470,-520,503)); m.prop('lanternceil',(470,-520,453)); m.light((470,-520,420),300,wait=1.2,style=21)
    # night glow over the streets, lit by nothing in particular: keeps the whole town readable after dark
    for x,y,z,l in((-350,420,330,210),(-700,250,330,200),(-750,-60,330,200),(0,300,340,210),(100,-60,340,200),(60,620,340,190),(-60,850,300,170),(-900,-400,320,190),(-900,-800,320,180),(-450,-960,320,180),(60,-960,320,180),(560,-900,320,180),(950,-650,320,190),(940,-250,320,190),(560,-140,330,180),(950,250,320,190),(560,560,330,190),(960,700,320,180),(-1200,150,320,170),(-520,860,320,170),(0,1300,300,180),(0,-1400,300,180)): m.light((x,y,z),l,col='1 0.74 0.50',wait=.55)
    # ------------------------------------------------ dressing
    S='tr_graystone'; W=1408
    m.group()
    for a,b in((-1530,-470),(470,1530)):
        for y,q in((1024,1),(-1152,-1)):
            y0,y1=(1010,1024) if q>0 else(-1152,-1138); merlons(m,a,b,y0,y1,352,S,'tr_flag',w=44,g=34,h=30); m.box(a,y0-2 if q>0 else y0-5,344,b,y1+5 if q>0 else y1+2,352,'tr_flag',.8)
    for x0,x1 in((-1536,-1522),(1522,1536)):
        n=26; s=1920/n
        for i in range(n): a=-1020+i*s; m.box(x0,a,352,x1,a+44,382,S,1.); m.hull([(p,q,382) for p in(x0-2,x1+2) for q in(a-2,a+46)]+[((x0+x1)/2,q,390) for q in(a,a+44)],'tr_flag',.7)
        m.box(x0-(5 if x0<0 else 2),-1024,344,x1+(2 if x0<0 else 5),896,352,'tr_flag',.8)
    for x in(-1470,1470):
        for y in(-1088,960): tower(m,x,y,-70,430,112,S,'tr_flag','tr_flag',n=12,cone=('tr_slate',190,'tr_boards'),base=1.1); m.beam((x,y,660),(x,y,760),4,4,'tr_iron',.4); m.hull([(x+(1 if x<0 else -1)*q,y+o,z) for q,z in((1,756),(1,712),(76,740),(76,728)) for o in(-.8,.8)],'tr_clothb',.7)
    # buttresses and string course on the outside
    for q,y in((1,1024),(-1,-1152)):
        for x in(-1240,-980,-720,720,980,1240): m.hull([(x+a,y+q*b,z) for a in(-24,24) for b,z in((0,-70),(44,-70),(0,300),(30,180),(0,180))],S,1.); m.hull([(x+a,y+q*b,z) for a in(-28,28) for b,z in((0,300),(0,306),(33,178),(36,184))],'tr_flag',.8)
    for q,x in((1,1536),(-1,-1536)):
        for y in(-800,-480,-160,160,480,760): m.hull([(x+q*b,y+a,z) for a in(-24,24) for b,z in((0,-70),(44,-70),(0,300),(30,180),(0,180))],S,1.); m.hull([(x+q*b,y+a,z) for a in(-28,28) for b,z in((0,300),(0,306),(33,178),(36,184))],'tr_flag',.8)
    # gates: banners each side, iron lanterns
    for q,y in((1,1024),(-1,-1152)):
        for x in(-362,362): m.box(x-46,min(y-q,y+q*5),150,x+46,max(y-q,y+q*5),318,{'side':('tr_banstar','fit')},.8); m.beam((x-54,y+q*6,321),(x+54,y+q*6,321),6,6,'tr_boards',.4)
        for x in(-296,296): m.beam((x,y,262),(x,y+q*34,262),5,5,'tr_iron',.4); m.beam((x,y,236),(x,y+q*28,260),3,3,'tr_iron',.4); m.prop('lanternceil',(x,y+q*30,260)); m.light((x,y+q*46,222),170,wait=1.2)
    # flower boxes under the windows, found from the fitted panes
    n=0
    for e in E:
        t='\n'.join(e)
        if 'cix254' not in t: continue
        P=np.array([[float(x) for x in g] for l in e for g in re.findall(r'\( (\S+) (\S+) (\S+) \)',l)]); a,b=P.min(0),P.max(0)
        if a[2]>300 or b[2]-a[2]<40: continue
        c=(a+b)/2; ax=int(np.argmin((b-a)[:2])); tn=1-ax; out=None
        # the open side: no wall brush 40 units away
        for s in(-1,1):
            p=c.copy(); p[ax]+=s*46
            if not any((p>=q0-1).all() and (p<=q1+1).all() for _,q0,q1 in BX) and any(abs(p[0])<1405 and -1020<p[1]<892 for _ in(0,)):
                # outdoors when nothing roofs it
                roof=any(q0[0]<p[0]<q1[0] and q0[1]<p[1]<q1[1] and q0[2]>p[2]+20 for t_,q0,q1 in BX if t_!='clip')
                if not roof: out=s
        if out is None: continue
        g=c.copy(); g[ax]+=out*26; m.light(tuple(g),120,col='1 0.70 0.36',wait=1.4)      # lamplight falling out of the window
        n+=1; w=(b-a)[tn]/2+4; z=a[2]-16; q=np.zeros(3); q[ax]=1; lo=c[ax]+out*17; hi=c[ax]+out*30; A=[0,0,z];B=[0,0,z+11]; A[ax],B[ax]=sorted((lo,hi)); A[tn],B[tn]=c[tn]-w,c[tn]+w; m.group(); m.box(*A,*B,'tr_boards',.5)
        m.group('func_detail_illusionary',80)
        for i in range(5): p=[0,0,z+12]; p[ax]=c[ax]+out*23.5; p[tn]=c[tn]-w+8+i*(2*w-16)/4; m.rock(p,r.uniform(7,9.5),'tr_leaf',.4,12,(1,1,.8),.25); f=['tr_clothr','tr_gold','tr_clothc','tr_bansun'][(i+n)%3]; [m.rock((p[0]+r.uniform(-6,6),p[1]+r.uniform(-6,6),p[2]+r.uniform(3,5)),3.2,f,.3,8,(1,1,.8),.1) for _ in range(3)]
        m.group()
    print('flower boxes',n)
    # timber relief: corner posts, sill and eaves beams on the long fronts
    def front(ax,at,o,a,b,z0,z1,step=0,mid=()):
        def B(p,q,r0,r1,d):
            A=[0,0,r0];C=[0,0,r1]; A[ax],C[ax]=sorted((at,at+o*d)); A[1-ax],C[1-ax]=p,q; m.box(*A,*C,'tr_boards',.45)
        B(a-3,a+13,z0,z1,5); B(b-13,b+3,z0,z1,5); B(a,b,z1-11,z1,7)
        for z in mid: B(a,b,z-5,z+5,6)
        B(a,b,z0-2,z0+22,8)
    for a in((1,608,-1,-1120,-360,8,272),(1,608,-1,264,1020,8,272),(0,1024,-1,-1020,150,8,272),(0,-1024,1,-1020,-4,8,272)): pass
    # ---- where loose dressing may stand: on open ground, clear of every path, wall and floor (2026-12-26: bushes grew out of the
    # paving and lamps, crates and a cart stood on the paths)
    from trace import terr
    from grassat import grass
    gz=lambda x,y:terr(x-2194,y-2046)-60
    OB=[(a_,b_) for t_,a_,b_ in BX if b_[2]>14 and a_[2]<70]; took=[]
    def spot(x,y,q,green=False,far=330):
        best=None
        for k in range(0,far,8):
            if best and k>best[0]: break
            for i_ in range(1 if k==0 else 24):
                X,Y=x+k*math.cos(i_*math.pi/12),y+k*math.sin(i_*math.pi/12)
                if any(a_[0]-q<X<b_[0]+q and a_[1]-q<Y<b_[1]+q for a_,b_ in OB) or any(math.hypot(X-u,Y-v)<q+w for u,v,w in took) or not(-1500<X<1500 and -1130<Y<1000): continue
                s=k+(150*(1-min(1,2.2*grass(X-2194,Y-2046))) if green else 0)
                if best is None or s<best[0]: best=(s,X,Y)
        if best is None: print('no spot near',x,y); return None
        took.append((best[1],best[2],q)); return best[1],best[2]
    took+=[(FX0-60,(FY0+FY1)/2,112),(-224,160,170),(-635,330,120),(-612,497,120)]+[(float(o_[0]),float(o_[1]),46) for o_ in ([float(v) for v in dict(re.findall(r'"([^"]*)" "([^"]*)"',chr(10).join(e_)))['origin'].split()] for e_ in E if any(c_ in chr(10).join(e_) for c_ in('"set_npc"','"misc_tree','"misc_barrel"','stonebench')))]
    # the banners in the two gates: one cloth on a pole (it was a 16 unit thick block with a flag painted on each side)
    m.group()
    for a_,b_ in FLAGS:
        cx,cy=(a_[0]+b_[0])/2,(a_[1]+b_[1])/2; zt=b_[2]; w_=b_[0]-a_[0]
        m.beam((a_[0]-22,cy,zt-7),(b_[0]+22,cy,zt-7),7,7,'tr_logs',.4,round_=8)
        for s_ in(-1,1): m.rock((cx+s_*(w_/2+24),cy,zt-7),7,'tr_gold',.3,14,(1,1,1),.05); m.beam((cx+s_*w_*.36,cy,zt-10),(cx+s_*w_*.36,cy,zt+46),3,3,'tr_iron',.3)
        m.card((cx,cy,zt-10-w_/2),(1,0,0),(0,0,1),w_,w_,'{tr_elder',.8)
    # ivy, bushes
    # Vines: x y = a point on the wall's face, z = where the wall ends (they hang from the top, or from the eaves), a = the way the
    # wall faces (0 -y, 90 +x, 180 +y, -90 -x). Every spot was checked against the brushes: flat solid wall behind all of the
    # card, nothing in front of it. (2026-12-25: four hung in the air before, and two were inside walls.)
    for x,y,z,w_,h,a in((-1408,500,344,170,250,90),(-1408,100,344,130,200,90),(-1280,896,344,180,270,0),(-1024,-300,271,110,180,90),(-800,749,372,120,205,-90),(-100,-832,508,120,250,0),(120,-832,508,150,320,0),(-768,-735,508,110,270,-90)): ivy(m,x,y,z,w_,h,a,.9)
    for x,y,q in((-536,405,28),(-548,-90,26),(110,-96,28),(96,300,30),(-1340,-0+60,34),(-1100,300,28),(-700,560,30),(-1360,840,40),(-1010,290,26),(60,840,34),(-330,560,32),(140,860,30),(-330,-150,26),(860,-200,28),(-900,-90,28),(-1340,560,32)):
        p=spot(x,y,q+6,True)
        if p: bush(m,*p,gz(*p)-1,q,cards=4)
    # fountain: the old block becomes a plinth with a carved basin and finial
    m.group(); fx,fy=-224,160; m.cyl(fx,fy,30,52,30,26,12,'tr_marble',.6); m.cyl(fx,fy,52,96,15,11,12,'tr_marble',.6); m.cyl(fx,fy,96,112,12,44,16,'tr_marble',.6); m.tube(fx,fy,112,119,48,40,16,'tr_marble',.6)
    m.cyl(fx,fy,112,136,9,7,10,'tr_marble',.5); m.cyl(fx,fy,136,146,7,20,12,'tr_marble',.5); m.group('worldspawn') if 0 else None; m.cyl(fx,fy,112,115,40,40,16,'*swater4',1.); m.rock((fx,fy,152),7,'tr_marble',.4,14,(1,1,1.3),.05)
    # market
    # d=110: 64 units between the counter and the shelf, so a vendor (32 wide) fits and can step out at the side
    m.group(); stall(m,-635,330,-90,'tr_awnr',d=110,deck=3); stall(m,-660,20-60,-90,'tr_awnb') if 0 else None; stall(m,250,190-250,180,'tr_awnb') if 0 else None; stall(m,-612,497,-60,'tr_awnb',d=110,deck=5); stall(m,-40,640,150,'tr_clothr') if 0 else None
    [pots(m,*p,gz(*p)-.5,n_) for p,n_ in((spot(x,y,27),n_) for x,y,n_ in((-700,262,3),(210,330,3),(300,-190,3),(-870,-60,2))) if p]
    # street lamps (baked light only)
    for x,y in((70,860),(-70-20,-930),(-700,-176),(560,-176),(-895,-480),(945,-900)):      # (the one at 955,560 stood in the front of a house under its overhang, 2027-01-01)
        p=spot(x,y,14)
        if p: lamp(m,*p,z=gz(*p),style=0,dl=False)
    smithy_room(m)
    # crates, a hand cart, woodpile
    for x,y,s,a in((-820,560,20,12),(-846,540,15,40),(330,560,18,20),(980,220,17,8),(-1000,-60,20,25)):
        p=spot(x,y,s*1.45+3)
        if p is None: continue
        with m.push(*p,gz(*p)-1,a): m.bev(-s,-s,0,s,s,s*2,'tr_boards',1.5,.5); [m.box(-s-1,z,0,s+1,z+4,s*2+1,'tr_logs',.4) for z in(-s-1,s-3)]
    p=spot(-760,-930,62,far=700)
    if p:
     with m.push(p[0]-26*math.cos(math.radians(18)),p[1]-26*math.sin(math.radians(18)),gz(*p),18):
        m.box(-44,-24,22,44,24,28,'tr_boards',.5); [m.box(-44,y,28,44,y+3,46,'tr_boards',.5) for y in(-24,21)]; m.box(-46,-24,28,-43,24,46,'tr_boards',.5)
        for y in(-31,31):
            for k in range(8): t=k*math.pi/4; m.beam((6,y,20),(6+21*math.cos(t),y,20+21*math.sin(t)),3,3,'tr_boards',.4)
            m.push(6,y,20); [m.hull([(rr*math.cos(t),o,rr*math.sin(t)) for t in(k*math.pi/6,(k+1)*math.pi/6) for rr in(18,23) for o in(-2,2)],'tr_logs',.4) for k in range(12)]; m.__exit__()
        [m.beam((44,y,25),(104,y,34),4,5,'tr_logs',.4) for y in(-18,18)]; [m.rock((x,y,40),11,'tr_clothc',.5,12,(1.2,1,.7),.2) for x,y in((-24,-6),(0,8),(22,-4))]
    # chimneys with caps on the roofs
    for x,y,z in((-560,-620,560),(1210,-300,400),(1210,500,400),(-1210,-760,430),(-640,750,390)): m.bev(x-22,y-18,z,x+22,y+18,z+110,'tr_field',2,.8); m.bev(x-27,y-23,z+110,x+27,y+23,z+118,'tr_flag',2,.7); m.cyl(x-8,y,z+118,z+134,7,6,8,'tr_terra',.4); m.cyl(x+9,y,z+118,z+130,6,5,8,'tr_terra',.4)
    x,y,z=434,690,392; m.bev(x-22,y-18,346,x+22,y+18,z+110,'tr_field',2,.8); m.bev(x-27,y-23,z+110,x+27,y+23,z+118,'tr_flag',2,.7); m.cyl(x-8,y,z+118,z+134,7,6,8,'tr_terra',.4); m.cyl(x+9,y,z+118,z+130,6,5,8,'tr_terra',.4)      # the smithy's, over its fire
    m.town_world=world; m.town_ents=EXTRA; m.tex|={re.search(r'\) (\S+) \[',l)[1] for l in world+EXTRA if ') ' in l and '[' in l}; return m
class T(M): pass
def build_town(m,out='/home/claude/out'):
    p=f'{out}/town1.map'; m.write(p); t=open(p).read(); i=t.index('\n}\n',t.index('"classname" "worldspawn"')); 
    # after the world's keys: the original brushes
    j=t.index('"wad" "tremor_maps.wad"'); j=t.index('\n',j); t=t[:j].replace('"wad" "tremor_maps.wad"','"wad" "tremor_maps.wad;fence_tex.wad;str_delven.wad;taov.wad;misc.wad;colours.wad"\n"message" "Elderfen"')+t[j:]
    k=t.index('{\n(',j) if '{\n(' in t[j:i+400] else t.index('\n}\n',j)+1
    t=t[:k]+'\n'.join(m.town_world)+'\n'+t[k:]+'\n'.join(m.town_ents)+'\n'; open(p,'w').write(t)
    own={n for n in m.tex if any(os.path.exists(bl.NT+n+e) for e in('.png','.jpg'))}|{n for n in m.tex if n in('skip','trigger','origin','clip') or n.startswith('*')}|{n for n in m.tex if n.startswith('dlv_wood1c')}
    wad(own|{'skip'},f'{out}/tremor_maps.wad'); [shutil.copy(R_+'dev/bsps/'+w,out) for w in('fence_tex.wad','str_delven.wad','taov.wad','misc.wad','colours.wad')]; print('from old wads',sorted(m.tex-own))
    return comp(p,('-bspxhdr','-extra4','-dirt','-dirtdepth','56','-dirtscale','.7'))
if __name__=='__main__': textures(); m=town(); b=build_town(m); print('brushes',m.nb,'size',os.path.getsize(b))
