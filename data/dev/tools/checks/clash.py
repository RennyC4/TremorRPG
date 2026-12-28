"""Models (barrels, crates, furniture, plants, trees, monsters, chests ...) that stand in the walls and posts of ANY placed building, mine
entrance, gate or bridge; furn.py does the same for a town's own furniture.  python clash.py"""
from mapgeo import *; from furn import boxb,SK
import collections
SOFT={'flowers1','flowers2','fern','reeds','drygrass','shrub_dry','mushrooms_glow','stalagmites','crystal_teal','crystal_violet','ice_crystals','bones_giant','grass'}
P=[p for p in placements() if p[0] not in('rocks1','crag_sand','crag_snow')]; D={}
def data(n):
    if n not in D:
        B,E,C=load(n); B=[b for b in B if b['kv'].get('classname')!='func_illusionary']; D[n]=(B,np.array([b['mn'] for b in B]).min(0),np.array([b['mx'] for b in B]).max(0))
    return D[n]
M=[]
for f in('decor.ent','trees.ent','monsters.ent','mining.ent'):
    for e in ents(f):
        c=e.get('classname',''); m=e.get('model','')
        if c in('misc_barrel',): m='barrel.glb'
        elif c=='set_chest': m='treasure_chest.glb'
        elif c=='misc_tree2': m='tree2.glb'
        elif c=='misc_tree': m='tree.glb'
        elif c=='misc_ore_copper': m='ore_copper.glb'
        elif c!='misc_model' and c!='set_monster': continue
        m=os.path.basename(m)
        if not m.endswith('.glb') or m[:-4] in SK|SOFT: continue
        M.append((m,np.array([float(x) for x in e['origin'].split()]),float(e.get('angles','0 0 0').split()[1]),c,float(e.get('scale',1) or 1)))
print(len(M),'models',len(P),'buildings'); XY=np.array([m[1][:2] for m in M]); n=0
for b,o,a in P:
    B,lo,hi=data(b); r=np.hypot(*np.maximum(abs(lo[:2]),abs(hi[:2]))); t=math.radians(a); c_,s_=math.cos(t),math.sin(t)
    for i in np.where(np.hypot(XY[:,0]-o[0],XY[:,1]-o[1])<r+60)[0]:
        m,p,y,c,sc=M[i]; q=p-o; q=np.array([q[0]*c_+q[1]*s_,-q[0]*s_+q[1]*c_,q[2]])
        if c=='set_monster': W=np.array([(x,z,w) for x in(-14,14) for z in(-14,14) for w in(q[2]+20,q[2]+54)])+[q[0],q[1],0]; K=dict(V=W,N=np.array([(1,0,0),(-1,0,0),(0,1,0),(0,-1,0),(0,0,1),(0,0,-1.)]),mn=W.min(0),mx=W.max(0)); K['D']=(K['N']@W.T).max(1)
        else:
            try: K=boxb(m,q,y-a)
            except Exception as x: continue
        H_=[k for k in B if touch(K,k,-1.5)]
        if H_: n+=1; print(f'{b:12}',f'{m:22}',p.astype(int).tolist(),'local',q.astype(int).tolist(),len(H_),[(k['tex'][0],k['mn'].round().astype(int).tolist(),k['mx'].round().astype(int).tolist()) for k in H_[:1]])
print(n,'clashes')
