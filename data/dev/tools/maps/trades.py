"""Smithies and restaurants for every town (2026-12-27).
  python trades.py            builds all eight props -> build/*.bsp, copy to data/bsps
Each is a set_prop in area_ents/elderfen/structs.ent, placed on open ground (or, in Elderfen, in the
upstairs hall of the town hall), so the town maps themselves are not touched. Elderfen's smithy is a room in town1.py (fittings()). Front is -y. Floor top is z 0.
Smoke and forge / oven flames are drawn by client/cl_smoke.qc: the spots there come from the FIRE / FLUE prints of this script."""
import sys
from bl import *; from parts import *
import bl; bl.OT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../../textures/')
OUT=os.environ.get('TRADES_OUT','/home/claude/out')
TH={ # wall, stone, post, roof top, roof underside, floor, cloth
 'e':dict(wall='tr_boards',stone='tr_field',post='tr_boards',roof='tr_shingle',under='tr_boards',floor='tr_flags',cloth='tr_awnr',trim='tr_boards',snow=0),
 'd':dict(wall='tr_adobe',stone='tr_sandblk',post='tr_logs',roof='tr_thatch',under='tr_boards',floor='tr_flag',cloth='tr_awnr',trim='tr_boards',snow=0),
 'f':dict(wall='tr_logsh',stone='tr_field',post='tr_logs',roof='tr_shingle',under='tr_boards',floor='tr_flags',cloth='tr_awnb',trim='tr_boards',snow=1),
 'a':dict(wall='tr_marble',stone='tr_marble',post='tr_marble',roof='tr_slate',under='tr_marblef',floor='tr_flag',cloth='tr_clothb',trim='tr_marblef',snow=0)}
def solid(m,x0,y0,z0,x1,y1,z1): m.box(x0,y0,z0+5,x1,y1,z1,'skip')      # collision for a model (misc_model is not solid); off the floor, or the floor under it isn't lit
def mark(m,kind,p): q=m.R@np.array(p,float)+m.t; print(m.name,kind,[round(float(v),1) for v in q])
def shell(m,t,w,d,h0,h1,back=True,sides=True):
    """floor, back and side walls, posts, a roof falling from h1 (back) to h0 (front)"""
    X,Y=w/2,d/2; m.group()
    m.box(-X,-Y,-26,X,Y,0,{'top':t['floor'],'side':t['stone']},.8)
    if back: m.box(-X,Y-8,0,X,Y,h1-6,t['wall'],.8)
    if sides:
        for s in(-1,1):
            a,b=sorted((s*X,s*(X-8))); m.box(a,Y-d*.52,0,b,Y-8,40,t['stone'],.7); m.box(a-1,Y-d*.52-1,40,b+1,Y-8,44,t['trim'],.5)
    zt=lambda y:h0+(h1-h0)*(y+Y)/d
    for s in(-1,1):
        for y in((-Y+6,) if d<130 else(-Y+6,Y-d*.52)):
            if t['wall']=='tr_marble': m.cyl(s*(X-7),y,0,zt(y)-6,6,5,10,'tr_marble',.6); m.box(s*(X-7)-8,y-8,0,s*(X-7)+8,y+8,6,'tr_marblef',.6)
            else: m.beam((s*(X-6),y,0),(s*(X-6),y,zt(y)-5),9,9,t['post'],.45)
        m.beam((s*(X-6),-Y-8,zt(-Y-8)-7),(s*(X-6),Y,zt(Y)-7),8,9,t['trim'],.45)
    m.beam((-X-6,-Y+6,h0-5),(X+6,-Y+6,h0-5),9,10,t['trim'],.45)
    if t['wall']!='tr_marble':
        for s in(-1,1): m.beam((s*(X-8),-Y+6,h0-34),(s*(X-34),-Y+6,h0-8),6,6,t['post'],.45)
    o=16
    m.hull([(x,y,zt(y)+k) for x in(-X-o,X+o) for y in(-Y-o,Y+(4 if back else 0)) for k in(0,6)],lambda n:t['roof'] if n[2]>.5 else t['under'],1.)
    if t['snow']: m.hull([(x,y,zt(y)+k) for x in(-X-o+4,X+o-4) for y in(-Y-o+3,Y) for k in(6,11)],'tr_snow',1.)
    return zt
