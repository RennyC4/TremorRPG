"""Textures of the dungeons (2026-12-27): tr_glyphs (carved sandstone), tr_tracery (carved crypt wall), tr_sanddrift, tr_scarab (floor), {tr_web.
python mktex_dungeon.py <textures dir>"""
import sys,math,numpy as np
from PIL import Image,ImageDraw,ImageFilter
from scipy.ndimage import gaussian_filter as G
D=sys.argv[1]+'/'; S=1024; r=np.random.default_rng(5)
base=lambda n:np.asarray(Image.open(D+n+'.jpg').convert('RGB').resize((S,S),Image.LANCZOS)).astype(float)
def noise(f): 
    a=np.zeros((S,S))
    for o in range(4): k=f*2**o; q=r.random((k,k)); a+=np.asarray(Image.fromarray((np.tile(q,(3,3))*255).astype('u1')).resize((3*S,3*S),Image.BICUBIC))[S:2*S,S:2*S]/255/2**o
    return (a-a.min())/(a.max()-a.min())
def save(n,rgb,h,k=3.):
    dy=np.roll(h,-1,0)-np.roll(h,1,0); dx=np.roll(h,-1,1)-np.roll(h,1,1)
    Image.fromarray(np.clip(rgb,0,255).astype('u1')).save(D+n+'.jpg',quality=92)
    N=np.stack([-dx*k,-dy*k,np.ones_like(h)],2); N/=np.linalg.norm(N,axis=2,keepdims=True); Image.fromarray(((N*.5+.5)*255).astype('u1')).save(D+n+'_norm.jpg',quality=92)
def carve(n,b,mask,depth=.55,soft=1.6,lines=None):
    """mask 1 = cut in; light from the top left"""
    h=1-G(mask,soft); g=G(noise(24),1)*.12; h=h+g; sh=(np.roll(h,(3,3),(0,1))-np.roll(h,(-3,-3),(0,1))); occ=G(mask,9)*mask
    out=b*(1-.42*mask*depth/.55-.25*occ)[...,None]-sh[...,None]*105; save(n,out,h*6,1.1)
def eye(d,x,y,s): d.arc([x-s,y-s*.75,x+s,y+s*.75],195,345,255,int(s*.16)); d.arc([x-s,y-s*.62,x+s,y+s*.62],15,165,255,int(s*.16)); d.ellipse([x-s*.28,y-s*.28,x+s*.28,y+s*.28],fill=255); d.line([x,y+s*.55,x-s*.25,y+s],255,int(s*.16)); d.line([x+s*.3,y+s*.5,x+s*.75,y+s*.95],255,int(s*.14))
def sun(d,x,y,s):
    d.ellipse([x-s*.42,y-s*.42,x+s*.42,y+s*.42],fill=255)
    for k in range(12): a=k*math.pi/6; d.line([x+math.cos(a)*s*.58,y+math.sin(a)*s*.58,x+math.cos(a)*s,y+math.sin(a)*s],255,int(s*.12))
def wave(d,x,y,s):
    for q in(-.5,0,.5): d.line([(x-s+s*2*i/8,y+q*s+(s*.16 if i%2 else -s*.16)) for i in range(9)],255,int(s*.15),joint='curve')
def reed(d,x,y,s):
    for q in(-.5,0,.5): d.line([x+q*s,y+s,x+q*s,y-s*.4],255,int(s*.13)); d.ellipse([x+q*s-s*.16,y-s,x+q*s+s*.16,y-s*.3],fill=255)
def jar(d,x,y,s): d.polygon([(x-s*.3,y-s*.6),(x+s*.3,y-s*.6),(x+s*.6,y),(x+s*.3,y+s),(x-s*.3,y+s),(x-s*.6,y)],fill=255); d.rectangle([x-s*.42,y-s*.95,x+s*.42,y-s*.72],fill=255)
def scar(d,x,y,s):
    d.ellipse([x-s*.5,y-s*.45,x+s*.5,y+s*.85],fill=255); d.pieslice([x-s*.36,y-s*.95,x+s*.36,y-s*.2],180,360,fill=255); d.line([x,y-s*.3,x,y+s*.8],0,int(s*.08))
    for q in(-.25,.15,.5):
        for e in(-1,1): d.line([(x+e*s*.45,y+q*s),(x+e*s*.8,y+(q-.2)*s),(x+e*s*.95,y+(q+.1)*s)],255,int(s*.1))
def bird(d,x,y,s): d.polygon([(x-s*.8,y+s*.5),(x-s*.1,y-s*.4),(x+s*.2,y-s*.8),(x+s*.55,y-s*.7),(x+s*.85,y-s*.5),(x+s*.5,y-s*.42),(x+s*.35,y+s*.2),(x,y+s*.45)],fill=255); d.line([x,y+s*.4,x,y+s],255,int(s*.1)); d.line([x+s*.18,y+s*.35,x+s*.18,y+s],255,int(s*.1)); d.line([x-s*.2,y+s,x+s*.45,y+s],255,int(s*.1))
def bars(d,x,y,s):
    for q in(-.6,-.2,.2,.6): d.rectangle([x-s*.8,y+q*s-s*.1,x+s*.8,y+q*s+s*.1],fill=255)
