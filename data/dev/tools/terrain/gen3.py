"""caves, texture mix, baked light, .hms blocks and packs"""
import struct,os,pickle,zipfile,math,cv2,time; from layout import *
g=np.load('g2.npz'); g1=np.load('g1.npz'); P=pickle.load(open('g2.pkl','rb')); h=g['h'].astype(np.float32).copy(); RD,TD=g['RD'],g['TD']; des,rd,ice,K,keepw,coast,PK=[g1[k] for k in('des','rd','ice','K','keepw','coast','PK')]
MOVE=P['MOVE']; t0=time.time()
rng=np.random.default_rng(77)
# frozen lakes sit flat just above the water plane
m=(ice<0)&(RD>200); h[m]=10
# ------------------------------------------------ caves (64-unit cells; floors on one level: collision is in whole cells)
cave=set(); CAVES=[]; blockd=np.minimum(np.minimum(RD,TD+0),1e6)
def carve_blob(cx,cy,k0,r,top,sq=1.):
    R=int(r+2)
    for i in range(int(cx)-R,int(cx)+R+1):
        for j in range(int(cy)-R,int(cy)+R+1):
            q=math.hypot((i+.5-cx),(j+.5-cy)*sq)/r + .10*math.sin(i*1.7+j*2.3)
            if q>1: continue
            H=max(3,round(top*math.sqrt(max(0,1-q*q*.8))))
            for k in range(H): cave.add((i,j,k0+k))
def tunnel(p,q,k0,r=1.75,top=3.6):
    n=int(math.hypot(q[0]-p[0],q[1]-p[1])*1.5)+1
    for t in np.linspace(0,1,n): carve_blob(p[0]+(q[0]-p[0])*t,p[1]+(q[1]-p[1])*t,k0,r+.25*math.sin(t*9+p[0]),top+.7*math.sin(t*7+p[1]))
def find_mouth(x,y,rad,want=None,far=1700,k=1.):
    """cell + axis direction where the ground is gentle in front and rises like a wall behind"""
    best=None; ci,cj=int((x-OR)/DX),int((y-OR)/DX); R=int(rad/DX)
    for j in range(cj-R,cj+R,1):
        for i in range(ci-R,ci+R,1):
            z=h[j,i]
            if z<40 or RD[j,i]<480 or TD[j,i]<470 or min(RD[j,i],TD[j,i])>far: continue
            for dx,dy in((1,0),(-1,0),(0,1),(0,-1)):
                if want and (dx,dy)!=want: continue
                f=[h[j+dy*s,i+dx*s]-z for s in(3,6,10,18,28)]; b=[h[j-dy*s,i-dx*s]-z for s in(2,4,6)]
                if f[1]<230*k or f[2]<420*k or f[3]<520*k or (f[4]<520*k): continue
                s=min(f[1],400)+min(f[2],700)*.5-1.2*sum(abs(v) for v in b)-.12*min(RD[j,i],TD[j,i])
                if best is None or s>best[0]: best=(s,i,j,dx,dy,float(z))
    return best
def mouth(i,j,dx,dy,zf):
    """level apron, then a rock face with the opening in it"""
    global h; px,py=-dy,dx
    for a in range(-12,9):
        for b in range(-12,13):
            I,J=i+dx*a+px*b,j+dy*a+py*b
            if a<=0:   # apron
                d=max(0,abs(b)-4,-a-6); w=1-min(1,d/6.); w=w*w*(3-2*w); h[J,I]=h[J,I]*(1-w)+zf*w
            else:
                e=max(0,abs(b)-5)/7.; w=1-min(1,e); w=w*w*(3-2*w); face=zf+(232 if a==1 else 232+(a-1)*150+30*math.sin(I*1.3+J*.7) if a<5 else 830); 
                if h[J,I]<face: h[J,I]=h[J,I]*(1-w)+face*w
    k0=int(round((zf+4096)/64)); 
    # columns of the opening: from the last level vertex into the hill
    for a in range(0,4):
        for b in range(-2,2):
            I=min(i+dx*a+px*b,i+dx*(a+1)+px*(b+1)); J=min(j+dy*a+py*b,j+dy*(a+1)+py*(b+1))
            for k in range(4): cave.add((I,J,k0+k))
    return k0
