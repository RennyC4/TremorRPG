"""The Drowned Crypt (maps/crypt.bsp) and the Tomb of the Sun King (maps/tomb.bsp), 2026-12-27.
python dungeons.py [crypt] [tomb]    writes /home/claude/out/<name>.map and .bsp (needs qbsp, vis, light)
Entrances in the world: dungeon_gates.py. Rules (gate, bosses that call for help): server/sv_dungeon.qc"""
import sys
from dgrid import *; import dgrid, bl; bl.OT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../../textures/')
dgrid.TPL.update({
 'cz':dict(base='zombie',displayname='Drowned Acolyte',monster_id='crypt_zombie',model='models/zombie_drowned_m.glb',voice='drowned_zombie',loottable='crypt'),
 'cs':dict(base='skeleton',displayname='Crypt Guard',monster_id='crypt_skeleton',model='models/skeleton_crypt_m.glb',voice='skeleton',loottable='crypt'),
 'cp':dict(base='spider',displayname='Cistern Spider',monster_id='crypt_spider',model='models/spider_reach.glb',voice='reach_spider',loottable='crypt_spider'),
 'sister':dict(base='skeleton',displayname='Sister Ysolde',monster_id='crypt_sister',model='models/skeleton_sister_m.glb',voice='skeleton_captain',loottable='crypt_mini',mul=(3.1,1.25,2.6,3.2),main_hand='Steel Whip',off_hand='None',attack_type=2,attack_speed=1.1,attack_length=110,scale=1.12,gender='Female',spell_name='thorn',spell_cooldown=9,respawn_finished=2700,sight_range=1000,guards='crypt_gate',block_chance=0,blockvalue=0,stagger_resist=.4),
 'brood':dict(base='spider',displayname='Brood Matron',monster_id='crypt_brood',model='models/spider_reach.glb',voice='reach_spider',loottable='crypt_mini',mul=(4.2,1.35,3.2,3.5),scale=1.9,attack_length=92,attack_speed=1.5,respawn_finished=2700,sight_range=900,guards='crypt_gate',stagger_resist=.6,dodge_chance=0),
 'abbot':dict(base='skeleton',displayname='Abbot Morvane',monster_id='crypt_abbot',model='models/skeleton_abbot_m.glb',voice='warden',loottable='crypt_boss',mul=(4.6,1.45,3.2,5),main_hand='Drowned Maul',off_hand='None',attack_type=3,attack_speed=2.1,attack_length=84,speed=25,scale=1.3,spell_name='thorn',spell_cooldown=8,respawn_finished=3600,sight_range=1000,ai_leash_dist=600,summon='crypt_dead',block_chance=0,blockvalue=0,stagger_resist=.7),
 'czs':dict(base='zombie',displayname='Risen Acolyte',monster_id='crypt_zombie',model='models/zombie_drowned_m.glb',voice='drowned_zombie',summoned='crypt_dead',mul=(.55,.85,.3,.2),speed=25),
 'tr':dict(base='human',displayname='Tomb Raider',monster_id='tomb_raider',model='models/marauder_m.glb',voice='marauder',loottable='tomb'),
 'tw':dict(base='human',displayname='Raider Whipmaster',monster_id='tomb_raider',model='models/marauder_m.glb',voice='marauder',loottable='tomb',main_hand='Mithril Whip',attack_type=2,attack_speed=1.1,attack_length=110,mul=(1,.72,1,1),block_chance=0),
 'ts':dict(base='skeleton',displayname='Tomb Guard',monster_id='tomb_skeleton',model='models/skeleton_tomb_m.glb',voice='skeleton',loottable='tomb',main_hand='Sunstone Sword',off_hand='Sunstone Shield'),
 'tm':dict(base='skeleton',displayname='Tomb Breaker',monster_id='tomb_skeleton',model='models/skeleton_tomb_m.glb',voice='skeleton',loottable='tomb',main_hand='Sunstone Maul',off_hand='None',attack_type=3,attack_speed=2.2,attack_length=80,mul=(1.25,1.3,1.2,1.2),block_chance=0,blockvalue=0),
 'tz':dict(base='zombie',displayname='Embalmed Servant',monster_id='tomb_zombie',model='models/zombie_tomb_m.glb',voice='zombie',loottable='tomb'),
 'tp':dict(base='spider',displayname='Pit Spider',monster_id='tomb_spider',model='models/spider.glb',voice='spider',loottable='tomb_spider'),
 'zhara':dict(base='human',displayname='Zhara the Looter',monster_id='tomb_zhara',model='models/bandit_leader_m.glb',voice='bandit_leader',loottable='tomb_mini',mul=(3.6,1.3,3,5),main_hand='Sunstone Whip',attack_type=2,attack_speed=.9,attack_length=110,scale=1.08,dodge_chance=.35,respawn_finished=2700,sight_range=1000,guards='tomb_gate',block_chance=0,blockvalue=0),
 'embalmer':dict(base='zombie',displayname='The Embalmer',monster_id='tomb_embalmer',model='models/zombie_tomb_m.glb',voice='zombie',loottable='tomb_mini',mul=(2.9,1.4,3,3.5),scale=1.3,attack_length=76,spell_name='thorn',spell_cooldown=7,respawn_finished=2700,sight_range=1000,guards='tomb_gate'),
 'king':dict(base='skeleton',displayname='Azhar the Sunless',monster_id='tomb_king',model='models/skeleton_king_m.glb',voice='skeleton_captain',loottable='tomb_boss',mul=(5.2,1.4,3.4,5),main_hand='Sunless Sword',off_hand='Sunless Shield',attack_type=1,attack_speed=1.5,attack_length=88,scale=1.34,spell_name='thorn',spell_cooldown=7,respawn_finished=3600,sight_range=1100,ai_leash_dist=700,summon='tomb_dead',block_chance=.3,blockvalue=34,stagger_resist=.7),
 'tss':dict(base='skeleton',displayname='Risen Guard',monster_id='tomb_skeleton',model='models/skeleton_tomb_m.glb',voice='skeleton',summoned='tomb_dead',main_hand='Sunstone Sword',off_hand='None',mul=(.55,.8,.3,.2),block_chance=0),
})
# ------------------------------------------------------------ dressing
def coffin(m,x,y,z,a=0,stone='tr_flag',lid='tr_graystone',open_=False,big=1.):
    with m.push(x,y,z,a):
        w,l=26*big,52*big; m.box(-w-6,-l-6,0,w+6,l+6,8,stone,.6); m.bev(-w,-l,8,w,l,34*big,stone,2,.5); m.bev(-w-3,-l-3,34*big,w+3,l+3,40*big,lid,2,.5)
        if open_:
            with m.push(w*.9,-l*.1,6,8): m.hull([(q,p,t+ (0 if q<0 else 22)) for q in(-w*.2,w*1.1) for p in(-l,l) for t in(0,6)],lid,.5)
        else: m.hull([(-w*.5,-l*.75,40*big),(w*.5,-l*.75,40*big),(-w*.5,l*.75,40*big),(w*.5,l*.75,40*big),(0,-l*.6,50*big),(0,l*.6,50*big)],lid,.4)
