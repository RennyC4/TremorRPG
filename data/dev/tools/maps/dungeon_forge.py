"""The Titan's Forge (maps/forge.bsp), levels 50 to 60, 2026-12-27, and its way in (bsps/gate_forge.bsp).
python dungeon_forge.py [forge] [gate_forge] [-fast] [-map]
Same workshop as dungeons.py. New: lava (*lava_forge burns, sv_player.qc Lava_Burn; tr_lavafall is only to look at), glowing runes (tr_rune_luma)."""
from dungeons import *
LAVA='1 0.40 0.12'; HOT='1 0.55 0.24'
dgrid.TPL.update({
 'ft':dict(base='zombie',displayname='Ashen Thrall',monster_id='forge_thrall',model='models/zombie_ash_m.glb',voice='zombie',loottable='forge',fire_vuln=.5,speed=22,mul=(.9,.92,1,1)),
 'fg':dict(base='skeleton',displayname='Forge Guard',monster_id='forge_guard',model='models/skeleton_forge_m.glb',voice='skeleton',loottable='forge',main_hand='Titan Sword',off_hand='Titan Shield',fire_vuln=.5,mul=(.92,.88,1,1)),
 'fh':dict(base='skeleton',displayname='Forge Hammerer',monster_id='forge_guard',model='models/skeleton_forge_m.glb',voice='skeleton',loottable='forge',main_hand='Titan Maul',off_hand='None',attack_type=3,attack_speed=2.2,attack_length=80,mul=(1.15,1.18,1.2,1.2),block_chance=0,blockvalue=0,fire_vuln=.5),
 'fs':dict(base='human',displayname='Emberhand Smith',monster_id='forge_smith',model='models/emberhand_m.glb',voice='marauder',loottable='forge',main_hand='Steel Maul',attack_type=3,attack_speed=2.1,attack_length=78,mul=(1.15,1.15,1.1,1.1),block_chance=0,blockvalue=0,dodge_chance=.1,fire_vuln=.5),
 'fw':dict(base='human',displayname='Emberhand Firecaller',monster_id='forge_smith',model='models/emberhand_m.glb',voice='marauder',loottable='forge',main_hand='Steel Dagger',attack_type=2,attack_speed=1.1,attack_length=48,mul=(.85,.62,1.1,1.1),block_chance=0,blockvalue=0,spell_name='fireball',spell_cooldown=7,spell_range=620,spell_cast_time=1.8,fire_vuln=.5),
 'fc':dict(base='spider',displayname='Slag Crawler',monster_id='forge_spider',model='models/spider_cinder.glb',voice='spider',loottable='forge_spider',fire_vuln=.5),
 'drath':dict(base='human',displayname='Overseer Drath',monster_id='forge_drath',model='models/skeleton_forge_m.glb',voice='skeleton_captain',loottable='forge_mini',mul=(3.6,1.25,3,5),main_hand='Titan Whip',attack_type=2,attack_speed=.95,attack_length=112,scale=1.2,dodge_chance=.25,respawn_finished=2700,sight_range=1000,guards='forge_gate',block_chance=0,blockvalue=0,spell_name='fireball',spell_cooldown=9,spell_range=700,spell_cast_time=1.7,fire_vuln=.5),
 'mother':dict(base='spider',displayname='The Slagmother',monster_id='forge_mother',model='models/spider_cinder.glb',voice='reach_spider',loottable='forge_mini',mul=(4.4,1.35,3.2,3.5),scale=2.1,attack_length=98,attack_speed=1.5,respawn_finished=2700,sight_range=900,guards='forge_gate',stagger_resist=.6,dodge_chance=0,spell_name='fireball',spell_cooldown=6,spell_range=760,spell_cast_time=1.4,summon='forge_brood',fire_vuln=.5),
 'fcs':dict(base='spider',displayname='Slag Hatchling',monster_id='forge_spider',model='models/spider_cinder.glb',voice='spider',summoned='forge_brood',mul=(.45,.75,.3,.2),scale=.8,fire_vuln=.5),
 'titan':dict(base='skeleton',displayname='Vorgrim the Unfinished',monster_id='forge_titan',model='models/skeleton_titan_m.glb',voice='warden',loottable='forge_boss',mul=(5.4,1.45,3.4,5),main_hand='Titan Maul',off_hand='None',attack_type=3,attack_speed=2.1,attack_length=112,speed=26,scale=1.85,spell_name='fireball',spell_cooldown=8,spell_range=760,spell_cast_time=1.6,respawn_finished=3600,sight_range=1100,ai_leash_dist=700,summon='forge_dead',block_chance=0,blockvalue=0,stagger_resist=.75,fire_vuln=.5),
 'fts':dict(base='zombie',displayname='Risen Thrall',monster_id='forge_thrall',model='models/zombie_ash_m.glb',voice='zombie',summoned='forge_dead',mul=(.5,.8,.3,.2),speed=25,fire_vuln=.5),
})
I='tr_iron'; P='tr_fplate'; B='tr_basalt'; C_='tr_gold'; R='rock_1b'; U='tr_rune'
# ------------------------------------------------------------ dressing
def lava(D,x0,y0,x1,y1,f,step=208,lit=270,dl=()):
    """pool in the cells of this rectangle that lie 32 under f; the ground in between stays dry"""
    m=D.m; D.water(x0,y0,x1,y1,f-32,f-10,'*lava_forge'); nx=max(1,round((x1-x0)/step)); ny=max(1,round((y1-y0)/step))
    for i in range(nx):
        for j in range(ny):
            x=x0+(x1-x0)*(i+.5)/nx; y=y0+(y1-y0)*(j+.5)/ny
            if D.at(x,y)[0]<f: m.light((x,y,f+34),lit,LAVA,1.15)
    for x,y,l in dl: m.dlight((x,y,f+50),l,'1 0.36 0.10',style=1)
