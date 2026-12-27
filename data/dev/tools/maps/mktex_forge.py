"""Textures of the Titan's Forge (2026-12-27): tr_basalt (columns), tr_basaltf (hexagon floor), tr_fplate (riveted black iron, copper strips),
tr_rune (carved runes) and tr_rune_luma (their glow), tr_lava (data for glsl/tremor_lava.glsl: r seams, g noise, b crust).
python mktex_forge.py <textures dir>"""
from mktex_dungeon import *
from scipy.spatial import cKDTree
yy,xx=np.mgrid[:S,:S].astype(float)
def cells(pts):
    """periodic voronoi: id of the nearest point, distance to the nearest border"""
    P=np.concatenate([pts+np.array([a,b])*S for a in(-1,0,1) for b in(-1,0,1)]); d,i=cKDTree(P).query(np.stack([xx.ravel(),yy.ravel()],1),k=2)
    a,b=P[i[:,0]],P[i[:,1]]; q=np.stack([xx.ravel(),yy.ravel()],1); m=(a+b)/2; n=(b-a)/np.linalg.norm(b-a,axis=1,keepdims=True); return (i[:,0]%len(pts)).reshape(S,S),((m-q)*n).sum(1).reshape(S,S)
def hexpts(nx,ny,j):
    return np.array([((i+.5*(k%2)+.25)*S/nx+r.uniform(-j,j),(k+.5)*S/ny+r.uniform(-j,j)) for k in range(ny) for i in range(nx)])
