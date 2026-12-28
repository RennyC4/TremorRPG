"""World overhaul props: cave mouths, stone ring, desert obelisk, summit cairn, ice spires."""
import sys,os,math; from bl import *; from parts import *; from organic import *
def mouth(name,mt,seed,torch=True):
    """the way into a cave: a weathered brow of rock in one piece, blocks leaning on its feet. Opening: x -128..128, z 0..240, front = -y"""
    m=M(name,seed); m.sky(); r=m.r; f=lattice(seed); m.group('func_detail',50); n=14; P=[]; Q=[]
    for x,y,z,q in((-236,34,-120,104),(-228,26,-40,97),(-221,20,40,88),(-215,16,112,82),(-208,14,176,79),(-192,16,236,77),(-158,18,290,74),(-106,20,322,74),(-40,20,334,76)): P.append((x,y,z)); Q.append(q)
    P+=[(-x+r.uniform(-4,4),y,z+r.uniform(-4,4)) for x,y,z in P[::-1]]; Q+=[q*r.uniform(.98,1.06) for q in Q[::-1]]; P=np.array(P,float); T=np.gradient(P,axis=0); R=[]
    for c,t_,q in zip(P,T,Q):
        g=rockring(c,t_,q,n,f,amp=(.22,.10),wl=(150,58)); 
        # never into the opening: push back whatever reaches in
        lim=np.where((g[:,2]<244)&(np.abs(g[:,0])<133)&(c[2]<250),1,0); g[:,0]=np.where(lim==1,np.sign(c[0])*133,g[:,0]); R.append(g)
    ringed(m,R,mt,1.4)
    m.group()
    for s in(-1,1):
        for y,z,q,x in((-58,8,64,250),(-84,-14,44,206),(-30,96,50,286),(12,214,58,258),(20,300,56,196),(-104,-20,30,262)): m.rock((s*(x+r.uniform(-8,8)),y,z),q,mt,1.4,sq=(1.05,.9,.95),root=60 if z<20 else 0)
    for x,z,q in((-64,372,58),(34,384,66),(118,356,54)): m.rock((x,30+r.uniform(-8,8),z),q,mt,1.4,sq=(1.1,.9,.7))
    for k in range(9): a=r.uniform(-1,1); x=(1 if a>0 else -1)*r.uniform(150,260); m.rock((x,-r.uniform(60,170),2),r.uniform(9,20),mt,1.)
    if torch:
        m.group('func_detail'); m.beam((146,-92,-20),(150,-88,86),9,9,'tr_logs',.4); m.prop('lantern',(150,-88,87)); m.dlight((140,-100,110),260)
    return m
def megalith(m,x,y,z0,h,w,d,a,lean=0.,mat='tr_cliffm',top=.82):
    """one raised stone, hewn on its broad sides and weathered: w across, d deep, h over the ground"""
    r=m.r; f=lattice(int(r.integers(1,9999))); R=[]; g=m.cur; m._pg=m._pg%200+1; m.group('func_detail',38,_phong_group=str(m._pg)); Z=[z0,z0*.3,h*.18,h*.42,h*.66,h*.86,h*.97]; n=14
    with m.push(x,y,0,a):
        for i,z in enumerate(Z):
            t=max(0,z/h); k=(1-(1-top)*t)*(1 if i<6 else .72); P=[]
            for j in range(n):
                b=2*math.pi*(j+.5)/n; c,s=math.cos(b),math.sin(b); u,v=np.sign(c)*abs(c)**.45*w/2,np.sign(s)*abs(s)**.45*d/2; q=1+.13*float(f(np.array([u,v,z])/62.))+.05*float(f(np.array([u,v,z])/21.+3)); P.append((u*k*q+lean*z*.2,v*k*q,z+(u*.16 if i==6 else u*.05*(i>2))))
            R.append(P)
        m.hull([p for q in R for p in q],mat,1.2,merge=.9966)
    m.cur=g
