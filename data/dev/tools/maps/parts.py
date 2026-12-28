import math, numpy as np
from bl import M, unit, ROWS, PHASE, pick
def column(m,x,y,z,h,r,mat='tr_marble',trim=None,broken=0,n=12,sq=True):
    trim=trim or mat
    if sq: m.bev(x-r*1.5,y-r*1.5,z,x+r*1.5,y+r*1.5,z+r*.5,trim,1.5,.6)
    m.cyl(x,y,z+r*.5,z+r*.9,r*1.4,r*1.12,n,trim,.6)
    if broken:
        g=m.r; H=h*broken; P=[(px,py,z+r*.9) for px,py in m.ngon(x,y,r,n,math.pi/n)]
        t=g.random(2)*r*.9-r*.45; P+=[(px,py,z+H+(px-x)*t[0]/r+(py-y)*t[1]/r+g.uniform(-3,3)) for px,py in m.ngon(x,y,r*.94,n,math.pi/n)]
        a_=max(1,round(6.283*r/(128*.6))); m.hull(P,mat,.6,uv=[(i/n*a_,-(p[2]-z)/76.8) for i,p in zip([*range(n),*range(n)],P)],wrap=a_,caps=(0,0,1)); return z+H
    m.cyl(x,y,z+r*.9,z+h-r*1.1,r,r*.86,n,mat,.6); m.cyl(x,y,z+h-r*1.1,z+h-r*.5,r*.9,r*1.4,n,trim,.6); m.bev(x-r*1.5,y-r*1.5,z+h-r*.5,x+r*1.5,y+r*1.5,z+h,trim,1,.6); return z+h
def rubble(m,x,y,z,rad,n,s0,s1,mat,sc=.6):
    for i in range(n):
        a=m.r.random()*6.28;q=rad*m.r.random()**.6;s=m.r.uniform(s0,s1); m.rock((x+q*math.cos(a),y+q*math.sin(a),z+s*.3),s,mat,sc,12,(1,m.r.uniform(.6,1),m.r.uniform(.5,.8)),.3)
def window(m,x0,x1,y,out,z0,z1,glass='tr_window',frame='tr_boards',shut=None,sill=True,th=12,open_=False):
    """framed window in a wall whose outer face is at y (out=-1: faces -y). m-local, wall along x"""
    o=out; f=4
    def B(a,b,c,d,e,g,t,sc=.5,**k): m.box(a,min(c,d),e,b,max(c,d),g,t,sc,**k)
    if glass: B(x0,x1,y-o*th*.62,y-o*th*.38,z0,z1,{'side':(glass,'fit')})
    for a,b in((x0-f,x0+1.5),(x1-1.5,x1+f)): B(a,b,y+o*2.5,y-o*(th+1.5),z0-1,z1+f,frame,.4)
    B(x0-f-2,x1+f+2,y+o*3.5,y-o*(th+2),z1,z1+f+1.5,frame,.4)
    if sill: B(x0-f-3,x1+f+3,y+o*5,y-o*(th+3),z0-f,z0,frame,.4)
    if shut:
        w=(x1-x0)/2
        for a,b in((x0-f-w-1,x0-f-1),(x1+f+1,x1+f+w+1)):
            B(a,b,y,y+o*2.2,z0-1,z1+2,shut,.45)
            for z in(z0+5,z1-8): B(a+1,b-1,y+o*2,y+o*3.4,z,z+3.5,frame,.4)
def doorway(m,x0,x1,y,out,z0,z1,frame='tr_boards',th=12,leaf=None,ang=100):
    o=out;f=6
    def B(a,b,c,d,e,g,t,sc=.5): m.box(a,min(c,d),e,b,max(c,d),g,t,sc)
    for a,b in((x0-f,x0+1),(x1-1,x1+f)): B(a,b,y+o*3.5,y-o*(th+2),z0,z1+2,frame,.4)
    B(x0-f-4,x1+f+4,y+o*4.5,y-o*(th+2.5),z1,z1+9,frame,.4)
    if leaf:
        with m.push(x0+1,y-o*(th-1),0,ang*(-o)): m.box(0,-1.6,z0+.5,x1-x0-2,1.6,z1-.5,{'side':(leaf,'fit')},.5)