def fall(m,x0,y0,z0,x1,y1,z1):
    g=m.cur; m.group('func_detail_illusionary'); m.box(x0,y0,z0,x1,y1,z1,'tr_lavafall'); m.cur=g
def pour(m,x,y,z0,z1,r=20):
    """a crucible on chains under the ceiling, tipping its load"""
    g=m.cur; m.group('func_detail_illusionary'); m.cyl(x,y,z0,z1+20,r*1.15,r*.8,8,'tr_lavafall'); m.cur=g
    m.tube(x,y,z1,z1+110,64,50,10,P,.6,ro1=84,ri1=70); m.cyl(x,y,z1-14,z1+6,40,64,10,I,.6); m.tube(x,y,z1+100,z1+118,92,68,10,C_,.6); m.light((x,y,z1+150),240,LAVA,1.2)
def chain(m,x,y,z0,z1,k=5):
    m.beam((x,y,z0),(x,y,z1),k*.7,k*.7,I,.4,round_=4)
    for i in range(int((z1-z0)//70)): z=z0+35+i*70; m.box(x-k,y-k*.45,z-9,x+k,y+k*.45,z+9,I,.4) if i%2 else m.box(x-k*.45,y-k,z-9,x+k*.45,y+k,z+9,I,.4)
def anvil(m,x,y,z,a=0,s=1.,base=B):
    with m.push(x,y,z,a):
        m.cyl(0,0,0,22*s,24*s,21*s,8,base,.5) if s<2 else m.bev(-30*s,-19*s,0,30*s,19*s,8*s,base,1.2*s,.8); z0=22*s if s<2 else 8*s
        m.hull([(q*19*s,p*11*s,z0) for q in(-1,1) for p in(-1,1)]+[(q*12*s,p*7*s,z0+8*s) for q in(-1,1) for p in(-1,1)],I,.5); m.box(-11*s,-6.5*s,z0+6*s,11*s,6.5*s,z0+14*s,I,.5)
        m.hull([(-12*s,p*7*s,z0+12*s) for p in(-1,1)]+[(16*s,p*7*s,z0+12*s) for p in(-1,1)]+[(-20*s,p*9*s,z0+17*s) for p in(-1,1)]+[(20*s,p*9*s,z0+17*s) for p in(-1,1)]+[(-20*s,p*9*s,z0+25*s) for p in(-1,1)]+[(20*s,p*9*s,z0+25*s) for p in(-1,1)],I,.5)
        m.hull([(-20*s,p*7*s,q) for p in(-1,1) for q in(z0+16*s,z0+25*s)]+[(-41*s,0,z0+24.5*s),(-32*s,-3*s,z0+25*s),(-32*s,3*s,z0+25*s)],I,.5)
def hearth(D,x,y,f,a,w=170,h=150,lit=360,dl=300):
    """forge fire in a housing of plates against a wall, mouth along +x"""
    m=D.m; ca,sa=math.cos(math.radians(a)),math.sin(math.radians(a))
    with m.push(x,y,f,a):
        for s in(-1,1): m.box(0,min(s*w/2,s*(w/2-30)),0,84,max(s*w/2,s*(w/2-30)),h,P,.8)
        m.box(0,-w/2+30,0,78,w/2-30,34,B,.7); m.box(6,-w/2+30,34,72,w/2-30,40,'tr_coals',.4); m.box(0,-w/2,h-34,88,w/2,h,P,.8); m.box(84,-w/2-4,h-40,92,w/2+4,h-30,C_,.5); m.hull([(0,-w/2,h),(0,w/2,h),(84,-w/2,h),(84,w/2,h),(0,-w/4,h+90),(0,w/4,h+90),(40,-w/4,h+90),(40,w/4,h+90)],P,.8)
    m.light((x+ca*50,y+sa*50,f+66),lit,HOT,1.1); m.light((x+ca*120,y+sa*120,f+70),lit*.6,HOT,1.2)
    if dl: m.dlight((x+ca*104,y+sa*104,f+70),dl,'1 0.5 0.2',style=1)
def bellows(m,x,y,f,a,s=1.):
    """nozzle along +x"""
    with m.push(x,y,f,a):
        for z,t in((20,6),(108,-1)): m.hull([(-130*s,q*62*s,z*s+k) for q in(-1,1) for k in(0,8*s)]+[(60*s,q*14*s,(50 if z==20 else 66)*s+k) for q in(-1,1) for k in(0,8*s)],'tr_boards',.6)
        for i in range(5):
            u=i/5; q=lambda u,k:(-126*s+176*s*u,(60-46*u)*s*k); w=.10
            m.hull([(*q(u+e*w,k*(1 if e else .86)),z) for e in(0,1) for k in(-1,1) for z in((28+24*u)*s,(108-44*u)*s)],'tr_clothr',.5)
        m.beam((56*s,0,62*s),(122*s,0,62*s),30*s,30*s,I,.5,round_=8,taper=.45); m.box(-120*s,-8*s,0,-104*s,8*s,24*s,I,.5); m.box(10*s,-8*s,0,26*s,8*s,44*s,I,.5); m.beam((-130*s,0,116*s),(-190*s,0,150*s),8*s,8*s,'tr_logs',.4,round_=6)
def ingots(m,x,y,z,a,n=3,mat=I):
    with m.push(x,y,z,a):
        for k in range(n):
            for i in range(n-k): m.hull([(q*22,(i-(n-k-1)/2)*15+p*(6.5 if t==0 else 4.5),k*10+t*10) for q in(-1,1) for p in(-1,1) for t in(0,1)],mat,.4)
def colossus(m,x,y,z,a,h,stage):
    """a titan of iron, built from the feet up. stage 1 legs, 2 with a body, 3 with arms and a hammer, 4 with a head. Looks along +x"""
    k=h/480
    with m.push(x,y,z,a):
        def ring(x0,x1,y0,y1,z):                                                                  # a box with its corners cut
            c=.24*min(x1-x0,y1-y0); return [(q*k,p*k,z*k) for q,p in((x0+c,y0),(x1-c,y0),(x1,y0+c),(x1,y1-c),(x1-c,y1),(x0+c,y1),(x0,y1-c),(x0,y0+c))]
        V=lambda x0,x1,y0,y1,z0,z1,e=0,mat=P,sc=.9:m.hull(ring(x0,x1,y0,y1,z0)+ring(x0+e,x1-e,y0+e,y1-e,z1),mat,sc)
        m.bev(-90*k,-96*k,0,96*k,96*k,40*k,B,6,.9)
        for s in(-1,1):
            o=sorted; y0,y1=o((s*14,s*74)); V(-40,58,y0,y1,40,76,6); V(-28,24,y0+4,y1-4,76,150,-2); V(-32,30,y0,y1,146,166,0,C_,.6); V(-30,28,y0+2,y1-2,166,238 if stage>1 or s<0 else 204,0)
        if stage<2:
            for s in(-1,1): m.beam((s*70*k,-90*k,40*k),(s*70*k,-90*k,330*k),9,9,'tr_logs',.4,round_=6); m.beam((s*70*k,90*k,40*k),(s*70*k,90*k,330*k),9,9,'tr_logs',.4,round_=6)
            for q in(210,310): m.box(-84*k,-104*k,q*k,84*k,-72*k,q*k+5,'tr_boards',.5); m.box(-84*k,72*k,q*k,84*k,104*k,q*k+5,'tr_boards',.5)
            return
        V(-44,40,-80,80,232,262,0,C_,.6); V(-38,36,-70,70,262,300,-8); V(-50,46,-88,88,300,372,4); V(40,49,-22,22,318,362,3,'tr_coals',.4)
        if stage<3:
            for s in(-1,1): m.beam((0,s*110*k,40*k),(0,s*110*k,420*k),10,10,'tr_logs',.4,round_=6)
            m.box(-60*k,-116*k,372*k,60*k,116*k,378*k,'tr_boards',.5); return
        for s in(-1,1): y0,y1=sorted((s*84,s*142)); V(-46,48,y0-4,y1+4,322,356,0); m.hull(ring(-46,48,y0-4,y1+4,356)+ring(-34,36,y0+8,y1-8,384)+ring(-14,16,y0+24,y1-24,396),P,.9); V(-48,50,y0-6,y1+6,318,328,0,C_,.6); y0,y1=sorted((s*96,s*132)); V(-20,22,y0,y1,236,322,-2); y0,y1=sorted((s*92,s*136)); V(-24,60,y0,y1,196,240,4)
        m.beam((56*k,114*k,30*k),(56*k,114*k,330*k),16*k,16*k,I,.6,round_=8); m.bev(10*k,74*k,318*k,102*k,154*k,376*k,I,4,.7); V(4,108,68,160,336,358,0,C_,.6)
        if stage>3: V(-30,32,-28,28,372,418,0); m.hull(ring(-32,34,-30,30,418)+ring(-22,22,-20,20,444)+ring(-8,8,-7,7,454),P,.9); V(-35,37,-33,33,414,423,0,C_,.6); m.box(31*k,-19*k,402*k,34*k,19*k,410*k,'tr_coals',.3); m.hull([(q*k,p*k,z_*k) for q,p,z_ in((33,-5,414),(33,5,414),(36,0,414),(36,0,380),(33,-5,380),(33,5,380))],C_,.5); [m.beam((0,q*30*k,428*k),(6*k,q*62*k,474*k),17*k,17*k,I,.5,round_=6,taper=.12) for q in(-1,1)]

def pool(D,x,y,rx,ry,f,seed,inner=None,ways=(0,0)):
    """lava in a natural hollow: a ragged ellipse, with an island inside and causeways to it"""
    ph=np.random.default_rng(seed).random(3)*6.28
    for i in range(D.F.shape[0]):
        for j in range(D.F.shape[1]):
            u,v=D.o[0]+i*32+16-x,D.o[1]+j*32+16-y; a=math.atan2(v/ry,u/rx); w=1+.10*math.sin(3*a+ph[0])+.07*math.sin(5*a+ph[1]); q=math.hypot(u/rx,v/ry)/w
            if q<1 and D.F[i,j]==f and not(inner and (math.hypot(u/inner[0],v/inner[1])<1+.08*math.sin(4*a+ph[2]) or abs(u)<ways[0] or abs(v)<ways[1])): D.F[i,j]=f-32
def shore(D,x0,y0,x1,y1,f,mat=R):
    """flat stones along the edge of a natural pool, so that it isn't made of squares"""
    m=D.m; i0,j0=D.cell(x0,y0); i1,j1=D.cell(x1,y1)
    for i in range(i0,i1):
        for j in range(j0,j1):
            if D.F[i,j]!=f-32: continue
            x,y=D.o[0]+i*32+16,D.o[1]+j*32+16
            for a,b in((1,0),(-1,0),(0,1),(0,-1)):
                if D.F[i+a,j+b]==f: m.rock((x+a*13+m.r.uniform(-8,8)*abs(b),y+b*13+m.r.uniform(-8,8)*abs(a),f-13),m.r.uniform(18,29),mat,.6,12,(1,1,.62),.2)
def forge():
    D=Dungeon('forge',"The Titan's Forge",(236,228),(0,0),41,30,'104 82 72'); D.o=np.array([-3776,-320]); m=D.m; r=m.r; m.group('func_detail')
    E=D.theme('px_rock05',R,R); G=D.theme('tr_basaltf',B,R); S=D.theme('tr_basaltf',P,I,B); N=D.theme('tr_basaltf',U,B,B)
    Z=-320
    D.room(-96,-96,96,32,0,176,E); D.room(-256,32,256,480,0,320,G); D.stairs(-128,480,128,1152,'y',0,Z,240,N)
    D.room(-736,1152,736,2144,Z,480,G,'court')
    D.floor(-736,1568,736,1728,Z-32)
    for a,b in((-96,96),(-544,-416),(416,544)): D.floor(a,1568,b,1728,Z)
    D.room(-832,1568,-736,1728,Z-32,416,G); D.room(736,1568,800,1728,Z-32,128,G)
    # west: the smithy, the bellows
    D.room(-1088,1280,-736,1408,Z,176,G); D.room(-2176,992,-1088,2144,Z,352,S,'smithy'); D.room(-2400,1504,-2176,1632,Z,176,S); D.room(-3296,1120,-2400,2016,Z,416,S,'bellows'); D.octo(-3296,1120,-2400,2016,3); D.floor(-3136,1408,-3008,1728,Z-32)
    D.room(-1760,864,-1632,992,Z,144,E); D.room(-1920,576,-1504,864,Z,192,E)
    D.room(-1696,2144,-1568,2400,Z,176,G); D.room(-1696,2400,-768,2528,Z,176,G)
    # east: the slag caves, the nest
    D.room(736,1856,1088,1984,Z,176,E); D.room(1088,1536,1856,2304,Z,288,E); D.octo(1088,1536,1856,2304,3); pool(D,1408,1840,150,118,Z,5)
    D.room(1344,1344,1472,1536,Z,160,E); D.room(1152,1024,1696,1344,Z,208,E); D.room(1856,1696,2112,1824,Z,176,E)
    D.room(2112,1152,3328,2496,Z,512,E,'nest'); D.octo(2112,1152,3328,2496,5)
    pool(D,2720,1824,410,470,Z,9,(226,280),(72,72))
    D.room(2656,2496,2784,2656,Z,160,E); D.room(2496,2656,2944,2976,Z,224,E); D.octo(2496,2656,2944,2976,2)
    # north: the hall of the unfinished, the stair, the crucible
    D.room(-128,2144,128,2240,Z,256,N); D.room(-768,2240,768,3776,Z,704,G,'hall')
    for s in(-1,1): a,b=sorted((s*256,s*544)); D.floor(a,2528,b,3488,Z-32); D.floor(a,2944,b,3072,Z)
    D.room(-128,3776,128,3904,Z,256,N); D.stairs(-160,3904,160,4672,'y',Z,-640,304,N)
    F=-640; CY=5472; D.room(-992,4672,992,6272,F,832,G,'crucible'); D.octo(-992,4672,992,6272,6)
    for i in range(D.F.shape[0]):
        for j in range(D.F.shape[1]):
            x,y=D.o[0]+i*32+16,D.o[1]+j*32+16
            if D.F[i,j]==F and 4672<y<6272 and abs(x)<992 and 592<math.hypot(x,y-CY)<720 and abs(x)>112 and abs(y-CY)>112: D.F[i,j]=F-32
    D.room(-96,6272,96,6336,F,176,N); D.room(-352,6336,352,6720,F,272,S)
    D.shell(); m.group('func_detail')
    # -- the door of the mountain
    m.light((0,-50,120),380,'1 0.9 0.74',1.); m.dlight((0,-50,100),340,'0.9 0.78 0.6'); doorframe(D,0,32,0,192,176,'y',B); doorframe(D,0,480,0,256,240,'y',C_)
    for s in(-1,1): anvil(m,s*176,150,0,90,1.6); brazier(D,s*200,400,0,300 if s>0 else 0,320,HOT); banner(m,s*255,270,260,180 if s>0 else 0,110,180,'tr_clothr')
    for x,y,q in((-210,60,46),(220,70,40),(-70,20,24)): m.rock((x,y,-6),q,R,.7,15,(1,1,.7))
    ingots(m,120,250,0,20,4); ingots(m,-140,310,0,-30,3,C_)
    for y in(576,800,1024): f=D.at(0,y)[0]; D.rib(-128,128,y,f-16,250,18,30,B); D.torch(-128,y+64,f+100,0,260,HOT,dl=y==800); D.torch(128,y+64,f+100,180,260,HOT,dl=False)
    # -- slag court
    for s in(-1,1): m.light((s*660,1240,Z+250),300,HOT,.9); m.light((s*660,2060,Z+250),300,HOT,.9)
    m.light((0,1330,Z+330),380,HOT,.9); m.light((0,1960,Z+330),380,HOT,.9)
    lava(D,-832,1568,800,1728,Z,190,290,dl=((-430,1648,440),(430,1648,420)))
    fall(m,-826,1580,Z-32,-818,1716,Z+330); m.light((-770,1648,Z+190),330,LAVA,1.); m.light((-700,1648,Z+90),300,LAVA,1.); m.box(-832,1568,Z+326,-736,1728,Z+350,I,.7)
    for y in(1568,1728): m.box(-744,y-14,Z,-724,y+14,Z+384,P,.7)
    for k in range(5): m.beam((744,1584+k*32,Z-32),(744,1584+k*32,Z+96),7,7,I,.4,round_=6)
    doorframe(D,736,1648,Z-32,160,128,'x',P)
    for a,b in((-96,96),(-544,-416),(416,544)):
        m.box(a,1560,Z-30,b,1736,Z+.6,{'top':P,'side':I},.8)
        for x in(a,b-10): m.box(x,1572,Z,x+10,1724,Z+16,I,.6); [m.bev(x-3,y-8,Z,x+13,y+8,Z+30,C_,2,.5) for y in(1576,1720)]
    for x,y in((-560,1300),(560,1300),(-560,1996),(560,1996),(-256,1300),(256,1300),(-256,1996),(256,1996)):
        big=abs(x)>400; w=44 if big else 34; m.bev(x-w-14,y-w-14,Z,x+w+14,y+w+14,Z+30,B,4,.8); m.cyl(x,y,Z+30,Z+400,w,w-4,6,P,.9); m.cyl(x,y,Z+150,Z+168,w+6,w+6,6,C_,.6); m.cyl(x,y,Z+400,Z+480,w,w+34,6,B,.8)
    for s in(-1,1):
        D.torch(s*736,1480 if s<0 else 1300,Z+120,0 if s<0 else 180,280,HOT,dl=False); D.torch(s*736,2060,Z+120,0 if s<0 else 180,280,HOT,dl=False); brazier(D,s*180,2070,Z,280 if s>0 else 0,320,HOT); m.light((s*400,1300,Z+300),260,HOT,1.); m.light((s*400,2000,Z+300),260,HOT,1.)
        for x in(330,640): chain(m,s*x,1450,Z+170+40*(x%7),Z+480)
    ingots(m,-660,1210,Z,10,4); ingots(m,-610,1236,Z,55,3); ingots(m,650,2080,Z,-15,4,C_); anvil(m,330,1230,Z,30,1.2); doorframe(D,0,1152,Z,256,240,'y',C_); doorframe(D,-736,1344,Z,128,176,'x',P); doorframe(D,736,1920,Z,128,176,'x',B); doorframe(D,0,2144,Z,256,256,'y',C_)
    for x,y in((-330,1450),(120,1850),(500,1800)): bones(m,x,y,Z,2,40)
    # -- smithy: two rows of fires
    for y in(1140,1420,1716,1996): hearth(D,-2176,y,Z,0,180,150,380,280 if y==1140 else 0) if y not in(1420,1716) else None
    for x in(-1960,-1700,-1300): hearth(D,x,2144,Z,-90,180,150,360,270 if x==-1300 else 0) if x!=-1700 else None
    hearth(D,-1300,992,Z,90,180,150,360,0)
    for x,y,a in((-1980,1250,20),(-1960,1880,-30),(-1760,1360,90),(-1760,1800,60),(-1420,1180,0),(-1420,1900,120),(-1500,1560,10)): anvil(m,x,y,Z,a,1.1); m.light((x,y,Z+170),180,HOT,1.3)
    for x in(-1900,-1364):
        for y in(1330,1806): m.bev(x-50,y-50,Z,x+50,y+50,Z+26,B,4,.8); m.cyl(x,y,Z+26,Z+290,34,32,6,P,.9); m.cyl(x,y,Z+290,Z+352,34,64,6,B,.8); D.torch(x+36,y,Z+126,0,260,HOT,dl=False)
        m.beam((x,992,Z+332),(x,2144,Z+332),30,24,I,.8)
    for x,y in((-1632,1200),(-1632,1560),(-1632,1960),(-2040,1560)): chain(m,x,y,Z+150,Z+352)
    for x,y,a,q in((-1140,1500,90,I),(-1140,1560,88,C_),(-1140,1640,94,I),(-1140,1980,80,I),(-1600,1040,0,C_)): ingots(m,x,y,Z,a,4,q)
    for x,y in((-1130,1080),(-1180,1060),(-2130,1560),(-1820,2090)): m.ent('misc_barrel',(x,y,Z+4),angle=int(r.integers(0,360)))
    m.cyl(-1500,1330,Z,Z+34,44,48,12,'tr_boards',.5); m.cyl(-1500,1330,Z+32,Z+33.5,42,42,12,'tr_iron',.4); doorframe(D,-1088,1344,Z,128,176,'x',P); doorframe(D,-2176,1568,Z,128,176,'x',C_)
    m.light((-1590,1500,Z+300),460,HOT,.85); m.light((-1500,1900,Z+250),300,HOT,1.)
    # -- the hidden store
    D.chest(-1712,620,90,'chest_forge',420,800); D.candles(-1860,640,Z,4,20,150,200); ingots(m,-1560,640,Z,0,4,C_); ingots(m,-1550,720,Z,30,3); rockslide(m,-1780,900,Z,40,7,R); bones(m,-1600,800,Z,2)
    # -- the bellows: a furnace as big as a house and the two lungs that feed it
    lava(D,-3136,1408,-3008,1728,Z,150,330,dl=((-3030,1568,440),))
    m.box(-3296,1300,Z,-3150,1408,Z+300,P,.9); m.box(-3296,1728,Z,-3150,1836,Z+300,P,.9); m.box(-3296,1408,Z+190,-3150,1728,Z+300,P,.9); m.box(-3158,1290,Z+296,-3140,1846,Z+316,C_,.6); m.box(-3158,1400,Z+178,-3140,1736,Z+194,C_,.6); m.hull([(-3296,1300,Z+300),(-3296,1836,Z+300),(-3150,1300,Z+300),(-3150,1836,Z+300),(-3296,1430,Z+416),(-3296,1706,Z+416),(-3220,1430,Z+416),(-3220,1706,Z+416)],P,.9)
    m.box(-3292,1408,Z-32,-3286,1728,Z+190,'tr_coals',.8); m.light((-3240,1568,Z+80),420,LAVA,1.); m.light((-2960,1568,Z+150),460,LAVA,.9)
    bellows(m,-2960,1290,Z,152,1.15); bellows(m,-2960,1846,Z,208,1.15)
    for x,y in((-2620,1330),(-2620,1806)): m.bev(x-52,y-52,Z,x+52,y+52,Z+28,B,4,.8); m.cyl(x,y,Z+28,Z+340,36,34,6,P,.9); m.cyl(x,y,Z+340,Z+416,36,70,6,B,.8); D.torch(x+38,y,Z+130,0,280,HOT,dl=y<1500)
    for x,y in((-2800,1420),(-2800,1720),(-2560,1568)): chain(m,x,y,Z+190,Z+416)
    for y in(1230,1900): m.light((-2560,y,Z+220),260,HOT,1.1)
    anvil(m,-2540,1240,Z,45,1.3); ingots(m,-2470,1860,Z,60,4); D.chest(-2470,1960,-120,'chest_forge',420,800) if D.isopen(-2470,1960) else None
    # -- passage to the hall
    D.torch(-1696,2300,Z+100,0,240,HOT); D.torch(-1300,2528,Z+100,-90,240,HOT,dl=False); D.torch(-980,2400,Z+100,90,240,HOT,dl=False); doorframe(D,-768,2464,Z,128,176,'x',B)
    # -- slag caves
    lava(D,1216,1696,1600,1984,Z,140,300,dl=((1408,1840,400),)); shore(D,1200,1680,1620,2000,Z); D.torch(1090,1700,Z+100,0,260,HOT,dl=False) if 0 else None
    for i in range(60):
        e=int(r.integers(0,4)); t=r.uniform(.05,.95); x,y=[(1088+768*t,1546),(1088+768*t,2296),(1096,1536+768*t),(1848,1536+768*t)][e]
        if (e==2 and abs(y-1920)<110) or (e==0 and abs(x-1408)<110) or (e==3 and abs(y-1760)<110) or not D.isopen(x,y): continue
        m.rock((x,y,Z),r.uniform(26,56),R,.7,15,(1,1,r.uniform(.8,1.9)))
    for x,y,q in((1230,2150,60),(1700,2100,70),(1250,1680,46),(1620,1640,50)): m.rock((x,y,Z-6),q,R,.7,16,(1,1,.9))
    for k in range(12): x,y=r.uniform(1150,1800),r.uniform(1600,2240); L=r.uniform(40,110); m.cyl(x,y,Z+288-L,Z+292,2,L*.18+4,7,R,.7)
    [m.light((x,y,Z+150),230,HOT,1.2) for x,y in((1240,1660),(1700,1700),(1240,2160),(1700,2180))]; m.light((1580,1180,Z+110),240,HOT,1.2); m.light((1470,1920,Z+190),420,HOT,.9); D.candles(1200,1100,Z,5,24,150,220,LAVA); D.chest(1630,1090,120,'chest_forge',420,800); web(m,1154,1026,Z+206,0,130); bones(m,1420,1140,Z,4,70)
    m.light((1984,1760,Z+100),180,LAVA,1.3); m.light((900,1920,Z+100),190,HOT,1.3)
    # -- the nest
    shore(D,2240,1280,3200,2370,Z); lava(D,2272,1312,3168,2336,Z,200,250,dl=((2400,1640,460),(3040,2010,460)))
    SP=((2230,1480),(2400,1270),(3020,1270),(3220,1500),(3220,2160),(2900,2400),(2400,2390),(2220,2060))
    for i in range(130):
        a=r.random()*6.283; x=2720+math.cos(a)*r.uniform(520,610); y=1824+math.sin(a)*r.uniform(590,680)
        if any(math.hypot(x-p,y-q)<110 for p,q in SP): continue
        if not D.isopen(x,y) or (x<2300 and abs(y-1760)<150) or (y>2380 and abs(x-2720)<130): continue
        m.rock((x,y,Z-6),r.uniform(30,74),R,.7,15,(1,1,r.uniform(.8,2.2)))
    for k in range(22): x,y=r.uniform(2250,3190),r.uniform(1290,2360); L=r.uniform(60,190); m.cyl(x,y,Z+512-L,Z+516,2,L*.17+5,7,R,.7)
    for x,y in((2630,1610),(2810,1612),(2636,2040),(2806,2036)):                                  # eggs, still glowing
        for k in range(3): a=r.random()*6.28; q=r.uniform(6,26); m.dome(x+math.cos(a)*q,y+math.sin(a)*q,Z-4,r.uniform(12,20),r.uniform(26,40),'tr_coals',8,3,.3)
        m.light((x,y,Z+60),200,LAVA,1.2)
    [m.light((x,y,Z+340),340,LAVA,.9) for x,y in((2480,1560),(2960,1560),(2480,2090),(2960,2090))]; m.light((2720,1824,Z+300),420,HOT,.9); [m.light((2720+math.cos(q)*520,1824+math.sin(q)*570,Z+210),300,HOT,1.) for q in np.arange(.2,6.28,math.pi/5)]
    for x,y in((2240,1500),(3210,1700),(3200,2050),(2300,2200)): bones(m,x,y,Z,3,50)
    m.ent('misc_model',(3190,1870,Z),yaw=200,model='models/bones_giant.glb',scale=.6)
    D.chest(2720,2920,-90,'chest_forge',500,900); D.candles(2570,2740,Z,5,24,160,220,LAVA); web(m,2560,2660,Z+222,0,120); m.light((2800,2800,Z+130),240,HOT,1.2); bones(m,2850,2720,Z,3,40); ingots(m,2860,2860,Z,20,3,C_)
    # -- hall of the unfinished: four titans standing in the fire
    for s in(-1,1):
        a,b=sorted((s*256,s*544)); lava(D,a,2528,b,3488,Z,190,310,dl=((s*400,3008,480),))
        for y in(2528,2944,3072,3488): m.box(a-6,y-6,Z-32,b+6,y+6,Z+3,C_,.6)
        for x in(a,b):
            for y0,y1 in((2534,2938),(3078,3482)): m.box(x-6,y0,Z-32,x+6,y1,Z+14,I,.6)
        m.box(a,2944,Z-30,b,3072,Z+.6,{'top':P,'side':I},.8)
        for y,st in((2736,1 if s<0 else 2),(3280,3 if s<0 else 4)):
            colossus(m,s*400,y,Z-32,0 if s<0 else 180,540,st); m.light((s*270,y-170,Z+300),280,LAVA,1.)
        for y in(2330,2640,3010,3380,3690):
            m.bev(s*768-46*(s>0),y-34,Z,s*768+46*(s<0),y+34,Z+640,B,4,.9); m.hull([(s*768,y-34,Z+560),(s*768,y+34,Z+560),(s*768,y-34,Z+704),(s*768,y+34,Z+704),(s*600,y-34,Z+704),(s*600,y+34,Z+704)],B,.9)
        for y in(2500,3180): D.torch(s*768,y,Z+130,180 if s>0 else 0,280,HOT,dl=False)
        for y in(2600,2900,3200,3500): chain(m,s*180,y,Z+300+((y*7)%130),Z+704)
        for x,y,a_ in((s*640,2620,20),(s*660,3440,70)): ingots(m,x,y,Z,a_,4,I if y<3000 else C_)
        brazier(D,s*190,3700,Z,300 if s>0 else 0,330,HOT); brazier(D,s*190,2300,Z,0,320,HOT)
    m.beam((0,2240,Z+690),(0,3776,Z+690),50,40,I,.9); [m.beam((-768,y,Z+672),(768,y,Z+672),40,36,I,.9) for y in(2736,3280)]
    for y in(2500,3008,3500): m.light((0,y,Z+440),520,HOT,.85); [m.light((s*690,y+90,Z+260),300,HOT,1.) for s in(-1,1)]
    m.box(-118,2300,Z-1,118,3700,Z+.6,{'top':P,'side':I},.9)
    # -- the sealed gate
    doorframe(D,0,3776,Z,256,256,'y',C_,36); m.group('func_gate',0,targetname='forge_gate',_dirt='-1',_minlight='18'); m.box(-128,3828,Z,128,3860,Z+256,P,.9); m.box(-112,3823,Z+40,112,3865,Z+220,{'side':(U,1.4)}); m.group('func_detail')
    for i,y in enumerate((4032,4224,4416,4608)):
        f=D.at(0,y)[0]-16; D.rib(-160,160,y,f,320,20,32,B); D.torch(-160 if i%2 else 160,y-96,f+130,0 if i%2 else 180,280,HOT,dl=i%2==1)
    # -- the crucible
    f=F; lava(D,-992,4672,992,6272,F,170,320,dl=((-560,5000,440),(560,5000,440),(-560,5940,440),(560,5940,440)))
    for i in range(12):
        a=math.pi*2*(i+.5)/12; x,y=math.cos(a)*850,CY+math.sin(a)*690
        if not D.isopen(x,y): continue
        m.bev(x-58,y-58,f,x+58,y+58,f+36,B,4,.9); m.cyl(x,y,f+36,f+640,42,38,6,P,.9); m.cyl(x,y,f+230,f+254,50,50,6,C_,.6); m.cyl(x,y,f+640,f+740,40,96,6,B,.9); m.box(x-70,y-70,f+740,x+70,y+70,f+832,B,.9)
    for x,y in((-470,CY-470),(470,CY-470),(-470,CY+470),(470,CY+470)):
        pour(m,x,y,f-32,f+430); [chain(m,x+q*70,y,f+540,f+832,6) for q in(-1,1)]; m.light((x,y,f+130),330,LAVA,1.)
    for s in(-1,1): brazier(D,s*300,CY+330,f,0,360,HOT); banner(m,s*300,6271,f+520,-90,170,330,'tr_clothr'); colossus(m,s*760,5980,f,-90-s*30,420,3); D.torch(s*250,6271,f+140,-90,300,HOT,dl=False)
    for ri,ro in((566,624),(690,748)): m.tube(0,CY,f-32,f+1,ro,ri,48,P,.8)                          # rims, so that the moat is round
    for ri in(560,744): m.tube(0,CY,f-6,f+2,ri+8,ri,48,C_,.6)
    m.cyl(0,CY,f-1,f+.7,300,300,20,{'top':(P,1.2),'side':I}); m.tube(0,CY,f-1,f+1.4,316,300,20,C_,.6); m.tube(0,CY,f-1,f+1.4,150,140,20,C_,.6)
    anvil(m,0,5860,f,0,5.,B); m.light((0,5760,f+230),320,HOT,1.); m.light((0,CY,f+480),680,HOT,.8); [m.light((math.cos(q)*840,CY+math.sin(q)*690,f+260),300,HOT,1.) for q in np.arange(0,6.28,math.pi/6)]; m.dlight((0,5600,f+240),460,'0.7 0.35 0.14')
    for x,y,a in((-520,5700,20),(530,5300,70),(-430,5180,-20)): ingots(m,x,y,f,a,3,I)
    # -- the hoard
    m.light((0,6400,f+190),380,HOT,1.); m.light((0,6640,f+170),330,'1 0.72 0.36',1.); m.dlight((0,6620,f+120),340,'0.9 0.55 0.24')
    D.chest(-250,6640,-60,'chest_forge_boss',1700,2800,3600); D.chest(250,6640,240,'chest_forge',700,1200); D.chest(-280,6410,0,'chest_forge',600,1100)
    for x,y,q in((-120,6680,56),(110,6690,60),(300,6480,46)): m.rock((x,y,f-4),q,'tr_gold',.5,18,(1,1,.42),.16)
    for x,y,a,q in((300,6400,10,C_),(-300,6520,80,I),(40,6680,0,C_)): ingots(m,x,y,f,a,5,q)
    hearth(D,-352,6560,f,0,150,140,300,0); D.torch(352,6580,f+120,180,300,HOT,dl=False); teleport(D,0,6530,f,(0,170,30),90,'1 0.5 0.2')
    # ------------ who lives here
    M_=D.monster
    M_('fg',-70,1010,50,-90); M_('fg',70,1010,50,-90)
    for x,y,t in((-340,1400,'ft'),(-620,1420,'ft'),(300,1450,'fs'),(620,1420,'ft'),(-330,1880,'fg'),(330,1900,'ft'),(0,1900,'fh'),(-620,1880,'ft'),(640,1840,'fs')): M_(t,x,y,51)
    for x,y,t in((-1240,1360,'fs'),(-1420,1260,'fs'),(-1240,1760,'ft'),(-1440,1980,'fs'),(-1620,1420,'ft'),(-1700,1700,'fs'),(-1900,1120,'ft'),(-1960,1640,'fw'),(-2040,1340,'fs'),(-1980,2000,'fg'),(-1620,2040,'ft'),(-1700,1090,'fw')): M_(t,x,y,52 if x>-1600 else 53)
    m.light((-1700,720,Z+140),300,HOT,1.)
    M_('ft',-1800,760,53,0); M_('ft',-1590,740,53)
    M_('drath',-2760,1568,56,0); M_('ft',-2640,1200,54); M_('ft',-2600,1930,54); M_('fw',-2880,1420,54,0); M_('ft',-2480,1420,54); M_('fg',-2470,1660,54,0)
    M_('fg',-1632,2300,54,-90); M_('fh',-1100,2464,54,180)
    for x,y in((1200,1640),(1560,1640),(1700,1880),(1580,2140),(1220,2040),(1420,2200)): M_('fc',x,y,52)
    M_('fc',1300,1220,53); M_('fc',1540,1240,53); M_('ft',1420,1100,53); M_('fc',1980,1760,53,180)
    M_('mother',2720,1824,56,180)
    for x,y in SP: M_('fc',x,y,54)
    for x,y in((2620,1720),(2830,1730),(2620,1930),(2820,1920)): M_('fcs',x,y,53)
    M_('fc',2640,2780,55)
    for x,y,t in((-150,2620,'fg'),(150,2700,'fh'),(-650,2560,'ft'),(660,2820,'fs'),(-660,2900,'fw'),(640,2460,'ft'),(-400,3008,'fg'),(400,3008,'fg'),(-140,3240,'fh'),(150,3330,'fg'),(-650,3380,'fs'),(650,3300,'fw'),(-60,3640,'fh'),(70,3640,'fh')): M_(t,x,y,55 if y<3100 else 56)
    for y in(4160,4500): M_('fg',-60,y,57,-90); M_('fg',60,y,57,-90)
    for s in(-1,1): M_('fh',s*84,4870,58,-90); M_('fw',s*870,5480,58); M_('fg',s*300,5150,58,-90); M_('fts',s*220,5380,57); M_('fts',s*420,5560,57); M_('fts',s*180,5640,57)
    M_('titan',0,5620,60,-90)
    m.ent('info_player_start',(0,60,30),angle=90); exits(D,(-96,-96,0,96,-52,176),0,"The Titan's Forge","The Titan's Forge: levels 50 to 60. The lava burns. Bring friends.",4)
    return D
def gate_forge():
    """the way in, in the southern Titan Spine: an iron gate in a cliff of basalt columns, two titans on guard. z 0 = the floor, -y is the front"""
    from dungeon_gates import leave
    m=M('gate_forge',33); r=m.r; m.group('func_detail'); D=type('D',(),{'m':m})
    m.box(-350,-380,-130,350,130,0,{'top':'tr_basaltf','side':B},1.)
    for i in range(6): m.box(-170-i*12,-380-(i+1)*28,-130,170+i*12,-376,-i*15-15,{'top':'tr_basaltf','side':B},.8)
    # the cliff: six-sided columns, tallest in the middle, broken off at their own heights
    for j,y in enumerate((92,148,204,260,316)):
        for x in range(-520,521,58):
            x+=29*(j%2); 
            if abs(x)<150 and y<150: continue
            h=(300+90*j)*math.exp(-(x/470)**2)+r.uniform(-34,34)+60; k=33+r.uniform(-1,2)
            if abs(x)<230: h=max(h,356+r.uniform(0,60))
            P_=m.ngon(x,y+abs(x)*.10,k,6,math.pi/6); t=r.uniform(-12,12,2); m.hull([(a,b,-130) for a,b in P_]+[(a,b,h+(a-x)*t[0]/k+(b-y)*t[1]/k) for a,b in P_],{'side':B,'top':'tr_basaltf'},.9)
    # the gate: a frame of plates, a lintel of runes
    for s in(-1,1): m.hull([(s*x,y,z) for x,y,z in((104,-70,0),(196,-70,0),(104,140,0),(196,140,0),(104,-50,300),(180,-50,300),(104,140,300),(180,140,300))],P,.9); m.box(min(s*94,s*108),-78,0,max(s*94,s*108),130,214,C_,.6)
    m.box(-108,-60,214,108,140,300,B,.9); m.box(-150,-64,226,150,-52,290,{'side':(U,.66),'top':B,'bot':B},.66); m.box(-190,-78,300,190,140,326,C_,.7); m.bev(-204,-90,326,204,140,356,I,5,.8); m.box(-94,122,0,94,134,214,I)
    for k in range(5): m.box(-94+k*42,-30,170+abs(k-2)*4,-94+k*42+12,-18,214,I,.5)                       # the raised teeth of the gate
    leave(m,(-92,56,0,92,122,210),'forge'); m.light((0,70,120),240,LAVA,1.); m.dlight((0,40,110),320,'1 0.40 0.12')
    for s in(-1,1):
        colossus(m,s*272,-96,0,-90,430,4 if s<0 else 3); m.cyl(s*146,-190,0,44,26,32,8,I,.6); m.cyl(s*146,-190,44,50,28,26,8,'tr_coals',.5); m.light((s*146,-190,90),300,HOT,1.1); m.dlight((s*146,-190,92),330,HOT)
    rockslide(m,-330,-330,-20,60,8,B); rockslide(m,360,-250,-20,60,8,B); ingots(m,250,-320,0,20,3); 
    for x,y,q in((-420,-120,90),(430,-60,100),(-470,60,120),(500,90,120)): m.rock((x,y,-40),q,B,.9,16,(1,1,.9))
    m.sky(); return m
if __name__=='__main__':
    a=[q for q in sys.argv[1:] if q[0]!='-'] or ['forge']
    for q in a:
        if q=='gate_forge': b=build(gate_forge(),light=('-extra4','-dirt','-dirtdepth','48','-dirtscale','.7','-bspxhdr')); print(b,os.path.getsize(b)//1024,'KB')
        if q=='forge': D=forge(); print('entities',len(D.m.ents),'dlights',sum(e['classname']=='set_dlight' for e in D.m.ents),'lights',sum(e['classname']=='light' for e in D.m.ents)); D.m.write('/home/claude/out/forge.map') if '-map' in sys.argv else compile_(D,'-fast' in sys.argv)
