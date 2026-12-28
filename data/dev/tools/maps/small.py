import sys; from bl import *; from parts import *
def bridge1():
    m=M('bridge1',3); m.sky(); m.group()
    Yp=[-512,-400,-300,-200,-100,0,100,200,300,400,512]; Zp=[2,23,42,56,69,80,69,56,42,23,2]; H=lambda y:float(np.interp(y,Yp,Zp))
    S='tr_graystone'; piers=[(-430,-396),(-196,-156),(44,84),(276,320)]
    m.group('func_detail',30)
    for a,b in zip(Yp,Yp[1:]): m.hull([(x,y,H(y)-o) for y in(a,b) for x in(-110,110) for o in(0,10)],'tr_cobble',1.)
    m.group()
    for i in range(3):
        a,b=piers[i][1],piers[i+1][0]; c=(a+b)/2;R=(b-a)/2; sp=-74; ri=min(H(a),H(b),H(c))-10-sp-18; n=10; th=15
        for j in range(n):
            t0,t1=[math.pi*(j+q)/n for q in(0,1)]; p=lambda t,o:(c-(R+o)*math.cos(t),sp+(ri+o)*math.sin(t))
            q=[p(t0,0),p(t1,0),p(t0,th),p(t1,th)]; T_=(0,-(R+th/2)*math.sin((t0+t1)/2)*-1,(ri+th/2)*math.cos((t0+t1)/2)); m.hull([(x,*v) for x in(-117,117) for v in q],lambda n:('tr_mossbrk','stone') if abs(n[0])>.9 else 'tr_mossbrk',.7,axis=T_,stack=True)
            u,v=p(t0,th),p(t1,th); u=(max(a,min(b,u[0])),u[1]);v=(max(a,min(b,v[0])),v[1])
            m.hull([(x,*w) for x in(-112,112) for w in(u,v,(u[0],H(u[0])-10),(v[0],H(v[0])-10))],S,1.)
    for k,(a,b) in enumerate(piers):
        lo=-290 if 0<k<3 else -150
        m.hull([(x,y,z) for x in(-112,112) for y,z in((a,lo),(b,lo),(a,H(a)-10),(b,H(b)-10))],S,1.); c=(a+b)/2
        if 0<k<3:
            for s in(-1,1):   # cutwaters
                m.prism([(s*112,a-2),(s*112,b+2),(s*150,c)],-290,-20,S,1.); m.hull([(s*112,a-2,-20),(s*112,b+2,-20),(s*150,c,-20),(s*110,c,22)],'tr_mossbrk',.7)
            m.box(-124,a-7,-290,124,b+7,-66,'tr_mossbrk',1.)
            for s in(-1,1): m.rock((s*130,c+20,-262),46,'tr_cliffm',1.)
    for s,(a,b) in((-1,(-512,-396)),(1,(276,512))): # abutments run into the banks
        m.hull([(x,y,z) for x in(-112,112) for y in(a,b) for z in(-150,H(y)-10)],S,1.)
        for x in(-1,1): m.rock((x*128,(-420 if s<0 else 330),-40),52,'tr_cliffm',1.,sq=(.8,1.3,1.2)); m.rock((x*138,(-470 if s<0 else 420),-14),34,'tr_cliffm',1.)
    ps=[-506,-400,-300,-200,-100,0,100,200,300,400,506]
    for s in(-1,1):
        A,B=sorted((s*109,s*121)); 
        m.group()
        for a,b in zip(ps,ps[1:]):
            m.hull([(x,y,H(y)+o) for x in(A,B) for y in(a,b) for o in(-12,25)],S,.7); m.hull([(x,y,H(y)+o) for x,o in((A-3,25),(B+3,25),(A-3,29),(B+3,29),(A+1,32),(B-1,32)) for y in(a,b)],'tr_flag',.7)
        for y in ps:
            z=H(y); big=abs(y)>500 or y==0; e=12 if big else 9; q=s*115; h=52 if big else 38
            m.bev(q-e,y-e if abs(y)<500 else y-6,z-14,q+e,y+e if abs(y)<500 else y+6,z+h,S,2,.6); m.hull([(q+i*(e+2),y+j*(e+2 if abs(y)<500 else 6),z+h) for i in(-1,1) for j in(-1,1)]+[(q,y,z+h+11)],'tr_flag',.6)
            if y==0: 
                m.beam((q,y,z+h+4),(q,y,z+h+42),5,5,'tr_iron',.4); m.beam((q,y,z+h+40),(q-s*22,y,z+h+40),3.5,3.5,'tr_iron',.4); m.prop('lanternceil',(q-s*18,y,z+h+39))
    m.dlight((0,0,130),330,sf=1)
    ivy(m,-121.5,-60,60,90,80,-90); ivy(m,121.5,130,40,110,90,90); ivy(m,-121.5,220,36,90,70,-90); ivy(m,121.5,-280,28,100,70,90)
    return m