def cave_from(name,x,y,rad,plan,want=None,far=1700,k=1.):
    b=find_mouth(x,y,rad,want,far,k)
    if not b: print('no mouth for',name); return
    s,i,j,dx,dy,z=b; zf=64*round(z/64); k0=mouth(i,j,dx,dy,zf); px,py=-dy,dx
    W=lambda a,b:(i+dx*a+px*b+(0 if dx>=0 else 0)+.0,j+dy*a+py*b)
    pts={}
    for op in plan:
        if op[0]=='t': tunnel(W(*op[1]),W(*op[2]),k0,*(op[3:] or ()))
        else: carve_blob(*W(*op[1]),k0,op[2],op[3]); pts.setdefault('rooms',[]).append((W(*op[1])[0]*DX+OR,W(*op[1])[1]*DX+OR,zf,op[2]*DX))
    CAVES.append(dict(name=name,mouth=(i*DX+OR,j*DX+OR,zf),dir=(dx,dy),rooms=pts['rooms'])); print(name,'mouth',CAVES[-1]['mouth'],(dx,dy),'score',round(s))
PL_A=[('t',(1,0),(8,1)),('t',(8,1),(13,-4)),('r',(16,-6),4.6,6),('t',(16,-6),(22,1)),('t',(8,1),(12,8)),('r',(14,10),3.4,4.5),('t',(14,10),(22,1)),('r',(27,2),6.5,9),('t',(27,2),(30,-9)),('r',(31,-12),3.6,5)]
PL_B=[('t',(1,0),(6,-1)),('r',(9,-1),4.2,5.5),('t',(9,-1),(15,4)),('t',(15,4),(21,3)),('r',(24,3),5.5,8),('t',(9,-1),(13,-9)),('r',(14,-12),3.5,4.5)]
PL_C=[('t',(1,0),(7,2)),('t',(7,2),(12,-1)),('r',(16,-2),5.4,7.5),('t',(16,-2),(17,8)),('r',(17,11),3.6,4.6)]
cave_from('Rime Hollow',18000,20500,5000,PL_A,far=2600,k=.8); cave_from("Titan's Throat",9500,-14600,3300,PL_A); cave_from('Sunken Vault',-20500,-20300,3600,PL_B); cave_from('Crown Hollow',-7000,22600,3400,PL_A)
cave_from('Anvil Cistern',-24200,-600,3000,PL_B); cave_from('Heartwood Den',8600,-2000,2800,PL_C); cave_from('Westrim Grotto',-8300,13600,2200,PL_C)
# Smugglers' Cut: right through the southern caldera wall
def through(name,a,b):
    A=find_mouth(a[0],a[1],1500,(0,1),1e9,.5); B=find_mouth(b[0],b[1],1500,(0,-1),1e9,.6)
    if not A or not B: print('no through',name,A,B); return
    zf=64*round(min(A[5],B[5])/64); k0=mouth(A[1],A[2],0,1,zf); mouth(B[1],B[2],0,-1,zf); p,q=(A[1],A[2]+2),(B[1],B[2]-2); mid=((p[0]+q[0])/2+7,(p[1]+q[1])/2)
    tunnel(p,(p[0]+3,p[1]+9),k0); tunnel((p[0]+3,p[1]+9),mid,k0); carve_blob(*mid,k0,5.5,8); tunnel(mid,(q[0]-3,q[1]-9),k0); tunnel((q[0]-3,q[1]-9),q,k0)
    CAVES.append(dict(name=name,mouth=(A[1]*DX+OR,A[2]*DX+OR,zf),dir=(0,1),mouth2=(B[1]*DX+OR,B[2]*DX+OR,zf),rooms=[(mid[0]*DX+OR,mid[1]*DX+OR,zf,350)])); print(name,CAVES[-1])
