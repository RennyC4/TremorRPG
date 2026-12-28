"""Additive dressing for the hand-edited mines.map: existing brushes and entities are left exactly as they are."""
import sys,re,math,shutil; from bl import *; from parts import *; from trace import Tr
D_=os.path.abspath(os.path.dirname(os.path.abspath(__file__))+'/../../bsps')+'/'; SRC=D_+'mines.map'; MARK='// ---- dressing added by'; OUT='/home/claude/out/m/'
def base():
    """the hand-made part of mines.map (all before MARK), compiled by itself: main() looks for free floor, walls and ceilings in it"""
    os.makedirs(OUT,exist_ok=True); txt=open(SRC,encoding='latin1').read().split(MARK)[0]; [shutil.copy(D_+q+'.wad',OUT) for q in('colours','fence_tex','misc','str_delven','taov','tremor_maps')]
    open(OUT+'base.map','w',encoding='latin1').write(re.sub(r'"wad" "[^"]*"','"wad" "colours.wad;fence_tex.wad;misc.wad;str_delven.wad;taov.wad;tremor_maps.wad"',txt,count=1)); run([BIN+'qbsp/qbsp','-nopercent','-bsp2','-maxnodesize','0','-wadpath',OUT,OUT+'base.map',OUT+'base.bsp'],True); return txt,OUT+'base.bsp'
