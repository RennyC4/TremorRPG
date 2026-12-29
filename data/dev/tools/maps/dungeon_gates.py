"""Entrances of the dungeons in the world (2026-12-27): bsps/gate_crypt.bsp (a chapel ruin over the Drowned Crypt) and bsps/gate_tomb.bsp (the face
of the Tomb of the Sun King). z 0 = the floor; the ground may lie up to 90 lower. -y is the front.
python dungeon_gates.py [gate_crypt] [gate_tomb]"""
import sys
from dungeons import *
def leave(m,box,to): m.group('trigger_changelevel',0,map=to); m.box(*box,'trigger'); m.group('func_detail')
def gate_crypt():
    m=M('gate_crypt',31); r=m.r; m.group('func_detail'); W='tr_mossbrk'; T='tr_graystone'
    m.box(-216,-330,-110,216,300,0,'tr_flag',1.)
    for i in range(6): m.box(-120-i*10,-330-(i+1)*26,-110,120+i*10,-326,-i*15-15,'tr_flag',.8)
    # nave without a roof, chancel with one
    m.wall(-200,200,276,300,0,250,W); 
    for s in(-1,1):
        with m.push(s*188,0,0,90): m.wall(-300,300,-12,12,0,200 if s>0 else 176,W,[(-230,-170,70,160),(-90,-30,70,160)]+([(-300,-236,120,210)] if s<0 else []))
        for y in(-306,-110,70,290): m.box(s*200,y-16,-110,s*232,y+16,150,T,.8); m.hull([(s*200,y-16,150),(s*200,y+16,150),(s*232,y-16,150),(s*232,y+16,150),(s*200,y-16,192),(s*200,y+16,192)],T,.8)
    m.wall(-200,200,-318,-294,0,230,W,[(-52,52,0,150)]); m.arch(-52,52,-322,-290,108,44,16,T,8,.7,top=150); m.hull([(-200,-318,230),(200,-318,230),(-200,-294,230),(200,-294,230),(-24,-318,352),(-24,-294,352),(24,-318,352),(24,-294,352)],W)
    m.box(-30,-322,348,30,-290,362,T,.6); m.box(-19,-317,362,19,-295,370,T,.6); m.box(-8,-314,370,8,-298,452,T,.5); m.box(-32,-314,410,32,-298,425,T,.5)      # the cross on its own stone, on the middle of the gable
    m.box(-200,40,200,200,300,216,'tr_slate' if 0 else T,.8); m.hull([(-214,28,216),(214,28,216),(-214,312,216),(214,312,216),(0,28,350),(0,312,350)],{'side':'tr_slate','top':'tr_slate','bot':T},.8)
    m.arch(-150,150,40,64,90,84,26,T,10,.7,top=200); 
    for s in(-1,1): m.box(min(s*150,s*188),40,0,max(s*150,s*188),64,200,T,.7); monk(m,s*150,-10,0,-90,150); banner(m,s*110,275,180,-90,56,130)
    # the way down: a black arch with steps
    m.box(-100,196,0,-56,280,170,T,.7); m.box(56,196,0,100,280,170,T,.7); m.box(-100,196,140,100,280,170,T,.7); m.box(-56,262,0,56,276,140,'tr_iron')
    for i in range(3): m.box(-56,196+i*22,0,56,276,.5 if 0 else 1+i*.5,'dlv_stoneflr2a')
    leave(m,(-54,222,0,54,262,138),'crypt')
    for s in(-1,1): m.ent('misc_walltorch1',(s*78,194,96),yaw=-90); m.light((s*78,166,120),230,GHOST,1.2); m.dlight((s*78,164,118),240,GHOST)
    for y in(-220,-130): 
        for s in(-1,1): pew(m,s*92,y,0,-90,110,s*y>0)
    coffin(m,0,90,0,90); D_=lambda x,y,z,n:[m.prop('candle',(x+r.uniform(-24,24),y+r.uniform(-12,12),z)) for _ in range(n)]; D_(0,60,0,4); m.light((0,40,40),160)
    rubble(m,-150,-270,0,46,10,8,26,W); rubble(m,-250,-240,-60,60,8,14,34,W); rubble(m,150,-250,0,30,6,8,18,W)
    for x,y,a in((-330,-160,8),(-360,20,-12),(330,-200,-6),(350,-30,14),(340,150,3),(-340,200,-9)):          # graves
        with m.push(x,y,0,90+a): m.bev(-22,-7,-110,22,7,r.uniform(34,58)-0,T,3,.5)
    ivy(m,-60,-319,226,110,170); ivy(m,130,-319,200,90,150); m.sky(); return m
