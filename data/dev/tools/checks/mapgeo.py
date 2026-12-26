"""read .map brushes -> convex vertex sets; touching clusters; placements on the terrain"""
import re,sys,os,math,itertools,pickle,numpy as np
R=os.environ.get('TREMOR_DATA',os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','..')))+'/'
from PIL import Image
Image.MAX_IMAGE_PIXELS=None
_a=np.asarray(Image.open(R+'textures/tremor_grass_height.png').convert('RGB')).astype(float); H=(_a[...,0]*256+_a[...,1])/8-2048
def terr(x,y):
    x=np.asarray(x,float);y=np.asarray(y,float); u=np.clip((x+32768)/64,0,H.shape[1]-1.001);v=np.clip((y+32768)/64,0,H.shape[0]-1.001); i=u.astype(int);j=v.astype(int);a=u-i;b=v-j
    return (H[j,i]*(1-a)+H[j,i+1]*a)*(1-b)+(H[j+1,i]*(1-a)+H[j+1,i+1]*a)*b
PL=re.compile(r'\( (\S+) (\S+) (\S+) \) \( (\S+) (\S+) (\S+) \) \( (\S+) (\S+) (\S+) \) (\S+)')
_tr={}
def verts(N,D):
    n=len(N)
    if n not in _tr: _tr[n]=np.array(list(itertools.combinations(range(n),3)))
    T=_tr[n]; A=N[T]; det=np.linalg.det(A); ok=np.abs(det)>1e-5; A=A[ok]; B=D[T][ok]
    X=np.linalg.solve(A,B[...,None])[...,0]; g=(X@N.T<=D+.06).all(1); X=X[g]
    if not len(X): return X
    return np.unique(np.round(X,2),axis=0)
def parse(path):
    """-> list of dict(cls,kv,V,N,D,tex,lines)"""
    out=[];ent=None;br=None;depth=0;kv={};ei=-1;ents=[]
    for ln in open(path,encoding='latin1'):
        s=ln.strip()
        if not s or s.startswith('//'): continue
        if s=='{':
            depth+=1
            if depth==1: kv={};ei+=1;ents.append(kv);bs=[]
            else: br=[]
        elif s=='}':
            if depth==2 and br:
                N=[];D=[];t=[]
                for g in br:
                    p=np.array([float(q) for q in g.groups()[:9]]).reshape(3,3); n=np.cross(p[2]-p[0],p[1]-p[0]); l=np.linalg.norm(n)
                    if l<1e-9: continue
                    n/=l; N.append(n);D.append(n@p[0]);t.append(g[10])
                N=np.array(N);D=np.array(D); V=verts(N,D)
                if len(V)>3: out.append(dict(e=ei,kv=kv,V=V,N=N,D=D,tex=t,mn=V.min(0),mx=V.max(0)))
            depth-=1
        elif depth==2: br.append(PL.match(s))
        else:
            m=re.match(r'"([^"]*)" "([^"]*)"',s)
            if m: kv[m[1]]=m[2]
    return out,ents
def touch(a,b,tol=.7):
    if (a['mn']>b['mx']+tol).any() or (b['mn']>a['mx']+tol).any(): return False
    if ((a['N']@b['V'].T).min(1)>a['D']+tol).any(): return False
    if ((b['N']@a['V'].T).min(1)>b['D']+tol).any(): return False
    return True
def clusters(B,tol=.7,skip=()):
    n=len(B); par=list(range(n))
    def f(a):
        while par[a]!=a: par[a]=par[par[a]];a=par[a]
        return a
    mn=np.array([b['mn'] for b in B])-tol; mx=np.array([b['mx'] for b in B])+tol
    o=np.argsort(mn[:,0]); smn=mn[o]
    for k,i in enumerate(o):
        e=np.searchsorted(smn[:,0],mx[i,0]); c=o[k+1:e]
        if len(c)==0: continue
        m=(mn[c,1]<=mx[i,1])&(mx[c,1]>=mn[i,1])&(mn[c,2]<=mx[i,2])&(mx[c,2]>=mn[i,2])
        for j in c[m]:
            if f(i)!=f(j) and touch(B[i],B[j],tol): par[f(i)]=f(j)
    g={}
    for i in range(n): g.setdefault(f(i),[]).append(i)
    return list(g.values())
kvre=lambda s:dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"',s))
def ents(fn): return [kvre(m) for m in re.findall(r'\{([^{}]*)\}',re.sub(r'//[^\n]*','',open(R+'area_ents/elderfen/'+fn).read()))]
def placements():
    o=[]
    for f in('structs.ent','decor.ent'):
        for e in ents(f):
            if e.get('classname')=='set_prop': o.append((os.path.basename(e['model'])[:-4],np.array([float(q) for q in e['origin'].split()]),0. if 'rocks1' in e['model'] else float(e.get('angles','0 0 0').split()[1])))
    return o
def xf(V,o,a): t=math.radians(a);c,s=math.cos(t),math.sin(t); return V@np.array([[c,s,0],[-s,c,0],[0,0,1.]])+o
def load(n):
    f=os.path.join(os.path.dirname(os.path.abspath(__file__)),'cache')+'/'+n+'.pkl'; p=R+'dev/bsps/'+n+'.map'
    if os.path.exists(f) and os.path.getmtime(f)>os.path.getmtime(p): return pickle.load(open(f,'rb'))
    B,E=parse(p); B=[b for b in B if not any(x in b['kv'].get('classname','') for x in('trigger','clip')) and not all(t in('trigger','clip','skip') for t in b['tex'])]; C=clusters(B); os.makedirs(os.path.dirname(f),exist_ok=True); pickle.dump((B,E,C),open(f,'wb')); return B,E,C
