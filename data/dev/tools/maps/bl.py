import numpy as np, math, os, struct, subprocess, sys, zlib
from scipy.spatial import ConvexHull
from PIL import Image
Image.MAX_IMAGE_PIXELS=None
TS=128
def rz(a): c,s=math.cos(math.radians(a)),math.sin(math.radians(a)); return np.array([[c,-s,0],[s,c,0],[0,0,1.]])
def unit(v): v=np.asarray(v,float); return v/np.linalg.norm(v)
class M:
    """map builder with a transform stack"""
    def __init__(s,name,seed=1,**ws):
        s.name=name; s.grp={}; s.ents=[]; s.ws=ws; s.R=np.eye(3); s.t=np.zeros(3); s.stk=[]; s.r=np.random.default_rng(seed); s.cur=('func_detail',0); s.tex=set(); s.nb=0; s.kv={}; s._card=None; s._cn=0
    def push(s,x=0,y=0,z=0,a=0): s.stk.append((s.R,s.t)); s.t=s.t+s.R@np.array([x,y,z],float); s.R=s.R@rz(a); return s
    def __enter__(s): return s
    def __exit__(s,*a): s.R,s.t=s.stk.pop()
    def group(s,cls='func_detail',phong=0,**kv):
        s.cur=(cls,phong)+tuple(sorted(kv.items())); s.kv[s.cur]=kv; return s
    def hull(s,pts,mat,sc=1.,axis=None,off=(0,0),ends=None,flat_rot=0,cyl=None):
        P=np.round((np.asarray(pts,float)@s.R.T+s.t)*16)/16
        P=np.unique(P,axis=0)
        try: h=ConvexHull(P,qhull_options='Qt')
        except Exception: return
        if h.volume<.5: return
        eq=h.equations; used=[]; F=[]
        for q in eq:
            if any(np.dot(q[:3],u[:3])>.99999 and abs(q[3]-u[3])<.06 for u in used): continue
            used.append(q)
        ax=None if axis is None else unit(s.R@np.asarray(axis,float))
        for q in used:
            n=q[:3]; nl=s.R.T@n
            # exact plane from three far-apart hull vertices
            on=P[np.abs(P@n+q[3])<.08]
            if len(on)<3: continue
            c=on.mean(0); a=on[np.argmax(((on-c)**2).sum(1))]; b=on[np.argmax(((on-a)**2).sum(1))]; k=np.cross(on-a,b-a); i=np.argmax((k**2).sum(1)); d=on[i]
            nn=np.cross(d-a,b-a)            # quake: (p2-p0)x(p1-p0) points out
            if np.linalg.norm(nn)<1e-3: continue
            if np.dot(nn,n)<0: b,d=d,b
            m=mat(nl) if callable(mat) else (mat.get('top' if nl[2]>.7 else 'bot' if nl[2]<-.7 else 'side',mat.get('side')) if isinstance(mat,dict) else mat)
            fsc=sc; fit=False
            if ends and ax is not None and abs(np.dot(n,ax))>.9: m=ends; fit=True
            if isinstance(m,tuple): 
                if m[1]=='fit': fit=True; m=m[0]
                else: fsc=m[1]; m=m[0]
            if ax is not None and abs(np.dot(n,ax))<=.9: v=-unit(ax-n*np.dot(ax,n)); u=np.cross(v,n)*-1
            elif abs(n[2])<.8: u=unit(np.cross([0,0,1.],n)); v=-unit(np.array([0,0,1.])-n*n[2])
            else:
                X=s.R@rz(flat_rot)[:,0]; u=unit(X-n*np.dot(X,n)); v=np.cross(u,n)*(1 if n[2]>0 else -1)
            if fit:
                a0=on@u;b0=on@v; su=(a0.max()-a0.min())/TS; sv=(b0.max()-b0.min())/TS; ou=-a0.min()/su; ov=-b0.min()/sv
            else: su=sv=fsc; ou=-np.dot(s.t,u)/su+off[0]; ov=-np.dot(s.t,v)/sv+off[1]
            if cyl is not None and not fit and abs(n[2])<.9:
                C=s.R@np.array([cyl[0],cyl[1],0.])+s.t; k=max(1,round(2*math.pi*cyl[2]/(TS*su))); ou=-np.dot([C[0],C[1],0],u)/su+(math.atan2(n[1],n[0])/(2*math.pi))*k*TS
            s.tex.add(m); F.append((a,b,d,m,u,ou%TS if not fit else ou,v,ov%TS if not fit else ov,su,sv))
        if len(F)<4: return
        k=s.cur
        if k[0]=='func_detail_illusionary':       # foliage etc: own brush models, so they don't cut up the solid geometry
            if s._card is not None: k=('func_illusionary',0,('_minlight','42'),('_tr_part',str(s._card)))
            else: k=('func_illusionary',k[1],('_shadow','1'))+k[2:]
            s.kv[k]=dict(k[2:])
        s.grp.setdefault(k,[]).append(F); s.nb+=1
    # ---------- primitives
    def box(s,x0,y0,z0,x1,y1,z1,mat,sc=1.,**k):
        s.hull([(x,y,z) for x in(x0,x1) for y in(y0,y1) for z in(z0,z1)],mat,sc,**k)
    def bev(s,x0,y0,z0,x1,y1,z1,mat,b=2,sc=1.,**k):  # box with bevelled top + vertical edges
        P=[]
        for z,i in((z0,0),(z1-b,0),(z1,b)):
            for x,sx in((x0+i,1),(x1-i,-1)):
                for y,sy in((y0+i,1),(y1-i,-1)): P+=[(x+sx*b,y,z),(x,y+sy*b,z)]
        s.hull(P,mat,sc,**k)
    def ngon(s,cx,cy,r,n,a0=0,ry=None): return [(cx+r*math.cos(2*math.pi*i/n+a0),cy+(ry or r)*math.sin(2*math.pi*i/n+a0)) for i in range(n)]
    def cyl(s,cx,cy,z0,z1,r0,r1,n,mat,sc=1.,a0=None,**k):
        a0=math.pi/n if a0 is None else a0
        s.hull([(x,y,z0) for x,y in s.ngon(cx,cy,r0,n,a0)]+([(x,y,z1) for x,y in s.ngon(cx,cy,r1,n,a0)] if r1>.1 else [(cx,cy,z1)]),mat,sc,cyl=(cx,cy,(r0+r1)/2),**k)
    def tube(s,cx,cy,z0,z1,ro,ri,n,mat,sc=1.,a0=None,ro1=None,ri1=None,skip=()):
        a0=math.pi/n if a0 is None else a0; ro1=ro1 or ro; ri1=ri1 or ri
        for i in range(n):
            if i in skip: continue
            a,b=[2*math.pi*(i+j)/n+a0 for j in(0,1)]
            s.hull([(cx+r*math.cos(t),cy+r*math.sin(t),z) for t in(a,b) for r,z in((ro,z0),(ri,z0),(ro1,z1),(ri1,z1))],mat,sc,cyl=(cx,cy,ro))
    def dome(s,cx,cy,z,r,h,mat,n=12,m=4,sc=1.,onion=False):
        pr=[(math.cos(math.pi/2*i/m),math.sin(math.pi/2*i/m)) for i in range(m+1)]
        P=[(cx,cy,z+h)]
        for c,q in pr[:-1]: P+=[(x,y,z+h*q) for x,y in s.ngon(cx,cy,r*c,n,math.pi/n)]
        s.hull(P,mat,sc)
    def beam(s,p,q,w,h=None,mat='tr_logs',sc=.5,ends=None,round_=0,taper=1.,up=(0,0,1)):
        p=np.asarray(p,float);q=np.asarray(q,float);d=unit(q-p);h=h or w
        a=np.cross(np.asarray(up,float),d); a=unit(a) if np.linalg.norm(a)>.05 else np.array([1.,0,0]); b=np.cross(d,a); P=[]
        for c,t in((p,1),(q,taper)):
            if round_: P+=[c+t*(a*w/2*math.cos(2*math.pi*(i+.5)/round_)+b*h/2*math.sin(2*math.pi*(i+.5)/round_)) for i in range(round_)]
            else: P+=[c+t*(a*w/2*i+b*h/2*j) for i in(-1,1) for j in(-1,1)]
        s.hull(P,mat,sc,axis=d,ends=ends)
    def prism(s,poly,z0,z1,mat,sc=1.,**k): s.hull([(x,y,z) for x,y in poly for z in(z0,z1)],mat,sc,**k)
    def rock(s,c,r,mat,sc=1.,n=17,sq=(1,1,.8),jit=.27,root=0):
        """root: the lower half runs on down this far, so that a rock on a slope is an outcrop and never hangs over it"""
        g=s.r; i=np.arange(n)+.5; ph=np.arccos(1-2*i/n); th=math.pi*(1+5**.5)*i+g.random()*6; D=np.stack([np.cos(th)*np.sin(ph),np.sin(th)*np.sin(ph),np.cos(ph)],1)
        P=np.asarray(c)+D*(1-jit*g.random((n,1)))*r*np.asarray(sq)
        if root: Q=P[D[:,2]<.3].copy(); Q[:,:2]=np.asarray(c)[:2]+(Q[:,:2]-np.asarray(c)[:2])*1.04; Q[:,2]-=root; P=np.concatenate([P,Q])
        s.hull(P,mat,sc,flat_rot=g.uniform(0,360))
    def arch(s,x0,x1,y0,y1,zs,rise,th,mat,n=8,sc=1.,top=None):
        """voussoir arch spanning x0..x1, springing at zs; if top, spandrels fill up to z=top"""
        cx=(x0+x1)/2;R=(x1-x0)/2
        for i in range(n):
            P=[];Q=[]
            for j in(0,1):
                a=math.pi*(i+j)/n; c,q=math.cos(a),math.sin(a)
                for y in(y0,y1):
                    P+=[(cx+R*c,y,zs+rise*q),(cx+(R+th)*c,y,zs+(rise+th)*q)]
                    Q+=[(cx+(R+th)*c,y,zs+(rise+th)*q),(cx+(R+th)*c,y,top or 0)]
            s.hull(P,mat[0] if isinstance(mat,tuple) else mat,sc,axis=None)
            if top: s.hull(Q,mat[1] if isinstance(mat,tuple) else mat,sc)
    def wall(s,x0,x1,y0,y1,z0,z1,mat,holes=(),sc=1.):
        """wall along x, holes=(hx0,hx1,hz0,hz1) are cut out"""
        xs=sorted({x0,x1,*[h[0] for h in holes],*[h[1] for h in holes]})
        for a,b in zip(xs,xs[1:]):
            if b-a<.1: continue
            z=z0
            for h in sorted([h for h in holes if h[0]<=a+.05 and h[1]>=b-.05],key=lambda h:h[2]):
                if h[2]>z+.1: s.box(a,y0,z,b,y1,h[2],mat,sc)
                z=max(z,h[3])
            if z1>z+.1: s.box(a,y0,z,b,y1,z1,mat,sc)
    def steps(s,x0,x1,y0,z0,n,rise,run,mat,sc=1.,base=None):
        """steps going up along +y"""
        for i in range(n): s.box(x0,y0+i*run,base if base is not None else z0-4,x1,y0+n*run,z0+(i+1)*rise,mat,sc)
    def loft(s,rings,mat,sc=1.,**k):
        """rings: list of (center(3), [radii]) same count; star-shaped, horizontal rings"""
        for (c0,r0),(c1,r1) in zip(rings,rings[1:]):
            n=len(r0); c0=np.asarray(c0,float);c1=np.asarray(c1,float)
            for i in range(n):
                P=[c0,c1]
                for c,r in((c0,r0),(c1,r1)):
                    for j in(i,(i+1)%n): a=2*math.pi*j/n; P.append(c+[r[j]*math.cos(a),r[j]*math.sin(a),0])
                s.hull(P,mat,sc,cyl=(c0[0],c0[1],float(np.mean(r0+list(r1) if isinstance(r0,list) else np.r_[r0,r1]))),**k)
    def tri(s,p0,p1,p2,bot,mat,sc=1.):
        """terrain column: 3 top points, bottom z (scalar or 3)"""
        b=bot if hasattr(bot,'__len__') else (bot,)*3
        s.hull([p0,p1,p2]+[(p[0],p[1],min(z,p[2]-1)) for p,z in zip((p0,p1,p2),b)],mat,sc)
    def card(s,c,u,v,w,h,mat,th=.5):
        """thin double-sided card centred at c; texture u axis along u, v (down) opposite v"""
        c=np.asarray(c,float);u=unit(u);v=unit(np.asarray(v,float)-u*np.dot(u,v));n=np.cross(u,v)
        s._card=s._cn%3; s._cn+=1
        s.hull([c+u*w/2*i+v*h/2*j+n*th*k for i in(-1,1) for j in(-1,1) for k in(-1,1)],lambda q:(mat,'fit') if abs(np.dot(q,n))>.9 else 'skip',axis=v); s._card=None
    def ent(s,cls,p,**kv):
        p=s.R@np.asarray(p,float)+s.t; a=kv.pop('yaw',None)
        d={'classname':cls,'origin':' '.join(f'{x:.1f}' for x in p)}
        if a is not None: d['angles']=f'0 {(a+math.degrees(math.atan2(s.R[1,0],s.R[0,0])))%360:.0f} 0'
        d.update({k:str(v) for k,v in kv.items()}); s.ents.append(d)
    def prop(s,m,p,yaw=0,**kv):
        z={'table1':7.8,'chair1':8.1,'bed':8.1,'candle':8.1,'lantern':3.6,'tree':0,'sign':39.6}.get(m,0); s.ent('misc_model',(p[0],p[1],p[2]+z),yaw=yaw,model=f'models/{m}.glb',**kv)
    def light(s,p,v,col='1 0.62 0.32',wait=2,**k): s.ent('light',p,light=v,_color=col,wait=wait,**k)
    def dlight(s,p,lev=350,col='1 0.6 0.3',sf=1,style=1): s.ent('set_dlight',p,color=col,light_lev=lev,style=style,spawnflags=sf)
    def sky(s,up=92,key=38,minl=15,col='214 226 255',kc='255 236 204',rad=6000,n=5):
        """soft sky dome made of non-attenuating lights (props have no sky brushes), plus a gentle warm key"""
        D=[]
        for el,k in((18,8),(42,8),(68,5)):
            for i in range(k): a=2*math.pi*(i+el/60)/k; D.append((math.cos(a)*math.cos(math.radians(el)),math.sin(a)*math.cos(math.radians(el)),math.sin(math.radians(el)),math.cos(math.radians(el))**.5+.35))
        S=sum(d[2]*d[3] for d in D); s.dome_=[]
        for d in D: s.dome_.append((np.array(d[:3])*rad,up*d[3]/S,col))
        a=math.radians(-125); e=math.radians(48); s.dome_.append((np.array([math.cos(a)*math.cos(e),math.sin(a)*math.cos(e),math.sin(e)])*rad,key,kc)); s.minl=minl
        for i in range(6): a=2*math.pi*(i+.3)/6; s.dome_.append((np.array([math.cos(a)*.75,math.sin(a)*.75,-.66])*rad,13.,'226 214 190'))
    # ---------- output
    def write(s,path):
        o=['// Game: Quake','// Format: Valve','// Generated by data/dev/tools/maps (Tremor RPG)','{','"mapversion" "220"','"classname" "worldspawn"','"wad" "tremor_maps.wad"']
        ws=dict(s.ws)
        if hasattr(s,'minl'): ws.setdefault('light',s.minl); ws.setdefault('_minlight_color','205 215 240')
        o+=[f'"{k}" "{v}"' for k,v in ws.items()]
        def br(F):
            o.append('{')
            for a,b,d,m,u,ou,v,ov,su,sv in F:
                f=lambda p:'( '+' '.join(f'{x:.4f}'.rstrip('0').rstrip('.') for x in p)+' )'
                o.append(f'{f(a)} {f(b)} {f(d)} {m} [ {u[0]:.6f} {u[1]:.6f} {u[2]:.6f} {ou:.4f} ] [ {v[0]:.6f} {v[1]:.6f} {v[2]:.6f} {ov:.4f} ] 0 {su:.6f} {sv:.6f}')
            o.append('}')
        for F in s.grp.get(('worldspawn',0),[]): br(F)
        o.append('}')
        for k,L in s.grp.items():
            if k==('worldspawn',0): continue
            o.append('{'); o.append(f'"classname" "{k[0]}"')
            if k[1]: o.append(f'"_phong" "1"'); o.append(f'"_phong_angle" "{k[1]}"')
            for a,b in s.kv.get(k,{}).items(): o.append(f'"{a}" "{b}"')
            for F in L: br(F)
            o.append('}')
        E=list(s.ents)
        for p,v,c in getattr(s,'dome_',[]): E.append({'classname':'light','origin':' '.join(f'{x:.0f}' for x in p),'light':f'{v:.2f}','delay':'3','_color':c,'_tremor_dome':'1'})
        for e in E: o+=['{']+[f'"{a}" "{b}"' for a,b in e.items()]+['}']
        open(path,'w').write('\n'.join(o)+'\n'); return s