def monk(m,x,y,z,a=0,h=150,mat='tr_cliff',base='tr_graystone'):
    """hooded stone figure with folded hands; looks along +x"""
    k=h/150
    with m.push(x,y,z,a):
        m.bev(-26*k,-26*k,0,26*k,26*k,24*k,base,3,.5); m.loft([((0,0,24*k),[19*k]*8),((0,0,60*k),[16*k]*8),((0,0,100*k),[15*k]*8),((0,0,118*k),[11*k]*8)],mat,.4)
        m.loft([((1*k,0,112*k),[8*k]*8),((2*k,0,128*k),[10.5*k]*8),((0,0,142*k),[7*k]*8),((-2*k,0,150*k),[2*k]*8)],mat,.4); m.beam((11*k,-15*k,96*k),(19*k,1*k,84*k),9*k,9*k,mat,.4,round_=6); m.beam((11*k,15*k,96*k),(19*k,-1*k,84*k),9*k,9*k,mat,.4,round_=6)
def guardstatue(m,x,y,z,a=0,h=300,mat='tr_sanddrift',base='tr_sandblk'):
    """seated-straight royal guard with a staff, looks along +x"""
    k=h/300
    with m.push(x,y,z,a):
        m.bev(-52*k,-44*k,0,52*k,44*k,40*k,base,4,.6)
        for s in(-1,1): m.hull([(-20*k,s*6*k,40*k),(24*k,s*6*k,40*k),(-20*k,s*30*k,40*k),(24*k,s*30*k,40*k),(-14*k,s*6*k,150*k),(16*k,s*6*k,150*k),(-14*k,s*28*k,150*k),(16*k,s*28*k,150*k)],mat,.6); m.hull([(-12*k,s*36*k,140*k),(10*k,s*36*k,140*k),(-12*k,s*54*k,140*k),(10*k,s*54*k,140*k),(-14*k,s*40*k,222*k),(12*k,s*40*k,222*k),(-14*k,s*58*k,216*k),(12*k,s*58*k,216*k)],mat,.6)
        m.hull([(-20*k,p,q) for p in(-32*k,32*k) for q in(135*k,160*k)]+[(20*k,p,q) for p in(-32*k,32*k) for q in(135*k,160*k)],'tr_gold',.6)
        m.hull([(-18*k,-30*k,158*k),(18*k,-30*k,158*k),(-18*k,30*k,158*k),(18*k,30*k,158*k),(-20*k,-46*k,226*k),(18*k,-46*k,226*k),(-20*k,46*k,226*k),(18*k,46*k,226*k)],mat,.6)
        m.hull([(-22*k,-20*k,222*k),(4*k,-26*k,222*k),(-22*k,20*k,222*k),(4*k,26*k,222*k),(-22*k,-24*k,262*k),(6*k,-22*k,266*k),(-22*k,24*k,262*k),(6*k,22*k,266*k),(-14*k,-14*k,288*k),(4*k,-14*k,290*k),(-14*k,14*k,288*k),(4*k,14*k,290*k)],'tr_gold',.6)
        m.hull([(4*k,-13*k,228*k),(19*k,-10*k,230*k),(4*k,13*k,228*k),(19*k,10*k,230*k),(4*k,-14*k,276*k),(18*k,-11*k,274*k),(4*k,14*k,276*k),(18*k,11*k,274*k)],mat,.6); m.beam((22*k,48*k,40*k),(22*k,48*k,290*k),8*k,8*k,'tr_gold',.5,round_=6); m.dome(22*k,48*k,288*k,12*k,14*k,'tr_gold',8,3)
def web(m,x,y,z,a,w,tilt=0):
    """in the corner under the ceiling: the texture's own corner sits at (x,y,z)"""
    g=m.cur; m.group('func_detail_illusionary'); u=np.array([math.cos(a),math.sin(a),0]); m.card(np.array([x,y,z])+u*w/2-np.array([0,0,w/2]),u,(0,0,-1),w,w,'{tr_web',.25); m.cur=g
def pew(m,x,y,z,a=0,l=90,broken=0):
    with m.push(x,y,z,a):
        for s in(-1,1): m.box(-10,s*l/2-3,0,12,s*l/2+3,38 if s<0 or not broken else 18,'dlv_wood2a',.4)
        if broken: m.beam((0,-l/2,18),(4,l/2+14,2),20,4,'dlv_wood2a',.4)
        else: m.box(-8,-l/2,16,12,l/2,20,'dlv_wood2a',.4); m.box(-11,-l/2,20,-7,l/2,38,'dlv_wood2a',.4)
def bones(m,x,y,z,n=1,rad=20):
    for i in range(n): a=m.r.random()*6.28; q=rad*m.r.random(); m.ent('misc_model',(x+q*math.cos(a),y+q*math.sin(a),z),yaw=int(m.r.integers(0,360)),model='models/bones_small.glb',scale=round(m.r.uniform(.5,.9),2))
def banner(m,x,y,z,a,w=58,h=120,tex='tr_banskull'):
    """hangs on a wall, face along +x"""
    with m.push(x,y,z,a): m.box(1,-w/2,-h,2.5,w/2,0,{'side':(tex,'fit'),'top':'tr_boards'}); m.beam((3,-w/2-6,1),(3,w/2+6,1),5,5,'tr_boards',.4)
def brazier(D,x,y,z,lev=380,lit=330,col='1 0.55 0.24'):
    m=D.m; m.cyl(x,y,z,z+5,16,12,8,'tr_iron',.5); m.cyl(x,y,z+5,z+30,4,4,6,'tr_iron',.5); m.cyl(x,y,z+30,z+42,9,19,8,'tr_iron',.5); m.cyl(x,y,z+42,z+45,15,13,8,'tr_coals',.4); m.light((x,y,z+74),lit,col,1.2); lev and m.dlight((x,y,z+72),lev,col); m.ent('misc_walltorch1',(x,y,z+34),yaw=0) if 0 else None
