import sys; from bl import *; from parts import *
def noise1(m,n,oct=3,amp=1.):
    r=m.r; v=np.zeros(n); t=np.arange(n)*2*np.pi/n
    for k in range(1,oct+1): v+=np.cos(t*(k+1)*1+r.random()*6.28)*r.uniform(.5,1)/k+np.cos(t*(2*k+3)+r.random()*6.28)*.35/k
    return v*amp
class F2:
    def __init__(s,r,wl,n=6): s.k=[(r.uniform(-1,1,2),r.random()*6.28,1/(1+i*.35)) for i in range(n)]; s.wl=wl; s.k=[(unit(a)*2*np.pi/(wl/(1+i*.6)),p,w) for i,(a,p,w) in enumerate(s.k)]
    def __call__(s,x,y): return sum(w*math.sin(k[0]*x+k[1]*y+p) for k,p,w in s.k)/2.2
def pillar(m,cx,cy,z0,z1,r0,r1,n,levels,mat,cap=None,seed=0,lean=(0,0),rough=.16,flare=.25,ledge=.10,sc=2.):
    """eroded rock column; returns (top centre, radii)"""
    base=noise1(m,n,3,rough); R=[]
    for i in range(levels+1):
        t=i/levels; r=r0+(r1-r0)*t**.8+r0*flare*(1-t)**4; led=(1+(ledge if i%2 else -ledge)*m.r.uniform(.4,1.2)); tw=noise1(m,n,3,rough*.45)
        R.append(((cx+lean[0]*t+m.r.uniform(-1,1)*r*.05,cy+lean[1]*t+m.r.uniform(-1,1)*r*.05,z0+(z1-z0)*t+(m.r.uniform(-.25,.25)*(z1-z0)/levels if 0<i<levels else 0)),list(np.maximum(.35,1+base+tw)*r*led)))
    f=mat if cap is None else (lambda q:cap if q[2]>.62 else mat)
    for (c0,q0),(c1,q1) in zip(R,R[1:]): m.hull([(c[0]+q[j]*math.cos(6.2832*j/n),c[1]+q[j]*math.sin(6.2832*j/n),c[2]) for c,q in((c0,q0),(c1,q1)) for j in range(n)],f,sc,cyl=(c0[0],c0[1],float(np.mean(q0))))
    return R[-1]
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
    def topm(n): return top if n[2]>.55 else (matm if n[2]>-.2 else mat)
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
    g=m.cur; m.group('func_detail',89); a=m.r.random()*6.28; tx,ty=x+lean*math.cos(a),y+lean*math.sin(a); n=7
    m.loft([((x,y,z-14),[r*.20]*n),((x+(tx-x)*.1,y+(ty-y)*.1,z+h*.10),[r*.115]*n),((x+(tx-x)*.5,y+(ty-y)*.5,z+h*.40),[r*.09]*n),((tx,ty,z+h*.72),[r*.055]*n)],'tr_bark',.7)
    for i in range(3): b=a+i*2.1; m.beam((x+(tx-x)*.5,y+(ty-y)*.5,z+h*.36),(tx+math.cos(b)*r*.6,ty+math.sin(b)*r*.6,z+h*.66),r*.09,r*.09,'tr_bark',.5,round_=6,taper=.5)
    m.group('func_detail_illusionary',89)
    for i in range(6):
        b=a+i*6.28/5; q=0 if i==5 else r*.52; m.rock((tx+q*math.cos(b),ty+q*math.sin(b),z+h*(.90 if i==5 else .72)+m.r.uniform(-.05,.05)*h),r*(.66 if i==5 else m.r.uniform(.46,.6)),mat,1.,20,(1,1,.78),.16)
    m.group('func_detail_illusionary')
    for i in range(cards):
        b=m.r.random()*6.28; e=m.r.uniform(-.2,.9); q=r*.86*math.cos(e); m.card((tx+q*math.cos(b),ty+q*math.sin(b),z+h*.76+r*.62*math.sin(e)),(math.cos(b+1.57+m.r.uniform(-.5,.5)),math.sin(b+1.57),m.r.uniform(-.3,.3)),(0,0,1),r*.9,r*.8,'{tr_leafc',.4)
    m.cur=g