def flue(m,t,x,y,w,z0,z1,cap=True):
    m.bev(x-w,y-w,z0,x+w,y+w,z1,t['stone'],2,.7)
    if not cap: return      # runs into the ceiling, under a chimney that is already on the roof
    m.box(x-w-4,y-w-4,z1,x+w+4,y+w+4,z1+6,t['trim'] if t['wall']=='tr_marble' else 'tr_flag',.6)
    m.box(x-w+3,y-w+3,z1+6,x+w-3,y+w-3,z1+6.5,'tr_iron',.5); mark(m,'FLUE',(x,y,z1+10))
def hearth(m,t,x,y,top,low=0,L=1):
    """forge: a stone bed with burning coals, a hood on two pillars, the flue through the roof. x,y = middle of the back edge"""
    S=t['stone']; m.group()
    m.box(x-36,y-46,0,x+36,y,30,S,.6); [m.box(x-38 if s<0 else x+28,y-48,30,x-28 if s<0 else x+38,y,37,S,.5) for s in(-1,1)]; m.box(x-28,y-48,30,x+28,y-40,37,S,.5)
    m.box(x-28,y-40,30,x+28,y-6,33.5,{'top':'tr_coals','side':'tr_iron'},.7); m.box(x-28,y-6,30,x+28,y,84,'tr_iron',.5)
    for i in range(16): m.rock((x+m.r.uniform(-20,20),y-23+m.r.uniform(-11,11),34+m.r.uniform(0,2)),m.r.uniform(3,5.5),'tr_coals',.5,9,(1,1,.7),.3)
    for s in(-1,1): m.box(x+s*32-4,y-44,37,x+s*32+4,y-36,80,S,.5)
    m.box(x-40,y-48,78,x+40,y,86,S,.6)
    if low: m.hull([(x+a*38,b,86) for a in(-1,1) for b in(y-46,y)]+[(x+a*30,b,low) for a in(-1,1) for b in(y-36,y)],S,.6)
    else: m.hull([(x+a*38,b,86) for a in(-1,1) for b in(y-46,y)]+[(x+a*14,b,122) for a in(-1,1) for b in(y-28,y)],S,.6); flue(m,t,x,y-14,14,120,top)
    m.light((x,y-52,50),(230 if L==1 else 150),col='1 0.58 0.30',wait=1.3); m.light((x,y-24,48),(140 if L==1 else 90),col='1 0.48 0.18',wait=1.2); m.dlight((x,y-54,56),(210 if L==1 else 150),col='1 0.50 0.20',sf=1,style=1); mark(m,'FIRE',(x,y-23,36))
def sign(m,t,x,y,z,kind):
    """a board on an iron arm: anvil or steaming bowl, cut out in metal, readable from both sides"""
    m.group(); m.beam((x,y+2,z+34),(x,y-40,z+34),3,3,'tr_iron',.3); m.beam((x,y+2,z+18),(x,y-20,z+33),2,2,'tr_iron',.3)
    for q in(-6,-36): m.beam((x,y+q,z+33),(x,y+q,z+27),1.2,1.2,'tr_iron',.3)
    m.bev(x-1.5,y-41,z,x+1.5,y-1,z+28,'tr_boards',.5,.4); M_='tr_gold'
    for s in(-1,1):
        a,b=sorted((x+s*1.5,x+s*3)); c=y-21; H=lambda P:m.hull([(q,c+u,z+v) for q in(a,b) for u,v in P],M_,.3)
        if kind=='anvil': H([(-9,5),(9,5),(7,9),(-7,9)]); H([(-4,9),(4,9),(4,15),(-4,15)]); H([(-8,15),(12,15),(12,21),(-8,21)]); H([(-8,16),(-8,21),(-16,20.5)])
        else: H([(-13,14),(13,14),(8,6),(-8,6)]); H([(-6,4),(6,4),(6,6),(-6,6)]); [H([(k-1,16),(k+1,16),(k+2,20),(k,20),(k,24),(k-1.5,24)]) for k in(-6,0,6)]
def smithy(k,w=172,d=150,lean=False):
    t=TH[k]; m=M('smithy_'+k,31+ord(k)); m.sky(**(dict(up=16,key=0,minl=17) if lean else {})); L_=.62 if lean else 1; h0,h1=(100,124) if lean else(104,146)
    if not lean: zt=shell(m,t,w,d,h0,h1)
    else:       # Elderfen: under the covered walk behind Keldran's store, 94 units clear
        zt=lambda y:94; m.group(); m.box(-w/2,-d/2,-26,w/2,d/2,0,{'top':t['floor'],'side':t['stone']},.8)
        for q in(-1,1): m.beam((q*(w/2-7),-d/2+7,0),(q*(w/2-7),-d/2+7,94),9,9,'tr_boards',.45); m.beam((q*(w/2-7),-d/2+7,64),(q*(w/2-34),-d/2+7,90),6,6,'tr_boards',.45)
        m.beam((-w/2,-d/2+7,89),(w/2,-d/2+7,89),9,9,'tr_boards',.45)
    fittings(m,t,w,d,h1,zt,lean,L_); return m
