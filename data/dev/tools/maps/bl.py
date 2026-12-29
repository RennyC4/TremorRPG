import numpy as np, math, os, struct, subprocess, sys, zlib
from scipy.spatial import ConvexHull
from PIL import Image
Image.MAX_IMAGE_PIXELS=None
TS=128
def rz(a): c,s=math.cos(math.radians(a)),math.sin(math.radians(a)); return np.array([[c,-s,0],[s,c,0],[0,0,1.]])
def unit(v): v=np.asarray(v,float); return v/np.linalg.norm(v)
# ---- how the pictures are built (texels of 128 per repeat): courses of stone, boards and logs. hull() cuts and scales them so that a
# trim shows whole courses, a beam shows one board and not the joint between two
ROWS={'tr_goth':16,'tr_gothblk':128/6,'tr_gothtrim':32,'tr_gothpanel':64,'tr_slateblk':12.8,'tr_flag':32,'tr_flags':32,'tr_graystone':16,'tr_mossbrk':16,'tr_sandblk':16,'tr_marble':128/6,'tr_glyphs':64,'tr_rune':64,'tr_fplate':64,'dlv_stonebrk6a':16,'tr_shingle':128/9,'tr_terra':128/9,'tr_slate':12.8,'tr_thatch':32}
PHASE={'tr_slateblk':4.9,'tr_shingle':5.9,'tr_terra':5.1,'tr_slate':4.9,'tr_thatch':1.}   # where the first course starts
ROOFS=('tr_slateblk','tr_shingle','tr_terra','tr_slate','tr_thatch')
PLANK={'tr_deadplank':16,'tr_boards':16,'tr_logs':128/6}                       # grain runs down the picture
GRAINU={'dlv_wood2a':128,'dlv_woodgen1':128,'tr_logsh':128/6}   # grain runs across it
ROCKY={'rock_1b','cliff','tr_sanddrift','tr_snowdrift','tr_cliff','tr_cliffm','tr_cliffg','tr_cliffs','tr_mesa','px_rock05','tr_snow','tr_sod','tr_leaf','tr_pine','tr_pines'}   # seamless by themselves (scripts/tremor_rock.shader)
_blk={}
def blocks(m):
    """the single stones in a picture of masonry: (x0, x1, y0, y1) in texels, joints left out"""
    if m not in _blk:
        f=[D+m+e for D in(NT,OT) for e in('.png','.jpg') if os.path.exists(D+m+e)][0]; a=np.asarray(Image.open(f).convert('L').resize((1024,1024))).astype(float); rh=ROWS[m]*8; L=[]
        for r in range(round(1024/rh)):
            y0,y1=r*rh,(r+1)*rh; b=a[int(y0+rh*.22):int(y1-rh*.22)]; c=np.percentile(b,60,axis=0); k=np.convolve(np.r_[c[-8:],c,c[:8]],np.ones(5)/5,'same')[8:-8]; bg=np.convolve(np.r_[k[-60:],k,k[:60]],np.ones(121)/121,'same')[60:-60]
            dark=np.where(k<bg-28)[0]; J=[]
            for x in dark:
                if J and x-J[-1][-1]<14: J[-1].append(x)
                else: J.append([x])
            J=[float(np.mean(j)) for j in J if len(j)<60]
            for x0,x1 in zip(J,J[1:]+[J[0]+1024] if J else []):
                if x1-x0>rh*.5: L.append(((x0+7)/8,(x1-7)/8,(y0+7)/8,(y1-7)/8))
        _blk[m]=L or [(0,128,0,ROWS[m])]
    return _blk[m]
def pick(*v):
    """a number 0..1 that stays the same for the same place"""
    return zlib.crc32(np.round(np.asarray(v,float)*4).astype('<i4').tobytes())%9973/9973
def outline(q,c,eps=.016):
    """a flat ring of points: which of them make its outline (dents and points nearly on a straight line don't), and the ring with the rest moved
    onto that outline"""
    c=np.asarray(c,float); _,_,w=np.linalg.svd(q-q.mean(0)); x=np.stack([(q-c)@w[0],(q-c)@w[1]],1); h=ConvexHull(x); V=[int(v) for v in h.vertices]; r=np.linalg.norm(x,axis=1).mean()
    while len(V)>5:
        d=[]
        for k in range(len(V)): a,b,e=x[V[k-1]],x[V[k]],x[V[(k+1)%len(V)]]; d.append(abs((e-a)[0]*(b-a)[1]-(e-a)[1]*(b-a)[0])/np.linalg.norm(e-a))
        k=int(np.argmin(d))
        if d[k]>eps*r: break
        V.pop(k)
    keep=np.zeros(len(q),bool); keep[V]=True; h=ConvexHull(x[V]); e=h.equations; u=x/np.linalg.norm(x,axis=1)[:,None]; d=u@e[:,:2].T; s=np.where(d>1e-9,-e[:,2]/np.where(d>1e-9,d,1),1e9).min(1); y=np.where(keep[:,None],x,u*s[:,None]); return keep,c+y[:,:1]*w[0]+y[:,1:]*w[1]+((q-c)@w[2]).mean()*w[2]
