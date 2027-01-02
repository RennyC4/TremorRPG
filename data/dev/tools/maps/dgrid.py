"""Dungeon shell on a grid of 32 unit cells: every cell is rock or open with a floor and a ceiling height. The rock next to open cells
becomes the walls, so the map is always sealed. Dressing goes on top as func_detail with bl.py / parts.py."""
import numpy as np, math
from bl import *
from parts import *
C=32
class Dungeon:
    def __init__(s,name,title,n=(230,230),o=(0,0),seed=1,light=5,tint='60 60 60',**kw):
        s.m=M(name,seed,message=title,light=light,_minlight_color=tint,worldtype=0,sounds=0,_dirt=1,_bounce=2,_bouncescale=.5,**kw)
        s.o=np.array(o); s.F=np.full(n,np.nan); s.K=np.full(n,np.nan); s.T=np.full(n,-1,int); s.mats=[]; s.rooms={}; s.mon=[]
    def cell(s,x,y): return int(math.floor((x-s.o[0])/C)),int(math.floor((y-s.o[1])/C))
    def theme(s,floor,wall,ceil,riser=None): s.mats.append((floor,wall,ceil,riser or wall)); return len(s.mats)-1
    def room(s,x0,y0,x1,y1,f,h,t,name=None):
        """world units, multiples of 32; f floor, h height"""
        i0,j0=s.cell(x0,y0); i1,j1=s.cell(x1-1,y1-1); assert i0>1 and j0>1 and i1<s.F.shape[0]-2 and j1<s.F.shape[1]-2,(name,x0,y0,x1,y1)
        s.F[i0:i1+1,j0:j1+1]=f; s.K[i0:i1+1,j0:j1+1]=f+h; s.T[i0:i1+1,j0:j1+1]=t
        if name: s.rooms[name]=(x0,y0,x1,y1,f,h)
    def floor(s,x0,y0,x1,y1,f):
        i0,j0=s.cell(x0,y0); i1,j1=s.cell(x1-1,y1-1); s.F[i0:i1+1,j0:j1+1]=f
    def octo(s,x0,y0,x1,y1,k):
        """cut the corners of a room (k cells), stepped; a detail prism makes the wall straight"""
        i0,j0=s.cell(x0,y0); i1,j1=s.cell(x1-1,y1-1); f,c,t=s.F[(i0+i1)//2,j0],s.K[(i0+i1)//2,j0],s.T[(i0+i1)//2,j0]; w=s.mats[t][1]; q=k*C; g=s.m.cur; s.m.group('func_detail')
        for (cx,cy,sx,sy) in((x0,y0,1,1),(x1,y0,-1,1),(x0,y1,1,-1),(x1,y1,-1,-1)):
            for a in range(k):
                for b in range(k-a-1):
                    i,j=s.cell(cx+sx*(a*C+16),cy+sy*(b*C+16)); s.F[i,j]=np.nan
            s.m.hull([(cx+sx*p,cy+sy*r,z) for p,r in((q,0),(0,q),(q-C,0),(0,q-C)) for z in(f,c)]+[(cx+sx*(q-C)*.5,cy+sy*(q-C)*.5,z) for z in(f,c)],w)
        s.m.cur=g
    def stairs(s,x0,y0,x1,y1,d,f0,f1,h,t):
        """corridor whose floor goes from f0 to f1 along d ('x','-x','y','-y'), 16 per 32 cell; flat rest at the end"""
        L=(x1-x0 if 'x' in d else y1-y0)//C; n=int(round(abs(f1-f0)/16)); assert n<=L,(n,L,x0,y0)
        for k in range(L):
            f=f0+np.sign(f1-f0)*16*min(k+1,n); q=k if d[0]!='-' else L-1-k
            top=max(f,f0+np.sign(f1-f0)*16*min((k//4)*4+(4 if f1>f0 else 1),n))
            if 'x' in d: s.room(x0+q*C,y0,x0+(q+1)*C,y1,f,h+(top-f),t)
            else: s.room(x0,y0+q*C,x1,y0+(q+1)*C,f,h+(top-f),t)
    def shell(s):
        m=s.m; m.group('worldspawn'); F,K,T=s.F,s.K,s.T; n0,n1=F.shape; op=~np.isnan(F); used=np.zeros_like(op)
        N4=((1,0),(-1,0),(0,1),(0,-1))
        def rects(key,maxn=16):
            done=np.zeros((n0,n1),bool)
            for i in range(n0):
                for j in range(n1):
                    if done[i,j] or key[i][j] is None: continue
                    k=key[i][j]; b=j
                    while b+1<n1 and b-j+1<maxn and not done[i,b+1] and key[i][b+1]==k: b+=1
                    a=i
                    while a+1<n0 and a-i+1<maxn and all(not done[a+1,q] and key[a+1][q]==k for q in range(j,b+1)): a+=1
                    done[i:a+1,j:b+1]=1; yield k,i,j,a+1,b+1
        X=lambda i:s.o[0]+i*C; Y=lambda j:s.o[1]+j*C
        fk=[[None]*n1 for _ in range(n0)]; ck=[[None]*n1 for _ in range(n0)]; wk=[[None]*n1 for _ in range(n0)]
        for i in range(1,n0-1):
            for j in range(1,n1-1):
                if op[i,j]:
                    nf=[F[i+a,j+b] for a,b in N4 if op[i+a,j+b]]; nk=[K[i+a,j+b] for a,b in N4 if op[i+a,j+b]]
                    fk[i][j]=(F[i,j],min([F[i,j]]+nf)-32,T[i,j]); ck[i][j]=(K[i,j],max([K[i,j]]+nk)+32,T[i,j])
                else:
                    nb=[(a,b) for a in(-1,0,1) for b in(-1,0,1) if (a or b) and op[i+a,j+b]]
                    if nb:
                        side=tuple(int(T[i+a,j+b]) if op[i+a,j+b] else -1 for a,b in N4); any_=int(T[i+nb[0][0],j+nb[0][1]])
                        wk[i][j]=(min(F[i+a,j+b] for a,b in nb)-32,max(K[i+a,j+b] for a,b in nb)+32,tuple(q if q>=0 else any_ for q in side))
        for (f,b,t),i,j,a,c in rects(fk): fl,w,ce,ri=s.mats[t]; m.box(X(i),Y(j),b,X(a),Y(c),f,{'top':fl,'side':ri})
        for (k,b,t),i,j,a,c in rects(ck): fl,w,ce,ri=s.mats[t]; m.box(X(i),Y(j),k,X(a),Y(c),b,{'bot':ce,'side':w})
        for (z0,z1,sd),i,j,a,c in rects(wk):
            f=lambda n,sd=sd:s.mats[sd[0 if n[0]>.7 else 1 if n[0]<-.7 else 2 if n[1]>.7 else 3]][1]
            m.box(X(i),Y(j),z0,X(a),Y(c),z1,f)
    # ---- helpers
    def at(s,x,y):
        i,j=s.cell(x,y); return s.F[i,j],s.K[i,j]
    def isopen(s,x,y): i,j=s.cell(x,y); return not np.isnan(s.F[i,j])
    def rib(s,x0,x1,y,f,h,th=20,d=28,mat='tr_graystone',rise=None):
        """pointed-ish rib arch across x0..x1 at y, on two half piers"""
        m=s.m; R=(x1-x0)/2; rise=rise or min(R,h*.45); zs=f+h-rise-th*.6
        for a,b in((x0,x0+th),(x1-th,x1)): m.box(a,y-d/2,f,b,y+d/2,zs,mat,.7); m.box(a-(0 if a==x0 else 5),y-d/2-5,f,b+(5 if a==x0 else 0),y+d/2+5,f+18,mat,.7); m.box(a-(0 if a==x0 else 4),y-d/2-4,zs-10,b+(4 if a==x0 else 0),y+d/2+4,zs,mat,.7)
        m.arch(x0+th,x1-th,y-d/2,y+d/2,zs,rise,th,mat,8,.7,top=f+h)
    def torch(s,x,y,z,yaw,lev=300,col='1 0.55 0.24',lit=250,dl=True):
        """yaw: the way the torch looks, off the wall"""
        c,q=math.cos(math.radians(yaw)),math.sin(math.radians(yaw)); s.m.ent('misc_walltorch1',(x,y,z),yaw=yaw); s.m.light((x+c*26,y+q*26,z+26),lit,col,1.3)
        if dl: s.m.dlight((x+c*24,y+q*24,z+26),lev,col)
    def candles(s,x,y,z,n=5,r=26,lit=150,dl=0,col='1 0.66 0.34',ry=None):
        """ry: how far they spread in y, for a table that is long and narrow"""
        for i in range(n): a=6.28*i/n+s.m.r.random(); q=r*s.m.r.uniform(.2,1); s.m.prop('candle',(x+q*math.cos(a),y+q*math.sin(a)*(1 if ry is None else ry/r),z),scale=round(s.m.r.uniform(.8,1.3),2))
        s.m.light((x,y,z+34),lit,col,1.4)
        if dl: s.m.dlight((x,y,z+34),dl,col)
    def monster(s,tpl,x,y,lv,yaw=None,z=None,**k):
        f,c=s.at(x,y); assert f==f,('monster in rock',tpl,x,y); s.mon.append((x,y)); d=mob(tpl,lv); d.update({a:b for a,b in k.items()})
        s.m.ent('set_monster',(x,y,(f if z is None else z)+20),yaw=s.m.r.integers(0,360) if yaw is None else yaw,**d)
    def chest(s,x,y,yaw,table,g0,g1,t=1200): f,c=s.at(x,y); s.m.ent('set_chest',(x,y,f),yaw=yaw,gold=g1,gold_min=g0,loottable=table,respawn_finished=t)
    def brush(s,cls,b,mat='trigger',**kv): s.m.group(cls,0,**kv); s.m.box(*b,mat); s.m.group('func_detail')
    def water(s,x0,y0,x1,y1,z0,z1,tex='*water7_3'): s.m.group('worldspawn'); s.m.box(x0,y0,z0,x1,y1,z1,tex); s.m.group('func_detail')

# ---- monsters: numbers follow the overworld ones by level, dungeon ones hit 12% harder and have 30% more health, and pay for it
import os,sys; sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)),'../balance')); import rewards
BASE=dict( # hp, average hit at level 26, exp, gold, extra keys
 zombie=(430,82,980,150,dict(attack_type=0,attack_speed=1.5,attack_length=60,speed=21,dodge_chance=0,block_chance=0,blockvalue=0,stagger_resist=.85,fire_vuln=2)),
 skeleton=(290,92,1200,190,dict(attack_type=1,attack_speed=1.4,attack_length=64,speed=27,dodge_chance=0,block_chance=.2,blockvalue=12,main_hand='Iron Sword',off_hand='Iron Shield')),
 archer=(210,70,1200,190,dict(attack_type=4,attack_speed=2.4,attack_length=1000,speed=24,dodge_chance=0,block_chance=0,blockvalue=0,off_hand='Long Bow')),
 spider=(250,74,900,60,dict(attack_type=0,attack_speed=1.3,attack_length=62,speed=28,dodge_chance=.15,dodge_style=1,block_chance=0,blockvalue=0)),
 human=(260,86,860,210,dict(attack_type=1,attack_speed=1.8,attack_length=64,speed=25,dodge_chance=.2,block_chance=.25,blockvalue=10,main_hand='Steel Sword')))