NT='/home/claude/newtex/'; OT='/mnt/user-data/uploads/TremorRPG/data/textures/'
def wad(names,path):
    pal=np.frombuffer(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'pal.lmp'),'rb').read(),np.uint8).reshape(256,3).astype(float)
    ents=[];blob=b''
    def q(a,alpha=None):
        d=((a[:,:,None,:].astype(float)-pal[None,None,:224])**2).sum(3).argmin(2).astype(np.uint8)
        if alpha is not None: d[alpha<128]=255
        return d
    for n in sorted(names):
        im=None
        for D in(NT,OT):
            for e in('.png','.jpg'):
                if im is None and os.path.exists(D+n+e): im=Image.open(D+n+e)
        if n in('skip','trigger','origin','clip') : im=Image.new('RGB',(64,64),(200,0,200))
        if n.startswith('*'): im=Image.new('RGB',(64,64),(40,70,90))
        if n in('*lava_forge','tr_lavafall'): im=Image.new('RGB',(64,64),(200,70,16)) # drawn by glsl/tremor_lava.glsl
        if im is None: raise SystemExit('no texture '+n)
        S=64 if min(im.size)==64 else TS; A=None
        if im.mode=='RGBA' and n[0]=='{': im=im.resize((S,S),Image.LANCZOS); A=im.split()[3]
        im=im.convert('RGB').resize((S,S),Image.LANCZOS); mips=b''; of=[]
        for l in range(4):
            i2=np.asarray(im.resize((S>>l,S>>l),Image.LANCZOS)); a2=np.asarray(A.resize((S>>l,S>>l))) if A else None; of.append(40+len(mips)); mips+=q(i2,a2).tobytes()
        d=struct.pack('<16sII4I',n.encode(),S,S,*of)+mips; ents.append((12+len(blob),len(d),n)); blob+=d+b'\0'*(-len(d)%4)
    open(path,'wb').write(struct.pack('<4sii',b'WAD2',len(ents),12+len(blob))+blob+b''.join(struct.pack('<iiibbh16s',o,l,l,0x44,0,0,n.encode()) for o,l,n in ents))
