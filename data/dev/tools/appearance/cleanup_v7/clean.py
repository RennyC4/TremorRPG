from chart import *
from scipy.ndimage import gaussian_filter, distance_transform_edt, binary_dilation, map_coordinates
from scipy.spatial import cKDTree
S=2
def poly(sh,pts,s=S):
    m=np.zeros(sh,'u1'); cv2.fillPoly(m,[np.int32(np.array(pts)*s*16)],1,shift=4); return m>0
def fill(img,valid,per=False):
    """push-pull fill of ~valid"""
    if per: w=256; img=np.concatenate([img[:,-w:],img,img[:,:w]],1); valid=np.concatenate([valid[:,-w:],valid,valid[:,:w]],1)
    img=img.astype('f4'); L=[(img*valid[...,None],valid.astype('f4'))]
    while min(L[-1][1].shape)>2:
        a,w_=L[-1]; h=((a.shape[1]+1)//2,(a.shape[0]+1)//2); a2=cv2.resize(cv2.GaussianBlur(a,(5,5),1.2),h,interpolation=cv2.INTER_AREA); w2=cv2.resize(cv2.GaussianBlur(w_,(5,5),1.2),h,interpolation=cv2.INTER_AREA); L.append((a2,w2))
    out=L[-1][0]/np.maximum(L[-1][1],1e-6)[...,None]
    for a,w_ in L[-2::-1]:
        up=cv2.resize(out,(a.shape[1],a.shape[0]),interpolation=cv2.INTER_CUBIC if min(a.shape[:2])>8 else cv2.INTER_LINEAR); k=np.clip(w_*1.0,0,1)[...,None]; out=a/np.maximum(w_,1e-6)[...,None]*k+up*(1-k) if True else up
    # relax so the seam with the kept pixels is smooth
    r=out.copy(); hole=~valid
    for s in(12,6,3):
        b=cv2.GaussianBlur(np.where(valid[...,None],img,r),(0,0),s); r=np.where(hole[...,None],b,img)
    if per: r=r[:,w:-w]
    return r.astype('f4')
def feather(m,s): return np.clip(1-distance_transform_edt(~m)/s,0,1).astype('f4')
rng=np.random.default_rng(5)
def grain(sh,s=1.2,a=.012): return gaussian_filter(rng.normal(size=sh),s)*a*s*3.5
def signed(sh,line,s=S):
    """signed distance to a polyline that spans the chart left to right; + = below (larger y)"""
    p=np.array(line,float)*s; y=np.interp(np.arange(sh[1]),p[:,0],p[:,1]); yy=np.arange(sh[0])[:,None]; d=yy-y[None]
    sl=np.gradient(y); return (d/np.sqrt(1+sl**2)).astype('f4')
class Work:
    def __init__(s,b): s.b=b; s.tex=b.tex.copy(); s.mask=b.mask.copy(); s.touched=np.zeros(b.tex.shape[:2],bool)
    def open(s,c): s.c=c; s.a=c.view(s.tex); s.m=c.view(s.mask); s.wa=np.zeros(s.a.shape[:2],'f4'); s.wm=np.zeros_like(s.wa); return s.a.shape[:2]
    def inpaint(s,reg,avoid=None,fe=6,extra=None):
        v=s.c.alpha&~reg
        if avoid is not None: v&=~avoid
        f=fill(s.a,v,s.c.per)+(grain(reg.shape)[...,None]*[1,.8,.7]).astype('f4'); w=feather(reg,fe)[...,None]; s.a=(s.a*(1-w)+f*w).astype('f4'); s.wa=np.maximum(s.wa,(w[...,0]>0)*1.)
    def setm(s,reg,rgb): s.m[reg]=rgb; s.wm[reg]=1
    def edge(s,sd,reg,skin,w_sk,w_cl,shadow=.35,hem=0,clothrgb=None):
        """redraw the border sd=0 inside reg. skin = sd>0 side is skin (True) or cloth"""
        g=sd if skin else -sd # g>0 = skin side
        vs=s.c.alpha&(g>w_sk); vc=s.c.alpha&(g<-w_cl)
        k=reg|(np.abs(g)<max(w_sk,w_cl)*3)
        fs=fill(s.a,vs&k,s.c.per); fc=fill(s.a,vc&k,s.c.per)
        n=grain(reg.shape)[...,None].astype('f4')
        sk=np.where((g>w_sk)[...,None],s.a,fs+n); cl=np.where((g<-w_cl)[...,None],s.a,fc+n)
        sk=sk*(1-shadow*np.exp(-np.maximum(g,0)/7))[...,None]
        if hem: cl=cl*(1-.22*np.exp(-((g+hem)/2.2)**2)-.12*np.exp(-np.maximum(-g,0)/3))[...,None]
        t=np.clip(g/2.5+.5,0,1)[...,None]; out=cl*(1-t)+sk*t
        w=np.clip(np.minimum((w_sk*1.3-g)/(w_sk*.3),(g+w_cl*1.3)/(w_cl*.3)),0,1)*reg; w=cv2.GaussianBlur(w.astype('f4'),(0,0),2)[...,None]
        s.a=(s.a*(1-w)+out*w).astype('f4'); s.wa=np.maximum(s.wa,(w[...,0]>0)*1.)
        z=reg&(w[...,0]>.05); s.m[z&(g>0)]=[1,0,0]; s.m[z&(g<=0)]=0; s.wm[z]=1
    def close(s,tol=.005):
        s.m=cv2.GaussianBlur(s.m.astype('f4'),(0,0),1.0)
        t0=s.tex.copy(); m0=s.mask.copy(); s.c.back(s.tex,s.a,cv2.GaussianBlur(s.wa,(0,0),1),tol); s.c.back(s.mask,s.m,(s.wm>0).astype('f4'),tol)
    def bleed(s,n=4):
        """extend islands so mip / bilinear reads at their edge stay clean"""
        pass

def voxsmooth(P,V,W,vox,sig):
    lo=P.min(0)-4*sig; idx=((P-lo)/vox); dim=np.ceil(idx.max(0)+4*sig/vox).astype(int)+2; i0=np.floor(idx).astype(int); flat=np.ravel_multi_index(i0.T,dim)
    w=np.bincount(flat,W,np.prod(dim)).reshape(dim); w=gaussian_filter(w,sig/vox); out=[]
    for k in range(V.shape[1]):
        a=np.bincount(flat,V[:,k]*W,np.prod(dim)).reshape(dim); a=gaussian_filter(a,sig/vox); out.append(map_coordinates(a,(idx-.5).T,order=1)/np.maximum(map_coordinates(w,(idx-.5).T,order=1),1e-9))
    return np.stack(out,1)
LUM=np.array([.2126,.7152,.0722])
def even_skin(w,keep_face,sig,kc,kl,vox=.004):
    """pull slow colour drift of the skin towards its average; weight 0 on the features of the face"""
    b=w.b; m=b.cov&(w.mask[...,0]>.6); P=b.P[m]; C=w.tex[m]; f=keep_face(P); mu=np.median(C,0)
    lo=voxsmooth(P,C,np.ones(len(P)),vox,sig); l=lo@LUM; lm=mu@LUM
    tgt=(mu/lm)[None]*l[:,None]*(1-kc*0)+0; chro=lo*(1-kc)+tgt*kc # chroma
    nl=(l/lm)**(-kl); g=(chro/np.maximum(lo,1e-3))*nl[:,None]; g=1+(g-1)*f[:,None]
    w.tex[m]=np.clip(C*np.clip(g,.6,1.7),0,1)
def even_hair(w,sig,k,vox=.004):
    b=w.b; m=b.cov&(w.mask[...,1]>.6); P=b.P[m]; C=w.tex[m]; l=np.maximum(C@LUM,.004); lo=np.exp(voxsmooth(P,np.log(l)[:,None],np.ones(len(P)),vox,sig))[:,0]; mu=np.exp(np.median(np.log(l)))
    g=(mu/lo)**k; w.tex[m]=np.clip(C*g[:,None],0,1)
_eh=even_hair
def even_hair(w,sig,k,vox=.004,hi=1.6,lo_=.45):
    _eh(w,sig,k,vox); b=w.b; m=b.cov&(w.mask[...,1]>.5); C=w.tex[m]; P=b.P[m]; l=np.maximum(C@LUM,.002); lo=np.exp(voxsmooth(P,np.log(np.maximum(l,.004))[:,None],np.ones(len(P)),vox,sig*1.5))[:,0]; mu=np.exp(np.median(np.log(l))); hc=np.median(C/l[:,None],0)
    n=np.clip(l,np.maximum(mu*lo_,lo*.3),np.minimum(lo*hi,mu*2.6)); bad=np.clip((l/lo-1.25)/.5,0,1)[:,None] # skin colour in the soft hairline
    w.tex[m]=(C/l[:,None]*(1-bad)+hc*bad)*n[:,None]
# ------------------------------------------------------------------ eyes: painted in a front view (mm)
EYES={ # iris centre x,y (m), opening: inner/outer corner x and y, top and bottom of the opening (mm from the iris centre), natural iris colour
 'm':[dict(c=(-.0355,1.6338),x=(-11.5,11.0),yc=(-1.6,-1.2),top=3.6,bot=-3.7),dict(c=(.0333,1.6338),x=(-10.5,13.0),yc=(-1.4,-1.0),top=3.4,bot=-3.8)],
 'f':[dict(c=(-.0248,1.5795),x=(-11.0,13.0),yc=(-1.8,-2.2),top=4.6,bot=-4.6),dict(c=(.0367,1.5790),x=(-12.0,13.0),yc=(-2.6,-1.4),top=4.6,bot=-4.6)]}
IRIS={'m':(.42,.47,.485),'f':(.365,.385,.335)}
def ss(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def eye_paint(g,k,X,Y,bg):
    """X,Y metres; bg = colour underneath. returns colour, iris weight, inside weight"""
    e=EYES[g][k]; x=(X-e['c'][0])*1000; y=(Y-e['c'][1])*1000; x0,x1=e['x']; t=np.clip((x-x0)/(x1-x0),0,1); base=e['yc'][0]+(e['yc'][1]-e['yc'][0])*t
    pk=.46; w=np.where(t<pk,.5*t/pk,.5+.5*(t-pk)/(1-pk)); a=np.sin(np.pi*w)
    yu=base+(e['top']-base)*a**.75; yl=base+(e['bot']-base)*a**.85
    ins=ss(-.55,.55,np.minimum(yu-y,y-yl))*ss(-.3,.8,np.minimum(x-x0,x1-x))
    r=np.hypot(x,y); sh=np.clip((yu-y)/5,0,1) # shade under the upper lid
    scl=np.array([.83,.79,.77])*(1 if g=='m' else .86)*(.62+.38*sh)[...,None]; cr=np.clip(1-np.minimum(x-x0,x1-x)/4.5,0,1)[...,None]; scl=scl*(1-cr*.5)+np.array([.66,.42,.38])*cr*.5
    ang=np.arctan2(y,x); fib=1+.10*np.sin(ang*17+1.3)+.07*np.sin(ang*29); ir=np.array(IRIS[g])*((.78+.45*ss(-5,4,-y))*(1-.62*ss(3.7,5.5,r))*fib*(.7+.3*sh))[...,None]
    ir=ir*(1-ss(2.5,1.6,r))[...,None]+.035*ss(2.5,1.6,r)[...,None]
    wi=ss(5.7,4.7,r); c=scl*(1-wi[...,None])+ir*wi[...,None]; gl=np.exp(-(((x+1.5)/.75)**2+((y-1.9)/.7)**2)); c=c+(.95-c)*(gl*.85)[...,None]
    # lash line on the upper lid, a soft one on the lower
    fr=ss(-.5,1.5,np.minimum(x-x0+1,x1+1-x)); up=np.exp(-((y-yu-.35)/.85)**2)*fr; lo=np.exp(-((y-yl+.3)/.7)**2)*fr; cre=np.exp(-((y-yu-3.0)/.8)**2)*fr*a
    out=bg*(1-.10*lo)[...,None]*(1-.16*cre)[...,None]; out=out*(1-ins)[...,None]+c*ins[...,None]; out=out*(1-(up*(.80 if g=='m' else .88)))[...,None]+np.array([.05,.035,.03])*(up*(.80 if g=='m' else .88))[...,None]
    out=out*(1-lo*.30)[...,None]
    return out,wi*ins*(1-up)*(1-gl*.8),ins
def front_chart(b,rect,ppm,nohair=None):
    x0,x1,y0,y1=rect
    return Chart(b,lambda P:np.stack([(P[...,0]-x0)/(x1-x0),(P[...,1]-y0)/(y1-y0),P[...,2]*3],-1),int((x1-x0)*ppm),int((y1-y0)*ppm),per=False,nohair=nohair)
def do_eyes(w,ppm=12000):
    g=w.b.g
    for k,e in enumerate(EYES[g]):
        cx,cy=e['c']; R=(cx-.03,cx+.03,cy-.022,cy+.022); sh=w.open(front_chart(w.b,R,ppm,nohair=w.mask)); yy,xx=np.mgrid[0:sh[0],0:sh[1]]; X=R[0]+(xx+.5)/sh[1]*(R[1]-R[0]); Y=R[3]-(yy+.5)/sh[0]*(R[3]-R[2]); x=(X-cx)*1000; y=(Y-cy)*1000
        _,_,ins=eye_paint(g,k,X,Y,w.a); hole=cv2.dilate((ins>.02).astype('u1'),np.ones((int(ppm*.0022),)*2))>0
        smooth=cv2.GaussianBlur(fill(w.a,w.c.alpha&~hole),(0,0),ppm*.0011) # skin round the eye without the hard shard edges
        dx=np.maximum(np.maximum(e['x'][0]-x,x-e['x'][1]),0); dy=np.maximum(np.maximum(-5.5-y,y-6.5),0); f=ss(5.,1.5,np.hypot(dx,dy)); hair=w.m[...,1]>.4; f=f*~hair
        bg=w.a*(1-f[...,None])+smooth*f[...,None]; c,wi,ins=eye_paint(g,k,X,Y,bg); c=np.where(hair[...,None],w.a,c)
        w.a=c.astype('f4'); w.wa=(f>0).astype('f4'); near=(f>.3)&~hair; w.m[near]=np.stack([1-np.clip(ins*1.3,0,1),0*ins,wi],-1)[near]; w.wm=near.astype('f4')
        s=w.c; s.back(w.tex,w.a,w.wa,.012); s.back(w.mask,w.m,w.wm,.012)