class M:
    """map builder with a transform stack"""
    def __init__(s,name,seed=1,**ws):
        s.name=name; s.grp={}; s.ents=[]; s.ws=ws; s.R=np.eye(3); s.t=np.zeros(3); s.stk=[]; s.r=np.random.default_rng(seed); s.cur=('func_detail',0); s.tex=set(); s.nb=0; s.kv={}; s._card=None; s._cn=0; s._pg=0
    def push(s,x=0,y=0,z=0,a=0): s.stk.append((s.R,s.t)); s.t=s.t+s.R@np.array([x,y,z],float); s.R=s.R@rz(a); return s
    def __enter__(s): return s
    def __exit__(s,*a): s.R,s.t=s.stk.pop()
    def own(s,n=1):
        """with m.own(n): what happens inside has random numbers of its own, and uses up n of the map's. So a thing can be built differently without
        moving everything that is placed after it"""
        import contextlib
        @contextlib.contextmanager
        def f():
            q=s.r; s.r=np.random.default_rng(int(q.random()*2**40)); 
            if n>1: q.random(n-1)
            try: yield s
            finally: s.r=q
        return f()
    def group(s,cls='func_detail',phong=0,**kv):
        s.cur=(cls,phong)+tuple(sorted(kv.items())); s.kv[s.cur]=kv; return s
    def hull(s,pts,mat,sc=1.,axis=None,off=(0,0),ends=None,flat_rot=0,cyl=None,uv=None,round_=False,trim=False,stack=False,wrap=None,merge=None,caps=None):
        """convex brush. mat: texture, {'top','bot','side'}, or a function of the (local) face normal; (texture,scale), (texture,'fit') or
        (texture,{'at':point,'su':,'sv':,'u':direction}) in place of a texture.
        How the picture lies on a face, first that fits:
          uv      one (u,v) per point, in repeats: exact on triangles. For trunks, roots, anything bent (skin()). wrap: u comes round again
                  after this many
          axis    beams: grain or courses run along it (stack: courses across it, one per brush, for arch stones); round_: wraps round
          cyl     (x,y,radius): wraps round a whole number of times, whole courses from top to bottom
          walls   courses level, z 0 of the current push is a joint; floors lie flat on local x and y
        trim: a piece that stands alone (box, bev): whole courses from its bottom to its top, running round the corners. Dropped in write()
        where a neighbour in the same plane has the same texture, there the two run on into each other instead"""
        grid=16 if uv is None or not wrap and len(pts)<9 else 1024          # rings of a skin() stay exactly flat, so that the pieces close
        P0=np.round((np.asarray(pts,float)@s.R.T+s.t)*grid)/grid
        P,ix=np.unique(P0,axis=0,return_index=True)
        if uv is not None: uv=np.asarray(uv,float)[ix]
        try: h=ConvexHull(P,qhull_options='Qt')
        except Exception: return
        if h.volume<.5: return
        eq=h.equations; used=[]; F=[]
        if grid>16:                                       # big facets first; a sliver that lies in one of them goes with it
            T_=P[h.simplices]; eq=eq[np.argsort(-np.linalg.norm(np.cross(T_[:,1]-T_[:,0],T_[:,2]-T_[:,0]),axis=1))]; T_=P[h.simplices][np.argsort(-np.linalg.norm(np.cross(T_[:,1]-T_[:,0],T_[:,2]-T_[:,0]),axis=1))]
            for q,v_ in zip(eq,T_):
                if any((np.abs(v_@u[:3]+u[3])<.02).all() and np.dot(q[:3],u[:3])>.9995 for u in used): continue
                used.append(q)
        elif merge:                                      # boulders: facets that nearly agree become one, so there are no splinters
            T_=P[h.simplices]; Ar=np.linalg.norm(np.cross(T_[:,1]-T_[:,0],T_[:,2]-T_[:,0]),axis=1); eq=eq.copy(); W_=np.ones(len(eq),bool)
            for i in np.argsort(-Ar):
                if not W_[i]: continue
                G_=W_&(eq[:,:3]@eq[i,:3]>merge); W_[G_]=0; n_=unit((eq[G_,:3]*Ar[G_,None]).sum(0)); used.append(np.r_[n_,-(P@n_).max()])
        else:
            for q in eq:
                if any(np.dot(q[:3],u[:3])>.99999 and abs(q[3]-u[3])<.06 for u in used): continue
                used.append(q)
        ax=None if axis is None else unit(s.R@np.asarray(axis,float)); X=s.R@rz(flat_rot)[:,0]; Y=s.R@rz(flat_rot)[:,1]; Z=np.array([0,0,1.]); cen=P[h.vertices].mean(0)
        if cyl is not None: C=s.R@np.array([cyl[0],cyl[1],0.])+s.t
        for q in used:
            n=q[:3]; nl=s.R.T@n
            # exact plane from three far-apart hull vertices
            I=np.where(np.abs(P@n+q[3])<(.08 if grid==16 else .021))[0]; on=P[I]
            if merge: on=P[np.argsort(-(P@n))[:3]] if len(on)<3 else on
            if len(on)<3: continue
            c=on.mean(0); a=on[np.argmax(((on-c)**2).sum(1))]; b=on[np.argmax(((on-a)**2).sum(1))]; k=np.cross(on-a,b-a); i=np.argmax((k**2).sum(1)); d=on[i]
            ext=lambda w:(float((on@w).min()),float((on@w).max()))
            nn=np.cross(d-a,b-a)            # quake: (p2-p0)x(p1-p0) points out
            if np.linalg.norm(nn)<1e-3 and not merge: continue
            if np.dot(nn,n)<0: b,d=d,b
            if grid>16 or merge: c_=c-n*(c@n+q[3]); U_=unit(np.cross(n,(0,0,1.) if abs(n[2])<.9 else (1.,0,0))); V_=np.cross(n,U_); a,b,d=c_,c_+V_*64,c_+U_*64; b,d=(b,d) if np.dot(np.cross(d-a,b-a),n)>0 else (d,b)
            m=mat(nl) if callable(mat) else (mat.get('top' if nl[2]>.7 else 'bot' if nl[2]<-.7 else 'side',mat.get('side')) if isinstance(mat,dict) else mat)
            fsc=sc; fit=False; spec=None
            if ends and ax is not None and abs(np.dot(n,ax))>.9: m=ends; fit=True
            if isinstance(m,tuple):
                if m[1]=='fit': fit=True; m=m[0]
                elif m[1] in('block','stone'):         # one stone of the masonry on every face; 'stone' with half a joint round it
                    jt=.95 if m[1]=='stone' else 0; m=m[0]; e=ax if ax is not None and abs(np.dot(n,ax))<.9 else None; e=on[np.argmax(((on-on[0])**2).sum(1))]-on[0] if e is None else e; w=unit(e-n*np.dot(e,n)); q_=np.cross(w,n); w0,w1=ext(w); q0,q1=ext(q_)
                    if (q1-q0)>(w1-w0): w,q_=q_,-w; w0,w1=ext(w); q0,q1=ext(q_)
                    W,H=w1-w0,q1-q0; B=blocks(m); B=sorted(B,key=lambda b:abs(math.log((b[1]-b[0])/(b[3]-b[2])/(W/H))))[:6]; x0,x1,y0,y1=B[int(pick(*c)*len(B))%len(B)]; x0,x1,y0,y1=x0-jt,x1+jt,y0-jt,y1+jt
                    su,sv=W/(x1-x0),H/(y1-y0); lim=1.6*min(su,sv,key=lambda z:abs(z-fsc)); su=min(max(su,.45*fsc),3*fsc) if su>sv*2.2 else su
                    s.tex.add(m); F.append((a,b,d,m,w,((x0+x1)/2-(w0+w1)/2/su)%TS,q_,((y0+y1)/2-(q0+q1)/2/sv)%TS,su,sv,None)); continue
                elif isinstance(m[1],dict): spec=m[1]; m=m[0]
                else: fsc=m[1]; m=m[0]
            su=sv=fsc; org=s.t; ou,ov=off; tag=None
            side=ax is not None and abs(np.dot(n,ax))<=.9; rows=ROWS.get(m); wall=abs(n[2])<.8; hor=lambda:unit(np.cross(Z,n))
            if spec is not None:                       # told exactly
                u=s.R@unit(np.asarray(spec['u'],float)) if 'u' in spec else hor() if wall else X; u=unit(u-n*np.dot(u,n)); v=np.cross(u,n); v=v if v[2]<.01 else -v
                if not wall and 'u' not in spec: v=-Y
                su=spec.get('su',fsc); sv=spec.get('sv',su); org=s.R@np.asarray(spec.get('at',(0,0,0)),float)+s.t; ov+=spec.get('phase',0)
            elif fit:
                if side: v=-unit(ax-n*np.dot(ax,n)); u=np.cross(v,n)*-1
                elif wall: u=hor(); v=-unit(Z-n*n[2])
                else: u=unit(X-n*np.dot(X,n)); v=np.cross(u,n)*(1 if n[2]>0 else -1)
                u0,u1=ext(u);v0,v1=ext(v); k=.62 if m=='tr_logend' and not round_ else 1.   # a square end shows the middle of the log
                su=(u1-u0)/TS/k; sv=(v1-v0)/TS/k; s.tex.add(m); F.append((a,b,d,m,u,TS/2-(u0+u1)/2/su,v,TS/2-(v0+v1)/2/sv,su,sv,None)); continue
            elif uv is not None and np.isfinite(uv[I]).all() and len(I)>=3 and not (caps is not None and abs(n@(s.R@np.asarray(caps,float)))>.9):
                w_=uv[I].copy()
                if wrap: w_[:,0]=np.where(w_[:,0]<w_[:,0].max()-wrap/2,w_[:,0]+wrap,w_[:,0])
                U=unit(b-a); V=np.cross(n,U); A=np.c_[on@U,on@V,np.ones(len(on))]; mean=A[:,:2].mean(0); g=np.linalg.lstsq(A-[*mean,0],w_*TS,rcond=None)[0]
                gu=U*g[0,0]+V*g[1,0]; gv=U*g[0,1]+V*g[1,1]
                if np.linalg.norm(gu)<1e-5 or np.linalg.norm(gv)<1e-5: gu,gv=U/fsc,V/fsc
                fu,fv=g[2,0]-g[0,0]*mean[0]-g[1,0]*mean[1],g[2,1]-g[0,1]*mean[0]-g[1,1]*mean[1]; su,sv=1/np.linalg.norm(gu),1/np.linalg.norm(gv)
                s.tex.add(m); F.append((a,b,d,m,gu*su,fu%TS,gv*sv,fv%TS,su,sv,None)); continue
            elif side:
                along=unit(ax-n*np.dot(ax,n)); w=unit(np.cross(along,n)); w=w if (w[2]<-.01 or abs(w[2])<=.01 and w@(X+Y*.37)>0) else -w; w0,w1=ext(w); W=w1-w0; g=PLANK.get(m) or GRAINU.get(m); org=s.t
                if round_:                              # wraps round: a whole number of repeats, or up and down again inside one log
                    r=np.cross(Z if abs(ax[2])<.9 else np.array([1.,0,0]),ax); r=unit(r); t=np.cross(ax,r); th=math.atan2(n@t,n@r); tang=np.cross(ax,n); tang=unit(tang); apo=abs(float((on.mean(0)-cen)@n)) or 1.; w0,w1=ext(tang); W=w1-w0; dt=2*math.atan2(W/2,apo); per=2*math.pi*W/dt; org=None; o0=float(cen@tang)
                    if g and per/2<1.5*g*fsc:
                        x0=((th-dt/2)/math.pi)%2; x1=x0+dt/math.pi; f=lambda x:1-abs(x%2-1); y0,y1=(f(x) for x in(x0,x1))
                        if abs(y1-y0)<.3*(x1-x0): y1=y0+(x1-x0)*(1 if y0<.5 else -1)     # the facet that turns
                        i0=int(pick(*(cen-ax*(cen@ax)))*(TS/g)); lo,hi=(i0+.2)*g,(i0+.8)*g; k=(y1-y0)*(hi-lo)/W; gu,cu=k,lo+(hi-lo)*(y0+y1)/2-k*(w0+w1)/2
                    else: k=max(1,round(per/(TS*fsc))); gu=k*TS/per; cu=th/(2*math.pi)*k*TS-gu*o0
                    u=tang*(1 if gu>0 else -1); su=1/max(abs(gu),1e-6); v=-along; sv=fsc; ov=off[1]-0*sv
                    if rows and not g: a0,a1=ext(ax); r_=max(1,round((a1-a0)/(rows*fsc))); sv=(a1-a0)/(rows*r_); v=-ax; ov=a0/sv
                    else: v=-ax if abs(np.dot(n,ax))<.38 else v; ov=off[1]+(cen@ax)/sv+pick(*cen)*TS
                    s.tex.add(m); F.append((a,b,d,m,u,cu%TS,v,ov%TS,su,sv,None)); continue
                if stack:                               # an arch stone: one course (or a few) from joint to joint
                    a0,a1=ext(along); r_=rows or 0; v=along; u=w
                    if r_: k=max(1,round((a1-a0)/(r_*fsc))); sv=(a1-a0)/(r_*k); su=min(max(sv,.6*fsc),1.4*fsc); ov=off[1]+r_*int(pick(*c)*TS/r_)-a0/sv; ou=off[0]+pick(*c,1)*TS-w0/su; org=None
                elif g:                                 # timber: whole boards across it
                    k=max(1,round(W/(g*fsc))); fw=g*k if g<100 else min(TS,W/fsc); sw=W/fw
                    if sw<.55*fsc and k==1: sw=.55*fsc
                    if sw>1.9*fsc and k==1: sw=1.9*fsc
                    i0=int(pick(*(w0*w),*(n*4))*(TS/g)) if g<100 else pick(*(w0*w))*4; base=(i0*g if g<100 else i0*32)+fw/2-(w0+w1)/2/sw; along=along if along@(X+Y*.7+Z*.4)>0 else -along
                    la=pick(*(w0*w),*(n*2))*TS-(s.t@along)/fsc
                    if m in PLANK: u,v,su,sv,ou,ov=w,-along,sw,fsc,off[0]+base,off[1]-la
                    else: u,v,su,sv,ou,ov=along,w,fsc,sw,off[0]+la,off[1]+base
                    org=None
                elif rows:                              # stone beam: courses run along it
                    k=max(1,round(W/(rows*fsc))); sv=min(max(W/(rows*k),.45*fsc),1.7*fsc); su=min(max(sv,.6*fsc),1.5*fsc); u=along if along@(X+Y*.7+Z*.4)>0 else -along; v=w; ov=off[1]+rows*int(pick(*(w0*w))*TS/rows)+rows*k/2-(w0+w1)/2/sv; ou=off[0]+pick(*(w0*w),2)*TS-(s.t@u)/su; org=None
                else: v=-along; u=np.cross(v,n)*-1
            elif cyl is not None and wall:
                tang=hor(); w0,w1=ext(tang); W=w1-w0; apo=abs(float((on.mean(0)-C)@n)); rm=np.linalg.norm((on.mean(0)-C)[:2]) or 1.; dt=2*math.atan2(W/2,rm); k=max(1,round(2*math.pi*(cyl[2] if abs(n[2])<.38 else rm)/(TS*fsc))); per=2*math.pi*W/max(dt,1e-4); g=k*TS/per; th=math.atan2(n[1],n[0])
                u=tang; su=1/g; z0,z1=float(on[:,2].min()),float(on[:,2].max()); ou=off[0]+th/(2*math.pi)*k*TS-g*float(C@tang)
                if abs(n[2])<.38: v=-Z; H=z1-z0; z_=z0
                else: v=-unit(Z-n*n[2]); H=(z1-z0)/abs(v[2]); z_=None
                if rows and len(cyl)<4: r_=max(1,round(H/(rows*fsc))); sv=H/(rows*r_); lowest=on[np.argmin(on[:,2])]; ov=off[1]+PHASE.get(m,0)-float(lowest@v)/sv; org=None
                else: ov=off[1]-float(C@v)/sv; org=None
            elif wall: u=hor(); v=-Z if abs(n[2])<.38 and m not in ROOFS else -unit(Z-n*n[2]); tag='wall' if trim and abs(n[2])<.02 else None
            else: u=X; v=-Y
            if org is not None: ou+=-np.dot(org,u)/su; ov+=-np.dot(org,v)/sv
            s.tex.add(m); F.append((a,b,d,m,u,ou%TS,v,ov%TS,su,sv,(tag,on,n,fsc) if tag else None))
        if len(F)<4: return
        if any(f[3]=='tr_cliffm' for f in F): F=[(*f[:3],'tr_cliffm',*f[4:]) if f[3]=='tr_cliff' else f for f in F]   # moss finds its own place on top
        k=s.cur
        if k[0]=='func_detail_illusionary':       # foliage etc: own brush models, so they don't cut up the solid geometry
            if s._card is not None: k=('func_illusionary',0,('_minlight','42'),('_tr_part',str(s._card)))
            else: k=('func_illusionary',k[1],('_shadow','1'))+k[2:]
            s.kv[k]=dict(k[2:])
        s.grp.setdefault(k,[]).append(F); s.nb+=1
    def settle(s):
        """trims (see hull): whole courses / boards, running round the corners, unless the wall goes on beside or above them"""
        G={}; L=[(k,i,j) for k,B in s.grp.items() for i,F in enumerate(B) for j,f in enumerate(F)]
        def poly(F,j):
            f=F[j]; n=np.cross(f[2]-f[0],f[1]-f[0]); n=n/np.linalg.norm(n); return n,float(n@f[0])
        ext_={}
        for k,B in s.grp.items():
            for i,F in enumerate(B):
                P=np.array([p for f in F for p in f[:3]]); ext_[k,i]=P
                for j,f in enumerate(F):
                    if f[3] not in ROWS and f[3] not in PLANK: continue
                    n,d=poly(F,j); G.setdefault((f[3],*np.round(n,2)+0.,round(d)),[]).append((k,i,j)); G.setdefault((f[3],*np.round(n,2)+0.,round(d)+(1 if d>round(d) else -1)),[]).append((k,i,j))
        cnt=[0,0]
        def rect(F,j,k,i):
            f=F[j]; n,d=poly(F,j); P=f[10][1] if f[10] is not None and f[10][0]=='wall' else ext_[k,i][np.abs(ext_[k,i]@n-d)<.1]; h=np.cross([0,0,1.],n); return (P@h).min(),(P@h).max(),P[:,2].min(),P[:,2].max(),d
        for k,B in s.grp.items():
            for i,F in enumerate(B):
                T=[j for j,f in enumerate(F) if f[10] is not None and f[10][0]=='wall']
                if not T: continue
                clash=False; R={}
                for j in T:
                    f=F[j]
                    if f[3] not in ROWS and f[3] not in PLANK: continue
                    n,d=poly(F,j); r=R[j]=rect(F,j,k,i)
                    for q in G[(f[3],*np.round(n,2)+0.,round(d))]:
                        if q[:2]==(k,i): continue
                        o=rect(s.grp[q[0]][q[1]],q[2],q[0],q[1])
                        if abs(o[4]-r[4])>.3 or o[0]>r[1]+.3 or o[1]<r[0]-.3 or o[2]>r[3]+.3 or o[3]<r[2]-.3: continue
                        lx=min(o[1],r[1])-max(o[0],r[0]); lz=min(o[3],r[3])-max(o[2],r[2])
                        if lx<1 and lz<1: continue                       # only a corner touches
                        qf=s.grp[q[0]][q[1]][q[2]]
                        if qf[10] is not None and qf[10][0]=='wall' and abs(o[2]-r[2])<.1 and abs(o[3]-r[3])<.1 and f[3] in ROWS and lx<1 and False: continue
                        clash=True; break
                    if clash: break
                cnt[clash]+=1
                if clash: continue
                # round the corners, in the order of the normals
                T=[j for j in T if j in R]; T.sort(key=lambda j:math.atan2(F[j][10][2][1],F[j][10][2][0])); x=pick(*ext_[k,i].mean(0))*TS
                stone=[j for j in T if F[j][3] in ROWS]; per=sum(R[j][1]-R[j][0] for j in stone)
                for j in T:
                    f=F[j]; m=f[3]; w0,w1,z0,z1,_=R[j]; fsc=f[10][3]; W=w1-w0; H=z1-z0; u=f[4]; v=np.array([0,0,-1.])
                    if m in ROWS:
                        rw=ROWS[m]; r=max(1,round(H/(rw*fsc))); sv=H/(rw*r)
                        if not .4*fsc<sv<2.2*fsc: sv=min(max(sv,.5*fsc),2*fsc)
                        su=min(max(sv,.65*fsc),1.4*fsc); kk=round(per/(TS*su))
                        if kk and abs(per/(TS*kk)/su-1)<.13 and len(stone)==len(T): su=per/(TS*kk)
                        g=np.cross([0,0,1.],f[10][2]); u=g; ou=x-w0/su; x=x+W/su; ov=rw*int(pick(z0,z1)*TS/rw)+z1/sv
                    else:
                        g=PLANK[m]; kk=max(1,round(W/(g*fsc))); su=W/(g*kk)
                        if not .5*fsc<su<2*fsc: continue
                        u=np.cross([0,0,1.],f[10][2]); ou=g*int(pick(w0,W)*TS/g)-w0/su; sv=fsc; ov=f[7]
                    F[j]=(*f[:4],u,ou%TS,v,ov%TS,su,sv,None)
        s.trims=cnt
    # ---------- primitives
    def _timber(s,mat,d,k):
        """grain along the longest side of a post, rail or plank"""
        if k.get('axis') is None and isinstance(mat,str) and (mat in PLANK or mat in GRAINU):
            o=np.argsort(d); S,M,L=(d[q] for q in o)
            if L>=1.6*M and M<=30: k['axis']=np.eye(3)[o[2]]; 
            if L>=1.6*M and S>=7 and M<=1.7*S and M<=30 and mat in PLANK: k.setdefault('ends','tr_logend')
        return k
    def box(s,x0,y0,z0,x1,y1,z1,mat,sc=1.,trim=True,**k):
        s.hull([(x,y,z) for x in(x0,x1) for y in(y0,y1) for z in(z0,z1)],mat,sc,trim=trim and s.cur[0]!='worldspawn',**s._timber(mat,(abs(x1-x0),abs(y1-y0),abs(z1-z0)),k))
    def bev(s,x0,y0,z0,x1,y1,z1,mat,b=2,sc=1.,**k):  # box with bevelled top + vertical edges
        P=[]
        for z,i in((z0,0),(z1-b,0),(z1,b)):
            for x,sx in((x0+i,1),(x1-i,-1)):
                for y,sy in((y0+i,1),(y1-i,-1)): P+=[(x+sx*b,y,z),(x,y+sy*b,z)]
        s.hull(P,mat,sc,trim=True,**s._timber(mat,(abs(x1-x0),abs(y1-y0),abs(z1-z0)),k))
    def ngon(s,cx,cy,r,n,a0=0,ry=None): return [(cx+r*math.cos(2*math.pi*i/n+a0),cy+(ry or r)*math.sin(2*math.pi*i/n+a0)) for i in range(n)]
    def cyl(s,cx,cy,z0,z1,r0,r1,n,mat,sc=1.,a0=None,**k):
        a0=math.pi/n if a0 is None else a0
        if isinstance(mat,str) and (mat in PLANK) and max(r0,r1)<=14 and 'axis' not in k: k.update(axis=(0,0,1),round_=True); k.setdefault('ends','tr_logend')
        sd=mat if isinstance(mat,str) else (mat.get('side') if isinstance(mat,dict) else None); sd,sc_=(sd[0],sd[1]) if isinstance(sd,tuple) and not isinstance(sd[1],(str,dict)) else (sd,sc)
        if r1>.1 and math.pi*abs(r0-r1)/n>.8 and isinstance(sd,str) and sd not in PLANK and sd not in ROCKY and sd!='skip' and not k and r1>=.45*r0 and r0>=.45*r1 and z1-z0>.3*abs(r0-r1):
            # tapering: every side is two triangles (a hair of twist), so that the picture meets exactly at every edge from top to bottom.
            # Thin columns, where it would slip by less than a unit at the ends, keep their plain sides
            rw=ROWS.get(sd); H=math.hypot(z1-z0,r0-r1); v=(max(1,round(H/(rw*sc_)))*rw/TS) if rw else H/(TS*sc_); ar=max(1,round(math.pi*(r0+r1)/(TS*sc_))); e=max(.15,.0016*max(r0,r1,z1-z0))/(max(r0,r1)*math.sin(math.pi/n)); A=s.ngon(cx,cy,r0,n,a0-e/2); B=s.ngon(cx,cy,r1,n,a0+e/2); o=pick(cx,cy,z0)
            s.hull([(x,y,z0) for x,y in A]+[(x,y,z1) for x,y in B],mat,sc,uv=[(i/n*ar+o,PHASE.get(sd,0)/TS) for i in range(n)]+[(i/n*ar+o,PHASE.get(sd,0)/TS-v) for i in range(n)],wrap=ar,caps=(0,0,1)); return
        s.hull([(x,y,z0) for x,y in s.ngon(cx,cy,r0,n,a0)]+([(x,y,z1) for x,y in s.ngon(cx,cy,r1,n,a0)] if r1>.1 else [(cx,cy,z1)]),mat,sc,cyl=(cx,cy,(r0+r1)/2),**k)
    def tube(s,cx,cy,z0,z1,ro,ri,n,mat,sc=1.,a0=None,ro1=None,ri1=None,skip=()):
        a0=math.pi/n if a0 is None else a0; ro1=ro1 or ro; ri1=ri1 or ri
        for i in range(n):
            if i in skip: continue
            a,b=[2*math.pi*(i+j)/n+a0 for j in(0,1)]
            s.hull([(cx+r*math.cos(t),cy+r*math.sin(t),z) for t in(a,b) for r,z in((ro,z0),(ri,z0),(ro1,z1),(ri1,z1))],mat,sc,cyl=(cx,cy,ro))
    def dome(s,cx,cy,z,r,h,mat,n=12,m=4,sc=1.,onion=False):
        """courses run level round it, whole ones in every ring"""
        pr=[(math.cos(math.pi/2*i/m),math.sin(math.pi/2*i/m)) for i in range(m+1)]; P=[(cx,cy,z+h)]
        for c,q in pr[:-1]: P+=[(x,y,z+h*q) for x,y in s.ngon(cx,cy,r*c,n,math.pi/n)]
        s.hull(P,mat,sc,cyl=(cx,cy,r*.8))
    def beam(s,p,q,w,h=None,mat='tr_logs',sc=.5,ends=None,round_=0,taper=1.,up=(0,0,1)):
        p=np.asarray(p,float);q=np.asarray(q,float);d=unit(q-p);h=h or w
        a=np.cross(np.asarray(up,float),d); a=unit(a) if np.linalg.norm(a)>.05 else np.array([1.,0,0]); b=np.cross(d,a); P=[]
        for c,t in((p,1),(q,taper)):
            if round_: P+=[c+t*(a*w/2*math.cos(2*math.pi*(i+.5)/round_)+b*h/2*math.sin(2*math.pi*(i+.5)/round_)) for i in range(round_)]
            else: P+=[c+t*(a*w/2*i+b*h/2*j) for i in(-1,1) for j in(-1,1)]
        if ends is None and mat in PLANK and min(w,h)>=7 and max(w,h)<=1.7*min(w,h): ends='tr_logend'
        s.hull(P,mat,sc,axis=d,ends=ends,round_=bool(round_))
    def prism(s,poly,z0,z1,mat,sc=1.,**k): s.hull([(x,y,z) for x,y in poly for z in(z0,z1)],mat,sc,trim=True,**k)
    def rock(s,c,r,mat,sc=1.,n=17,sq=(1,1,.8),jit=.27,root=0):
        """a boulder: a lump with flat breaks and worn edges; leaf and snow lumps stay round. A piece of cut stone (rubble) shows one block of
        the masonry it came from. root: the lower half runs on down this far, so that a rock on a slope is an outcrop and never hangs over it"""
        g=s.r; a0=g.random()*6; J=g.random((n,1)); fr=g.uniform(0,360); c=np.asarray(c,float); sq=np.asarray(sq,float)      # (the same draws as always: the layouts depend on them)
        one=mat if isinstance(mat,str) else None; soft=one in('tr_leaf','tr_pine','tr_pines','tr_snow','tr_snowdrift'); q=np.random.default_rng(zlib.crc32(np.r_[a0,J.ravel()].tobytes()))
        if one=='tr_field': mat=one='tr_cliff'
        if one=='tr_mossbrk': mat=one='tr_cliffm'
        if one and one in ROWS: mat=(one,'block')
        if jit==0 or (one and one not in ROCKY and one not in ROWS):                                            # finials, heaps, fruit: as before
            i=np.arange(n)+.5; ph=np.arccos(1-2*i/n); th=math.pi*(1+5**.5)*i+a0; D=np.stack([np.cos(th)*np.sin(ph),np.sin(th)*np.sin(ph),np.cos(ph)],1); P=c+D*(1-jit*J)*r*sq
            if root: P=np.concatenate([P,s._rooted(P,D,c,root)])
            s.hull(P,mat,sc,flat_rot=fr); return
        big=r*sq.max(); N=int(np.clip(26+big*.55,26,72)) if not soft else int(np.clip(20+big*.09,20,36)); i=np.arange(N)+.5; ph=np.arccos(1-2*i/N); th=math.pi*(1+5**.5)*i+a0; D=np.stack([np.cos(th)*np.sin(ph),np.sin(th)*np.sin(ph),np.cos(ph)],1)
        if soft: P=D*(1-(.05+.35*jit)*q.random((N,1)))
        else:
            P=np.sign(D)*np.abs(D)**.86; P/=np.linalg.norm(P,axis=1).mean(); P=P*(1-.05*q.random((N,1)))
            for k in range(int(q.integers(7,11))):                                                               # breaks
                v=unit(q.normal(size=3)*(1,1,.8)); lim=q.uniform(.60,.92)-(.10 if k<2 else 0); e=P@v-lim; P=P-np.maximum(e,0)[:,None]*v*.97
            P*=1.06-.42*jit
        P=c+P*r*sq
        if root: P=np.concatenate([P,s._rooted(P,D,c,root)])
        cur=s.cur; 
        if cur[1]==0 and cur[0]=='func_detail' and (one in ROCKY or one is None): s._pg=s._pg%200+1; s.group('func_detail',34 if not soft else 80,_phong_group=str(s._pg))
        s.hull(P,mat,sc,flat_rot=fr,merge=.9966 if not soft else .9985); s.cur=cur
    def _rooted(s,P,D,c,root): Q=P[D[:,2]<.3].copy(); Q[:,:2]=c[:2]+(Q[:,:2]-c[:2])*1.04; Q[:,2]-=root; return Q
    def skin(s,rings,mat,sc=1.,around=None,along=None,centres=None,v0=0.,split=None):
        """a bent, tapering solid through closed flat rings of points (all the same count): trunks, roots, limbs, rock spans. One continuous
        surface; the picture goes round `around` times and runs on along it, one repeat every `along` units, exact at every corner.
        One brush per piece between two rings, so rings should bulge outwards everywhere (small dents are filled). split: ring points at the
        bottom of deep folds (between the roots of a trunk); each part between two of them is a brush of its own. Returns the v reached"""
        R=[np.asarray(q,float) for q in rings]; n=len(R[0]); C=[q.mean(0) for q in R] if centres is None else [np.asarray(q,float) for q in centres]
        if along is None: along=TS*sc
        sp_=[(split(k) if callable(split) else split) for k in range(len(R)-1)]
        K_=[]
        for k in range(len(R)):                         # a ring that ends an unsplit piece has no dents
            K_.append(np.ones(n,bool))
            if any(0<=q<len(sp_) and not sp_[q] for q in(k-1,k)): K_[k],R[k]=outline(R[k],C[k])
        E=[np.linalg.norm(np.roll(q,-1,0)-q,axis=1) for q in R]
        if around is None: around=max(1,round(float(np.mean([e.sum() for e in E]))/along))
        fr=np.mean([np.r_[0,np.cumsum(e)]/e.sum() for e in E],0); V=[v0]
        for a,b in zip(R,R[1:]): V.append(V[-1]+float(np.linalg.norm(b-a,axis=1).mean())/along)
        N=(np.nan,np.nan)
        for k in range(len(R)-1):
            A,B=R[k],R[k+1]; sp=sp_[k]
            if not sp:
                I,J=np.where(K_[k])[0],np.where(K_[k+1])[0]
                s.hull([*A[I],*B[J]],mat,sc,uv=[(fr[i]*around,V[k]) for i in I]+[(fr[i]*around,V[k+1]) for i in J],wrap=around)
            else:
                for a,b in zip(sp,[*sp[1:],sp[0]+n]):
                    I=range(a,b+1); u=lambda i:(fr[i%n]+i//n)*around; s.hull([C[k],C[k+1],*[A[i%n] for i in I],*[B[i%n] for i in I]],mat,sc,uv=[N,N,*[(u(i),V[k]) for i in I],*[(u(i),V[k+1]) for i in I]])
        return V[-1]
    def limb(s,path,rad,mat='tr_bark',sc=1.,n=9,around=None,wob=.10,flat=None,up=None,v0=0.,seed=None):
        """skin() round a path of points; rad: radius at each. wob: how knobbly. flat: height / width at each point (roots). Rings stay square to
        the bend and don't twist"""
        P=np.asarray(path,float); K=len(P); rad=np.asarray(rad,float); T=np.gradient(P,axis=0); T/=np.linalg.norm(T,axis=1,keepdims=True); q=np.random.default_rng(zlib.crc32(P.astype('<f4').tobytes()) if seed is None else seed)
        a=np.cross(T[0],(0,0,1.) if up is None else up); a=unit(a) if np.linalg.norm(a)>.1 else np.array([1.,0,0]); lob=1+wob*sum(np.cos(np.arange(n)*2*math.pi/n*h+q.random()*6.28)*q.uniform(.4,.9) for h in(2,3)); R=[]
        for k in range(K):
            a=unit(a-T[k]*(a@T[k])); b=np.cross(T[k],a); f=1. if flat is None else flat[k]; w=lob*(1+wob*.5*q.uniform(-1,1,n))
            R.append([P[k]+rad[k]*w[i]*(a*math.cos(2*math.pi*i/n)+b*math.sin(2*math.pi*i/n)*f) for i in range(n)])
        if around is None: around=max(1,round(2*math.pi*float(rad[:max(2,K//2)].mean())/(TS*sc)))
        return s.skin(R,mat,sc,around=around,along=TS*sc,centres=P,v0=v0)
    def arch(s,x0,x1,y0,y1,zs,rise,th,mat,n=8,sc=1.,top=None):
        """voussoir arch spanning x0..x1, springing at zs; if top, spandrels fill up to z=top"""
        cx=(x0+x1)/2;R=(x1-x0)/2; n+=1-n%2                                    # odd: a keystone, no joint at the crown
        for i in range(n):
            P=[];Q=[]
            for j in(0,1):
                a=math.pi*(i+j)/n; c,q=math.cos(a),math.sin(a)
                for y in(y0,y1):
                    P+=[(cx+R*c,y,zs+rise*q),(cx+(R+th)*c,y,zs+(rise+th)*q)]
                    Q+=[(cx+(R+th)*c,y,zs+(rise+th)*q),(cx+(R+th)*c,y,top or 0)]
            a=math.pi*(i+.5)/n; m0=mat[0] if isinstance(mat,tuple) else mat
            s.hull(P,(m0,'stone') if m0 in ROWS else m0,sc,axis=(-R*math.sin(a),0,rise*math.cos(a)))
            if top: s.hull(Q,mat[1] if isinstance(mat,tuple) else mat,sc)
    def wall(s,x0,x1,y0,y1,z0,z1,mat,holes=(),sc=1.):
        """wall along x, holes=(hx0,hx1,hz0,hz1) are cut out"""
        xs=sorted({x0,x1,*[h[0] for h in holes],*[h[1] for h in holes]})
        for a,b in zip(xs,xs[1:]):
            if b-a<.1: continue
            z=z0
            for h in sorted([h for h in holes if h[0]<=a+.05 and h[1]>=b-.05],key=lambda h:h[2]):
                if h[2]>z+.1: s.box(a,y0,z,b,y1,h[2],mat,sc,trim=False)
                z=max(z,h[3])
            if z1>z+.1: s.box(a,y0,z,b,y1,z1,mat,sc,trim=False)
    def steps(s,x0,x1,y0,z0,n,rise,run,mat,sc=1.,base=None):
        """steps going up along +y: every riser is one course, every tread whole slabs from its front edge"""
        one=mat if isinstance(mat,str) else None; rw=ROWS.get(one)
        for i in range(n):
            y,zt=y0+i*run,z0+(i+1)*rise; f=mat
            if rw:
                sv=rise/rw; k=max(1,round(run/(rw*sc))); st=run/(rw*k); of=pick(x0,i)*TS*sc
                f=lambda q,y=y,zt=zt,sv=sv,st=st,of=of:(one,{'at':(x0-of,y,zt),'su':min(max(sv,.55*sc),sc),'sv':sv}) if q[1]<-.7 else (one,{'at':(x0-of,y,0),'su':min(max(st,.6*sc),1.4*sc),'sv':st}) if q[2]>.7 else one
            s.hull([(x,yy,z) for x in(x0,x1) for yy in(y,y0+n*run) for z in(base if base is not None else z0-4,zt)],f,sc)
    def loft(s,rings,mat,sc=1.,**k):
        """rings: list of (center(3), [radii]) same count; star-shaped, horizontal rings"""
        n=len(rings[0][1]); R=[[np.asarray(c,float)+[r[j]*math.cos(2*math.pi*j/n),r[j]*math.sin(2*math.pi*j/n),0] for j in range(n)] for c,r in rings]; s.skin(R,mat,sc,centres=[c for c,_ in rings],**k)
    def tri(s,p0,p1,p2,bot,mat,sc=1.):
        """terrain column: 3 top points, bottom z (scalar or 3)"""
        b=bot if hasattr(bot,'__len__') else (bot,)*3
        s.hull([p0,p1,p2]+[(p[0],p[1],min(z,p[2]-1)) for p,z in zip((p0,p1,p2),b)],mat,sc)
    def card(s,c,u,v,w,h,mat,th=.5):
        """thin double-sided card centred at c; texture u axis along u, v (down) opposite v"""
        c=np.asarray(c,float);u=unit(u);v=unit(np.asarray(v,float)-u*np.dot(u,v));n=np.cross(u,v)
        s._card=s._cn%3; s._cn+=1
        s.hull([c+u*w/2*i+v*h/2*j+n*th*k for i in(-1,1) for j in(-1,1) for k in(-1,1)],lambda q:(mat,'fit') if abs(np.dot(q,n))>.9 else 'skip',axis=v); s._card=None
    def strip(s,c,u,w,h,mat,u0,du,th=.3):
        """upright card that shows the part u0 .. u0+du of the picture's width, its top at the picture's top"""
        c=np.asarray(c,float);u=unit(u);v=np.array([0,0,1.]);n=np.cross(u,v); s._card=s._cn%3; s._cn+=1; P=[];W=[]
        for i in(-1,1):
            for j in(-1,1):
                for k in(-1,1): P.append(c+u*w/2*i+v*h/2*j+n*th*k); W.append((u0+du*(i+1)/2,(1-j)/2*.985+.004))
        s.hull(P,lambda q:mat if abs(np.dot(q,n))>.9 else 'skip',uv=W); s._card=None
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
        s.settle(); o=['// Game: Quake','// Format: Valve','// Generated by data/dev/tools/maps (Tremor RPG)','{','"mapversion" "220"','"classname" "worldspawn"','"wad" "tremor_maps.wad"']
        ws=dict(s.ws)
        if hasattr(s,'minl'): ws.setdefault('light',s.minl); ws.setdefault('_minlight_color','205 215 240')
        o+=[f'"{k}" "{v}"' for k,v in ws.items()]
        def br(F):
            o.append('{')
            for a,b,d,m,u,ou,v,ov,su,sv,*_ in F:
                f=lambda p:'( '+' '.join(f'{x:.5f}'.rstrip('0').rstrip('.') for x in p)+' )'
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
ALIAS={'tr_cliffm':'tr_cliff','tr_cliffg':'tr_cliff','tr_cliffs':'tr_cliff','tr_barkm':'tr_bark'}   # same picture, another layer on top (scripts/tremor_rock.shader)
NT='/home/claude/newtex/'; OT='/mnt/user-data/uploads/TremorRPG/data/textures/'
def wad(names,path):
    pal=np.frombuffer(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'pal.lmp'),'rb').read(),np.uint8).reshape(256,3).astype(float)
    ents=[];blob=b''
    def q(a,alpha=None):
        d=((a[:,:,None,:].astype(float)-pal[None,None,:224])**2).sum(3).argmin(2).astype(np.uint8)
        if alpha is not None: d[alpha<128]=255
        return d
    for n in sorted(names):
        im=None; f=ALIAS.get(n,n)
        for D in(NT,OT):
            for e in('.png','.jpg'):
                if im is None and os.path.exists(D+f+e): im=Image.open(D+f+e)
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
def build(m,out='/home/claude/out',clip=False,light=('-extra4','-dirt','-dirtdepth','48','-dirtscale','.7'),qb=(),vis=False,quiet=True):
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
    run([BIN+'light/light','-nopercent','-threads','2','-wrnormals',*(() if '-bspxhdr' in light else ('-bspxlit',)),'-range','1',*light,b],quiet); strip(b); slim(b); packn(b); return b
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
def packn(b,q=512):
    """BSPX FACENORMALS (light -wrnormals): 12 bytes for every corner of every face. Rounded to 1/512 and shared the zipped file is a third of the size"""
    d=open(b,'rb').read(); L=[struct.unpack_from('<ii',d,4+8*i) for i in range(15)]; end=(max(o+n for o,n in L)+3)&~3
    if d[end:end+4]!=b'BSPX': return
    X=[(nme,d[o:o+l]) for nme,o,l in (struct.unpack_from('<24sii',d,end+8+32*i) for i in range(struct.unpack_from('<i',d,end+4)[0]))]; Y=[]
    for nme,x in X:
        if nme.split(b'\0')[0]==b'FACENORMALS':
            k=struct.unpack_from('<i',x)[0]; n=np.frombuffer(x,'<f4',k*3,4).reshape(-1,3); ix=np.frombuffer(x,'<i4',-1,4+12*k)
            r=np.round(n*q).astype(int); U,inv=np.unique(r,axis=0,return_inverse=True); inv=inv.ravel(); cnt=np.bincount(inv[ix],minlength=len(U)); o=np.argsort(-cnt,kind='stable'); o=o[cnt[o]>0]; back=np.zeros(len(U),int); back[o]=np.arange(len(o)); v=U[o]/q; v=v/np.maximum(np.linalg.norm(v,axis=1),1e-6)[:,None]
            x=struct.pack('<i',len(o))+v.astype('<f4').tobytes()+back[inv[ix]].astype('<i4').tobytes()
        Y.append((nme,x))
    p=end+8+32*len(Y); hx=b'BSPX'+struct.pack('<i',len(Y)); bx=b''
    for nme,x in Y: hx+=struct.pack('<24sii',nme,p+len(bx),len(x)); bx+=x+b'\0'*(-len(x)%4)
    open(b,'wb').write(d[:end]+hx+bx)
