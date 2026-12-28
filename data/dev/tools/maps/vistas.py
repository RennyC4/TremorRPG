import sys; from bl import *; from parts import *; from organic import *
def noise1(m,n,oct=3,amp=1.):
    r=m.r; v=np.zeros(n); t=np.arange(n)*2*np.pi/n
    for k in range(1,oct+1): v+=np.cos(t*(k+1)*1+r.random()*6.28)*r.uniform(.5,1)/k+np.cos(t*(2*k+3)+r.random()*6.28)*.35/k
    return v*amp
class F2:
    def __init__(s,r,wl,n=6): s.k=[(r.uniform(-1,1,2),r.random()*6.28,1/(1+i*.35)) for i in range(n)]; s.wl=wl; s.k=[(unit(a)*2*np.pi/(wl/(1+i*.6)),p,w) for i,(a,p,w) in enumerate(s.k)]
    def __call__(s,x,y): return sum(w*math.sin(k[0]*x+k[1]*y+p) for k,p,w in s.k)/2.2
def isle(m,R,depth,seed,N=11,top='tr_grass',rim=26,hill=30,flat=None,stal=7,mat='tr_cliff',matm='tr_cliffm',pond=None,sc=2.):
    """floating island: triangulated top + hanging underside as vertical prisms. returns height fn"""
    r=m.r; f=F2(r,R*.9); g=F2(r,R*.5); u=F2(r,R*.55); out=noise1(m,64,4,.10)
    def edge(a): i=a/(2*np.pi)*64%64; j=int(i); t=i-j; return R*(1+out[j]*(1-t)+out[(j+1)%64]*t)
    def hgt(x,y):
        d=math.hypot(x,y); q=min(1,d/edge(math.atan2(y,x)%(2*np.pi))); h=hill*(f(x,y)*.8+.55*(1-q*q))+5*g(x,y)-rim*q**7
        if flat:
            for fx,fy,fr,fz in flat: w=min(1,max(0,(math.hypot(x-fx,y-fy)-fr)/(fr*.6))); w=w*w*(3-2*w); h=fz*(1-w)+h*w
        return h
    st=[(r.uniform(0,.75)*R,r.random()*6.28,r.uniform(.10,.2)*R,r.uniform(.25,.6)*depth) for _ in range(stal)]
    st=[(a*math.cos(b),a*math.sin(b),c,d) for a,b,c,d in st]
    def under(x,y):
        d=math.hypot(x,y); q=min(1,d/edge(math.atan2(y,x)%(2*np.pi))); z=-(depth*(1-q)**.8*(.72+.28*u(x,y)))*.72-34*(1-q**6)-20
        for sx,sy,sr,sd in st: e=max(0,1-math.hypot(x-sx,y-sy)/sr); z-=sd*e**1.3
        return z
    V={}
    def P(i,j):   # polar grid
        if (i,j) not in V:
            if i==0: x=y=0.
            else:
                n=6*i; a=2*np.pi*(j%n)/n; q=(i/N)**.92; jj=(r.uniform(-.25,.25) if i<N else 0); a+=jj*2*np.pi/n; e=edge(a%(2*np.pi))*q; x,y=e*math.cos(a),e*math.sin(a)
            V[(i,j)]=(x,y)
        return V[(i,j)]
    def topm(n): return 'tr_cliffg'                    # grass where it lies flat, bare rock where it breaks off: the shader finds the edge
    m.group('func_detail',75)
    for i in range(N):
        n0,n1=max(1,6*i),6*(i+1)
        for s_ in range(6):
            for k in range(i+1):
                A=P(i+1,(s_*(i+1)+k)%n1);B=P(i+1,(s_*(i+1)+k+1)%n1);C=P(i,(s_*i+k)%n0)
                T=[(A,B,C)]
                if k<i: D=P(i,(s_*i+k+1)%n0); T.append((B,D,C))
                for t in T:
                    p=[(x,y,hgt(x,y)) for x,y in t]; m.group('func_detail',75); m.tri(*p,[z-24 for *_,z in p],lambda q:'skip' if q[2]<-.6 else topm(q),sc)
                    m.group('func_detail_illusionary',75); m.tri(*[(x,y,z-24) for x,y,z in p],[under(x,y) for x,y in t],lambda q:'skip' if q[2]>.6 else topm(q),sc)
    m.group(); return hgt,edge
