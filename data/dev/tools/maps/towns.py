import sys; from bl import *; from parts import *; from vistas import pine,broadleaf,isle,crag,vines,wfall,noise1
def archtop(m,x0,x1,y0,y1,z1,mat,rise=None,n=6): R=(x1-x0)/2; r=rise or R; m.arch(x0,x1,y0,y1,z1-r-1.5,r,1.5,(mat,mat),n,1.,top=z1)
def poly(R,n,a0): return [(R*math.cos(2*math.pi*i/n+a0),R*math.sin(2*math.pi*i/n+a0)) for i in range(n)]
def merlons(m,x0,x1,y0,y1,z,mat,cap,w=26,g=20,h=26,round_=False):
    n=max(1,int((x1-x0+g)/(w+g))); s=(x1-x0-n*w)/(n+1)
    for i in range(n):
        a=x0+s+i*(w+s)
        if round_: m.hull([(p,y,q) for y in(y0,y1) for p,q in((a,z),(a+w,z),(a+w,z+h*.55),(a+w*.8,z+h*.88),(a+w/2,z+h),(a+w*.2,z+h*.88),(a,z+h*.55))],mat,1.)
        else: m.box(a,y0,z,a+w,y1,z+h,mat,1.); m.hull([(p,y,z+h) for p in(a-2,a+w+2) for y in(y0-2,y1+2)]+[(p,(y0+y1)/2,z+h+8) for p in(a,a+w)],cap,.7)
def tower(m,x,y,z0,z1,r,mat,trim,cap,n=12,sn=None,cone=None,win=None,base=1.15):
    m.cyl(x,y,z0,z0+(z1-z0)*.4,r*base,r*1.02,n,mat,1.); m.cyl(x,y,z0+(z1-z0)*.4,z1-26,r*1.02,r,n,mat,1.); m.cyl(x,y,z1-26,z1-8,r,r*1.16,n,trim,.8); m.cyl(x,y,z1-8,z1,r*1.2,r*1.2,n,cap,.7)
    if cone:
        m.tube(x,y,z1,z1+18,r*1.16,r*.98,n,mat,1.)
        for i in range(n):
            if i%2==0: a=2*math.pi*(i+.5)/n+math.pi/n; m.beam((x+r*1.06*math.cos(a),y+r*1.06*math.sin(a),z1+16),(x+r*1.06*math.cos(a),y+r*1.06*math.sin(a),z1+56),9,9,cone[2],.4)
        m.group('func_detail',50); h=cone[1]; m.cyl(x,y,z1+54,z1+54+h*.45,r*1.5,r*.78,n,cone[0],1.); m.cyl(x,y,z1+54+h*.45,z1+54+h,r*.78,0,n,cone[0],1.); m.group()
        if sn: m.group('func_detail',50); m.cyl(x,y,z1+54+h*.42,z1+58+h*.9,r*.86,r*.12,n,'tr_snow',1.); m.group()
    else:
        for i in range(n):
            if i%2: continue
            a0,a1=[2*math.pi*(i+q)/n+math.pi/n for q in(0,1)]; m.hull([(x+R*math.cos(t),y+R*math.sin(t),z) for t in(a0,a1) for R in(r*.98,r*1.18) for z in(z1,z1+26)],mat,1.); m.hull([(x+R*math.cos(t),y+R*math.sin(t),z1+26) for t in(a0,a1) for R in(r*.95,r*1.22)]+[(x+r*1.08*math.cos(t),y+r*1.08*math.sin(t),z1+34) for t in(a0,a1)],sn and 'tr_snow' or cap,.7)
