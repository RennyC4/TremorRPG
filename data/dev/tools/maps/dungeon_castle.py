"""Castle Dracula (maps/castle.bsp), levels 95 to 100, 2026-12-28.
python dungeon_castle.py [-fast] [-map] [-extra] [-only=greathall,keep]    writes /home/claude/dusk/build/castle.map and castle.bsp (OUT below)
Same workshop as dungeons.py / dungeon_forge.py. x east, y north; the west gate is at the origin. Things that move and secrets: server/sv_castle.qc.
  func_dusk_secret  slides by "move" when its lever is used, comes back after "wait"        func_dusk_lever  what one uses (a book, a candle)
  func_dusk_gear    turns for ever ("speed" degrees a second, "axis")                       func_dusk_swing  pendulum, cradle ("amp", "period", "dmg")
  dusk_note (noteid), dusk_storm (lightning outside), dusk_sound, dusk_eyes (portrait), func_dusk_sky (moon, eclipse, sunrise behind the throne)"""
from dungeons import *
from dungeon_forge import chain
import bl, dgrid, rewards
bl.ROWS.update({'tr_goth':16,'tr_gothblk':128/6,'tr_gothtrim':32,'tr_gothpanel':64,'tr_slateblk':12.8,'tr_gothbooks':32}); bl.PHASE['tr_slateblk']=4.9; bl.ROOFS=(*bl.ROOFS,'tr_slateblk'); bl.PLANK['tr_deadplank']=16
bl.ALIAS.update({'tr_winproj':'tr_gothwin_luma','tr_roseproj':'tr_gothrose_luma','tr_clkproj':'tr_clockback_luma'})
OUT_=os.environ.get('CASTLE_OUT','/home/claude/dusk/build')
G,GB,T,F,P,BR,I,W,OS,BM='tr_goth','tr_gothblk','tr_gothtrim','tr_gothfloor','tr_gothpanel','tr_brass','tr_iron','dlv_wood2a','tr_ossuary','tr_bloodmarble'
CAN='1 0.62 0.30'; MOON='0.42 0.50 1'; VIO='0.60 0.42 1'; BLOOD='1 0.20 0.14'; GREEN='0.36 0.95 0.45'; COLD='0.62 0.72 1'
# ------------------------------------------------------------ who lives here. The numbers go on rising from the Forge's, but slower than the level: gear above level 60 grows slower too
_mob=dgrid.mob
def mob(tpl,lv):
    e=58+(lv-58)*.62; k=_mob(tpl,e); k['level']=lv
    for a in('exp','exp_min','gold','gold_min'): k.pop(a)
    k.update(rewards.reward(k,'castle' if 'castle' in rewards.PLACE else 'crypt')); return k
dgrid.mob=mob
B_=dict(respawn_finished=5400,guards='castle_gate',ai_leash_dist=760,sight_range=1000)
dgrid.TPL.update({
 'ar':dict(base='skeleton',displayname='Living Armor',monster_id='dusk_armor',model='models/living_armor_m.glb',voice='livingarmor',loottable='dusk_armor',main_hand='Titan Sword',off_hand='Titan Shield',mul=(1.15,1,1.1,1),block_chance=.3,blockvalue=30,stagger_resist=.4,speed=24),
 'ah':dict(base='skeleton',displayname='Living Armor',monster_id='dusk_armor',model='models/living_armor_m.glb',voice='livingarmor',loottable='dusk_armor',main_hand='Titan Maul',off_hand='None',attack_type=3,attack_speed=2.2,attack_length=82,mul=(1.25,1.25,1.2,1.1),block_chance=0,blockvalue=0,stagger_resist=.55,speed=23),
 'vk':dict(base='human',displayname='Vampire Knight',monster_id='dusk_vampire',model='models/vamp_knight_m.glb',voice='vampire',loottable='dusk_vampire',main_hand='Titan Sword',attack_speed=1.5,mul=(1.2,1.05,1.2,1.1),speed=28,dodge_chance=.2,block_chance=.25,blockvalue=20,fire_vuln=1.5),
 'vc':dict(base='human',displayname='Vampire Courtier',monster_id='dusk_courtier',model='models/vamp_courtier_f.glb',voice='vampiress',loottable='dusk_courtier',gender='Female',main_hand='None',attack_type=0,attack_speed=1.2,attack_length=58,mul=(.85,.66,1.1,1.1),dodge_chance=.35,block_chance=0,blockvalue=0,speed=28,spell_name='thorn',spell_cooldown=8,spell_range=560,spell_cast_time=1.6,fire_vuln=1.5),
 'gg':dict(base='human',displayname='Gargoyle',monster_id='dusk_gargoyle',model='models/gargoyle_m.glb',voice='gargoyle',loottable='dusk_gargoyle',main_hand='None',attack_type=0,attack_speed=1.7,attack_length=70,mul=(1.35,1.05,1.2,.8),dodge_chance=0,block_chance=0,blockvalue=0,speed=25,stagger_resist=.6,sight_range=360),
 'gh':dict(base='zombie',displayname='Grave Ghoul',monster_id='dusk_ghoul',model='models/ghoul_m.glb',voice='ghoul',loottable='dusk_ghoul',mul=(.8,.95,1,1),speed=27,attack_speed=1.2,stagger_resist=.2,fire_vuln=1.5),
 'wr':dict(base='skeleton',displayname='Wailing Wraith',monster_id='dusk_wraith',model='models/wraith_m.glb',voice='wraith',loottable='dusk_wraith',main_hand='None',off_hand='None',attack_type=0,attack_speed=1.4,attack_length=66,mul=(.85,.92,1,1),block_chance=0,blockvalue=0,speed=26,spell_name='thorn',spell_cooldown=10,spell_range=520,spell_cast_time=1.8),
 'th':dict(base='zombie',displayname='Thrall',monster_id='dusk_thrall',model='models/vamp_thrall_m.glb',voice='thrall',loottable='dusk_thrall',mul=(.72,.85,.9,1),speed=26,attack_speed=1.3,stagger_resist=.1),
 'tf':dict(base='zombie',displayname='Thrall',monster_id='dusk_thrall',model='models/vamp_thrall_f.glb',voice='thrall',loottable='dusk_thrall',gender='Female',mul=(.68,.85,.9,1),speed=27,attack_speed=1.2,stagger_resist=.1),
 'bt':dict(base='spider',displayname='Blood Bat',monster_id='dusk_bat',model='models/bat_dusk.glb',voice='duskbat',loottable='dusk_bat',mul=(.6,.7,.9,.6),speed=31,dodge_chance=.3),
 'ilona':dict(base='human',displayname='Lexxi the Blood Drinker, Wife of Dracula',monster_id='boss_ilona',model='models/bride_ilona_f.glb',voice='bride1',loottable='boss_brides',gender='Female',main_hand='None',attack_type=0,attack_speed=1.1,attack_length=66,mul=(3.2,.95,2,3),speed=29,dodge_chance=.2,block_chance=0,blockvalue=0,stagger_resist=.5,spell_name='thorn',spell_cooldown=9,spell_range=700,spell_cast_time=1.5,fire_vuln=1.3,**B_),
 'mircalla':dict(base='human',displayname='Mircalla, Bride of Dracula',monster_id='boss_mircalla',model='models/bride_mircalla_f.glb',voice='bride2',loottable='boss_brides',gender='Female',main_hand='None',attack_type=0,attack_speed=.95,attack_length=66,mul=(2.7,.9,2,3),speed=31,dodge_chance=.4,block_chance=0,blockvalue=0,stagger_resist=.4,fire_vuln=1.3,**B_),
 'verena':dict(base='human',displayname='Verena, Bride of Dracula',monster_id='boss_verena',model='models/bride_verena_f.glb',voice='bride3',loottable='boss_brides',gender='Female',main_hand='None',attack_type=0,attack_speed=1.3,attack_length=66,mul=(3.4,1.05,2,3),speed=28,dodge_chance=.25,block_chance=0,blockvalue=0,stagger_resist=.6,spell_name='fireball',spell_cooldown=10,spell_range=700,spell_cast_time=1.7,fire_vuln=1,**B_),
 'archivist':dict(base='skeleton',displayname='The Archivist',monster_id='boss_archivist',model='models/archivist_m.glb',voice='archivist',loottable='boss_archivist',main_hand='None',off_hand='None',attack_type=0,attack_speed=1.6,attack_length=84,mul=(6.4,1.2,3.2,4),scale=1.2,speed=25,block_chance=0,blockvalue=0,stagger_resist=.7,spell_name='thorn',spell_cooldown=6,spell_range=800,spell_cast_time=1.4,summon='castle_pages',**B_),
 'flesh':dict(base='zombie',displayname='The Unfinished',monster_id='boss_flesh',model='models/unfinished_m.glb',voice='unfinished',loottable='boss_flesh',attack_type=3,main_hand='None',attack_speed=1.9,attack_length=104,mul=(5.6,1.45,3.4,4),scale=1.25,speed=26,stagger_resist=.85,summon='castle_spares',fire_vuln=1.6,**B_),
 'reaper':dict(base='skeleton',displayname='The Bell Reaper',monster_id='boss_reaper',model='models/bell_reaper_m.glb',voice='reaper',loottable='boss_reaper',main_hand='None',off_hand='None',attack_type=3,attack_speed=1.8,attack_length=116,mul=(6.8,1.35,3.4,4),scale=1.2,speed=27,block_chance=0,blockvalue=0,stagger_resist=.75,summon='castle_belfry',**B_),
 'wrs':dict(base='skeleton',displayname='Torn Page',monster_id='dusk_wraith',model='models/wraith_m.glb',voice='wraith',summoned='castle_pages',main_hand='None',off_hand='None',attack_type=0,mul=(.42,.7,.3,.2),block_chance=0,blockvalue=0,scale=.85),
 'ghs':dict(base='zombie',displayname='Spare Part',monster_id='dusk_ghoul',model='models/ghoul_m.glb',voice='ghoul',summoned='castle_spares',mul=(.42,.75,.3,.2),speed=27,attack_speed=1.2),
 'bts':dict(base='spider',displayname='Belfry Bat',monster_id='dusk_bat',model='models/bat_dusk.glb',voice='duskbat',summoned='castle_belfry',mul=(.45,.6,.3,.2),speed=31),
})
# ------------------------------------------------------------ gothic parts
def parch(m,x0,x1,y0,y1,zs,mat=T,th=14,n=4,k=1.,top=None,fill=G,sc=.7,skipfill=False):
    """pointed arch over x0..x1, springing at zs; the two sides are arcs of radius k * width. top: masonry above it. -> height of its point"""
    w=x1-x0; R=w*k; a1=math.acos((R-w/2)/R); a2=math.acos((R-w/2)/(R+th)); mid=(x0+x1)/2
    for s in(-1,1):
        pt=lambda r,t:(mid+s*(w/2-R+r*math.cos(t)),zs+r*math.sin(t))
        for i in range(n):
            a,b,c,d=pt(R,a1*i/n),pt(R,a1*(i+1)/n),pt(R+th,a2*i/n),pt(R+th,a2*(i+1)/n); t=a1*(i+.5)/n
            if mat==T:                                                     # one carved band runs on round the whole arch, another one on its underside
                ln=R*a1/128/.8; u0,u1=[(ln*q/n if s<0 else 2*ln-ln*q/n) for q in(i,i+1)]; bn=.25*int(pick(x0,zs)*4); m.hull([(x,y,z) for x,z in(a,b,c,d) for y in(y0,y1)],mat,sc,uv=[(u,bn+(0 if o else .25)+.25*e) for u,o in((u0,0),(u1,0),(u0,1),(u1,1)) for e in(0,1)])
            else: m.hull([(x,y,z) for x,z in(a,b,c,d) for y in(y0,y1)],mat,sc,axis=(-s*math.sin(t),0,math.cos(t)))
            if top and not skipfill: m.hull([(x,y,z) for x,z in(c,d,(c[0],top),(d[0],top)) for y in(y0,y1)],fill,1.)
    return zs+R*math.sin(a1)
def gcol(m,x,y,z,h,r,mat=G,trim=T,shafts=4,n=8,base=True):
    """bundle of shafts on a stepped foot, leaf capital"""
    if base: m.cyl(x,y,z,z+r*.5,r*1.55,r*1.55,n,mat,.8); m.cyl(x,y,z+r*.5,z+r*.9,r*1.45,r*1.12,n,mat,.7)
    m.cyl(x,y,z+(r*.9 if base else 0),z+h-r*1.3,r,r,n,mat,.8)
    for i in range(shafts): a=2*math.pi*(i+.5)/shafts; m.cyl(x+math.cos(a)*r*.98,y+math.sin(a)*r*.98,z+(r*.8 if base else 0),z+h-r*1.2,r*.27,r*.27,4,mat,.5,a0=a+math.pi/4)
    m.cyl(x,y,z+h-r*1.3,z+h-r*.45,r*1.0,r*1.62,n,trim,.6); m.cyl(x,y,z+h-r*.45,z+h,r*1.7,r*1.7,n,trim,.6)
def halfcol(m,x,y,z,h,a,r=22,mat=G,trim=T):
    """pier on a wall; the wall is behind it, it looks along a"""
    with m.push(x,y,z,a):
        m.box(-2,-r*1.2,0,r*1.1,r*1.2,r*.9,mat,.7); m.box(-2,-r*.8,r*.9,r*.7,r*.8,h-r,mat,.8); m.cyl(r*.7,0,r*.9,h-r,r*.42,r*.42,6,mat,.6); m.hull([(q,s*r*w_,z_) for q,w_,z_ in((-2,.8,h-r),(r*.75,.8,h-r),(-2,1.25,h),(r*1.3,1.25,h)) for s in(-1,1)],trim,.6)
def carpet(m,x0,y0,x1,y1,z,along='x',w=None):
    """runner along x or y"""
    w=(y1-y0) if along=='x' else (x1-x0); k=w/128; m.box(x0,y0,z-1,x1,y1,z+.7,{'top':('tr_carpetred',{'at':(x0,y0,z),'u':(0,1,0) if along=='x' else (1,0,0),'su':k,'sv':k}),'side':'tr_clothr'},.5)
def quad(m,x,y,z,w,h,a,tex,qx=0,qy=0,n=2,th=2.5,side=BR):
    """picture on a wall, middle of its foot at x,y,z, looks along a; part (qx,qy) of n x n in the texture"""
    with m.push(x,y,z,a): su,sv=w*n/128,h*n/128; m.box(0,-w/2,0,th,w/2,h,lambda q:(tex,{'at':(th,-w/2-qx*128/n*su,h+qy*128/n*sv),'u':(0,1,0),'su':su,'sv':sv}) if q[0]>.9 else side,.5)
def card(m,part,c,u,v,w,h,mat,u0=0.,du=1.,v0=.004,dv=.992,th=.4,solid=False):
    """flat piece with holes; part: name of the brush model it belongs to, one for each corner of the castle, so that it isn't drawn everywhere"""
    g=m.cur; c=np.asarray(c,float); u=unit(u); v=unit(v); n=np.cross(u,v); P_=[];W_=[]
    if part: m.group('func_detail_illusionary',0,_tr_part=part)
    for i in(-1,1):
        for j in(-1,1):
            for k in(-1,1): P_.append(c+u*w/2*i+v*h/2*j+n*th*k); W_.append((u0+du*(i+1)/2,v0+dv*(1-j)/2))
    m.hull(P_,lambda q:mat if abs(np.dot(q,n))>.9 else 'skip',uv=W_); m.cur=g
def rail(m,part,p,q,z,h=38,post=True,mat=T):
    """balustrade of wrought iron between two points"""
    p,q=np.array(p,float),np.array(q,float); L=np.linalg.norm(q-p); d=(q-p)/L; a=math.degrees(math.atan2(d[1],d[0]))
    with m.push(p[0],p[1],z,a):
        m.box(0,-5,0,L,5,5,G,.6); m.box(0,-4,h-5,L,4,h,W,.5); card(m,part,(L/2,0,h/2),(1,0,0),(0,0,1),L,h*1.0,'{tr_ironfence',0,max(1,round(L/46)),.24,.74)
        if post: [m.box(x-5,-6,0,x+5,6,h+6,G,.6) for x in(0,L)]
def winbeam(m,p,yaw,pitch,tex,v,col,fov=40,deep=0):
    y=(yaw+math.degrees(math.atan2(m.R[1,0],m.R[0,0])))%360; m.ent('light',p,light=v,_color=col,wait=.35,mangle=f'{y:.1f} {pitch} 0',angle=min(170,fov*1.5),_project_texture=tex,_project_fov=fov,_dirt=-1,_bouncescale=.5)
def win(D,x,y,z,w,h,a,lit=230,col=MOON,beam=None,frame=True,tex='tr_gothwin',depth=9):
    """stained glass on a wall, foot at z, looks along a. beam=(strength,pitch): it throws its picture on the floor"""
    m=D.m
    with m.push(x,y,z,a):
        m.box(0,-w/2,0,3,w/2,h,{'side':(tex,'fit')} if tex!='tr_gothrose' else {'side':(tex,'fit')},.6)
        if frame:
            m.hull([(q,s*(w/2+14),z_) for s in(-1,1) for q,z_ in((-2,-16),(depth*1.3,-10),(depth*1.8,0),(-2,0))],T,.6); [m.box(-2,min(s*w/2,s*(w/2+9)),0,depth,max(s*w/2,s*(w/2+9)),h*.62,T,.6) for s in(-1,1)]
            with m.push(0,0,0,90): parch(m,-w/2,w/2,-depth,2,h*.62,T,9,3,1.05*max(1,(h*.38)/(w*.87)))
        if lit: m.light((50,0,h*.5),lit,col,1.1)
        if beam: winbeam(m,(8,0,h*.55),0,beam[1],{'tr_gothwin':'tr_winproj','tr_gothrose':'tr_roseproj'}[tex],beam[0],beam[2] if len(beam)>2 else '0.62 0.68 1',beam[3] if len(beam)>3 else 58)
def flame(m,x,y,z,k=1.): m.hull([(x+math.cos(a)*2.2*k,y+math.sin(a)*2.2*k,z) for a in(.5,2.6,4.7)]+[(x,y,z+8.5*k)],'tr_flame',.1)
def bcandle(m,x,y,z,h=12,r=2.2,wax='tr_plaster',lit=True):
    m.cyl(x,y,z,z+h,r,r,4,wax,.3,a0=pick(x,y)*1.5)
    if lit: flame(m,x,y,z+h+.4)
def candelabrum(D,x,y,z,h=78,lit=230,col=CAN,dl=0,wax='tr_plaster',arms=5):
    """tall iron stand with candles"""
    m=D.m; m.cyl(x,y,z,z+4,15,12,6,I,.4); m.cyl(x,y,z+4,z+h,2.6,2.2,5,I,.4); m.cyl(x,y,z+h-2,z+h+2,15,16,6,I,.4)
    for i in range(arms): a=6.283*i/arms; bcandle(m,x+math.cos(a)*12.5,y+math.sin(a)*12.5,z+h+2,8+5*pick(x,y,i),2.2,wax)
    bcandle(m,x,y,z+h+2,18,2.6,wax); m.light((x,y,z+h+34),lit,col,1.25); dl and m.dlight((x,y,z+h+30),dl,col,style=1)
def cset(m,x,y,z,n=5,r=14,lit=130,col=CAN,wax='tr_plaster'):
    """candles standing about"""
    for i in range(n): a=i*2.4+x; q=r*(.25+.75*pick(x,y,i)); bcandle(m,x+q*math.cos(a),y+q*math.sin(a),z,5+11*pick(i,x),2.4,wax)
    lit and m.light((x,y,z+30),lit,col,1.4)
def chandelier(D,x,y,z,top,r=120,n=12,lit=420,dl=380,mat=I,tiers=2,col=CAN):
    """iron crown on chains, z: the big ring"""
    m=D.m
    for t in range(tiers):
        q=r*(1-.45*t); h=z+t*r*.42; k=max(6,n-4*t); m.tube(x,y,h,h+9,q+3,q-4,min(k,8),mat,.5)
        for i in range(k): a=6.283*(i+.5)/k+math.pi/k; bcandle(m,x+q*math.cos(a),y+q*math.sin(a),h+8,13+4*pick(i,t),2.8)
        for i in range(4): a=math.pi/2*i+.4; m.beam((x+(q-2)*math.cos(a),y+(q-2)*math.sin(a),h+5),(x,y,h+r*.42+6),3.5,3.5,mat,.4)
    m.cyl(x,y,z-22,z+4,3,15,6,BR,.4); m.beam((x,y,z),(x,y,top),5,5,mat,.4); m.light((x+r*.5,y+r*.5,z-46),lit,col,.95); m.light((x+r*.7,y-r*.7,z+76),lit*.62,col,1.1); dl and m.dlight((x,y,z-30),dl,col,style=1)