def fittings(m,t,w,d,h1,zt,lean=False,L_=1,room=0):
    """fire, bellows, anvil, bench, tools, tub, wood and ore. room = height of the ceiling when it stands in a real room (Elderfen, town1.py)"""
    X,Y=w/2,d/2; b=Y-(0 if lean or room else 8)
    hx=X-48 if not lean else 0
    hearth(m,t,hx,b,h1+46,room or(93.5 if lean else 0),L_)
    # bellows beside the fire
    q=hx-56; m.hull([(q-12,b-40,18),(q-12,b-12,18),(q+14,b-28,22),(q+14,b-24,22),(q-12,b-40,22),(q-12,b-12,22)],'tr_boards',.4); m.hull([(q-10,b-38,22),(q-10,b-14,22),(q+12,b-28,24),(q+12,b-24,24),(q-10,b-36,33),(q-10,b-16,33)],'tr_clothr',.4); m.hull([(q-12,b-40,33),(q-12,b-12,33),(q+13,b-28,24),(q+13,b-24,24),(q-12,b-40,36),(q-12,b-12,36)],'tr_boards',.4); m.box(q-8,b-34,0,q-4,b-18,18,'tr_boards',.4); m.beam((q+12,b-26,23),(q+22,b-26,26),4,4,'tr_iron',.3,round_=8)
    ax,ay=(hx-34,-d*.12) if not lean else(-62,-6)
    m.prop('prop_anvil',(ax,ay,0),20); solid(m,ax-10,ay-10,0,ax+10,ay+10,27)
    bx=-X+20 if not lean else -X+18
    # workbench with ingots, tongs and a hammer
    m.group(); y0,y1=(b-66,b-6) if not lean else(b-24,b-2); x0,x1=(-X+9,-X+33) if not lean else(-X+4,-X+58)
    m.box(x0,y0,27,x1,y1,31,'tr_boards',.5); [m.box(p,r_,0,p+4,r_+4,27,'tr_boards',.4) for p in(x0+1,x1-5) for r_ in(y0+1,y1-5)]
    for i,c in enumerate(('tr_terra','tr_iron','tr_iron','tr_gold')):
        px,py=(x0+12,y0+9+i*11) if not lean else(x0+8+i*11,y0+13); m.hull([(px+a*7*(1-.14*z_),py+o*3.4*(1-.2*z_),31+3.4*z_) for a in(-1,1) for o in(-1,1) for z_ in(0,1)],c,.3)
        if i in(1,3): m.hull([(px+a*7*(1-.14*z_),py+o*3.4*(1-.2*z_),34.4+3.4*z_) for a in(-1,1) for o in(-1,1) for z_ in(0,1)],c,.3)
    hxx,hyy=(x0+13,y1-8) if not lean else(x1-9,y0+11); m.beam((hxx-9,hyy,32),(hxx+9,hyy+2,32),2,2,'tr_boards',.3); m.box(hxx+6,hyy-4,31,hxx+12,hyy+7,36,'tr_iron',.3)
    # tools on the back wall
    if not lean:
        for i in range(4): p=-X+44+i*9; m.beam((p,b-1.5,92),(p,b-1.5,66-i*3),1.6,1.6,'tr_boards' if i%2 else 'tr_iron',.3); m.box(p-3,b-3,62-i*3,p+3,b-.5,68-i*3,'tr_iron',.3)
        m.box(-X+38,b-3,90,-X+78,b,95,'tr_boards',.4)
    # quench tub
    tx,ty=(-X+24,-Y+44) if not lean else(X-24,-14); m.tube(tx,ty,0,24,13,10.5,10,'tr_boards',.4); m.cyl(tx,ty,2,20,10.6,10.6,10,'tr_icelake',.5); [m.tube(tx,ty,z_,z_+2,13.6,12,10,'tr_iron',.3) for z_ in(4,18)]
    # wood and ore
    if not lean:
        for j in range(3):
            for i in range(4-j): m.beam((X-62+0,-Y+0+26+i*8.4+j*4.2,5+j*7.3),(X-12,-Y+26+i*8.4+j*4.2,5+j*7.3),8.4,8.4,'tr_logs',.35,ends='tr_logend',round_=8)
    ox,oy=(-X+22,-Y+18) if not lean else(-X+20,-Y+22); m.group(); m.box(ox-13,oy-11,0,ox+13,oy+11,2,'tr_boards',.4); [m.box(ox-13 if s<0 else ox+11,oy-11,0,ox-11 if s<0 else ox+13,oy+11,15,'tr_boards',.4) for s in(-1,1)]; [m.box(ox-13,oy-11 if s<0 else oy+9,0,ox+13,oy-9 if s<0 else oy+11,15,'tr_boards',.4) for s in(-1,1)]
    for i in range(9): m.rock((ox+m.r.uniform(-7,7),oy+m.r.uniform(-6,6),9+m.r.uniform(0,7)),m.r.uniform(3.5,5.5),('tr_scree','tr_terra','tr_iron')[i%3],.4,9,(1,1,.8),.3)
    if not room: sign(m,t,X-22 if not lean else -X+7,-Y-6 if not lean else -Y,66 if not lean else 50,'anvil')
    m.prop('lanternceil',(-X+36,-Y+20,zt(-Y+20)-2)); m.light((-X+36,-Y+20,zt(-Y+20)-26),210*L_,wait=1.5); m.light((0,-Y-30,70),110*L_,wait=1.2)