def citywall(m,mat,trim,cap,z0,H,R=1205,n=12,gate='tr_door',sn=None,conem=None,twr=None,ban='tr_bansun',mer=False):
    P=poly(R,n,-math.pi/2+math.pi/n); ap=R*math.cos(math.pi/n); L=2*R*math.sin(math.pi/n); T=20
    for i in range(n):
        (x0,y0),(x1,y1)=P[i-1],P[i]; a=math.degrees(math.atan2(y1-y0,x1-x0))
        with m.push((x0+x1)/2,(y0+y1)/2,0,a):       # local -y points out of town
            segs=[(-L/2,L/2)] if i else [(-L/2,-118),(118,L/2)]
            for s0,s1 in segs:
                m.hull([(x,y,z) for x in(s0,s1) for y,z in((-T-16,z0),(T+6,z0),(-T,40),(T,40))],trim,1.); m.box(s0,-T,40,s1,T,H-10,mat,1.); m.box(s0,-T-5,H-10,s1,T+5,H,trim,.8)
                m.box(s0,-T-5,H,s1,-T+9,H+14,mat,1.); merlons(m,s0+50,s1-50,-T-5,-T+9,H+14,mat,sn and 'tr_snow' or cap,round_=mer)
                k=int((s1-s0)//150)
                for j in range(1,k+1): x=s0+(s1-s0)*j/(k+1); m.hull([(x+o*13,yy,zz) for o in(-1,1) for yy,zz in((T,z0),(T+24,z0),(T+20,60),(T,H-40))],trim,.8)
            if sn: 
                for s0,s1 in segs: m.box(s0+40,-T+10,H-1,s1-40,T+4,H+3,'tr_snow',1.)
    for i,(x,y) in enumerate(P): tower(m,x,y,z0,H+52,58,mat,trim,cap,12,sn,conem if (conem and i%3==0) else None)
    # gatehouse
    with m.push(0,-ap,0,0):
        for s in(-1,1):
            tower(m,s*158,-6,z0,H+96,66,mat,trim,cap,12,sn,twr); 
            with m.push(s*158,-6,0,0): m.box(-20,-68.5,66,20,-60,152,{'side':(ban,'fit')},1.); m.beam((-25,-66,153),(25,-66,153),8,4,'tr_boards',.4)
            m.ent('misc_walltorch1',(s*88,-46,92),yaw=270); m.ent('misc_walltorch1',(s*88,46,92),yaw=90); m.light((s*88,-62,112),160,wait=1.6); m.light((s*88,62,112),160,wait=1.6)
            m.box(min(s*78,s*112),-44,z0,max(s*78,s*112),44,H+20,mat,1.)
        m.arch(-78,78,-40,40,96,70,16,(trim,mat),10,.8,top=H+20); m.box(-112,-44,H+20,112,44,H+28,trim,.8); m.box(-112,-44,H+28,112,-32,H+42,mat,1.); m.box(-112,32,H+28,112,44,H+42,mat,1.); merlons(m,-100,100,-44,-32,H+42,mat,sn and 'tr_snow' or cap,round_=mer); merlons(m,-100,100,32,44,H+42,mat,sn and 'tr_snow' or cap,round_=mer)
        for k in range(9): m.beam((-64+k*16,-22,178-0),(-64+k*16,-22,150-(10 if k in(0,8) else 0)),4,4,'tr_iron',.4)   # raised portcullis teeth
        m.box(-76,-24,152,76,-20,157,'tr_iron',.4)
        for s in(-1,1):
            with m.push(s*77,26,0,180-s*12):      # both leaves lie back into the passage, clear of the torches
                m.box(-3 if s<0 else 0,0,17,3 if s<0 else 3,74,112,{'side':(gate,'fit')},1.) if 0 else m.box(-3,2,17,3,74,112,{'side':(gate,'fit')},1.)
def stall(m,x,y,a,cloth,w=110,d=60,goods='tr_boards',deck=0,serve=False):
    """d=60 is the old thin one (no room behind the counter), d=110 leaves 64 units for a vendor. serve: no crate in the middle of the
    counter, so the use trace (72 units, eye height) reaches the merchant behind it"""
    def ztop(yy): t=(yy+d/2+22)/(d+30); return 78+34*t-9*math.sin(math.pi*t)+1.2      # height of the cloth there
    with m.push(x,y,16,a):
        if deck: m.box(-w/2-5,-d/2-6,-14,w/2+5,d/2+5,deck,'tr_boards',.5)     # level floor: the town folk won't stand on sloping terrain
        for i in(-1,1): m.beam((i*w/2,-d/2,0),(i*w/2,-d/2,ztop(-d/2)),5,5,'tr_boards',.4); m.beam((i*w/2,d/2,0),(i*w/2,d/2,ztop(d/2)),5,5,'tr_boards',.4)
        N=5
        for k in range(N):
            f=lambda t:(-d/2-22+(d+30)*t,78+34*t-9*math.sin(math.pi*t)); a0,a1=f(k/N),f((k+1)/N); m.hull([(i*(w/2+10),yy,zz+o) for i in(-1,1) for yy,zz in(a0,a1) for o in(0,1.6)],cloth,1.)
        for k in range(8): p=-w/2-10+(w+20)*k/8; m.hull([(p,-d/2-22,78),(p+(w+20)/8,-d/2-22,78),(p+(w+20)/16,-d/2-23,66),(p,-d/2-21,78),(p+(w+20)/8,-d/2-21,78)],cloth,1.)
        m.box(-w/2+4,-d/2,0,w/2-4,-d/2+26,34,'tr_boards',.5); m.box(-w/2,-d/2-4,34,w/2,-d/2+30,38,'tr_boards',.5); m.box(-w/2+4,d/2-16,0,w/2-4,d/2-4,64,'tr_boards',.5)
        for k in range(5):
            c=-w/2+16+k*(w-32)/4
            if serve and k==2: m.r.random(); m.r.random((12,1)); m.r.uniform(0,360); continue      # same random numbers used up
            m.bev(c-8,-d/2+2,38,c+8,-d/2+22,45,'tr_boards',1,.4); m.rock((c,-d/2+12,46),7,['tr_clothr','tr_gold','tr_leaf','tr_terra','tr_clothc'][(k+int(abs(x)))%5],.3,12,(1,1.1,.6),.15)
def palm(m,x,y,z,h,s=1.):
    """the palms of the desert (models/palm1-3.glb) with something solid inside. They used to be built here out of hinged cards, and from below
    you saw the outer halves hanging in the sky (2026-12-28)"""
    g=m.cur; r=m.r; r.random(); r.uniform(18,46); m.rock_n=getattr(m,'rock_n',0)
    for i in range(11): r.uniform(-.15,.15); r.uniform(.05,.75)
    for i in range(4): r.random()
    k=int(abs(x*7+y*3))%3; H=(183,136,220)[k]; m.group('func_detail'); m.cyl(x,y,z-10,z+h*.62,7*s,5*s,8,'clip',.5)
    m.ent('misc_model',(x,y,z-2),yaw=int(abs(x+y))%360,model='models/palm%d.glb'%(k+1),scale=round(h/H*s,2)); m.cur=g
def frond(m,c,d,q,L,w):
    """texture u runs base->tip; split at the middle so it bends down"""
    n=np.cross(d,q); mid=c+d*L*.5; e=unit(d+np.array([0,0,-.75])); f=mid+e*L*.55
    m._card=m._cn%3; m._cn+=1
    for k,(a,b) in enumerate(((c,mid),(mid,f))):
        dd=unit(b-a); nn=unit(np.cross(dd,q)); P=[p+q*w/2*i+nn*.4*j for p in(a,b) for i in(-1,1) for j in(-1,1)]
        # map half of the texture on each part
        l=np.linalg.norm(b-a); org=m.R@a+m.t; U=m.R@dd; V=m.R@q; n0=len(m.grp.get(('x',),[])); m.hull(P,lambda t:'{tr_palm' if abs(np.dot(t,nn))>.9 else 'skip',1.,axis=q)
        key=[g for g in m.grp if g[0]=='func_illusionary' and ('_tr_part',str(m._card)) in g][0]; F=m.grp[key][-1]
        for i,s in enumerate(F):
            if s[3]=='{tr_palm': su=l*2/128; sv=w/128; F[i]=(*s[:4],U,-np.dot(org,U)/su+64*k,V,-np.dot(org,V)/sv+64,su,sv,None)
    m._card=None
def lamp(m,x,y,z=16,h=118,style=0,dl=True):
    if style==0:   # iron post with lantern
        m.bev(x-9,y-9,z-4,x+9,y+9,z+12,'tr_flags',2,.5); m.beam((x,y,z+10),(x,y,z+h),5,5,'tr_boards',.4); m.beam((x,y,z+h-6),(x+26,y,z+h-6),4,4,'tr_boards',.4); m.beam((x,y,z+h-26),(x+18,y,z+h-7),3,3,'tr_boards',.4); m.prop('lanternceil',(x+22,y,z+h-7))
    else: m.bev(x-9,y-9,z-4,x+9,y+9,z+12,'tr_flag',2,.5); m.beam((x,y,z+10),(x,y,z+h),6,6,'tr_logs',.4); m.beam((x-24,y,z+h-6),(x+24,y,z+h-6),4,5,'tr_boards',.4); [m.prop('lanternceil',(x+k*20,y,z+h-7)) for k in(-1,1)]
    m.light((x+20,y,z+h-36),140,wait=1.8)
    if dl: m.dlight((x+20,y,z+h-30),330)
def pots(m,x,y,z,n=3,mats=('tr_terra','tr_adobe','tr_mosaic')):
    for i in range(n):
        a=i*2.3; px,py=x+15*math.cos(a)*min(i,1.2),y+15*math.sin(a)*min(i,1.2); r=m.r.uniform(6,10); h=r*2.4; M_=mats[i%len(mats)]; m.cyl(px,py,z,z+h*.55,r*.55,r,10,M_,.4); m.cyl(px,py,z+h*.55,z+h*.85,r,r*.5,10,M_,.4); m.cyl(px,py,z+h*.85,z+h,r*.5,r*.66,10,M_,.4)
def adobe(m,w,d,h,mat='tr_adobe',up=None,door=0,wins=(-1,1),stairs=0,awn=None,dome=None,seed=0,fz=30,rug=True,bed=True,sidew=True,backw=True,dh=98,ban=None,furn=True):
    """local: front faces -y, centred. fz = interior floor height"""
    X,Y=w/2,d/2;T=14; z=fz; dk='tr_boards'
    m.bev(-X-8,-Y-8,-40,X+8,Y+8,z-6,'tr_sandblk',3,1.); m.box(-X+3,-Y+3,z-8,X-3,Y-3,z,'tr_flags',1.)
    dr=(door-33,door+33,z,z+dh); ws=[(c*w*.3-17,c*w*.3+17,z+44,z+88) for c in wins if abs(c*w*.3-door)>62]
    def wl(x0,x1,y,o,holes):
        a,b=sorted((y,y-o*T)); m.wall(x0,x1,a,b,z-6,z+h,mat,holes,1.)
        for q in holes:
            archtop(m,q[0],q[1],a,b,q[3],mat,rise=(28 if q is dr else 12))
            if q is not dr:
                m.box(q[0],min(y-o*8,y-o*6),q[2],q[1],max(y-o*8,y-o*6),q[3],{'side':('tr_lattice',.5)}); m.box(q[0]-5,min(y+o*5,y-o*T),q[2]-5,q[1]+5,max(y+o*5,y-o*T),q[2],'tr_sandblk',.6)
    wl(-X,X,-Y,-1,[dr]+ws); wl(-X,X,Y,1,[(-w*.22-17,-w*.22+17,z+48,z+90)] if backw else [])
    for s,a in((-1,-90),(1,90)):
        with m.push(0,0,0,a): wl(-Y+T,Y-T,-X,-1,[(-17,17,z+48,z+90)] if sidew and s!=stairs else [])
    # door surround, leaf, step
    m.box(dr[0]-9,-Y-5,z-6,dr[0],-Y+2,z+dh-28,'tr_sandblk',.6); m.box(dr[1],-Y-5,z-6,dr[1]+9,-Y+2,z+dh-28,'tr_sandblk',.6); m.arch(dr[0],dr[1],-Y-5,-Y+1,z+dh-29.5,28,9,'tr_mosaic',8,.5)
    with m.push(dr[0]-1,-Y+T+2,0,100): m.box(0,-1.5,z+.5,62,1.5,z+dh-30,{'side':('tr_doorb','fit')},.5)
    for i in range(2): m.bev(door-44-i*8,-Y-24-i*14,-20,door+44+i*8,-Y-6,z-5-i*7,'tr_flags',1,.8)
    # roof slab, parapet, beams
    H=z+h; m.box(-X+4,-Y+4,H-10,X-4,Y-4,H,{'top':('tr_adobew',1.),'bot':'tr_boards','side':mat},1.)
    for a,b,c,e in((-X-3,X+3,-Y-3,-Y+9),(-X-3,X+3,Y-9,Y+3),(-X-3,-X+9,-Y+9,Y-9),(X-9,X+3,-Y+9,Y-9)):
        if stairs and ((stairs>0 and a==X-9) or (stairs<0 and a==-X-3)): m.box(a,c,H,b,Y-9-54,H+18,mat,1.); continue
        m.bev(a,c,H,b,e,H+18,mat,2,1.)
    for x in(-X+4,X-4):
        for y in(-Y+4,Y-4): m.hull([(x+i*11,y+j*11,H+14) for i in(-1,1) for j in(-1,1)]+[(x+i*7,y+j*7,H+30) for i in(-1,1) for j in(-1,1)]+[(x,y,H+40)],mat,1.)
    nb=max(3,int(w/46))
    for i in range(nb): x=-X+22+(w-44)*i/(nb-1); m.beam((x,-Y-17,H-19),(x,Y+15,H-19),8,8,'tr_logs',.4,ends='tr_logend',round_=8)
    if stairs:       # outside stair to the roof
        s=stairs; n=int((H-16)//12); x0,x1=sorted((s*(X),s*(X+46)))
        for i in range(n): y=-Y+6+(d-70)*i/n; m.box(x0,y,-30,x1,Y-8,16+(H-16)*(i+1)/n,mat if i<n-1 else 'tr_flags',1.)
    if up:           # upper storey: x0,x1,y0,y1,h
        a,b,c,e,uh=up; m.box(a,c,H,b,e,H+uh,mat,1.); m.bev(a-4,c-4,H+uh,b+4,e+4,H+uh+12,'tr_sandblk',2,.8)
        for q in(0,1): x=a+(b-a)*(.28+.44*q); window(m,x-13,x+13,c,-1,H+30,H+66,'tr_window','tr_boards','tr_doorb')
        for i in range(4): x=a+14+(b-a-28)*i/3; m.beam((x,c-13,H+uh-9),(x,c+4,H+uh-9),7,7,'tr_logs',.4,ends='tr_logend',round_=8)
    if dome:
        cx,cy,r,dz,dm=dome; m.cyl(cx,cy,H-2,H+dz,r+3,r+3,16,mat,1.); m.cyl(cx,cy,H+dz,H+dz+7,r+8,r+8,16,'tr_mosaic',.6); m.group('func_detail',55); m.dome(cx,cy,H+dz+7,r,r*.95,dm,16,4,1.); m.group(); m.cyl(cx,cy,H+dz+r*.93,H+dz+r+26,3,1.5,6,'tr_gold',.4); m.rock((cx,cy,H+dz+r+14),6,'tr_gold',.3,14,(1,1,1),0)
    if awn:
        x0,x1=awn[0],awn[1]; m.hull([(x,y,zz+o) for x in(x0,x1) for y,zz in((-Y,z+dh+12),(-Y-62,z+dh-14)) for o in(0,1.6)],awn[2],1.)
        for x in(x0+3,x1-3): m.beam((x,-Y-59,16),(x,-Y-59,z+dh-13),4.5,4.5,'tr_boards',.4)
    if ban: m.box(ban-16,-Y-2.4,z+h*.42,ban+16,-Y+1,z+h-24,{'side':('tr_bansun','fit')}); m.beam((ban-20,-Y-1.5,z+h-23),(ban+20,-Y-1.5,z+h-23),4.5,3.5,'tr_boards',.4)
    # inside
    ix,iy=X-T,Y-T
    if rug: m.box(-ix*.5,-iy*.45,z,ix*.45,iy*.45,z+.7,{'top':('tr_rug','fit'),'side':'tr_clothr'})
    if furn: m.prop('table1',(ix*.1,0,z)); m.prop('chair1',(ix*.1-42,0,z),90); m.prop('chair1',(ix*.1+42,0,z),270); m.prop('candle',(ix*.1,0,z+26))
    if bed: m.prop('bed',(-ix+64,iy-32,z),0)
    m.box(ix-12,-iy*.2,z,ix,iy*.7,z+84,{'side':('tr_books','fit'),'top':'tr_boards'}); pots(m,ix-24,-iy+24,z); pots(m,-ix+22,-iy+22,z,2); m.prop('lanternceil',(0,0,z+h-26)); m.light((0,0,z+h-60),210,wait=1.3)
    m.dlight((0,0,z+h-52),300)
def ground(m,R,z,top,side,zb=-260,n=12,sc=2.):
    P=poly(R,n,-math.pi/2+math.pi/n)
    for i in range(n): m.hull([(x,y,zz) for x,y in((0,0),P[i-1],P[i]) for zz in(zb,z)],{'top':(top,sc),'side':side,'bot':side},1.5)
def skin(m,O,mat,R=1165,lo=13,sc=2.):
    """cover the places where the terrain rises through the town floor (64-unit terrain grid, 3 units proud)"""
    from trace import terr
    m.group('func_detail',80); x0=-(O[0]%64); y0=-(O[1]%64); n=0; H={}
    h=lambda x,y:H.setdefault((x,y),terr(O[0]+x+.01,O[1]+y+.01)-O[2]+3)
    for i in range(-20,21):
        for j in range(-20,21):
            x,y=x0+i*64,y0+j*64; c=[(x,y),(x+64,y),(x+64,y+64),(x,y+64)]
            if max(math.hypot(*p) for p in c)>R or max(h(*p) for p in c)<lo: continue
            for t in((0,1,2),(0,2,3)):
                P=[(*c[k],h(*c[k])) for k in t]
                if max(p[2] for p in P)>=lo: m.tri(*P,-30,mat,sc); n+=1
    m.group(); print('skin',n)
def road(m,p,q,w,z,mat,kerb,h=2.,cut=None,start=None):
    """a paved way with kerbs. Every town has a round square (r 300, rim 298-310) in the middle: the kerbs end in its rim instead of running on across it.
    cut: another road (p, q, w) that leaves this one: the kerb is left open where it does. start: the road (p, q, w) this one leaves, its kerbs begin there"""
    def ax(p,q): p=np.array(p,float); d=np.array(q,float)-p; L=np.linalg.norm(d); e=d/L; return p,e,np.array([-e[1],e[0]]),L
    p,e,n,L=ax(p,q)
    def cut_(o):        # the part of the line p + e*x + n*o that is outside the square
        a_=(p+n*o)@e; b_=304.**2-((p+n*o)@n)**2; x0=0. if np.linalg.norm(p+n*o)>304 else -a_+math.sqrt(b_); x1=L if np.linalg.norm(p+e*L+n*o)>304 else -a_-math.sqrt(b_); return x0,x1
    def meet(o,r,c):    # where the line at o beside this road crosses the line at c beside road r
        P,E,N,_=ax(*r[:2]); return ((P+N*c-p-n*o)@N)/(e@N)
    with m.push(p[0],p[1],0,math.degrees(math.atan2(e[1],e[0]))):
        if start is None: m.box(0,-w/2,z-8,L,w/2,z+h,mat,1.)
        else:           # begins along the other road's edge, not square
            k=start[2]/2*(1 if (p+e*L-np.array(start[0]))@ax(*start[:2])[2]>0 else -1); m.hull([(meet(o,start,k),o,q_) for o in(-w/2,w/2) for q_ in(z-8,z+h)]+[(L,o,q_) for o in(-w/2,w/2) for q_ in(z-8,z+h)],mat,1.)
        for s in(-1,1):
            x0,x1=cut_(s*(w/2+4)); a,b=sorted((s*w/2,s*(w/2+8))); P_=[(x0,x1)]
            if start is not None: x0=meet(s*(w/2+4),start,k*(1+8/start[2])); P_=[(x0,L)]
            if cut is not None and (np.array(cut[1])-p)@n*s>0: P_=[(x0,min(meet(s*(w/2+4),cut,c) for c in(-cut[2]/2,cut[2]/2))),(max(meet(s*(w/2+4),cut,c) for c in(-cut[2]/2,cut[2]/2)),x1)]
            for x0,x1 in P_: m.box(x0,a,z-8,x1,b,z+h+2,kerb,.8)
def dunewatch():
    m=M('dunewatch',101); m.sky(col='222 226 246'); m.group(); r=m.r
    ground(m,1225,16,'desert_sand','tr_sandblk'); citywall(m,'tr_sandblk','tr_flags','tr_flags',-260,168,mer=True); skin(m,(-17664,-10240,70),'desert_sand')
    m.group()
    for a,b,w in(((0,-1290),(0,-130),110),((130,0),(735,56),84),((-130,0),(-735,40),84),((0,130),(0,672),92),((100,95),(632,470),70),((-100,95),(-560,455),70)): road(m,a,b,w,16,'tr_cobbles','tr_flags')
    # causeway: the new terrain dips 40 units just outside the gate, so a level paved way bridges it out to the road
    m.hull([(x,y,z) for x in(-104,104) for y,z in((-1180,-90),(-1180,15.5),(-1640,-60),(-1640,20))],'tr_flags',.8)
    for q in(-1,1):
        for k in range(4): m.hull([(q*xx,y,z) for xx in(100,122) for y in(-1262-k*84,-1262-k*84-80) for z in(-90,29)],'tr_sandblk',.8); m.hull([(q*xx,y,z) for xx in(97,125) for y in(-1262-k*84,-1262-k*84-80) for z in(29,35)],'tr_flags',.7)
    m.cyl(0,0,8,18.5,300,300,24,'tr_cobbles',1.); m.tube(0,0,8,20,310,298,24,'tr_flags',.8)
    # oasis fountain
    m.tube(0,0,10,44,150,128,16,'tr_sandblk',.8); m.tube(0,0,44,50,155,123,16,'tr_flags',.7); m.cyl(0,0,12,21,130,130,16,{'top':('tr_mosaic',1.),'side':'tr_mosaic'}); m.tube(0,0,21,40,131,127,16,'tr_mosaic',.5)
    m.cyl(0,0,20,60,44,36,12,'tr_sandblk',.8); m.cyl(0,0,60,70,58,66,16,'tr_mosaic',.6); m.cyl(0,0,70,120,16,12,12,'tr_sandblk',.6); m.cyl(0,0,120,128,30,36,12,'tr_mosaic',.5); m.cyl(0,0,128,150,8,6,8,'tr_gold',.4); m.rock((0,0,160),13,'tr_gold',.4,18,(1,1,1),0)
    m.cur=('worldspawn',0); m.tube(0,0,21,40,128,45,16,'*swater4',1.); m.group(); m.ent('part_fountain',(0,0,150))
    for a,b,q in((65,207,205),(115,333,205),(245,225,272),(295,315,272)):      # between the roads: nothing stands on the paths across the square
        t=math.radians(a); c,s=math.cos(t),math.sin(t); palm(m,232*c,232*s,18,190+r.uniform(-20,30)); m.tube(232*c,232*s,16,30,30,22,10,'tr_sandblk',.6); t=math.radians(b); m.prop('stonebench',(q*math.cos(t),q*math.sin(t),18),b)
    # buildings
    with m.push(0,818,0,0): adobe(m,340,246,158,'tr_adobew',dome=(0,10,84,34,'tr_mosaic'),ban=-126,bed=False,furn=False,door=0,wins=(-1.05,1.05)); m.box(-104,24,30,104,44,72,'tr_boards',.5); m.box(-110,18,72,110,50,77,'tr_boards',.4); m.prop('prop_crate',(118,90,30),90); [column(m,x,-150,14,112,9,'tr_sandblk','tr_flags') for x in(-120,-64,64,120)]; m.box(-134,-164,126,134,-122,140,'tr_sandblk',.8); m.box(-140,-168,140,140,-122,146,'tr_flags',.7)
    with m.push(640,620,0,0): adobe(m,330,250,146,'tr_adobe',dome=(-70,20,58,26,'tr_mosaic'),up=(20,150,-40,110,96),awn=(-166,-72,'tr_awnb'),ban=120,wins=(-1.1,1.1))
    tower(m,452,690,-40,330,44,'tr_adobew','tr_mosaic','tr_flags',12); m.group('func_detail',55); m.dome(452,690,330,40,56,'tr_mosaic',12,4); m.group(); m.cyl(452,690,380,412,3,1.5,6,'tr_gold',.4)
    with m.push(-640,640,0,0): adobe(m,350,260,150,'tr_adobew',up=(-150,40,-60,110,104),stairs=1,awn=(60,166,'tr_awnr'),ban=-128,wins=(-1.05,1.05))
    with m.push(890,60,0,-90): adobe(m,290,230,140,'tr_adobe',stairs=-1,awn=(56,140,'tr_awnr'))
    with m.push(-890,60,0,90): adobe(m,290,230,140,'tr_adobew',up=(-130,20,-20,100,92),awn=(38,130,'tr_awnb'),ban=-104)
    with m.push(-700,-640,0,150): adobe(m,270,220,136,'tr_adobe',stairs=1,awn=(-124,-34,'tr_awnb'))
    with m.push(690,-590,0,-150): adobe(m,270,220,136,'tr_adobew',dome=(-20,10,66,24,'tr_terra'),awn=(36,124,'tr_awnr'))
    # souk around the merchant (-360,-425) and forge corner by the anvil (520,430)
    for x,y,a,c in((-360,-533,180,'tr_awnr'),(-525,-392,90,'tr_awnb'),(-220,-545,180,'tr_awnb'),(360,-495,180,'tr_awnr'),(502,-372,240,'tr_awnb')): stall(m,x,y,a,c,d=110,serve=x==-360)
    m.prop('prop_marketstall',(-520,-250,16),60); m.prop('prop_grindstone',(640,345,16),20); m.prop('prop_well',(-285,385,16)); m.prop('prop_signpost',(120,-330,18),200)
    # shade cloths strung over the main street
    for y,c in((-640,'tr_clothr'),(-760,'tr_clothc'),(-880,'tr_awnb')):
        for s in(-1,1): m.beam((s*98,y,10),(s*98,y,176),7,7,'tr_logs',.4,round_=6)
        N=6
        for k in range(N): f=lambda t:(-98+196*t,170-24*math.sin(math.pi*t)); (a0,z0),(a1,z1)=f(k/N),f((k+1)/N); m.hull([(x,y+j*34,zz+o) for x,zz in((a0,z0),(a1,z1)) for j in(-1,1) for o in(0,1.2)],c,1.)
    for x,y,h in((-420,180,210),(410,200,220),(-960,420,230),(960,400,220),(-980,-330,240),(1010,-280,220),(-380,-900,210),(330,-1000,220),(-300,900,230),(300,960,220),(-1000,-120,200),(820,-900,210),(-160,-300,200)): palm(m,x,y,16,h); (r.random()<.6) and m.rock((x+24,y-12,18),14,'tr_mesa',.7)
    for x,y in((-612,-318),(448,-585),(-190,700),(190,700),(-470,470),(780,430),(-1000,200),(1000,190),(-560,-700)): pots(m,x,y,16)
    for x,y in((-200,-900),(170,-540),(-300,560),(300,540),(-560,120),(560,-76)): lamp(m,x,y)
    for x,y,q in((-930,-520,52),(930,-500,52),(1010,300,50),(-1000,300,50)): m.rock((x,y,20),q,'tr_mesa',1.4,sq=(1.2,1,.8)); m.rock((x+50,y+24,14),q*.5,'tr_mesa',1.4); bush(m,x,y+q*1.2+30,14,22)      # beside the rock, not in it
    for x,y in((-612,-462),(-606,-424),(420,-420),(440,560),(-760,470)): m.prop('barrel',(x,y,16))
    return m
def dragonbeams(m,X,Y,ztop,k):
    for s in(-1,1):
        x=s*X
        for q in(-1,1): m.beam((x,q*14,ztop-14*k),(x,-q*38,ztop+44),5,12,'tr_boards',.4); m.hull([(x+i*3,-q*38+u,ztop+44+v) for i in(-1,1) for u,v in((q*8,-6),(-q*8,6),(-q*26,10),(-q*24,2),(q*2,14))],'tr_boards',.4)
def longhouse(m,w,d,h,rh,z=30,furn=True,**k):
    timber_house(m,w,d,h,rh,z,wall='tr_logsh',base='tr_field',frame='tr_boards',roof='tr_shingle',snow=7,found=70,over=20,**k)
    hw=d/2; kk=rh/hw; dragonbeams(m,w/2+24,hw,z+h+rh+10*math.hypot(1,kk),kk); furn and furnish(m,w,d,z,(k.get('chim') or (w*.22,1))[0]); m.dlight((0,0,z+h-40),300)
    m.group('func_detail_illusionary')
    for i in range(int(w/26)): x=-w/2+m.r.uniform(0,w); L=m.r.uniform(7,18); y=-hw-20; e=z+h-kk*20; m.cyl(x,y+1,e-L,e+5,.4,3.4,5,'tr_ice',.4)
    m.group()
def frosthaven():
    from trace import terr
    m=M('frosthaven',201); m.sky(col='206 222 255',kc='255 240 220'); m.group(); r=m.r; T=lambda x,y:terr(15104+x,14080+y)-230
    # the west road runs to the longhouse's door; the way to the terrace leaves it in line with the stairs, as wide as they are (2027-01-01)
    WEST=((-130,0),(-786,-90),84); BRANCH=((-478,16),(-633,214),96)
    ground(m,1225,16,'tr_snow','tr_graystone'); citywall(m,'tr_graystone','tr_field','tr_flag',-260,184,sn=1,ban='tr_banice',twr=('tr_slate',150,'tr_boards'),conem=('tr_slate',140,'tr_boards')); skin(m,(15104,14080,230),'tr_snow')
    for a,b,w in(((0,-1242),(0,-130),110),((130,0),(690,-60),84),WEST,((0,130),(0,640),92),((100,95),(560,455),70)): road(m,a,b,w,16,'tr_cobble','tr_flag',cut=BRANCH if (a,b,w)==WEST else None)     # the side roads end at the foot of the terrace stairs
    road(m,*BRANCH,16,'tr_cobble','tr_flag',start=WEST)
    m.steps(-90,90,-1330,-24,4,10,22,'tr_flag',.8,base=-90); m.box(-90,-1242,-90,90,-1196,16,'tr_flag',.8)      # the gate road starts behind the top step (it hung out over the stairs)
    m.cyl(0,0,8,18.5,300,300,24,'tr_cobble',1.); m.tube(0,0,8,20,310,298,24,'tr_flag',.8)
    # the great evergreen in the middle, hung with lanterns
    m.tube(0,0,10,44,140,116,16,'tr_field',.8); m.tube(0,0,44,51,145,111,16,'tr_flag',.7); m.group('func_detail',60); m.cyl(0,0,20,54,120,70,16,'tr_snow',1.); m.group()
    pine(m,0,0,44,470,165,'tr_pines',8,9)
    for i in range(16): t=i/16; a=i*2.4; R=150*(1-t*.86); z=44+470*(.12+.8*t); m.prop('lanternceil',(R*.86*math.cos(a),R*.86*math.sin(a),z+2))
    m.group('func_detail_illusionary'); m.hull([(0,0,560)]+[(0,0,512)]+[(q*math.cos(a),0,536+q*math.sin(a)) for a,q in((0,26),(math.pi,26))]+[(0,s*5,536) for s in(-1,1)],'tr_gold',.4); m.group()
    for a in range(0,360,45): t=math.radians(a+22); m.light((190*math.cos(t),190*math.sin(t),110),120,wait=1.6)
    m.dlight((0,-150,150),480); m.dlight((0,150,220),420)
    for a in(207,240,300,333): t=math.radians(a); m.prop('stonebench',(205*math.cos(t),205*math.sin(t),18),a)
    # raised terraces where the mountain pushes through the floor
    def terrace(P,z,mat='tr_field'):
        cx,cy=np.mean(P,0); m.prism(P,-60,z-8,mat,1.); m.hull([(cx+(x-cx)*1.015,cy+(y-cy)*1.015,q) for x,y in P for q in(z-8,z-2)],'tr_flag',.8); m.prism([(cx+(x-cx)*.985,cy+(y-cy)*.985) for x,y in P],z-4,z,'tr_snow',2.)
    TN=[(-1130,520),(-1120,250),(-880,250),(-560,500),(-500,930),(-640,1010),(-900,800)]; terrace(TN,122)
    TE=[(790,-520),(1130,-500),(1170,150),(1000,250),(830,150)]; terrace(TE,100)
    with m.push(-640,440,0,-38+180-0): pass
    # stairs up to the terraces
    with m.push(-700,300,0,38): m.steps(-56,56,-110,16,13,8.2,15,'tr_flag',.8,base=-20); [m.box(s*52-(8 if s<0 else 0),-92,-20,s*52+(0 if s<0 else 8),66,s and 134,'tr_field',.8) for s in(-1,1)] if 0 else None
    with m.push(766,-60,0,-90): m.steps(-56,56,-90,16,10,8.4,15,'tr_flag',.8,base=-20); m.box(-56,60,60,56,74,99.4,'tr_flag',.8)      # runs on into the terrace (it stopped 27 units short)
    # halls
    with m.push(66,826,0,0): longhouse(m,300,236,140,170,46,door=-66,furn=False,nst=4,wins=((-1,70),(1,-80),(1,80)),side=(0,),chim=(90,1)); m.box(-130,16,46,60,36,86,'tr_boards',.5); m.box(-136,10,86,66,42,91,'tr_boards',.4)
    with m.push(-760,640,0,38): longhouse(m,330,210,130,165,126,door=0,wins=((-1,-110),(-1,110),(1,-80),(1,80)),chim=(100,1))
    with m.push(640,640,0,0): longhouse(m,340,240,134,176,30,door=-60,wins=((-1,60),(-1,130),(1,-110),(1,110)),side=(-50,50),chim=(100,1))
    with m.push(975,-160,0,-90): longhouse(m,290,190,124,150,104,door=0,wins=((-1,-96),(-1,96),(1,0)),chim=(-90,1))
    with m.push(-900,-90,0,90): longhouse(m,300,210,128,160,30,door=0,wins=((-1,-100),(-1,100),(1,-90),(1,90)),chim=(90,1))
    with m.push(-780,-620,0,146): longhouse(m,280,200,126,156,40,door=0,wins=((-1,-92),(-1,92),(1,0)),chim=(-86,1))
    with m.push(640,-690,0,-150): longhouse(m,280,200,126,156,30,door=0,wins=((-1,-92),(-1,92),(1,0)),chim=(86,1))
    # trading post roofs for the merchant, woodyard for the lumberjack
    for x,y,a,c in((-360,-533,180,'tr_awnb'),(-525,-392,90,'tr_clothc'),(360,-495,180,'tr_awnb')): stall(m,x,y,a,c,d=110,serve=x==-360)
    for i in range(3):
        for j in range(4-i): m.beam((-470,370+j*17+i*8.5,23.6+i*14.5),(-390,370+j*17+i*8.5,23.6+i*14.5),17,17,'tr_logs',.4,ends='tr_logend',round_=8)
    for k in range(4): m.prop('lumberbundle',(-520+k*24,460+k*9,16),k*40)
    m.cyl(-540,350,16,42,16,14,10,{'top':('tr_logend','fit'),'side':'tr_bark'},.5); m.prop('prop_well',(285,385,16)); m.prop('prop_grindstone',(600,392,16),20); m.prop('prop_signpost',(120,-330,18),200); m.prop('prop_weaponstand',(700,494,16),180)
    # rune stones and ice crystals
    for x,y,a in((-200,320,20),(230,470,-30),(-170,-760,10),(190,-800,-14)): 
        with m.push(x,y,0,a): m.hull([(i*22,j*9,0) for i in(-1,1) for j in(-1,1)]+[(i*17,j*7,92) for i in(-1,1) for j in(-1,1)]+[(4,0,112)],'tr_cliffs',1.); m.box(-11,-9.6,30,11,-8,74,{'side':('tr_banice','fit')}); m.rock((0,0,18),26,'tr_snow',1.,14,(1.3,.9,.4))
    # pines and boulders keep clear of the halls (roof included), the wall, the roads and the terraces' edges
    HL=((66,826,0,300,236),(-760,640,38,330,210),(640,640,0,340,240),(975,-160,-90,290,190),(-900,-90,90,300,210),(-780,-620,146,280,200),(640,-690,-150,280,200)); RDS=(((0,-1290),(0,-130),55),((130,0),(690,-60),42),((-130,0),(-735,30),42),((0,130),(0,640),46),((100,95),(560,455),35),((-118,82),(-628,208),35),((690,-60),(830,-60),60),((-628,208),(-760,370),60))      # (as the roads were: everything that was placed around them stays where it is)
    def free(x,y,q):
        if max(x*math.cos(t)+y*math.sin(t) for t in np.arange(12)*math.pi/6)>1138-q: return False
        for hx,hy,ha,w,d in HL:
            t=math.radians(ha); u=(x-hx)*math.cos(t)+(y-hy)*math.sin(t); v=-(x-hx)*math.sin(t)+(y-hy)*math.cos(t)
            if abs(u)<w/2+26+q and -d/2-60-q<v<d/2+34+q: return False
        for a_,b_,w in RDS:
            p=np.array(a_,float); e=np.array(b_,float)-p; t=min(1,max(0,((x-p[0])*e[0]+(y-p[1])*e[1])/(e@e))); 
            if math.hypot(*(p+e*t-(x,y)))<w+12+q: return False
        for sx,sy in((-360,-533),(-525,-392),(360,-495)):
            if math.hypot(x-sx,y-sy)<95+q: return False
        return True
    def settle(x,y,q):
        for k in range(0,420,10):
            for i in range(1 if k==0 else 16):
                X,Y=x+k*math.cos(i*math.pi/8),y+k*math.sin(i*math.pi/8)
                if free(X,Y,q) and all(math.hypot(X-a_,Y-b_)>q+c_ for a_,b_,c_ in done): done.append((X,Y,q)); return X,Y
        return None
    from matplotlib.path import Path as MP
    def gz_(x,y,q):        # snow level: town floor, or the terrace it stands on
        for P_,z_ in((TN,122),(TE,100)):
            if MP(P_).contains_point((x,y)): return z_
        return 16
    done=[]
    for x,y,h in((-1010,20,210),(-1000,-330,230),(-420,740,220),(-330,-880,240),(-470,-860,200),(330,-960,220),(430,860,220),(900,480,230),(1000,560,200),(900,-760,220),(-1000,-560,220),(400,150,170),(-420,150,180),(860,860,210),(-560,-890,230)):
        p=settle(x,y,h*.34)
        if p is None: print('no room for pine',x,y); continue
        x,y=p; z=gz_(x,y,0); pine(m,x,y,z,h,h*.34,'tr_pines'); m.group('func_detail_illusionary',60); m.rock((x,y,z+2),44,'tr_snow',1.4,16,(1,1,.28)); m.group()
    for x,y,q in((-380,-790,95),(-300,-760,60),(320,-930,60),(880,-640,70),(-300,930,80),(1010,330,70)):
        p=settle(x,y,q*.8)
        if p is None: print('no room for rock',x,y); continue
        x,y=p; z=gz_(x,y,0); m.rock((x,y,z),q,'tr_cliffs',1.6,sq=(1.1,1,.9))
    m.group('func_detail',60)
    for x,y,q in((-200,-560,60),(220,-720,70),(-560,-240,80),(560,-240,60),(420,560,60),(-240,820,70),(560,240,64)): m.rock((x,y,10),q,'tr_snow',1.6,20,(1.3,1,.42))
    m.group()
    for x,y in((-200,-930),(170,-540),(-280,560),(290,540),(-640,62),(560,46)): lamp(m,x,y,style=1)
    for x,y in((-612,-462),(-606,-424),(420,-420),(440,652),(-420,470)): m.prop('barrel',(x,y,16))
    m.prop('lanternceil',(-700,300,200)) if 0 else None
    return m
def marblehouse(m,w,d,h,rh,z=16,door=0,ban=None,roof='tr_slate',col=True):
    X,Y=w/2,d/2;T=12; M_='tr_marble'
    m.bev(-X-10,-Y-10,-40,X+10,Y+10,z+8,'tr_flag',2,1.); f=z+10; m.box(-X+3,-Y+3,z,X-3,Y-3,f,('tr_marblef',1.) and 'tr_marblef',1.); H=f+h
    dr=(door-34,door+34,f,f+112); n=max(1,int((w/2-50)//72)); W=[(s*(72+i*62)-15,s*(72+i*62)+15,f+38,f+104) for i in range(n) for s in(-1,1) if 72+i*62+18<X-12]
    def wl(x0,x1,y,o,hs):
        a,b=sorted((y,y-o*T)); m.wall(x0,x1,a,b,f-4,H,M_,hs,1.)
        for q in hs:
            archtop(m,q[0],q[1],a,b,q[3],M_)
            R=(q[1]-q[0])/2; m.arch(q[0],q[1],min(y,y+o*4),max(y,y+o*4),q[3]-R-1.5,R,7,'tr_gold' if q is dr else 'tr_flag',8,.5)
            for x in(q[0]-7,q[1]): m.box(x,min(y,y+o*4),q[2]-2,x+7,max(y,y+o*4),q[3]-R-1.5,'tr_flag',.5)
            if q is not dr: m.box(q[0],min(y-o*7,y-o*5),q[2],q[1],max(y-o*7,y-o*5),q[3],{'side':('tr_windowc','fit')}); m.box(q[0]-10,min(y,y+o*7),q[2]-7,q[1]+10,max(y,y+o*7),q[2]-1,'tr_flag',.5)
        m.box(x0,min(y,y+o*5),f-4,x1,max(y,y+o*5),f+12,'tr_flag',.7) if dr not in hs else [m.box(a_,min(y,y+o*5),f-4,b_,max(y,y+o*5),f+12,'tr_flag',.7) for a_,b_ in((x0,q[0]-7) for q in [dr])]+[m.box(dr[1]+7,min(y,y+o*5),f-4,x1,max(y,y+o*5),f+12,'tr_flag',.7)]
    wl(-X,X,-Y,-1,[dr]+W); wl(-X,X,Y,1,W)
    sw=[(s*(d*.2)-15,s*(d*.2)+15,f+38,f+104) for s in(-1,1)]
    for a in(-90,90):
        with m.push(0,0,0,a): wl(-Y+T,Y-T,-X,-1,sw)
    for x in(-X,X):
        for y in(-Y,Y): m.box(x-9,y-9,f-4,x+9,y+9,H,M_,.8)
    m.box(-X-10,-Y-10,H,X+10,Y+10,H+7,'tr_flag',.7); m.box(-X-13,-Y-13,H+7,X+13,Y+13,H+12,'tr_gold',.6); m.box(-X+2,-Y+2,H-4,X-2,Y-2,H,'tr_boards',.8)
    m.group('func_detail'); i=min(X,Y)*.98; m.hull([(a*(X+18),b*(Y+18),H+12) for a in(-1,1) for b in(-1,1)]+[(a*max(4,X-i),b*max(4,Y-i),H+12+rh) for a in(-1,1) for b in(-1,1)],roof,1.)
    e=max(4,X-i),max(4,Y-i); m.box(-e[0]-3,-e[1]-3,H+10+rh,e[0]+3,e[1]+3,H+17+rh,'tr_gold',.5)
    for a in(-1,1): x=a*max(0,X-i) if X>=Y else 0; y=0 if X>=Y else a*max(0,Y-i); m.cyl(x,y,H+15+rh,H+44+rh,3.5,1,6,'tr_gold',.4)
    with m.push(dr[0]-1,-Y+T+2,0,100): m.box(0,-1.5,f+.5,64,1.5,f+76,{'side':('tr_doorb','fit')})
    for k in range(2): m.bev(door-52-k*12,-Y-26-k*14,-10,door+52+k*12,-Y-8,f-4-k*6,'tr_flag',1,.8)
    if ban:
        for x in ban: m.box(x-15,-Y-7,f+44,x+15,-Y-5.4,f+h-16,{'side':('tr_banstar','fit')}); m.beam((x-19,-Y-7,f+h-15),(x+19,-Y-7,f+h-15),3.5,3.5,'tr_gold',.4)
    m.box(-X*.5,-Y*.4,f,X*.45,Y*.4,f+.6,{'top':('tr_rug','fit'),'side':'tr_clothr'}); m.prop('table1',(0,0,f)); m.prop('chair1',(-42,0,f),90); m.prop('chair1',(42,0,f),270); m.prop('candle',(0,0,f+26)); m.prop('bed',(-X+62,Y-46,f),0); m.box(X-T-13,-Y*.5,f,X-T,Y*.5,f+88,{'side':('tr_books','fit'),'top':'tr_boards'}); m.light((0,0,f+h-40),210,'0.85 0.9 1',1.3)
def spiretower(m,x,y,z,r,h,cone,n=16,bal=True):
    M_='tr_marble'; m.cyl(x,y,z-40,z+18,r*1.24,r*1.2,n,'tr_flag',1.); m.cyl(x,y,z+18,z+30,r*1.16,r*1.08,n,'tr_flag',.7); m.cyl(x,y,z+30,z+h*.62,r*1.04,r*.92,n,M_,1.); m.cyl(x,y,z+h*.62,z+h*.62+16,r*.94,r*1.22,n,'tr_flag',.7); m.cyl(x,y,z+h*.62+16,z+h*.62+22,r*1.28,r*1.28,n,'tr_gold',.6)
    zb=z+h*.62+22
    if bal:
        for i in range(n):
            a=2*math.pi*(i+.5)/n; b=a+2*math.pi/n; R=r*1.2; m.cyl(x+R*math.cos(a),y+R*math.sin(a),zb,zb+24,3,2.4,6,M_,.4); m.beam((x+R*math.cos(a),y+R*math.sin(a),zb+26),(x+R*math.cos(b),y+R*math.sin(b),zb+26),6,5,'tr_flag',.5)
    m.cyl(x,y,zb,z+h,r*.8,r*.76,n,M_,1.); m.cyl(x,y,z+h,z+h+10,r*.8,r*1.0,n,'tr_flag',.7); m.cyl(x,y,z+h+10,z+h+16,r*1.04,r*1.04,n,'tr_gold',.6); m.group('func_detail',50); m.cyl(x,y,z+h+16,z+h+16+cone*.3,r*1.16,r*.66,n,'tr_slate',1.); m.cyl(x,y,z+h+16+cone*.3,z+h+16+cone,r*.66,0,n,'tr_slate',1.); m.group(); m.cyl(x,y,z+h+8+cone,z+h+52+cone,4,1,6,'tr_gold',.4); m.rock((x,y,z+h+22+cone),8,'tr_gold',.3,14,(1,1,1),0)
    for k,(zz,hh) in enumerate(((z+70,62),(z+h*.38,62),(zb+(z+h-zb)*.25,min(60,(z+h-zb)*.6)))):
        for a in range(0,360,90):
            aa=a+(45 if k==1 else 0)
            with m.push(x,y,0,aa+90): R=(r*1.02 if k<2 else r*.80)*math.cos(math.pi/n)+.6; m.box(-12,-R-1.5,zz,12,-R+4,zz+hh,{'side':('tr_windowc','fit')}); m.arch(-12,12,-R-4,-R+2,zz+hh-2,12,5,'tr_flag',6,.5); [m.box(s-2.5,-R-4,zz-2,s+2.5,-R+2,zz+hh,'tr_flag',.5) for s in(-14,14)]; m.box(-19,-R-6,zz-7,19,-R+2,zz-1,'tr_flag',.5)
def aetherion():
    m=M('aetherion',301); m.sky(col='220 224 255',kc='255 240 214'); r=m.r; RR=1500
    # floating rock under the city (visual), solid plinth on top
    h,e=isle(m,1560,1500,301,10,top='tr_grass',rim=30,hill=0,flat=[(0,0,3000,-34)],stal=16,sc=3.)
    m.group(); N=24; P=poly(RR,N,math.pi/N)
    for i in range(N): m.hull([(x,y,z) for x,y in((0,0),P[i-1],P[i]) for z in(-60,14)],{'top':('tr_flag',2.),'side':('tr_marble',1.)},1.)
    for i in range(N):
        (x0,y0),(x1,y1)=P[i-1],P[i]; a=math.degrees(math.atan2(y1-y0,x1-x0)); L=math.hypot(x1-x0,y1-y0)
        with m.push((x0+x1)/2,(y0+y1)/2,0,a):
            m.box(-L/2,-12,-14,L/2,24,4,'tr_flag',.8); m.box(-L/2,0,14,L/2,14,24,'tr_flag',.7); m.box(-L/2,-1,46,L/2,15,53,'tr_flag',.7)
            for k in range(9): q=-L/2+L*(k+.5)/9; m.cyl(q,7,24,46,5,3.4,8,'tr_marble',.4)
            m.bev(-L/2-13,-8,-4,-L/2+13,20,62,'tr_marble',2,.7); m.hull([(-L/2+i_*16,j,62) for i_ in(-1,1) for j in(-11,23)]+[(-L/2,6,80)],'tr_slate',.6)
            if i%2==0: m.rock((-L/2,6,86),9,'tr_gold',.4,14,(1,1,1),0)
            if i%4==1: ivy(m,0,-13,2,L*.8,170,0)
    # plaza rings and avenues
    m.cyl(0,0,8,17,400,400,24,{'top':('tr_marblef',2.),'side':'tr_marble'}); m.tube(0,0,8,20,412,396,24,'tr_gold',.8)
    AV=[270,330,30,150,210]
    for a in AV:
        with m.push(0,0,0,a): m.box(396,-62,8,1440,62,16,{'top':('tr_marblef',1.5),'side':'tr_marble'}); [m.box(396,min(s*62,s*70),8,1440,max(s*62,s*70),19,'tr_flag',.7) for s in(-1,1)]
    m.cyl(0,-1026,8,17,170,170,24,{'top':('tr_mosaic',1.),'side':'tr_marble'}); m.tube(0,-1026,8,19,178,168,24,'tr_gold',.8)
    m.cyl(340,-1026,8,18,96,92,16,{'top':('tr_mosaic',.8),'side':'tr_marble'}); m.tube(340,-1026,8,21,102,92,16,'tr_gold',.8)
    for a in(45,135,225,315): t=math.radians(a); x,y=340+98*math.cos(t),-1026+98*math.sin(t); m.cyl(x,y,14,96,9,7,8,'tr_marble',.5); m.group('func_detail_illusionary'); m.hull([(x,y,100),(x,y,138)]+[(x+9*math.cos(q),y+9*math.sin(q),116) for q in np.arange(5)*1.257],'tr_crystal',.4); m.group()
    # the heart crystal
    for i in range(4): m.cyl(0,0,10+i*9,19+i*9,190-i*24,188-i*24,16,'tr_flag' if i%2 else 'tr_marble',.8)
    m.cyl(0,0,46,52,112,112,16,'tr_gold',.6)
    for i in range(6):
        a=2*math.pi*i/6; x,y=132*math.cos(a),132*math.sin(a); m.bev(x-13,y-13,30,x+13,y+13,58,'tr_flag',2,.5)
        for k in range(5): f=lambda t:(np.array([math.cos(a),math.sin(a),0])*(132-62*t**1.6)+np.array([0,0,56+210*t])); m.beam(f(k/5),f((k+1)/5.),20-2.5*k,20-2.5*k,'tr_marble',.6)
    m.group('func_bob',0,height='9',count='7'); m.hull([(0,0,96),(0,0,390)]+[(56*math.cos(a),56*math.sin(a),z) for a,z in((i*1.047,(200,248)[i%2]) for i in range(6))]+[(44*math.cos(a+.52),44*math.sin(a+.52),z) for a,z in((i*1.047,(290,170)[i%2]) for i in range(6))],'tr_crystal',1.2); m.group()
    for i in range(5):
        a=2*math.pi*i/5+.3; x,y=210*math.cos(a),210*math.sin(a); m.group('func_bob',0,height='7',count=str(4+i%3),phase=str(round(i*.2,2)),spawnflags='4',_tr_part=str(i)); z=170+i*22; m.hull([(x,y,z-26),(x,y,z+34)]+[(x+11*math.cos(q),y+11*math.sin(q),z) for q in np.arange(5)*1.257],'tr_crystal',.5)
    m.group(); m.light((0,0,240),190,'0.6 0.78 1',1.2); [m.dlight((d*230,e_*230,150),520,'0.6 0.7 1') for d,e_ in((1,.4),(-1,.4),(.0,-1))]
    # sanctum to the north
    with m.push(0,830,0,0):
        for i in range(5): m.bev(-300+i*14,-250+i*16,-20,300-i*14,250-i*8,14+(i+1)*9,'tr_flag' if i%2 else 'tr_marble',2,1.)
        z=59
        for x in(-216,-154,-92,92,154,216): column(m,x,-160,z,190,15,'tr_marble','tr_flag')
        m.wall(-230,230,-110,-94,z,z+190,'tr_marble',[(-40,40,z,z+140),(-170,-130,z+40,z+140),(130,170,z+40,z+140)],1.); archtop(m,-40,40,-110,-94,z+140,'tr_marble'); m.arch(-40,40,-116,-108,z+98.5,40,10,'tr_gold',10,.6)
        for s in(-1,1): archtop(m,s*150-20,s*150+20,-110,-94,z+140,'tr_marble'); m.box(s*150-20,-104,z+40,s*150+20,-101,z+140,{'side':('tr_windowc','fit')}); m.box(s*84-22,-113,z+46,s*84+22,-111,z+168,{'side':('tr_banstar','fit')})
        for s in(-1,1): m.box(min(s*214,s*230),-94,z,max(s*214,s*230),190,z+190,'tr_marble',1.)
        m.wall(-214,214,174,190,z,z+190,'tr_marble',[(-26,26,z+50,z+160)],1.); m.box(-26,180,z+50,26,183,z+160,{'side':('tr_windowc','fit')}); archtop(m,-26,26,174,190,z+160,'tr_marble')
        m.box(-246,-190,z+190,246,206,z+212,'tr_marble',1.); m.box(-252,-196,z+212,252,212,z+220,'tr_gold',.7); m.hull([(i*260,-204,z+220) for i in(-1,1)]+[(0,-204,z+290)]+[(i*260,-120,z+220) for i in(-1,1)]+[(0,-120,z+290)],lambda n:'tr_slate' if n[2]>.2 else 'tr_marble',1.)
        m.cyl(0,40,z+214,z+300,150,146,20,'tr_marble',1.); m.cyl(0,40,z+300,z+308,156,156,20,'tr_gold',.7); m.group('func_detail',50); m.dome(0,40,z+308,146,140,'tr_slate',20,5,1.); m.group(); m.cyl(0,40,z+440,z+466,24,20,10,'tr_marble',.6); m.dome(0,40,z+466,24,30,'tr_gold',10,3,.5); m.cyl(0,40,z+494,z+540,4,1,6,'tr_gold',.4)
        for i in range(10): 
            with m.push(0,40,0,i*36): m.box(-13,-149,z+232,13,-144,z+288,{'side':('tr_windowc','fit')})
        m.box(-36,-90,z,36,150,z+.8,{'top':('tr_clothb',1.),'side':'tr_clothb'}); [column(m,s*120,y,z,188,12,'tr_marble','tr_gold') for s in(-1,1) for y in(-20,70)]; m.bev(-50,110,z,50,160,z+16,'tr_flag',2,.7); m.group('func_detail_illusionary'); m.hull([(0,135,z+30),(0,135,z+110)]+[(15*math.cos(q),135+15*math.sin(q),z+66) for q in np.arange(6)*1.047],'tr_crystal',.6); m.group()
        m.light((0,40,z+130),230,'0.7 0.82 1',1.); m.dlight((0,40,z+130),420,'0.65 0.78 1'); [m.prop('candelabra',(s*70,100,z)) for s in(-1,1)] if 0 else None
    # great towers, houses, gardens
    for a,rad,rr,hh,c in((60,980,104,520,300),(120,980,104,560,320),(0,1120,92,430,260),(180,1120,92,450,270),(300,1080,80,380,230),(240,1080,80,380,230)): t=math.radians(a); spiretower(m,rad*math.cos(t),rad*math.sin(t),16,rr,hh,c)
    HS=((-20,760,250,190),(20-2,1330,0,0),(200,760,250,190),(52,620,230,170),(128,620,230,170),(-52,700,220,180),(232,700,220,180),(12,760,210,170),(168,760,210,170))
    for a,rad,w,d in HS:
        if not w: continue
        t=math.radians(a); x,y=rad*math.cos(t),rad*math.sin(t)
        with m.push(x,y,0,a-90 if 1 else 0): marblehouse(m,w,d,150,96,16,ban=(-w/2+22,w/2-22) if w>225 else None)
    for a,rad in((-8,1290),(8,1300),(172,1290),(188,1300),(75,1290),(105,1290),(-36,880),(216,880),(-36,1260),(216,1260),(45,1330),(135,1330),(-70,1290),(250,1290)):
        t=math.radians(a); x,y=rad*math.cos(t),rad*math.sin(t); m.tube(x,y,10,30,60,50,12,'tr_marble',.7); m.tube(x,y,30,35,63,47,12,'tr_flag',.6); m.cyl(x,y,12,28,51,51,12,'tr_grass',1.); broadleaf(m,x,y,26,r.uniform(190,240),r.uniform(84,104),lean=6)
    for a in(-42,-78,222,258,42,138,-18,198): 
        t=math.radians(a); x,y=470*math.cos(t),470*math.sin(t); m.bev(x-26,y-26,10,x+26,y+26,34,'tr_marble',2,.6); m.box(x-22,y-22,30,x+22,y+22,36,'tr_grass',1.); bush(m,x,y,32,27,cards=4)
    for a in AV:
        for q in(560,900):
            t=math.radians(a); c,s=math.cos(t),math.sin(t)
            for k in(-1,1):
                x,y=q*c-k*92*s,q*s+k*92*c
                if math.hypot(x-340,y+1026)<150: continue
                m.bev(x-9,y-9,10,x+9,y+9,30,'tr_flag',2,.5); m.cyl(x,y,30,116,5,3.5,8,'tr_marble',.4); m.cyl(x,y,116,121,10,10,8,'tr_gold',.4); m.group('func_detail_illusionary'); m.hull([(x,y,122),(x,y,154)]+[(x+7*math.cos(w_),y+7*math.sin(w_),136) for w_ in np.arange(5)*1.257],'tr_crystal',.3); m.group(); m.light((x,y,150),130,'0.62 0.76 1',1.8)
            if q==560: m.dlight((q*c,q*s,130),420,'0.6 0.72 1')
    # satellite rocks
    for x,y,z,R in((1980,700,-160,150),(-1950,520,120,130),(-1700,-1250,-260,140),(1500,-1480,60,120)):
        with m.push(x,y,z,0): isle(m,R,R*1.7,int(R),5,rim=10,hill=16,stal=3,sc=2.); m.group(); carved(m,0,0,6,1.0,40*r.random()*4) if R in(150,140) else broadleaf(m,0,0,10,R*1.3,R*.55,lean=10)
    return m
from vistas import carved
def tent(m,x,y,z,a,w=120,d=150,h=104,c='tr_clothc',open_=True):
    with m.push(x,y,z,a):
        for s in(-1,1):
            f=lambda t:(s*(w/2)*(1-t)*(1+.0*t),h*t-10*math.sin(math.pi*t)); K=4
            for k in range(K): (u0,v0),(u1,v1)=f(k/K),f((k+1)/K); m.hull([(u+s*o*0,y_,v+o) for u,v in((u0,v0),(u1,v1)) for y_ in(-d/2,d/2) for o in(0,1.6)],c,1.)
        m.beam((0,-d/2-12,h+1),(0,d/2+12,h+1),4.5,4.5,'tr_logs',.4,round_=6)
        for y_ in(-d/2+2,d/2-2):
            for s in(-1,1): m.beam((s*w*.5,y_,-20),(-s*8,y_,h+16),5,5,'tr_logs',.4,round_=6)
        m.hull([(-w/2+3,d/2-6,0),(w/2-3,d/2-6,0),(0,d/2-6,h-2),(-w/2+3,d/2-4.6,0),(w/2-3,d/2-4.6,0),(0,d/2-4.6,h-2)],c,1.)
        for s in(-1,1): m.hull([(s*w*.48,-d/2+4,0),(s*w*.26,-d/2-12,0),(s*3,-d/2+4,h-6),(s*w*.48,-d/2+5.4,0),(s*w*.26,-d/2-10.6,0),(s*3,-d/2+5.4,h-6)],c,1.)
        m.box(-w*.31,-d*.11,-48,w*.06,d*.37,1,'tr_boards',.5); m.box(-w*.3,-d*.1,1,w*.05,d*.36,5,'tr_clothr',.7); m.bev(-w*.28,d*.24,4,w*.03,d*.36,11,'tr_clothc',2,.5)
def banditcamp():
    from trace import terr
    m=M('banditcamp',401); m.sky(); m.group(); r=m.r; O=(-6500,14600,300); T=lambda x,y:terr(O[0]+x,O[1]+y)-O[2]
    def log(x,y,zb,zt,w,tip=True):
        a=r.uniform(-.03,.03,2)*(zt-zb)*.6; m.beam((x,y,zb),(x+a[0],y+a[1],zt),w,w,'tr_logs',.5,round_=7,taper=.93)
        if tip: b=np.array([x+a[0],y+a[1],zt]); m.cyl(b[0],b[1],zt-1,zt+w*1.1,w*.47,0,7,'tr_boards',.4)
    R=505; step=2.35; rail=[]
    a=141.
    while a<=420:
        if abs(((a%360)-270))<9: a+=step; rail.append(None); continue
        t=math.radians(a); rr=R+60*math.exp(-(((a%360)-32)/15)**2)+r.uniform(-5,5); x,y=rr*math.cos(t),rr*math.sin(t); g=T(x,y); H=g+r.uniform(118,146); log(x,y,g-40,H,r.uniform(20,24)); rail.append((x*.968,y*.968,g+74)); a+=step
    for p,q in zip(rail[::3],rail[3::3]):
        if p and q: m.beam(p,q,8,9,'tr_logs',.4,round_=6)
        if p and q and r.random()<.4: g=T(p[0]*.86,p[1]*.86); m.beam(p,(p[0]*.86,p[1]*.86,g-6),8,8,'tr_logs',.4,round_=6)
    for a in(134,128,122,66,60): t=math.radians(a); x,y=510*math.cos(t),510*math.sin(t); m.rock((x,y,T(x,y)+10),95,'tr_cliffm',2.,sq=(1,1,1.1))
    # gate on the south side
    gy=-R; g=T(0,gy)
    for s in(-1,1):
        for k in range(3): log(s*(84+k*22),gy+(4 if k%2 else -6),g-40,g+176+(-10*k),25)
        m.box(s*60-14,gy-17,g+74,s*60+14,gy-15,g+148,{'side':('tr_banskull','fit')}) if 0 else None
        with m.push(s*72,gy+10,0,s*28 if s>0 else 180-28): m.box(0,-3,g+2,66,3,g+118,{'side':('tr_door','fit')})
        m.ent('misc_walltorch1',(s*84,gy-22,g+84),yaw=270); m.light((s*84,gy-40,g+104),170,wait=1.5)
    m.beam((-118,gy,g+158),(118,gy,g+158),16,18,'tr_logs',.5,round_=7); m.beam((-108,gy,g+136),(108,gy,g+136),10,11,'tr_logs',.5,round_=7); m.box(-30,gy-12,g+82,30,gy-4,g+150,{'side':('tr_banskull','fit')}); 
    for x in range(-104,105,26): m.cyl(x,gy,g+164,g+190,5,0,6,'tr_boards',.3)
    # watch towers
    def wt(x,y,a,h=170):
        g=T(x,y)
        with m.push(x,y,g,a):
            for i in(-1,1):
                for j in(-1,1): m.beam((i*50,j*50,-60),(i*38,j*38,h+96),11,11,'tr_logs',.4,round_=6)
            for q in range(2):
                for s in(-1,1): z=30+q*66; m.beam((-48,s*47,z),(44,s*44,z+58),5,6,'tr_logs',.4); m.beam((s*47,-46,z+58),(s*44,44,z),5,6,'tr_logs',.4)
            m.box(-58,-58,h-8,58,58,h,'dlv_wood1b',1.)
            for i in range(4):
                with m.push(0,0,0,i*90): m.beam((-56,-54,h+34),(56,-54,h+34),5,6,'tr_boards',.4); m.beam((-56,-54,h+18),(56,-54,h+18),4,5,'tr_boards',.4); [m.box(-52+k*21,-56,h,-44+k*21,-53,h+30,'tr_boards',.4) for k in range(6)]
            m.hull([(i*70,j*70,h+94) for i in(-1,1) for j in(-1,1)]+[(0,0,h+152)],'tr_thatch',1.); m.prop('barrel',(-27,25,h)); m.box(-16,-61,h-66,16,-57,h-4,{'side':('tr_banskull','fit')})
            for k in range(int((h+4)/13)): m.box(-9,59,k*13+4,9,63,k*13+7,'tr_boards',.4)
            for s in(-1,1): m.beam((s*9,61,-20),(s*9,61,h+26),4,4,'tr_logs',.4)
            m.prop('lanternceil',(0,0,h+92)); m.light((0,0,h+60),150)
    wt(-190,-400,12); wt(430,60,-80); wt(-420,90,70,150)
    # leader's hall on a log platform against the slope
    with m.push(0,236,0,0):
        z=T(0,150)+14; 
        z=30
        m.box(-170,-60,z-10,170,130,z,'dlv_wood1b',1.)
        for x in np.linspace(-164,164,8): m.beam((x,-58,z-6),(x,-58,z-120),13,13,'tr_logs',.4,round_=7); m.beam((x,-64,z-5),(x,132,z-5),12,12,'tr_logs',.4,ends='tr_logend',round_=7)
        X=136;D0,D1=-20,128
        for k in range(8):
            zz=z+8+k*15
            for y in(D0,D1): 
                if y==D0: [m.beam((a_,y,zz),(b_,y,zz),16,16,'tr_logs',.4,ends='tr_logend',round_=8) for a_,b_ in(((-X-14,-32),(32,X+14)) if k<7 else ((-X-14,X+14),))]
                else: m.beam((-X-14,y,zz),(X+14,y,zz),16,16,'tr_logs',.4,ends='tr_logend',round_=8)
            for x in(-X,X): m.beam((x,D0-14,zz+7),(x,D1+14,zz+7),16,16,'tr_logs',.4,ends='tr_logend',round_=8)
        gable_roof(m,-X,X,D0,D1,z+128,92,over=34,mat='tr_thatch'); [m.hull([(x+o,D0,z+126),(x+o,D1,z+126),(x+o,(D0+D1)/2,z+216)] and [(x+oo,yy,zz_) for oo in(-4,4) for yy,zz_ in((D0,z+122),(D1,z+122),((D0+D1)/2,z+216))],'tr_boards',.6) for x in(-X,X) for o in(0,)]
        for s in(-1,1): m.box(s*84-22,D0-11,z+22,s*84+22,D0-5,z+102,{'side':('tr_banskull','fit')}); m.ent('misc_walltorch1',(s*44,D0-12,z+70),yaw=270)
        m.box(-60,20,z,60,100,z+.7,{'top':('tr_rug','fit'),'side':'tr_clothr'}); m.box(-20,96,z,20,122,z+26,'tr_boards',.5); m.box(-22,112,z+26,22,122,z+76,'tr_boards',.5); [m.box(q,94,z+26,q+6,114,z+42,'tr_boards',.4) for q in(-22,16)]
        m.prop('treasure_chest' if 0 else 'prop_crate',(96,90,z),10); m.prop('table1',(-90,70,z)); m.prop('candle',(-90,70,z+26)); m.prop('barrel',(108,10,z)); m.light((0,40,z+90),260); m.dlight((0,-60,z+90),420)
    # steps down from the platform: planks
    for i in range(5): z=30-(i+1)*9; m.box(-46,176-0-(i+1)*17,z-8,46,176-i*17+2,z,'dlv_wood1b',.7)
    # tents, fire, stores, cage, racks
    for x,y,a,c in((-392,-60,78,'tr_clothc'),(-345,-225,112,'tr_clothr'),(388,-150,-78,'tr_clothc'),(318,-305,-48,'tr_clothr')): g=min(T(x,y),T(x+40,y+40),T(x-40,y-40))+3; tent(m,x,y,g,a,c=c)
    g=T(60,-170); 
    for i in range(10): t=2*math.pi*i/10; m.rock((60+30*math.cos(t),-170+30*math.sin(t),g+3),9,'tr_cliff',.6,12)
    for i in range(5): t=2*math.pi*i/5; m.beam((60+22*math.cos(t),-170+22*math.sin(t),g+2),(60,-170,g+22),7,7,'tr_logs',.3,round_=6)
    for s in(-1,1): m.beam((60+s*40,-170,g-10),(60+s*40,-170,g+62),5,5,'tr_logs',.4); 
    m.beam((14,-170,g+60),(106,-170,g+60),4,4,'tr_logs',.4); m.prop('prop_cauldron',(60,-170,g+26),0,scale='.8')
    m.light((60,-170,g+40),330,'1 0.5 0.18',1.1); m.dlight((60,-170,g+60),520,'1 0.5 0.18')
    for a in(30,150,270): t=math.radians(a); x,y=60+92*math.cos(t),-170+92*math.sin(t); gg=T(x,y); d=np.array([-math.sin(t),math.cos(t)])*34; m.beam((x-d[0],y-d[1],gg+9),(x+d[0],y+d[1],gg+9),18,18,'tr_logs',.4,ends='tr_logend',round_=8)
    x,y=190,-392; g=T(x,y)     # prisoner cage
    with m.push(x,y,g,20):
        m.box(-42,-42,-14,42,42,4,'tr_boards',.6); m.box(-44,-44,92,44,44,98,'tr_boards',.6)
        for i in range(8):
            q=-40+80*i/7
            for s in(-1,1): m.beam((q,s*40,2),(q,s*40,94),4,4,'tr_iron',.3); m.beam((s*40,q,2),(s*40,q,94),4,4,'tr_iron',.3)
    for q in((-60,40),(260,-215),(120,-410),(-230,-300),(270,40),(-200,60)): m.prop('barrel',(*q,T(*q)-1))
    for q,a in(((262,-250),20),((-262,-330),70),((190,20),100)): m.prop('prop_crate',(*q,T(*q)-2),a)
    m.prop('prop_weaponstand',(-150,90,T(-150,90)-1),30); m.prop('prop_dummy',(170,-280,T(170,-280)-1),140); m.prop('prop_dummy',(-140,-140,T(-140,-140)-1),40); m.prop('prop_grindstone',(-200,130,T(-200,130)-2),60)
    for q in((-60,-420),(110,-440),(-270,-140),(380,-190),(-380,190)): g=T(*q); log(q[0],q[1],g-20,g+96,8,False); m.box(q[0]-13,q[1]-5,g+44,q[0]+13,q[1]-1.5,g+92,{'side':('tr_banskull','fit')})
    for q in((-150,-560),(150,-575),(-165,-640),(165,-660)): # spike barriers by the road
        g=T(*q); 
        for k in range(5): m.beam((q[0]-30+k*15,q[1]+14,g-6),(q[0]-30+k*15,q[1]-22,g+38),5,5,'tr_logs',.3,round_=6,taper=.2)
        m.beam((q[0]-38,q[1],g+12),(q[0]+38,q[1],g+12),7,7,'tr_logs',.4,round_=6)
    return m
ALL={'dunewatch':dunewatch,'frosthaven':frosthaven,'aetherion':aetherion,'banditcamp':banditcamp}
def night(f,n):
    """Lamps on lightstyle 21 and a street glow on 20: cl_daynight.qc keeps those bright after dark (see its top comment), no dynamic lights needed"""
    li=M.light; M.light=lambda s,p,v,*q,**k: li(s,p,v,*q,**{'style':21,**k})
    try:
        m=f(); m.R=np.eye(3); m.t=np.zeros(3); c='0.72 0.82 1' if n=='aetherion' else '1 0.74 0.50'
        if n!='banditcamp':
            R=((0,330,8),(330,230,6),(700,210,10),(1040,190,14)) if n!='aetherion' else ((0,340,8),(420,250,8),(820,230,12),(1220,210,18))
            for rad,lv,k in R:
                for i in range(k if rad else 1): t=2*math.pi*(i+.5)/k; m.light((rad*math.cos(t),rad*math.sin(t),330 if rad else 420),lv,col=c,wait=.55,style=20)
        return m
    finally: M.light=li
if __name__=='__main__':
    import time
    for n in sys.argv[1:] or ALL:
        t=time.time(); m=night(ALL[n],n); b=build(m,light=('-bspxhdr','-extra4','-dirt','-dirtdepth','48','-dirtscale','.7')); print(n,'brushes',m.nb,'size',os.path.getsize(b),round(time.time()-t))
