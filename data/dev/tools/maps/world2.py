"""World overhaul props: cave mouths, stone ring, desert obelisk, summit cairn, ice spires."""
import sys,os,math; from bl import *; from parts import *
def mouth(name,mt,seed,torch=True):
    m=M(name,seed); m.sky(); m.group(); r=m.r
    # opening: x -128..128, z 0..240, front = -y. boulders stand clear of it and lean into the hill
    for s in(-1,1):
        for y,z,q,d in((-34,20,74,0),(-66,-14,52,40),(-8,96,70,-6),(10,176,66,-4),(-92,-22,34,-18),(26,250,58,4)): m.rock((s*(128+q*.92+d*.6),y,z),q,mt,1.2,sq=(.92,.9,1.15))
    for x,z,q in((-108,306,62),(-34,322,70),(44,318,66),(116,300,58)): m.rock((x,18+r.uniform(-8,8),z),q,mt,1.2,sq=(1.05,.8,.82))
    m.hull([(x,y,z) for x in(-196,196) for y,z in((8,252),(60,252),(8,300),(60,300))],mt,1.2)
    for k in range(9): a=r.uniform(-1,1); x=(1 if a>0 else -1)*r.uniform(150,260); m.rock((x,-r.uniform(60,170),2),r.uniform(9,20),mt,1.)
    if torch:
        m.group('func_detail'); m.beam((146,-92,-20),(150,-88,86),9,9,'tr_logs',.4); m.prop('lantern',(150,-88,87)); m.dlight((140,-100,110),260)
    return m
def stonering():
    m=M('stonering',21); m.sky(); m.group(); r=m.r; S='tr_mossbrk'; n=11; R0=300; P=[]
    for i in range(n):
        a=2*math.pi*i/n; x,y=R0*math.cos(a),R0*math.sin(a); H=r.uniform(170,215); fallen=i in(4,8)
        with m.push(x,y,0,math.degrees(a)+r.uniform(-6,6)):
            if fallen: m.hull([(u,v,z) for u in(-60,150) for v,z in((-30,-14),(30,-14),(-24,30),(26,26))],'tr_graystone',1.2)
            else: m.hull([(u*k,v*k,z) for u in(-22,22) for v in(-40,40) for z,k in((-40,1.05),(H-14,.84))]+[(u,v,H) for u in(-10,12) for v in(-22,18)],'tr_graystone',1.2)
        P.append((a,H,fallen))
    for i in(0,1,5):   # lintels
        a,b=P[i],P[i+1]; z=min(a[1],b[1]); p=lambda q,o:(R0*math.cos(q)+0,R0*math.sin(q),z+o); u=np.array(p(a[0],10)); v=np.array(p(b[0],10)); d=unit(v-u); m.beam(u-d*34,v+d*34,40,30,'tr_graystone',1.2)
    m.cyl(0,0,-30,14,120,112,14,'tr_flag',1.); m.cyl(0,0,14,20,96,92,14,'tr_flag',1.); m.hull([(x,y,z) for x in(-52,52) for y in(-26,26) for z in(20,54)],'tr_graystone',.8); m.hull([(x,y,z) for x in(-62,62) for y in(-34,34) for z in(54,66)],'tr_marble',.8)
    for k in range(6): a=k*1.05+.3; m.rock((R0*1.25*math.cos(a),R0*1.25*math.sin(a),0),r.uniform(16,34),S,1.)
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
    m=M('icespires',24); m.sky(); m.group(); r=m.r
    for k in range(9):
        a=k*2.4; d=0 if k==0 else 60+k*26; H=r.uniform(120,300)*(1.7 if k==0 else 1.1-.06*k); w=H*.17+14; x,y=d*math.cos(a),d*math.sin(a); n=6; lx,ly=r.uniform(-.12,.12)*H,r.uniform(-.12,.12)*H
        P=[(x+w*1.06*math.cos(t),y+w*1.06*math.sin(t),-190) for t in np.arange(n)*math.pi*2/n+k]+[(x+lx*.7+w*.62*math.cos(t),y+ly*.7+w*.62*math.sin(t),H*.72) for t in np.arange(n)*math.pi*2/n+k]+[(x+lx,y+ly,H)]; m.hull(P,'tr_ice',1.2)
    for k in range(7): a=r.uniform(0,6.28); q=r.uniform(120,300); m.rock((q*math.cos(a),q*math.sin(a),0),r.uniform(18,40),'tr_snow',1.,sq=(1.2,1.2,.7),root=150)
    return m
def crag(name,mt,cap,seed):
    m=M(name,seed); m.sky(); m.group(); r=m.r
    for x,y,z,q,sq in((0,0,30,190,(1.25,.9,.8)),(230,70,10,130,(1,1.15,.85)),(-210,-60,0,120,(1.1,.9,.8)),(60,-190,-10,95,(1.2,1,.7)),(-90,190,0,105,(1,1.1,.8)),(330,-60,-20,60,(1,1,.8))):
        m.rock((x,y,z),q,mt,1.5,sq=sq,n=20,root=170)
        if cap and q>90: m.rock((x+r.uniform(-12,12),y+r.uniform(-12,12),z+q*sq[2]*.60),q*.62,cap,1.2,sq=(sq[0]*1.05,sq[1]*1.05,.42),n=16)
    for k in range(9): a=r.uniform(0,6.28); d=r.uniform(260,430); m.rock((d*math.cos(a),d*math.sin(a),0),r.uniform(14,38),mt,1.,root=120)
    return m
A={'crag_snow':lambda:crag('crag_snow','tr_cliff','tr_snow',41),'crag_sand':lambda:crag('crag_sand','tr_mesa',None,42),'cavemouth':lambda:mouth('cavemouth','tr_cliff',31),'cavemouth_s':lambda:mouth('cavemouth_s','tr_cliff',32),'cavemouth_d':lambda:mouth('cavemouth_d','tr_mesa',33),'stonering':stonering,'obelisk':obelisk,'summit':summit,'icespires':icespires}
if __name__=='__main__':
    for n in sys.argv[1:] or A: m=A[n](); b=build(m); print(n,m.nb,os.path.getsize(b),flush=True)