def house():
    m=M('house',5); m.sky(); m.group()
    timber_house(m,416-52,512-190,150,150,0,door=-60,wins=((-1,50),(-1,120),(1,-110),(1,0),(1,110)),side=(-60,60),chim=(100,1),found=48)
    # porch
    for x in(-112,-8): m.beam((x,-205,-20),(x,-205,104),7,7,'tr_boards',.4); m.beam((x,-205,82),(x,-163,104),4,5,'tr_boards',.4)
    m.hull([(x,y,z+o) for x in(-122,2) for y,z in((-160,128),(-216,100)) for o in(0,6)],lambda n:'tr_shingle' if n[2]>.5 else 'tr_boards',1.); m.box(-118,-216,-30,-2,-166,-2,'tr_graystone',.8)
    furnish(m,364,322,0,90,lamp=(270,'1 0.62 0.32'))
    bush(m,-150,-176,-20,26); bush(m,60,-180,-20,24); bush(m,140,-178,-20,28); ivy(m,186,40,140,120,110,90,4); m.dlight((0,0,110),320)
    return m
def sr_house():
    m=M('sr_house',9); m.sky(); m.group()
    holes=((-1,40,96,.35,1),(-1,96,160,.12,1),(-1,160,206,0,.8),(1,96,150,.55,1))
    timber_house(m,452,328,142,150,16,wall='tr_plaster',door=-108,wins=((-1,40),(-1,150),(1,-120),(1,20),(1,150)),side=(-64,64),ruin=1,roofholes=holes,found=110,leaf='tr_door',chim=(-170,1),fl='dlv_wood2b',nst=9,sr=9)
    X,Y=226,164
    # fallen roof, beams, rubble inside under the hole
    m.beam((70,-120,18),(150,40,96),9,9,'tr_logs',.4); m.beam((110,20,18),(200,-110,60),8,8,'tr_logs',.4); m.beam((40,60,20),(190,96,24),10,10,'tr_logs',.4)
    m.hull([(x,y,z+o) for x,y,z in((60,-90,18),(170,-70,18),(80,20,70),(176,30,62)) for o in(0,6)],lambda n:'tr_shingle' if n[2]>.4 else 'tr_boards',1.)
    rubble(m,130,-40,16,80,16,6,17,'tr_field'); rubble(m,-60,60,16,70,7,3,8,'tr_field')
    for i in range(9): a=m.r.random()*6; x,y=m.r.uniform(-180,180),m.r.uniform(-110,120); m.beam((x,y,17.5),(x+40*math.cos(a),y+40*math.sin(a),18+m.r.uniform(0,3)),7,2,'tr_boards',.4)
    # hearth, broken table, shelf
    m.box(-206,120,16,-190,152,64,'tr_field',.6); m.box(-150,120,16,-134,152,64,'tr_field',.6); m.box(-210,116,64,-130,152,73,'tr_boards',.4); m.box(-190,146,16,-150,152,64,'tr_iron',.5); m.hull([(x,y,73) for x in(-204,-136) for y in(122,152)]+[(x,y,150) for x in(-192,-148) for y in(136,152)],'tr_field',.6)
    m.prop('barrel',(-194,-130,16)); m.prop('chair1',(-120,-70,16),40); m.prop('table1',(-166,-20,16),20); m.box(-214,-60,16,-202,20,100,{'side':('tr_books','fit'),'top':'tr_boards'}); m.prop('lantern',(-166,-20,42))
    # overgrowth outside
    ivy(m,-14,-167,148,130,140,0,4.5); ivy(m,229,60,140,150,150,90,4.5); ivy(m,-229,-40,146,130,130,-90,4.5); ivy(m,60,167,140,140,120,180,4.5)
    for x,y,r in((-200,-196,30),(80,-192,26),(210,-190,34),(246,-60,26),(-250,80,32),(100,192,30),(-60,194,24)): bush(m,x,y,-6,r)
    rubble(m,190,-200,-4,50,9,8,20,'tr_field'); m.light((-170,100,40),130,wait=1.5); m.dlight((-100,40,110),300)
    return m
