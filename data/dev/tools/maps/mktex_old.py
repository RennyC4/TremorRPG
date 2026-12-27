"""The last old textures (2026-12-26): the blown-up 128 px originals that the maps still use, redrawn in the tr_* style.
  python mktex_old.py <textures folder>
Same file names and same layout as the old ones, so no map has to be compiled again: maps pick up textures/<name>.jpg.
textures/town1/ comes first for Elderfen, so dlv_wood6d is written there too (jpg + the png side maps that were already there)."""
import sys,os,re
HERE=os.path.dirname(os.path.abspath(__file__)); OUT_=(sys.argv[1] if len(sys.argv)>1 else '.')+'/'
src=open(os.path.join(HERE,'mktex.py'),encoding='utf-8').read(); src=src[:src.index('def main():')]
argv=sys.argv; sys.argv=['x',OUT_,OUT_]; exec(compile(src,'mktex.py','exec')); sys.argv=argv
OUT=OUT_
from PIL import Image
# colour strength, brightness: calmer than the raw ramps, and about halfway to how bright the old ones were (the mine has to stay dark)
MUTE.update({'cix004': (1.0, np.float64(1.08)), 'dlv_ground1a': (1.0, np.float64(1.06)), 'dlv_metalgen2': (1.0, np.float64(1.15)), 'dlv_stonebrk6a': (1.0, np.float64(0.84)), 'dlv_wood1a': (0.86, np.float64(0.87)), 'dlv_wood1b': (0.86, np.float64(0.9)), 'dlv_wood1c': (0.86, np.float64(0.86)), 'dlv_wood2a': (0.86, np.float64(0.87)), 'dlv_wood2b': (0.86, np.float64(0.8)), 'dlv_wood3a': (0.86, np.float64(0.81)), 'dlv_wood5a': (0.86, np.float64(0.89)), 'dlv_wood6d': (0.86, np.float64(0.87)), 'dlv_wood8c': (0.86, np.float64(0.91)), 'dlv_woodgen1': (0.86, np.float64(0.85)), 'dlv_woodstp1b': (0.86, np.float64(0.85)), 'dlv_woodstp2a': (0.86, np.float64(0.81)), 'dlv_woodstp2b': (0.86, np.float64(0.85)), 'roof1': (0.86, np.float64(0.52))})
BROWN=[(58,38,24),(96,66,42),(130,96,62),(160,124,84)]; WARM=[(64,40,22),(108,72,42),(146,104,64),(174,134,90)]; GREY=[(44,36,31),(74,62,54),(104,90,78),(132,116,100)]; DARK=[(34,24,18),(60,42,30),(86,64,46),(112,86,62)]
def grain(seed,k=.05):
    """long fibres along x, bent round a few knots -> (0-centred tone, height)"""
    w=fbm(seed+40,2.1,2,24,ax=.35,ay=1.); y=Y+w*9; kn=np.zeros((N,N),np.float32); r=rng(seed+41)
    for _ in range(5):
        kx,ky=r.random(2)*N; s=r.uniform(9,17); dx=(X-kx+N/2)%N-N/2; dy=(Y-ky+N/2)%N-N/2; q=np.exp(-((dx/(s*4.2))**2+(dy/(s*1.5))**2)); y=y+np.sign(dy)*q*s*1.5; kn=np.maximum(kn,np.exp(-((dx/(s*1.05))**2+(dy/(s*.72))**2)**1.6))
    a=fbm(seed,1.15,3,420,ax=k,ay=1.); b=fbm(seed+1,1.6,3,150,ax=k*1.6,ay=1.); from_=np.clip(y,0,N-1) if 0 else y%N
    yi=from_; a=nd.map_coordinates(a,[yi,X],order=1,mode='grid-wrap'); b=nd.map_coordinates(b,[yi,X],order=1,mode='grid-wrap')
    ring=np.sin(y/N*2*np.pi*34+b*1.5)*.5; return .13*a+.09*b+.05*ring-.55*kn,a*.05+b*.05+ring*.02-kn*.12