def torch2(D,x,y,z,a,lev=0,lit=250,col=CAN): D.torch(x,y,z,a,lev or 300,col,lit,dl=lev>0)
def note(m,x,y,z,nid,yaw=0,book=False):
    """something to read: a sheet, or an open book"""
    with m.push(x,y,z,yaw):
        if book:
            for s in(-1,1): m.hull([(-8,s*.3,0),(8,s*.3,0),(-8,s*.3,2.6),(8,s*.3,2.6),(-8,s*11,0),(8,s*11,0),(-8,s*11,1.2),(8,s*11,1.2)],{'top':'tr_plaster','side':'tr_clothr','bot':'tr_clothr'},.3)
        else: m.box(-6,-4.5,0,6,4.5,.6,'tr_plaster',.2); m.hull([(-5,3,.4),(-2,7,.4),(4,6,.4),(3,1,.4),(-5,3,.9),(-2,7,.9),(4,6,.9),(3,1,.9)],'tr_plaster',.2)
    m.ent('dusk_note',(x,y,z+4),yaw=yaw,noteid=nid)
def secret(m,name,move,msg,speed=70,wait=240): m.group('func_dusk_secret',0,targetname=name,dusk_move='%g %g %g'%tuple(move),speed=speed,wait=wait,message=msg,_minlight=14)
def lever(m,name,hint=''): m.group('func_dusk_lever',0,target=name,**({'message':hint} if hint else {}))
def gothchair(m,x,y,z,a=0,h=74,cloth='tr_clothr',k=1.):
    """high-backed, looks along +x"""
    with m.push(x,y,z,a): m.box(-11*k,-11*k,15*k,11*k,11*k,19*k,cloth,.4); [m.box(-11*k,s*11*k-1.5,0,11*k,s*11*k+1.5,15*k,W,.4) for s in(-1,1)]; m.hull([(-13*k,s*12*k,z_) for s in(-1,1) for z_ in(0,h*.82*k)]+[(-10*k,s*12*k,z_) for s in(-1,1) for z_ in(0,h*.82*k)]+[(-13*k,0,h*k),(-10*k,0,h*k)],W,.4)
def dchair(m,x,y,z,a):
    """one of forty"""
    with m.push(x,y,z,a): m.box(-11,-11,14,11,11,19,'tr_clothr',.4); m.box(-13,-12,0,-10,12,64,W,.4); m.box(4,-9,0,8,9,14,W,.4)
def table(m,x0,y0,x1,y1,z,h=30,top=W,leg=W,th=4):
    m.box(x0,y0,z+h-th,x1,y1,z+h,top,.5)
    for x in(x0+8,x1-8):
        for y in(y0+8,y1-8): m.box(x-4,y-4,z,x+4,y+4,z+h-th,leg,.4)
def books(m,x,y,z,w,h,a,d=26,crown=True,seed=0):
    """bookcase against a wall, looks along a; shelves 36 apart"""
    sc=36/32
    with m.push(x,y,z,a):
        of=128*sc*pick(x,y,seed); m.box(0,-w/2,0,d,w/2,h,lambda q:('tr_gothbooks',{'at':(d,-w/2-of,0),'u':(0,1,0),'su':sc,'sv':sc}) if q[0]>.9 else (W,.5),.5); m.box(0,w/2,0,d+3,w/2+(12 if crown else 5),h,W,.5)
        if crown: m.box(0,-w/2,h,d+5,w/2+12,h+9,W,.5)
def chest(D,x,y,yaw,big=False,z=None):
    f=D.at(x,y)[0] if z is None else z; D.m.ent('set_chest',(x,y,f),yaw=yaw,gold=5200 if big else 2300,gold_min=3400 if big else 1300,loottable='chest_castle_boss' if big else 'chest_castle',respawn_finished=5400 if big else 2400)
def cask(m,x,y,z,a,r=52,l=120,mat='tr_boards'):
    """big barrel lying on a cradle, its head looks along a"""
    with m.push(x,y,z,a):
        for s in(-1,1): m.box(s*l*.3-6,-r*.8,0,s*l*.3+6,r*.8,r*.42,W,.5)
        c=r+8; m.beam((-l/2,0,c),(0,0,c),r*1.86,r*1.86,mat,.5,round_=10,taper=1.075,ends=mat); m.beam((l/2,0,c),(0,0,c),r*1.86,r*1.86,mat,.5,round_=10,taper=1.075,ends=(mat)); [m.beam((q-3,0,c),(q+3,0,c),r*2.08,r*2.08,I,.4,round_=10) for q in(-l*.36,l*.36)]
        m.cyl(l/2+4,0,r*.62,r*.62+4,2,2,5,BR,.3); m.beam((l/2-2,0,r*.7),(l/2+10,0,r*.66),4,4,BR,.3,round_=5)
def bed(m,x,y,z,a,w=64,l=96,cloth='tr_clothb',post=80,canopy=None):
    """four-poster, head towards -x"""
    with m.push(x,y,z,a):
        m.box(-l/2,-w/2,8,l/2,w/2,20,W,.5); m.bev(-l/2+3,-w/2+2,20,l/2-3,w/2-2,29,cloth,3,.6); m.bev(-l/2+5,-w/2+10,28,-l/2+24,w/2-10,35,'tr_clothc',2,.4); m.box(-l/2-3,-w/2-2,0,-l/2,w/2+2,56,W,.5)
        for sx in(-1,1):
            for sy in(-1,1): m.box(sx*l/2-3,sy*w/2-3,0,sx*l/2+3,sy*w/2+3,post,W,.4)
        if canopy: m.box(-l/2-5,-w/2-5,post,l/2+5,w/2+5,post+6,W,.5); m.box(-l/2-4,-w/2-4,post-14,l/2+4,w/2+4,post,canopy,.5) if 0 else [m.box(*b,canopy,.5) for b in((-l/2-4,-w/2-5,post-14,l/2+4,-w/2-3,post),(-l/2-4,w/2+3,post-14,l/2+4,w/2+5,post),(l/2+3,-w/2-4,post-14,l/2+5,w/2+4,post))]
def bars(m,x0,y0,x1,y1,z,h,part='cel',mat=I):
    p,q=np.array((x0,y0),float),np.array((x1,y1),float); L=np.linalg.norm(q-p); u=(q-p)/L; n_=np.array((-u[1],u[0])); m.hull([(*(e+n_*s*2),zz) for e in(p,q) for s in(-1,1) for zz in(z,z+h)],'skip',.5)
    card(m,part,(*((p+q)/2),z+h/2),(*u,0),(0,0,1),L,h,'{tr_ironfence',0,max(1,round(L/92)),.33,.64)
    for t in(.02,.98): m.beam((*p,z+h*t),(*q,z+h*t),6,6,mat,.4)
def pvault(m,x0,x1,y0,y1,zs,top,mat=G,n=4,k=1.,sc=1.):
    """pointed barrel vault along y, solid up to top"""
    w=x1-x0; R=w*k; a1=math.acos((R-w/2)/R); mid=(x0+x1)/2
    for s in(-1,1):
        for i in range(n):
            a,b=[(mid+s*(w/2-R+R*math.cos(t)),zs+R*math.sin(t)) for t in(a1*i/n,a1*(i+1)/n)]; m.hull([(x,y,z) for x,z in(a,b,(a[0],top),(b[0],top)) for y in(y0,y1)],mat,sc)
def stairs_(m,P_,w,z0,rise,mat=G,tread=None,solid=0.,edge=T):
    """steps along a curved line of points; P_: middle of every step's front edge plus the last one. solid: their undersides"""
    P_=[np.array(p,float) for p in P_]; n=len(P_)-1; N=[]
    for i in range(n+1): d=unit(np.r_[(P_[min(i+1,n)]-P_[max(i-1,0)]),0])[:2]; N.append(np.array([-d[1],d[0]]))
    for i in range(n):
        z=z0+(i+1)*rise; lo=solid if solid is not None else z-26
        m.hull([(*(P_[j]+N[j]*s*w/2),q) for j in(i,i+1) for s in(-1,1) for q in(min(lo,z-4),z)],{'top':tread or 'tr_marblef','side':mat} if tread else mat,.8)
def doorleaf(m,x,y,z,a,w,h,tex='tr_gothdoor',th=4):
    """door that stands open: hinge at x,y; the leaf runs along a"""
    with m.push(x,y,z,a): m.box(0,-th/2,1,w,th/2,h,{'side':(tex,'fit')},.5)
ROOMS=[]       # name, x0, y0, x1, y1, floor, height: for the plan
def layout(D):
    A=D.theme(F,G,G); S=D.theme('tr_flag',G,G); C=D.theme('tr_flag',GB,GB); K=D.theme('tr_cobble',GB,GB,GB); O=D.theme('tr_flag',OS,GB,GB); H=D.theme('dlv_wood1c',P,W,G); R_=D.theme('tr_clothr',P,W,G); Q=D.theme('tr_cliff','tr_cliff','tr_cliff'); B=D.theme(BM,G,G); N=D.theme('tr_basaltf',GB,GB)
    def room(nm,x0,y0,x1,y1,f,h,t,show=True): D.room(x0,y0,x1,y1,f,h,t,nm); show and ROOMS.append((nm,x0,y0,x1,y1,f,h))
    # the gate, the entrance hall, the great hall
    room('The Broken Gate',-256,-96,0,96,0,256,C); room('Entrance Hall',0,-480,960,480,0,640,A); D.octo(0,-480,960,480,2)
    D.room(448,480,544,544,0,128,S); room('Cloakroom',256,544,736,832,0,176,H)
    D.room(960,-128,1152,128,0,208,A); [(D.room(960,min(s*320,s*416),1024,max(s*320,s*416),224,160,S),D.room(1024,min(s*320,s*608),1088,max(s*320,s*608),224,160,S),D.room(1088,min(s*512,s*608),1152,max(s*512,s*608),224,144,S)) for s in(-1,1)]      # every way out of a big room has a bend: what lies behind it isn't drawn
    room('Great Hall',1152,-640,2880,640,0,832,A); D.room(1600,-736,1856,-640,0,208,N)
    # secret 1: behind the cold fireplace of the entrance hall
    D.room(416,-576,544,-480,0,128,N); D.room(224,-640,544,-576,0,144,C); D.stairs(224,-1280,320,-640,'-y',0,-320,144,C); ROOMS.append(('Servants\' stair',224,-1376,320,-640,-320,144)); D.room(224,-1376,320,-1280,-320,144,C)
    # down: kitchen, cellars, crypts, laboratory
    D.room(1408,-704,1504,-640,0,144,S); D.room(1216,-768,1504,-704,0,144,S); D.room(1216,-800,1312,-768,0,144,S); room('Kitchen',1216,-1344,1760,-800,0,272,D.theme('tr_flag','tr_graystone',W,G)); D.stairs(1344,-1984,1472,-1344,'-y',0,-320,160,C)
    room('Wine Cellar',1088,-2560,1824,-1984,-320,224,C); D.room(928,-2112,1088,-1984,-320,160,C); room('Crypts',128,-2240,928,-1376,-320,256,O)
    D.room(1408,-2656,1504,-2560,-320,128,C); room('Loading Room',1248,-3040,1760,-2656,-320,224,Q)
    D.stairs(448,-2496,576,-2240,'-y',-320,-448,160,C); room('Laboratory',64,-3392,1056,-2496,-448,448,N); D.octo(64,-3392,1056,-2496,3)
    D.room(0,-1920,128,-1824,-320,144,C); room('Prison',-608,-2080,0,-1664,-320,176,C)
    # servants' stairs from the kitchen to the bedroom, the bedroom
    D.stairs(1760,-1376,2208,-1280,'x',0,224,144,S); D.room(2208,-1376,2272,-1280,224,144,S); D.room(2144,-1280,2240,-1216,224,144,S); room('The Count\'s Bedroom',1920,-1216,2240,-800,224,224,H); D.room(1936,-704,2032,-640,224,144,S); D.room(1936,-768,2240,-704,224,144,S); D.room(2144,-800,2240,-768,224,144,S)
    # south-east: cloister, chapel, the brides
    D.room(2336,-704,2464,-640,0,192,S); D.room(2336,-768,2720,-704,0,192,S); D.room(2592,-832,2720,-768,0,192,S); room('Cloister',2336,-1152,3136,-832,0,256,S); D.room(2944,-1216,3072,-1152,0,192,B); room('Chapel',2592,-2592,3424,-1216,0,704,B)
    for k in range(7): D.floor(2944,-2400-32*k,3072,-2368-32*k,-16*(k+1))
    D.stairs(2944,-2752,3072,-2592,'-y',-112,-192,112,C); room('The Brides\' Crypt',2752,-3104,3264,-2752,-192,176,C)
    D.room(3424,-2368,3488,-2272,0,144,S); room('The Brides\' Corridor',3488,-2528,3616,-1536,0,176,H)
    for nm,y in(('Ilona\'s Room',-2528),('Mircalla\'s Room',-2176),('Verena\'s Room',-1824)): D.room(3616,y+96,3680,y+192,0,128,S); room(nm,3680,y,3968,y+288,0,176,R_ if y<-2000 else H)
    # north: gallery of portraits, library, study
    D.room(2640,640,2768,704,0,176,S); D.room(2336,704,2768,768,0,176,S); D.room(2336,768,2464,832,0,176,S); room('Gallery of Portraits',2336,832,2528,1600,0,256,H); D.room(2528,1376,2592,1504,0,176,S); room('Library',2592,960,3552,1984,0,832,H); D.room(2272,1440,2336,1536,0,128,S); room('The Missing Picture',1984,1376,2272,1600,0,160,H)
    D.room(3552,1440,3616,1536,224,128,S); room('The Study',3616,1312,4000,1664,224,208,R_)
    # up: music room, nursery, mirrors, clock tower
    D.room(1408,640,1504,704,224,144,S); D.room(1408,704,1696,768,224,144,S); D.room(1600,768,1696,800,224,144,S); room('Music Room',1216,800,1696,1216,224,288,H); D.room(1152,896,1216,992,224,128,S); room('Nursery',832,768,1152,1152,224,192,H)
    D.room(1904,640,2000,704,224,144,S); D.room(1904,704,2208,768,224,144,S); D.room(2112,768,2208,800,224,144,S); room('Hall of Mirrors',1760,800,2208,1024,224,208,H); room('The Other Hall',1760,1088,2208,1312,224,208,H); D.room(1936,1024,2032,1088,224,128,H)
    D.room(1408,1216,1504,1312,224,160,S); room('Clock Tower',1024,1312,1856,2144,224,1328,N); D.floor(1216,1504,1664,1952,-64)
    D.room(960,1536,1024,1632,224,128,S); room('The Sexton\'s Room',672,1440,960,1696,224,160,H); D.room(1856,1472,1920,1984,992,544,N)
    # east: the keep
    D.room(2880,-128,3008,128,0,256,A); D.stairs(3008,-128,3648,128,'x',0,320,288,N); D.room(3648,-128,3904,128,320,352,N); D.stairs(3648,128,3904,768,'y',320,640,288,N); ROOMS.append(('The Black Stair',3008,-128,3904,768,320,288)); D.room(3648,768,3904,1088,640,352,N)
    D.room(3904,864,3968,992,640,208,A); room('Antechamber',3968,640,4544,1216,640,352,A); D.room(4544,832,4672,1024,640,256,A); room('The Throne Room',4672,288,6464,1568,640,736,A)
    D.room(6464,544,6496,1312,704,640,N); D.room(6496,416,6720,1440,640,736,N); D.room(6240,1568,6368,1632,640,160,S); room('The Hoard',6048,1632,6592,2016,640,240,A)
    return dict(A=A,S=S,C=C)