def sr_ruins():
    m=M('sr_ruins',12); m.sky(); m.group(); F=0
    F=16      # floor height, measured in the first version of the map
    m.cyl(0,0,-560,F-20,399,380,16,'tr_mossbrk',1.); m.cyl(0,0,F-20,F-9,372,370,16,'tr_flag',1.); m.cyl(0,0,F-9,F-2,352,350,16,{'top':'tr_field','side':'tr_mossbrk'},1.)
    for a in(0,90,180,270):       # stairs on four sides, deep enough to meet uneven ground
        with m.push(0,0,0,a): m.steps(-64,64,-540,F-104,12,8.6,15,'tr_flag',.8,base=-560); m.box(-64,-370,-560,64,-330,F-1,'tr_flag',.8)
    # paving: ring slabs, some sunken
    for k,(r0,r1,n) in enumerate(((0,70,1),(72,150,10),(152,240,16),(242,348,20))):
        if n==1: m.cyl(0,0,F-6,F+1,70,68,16,'tr_marble',.7); continue
        for i in range(n):
            if m.r.random()<.10: continue
            a0,a1=[2*math.pi*(i+q)/n for q in(.012*k,1-.012*k)]; dz=m.r.uniform(-1.6,1.2)
            m.hull([(r*math.cos(a),r*math.sin(a),z) for a in(a0,a1) for r in(r0+1,r1-1) for z in(F-8,F+dz)],'tr_flag',1.,flat_rot=math.degrees(a0),off=(i*37%128,k*29))
    n=10; br=[0,0,.62,.3,0,0,.18,.75,0,.45]; tops=[]
    for i in range(n):
        a=2*math.pi*i/n+math.radians(54); x,y=270*math.cos(a),270*math.sin(a); column(m,x,y,F,250,19,'tr_marble','tr_graystone',br[i]); tops.append((x,y))
    for i in range(n):
        j=(i+1)%n
        if br[i]==0 and br[j]==0:
            (x0,y0),(x1,y1)=tops[i],tops[j]; m.beam((x0,y0,F+262),(x1,y1,F+262),30,24,'tr_graystone',.8); m.beam((x0,y0,F+277),(x1,y1,F+277),38,8,'tr_flag',.7)
    # fallen drums
    for x,y,a,k in((150,-190,30,3),(-210,-120,100,2),(-120,210,200,3)):
        for q in range(k): c,s_=math.cos(math.radians(a)),math.sin(math.radians(a)); p=(x+c*50*q,y+s_*50*q,F+16); b=m.r.uniform(-.25,.25); m.beam(p,(p[0]+44*math.cos(math.radians(a)+b),p[1]+44*math.sin(math.radians(a)+b),F+16+m.r.uniform(-2,2)),34,34,'tr_marble',.6,round_=12)
    # shrine: arch, dais, altar, brazier
    with m.push(0,196,0,0):
        m.bev(-110,-60,F-2,110,46,F+9,'tr_mossbrk',2,.8); m.bev(-90,-40,F+9,90,40,F+18,'tr_graystone',2,.8); z=F+18
        for s in(-1,1): m.bev(s*66-17,-17,z,s*66+17,17,z+118,'tr_graystone',2,.8); m.bev(s*66-22,-22,z+118,s*66+22,22,z+128,'tr_marble',2,.6); ivy(m,s*66,-17,z+118,50,110)
        m.arch(-49,49,-15,15,z+128,52,24,('tr_marble','tr_graystone'),9,.7); m.bev(-13,-19,z+176,13,19,z+214,'tr_marble',2,.6)
        m.bev(-38,-14,z,38,14,z+30,'tr_graystone',2,.6); m.bev(-44,-18,z+30,44,18,z+38,'tr_marble',2,.6); m.box(-16,-19,z+12,16,19,z+38.6,{'side':('tr_banstar','fit'),'top':'tr_clothc'})
        m.prop('candle',(-30,0,z+38)); m.prop('candle',(30,0,z+38))
    for s in(-1,1): column(m,s*92,-322,F-2.5,122.5,17,'tr_graystone','tr_mossbrk',.55 if s>0 else 0); 
    # broken outer walls
    for i,(a,hh) in enumerate(((146,96),(158,120),(203,70),(-22,120),(24,80),(38,44))):
        with m.push(325*math.cos(math.radians(a)),325*math.sin(math.radians(a)),0,a+90):
            for q in range(4): m.box(-44+q*22,-9,F-4,-22+q*22,9,F+hh*(1-.11*q if i%2 else .72+.10*q)+m.r.uniform(-8,8),'tr_graystone' if q%2 else 'tr_mossbrk',.8)
            ivy(m,0,-9,F+hh*.8,70,hh*.75)
    rubble(m,-290,-90,F,50,12,5,20,'tr_graystone'); rubble(m,280,100,F,50,10,5,18,'tr_graystone'); rubble(m,0,-60,F,240,16,3,9,'tr_mossbrk')
    for x,y,r in((-250,210,30),(262,190,26),(-300,-150,28),(200,-280,26),(330,-60,24)): bush(m,x,y,F-4,r)
    m.dlight((0,150,120),360,'0.55 0.75 1')
    return m