def solidwood(name,seed,cols,tone=.5,ns=5):      # beams and posts: no joints, as the old ones, because the faces start anywhere
    g,h=grain(seed); v=tone+g+.05*fbm(seed+2,2.2,1,9); c=ramp(v,cols); ck=np.exp(-(fbm(seed+3,1.7,3,120,ax=.03,ay=1.)*13)**2)*sm(.5,1.4,fbm(seed+4,1.8,2,14,ax=.25,ay=1.)); h=h-ck*.22; c*=(1-.55*ck)[...,None]
    save(name,c*ao(h,6,1.)[...,None],h,ns)
def floor(name,seed,rows,cols,joints,wear=.10,nails=True):        # running boards, x is along them
    r=rng(seed); rh=N/rows; j=(Y//rh).astype(int)%rows; ly=Y%rh; c=np.zeros((N,N,3),np.float32); h=np.zeros((N,N),np.float32); G=[grain(seed+k*50) for k in range(3)]; edge=np.minimum(ly,rh-ly); nail=np.zeros((N,N),np.float32); ident=np.zeros((N,N),int); ends=np.full((N,N),1e3,np.float32); k=0
    for a in range(rows):
        cut=np.sort((np.arange(joints)*N/joints+r.uniform(0,N/joints)+r.uniform(-.16,.16,joints)*N/joints)%N); m=j==a; x=X[m]; i=np.searchsorted(cut,x)%joints; ident[m]=k+i; d=np.min([np.minimum((x-q)%N,(q-x)%N) for q in cut],0); ends[m]=d
        if nails:
            for q in cut:
                for s in(-17,17):
                    for t in(.24,.76): dx=(X-(q+s)+N/2)%N-N/2; dy=Y-(a+t)*rh; nail=np.maximum(nail,sm(6.2,4.6,np.hypot(dx,dy)))
        k+=joints
    t=r.random(k); s=r.integers(0,3,k); sh=r.integers(0,N,k); T=t[ident]; g=np.zeros((N,N),np.float32); gh=np.zeros((N,N),np.float32)
    for q in range(3): m=s[ident]==q; yy=((Y+sh[ident])%N).astype(int); xx=((X+sh[ident]*7)%N).astype(int); g[m]=G[q][0][yy[m],xx[m]]; gh[m]=G[q][1][yy[m],xx[m]]
    e=np.minimum(sm(0,6,edge),sm(0,5,ends)); v=.30+.38*T+g+wear*fbm(seed+9,2.2,1,10); c=ramp(v,cols); h=e*.45+gh+.05*T; c*=(.38+.62*e)[...,None]*ao(h,8,.8)[...,None]; c=lerp(c,np.array((52,48,46.)),nail*.85); h=h*(1-nail)+nail*(h-.10); save(name,c,h,4.5)
    return c,h
def timbered(name,seed,inner,post_l,post_r,cross=False,cols=WARM):
    """inner = (colour, height); upright posts left and right, optional crossed braces"""
    c,h=inner; c=c.copy(); h=h.copy(); g,gh=grain(seed); gv,gvh=np.rot90(g).copy(),np.rot90(gh).copy(); parts=[]
    if cross:
        for s in(-1,1):
            u=(X-512)*s+(Y-512)*(1.); d=abs((X-512)-s*(Y-512)*((N-post_l-post_r)/N))/np.hypot(1,(N-post_l-post_r)/N); a=np.arctan2(N,(N-post_l-post_r)*s); lu=((X-512)*np.cos(a)+(Y-512)*np.sin(a))%N; lv=(-(X-512)*np.sin(a)+(Y-512)*np.cos(a))%N; q=nd.map_coordinates(g,[lv,lu],order=1,mode='grid-wrap'); parts.append((38-d,q))
    parts+=[(post_l-X,gv),(X-(N-post_r),np.roll(gv,300,1))]
    for d,q in parts:
        m=sm(-1,1,d); sd=sm(16,0,-d)*(1-m); c*=(1-.62*sd)[...,None]; b=sm(0,9,d); w=ramp(.46+q,cols)*(.55+.45*b)[...,None]; c=lerp(c,w,m); h=h*(1-m)+m*(.62+.30*b+q*.12)
    save(name,c*ao(h,9,.6)[...,None],h,5)
def bricks_even(seed,rows,per,cols,mortar):
    r=rng(seed); rh=N/rows; wx=X+fbm(seed+1,2,3,30)*2; wy=Y+fbm(seed+2,2,3,30)*2; j=np.floor(wy/rh).astype(int)%rows; w=N/per; x=wx+(j%2)*w/2; i=np.floor(x/w).astype(int)%per; lx=x%w; ly=wy%rh; dx=np.minimum(lx,w-lx)-5; dy=np.minimum(ly,rh-ly)-5; q=np.hypot(np.maximum(20-dx,0),np.maximum(20-dy,0)); d=np.minimum(np.minimum(dx,dy),20-q); t=r.random((rows,per))[j,i]; n=fbm(seed+3,1.5,3); f=fbm(seed+4,.9,20); e=sm(0,16,d); pit=sm(1.6,2.4,fbm(seed+7,1.2,20,200)); c=ramp(.5+(t-.5)*.62+.10*n+.05*f,cols); h=e*(.55+.12*t)+n*.05*e+f*.02-pit*.10*e; c=lerp(np.array(mortar,np.float32)*(1+.12*f)[...,None],c,sm(-1,3,d)); c*=(.70+.30*e)[...,None]*ao(h,12,.9)[...,None]*(1-.3*pit)[...,None]*(1-.28*sm(.4,2.2,fbm(seed+8,2.2,2,40)))[...,None]; return c,h
def main2():
    # floors
    floor('dlv_wood1c',1000,6,WARM,3); floor('dlv_wood1b',1010,6,BROWN,3); floor('dlv_wood2b',1020,8,GREY,2)
    # beams, posts, steps
    solidwood('dlv_wood1a',1100,WARM,.42); solidwood('dlv_wood3a',1110,WARM,.52); solidwood('dlv_woodgen1',1120,BROWN,.46); solidwood('dlv_wood2a',1130,GREY,.42); solidwood('dlv_woodstp1b',1140,WARM,.46); solidwood('dlv_woodstp2a',1150,BROWN,.36); solidwood('dlv_woodstp2b',1160,GREY,.46)
    # planks between two posts: five boards across
    g,h=grain(1200); s=np.minimum(Y%(N/5),N/5-Y%(N/5)); e=sm(0,7,s); t=rng(1201).random(5)[(Y//(N/5)).astype(int)%5]; timbered('dlv_wood5a',1210,(ramp(.28+.34*t+np.roll(g,170,0),BROWN)*(.4+.6*e)[...,None],e*.4+h),112,112)
    # upright planks under two riveted bands
    g,h=grain(1300); g,h=np.rot90(g).copy(),np.rot90(h).copy(); p=N/8; s=np.minimum(X%p,p-X%p); e=sm(0,6,s); t=rng(1301).random(8)[(X//p).astype(int)%8]; c=ramp(.26+.36*t+g,GREY)*(.4+.6*e)[...,None]; h=e*.4+h; f=fbm(1302,1.4,3); f2=fbm(1303,.8,30)
    for y in(275,740):
        d=36-abs(Y-y); m=sm(-1,1,d); c*=(1-.6*sm(14,0,-d)*(1-m))[...,None]; b=sm(0,6,d); iron=ramp(.42+.10*f+.06*f2,[(38,34,30),(72,64,54),(112,98,78)])*(.6+.4*b)[...,None]; c=lerp(c,iron,m); h=h*(1-m)+m*(.7+.2*b+.02*f2)
        for x in np.arange(64,N,128): r=np.hypot(X-x,Y-y); q=sm(15,13,r); dome=np.sqrt(np.clip(1-(r/15)**2,0,1)); c=lerp(c,np.array((118,108,94.))*(.55+.6*dome*np.clip(.75-(Y-y)/30-(X-x)/60,.3,1.3))[...,None],q); h=h*(1-q)+q*(.9+.5*dome); c*=(1-.45*sm(23,14,r)*(1-q))[...,None]
    save('dlv_wood8c',c*ao(h,8,.7)[...,None],h,4)
    # stone
    ST=[(74,74,76),(104,104,103),(134,131,125)]; c,h=bricks_even(1400,9,4,ST,(46,45,44)) if 0 else bricks_even(1400,8,4,ST,(46,45,44)); save('dlv_stonebrk6a',c,h,6)
    timbered('dlv_wood6d',1410,bricks_even(1420,8,4,[(80,82,85),(112,113,112),(142,140,134)],(52,51,50)),92,92,True)
    # roof: the tile covers 64 units, half of tr_shingle's, so half the rows
    shingles('roof1',1500,4,5,[(58,42,30),(94,70,50),(132,104,76)],False,gap=9)
    # iron with rust in the low spots
    n=fbm(1600,1.4,3); f=fbm(1601,.8,30); b=fbm(1602,2.,2,40); ru=sm(.25,1.5,b+.45*n+.12*f); ham=blur(np.maximum(worley(1603,400,1.)[0],0),2); h=n*.05+f*.02-ham*.004-ru*.05+ru*f*.05; c=lerp(ramp(.45+.13*n+.06*f-.004*(ham-20),[(40,42,46),(72,74,78),(108,107,104)]),ramp(.45+.16*f+.12*n,[(58,32,20),(104,60,34),(146,94,54)]),ru*.8); save('dlv_metalgen2',c*ao(h,8,.7)[...,None],h,5)
    # cave floor: packed earth, grit and stones
    n=fbm(1700,1.9,2,120); f=fbm(1701,.8,30); d1,d2,i=worley(1702,900,1.); t=rng(1703).random(1200); T=t[i%1200]; rad=4+T**3*17; st=np.clip(1-d1/rad,0,1); m=sm(.02,.25,st)*(T>.42); c=ramp(.45+.15*n+.06*f,[(46,32,22),(78,56,38),(106,80,56)]); sc=ramp(.3+.5*((T*13)%1)+.07*f,[(62,52,44),(98,86,74),(132,118,102)]); h=n*.10+f*.02+m*np.sqrt(st)*.35; c=lerp(c*ao(h,6,1.2)[...,None],sc*(.6+.4*np.sqrt(st))[...,None],m); save('dlv_ground1a',c*ao(h,12,.6)[...,None],h,5)
    # a flat grey block in the mines never had a texture at all
    c,h=bricks_even(1800,6,3,[(50,48,46),(70,67,63),(90,86,80)],(30,28,27)); save('cix004',c,h,6)
    # Elderfen's own copy, with the side maps that were already there
    os.makedirs(OUT+'town1',exist_ok=True); a=Image.open(OUT+'dlv_wood6d.jpg'); nm=Image.open(OUT+'dlv_wood6d_norm.jpg'); a.save(OUT+'town1/dlv_wood6d.jpg',quality=93); nm.save(OUT+'town1/dlv_wood6d_norm.png')
    l=np.asarray(a.convert('L'),np.float32)/255; sp=np.clip((l-blur(l,6))*1.6+l*.22,0,.34); gl=np.clip(.10+sp*.5,0,1)
    for k,v in(('spec',sp),('gloss',gl)): Image.fromarray((v*255).astype(np.uint8)).convert('RGB').save(OUT+f'town1/dlv_wood6d_{k}.png')
if __name__=='__main__': main2()