def gable_roof(m,x0,x1,y0,y1,z,h,over=26,gover=20,mat='tr_shingle',th=8,under='tr_boards',trim='tr_boards',holes=(),snow=None,sc=1.):
    """ridge along x. slabs with rafter tails, bargeboards and ridge cap"""
    ym=(y0+y1)/2; hw=(y1-y0)/2; k=h/hw; X0,X1=x0-gover,x1+gover
    for s in(-1,1):
        E=(ym+s*(hw+over),z-k*over); R=(ym,z+h); L=math.hypot(hw+over,h+k*over); nx,nz=s*(h+k*over)/L,(hw+over)/L
        P=lambda t,o:(E[0]+(R[0]-E[0])*t+nx*o,E[1]+(R[1]-E[1])*t+nz*o)
        top=lambda t,o:P(1+(h+k*over)/L*o/(hw+over) if t==1 else t,o)      # the upper ends are cut upright, so the two sides close in the ridge
        roof=mat                                                       # whole courses from the eave to the ridge, the first one starts at the eave
        if mat in ROWS: rw=ROWS[mat]; sv=L/(rw*max(1,round(L/(rw*sc)))); pt=P(0,th); roof=(mat,{'at':(x0,pt[0],pt[1]+PHASE.get(mat,0)*sv*(h+k*over)/L*0),'sv':sv,'su':sv,'phase':PHASE.get(mat,0)})
        hs=[(a,b,c,d) for q,a,b,c,d in holes if q==s]; xs=sorted({X0,X1,*[q for a in hs for q in a[:2]]})
        for a,b in zip(xs,xs[1:]):
            t=0; cuts=[(c,d) for h0,h1,c,d in hs if h0<=a+.1 and h1>=b-.1]
            for c,d in cuts+[(1,1)]:
                if c>t+.01:
                    Q=[(x,*top(tt,oo)) for x in(a,b) for tt in(t,c) for oo in(0,th)]
                    m.hull(Q,lambda n:roof if n[2]>.1 else under,sc)
                    if snow: 
                        t1=c-(.0 if c<1 else 0); m.hull([(x+(3 if x==a and a==X0 else -3 if x==b and b==X1 else 0),*top(tt,oo)) for x in(a,b) for tt,oo in((max(t,.0)+.012,th),(c,th),(max(t,0)+.03,th+snow),(c,th+snow))],'tr_snow',1.)
                t=d
        nr=max(2,int((X1-X0)/44))
        for i in range(nr+1):
            x=X0+5+(X1-X0-10)*i/nr; m.beam((x,*P(0,-3.5)),(x,*P(.995,-3.5)),5,7,trim,.4)
        for x in(X0-2,X1+2): m.hull([(x+q,*top(tt,oo)) for q in(-2,2) for tt in(-.015,1) for oo in(-5.5,8.5)],trim,.4,axis=(0,R[0]-E[0],R[1]-E[1]))      # bargeboards, mitred at the top
        m.beam((X0-3,*P(0,3)),(X1+3,*P(0,3)),4,10,trim,.4,up=(0,1,0))
    rz=z+h+th*math.hypot(1,k)
    if snow: m.beam((X0-2,ym,rz+snow*.4),(X1+2,ym,rz+snow*.4),18,9,'tr_snow',1.,round_=6)
    else: m.beam((X0-4,ym,rz-1),(X1+4,ym,rz-1),12,9,trim,.4)
def cross_brace(m,x0,x1,y,z0,z1,o,mat='tr_boards',kind=0,w=5):
    if kind==0: m.beam((x0,y+o*1.2,z0),(x1,y+o*1.2,z1),3,w,mat,.4,up=(0,1,0) if 0 else (0,0,1)) if 0 else m.beam((x0,y+o*.8,z0),(x1,y+o*.8,z1),w if 0 else 3.4,w,mat,.4)
    else:
        m.beam((x0,y+o*.8,z0),(x1,y+o*.8,z1),3.4,w,mat,.4); m.beam((x0,y+o*.6,z1),(x1,y+o*.6,z0),3.,w,mat,.4)
def chimney(m,x0,y0,x1,y1,z0,z1,mat='tr_field',cap='tr_flag'):
    m.box(x0,y0,z0,x1,y1,z1,mat,.8); m.box(x0-4,y0-4,z1-14,x1+4,y1+4,z1-8,cap,.5); m.box(x0-5,y0-5,z1,x1+5,y1+5,z1+6,cap,.5)
    for a,b in((x0+3,y0+3),(x1-9,y0+3),(x0+3,y1-9),(x1-9,y1-9)): m.box(a,b,z1+6,a+6,b+6,z1+18,cap,.4)
    m.box(x0-2,y0-2,z1+18,x1+2,y1+2,z1+23,cap,.5)