def main():
    txt,OLD=base(); t=Tr(OLD); m=M('mines',777); r=m.r
    E=[dict(re.findall(r'"([^"]+)" "([^"]*)"',q)) for q in re.findall(r'\{([^{}]*)\}',t.b.ents)]
    ent=[np.array([float(x) for x in e['origin'].split()]) for e in E if 'origin' in e]
    # rails and carts (metal), timbers: keep clear of them
    keep=[]
    for b in re.findall(r'\{\n((?:\( .*\n)+)\}',txt):
        if 'dlv_metalgen2' in b or 'dlv_wood' in b or 'trigger' in b:
            P=np.array([[float(x) for x in q.split()] for q in re.findall(r'\( ([^()]*) \)',b)]); (P.max(0)-P.min(0)).max()<1500 and keep.append((P.min(0),P.max(0)))
    K0=np.array([k[0] for k in keep]);K1=np.array([k[1] for k in keep])
    def clear(p,rad): p=np.asarray(p); d=np.maximum(np.maximum(K0[:,:2]-p[:2],p[:2]-K1[:,:2]),0); return (np.hypot(d[:,0],d[:,1])>rad).all()
    def far(p,d): return all(np.hypot(*(e[:2]-np.asarray(p)[:2]))>d for e in ent)
    C=lambda x,y,z:t.cont((x,y,z),0)==-1
    def col(x,y):
        for z in(-60,-100,-20,-130,20):
            if C(x,y,z):
                f=z
                while C(x,y,f-4) and f>-460: f-=4
                c=z
                while C(x,y,c+6) and c<430: c+=6
                if c-f>70: return f,c
    def ray(x,y,z,a,L=900):
        dx,dy=math.cos(a),math.sin(a); q=0
        while q<L and C(x+dx*q,y+dy*q,z): q+=4
        return q
    m.group('func_detail',50); rocks=stal=0; R1=lambda n:'px_rock05'; mats=('px_rock05','rock_1b')
    # pass 1: rock banked along the walls, fallen blocks, ceiling edges
    for x in range(-600,3000,46):
        for y in range(-380,4150,46):
            px,py=x+r.uniform(-14,14),y+r.uniform(-14,14); fc=col(px,py)
            if not fc: continue
            f,c=fc; z=f+34; D=[ray(px,py,z,a*math.pi/4,400) for a in range(8)]; k=int(np.argmin(D)); d=D[k]; opp=D[(k+4)%8]; a=k*math.pi/4
            hx,hy=px+math.cos(a)*d,py+math.sin(a)*d
            if d<46 and opp>120:
                w=d+opp; big=min(40,(w-110)*.16)
                if big>9 and r.random()<.30 and clear((hx,hy),big*.8+8) and far((hx,hy),big+44) and t.cont((px,py,f+6),0)!=-3:
                    q=r.uniform(.55,1)*big; m.rock((hx+math.cos(a)*q*.25,hy+math.sin(a)*q*.25,f+q*.15),q,mats[r.random()<.3],.5,15,(1.,1.,r.uniform(.6,1.2)),.28); rocks+=1
                if r.random()<.24 and c-f>140:
                    q=r.uniform(.6,1.2)*min(58,(c-f)*.2,(w)*.16); dc=ray(px,py,c-16,a,120)
                    if dc<110 and clear((hx,hy),8): m.rock((px+math.cos(a)*(dc+q*.25),py+math.sin(a)*(dc+q*.25),c+q*.1),q,'px_rock05',.5,15,(1.1,1.1,.75),.28); rocks+=1
            if c-f>190 and r.random()<.032 and clear((px,py),20):
                for i in range(r.integers(1,4)): L=r.uniform(24,min(110,(c-f)*.3)); u,v=px+r.uniform(-26,26),py+r.uniform(-26,26); m.cyl(u,v,c-L,c+12,1.5,L*.16+3,7,'rock_1b',.5); stal+=1
    # pass 2: lanterns at the camps and along the drift (warm pools, dark in between)
    m.group('func_detail'); lit=[]
    def lantern(x,y,lev=330):
        best=None
        for ox,oy in((0,0),(60,0),(-60,0),(0,60),(0,-60),(70,70),(-70,-70),(70,-70),(-70,70)):
            fc=col(x+ox,y+oy)
            if not fc: continue
            f,c=fc; D=[(ray(x+ox,y+oy,f+90 if c-f>110 else f+50,a*math.pi/2,300),a) for a in range(4)]; d,a=min(D)
            if d<250 and (best is None or d<best[0]): best=(d,a,x+ox,y+oy,f)
        if not best: return
        d,a,x,y,f=best; A=a*math.pi/2; c_,s_=math.cos(A),math.sin(A); wx,wy=x+c_*(d-9),y+s_*(d-9)
        if not clear((wx,wy),10): wx,wy=wx-s_*40,wy+c_*40
        z=f+104; m.beam((wx,wy,f-6),(wx,wy,z+8),8,8,'tr_boards',.4); m.beam((wx+c_*6,wy+s_*6,z),(wx-c_*34,wy-s_*34,z),6,6,'tr_boards',.4); m.beam((wx,wy,z-24),(wx-c_*24,wy-s_*24,z-2),4,4,'tr_boards',.4)
        p=(wx-c_*29,wy-s_*29,z-3); m.prop('lanternceil',p); m.light((p[0]-c_*10,p[1]-s_*10,z-34),230,'1 0.66 0.38',wait=1.4); m.dlight((p[0]-c_*8,p[1]-s_*8,z-34),lev,'1 0.58 0.26'); lit.append((round(p[0]),round(p[1])))
    for x,y in((420,3680),(2130,3500),(1330,1700),(784,1290),(230,1500)): lantern(x,y,210)
    # pass 3: crystals around the flooded cavern
    n=0
    for i in range(400):
        if n>=9: break
        x,y=r.uniform(1450,2550),r.uniform(1700,2560); fc=col(x,y)
        if not fc: continue
        f,c=fc; D=[(ray(x,y,f+20,a*math.pi/4,300),a) for a in range(8)]; d,a=min(D); A=a*math.pi/4
        if d>60 or not far((x,y),110) or t.cont((x,y,f+4),0)==-3 or not clear((x,y),30): continue
        x+=math.cos(A)*(d-6); y+=math.sin(A)*(d-6); n+=1
        for k in range(5): b=A+math.pi+r.uniform(-1.1,1.1); L=r.uniform(26,64); q=np.array([math.cos(b)*.55,math.sin(b)*.55,1]); m.beam((x,y,f-6),np.array([x,y,f])+q*L,L*.2,L*.2,'tr_crystal',.4,round_=6,taper=.12)
        m.light((x-math.cos(A)*26,y-math.sin(A)*26,f+44),130,'0.35 0.7 1',1.2)
    m.dlight((1850,2130,-40),300,'0.14 0.3 0.5')
    # pass 4: the Chief's hall: torches on the pillars
    k=0
    for px,py in((512,-61),(1212,-61)):
        fx,fy=864+(200 if px>1300 else 0),130; a=math.atan2(py-fy,px-fx); f,c=col(fx,fy); d=ray(fx,fy,f+84,a,900)
        hx,hy=fx+math.cos(a)*(d-3),fy+math.sin(a)*(d-3)
        if math.hypot(hx-px,hy-py)>90: print('pillar miss',px,py,hx,hy); continue
        m.ent('misc_walltorch1',(hx,hy,f+80),yaw=math.degrees(a)+180); m.light((hx-math.cos(a)*26,hy-math.sin(a)*26,f+104),230,'1 0.52 0.24',1.2); k+=1
        if px==1212: m.dlight((hx-math.cos(a)*22,hy-math.sin(a)*22,f+104),230,'0.8 0.36 0.14')
    f,c=col(864,-60); w=-ray(864,-60,f+90,-math.pi/2,600)-60
    for x in(740,988): 
        if C(x,w+20,f+100): m.box(x-26,w+1,f+56,x+26,w+3,f+160,{'side':('tr_banskull','fit')}); m.beam((x-32,w+4,f+161),(x+32,w+4,f+161),5,5,'tr_boards',.4)
    print('rocks',rocks,'stalactites',stal,'lanterns',len(lit),'crystals',n,'torches',k,'brushes',m.nb)
    # merge
    os.makedirs('/home/claude/out/m',exist_ok=True); m.write('/tmp/dress.map'); d=open('/tmp/dress.map').read(); d=d[d.index('}\n')+2:]
    out=txt.rstrip()+'\n// ---- dressing added by data/dev/tools/maps/mines.py (2026-12-25) ----\n'+d
    open('/home/claude/out/mines.map','w').write(out)
    if '-map' in sys.argv: return
    o='/home/claude/out/m/mines.map'; open(o,'w').write(re.sub(r'"wad" "[^"]*"','"wad" "colours.wad;fence_tex.wad;misc.wad;str_delven.wad;taov.wad;tremor_maps.wad"',out,1))
    wad(m.tex|{'skip'},'/home/claude/out/m/tremor_maps.wad'); os.chdir('/home/claude/out/m'); b=o[:-4]+'.bsp'
    print(run([BIN+'qbsp/qbsp','-nopercent','-leaktest','-bsp2','-wrbrushesonly','-maxnodesize','0','-wadpath','/home/claude/out/m',o,b],True)[-900:])
    run([BIN+'vis/vis',b],True); run([BIN+'light/light','-nopercent','-threads','2','-wrnormals','-extra4','-soft','-dirt','-bspxlit',b],True); packn(b)
if __name__=="__main__": main()