def broadleaf(m,x,y,z,h,r,mat='tr_leaf',lean=0,cards=9,solid=False):
    """an old round tree: the trunk swells at the foot and forks into the crown"""
    with m.own(144+4*cards): _broadleaf(m,x,y,z,h,r,mat,lean,cards)
def _broadleaf(m,x,y,z,h,r,mat,lean,cards):
    g=m.cur; m.group('func_detail',80); a=m.r.random()*6.28; tx,ty=x+lean*math.cos(a),y+lean*math.sin(a); P=lambda t,dz=0:np.array([x+(tx-x)*t,y+(ty-y)*t,z+h*t+dz])
    limb(m,None,[P(0,-16),P(.02),P(.10),P(.24),P(.42),P(.60)],[r*.25,r*.20,r*.135,r*.108,r*.095,r*.07],'tr_bark',.8,n=9,wob=.10)
    for i in range(4): b=a+i*1.65+.3; e=np.array([tx+math.cos(b)*r*.62,ty+math.sin(b)*r*.62,z+h*.74]); limb(m,None,bend(P(.36+.04*i),e,-r*.05,0,4),[r*.062,r*.05,r*.036,r*.016],'tr_bark',.6,n=6,wob=.06)
    C=[]
    for i in range(6): b=a+i*6.28/5; q=0 if i==5 else r*.54; C.append(((tx+q*math.cos(b),ty+q*math.sin(b),z+h*(.92 if i==5 else .74)+m.r.uniform(-.05,.05)*h),r*(.62 if i==5 else m.r.uniform(.44,.56))))
    crown(m,C,mat,cards=int(cards),size=1.15,parts=2); m.cur=g
def pine(m,x,y,z,h,r,mat='tr_pine',tiers=5,n=7):
    g=m.cur; m.group('func_detail'); m.cyl(x,y,z-14,z+h*.8,r*.12,r*.03,6,'tr_bark',.5); m.group('func_detail_illusionary',0); a0=m.r.random()
    for i in range(tiers):
        m._card=i%2; t=i/tiers; zb=z+h*(.12+.80*t); R=r*(1-t*.86); H=h*(.34-.10*t); 
        for k in range(n):   # star-shaped skirt: each bough a wedge, tips droop
            a=a0+i*.35+2*math.pi*k/n; w=math.pi/n; q=m.r.uniform(.85,1.1)*R; c=(x,y); tip=(x+q*math.cos(a),y+q*math.sin(a),zb-H*.16*m.r.uniform(.6,1.3)); p=lambda b,rr,zz:(x+rr*math.cos(b),y+rr*math.sin(b),zz)
            m.hull([p(a-w,R*.62,zb+H*.10),p(a+w,R*.62,zb+H*.10),tip,(x,y,zb+H),(x,y,zb+H*.18)],mat,.8)
    m._card=None; m.cur=g
