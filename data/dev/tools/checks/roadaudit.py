from mapgeo import *
import collections
sys.path.insert(0,R+'dev/tools/maps')
def mdlbox():
    import glb; c={}
    def f(n):
        if n not in c:
            try: P=np.concatenate([p for p,*_ in glb.load(n)]); q=np.stack([P[:,2],P[:,0],P[:,1]],1)*30; c[n]=(q.min(0),q.max(0))
            except Exception: c[n]=None
        return c[n]
    return f
box=mdlbox()
def footprint_hit(quad,V):
    """convex 2D overlap of road quad (4x2) and points V (nx2)"""
    from scipy.spatial import ConvexHull
    A=np.asarray(quad,float); B=V[ConvexHull(V).vertices]
    for P in(A,B):
        for i in range(len(P)):
            e=P[(i+1)%len(P)]-P[i]; n=np.array([e[1],-e[0]]); l=np.linalg.norm(n)
            if l<1e-6: continue
            n/=l; a=A@n;b=B@n
            if a.max()<b.min()+1 or b.max()<a.min()+1: return False
    return True
def strips(n):
    if n=='dunewatch': L=(((0,-1290),(0,-160),110),((160,0),(735,40),84),((-160,0),(-735,40),84),((0,160),(0,672),92),((100,95),(560,455),70),((-100,95),(-560,455),70))
    elif n=='frosthaven': L=(((0,-1290),(0,-160),110),((160,0),(735,30),84),((-160,0),(-735,30),84),((0,160),(0,640),92),((100,95),(560,455),70),((-100,95),(-600,420),70))
    o=[]
    for a,b,w in L:
        a=np.array(a,float);b=np.array(b,float);d=(b-a)/np.linalg.norm(b-a);p=np.array([-d[1],d[0]])*w/2; o.append((18,[a+p,b+p,b-p,a-p]))
    return o
def cobbles(B):
    o=[]
    for b in B:
        if set(b['tex'])&{'tr_cobble','tr_cobbles'} and b['mx'][2]<40:
            t=[i for i,n in enumerate(b['N']) if n[2]>.9 and b['tex'][i].startswith('tr_cobble')]
            if t:
                z=b['mx'][2]; v=b['V'][b['V'][:,2]>z-1][:,:2]
                from scipy.spatial import ConvexHull
                if len(v)>2: o.append((z,v[ConvexHull(v).vertices]))
    return o
def run(n):
    B,E,C=load(n); S=cobbles(B) if n=='town1' else strips(n); print('==',n,'path pieces',len(S))
    hit={}
    for ci,c in enumerate(C if n!='town1' else [[i] for i in range(len(B))]):
        for i in (c if n=='town1' else c):
            b=B[i]
            for z,q in S:
                if b['mx'][2]<z+6 or b['mn'][2]>z+72: continue
                if (b['mn'][:2]>q_max(q)).any() or (b['mx'][:2]<q_min(q)).any(): continue
                if footprint_hit(q,b['V'][:,:2]): hit[i]=1; break
    # group the hits spatially
    K=[B[i] for i in hit]; 
    for g in clusters(K,3.) if K else []:
        V=np.concatenate([K[i]['V'] for i in g]); print('  brush',len(g),V.min(0).round(),V.max(0).round(),collections.Counter(t for i in g for t in K[i]['tex']).most_common(3))
    for e in E:
        m=e.get('model','') or {'misc_barrel':'models/barrel.glb','misc_tree':'models/tree.glb','misc_tree2':'models/tree2.glb'}.get(e.get('classname'),'')
        if m.endswith('.glb') and 'ceil' not in m:
            o=np.array([float(x) for x in e['origin'].split()]); r=11 if 'tree' in m else None; bb=box(os.path.basename(m)); 
            if bb is None: continue
            lo,hi=bb; 
            if r: lo,hi=np.array([-r,-r,0]),np.array([r,r,99])
            P=xf(np.array([(x,y,0) for x in(lo[0],hi[0]) for y in(lo[1],hi[1])]),o,float(e.get('angles','0 0 0').split()[1]))[:,:2]
            for z,q in S:
                if o[2]+lo[2]<z+60 and o[2]+hi[2]>z+6 and footprint_hit(q,P): print('  model',os.path.basename(m),o,e.get('classname')); break
q_min=lambda q:np.min(np.asarray(q),0); q_max=lambda q:np.max(np.asarray(q),0)
if __name__=='__main__':
    for n in sys.argv[1:]: run(n)
