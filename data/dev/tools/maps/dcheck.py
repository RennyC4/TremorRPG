"""Walks a dungeon with the player's box from the start (gate open) and lists every monster, chest and teleporter it can't reach.
python dcheck.py <name.map>    The .bsp of the game has no clipping hulls (FTE collides with the list of brushes), so one with them is made for this"""
import sys,re,math,os,shutil,subprocess,tempfile,numpy as np
from trace import Tr
from collections import deque
from bl import BIN
def hulls(p):
    if p.endswith('.bsp'): return p
    d=tempfile.mkdtemp(); shutil.copy(p,d+'/x.map'); r=subprocess.run([BIN+'qbsp/qbsp','-nopercent','-bsp2','-wrbrushes','-maxnodesize','0','-notex',d+'/x.map',d+'/x.bsp'],capture_output=True,text=True); assert os.path.exists(d+'/x.bsp'),r.stdout[-600:]; return d+'/x.bsp'
t=Tr(hulls(sys.argv[1])); E=[dict(re.findall(r'"([^"]+)" "([^"]*)"',q)) for q in re.findall(r'\{([^{}]*)\}',t.b.ents)]
C=lambda x,y,z:t.cont((x,y,z+24),1)      # hull 1 origin is 24 above the feet
def drop(x,y,z,m=700):
    q=0
    while q<m and C(x,y,z-q-4)!=-2: q+=4
    return z-q
st=[e for e in E if e['classname']=='info_player_start'][0]; x,y,z=[float(q) for q in st['origin'].split()]; S=32; z=drop(x,y,z); seen={(0,0):[z]}; Q=deque([(0,0,z)])
while Q:
    i,j,z=Q.popleft()
    for a,b in((1,0),(-1,0),(0,1),(0,-1)):
        ok=True; q=z
        for k in(8,16,24,32):
            X,Y=x+i*S+a*k,y+j*S+b*k
            if C(X,Y,q)==-2:
                for h in(6,12,18): 
                    if C(X,Y,q+h)!=-2: q+=h; break
                else: ok=False; break
            q=drop(X,Y,q)
        if not ok: continue
        n=(i+a,j+b); L=seen.setdefault(n,[])
        if any(abs(q-w)<24 for w in L): continue
        L.append(q); Q.append((n[0],n[1],q))
P=np.array([(x+i*S,y+j*S,w) for (i,j),L in seen.items() for w in L]); print('standing places',len(P))
for e in E:
    if e['classname'] in('set_monster','set_chest','trigger_teleport','info_teleport_destination'):
        o=np.array([float(q) for q in e['origin'].split()]); d=np.abs(P-o); r=d[(d[:,2]<60)]; m=np.hypot(r[:,0],r[:,1]).min() if len(r) else 1e9
        solid=C(*o[:2],o[2]+(2 if e['classname']!='set_chest' else 1))==-2
        if m>60 or (solid and e['classname']!='set_chest' and e['classname']!='trigger_teleport'): print('UNREACHED' if m>60 else 'IN SOLID',e['classname'],e.get('displayname',''),e['origin'],round(float(m)))