through("Smugglers' Cut",(-6500,4900),(-6300,8000))
# a path from the nearest road or trail to every cave
import pathtools as pt
pt.h=h; SPUR={}; base=g['base'].copy()
for c in CAVES:
    for k,s_ in(('mouth',1),('mouth2',-1)):
        if k not in c: continue
        x,y,z=c[k]; dx,dy=c['dir'][0]*s_,c['dir'][1]*s_; e=(x-dx*400,y-dy*400); base[(np.hypot(XX-x-dx*230,YY-y-dy*230)<430)&((XX-x)*dx+(YY-y)*dy>-200)]=1e9
        allp=np.concatenate([q[::2] for q in P['PATHS'].values()]); d=np.hypot(allp[:,0]-e[0],allp[:,1]-e[1])+.8*np.abs(allp[:,2]-z); j=np.argsort(d)[:900:60]; best=None
        for q in j[:6]:
            R=pt.route(tuple(allp[q][:2]),e,.27,1.,base,gf(pt.h,1.2),True)
            if R is not None:
                l=np.hypot(*np.diff(R,axis=0).T).sum()
                if best is None or l<best[0]: best=(l,R,allp[q])
        if best is None: print('no path to',c['name'],k); continue
        R=pt.fair(best[1],2); Q3,D3=pt.carve(R,95,.36,zs=float(best[2][2]),ze=z); TD=np.minimum(TD,D3); SPUR[c['name']+('' if s_>0 else ' ')]=Q3; print('path to',c['name'],k,round(best[0]))
        # the apron stays level and the face stays shut
        i,jj=int(round((x-OR)/DX)),int(round((y-OR)/DX)); px,py=-dy,dx
        for a in range(-5,1):
            for b in range(-3,4): pt.h[jj+dy*a+py*b,i+dx*a+px*b]=z
h=pt.h; P['SPUR']=SPUR; pickle.dump(P,open('g3.pkl','wb')); np.savez('g3.npz',RD=RD,TD=TD,B=g['B'])
# last rough spots on roads and trails: ease them until a player can walk
mz_=np.zeros((N,N),bool)
for c in CAVES:
    for k in('mouth','mouth2'):
        if k in c: mz_|=np.hypot(XX-c[k][0],YY-c[k][1])<520
for x,y,r in((0,0,0),): pass
for it in range(14):
    qx=np.abs(np.diff(h,axis=1,append=h[:,-1:]))/DX; qy=np.abs(np.diff(h,axis=0,append=h[-1:]))/DX; sg_=np.maximum(np.maximum(qx,np.roll(qx,1,1)),np.maximum(qy,np.roll(qy,1,0)))
    m=(np.minimum(RD,TD)<75)&(sg_>.62)&~mz_&(g['B']<.5)&(h>10)&((np.hypot(XX-23080,YY-18650)<600)|(np.hypot(XX+25850,YY+190)<500))
    if it==0: print('rough path cells',int(m.sum()))
    w_=np.clip(gf(m.astype(np.float32),1.)*2.5,0,1)*(np.minimum(RD,TD)<190); h=h*(1-w_)+gf(h,1.1)*w_
print('left',int(m.sum()))
# rock above and inside the caves
CVM=np.zeros((N,N),np.float32)
for i,j,k in cave: CVM[j,i]=1
CVM=np.clip(gf(CVM,1.2)*2.2,0,1)
h_=h.copy()
# ground cover check: nothing may break the surface except the mouths
bad=0
for c in list(cave):
    i,j,k=c; z=(k+1)*64-4096; near=any(math.hypot(i-(q[M][0]-OR)/DX,j-(q[M][1]-OR)/DX)<7 for q in CAVES for M in('mouth','mouth2') if M in q)
    if not near and h[j:j+2,i:i+2].min()<z+70: cave.discard(c); bad+=1