def pine(m,x,y,z,h,r,mat='tr_pine',tiers=5,n=7):
    g=m.cur; m.group('func_detail'); m.cyl(x,y,z-14,z+h*.8,r*.12,r*.03,6,'tr_bark',.5); m.group('func_detail_illusionary',0); a0=m.r.random()
    for i in range(tiers):
        m._card=i%2; t=i/tiers; zb=z+h*(.12+.80*t); R=r*(1-t*.86); H=h*(.34-.10*t); 
        for k in range(n):   # star-shaped skirt: each bough a wedge, tips droop
            a=a0+i*.35+2*math.pi*k/n; w=math.pi/n; q=m.r.uniform(.85,1.1)*R; c=(x,y); tip=(x+q*math.cos(a),y+q*math.sin(a),zb-H*.16*m.r.uniform(.6,1.3)); p=lambda b,rr,zz:(x+rr*math.cos(b),y+rr*math.sin(b),zz)
            m.hull([p(a-w,R*.62,zb+H*.10),p(a+w,R*.62,zb+H*.10),tip,(x,y,zb+H),(x,y,zb+H*.18)],mat,.8)
    m._card=None; m.cur=g
def vista_arch():
    m=M('vista_arch',21); m.sky(); m.group('func_detail',50); f=lambda q:'tr_cliffm' if q[2]>.35 else 'tr_cliff'; n=10
    for s in(-1,1):
        pillar(m,s*640,0,-520,470,200,118,n,8,f,None,0,(-s*70,0),.15,.30,.09)
        for i in range(5): a=m.r.random()*6.28; m.rock((s*650+math.cos(a)*200,math.sin(a)*130,-300+m.r.uniform(-60,60)),m.r.uniform(55,105),f,2.,sq=(1,.8,.9))
    # the span: a swept, eroded ring of rock
    K=15; nn=10; prof=noise1(m,nn,2,.10)
    def ring(k):
        t=math.pi*k/K; rr=128-34*math.sin(t)+12*math.cos(k*2.3)+m.r.uniform(-8,8); c=np.array([575*math.cos(t),14*math.sin(t*3),440+640*math.sin(t)]); T=np.array([-575*math.sin(t),0,640*math.cos(t)]); T/=np.linalg.norm(T); N=np.array([T[2],0,-T[0]]); B=np.array([0,1.,0]); w=noise1(m,nn,2,.07)
        return [c]+[c+rr*(1+prof[i]+w[i])*(math.cos(2*math.pi*i/nn)*N+math.sin(2*math.pi*i/nn)*B) for i in range(nn)]
    G=[ring(k) for k in range(K+1)]
    for A,B in zip(G,G[1:]):
        for i in range(nn): j=(i+1)%nn; m.hull([A[0],A[i+1],A[j+1],B[0],B[i+1],B[j+1]],f,2.)
    # broken crown and hanging rock
    for x,z,r in((-130,1090,90),(60,1105,75),(230,1040,80),(-330,960,70)): m.rock((x,m.r.uniform(-30,30),z),r,f,2.,sq=(1.3,.9,.55))
    for x,l in((-210,150),(-90,90),(40,190),(170,110)): t=math.acos(max(-1,min(1,x/575))); zc=440+640*math.sin(t)-80; m.cyl(x,m.r.uniform(-30,30),zc-l,zc+30,6,42,7,'tr_cliff',2.)
    m.group()
    for x,z,w,h in((-300,870,130,200),(120,960,150,240),(330,800,120,180),(-60,975,110,170)): ivy(m,x,-102,z,w,h); ivy(m,x+30,102,z,w,h,180)
    for x,y in((-120,0),(50,-20),(190,16)): t=math.acos(x/575); broadleaf(m,x,y,440+640*math.sin(t)+86,120,62,cards=6)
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
    for x,y,q in((60,360,70),(330,250,54),(-430,-210,60),(420,-260,50)): m.rock((x,y,h(x,y)+q*.15),q,lambda n:'tr_cliffm' if n[2]>.3 else 'tr_cliff',2.,sq=(1,.9,1.1))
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
    for x,y,q in((320,120,56),(-110,-200,44),(120,-240,40)): m.rock((x,y,h(x,y)+q*.1),q,lambda n:'tr_cliffm' if n[2]>.3 else 'tr_cliff',2.)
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
    for x,y,q in((470,-380,95),(-420,360,85),(-600,120,70),(610,250,70)): m.rock((x,y,h(x,y)+q*.2),q,lambda n:'tr_cliffm' if n[2]>.3 else 'tr_cliff',2.,sq=(1,.9,1.2))
    for i in range(10): a=r.random()*6.28;q=r.uniform(.45,.85)*740; x,y=q*math.cos(a),q*math.sin(a); bush(m,x,y,h(x,y)-6,r.uniform(26,42),cards=2)
    vines(m,e,h,18); return m