def mob(tpl,lv):
    q=dict(TPL[tpl]); b=BASE[q.pop('base')]; hpm,dm,xm,gm=q.pop('mul',(1,1,1,1)); r=lv/26
    hp=b[0]*r**1.3*1.3*hpm; a=b[1]*r**1.15*1.12*dm; e=b[2]*r**1.4*1.5*xm; g=b[3]*r**1.2*1.3*gm; k=dict(b[4]); k.update(q)
    k.update(level=lv,max_health=round(hp),attack_power_min=round(a*.85),attack_power_max=round(a*1.15),exp=round(e),exp_min=round(e*.72),gold=round(g),gold_min=round(g*.6),canbackstab=1,gender=k.get('gender','Male'),turn_speed=30)
    k.update(rewards.reward({**k,'monster_id':k['monster_id']},'crypt')) # experience and gold: dev/tools/balance/rewards.py
    if 'spell_name' in k: k.setdefault('spell_power_min',round(a*.42)); k.setdefault('spell_power_max',round(a*.62)); k.setdefault('spell_range',460); k.setdefault('spell_cast_time',1.6)
    k.setdefault('respawn_finished',1200); k.setdefault('sight_range',440); k.setdefault('ai_move_dist',96); k.setdefault('ai_leash_dist',320)
    v=k.pop('voice'); 
    for i,n in enumerate(('sight1','attack1','pain1','death1')): k['noise'+(str(i) if i else '')]=f'monsters/{v}_{n}.wav'
    return k
TPL={}