BIN='/home/claude/ewt/b/'
def build(m,out='/home/claude/out',clip=False,light=('-extra','-dirt','-dirtdepth','48','-dirtscale','.7'),qb=(),vis=False,quiet=True):
    os.makedirs(out,exist_ok=True); p=f'{out}/{m.name}.map'; m.write(p); wad(m.tex|{'skip'},f'{out}/tremor_maps.wad')
    return comp(p,light,qb,vis,quiet,clip)
def run(c,quiet):
    r=subprocess.run(c,capture_output=True,text=True); t=r.stdout+r.stderr
    w=[l for l in t.split('\n') if ('WARN' in l.upper() or 'ERROR' in l.upper()) and 'leak' not in l.lower()]
    if r.returncode or not quiet: print(t[-3000:])
    if w: print(os.path.basename(c[0]),len(w),'warnings:',w[:4])
    if r.returncode: raise SystemExit(c[0]+' failed')
    return t
def comp(p,light,qb=(),vis=False,quiet=True,clip=False):
    d=os.path.dirname(p); b=p[:-4]+'.bsp'; os.chdir(d)
    run([BIN+'qbsp/qbsp','-nopercent','-bsp2','-wrbrushes' if clip else '-wrbrushesonly','-maxnodesize','0','-nofill' if not vis else '-splitturb','-notex'if 0 else '-wadpath',d,*qb,p,b],quiet)
    if vis: run([BIN+'vis/vis',b],quiet)
    run([BIN+'light/light','-nopercent','-threads','2',*(() if '-bspxhdr' in light else ('-bspxlit',)),'-range','1',*light,b],quiet); strip(b); slim(b); return b
