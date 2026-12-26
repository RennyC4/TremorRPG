from mapgeo import *; from models_audit import comps
q=open(R+'dev/src/client/cl_townfolk.qc',encoding='latin1').read()
body=lambda n: q[q.index(n):q.index('\n};',q.index(n))]
def sets(n):
    b=body(n); r=[[],[],[],[]]
    for part in re.split(r'(?=\tif \(tf_town)|\n\t}\n',b):
        pts=[tuple(map(float,m)) for m in re.findall(r"TF_World\('(\S+) (\S+) (\S+)'\)",part)]
        if 'tf_town == TF_T_AETHERION' in part: r[3]=pts
        elif 'tf_town != TF_T_ELDERFEN' in part: r[1]=r[2]=pts
        elif 'tf_town == TF_T_DUNEWATCH' in part: r[1]=pts
        elif 'tf_town == TF_T_FROSTHAVEN' in part: r[2]=pts
        elif pts: r[0]=pts
    return r
def bx(x,y,z,w=14,h=54): 
    N=np.array([(1,0,0),(-1,0,0),(0,1,0),(0,-1,0),(0,0,1),(0,0,-1.)]); W=np.array([(x+a*w,y+b*w,z+c) for a in(-1,1) for b in(-1,1) for c in(4,h)]); return dict(V=W,N=N,D=(N@W.T).max(1),mn=W.min(0),mx=W.max(0))
from furn import boxb
for t,n in enumerate(('town1','dunewatch','frosthaven')):
    B,E,C=load(n); B=[b for b in B if b['kv'].get('classname')!='func_illusionary']
    M=[]
    for e in E:
        m=e.get('model','') or {'misc_barrel':'models/barrel.glb','misc_tree':'models/tree.glb','misc_tree2':'models/tree2.glb'}.get(e.get('classname'),'')
        if m.endswith('.glb') and not any(k in m for k in('ceil','torch','candle')):
            try: M.append((os.path.basename(m),boxb(os.path.basename(m),np.array([float(x) for x in e['origin'].split()]),float(e.get('angles','0 0 0').split()[1]) or float(e.get('angle',0)),1.)))
            except Exception: pass
    for kind,fn in(('way','vector TF_Waypoint('),('exit','vector TF_Exit('),('stand','TF_StandSpot =')):
        for i,p in enumerate(sets(fn)[t]):
            b=bx(*p); h=[(k['tex'][0],k['mn'].round().tolist(),k['mx'].round().tolist()) for k in B if k['mx'][2]>p[2]+19 and touch(b,k,-1)]+[m for m,k in M if touch(b,k,-1)]
            if h: print(n,kind,i,p,h[:2])
    if n!='town1':
        W=sets('vector TF_Waypoint(')[t]; X=sets('vector TF_Exit(')[t]; print(n,'waypoints',len(W),W)