def timber_house(m,w,d,h,rh,z=0,wall='tr_plaster',base='tr_field',frame='tr_boards',roof='tr_shingle',door=0,dw=66,dh=94,wins=((-1,-120),(-1,120),(1,-120),(1,120)),side=(0,),glass='tr_window',shut='tr_boards',leaf='tr_door',found=60,snow=None,fl='dlv_wood1c',ruin=None,over=26,ww=17,zs=(40,78),plinth=26,chim=None,roofholes=(),bays=88,bk=1,nst=2,sr=8):
    """w,d = outer size, h = eave height, ridge along x, door on -y"""
    X,Y=w/2,d/2; T=12; r=m.r
    m.box(-X-8,-Y-8,z-found,X+8,Y+8,z-2,base,1.); m.box(-X+2,-Y+2,z-4,X-2,Y-2,z,fl,1.)
    fr=[(door-dw/2,door+dw/2,z,z+dh)] if door is not None else []
    H={-1:fr+[(x-ww,x+ww,z+zs[0],z+zs[1]) for s,x in wins if s==-1],1:[(x-ww,x+ww,z+zs[0],z+zs[1]) for s,x in wins if s==1]}
    def side_wall(x0,x1,y,o,holes,ln):
        yy=sorted((y,y-o*T)); m.wall(x0,x1,yy[0]-(3 if o<0 else 0),yy[1]+(3 if o>0 else 0),z-2,z+plinth,base,[q for q in holes if q[2]<z+plinth],.8); m.wall(x0,x1,yy[0],yy[1],z+plinth,z+h,wall,[(a,b,max(c,z+plinth),e) for a,b,c,e in holes],1.)
        m.box(x0,min(y,y+o*4),z+plinth,x1,max(y,y+o*4),z+plinth+6,frame,.4) if not any(q[2]<z+plinth for q in holes) else [m.box(a,min(y,y+o*4),z+plinth,b,max(y,y+o*4),z+plinth+6,frame,.4) for a,b in((x0,holes[0][0]-6),(holes[0][1]+6,x1))]
        m.box(x0-2,min(y,y+o*4),z+h-9,x1+2,max(y,y+o*4),z+h,frame,.4)
        n=max(1,round((x1-x0)/bays)); ps=[x0+(x1-x0)*i/n for i in range(n+1)]
        for p in ps[1:-1]:
            if any(a-9<p<b+9 for a,b,*_ in holes): continue
            m.box(p-4,min(y,y+o*3.4),z+plinth+6,p+4,max(y,y+o*3.4),z+h-9,frame,.4)
        for i,(a,b) in enumerate(zip(ps,ps[1:])):
            if any(q[0]<b and q[1]>a for q in holes): continue
            cross_brace(m,a+4,b-4,y,z+plinth+7,z+h-10,o,frame,kind=bk if i%2 else 0)
        return ps
    for y,o in((-Y,-1),(Y,1)): side_wall(-X,X,y,o,H[o],w)
    for s,a in((-1,-90),(1,90)):
        with m.push(0,0,0,a):   # local -y faces outwards
            hs=[(q-ww,q+ww,z+zs[0],z+zs[1]) for q in side]; side_wall(-Y+T,Y-T,-X,-1,hs,d)
            # gable
            m.hull([(-Y,-X,z+h),(Y,-X,z+h),(0,-X,z+h+rh),(-Y,-X+T,z+h),(Y,-X+T,z+h),(0,-X+T,z+h+rh)],wall,1.)
            m.beam((0,-X-1,z+h),(0,-X-1,z+h+rh-6),7,5,frame,.4)
            for q in(-1,1): m.beam((q*Y*.55,-X-.8,z+h),(q*4,-X-.8,z+h+rh*.42),3.4,5,frame,.4)
            m.beam((-Y*.5,-X-1.2,z+h+rh*.5),(Y*.5,-X-1.2,z+h+rh*.5),4,6,frame,.4)
            for a_,b_,c_,d_ in hs: window(m,a_,b_,-X,-1,c_,d_,glass,frame,shut if ruin is None else None)
    for x in(-X,X):
        for y in(-Y,Y): m.box(x-(5 if x<0 else 7),y-(5 if y<0 else 7),z-2,x+(7 if x<0 else 5),y+(7 if y<0 else 5),z+h,frame,.4)
    for o in(-1,1):
        for a,b,c,e in H[o]:
            if c==z and o==-1 and fr and (a,b)==fr[0][:2]: doorway(m,a,b,-Y,-1,c,e,frame,leaf=leaf)
            else: window(m,a,b,o*Y,o,c,e,glass if ruin is None else None,frame,shut if ruin is None or r.random()<.5 else None)
    gable_roof(m,-X,X,-Y,Y,z+h,rh,over,mat=roof,snow=snow,holes=roofholes)
    n=max(2,round(w/110))
    for i in range(1,n): x=-X+w*i/n; m.beam((x,-Y+4,z+h-5),(x,Y-4,z+h-5),9,10,frame,.4)
    if door is not None:
        for i in range(nst): m.box(door-dw/2-10-i*3,-Y-8-(i+1)*14,z-found,door+dw/2+10+i*3,-Y-6,z-4-i*sr,'tr_flag',.7)
    if chim: x,s=chim; chimney(m,x-24,(Y-14 if s>0 else -Y-26),x+24,(Y+26 if s>0 else -Y+14),z-found*.8,z+h+rh+26,base)