def oven(m,t,x,y,z_flue,w=72,dd=46,cap=True):
    """round-topped oven, mouth towards -y; x,y = middle of the back"""
    S=t['stone']; m.group(); X=w/2
    m.box(x-X,y-dd,0,x+X,y,26,S,.6); m.box(x-X-2,y-dd-3,26,x+X+2,y,31,'tr_flag',.6)
    for s in(-1,1): a,b=sorted((x+s*X,x+s*17)); m.box(a,y-dd,31,b,y,74,S,.6)
    m.box(x-17,y-8,31,x+17,y,74,'tr_iron',.5); m.arch(x-17,x+17,y-dd,y-8,48,12,2,(S,S),6,.6,top=74)
    m.box(x-17,y-dd+4,31,x+17,y-8,33.5,{'top':'tr_coals','side':'tr_iron'},.7)
    for i in(-1,0,1): m.beam((x-11,y-26+i*7,36),(x+11,y-24-i*6,37),5,5,'tr_logs',.3,ends='tr_logend',round_=6)
    m.hull([(x+a*X,b,74) for a in(-1,1) for b in(y-dd,y)]+[(x+a*14,b,100) for a in(-1,1) for b in(y-30,y-2)],S,.6); flue(m,t,x,y-16,14,98,z_flue,cap)
    m.light((x,y-dd-14,44),210,col='1 0.50 0.20',wait=1.4); m.dlight((x,y-dd-16,48),190,col='1 0.45 0.15',sf=1,style=1); mark(m,'OVEN',(x,y-27,38))
def counter(m,x0,x1,y,h=38,dep=16,gap=None):
    m.group(); m.box(x0+2,y+2,0,x1-2,y+dep-2,h-4,'tr_boards',.5); m.box(x0,y,h-4,x1,y+dep,h,'tr_logs',.45); m.box(x0+1,y+1,0,x1-1,y+dep-1,4,'tr_frame',.5)
def loaf(m,x,y,z): m.rock((x,y,z+3),6,'tr_mesa',.3,12,(1.3,.8,.7),.08)
def jar(m,x,y,z,c,h=8): m.cyl(x,y,z,z+h,3.2,3.8,8,c,.3); m.cyl(x,y,z+h,z+h+2,2.6,2.2,8,'tr_boards',.3)
def shelf(m,x0,x1,y,z,seed=0):
    """on a wall behind (y = the wall)"""
    m.group(); m.box(x0,y-11,z-2,x1,y,z,'tr_boards',.45); [m.hull([(p+q,y-r_,z-2-u) for q in(0,2) for r_,u in((0,0),(9,0),(0,9))],'tr_boards',.4) for p in(x0+6,x1-8)]
    n=int((x1-x0-8)/9)
    for i in range(n):
        p=x0+8+i*9; k=(i*5+seed)%7
        if k==3: loaf(m,p,y-6,z)
        elif k!=5: jar(m,p,y-6,z,('tr_terra','tr_adobe','tr_mosaic','','tr_clothb','','tr_plaster')[k],7+(i*3+seed)%4)