def vista_arch():
    """a natural arch: one swept body of rock from foot to foot. The ground is at z -50, falling away to about -190 at one foot"""
    m=M('vista_arch',21); m.sky(); r=m.r; f=lattice(21); S=Surf(); m.group('func_detail',50); n=20
    P=[]; Q=[]                                          # the path and how thick the rock is along it
    for z in(-520,-380,-270,-170,-80,10,100,190,280,360): P.append((-(662-92*((z+520)/960)**.8),0,z)); Q.append(120+120*max(0,(120-z)/640)**1.5+18*math.exp(-((z+60)/120)**2))
    for k in range(1,24): a=math.pi*(1-k/24); P.append((570*math.cos(a),16*math.sin(3*a),430+650*math.sin(a))); Q.append(128-38*math.sin(a)**2)
    P+=[(-x,y,z) for x,y,z in P[9::-1]]; Q+=Q[9::-1]; P=np.array(P); Q=np.array(Q); T=np.gradient(P,axis=0)
    R=[rockring(c,t_,q,n,f,squash=1.12 if c[2]<440 else 1.,amp=(.36,.10),wl=(210,84)) for c,t_,q in zip(P,T,Q)]
    for q in R:                                         # beds of the stone: level steps in the flanks
        h=(q[:,2]+14*f(q/300.))/47.; k=(np.abs((h%1)-.5)*2)**2*13.*np.clip((1000-q[:,2])/300,.25,1); c=q.mean(0); d=q-c; q-=d/np.linalg.norm(d,axis=1)[:,None]*k[:,None]
    ringed(m,R,'tr_cliffm',2.,S)
    for x,L,w in((-206,112,30),(-150,60,17),(18,172,44),(66,84,21),(212,96,26)):      # what is left of the fallen roof
        y=r.uniform(-30,30); z=S.under(x,y); limb(m,None,[(x,y,z+74),(x+3,y,z+18),(x+r.uniform(-10,10),y+4,z-L*.40),(x+r.uniform(-14,14),y+2,z-L)],[w*2.3,w*1.45,w*.72,w*.16],'tr_cliff',1.4,n=9,wob=.22)
    for k,(i,a_,q,h) in enumerate(((7,20,.62,92),(8,200,.6,80),(11,110,.55,74),(12,-60,.66,70),(35,70,.6,84),(37,170,.62,92),(33,-70,.62,72),(30,240,.6,66),(17,60,.55,60),(25,130,.55,64),(21,90,.5,52))):      # harder knobs and shoulders standing out of the weathered rock
        c=R[i].mean(0); d=unit(R[i][int(a_/18)%n]-c); m.rock(c+d*Q[i]*q,h,'tr_cliffm',2.,sq=(1.15,1.,.8))
    m.group()
    for s in(-1,1):                                     # blocks that came down round the feet
        for k in range(6): a=r.random()*6.28; q=r.uniform(215,300); h=r.uniform(38,92); m.rock((s*640+math.cos(a)*q,math.sin(a)*q*.8,-62),h,'tr_cliffm',2.,sq=(1.1,.95,.85),root=170)
    for x,y in((-128,-8),(46,14),(196,4)): z=S.top(x,y); broadleaf(m,x,y,z-6,118,60,cards=6)
    for x,y in((-215,22),(-30,-40),(120,36),(265,-20)): bush(m,x,y,S.top(x,y)-5,r.uniform(20,30))
    for x,y,w,h in((-318,-58,130,330),(-128,-66,130,250),(118,-62,170,360),(338,-50,110,300),(-250,62,150,290),(-20,70,130,250),(262,58,130,320),(-70,0,120,170)): curtain(m,S,x,y,r.uniform(-8,8),w,h)
    return m
def carved(m,x,y,z,s,a=0):
    with m.push(x,y,z,a):
        for k in(-1,1): column(m,k*46*s,0,0,120*s,11*s,'tr_marble','tr_flag')
        m.box(-64*s,-13*s,120*s,64*s,13*s,134*s,'tr_marble',.8); m.hull([(i*66*s,j*15*s,134*s) for i in(-1,1) for j in(-1,1)]+[(0,j*15*s,166*s) for j in(-1,1)],'tr_flag',.8)
def isle1(name='vista_isle1',zw=-1396,w=96):
    m=M(name,31); m.sky(); r=m.r
    h,e=isle(m,640,760,31,10,flat=[(150,-60,120,8),(-180,120,150,34)],hill=34)
    # rotunda shrine
    with m.push(-180,120,30,0):
        m.group(); m.cyl(0,0,-20,6,128,124,16,'tr_flag',1.); m.cyl(0,0,6,13,112,110,16,{'top':('tr_marblef',1.),'side':'tr_marble'},1.)
        for i in range(8): a=2*math.pi*(i+.5)/8; column(m,92*math.cos(a),92*math.sin(a),13,132,10,'tr_marble')
        m.tube(0,0,145,165,108,78,16,'tr_marble',.8); m.group('func_detail',60); m.dome(0,0,165,104,72,'tr_slate',16,4,1.); m.group(); m.cyl(0,0,234,250,8,5,8,'tr_gold',.4); m.rock((0,0,258),11,'tr_gold',.4,16,(1,1,1),0)
        m.cyl(0,0,13,34,24,20,12,'tr_marble',.6); m.group('func_detail_illusionary'); m.hull([(0,0,40),(0,0,112)]+[(16*math.cos(a),16*math.sin(a),z) for a in np.arange(6)*1.047 for z in(62,86)],'tr_crystal',.5)
    m.group('func_detail',60)
    for x,y,q in((60,360,70),(330,250,54),(-430,-210,60),(420,-260,50)): m.rock((x,y,h(x,y)+q*.15),q,'tr_cliffm',2.,sq=(1,.9,1.1))
    # pond with falling water at the rim
    m.group(); px,py=250,-200
    m.group('func_detail_illusionary')
    a=math.atan2(-420,330)%(2*math.pi); wfall(m,a,e(a)+4,130,h,zw,w)
    for x,y,H_,R_ in((-20,-330,230,105),(-330,-60,250,115),(110,220,260,120),(380,60,220,100),(-120,420,210,95),(-470,150,200,90),(-250,-380,190,90)): broadleaf(m,x,y,h(x,y),H_,R_,lean=14)
    for i in range(9): a=r.random()*6.28;q=r.uniform(.4,.85)*600; x,y=q*math.cos(a),q*math.sin(a); bush(m,x,y,h(x,y)-6,r.uniform(24,38),cards=2)
    vines(m,e,h,14); return m
