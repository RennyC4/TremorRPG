"""Elderfen's own textures (2026-12-26): the banner in the gates and three doors that were still the 64..512 px originals.
  python mktex_elder.py <textures folder>      {tr_elder.png, tr_gothdoor.jpg, tr_irondoor.jpg, tr_studded.jpg, each with _norm"""
import sys,math,numpy as np,cv2,cairocffi as cairo
from PIL import Image
OUT=sys.argv[1] if len(sys.argv)>1 else '.'
def rng(s): return np.random.default_rng(s)
def noise(h,w,seed,cell,oct=4,ax=1.,ay=1.):
    r=rng(seed); o=np.zeros((h,w),np.float32); a=1.
    for k in range(oct):
        c=cell/2**k; gh,gw=max(2,int(h/(c*ay))+2),max(2,int(w/(c*ax))+2); o+=a*cv2.resize(r.standard_normal((gh,gw)).astype(np.float32),(w,h),interpolation=cv2.INTER_CUBIC); a*=.55
    return o/o.std()
def blur(a,s): return cv2.GaussianBlur(a.astype(np.float32),(0,0),s)
def sm(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def mask(w,h,f):
    s=cairo.ImageSurface(cairo.FORMAT_A8,w,h); c=cairo.Context(s); c.set_antialias(cairo.ANTIALIAS_BEST); c.set_source_rgba(1,1,1,1); c.set_line_cap(cairo.LINE_CAP_ROUND); c.set_line_join(cairo.LINE_JOIN_ROUND); f(c)
    return (np.frombuffer(s.get_data(),np.uint8).reshape(h,s.get_stride())[:,:w]/255.).astype(np.float32)
def ramp(v,cols):
    v=np.clip(v,0,1)*(len(cols)-1); i=np.minimum(v.astype(int),len(cols)-2); f=(v-i)[...,None]; C=np.array(cols,np.float32); return C[i]*(1-f)+C[i+1]*f
def normal(h,s,pre=1.0):
    h=blur(h,pre); gx=cv2.Sobel(h,cv2.CV_32F,1,0,ksize=3)*s/8; gy=cv2.Sobel(h,cv2.CV_32F,0,1,ksize=3)*s/8; n=np.dstack([-gx,gy,np.ones_like(h)]); n/=np.linalg.norm(n,axis=2,keepdims=True); return n
def save(name,c,n,alpha=None):
    c=np.clip(c,0,255).astype(np.uint8); N=np.clip(n*127.5+127.5,0,255).astype(np.uint8)
    if alpha is None: Image.fromarray(c).save(f'{OUT}/{name}.jpg',quality=93); Image.fromarray(N).save(f'{OUT}/{name}_norm.jpg',quality=91)
    else: Image.fromarray(np.dstack([c,np.clip(alpha*255,0,255).astype(np.uint8)])).save(f'{OUT}/{name}.png'); Image.fromarray(N).save(f'{OUT}/{name}_norm.jpg',quality=91)
    print(name)
# ================================================================= banner
def banner(S=2048):
    k=S/1000.; yy,xx=np.mgrid[0:S,0:S].astype(np.float32)/k
    P=lambda f:mask(S,S,lambda c:(c.scale(k,k),f(c)))
    L,R,T,B,N=40,960,0,975,800                     # cloth edges, bottom of the tails, top of the notch
    def outline(c,d=0): c.move_to(L+d,T-20); c.line_to(R-d,T-20); c.line_to(R-d,B-d*1.9); c.line_to(500,N-d*1.25); c.line_to(L+d,B-d*1.9); c.close_path()
    cloth=P(lambda c:(outline(c),c.fill()))
    # ---- gold work: g = flat gold cloth areas and cords
    def cord(c,w): c.set_line_width(w); c.stroke()
    def border(c):
        outline(c,30); cord(c,17); outline(c,58); cord(c,5)
    def tree(c):
        # trunk and roots
        cx=500; by=640
        c.move_to(cx-34,by); c.curve_to(cx-16,by-60,cx-24,by-110,cx-20,by-170); c.line_to(cx+20,by-170); c.curve_to(cx+24,by-110,cx+16,by-60,cx+34,by); c.curve_to(cx+20,by+52,cx-20,by+52,cx-34,by); c.close_path(); c.fill()
        for s in(-1,1):
            for x,y,w in((150,38,17),(96,66,15),(40,78,12)): c.move_to(cx+s*16,by-26); c.curve_to(cx+s*36,by+4,cx+s*x*.6,by-6+y*.3,cx+s*x,by+y); cord(c,w)
        r=rng(5); leaves=[]
        def br(x,y,a,l,w,d):
            X,Y=x+l*math.cos(a),y-l*math.sin(a); mx,my=(x+X)/2+l*.10*math.sin(a),(y+Y)/2+l*.10*math.cos(a)
            for s in(-1,1): c.move_to(cx+s*x,y); c.curve_to(cx+s*mx,my,cx+s*mx,my,cx+s*X,Y); cord(c,w)
            if d==0: leaves.append((X,Y,a)); return
            for q in((-.46,.30) if d%2 else (-.30,.52)): br(X,Y,a+q+r.uniform(-.07,.07),l*r.uniform(.70,.80),max(4.,w*.66),d-1)
            if d<=2: leaves.append((X+8*math.sin(a),Y+8*math.cos(a),a+1.2))
        br(8,by-160,1.02,76,17,4); br(12,by-128,.42,74,14,3); br(0,by-170,1.45,72,16,3)
        for x,y,a in leaves:
            for s in(-1,1):
                c.save(); c.translate(cx+s*x,y); c.rotate(-a if s>0 else a+math.pi); c.move_to(0,0); c.curve_to(7,-13,22,-11,31,0); c.curve_to(22,11,7,13,0,0); c.fill(); c.restore()
    def ring(c):
        for r_,w in((232,9),(262,9)): c.arc(500,455,r_,0,2*math.pi); cord(c,w)
    def braid(c,o):
        n=22
        for i in range(0,n*24+1): a=2*math.pi*i/(n*24); rr=247+8.5*math.sin(a*n+o); (c.move_to if i==0 else c.line_to)(500+rr*math.cos(a),455+rr*math.sin(a))
        cord(c,5.5)
    def lozenge(c):       # the old flag's crossed lozenges, now under the tree
        for x,y in((205,712),(795,712)):
            for q,w in((0,8),(1,5)): c.move_to(x,y-62+q*22); c.line_to(x+31-q*11,y); c.line_to(x,y+62-q*22); c.line_to(x-31+q*11,y); c.close_path(); cord(c,w)
            c.arc(x,y,6,0,7); c.fill()
    def top(c):           # three pendants from the pole
        for x,d in((500,150),(300,118),(700,118),(150,92),(850,92)):
            c.move_to(x-40,-10); c.line_to(x-40,d-44); c.line_to(x,d); c.line_to(x+40,d-44); c.line_to(x+40,-10); cord(c,9)
            c.move_to(x,d+10); c.line_to(x+9,d+24); c.line_to(x,d+38); c.line_to(x-9,d+24); c.close_path(); c.fill()
    def star(c):
        for x,y,q in((500,212+18,0),(212,300,13),(788,300,13),(192,585,13),(808,585,13)):
            if not q: continue
            for i in range(8): a=i*math.pi/4; r_=q*(2.0 if i%2==0 else .8); (c.move_to if i==0 else c.line_to)(x+r_*math.sin(a),y-r_*math.cos(a))
            c.close_path(); c.fill()
    g=np.maximum.reduce([P(border),P(tree),P(ring),P(lozenge),P(top),P(star)]); b1,b2=P(lambda c:braid(c,0)),P(lambda c:braid(c,math.pi)); over=(np.sin(np.arctan2(yy-455,xx-500)*22+math.pi/2)>0).astype(np.float32)
    gold=np.maximum(g,np.maximum(b1,b2)); moon=P(lambda c:(c.arc(500,455,226,0,2*math.pi),c.fill()))
    # ---- cloth
    fold=lambda x,y:np.cos(x*.0205+.35*np.sin(y*.004+.8))*.55+np.cos(x*.047+1.3+.5*np.sin(y*.0032))*.27+np.cos(x*.0113+2.)*.35
    amp=.55+.45*sm(0,600,yy); F=fold(xx,yy)*amp; gx=cv2.Sobel(F,cv2.CV_32F,1,0,ksize=3)*k; shade=np.clip(.90+F*.13-gx*2.4,.45,1.35)
    # damask: small tone-on-tone sprigs
    u=((xx+((yy//62).astype(int)%2)*31)%62)-31; v=(yy%62)-31; dm=sm(1.,.0,(np.hypot(u*1.7,v)-13))*1.+sm(1.,0,(np.abs(np.hypot(u,v)-21)-1.2)); dm=np.clip(dm,0,1)*(1-moon)
    n1=noise(S,S,1,300,5); n2=noise(S,S,2,40,3,1,4); th=(np.sin(xx*k*math.pi/2.5)*.5+np.sin(yy*k*math.pi/2.5)*.5)
    base=ramp(.46+n1*.07+n2*.03+dm*.14+moon*-.10,[(24,14,58),(52,34,112),(88,64,168),(128,104,206)])*(1+.035*th)[...,None]
    st=np.sin((xx+yy)*k*.62)*.5+np.sin((xx-yy*.35)*k*.21)*.25       # satin stitch
    gc=ramp(.52+st*.16+n1*.05+n2*.05,[(96,58,16),(176,122,38),(232,186,84),(255,232,158)])
    e=blur(gold,2.2*k); em=np.clip(e*1.6-.3,0,1); shadow=1-.62*blur(np.roll(np.roll(gold,int(5*k),0),int(3*k),1),4*k)*(1-gold)
    c=base*shadow[...,None]*(1-gold[...,None])+gc*gold[...,None]
    gy_=cv2.Sobel(e,cv2.CV_32F,0,1,ksize=3); gx_=cv2.Sobel(e,cv2.CV_32F,1,0,ksize=3); c*=(1+np.clip((gy_*.9+gx_*.5)*2.2,-.35,.45)*gold)[...,None]
    c*=shade[...,None]
    # hem, wear towards the tails
    ed=blur(cloth,7*k); c*=(.62+.38*sm(.5,.98,ed))[...,None]; w=sm(650,980,yy)*sm(.2,1.6,n1+n2*.6)*.20; c=c*(1-w[...,None])+np.array((92,84,96))*w[...,None]
    c*=(1-.30*sm(60,0,yy))[...,None]
    # ---- fringe on the two tails
    fr=np.zeros((S,S),np.float32); r=rng(9)
    def fringe(cx):
        for s in(-1,1):
            for i in range(118):
                t=(i+.5)/118; x=500+s*(R-500)*t; y=N+(B-N)*t; l=r.uniform(17,25); cx.move_to(x,y-5); cx.curve_to(x+r.uniform(-2,2),y+l*.5,x+r.uniform(-3,3),y+l*.7,x+r.uniform(-3,3),y+l); cord(cx,3.4)
    fm=P(fringe); fc=ramp(.45+.3*np.sin(xx*k*1.1)+n2*.08,[(110,68,20),(190,136,48),(240,200,104)])*(.75+.25*shade)[...,None]
    a=np.maximum(cloth,fm); c=np.where((cloth>.5)[...,None],c,fc); bleed=cv2.inpaint(np.clip(c,0,255).astype(np.uint8)[::4,::4],(a[::4,::4]<.5).astype(np.uint8),5,cv2.INPAINT_TELEA); c=np.where((a>.35)[...,None],c,cv2.resize(bleed,(S,S)).astype(np.float32))
    save('{tr_elder',c,normal(F*26*k+em*7*k+th*.35,1.,1.),a)
# ================================================================= doors
def planks(h,w,n,seed,cols):
    r=rng(seed); x=np.arange(w); pw=w/n; i=np.minimum((x/pw).astype(int),n-1); off=r.uniform(0,1,n)[i]; g=noise(h,w,seed+1,26,4,1,16); g2=noise(h,w,seed+2,7,2,1,34); kn=noise(h,w,seed+3,200,3,.6,2)
    grain=np.sin(g*1.6+kn*2.2+np.arange(w)[None]*.16*(1+.1*off[None]))*.5+g2*.35; d=np.minimum(x%pw,pw-x%pw)[None]; gap=sm(0,7,d); v=.46+.13*grain+.10*(off[None]-.5)*2+.07*kn; H=gap*10+grain*1.1; c=ramp(np.broadcast_to(v,(h,w)),cols)*(.25+.75*gap)[...,None]; return c,np.broadcast_to(H,(h,w)).copy()
def compose(name,w,h,parts,seed,base,ns=1.):
    """parts: (mask, thickness, kind) laid over the planks in order; everything is lit from the upper left"""
    c,H=base; c=c.copy(); n=noise(h,w,seed+9,60,5); f=noise(h,w,seed+10,5,2); hm=noise(h,w,seed+11,26,2)
    for m,t,kind in parts:
        sh=blur(np.roll(np.roll(m,int(w*.010),0),int(w*.006),1),w*.007); c*=(1-.62*sh*(1-m))[...,None]
        if kind=='iron': col=ramp(.42+n*.10+f*.05+hm*.05,[(20,20,22),(46,46,50),(82,82,86),(126,126,128)]); rust=np.clip(n*.6-.55,0,.5)[...,None]; col=col*(1-rust)+np.array((104,60,34))*rust
        elif kind=='brass': col=ramp(.5+n*.10+f*.05,[(70,46,16),(142,100,40),(206,160,78),(246,214,136)])
        elif kind=='dark': col=np.full((h,w,3),(9,8,9),np.float32)
        elif kind=='stone': col=ramp(.5+n*.12+f*.06,[(58,58,58),(96,95,92),(132,130,124)])
        c=c*(1-m[...,None])+col*m[...,None]; e=blur(m,w*.004); H=H*(1-m)+(H.mean()+t*np.clip(e*1.5-.25,0,1)*w/1024*10+(hm*.8+f*.35)*(kind!='dark'))*m
    N=normal(H,ns*1.3,1.); l=N@np.array((-.45,.55,.70),np.float32); sp=np.clip(l,0,1)**14; ir=np.maximum.reduce([m for m,_,k in parts if k in('iron','brass')]+[np.zeros((h,w),np.float32)]); c=c*(.42+.74*np.clip(l,0,1.1))[...,None]+(sp*34*ir)[...,None]
    ao=np.clip(1-(blur(H,w*.012)-H)*.022,.45,1.1); c*=ao[...,None]; save(name,c,N)
WOOD=[(38,24,14),(78,50,30),(122,82,50),(166,120,78)]
def strap(c,x0,x1,y,h,s=1):
    """strap hinge with a split, curled end"""
    d=1 if x1>x0 else -1; c.move_to(x0,y-h); c.line_to(x1-d*h*3,y-h*.62); c.curve_to(x1-d*h*1.5,y-h*.7,x1-d*h*.7,y-h*.5,x1,y); c.curve_to(x1-d*h*.7,y+h*.5,x1-d*h*1.5,y+h*.7,x1-d*h*3,y+h*.62); c.line_to(x0,y+h); c.close_path(); c.fill()
    for q in(-1,1):
        X=x0+(x1-x0)*.62; c.set_line_width(h*.42); c.move_to(X-d*h*2.2,y+q*h*.35); c.curve_to(X-d*h*.6,y+q*h*.6,X+d*h*.6,y+q*h*2.4,X-d*h*.7,y+q*h*2.7); c.curve_to(X-d*h*1.6,y+q*h*2.8,X-d*h*1.6,y+q*h*1.8,X-d*h*.9,y+q*h*1.9); c.stroke()
        X=x0+(x1-x0)*.18; c.move_to(X-d*h,y+q*h*.5); c.curve_to(X+d*h*.4,y+q*h*.7,X+d*h*1.2,y+q*h*2.2,X,y+q*h*2.5); c.curve_to(X-d*h*.8,y+q*h*2.6,X-d*h*.8,y+q*h*1.7,X-d*h*.2,y+q*h*1.8); c.stroke()
def dots(L,r): return lambda c:[(c.new_path(),c.arc(x,y,r,0,7),c.fill()) for x,y in L]
def goth():       # same layout as the old med_door1c (256x512), 4x: the door brush is cut along this arch
    w,h=1024,2048; b=planks(h,w,6,40,WOOD); q=4.
    def arch(c,d): c.move_to(14*q+d,508*q); c.line_to(14*q+d,150*q); c.curve_to(14*q+d,86*q,64*q,34*q,128*q,15*q+d*1.2); c.curve_to(192*q,34*q,242*q-d,86*q,242*q-d,150*q); c.line_to(242*q-d,508*q); c.close_path()
    full=mask(w,h,lambda c:(arch(c,0),c.fill())); inn=mask(w,h,lambda c:(arch(c,26),c.fill())); rim=full*(1-inn)
    st=mask(w,h,lambda c:(strap(c,60,760,212*q,46),strap(c,60,760,380*q,46)))
    pl=mask(w,h,lambda c:(c.rectangle(100*q,78*q,56*q,94*q),c.fill())); hole=mask(w,h,lambda c:(c.rectangle(106*q,84*q,44*q,82*q),c.fill()))
    bars=mask(w,h,lambda c:([(c.move_to(x*q,82*q),c.line_to(x*q,168*q),c.set_line_width(14),c.stroke()) for x in(117,128,139)],[(c.move_to(104*q,y*q),c.line_to(152*q,y*q),c.set_line_width(12),c.stroke()) for y in(98,111,125,139,152)]))
    hp=mask(w,h,lambda c:(c.move_to(204*q,246*q),c.curve_to(188*q,270*q,188*q,330*q,204*q,352*q),c.line_to(240*q,352*q),c.line_to(240*q,246*q),c.close_path(),c.fill())); ha=mask(w,h,lambda c:(c.set_line_width(26),c.move_to(222*q,262*q),c.curve_to(208*q,280*q,208*q,316*q,222*q,336*q),c.stroke())); kh=mask(w,h,lambda c:(c.arc(228*q,300*q,11,0,7),c.fill(),c.rectangle(228*q-5,300*q,10,34),c.fill()))
    kick=mask(w,h,lambda c:(c.move_to(20*q,500*q),c.line_to(20*q,438*q),c.curve_to(70*q,436*q,80*q,404*q,128*q,402*q),c.curve_to(176*q,404*q,186*q,436*q,236*q,438*q),c.line_to(236*q,500*q),c.close_path(),c.fill()))
    def orn(c):
        c.set_line_width(12)
        for s in(-1,1):
            for x,y,r in((34,470,17),(70,462,21),(98,440,13)):
                for i in range(60): a=i/59*4.4*math.pi/1.6; rr=r*q*(1-i/75); X=128*q+s*x*q+s*rr*math.cos(a+1); Y=y*q-rr*math.sin(a+1); (c.move_to if i==0 else c.line_to)(X,Y)
                c.stroke()
        c.arc(128*q,430*q,46,0,7); c.stroke(); c.arc(128*q,430*q,16,0,7); c.fill()
    dt=[(100+i*105,yy*q) for yy in(212,380) for i in range(6)]+[(15*q+13,y) for y in range(640,2030,92)]+[(241*q-13,y) for y in range(640,2030,92)]+[(110+i*115,494*q) for i in range(8)]+[(x*q,y*q) for x in(103,153) for y in(81,125,169)]
    E=1-full; parts=[(E,4,'stone'),(rim,14,'iron'),(kick,8,'iron'),(mask(w,h,orn),16,'iron'),(st,12,'iron'),(pl,10,'iron'),(hole,-10,'dark'),(bars,12,'iron'),(hp,9,'iron'),(ha,22,'brass'),(kh,-6,'dark'),(mask(w,h,dots(dt,13)),20,'iron')]; compose('tr_gothdoor',w,h,parts,60,b)
def irondoor():     # wddoor04cath: hinges on the right, latch on the left
    w,h=1024,2048; b=planks(h,w,5,70,[(34,18,10),(74,42,24),(116,70,40),(158,108,66)]); fr=mask(w,h,lambda c:(c.rectangle(0,0,w,h),c.fill()))-mask(w,h,lambda c:(c.rectangle(44,44,w-88,h-88),c.fill()))
    st=mask(w,h,lambda c:(strap(c,980,190,400,52),strap(c,980,190,1660,52))); hp=mask(w,h,lambda c:(c.rectangle(74,900,150,260),c.fill())); rg=mask(w,h,lambda c:(c.set_line_width(24),c.arc(150,1050,64,0,7),c.stroke())); bo=mask(w,h,dots([(150,972)],24))
    dt=[(930-i*118,y) for y in(400,1660) for i in range(6)]+[(22,y) for y in range(60,2040,128)]+[(w-22,y) for y in range(60,2040,128)]+[(96,922),(202,922),(96,1138),(202,1138)]
    compose('tr_irondoor',w,h,[(fr,9,'iron'),(st,12,'iron'),(hp,9,'iron'),(rg,20,'iron'),(bo,22,'iron'),(mask(w,h,dots(dt,14)),20,'iron')],80,b)
def studded():      # "door": planks under a riveted iron band
    w=h=1024; b=planks(h,w,5,90,[(40,30,22),(74,58,44),(110,88,68),(146,122,96)]); bd=mask(w,h,lambda c:(c.rectangle(0,0,w,158),c.fill())); compose('tr_studded',w,h,[(bd,10,'iron'),(mask(w,h,dots([(110+i*268,72) for i in range(4)],34)),24,'iron')],95,b)
if __name__=='__main__': banner(); goth(); irondoor(); studded()
