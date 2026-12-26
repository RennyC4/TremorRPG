from mapgeo import *
import collections
def under(n,o,a,B,lo=3,hi=90,step=24,H2=None):
    """visible undersides close above the ground: samples on every brush's bottom with no other brush below"""
    t=terr if H2 is None else H2; res=[]
    mn=np.array([b['mn'] for b in B]);mx=np.array([b['mx'] for b in B])
    for i,b in enumerate(B):
        if b['kv'].get('classname')=='func_illusionary': continue
        zb=b['mn'][2]; v=b['V'][b['V'][:,2]<zb+1.5]
        c=v.mean(0) if len(v)>2 else b['V'][b['V'][:,2].argmin()]
        P=[c]+[c+(q-c)*.93 for q in v]
        P=np.array(P); W=xf(P,o,a); g=W[:,2]-np.maximum(t(W[:,0],W[:,1]),0)
        k=(g>lo)
        if not k.any() or g.min()>hi: continue
        bad=[]
        for p,gg in zip(P[k],g[k]):
            if gg>hi: continue
            # anything below?
            m=(mn[:,0]<=p[0]+.5)&(mx[:,0]>=p[0]-.5)&(mn[:,1]<=p[1]+.5)&(mx[:,1]>=p[1]-.5)&(mn[:,2]<p[2]-1); m[i]=False
            if not m.any(): bad.append((gg,p))
        if bad: q=max(bad,key=lambda x:x[0]); res.append((round(float(q[0])),b['tex'][0],q[1].round().astype(int).tolist(),[int(x) for x in b['mx']-b['mn']]))
    return sorted(res,key=lambda r:-r[0]*0-(r[3][0]*r[3][1]))
if __name__=='__main__':
    for n,o,a in placements():
        if n in('rocks1','crag_sand','crag_snow','aetherion') or 'isle' in n: continue
        if sys.argv[1:] and n not in sys.argv[1:]: continue
        B,E,C=load(n); r=under(n,o,a,B); print(n,o.astype(int).tolist(),a,'count',len(r)); 
        for x in r[:7]: print('    gap',*x)