def crag(m,x,y,z0,z1,r0,f,lean=(0,0),sc=2.):
    """angular rock spire: a bundle of tilted, stepped shards with ledges"""
    r=m.r; H=z1-z0
    for k,(hh,rr,off) in enumerate(((1.,.70,0),(.70,.60,.46),(.42,.60,.70))):
        a=k*2.4+r.random()*.8; bx,by=x+off*r0*math.cos(a),y+off*r0*math.sin(a); n=6; L=max(2,int(5*hh)); ph=r.random(); P=[]
        for i in range(L+1):
            t=i/L; R=r0*rr*(1-t)**.72*(1.25 if i==0 else 1)+r0*.07; dz=r.uniform(-.05,.05)*H if 0<i<L else 0; cx,cy=bx+lean[0]*t*hh,by+lean[1]*t*hh; tl=r.uniform(-.35,.35,2)
            P.append([(cx+R*q*math.cos(ph+2*math.pi*j/n),cy+R*q*math.sin(ph+2*math.pi*j/n),z0+H*hh*t+dz+R*(tl[0]*math.cos(ph+2*math.pi*j/n)+tl[1]*math.sin(ph+2*math.pi*j/n))*.8*(0 if i==0 else 1)) for j,q in enumerate(r.uniform(.72,1.12,n))])
        for i in range(L):
            up=[(px+(px-np.mean([q[0] for q in P[i+1]]))*.16,py+(py-np.mean([q[1] for q in P[i+1]]))*.16,pz) for px,py,pz in P[i+1]] if i+1<L else P[i+1]
            m.hull(P[i]+up,f,sc)
    for i in range(3): a=r.random()*6.28; t=r.uniform(.05,.6); rr=r0*.75*(1-t)**.8; m.rock((x+lean[0]*t+math.cos(a)*rr,y+lean[1]*t+math.sin(a)*rr,z0+H*t),r0*r.uniform(.2,.34),f,sc,sq=(1,1,1.3))
def spires():
    m=M('vista_spires',61); m.sky(); m.group('func_detail',35); f=lambda q:'tr_cliffm' if q[2]>.5 else 'tr_cliff'
    for x,y,z1,r0,l in((0,0,1420,250,(40,-20)),(-470,110,1020,215,(-30,30)),(420,-120,1150,225,(50,-10)),(800,120,820,190,(40,30)),(-740,-180,690,170,(-40,-20)),(200,270,700,165,(0,40)),(-200,-270,560,160,(-10,-40)),(640,-300,480,140,(20,-30))): crag(m,x,y,-420,z1,r0,f,l)
    m.group()
    for x,y,z1,r0,a in((0,0,1420,250,2.6),(-470,110,1020,215,4.4),(420,-120,1150,225,5.0),(800,120,820,190,2.2),(0,0,1420,250,5.3)): t=.34 if a!=5.3 else .5; q=r0*.52*(1 if t<.4 else .85); z=-420+(z1+420)*t; px,py=x+q*math.cos(a),y+q*math.sin(a); m.rock((px,py,z-46),78,f,2.,sq=(1.2,1.2,.6)); pine(m,px+18*math.cos(a),py+18*math.sin(a),z-6,160,54)
    return m
def falls():
    # rebuilt around the terrain: cliff face on the north side, river to the south
    from trace import terr
    m=M('vista_falls',71); m.sky(); r=m.r; O=(19328,1024,160); T=lambda x,y:terr(O[0]+x,O[1]+y)-O[2]; f=lambda q:'tr_cliffm' if q[2]>.45 else 'tr_cliff'
    return m,T,f
