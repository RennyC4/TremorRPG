from mdl import *; import sys
O='/home/claude/deliver/data/models/'; R=np.random.default_rng(5)
def ctex(h,w,base,var,seed,s=6,ax=(1,1),fine=6):
    n=nz(h,w,s,seed,ax)*var+nz(h,w,1.2,seed+1)*fine; return np.clip(np.array(base,float)[None,None]+n[...,None],0,255)
# ---------------- palm: atlas left = bark (256), right = frond (alpha)
def palmtex():
    A=np.zeros((512,512,4)); b=ctex(512,160,(126,100,70),9,1,3,(1,6)); y=np.arange(512); ring=(np.abs((y%32)-16)<3)|((y%32)<2); b=b*np.where(ring,.62,1)[:,None,None]*(.8+.2*np.sin(np.linspace(0,math.pi,160)))[None,:,None]; A[:,:160,:3]=b; A[:,:160,3]=255
    im=Image.fromarray(A.astype(np.uint8),'RGBA'); S=3; F=Image.new('RGBA',(352*S,512*S)); d=ImageDraw.Draw(F); cx=176*S
    for k in range(64):
        t=k/63; y0=(18+t*470)*S; L=(1-(2*t-.85)**2*.62 if t<.93 else .5)*155*S; 
        for sd in(-1,1):
            g=R.uniform(.8,1.15); c=(int(70*g),int(112*g),int(38*g),255) if R.random()>.12 else (150,132,62,255); e=(cx+sd*L*R.uniform(.9,1.04),y0-(70-95*t*.4)*S*.8); mx,my=cx+sd*L*.5,y0-(38)*S*.8*.85; w=6.2*S
            d.polygon([(cx,y0-w*.45),(mx,my-w*.6),e,(mx,my+w*.6),(cx,y0+w*.45)],fill=c); d.line([(cx,y0),(mx,my),e],fill=(int(100*g),int(140*g),int(58*g),255),width=S)
    d.line([(cx,6*S),(cx,508*S)],fill=(142,138,70,255),width=6*S); F=F.resize((352,512),Image.LANCZOS); im.paste(F,(160,0)); return bleed(im)
PT=palmtex()
def palm(fn,seed,H,lean,nf):
    r=np.random.default_rng(seed); g=G(); a=r.uniform(0,6.28); t=np.linspace(0,1,12); off=lean*(t**1.8); path=np.c_[off*math.cos(a),off*math.sin(a),-18+t*(H+18)]; rad=np.interp(t,[0,.08,.3,1],[15,11,8.4,6.2]); g.tube(path,rad,9,(0,0,160/512,1),vrep=.98)
    top=path[-1]
    for k in range(nf):
        q=6.283*k/nf+r.uniform(-.2,.2); el=r.uniform(.15,.95) if k%3 else r.uniform(-.35,.2); L=r.uniform(105,135); W=30; n=6; d=np.array([math.cos(q),math.sin(q),0]); sd=np.array([-math.sin(q),math.cos(q),0]); P=[];U=[];x=top+np.array([0,0,2.]); ang=el
        for j in range(n+1):
            f=j/n; w=W*(.5+.5*min(1,f*4))*(1-.25*f); dr=np.array([0,0,-w*.42]); v=1-f*.98-.01; a0,a1=162/512,510/512
            P+=[x-sd*w+dr,x,x+sd*w+dr]; U+=[(a0,v),((a0+a1)/2,v),(a1,v)]; ang-=.36*(1 if el>0 else .55); x=x+(d*math.cos(ang)+np.array([0,0,math.sin(ang)]))*L/n
        I=[]
        for j in range(n):
            for m in(0,1): b=j*3+m; I+=[(b,b+1,b+4),(b,b+4,b+3)]
        N=[[0,0,1]]*len(P); g.tri(P,U,N,I)
    for k in range(5): q=k*1.26; g.rock(top+np.array([math.cos(q)*8,math.sin(q)*8,-7]),5.5,k,(0,.1,.2,.2),sub=0)
    print(fn,g.save(O+fn,PT,True,'palm'))