def wallcoffins(D,x,y0,y1,f,side,rows=2,step=128,mat='tr_flag'):
    """burial niches: shelves with bones against the wall x, opening towards side (+1 / -1)"""
    m=D.m; n=int((y1-y0)//step); d=40*side
    for i in range(n):
        y=y0+(y1-y0-n*step)/2+i*step
        m.box(min(x,x+d),y-7,f,max(x,x+d),y+7,f+rows*62+14,mat,.6)
        for r in range(rows):
            m.box(min(x,x+d),y+7,f+r*62,max(x,x+d),y+step-7,f+r*62+10,mat,.6)
            if m.r.random()<.75: m.ent('misc_model',(x+d*.5,y+step/2,f+r*62+10),yaw=90+int(m.r.integers(-14,14)),model='models/bones_small.glb',scale=round(m.r.uniform(.6,.8),2))
        m.box(min(x,x+d),y+7,f+rows*62,max(x,x+d),y+step-7,f+rows*62+14,mat,.6)
    y=y0+(y1-y0-n*step)/2+n*step; m.box(min(x,x+d),y-7,f,max(x,x+d),y+7,f+rows*62+14,mat,.6)
def exits(D,trig,zone,title,msg,start):
    m=D.m; D.brush('trigger_changelevel',trig,map='world.hmp',spawnloc=start); b=D.brush
    i=np.argwhere(~np.isnan(D.F)); lo=D.o+i.min(0)*32; hi=D.o+(i.max(0)+1)*32; b('trigger_zone',(lo[0],lo[1],np.nanmin(D.F)-8,hi[0],hi[1],np.nanmax(D.K)),zonename=title,music=4,pvp=2,message=msg)
def teleport(D,x,y,f,dest,yaw,col='0.35 0.75 1'):
    """a way back up behind the boss"""
    m=D.m; m.cyl(x,y,f,f+8,58,52,12,'tr_graystone',.6); m.cyl(x,y,f+8,f+10,40,40,12,'tr_crystal',.5); m.light((x,y,f+60),220,col,1.3); m.dlight((x,y,f+50),240,col)
    m.ent('trigger_teleport',(x,y,f+12),target='way_up',spawnflags=1,mins='-34 -34 -4',maxs='34 34 70'); m.ent('info_teleport_destination',dest,targetname='way_up',angles=f'0 {yaw} 0')
def doorframe(D,x,y,f,w,h,axis,mat,d=40,over=None):
    """moulding round an opening of width w centred at x,y; axis 'y': you walk along y"""
    m=D.m
    with m.push(x,y,f,0 if axis=='y' else 90):
        for s in(-1,1): m.box(min(s*(w/2-10),s*w/2),-d/2,0,max(s*(w/2-10),s*w/2),d/2,h,mat,.6)
        m.box(-w/2+10,-d/2,h-14,w/2-10,d/2,h,mat,.6)
        if over: m.box(-w/2,over[0],h,w/2,over[1],over[2],over[3],1.)          # wall between the lintel and a ceiling that is higher: (y0, y1, ceiling, texture)
def rockslide(m,x,y,z,rad,n,mat): rubble(m,x,y,z,rad,n,9,30,mat)
FIRE='1 0.55 0.24'; GHOST='0.36 0.85 0.72'; PALE='0.95 0.9 0.72'

def crypt():
    D=Dungeon('crypt','The Drowned Crypt',(150,200),(-2100,-300),11,20,'62 80 74'); D.o=np.array([-2112,-320]); m=D.m; r=m.r; m.group('func_detail')
    A=D.theme('tr_flag','tr_mossbrk','dlv_stonebrk6a'); B=D.theme('dlv_stoneflr2a','dlv_stonebrk6a','dlv_stonebrk6a'); W=D.theme('tr_cliff','tr_mossbrk','px_rock05'); N=D.theme('px_rock05','px_rock05','px_rock05'); T=D.theme('tr_flags','tr_tracery','tr_graystone','tr_graystone'); T=D.theme('tr_marblef','tr_graystone','dlv_stonebrk6a','tr_graystone')
    D.room(-64,-96,64,0,0,144,A); D.room(-160,0,160,288,0,208,A); D.stairs(-64,288,64,672,'y',0,-160,176,A); D.room(-320,672,320,1056,-160,256,A); D.room(-96,1056,96,1120,-160,176,A)
    D.room(-416,1120,416,2240,-160,416,A)
    for s in(-1,1): x=s*352; D.floor(min(x-s*32,x+s*32),1184,max(x-s*32,x+s*32),1568,-208); D.floor(min(x-s*32,x+s*32),1760,max(x-s*32,x+s*32),2176,-208)
    D.room(-80-16,2240,96,2336,-160,176,A); D.room(-288,2336,288,2848,-160,352,A); D.octo(-288,2336,288,2848,3)
    # west: ossuary and the sister's chapel
    D.room(-640,1600,-416,1728,-160,160,B); D.room(-1408,1280,-640,2048,-160,288,B); D.room(-1472,1632,-1408,1728,-160,128,B); D.room(-1792,1536,-1472,1824,-160,176,B)
    D.stairs(-1088,2048,-960,2432,'y',-160,-288,176,B); D.room(-1536,2432,-576,3232,-288,400,T,'chapel'); D.octo(-1536,2432,-576,3232,4)
    D.stairs(-576,2560,-288,2688,'x',-288,-160,176,B)
    # east: cistern and the nest
    D.room(416,1600,640,1728,-160,160,W); D.stairs(640,1600,1024,1728,'x',-160,-320,176,W); D.room(1024,1056,2272,2336,-384,512,W)
    for a in((1024,1056,1184,2336),(2112,1056,2272,2336),(1184,1056,2112,1216),(1184,2176,2112,2336),(1408,1504,1888,1888),(1600,1216,1696,1504),(1600,1888,1696,2176)): D.floor(*a,-320)
    for k in range(3): D.floor(1184+k*32,1280,1216+k*32,1408,-336-16*k); D.floor(2080-k*32,1984,2112-k*32,2112,-336-16*k)
    D.room(2272,1632,2336,1760,-320,128,W); D.room(2336,1504,2624,1856,-320,176,N)
    D.room(1536,2336,1696,2496,-320,176,N); D.room(1216,2496,2048,3008,-320,256,N); D.octo(1216,2496,2048,3008,3); D.stairs(288,2560,1216,2688,'-x',-320,-160,176,N)
    # north: the gate, the long stair, the sanctum
    D.room(-96,2848,96,2976,-160,192,A); D.stairs(-128,2976,128,3552,'y',-160,-416,240,A); D.room(-320,3552,320,3872,-416,288,T); D.room(-96,3872,96,3936,-416,208,T)
    D.room(-864,3936,864,5472,-416,608,T,'sanctum'); D.octo(-864,3936,864,5472,7)
    for s in(-1,1): D.floor(min(s*704,s*832),4320,max(s*704,s*832),5088,-464)
    D.room(-64,5472,64,5536,-416,144,T); D.room(-288,5536,288,5888,-416,224,T)
    D.shell(); m.group('func_detail')
    # -- water
    for s in(-1,1): x=s*352; D.water(min(x-s*32,x+s*32),1184,max(x-s*32,x+s*32),1568,-208,-172); D.water(min(x-s*32,x+s*32),1760,max(x-s*32,x+s*32),2176,-208,-172); D.water(min(s*704,s*832),4320,max(s*704,s*832),5088,-464,-428)
    D.water(1184,1216,2112,2176,-384,-346)
    # -- vestibule: daylight at the back, a warning in the middle
    m.light((0,-40,100),260,'0.75 0.85 1',1.2); m.dlight((0,-50,90),260,'0.6 0.7 0.85'); doorframe(D,0,0,0,128,144,'y','tr_graystone'); doorframe(D,0,288,0,128,176,'y','tr_graystone')
    for s in(-1,1): monk(m,s*118,232,0,-90,130); D.candles(s*118,180,0,4,20,120)
    D.torch(-160,96,84,0); banner(m,160,96,150,180); rockslide(m,130,40,0,34,8,'tr_cliff'); bones(m,-110,60,0,2)
    for y in(400,528): D.rib(-64,64,y,D.at(0,y)[0]-16,176+16,14,22)
    # -- narthex
    for s in(-1,1):
        for y in(768,960): column(m,s*184,y,-160,256,20,'tr_graystone','tr_flag')
        wallcoffins(D,s*320,704,1024,-160,-s,2); D.candles(s*250,864,-160,6,24,150)
    D.torch(-110,1056,-60,-90); D.torch(110,1056,-60,-90,dl=False); coffin(m,0,864,-160,0); doorframe(D,0,1056,-160,192,176,'y','tr_graystone')
    # -- nave: two rows of columns with arches between them, channels of black water, broken pews
    ys=[1232,1424,1616,1808,2000,2192]
    for s in(-1,1):
        for i,y in enumerate(ys[:-1]):
            br=.55 if (s,i) in((1,2),) else 0; column(m,s*232,y,-160,300,24,'tr_graystone','tr_flag',br)
            if br: rockslide(m,s*180,y+40,-160,60,12,'tr_graystone')
        for a,b in zip(ys[:-1],ys[1:-1]):
            with m.push(s*232,0,0,90): m.arch(a+26,b-26,-14,14,140-70,64,18,'tr_graystone',8,.7,top=256) if (s,ys.index(a)) not in((1,1),(1,2)) else None
        for y in(1328,1904): D.torch(s*416,y,-60,180 if s>0 else 0,dl=(s>0)==(y<1500))
        for y in(1664-250,1664+170): banner(m,s*415,y+60,70,180 if s>0 else 0,64,150)
        for k,y in enumerate(range(1330,2100,110)):
            if abs(y-1664)>70: pew(m,s*122,y,-160,-90 if 0 else 90,130,r.random()<.35)
        for y in(1185,1569,1759,2177):
            pass
    D.candles(0,2190,-160,9,60,190,220); m.bev(-70,2100,-160,70,2140,-118,'tr_graystone',3,.6); D.candles(0,2120,-118,7,50,170,ry=9); web(m,-414,1122,254,0,150); web(m,414,2238,254,math.pi,170); web(m,-414,2238,254,-math.pi/2,140)
    for y in(1330,1664,2000): m.light((0,y,150),250,GHOST,1.2)
    for s in(-1,1):
        for y in(1232,2100): D.candles(s*300,y,-160,5,26,190)
    # -- crossing: a round shaft of pale light on the flooded font
    m.tube(0,2592,-160,-122,92,74,12,'tr_graystone',.6); m.group('worldspawn'); m.prism(m.ngon(0,2592,76,12,math.pi/12),-160,-134,'*water7_3'); m.group('func_detail'); m.light((0,2592,150),330,PALE,1.2); m.dlight((0,2592,40),330,'0.5 0.75 0.7')
    for s in(-1,1): monk(m,s*150,2790,-160,-90-s*20,150)
    D.torch(-150,2336,-60,90,dl=False); doorframe(D,0,2848,-160,192,192,'y','tr_tracery',44); doorframe(D,-288,2624,-160,128,176,'x','tr_graystone'); doorframe(D,288,2624,-160,128,176,'x','px_rock05')
    # -- the sealed gate
    m.group('func_gate',0,targetname='crypt_gate',_dirt='-1',_minlight='16'); m.box(-96,2896,-160,96,2924,32,{'side':('tr_irondoor','fit')} if 0 else 'tr_graystone',.8); m.box(-58,2892,-150,58,2928,24,{'side':('tr_banskull','fit')}); m.group('func_detail')
    D.torch(-128,2848,-50,-90,260,GHOST,220); D.torch(128,2848,-50,-90,260,GHOST,220,dl=False)
    # -- ossuary
    doorframe(D,-416,1664,-160,128,160,'x','tr_graystone'); wallcoffins(D,-1408,1760,2048,-160,1,3); wallcoffins(D,-1408,1280,1600,-160,1,3); wallcoffins(D,-640,1280,1568,-160,-1,3); wallcoffins(D,-640,1760,2048,-160,-1,3)
    for x in(-1200,-848):
        for y in(1456,1872): column(m,x,y,-160,288,26,'dlv_stonebrk6a','tr_flag')
    for i,(x,y) in enumerate(((-1024,1400),(-1024,1560),(-1024,1760),(-1130,1664),(-918,1664))): coffin(m,x,y,-160,90 if i>2 else 0,open_=i in(1,4))
    m.cyl(-1024,1664,-160,-96,40,10,9,'tr_cliff',.4) if 0 else None
    for x,y in((-1330,1664),(-760,1340),(-1290,1990),(-720,1990)): bones(m,x,y,-160,4,46)
    D.torch(-1024,1280,-50,90); D.torch(-1200,2048,-50,-90,dl=False); D.torch(-800,2048,-50,-90); [m.light((x,1664,40),240,GHOST,1.2) for x in(-1200,-850)]; web(m,-1406,1282,126,0,170); web(m,-642,2046,126,math.pi,150)
    # reliquary nook
    D.chest(-1720,1680,0,'chest_crypt',150,320); D.candles(-1640,1580,-160,6,30,150,200); bones(m,-1560,1780,-160,3); banner(m,-1791,1680,10,0); coffin(m,-1620,1770,-160,90)
    # -- chapel of the sister
    doorframe(D,-1024,2432,-288,128,176,'y','tr_graystone'); doorframe(D,-576,2624,-288,128,176,'x','tr_graystone',over=(-14,0,240,lambda n:'tr_graystone' if n[1]>.7 else 'dlv_stonebrk6a'))
    for x in(-1312,-1056-0,-800):
        for y in(2720,2990) if x!=-1056 else(): column(m,x,y,-288,400,24,'tr_graystone','tr_marble')
    for q,z in((150,12),(120,24)): m.box(-1056-q,3130-q*.55,-288,-1056+q,3232,-288+z,'tr_flag',.8)
    m.bev(-1126,3130,-264,-986,3176,-222,'tr_marble',3,.6); D.candles(-1056,3153,-222,8,58,200,300,ry=11); banner(m,-1056,3231,0,-90,110,170)
    for s in(-1,1): monk(m,-1056+s*190,3170,-288,-90,190,'tr_cliff'); D.candles(-1056+s*300,3080,-288,6,30,150)
    for k,y in enumerate(range(2620,2990,92)):
        for s in(-1,1): pew(m,-1056+s*118,y,-288,90,130,r.random()<.4)
    D.torch(-1536,2830,-190,0); D.torch(-576,2930,-190,180); [m.light((x,y,10),260,GHOST,1.1) for x in(-1300,-810) for y in(2640,3000)]
    # -- cistern
    doorframe(D,416,1664,-160,128,160,'x','tr_graystone')
    for x in(1104,2192):
        for y in(1136,1440,1952,2256): column(m,x+(26 if x<1500 else -26)*0,y,-320,448,30,'tr_mossbrk','tr_flag') if not(x<1500 and y in(1440,)) else None
    for x,y in((1408,1504),(1888,1504),(1408,1888),(1888,1888)): column(m,x+(34 if x<1600 else -34),y+(34 if y<1700 else -34),-320,448,26,'tr_mossbrk','tr_flag',.4 if (x,y)==(1888,1504) else 0)
    D.torch(1024,1400,-210,0); D.torch(2272,2000,-210,180); D.torch(1500,2336,-210,-90,dl=False); [m.light((x,y,-60),330,GHOST,1.) for x,y in((1300,1300),(2000,1300),(1300,2080),(2000,2080),(1648,1696))]; m.dlight((1648,1696,-240),330,'0.2 0.5 0.44')
    for x,y in((1300,1330),(2010,1330),(1300,2050),(1990,1700)): m.light((x,y,-300),130,'0.2 0.7 0.6',1.3)
    for x,y in((1290,1500),(2000,1420),(1500,2060),(2020,2060)): m.rock((x,y,-380),r.uniform(26,48),'px_rock05',.5,15)
    for a,w,x,y in((0,230,1026,1058),(math.pi,220,2270,2334),(math.pi/2,240,2270,1058)): web(m,x,y,126,a,w)
    D.chest(2560,1680,180,'chest_crypt',180,380); bones(m,2440,1600,-320,3); D.candles(2480,1800,-320,5,24,150,200); doorframe(D,2272,1696,-320,128,128,'x','tr_graystone')
    # -- nest
    for i in range(46):
        a=r.random()*6.28; x,y=1632+math.cos(a)*r.uniform(300,400),2752+math.sin(a)*r.uniform(190,250)
        if D.isopen(x,y) and not(1530<x<1700 and y<2600) and not(x<1320 and 2540<y<2710): m.rock((x,y,-316),r.uniform(18,46),'px_rock05',.5,15,(1,1,r.uniform(.6,1.3)))
    for x,y in((1420,2640),(1840,2880),(1700,2930),(1500,2900),(1900,2650)):       # cocoons
        m.loft([((x,y,-322),[13]*8),((x,y,-296),[21]*8),((x,y,-262),[17]*8),((x,y,-238),[6]*8)],'tr_plaster',.3); m.beam((x,y,-240),(x+6,y,-66),1.6,1.6,'tr_plaster',.3)
    for k in range(9): a=k*.7; x,y=1632+math.cos(a)*r.uniform(200,330),2752+math.sin(a)*r.uniform(120,200); L=r.uniform(40,90); m.cyl(x,y,-64-L,-60,1.5,L*.15+3,7,'px_rock05',.5)
    for a,w,x,y in((0,200,1320,2500),(math.pi,190,1960,3004),(math.pi/2,180,2044,2600),(0,180,1218,2900)): web(m,x,y,-66,a,w)
    [m.light((x,y,-170),250,'0.45 0.9 0.5',1.1) for x,y in((1440,2700),(1830,2800),(1632,2900))]; m.dlight((1632,2752,-240),260,'0.22 0.5 0.2'); D.chest(1960,2760,180,'chest_crypt',150,300)
    for x in(420,700,960): D.torch(x,2560,D.at(x,2600)[0]+96,90,dl=x==700)
    # -- long stair and antechamber
    for y in(3104,3296,3488): D.rib(-128,128,y,D.at(0,y)[0]-16,256,16,26)
    D.torch(-128,3200,D.at(0,3200)[0]+100,0,240,GHOST,220); D.torch(128,3392,D.at(0,3392)[0]+100,180,240,GHOST,220)
    for s in(-1,1): monk(m,s*250,3640,-416,90-s*90,200); monk(m,s*250,3790,-416,90-s*90,200); D.candles(s*250,3715,-416,6,24,240,0)
    doorframe(D,0,3872,-416,192,208,'y','tr_graystone',44); m.light((0,3712,-190),240,GHOST,1.2); m.dlight((0,3712,-300),280,'0.5 0.4 0.24')
    # -- sanctum
    for i in range(10):
        a=math.pi*2*i/10; x,y=math.cos(a)*560,4704+math.sin(a)*600; column(m,x,y,-416,560,34,'tr_graystone','tr_marble',.35 if i==7 else 0)
        if i==7: rockslide(m,x-60,y+40,-416,90,14,'tr_graystone')
    for s in(-1,1):
        for y in(4420,4704,4988): brazier(D,s*(640 if y!=4704 else 420),y,-416,240,190,GHOST) if y!=4704 else brazier(D,s*400,y,-416,300,220,FIRE)
        for y in(4250,5150): monk(m,s*(800 if 4300<y<5100 else 780),y,-416,0 if s<0 else 180,260)
        coffin(m,s*330,4500,-416,0,big=1.15); coffin(m,s*330,4900,-416,0,big=1.15,open_=s>0)
    for q,z in((260,14),(210,28),(160,42)): m.box(-q,5472-q*.9,-416,q,5376 if 0 else 5440,-416+z,'tr_flag',.8)
    m.bev(-90,5330,-374,90,5386,-326,'tr_marble',4,.6)
    for k in range(2): m.box(-64,5471,-416,64,5493+k*21,-388-14*k,'tr_flag',.8); D.candles(0,5358,-326,11,76,260,340,ry=17); m.cyl(0,4704,-416,-414,240,240,16,('tr_scarab','fit') if 0 else 'tr_marble',.8)
    for s in(-1,1): banner(m,s*200,5471,40,-90,120,260); D.candles(s*180,5250,-416,7,40,180)
    [m.light((s*300,y,-40),330,GHOST,1.) for s in(-1,1) for y in(4300,4704,5120)]; m.light((0,4704,60),300,GHOST,1.1); m.light((0,5200,-60),200,PALE,1.3); m.dlight((0,4900,-240),420,'0.22 0.46 0.4'); web(m,-620,3938,190,0,260); web(m,620,5470,190,math.pi,240)
    # -- reliquary
    D.chest(-200,5790,-40,'chest_crypt_boss',500,900,3600); D.chest(200,5790,220,'chest_crypt',250,450); D.candles(-120,5850,-416,6,26,170,240); coffin(m,-210,5630,-416); wallcoffins(D,288,5560,5700,-416,-1,2)
    teleport(D,0,5720,-416,(0,150,30),90)
    # ------------ who lives here
    M_=D.monster
    M_('cz',-120,760,20); M_('cz',130,930,20); M_('cs',0,1010,21,-90)
    for x,y in((-120,1300),(110,1500),(-100,1720),(120,1890),(0,2050)): M_('cz',0,y,21)
    M_('cs',-300,1664,22,0); M_('cs',300,1664,22,180); M_('cs',0,2180,22,-90)
    M_('cs',-120,2520,22); M_('cs',130,2700,23); M_('cz',0,2760,22)
    for x,y in((-1100,1500),(-900,1560),(-1100,1840),(-940,1900),(-1290,1664),(-760,1664)): M_('cs' if y%200<110 else 'cz',x,y,22)
    M_('cz',-1600,1660,22,0)
    M_('sister',-1056,2990,25,-90); M_('cs',-1260,2850,23); M_('cs',-850,2850,23); M_('cs',-1056,2580,23,-90); M_('cz',-690,2790,23)
    for x,y in((1120,1300),(1110,2100),(2190,1300),(2190,1850),(1400,1130),(1900,2260),(1650,1330)): M_('cp',x,y,22 if y<1500 else 23)
    M_('brood',1648,1696,25,180); M_('cp',1480,1600,22); M_('cp',1770,1790,22)
    for x,y in((1420,2760),(1700,2700),(1860,2780),(1560,2860)): M_('cp',x,y,23)
    M_('cz',500,2620,22); M_('cz',860,2620,22)
    for y in(3150,3380): M_('cs',0,y,24,-90)
    M_('cs',-150,3700,25,-90); M_('cs',150,3700,25,-90)
    M_('abbot',0,5080,28,-90); 
    for s in(-1,1): M_('cs',s*250,4300,25,-90); M_('czs',s*230,4600,25); M_('czs',s*180,4990,25); M_('czs',s*420,4760,25)
    m.ent('info_player_start',(0,60,30),angle=90); exits(D,(-64,-96,0,64,-56,144),0,'The Drowned Crypt','The Drowned Crypt: levels 20 to 28. Bring friends.',2)
    return D

def tomb():
    D=Dungeon('tomb','Tomb of the Sun King',(190,215),(0,0),23,18,'92 74 52'); D.o=np.array([-2560,-320]); m=D.m; r=m.r; m.group('func_detail')
    A=D.theme('tr_flags','tr_sandblk','tr_mesa'); G=D.theme('tr_flags','tr_glyphs','tr_sandblk','tr_sandblk'); R=D.theme('desert_rock','tr_mesa','tr_mesa'); S=D.theme('tr_sanddrift','tr_sandblk','tr_mesa','tr_sandblk'); K=D.theme('tr_mosaic','tr_glyphs','tr_sandblk','tr_sandblk')
    D.room(-80-16,-96,96,0,0,160,A); D.room(-192,0,192,320,0,256,S); D.stairs(-96,320,96,1088,'y',0,-320,224,G); D.room(-608,1088,608,1760,-320,384,S); D.room(-128,1760,128,1856,-320,256,G)
    D.room(-736,1856,736,3264,-320,704,G,'hall')
    # west: burial chambers, the embalmer
    D.room(-992,2432,-736,2560,-320,192,A); D.room(-1568,2176,-992,2816,-320,256,A); D.room(-1344,2816,-1216,2912,-320,160,A); D.room(-1696,2912,-992,3424,-320,256,A); D.room(-1664,2432,-1568,2560,-320,160,A); D.room(-2208,2176,-1664,2816,-320,256,S); D.room(-2016,2816,-1888,2912,-320,160,A); D.room(-2432,2912,-1792,3776,-320,352,G); D.room(-1792,3104,-1696,3232,-320,160,A)
    D.room(-1408,3424,-1280,3520,-320,144,R); D.room(-1536,3520,-1152,3776,-320,176,R)
    # east: the broken bridge, the looters
    D.room(736,2432,992,2560,-320,192,R); D.room(992,1888,2304,3136,-320,512,R)
    D.floor(1248,1888,2048,3136,-640)
    for k in range(20): D.floor(1248+k*32,1920,1280+k*32,2048,-336-16*k)
    D.room(2304,2432,2432,2560,-320,176,R); D.room(2432,2144,3072,2912,-320,320,S); D.octo(2432,2144,3072,2912,3)
    D.room(1904-16,1728,2016,1888,-640,144,R); D.room(1760,1440,2144,1728,-640,192,R)
    # north
    D.room(-128,3264,128,3392,-320,256,G); D.stairs(-160,3392,160,4160,'y',-320,-640,288,G); D.room(-960,4160,960,5920,-640,736,K,'throne'); D.octo(-960,4160,960,5920,6)
    D.room(-96,5920,96,5984,-640,176,G); D.room(-352,5984,352,6368,-640,272,K)
    D.shell(); m.group('func_detail'); Z=-320
    # -- vestibule
    m.light((0,-50,110),420,'1 0.92 0.76',1.); m.dlight((0,-50,100),380,'0.95 0.82 0.6'); m.light((0,120,170),200,'1 0.9 0.72',1.3); doorframe(D,0,0,0,192,160,'y','tr_sandblk'); doorframe(D,0,320,0,192,224,'y','tr_gold' if 0 else 'tr_sandblk')
    for s in(-1,1): guardstatue(m,s*140,250,0,-90,190)
    drift=lambda x,y,z,q,h=.34:m.rock((x,y,z),q,'tr_sanddrift',.7,18,(1,r.uniform(.7,1),h),.12)
    for x,y,q in((-150,60,70),(120,80,80),(-60,30,50),(20,200,40)): drift(x,y,-4,q,.3)
    for y in(512,768,1024): f=D.at(0,y)[0]; D.torch(-96,y-96,f+116,0,260,dl=y!=768); D.torch(96,y-32,f+100,180,260,dl=False)
    # -- broken hall: the raiders' camp
    for i,(x,y) in enumerate(((-352,1260),(352,1260),(-352,1580),(352,1580))): column(m,x,y,Z,384,40,'tr_sandblk','tr_flags',(0,.5,0,.7)[i],10)
    rockslide(m,300,1330,Z,120,18,'tr_mesa'); rockslide(m,430,1600,Z,90,14,'tr_mesa')
    for x,y,q in((-520,1160,110),(540,1130,120),(-540,1690,100),(500,1700,130),(0,1130,70)): drift(x,y,Z-6,q)
    m.cyl(-60,1420,Z,Z+5,34,30,9,'tr_coals',.4); m.light((-60,1420,Z+50),420,FIRE,1.1); m.dlight((-60,1420,Z+56),420,FIRE)
    for i in range(3): a=2.1*i+.4; m.beam((-60+math.cos(a)*24,1420+math.sin(a)*24,Z+4),(-60,1420,Z+15),8,8,'tr_logs',.4,ends='tr_logend',round_=6)
    for x,y,a in((-250,1470,20),(120,1540,-30)):                                      # canvas shelters
        with m.push(x,y,Z,a):
            for s in(-1,1): m.hull([(s*62,-70,0),(s*62,70,0),(0,-70,86),(0,70,86),(s*58,-70,0),(s*58,70,0),(0,-70,82),(0,70,82)],'tr_clothc',.6); m.beam((0,s*70,0),(0,s*70,94),5,5,'tr_boards',.4)
            m.box(-34,-52,0,34,40,3,'tr_clothr',.5)
    for x,y,a in((-180,1290,10),(-150,1330,50),(260,1500,0),(300,1480,30),(-420,1420,15)): m.ent('misc_model',(x,y,Z),yaw=a,model='models/prop_crate.glb')
    for x,y in((-215,1330),(230,1440),(-450,1470)): m.ent('misc_barrel',(x,y,Z+4),angle=int(r.integers(0,360)))
    for s in(-1,1): m.light((s*330,1420,Z+270),300,'1 0.72 0.46',1.1)
    D.torch(-608,1500,Z+110,0,dl=False); D.torch(608,1400,Z+110,180); doorframe(D,0,1760,Z,256,256,'y','tr_sandblk',40); doorframe(D,0,1088,Z,192,224,'y','tr_sandblk')
    # -- hall of pillars: colossal columns, a hole in the roof with a beam of daylight on a dune
    for s in(-1,1):
        for y in(2060,2330,2662,2932): 
            m.bev(s*400-86,y-86,Z,s*400+86,y+86,Z+36,'tr_sandblk',4,.8); m.cyl(s*400,y,Z+36,Z+520,64,56,16,'tr_glyphs',.9); m.cyl(s*400,y,Z+520,Z+552,58,72,16,'tr_gold',.8); m.cyl(s*400,y,Z+552,Z+640,60,104,16,'tr_sandblk',.8); m.box(s*400-90,y-90,Z+640,s*400+90,y+90,Z+704,'tr_sandblk',.8)
        for y in(2196,2796): guardstatue(m,s*650,y,Z,0 if s<0 else 180,430)
        for y in(2060,2932): D.torch(s*(400-66),y,Z+130,180 if s>0 else 0,300,dl=(s>0)==(y>2500))
        for x in(400,): m.beam((s*x,1856,Z+672),(s*x,3264,Z+672),60,50,'tr_sandblk',.8)
        D.m.light((s*620,2496,Z+160),170,FIRE,1.5)
    m.light((0,2496,Z+610),720,'1 0.93 0.78',.9); m.light((0,2496,Z+90),260,'1 0.9 0.7',1.2); m.dlight((0,2496,Z+260),560,'0.8 0.68 0.46'); m.cyl(0,2496,Z+700,Z+703,86,86,16,'tr_window',.8)
    for x,y,q in((0,2496,230),(120,2580,150),(-150,2420,130),(650,1930,130),(-660,3190,130),(660,3180,110)): drift(x,y,Z-10,q,.26)
    m.box(-128,1870,Z,128,1874,Z+1,'tr_sandblk') if 0 else None; m.group('func_detail'); m.box(-120,3010,Z-1,120,3250,Z+.6,{'top':('tr_scarab','fit'),'side':'tr_flags'})
    doorframe(D,-736,2496,Z,128,192,'x','tr_sandblk'); doorframe(D,736,2496,Z,128,192,'x','tr_mesa')
    # -- the sealed gate
    doorframe(D,0,3264,Z,256,256,'y','tr_gold',36); m.group('func_gate',0,targetname='tomb_gate',_dirt='-1',_minlight='18'); m.box(-128,3316,Z,128,3348,Z+256,'tr_sandblk',.8); m.box(-108,3311,Z+20,108,3353,Z+236,{'side':('tr_scarab','fit')}); m.group('func_detail')
    for s in(-1,1): brazier(D,s*190,3190,Z,300,320)
    # -- burial chambers
    def chamber(x0,y0,x1,y1,sarc,shelves=()):
        for x,y,a,o in sarc: coffin(m,x,y,Z,a,'tr_sandblk','tr_adobew',o,1.2)
        for x,a,b,s in shelves: wallcoffins(D,x,a,b,Z,s,3,128,'tr_sandblk')
        for x,y in((x0+40,y0+40),(x1-44,y1-44)): 
            for k in range(3): q=x+r.uniform(-24,24); w=y+r.uniform(-24,24); h=r.uniform(26,44); m.loft([((q,w,Z),[5]*8),((q,w,Z+h*.55),[11]*8),((q,w,Z+h*.85),[5]*8),((q,w,Z+h),[7]*8)],('tr_terra' if 0 else 'tr_adobe'),.3)
    chamber(-1568,2176,-992,2816,((-1280,2360,0,False),(-1280,2620,0,True),(-1100,2300,90,False)),((-1568,2176,2400,1),(-1568,2590,2816,1)))
    chamber(-1696,2912,-992,3424,((-1500,3080,90,False),(-1180,3080,90,True),(-1500,3290,90,True),(-1180,3290,90,False)),((-992,2944,3392,-1),))
    chamber(-2208,2176,-1664,2816,((-1940,2400,0,False),(-1940,2620,0,False)),((-2208,2208,2784,1),))
    D.torch(-1280,2176,Z+110,90); D.torch(-992,2700,Z+110,180,dl=False); D.torch(-1340,3424,Z+110,-90) if 0 else D.torch(-1560,3424,Z+110,-90); D.torch(-1850,2176,Z+110,90); D.candles(-1760,2700,Z,5,24,140)
    for x,y in((-1420,2500),(-1100,2740),(-1350,3180),(-1800,2300),(-2100,2740)): bones(m,x,y,Z,3,40)
    for a in((-1566,2178,0),(-994,3422,math.pi),(-1666,2814,math.pi)): web(m,a[0],a[1],Z+254,a[2],150)
    for x,y,q in((-2160,2220,80),(-1700,2780,70),(-1540,2780,60)): drift(x,y,Z-6,q)
    for x,y in((-1280,2380),(-1280,2640),(-1340,3170),(-1540,3170),(-1940,2380),(-1940,2640)): m.light((x,y,Z+200),250,'1 0.7 0.42',1.1)
    # hidden cell behind the third chamber
    D.chest(-1340,3720,-90,'chest_tomb',300,600); D.candles(-1460,3600,Z,5,26,150,200); bones(m,-1240,3620,Z,2); rockslide(m,-1200,3730,Z,40,8,'tr_mesa')
    # -- the embalmer's workshop
    for x,y in((-2260,3120),(-1960,3120),(-2260,3560),(-1960,3560)): column(m,x,y,Z,352,30,'tr_sandblk','tr_gold',0,10)
    for x,y in((-2110,3240),(-2110,3440)): m.bev(x-62,y-30,Z,x+62,y+30,Z+34,'tr_marble',3,.5); m.ent('misc_model',(x,y,Z+34),yaw=90,model='models/bones_small.glb',scale=.8)
    m.box(-2432,3300,Z+60,-2400,3560,Z+66,'dlv_wood2a',.4); m.box(-2432,3300,Z+104,-2400,3560,Z+110,'dlv_wood2a',.4)
    for y in range(3316,3550,34):
        for z in(66,110): h=r.uniform(18,30); m.loft([((-2416,y,Z+z),[6]*8),((-2416,y,Z+z+h*.6),[9]*8),((-2416,y,Z+z+h),[5]*8)],'tr_marble' if r.random()<.5 else 'tr_adobe',.3)
    for x in(-2280,-1940): m.cyl(x,3700,Z,Z+40,34,38,10,'tr_iron',.5); m.cyl(x,3700,Z+38,Z+39.5,32,32,10,'tr_crystal',.4); m.light((x,3690,Z+80),170,'0.4 0.95 0.5',1.3)
    for y in(3080,3340,3600): m.light((-2110,y,Z+270),290,'0.75 0.85 0.5',1.1)
    m.dlight((-2110,3640,Z+110),300,'0.25 0.6 0.3'); D.torch(-2432,3180,Z+116,0); D.torch(-1792,3500,Z+116,180); D.candles(-2110,3340,Z,7,30,170)
    # -- the chasm
    m.box(1240,2448,Z-26,2056,2576,Z,'tr_flags',.8); m.group('func_detail')
    for x in(1440,1648,1856): m.box(x-34,2456,-640,x+34,2568,Z-26,'tr_sandblk',.8)
    for x in range(1250,2050,66):
        for y in(2448,2570):
            if r.random()<.62: m.box(x,y,Z,x+r.uniform(30,60),y+6,Z+r.uniform(12,30),'tr_sandblk',.6)
    for i in range(70):
        e=r.random(); x,y=(r.uniform(1010,2290),r.choice([1900,3122])) if e<.5 else (r.choice([1004,2292]),r.uniform(1900,3120))
        if (abs(y-2496)<120 and (x<1100 or x>2200)): continue
        f,c=D.at(min(max(x,1000),2290),min(max(y,1896),3128)); 
        if y<2060 and 1230<x<1900: continue
        if y<2060 and 1860<x<2070: x+=220                                # the way to the spider's chest stays clear
        m.rock((x,y,f),r.uniform(30,70),'tr_mesa',.7,15,(1,1,r.uniform(.8,1.8)))
    for k in range(16): x,y=r.uniform(1100,2200),r.uniform(1960,3080); L=r.uniform(50,130); m.cyl(x,y,192-L,196,2,L*.16+4,7,'tr_mesa',.7)
    [m.light((x,y,60),420,'1 0.72 0.46',.9) for x,y in((1200,2200),(1200,2800),(1648,2496),(2100,2200),(2100,2800))]; [m.light((x,y,-540),330,'0.34 0.54 0.95',1.) for x,y in((1500,2780),(1850,2850),(1500,2250),(1850,2250))]; m.light((1950,1600,-520),220,FIRE,1.2); m.dlight((1648,2760,-560),360,'0.16 0.26 0.5'); D.torch(1000,2380,Z+100,0); D.torch(2296,2620,Z+100,180)
    for x,y in((1500,2700),(1800,2900),(1400,2950),(1900,2300)): bones(m,x,y,-640,3,60)
    m.ent('misc_model',(1700,2300,-640),yaw=40,model='models/bones_giant.glb',scale=.7); D.chest(1950,1490,90,'chest_tomb',300,600); D.candles(1850,1500,-640,5,22,150,220); web(m,1762,1726,-450,-math.pi/2,120)
    for x,y in((1960,2900),(1340,2860),(1960,2160)): 
        for k in range(4): a=r.random()*6.28; L=r.uniform(26,60); q=np.array([math.cos(a)*.5,math.sin(a)*.5,1]); m.beam((x,y,-646),np.array([x,y,-640])+q*L,L*.2,L*.2,'tr_crystal',.4,round_=6,taper=.12)
    # -- the looters' treasury
    for x,y in((2600,2300),(2900,2300),(2600,2760),(2900,2760)): column(m,x,y,Z,320,34,'tr_sandblk','tr_gold',.6 if (x,y)==(2900,2300) else 0,10)
    for x,y,q in((2960,2520,60),(2990,2600,46),(2940,2660,38),(2760,2860,44)): m.rock((x,y,Z-4),q,'tr_gold',.5,18,(1,1,.4),.16)
    for x,y,a in((2560,2420,10),(2590,2460,40),(2700,2200,5),(2840,2850,80)): m.ent('misc_model',(x,y,Z),yaw=a,model='models/prop_crate.glb')
    brazier(D,2740,2380,Z); brazier(D,2740,2660,Z); D.chest(3000,2440,180,'chest_tomb',350,700); banner(m,3071,2528,Z+240,180,120,190,'tr_bansun'); guardstatue(m,3010,2290,Z,160,200); D.torch(2432,2680,Z+110,0,dl=False)
    # -- processional stair
    for i,y in enumerate((3520,3712,3904,4096)):
        f=D.at(0,y)[0]-16; D.rib(-160,160,y,f,304,18,30,'tr_sandblk')
        D.torch(-160 if i%2 else 160,y-96,f+130,0 if i%2 else 180,280,dl=i%2==1)
    # -- throne tomb
    f=-640
    for i in range(12):
        a=math.pi*2*(i+.5)/12; x,y=math.cos(a)*660,5040+math.sin(a)*640
        m.bev(x-60,y-60,f,x+60,y+60,f+30,'tr_sandblk',4,.8); m.cyl(x,y,f+30,f+560,44,38,14,'tr_glyphs',.8); m.cyl(x,y,f+560,f+590,40,54,14,'tr_gold',.8); m.box(x-60,y-60,f+590,x+60,y+60,f+736,'tr_sandblk',.8)
    for s in(-1,1):
        for y in(4640,5440): guardstatue(m,s*870,y,f,0 if s<0 else 180,460)
        for y in(4740,5040,5340): brazier(D,s*(470 if y!=5040 else 500),y,f,340,360) if y!=5040 else D.candles(s*520,y,f,9,50,200)
        banner(m,s*300,5919,f+470,-90,170,330,'tr_bansun'); coffin(m,s*300,4780,f,0,'tr_sandblk','tr_gold',False,1.3); coffin(m,s*300,5250,f,0,'tr_sandblk','tr_gold',s<0,1.3)
    for q,z in((390,14),(330,28),(270,42),(210,56)): m.box(-q,5919-q*1.05-20,f,q,5900,f+z,'tr_flags',.8)
    m.bev(-62,5700,f+56,62,5780,f+110,'tr_gold',4,.6); m.box(-66,5760,f+56,66,5790,f+250,'tr_gold',.6)
    for k in range(3): m.box(-96,5919,f,96,5941+k*21,f+42-14*k,'tr_flags',.8); m.cyl(0,5040,f,f+2,300,300,20,'tr_scarab',2.4); m.box(-300,4180,f-1,300,4460,f+.6,'tr_flags') if 0 else None
    with m.push(0,5896,f+400): 
        m.hull([(math.cos(t)*110,z,math.sin(t)*110) for t in np.linspace(0,6.283,17)[:-1] for z in(0,14)],'tr_gold',.8)
        for k in range(16): t=k*math.pi/8; a=np.array([math.cos(t),0,math.sin(t)]); m.beam(a*124+[0,8,0],a*(190 if k%2 else 230)+[0,8,0],20,10,'tr_gold',.6,taper=.2,up=(0,1,0))
    m.light((0,5700,f+400),420,'1 0.8 0.42',1.); m.light((0,5040,f+560),620,'1 0.85 0.6',.9); m.dlight((0,5600,f+240),460,'0.8 0.55 0.24'); m.dlight((0,4900,f+260),420,'0.5 0.4 0.28')
    for x,y,q in((-700,4300,130),(720,4330,120),(-760,5780,110),(740,5800,120)): drift(x,y,f-8,q)
    # -- treasure chamber
    D.chest(-250,6290,-60,'chest_tomb_boss',1200,2000,3600); D.chest(250,6290,240,'chest_tomb',500,900); D.chest(-280,6060,0,'chest_tomb',400,800)
    for x,y,q in((-120,6320,56),(110,6330,64),(300,6100,50),(310,6170,40)): m.rock((x,y,f-4),q,'tr_gold',.5,18,(1,1,.42),.16)
    D.torch(-352,6200,f+120,0); D.torch(352,6230,f+120,180); teleport(D,0,6180,f,(0,160,30),90,'1 0.8 0.4')
    # ------------ who lives here
    M_=D.monster
    for x,y,t in((-130,1360,'tr'),(30,1480,'tr'),(-20,1330,'tw'),(-330,1430,'tr'),(200,1620,'tr'),(0,1690,'tw')): M_(t,x,y,33)
    for x,y in((-200,2100),(200,2160),(-180,2900),(190,2860)): M_('ts',x,y,34,-90)
    M_('tm',0,3100,35,-90); M_('tm',-560,2496,34,0); M_('ts',560,2496,34,180); M_('ts',-240,2560,34); M_('ts',250,2440,34)
    for x,y in((-1150,2520),(-1400,2400),(-1130,2700),(-1350,3000),(-1080,3180),(-1600,3200),(-1780,2560),(-2060,2340),(-2060,2720)): M_('tz',x,y,34 if y<2850 else 35)
    M_('ts',-1340,3190,35); M_('ts',-1800,2700,35)
    M_('embalmer',-2110,3640,37,-90); M_('tz',-2330,3300,35); M_('tz',-1880,3300,35); M_('tz',-2110,3010,35,-90); M_('tz',-1330,3600,35,-90)
    M_('tr',1110,2300,34); M_('tr',1120,2720,34); M_('tw',1650,2512,35,180,z=-320); M_('tr',2170,2380,35); M_('tw',2180,2660,35)
    for x,y in((1500,2800),(1800,2700),(1650,3000),(1380,2700),(1850,2250),(1500,2250)): M_('tp',x,y,35)
    M_('tp',1950,1620,35)
    M_('zhara',2860,2528,37,180); M_('tr',2700,2300,35); M_('tr',2680,2740,35); M_('tw',2560,2560,35,180); M_('tr',2830,2690,35)
    for y in(3650,3980): M_('ts',-60,y,37,-90); M_('ts',60,y,37,-90)
    for s in(-1,1): M_('tm',s*240,4500,38,-90); M_('tss',s*170,4900,37); M_('tss',s*200,5340,37); M_('tss',s*430,5160,37); M_('tss',s*400,4900,37)
    M_('king',0,5480,41,-90)
    m.ent('info_player_start',(0,60,30),angle=90); exits(D,(-96,-96,0,96,-52,160),0,'Tomb of the Sun King','Tomb of the Sun King: levels 33 to 41. Bring friends.',3)
    return D

def compile_(D,fast=False):
    import os
    o='/home/claude/out/'+D.m.name; os.makedirs(o,exist_ok=True); p=f'{o}/{D.m.name}.map'; D.m.write(p); wad(D.m.tex|{'skip'},o+'/tremor_maps.wad'); b=p[:-4]+'.bsp'; os.chdir(o)
    t=run([BIN+'qbsp/qbsp','-nopercent','-leaktest','-bsp2','-wrbrushesonly','-maxnodesize','0','-wadpath',o,p,b],True); print(t[-700:])
    run([BIN+'vis/vis']+(['-fast'] if fast else [])+[b],True); run([BIN+'light/light','-nopercent','-threads','2','-wrnormals']+([] if fast else ['-extra4','-soft'])+['-dirt','-bspxlit',b],True)
    strip(b); packn(b); print(D.m.name,'brushes',D.m.nb,'monsters',len(D.mon),'size',os.path.getsize(b)//1024,'KB')
if __name__=='__main__':
    a=[q for q in sys.argv[1:] if q[0]!='-'] or ['crypt','tomb']
    for q in a: D={'crypt':crypt,'tomb':tomb}[q](); D.m.write(f'/home/claude/out/{q}.map') if '-map' in sys.argv else compile_(D,'-fast' in sys.argv)
