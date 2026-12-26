"""furniture and trees that stand in walls"""
from mapgeo import *; from models_audit import comps
SK={'lanternceil','chainceil','walltorch1','walltorch2','candle','barbersign'}
def boxb(m,o,a,sh=2.5):
    P=np.concatenate(comps(m)); lo,hi=P.min(0)+sh,P.max(0)-sh; 
    if 'tree' in m: lo,hi=np.array([-9,-9,20.]),np.array([9,9,60.])
    lo[2]=max(lo[2],P[:,2].min()+6); C=np.array([(x,y,z) for x in(lo[0],hi[0]) for y in(lo[1],hi[1]) for z in(lo[2],hi[2])]); W=xf(C,o,a); t=math.radians(a); c,s=math.cos(t),math.sin(t); N=np.array([(c,s,0),(-c,-s,0),(-s,c,0),(s,-c,0),(0,0,1),(0,0,-1.)]); return dict(V=W,N=N,D=(N@W.T).max(1),mn=W.min(0),mx=W.max(0))
for n in (sys.argv[1:] if __name__=="__main__" else []):
    B,E,C=load(n); B=[b for b in B if b['kv'].get('classname')!='func_illusionary']
    for e in E:
        m=e.get('model','') or {'misc_barrel':'models/barrel.glb','misc_tree':'models/tree.glb','misc_tree2':'models/tree2.glb'}.get(e.get('classname'),'')
        if not m.endswith('.glb') or os.path.basename(m)[:-4] in SK or e.get('classname') not in('misc_model','misc_barrel','misc_tree','misc_tree2'): continue
        o=np.array([float(x) for x in e['origin'].split()]); 
        try: b=boxb(os.path.basename(m),o,float(e.get('angles','0 0 0').split()[1]) or float(e.get('angle',0)))
        except Exception as x: print(m,x); continue
        H_=[q for q in B if touch(b,q,-1.5)]
        if H_: print(n,os.path.basename(m),o.tolist(),e.get('angles'),[(q['tex'][0],q['mn'].round().tolist(),q['mx'].round().tolist()) for q in H_[:2]])