def gate_tomb():
    m=M('gate_tomb',32); r=m.r; m.group('func_detail'); S='tr_sandblk'; G='tr_glyphs'
    m.box(-250,-300,-110,250,420,0,'tr_flags',1.)
    for i in range(6): m.box(-130-i*12,-300-(i+1)*28,-110,130+i*12,-296,-i*15-15,'tr_flags',.8)
    # stepped tomb behind the door
    k=22
    for i in range(1,5): q=i*52; m.hull([(e*(330-q-k*z),y,(i+z)*92) for e in(-1,1) for z in(0,1) for y in(40+q+k*z,700-q-k*z)],S if i%2==0 else {'side':G,'top':S},1.)
    k=22      # lowest step with the passage left open
    for s in(-1,1): m.hull([(x if x*s<100 else x-s*(k if z>0 else 0),y0+(k if z>0 else 0)*q_,z) for x in(s*64,s*330) for z in(-110,92) for y0,q_ in((40,1),(700,-1))],S)
    m.box(-64,190,-110,64,680,92,S)
    # gateway
    for s in(-1,1): m.hull([(s*x,y,z) for x,y,z in((64,-60,0),(190,-60,0),(64,60,0),(190,60,0),(64,-40,250),(172,-40,250),(64,60,250),(172,60,250))],G,1.)
    m.box(-64,-46,168,64,60,250,G,1.); m.box(-196,-66,250,196,66,276,'tr_gold',.7); m.bev(-206,-74,276,206,70,300,S,4,.8); m.box(-64,60,150,64,190,170,S)
    for s in(-1,1): m.box(min(s*64,s*80),56,92,max(s*64,s*80),196,170,S)
    with m.push(0,-50,210): 
        m.hull([(math.cos(t)*30,z,math.sin(t)*30) for t in np.linspace(0,6.283,13)[:-1] for z in(-8,4)],'tr_gold',.5)
        for s in(-1,1): m.hull([(s*28,-5,-8),(s*28,-5,12),(s*28,3,-8),(s*28,3,12),(s*130,-3,18),(s*130,3,18),(s*118,-3,-2),(s*118,3,-2)],'tr_gold',.5)
    m.box(-64,180,0,64,190,150,'tr_iron'); leave(m,(-62,120,0,62,180,148),'tomb')
    for s in(-1,1): guardstatue(m,s*214,-190,0,-90,330); m.ent('misc_walltorch1',(s*126,-62,110),yaw=-90); m.light((s*126,-92,136),260,FIRE,1.1); m.dlight((s*126,-94,136),300,FIRE); m.cyl(s*420,-250,-110,-10,34,34,4,S,.8) ; m.cyl(s*420,-250,-10,330,30,18,4,G,.8); m.cyl(s*420,-250,330,362,18,.05,4,'tr_gold',.6)
    for x,y,z,q in((-300,20,-40,130),(320,40,-40,150),(90,-250,-8,70),(-150,-120,-6,60)): m.rock((x,y,z),q,'tr_sanddrift',.7,18,(1,.8,.36),.12)
    rubble(m,250,-60,-20,60,10,10,30,S); m.ent('misc_model',(150,-250,0),yaw=20,model='models/prop_crate.glb'); m.ent('misc_model',(112,-236,0),yaw=50,model='models/barrel.glb'); m.prop('lantern',(150,-250,36)); m.dlight((150,-262,66),240,FIRE); m.sky(); return m
if __name__=='__main__':
    for q in sys.argv[1:] or ['gate_crypt','gate_tomb']:
        import shutil
        b=build({'gate_crypt':gate_crypt,'gate_tomb':gate_tomb}[q](),light=('-extra4','-dirt','-dirtdepth','48','-dirtscale','.7','-bspxhdr')); print(b,os.path.getsize(b)//1024,'KB')