print('cells',len(cave),'dropped near surface',bad)
# ------------------------------------------------ texture weights, 64 samples a section
SX=range(-31,27); SY=range(-27,31); n=len(SX); G=n*64
xs=np.array([s*1024+k*1024/63 for s in SX for k in range(64)],np.float32); ys=np.array([s*1024+k*1024/63 for s in SY for k in range(64)],np.float32)
mx,my=np.meshgrid((xs-OR)/DX,(ys-OR)/DX); 
S=lambda A,i=cv2.INTER_LINEAR:cv2.remap(np.ascontiguousarray(A.astype(np.float32)),mx,my,i,borderMode=cv2.BORDER_REPLICATE)
base=rng.standard_normal((512,512)).astype(np.float32)
def fine(scale,seed,ridge=False):
    B=np.roll(base,(seed*37,seed*91),(0,1)); B=gf(B,1.,mode='wrap'); B/=B.std(); W=np.meshgrid(xs/scale,ys/scale); u=(W[0]+seed*13.7)%511; v=(W[1]+seed*5.3)%511
    return cv2.remap(B,u.astype(np.float32),v.astype(np.float32),cv2.INTER_LINEAR,borderMode=cv2.BORDER_WRAP)
gy,gx=np.gradient(h,DX); slope=np.hypot(gx,gy); H=S(h); sl=S(slope); n1=fine(150,1); n2=fine(48,2); n3=fine(420,3); N_=n1*.55+n2*.35
D=S(des); Rd=S(np.minimum(RD,4000)); Td=S(np.minimum(TD,4000)); Wd=S(np.minimum(edt(h>=4)*DX,2000)-0); wat=S(np.clip(rd,-500,4000)); Ic=S(np.clip(ice,-500,4000)); cst=S(np.clip(coast,-500,4000))
snowR=smooth(-1300,900,np.minimum(XX-8900+noise(3000,201)*1500,(YY-10100)+noise(2600,202)*1300)); snowR=np.maximum(snowR,smooth(-700,700,np.minimum(XX-3300+noise(2600,203)*900,YY-22000+noise(2400,204)*800))); np.save('snowR.npy',snowR); SR=S(snowR)
sm=lambda a,b,v:smooth(a,b,v)
snowline=3000-1500*S(gf(snowR,18)); alt=sm(-250,350,H-snowline+N_*170-sl*120)*(1-D*.999); snow=np.clip(np.maximum(alt,sm(.35,.65,SR+N_*.10)),0,1)
rock=sm(.62,.95,sl+N_*.10); high=sm(900,1700,H+N_*160)
road=1-sm(85,150,Rd+N_*26); trail=1-sm(58,112,Td+N_*20); path=np.maximum(road,trail)
W={}
def lay(name,a):
    for k in W: W[k]*=(1-a)
    W[name]=W.get(name,0)+a
W['grass']=np.ones((G,G),np.float32)
g2=sm(.15,.95,S(noise(2100,211,4))*1.5+N_*.35+.25*S(PK)*3); lay('grass2',g2*.85)
lay('dirt',.75*sm(.75,1.5,n3+n1*.5)*(1-SR))
lay('forest-mud0',.7*sm(.5,1.1,(1-Wd/420)+N_*.3)*S(((XX>15000)&(YY<-6500)).astype(np.float32)))
lay('sand',sm(.25,.75,(1-(H-4)/34)+N_*.22)*(1-SR)*sm(700,300,Wd))
lay('tr_alpine',np.maximum(rock,high*sm(.42,.75,sl+N_*.1))*high); lay('cliff',rock*(1-high)) 
lay('tr_scree',high*sm(.2,.5,sl+N_*.15)*(1-rock)*.8)
# desert
dw={}
sandy=np.ones((G,G),np.float32); crk=sm(.6,1.2,-S(noise(2600,221,3))*1.9+N_*.35)*sm(.16,.06,sl); drk=sm(.30,.55,sl+N_*.10); cl2=sm(.62,.95,sl+N_*.10); oas=np.zeros((N,N),np.float32)
for q,x,y,a,b in LAKES:
    if 'Oasis' in q: oas=np.maximum(oas,1-smooth(120,760,(np.hypot((XX-x)/a,(YY-y)/b)-1)*min(a,b)+noise(700,231)*170))
np.save('oas.npy',oas); O=S(oas)
dl=[('desert_sand',sandy),('cracked',crk*.85),('desert_rock',drk),('cliff2',cl2),('grass2',sm(.25,.6,O+N_*.15)*(1-cl2)),('grass',sm(.55,.9,O+N_*.15)*(1-cl2)),('sand',.9*sm(.3,.8,(1-(H-4)/30)+N_*.2)*sm(500,200,Wd))]
for k,a in dl:
    for q in dw: dw[q]*=(1-a)
    dw[k]=dw.get(k,0)+a