def stonering():
    """a ring of raised stones, three pairs still with their lintels, two fallen"""
    m=M('stonering',21); m.sky(); m.group(); r=m.r; n=11; R0=300; P=[]
    for i in range(n):
        a=2*math.pi*i/n; x,y=R0*math.cos(a),R0*math.sin(a); H=r.uniform(170,215); H=192. if i in(0,1,2,5,6) else H; fallen=i in(4,8); q=r.uniform(-6,6)
        if fallen:
            with m.push(x,y,0,math.degrees(a)+q): limb(m,None,[(-62,0,2),(-30,0,4),(30,3,5),(96,0,3),(150,-3,0)],[27,33,35,31,20],'tr_cliffm',1.2,n=11,wob=.10,flat=[.62]*5)
        else: megalith(m,x,y,-44,H,44+r.uniform(-4,6),84+r.uniform(-8,8),math.degrees(a)+q*(0 if H==192 else 1),0 if H==192 else r.uniform(-.25,.25),top=.9 if H==192 else .8)
        P.append((a,H,fallen))
    for i in(0,1,5):   # lintels, resting on both stones
        a,b=P[i],P[i+1]; z=192*.93+13; p=lambda q:np.array((R0*math.cos(q),R0*math.sin(q),z)); u,v=p(a[0]),p(b[0]); d=unit(v-u); k=38 if i!=1 else 30; limb(m,None,[u-d*k,u-d*k*.4,u+(v-u)*.5+(0,0,2),v+d*k*.4,v+d*k],[20,25,26,25,19],'tr_cliffm',1.2,n=12,wob=.07,flat=[.72]*5)
    m.cyl(0,0,-60,2,124,120,14,'tr_flag',1.); m.cyl(0,0,2,16,108,105,14,'tr_flag',1.); m.bev(-50,-25,16,50,25,52,'tr_graystone',2,.8); m.bev(-60,-33,52,60,33,64,'tr_marble',2.5,1.1)
    for k in range(6): a=k*1.05+.3; m.rock((R0*1.25*math.cos(a),R0*1.25*math.sin(a),0),r.uniform(16,34),'tr_cliffm',1.,root=30)
    m.dlight((0,0,120),300,col='0.45 0.75 1'); return m
def obelisk():
    m=M('obelisk',22); m.sky(); m.group(); r=m.r; S='tr_sandblk'
    for k,(q,z) in enumerate(((150,16),(118,32),(86,48))): m.box(-q,-q,z-16 if k else -60,q,q,z,S,1.)
    m.hull([(x*k,y*k,z) for x in(-34,34) for y in(-34,34) for z,k in((48,1),(410,.62))]+[(0,0,462)],S,1.); m.hull([(x,y,z) for x in(-23,23) for y in(-23,23) for z in(408,412)]+[(0,0,464)],'tr_gold',.6)
    for i in range(8):   # broken colonnade
        a=2*math.pi*(i+.5)/8; x,y=360*math.cos(a),360*math.sin(a); H=(230,90,228,40,226,140,64,230)[i]; m.box(x-40,y-40,-60,x+40,y+40,10,S,.8); m.cyl(x,y,10,H,26,22,12,S,1.)
        if H>220: m.box(x-34,y-34,H,x+34,y+34,H+20,S,.8)
        elif H<100: m.beam((x*1.28-60,y*1.28-40,18),(x*1.28+60,y*1.28+40,14),46,46,S,1.,round_=10)
    a,b=[2*math.pi*(i+.5)/8 for i in(7,0)]; m.beam((360*math.cos(a),360*math.sin(a),262),(360*math.cos(b),360*math.sin(b),262),44,26,S,1.)
    for k in range(10): a=r.uniform(0,6.28); q=r.uniform(190,470); m.rock((q*math.cos(a),q*math.sin(a),2),r.uniform(9,24),S,.8)
    m.dlight((0,-120,110),280); return m
def summit():
    m=M('summit',23); m.sky(); m.group(); r=m.r; S='tr_field'
    for i in range(12):   # wind wall, open to the south, small enough to stay on the top
        a=math.radians(-60+i*25+90-0); 
        if -120<=((math.degrees(a)+180)%360-180)<=-60: continue
        x,y=108*math.cos(a),14+108*math.sin(a); m.rock((x,y,6),r.uniform(25,34),S,.9,sq=(1.1,1.1,.95),root=46)
    z=0
    for q,h in((44,22),(38,20),(31,20),(24,18),(17,16),(10,14)): m.rock((r.uniform(-3,3),44+r.uniform(-3,3),z+h*.5-4),q,S,.8,sq=(1,1,h/q*.8),root=0 if z else 110); z+=h
    m.beam((0,44,z-20),(0,44,z+190),7,7,'tr_logs',.4); m.hull([(x,44+o,zz) for x,zz in((4,z+184),(4,z+132),(104,z+168),(104,z+140)) for o in(-1,1)],'tr_bansun',.6)
    m.bev(-46,-20,-110,46,4,18,'tr_graystone',2,.7); m.cyl(-86,-46,-110,26,12,18,10,'tr_iron',.5); m.cyl(-86,-46,24,30,16,14,10,'tr_logend',.5)
    m.dlight((-86,-46,52),420); m.rock((70,-70,2),19,'tr_graystone',.7,14,(1,1,.55),.12,root=90); m.prop('lantern',(70,-70,10.5)); return m