def wfall(m,a,er,inner,h,zw,w):
    """stream to the rim (angle a, radius er), then a curved curtain all the way down to zw (the water below, local z), with
    foam and mist where it lands. Drawn by scripts/tremor_falls.shader; each sheet's texture spans its width once."""
    g=m.cur; m.group('func_detail_illusionary'); TS_=TS; c,s_=math.cos(a),math.sin(a); z=h((er-inner)*c,(er-inner)*s_)+5; zr=z-14
    m.push(er*c,er*s_,0,math.degrees(a)); W=lambda ww:dict(sc=ww/TS_,off=(TS_/2,0))
    for i in range(3):
        x0,x1=[-inner+inner*q/3 for q in(i,i+1)]; z0,z1=[z-14*(q/3)**2 for q in(i,i+1)]; w0,w1=[w*(.62+.38*q/3) for q in(i,i+1)]
        m.hull([(x,k*ww/2,zz+o) for x,zz,ww in((x0,z0,w0),(x1,z1,w1)) for k in(-1,1) for o in(-4,0)],lambda n:'tr_wfall' if n[2]>.6 else 'skip',axis=(-1,0,0),**W(w))
    H=zr-zw; N=max(6,int(H/130))
    for lay,(ox,ws,dz) in enumerate(((0,1.,0),(9,.72,0),(17,.40,-10))):
        ww=w*ws; X=lambda t:ox+58*(t*H/1400)**.55+10*t
        for i in range(N):
            t0,t1=[(q/N)**1.35 for q in(i,i+1)]; za,zb=zr+dz*(i==0)-H*t0,zr-H*t1-(12 if i==N-1 else 0); g0,g1=[1+.30*t for t in(t0,t1)]
            m.hull([(X(t)+o,k*ww*gg/2,zz) for t,zz,gg in((t0,za,g0),(t1,zb,g1)) for k in(-1,1) for o in(-.5,.5)],lambda n:'tr_wfall' if abs(n[0])>.5 else 'skip',axis=(0,0,1),**W(ww*1.32))
    bx=70+58*(H/1400)**.55*.3
    m.card((bx,0,zw+5),(0,1,0),(1,0,0),w*3.6,w*3.6,'tr_wfoam')
    for i in range(5): q=i*math.pi/5; m.card((bx-6,0,zw+w*.62),(math.sin(q),math.cos(q),0),(0,0,1),w*2.9,w*1.35,'tr_wmist')
    m.__exit__(); m.cur=g
def vines(m,e,h,n):
    for i in range(n):
        a=m.r.random()*6.28; r=e(a)+3; w=m.r.uniform(80,150); H=m.r.uniform(130,260); x,y=r*math.cos(a),r*math.sin(a); ivy(m,x,y,h(x*.99,y*.99)-4,w,H,math.degrees(a)+90,2)
def isle2():
    m=M('vista_isle2',41); m.sky(); r=m.r; h,e=isle(m,470,580,41,9,flat=[(0,60,130,26)],hill=40,stal=6); m.group()
    with m.push(0,60,22,18):   # ruined watchtower
        m.cyl(0,0,-20,8,112,108,12,'tr_flag',1.); m.tube(0,0,8,150,86,66,12,'tr_graystone',1.,skip=(8,)); m.tube(0,0,150,160,92,64,12,'tr_flag',.8)
        for i in range(12):
            H=[200,232,260,268,250,214,176,0,0,170,182,190][i]
            if H: a0,a1=[2*math.pi*(i+q)/12+math.pi/12 for q in(0,1)]; m.hull([(R_*math.cos(t),R_*math.sin(t),z) for t in(a0,a1) for R_ in(66,84) for z in(158,H+(12 if t==a0 else -6))],'tr_graystone',1.)
        rubble(m,-96,-40,6,50,10,8,22,'tr_graystone'); ivy(m,0,-87,170,90,150); ivy(m,85,20,220,80,190,90)
    carved(m,-250,-120,h(-250,-120)-8,1.1,35)
    for x,y,H_,R_ in((250,-120,230,105),(-210,250,240,110),(190,290,200,95),(-60,-300,210,95),(-370,60,180,80)): broadleaf(m,x,y,h(x,y),H_,R_,lean=12)
    m.group('func_detail',60)
    for x,y,q in((320,120,56),(-110,-200,44),(120,-240,40)): m.rock((x,y,h(x,y)+q*.1),q,'tr_cliffm',2.)
    for i in range(6): a=r.random()*6.28;q=r.uniform(.4,.85)*440; x,y=q*math.cos(a),q*math.sin(a); bush(m,x,y,h(x,y)-6,r.uniform(22,34),cards=2)
    vines(m,e,h,11); return m