def tone(v,a,b,c): v=np.clip(v,0,1)[...,None]; a,b,c=[np.array(q,float) for q in(a,b,c)]; return np.where(v<.5,a+(b-a)*v*2,b+(c-b)*(v*2-1))
def main():
    n1,n2,n3=noise(5),noise(18),noise(60)
    # columns: each a prism with three faces turned towards us, broken off at joints
    n=9; ed=np.sort((np.arange(n)+r.uniform(-.16,.16,n))*S/n); h=np.zeros((S,S)); br=np.zeros((S,S)); seam=np.zeros((S,S))
    for k in range(n):
        a,b=ed[k],ed[(k+1)%n]+(S if k==n-1 else 0); w=b-a; x=(xx-a)%S; m=x<w; u=x/w; f=np.where(u<.3,0,np.where(u<.72,1,2)); l=np.array([.62,1.,.74])[f]*r.uniform(.82,1.12); hh=np.where(u<.3,u/.3,np.where(u<.72,1,(1-u)/.28))
        J=np.sort(r.uniform(0,S,4)); y=(yy+(n1-.5)*26)%S
        for q in J: d=np.abs(((y-q-(u-.5)*r.uniform(-30,30)+S/2)%S)-S/2); seam=np.where(m,np.maximum(seam,np.exp(-(d/3.2)**2)),seam); l=l*np.where(m&(((y-q)%S)<S/8),r.uniform(.86,1.1),1)
        br=np.where(m,l,br); h=np.where(m,hh,h); seam=np.where(m,np.maximum(seam,np.exp(-(np.minimum(x,w-x)/4.)**2)),seam)
    v=.34*br+.22*(n2-.5)+.20*(n3-.5)+.10*(n1-.5); c=tone(v+.10,(14,13,16),(66,62,66),(134,126,126)); rs=np.clip((n1-.60)*4,0,1)[...,None]; c=c*(1-rs*.35)+np.array([96,54,34])*rs*.35*(.5+n2[...,None]); c*=(1-.72*seam)[...,None]
    save('tr_basalt',c,h*3+n2*1.2+n3*.6-seam*2,1.0)
    # floor: hexagons, some sunk a little
    i,d=cells(hexpts(8,9,8)); lv=r.uniform(-.5,.5,200)[i]; e=np.clip(d/7,0,1); bev=np.clip(d/16,0,1); v=.42+.12*lv+.26*(n2-.5)+.22*(n3-.5); c=tone(v,(16,15,18),(70,66,70),(140,132,132))*(.30+.70*e)[...,None]*(.90+.10*bev)[...,None]; save('tr_basaltf',c,bev*2.2+lv*.6+n2*1.+n3*.5,1.)
    # black iron plates
    b=np.array([60,60,66])*(.62+.62*n1*.5+.34*n2)[...,None]+((n3-.5)*22)[...,None]; ru=np.clip((n1*.5+n2*.5-.60)*6,0,1)[...,None]; b=b*(1-ru*.6)+np.array([104,56,32])*ru*.6; h=np.ones((S,S)); I=Image.new('L',(S,S),0); dr=ImageDraw.Draw(I); C=Image.new('L',(S,S),0); dc=ImageDraw.Draw(C); V=Image.new('L',(S,S),0); dv=ImageDraw.Draw(V)
    for y in range(2):
        off=0 if y==0 else 256
        for x in(off,off+512): dr.line([x%S,y*512,x%S,y*512+511],255,7)
        dr.line([0,y*512+56,S,y*512+56],255,6); dr.line([0,y*512,S,y*512],255,6); dc.rectangle([0,y*512+4,S,y*512+52],fill=255)
        for k in range(16): q=k*64+32; dv.ellipse([q-11,y*512+17,q+11,y*512+39],fill=255)
        for x in(off,off+512):
            for k in range(5):
                for s_ in(-26,26): q=(x+s_)%S; w=y*512+104+k*90; dv.ellipse([q-10,w-10,q+10,w+10],fill=255)
    I,C,V=[np.asarray(q)/255. for q in(I,C,V)]; cu=np.array([168,96,58])*(.55+.7*n2)[...,None]; b=b*(1-C[...,None])+cu*C[...,None]; dome=G(V,4); b=b*(1-.62*G(I,1.5))[...,None]; H_=C*1.2+dome*4-G(I,1.5)*2+n2*.5; sh=(np.roll(H_,(3,3),(0,1))-np.roll(H_,(-3,-3),(0,1))); b=b-sh[...,None]*20; save('tr_fplate',b,H_,1.1)
    # runes on dark stone
    st=tone(.40+.34*(n2-.5)+.24*(n3-.5)+.2*(n1-.5),(16,15,18),(62,58,62),(120,112,112)); I=Image.new('L',(S,S),0); d=ImageDraw.Draw(I); g=Image.new('L',(S,S),0); dg=ImageDraw.Draw(g)
    for y in(0,512):
        for q in(10,500): d.rectangle([0,y+q-5,S,y+q+5],fill=255)
        for q in(40,470): d.rectangle([0,y+q-3,S,y+q+3],fill=255)
        for k in range(6):
            cx=(k+.5)*S/6; cy=y+255; L=[]; R0=r.integers(0,2,8)                             # strokes on a grid, always with the long stave
            L.append(((0,-1),(0,1)))
            for q,(a,b_) in enumerate((((0,-1),(.55,-.45)),((0,-.35),(.55,.2)),((.55,-.45),(0,.1)),((0,.35),(-.55,-.15)),((0,1),(.55,.45)),((-.55,-1),(-.55,1)),((-.55,-.6),(0,-.1)),((0,.6),(-.55,1)))): 
                if R0[q]: L.append((a,b_))
            for a,b_ in L:
                P=[cx+a[0]*62,cy+a[1]*150,cx+b_[0]*62,cy+b_[1]*150]; d.line(P,255,20); dg.line(P,255,13)
                for e in(0,2): d.ellipse([P[e]-10,P[e+1]-10,P[e]+10,P[e+1]+10],fill=255)
            d.rectangle([k*S/6-3,y+44,k*S/6+3,y+466],fill=255)
    carve('tr_rune',st,np.asarray(I)/255.,.6); g=np.asarray(g)/255.; gl=np.clip(G(g,2)*1.0+G(g,14)*.75,0,1.4)*(.55+.7*n1); Image.fromarray(np.clip(gl[...,None]*np.array([255,96,22]),0,255).astype('u1')).resize((512,512),Image.LANCZOS).save(D+'tr_rune_luma.jpg',quality=90)
    # lava data
    p=np.array([(r.uniform(0,S),r.uniform(0,S)) for _ in range(46)])
    for _ in range(3):                                                                      # relax
        i,d=cells(p); p=np.array([[math.atan2(np.sin(xx[i==k]*2*math.pi/S).mean(),np.cos(xx[i==k]*2*math.pi/S).mean())/(2*math.pi)*S%S,math.atan2(np.sin(yy[i==k]*2*math.pi/S).mean(),np.cos(yy[i==k]*2*math.pi/S).mean())/(2*math.pi)*S%S] for k in range(len(p))])
    i,d=cells(p); d=d+(n2-.5)*22; rr=np.clip(1-d/46,0,1)**1.6; crust=np.clip(.30+.35*(n2-.5)+.5*(n3-.5)+.16*r.uniform(-1,1,len(p))[i],0,1)
    Image.fromarray((np.dstack([rr,n1,crust])*255).astype('u1')).resize((512,512),Image.LANCZOS).save(D+'tr_lava.jpg',quality=93)
def sod():
    """tr_sod: tr_grass washed out with patches of heather, the turf of the Greymoor barrow"""
    a=base('tr_grass'); q=a@[.32,.48,.20]; n=G(r.random((S,S)),60,mode='wrap'); n=(n-n.min())/np.ptp(n); m=G(r.random((S,S)),9,mode='wrap'); m=(m-m.min())/np.ptp(m)
    o=a*.35+q[...,None]*np.array([.80,.76,.62])*.62; h=np.clip((n*.6+m*.4-.52)*7,0,1)[...,None]*.7; o=o*(1-h)+q[...,None]*np.array([.92,.60,.78])*h; Image.fromarray(np.clip(o*.80,0,255).astype('u1')).save(D+'tr_sod.jpg',quality=92)
if __name__=='__main__': main(); sod()