def tree():
    m=M('vista_tree',81); m.sky(); r=m.r; n=14; m.group('func_detail',70)
    base=noise1(m,n,3,.12); R=[]
    for z,rad,fl in((-330,300,.34),(-120,270,.34),(-40,235,.30),(40,186,.22),(160,150,.14),(340,128,.10),(560,116,.09),(780,112,.08),(960,128,.10)):
        w=noise1(m,n,2,.04); R.append(((r.uniform(-8,8)+z*.03,r.uniform(-8,8)-z*.02,z),[rad*(1+base[i]*(.6)+w[i]+fl*(1 if i%2 else -1)*.7) for i in range(n)]))
    m.loft(R,'tr_bark',2.)
    c=np.array(R[-1][0])
    # buttress roots: leave the teleporter side (-318..-190, 318..446) clear
    for a,L in((10,430),(52,360),(168,400),(205,440),(243,360),(285,430),(325,380)):
        a=math.radians(a); d=np.array([math.cos(a),math.sin(a)]); q=np.array([-d[1],d[0]]); pts=[(120,140,46),(210,48,42),(300,-8,34),(L,-62,20)]; b=r.uniform(-60,60)
        P=[(d*u+q*b*(i/3)**2,z,w) for i,(u,z,w) in enumerate(pts)]
        for (p0,z0,w0),(p1,z1,w1) in zip(P,P[1:]): m.hull([(*(p+q*k*w),z+o) for p,z,w in((p0,z0,w0),(p1,z1,w1)) for k,o in((-1,-150),(1,-150),(-.8,-20),(.8,-20),(-.3,w*.35),(.3,w*.35))],'tr_bark',1.6)
    # limbs
    tips=[]
    for i in range(9):
        a=2*math.pi*i/9+r.uniform(-.15,.15); el=r.uniform(.35,.75); L=r.uniform(430,560); z=r.uniform(720,930); p=np.array([c[0]+60*math.cos(a),c[1]+60*math.sin(a),z]); d=np.array([math.cos(a)*math.cos(el),math.sin(a)*math.cos(el),math.sin(el)]); mid=p+d*L*.5+np.array([0,0,-30]); e=p+d*L+np.array([0,0,50]); m.beam(p,mid,96,96,'tr_bark',1.4,round_=8,taper=.72); m.beam(mid-(mid-p)*.03,e,68,68,'tr_bark',1.4,round_=8,taper=.5); tips.append(e)
        for s in(-1,1): b=a+s*.6; q=mid+np.array([math.cos(b),math.sin(b),.7])*230; m.beam(mid,q,44,44,'tr_bark',1.2,round_=6,taper=.45); tips.append(q)
    m.beam(c-(0,0,60),c+(20,-10,430),180,180,'tr_bark',1.6,round_=9,taper=.45); tips.append(c+np.array([10,0,520]))
    # canopy: a shell of leaf clumps with gaps, fringed with leaf cards
    m.group('func_detail_illusionary',89); C=[]
    for i,t in enumerate(tips): C.append((t+np.array([0,0,60]),r.uniform(190,250) if i<len(tips)-1 else 300))
    for k,(el,n_,R_) in enumerate(((8,13,800),(32,11,740),(58,7,560),(84,3,300))):
        for i in range(n_): a=2*math.pi*(i+.5*k)/n_+r.uniform(-.12,.12); q=R_*r.uniform(.9,1.12)*math.cos(math.radians(el)); C.append((np.array([q*math.cos(a),q*math.sin(a),1190+620*math.sin(math.radians(el))*r.uniform(.92,1.06)]),r.uniform(170,235)))
    for p,rr in C: m.rock(p,rr,'tr_leaf',1.6,18,(1.1,1.1,.74),.2)
    m.group('func_detail_illusionary')
    for i in range(150):
        p,rr=C[r.integers(len(C))]; a=r.random()*6.28; e=r.uniform(-.5,1.1); p=p+rr*1.02*np.array([math.cos(a)*math.cos(e),math.sin(a)*math.cos(e),.74*math.sin(e)]); s=r.uniform(170,260); m.card(p,(math.cos(a+1.57+r.uniform(-.6,.6)),math.sin(a+1.57),r.uniform(-.3,.3)),(r.uniform(-.2,.2),0,1),s,s*.9,'{tr_leafc',.5)
    m.group()
    for i in range(12): a=r.random()*6.28; q=r.uniform(200,620); L=r.uniform(170,300); ivy(m,q*math.cos(a),q*math.sin(a),r.uniform(900,1010),L*.6,L,r.uniform(0,180))
    # climbing ivy + glowing shrine lanterns at the foot
    for a in(200,250,300,340): t=math.radians(a); ivy(m,158*math.cos(t),158*math.sin(t),330,130,280,a+90,6)
    m.group()
    for x,y in((-150,250),(-250,205)): m.dlight((x,y,90),380,'0.55 0.85 0.6')
    return m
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