def isle3():
    m=M('vista_isle3',51); m.sky(); r=m.r; h,e=isle(m,790,960,51,11,flat=[(-60,40,210,44)],hill=54,stal=9)
    m.group()
    with m.push(-60,40,40,0):  # sky temple
        for i in range(3): m.bev(-190+i*16,-130+i*16,-20+i*9,190-i*16,130-i*16,i*9,'tr_flag',2,1.)
        z=18
        for x in(-132,-79,-26,26,79,132):
            for y in(-84,84): column(m,x,y,z,150,12,'tr_marble')
        for y in(-28,28):
            for x in(-132,132): column(m,x,y,z,150,12,'tr_marble')
        m.box(-100,-54,z,100,54,z+150,'tr_marble',1.); m.box(-20,-56,z,20,-52,z+92,{'side':('tr_doorb','fit')}); m.box(-154,-106,z+150,154,106,z+172,'tr_marble',1.)
        m.box(-160,-112,z+172,160,112,z+180,'tr_gold',.8); m.hull([(i*168,j*122,z+180) for i in(-1,1) for j in(-1,1)]+[(i*168,0,z+250) for i in(-1,1)],lambda n:'tr_slate' if n[2]>.2 else 'tr_marble',1.); m.beam((-172,0,z+251),(172,0,z+251),10,8,'tr_gold',.4)
    for a,w in((2.25,118),(2.98,84)): wfall(m,a,e(a)+4,190,h,-1496,w)   # both land in the Highland Tarn
    for x,y,H_,R_ in((-430,60,300,135),(330,300,280,130),(360,-180,300,140),(-250,-370,270,125),(40,-460,260,120),(-100,430,290,130),(560,60,240,110),(-560,-200,230,105),(200,520,230,105)): broadleaf(m,x,y,h(x,y),H_,R_,lean=16)
    m.group('func_detail',60)
    for x,y,q in((470,-380,95),(-420,360,85),(-600,120,70),(610,250,70)): m.rock((x,y,h(x,y)+q*.2),q,'tr_cliffm',2.,sq=(1,.9,1.2))
    for i in range(10): a=r.random()*6.28;q=r.uniform(.45,.85)*740; x,y=q*math.cos(a),q*math.sin(a); bush(m,x,y,h(x,y)-6,r.uniform(26,42),cards=2)
    vines(m,e,h,18); return m
def crag(m,x,y,z0,z1,r0,mat,lean=(0,0),sc=2.):
    with m.own(183): _crag(m,x,y,z0,z1,r0,mat,lean,sc)
def _crag(m,x,y,z0,z1,r0,mat,lean,sc):
    """a rock spire: three shards of one body, split and weathered into beds. mat: one texture for all of it"""
    g=m.cur; r=m.r; H=z1-z0; f=lattice(int(r.integers(1,9999))); m.group('func_detail',46)
    for k,(hh,rr,off) in enumerate(((1.,.72,0),(.66,.60,.50),(.40,.58,.74))):
        a=k*2.4+r.random()*.8; bx,by=x+off*r0*math.cos(a),y+off*r0*math.sin(a); n=11; h=H*hh; L=max(5,int(h/95)); ph=r.random()*6.28; R=[]; ax=r.uniform(.72,.95); tw=r.uniform(-.5,.5); T=np.sort(np.r_[0,(np.arange(1,L)+r.uniform(-.28,.28,L-1))/L,1.])
        for i,t in enumerate(T):
            q=r0*rr*((1-t)**.80*.93+.07)*(1+.35*max(0,.16-t)/.16); q*=1+(.075 if i%2 else -.05)*(1 if 0<i<L else 0)                # beds: some stand out, some are worn back
            c=np.array([bx+lean[0]*t*hh,by+lean[1]*t*hh,z0+h*t]); P=[]
            for j in range(n):
                b=ph+tw*t+2*math.pi*j/n; d=np.array([math.cos(b),math.sin(b)*ax,0.]); k_=1+.30*f((c+d*q)/210.)+.13*(1-3*abs(float(f((c+d*q)/90.+5)))); P.append(c+d*q*max(.45,k_)+np.array([0,0,.16*q*math.cos(b-ph)*(1 if 0<i<L else 0)]))
            R.append(P)
        m.skin(R,mat,sc)
    for i in range(4): a=r.random()*6.28; t=r.uniform(.04,.55); rr=r0*.62*(1-t)**.8; m.rock((x+lean[0]*t+math.cos(a)*rr,y+lean[1]*t+math.sin(a)*rr,z0+H*t),r0*r.uniform(.2,.34),mat,sc,sq=(1,1,1.2))
    m.cur=g