def bundles(m,x0,x1,y,z,n):
    """hams, sausages and herbs hanging from a beam"""
    m.group('func_detail_illusionary')
    for i in range(n):
        p=x0+(x1-x0)*(i+.5)/n; l=6+(i*7)%5; m.beam((p,y,z),(p,y,z-l),.8,.8,'tr_logs',.3)
        if i%3==0: m.rock((p,y,z-l-8),6,'tr_clothr',.3,12,(.8,.8,1.5),.1)
        elif i%3==1: m.rock((p,y,z-l-7),5.5,'tr_leaf',.3,14,(.9,.9,1.4),.3)
        else: [m.rock((p+o,y,z-l-5-abs(o)),2.2,'tr_terra',.3,9,(1,1,2.2),.05) for o in(-3,0,3)]
    m.group()
def dining(m,x,y,z=0,a=0,n=2):
    with m.push(x,y,z,a):
        m.prop('table1',(0,0,0)); m.prop('candle',(0,0,26)); solid(m,-14,-14,0,14,14,24); m.prop('chair1',(-34,0,0),90); m.prop('chair1',(34,0,0),270)
        m.group('func_detail_illusionary'); m.cyl(9,8,25.5,26.6,4.5,5,10,'tr_plaster',.3); m.cyl(-9,-7,25.5,26.6,4.5,5,10,'tr_plaster',.3); m.rock((9,8,27),2.8,'tr_mesa',.3,9,(1.2,.8,.7),.1); m.group(); m.light((0,0,44),90,wait=1.8)
def tavern(k,w=244,d=186):
    t=TH[k]; m=M('tavern_'+k,51+ord(k)); m.sky(); h0,h1=106,150; zt=shell(m,t,w,d,h0,h1); X,Y=w/2,d/2; b=Y-8
    oven(m,t,-X+50,b,h1+46); m.prop('prop_cauldron',(-X+104,b-22,0),0); solid(m,-X+94,b-32,0,-X+114,b-12,26)
    c=Y-78; counter(m,-X+8,X-46,c); shelf(m,-X+92,X-12,b,62,1); shelf(m,-X+92,X-12,b,86,4)
    [loaf(m,-X+20+i*15,c+8,38) for i in range(3)]; m.group(); m.cyl(-X+70,c+8,38,47,5,6,10,'tr_mosaic',.3); m.cyl(X-60,c+8,38,45,6.5,8,10,'tr_terra',.3); m.rock((X-60,c+8,46),5.5,'tr_leaf',.3,12,(1,1,.6),.2)
    m.prop('barrel',(X-24,b-18,0)); solid(m,X-34,b-28,0,X-14,b-8,30)
    bundles(m,-X+20,X-60,c+9,zt(c+9)-6,9); m.beam((-X+8,c+9,zt(c+9)-4),(X-8,c+9,zt(c+9)-4),5,5,t['trim'],.4)
    dining(m,-X+66,-Y+48,0,0); dining(m,X-66,-Y+48,0,0)
    # cloth valance along the front
    m.group('func_detail_illusionary'); n=int(w/20)
    for i in range(n): p=-X+w*i/n; q=w/n; m.hull([(p,-Y-14,h0-4),(p+q,-Y-14,h0-4),(p+q/2,-Y-14.6,h0-18),(p,-Y-13,h0-4),(p+q,-Y-13,h0-4)],t['cloth'],1.)
    sign(m,t,X-26,-Y-6,64,'bowl')
    for x in(-X+40,X-40): m.prop('lanternceil',(x,-Y+30,zt(-Y+30)-2)); m.light((x,-Y+30,zt(-Y+30)-26),200,wait=1.5)
    m.light((0,Y-40,90),200,col='1 0.76 0.52',wait=1.3); m.light((0,-Y-30,70),110,wait=1.2)
    return m