def ivy(m,x,y,z,w,h,a=0,off=1.2):
    """ivy on a wall (the wall behind it along yaw a, z = about its upper edge): strips that start at different heights, with leaves over their ends"""
    with m.push(x,y,z,a):
        g=m.cur; m.group('func_detail_illusionary'); n=max(3,round(w/30)); q=np.random.default_rng(int(pick(*m.t,w,h)*1e6)); u0=q.random()
        for i in range(n):
            e=(i+.5)/n-.5; top=-h*(.02+.22*q.random()+.25*e*e); H=(h+top)*q.uniform(.80,1.); X=e*w; m.strip((X,-off,top-H/2),(1,0,0),w/n*1.04,H,'{tr_ivy',u0+i/n*max(1,w/h),1/n*max(1,w/h)); s=w/n*q.uniform(1.7,2.3)
            m.card((X+q.uniform(-3,3),-off-.7,top-s*.10),(1,0,q.uniform(-.35,.35)),(0,0,1),s,s*.75,'{tr_ivyt',.3)
        m.cur=g
def bush(m,x,y,z,r,mat='tr_leaf',n=3,cards=5):
    """a round bush: clumps with sprays of leaves all over them"""
    from organic import crown
    with m.own(n*19+cards*2):
        a0=m.r.random()*6.28; B=[]
        for i in range(n): a=a0+6.28*i/n+m.r.uniform(-.4,.4); q=r*.45 if n>1 else 0; B.append(((x+q*math.cos(a),y+q*math.sin(a),z+r*.42*m.r.uniform(.8,1.25)),r*m.r.uniform(.60,.80)))
        crown(m,B,mat,cards=max(5,cards),size=1.25,heart=.84,parts=2,sq=(1,1,.85),low=-.2)
def torch(m,x,y,z,yaw,lit=160): m.ent('misc_walltorch1',(x,y,z),yaw=yaw)
def furnish(m,w,d,z,fx,fy=1,bed=True,lamp=(215,'1 0.76 0.52')):
    X,Y=w/2-12,d/2-12
    # hearth
    m.box(fx-34,Y-22,z,fx-18,Y,z+48,'tr_field',.6); m.box(fx+18,Y-22,z,fx+34,Y,z+48,'tr_field',.6); m.box(fx-38,Y-25,z+48,fx+38,Y,z+56,'tr_boards',.4); m.hull([(fx+i*34,Y-20,z+56) for i in(-1,1)]+[(fx+i*34,Y,z+56) for i in(-1,1)]+[(fx+i*22,Y-10,z+120) for i in(-1,1)]+[(fx+i*22,Y,z+120) for i in(-1,1)],'tr_field',.6); m.box(fx-18,Y-3,z,fx+18,Y,z+48,'tr_iron',.5); m.box(fx-30,Y-34,z,fx+30,Y-22,z+3,'tr_graystone',.5)
    for i in(-1,0,1): m.beam((fx-12,Y-12+i*5,z+2.2),(fx+12,Y-12-i*4,z+3),5,5,'tr_logs',.3,ends='tr_logend',round_=6)
    m.light((fx,Y-34,z+26),190,wait=1.5); m.light((0,0,z+96),lamp[0],col=lamp[1],wait=1.4)
    m.box(-X*.45,-Y*.35,z,X*.35,Y*.35,z+.6,{'top':('tr_rug','fit'),'side':'tr_clothr'})
    m.prop('table1',(-X*.05,0,z)); m.prop('chair1',(-X*.05-42,0,z),90); m.prop('chair1',(-X*.05+42,0,z),270); m.prop('candle',(-X*.05,0,z+26))
    if bed: m.prop('bed',((-X+49,Y-32,z) if fx>0 else (X-49,Y-32,z)),0 if fx>0 else 180)      # headboard on the wall, on the side away from the hearth
    m.box(X-12,-Y+4,z,X,-Y+68,z+88,{'side':('tr_books','fit'),'top':'tr_boards'}); m.prop('barrel',(-X+20,-Y+20,z))