palm('palm1.glb',1,215,46,11); palm('palm2.glb',2,165,72,10); palm('palm3.glb',3,268,30,12)
# ---------------- cacti
def ribtex(c,seed):
    a=ctex(256,256,c,7,seed,4,(4,1)); x=np.arange(256)/256*2*math.pi*12; rib=.70+.30*np.cos(x); a*=rib[None,:,None]; m=Image.fromarray(np.clip(a,0,255).astype(np.uint8)); d=ImageDraw.Draw(m)
    for i in range(12):
        for y in range(4,256,16): X=i*256/12; d.line([(X-4,y-3),(X+4,y+3)],fill=(226,214,170)); d.line([(X-4,y+3),(X+4,y-3)],fill=(226,214,170)); d.point((X,y),fill=(250,240,210))
    return m
CT=ribtex((78,116,64),11); lob=lambda q,k:1+.10*math.cos(q*12)
def cactus(fn,seed,H,arms):
    g=G(); r=np.random.default_rng(seed); t=np.linspace(0,1,9); g.tube(np.c_[np.zeros(9),np.zeros(9),-10+t*(H+10)],np.interp(t,[0,.1,.6,.9,.97,1],[12,14,14.5,12,8,1.5]),24,vrep=3,sq=lob,cap=False)
    for z,q,l,up in arms:
        d=np.array([math.cos(q),math.sin(q)]); P=[(*(d*6),z)]
        for a in np.linspace(0,math.pi/2,5): P.append((*(d*(l*.45+l*.55*math.sin(a))),z+l*.5*(1-math.cos(a))))
        x,y,zz=P[-1]; P+=[(x,y,zz+up*.5),(x,y,zz+up*.93),(x,y,zz+up)]; k=len(P); g.tube(P,[8.5]*(k-2)+[7,1],20,vrep=2,sq=lob,cap=False)
    print(fn,g.save(O+fn,CT,name='cactus'))