dm=sm(.35,.65,D+N_*.10)
for k in W: W[k]*=(1-dm)
for k,v in dw.items(): W[k]=W.get(k,0)+v*dm
cvm=S(CVM)*(1-.9*trail)*(H>4); q_=cvm*(1-dm); lay('cliff',q_*(1-high)); lay('tr_alpine',q_*high); lay('cliff2',cvm*dm)
# paths under the snow layers
lay('desert_rock',path*dm*.9); lay('tr_scree',trail*(1-dm)*high*.9); lay('dirt',path*(1-dm)*(1-trail*high)*.95)
# snow
mel=sm(.02,.45,snow)*(1-sm(.5,.9,snow)); lay('snow',np.clip(mel*(1-high)*1.2,0,1)*(1-rock)*.9)
deep=sm(.55,.85,snow)
lay('tr_snowdrift',deep); steep=np.maximum(sm(.62,1.0,sl+N_*.12),cvm*.0)*deep; lay('tr_alpsnow',steep); lay('tr_alpine',sm(1.15,1.6,sl+N_*.15)*deep*.9); lay('tr_alpine',cvm*deep*.9); lay('tr_snowpath',path*deep*.95)
lay('tr_icelake',1-sm(-60,20,Ic+N_*22))
under=sm(3,-25,H); lay('sand',under*(1-D*0)*.85)
for k in list(W):
    if W[k].max()<.02: del W[k]
print({k:round(float(v.mean()),4) for k,v in W.items()},time.time()-t0)
# keep the old paint inside the settlements
import sys; sys.path.insert(0,'/tmp/bk/data/dev/tools/grass'); import grass_bake as gb
OS,_=gb.load_sections(gb.DataFS('/tmp/bk/data'),'world',1024)
KW=np.zeros((N,N),np.float32)
for nme,x,y,r in KEEP:
    if nme in('town1','mill','dunewatch','camp'): KW=np.maximum(KW,1-smooth(r*.72,r*.95,np.hypot(XX-x,YY-y)))
