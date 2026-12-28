"""Scenery of the Greymoor and the Cinder Reach (2026-12-27): barrow (burial mound of the Barrow King), stones1 (standing stones),
basalt1 (a broken cluster of columns), vent1 (the same, still glowing inside). z 0 = the ground.
python highland_props.py [name ...]    writes /home/claude/out/<name>.bsp"""
import sys
from dungeons import *; from organic import *
B='tr_basalt'
def slab(m,x,y,w,d,h,a,lean,mat='tr_cliffm'):
    r=m.r; r.uniform(-.06,.06); [r.random() for _ in range(4)]; [r.uniform(0,1) for _ in range(4+12)]      # (as many random numbers as it always took: the layout stays)
    q=np.random.default_rng(int(abs(x)*7+abs(y)*13+h)); f=lattice(int(q.integers(1,9999))); P=[]; g=m.cur; m._pg=m._pg%200+1; m.group('func_detail',36,_phong_group=str(m._pg))
    with m.push(x,y,0,a):
        for z,k in((-60,1.02),(h*.2,1.),(h*.45,.97),(h*.7,.90),(h*.88,.78),(h*.97,.55)):
            for j in range(14): b=2*math.pi*(j+.5)/14; c,s=math.cos(b),math.sin(b); u,v=np.sign(c)*abs(c)**.45*w/2,np.sign(s)*abs(s)**.45*d/2; e=1+.17*float(f(np.array([u,v,z])/46.)); P.append((u*k*e+lean*max(z,0)*.2,v*k*e,z+u*.20*(z>h*.8)))
        m.hull(P,mat,1.,merge=.9960)
    m.cur=g
def stones1():
    m=M('stones1',51); m.group('func_detail')
    for i in range(7):
        a=i*51+m.r.uniform(-8,8); q=150+m.r.uniform(-14,14); x,y=q*math.cos(math.radians(a)),q*math.sin(math.radians(a))
        if i==3: m.rock((x,y+10,3),52,'tr_cliffm',1.,16,(1.1,.42,.34))
        else: slab(m,x,y,46+m.r.uniform(-8,12),26,m.r.uniform(110,178),a+90,m.r.uniform(-.5,.5),'tr_cliffm')
    m.rock((0,0,4),60,'tr_cliffm',.7,16,(1.2,.8,.34)); rubble(m,40,-60,0,40,5,8,18,'tr_cliff'); m.sky(); return m
def barrow():
    """the mound, its mouth towards -y"""
    m=M('barrow',52); r=m.r; m.group('func_detail'); n=18
    ring=lambda q,z,j=0:[(math.cos(t)*q*(1+.05*math.sin(3*t+j)),math.sin(t)*q*.92*(1+.05*math.sin(3*t+j))+40,z) for t in np.linspace(0,6.283,n+1)[:-1]]
    L=[(400,-60),(392,0),(352,70),(284,128),(190,172),(80,194)]
    for (a,z0),(b,z1) in zip(L,L[1:]):                                           # sods, with the passage left open at the front
        A,Q=ring(a,z0),ring(b,z1)
        for i in range(n):
            j=(i+1)%n; mid=(A[i][0]+A[j][0])/2; 
            if (A[i][1]+A[j][1])/2<-200 and abs(mid)<90 and z1<=130: continue
            m.hull([A[i],A[j],Q[i],Q[j],(A[i][0]*.72,A[i][1]*.72+11,z0),(A[j][0]*.72,A[j][1]*.72+11,z0),(Q[i][0]*.66,Q[i][1]*.66+13,z1-6),(Q[j][0]*.66,Q[j][1]*.66+13,z1-6)],{'top':'tr_sod','side':'tr_sod','bot':'dirt'},1.2)
    m.hull(ring(80,194)+ring(120,160),'tr_sod',1.2)
    for s in(-1,1): m.box(min(s*62,s*96),-352,-60,max(s*62,s*96),-150,112,'tr_field',.8); slab(m,s*104,-372,54,34,172,90,0,'tr_cliffm'); m.box(min(s*96,s*132),-330,-60,max(s*96,s*132),-180,86,'tr_cliffm',.8)
    m.rock((0,-340,131),70,'tr_cliffm',1.,20,(1.86,.36,.30),.12); m.hull([(q,p,z) for q in(-100,100) for p in(-318,-150) for z in(112,134)],'tr_field',.8); m.box(-62,-170,-60,62,-150,112,'tr_iron'); m.box(-62,-352,-60,62,-150,2,'tr_flag',.8)
    m.box(-40,-176,0,40,-168,100,{'side':('tr_banskull','fit'),'top':'tr_iron'})
    for s in(-1,1): banner(m,s*104,-405,166,-90,44,104); m.cyl(s*170,-430,-40,40,20,14,8,'tr_graystone',.6); m.cyl(s*170,-430,40,48,20,18,8,'tr_iron',.5); m.cyl(s*170,-430,48,52,15,13,8,'tr_crystal',.4); m.light((s*170,-430,84),130,'0.5 0.75 1',1.2); m.dlight((s*170,-430,80),300,'0.45 0.7 1',style=1)
    for i in range(11): a=-90+(i-5)*27+(14 if i==5 else 0); q=470; x,y=q*math.cos(math.radians(a)),q*.95*math.sin(math.radians(a))+30; slab(m,x,y,44,24,r.uniform(80,150),a+90,r.uniform(-.4,.4),'tr_cliffm') if abs(x)>210 or y>0 else None
    bones(m,-120,-440,0,3,60); bones(m,110,-470,0,3,60); coffin(m,-300,-420,-6,24,'tr_flag','tr_graystone',True,1.1); m.sky(); return m
def basalt(name,seed,hot):
    m=M(name,seed); r=m.r; m.group('func_detail')
    for i in range(26):
        q=30*math.sqrt(i+(2 if hot else 0)); t=i*2.4; x,y=q*math.cos(t),q*math.sin(t); h=max(16,(190-q*.95)*r.uniform(.55,1.15)); k=27; P=m.ngon(x,y,k,6,math.pi/6); w=r.uniform(-9,9,2); m.hull([(a,b,-90) for a,b in P]+[(a,b,h+(a-x)*w[0]/k+(b-y)*w[1]/k) for a,b in P],{'side':B,'top':'tr_basaltf'},.8)
    if hot: m.cyl(0,0,-40,96,40,34,8,'tr_coals',.6); m.light((0,0,150),330,'1 0.45 0.15',1.); m.dlight((0,0,150),380,'1 0.42 0.14',style=1)
    m.hull([(math.cos(t)*q*(1+.08*math.sin(3*t)),math.sin(t)*q*(1+.08*math.cos(2*t)),z) for t in np.linspace(0,6.283,21)[:-1] for q,z in((330,-70),(262,2),(180,9))],'px_rock05',1.4)
    for i in range(6): a=r.random()*6.28; m.rock((math.cos(a)*190,math.sin(a)*190,0),r.uniform(16,34),B,.8,14,(1,1,.7))
    m.sky(); return m
ALL_=dict(barrow=barrow,stones1=stones1,basalt1=lambda:basalt('basalt1',53,False),vent1=lambda:basalt('vent1',54,True))
if __name__=='__main__':
    for q in sys.argv[1:] or ALL_: b=build(ALL_[q](),light=('-extra4','-dirt','-dirtdepth','48','-dirtscale','.7','-bspxhdr')); print(b,os.path.getsize(b)//1024,'KB')
