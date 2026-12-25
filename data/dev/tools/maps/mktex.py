# Tremor RPG map textures (tr_*). Procedural, tileable. Deterministic.
import numpy as np, sys, os
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as nd
from scipy.spatial import cKDTree
OUT=sys.argv[1] if len(sys.argv)>1 else '/home/claude/newtex/'
SRC=sys.argv[2] if len(sys.argv)>2 else '/mnt/user-data/uploads/TremorRPG/data/textures/'
os.makedirs(OUT,exist_ok=True)
N=1024; Image.MAX_IMAGE_PIXELS=None
Y,X=np.mgrid[0:N,0:N].astype(np.float32)
def rng(s): return np.random.default_rng(s)
def fbm(seed,beta=1.8,lo=2,hi=400,ax=1.,ay=1.):
    f=np.fft.fftfreq(N)*N; fx,fy=np.meshgrid(f/ax,f/ay); r=np.hypot(fx,fy); r[0,0]=1
    a=r**(-beta/2-.5)*(r>=lo)*np.exp(-(r/hi)**2); a[0,0]=0
    v=np.fft.ifft2(np.fft.fft2(rng(seed).standard_normal((N,N)))*a).real
    return ((v-v.mean())/v.std()).astype(np.float32)
def blur(a,s): return nd.gaussian_filter(a,s,mode='wrap')
def sm(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def ramp(v,cols):
    v=np.clip(v,0,1)*(len(cols)-1); i=np.minimum(v.astype(int),len(cols)-2); c=np.array(cols,np.float32); f=(v-i)[...,None]
    return c[i]*(1-f)+c[i+1]*f
def lerp(a,b,t): t=np.asarray(t)[...,None] if np.ndim(t)==2 else t; return a*(1-t)+b*t
def worley(seed,n,jit=1.,sx=1.,sy=1.):
    r=rng(seed); g=int(round(n**.5)); P=np.stack(np.meshgrid(np.arange(g),np.arange(g)),-1).reshape(-1,2).astype(float); P=(P+.5+jit*(r.random(P.shape)-.5))*N/g
    Q=np.concatenate([P+[a*N,b*N] for a in(-1,0,1) for b in(-1,0,1)]); wx=fbm(seed+5,2.2,2,20)*6; wy=fbm(seed+6,2.2,2,20)*6
    t=cKDTree(Q); q=np.stack([(X+wx).ravel(),(Y+wy).ravel()],1); d,i=t.query(q,k=2); i=i%len(P)
    return d[:,0].reshape(N,N),d[:,1].reshape(N,N),i[:,0].reshape(N,N)
MUTE={'tr_leaf':(.78,.86),'{tr_leafc':(.78,.88),'{tr_ivy':(.8,.95),'tr_slate':(.72,.92),'tr_terra':(.75,.9),'tr_clothr':(.8,.9),'tr_clothb':(.75,.9),'tr_bansun':(.8,.9),'tr_banice':(.78,.9),'tr_awnr':(.75,.9),'tr_awnb':(.75,.9),'tr_mosaic':(.75,.9),'tr_adobe':(.8,.95),'tr_sandblk':(.8,.95),'tr_mesa':(.8,.95),'tr_gold':(.8,.85),'tr_rug':(.8,.9),'tr_window':(.85,.95),'tr_doorb':(.75,.9),'{tr_palm':(.85,.95),'tr_marble':(1,.9),'tr_snow':(.85,.84),'tr_marblef':(.95,.80),'tr_pines':(.9,.9),'tr_cobbles':(.8,.92)}
def save(name,c,h=None,ns=3.,alpha=None):
    if name in MUTE: sa,br=MUTE[name]; g=np.asarray(c,np.float32).mean(2,keepdims=True); c=(g+(c-g)*sa)*br
    c=np.clip(c,0,255).astype(np.uint8)
    if alpha is not None: Image.fromarray(np.dstack([c,(np.clip(alpha,0,1)*255).astype(np.uint8)]),'RGBA').save(OUT+name+'.png')
    else: Image.fromarray(c).save(OUT+name+'.jpg',quality=92)
    if h is not None:
        dx=(np.roll(h,-1,1)-np.roll(h,1,1))*ns; dy=(np.roll(h,-1,0)-np.roll(h,1,0))*ns
        n=np.dstack([-dx,dy,np.ones_like(h)]); n/=np.linalg.norm(n,axis=2,keepdims=True)
        Image.fromarray(((n*.5+.5)*255).astype(np.uint8)).save(OUT+name+'_norm.jpg',quality=90)
    print(name,flush=True)
def ao(h,s=10,k=1.): return np.clip(1-k*np.clip(blur(h,s)-h,0,1),.3,1.1)
def bricks(seed,rows,wmin,wmax,gap=6,rnd=10):
    """running-bond with random widths -> (dist to edge, id, row)"""
    r=rng(seed); wx=X+fbm(seed+1,2,3,30)*1.6; wy=Y+fbm(seed+2,2,3,30)*1.6
    d=np.zeros((N,N),np.float32); ident=np.zeros((N,N),int); rh=N/rows; k=0
    ro=np.floor(wy/rh).astype(int)%rows; ly=(wy%rh)
    for j in range(rows):
        ed=[r.integers(0,int(wmin))]; 
        while N-ed[-1]+ed[0]>wmax*1.2: ed.append(ed[-1]+int(r.uniform(wmin,wmax)))
        if len(ed)<2: ed.append(ed[0]+N//2)
        ed=np.array(ed); m=ro==j; x=wx[m]%N; x=np.where(x<ed[0],x+N,x); i=np.searchsorted(ed,x,'right')-1; a=ed[i]; b=np.where(i+1<len(ed),ed[np.minimum(i+1,len(ed)-1)],ed[0]+N)
        dx=np.minimum(x-a,b-x); dy=np.minimum(ly[m],rh-ly[m]); 
        qx=np.maximum(rnd-(dx-gap/2),0);qy=np.maximum(rnd-(dy-gap/2),0)
        d[m]=np.minimum(np.minimum(dx,dy)-gap/2,rnd-np.hypot(qx,qy)); ident[m]=k+i; k+=len(ed)
    return d,ident,k
def stonew(name,seed,rows,wmin,wmax,cols,mortar,gap=6,rnd=12,bev=10,rough=.25,tone=.5,vein=None,ns=5,grime=.35):
    d,i,k=bricks(seed,rows,wmin,wmax,gap,rnd); r=rng(seed+9); t=r.random(k)
    n=fbm(seed+3,1.5,3); f=fbm(seed+4,.9,20)
    v=t[i]*tone+(1-tone)*.5+n*.10+f*.05
    c=ramp(v,cols); e=sm(0,bev,d)
    pit=sm(1.6,2.4,fbm(seed+7,1.2,20,200)); h=e*(.55+.12*t[i])+n*.05*rough*4*e+f*.02-pit*.12*e
    if vein is not None: vv=np.exp(-(fbm(seed+11,2.4,2,60)*9)**2); c=lerp(c,np.array(vein,np.float32),vv*.35*e)
    mc=np.array(mortar,np.float32)*(1+.12*f)[...,None]
    c=lerp(mc,c,sm(-1,3,d)); c*=(.72+.28*e)[...,None]*ao(h,12,.9)[...,None]*(1-.35*pit)[...,None]
    c*=(1+.10*sm(bev*.3,bev,d)*sm(bev*2.2,bev,d))[...,None]
    c*=(1-grime*sm(.4,2.2,fbm(seed+8,2.2,2,40)))[...,None]
    save(name,c,h,ns)
def plaster(name,seed,a,b,stain,brick=None):
    big=fbm(seed,2.2,2,30); n=fbm(seed+1,1.4,4); f=fbm(seed+2,.7,40); tr=fbm(seed+3,1.6,6,200,ax=.45,ay=1.4)
    c=ramp(.5+.16*n+.12*big+.05*f+.05*tr,[a,b]); h=n*.05+tr*.03+f*.012
    cr=np.exp(-(fbm(seed+4,2.0,3,90)*26)**2)*sm(.2,1.2,fbm(seed+5,2,2,12)); h-=cr*.10; c*=(1-.35*cr)[...,None]
    c=lerp(c,np.array(stain,np.float32),.32*sm(.5,2.,fbm(seed+6,2.2,2,40)))
    if brick:
        d,i,k=bricks(seed+20,14,120,170,8,8); m=sm(1.45,1.62,fbm(seed+7,2.0,2,80)+.03*f); t=rng(seed).random(k)
        bc=ramp(t[i]*.6+.2+.08*n,brick)*(.55+.45*sm(-1,8,d))[...,None]; c=lerp(c,bc,m); h=h*(1-m)+m*(-.25+.2*sm(0,8,d)); rim=np.exp(-((fbm(seed+7,2.0,2,80)+.03*f-1.5)/.09)**2); c*=(1-.25*rim)[...,None]
    save(name,c*ao(h,8,.8)[...,None],h,6)
def wood(name,seed,planks,cols,dark=.5,vert=True):
    g=fbm(seed,1.3,3,400,ax=14 if vert else 1,ay=1 if vert else 14); g=fbm(seed,1.2,2,400,ax=1,ay=.06) if vert else fbm(seed,1.2,2,400,ax=.06,ay=1)
    U=(X if vert else Y)+fbm(seed+3,2,2,8)*1.2; w=N/planks; i=np.floor(U/w).astype(int)%planks; l=U%w; e=np.minimum(l,w-l); t=rng(seed).random(planks)
    f=fbm(seed+1,.8,30); v=.25+.5*t[i]+.17*g+.03*f; c=ramp(v,cols); s=sm(0,7,e); h=s*.5+g*.05
    save(name,c*(1-dark+dark*s)[...,None]*ao(h,8,.8)[...,None],h,4)
def shingles(name,seed,rows,per,cols,round_=True,gap=5,snow=None):
    rh=N/rows; w=N/per; best=np.zeros((N,N),np.float32); c=np.zeros((N,N,3),np.float32); r=rng(seed); t=r.random((rows,per)); jl=r.random((rows,per))*.10; g=fbm(seed+1,1.2,3,400,ax=1,ay=.12); f=fbm(seed+2,.8,20)
    # v from top of exposed tile. each row overlaps the one below (row j+1 is lower, underneath)
    H=np.zeros((N,N),np.float32); done=np.zeros((N,N),bool)
    for lay in range(2):          # lay0: the tile whose tail covers this pixel (belongs to the row above), lay1: tile below
        j=np.floor(Y/rh).astype(int)-(1-lay); ly=Y-(np.floor(Y/rh)-(1-lay))*rh; jj=j%rows
        x=X+(jj%2)*w/2; i=np.floor(x/w).astype(int)%per; lx=(x%w)-w/2
        L=rh*(1.42-jl[jj,i]); tail=L-ly
        if round_: rr=w/2-gap/2; edge=np.where(tail<rr,rr-np.hypot(lx,np.maximum(rr-tail,0)),rr-abs(lx))
        else: edge=np.minimum(w/2-gap/2-abs(lx),tail)
        m=(edge>0)&~done
        v=t[jj,i]*.75+.12+.10*g+.04*f; cc=ramp(v,cols); hh=.35+.45*ly/L+.06*g+.12*t[jj,i]
        sh=sm(0,7,edge); 
        if lay==1: # shadow cast by tail above
            pass
        c[m]=(cc*(.62+.38*sh)[...,None])[m]; H[m]=(hh*(.85+.15*sh)-(.35 if lay else 0))[m]; done|=m
    c[~done]*=0; H[~done]=0
    sh=np.clip(np.maximum(np.roll(blur(H,3),7,0),np.roll(blur(H,5),14,0))-H,0,1); c*=(1-.75*np.clip(sh*1.6,0,1))[...,None]
    c=np.maximum(c,np.array(cols[0])*.35)
    if snow: m=sm(-.1,.7,fbm(seed+8,2,2,60)+.9*(H-.5)); c=lerp(c,np.array(snow,np.float32)*(1+.03*f)[...,None],m); H=np.maximum(H,m*.9)
    save(name,c,H,5)
def fieldstone(name,seed,n,cols,mortar,gap=10,moss=None,ns=6):
    d1,d2,i=worley(seed,n,.85); e=d2-d1; k=n+200; t=rng(seed).random(k); nn=fbm(seed+3,1.4,4); f=fbm(seed+4,.8,20)
    s=sm(gap*.4,gap*2.6,e); c=ramp(t[i%k]*.65+.17+.10*nn+.05*f,cols); h=s*(.6+.2*t[i%k])+nn*.07*s+f*.015
    c=lerp(np.array(mortar,np.float32)*(1+.15*f)[...,None],c,sm(gap*.2,gap*.9,e))*(.62+.38*s)[...,None]
    if moss: m=sm(.3,1.3,fbm(seed+7,1.8,3,100)-1.2*(s-.5)); c=lerp(c,ramp(.5+.2*f,moss),m*.85)
    save(name,c*ao(h,14,.8)[...,None],h,ns)
def cloth(name,seed,cols,stripes=0,cols2=None,emb=None):
    we=np.sin(X*2*np.pi*N/8/N)*.5+np.sin(Y*2*np.pi*N/8/N)*.5; f=fbm(seed,1.0,8); b=fbm(seed+1,2.2,1,10,ax=1.8,ay=.7); c=ramp(.5+.12*b+.06*f+.05*we,cols)
    if stripes: m=((X/(N/stripes)).astype(int)%2)==1; c=np.where(m[...,None],ramp(.5+.12*b+.06*f+.05*we,cols2),c)
    h=we*.03+b*.12; 
    if emb is not None:
        im=Image.new('L',(N,N),0); d=ImageDraw.Draw(im); emb(d); m=np.asarray(im.filter(ImageFilter.GaussianBlur(1.2)),np.float32)/255; c=lerp(c,np.array([205,165,80],np.float32)*(1+.12*f+.1*we)[...,None],m); h+=m*.1
    save(name,c,h,4)
S=lambda n:Image.open(SRC+n).convert('RGB').resize((N,N),Image.LANCZOS)
A=lambda n:np.asarray(S(n)).astype(np.float32)
def main():
    # ---- walls
    plaster('tr_adobe',100,(176,122,78),(222,174,122),(140,92,60),[(120,66,40),(178,106,66)])
    plaster('tr_adobew',130,(205,192,166),(238,229,208),(176,146,108),[(150,100,66),(196,140,96)])
    plaster('tr_plaster',160,(168,156,136),(206,196,176),(120,108,90))
    stonew('tr_sandblk',200,8,150,330,[(150,104,64),(188,140,90),(214,170,116)],(122,86,56),7,14,12)
    stonew('tr_marble',230,6,220,420,[(196,198,204),(222,222,224),(240,238,234)],(176,178,186),4,8,9,.15,.45,(150,156,172),4,.18)
    stonew('tr_graystone',260,8,140,300,[(84,86,88),(116,117,116),(146,144,138)],(58,58,58),9,16,14,.4,.6,None,6)
    stonew('tr_flag',275,4,230,400,[(104,102,98),(124,121,115),(146,142,134)],(74,71,66),5,12,9,.35,.55,None,4,.4)
    stonew('tr_flags',277,4,230,400,[(170,128,86),(196,152,106),(216,176,130)],(132,96,64),5,12,9,.35,.55,None,4,.3)
    stonew('tr_mossbrk',290,8,140,300,[(88,88,78),(118,114,100),(142,136,118)],(48,52,36),10,18,15,.5,.6,None,6,.45)
    fieldstone('tr_field',320,64,[(82,82,82),(118,114,108),(150,144,134)],(54,52,48),12)
    fieldstone('tr_cobble',350,144,[(92,88,82),(124,118,108),(150,142,128)],(60,54,46),9,None,5)
    fieldstone('tr_cobbles',380,144,[(150,116,82),(182,144,104),(206,170,128)],(120,90,62),9,None,5)
    # ---- mosaic + inlaid floor
    q=64; ix=(X//q).astype(int);iy=(Y//q).astype(int); lx=X%q;ly=Y%q; e=np.minimum(np.minimum(lx,q-lx),np.minimum(ly,q-ly)); t=rng(5).random((16,16)); f=fbm(6,1,8); u=abs(((X%256)-128));v=abs(((Y%256)-128)); st=(np.minimum(u+v,np.maximum(u,v)*1.42)<92); cen=(np.maximum(u,v)<34)|(u+v<46); ring=abs(np.minimum(u+v,np.maximum(u,v)*1.42)-96)<7
    c=ramp(.3+.4*t[iy,ix]+.06*f,[(26,92,112),(52,140,158)]); c[st]=ramp(.3+.4*t[iy,ix]+.06*f,[(214,200,172),(240,230,206)])[st]; c[cen]=ramp(.5+.1*f,[(176,96,44),(206,128,60)])[cen]; c[ring]=(196,154,72); s=sm(1,5,e); h=s*.4+.01*f
    save('tr_mosaic',c*(.55+.45*s)[...,None],h,5)
    e=np.minimum(np.minimum(X%512,512-X%512),np.minimum(Y%512,512-Y%512)); u=abs(X%512-256);v=abs(Y%512-256); dia=u+v; n=fbm(41,1.6,2); f=fbm(42,.9,20); vv=np.exp(-(fbm(43,2.4,2,60)*9)**2)
    c=ramp(.5+.12*n+.03*f,[(196,196,204),(236,234,232)]); c=lerp(c,np.array([160,164,178.]),.4*vv); chk=dia<150; c[chk]=ramp(.5+.15*n,[(92,108,140),(130,146,176)])[chk]; band=e<46; c[band]=ramp(.5+.15*n,[(150,158,180),(178,186,204)])[band]; g=abs(dia-156)<7; c[g]=(202,164,86)
    s=np.minimum(sm(1,5,e),np.minimum(sm(0,4,abs(e-46)),sm(0,4,abs(dia-150)))); save('tr_marblef',c*(.6+.4*s)[...,None],s*.3,4)
    # ---- roofs
    shingles('tr_slate',400,10,8,[(38,60,96),(62,92,136),(98,130,170)])
    shingles('tr_shingle',430,9,10,[(58,42,30),(94,70,50),(132,104,76)],False)
    shingles('tr_terra',460,9,8,[(122,56,34),(166,84,50),(196,116,74)])
    g=fbm(470,1.1,3,400,ax=1,ay=.05); f=fbm(471,1.0,12); ly=(Y+fbm(472,2,3,30)*7)%256/256; c=ramp(.45+.16*g+.07*f,[(92,72,40),(150,122,70),(196,168,104)])*(.62+.38*sm(0,.25,ly)*sm(1.05,.9,ly)+.1*ly)[...,None]; save('tr_thatch',c,g*.10+ly*.35,5)
    # ---- wood
    wood('tr_boards',500,8,[(72,50,34),(108,78,52),(146,112,78)],.6)
    wood('tr_logs',510,6,[(60,42,28),(94,66,44),(128,96,66)],.2)
    im=None; w=N/6; l=(X%w)/w; H=np.sqrt(np.clip(1-(2*l-1)**2,0,1)); g=fbm(511,1.2,2,400,ax=1,ay=.06); f=fbm(512,.8,20); t=rng(7).random(6); c=ramp(.2+.45*t[(X//w).astype(int)]+.18*g+.05*f,[(56,40,28),(92,66,46),(132,102,72)]); save('tr_logs',c*(.28+.78*H)[...,None],H*2.2+g*.06,8)
    r=np.hypot(X-512,Y-512); an=np.arctan2(Y-512,X-512); f=fbm(520,1.6,2,60); c=ramp(.55+.22*np.sin((r+f*9)/11)+.07*fbm(521,1,10),[(104,76,48),(154,118,78),(188,152,108)]); c*=(1-.5*np.exp(-((((an*3+f*.3)%(np.pi*2))-3)/.05)**2)*sm(520,60,r))[...,None]; c=np.where((r>488)[...,None],np.array([54,38,26.]),c); save('tr_logend',c,np.sin((r+f*9)/11)*.06,4)
    # bark
    n=fbm(530,1.7,3,200,ax=1.0,ay=.28); rd=1-abs(fbm(531,1.9,5,120,ax=1.,ay=.22))*1.1; f=fbm(532,.9,20); h=np.clip(rd,-1,1)*.8+n*.12; c=ramp(.42+.35*rd*.8+.10*n+.05*f,[(34,26,20),(78,60,44),(122,100,76)]); c=lerp(c,np.array([88,100,50.]),.55*sm(.7,1.9,fbm(533,1.8,3,90))); save('tr_bark',c*ao(h,14,.6)[...,None],h,5)
    # ---- ground
    n=fbm(540,2,2,60); f=fbm(541,.8,30); w=fbm(542,1.8,3,40,ax=1.5,ay=.7); c=ramp(.62+.13*n+.06*w+.02*f,[(178,192,214),(222,230,240),(250,251,253)]); save('tr_snow',c,n*.10+w*.08+f*.006,6)
    r=A('rock.jpg'); 
    k=A('city_rock.jpg'); lum=k.mean(2)/255; lo=blur(lum,40); d=np.clip(.5+(lum-lo)*1.9+.10*fbm(550,2,2,30),0,1); h=blur(lum,1.5)
    c1,c2,ii=worley(551,16,.9); fr=np.exp(-((c2-c1)/7)**2); d*=1-.45*fr; hh=h*1.6-fr*.25+.12*fbm(552,1.8,3,60)
    c=ramp(d,[(60,58,56),(118,114,108),(172,166,156)]); st=fbm(553,1.8,3,60,ax=.35,ay=1.6); c*=(1+.10*st)[...,None]; save('tr_cliff',c*ao(hh,16,.7)[...,None],hh,5)
    m=sm(.15,1.1,fbm(554,1.7,3,140)+.3*fbm(555,1,20)); gm=A('grass1.jpg')*.92; save('tr_cliffm',lerp(c*ao(hh,16,.7)[...,None],gm,m),hh*(1-m)+m*(.5+.10*fbm(555,1,20)),5)
    c=ramp(d,[(96,56,34),(166,106,66),(214,158,106)]); lay=np.sin((Y+fbm(556,2.2,2,20)*26)/N*2*np.pi*9)*.5; c*=(1+.12*lay+.07*st)[...,None]; save('tr_mesa',c*ao(hh,16,.7)[...,None],hh+lay*.12,5)
    # ---- cloth
    cloth('tr_clothr',600,[(96,22,20),(156,42,34)]); cloth('tr_clothb',610,[(26,44,92),(52,82,146)]); cloth('tr_clothc',620,[(176,158,122),(216,200,164)])
    cloth('tr_awnr',630,[(142,38,30),(188,64,48)],8,[(214,196,160),(236,222,190)]); cloth('tr_awnb',640,[(28,80,104),(52,118,140)],8,[(214,196,160),(236,222,190)])
    def rug(d):
        for a in(24,60): d.rectangle([a,a,N-a,N-a],outline=255,width=8)
        for i in range(4):
            for j in range(4):
                cx,cy=160+i*234,160+j*234; d.polygon([(cx,cy-80),(cx+80,cy),(cx,cy+80),(cx-80,cy)],outline=255,width=9); d.polygon([(cx,cy-36),(cx+36,cy),(cx,cy+36),(cx-36,cy)],fill=255)
    cloth('tr_rug',650,[(92,24,26),(138,44,40)],emb=rug)
    def sun(d):
        d.rectangle([40,20,N-40,N-20],outline=255,width=14); d.ellipse([382,382,642,642],fill=255)
        for i in range(12):
            a=i*np.pi/6; p=lambda r,t:(512+r*np.cos(t),512+r*np.sin(t)); d.polygon([p(165,a-.16),p(165,a+.16),p(300 if i%2 else 360,a)],fill=255)
    cloth('tr_bansun',660,[(120,34,22),(170,64,36)],emb=sun)
    def flake(d):
        d.rectangle([40,20,N-40,N-20],outline=255,width=14)
        for i in range(6):
            a=i*np.pi/3; e=lambda r,t:(512+r*np.cos(t),512+r*np.sin(t)); d.line([e(0,a),e(340,a)],fill=255,width=26)
            for r in(130,220): 
                for s in(-1,1): b=e(r,a); d.line([b,(b[0]+90*np.cos(a+s*.9),b[1]+90*np.sin(a+s*.9))],fill=255,width=20)
    cloth('tr_banice',670,[(24,42,88),(46,74,134)],emb=flake)
    def star(d):
        d.rectangle([40,20,N-40,N-20],outline=255,width=14); p=[]
        for i in range(16): r=[350,110,200,110][i%4]; a=i*np.pi/8-np.pi/2; p.append((512+r*np.cos(a),512+r*np.sin(a)))
        d.polygon(p,fill=255)
    cloth('tr_banstar',680,[(206,210,224),(236,238,244)],emb=star)
    def skull(d):
        d.ellipse([322,250,702,610],fill=255); d.rectangle([412,560,612,730],fill=255)
        for s in(-1,1): d.ellipse([512+s*92-58,390,512+s*92+58,506],fill=0); 
        d.polygon([(512,510),(480,580),(544,580)],fill=0)
        for x in(452,512,572): d.rectangle([x-6,630,x+6,730],fill=0)
        d.line([(220,760),(804,900)],fill=255,width=44); d.line([(804,760),(220,900)],fill=255,width=44)
    cloth('tr_banskull',690,[(30,26,26),(62,54,50)],emb=skull)
    # ---- metal
    n=fbm(700,1.4,3); f=fbm(701,.8,30); save('tr_iron',ramp(.45+.12*n+.06*f,[(30,31,34),(62,63,66),(96,94,92)])*(1-.3*sm(1,2,fbm(702,1.8,3,100)))[...,None],n*.05+f*.02,4)
    save('tr_gold',ramp(.5+.13*n+.06*f,[(120,80,26),(196,148,60),(244,206,118)]),n*.04+f*.02,4)
    # crystal: faceted
    d1,d2,i=worley(710,36,1.); t=rng(8).random(400); gx=fbm(711,2,2,20); save('tr_crystal',ramp(.25+.45*t[i%400]+.0012*d1+.09*gx+.28*np.exp(-((d2-d1)/5)**2),[(40,70,150),(82,140,220),(168,214,250),(240,250,255)]),t[i%400]*.5+d1*.004,3)
    # ---- windows and doors
    def frame(c,h,x0,y0,x1,y1,w,col):
        m=((X>x0)&(X<x1)&(Y>y0)&(Y<y1))&~((X>x0+w)&(X<x1-w)&(Y>y0+w)&(Y<y1-w)); c[m]=col[m]; h[m]=.8
    g=fbm(720,1.2,2,400,ax=1,ay=.07); wc=ramp(.5+.18*g,[(44,30,20),(84,60,40),(116,86,58)])
    def window(name,a,b):
        u=(X+Y)/2**.5;v=(X-Y)/2**.5; p=N/2**.5/6; e=np.minimum(np.minimum(u%p,p-u%p),np.minimum(v%p,p-v%p)); id_=(np.floor(u/p)*7+np.floor(v/p)*13).astype(int)%64; t=rng(9).random(64); gl=np.exp(-(((X-512)/420)**2+((Y-560)/430)**2)); c=ramp(.15+.55*gl+.22*(t[id_]-.5)+.03*fbm(721,1,8),[a,b,(255,236,190)] if a[0]>a[2] else [a,b,(225,240,250)]); led=sm(9,5,e); c=lerp(c,np.array([28,27,28.]),led); h=led*.5+t[id_]*.05
        frame(c,h,0,0,N,N,74,wc); m=(abs(X-512)<28)|(abs(Y-440)<26); c[m]=wc[m]; h[m]=.8; s=sm(0,16,np.minimum.reduce([abs(X-74),abs(X-N+74),abs(Y-74),abs(Y-N+74),abs(abs(X-512)-28),abs(abs(Y-440)-26)])); save(name,c*(.6+.4*s)[...,None],h,5)
    window('tr_window',(150,72,22),(238,160,66)); window('tr_windowc',(34,52,84),(96,140,186))
    def door(name,arch,wood_,strap):
        p=N/5; i=(X//p).astype(int); e=np.minimum(X%p,p-X%p); t=rng(11).random(6); c=ramp(.2+.45*t[i]+.18*g,wood_); s=sm(0,8,e); c*=(.45+.55*s)[...,None]; h=s*.4+g*.04; f=fbm(731,.9,20)
        for y in(180,520,860):
            m=abs(Y-y)<34+0*X; c[m]=ramp(.5+.1*f,strap)[m]; h[m]=.8
            for x in np.arange(p/2,N,p): r=np.hypot(X-x,Y-y); q=r<15; c[q]=(np.array(strap[1])*1.5*(1.2-r/15)[...,None])[q]; h[q]=1
        r=np.hypot(X-880,Y-560); q=abs(r-44)<11; c[q]=np.array(strap[1])*1.3; h[q]=1.1
        sh=np.clip(blur(h,8)-h,0,1); save(name,c*(1-.8*sh)[...,None],h,4)
    door('tr_door',0,[(52,34,22),(92,62,40),(128,92,60)],[(34,34,36),(74,74,78)]); door('tr_doorb',0,[(26,50,72),(44,80,108),(70,112,140)],[(120,84,34),(196,150,70)])
    im=Image.new('L',(N,N),0); d=ImageDraw.Draw(im)
    for i in range(-1,9):
        for j in range(-1,9): 
            cx,cy=i*128+64*(j%2),j*128; d.regular_polygon((cx,cy,60),6,fill=255); d.regular_polygon((cx,cy,30),6,rotation=30,fill=0)
    m=np.asarray(im)/255.; c=ramp(.5+.18*g,[(66,42,26),(112,76,48)]); h=m*.6; save('tr_lattice',lerp(np.array([22,16,14.]),c,m)*ao(h,8,.6)[...,None],h,4)
    # ---- books/goods
    rh=N//4; c=np.zeros((N,N,3),np.float32); h=np.zeros((N,N),np.float32); r=rng(12); pal=[(110,34,28),(38,62,86),(60,78,44),(118,86,44),(72,46,72),(92,60,38)]
    for j in range(4):
        x=0
        while x<N:
            w=int(r.integers(26,62)); hh=int(rh*r.uniform(.62,.86)); y1=(j+1)*rh-24; b=slice(y1-hh,y1); s=slice(x+2,min(x+w-2,N)); q=np.array(pal[r.integers(6)])*r.uniform(.7,1.2); l=(X[b,s]-x)/w; c[b,s]=q*(.45+.75*np.sqrt(np.clip(1-(2*l-1)**2,0,1)))[...,None]; h[b,s]=.4; c[y1-hh+18:y1-hh+26,s]=(190,150,80); x+=w
        c[(j+1)*rh-24:(j+1)*rh]=wc[(j+1)*rh-24:(j+1)*rh]; h[(j+1)*rh-24:(j+1)*rh]=.9
    save('tr_books',c,h,4)
    # ---- foliage
    def leaves(name,seed,n,size,cols,bg,alpha=False,shape='leaf',cl=None,wrap=True):
        r=rng(seed); K=2; im=Image.new('RGBA',(N,N),(*bg,0 if alpha else 255)); 
        for k in range(n):
            if cl is None: x,y=r.random(2)*N
            else: 
                x,y=cl(r)
            z=k/n; q=np.array(ramp(np.array([[np.clip(z*.75+r.uniform(-.12,.25),0,1)]]),cols)[0,0]); s=size*r.uniform(.7,1.25); a=r.random()*2*np.pi; T=int(s*2.2)
            pts=[]
            for u,w in[(-1,0),(-.55,.34),(0,.46),(.5,.30),(1,0),(.5,-.30),(0,-.46),(-.55,-.34)]: pts.append((x+s*(u*np.cos(a)-w*np.sin(a)),y+s*(u*np.sin(a)+w*np.cos(a))))
            for ox in((-N,0,N) if wrap else (0,)):
                for oy in((-N,0,N) if wrap else (0,)):
                    if x+ox<-T or x+ox>N+T or y+oy<-T or y+oy>N+T: continue
                    P=[(a_+ox,b_+oy) for a_,b_ in pts]; dr=ImageDraw.Draw(im); dr.polygon(P,fill=(*q.astype(int),255)); dr.polygon(P[:5],fill=(*np.clip(q*1.18,0,255).astype(int),255)); dr.line([P[0],P[4]],fill=(*(q*.72).astype(int),255),width=2)
        a=np.asarray(im).astype(np.float32); c=a[...,:3]; l=c.mean(2)/255
        if alpha:
            m=a[...,3]/255; f=c.copy(); 
            for _ in range(5): b=np.dstack([blur(f[...,q]*m,6) for q in range(3)])/np.maximum(blur(m,6),1e-3)[...,None]; f=np.where((m>.5)[...,None],c,b)
            save(name,f,None,alpha=m)
        else: save(name,c,l*1.2,4)
    leaves('tr_leaf',800,5200,30,[(20,38,14),(44,78,24),(82,122,40),(126,160,66)],(14,26,10))
    leaves('tr_pine',810,1,1,[(20,38,24),(36,62,36)],(16,32,22)) if 0 else None
    # pine needles, opaque
    r=rng(811); im=Image.new('RGB',(N,N),(12,24,18)); d=ImageDraw.Draw(im)
    for k in range(3200):
        x,y=r.random(2)*N; z=k/3200; a=np.pi/2+r.normal(0,.5); L=r.uniform(50,95); q=ramp(np.array([[np.clip(z*.8+r.uniform(-.1,.2),0,1)]]),[(18,36,26),(38,66,42),(76,108,66)])[0,0]
        for ox in(-N,0,N):
            for oy in(-N,0,N):
                if not(-120<x+ox<N+120 and -120<y+oy<N+120): continue
                for t in np.linspace(0,1,7):
                    px,py=x+ox+np.cos(a)*L*t,y+oy+np.sin(a)*L*t
                    for s in(-1,1): b=a+s*.75; ln=22*(1.1-t*.6); d.line([(px,py),(px+np.cos(b)*ln,py+np.sin(b)*ln)],fill=tuple((q*(1 if s>0 else .8)).astype(int)),width=3)
    c=np.asarray(im).astype(np.float32); save('tr_pine',c,c.mean(2)/255*1.4,4)
    sn=sm(-.2,.75,fbm(812,1.7,3,120)+2.2*(blur(c.mean(2)/255,2)-.22)); save('tr_pines',lerp(c,np.array([226,234,244.])*(1+.03*fbm(813,1,10))[...,None],sn),sn*.5+c.mean(2)/255,4)
    def blob(r):
        while 1:
            a=r.random()*2*np.pi; q=r.random()**.6; x=512+np.cos(a)*q*420*(1+.12*np.sin(5*a)); y=512+np.sin(a)*q*400*(1+.12*np.cos(4*a+1)); 
            return x,y
    leaves('{tr_leafc',820,620,42,[(26,48,18),(54,92,30),(98,140,50),(144,176,78)],(40,70,24),True,cl=blob,wrap=False)
    st=[]; r=rng(830)
    for k in range(9): st.append((40+k*118+r.uniform(-20,20),r.uniform(.45,1.),r.random()*6))
    def ivy(r): s=st[r.integers(len(st))]; y=r.random()**1.25*s[1]*N; return s[0]+26*np.sin(y/90+s[2])+r.normal(0,24),y
    leaves('{tr_ivy',830,900,26,[(24,46,20),(48,84,34),(84,122,52)],(36,64,26),True,cl=ivy,wrap=False)
    # palm frond: spine along x from left to right
    im=Image.new('RGBA',(N,N),(70,100,40,0)); d=ImageDraw.Draw(im); r=rng(840)
    for t in np.linspace(0.02,.99,74):
        L=430*np.sin(np.pi*(.10+.86*t))**.7; x=20+t*900
        for s in(-1,1):
            a=.95-.45*t+r.uniform(-.05,.05); ex,ey=x+np.cos(a)*L,512+s*np.sin(a)*L; q=ramp(np.array([[r.uniform(.25,.9)]]),[(58,84,34),(104,134,56),(150,168,84)])[0,0]*(1 if s<0 else .82); d.polygon([(x-7,512),(x+9,512),((x+ex)/2+9,(512+ey)/2),(ex,ey),((x+ex)/2-9,(512+ey)/2)],fill=(*q.astype(int),255))
    d.polygon([(0,498),(960,508),(960,516),(0,526)],fill=(128,122,66,255)); a=np.asarray(im).astype(np.float32); save('{tr_palm',np.where((a[...,3]>0)[...,None],a[...,:3],np.array([96,122,54.])),None,alpha=a[...,3]/255)
    # palm trunk
    u=(Y+18*np.sin(X/N*2*np.pi*4))%64/64; f=fbm(850,1.2,3,300,ax=1,ay=.2); save('tr_palmtr',ramp(.35+.3*u+.12*f,[(74,54,36),(126,98,68),(168,140,102)])*(.5+.5*sm(0,.2,u))[...,None],u*.7+f*.04,5)
    # hanging icicles / water foam sheet
    f=fbm(860,1.4,3,400,ax=1,ay=.05); g2=fbm(861,1.6,3,100,ax=1,ay=.3); save('tr_ice',ramp(.5+.16*f+.1*g2,[(120,160,196),(182,212,234),(240,248,252)]),f*.1+g2*.1,4)
if __name__=="__main__": main()
for q in('','_norm'):
    im=Image.open(OUT+'tr_logs'+q+'.jpg').rotate(90)
    if q: a=np.asarray(im).copy(); im=Image.fromarray(np.dstack([255-a[...,1],a[...,0],a[...,2]]))
    im.save(OUT+'tr_logsh'+q+'.jpg',quality=92)
import shutil; shutil.copy(SRC+'grass1.jpg',OUT+'tr_grass.jpg')