def icespires():
    """clear crystals of ice, six-sided, a cap of small faces on each"""
    m=M('icespires',24); m.sky(); m.group(); r=m.r
    for k in range(9):
        a=k*2.4; d=0 if k==0 else 60+k*26; H=r.uniform(120,300)*(1.7 if k==0 else 1.1-.06*k); w=H*.17+14; x,y=d*math.cos(a),d*math.sin(a); n=6; lx,ly=r.uniform(-.12,.12)*H,r.uniform(-.12,.12)*H; T=np.arange(n)*math.pi*2/n+k; q=np.array([1.,.86,1.05,.93,1.1,.9])[(np.arange(n)+k)%6]
        P=[(x+lx*t+w*s*q[j]*math.cos(b),y+ly*t+w*s*q[j]*math.sin(b),z) for t,s,z in((-.5,1.08,-190),(.70,.66,H*.70+0)) for j,b in enumerate(T)]+[(x+lx*.97+w*.10*math.cos(b),y+ly*.97+w*.10*math.sin(b),H*(.95+.05*(j%2))) for j,b in enumerate(T[::2])]; m.hull(P,'tr_ice',1.2,axis=(lx*1.2,ly*1.2,H*.7+190),round_=True)
    for k in range(7): a=r.uniform(0,6.28); q=r.uniform(120,300); m.rock((q*math.cos(a),q*math.sin(a),0),r.uniform(18,40),'tr_snow',1.,sq=(1.2,1.2,.7),root=150)
    return m
def crag(name,mt,seed):
    """a group of boulders; what lies on them (snow, moss) comes from the texture"""
    m=M(name,seed); m.sky(); m.group(); r=m.r
    for x,y,z,q,sq in((0,0,30,190,(1.25,.9,.8)),(230,70,10,130,(1,1.15,.85)),(-210,-60,0,120,(1.1,.9,.8)),(60,-190,-10,95,(1.2,1,.7)),(-90,190,0,105,(1,1.1,.8)),(330,-60,-20,60,(1,1,.8)),(120,-60,70,88,(1.1,1,.8)),(-110,60,60,96,(1,1.15,.8))): m.rock((x,y,z),q,mt,1.5,sq=sq,n=20,root=170)
    for k in range(13): a=r.uniform(0,6.28); d=r.uniform(250,430); m.rock((d*math.cos(a),d*math.sin(a),0),r.uniform(14,38),mt,1.,root=120)
    return m
def rocks1():
    """the three big boulders that lie all over the overworld. They fill the same space as the first, hand-made ones (their corners are below),
    so nothing that was placed around them is in the way; only worn round, with breaks, and the picture runs on over every edge"""
    m=M('rocks1',11); m.sky(); r=m.r
    OLD=[
        [(167,-350,-16),(292,-248,203),(316,-283,278),(374,-367,156),(381,-243,278),(403,-396,-16),(514,32,-16),(541,-208,214),(577,71,-16),(615,-137,141),(643,-166,-16),(645,51,-16)],
        [(-368,366,89),(-301,337,-17),(-291,447,160),(-268,436,-9),(-57,547,179),(8,560,186),(19,310,191),(38,560,-15),(71,425,256),(154,342,-12),(214,550,234),(320,542,58)],
        [(-528,-76,-16),(-526,-261,-16),(-522,-119,61),(-516,-159,83),(-501,-263,20),(-457,-288,-16),(-448,-44,56),(-419,-269,-16),(-416,-12,-16),(-363,-83,107),(-308,-98,75),(-276,-114,-16)]]
    for V in OLD:
        V=np.array(V,float); h=ConvexHull(V).equations; c=V.mean(0); c[2]=max(c[2],V[:,2].min()+.42*np.ptp(V[:,2])); N=120; i=np.arange(N)+.5; ph=np.arccos(1-2*i/N); th=math.pi*(1+5**.5)*i; D=np.stack([np.cos(th)*np.sin(ph),np.sin(th)*np.sin(ph),np.cos(ph)],1)
        q=-(h[:,:3]@c+h[:,3]); d=D@h[:,:3].T; R0=np.where(d>1e-6,q/np.where(d>1e-6,d,1),1e9).min(1); W=np.clip((D@D.T-.80)/.20,0,1)**1.5; R1=np.minimum((W*R0).sum(1)/W.sum(1),R0); f=lattice(7); P=c+D*(R1*(1-.05*np.abs(f(D*2.3))))[:,None]
        for k in range(9):
            v=unit(r.normal(size=3)*(1,1,.9)); e=(P-c)@v; lim=e.max()*r.uniform(.80,.93); P=P-np.maximum(e-lim,0)[:,None]*v
        low=D[:,2]<-.45; P[low,2]=V[:,2].min()                                    # flat underneath, as it was
        m._pg+=1; m.group('func_detail',36,_phong_group=str(m._pg)); m.hull(P,'px_rock05',2.,merge=.9966)
    return m
A={'rocks1':rocks1,'crag_snow':lambda:crag('crag_snow','tr_cliffs',41),'crag_sand':lambda:crag('crag_sand','tr_mesa',42),'cavemouth':lambda:mouth('cavemouth','tr_cliffm',31),'cavemouth_s':lambda:mouth('cavemouth_s','tr_cliffs',32),'cavemouth_d':lambda:mouth('cavemouth_d','tr_mesa',33),'stonering':stonering,'obelisk':obelisk,'summit':summit,'icespires':icespires}
if __name__=='__main__':
    for n in sys.argv[1:] or A: m=A[n](); b=build(m); print(n,m.nb,os.path.getsize(b),flush=True)