def main():
    b=base('tr_sandblk'); plain=G(b,(26,26,0),mode='wrap'); fine=(base('tr_adobe').mean(2)-G(base('tr_adobe').mean(2),20))*.35; plain=np.array([204,164,112])*(.86+.2*noise(5))[...,None]+fine[...,None]
    I=Image.new('L',(S,S),0); d=ImageDraw.Draw(I); L=[eye,sun,wave,reed,jar,scar,bird,bars]; r.shuffle(L)
    for y in range(2): d.rectangle([0,y*512+4,S,y*512+16],fill=255); d.rectangle([0,y*512+496,S,y*512+506],fill=255)
    for i in range(6):
        for y in range(4): x=(i+.5)*S/6; L[(i*3+y*5+(y//2))%8](d,x,y*256+128+(8 if y%2==0 else -4),62)
        d.rectangle([i*S/6-3,20,i*S/6+3,492],fill=255); d.rectangle([i*S/6-3,532,i*S/6+3,1004],fill=255)
    carve('tr_glyphs',plain,np.asarray(I)/255.,.5)
    I=Image.new('L',(S,S),0); d=ImageDraw.Draw(I)                       # crypt: blind arches with a skull in each
    for i in range(4):
        x=i*256+128
        d.rounded_rectangle([x-96,250,x+96,980],8,fill=255); d.pieslice([x-96-0,150,x+96,350],180,360,fill=255); d.polygon([(x-96,252),(x,96),(x+96,252)],fill=255)
        d.line([x,300,x,980],0,20); d.arc([x-90,210,x+6,420],180,360,0,18); d.arc([x-6,210,x+90,420],180,360,0,18)
        d.ellipse([x-34,176,x+34,246],fill=0); d.rectangle([x-20,236,x+20,262],fill=0); d.ellipse([x-22,202,x-5,222],fill=255); d.ellipse([x+5,202,x+22,222],fill=255)
        d.ellipse([i*256-26,40,i*256+26,92],fill=255) if i else None
    d.rectangle([0,16,S,30],fill=255); d.rectangle([0,996,S,1008],fill=255)
    st=np.array([112,116,108])*(.72+.5*noise(7))[...,None]; ms=np.clip((noise(6)-.55)*4,0,1)[...,None]; st=st*(1-.4*ms)+np.array([66,84,52])*.4*ms; f=base('tr_cliff').mean(2); st=st+(f-G(f,16))[...,None]*.35
    carve('tr_tracery',st,np.asarray(I)/255.,.62)
    n=noise(3); u=np.linspace(0,2*math.pi,S,endpoint=False); rip=np.sin(u[:,None]*22+np.sin(u[None]*2)*1.6+n*7); s=np.array([214,176,120])*(.9+.12*n+.05*rip+.05*(r.random((S,S))-.5))[...,None]; save('tr_sanddrift',s,rip*1.4+n*2,.5)
    I=Image.new('L',(S,S),0); d=ImageDraw.Draw(I); d.rectangle([14,14,1010,1010],outline=255,width=12); d.rectangle([50,50,974,974],outline=255,width=8); sun(d,512,512,430); d.ellipse([512-150,512-150,512+150,512+150],fill=0); scar(d,512,512,130)
    for x in(130,894):
        for y in(130,894): eye(d,x,y,56)
    carve('tr_scarab',plain*.93,np.asarray(I)/255.,.55)
    A=Image.new('L',(2*S,2*S),0); d=ImageDraw.Draw(A); cx,cy=40,40; R=2*S; sp=[(a+r.uniform(-2,2)) for a in(2,14,27,40,52,64,76,88)]     # web in a corner
    P=lambda a,q:(cx+math.cos(math.radians(a))*q,cy+math.sin(math.radians(a))*q)
    for a in sp: d.line([(cx,cy),P(a,R*r.uniform(.8,.96))],210,9)
    for k in range(3,17):
        q=R*k/18.5
        for a,c in zip(sp,sp[1:]):
            m=(a+c)/2; d.line([P(a,q),P((a+m)/2,q*.955),P(m,q*.94),P((c+m)/2,q*.955),P(c,q)],170 if r.random()<.93 else 0,6)
    a=np.asarray(A.resize((S,S),Image.LANCZOS)); im=np.dstack([np.full((S,S),190),np.full((S,S),196),np.full((S,S),192),a]).astype('u1'); Image.fromarray(im).save(D+'{tr_web.png')
if __name__=='__main__': main()