def spires():
    m=M('vista_spires',61); m.sky(); f='tr_cliffm'
    for x,y,z1,r0,l in((0,0,1420,250,(40,-20)),(-470,110,1020,215,(-30,30)),(420,-120,1150,225,(50,-10)),(800,120,820,190,(40,30)),(-740,-180,690,170,(-40,-20)),(200,270,700,165,(0,40)),(-200,-270,560,160,(-10,-40)),(640,-300,480,140,(20,-30))): crag(m,x,y,-420,z1,r0,f,l)
    m.group()
    for x,y,z1,r0,a in((0,0,1420,250,2.6),(-470,110,1020,215,4.4),(420,-120,1150,225,5.0),(800,120,820,190,2.2),(0,0,1420,250,5.3)): t=.34 if a!=5.3 else .5; q=r0*.52*(1 if t<.4 else .85); z=-420+(z1+420)*t; px,py=x+q*math.cos(a),y+q*math.sin(a); m.rock((px,py,z-46),78,f,2.,sq=(1.2,1.2,.6)); pine(m,px+18*math.cos(a),py+18*math.sin(a),z-6,160,54)
    return m
def falls():
    # rebuilt around the terrain: cliff face on the north side, river to the south
    from trace import terr
    m=M('vista_falls',71); m.sky(); r=m.r; O=(19328,1024,160); T=lambda x,y:terr(O[0]+x,O[1]+y)-O[2]; f='tr_cliffm'
    return m,T,f