def kitchen():
    """Elderfen: the empty hall upstairs in the town hall. Coordinates are the town map's, minus the floor height (256).
    The oven stands under the chimney that is already on the roof (-560 -620)."""
    t=TH['e']; m=M('tavern_e',61); m.sky(up=14,key=0,minl=17); X0,Y0=-752,-816
    with m.push(-584,-620,0,90): oven(m,t,0,0,239,cap=False)
    with m.push(-446,-690,0,90): counter(m,-86,96,0)                      # between the cook and the guests
    counter(m,-752,-520,-566)
    m.prop('prop_cauldron',(-600,-716,0)); solid(m,-610,-726,0,-590,-706,26)
    # shelves along the south wall, work table on the west wall
    with m.push(0,Y0,0,180): shelf(m,480,738,0,58,2); shelf(m,480,738,0,84,5)
    m.group(); m.box(-746,-760,28,-714,-640,32,'tr_logs',.45); [m.box(x,y,0,x+4,y+4,28,'tr_boards',.4) for x in(-744,-720) for y in(-758,-646)]
    [loaf(m,-730,-750+i*16,32) for i in range(3)]; m.cyl(-730,-690,32,40,6.5,8,10,'tr_terra',.3); m.rock((-730,-690,41),6,'tr_leaf',.3,12,(1,1,.6),.2); m.rock((-728,-664,36),7,'tr_clothr',.3,12,(1.3,.8,.7),.1)
    for x,y in((-730,-790),(-704,-794),(-734,-600)): m.prop('barrel',(x,y,0)); solid(m,x-10,y-10,0,x+10,y+10,30)
    m.beam((-752,-560,150),(-446,-560,150),7,8,'tr_boards',.45); bundles(m,-740,-470,-560,146,12)
    for x in(-748,-450): m.beam((x,-560,0),(x,-560,150),8,8,'tr_boards',.45)
    [loaf(m,-700+i*18,-558,38) for i in range(4)]; m.group(); m.cyl(-560,-558,38,47,5,6,10,'tr_mosaic',.3)
    for x,y,a in((-660,-430,0),(-500,-430,90),(-330,-470,0),(-330,-620,90),(-330,-750,0),(330,-420,0),(480,-560,90),(640,-430,0)): dining(m,x,y,0,a)
    # the sign, towards the stairs
    sign(m,t,-446,-560,96,'bowl')
    for x,y in((-600,-700),(-330,-560),(-600,-430),(480,-480),(-100,-740)): m.beam((x,y,240),(x,y,166),1.6,1.6,'tr_iron',.3); m.prop('lanternceil',(x,y,166)); m.light((x,y,140),260,wait=1.2)
    m.dlight((-420,-600,130),440); m.dlight((430,-500,140),340)
    return m
def coals():
    """textures/tr_coals.jpg: glowing embers"""
    from scipy.spatial import cKDTree
    from scipy.ndimage import gaussian_filter
    N=512; r=np.random.default_rng(5); g=11; P=np.stack(np.meshgrid(np.arange(g),np.arange(g)),-1).reshape(-1,2)*N/g+r.uniform(0,N/g,(g*g,2)); Q=np.concatenate([P+[i*N,j*N] for i in(-1,0,1) for j in(-1,0,1)])
    y,x=np.mgrid[:N,:N]; q,i=cKDTree(Q).query(np.stack([x.ravel(),y.ravel()],1),k=2); d=((q[:,1]-q[:,0])/(N/g)).reshape(N,N); hot=r.random(g*g)[i[:,0]%(g*g)].reshape(N,N)
    n=sum(gaussian_filter(r.standard_normal((N,N)),k,mode='wrap')*k for k in(2,5,14)); n=(n-n.min())/np.ptp(n)
    # lumps: dark crusts with bright cracks, some lumps glowing right through
    v=np.clip(np.clip(1-d*3.2,0,1)*.95+np.clip(hot*1.5-.55,0,1)*.7+(n-.5)*.55,0,1)
    C=np.array([(30,13,10),(112,24,8),(232,84,14),(255,196,84)],float); u=v*3; k=np.minimum(u.astype(int),2); c=C[k]*(1-(u-k))[...,None]+C[k+1]*(u-k)[...,None]
    Image.fromarray(np.clip(c,0,255).astype(np.uint8)).resize((512,512),Image.LANCZOS).save(bl.OT+'tr_coals.jpg',quality=90)
ALL={'smithy_d':lambda:smithy('d'),'smithy_f':lambda:smithy('f'),'smithy_a':lambda:smithy('a'),'tavern_e':kitchen,'tavern_d':lambda:tavern('d'),'tavern_f':lambda:tavern('f'),'tavern_a':lambda:tavern('a')}
if __name__=='__main__':
    if not os.path.exists(bl.OT+'tr_coals.jpg'): coals()
    for n in sys.argv[1:] or ALL: m=ALL[n](); b=build(m,OUT); print(n,'brushes',m.nb,'size',os.path.getsize(b))