cactus('cactus1.glb',1,150,[(62,.4,30,62),(82,3.4,27,44)]); cactus('cactus2.glb',2,104,[(48,2.,24,34)]); 
g=G()
for i,(x,y,r) in enumerate([(0,0,17),(27,9,12),(8,-25,10),(-20,-12,8)]): t=np.linspace(0,1,8); g.tube(np.c_[np.full(8,x),np.full(8,y),-4+t*(r*1.75+4)],r*np.array([.7,.95,1.,1.,.92,.72,.42,.08]),24,vrep=1,sq=lob,cap=False)
print(g.save(O+'cactus3.glb',ribtex((96,124,70),12),name='cactus3'))
# ---------------- alpha cards: shrub, reeds, flowers, fern, dry grass
def cards(fn,draw,seed,n,size,W=512,H=256,lean=.18,spread=20,top=False):
    S=3; im=Image.new('RGBA',(W*S,H*S)); d=ImageDraw.Draw(im); r=np.random.default_rng(seed)
    for q in(0,1): draw(d,r,q*W*S//2,W*S//2,H*S,S)
    im=bleed(im.resize((W,H),Image.LANCZOS)); g=G()
    for k in range(n):
        a=math.pi*k/n*2+r.uniform(-.3,.3); c=np.array([*(r.normal(size=2)*spread*.5),0]); d2=np.array([math.cos(a),math.sin(a),0]); ln=np.array([-math.sin(a),math.cos(a),0])*size[1]*lean*r.uniform(-1,1); w,h=size[0]*r.uniform(.8,1.1)/2,size[1]*r.uniform(.8,1.15); b=np.array([0,0,-3.]); u=.5*(k%2); up=np.array([0,0,h]); N=[(0,0,1)]*4
        g.quad([c-d2*w+up+ln,c+d2*w+up+ln,c+d2*w+b,c-d2*w+b],(u+.004,.005,u+.496,.995),N)
    print(fn,g.save(O+fn,im,True,fn[:-4]))
def blades(cols,num,hr,wid,extra=None):
    def f(d,r,x0,w,h,S):
        for _ in range(num):
            x=x0+w*(.5+r.normal()*.13); L=h*r.uniform(*hr); b=r.normal()*w*.17; c=np.array(cols[r.integers(len(cols))])*r.uniform(.75,1.15); c=tuple(int(min(255,v)) for v in c)+(255,); P=[(x+b*t*t,h-L*t) for t in np.linspace(0,1,8)]; ww=[wid*S*(1-t**2)*.5+.4*S for t in np.linspace(0,1,8)]
            d.polygon([(p[0]-q,p[1]) for p,q in zip(P,ww)]+[(p[0]+q,p[1]) for p,q in zip(P[::-1],ww[::-1])],fill=c)
            if extra: extra(d,r,P,S)
    return f
def cat(d,r,P,S):
    if r.random()<.4: x,y=P[-1]; x2,y2=P[-2]; d.line([(x2,y2),(x,y)],fill=(92,58,32,255),width=7*S)
cards('reeds.glb',blades([(96,120,52),(122,132,62),(148,140,78)],34,(.55,.97),5,cat),21,7,(62,88))
cards('drygrass.glb',blades([(176,150,88),(150,122,70),(196,172,108)],40,(.4,.95),4),22,6,(50,40))
def twigs(d,r,x0,w,h,S):
    def br(x,y,a,l,k):
        X,Y=x+math.sin(a)*l,y-math.cos(a)*l; c=int(r.uniform(-14,14)); d.line([(x,y),(X,Y)],fill=(104+c,82+c,58+c,255),width=max(2,int(k*1.5*S)))
        if k>0:
            for _ in range(3): br(X,Y,a+r.normal()*.55,l*r.uniform(.6,.85),k-1)
        else:
            for _ in range(5): px,py=X+r.normal()*9*S,Y+r.normal()*9*S; q=3.4*S; v=r.uniform(.8,1.15); d.ellipse([px-q,py-q*.7,px+q,py+q*.7],fill=(int(120*v),int(118*v),int(70*v),255))
    for _ in range(7): br(x0+w*(.5+r.normal()*.04),h,r.normal()*.55,h*.24,3)
cards('shrub_dry.glb',twigs,23,6,(74,58))
def fern(d,r,x0,w,h,S):
    for _ in range(9):
        a=r.normal()*.75; x,y=x0+w*.5,h; L=h*r.uniform(.6,.95)/18; v=r.uniform(.75,1.15); c=(int(70*v),int(112*v),int(44*v),255)
        for j in range(18):
            X,Y=x+math.sin(a)*L,y-math.cos(a)*L; d.line([(x,y),(X,Y)],fill=c,width=2*S); s=(1-j/18)*h*.13
            for sd in(-1,1): e=(X+math.sin(a+sd*1.2)*s,Y-math.cos(a+sd*1.2)*s); d.line([(X,Y),e],fill=c,width=int(3.2*S))
            x,y=X,Y; a+=.05*np.sign(a)
cards('fern.glb',fern,24,6,(70,46))
def flow(cols):
    st=blades([(78,112,48),(96,128,56)],26,(.3,.9),3)
    def ex(d,r,P,S):
        if r.random()<.62:
            x,y=P[-1]; c=cols[r.integers(len(cols))]; q=7*S
            for k in range(5): a=k*1.256; d.ellipse([x+math.cos(a)*q*.6-q*.55,y+math.sin(a)*q*.45-q*.45,x+math.cos(a)*q*.6+q*.55,y+math.sin(a)*q*.45+q*.45],fill=c+(255,))
            d.ellipse([x-q*.3,y-q*.25,x+q*.3,y+q*.25],fill=(240,206,84,255))
    return blades([(78,112,48),(96,128,56)],26,(.35,.9),3,ex)
cards('flowers1.glb',flow([(196,72,84),(222,120,140)]),25,6,(46,32)); cards('flowers2.glb',flow([(110,110,200),(150,130,216),(232,232,240)]),26,6,(46,32))
# ---------------- bones
BT=Image.fromarray(np.clip(ctex(256,256,(214,202,176),9,31,8)-20*np.clip(nz(256,256,3,33)-.8,0,2)[...,None],0,255).astype(np.uint8)); g=G()
sp=np.array([(x,8*math.sin(x/70),10+22*math.sin((x+120)/250*3)) for x in np.linspace(-130,120,14)]); g.tube(sp,[7]*14,7,vrep=2)
for p in sp[1:-1]: g.rock(p+[0,0,4],9,int(p[0]+300),sub=0,sq=(.6,1,1.3))
for k in range(9):
    x=-100+k*24; s=1-abs(k-3.5)*.09; y0,z0=np.interp(x,sp[:,0],sp[:,1]),np.interp(x,sp[:,0],sp[:,2])
    for sd in(-1,1):
        if (k,sd) in((6,1),(2,-1)): continue
        a=np.linspace(0,2.35,9); g.tube(np.c_[np.full(9,x)+a*5,y0+sd*np.sin(a)*58*s,z0+(1-np.cos(a))*48*s*1.0-0*a+np.sin(a)*22],np.linspace(5.5,2,9)*s,6)
g.rock((168,6,16),30,8,sq=(1.35,.85,.75)); g.rock((206,8,10),17,9,sq=(1.3,.8,.6)); 
for sd in(-1,1): a=np.linspace(0,1.7,7); g.tube(np.c_[160-np.sin(a)*20,6+sd*(20+np.sin(a)*46),30+(1-np.cos(a))*42],np.linspace(7,1.2,7),6)
print(g.save(O+'bones_giant.glb',BT,name='bones'))
g=G(); g.rock((0,0,7),11,3,sq=(1.3,.9,.8)); g.rock((13,0,4),6,4,sq=(1.2,.8,.6))
for k in range(5): x=-18-k*9; [g.tube([(x,0,3),(x+1,sd*9,9),(x+3,sd*13,3)],[1.6,1.4,.8],5) for sd in(-1,1)]
g.tube([(-62,0,3),(-10,0,4)],[2.2,2.4],6); print(g.save(O+'bones_small.glb',BT,name='bones2'))
# ---------------- snow pine (the Frostpine tree: models/tree_frost.glb) and a small sapling
def pinetex():
    A=np.zeros((512,512,4)); b=ctex(512,96,(84,66,52),12,41,2,(7,1)); A[:,:96,:3]=b; A[:,:96,3]=255; im=Image.fromarray(A.astype(np.uint8),'RGBA'); S=3; F=Image.new('RGBA',(416*S,512*S)); d=ImageDraw.Draw(F); cx=208*S
    d.line([(cx,20*S),(cx,508*S)],fill=(78,60,44,255),width=9*S)
    for side in(-1,1):
        for k in range(17):
            t=k/16; y=(40+t*440)*S; L=(.18+.82*t**.8)*185*S*R.uniform(.9,1.05); ax,ay=side*L,-L*.42; d.line([(cx,y),(cx+ax,y+ay)],fill=(74,62,44,255),width=4*S)
            for j in range(26):
                f=j/25; x,yy=cx+ax*f,y+ay*f; l=30*S*(1-.5*f)
                for q in(-1,1): v=R.uniform(.75,1.2); a=math.atan2(ay,ax)+q*R.uniform(.5,1.)*1.; d.line([(x,yy),(x+math.cos(a)*l,yy+math.sin(a)*l)],fill=(int(42*v),int(74*v),int(54*v),255),width=int(3.4*S))
            for j in range(9): f=R.uniform(.25,1.); x,yy=cx+ax*f,y+ay*f-3*S; q=R.uniform(9,17)*S; v=int(R.uniform(-8,8)); d.ellipse([x-q,yy-q*.62,x+q,yy+q*.45],fill=(228+v,235+v,244+v,255))
    im.paste(F.resize((416,512),Image.LANCZOS),(96,0)); return bleed(im)
XT=pinetex()
def pine(fn,seed,H,layers,w0):
    r=np.random.default_rng(seed); g=G(); g.tube([(0,0,-20),(0,0,8),(0,0,H*.5),(0,0,H*.97)],[H*.052,H*.036,H*.024,1.5],8,(0,0,94/512,1),vrep=2,cap=False)
    for l in range(layers):
        t=l/(layers-1); z=H*(.17+.76*t); W=w0*(1-t)**.85+w0*.10; n=8 if t<.7 else 6; 
        for k in range(n):
            q=6.283*(k+.5*(l%2))/n+r.uniform(-.15,.15); d=np.array([math.cos(q),math.sin(q),0]); s=np.array([-math.sin(q),math.cos(q),0]); L=W*r.uniform(.88,1.1); hw=L*.43; dz=-L*(.46-.1*t); b=np.array([0,0,z+L*.10]); u0,u1=98/512,510/512; N=[(d*.5+s*o+np.array([0,0,1.1])) for o in(-.5,0,.5)]
            m=.55; P=[b-s*hw*.12,b,b+s*hw*.12, b+d*L*m-s*hw+[0,0,dz*m*.75-4],b+d*L*m+[0,0,dz*m*.62],b+d*L*m+s*hw+[0,0,dz*m*.75-4], b+d*L-s*hw*.75+[0,0,dz-3],b+d*L+[0,0,dz],b+d*L+s*hw*.75+[0,0,dz-3]]
            U=[(u0+(u1-u0)*(.5-.12*1),.02),((u0+u1)/2,.02),(u0+(u1-u0)*.62,.02)]+[(u0,.55),((u0+u1)/2,.55),(u1,.55)]+[(u0,.99),((u0+u1)/2,.99),(u1,.99)]; I=[]
            for j in(0,1):
                for c in(0,1): a=j*3+c; I+=[(a,a+3,a+4),(a,a+4,a+1)]
            g.tri(P,U,N*3,I)
    print(fn,g.save(O+fn,XT,True,'frostpine'))
pine('tree_frost.glb',1,330,11,112); pine('pine_small.glb',2,120,6,46)
# ---------------- crystals: ice (blue), cave (violet / teal)
def crystal(fn,col,seed,n,Lr,rr,name):
    im=ctex(256,64,col,16,seed,5,(4,1),4); im*=np.linspace(1.35,.62,256)[:,None,None]; im=np.clip(im+60*np.clip(nz(256,64,1.2,seed+3)-1.6,0,1)[...,None],0,255); g=G(); r=np.random.default_rng(seed)
    for k in range(n):
        q=k*2.4; tl=0 if k==0 else r.uniform(.25,.75); L=r.uniform(*Lr)*(1.25 if k==0 else 1); d=np.array([math.cos(q)*math.sin(tl),math.sin(q)*math.sin(tl),math.cos(tl)]); b=np.array([math.cos(q)*rr*.9*(k>0),math.sin(q)*rr*.9*(k>0),-8]); R0=rr*r.uniform(.6,1)*(1.2 if k==0 else .8); 
        # hexagonal, flat shaded
        P=[]; up=np.array([1.,0,0]) if abs(d[2])>.9 else np.array([0,0,1.]); x=np.cross(up,d); x/=np.linalg.norm(x); y=np.cross(d,x); ring=lambda s,h:[b+d*h+(x*math.cos(a)+y*math.sin(a))*s for a in np.arange(6)*math.pi/3+k]; A,B=ring(R0*.8,0),ring(R0,L*.78); tip=b+d*L
        for i in range(6): j=(i+1)%6; g.tri([A[i],A[j],B[j],B[i]],[(i/6,1),((i+1)/6,1),((i+1)/6,.25),(i/6,.25)],None,((0,1,2),(0,2,3))); g.tri([B[i],B[j],tip],[(i/6,.25),((i+1)/6,.25),(i/6+.08,.0)])
    print(fn,g.save(O+fn,Image.fromarray(im.astype(np.uint8)),name=name,rough=.35))
crystal('ice_crystals.glb',(150,200,226),51,9,(60,110),17,'icecrystal'); crystal('crystal_violet.glb',(150,92,196),52,7,(26,48),8,'cavecrystal'); crystal('crystal_teal.glb',(72,176,168),53,7,(24,46),8,'cavecrystal2')
# stalagmites, mushrooms
g=G(); r=np.random.default_rng(6); ST=Image.fromarray(ctex(256,128,(92,84,76),14,61,4,(1,5)).astype(np.uint8))
for k in range(7): q=k*2.4; d=0 if k==0 else r.uniform(16,34); H=r.uniform(22,50)*(1.7 if k==0 else 1); t=np.linspace(0,1,7); w=H*.21; g.tube(np.c_[np.full(7,d*math.cos(q))+t*r.normal()*3,np.full(7,d*math.sin(q)),-6+t*(H+6)],w*(1-t)**.8*(1+.12*np.sin(t*19+k))+.4,8,vrep=1,cap=False)
print(g.save(O+'stalagmites.glb',ST,name='stalagmites'))
g=G(); MT=np.zeros((128,128,3)); MT[:]=ctex(128,128,(70,150,170),20,71,3); MT[:, :40]=ctex(128,40,(196,190,170),8,72,4); 
for k in range(9): q=k*2.4; d=4+k*3.2; H=r.uniform(9,24)*(1-.05*k); x,y=d*math.cos(q),d*math.sin(q); g.tube([(x,y,-3),(x+1,y,H*.6),(x+2,y,H)],[1.7,1.3,1.1],6,(0,0,.3,1),cap=False); t=np.linspace(0,1,5); c=H*.38+3; g.tube(np.c_[np.full(5,x+2),np.full(5,y),H-2+t*c*.62],c*np.sqrt(np.clip(1-t**2,0.003,1)),10,(.33,0,1,1),cap=False)
print(g.save(O+'mushrooms_glow.glb',Image.fromarray(MT.astype(np.uint8)),name='mushglow'))