def tree():
    """the world tree: the trunk swells into its own roots, the roots run out over the ground and under it. Ground at z -2. The gate to
    Aetherion stands at (-318,318): no root goes there"""
    m=M('vista_tree',81); m.sky(); r=m.r; f=lattice(81); S=Surf(); m.group('func_detail',80)
    roots=[(6,430,.95),(40,350,.8),(76,400,.9),(164,390,.9),(196,450,1.),(232,360,.8),(262,440,.95),(300,370,.8),(334,420,.95)]
    th=[]; fold=[]                                       # ring points: both flanks and the crest of every root, and the fold between two
    for i,(a,_,_) in enumerate(roots): b=roots[(i+1)%9][0]+(360 if i==8 else 0); th+=[a-11,a,a+11,(a+b)/2]; fold.append(len(th)-1)
    th=np.radians(th); n=len(th); H=[-230,-120,-50,-8,24,58,98,145,205,290,390,500,610,710,800,880,950]; R=[]; CT=[]
    lean=lambda z:np.array([10*math.sin(z/330.)+z*.028,8*math.cos(z/270.)-8-z*.018,z])
    for z in H:
        b=118+92*math.exp(-(max(z,-20)+20)/150)+20*math.exp(-((z-930)/120)**2)-8*math.exp(-((z-560)/200)**2); q=np.full(n,b)
        for a,L,w in roots:
            d=(th-math.radians(a+7*math.sin(z/160.))+math.pi)%(2*math.pi)-math.pi; q+=w*128*math.exp(-max(z+10,0)/92)*np.exp(-(d/.18)**2); q+=w*13*math.exp(-abs(z-250)/330)*np.exp(-(d/.2)**2)      # the root's ridge climbs the trunk
        c=lean(z); D=np.stack([np.cos(th),np.sin(th),0*th],1); k=1+.10*f((c+D*b)/170.)+.045*f((c+D*b)/62.+5); CT.append(c); R.append(c+D*(q*k)[:,None])
    ringed(m,R,'tr_barkm',1.6,S,around=9,along=150.,centres=CT,split=lambda k:fold if H[k]<290 else None)
    for i,(a,L,w) in enumerate(roots):                       # roots over the ground
        a=math.radians(a); s=1 if i%2 else -1; W=lambda u,b:(u*math.cos(a+b),u*math.sin(a+b)); g=-2; k=.10*s
        p=[(*W(112,0),g+92*w),(*W(188,0),g+44*w),(*W(262,k*.5),g+13),(*W(262+(L-262)*.4,k*1.3),g+2),(*W(262+(L-262)*.75,k*.8),g-7),(*W(L+30,k*.1),g-34)]; limb(m,None,p,[58*w,54*w,42*w,30*w,20*w,9],'tr_barkm',1.3,n=11,flat=[1.2,1.1,.95,.85,.8,.8],wob=.13)
        if L>380: b=k*1.0-.30*s; q=[p[2],(*W(320,k*.2-.12*s),g+4),(*W(385,b),g-4),(*W(450,b-.05*s),g-30)]; limb(m,None,q,[27*w,23*w,15*w,7],'tr_barkm',1.2,n=8,flat=[.9,.85,.8,.8],wob=.12)
    # limbs, every one forked twice
    tips=[]; top=lean(950); m.group('func_detail',80)
    for i in range(9):
        a=2*math.pi*(i+.25*(i%3))/9+r.uniform(-.1,.1); z=(640,760,860)[i%3]+r.uniform(-20,20); el=r.uniform(.30,.62); L=r.uniform(500,620); c=lean(z); d=np.array([math.cos(a)*math.cos(el),math.sin(a)*math.cos(el),math.sin(el)]); s=1 if i%2 else -1
        p=bend(c+d*(70,70,20),c+d*L+np.array([0,0,60]),42,26*s,6); w=(58,50,45)[i%3]; limb(m,S,p,[w*1.42,w*1.02,w*.82,w*.62,w*.42,w*.2],'tr_barkm',1.3,n=12,wob=.09); tips.append((p[-1],1.))
        for k,(t_,b,l) in enumerate(((2,.62*s,.50),(3,-.66*s,.42),(4,.5*s,.26))):
            q=p[t_]; e=q+np.array([math.cos(a+b)*math.cos(el+.18),math.sin(a+b)*math.cos(el+.18),math.sin(el+.18)])*L*l; w2=w*(.52,.42,.30)[k]; bp=bend(q,e,14,-10*s,4); limb(m,S,bp,[w2*1.1,w2*.8,w2*.55,w2*.24],'tr_barkm',1.,n=8,wob=.08); tips.append((e,.8))
    for i in range(4):
        a=.4+i*1.57+r.uniform(-.2,.2); d=np.array([math.cos(a)*.34,math.sin(a)*.34,1.]); e=top+d*(370,370,400)+np.array([0,0,-40]); limb(m,S,bend(top-(0,0,70),e,0,24,6),[104,84,60,42,28,13],'tr_barkm',1.3,n=12,wob=.09); tips.append((e,1.))
    # the crown: clumps round the end of every branch, and a shell over them
    C=[(t_+np.array([0,0,44]),r.uniform(150,185)*(.9+.25*(k-.8))) for t_,k in tips]
    for k,(el,n_,R_) in enumerate(((12,14,820),(33,12,760),(58,8,570),(82,4,300))):
        for i in range(n_): a=2*math.pi*(i+.5*(k%2))/n_+r.uniform(-.12,.12); q=R_*r.uniform(.92,1.08)*math.cos(math.radians(el)); C.append((np.array([q*math.cos(a)+top[0],q*math.sin(a)+top[1],1130+650*math.sin(math.radians(el))*r.uniform(.94,1.05)]),r.uniform(165,225)))
    print('cards left out',crown(m,C,cards=13))
    # vines from the limbs, ivy up two sides of the trunk
    m.group()
    for i in range(16):
        a=r.random()*6.28; q=r.uniform(230,560); x,y=top[0]+q*math.cos(a),top[1]+q*math.sin(a); z=S.under(x,y,300)
        if z is None or z<520: continue
        curtain(m,_Above(S,300),x,y,math.degrees(a)+r.uniform(-25,25),r.uniform(70,130),r.uniform(170,320),bite=9)
    climber(m,R,17,22,3,9); climber(m,R,28,34,3,11); climber(m,R,4,9,3,8)
    m.group()
    for x,y in((-150,250),(-250,205)): m.dlight((x,y,90),380,'0.55 0.85 0.6')
    return m
