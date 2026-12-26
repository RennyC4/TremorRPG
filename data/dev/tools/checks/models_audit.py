from mapgeo import *
sys.path.insert(0,R+'dev/tools/maps'); import glb,collections
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
_c={}
def comps(m):
    """-> list of vertex sets (units), one per connected piece"""
    if m in _c: return _c[m]
    P=[];I=[];n=0
    for p,uv,i,*_ in glb.load(m): P.append(p);I.append(np.asarray(i).ravel()+n);n+=len(p)
    P=np.concatenate(P);I=np.concatenate(I).reshape(-1,3); q=np.stack([P[:,2],P[:,0],P[:,1]],1)*30
    u,inv=np.unique(np.round(q,1),axis=0,return_inverse=True); T=inv.ravel()[I]; g=coo_matrix((np.ones(len(T)*2),(np.r_[T[:,0],T[:,1]],np.r_[T[:,1],T[:,2]])),(len(u),len(u))); k,l=connected_components(g,False)
    _c[m]=[u[l==i] for i in range(k) if (l==i).sum()>3]; return _c[m]
def pieces(m): 
    """pieces that should stand on the ground: their own lowest point is near the model's bottom"""
    C=comps(m); z0=min(c[:,2].min() for c in C); z1=max(c[:,2].max() for c in C); return [c for c in C if c[:,2].min()<z0+.18*(z1-z0)+6]
def gap(m,o,a,sc,t=None):
    t=t or terr; g=[]
    for c in pieces(m):
        W=xf(c*sc,o,a); lo=W[W[:,2]<W[:,2].min()+5*sc]; g.append((lo[:,2]-t(lo[:,0],lo[:,1])).max())
    return max(g)
if __name__=='__main__':
    D=collections.defaultdict(list)
    for e in ents('decor.ent'):
        if e.get('classname')!='misc_model': continue
        m=os.path.basename(e['model']); o=np.array([float(x) for x in e['origin'].split()]); t=float(terr(o[0],o[1]))
        if o[2]<t-90: D['cave '+m].append(0); continue
        A=[float(x) for x in e.get('angles','0 0 0').split()]
        try: D[m].append((round(float(gap(m,o,A[1],float(e.get('scale',1))))),o.astype(int).tolist(),A,e.get('scale')))
        except Exception as x: D[m].append((-1,str(x)))
    for m,v in sorted(D.items()):
        if m.startswith('cave'): print(m,len(v)); continue
        f=[x for x in v if x[0]>2]; print(m,len(v),'floating',len(f),'pieces',len(pieces(m)) if v[0][0]!=-1 else '', sorted(f,key=lambda x:-x[0])[:3])