def windmill():
    m=M('windmill',15); m.sky(); m.group(); z0=-9
    old=None
    m.cyl(0,0,-330,z0-9,239,232,16,'tr_field',1.); m.cyl(0,0,z0-9,z0,232,228,16,'tr_cobble',1.); 
    for i in range(16):
        if i in(11,12): continue
        a=2*math.pi*(i+.5)/16+math.pi/16; x,y=222*math.cos(a),222*math.sin(a)
        a0,a1=[2*math.pi*(i+q)/16+math.pi/16 for q in(0,1)]; m.hull([(r*math.cos(t),r*math.sin(t),z) for t in(a0,a1) for r in(218,232) for z in(z0-2,z0+18)],'tr_field',.8); m.hull([(r*math.cos(t),r*math.sin(t),z) for t in(a0,a1) for r in(215,235) for z in(z0+18,z0+23)],'tr_flag',.6)
    # tapered tower: stone foot, plaster body with timber hoops
    R=lambda z:164-(z-z0)*.108; n=16
    m.cyl(0,0,z0-4,z0+74,R(z0)+5,R(z0+74)+4,n,'tr_field',.9); m.cyl(0,0,z0+74,z0+82,R(z0+74)+8,R(z0+82)+7,n,'tr_graystone',.6)
    m.cyl(0,0,z0+82,430,R(z0+82),R(430),n,'tr_adobew',1.)
    for z in(200,318): m.cyl(0,0,z,z+9,R(z)+4,R(z+9)+4,n,'tr_boards',.4)
    # gallery
    for i in range(16):
        a=2*math.pi*(i+.5)/16; c,s=math.cos(a),math.sin(a); r=R(200)
        m.beam((c*(r-4),s*(r-4),168),(c*(r+44),s*(r+44),204),6,7,'tr_boards',.4); m.beam((c*(r+46),s*(r+46),208),(c*(r+46),s*(r+46),244),5,5,'tr_boards',.4)
        b=a+2*math.pi/16; c2,s2=math.cos(b),math.sin(b); m.hull([(q*math.cos(t),q*math.sin(t),z) for t in(a,b) for q in(r-3,r+52) for z in(206,211)],'tr_boards',.6)
        for zz in(226,242): m.beam((c*(r+46),s*(r+46),zz),(c2*(r+46),s2*(r+46),zz),3.5,4,'tr_boards',.4)
    # windows + door
    for a,z in((-90,270),(0,120),(0,340),(180,120),(180,340),(90,270),(90,120),(-45,360),(-135,360)):
        r=R(z)*math.cos(math.pi/n)+.5 if (a%22.5) else R(z)*.99
        with m.push(0,0,0,a+90): window(m,-15,15,-r-1,-1,z-22,z+22,'tr_window','tr_boards','tr_doorb' if a%90==0 else None,th=5)
    with m.push(0,0,0,0):
        r=R(z0+40); m.box(-34,-r-14,z0-2,34,-r+20,z0+104,'tr_field',.8); m.box(-22,-r-15.5,z0,22,-r,z0+90,{'side':('tr_door','fit')}); doorway(m,-23,23,-r-14,-1,z0,z0+91,'tr_boards',4)
        gable=[(x,-r-26,z) for x,z in((-46,z0+104),(46,z0+104),(0,z0+140))]+[(x,-r+24,z) for x,z in((-46,z0+104),(46,z0+104),(0,z0+140))]; m.hull(gable,'tr_shingle',1.); m.box(-28,-r-34,z0-6,28,-r-12,z0+3,'tr_graystone',.7); m.prop('barrel',(66,-r-8,z0)); m.prop('prop_crate',(-98,-r+3,z0),20); m.prop('lumberbundle',(122,-r+16,z0),20)
    # cap
    m.cyl(0,0,424,436,R(430)+16,R(430)+18,n,'tr_boards',.5); m.cyl(0,0,436,488,R(430)+6,R(430)+2,n,'tr_boards',.8); m.group('func_detail',50); m.cyl(0,0,486,560,R(430)+26,74,n,'tr_shingle',1.); m.cyl(0,0,560,628,74,0,n,'tr_shingle',1.); m.group(); m.cyl(0,0,618,640,5,3,6,'tr_iron',.4); m.rock((0,0,644),8,'tr_gold',.3,14,(1,1,1),0)
    m.beam((0,-100,460),(0,-224,460),26,26,'tr_logs',.5,round_=8); m.beam((0,-104,444),(0,-160,430),14,14,'tr_boards',.4)
    # tail pole
    m.beam((0,130,470),(0,236,240),9,9,'tr_logs',.4); m.beam((-40,120,470),(0,232,250),6,6,'tr_logs',.4); m.beam((40,120,470),(0,232,250),6,6,'tr_logs',.4)
    # sails: same hub and axis as before (0 -238 460)
    m.group('func_rotate',0,spawnflags='1',speed='18'); m.box(-16,-254,444,16,-222,476,'origin'); m.beam((0,-226,460),(0,-252,460),34,34,'tr_iron',.4,round_=8)
    for k in range(4):
        a=math.radians(45+90*k); d=np.array([math.cos(a),0,math.sin(a)]); q=np.array([-math.sin(a),0,math.cos(a)]); c=np.array([0,-240.,460])
        L=326; m.beam(c,c+d*L,11,11,'tr_boards',.4,taper=.6,up=(0,1,0))
        for t in range(9): p=c+d*(74+t*31); m.beam(p-q*8,p+q*58,2.6,3.4,'tr_boards',.4,up=(0,1,0))
        for o in(30,57): m.beam(c+d*70+q*o,c+d*326+q*o,2.6,3.4,'tr_boards',.4,up=(0,1,0))
        P=[c+d*u+q*v+np.array([0,w,0]) for u in(76,320) for v in(6,55) for w in(2.2,3.4)]; m.hull(P,'tr_clothc',.8,axis=d)
    m.group(); m.dlight((0,-220,70),300)
    return m
if __name__=='__main__':
    for n in sys.argv[1:] or ['bridge1','house','sr_house','sr_ruins','windmill']:
        m=globals()[n](); b=build(m); print(n,'brushes',m.nb,'size',os.path.getsize(b))