class _Above:
    """a surface seen from height z0 up: what hangs from a limb must not find the root below it"""
    def __init__(s,S,z0): s.S,s.z=S,z0
    def under(s,x,y): return s.S.under(x,y,s.z)
def vf():
    m,T,f=falls(); r=m.r
    m.group('func_detail',50)
    # stepped river course: pools descending from the plateau (north) to the river (south)
    cx=lambda y:30*math.sin(y/210.); Y=[400,290,185,80,-25,-130,-235,-340,-450]; W=[70,84,78,92,86,98,92,112,130]; L=[]
    for i,y in enumerate(Y):   # each pool sits just above the ground at its upstream end
        z=max(T(cx(y)+k*W[i],y-q) for k in(-1,-.5,0,.5,1) for q in(0,30,60))+14; L.append((y,min(z,(L[-1][1]-34) if L else 9999)))
    L[-1]=(L[-1][0],max(-150,L[-1][1])); print('pools',[(a,round(b)) for a,b in L])
    for i,(y,z) in enumerate(L):
        x=cx(y); w=W[i]; yn=L[i+1][0] if i+1<len(L) else y-190; b=min(T(x,y),T(x,yn),z)-90
        # rock bed + side walls
        m.hull([(x+k*(w+70),yy,zz) for k in(-1,1) for yy in(yn+6,y+30) for zz in(b,z-16)],f,2.)
        for k in(-1,1):
            for q in range(3): yy=y+20-(y-yn)*(q+.3)/3; h=r.uniform(40,85); m.rock((x+k*(w+r.uniform(20,40)),yy,z-10),h,f,2.,sq=(1,1.05,1.1))
            if i<8: m.rock((x+k*(w+95),(y+yn)/2,z-50),r.uniform(90,125),f,2.,sq=(1,1.1,1.1))
        # lip stones that split the fall
        if i+1<len(L): m.rock((x+r.uniform(-.3,.3)*w,yn+8,z-12),r.uniform(20,30),f,1.4,sq=(1.2,.8,.9))
    m.group()
    m.group('func_detail_illusionary')
    for i,(y,z) in enumerate(L):
        x=cx(y); w=W[i]; yn=L[i+1][0] if i+1<len(L) else y-190; m.box(x-w-20,yn,z-14,x+w+20,y+18,z,'*swater4',1.)
    for i in range(len(L)-1):
        y=L[i+1][0]; z0,z1=L[i][1],L[i+1][1]; x=cx(L[i][0]); w=W[i]*.86; N=4
        for q in range(N):
            a,b=[(y+4-22*math.sin(math.pi/2*(t/N)),z0+1-(z0-z1+10)*(t/N)**1.5,w*(1+.06*t)) for t in(q,q+1)]
            m.hull([(x+k*ww,yy+o,zz) for yy,zz,ww in(a,b) for k in(-1,1) for o in(-3,3)],'tr_ice',1.2)
        for k in range(4): m.rock((x+(-1.5+k)*w*.5,y-26,z1+2),r.uniform(12,22),'tr_snow',.8,14,(1.3,.9,.5),.2)   # foam
    # flanking cliffs and pines seated on the terrain
    m.group('func_detail',50)
    for x,y,q in((-260,420,110),(270,410,105),(-280,220,100),(280,240,100),(-270,0,95),(280,-20,95),(-280,-220,90),(290,-240,90),(-300,-440,80),(310,-430,85)): m.rock((x,y,T(x,y)+q*.15),q,f,2.,sq=(1,1.1,1.15))
    m.group()
    for x,y,h in((-420,330,230),(400,330,240),(-390,60,210),(400,80,220),(-340,-180,190),(360,-190,200),(-300,560,220),(330,570,220)): pine(m,x,y,T(x,y)-4,h,h*.33)
    for x,y in((-190,-380),(210,-400),(-230,100),(240,60)): bush(m,x,y,T(x,y)-6,34)
    return m
ALL={'vista_arch':vista_arch,'vista_isle1':isle1,'vista_isle1b':lambda:isle1('vista_isle1b',-1196),'vista_isle2':isle2,'vista_isle3':isle3,'vista_spires':spires,'vista_tree':tree,'vista_falls':vf}
if __name__=='__main__':
    for n in sys.argv[1:] or ALL:
        m=ALL[n](); b=build(m); print(n,'brushes',m.nb,'size',os.path.getsize(b))