# ------------------------------------------------------------ the rooms
def entrance(D):
    m=D.m; r=m.r
    # daylight does not come in any more: moon through the gap, the leaves lie where the hammer threw them
    m.light((-200,0,120),300,MOON,.9); m.light((-60,0,150),220,MOON,1.); m.dlight((-150,0,110),300,'0.34 0.42 0.85'); D.brush('trigger_changelevel',(-256,-96,0,-212,96,256),map='world.hmp',spawnloc=5)
    m.box(-255,-96,0,-250,96,256,{'side':('tr_duskblue',{'at':(-250,-190,300),'u':(0,1,0),'su':6,'sv':3})},1.)
    for k,(y,h) in enumerate(((-80,60),(-52,34),(70,72),(48,28),(84,40))): m.rock((-226,y,h*.3),h*.6,GB,.8)
    for s in(-1,1): m.box(-70,min(s*96,s*72),0,0,max(s*96,s*72),190,GB,1.); m.box(-60,min(s*72,s*64),0,-34,max(s*72,s*64),158,I,.6)
    with m.push(0,0,0,90): parch(m,-72,72,0,70,150,T,16,4,1.,256,GB)
    with m.push(0,0,0,90): parch(m,-64,64,34,60,150,I,8,4,1.)
    # hinges, bent
    for s,z in((1,40),(1,120),(-1,44),(-1,118)): m.beam((-40,s*64,z),(-6,s*(52+z*.05),z-10),9,7,I,.4)
    def leaf(x,y,z,a,tilt,bend,burn):
        """one iron-bound door leaf 126 x 180, bent inwards, hammer dents, scorched"""
        with m.push(x,y,z,a):
            for i in range(6):
                for j in range(3):
                    f=lambda u,v:(u*180-90,v*62-31 if 0 else v*122-61,3+tilt*u*60+bend*math.sin(u*3.14)*16*math.sin(v*3.14)); u0,u1,v0,v1=i/6,(i+1)/6,j/3,(j+1)/3
                    q=[(f(a_,b_)) for a_ in(u0,u1) for b_ in(v0,v1)]; m.hull([(p_[0],p_[1],p_[2]+t) for p_ in q for t in(0,5)],'tr_fplate' if (i+j)%2 or burn else 'tr_studded',.7)
            for v in(.12,.5,.88): m.beam(np.add(f(.02,v),(0,0,5)),np.add(f(.5,v),(0,0,5)),12,5,I,.4); m.beam(np.add(f(.5,v),(0,0,5)),np.add(f(.98,v),(0,0,5)),12,5,I,.4)
    leaf(150,-92,0,14,0,1,1); leaf(196,96,4,-37,.32,.8,0); m.rock((262,58,0),24,GB,.7); m.box(236,40,0,262,66,22,GB,.8)
    for x,y in((60,60),(90,-20),(300,-60),(120,30),(250,-150),(330,120)): m.rock((x,y,2),r.uniform(6,14),GB,.6)
    note(m,176,72,24,'castle_forgemark',20)
    # two sweeping stairs up to the gallery
    for s in(-1,1):
        C_=[bez_(t,(286,s*150),(420,s*172),(560,s*396),(800,s*372)) for t in np.linspace(0,1,15)]; stairs_(m,C_,124,0,16,G,BM,0)
        for e in(-1,1):
            Q=[]
            for i,p in enumerate(C_): d=np.array(C_[min(i+1,14)])-np.array(C_[max(i-1,0)]); d=d/np.hypot(*d); Q.append((p[0]-d[1]*e*62,p[1]+d[0]*e*62,min(i,14)*16))
            for a,b in zip(Q[::2],Q[2::2]): m.beam((*a[:2],a[2]+52),(*b[:2],b[2]+52),8,7,BM,.5); m.box(a[0]-5,a[1]-5,a[2]-10,a[0]+5,a[1]+5,a[2]+50,T,.5)
            m.bev(Q[0][0]-13,Q[0][1]-13,0,Q[0][0]+13,Q[0][1]+13,62,G,2,.6); m.dome(Q[0][0],Q[0][1],62,10,16,BR,8,3)
    m.box(800,-480,204,960,480,224,{'top':BM,'side':T,'bot':W},.7)
    for y0,y1 in((-300,-60),(60,300),(-60,60)): rail(m,'ent',(802,y0),(802,y1),224)
    for s in(-1,1): m.box(800,min(s*445,s*480),224,806,max(s*445,s*480),262,G,.6)
    for y in(-300,-150,150,300): gcol(m,816,y,0,204,16); 
    doorframe(D,960,0,0,256,208,'x',T,44); [doorframe(D,960,s*368,224,96,160,'x',T,30) for s in(-1,1)]
    # the windows over the gate, the moon stands behind the hall: it comes in from the east over the gallery
    for y in(-170,0,170): win(D,957,y,330,112,270,180,240 if y else 330,MOON,(700,-38) if y==0 else (420,-40),tex='tr_gothwin')
    for s in(-1,1): win(D,3,s*250,230,96,250,0,0); quad(m,300 if s<0 else 640,s*477,250,150,300,-90*s,'tr_dragonban',0,0,1); quad(m,640 if s<0 else 300,s*477,250,150,300,-90*s,'tr_dragonban',0,0,1)
    for x in(170,470,790): [halfcol(m,x,s*480,0,560,-90*s,26) for s in(-1,1)]
    for x in(170,470,790): m.push(x,0,0,90); parch(m,-456,456,-15,15,300,T,26,5,.62,640,G); pop(m)
    chandelier(D,470,0,330,640,150,16,520,460,I,3)
    m.bev(876,-34,224,944,34,244,BM,3,.6); m.ent('dusk_watcher',(908,0,244),yaw=180,model='models/dusk_st_count.glb',scale=1)
    # suits of armour on their plinths; three of them listen
    for i,(x,y,a) in enumerate(((130,-420,60),(130,420,-60),(890,-424,180),(890,424,180),(330,446,-90))):
        m.bev(x-30,y-30,0,x+30,y+30,16,BM,3,.6)
        if i<2: m.ent('dusk_watcher',(x,y,16),yaw=a,model='models/living_armor_m.glb',scale=1)
        else: D.monster('ah' if i==2 else 'ar',x,y,95,a,z=16,sight_range=300)
    # Quazzon has made himself a fire out of the Count's furniture
    for a_ in range(4): q=a_*1.571+.4; m.beam((112+math.cos(q)*24,-262+math.sin(q)*24,3),(112-math.cos(q)*4,-262-math.sin(q)*4,16),6,6,W,.4)
    m.cyl(112,-262,0,5,22,18,8,'tr_coals',.4); m.light((112,-262,40),300,'1 0.52 0.22',1.1); m.dlight((112,-256,44),330,'1 0.52 0.22',style=1); gothchair(m,60,-300,0,40,50); m.ent('set_npc',(118,-200,8),yaw=60,netname='Quazzon',model='models/quazzon_m.glb',type=0,show='night_17_gate+',hide='night_22_count+')
    # guest book
    m.cyl(250,0,0,6,16,14,8,W,.4); m.cyl(250,0,6,40,4,4,6,W,.4); m.hull([(236,-15,38),(264,-15,46),(236,15,38),(264,15,46),(236,-15,42),(264,-15,50),(236,15,42),(264,15,50)],W,.4); note(m,250,0,48,'castle_guestbook',180,True); bcandle(m,262,19,46,10); m.light((262,10,86),170,CAN,1.3)
    carpet(m,286,-48,960,48,0,'x'); 
    # the cold fireplace: secret 1
    m.push(480,-480,0,90)
    for s in(-1,1): m.box(-10,min(s*64,s*92),0,34,max(s*64,s*92),104,G,.7); m.cyl(38,s*78,0,96,9,8,6,G,.5)
    m.box(-10,-104,104,50,104,122,T,.6); m.hull([(-8,s*96,122) for s in(-1,1)]+[(40,s*96,122) for s in(-1,1)]+[(-8,s*60,250) for s in(-1,1)]+[(16,s*60,250) for s in(-1,1)],G,.8); quad(m,34,0,150,64,64,0,'tr_gothport',1,1); pop(m)
    for x in(452,480,508): m.beam((x,-540,4),(x+8,-505,10),8,8,'tr_logs',.3,round_=5)
    secret(m,'sec_fire',(0,0,132),'^3Behind the ashes stone slides on stone: the cold hearth is a door.'); m.box(416,-592,0,544,-576,128,GB,1.); m.group('func_detail')
    lever(m,'sec_fire'); m.cyl(530,-436,122,128,6,5,6,BR,.3); m.cyl(530,-436,128,142,2,2,5,BR,.3); bcandle(m,530,-436,142,9); m.group('func_detail'); m.cyl(430,-436,122,128,6,5,6,BR,.3); m.cyl(430,-436,128,142,2,2,5,BR,.3); bcandle(m,430,-436,142,9); m.light((480,-400,150),200,CAN,1.3)
    lever(m,'sec_fire'); m.beam((536,-638,60),(518,-630,78),5,5,I,.4); m.dome(516,-629,76,5,6,BR,6,2); m.group('func_detail'); m.light((420,-610,90),170,MOON,1.3)
    candelabrum(D,250,-250,0,84,240); candelabrum(D,250,250,0,84,240,dl=300); candelabrum(D,880,250,0,80,200); candelabrum(D,880,-250,0,80,200,dl=280)
    [torch2(D,x,s*478,120,-90*s,0,200) for x in(400,) for s in(1,)]
    # on the servants' stair
    for y,z in((-760,-20),(-1000,-140),(-1230,-250)): m.light((272,y,D.at(272,y)[0]+100),170,CAN if y>-1100 else MOON,1.3); D.rib(224,320,y,D.at(272,y)[0]-16,150,10,18,GB)
    D.torch(224,-880,D.at(272,-880)[0]+90,0,260,CAN,200,dl=True)
    # cloakroom
    doorframe(D,496,480,0,96,128,'y',W,30); m.light((496,690,130),270,CAN,1.1); m.dlight((496,690,120),260,CAN)
    for j,y in enumerate((608,700,792)):
        m.beam((270,y,112),(722,y,112),5,5,BR,.4,round_=6); [m.box(x-2,y-2,0,x+2,y+2,176,W,.4) for x in(270,722)]
        for i in range(13):
            x=292+i*33+r.uniform(-5,5)
            if (430<x<562 and j<2) or r.random()<.10: continue
            c=['tr_clothr','tr_clothb','tr_clothc','tr_gothdrape','tr_rug','tr_clothr','tr_iron'][int(r.integers(0,7))]; w,d,l=r.uniform(7,10),r.uniform(17,23),r.uniform(56,92); m.hull([(x-w*.5,y-d*.55,108),(x+w*.5,y-d*.55,108),(x-w*.5,y+d*.55,108),(x+w*.5,y+d*.55,108),(x-w,y-d,96),(x+w,y-d,96),(x-w,y+d,96),(x+w,y+d,96),(x-w*.9,y-d*1.15,108-l),(x+w*.9,y-d*1.15,108-l),(x-w*.9,y+d*1.15,108-l),(x+w*.9,y+d*1.15,108-l)],c,.5)
    table(m,440,566,552,598,0,36); note(m,496,582,36,'castle_coats',90); bcandle(m,468,584,36,10); 
def bez_(t,a,b,c,d): return tuple(sum(q*np.array(p,float) for q,p in zip(((1-t)**3,3*t*(1-t)**2,3*t*t*(1-t),t**3),(a,b,c,d))))
def pop(m): m.R,m.t=m.stk.pop()
def flat(m,x0,x1,y,z,top):
    """two braces under a beam: cheaper than an arch, for wide openings"""
    m.box(x0,y-9,top-16,x1,y+9,top,W,.6); [m.hull([(x0 if s<0 else x1,y+q,zz) for q in(-7,7) for zz in(z-30,z-10)]+[((x0+70) if s<0 else (x1-70),y+q,top-16) for q in(-7,7)]+[((x0+52) if s<0 else (x1-52),y+q,top-16) for q in(-7,7)],W,.6) for s in(-1,1)]