KW=S(KW)*(1-road)
# light: broad ambient occlusion, a touch of relief, shade under cliffs
ao=0
for s_,a in((2,.10),(6,.14),(16,.16)): ao=ao+a*np.tanh((h-gf(h,s_))/(s_*42))
Lg=np.clip(.80+ao*1.15,.52,.96); Lm=np.clip(S(Lg,cv2.INTER_CUBIC)*(1-.17*snow)+n2*.012,.42,1)
names=list(W); A=np.stack([W[k] for k in names]); del W
blocks={}; big=0
OLD16=192  # dungeon hole mask row pattern, see below
def tochunk(a): return a
for jy,sy in enumerate(SY):
    for jx,sx in enumerate(SX):
        b=(slice(None),slice(jy*64,jy*64+64),slice(jx*64,jx*64+64)); w=A[b]; nm=names; l=Lm[b[1:]]
        kw=KW[b[1:]]
        if kw.max()>.02 and (sx,sy) in OS:
            o=OS[(sx,sy)]; d={k:w[i]*(1-kw) for i,k in enumerate(names)}
            for i,t in enumerate(o.texname):
                if t: d[t]=d.get(t,0)+np.clip(o.weights[i],0,1)*kw
            nm=list(d); w=np.stack([d[k] for k in nm]); l=l*(1-kw)+o.light*kw
        sc=w.mean((1,2))+.35*w.max((1,2))*(w.max((1,2))>.35); top=np.argsort(-sc)[:4]; top=[t for t in top if w[t].max()>.03] 
        W4=w[top]; W4=W4/np.maximum(W4.sum(0),1e-3)
        while len(top)<4: top.append(None); W4=np.concatenate([W4,np.zeros((1,64,64))])
        # the last slot takes the rest: it has to be a real texture
        q=np.rint(W4*255).astype(int); order=[1,2,3,0]; tex=[nm[top[t]] if top[t] is not None else '' for t in order]; q=q[order]; q[2]=np.minimum(q[2],255-q[0]-q[1]).clip(0)
        mix=np.stack([q[2],q[1],q[0],np.rint(l*255).astype(int)],-1).clip(0,255).astype(np.uint8)
        i0,j0=(sx+32)*16,(sy+32)*16; ht=h[j0:j0+17,i0:i0+17]
        cc=[(i-i0,j-j0,k) for i,j,k in ()]
        blocks.setdefault((sx//16,sy//16),{})[(sx%16)+(sy%16)*16]=(tex,mix,ht,(sx,sy))
bycell={}
for i,j,k in cave: bycell.setdefault((i//16-32,j//16-32),[]).append((i%16,j%16,k))
hole={(-3,7):sum(((1<<(x>>1))<<((y>>1)<<2)) for y,r in enumerate([0,0,0,0,0,0,192,192]) for x in range(8) if r>>x&1 and not(x&1 and 0))}
hole[(-3,7)]=0
for y,r in enumerate([0,0,0,0,0,0,192,192]):
    for x in range(8):
        if r>>x&1: hole[(-3,7)]|=(1<<(x>>1))<<((y>>1)<<2)
def v1(s): 
    tex,mix,ht,k=s; o=struct.pack('<I',1)+b''.join(t.encode().ljust(32,b'\0') for t in tex)+mix.tobytes()+ht.astype('<f4').tobytes()+struct.pack('<HHfffiiiii',hole.get(k,0),0,4.,float(ht.min()),float(ht.max()),0,0,0,0,0); assert len(o)==17708,len(o); return o
def v3(s):
    tex,mix,ht,k=s; cv=bycell.get(k); fl=4|8|(16 if cv else 0); o=bytearray(struct.pack('<I',fl)+ht.astype('<f4').tobytes()); H16=hole.get(k,0); 
    for y in range(8): o.append(sum(1<<x for x in range(8) if H16&((1<<(x>>1))<<((y>>1)<<2))))
    if ht.min()<4 or True: o+=struct.pack('<iiif',1,0,8,4.) if False else struct.pack('<iii f'.replace(' ',''),1,0,WATER,4.)
    if cv:
        c=bytearray(4096)
        for x,y,z in cv: q=(z*16+y)*16+x; c[q>>3]|=1<<(q&7)
        o+=c
    for t in tex: o+=t.encode()+b'\0'
    for j in range(4):
        if j<3 and not tex[2-j]: continue
        f=mix[...,j].ravel().astype(int); o+=np.diff(np.r_[0,f]).astype(np.int64).astype(np.uint8).tobytes()
    while len(o)&3: o.append(0)
    return bytes(o+struct.pack('<i',0)+b'\0'*0)
WATER=1
import re
src=open('/home/claude/src44/upstream/engine/common/bspfile.h').read(); m=re.search(r'#define FTECONTENTS_WATER\s+(\S+)',src); WATER=int(m.group(1).rstrip('uU'),0) if m else 32; print('water contents',WATER)
os.makedirs('out',exist_ok=True); files={}
for (bx,by),ss in sorted(blocks.items()):
    hascave=any(s[3] in bycell for s in ss.values()); ver=3 if hascave else 1; off=[0]*256; body=b''; 
    for k in sorted(ss): off[k]=8+1024+len(body); body+=(v3 if hascave else v1)(ss[k])
    fn='maps/world/block_%02x_%02x.hms'%(bx&255,by&255); files[fn]=b'HMMS'+struct.pack('<I',ver|0x80000000)+struct.pack('<256I',*off)+body; print(fn,ver,len(files[fn]))
pickle.dump(files,open('out/files.pkl','wb')); np.save('H.npy',h); np.save('snow.npy',cv2.resize(snow.astype(np.float32),(1024,1024))); pickle.dump(dict(CAVES=CAVES,cave=cave),open('caves.pkl','wb')); 
np.savez_compressed('mix.npz',names=names,A=(A[:,::4,::4]*255).astype(np.uint8),L=Lm[::4,::4])
print('done',time.time()-t0)