def strip(b):
    """drop editor-only light entities from the entity lump (each set_prop copy would spawn them)"""
    import re
    d=bytearray(open(b,'rb').read()); o,l=struct.unpack_from('<ii',d,4); t=bytes(d[o:o+l]).split(b'\0')[0].decode('latin1')
    B=re.findall(r'\{[^}]*\}',t); K=[x for i,x in enumerate(B) if i==0 or '"classname" "light"' not in x]
    n=('\n'.join(K)+'\n').encode('latin1')+b'\0'; assert len(n)<=l; d[o:o+l]=n+b'\0'*(l-len(n)); struct.pack_into('<i',d,8,len(n)); open(b,'wb').write(d)

def slim(b):
    """func_illusionary models are SOLID_NOT: point their collision hulls at 'empty' and drop the unused clipnodes"""
    import re
    d=bytearray(open(b,'rb').read()); assert d[:4]==b'BSP2'; L=[struct.unpack_from('<ii',d,4+8*i) for i in range(15)]
    E=re.findall(r'\{[^}]*\}',bytes(d[L[0][0]:L[0][0]+L[0][1]]).decode('latin1')); I=[int(re.search(r'"model" "\*(\d+)"',e)[1]) for e in E if '"func_illusionary"' in e]
    nm=L[14][1]//64; H=np.array([struct.unpack_from('<4i',d,L[14][0]+64*i+36) for i in range(nm)]); cd=np.dtype([('p','<i4'),('c','<i4',2)]); C=np.frombuffer(bytes(d),cd,L[9][1]//12,L[9][0]).copy()
    for i in (I if len(C) else range(nm)): H[i,1:]=-1
    seen=np.zeros(len(C),bool); st=[int(x) for x in H[:,1:3].ravel() if x>=0]
    while st:
        n=st.pop()
        if seen[n]: continue
        seen[n]=1; st+=[int(x) for x in C[n]['c'] if x>=0]
    mp=np.cumsum(seen)-1; K=C[seen]; c=K['c']; K['c']=np.where(c>=0,mp[np.maximum(c,0)],c)
    for i in range(nm): struct.pack_into('<3i',d,L[14][0]+64*i+40,*[int(mp[x]) if x>=0 else -1 for x in H[i,1:3]],int(H[i,3]) if i not in I else -1)
    # rebuild file: lumps in order, then bspx
    end=(max(o+n for o,n in L)+3)&~3; X=[]
    if d[end:end+4]==b'BSPX':
        for i in range(struct.unpack_from('<i',d,end+4)[0]): nme,o,l=struct.unpack_from('<24sii',d,end+8+32*i); X.append((nme,bytes(d[o:o+l])))
    o=4+8*15; out=[]; hd=b''
    for i,(a,n) in enumerate(L): x=K.tobytes() if i==9 else bytes(d[a:a+n]); hd+=struct.pack('<ii',o,len(x)); x+=b'\0'*(-len(x)%4); out.append(x); o+=len(x)
    body=bytes(d[:4])+hd+b''.join(out)
    if X:
        p=o+8+32*len(X); hx=b'BSPX'+struct.pack('<i',len(X)); bx=b''
        for nme,x in X: hx+=struct.pack('<24sii',nme,p+len(bx),len(x)); bx+=x+b'\0'*(-len(x)%4)
        body+=hx+bx
    open(b,'wb').write(body)