def greathall(D):
    m=D.m; r=m.r; X0,X1,Y=1152,2880,640
    # balconies all round, on columns and pointed arches
    xs=[1306,1606,1906,2206,2506,2752]; bw=136
    for s in(-1,1):
        m.box(X0,min(s*Y,s*(Y-bw)),206,X1,max(s*Y,s*(Y-bw)),224,{'top':'dlv_wood1c','side':T,'bot':W},.7)
        for i,x in enumerate(xs):
            gcol(m,x,s*(Y-bw+14),0,150,17,shafts=0,n=6)
            m.box(x-9,min(s*(Y-bw+2),s*(Y-bw+28)),150,x+9,max(s*(Y-bw+2),s*(Y-bw+28)),206,G,.8)
        for a,b in zip(xs,xs[1:]): parch(m,a+9,b-9,min(s*(Y-bw+4),s*(Y-bw+24)),max(s*(Y-bw+4),s*(Y-bw+24)),108,T,9,4,.58,206,G) if b-a<230 else flat(m,a+9,b-9,s*(Y-bw+14),150,206)
        for a,b in zip([X0+bw]+xs[1:-1],xs[1:-1]+[X1-bw]): rail(m,'hall',(a,s*(Y-bw+4)),(b,s*(Y-bw+4)),224)
    for x0,x1,e in((X0,X0+bw,X0+bw-4),(X1-bw,X1,X1-bw+4)):
        if x0==X0:                                                                # the screens passage: slab and screen are part of the world, they hide the hall from the entrance
            m.group('worldspawn'); m.box(x0,-Y+bw,206,x1,Y-bw,224,{'top':'dlv_wood1c','side':T,'bot':W},.7); m.box(x1-24,-324,0,x1-8,324,206,(P,1.),.8); m.group('func_detail'); m.box(x1-28,-330,196,x1-4,330,206,T,.6); [m.box(x1-30,y-7,0,x1-2,y+7,196,W,.5) for y in(-324,-108,108,324)]
        else: m.box(x0,-Y+bw,206,x1,Y-bw,224,{'top':'dlv_wood1c','side':T,'bot':W},.7)
        for a,b in((-504,-250),(-250,0),(0,250),(250,504)): rail(m,'hall',(e,a),(e,b),224)
        for y in(-330,-150,150,330): x0==X0 or gcol(m,e+10,y,0,206,15,shafts=0)
    # hammer beams under a dark roof
    for x in xs:
        for s in(-1,1):
            m.box(x-14,min(s*Y,s*(Y-16)),224,x+14,max(s*Y,s*(Y-16)),430,G,.7); m.beam((x,s*Y,570),(x,s*(Y-260),570),26,30,W,.8); m.beam((x,s*(Y-8),420),(x,s*(Y-230),560),18,20,W,.7); m.beam((x,s*(Y-250),580),(x,0,806),24,26,W,.8); m.beam((x,s*(Y-250),480),(x,s*(Y-250),700),18,20,W,.7); m.dome(x,s*(Y-250),470,12,-22,BR,8,2)
        m.beam((x,-390,690),(x,390,690),20,24,W,.8)
    m.beam((X0,0,812),(X1,0,812),40,34,W,.9); [m.beam((X0,s*330,650),(X1,s*330,650),26,26,W,.9) for s in(-1,1)]
    # tall windows over the balconies, and what the moon makes of them on the floor
    for i,x in enumerate((1290,1700,2230,2640)):
        win(D,x,Y-2,292,124,322,-90,0,MOON,(1500,-46,'0.62 0.68 1',50) if i in(0,2) else None)
        win(D,x,-Y+2,292,124,322,90,0); m.light((x,Y-60,450),260,MOON,1.); m.light((x,-Y+60,450),150,VIO,1.1)
    m.box(X1-3,-190,400,X1,190,780,{'side':('tr_gothrose','fit')},1.); winbeam(m,(X1-20,0,590),180,-33,'tr_roseproj',1700,'0.72 0.66 1',46); m.light((X1-80,0,590),380,VIO,.8)
    # the table for forty
    tx0,tx1=1560,2520; m.box(tx0,-62,34,tx1,62,40,W,.6); m.box(tx0-1,-20,40,tx1+1,20,40.6,{'top':('tr_carpetred',{'at':(tx0,-20,40),'u':(0,1,0),'su':.3125,'sv':.3125}),'side':'tr_clothr'},.4)
    for i in range(9): x=tx0+30+i*(tx1-tx0-60)/8; m.box(x-7,-44,0,x+7,44,34,W,.5); m.box(x-10,-52,0,x+10,52,7,W,.5)
    for i in range(20):
        x=tx0+26+i*(tx1-tx0-52)/19
        for s in(-1,1):
            out=r.random()<.12; dchair(m,x+(r.uniform(-8,8) if out else 0),s*(84+(18 if out else 0)),0,-90*s+(r.uniform(-30,30) if out else 0)); m.cyl(x,s*46,40.4,41.8,9,9,6,I,.3)
            if (i+(s>0))%2: m.cyl(x+13,s*36,40.4,50,1.6,4,4,BR,.3)
    gothchair(m,tx1+40,0,0,180,104,BM,1.35); m.cyl(tx1-24,0,40.6,42,12,14.5,14,'tr_marblef',.3); m.cyl(tx1-24,0,42,42.6,9,9,14,'tr_marblef',.3); note(m,tx1-22,30,40.6,'castle_table',0)
    for x in(1640,1840,2040,2240,2440):
        m.prop('candelabra',(x,0,48.6),90); m.light((x,0,112),250,CAN,1.2)
    [m.dlight((x,0,104),360,CAN,style=1) for x in(1760,2320)]
    for x in(1740,1940,2140,2340): m.cyl(x,0,40.6,46,14,18,8,BR,.4); [m.rock((x+q*6,q*4,48),5,['tr_clothr','tr_leaf','tr_bark'][(x//200+q)%3],.3,10,jit=0) for q in(-1,0,1)]
    # the fireplace: one could park a cart in it
    f=D.at(1728,-700)[0]; m.push(1728,-640,0,90)
    for s in(-1,1): m.box(-6,min(s*128,s*178),0,44,max(s*128,s*178),160,G,.8); m.cyl(52,s*152,0,150,15,14,8,BM,.6); m.cyl(52,s*152,150,164,15,24,8,T,.5)
    m.box(-6,-200,160,72,200,190,T,.8); m.hull([(-4,s*186,190) for s in(-1,1)]+[(58,s*186,190) for s in(-1,1)]+[(-4,s*120,206) for s in(-1,1)]+[(30,s*120,206) for s in(-1,1)],G,.9); pop(m)
    for k,(x,a) in enumerate(((1670,8),(1728,-6),(1784,12))): m.beam((x-44,-694,16),(x+44,-690+a,18),18,18,'tr_logs',.4,round_=7,ends='tr_logend')
    m.beam((1690,-700,36),(1772,-686,34),16,16,'tr_logs',.4,round_=7,ends='tr_logend'); m.box(1630,-724,0,1826,-664,9,'tr_coals',.5); [m.beam((x,-722,14),(x,-652,14),6,8,I,.4) for x in(1650,1806)]
    m.light((1728,-650,60),420,'1 0.50 0.20',1.); m.light((1728,-560,80),300,'1 0.55 0.24',1.1); m.dlight((1728,-590,70),460,'1 0.52 0.22',style=1)
    for x in(1590,1866): m.ent('misc_model',(x,-588,0),yaw=90,model='models/prop_weaponstand.glb')
    chandelier(D,1480,0,400,812,150,10,430,0,I,2); chandelier(D,2040,0,400,812,170,12,460,470,I,2); chandelier(D,2600,0,400,812,150,10,430,0,I,2)
    for s in(-1,1):
        for x in(1408-84,1408+184,2336-84,2464+(84 if s<0 else 60)): torch2(D,x,s*(Y-1),104,-90*s,300 if x in(2252,) else 0,230)
        for x in(1220,2812): candelabrum(D,x,s*400,224,78,200)
        m.light((1216,s*430,120),240,CAN,1.1); bracket(D,1154,s*210,104,0,260,280 if s>0 else 0); bracket(D,X0+bw-7,s*216,112,0,240)
        carpet(m,1230,min(s*300,s*380),2740,max(s*300,s*380),0,'x') if 0 else None
    for x in(1306,1606,1906,2206,2506,2752):
        for s in(-1,1): m.light((x+60,s*(Y-60),320),170,CAN if (x//302)%2 else VIO,1.2)
    for x in(1300,1800,2300,2750): m.light((x,0,640),340,VIO,.9)
    for x,y in((1420,330),(1420,-330),(1420,0),(2720,380),(2720,-380)): m.light((x,y,190),260,CAN if x<2000 else VIO,1.)
    for y in(-470,470): quad(m,X0+3,y*.62,300,170,330,0,'tr_dragonban',0,0,1); quad(m,X1-3,y,300,170,330,180,'tr_dragonban',0,0,1)
    doorframe(D,1152,0,0,256,208,'x',T,44); [doorframe(D,1152,s*560,224,96,144,'x',T,30) for s in(-1,1)]; doorframe(D,1456,-640,0,96,144,'y',W,36); bracket(D,1456,-766,90,90); m.light((1270,-740,100),170,CAN,1.3); doorframe(D,1264,-800,0,96,144,'y',W,20); doorframe(D,2400,-640,0,128,192,'y',T,36); doorframe(D,2704,640,0,128,176,'y',T,36); bracket(D,2704,766,90,-90,200); m.light((2430,736,110),180,CAN,1.3); bracket(D,2400,-766,96,90,200); m.light((2656,-740,110),180,CAN,1.3); [doorframe(D,x,y,224,96,144,'y',T,30) for x,y in((1456,640),(1952,640),(1984,-640))]
    # the way to the keep: it opens when all six are dead
    doorframe(D,2880,0,0,256,256,'x',T,48); m.group('func_gate',0,targetname='castle_gate',_dirt='-1',_minlight='16'); m.box(2934,-128,0,2962,128,256,'tr_fplate',.9); [m.box(2930,min(s*8,s*120),16,2966,max(s*8,s*120),240,{'side':('tr_dragonban','fit'),'top':I,'bot':I},.8) for s in(-1,1)]; m.group('func_detail')
    for s in(-1,1): brazier(D,2790,s*200,0,340 if s>0 else 0,300,CAN); m.ent('dusk_watcher',(2790,s*300,0),yaw=180,model='models/dusk_st_knight.glb',scale=1.5)
    carpet(m,1310,-48,1540,48,0,'x'); carpet(m,2590,-48,2880,48,0,'x')
def bedroomkitchen(D):
    m=D.m; r=m.r; f=224
    # -- the Count's bedroom: a coffin made up like a bed
    m.light((2080,-960,f+150),250,CAN,1.1); m.box(1960,-1170,f-1,2200,-840,f+.7,{'top':('tr_rug','fit'),'side':'tr_clothr'}); win(D,1922,-980,f+40,86,170,0,200,MOON,(520,-34))
    m.bev(1990,-1130,f,2170,-1010,f+16,BM,3,.6); coffin(m,2080,-1070,f+16,90,BM,W,False,1.05) if 0 else None
    with m.push(2080,-1070,f+16,0):
        P0=[(-78,-20),(-46,-32),(78,-20),(78,20),(-46,32),(-78,20)]; m.prism(P0,0,30,W,.5); m.prism([(x*.92,y*.86) for x,y in P0],30,34,'tr_clothr',.5); m.bev(-68,-17,34,-44,17,42,'tr_clothc',2,.4); m.hull([(-30,-24,34),(72,-15,34),(-30,24,34),(72,15,34),(-26,-22,39),(70,-13,39),(-26,22,39),(70,13,39)],'tr_clothb',.5); note(m,-56,0,42,'castle_bedroom',90)
        with m.push(0,-34,0,0): m.hull([(x,y*.06-2-z*.10,z) for x,y in P0 for z in(2,)]+[(x*.98,-6-2,z) for x in(-78,78) for z in(4,)]+[(-46,-10,74),(-78,-10,60),(78,-10,60),(-46,-14,74),(-78,-14,60),(78,-14,60)],W,.5)
    for s in(-1,1): m.box(2080+s*92-10,-1080,f,2080+s*92+10,-1058,f+28,W,.4); bcandle(m,2080+s*92,-1069,f+28,12); m.light((2080+s*92,-1050,f+60),140,CAN,1.4)
    m.box(2080-110,-1215,f,2080+110,-1211,f+200,{'side':('tr_gothdrape',{'at':(1970,-1211,f+200),'su':1.3,'sv':200/128})},.5); m.box(2200,-1000,f,2238,-910,f+150,{'side':(P,.75),'top':W},.5); m.box(1922,-900,f,1950,-816,f+36,W,.5); quad(m,1923,-858,f+70,70,110,0,'tr_mirror',0,0,1); quad(m,2237,-1080,f+70,90,90,180,'tr_gothport',0,0)
    m.dlight((2080,-1000,f+90),260,CAN,style=1); doorframe(D,2192,-800,f,96,144,'y',W,20); bracket(D,1984,-766,f+90,90); m.light((2190,-740,f+100),170,CAN,1.3); doorframe(D,2192,-1216,f,96,144,'y',W,24); gothchair(m,1990,-880,f,140,72); chest(D,1960,-1180,45) 
    for x in(1880,2080): D.torch(x,-1280,D.at(x,-1330)[0]+88,-90,240,CAN,190,dl=x==1880)
    # -- kitchen: she cooks for one
    m.push(1216,-1130,0,0)                                                  # the range in the west wall
    for s in(-1,1): m.box(0,min(s*100,s*130),0,64,max(s*100,s*130),120,'tr_graystone',.8)
    m.box(0,-140,120,74,140,140,'tr_flag',.7); m.hull([(0,s*134,140) for s in(-1,1)]+[(66,s*134,140) for s in(-1,1)]+[(0,s*50,272) for s in(-1,1)]+[(34,s*50,272) for s in(-1,1)],'tr_graystone',.8); m.box(0,-100,0,50,100,7,'tr_coals',.4); m.beam((30,-100,96),(30,100,96),5,5,I,.4); pop(m)
    m.ent('misc_model',(1246,-1130,16),yaw=0,model='models/prop_cauldron.glb',scale=1.5); m.light((1290,-1130,54),340,'1 0.52 0.22',1.); m.dlight((1300,-1130,60),380,'1 0.52 0.22',style=1)
    table(m,1420,-1210,1640,-1120,0,36,'dlv_wood1c'); table(m,1420,-1000,1640,-930,0,36,'dlv_wood1c'); m.box(1730,-1200,0,1758,-900,40,W,.5); m.box(1734,-1200,84,1758,-900,88,W,.5); m.box(1734,-1200,124,1758,-900,128,W,.5)
    for i in range(16):
        z=[40,88,128][i%3]; y=-1190+i*18.5; mm=[BR,'tr_terra','tr_graystone',I][i%4]; h=r.uniform(8,18); m.cyl(1747,y,z,z+h,5+h*.12,7,7,mm,.3)
    for i in range(9): x=1440+i*24; m.beam((x,-1165,176),(x,-1165,140-i%3*8),1.6,1.6,I,.3); m.cyl(x,-1165,128-i%3*8,140-i%3*8,[11,8,13][i%3],[9,7,11][i%3],8,[BR,I][i%2],.3)
    m.beam((1424,-1165,178),(1650,-1165,178),6,6,W,.4); [m.beam((x,-1165,178),(x,-1165,272),3,3,I,.3) for x in(1440,1630)]
    for x,y,mm in((1460,-1160,'tr_terra'),(1500,-1180,'tr_leaf'),(1524,-1150,'tr_clothr'),(1450,-970,'tr_terra'),(1580,-960,'tr_bark')): m.rock((x,y,40),7,mm,.3,10,jit=0)
    m.cyl(1560,-1165,36,37.5,9,11,10,'tr_marblef',.3); note(m,1600,-1168,36,'castle_menu',10); bcandle(m,1478,-1140,36,9); m.light((1530,-1165,90),200,CAN,1.3); m.light((1530,-960,120),190,CAN,1.3); bcandle(m,1620,-950,36,9)
    for x,y in((1250,-860),(1284,-840),(1722,-830)): m.ent('misc_barrel',(x,y,4),angle=int(r.integers(0,360)))
    for x,y,a in((1250,-1310,0),(1300,-1318,70),(1690,-1310,20)): m.ent('misc_model',(x,y,0),yaw=a,model='models/prop_crate.glb')
    for x in(1330,1480,1630): m.beam((x,-1344,258),(x,-800,258),22,22,W,.7)
    doorframe(D,1408,-1344,0,128,160,'y','tr_flag',30); doorframe(D,1760,-1328,0,96,144,'x',W,24)
def cellars(D):
    m=D.m; r=m.r; f=-320
    for y in(-1500,-1760): z=D.at(1408,y)[0]; D.rib(1344,1472,y,z-16,170,12,20,GB); D.torch(1344 if y==-1500 else 1472,y-70,z+80,0 if y==-1500 else 180,240,CAN,190,dl=y==-1500)
    # -- wine cellar: vaults, casks as big as a coach
    for x in(1290,1456,1622):
        for y in(-2140,-2400) if x!=1456 else(): gcol(m,x,y,f,150,20,GB,G,0)
    for y in(-2140,-2400):
        for a,b in((1088,1270),(1310,1602),(1642,1824)): parch(m,a,b,y-12,y+12,f+96,G,12,4,.62 if b-a>200 else .66,f+224,GB)
    m.push(0,0,0,0)
    for i,y in enumerate((-2060,-2270,-2480)): cask(m,1764,y,f,180,46,110); 
    for y in(-2230,-2360,-2490): cask(m,1142,y,f,0,40,100)
    pop(m)
    cask(m,1210,-2510,f,90,40,90)
    c=f+84
    for k in range(10):                                                    # staves round an empty middle
        t0,t1=[2*math.pi*(k+e)/10+math.pi/10 for e in(0,1)]; m.hull([(1456+R*math.cos(t),y,c+R*math.sin(t)) for t in(t0,t1) for R in(72,82) for y in(-2558,-2446)],'tr_boards',.5,axis=(0,1,0)); [m.hull([(1456+R*math.cos(t),y,c+R*math.sin(t)) for t in(t0,t1) for R in(81,85) for y in(q-4,q+4)],I,.4,axis=(-math.sin((t0+t1)/2),0,math.cos((t0+t1)/2))) for q in(-2536,-2466)]
    m.box(1412,-2560,f+4,1500,-2446,f+24,'tr_boards',.5); [m.box(1418,y0_,f,1494,y1_,f+12,W,.5) for y0_,y1_ in((-2438,-2412),(-2592,-2560))]; m.box(1370,-2562,f,1408,-2552,f+170,GB,.8); m.box(1504,-2562,f,1542,-2552,f+170,GB,.8); m.box(1408,-2562,f+128,1504,-2552,f+170,GB,.8)
    m.group('func_rotate',0,spawnflags='10',speed='60',rotate_distance='-105',wait='240',targetname='sec_cask',_minlight=14); m.box(1531,-2444,c-4,1539,-2436,c+4,'origin'); m.beam((1456,-2445,c),(1456,-2439,c),148,148,'tr_boards',.5,round_=10); m.beam((1384,-2437,c+26),(1528,-2437,c+26),13,3,I,.4); m.beam((1384,-2437,c-26),(1528,-2437,c-26),13,3,I,.4); m.group('func_detail')
    lever(m,'sec_cask','^3The head of the great barrel swings open. It never held any wine.'); m.beam((1566,-2440,f+44),(1566,-2424,f+44),6,6,BR,.3,round_=6); m.beam((1566,-2424,f+38),(1566,-2424,f+58),5,5,BR,.3,round_=5); m.group('func_detail'); m.box(1554,-2470,f,1578,-2440,f+60,W,.5); m.light((1456,-2390,f+120),190,CAN,1.3)
    table(m,1380,-2300,1500,-2240,f,32); note(m,1430,-2268,f+32,'castle_wine',20); [m.cyl(1460+q*9,-2262+q*7,f+32,f+46,3,1.6,6,['tr_leaf','tr_iron'][q%2],.3) for q in range(3)]; bcandle(m,1400,-2284,f+32,10); m.light((1440,-2270,f+110),280,CAN,1.1); m.dlight((1440,-2270,f+100),300,CAN,style=1)
    for x,y in((1130,-2020),(1790,-2160),(1600,-2030)): cset(m,x,y,f,3,10,120)
    for x,y in((1200,-2280),(1710,-2270),(1220,-2060),(1560,-2060),(1300,-2470),(1640,-2470)): m.light((x,y,f+140),260,CAN,1.1)
    D.torch(1824,-2380,f+110,180,280,CAN,220,dl=True); D.torch(1300,-1984,f+110,-90,0,CAN,220,dl=False)
    for x,y in((1626,-2490),(1650,-2516),(1110,-2130)): m.ent('misc_barrel',(x,y,f+4),angle=int(r.integers(0,360)))
    web(m,1090,-1988,f+222,-math.pi/2,130); web(m,1822,-2556,f+222,math.pi,120); doorframe(D,1088,-2048,f,128,160,'x',G,30); doorframe(D,1408,-1984,f,128,160,'y',G,24)
    # -- loading room: boxes of earth with addresses on them
    for x,y,a,s in((1310,-2760,0,0),(1320,-2850,4,0),(1318,-2806,2,40),(1700,-2790,90,0),(1560,-2990,10,0),(1440,-2985,-5,0),(1500,-2988,3,42)):
        with m.push(x,y,f+s,a): m.box(-46,-22,0,46,22,38,'tr_deadplank',.6); m.box(-48,-24,34,48,24,40,'tr_deadplank',.6) if s or x!=1700 else m.box(-42,-19,37.5,42,19,38.6,'dirt',.5); [m.box(q-4,-24,0,q+4,24,41,'tr_boards',.4) for q in(-34,34)]
    table(m,1440,-2850,1540,-2800,f,32); note(m,1490,-2826,f+32,'castle_boxes',-10); bcandle(m,1456,-2812,f+32,9); m.light((1490,-2820,f+110),360,CAN,1.); m.dlight((1490,-2820,f+100),300,CAN); chest(D,1720,-3000,130); rockslide(m,1280,-3010,f,46,9,'tr_cliff'); m.light((1650,-2960,f+120),180,MOON,1.2); m.light((1330,-2900,f+130),170,CAN,1.3)
    m.box(1246,-2960,f,1252,-2880,f+110,'tr_deadplank',.8)
    # -- crypts: skulls to the ceiling
    for x in(330,726):
        for y in(-1590,-1808,-2026): gcol(m,x,y,f,190,22,GB,G,0)
    for y in(-1590,-1808,-2026):
        for a,b in((128,310),(350,706),(746,928)): parch(m,a,b,y-12,y+12,f+128,G,12,4,.62 if b-a>200 else .66,f+256,GB)
    for x,y,a,o in((528,-1500,0,0),(528,-1700,0,1),(528,-1920,0,0),(830,-1480,90,1),(230,-2130,90,0),(830,-1900,90,0)): coffin(m,x,y,f,a,GB,G,bool(o),1.1)
    for x,y in((170,-1700),(880,-1700),(180,-2010),(660,-2180),(400,-1420)): bones(m,x,y,f,3,34)
    for x,y in((528,-1600),(528,-1810)): cset(m,x,y,f,6,22,230)
    for x,y in((230,-1590),(830,-1590),(230,-1930),(830,-2030),(528,-2140),(528,-1430)): m.light((x,y,f+130),280,'0.42 0.86 0.72',1.15)
    m.dlight((528,-1700,f+100),320,CAN,style=1); m.dlight((240,-2000,f+90),260,'0.26 0.55 0.46'); D.torch(128,-1450,f+100,0,240,CAN,200,dl=False); D.torch(928,-1760,f+100,180,240,CAN,200,dl=False)
    m.box(906,-2160,f+30,926,-2060,f+120,'tr_flag',.7) if 0 else None; m.hull([(440,-2238,f+60),(584,-2238,f+60),(440,-2230,f+60),(584,-2230,f+60),(440,-2238,f+140),(584,-2238,f+140),(440,-2234,f+140),(584,-2234,f+140)],'tr_flag',.7) if 0 else None
    m.bev(330,-2214,f,420,-2186,f+78,'tr_flag',3,.7); note(m,374,-2180,f+50,'castle_ossuary',90); web(m,130,-1378,f+254,0,130); web(m,926,-2238,f+254,math.pi,150); web(m,130,-2238,f+254,math.pi/2,120); doorframe(D,512,-2240,f,128,160,'y',G,30); doorframe(D,928,-2048,f,128,160,'x',G,24); doorframe(D,272,-1376,f,96,144,'y',G,24); doorframe(D,128,-1872,f,96,144,'x',G,24)
    secret(m,'sec_crypt',(0,0,140),'^3A wall of bones lifts without a sound.'); m.box(224,-1384,f,320,-1376,f+144,OS,1.); m.group('func_detail'); lever(m,'sec_crypt'); m.dome(342,-1392,f+62,9,14,'tr_marble',8,3); m.group('func_detail'); m.box(328,-1390,f+50,356,-1376,f+62,G,.6); lever(m,'sec_crypt'); m.beam((314,-1350,f+60),(302,-1346,f+78),5,5,I,.4); m.dome(300,-1346,f+76,5,6,BR,6,2); m.group('func_detail')
    # -- prison
    for x in(-440,-240):
        m.box(x-10,-2080,f,x+10,-1940,f+176,GB,1.); m.box(x-10,-1804,f,x+10,-1664,f+176,GB,1.)
    for i,(a,b) in enumerate(((-608,-450),(-430,-250),(-230,0))):
        for y in(-1940,-1804):
            if (i,y)==(2,-1804): bars(m,a,y,b-92,y,f,176); m.box(b-92,y-5,f+128,b,y+5,f+176,GB,.8); doorleaf(m,b-92,y,f,100,70,126,'tr_irondoor')
            elif (i,y)==(0,-1940): bars(m,a+64,y,b,y,f,176); m.box(a,y-5,f+120,a+64,y+5,f+176,GB,.8)
            else: bars(m,a,y,b,y,f,176)
    # Renfield's: the only tidy cell; he is in there because he likes it
    m.box(-590,-2070,f,-500,-2030,f+16,'tr_boards',.5); m.box(-588,-2068,f+16,-502,-2032,f+20,'tr_clothc',.5); m.box(-470,-2060,f,-452,-2010,f+30,W,.4); quad(m,-606,-1990,f+50,44,44,0,'tr_gothbooks',0,0) if 0 else None; note(m,-461,-2036,f+30,'castle_renfield',90); bcandle(m,-461,-2054,f+30,7); m.light((-500,-2020,f+110),260,CAN,1.1); m.cyl(-560,-1965,f,f+8,9,11,8,'tr_marblef',.3)
    m.ent('set_npc',(-530,-1994,f+8),yaw=80,netname='Renfield',model='models/renfield_m.glb',type=0); m.dlight((-520,-1980,f+90),240,CAN,style=1)
    for x,y in((-340,-2020),(-120,-1720)): bones(m,x,y,f,2,24)
    m.ent('misc_model',(-340,-1690,f),yaw=-90,model='models/dusk_skel_sit.glb',scale=1); m.ent('misc_model',(-300,-1872,f+92),yaw=20,model='models/dusk_cage.glb',scale=1); m.beam((-300,-1872,f+172),(-300,-1872,f+176),3,3,I,.3)
    m.light((-300,-1872,f+130),300,MOON,1.); m.light((-120,-1990,f+120),220,MOON,1.2); m.light((-120,-1740,f+120),240,CAN,1.2); m.light((-340,-1740,f+120),220,MOON,1.2); m.light((-520,-1740,f+120),200,MOON,1.2); m.light((-340,-2010,f+120),200,MOON,1.2); D.torch(0,-1850,f+90,180,240,CAN,190,dl=False); D.torch(-608,-1872,f+96,0,240,CAN,170,dl=False); doorframe(D,0,-1872,f,96,144,'x',G,24); chest(D,-60,-1700,-100)
def lab(D):
    m=D.m; r=m.r; f=-448; cx,cy=560,-2944
    D.torch(448,-2360,D.at(512,-2360)[0]+90,0,220,GREEN,180,dl=False)
    for i in range(8):
        a=math.pi*(i+.5)/4; x,y=cx+math.cos(a)*400,cy+math.sin(a)*370
        if D.isopen(x,y): gcol(m,x,y,f,360,26,GB,G,0); m.box(x-34,y-34,f+360,x+34,y+34,f+448,GB,.9)
    m.tube(cx,cy,f+380,f+410,390,360,8,I,.8,a0=0); m.cyl(cx,cy,f+440,f+447,150,150,12,{'bot':('tr_duskblue','fit'),'side':I}); winbeam(m,(cx,cy,f+430),0,-89,'tr_winproj',500,'0.6 0.7 1',34); m.light((cx,cy,f+330),380,COLD,.9)
    # the slab, empty: it has got up
    m.bev(cx-86,cy-44,f,cx+86,cy+44,f+10,I,2,.6); m.box(cx-14,cy-30,f+10,cx+14,cy+30,f+36,'tr_fplate',.6); m.hull([(cx-80,cy+s*34,f+36+q) for s in(-1,1) for q in(0,7)]+[(cx+80,cy+s*34,f+44+q) for s in(-1,1) for q in(0,7)],'tr_marble',.5); m.hull([(cx-60,cy-37,f+43),(cx+30,cy-37,f+49),(cx-60,cy+37,f+43),(cx+30,cy+37,f+49),(cx-60,cy-37,f+45),(cx+30,cy-37,f+51),(cx-60,cy+37,f+45),(cx+30,cy+37,f+51)],'tr_clothc',.5)
    for s in(-1,1): m.beam((cx+s*110,cy-90,f),(cx+s*110,cy-90,f+260),12,12,BR,.5,round_=8); m.dome(cx+s*110,cy-90,f+262,26,26,BR,10,3); m.dome(cx+s*110,cy-90,f+262,26,-26,BR,10,3); [m.cyl(cx+s*110,cy-90,f+90+q*30,f+100+q*30,22,22,10,'tr_marble',.4) for q in range(4)]; m.light((cx+s*110,cy-130,f+270),200,COLD,1.1)
    chain(m,cx-60,cy,f+190,f+400,3); chain(m,cx+60,cy,f+190,f+400,3)
    # glass tanks with green light in them
    for x,y in((150,-2790),(130,-2944),(150,-3100)):
        m.cyl(x,y,f,f+16,44,42,10,BR,.6); m.cyl(x,y,f+16,f+150,34,34,10,'tr_crystal',.7); m.cyl(x,y,f+150,f+168,40,44,10,BR,.6); m.beam((x,y,f+168),(x,y,f+280),14,14,BR,.5,round_=6); m.beam((x,y,f+280),(80,y,f+280),14,14,BR,.5,round_=6); m.light((x+64,y,f+90),260,GREEN,1.1)
    m.dlight((210,-2944,f+90),380,'0.20 0.62 0.28',style=1)
    # benches with flasks
    def flask(x,y,z,k):
        q=[('tr_crystal',GREEN),('tr_clothr',BLOOD),('tr_gold',CAN),('tr_crystal',MOON)][k%4]; m.cyl(x,y,z,z+7,3,8,7,q[0],.3); m.cyl(x,y,z+7,z+12,8,3,7,'tr_marble',.3); m.cyl(x,y,z+12,z+20,2.4,2.8,6,'tr_marble',.3)
    for (x0,y0,x1,y1) in((850,-3150,900,-2760),(420,-3360,740,-3316)):
        table(m,x0,y0,x1,y1,f,36,'tr_graystone')
        for k in range(9): t=(k+.5)/9; flask(x0+(x1-x0)*(t if x1-x0>100 else .5),y0+(y1-y0)*(t if y1-y0>100 else .5),f+36,k)
        m.light(((x0+x1)/2-(40 if x0>800 else 0),(y0+y1)/2+(40 if x0<800 else 0),f+80),280,GREEN if x0>800 else CAN,1.1)
    books(m,985,-2944,f,220,150,180); m.beam((860,-2960,f+80),(860,-2960,f+110),10,10,BR,.4,round_=8); note(m,870,-2900,f+36,'castle_lab',180,True); bcandle(m,872,-2870,f+36,9)
    # retort: a copper still with a coil
    m.cyl(880,-2640,f,f+22,34,30,10,GB,.6); m.dome(880,-2640,f+22,34,56,BR,10,4); m.beam((880,-2640,f+74),(820,-2620,f+110),12,12,BR,.4,round_=8,taper=.6); m.beam((820,-2620,f+110),(800,-2612,f+40),8,8,BR,.4,round_=6); m.cyl(798,-2610,f,f+38,18,20,8,W,.5); m.light((880,-2690,f+40),200,'1 0.5 0.2',1.3); m.box(862,-2664,f+4,898,-2658,f+18,'tr_coals',.3)
    for x,y in((280,-2620),(300,-3280)): bones(m,x,y,f,4,40)
    m.ent('misc_model',(820,-3290,f),yaw=110,model='models/dusk_skel_sit.glb',scale=1); [(m.ent('misc_model',(x,y,f+200),yaw=x,model='models/dusk_cage.glb',scale=1.15),m.beam((x,y,f+292),(x,y,f+448),3,3,I,.3)) for x,y in((330,-2700),(800,-2600))]
    for x,y,a in((260,-3250,20),(700,-2620,90)): m.bev(x-60,y-24,f,x+60,y+24,f+32,'tr_deadplank',2,.6); m.hull([(x-52,y-20,f+32),(x+52,y-20,f+32),(x-52,y+20,f+32),(x+52,y+20,f+32),(x-40,y,f+44),(x+44,y,f+40)],'tr_clothc',.5)
    [m.light((x,y,f+240),240,COLD if y<-2900 else GREEN,1.1) for x,y in((300,-2720),(820,-2760),(300,-3200),(800,-3180))]; m.dlight((cx,cy-40,f+150),420,'0.42 0.50 0.75',style=1); chest(D,960,-3130,170); chest(D,200,-3240,40); doorframe(D,512,-2496,f,128,160,'y',G,24)
def chapelwing(D):
    m=D.m; r=m.r
    # -- cloister: moon through pointed openings on the south side, a dead garden painted behind them
    doorframe(D,2656,-832,0,128,192,'y',T,30); doorframe(D,3008,-1152,0,128,192,'y',T,44)
    for i in range(6):
        x=2416+i*132
        if abs(x-3008)<110: continue
        m.box(x-44,-1151,60,x+44,-1149,210,{'side':('tr_duskblue',{'at':(x-128,-1149,268),'u':(1,0,0),'su':3.2,'sv':1.6})},1.); m.box(x-52,-1152,46,x+52,-1130,60,T,.6); parch(m,x-44,x+44,-1152,-1132,120,T,9,3,1.); [m.box(min(x+s*44,x+s*53),-1152,60,max(x+s*44,x+s*53),-1132,120,T,.6) for s in(-1,1)]; m.box(x-2,-1148,60,x+2,-1140,200,G,.5)
        winbeam(m,(x,-1146,170),90,-34,'tr_winproj',330,'0.55 0.64 1',46); m.light((x,-1090,130),170,MOON,1.2)
    for x in(2440,2560,2760,2880): parch_y(m,x,-1152,-832,150,256); 
    for x in(2480,2930): D.torch(x,-832,104,-90,300,CAN,220,dl=x==2480)
    carpet(m,2352,-1024,3120,-960,0,'x'); m.ent('dusk_watcher',(3106,-990,0),yaw=180,model='models/dusk_st_angel.glb',scale=1.1); m.dlight((2800,-1060,120),300,'0.30 0.38 0.80'); D.torch(3136,-900,100,180,0,CAN,200,dl=False)
    # -- chapel
    cx=3008; ys=[-1344,-1536,-1728,-1920,-2112,-2304]; q=236
    for s in(-1,1):
        for y in ys: gcol(m,cx+s*q,y,0,232,20,G,T,4)
        for a,b in zip([-1216]+ys,ys+[-2592]): m.push(cx+s*q,0,0,90); parch(m,min(a,b)+(20 if b!=-2592 else 0),max(a,b)-(20 if a!=-1216 else 0),-17,17,226,T,12,4,.9 if abs(a-b)<200 else .62,440,G); pop(m)
        m.box(min(cx+s*(q-17),cx+s*(q+17)),-2592,440,max(cx+s*(q-17),cx+s*(q+17)),-1216,704,G,1.); m.box(min(cx+s*(q+17),cx+s*416),-2592,424,max(cx+s*(q+17),cx+s*416),-1216,440,G,1.)
        m.box(min(cx+s*(q-17),cx+s*(q-24)),-2592,436,max(cx+s*(q-17),cx+s*(q-24)),-1216,456,T,.6)
        for a,b in zip(ys,ys[1:]): y=(a+b)/2; win(D,cx+s*(q-18),y,470,78,170,90+s*90,0,frame=False); win(D,cx+s*414,y,110,92,250,90+s*90,0); m.light((cx+s*360,y,220),240,MOON if s>0 else VIO,1.15)
        for y in ys[1::2]: winbeam(m,(cx+s*400,y+96,250),90+s*90,-36,'tr_winproj',620,'0.72 0.62 1',44)
        for y in ys: m.push(cx+s*(q-17),y,0,0); m.box(min(0,-s*12),-8,232,max(0,-s*12),8,470,G,.7); pop(m)
        candelabrum(D,cx+s*150,-2330,0,86,260,BLOOD,300 if s>0 else 0,'tr_clothr'); candelabrum(D,cx+s*196,-1500,0,82,200,'1 0.40 0.22',0,'tr_clothr')
    for a,b in zip(ys[:-1]+[ys[-1]],ys[1:]+[-2592]): pass
    # nave vault and ribs
    pvault(m,cx-q+17,cx+q-17,-2592,-1216,478,704,G,5,.62,1.2)
    for y in ys+[-2560,-1240]: parch(m,cx-q+17,cx+q-17,y-10,y+10,470,T,16,5,.60)
    # sanctuary: the great rose, windows either side, the altar
    m.box(cx-170,-2591,300,cx+170,-2587,640,{'side':('tr_gothrose','fit')},1.); winbeam(m,(cx,-2578,470),90,-30,'tr_roseproj',1750,'1 0.72 0.80',44); m.light((cx,-2520,470),420,'0.78 0.50 1',.85)
    for s in(-1,1): win(D,cx+s*330,-2590,120,104,270,90,240,VIO)
    m.box(cx-150,-2590,0,cx+150,-2584,280,{'side':('tr_gothdrape',{'at':(cx-150,-2584,280),'su':1.6,'sv':280/128})},.6); quad(m,cx,-2583,110,130,170,90,'tr_dragonban',0,0,1)
    m.box(cx-64,-2592,-4,cx+64,-2528,0,{'top':BM,'side':G,'bot':G},.7)
    secret(m,'sec_altar',(190,0,0),'^3The altar slides aside. Under it is a stair, and cold air.',50); m.box(cx-64,-2528,-10,cx+64,-2368,1.5,{'top':BM,'side':G,'bot':G},.7); m.bev(cx-56,-2470,1.5,cx+56,-2412,8,BM,2,.5); m.box(cx-46,-2462,8,cx+46,-2420,40,{'side':(T,1.),'top':BM},1.); m.bev(cx-54,-2468,40,cx+54,-2414,47,BM,2,.5)
    for x in(-40,-26,26,40): bcandle(m,cx+x,-2456,47,13+abs(x)%5,2.4,'tr_clothr')
    m.box(cx-3,-2458,47,cx+3,-2452,92,BR,.3); m.box(cx-15,-2458,72,cx+15,-2452,78,BR,.3); m.group('func_detail')
    for q in(-84,84): m.cyl(cx+q,-2344,0,44,3,3,5,I,.3); m.cyl(cx+q,-2344,44,47,9,10,6,BR,.3); bcandle(m,cx+q,-2344,47,24,3.6,'tr_clothr'); m.light((cx+q,-2344,96),130,BLOOD,1.4)
    lever(m,'sec_altar'); m.cyl(cx,-2344,0,44,3,3,5,I,.3); m.cyl(cx,-2344,44,47,9,10,6,BR,.3); m.cyl(cx,-2344,47,78,3.6,3.6,6,'tr_clothr',.3); m.group('func_detail'); m.light((cx,-2400,100),230,BLOOD,1.2); m.dlight((cx,-2390,90),320,'0.85 0.16 0.12',style=1)
    carpet(m,cx-52,-2366,cx+52,-1216,0,'y'); 
    # pews
    for k,y in enumerate(range(-2180,-1560,88)):
        for s in(-1,1): pew(m,cx+s*122,y,0,-90,118,r.random()<.22)
    # lectern
    m.cyl(cx-150,-2230,0,5,14,12,8,W,.4); m.cyl(cx-150,-2230,5,40,4,4,6,W,.4); m.hull([(cx-166,-2242,40),(cx-134,-2242,40),(cx-166,-2218,48),(cx-134,-2218,48),(cx-166,-2242,44),(cx-134,-2242,44),(cx-166,-2218,52),(cx-134,-2218,52)],W,.4); note(m,cx-150,-2230,49,'castle_chapel',90,True)
    # the organ over the door
    m.box(cx-q+17,-1376,222,cx+q-17,-1216,240,{'top':'dlv_wood1c','side':T,'bot':W},.7); rail(m,'chap',(cx-q+17,-1372),(cx+q-17,-1372),240); [gcol(m,cx+s*150,-1366,0,222,12,shafts=0) for s in(-1,1)]
    m.box(cx-190,-1262,240,cx+190,-1217,664,{'side':('tr_organpipes','fit'),'top':W},.8); m.box(cx-44,-1300,240,cx+44,-1262,282,W,.5); m.hull([(cx-42,-1316,278),(cx+42,-1316,278),(cx-42,-1300,284),(cx+42,-1300,284),(cx-42,-1316,274),(cx+42,-1316,274),(cx-42,-1300,274),(cx+42,-1300,274)],'tr_marble',.3); m.box(cx-34,-1344,240,cx+34,-1330,260,W,.4); [bcandle(m,cx+s*50,-1290,282,10,2.4,'tr_clothr') for s in(-1,1)]; m.light((cx,-1340,330),300,CAN,1.); m.box(cx+s_(1)*0-1,-1218,240,cx,-1217,241,G)
    stairs_(m,[(cx-q-100,-1740+k*26) for k in range(16)],84,0,16,G,None,0); m.box(cx-q-142,-1350,222,cx-q+17,-1216,240,{'top':'dlv_wood1c','side':T,'bot':W},.7); m.hull([(cx-q-146,y,z+o) for y,z in((-1740,14),(-1350,254)) for o in(0,34)]+[(cx-q-140,y,z+o) for y,z in((-1740,14),(-1350,254)) for o in(0,34)],W,.5) if 0 else None; chest(D,cx-150,-1300,-90,z=240)
    web(m,2594,-1218,422,-math.pi/2,130); web(m,3422,-2590,422,math.pi,140); doorframe(D,3424,-2320,0,96,144,'x',T,24)
    chandelier(D,cx,-1828,300,690,110,12,380,360,I,2,'1 0.50 0.26')
    # -- secret 6: the brides' crypt
    f=-192; [coffin(m,2880+i*128,-3010,f,0,BM,G,i!=1,1.) for i in range(3)]; quad(m,2880,-3102,f+70,70,34,90,BR,0,0,1) if 0 else None
    for i in range(3): m.box(2866+i*128,-3104,f+70,2894+i*128,-3101,f+84,BR,.4)
    note(m,3080,-2944,f+40,'castle_brides',90); chest(D,2800,-2790,-30); cset(m,2820,-3060,f,6,20,200,BLOOD,'tr_clothr'); cset(m,3200,-2820,f,6,20,200,BLOOD,'tr_clothr'); m.light((3008,-2900,f+130),260,VIO,1.1); m.dlight((3008,-2960,f+90),280,'0.75 0.16 0.14'); m.light((3008,-2680,-100),150,BLOOD,1.3); m.light((3008,-2520,-40),110,BLOOD,1.5)
    for y in(-2300,-2000,-1700): m.light((3552,y,130),170,CAN,1.2)
    D.torch(3488,-2150,96,0,240,CAN,200,dl=True); carpet(m,3520,-2500,3584,-1550,0,'y'); D.torch(3488,-1650,96,0,0,CAN,180,dl=False)
    # -- the three rooms
    bed(m,3830,-2440,0,180,70,100,'tr_clothr',100,'tr_gothdrape'); m.box(3684,-2524,0,3966,-2520,170,{'side':('tr_gothdrape',{'at':(3684,-2520,170),'su':1.2,'sv':170/128})},.5); table(m,3700,-2300,3760,-2260,0,30); m.tube(3730,-2280,30,38,9,7,8,'tr_gold',.2); [m.cyl(3730+math.cos(a)*8,-2280+math.sin(a)*8,38,46,2,.2,4,'tr_gold',.2) for a in np.arange(0,6.28,.785)]; note(m,3708,-2286,30,'castle_ilona',30); quad(m,3966,-2330,60,80,120,180,'tr_mirror',0,0,1); m.light((3800,-2400,130),240,'1 0.55 0.32',1.1); m.dlight((3790,-2380,110),240,CAN,style=1); quad(m,3860,-2242,60,90,90,-90,'tr_gothport',1,1); bcandle(m,3750,-2294,30,9)
    bed(m,3840,-2100,0,180,66,96,'tr_clothb',90,'tr_clothb'); m.cyl(3740,-1980,0,28,4,5,6,W,.4); m.cyl(3740,-1980,28,32,28,28,12,{'top':'tr_clothb','side':W},.5); [m.box(3740+x-3,-1980+y-4.4,32,3740+x+3,-1980+y+4.4,32.6,'tr_plaster',.2) for x,y in((-12,2),(-4,-9),(6,4),(14,-6),(0,14))]; note(m,3724,-1968,32.6,'castle_mircalla',40); gothchair(m,3696,-1980,0,0,60); gothchair(m,3784,-1960,0,190,60); m.light((3780,-2030,130),230,CAN,1.1); quad(m,3966,-1990,60,80,120,180,'tr_mirror',0,0,1); bcandle(m,3748,-1994,32,9); chest(D,3930,-1920,-160)
    # Verena: the third room is small and plain, a smith's daughter's; the ribbon lies on the bed
    m.box(3870,-1820,0,3950,-1720,18,W,.5); m.bev(3872,-1818,18,3948,-1722,26,'tr_clothc',2,.5); m.bev(3884,-1746,25,3936,-1726,31,'tr_plaster',2,.3)
    for a,b in(((3890,-1790),(3900,-1782)),((3900,-1782),(3912,-1788)),((3912,-1788),(3922,-1778)),((3922,-1778),(3934,-1786))): m.beam((*a,26.6),(*b,26.6),5,.8,'tr_carpetred' if 0 else 'tr_clothr',.2)
    table(m,3690,-1816,3770,-1776,0,30); note(m,3716,-1796,30,'castle_verena',0); bcandle(m,3754,-1806,30,8); m.box(3772,-1660,0,3800,-1600,26,'tr_boards',.5); gothchair(m,3730,-1756,0,-90,50,W); win(D,3966,-1640,50,70,120,180,190,MOON,(380,-34),tex='tr_gothwin'); m.light((3760,-1720,120),200,CAN,1.2); m.dlight((3760,-1730,100),220,CAN,style=1); m.prop('prop_anvil',(3710,-1570,0),40); m.beam((3716,-1590,26),(3738,-1562,28),3,3,'tr_logs',.2)
    for y in(-2384,-2032,-1680): doorframe(D,3648,y,0,96,128,'x',W,20)
def s_(x): return x
def parch_y(m,x,y0,y1,zs,top,mat=T,th=12): m.push(x,0,0,90); parch(m,y0+14,y1-14,-9,9,zs,mat,th,4,.60,top,G); [m.box(min(a,b),-9,0,max(a,b),9,zs,G,.7) for a,b in((y0,y0+14),(y1-14,y1))]; pop(m)
def library(D):
    m=D.m; r=m.r
    # -- gallery of portraits: one frame is empty
    doorframe(D,2400,832,0,128,176,'y',T,24); doorframe(D,2560,1440,0,128,176,'x',W,40); carpet(m,2392,846,2472,1580,0,'y')
    for i,y in enumerate((902,1010,1118,1226,1334)):
        for s in(-1,1):
            x=2338 if s<0 else 2526; k=(i*3+(s>0))%4
            if (s,i)==(1,4): continue
            quad(m,x,y,84,92,92,0 if s<0 else 180,'tr_gothport',k%2,k//2); m.box(min(x,x-s*3),y-20,70,max(x,x-s*3),y+20,78,BR,.3)
        if i%2==0: bracket(D,2338,y+54,104,0,dl=280 if i==2 else 0); bracket(D,2526,y+54,104,180)
    m.push(2432,1598,0,-90)                                                  # the empty one, at the far end
    for a,b,c,d in((-70,-58,40,200),(58,70,40,200),(-70,70,190,202),(-70,70,40,52)): m.box(0,a,c,5,b,d,'tr_gold',.5)
    m.box(0,-58,52,1.5,58,190,'tr_clothc',.8); m.box(0,-24,24,3,24,34,BR,.3); pop(m); note(m,2432,1584,30,'castle_portraits',90); m.light((2432,1540,150),260,MOON,1.1); m.ent('dusk_eyes',(2340.6,902,84+92-34),yaw=0,scale=92)
    m.group('func_rotate',0,spawnflags='10',speed='60',rotate_distance='100',wait='240',targetname='sec_port',_minlight=14); m.box(2334,1534,24,2342,1542,150,'origin'); m.push(2338,1488,0,0); quad(m,-1,0,12,96,124,0,'tr_gothport',1,0,2,4); pop(m); m.group('func_detail')
    m.box(2328,1440,0,2336,1536,12,W,.5); lever(m,'sec_port','^3The frame without any dust swings open like a door.'); m.box(2336,1556,96,2346,1566,104,BR,.3); m.cyl(2341,1561,104,112,3,3,5,BR,.3); m.group('func_detail'); m.light((2360,1520,140),170,CAN,1.3)
    # secret 2
    m.light((2120,1500,130),330,CAN,1.); m.dlight((2160,1480,60),240,CAN,style=1); chest(D,2030,1560,-60); m.push(2100,1379,0,90); m.hull([(q+z*.0,s*50,z) for s in(-1,1) for q,z in((0,100),(3,100),(24,0),(27,0))],'tr_deadplank',.5); [m.hull([(q+1,s*50+e,z) for e in(-4,4) for q,z in((0,102),(5,102),(24,0),(31,0))],'tr_gold',.4) for s in(-1,1)]; pop(m); note(m,2100,1430,1,'castle_portrait_back',90)
    for x,y,a in((2200,1570,-80),(2238,1420,170)): quad(m,x,y,0,80,80,a,'tr_gothport',(x//10)%2,1); 
    m.box(2000,1390,0,2050,1440,46,'tr_clothc',.6); table(m,2150,1470,2200,1510,0,28); bcandle(m,2170,1490,28,9); bcandle(m,2184,1498,28,6); web(m,1986,1378,158,0,90)
    # -- library: three floors of books round a well of moonlight
    x0,y0,x1,y1=2592,960,3552,1984; g=128
    def ring(z,gap_n,gap_s):
        for a,b in((x0,gap_n[0]),(gap_n[1],x1)): m.box(a,y1-g,z-16,b,y1,z,{'top':'dlv_wood1c','side':W,'bot':W},.7)
        for a,b in((x0,gap_s[0]),(gap_s[1],x1)): m.box(a,y0,z-16,b,y0+g,z,{'top':'dlv_wood1c','side':W,'bot':W},.7)
        for a,b in((x0,x0+g),(x1-g,x1)): m.box(a,y0+g,z-16,b,y1-g,z,{'top':'dlv_wood1c','side':W,'bot':W},.7)
        ix0,ix1,iy0,iy1=x0+g-4,x1-g+4,y0+g-4,y1-g+4
        for a,b in((ix0,ix0+350),(ix0+350,ix1-350),(ix1-350,ix1)): rail(m,'lib',(a,iy0),(b,iy0),z,38); rail(m,'lib',(a,iy1),(b,iy1),z,38)
        for a,b in((iy0,1470),(1470,iy1)): rail(m,'lib',(ix0,a),(ix0,b),z,38); rail(m,'lib',(ix1,a),(ix1,b),z,38)
        for (a,b),y in(((gap_n),y1-34),((gap_s),y0+34)):
            pass
    ring(224,(2960,3176),(2592,2592)); ring(448,(2592,2592),(2968,3184))
    posts=[(x,y) for x in(x0+g-10,2890,3254,x1-g+10) for y in(y0+g-10,y1-g+10)]+[(x,y) for x in(x0+g-10,x1-g+10) for y in(1300,1644)]
    for x,y in posts: [m.box(x-9,y-9,a,x+9,y+9,b,W,.6) for a,b in((0,208),(224,432),(448,690))]; m.box(x-13,y-13,690,x+13,y+13,708,W,.6)
    m.box(x0+g-22,y0+g-22,700,x1-g+22,y0+g+2,720,W,.8); m.box(x0+g-22,y1-g-2,700,x1-g+22,y1-g+22,720,W,.8); [m.box(a,y0+g,700,a+24,y1-g,720,W,.8) for a in(x0+g-22,x1-g-2)]
    # stairs along the walls
    stairs_(m,[(2728+32*k,y1-52) for k in range(15)],92,0,16,W,'dlv_wood1c',0); stairs_(m,[(3416-32*k,y0+52) for k in range(15)],92,224,16,W,'dlv_wood1c',None)
    m.box(2940,y1-104,224,2960,y1-100,262,W,.4) if 0 else None; rail(m,'lib',(2960,y1-104),(3172,y1-104),224,36); rail(m,'lib',(2972,y0+104),(3184,y0+104),448,36); rail(m,'lib',(2958,y1),(2958,y1-104),224,36,False); rail(m,'lib',(3186,y0+104),(3186,y0),448,36,False)
    # books
    def wall(a,b,y,z,ang,h=182):
        n=max(1,round((b-a)/170)); w=(b-a)/n
        for i in range(n): c=a+(i+.5)*w; books(m,*((c,y) if ang in(90,-90) else (y,c)),z,w-12,h,ang,24,True,i+z)
    for z in(0,224,448):
        wall(3190 if z==0 else 2592+30 if z==224 else 2640,3540 if z!=224 else 2950,y1,z,-90); z==224 and wall(3190,3540,y1,z,-90)
        wall(2610,3540 if z==0 else 2960,y0,z,90) if z!=448 else wall(2610,2960,y0,z,90); z==448 and wall(3200,3540,y0,z,90)
        wall(y0+34,1360,x0,z,0); wall(1520,y1-120,x0,z,0); z and wall(1366,1514,x0,z,0)
        wall(y0+34,1430,x1,z,180); wall(1546,y1-34,x1,z,180); 
    # secret 3: the bookcase in the middle of the east side, second floor
    m.group('func_rotate',0,spawnflags='10',speed='50',rotate_distance='-96',wait='240',targetname='sec_book',_minlight=14); m.box(3536,1434,230,3544,1442,390,'origin'); books(m,3552,1488,224,92,128,180,22,False,7); m.group('func_detail'); m.box(3530,1436,352,3552,1540,406,W,.6)
    lever(m,'sec_book','^3The red book is no book. The shelf behind it is a door.'); m.box(3514,1551,296,3529,1557,320,'tr_clothr',.2); m.group('func_detail')
    # what the moon does
    m.box(2912,1312,828,3232,1632,831,{'bot':('tr_duskblue',{'at':(2592,1632,828),'u':(1,0,0),'su':7.5,'sv':3.75}),'side':W},.8); [m.beam((2912,y,824),(3232,y,824),10,10,I,.5) for y in(1312,1392,1472,1552,1632)]; [m.beam((x,1312,822),(x,1632,822),10,10,I,.5) for x in(2912,2992,3072,3152,3232)]
    winbeam(m,(3072,1472,812),0,-89,'tr_roseproj',2600,'0.62 0.70 1',30); m.light((3072,1472,640),620,MOON,.75); m.light((3072,1472,300),420,MOON,.95); [m.light((x,y,z),260,CAN,1.05) for z in(120,340,560) for x,y in((2680,1160),(2680,1760),(3464,1160),(3464,1760))]; [m.light((x,y,z),230,CAN,1.1) for z in(120,340,560) for x,y in((3000,1040),(3000,1900))]; m.dlight((3072,1472,230),420,'0.28 0.34 0.72')
    # reading desks, globe, the Archivist's place
    for x,y,a in((2850,1300,0),(2850,1640,0),(3290,1300,0),(3290,1640,0)):
        table(m,x-60,y-26,x+60,y+26,0,32); bcandle(m,x,y,32,8); m.cyl(x,y,32,34,5,5,6,BR,.3); m.light((x,y,76),190,CAN,1.25); [m.box(x+q-9,y-12+q*.1,32,x+q+9,y+12+q*.1,32+h,'tr_clothr' if q>0 else 'tr_clothb',.3) for q,h in((-34,4),(30,6))]; gothchair(m,x,y-46,0,90,60); gothchair(m,x+8,y+48,0,-80,60)
    m.dlight((2850,1470,90),300,CAN,style=1)
    m.bev(3020,1690,0,3124,1770,14,W,3,.6); m.box(3030,1700,14,3114,1712,58,(P,.6),.6); m.box(3030,1712,50,3114,1742,56,W,.5); note(m,3072,1726,56,'castle_catalogue',90,True); bcandle(m,3098,1728,56,11); bcandle(m,3046,1728,56,8); m.light((3072,1690,100),240,CAN,1.2)
    for i in range(9): x=3000+(i%3)*44+r.uniform(-9,9); y=1580+(i//3)*22 if 0 else 1790+r.uniform(-14,14); h=r.uniform(10,46); [m.box(x-9+r.uniform(-2,2),y-7,z,x+9+r.uniform(-2,2),y+7,z+5,['tr_clothr','tr_clothb','tr_bark','tr_clothc'][int(r.integers(0,4))],.3) for z in np.arange(0,h,5.2)]
    m.cyl(2700,1470,0,4,16,14,8,W,.4); m.cyl(2700,1470,4,34,3,3,6,W,.4); m.rock((2700,1470,50),17,'tr_mosaic',.6,26,jit=0); m.tube(2700,1470,48,52,21,19,10,BR,.3)
    for x,y,z in((2760,1400,340),(3390,1560,560),(3000,1420,420),(3140,1540,300),(3240,1380,480),(2900,1560,520),(3080,1480,600),(3180,1440,380)):           # books that drift
        a=r.uniform(0,360); m.group('func_bob',0,height=str(int(r.integers(10,26))),count=str(round(r.uniform(6,11),1)),phase=str(round(r.random(),2)),spawnflags='4',_n=f'{x}',_minlight=12); m.push(x,y,z,a); [m.hull([(-11,s*.4,0),(11,s*.4,0),(-11,s*.4,3),(11,s*.4,3),(-11,s*13,5),(11,s*13,5),(-11,s*13,7),(11,s*13,7)],{'top':'tr_plaster','side':'tr_clothr','bot':['tr_clothr','tr_clothb'][x%20//10]},.3) for s in(-1,1)]; pop(m); m.group('func_detail')
    # a ladder on each side
    for x,y,z,a in((3360,y1-30,0,-90),(x1-30,1230,0,180)):
        with m.push(x,y,z,a): [m.beam((40,s*13,0),(4,s*13,170),4,4,W,.4) for s in(-1,1)]; [m.beam((40-36*t,-13,170*t),(40-36*t,13,170*t),3,3,W,.3) for t in np.arange(.1,1,.12)]
    for x,y in((2660,1420),(2660,1420)): pass
    for z in(224,448):
        for x,y,a in((x0+4,1440,0),(3072,y0+2,90),(3260 if z==224 else 3072,y1-2,-90)): m.light((x+(60 if a==0 else 0),y+(60 if a==90 else -60 if a==-90 else 0),z+110),300,CAN,1.)
        for x,y in((x0+g-10,1300),(x1-g+10,1644),(2890,y0+g-10),(3254,y1-g+10)): bcandle(m,x+(13 if x<3000 else -13),y,z+60,9,2.2); m.box(x+(9 if x<3000 else -17),y-4,z+57,x+(17 if x<3000 else -9),y+4,z+60,BR,.3); m.light((x+(34 if x<3000 else -34),y,z+90),250,CAN,1.1)
    [m.dlight(p,300,CAN,style=1) for p in((x1-100,1500,320),(x0+100,1440,540))]; table(m,2606,1410,2646,1470,448,32) if 0 else None
    m.box(3300,1954,448,3376,1982,480,W,.5); note(m,3338,1967,480,'castle_confession',-90,True); bcandle(m,3366,1970,480,9); chest(D,3500,1010,120,z=448); m.light((3440,1900,540),190,CAN,1.3)
    # -- the study
    f=224; m.box(3680,1360,f-1,3940,1620,f+.7,{'top':('tr_rug','fit'),'side':'tr_clothr'}); books(m,3808,1664,f,300,160,-90,24); books(m,3700,1312,f,140,160,90,24); m.light((3800,1500,f+150),270,CAN,1.05); m.dlight((3800,1490,f+100),300,CAN,style=1); doorframe(D,3584,1488,f,96,128,'x',W,20)
    m.cyl(3800,1490,f,f+26,5,6,6,W,.4); m.cyl(3800,1490,f+26,f+30,30,30,4,W,.5,a0=math.pi/4); m.box(3780,1470,f+30,3820,1510,f+32,'tr_marblef',.156*2); 
    for i,(x,y) in enumerate(((-15,-15),(-5,-15),(5,-10),(15,-15),(-10,-5),(0,0),(10,5),(-15,15),(-5,15),(5,10),(15,15),(12,-3))): m.cyl(3800+x,1490+y,f+32,f+37+i%3*2,2,1,5,'tr_plaster' if i%2 else I,.2)
    gothchair(m,3800,1436,f,90,84,BM,1.1); m.cyl(3800,1548,f,f+14,12,12,8,W,.4); m.cyl(3800,1548,f+14,f+20,15,15,8,'tr_clothr',.4)                         # his chair; and one without a back, for somebody without a head
    m.cyl(3800,1548,f+20,f+22,8,8,8,'tr_clothb',.3); note(m,3838,1520,f+1,'castle_chess',70); table(m,3930,1360,3980,1470,f,32); note(m,3955,1412,f+32,'castle_unsent',180); bcandle(m,3960,1446,f+32,9); m.light((3950,1420,f+80),170,CAN,1.3); quad(m,3998,1560,f+60,100,100,180,'tr_gothport',0,0); chest(D,3960,1630,-140); quad(m,3860,1314,f+60,96,96,90,'tr_gothport',0,1)
def lobby(D,x,y,f,yaw,lit=170):
    """a light in the bend of a passage"""
    bracket(D,x,y,f+84,yaw,lit)
def bracket(D,x,y,z,a,lit=170,dl=0,col=CAN):
    """two candles on an arm at the wall"""
    m=D.m
    with m.push(x,y,z,a): m.box(0,-5,-8,3,5,8,BR,.3); m.beam((2,0,0),(14,0,-2),3,3,BR,.3); m.box(12,-12,-3,16,12,0,BR,.3); [bcandle(m,14,s*9,0,8,2.2) for s in(-1,1)]
    c,q=math.cos(math.radians(a)),math.sin(math.radians(a)); m.light((x+c*34,y+q*34,z+30),lit,col,1.3); dl and m.dlight((x+c*30,y+q*30,z+26),dl,col,style=1)
def upstairs(D):
    m=D.m; r=m.r; f=224
    # -- music room
    doorframe(D,1648,800,f,96,144,'y',W,20); bracket(D,1456,766,f+90,-90); m.light((1650,740,f+100),170,CAN,1.3); doorframe(D,1216,944,f,96,128,'x',W,24); doorframe(D,1456,1216,f,96,160,'y',T,24); m.box(1290,840,f-1,1620,1140,f+.7,{'top':('tr_rug','fit'),'side':'tr_clothr'}); chandelier(D,1456,960,f+180,f+288,60,8,300,320,BR,1)
    for y in(930,1110): win(D,1694,y,f+50,100,210,180,200,MOON,(460,-36))
    with m.push(1500,980,f,20):                                                 # the harpsichord
        S_=[(-70,-34),(40,-34),(-10,2),(-40,26),(-70,30)]; m.prism(S_,28,42,(P,.7),.6); [m.box(x-3,y-3,0,x+3,y+3,28,W,.4) for x,y in((-62,-28),(-62,22),(24,-28))]; m.hull([(x,-34-1-(0 if y<0 else (y+34)*.35),42+(y+34)*1.05) for x,y in S_]+[(x,-37-(0 if y<0 else (y+34)*.35),42+(y+34)*1.05) for x,y in S_],('tr_rug',.5),.5) if 0 else m.hull([(-70,-34,42),(40,-34,42),(-70,-58,98),(-30,-58,98),(-70,-31,42),(40,-31,42),(-70,-55,99),(-30,-55,99)],W,.5)
        m.box(-88,-30,34,-70,26,39,W,.4); m.box(-87,-27,39,-72,23,40.5,'tr_plaster',.3); [m.box(-80,-24+k*5,40.5,-72,-22+k*5,41.6,I,.2) for k in range(9) if k%7 not in(2,6)]; m.box(-118,-16,16,-100,14,20,'tr_clothr',.4); [m.box(-116+a,-14+b,0,-113+a,-11+b,16,W,.3) for a in(0,12) for b in(0,24)]; m.hull([(-72,s*12,42) for s in(-1,1)]+[(-60,s*12,60) for s in(-1,1)]+[(-70,s*12,42) for s in(-1,1)]+[(-58,s*12,60) for s in(-1,1)],W,.3); note(m,-64,0,49,'castle_music',180); bcandle(m,-78,30,42,9)
    m.ent('dusk_sound',(1460,980,f+50),noise='dusk/harpsichord.wav',wait=60,radius=1100,inner=330); m.light((1420,960,f+90),190,CAN,1.2)
    for x,y,a in((1300,1140,-60),(1340,1160,-80),(1270,850,40),(1600,1160,-120)): gothchair(m,x,y,f,a,60)
    quad(m,1560,1214,f+70,100,100,-90,'tr_gothport',1,1); quad(m,1330,1214,f+70,100,100,-90,'tr_gothport',0,1); quad(m,1480,802,f+70,100,100,90,'tr_gothport',1,0); m.hull([(1240,1140,f),(1280,1140,f),(1240,1170,f),(1280,1170,f),(1250,1152,f+96),(1272,1152,f+96),(1250,1162,f+96),(1272,1162,f+96)],'tr_gold',.4)
    # -- nursery: everything ready for somebody who never came
    m.light((1000,960,f+130),230,'0.72 0.66 1',1.1); m.dlight((1010,960,f+100),260,'0.42 0.40 0.85'); win(D,992,1150,f+44,84,130,-90,180,MOON,(420,-34)); m.box(900,860,f-1,1080,1060,f+.7,{'top':('tr_rug','fit'),'side':'tr_clothr'})
    m.group('func_dusk_swing',0,axis='x',amp='7',period='3.4',_minlight=16); m.box(982,952,f+44,990,960,f+52,'origin')
    with m.push(986,956,f+4,0):
        [m.box(-26,s*15-1.5,6,26,s*15+1.5,24,W,.4) for s in(-1,1)]; [m.hull([(s*27-1.5,y,z) for y,z in((-17,4),(17,4),(-17,30),(17,30),(0,38 if s<0 else 34))]+[(s*27+1.5,y,z) for y,z in((-17,4),(17,4),(-17,30),(17,30),(0,38 if s<0 else 34))],W,.4) for s in(-1,1)]; m.box(-26,-14,6,26,14,9,W,.4); m.bev(-24,-13,9,24,13,16,'tr_clothc',2,.4)
        [m.hull([(s*24-2,y,z) for y,z in((-22,3),(-10,-1),(10,-1),(22,3),(-20,6),(20,6))]+[(s*24+2,y,z) for y,z in((-22,3),(-10,-1),(10,-1),(22,3),(-20,6),(20,6))],W,.3) for s in(-1,1)]
    m.group('func_detail'); note(m,940,956,f+1,'castle_nursery',0); m.ent('dusk_sound',(986,956,f+30),noise='dusk/cradle.wav',wait=3.4,radius=620)
    m.box(1090,1110,f,1146,1148,f+100,(P,.75),.6); m.push(870,1110,f,-40); m.box(-20,-9,0,20,9,24,W,.4); [m.hull([(-22,s*10,24),(22,s*10,24),(-22,0,42),(22,0,42)],'tr_shingle',.2) for s in(-1,1)] if 0 else m.hull([(-22,-10,24),(22,-10,24),(-22,10,24),(22,10,24),(-22,0,42),(22,0,42)],'tr_terra',.2); pop(m)      # a doll's house: it has a lit window
    m.box(878,1096,f+8,880,1100,f+14,'tr_flame',.1) if 0 else None; m.light((880,1080,f+30),90,CAN,1.8)
    with m.push(860,830,f,30): m.beam((-18,-8,9),(18,-8,9),3,3,W,.3); m.box(-14,-4,9,14,4,22,W,.3); m.hull([(12,-3,16),(20,-3,34),(26,-3,28),(16,-3,12),(12,3,16),(20,3,34),(26,3,28),(16,3,12)],W,.3); [m.hull([(-20,s*7-1,4),(20,s*7-1,4),(0,s*7-1,0),(-20,s*7+1,4),(20,s*7+1,4),(0,s*7+1,0),(-20,s*7,8),(20,s*7,8)],W,.3) for s in(-1,1)]; [m.box(x-1.5,s*6-1.5,5,x+1.5,s*6+1.5,10,W,.3) for x in(-10,10) for s in(-1,1)]
    for i,(x,y) in enumerate(((910,1000),(922,1012),(916,1006),(1050,880),(1062,884))): m.box(x-5,y-5,f+(10 if i==2 else 0),x+5,y+5,f+(20 if i==2 else 10),['tr_clothr','tr_clothb','tr_gold'][i%3],.2)
    chest(D,870,890,20); web(m,834,770,f+190,0,100); quad(m,834,960,f+60,86,86,0,'tr_gothport',1,0)
    # -- the hall of mirrors, twice; the second one the wrong way round, and nobody in the glass
    def hall(s):
        """s 1: the real one, -1: what one takes for its reflection. Built from the wall between them outwards"""
        m.push(1984,1056,f,0)
        yy=lambda q:-s*q
        for k,x in enumerate((-180,-100,100,180)):
            m.box(x-32,min(yy(32),yy(35)),10,x+32,max(yy(32),yy(35)),138,{'side':('tr_mirror',{'at':(x-32 if s>0 else x-32,0,138),'su':.5,'sv':1.}),'top':W},.5)
        def glass(x,y,a,bare):
            with m.push(x,y,0,a):
                if bare: m.box(0,-31,6,4,31,134,{'side':('tr_mirror',{'at':(4,-31,134),'u':(0,1,0),'su':.484,'sv':1.}),'top':W},.5)
                else: m.hull([(p_,q_,z) for p_,q_,z in((0,-34,146),(0,34,146),(12,-34,142),(12,34,142),(0,-40,0),(0,40,0),(26,-42,0),(26,42,0),(18,-37,70),(18,37,70))],'tr_clothc',.8)
        for k,x in enumerate((-160,-40)): glass(x,yy(252),90 if s>0 else -90,k==0)
        for k,y in enumerate((192,92)): glass(-222,yy(y),0,k==1); glass(222,yy(y),180,k==0)
        if s<0: doorleaf(m,128,yy(254),0,0,96,140,'tr_door',3)                 # the door one came through; painted, like everything here
        for x in(-130,60): m.hull([(x+a,yy(200)+b,z) for a,b,z in((-22,-22,0),(22,-22,0),(-22,22,0),(22,22,0),(-14,-14,64),(14,-14,64),(-10,12,84),(10,12,84))],'tr_clothc',.8)
        m.cyl(150,yy(74),0,6,16,14,6,I,.4); m.cyl(150,yy(74),6,70,2.6,2.2,5,I,.4); [bcandle(m,150+math.cos(a)*10,yy(74)+math.sin(a)*10,70,9) for a in(0,2.1,4.2)]; m.light((140,yy(84),110),230,CAN,1.15)
        m.box(-150,min(yy(70),yy(250)),-1,150,max(yy(70),yy(236)),.7,{'top':('tr_carpetred',{'at':(-150,yy(160)-90,0),'u':(0,1,0),'su':1.4,'sv':1.4}),'side':'tr_clothr'},.5); m.light((-120,yy(150),150),190,COLD,1.2); pop(m)
    hall(1); hall(-1)
    m.push(1984,1056,f,0); [m.box(min(s*48,s*58),-36,0,max(s*48,s*58),36,140,'tr_iron',.5) for s in(-1,1)]; m.box(-58,-36,128,58,36,142,'tr_iron',.5); pop(m); m.dlight((2060,930,f+100),260,CAN,style=1); m.dlight((2060,1182,f+100),260,CAN,style=1)
    doorframe(D,2160,800,f,96,144,'y',W,20); bracket(D,1952,766,f+90,-90); m.light((2160,740,f+100),170,CAN,1.3); note(m,2070,850,f+1,'castle_mirrors',0); chest(D,1810,1200,0)
def tower(D):
    m=D.m; r=m.r; f=224; X0,Y0,X1,Y1=1024,1312,1856,2144; px0,py0,px1,py1=1216,1504,1664,1952; cx=1440; W1=608; B1=992
    # the pit, the bridge over it, the machine that closes the way round
    m.box(cx-52,py0-6,f-20,cx+52,py1+6,f,{'top':'dlv_wood1c','side':W,'bot':W},.7); [m.beam((cx+s*48,py0-6,f-26),(cx+s*48,py1+6,f-26),12,14,I,.5) for s in(-1,1)]
    for a,b in(((px0,py0),(cx-52,py0)),((cx+52,py0),(px1,py0)),((px0,py1),(cx-52,py1)),((cx+52,py1),(px1,py1)),((px0,py1),(px0,py0+0)),((px1,py0),(px1,py1))):
        if a[0]==b[0]==px0: rail(m,'tow',(px0,py1),(px0,py0+90),f)
        else: rail(m,'tow',a,b,f)
    for s,x0,x1 in((-1,X0,px0-2),(1,px1+2,X1)): h_=92 if s<0 else 210; m.box(x0,1690,f,x1,1766,f+h_,'tr_fplate',.9); m.box(x0,1684,f+h_,x1,1772,f+h_+12,BR,.6); m.box(x0,1684,f,x1,1772,f+16,BR,.6)
    stairs_(m,[(px0+40,py1-6-25*k) for k in range(19)],72,-64,16,GB,None,-64)
    for x,y in((1560,1600),(1500,1880),(1360,1560)): bones(m,x,y,-64,3,40)
    m.light((1540,1640,20),330,'1 0.46 0.22',1.); m.light((1330,1880,40),280,CAN,1.1); m.dlight((1560,1700,20),300,'1 0.42 0.20',style=1); chest(D,1620,1900,-140); D.torch(px1,1600,20,180,0,CAN,190,dl=False); D.torch(1500,py1,20,-90,0,CAN,190,dl=False); web(m,px0+1,py0+1,150,0,120)
    # the pendulum
    m.group('func_dusk_swing',0,axis='x',amp='27',period='5.2',dmg='220',radius='62',_minlight=18); m.box(cx-4,1724,940,cx+4,1732,948,'origin'); m.beam((cx,1728,944),(cx,1728,330),9,9,I,.5); m.cyl(cx,1728,300,322,14,40,10,BR,.5); m.beam((cx,1712,286),(cx,1744,286),104,104,BR,.7,round_=16); m.beam((cx,1709,286),(cx,1747,286),66,66,('tr_clockface','fit') if 0 else BM,.7,round_=12); m.hull([(cx-46,1728,262),(cx+46,1728,262),(cx,1728,216),(cx-46,1734,264),(cx+46,1734,264),(cx-46,1722,264),(cx+46,1722,264)],I,.5); m.group('func_detail')
    m.box(X0,1700,948,X1,1756,976,W,.9); m.box(cx-40,1706,930,cx+40,1750,956,BR,.6)
    # stairs: first flight up the west wall, the works, second flight up the east wall
    stairs_(m,[(X0+52,2010-24*k) for k in range(25)],100,f,16,W,'dlv_wood1c',None)
    m.box(X0,Y0,W1-18,X1,1640,W1,{'top':'dlv_wood1c','side':W,'bot':W},.8) if 0 else None
    for a,b,c,d in((X0,Y0,1840-16,1434),(X0+104,1434,X1-104,1640),(X1-104,1434,X1,1470)): m.box(a,b,W1-18,min(c,X1),d,W1,{'top':'dlv_wood1c','side':W,'bot':W},.8)
    m.box(1824,Y0,W1-18,X1,1434,W1,{'top':'dlv_wood1c','side':W,'bot':W},.8)
    for x in(1180,1440,1700): m.beam((x,Y0,W1-30),(x,1640,W1-30),24,24,W,.8); m.beam((x,1630,W1-40),(x,Y0+2,W1-170),16,18,W,.7)
    rail(m,'tow',(X0+108,1636),(1440,1636),W1); rail(m,'tow',(1440,1636),(X1-108,1636),W1); rail(m,'tow',(X0+108,1470),(X0+108,1636),W1); rail(m,'tow',(X1-108,1636),(X1-108,1474),W1)
    stairs_(m,[(X1-52,1466+24*k) for k in range(25)],100,W1,16,W,'dlv_wood1c',None)
    for k in range(0,24,3): z=f+16*k; m.beam((X0+100,2010-24*k,z),(X0+100,2010-24*k,z+44),4,4,I,.4); z=W1+16*k; m.beam((X1-100,1466+24*k,z),(X1-100,1466+24*k,z+44),4,4,I,.4)
    m.beam((X0+100,2010,f+44),(X0+100,1434,W1+44),6,6,W,.4); m.beam((X1-100,1466,W1+44),(X1-100,2042,B1+44),6,6,W,.4)
    # the belfry's floor: worldspawn, so that nothing under it is drawn from above
    m.group('worldspawn')
    for a,b,c,d in((X0,Y0,1376,Y1),(1376,Y0,1504,1360),(1376,1488,1504,Y1),(1504,Y0,X1-104,Y1),(X1-104,Y0,X1,1560),(X1-104,2042,X1,Y1)): m.box(a,b,976,c,d,B1,{'top':'dlv_wood1c','side':W,'bot':W},.9,trim=False)
    m.group('func_detail'); rail(m,'bel',(X1-108,1556),(X1-108,2042),B1); rail(m,'bel',(X1-108,1556),(X1,1556),B1,38,False)
    for a,b in(((1372,1356),(1372,1492)),((1508,1356),(1508,1492)),((1372,1492),(1508,1492))): rail(m,'bel',a,b,B1,36,False)
    # a lift that is a counterweight of the clock: goes up and down for ever, from the works to the belfry
    m.group('func_bob',0,height='193',count='22',waitmin='1.6',waitmin2='.8',_minlight=18); m.box(1384,1368,790,1496,1480,798,{'top':'tr_fplate','side':I,'bot':I},.7); [m.beam((1440+a*50,1424+b*50,797),(1440,1424,902),4,4,I,.4) for a in(-1,1) for b in(-1,1)]; m.beam((1440,1424,900),(1440,1424,990),5,5,I,.4); m.group('func_detail')
    # wheels
    def gear(x,y,z,R,ax,sp,part='g'):
        m.group('func_dusk_gear',0,axis=ax,speed=str(sp),_n=f'{x}{y}{z}',_minlight=26); m.box(x-4,y-4,z-4,x+4,y+4,z+4,'origin'); n=(1,0,0) if ax=='x' else (0,1,0); u=(0,1,0) if ax=='x' else (1,0,0)
        for o in(-5,5): card(m,'',(x+n[0]*o,y+n[1]*o,z),u,(0,0,1),2*R,2*R,'{tr_gear')
        m.beam((x-n[0]*14,y-n[1]*14,z),(x+n[0]*14,y+n[1]*14,z),R*.2,R*.2,I,.5,round_=8); m.group('func_detail')
    for x,y,z,R,ax,sp in((X0+16,1880,470,150,'x',12),(X0+16,1610,560,110,'x',-16.4),(X0+16,1800,730,120,'x',-15),(X1-16,1900,430,170,'x',-10),(X1-16,1620,470,104,'x',16.4),(X1-16,1700,250+110,60,'x',-28),(1300,Y1-16,560,190,'y',9),(1560,Y1-16,640,100,'y',-17),(1480,Y1-16,440,86,'y',-20),(1240,Y0+16,760,140,'y',-11),(1640,Y0+16,740,120,'y',13),(1150,1700,W1+130,96,'y',18),(1440,1560,W1+190,130,'y',-13)):
        gear(x,y,z,R,ax,sp)
    for x in(1150,1440): m.beam((x,1690 if x==1150 else 1552,W1+(130 if x==1150 else 190)),(x,1620 if x==1150 else 1320,W1+(130 if x==1150 else 190)),12,12,I,.5,round_=6)
    m.box(1150-9,1626,W1,1150+9,1640,W1+146,I,.6); m.box(1431,1560-34,W1,1449,1560-22,W1+206,I,.6)
    # walls: piers, slits with moon in them
    for x in(1180,1700): halfcol(m,x,Y0,f,360,90,24,GB); halfcol(m,x,Y1,f,740,-90,24,GB)
    for x,y,a,z in((X0+2,2060,0,f+150),(1700,Y1-2,-90,f+130),(X1-2,1400,180,f+150),(1180,Y1-2,-90,760),(X0+2,1400,0,W1+90)): win(D,x,y,z,70,170,a,200,MOON,(560,-34))
    for x,y,z,c in((1120,1400,f+110,CAN),(1760,1400,f+110,CAN),(1120,2060,f+110,CAN),(1760,2060,f+110,CAN),(1440,1650,460,'1 0.70 0.40'),(1200,1800,520,CAN),(1700,1800,700,CAN),(1440,2000,740,MOON),(1440,1800,820,MOON),(1240,1480,W1+120,CAN),(1660,1480,W1+120,CAN),(1760,1900,860,CAN)): m.light((x,y,z),290 if c==CAN else 420,c,1.)
    [m.dlight(p,l,c,style=s) for p,l,c,s in(((1440,1400,f+100),340,CAN,1),((1440,2050,f+110),340,CAN,1),((1440,1500,W1+110),380,CAN,1),((1440,1760,480),420,'0.45 0.32 0.20',0))]
    brazier(D,1330,1390,f,0,240,CAN); brazier(D,1550,1390,f,0,240,CAN); brazier(D,1440,2090,f,0,260,CAN); m.box(1700,1330,W1,1740,1360,W1+40,W,.5); note(m,1500,1340,f+44 if 0 else W1+1,'castle_clockwork',0); chest(D,1090,1360,40,z=W1); note(m,1330,1330,f+1,'castle_clockwork',0) if 0 else None
    # secret 5: the case of the weights, on the south side so that nobody has to pass the pendulum twice
    for a,b in((1524,1540),(1628,1644)): m.box(X0,a,f,X0+34,b,f+196,W,.6)
    m.box(X0,1524,f+128,X0+34,1644,f+196,(P,.75),.7); m.box(X0-2,1518,f+196,X0+40,1650,f+208,W,.6); secret(m,'sec_clock',(0,0,124),'^3The weights sink, and the back of the case goes up. Somebody lived in the clock.',46); m.box(X0+2,1540,f,X0+10,1628,f+128,(P,.75),.7); m.group('func_detail')
    lever(m,'sec_clock'); m.beam((X0+24,1562,f+190),(X0+24,1562,f+70),2.4,2.4,I,.3); m.cyl(X0+24,1562,f+44,f+72,7,7,8,BR,.4); m.group('func_detail'); m.beam((X0+24,1604,f+190),(X0+24,1604,f+110),2.4,2.4,I,.3); m.cyl(X0+24,1604,f+84,f+112,7,7,8,BR,.4); m.light((X0+80,1584,f+120),190,CAN,1.3)
    return dict(f=f,B1=B1)
def belfry(D):
    m=D.m; r=m.r; B1=992; X0,Y0,X1,Y1=1024,1312,1856,2144
    # secret 5 (north ring): the tall case of the weights
    f=224; [m.box(X0,min(1712+s*48,1712+s*66),f,X0+30,max(1712+s*48,1712+s*66),f+210,W,.6) for s in(-1,1)] if 0 else None
    # the dial: seen from inside, hands four minutes before the sun
    zc=B1+270; m.box(1900,zc-262+1728-zc,zc-262,1904,1728+262,zc+262,{'side':('tr_clockback','fit')},1.); m.tube_ if 0 else None
    for k in range(28):
        a,b=2*math.pi*k/28,2*math.pi*(k+1)/28; m.hull([(x,1728+R*math.cos(t),zc+R*math.sin(t)) for t in(a,b) for R in(254,284) for x in(1872,1902)],BR,.6)
    def hand(a,l,w):                                                       # clockwise from twelve as seen from outside
        t=math.radians(90-a); u=np.array([0,-math.cos(t),math.sin(t)])*-1; u=np.array([0,-math.cos(t)*-1,math.sin(t)]); c=np.array([1886.,1728,zc]); m.beam(c-u*l*.22,c+u*l,w,5,I,.4,taper=.35,up=(1,0,0)); m.beam(c+u*l*.62-np.array([1,0,0]),c+u*l*.78-np.array([1,0,0]),w*1.9,5,I,.4,taper=.2,up=(1,0,0))
    hand(-(5+56/60)*30,150,26); hand(-56*6,226,18); m.beam((1872,1728,zc),(1898,1728,zc),44,44,BR,.4,round_=10)
    winbeam(m,(1880,1728,zc),180,-33,'tr_clkproj',4200,'0.66 0.76 1',62); m.light((1800,1728,zc),620,COLD,.75); m.light((1560,1700,B1+160),320,MOON,1.); m.dlight((1700,1728,zc-60),560,'0.34 0.42 0.80')
    m.beam((1240,1728,zc),(1868,1728,zc),14,14,I,.5,round_=8); m.box(1200,1690,B1,1280,1766,zc+60,'tr_fplate',.9); m.box(1190,1680,zc+60,1290,1776,zc+80,BR,.6); m.box(1190,1680,B1,1290,1776,B1+20,BR,.6)
    # bells
    def bell(x,y,z,k):
        P0=[(6,58),(14,56),(20,40),(24,20),(30,8),(38,0)]
        for (r1,z1),(r0,z0) in zip(P0,P0[1:]): m.cyl(x,y,z+z0*k,z+z1*k,r0*k,r1*k,14,BR,.7)
        m.beam((x,y,z+20*k),(x,y,z-10*k),4*k,4*k,I,.5); m.dome(x,y,z-10*k,7*k,-8*k,I,8,2); m.box(x-50*k,y-8*k,z+58*k,x+50*k,y+8*k,z+74*k,W,.7)
    bell(1500,1960,B1+300,2.3); bell(1160,1960,B1+330,1.3); bell(1160,1480,B1+330,1.3); 
    for y in(1480,1728,1960): m.box(X0,y-16,B1+430,X1,y+16,B1+462,W,.9)
    for x in(1160,1500): m.box(x-14,Y0,B1+462,x+14,Y1,B1+490,W,.9)
    for x,y,a in((X0,1500,0),(X0,1950,0),(1240,Y0,90),(1640,Y0,90),(1240,Y1,-90),(1640,Y1,-90)): halfcol(m,x,y,B1,430,a,24,GB)
    for x,y,a in((X0+2,1728,0),(1440,Y0+2,90),(1440,Y1-2,-90)): win(D,x,y,B1+110,110,270,a,250,MOON,(600,-38))
    note(m,1500,1850,B1+1,'castle_bell',0); [candelabrum(D,x,y,B1,74,230) for x,y in((1090,1380),(1090,2080),(1790,1400))]; m.dlight((1240,1560,B1+100),360,CAN,style=1); chest(D,1090,1728,0,z=B1)
    for x,y in((1300,2080),(1600,1380)): bones(m,x,y,B1,2,30)
    # the sexton's room: behind the case of the weights at the foot of the tower
    f=224; bed(m,730,1480,f,0,54,86,'tr_clothc',30); table(m,780,1640,860,1684,f,30); note(m,812,1664,f+30,'castle_sexton',0); bcandle(m,846,1672,f+30,9); m.light((820,1600,f+110),240,CAN,1.1); m.dlight((820,1610,f+90),240,CAN,style=1); chest(D,930,1470,120)
    with m.push(674,1570,f+50,0): [m.box(0,-60+k%10*12-1,60-k//10*13,1.2,-60+k%10*12+1,69-k//10*13,I,.2) for k in range(38)]                                 # marks on the wall, one for every morning
    m.cyl(900,1660,f,f+40,9,9,8,W,.4); m.beam((690,1690,f),(712,1692,f+150),4,4,W,.3); m.hull([(700,1690,f+150),(740,1690,f+128),(702,1690,f+140),(700,1692,f+150),(740,1692,f+128),(702,1692,f+140)],I,.3); gothchair(m,820,1620,f,90,56,W); web(m,674,1442,f+158,0,90); quad(m,816,1694,f+60,60,60,-90,'tr_gothrose',0,0,1)
def keep(D):
    m=D.m; r=m.r
    # -- the black stair
    def black(ax,a0,a1,c0,c1,f0):
        for k,p in enumerate(np.arange(a0+80,a1-20,160)):
            x,y=(p,(c0+c1)/2) if ax=='x' else((c0+c1)/2,p); f=D.at(x,y)[0]; m.push(x,y,0,90 if ax=='x' else 0); parch(m,-(c1-c0)/2+16,(c1-c0)/2-16,-10,10,f+120,GB,16,4,.62,f+320,GB); [m.box(min(s*(c1-c0)/2,s*((c1-c0)/2-16)),-10,f-30,max(s*(c1-c0)/2,s*((c1-c0)/2-16)),10,f+120,GB,.8) for s in(-1,1)]; pop(m)
    black('x',3008,3648,-128,128,0); black('y',128,768,3648,3904,320)
    carpet(m,3008,-40,3010,40,0,'x') if 0 else None
    def slit(x,y,z,a,k):
        """tall window with the storm in it"""
        with m.push(x,y,z,a): m.box(0,-40,0,2,40,170,{'side':('tr_duskblue',{'at':(2,-70-k*40,190),'u':(0,1,0),'su':2.6,'sv':1.3})},1.); [m.box(0,q-1.5,0,7,q+1.5,170,I,.4) for q in(-20,0,20)]; [m.box(0,-40,q-1.5,7,40,q+1.5,I,.4) for q in(44,92)]; [m.box(0,min(s*40,s*52),-8,14,max(s*40,s*52),112,T,.6) for s in(-1,1)]; m.box(0,-54,-18,20,54,-6,T,.6); m.push(0,0,0,90); parch(m,-40,40,-14,0,112,T,11,3,1.,176,GB); pop(m); m.light((46,0,90),210,MOON,1.15); winbeam(m,(12,0,120),0,-36,'tr_winproj',420,'0.60 0.68 1',44)
        c,q=math.cos(math.radians(a)),math.sin(math.radians(a)); m.ent('dusk_storm',(x+c*60,y+q*60,z+110),yaw=a)
    for k,x in enumerate((3168,3328,3488)): slit(x,-126,D.at(x+20,-100)[0]+66,90,k)
    for k,y in enumerate((288,448,608)): slit(3902,y,D.at(3800,y+20)[0]+66,180,k)
    slit(3902,0,320+70,180,4); 
    for x,y,a in((3088,126,-90),(3408,126,-90),(3650,208,0),(3650,528,0)): D.torch(x,y,D.at(x+(20 if a==0 else 0),y-(20 if a else 0))[0]+100,a,280,'0.62 0.52 1',220,dl=x in(3088,3650) and y!=528)
    [m.box(3008+k*32,-128,D.at(3024+k*32,0)[0]-2,3040+k*32,128,D.at(3024+k*32,0)[0]+1.6,{'top':'tr_basaltf','side':GB},1.) for k in(2,5)]; z3=D.at(3024+64,0)[0]; note(m,3088,60,z3+3,'castle_stairs',90); m.box(3072,40,z3-1,3103,88,z3+.6,'tr_flag',.4) if 0 else None
    m.ent('dusk_watcher',(3840,-70,320),yaw=160,model='models/dusk_st_garg.glb',scale=1.4); m.ent('dusk_watcher',(3700,1040,640),yaw=-40,model='models/dusk_st_garg.glb',scale=1.4); m.light((3776,0,560),300,MOON,1.); m.light((3776,930,860),300,VIO,1.); m.dlight((3776,900,740),320,'0.42 0.36 0.85'); web(m,3650,1086,640+350,0,150)
    # -- antechamber: the last fire
    f=640; doorframe(D,3936,928,f,128,208,'x',T,40); carpet(m,3920,880,4544,976,f,'x'); m.ent('set_bonfire',(4190,1096,f+8),yaw=0,displayname='The Last Hearth'); m.tube(4190,1096,f,f+9,54,42,12,G,.6); m.light((4190,1096,f+70),380,CAN,1.); m.dlight((4190,1096,f+60),380,CAN,style=1)
    for x in(4070,4256,4442):
        for s in(-1,1): halfcol(m,x,640 if s<0 else 1216,f,270,90 if s<0 else -90,22)
    for x in(4070,4256,4442): m.push(x,928,0,90); parch(m,-272,272,-13,13,f+220,T,22,5,.60,f+352,G); pop(m)
    for x,s in((4163,-1),(4349,-1),(4349,1)): quad(m,x,640+2 if s<0 else 1214,f+60,120,230,90 if s<0 else -90,'tr_dragonban',0,0,1)
    for y in(700,1140): m.ent('dusk_watcher',(4490,y,f),yaw=180,model='models/dusk_st_knight.glb',scale=1.7)
    for x,y,a in((4040,700,40),(4040,1150,-40),(4330,690,90)): gothchair(m,x,y,f,a,84,BM,1.1); [m.box(4120+i*60-24,676,f+14,4120+i*60+24,700,f+18,W,.4) for i in range(0)]
    m.box(4530,1040,f,4543,1100,f+110,W,.5); note(m,4524,1070,f+1 if 0 else f+60,'castle_petition',180); chandelier(D,4256,850,f+190,f+352,80,10,340,0,I,1); m.light((4060,720,f+140),200,VIO,1.1); m.dlight((4440,928,f+120),300,CAN,style=1); chest(D,4010,1180,-60)
    # -- the door the fight can shut (server: sv_dracula.qc)
    doorframe(D,4608,928,f,192,256,'x',T,128); m.group('func_gate',0,targetname='dracula_door',_dirt='-1',_minlight='16'); m.box(4594,832,f,4622,1024,f+256,'tr_fplate',.9); m.box(4589,850,f+30,4627,1006,f+226,{'side':('tr_dragonban','fit'),'top':I,'bot':I},.8); m.group('func_detail')
def throne(D):
    m=D.m; r=m.r; f=640; cx,cy=5440,928; X0,Y0,X1,Y1=4672,288,6464,1568; TP=f+736
    # four pillars to hide behind; nothing else stands on the floor
    for sx in(-1,1):
        for sy in(-1,1):
            x,y=cx+sx*380,cy+sy*300; m.box(x-48,y-48,f,x+48,y+48,f+22,G,.8); m.cyl(x,y,f+22,f+520,42,42,8,G,.9); [m.cyl(x+math.cos(a)*41,y+math.sin(a)*41,f+22,f+520,9,9,5,BM,.6) for a in np.arange(.785,6.3,1.571)]; m.cyl(x,y,f+210,f+226,47,47,8,T,.6); m.cyl(x,y,f+520,f+560,44,78,8,T,.7); m.box(x-70,y-70,f+560,x+70,y+70,f+580,T,.8)
    # arches from pillar to pillar and to the walls, ribs under the roof
    for x in(cx-380,cx+380):
        m.push(x,cy,0,90); parch(m,-230,230,-16,16,f+580,T,24,6,.58,None); parch(m,-624,-370,-14,14,f+560,T,20,4,.75,None); parch(m,370,624,-14,14,f+560,T,20,4,.75,None); pop(m)
        for s in(-1,1): halfcol(m,x,cy+s*640,f,560,-90*s,30)
    for y in(cy-300,cy+300): parch(m,cx-310,cx+310,y-14,y+14,f+580,T,22,6,.42,None,sc=.7)
    for a in(0,1,2,3): 
        q=math.pi/4+a*math.pi/2; e=np.array([cx+math.cos(q)*300,cy+math.sin(q)*300*0+math.sin(q)*0+ (math.copysign(230,math.sin(q))),0]); m.beam((cx+math.copysign(330,math.cos(q)),cy+math.copysign(255,math.sin(q)),f+585),(cx,cy,f+724),20,22,T,.6)
    m.cyl(cx,cy,f+700,f+736,60,90,12,BM,.7)
    # floor: a ring of blood marble with the crest, all of it level
    m.box(cx-210,cy-210,f-1,cx+210,cy+210,f+.5,{'top':'tr_gothfloor','side':G}) if 0 else None; m.tube(cx,cy,f-1,f+.8,262,246,24,BR,.7); m.tube(cx,cy,f-1,f+.8,150,142,20,BR,.7); m.cyl(cx,cy,f-1,f+.6,142,142,20,{'top':BM,'side':BR},1.)
    for i in range(8): a=i*math.pi/4; u=np.array([math.cos(a),math.sin(a)]); n=np.array([-u[1],u[0]]); m.hull([(cx+u[0]*150+n[0]*s*16,cy+u[1]*150+n[1]*s*16,z) for s in(-1,1) for z in(f-1,f+.8)]+[(cx+u[0]*244,cy+u[1]*244,z) for z in(f-1,f+.8)],BM,.8)
    carpet(m,4672,cy-52,cx-262,cy+52,f,'x'); carpet(m,cx+262,cy-52,6216,cy+52,f,'x')
    # eight braziers along the walls
    BZ=[(cx+dx,cy+s*584) for s in(-1,1) for dx in(-600,-200,200,600)]; SL={6:0,1:1,3:2,4:3}             # four of them are the fight's: the order they go out in
    for i,(x,y) in enumerate(BZ):
        m.cyl(x,y,f,f+8,26,22,8,G,.6); m.cyl(x,y,f+8,f+44,8,7,8,I,.5); m.cyl(x,y,f+44,f+62,14,30,8,I,.5); m.cyl(x,y,f+62,f+66,25,20,8,'tr_coals',.4); m.light((x,y,f+110),330,CAN,1.05); q=SL.get(i); m.ent('set_dlight',(x,y,f+104),color=CAN,light_lev=360,style=1,spawnflags=1,targetname='dracula_light',**({} if q is None else {'slot':q})); q is None or m.ent('info_dracula_brazier',(x,y,f+66),slot=q)
    # walls: panelling, piers, curtains, balconies nobody can reach
    for s in(-1,1):
        w=cy+s*640
        for x0,x1 in((X0,5024),(5096,5404),(5476,5784),*(((5856,X1),) if s<0 else ((5856,6236),(6372,X1)))):
            m.box(x0,min(w,w-s*6),f,x1,max(w,w-s*6),f+96,(P,.75),.75); m.box(x0,min(w,w-s*10),f+96,x1,max(w,w-s*10),f+106,W,.6)
        for x in(cx-560,cx-190,cx+190,cx+560): win(D,x,w-s*2,f+350,140,330,-90*s,260,VIO if s>0 else MOON,(900,-44,'0.62 0.56 1',44) if s>0 else None); quad(m,x,w-s*7,f+116,110,200,-90*s,'tr_dragonban',0,0,1)
        m.box(X0,min(w,w-s*90),f+330,X1-224,max(w,w-s*90),f+346,{'top':'dlv_wood1c','side':T,'bot':W},.7)
        xs=[X0,4900,5060,5300,5440,5580,5820,5980,6240]
        for a,b in zip(xs,xs[1:]): rail(m,'thr',(a,w-s*88),(b,w-s*88),f+346,38)
        for x in(4760,4940,5180,5320,5560,5700,5940,6120): m.hull([(x-9,w,f+250),(x+9,w,f+250),(x-9,w,f+330),(x+9,w,f+330),(x-9,w-s*80,f+330),(x+9,w-s*80,f+330),(x-9,w-s*80,f+318),(x+9,w-s*80,f+318)],T,.6)
    for y in(cy-400,cy+400): quad(m,X0+3,y,f+200,190,380,0,'tr_dragonban',0,0,1)
    doorframe(D,4672,928,f,192,256,'x',T,30); [halfcol(m,X0,cy+s*180,f,560,0,28) for s in(-1,1)]
    # dais and throne
    for k,(q,h) in enumerate(((236,10),(204,20),(172,30))): m.box(X1-q,cy-330+k*40,f,X1,cy+330-k*40,f+h,{'top':BM,'side':T},.8)
    m.ent('misc_model',(6352,cy,f+36),yaw=180,model='models/dracula_throne.glb'); m.ent('info_dracula',(6330,cy,f+34),yaw=180); m.ent('info_dracula_center',(cx,cy,f+4),yaw=180); m.ent('info_dracula_quazzon',(4730,cy,f+4),yaw=0)
    for i in range(8): s=-1 if i<4 else 1; m.ent('info_dracula_add',(cx+(-400,0,400,620)[i%4],cy+s*540,f+4),yaw=-90*s,slot=i)
    m.box(6236,cy-56,f+28,X1-60,cy+56,f+31,{'top':('tr_carpetred',{'at':(6236,cy-56,f+31),'u':(0,1,0),'su':.875,'sv':.875}),'side':'tr_clothr'},.5)
    for s in(-1,1): candelabrum(D,6330,cy+s*190,f+20,96,260,'1 0.36 0.22',0,'tr_clothr'); candelabrum(D,6420,cy+s*250,f+10,96,200,'1 0.36 0.22',0,'tr_clothr')
    # the window: a lancet as high as a house, three lights of it broken out; torn curtains
    wx=6464; zb=f+64
    for k,y in enumerate((cy-384,cy-192,cy,cy+192,cy+384)):
        if k in(0,4): continue
        h=[0,250,150,330,0][k]; m.box(wx+4,y-9,zb,wx+28,y+9,zb+h,T,.7)
        m.hull([(wx+4,y-9,zb+h),(wx+28,y-9,zb+h),(wx+4,y+9,zb+h),(wx+28,y+9,zb+h),(wx+10,y+4,zb+h+34)],T,.7); m.box(wx+4,y-9,zb+[0,420,560,455,0][k],wx+28,y+9,zb+640,T,.7)
    m.push(wx+16,cy,0,90); parch(m,-384,384,-14,14,zb+330,T,20,8,.62,zb+640,G,sc=.8); pop(m)
    for a,b,z in((-384,-192,zb+330),(192,384,zb+330)): m.push(wx+16,cy,0,90); parch(m,a+9,b-9,-9,9,z,T,12,4,1.); pop(m)
    for y0,y1,z in((cy-375,cy-201,zb+130),(cy+201,cy+375,zb+130),(cy-375,cy-201,zb+260),(cy+201,cy+375,zb+260)): m.beam((wx+16,y0,z),(wx+16,y1,z),5,5,I,.4)
    m.box(wx-14,cy-400,zb-20,wx+32,cy+400,zb,T,.8)
    for y,z,h in((cy-290,zb+2,120),(cy+300,zb+262,64)): m.box(wx+15,y-80,z,wx+17,y+80,z+h,{'side':('tr_gothwin',{'at':(wx+15,y-80,z+h),'su':1.6,'sv':3.4})},.6)
    for s in(-1,1): m.box(wx-26,min(cy+s*392,cy+s*540),f,wx-20,max(cy+s*392,cy+s*540),f+660,{'side':('tr_gothdrape',{'at':(wx-26,cy+s*392,f+660),'su':1.7,'sv':660/128})},.8); m.beam((wx-24,cy+s*380,f+664),(wx-24,cy+s*560,f+664),9,9,BR,.4,round_=8)
    for i in range(16): m.rock((6440+r.uniform(-14,14),cy+r.uniform(-330,330),f+2),r.uniform(4,10),G,.5) if abs(i-8)>9 else None
    m.ent('set_npc',(6330,cy+392,f+8),yaw=205,netname='Quazzon',model='models/quazzon_out_m.glb',type=0,show='night_22_count+',hide='night_23_warm')
    # the sky behind it: three of them, the server shows one (0 the red moon, 1 the eclipse, 2 sunrise)
    for n,(tex,x) in enumerate((('tr_duskred',6714),('tr_duskecl',6710),('tr_duskdawn',6706))): m.group('func_dusk_sky',0,style=n,targetname='dracula_sky',_minlight=0,_shadow=-1); m.box(x,416,f,x+2,1440,f+736,{'side':(tex,{'at':(x,cy-736,f+736),'u':(0,1,0),'su':11.5,'sv':5.75})},1.)
    m.group('func_detail')
    winbeam(m,(6480,cy+40,f+470),180,-30,'tr_winproj',3000,'1 0.34 0.26',70) if 0 else m.ent('light',(6600,cy,f+560),light=4000,_color='1 0.42 0.30',wait=.35,mangle='180 -24 0',angle=64,_softangle=40,_dirt=-1); m.light((6400,cy,f+330),620,'1 0.40 0.28',.7); m.light((6340,cy,f+140),300,'1 0.36 0.24',1.1); m.ent('set_dlight',(6300,cy,f+260),color='0.80 0.24 0.18',light_lev=640,style=1,spawnflags=1,targetname='dracula_light')
    m.light((cx,cy,f+470),620,VIO,.75); m.light((cx-420,cy,f+420),380,VIO,1.); m.light((cx+420,cy,f+420),380,'1 0.44 0.32',1.); chandelier(D,cx-60 if 0 else cx,cy,f+400,f+700,150,14,420,0,I,2) if 0 else None
    D.brush('trigger_zone',(X0,Y0,f-8,X1,Y1,TP),zonename='The Throne Room',music=4,pvp=2,message='')
    # -- the hoard, and the way back
    doorframe(D,6304,1568,f,128,160,'y',T,30); m.group('func_gate',0,targetname='dracula_hoard',_dirt='-1',_minlight='16'); m.box(6240,1590,f,6368,1610,f+160,'tr_fplate',.8); m.group('func_detail')
    chest(D,6120,1960,-40,True); chest(D,6540,1960,-140,True); chest(D,6100,1700,20); chest(D,6550,1720,160)
    for x,y,q in((6200,1970,52),(6440,1980,60),(6110,1840,46),(6540,1850,50)): m.rock((x,y,f-4),q,'tr_gold',.5,18,(1,1,.40),.16)
    for x,y,k in((6220,1930,0),(6470,1950,1),(6150,1880,2)): m.bev(x-12,y-9,f+8,x+12,y+9,f+22,[BR,'tr_gold',W][k],2,.4)
    [m.light((x,y,f+130),280,CAN,1.1) for x,y in((6150,1820),(6490,1820))]; m.dlight((6320,1900,f+110),380,CAN,style=1); note(m,6400,1700,f+1,'castle_hoard',30); [quad(m,x,2014,f+70,96,96,-90,'tr_gothport',k%2,k//2) for k,x in enumerate((6190,6300,6410))]
    teleport(D,6320,1820,f,(120,170,30),0,'1 0.30 0.22'); D.torch(6048,1780,f+100,0,0,CAN,200,dl=False); D.torch(6592,1780,f+100,180,0,CAN,200,dl=False)
# ------------------------------------------------------------ who waits where
def people(D):
    M_=D.monster
    # great hall: courtiers who still wait for dinner, knights between the columns
    for t,x,y,l,a in(('th',1330,140,95,180),('tf',1350,-180,95,180),('vc',1700,-250,95,90),('vk',1960,260,95,-90),('vk',2620,60,96,180),('vc',2560,-230,96,180),('tf',2140,-300,95,90)): M_(t,x,y,l,a)
    for t,x,y,l,a in(('vc',1690,560,96,-90),('vk',2560,-560,96,90)): M_(t,x,y,l,a,z=224)
    # kitchen, bedroom
    for t,x,y,l,a in(('tf',1530,-1240,95,90),('th',1340,-1060,95,180),('th',1560,-880,95,0),('tf',1690,-1050,95,0)): M_(t,x,y,l,a)
    M_('vc',2060,-880,97,20)
    # down
    for x,y in((1300,-2230),(1560,-2330),(1650,-2100)): M_('gh',x,y,96)
    for t,x,y in(('gh',250,-1700),('gh',430,-1960),('wr',640,-1800),('gh',830,-1650),('wr',420,-1560),('gh',640,-2130)): M_(t,x,y,96)
    M_('th',1600,-2820,96,180); M_('gh',-340,-1872,96,0); M_('wr',-120,-1890,96,0)
    M_('flesh',560,-3090,97,90); M_('gh',300,-2760,97,0); M_('gh',790,-2790,97,180); M_('gh',240,-3060,97)
    for x,y in((420,-3240),(720,-3240),(740,-3010)): M_('ghs',x,y,95)
    # cloister and chapel
    M_('vk',2480,-1000,96,20); M_('vc',2860,-960,96,180); M_('vk',3060,-900,96,-135)
    for t,x,y,a in(('vk',2700,-1500,0),('vk',3316,-1640,180),('vc',2700,-2000,0),('th',3008,-1420,90),('tf',3060,-1480,90)): M_(t,x,y,96,a)
    for i,k in enumerate(('ilona','verena','mircalla')): M_(k,2900+i*108,-2290,97,90)
    M_('wr',3560,-1960,97,90); M_('vc',3780,-2330,97,180)
    # gallery and library
    for t,y in(('vk',1080),('wr',1340)): M_(t,2432,y,96,-90)
    for t,x,y,l in(('wr',2900,1180,97),('vc',3240,1180,97),('wr',3300,1730,97)): M_(t,x,y,l)
    M_('archivist',3072,1500,97,180)
    for t,x,y,z in(('wr',2650,1250,224),('vk',3130,1000,224),('wr',3490,1300,448),('vk',2800,1920,448)): M_(t,x,y,97,z=z)
    for x,y in((2900,1420),(3240,1420),(3072,1290)): M_('wrs',x,y,96)
    # music room, nursery, mirrors
    for t,x,y,a in(('vc',1500,1130,180),('vk',1330,1020,-60),('wr',1010,880,0),('vk',1890,900,90),('vc',2100,890,-90),('wr',1984,1250,-90)): M_(t,x,y,96,a)
    # clock tower
    for x,y,z in((1200,1430,224),(1690,1430,224),(1300,2070,224),(1420,1840,-64),(1580,1700,-64)): M_('bt',x,y,96,z=z)
    M_('gg',1240,1560,97,0,z=608); M_('gg',1640,1540,97,180,z=608); M_('bt',1440,1390,97,z=608)
    M_('reaper',1380,1760,98,-60,z=992); 
    for x,y in((1240,1420),(1660,1960),(1250,2060)): M_('bts',x,y,96,z=992)
    # the keep
    for x,y,l in((3330,0,97),(3776,40,97),(3776,480,98),(3776,900,98)): M_('gg' if x==3330 or y==480 else 'ar',x,y,l,180 if x==3330 else -90)
    for t,x,y,a in(('ah',4420,760,180),('ar',4420,1100,180)): M_(t,x,y,98,a)
def castle(only=None,bounce=2):
    D=Dungeon('castle','Castle Dracula',(240,200),(0,0),61,27,'78 72 104'); D.m.ws['_bounce']=bounce; D.o=np.array([-704,-3488]); m=D.m; m.group('func_detail'); ROOMS.clear()
    layout(D); D.shell(); m.group('func_detail')
    for f in(entrance,greathall,bedroomkitchen,cellars,lab,chapelwing,library,upstairs,tower,belfry,keep,throne,people): m.group('func_detail'); (only is None or f.__name__ in only or f is people and 'people' in only) and f(D); assert not m.stk,(f.__name__,'push without pop')
    m.box(-255,-20,200,-254,-18,201,{'side':'tr_winproj','top':'tr_roseproj','bot':'tr_clkproj'},.1)                                # so that the pictures the lights throw are in the map's own list
    m.ent('info_player_start',(-150,0,30),angle=360); exits_(D); return D
def exits_(D):
    """one zone for the whole castle; the throne room has its own on top"""
    i=np.argwhere(~np.isnan(D.F)); lo=D.o+i.min(0)*32; hi=D.o+(i.max(0)+1)*32
    for b in((lo[0],lo[1],np.nanmin(D.F)-8,4672,hi[1],np.nanmax(D.K)),(4672,1600,600,hi[0],hi[1],1000)): D.brush('trigger_zone',b,zonename='Castle Dracula',music=4,pvp=2,message='Castle Dracula: levels 95 to 100. You are expected.')
def compile_(D,light=('-extra4','-soft'),fast=False):
    o=OUT_; os.makedirs(o,exist_ok=True); p=f'{o}/castle.map'; D.m.write(p); wad(D.m.tex|{'skip'},o+'/tremor_maps.wad'); b=p[:-4]+'.bsp'; os.chdir(o)
    t=run([BIN+'qbsp/qbsp','-nopercent','-leaktest','-bsp2','-wrbrushesonly','-maxnodesize','0','-tjunc','retopologize','-wadpath',o,p,b],True); print(t[-700:],flush=True)      # retopologize: no cracks and 18% fewer faces than the usual way
    run([BIN+'vis/vis',b],True); print('vis done',flush=True); run([BIN+'light/light','-nopercent','-threads','2','-wrnormals',*light,'-dirt','-bspxlit',b],True)
    strip(b); packn(b); print('castle brushes',D.m.nb,'monsters',len(D.mon),'size',os.path.getsize(b)//1024,'KB',flush=True)
if __name__=='__main__':
    import collections; on=[a[6:].split(',') for a in sys.argv if a.startswith('-only=')]; D=castle(on[0] if on else None,0 if '-fast' in sys.argv else 2); C_=collections.Counter(e['classname'] for e in D.m.ents); print(dict(C_),'monsters',len(D.mon),flush=True)
    if '-map' in sys.argv: os.makedirs(OUT_,exist_ok=True); D.m.write(OUT_+'/castle.map')
    else: compile_(D,() if '-fast' in sys.argv else ('-extra',) if '-extra' in sys.argv else ('-extra4','-soft'),'-fast' in sys.argv)
