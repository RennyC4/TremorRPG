#!/usr/bin/env python3
"""One body per kind of monster, built from the shared base models (bandit, goblin, wolf, spider, zombie, skeleton).
Each one is reshaped, recoloured and given its own geometry (horns, plates, crystals, fungus ...), all of it
skinned to the base skeleton, so every animation of the base still works.
python3 make_monsters.py <models dir> [preview.png] [only]
Which monster_id uses which model: Monster_ModelFor in server/sv_enemy.qc."""
import os, sys
import numpy as np
from PIL import Image
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from glbkit import *
# swatches of the gear texture: name -> dark, mid, light
SW = {'iron':((26,27,31),(74,77,84),(150,154,160)),'gold':((66,42,12),(158,112,38),(236,200,110)),'bone':((84,70,48),(176,158,122),(230,218,190)),'ice':((40,92,150),(118,186,232),(236,250,255)),
 'ember':((70,14,6),(196,60,14),(255,176,52)),'coral':((74,20,30),(168,62,62),(226,140,112)),'shell':((52,58,54),(128,134,120),(206,206,186)),'moss':((14,24,10),(48,70,24),(104,126,50)),
 'fur':((30,22,16),(82,62,44),(148,122,92)),'cloth':((40,6,8),(108,18,20),(158,44,36)),'fung':((58,30,64),(142,84,150),(224,186,214)),'stone':((36,42,44),(88,98,98),(150,160,154)),
 'leather':((24,15,10),(72,46,28),(120,84,54)),'white':((84,88,96),(170,176,184),(238,241,245)),'teal':((6,50,54),(18,146,142),(128,246,224)),'black':((8,8,10),(30,30,34),(70,70,76))}
NAMES = list(SW)

def gear_texture():
    im = np.zeros((512,512,3)); 
    for i,k in enumerate(NAMES):
        r,c = divmod(i,4); g = np.linspace(1,0,128)[:,None]*.62+noise(128,128,6,i+40,4)*.5-.06; d,m,l = SW[k]; im[r*128:r*128+128,c*128:c*128+128] = ramp(g,[(0,d),(.5,m),(1,l)])
    return Image.fromarray(np.clip(im,0,255).astype('u1'))

class M:
    def __init__(s, path, seed=0):
        s.g = Glb(path); j = s.g.j; s.R = np.random.RandomState(seed); s.parts = []
        s.names = [j['nodes'][k]['name'].split(':')[-1] for k in j['skins'][0]['joints']]
        I = s.g.get(j['skins'][0]['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1); s.J = {n:np.linalg.inv(m)[:3,3] for n,m in zip(s.names,I)}
    def reshape(s, **sc):
        """bone=(sx,sy,sz[,dx,dy,dz]): scale the skin of a bone round its joint, in the bind pose"""
        s.sc = {k:(np.array(v[:3],float),np.array((v[3:] or (0,0,0)),float)) for k,v in sc.items()}; dead = set()
        for p in s.g.j['meshes'][0]['primitives']:
            A = p['attributes']; v = s.g.get(A['POSITION']).astype(float); J = s.g.get(A['JOINTS_0']); w = s.g.get(A['WEIGHTS_0']).astype(float); w /= w.sum(1,keepdims=True)
            off = np.zeros_like(v)
            for k,(a,d) in s.sc.items():
                ww = (w*(J==s.names.index(k))).sum(1)[:,None]; off += ww*((v-s.J[k])*(a-1)+d)
            dead.add(A['POSITION']); A['POSITION'] = s.g.add((v+off).astype('f4'),'VEC3')
        s.g.drop_accessors(dead)
    def tex(s, fn, q=88):
        j = s.g.j; im = np.asarray(s.g.image(0)).astype(float)/255; S = im.shape[0]; lum = im@np.array([.3,.59,.11]); hsv = np.asarray(Image.fromarray((im*255).astype('u1')).convert('HSV')).astype(float)/255
        o = fn(im,lum,hsv,S); t = s.g.texture(Image.fromarray((np.clip(o,0,1)*255).astype('u1')),'skin',q)
        for m in j['materials']:
            if 'baseColorTexture' in m['pbrMetallicRoughness']: m['pbrMetallicRoughness']['baseColorTexture'] = {'index':t}
        # forget the old picture
        src = j['textures'][t]['source']; j['images'] = [j['images'][src]]; j['textures'] = [{**j['textures'][t],'source':0,'sampler':0}]; j['samplers'] = j['samplers'][-1:]
        for m in j['materials']:
            if 'baseColorTexture' in m['pbrMetallicRoughness']: m['pbrMetallicRoughness']['baseColorTexture'] = {'index':0}
    def put(s, vf, sw, bone, mirror=None):
        s.parts.append((vf[0],vf[1],sw,bone))
        if mirror: q = vf[0]*[-1,1,1]; s.parts.append((q,vf[1][:,::-1],sw,mirror))
    def save(s, path, name):
        P=[];N=[];U=[];J=[];W=[]
        A0=s.g.j['meshes'][0]['primitives'][0]['attributes']; sv=s.g.get(A0['POSITION']); sj=s.g.get(A0['JOINTS_0']); sw_=s.g.get(A0['WEIGHTS_0'])
        for v,f,sw,b in s.parts:
            p,n,_ = flat(np.asarray(v,float),f); lo = v.min(0); sp = (v.max(0)-lo).max()+1e-9; i = NAMES.index(sw); r,c = divmod(i,4)
            q = np.stack([(p[:,0]-lo[0]+p[:,2]-lo[2])/(2*sp),1-(p[:,1]-lo[1])/((v.max(0)-lo)[1]+1e-9)],1)*.9+.05
            P.append(p); N.append(n); U.append((q+[c,r])/4); 
            jj=np.zeros((len(p),4),'u1'); ww=np.zeros((len(p),4),'f4')
            if b is None: k=np.argmin(((sv-v.mean(0))**2).sum(1)) if len(v)<60 else np.argmin(((sv[:,None]-p[None])**2).sum(-1),0); jj[:]=sj[k]; ww[:]=sw_[k]
            elif b=='cape': k=np.clip((p[:,1]-s.J['Hips'][1]*.95)/(s.J['Spine2'][1]-s.J['Hips'][1]*.95),0,1); jj[:,0]=s.names.index('Spine2'); jj[:,1]=s.names.index('Hips'); ww[:,0]=k; ww[:,1]=1-k; jj[ww==0]=0
            else: jj[:,0]=s.names.index(b); ww[:,0]=1
            J.append(jj); W.append(ww)
        if P:
            P=np.concatenate(P); N=np.concatenate(N); U=np.concatenate(U); J=np.concatenate(J); g=s.g; jj=J; ww=np.concatenate(W)
            m=g.material(g.texture(gear_texture(),'gear',90),'gear',.7)
            g.j['meshes'][0]['primitives'].append({'attributes':{'POSITION':g.add(P.astype('f4'),'VEC3'),'NORMAL':g.add(N.astype('f4'),'VEC3'),'TEXCOORD_0':g.add(U.astype('f4'),'VEC2'),'JOINTS_0':g.add(jj,'VEC4'),'WEIGHTS_0':g.add(ww,'VEC4')},'indices':g.add(np.arange(len(P)).reshape(-1,1).astype('u2'),'SCALAR',34963),'material':m,'mode':4})
        s.g.j['meshes'][0]['name']=name; s.g.save(path); print(f'{name:20} +{len(P)//3 if len(s.parts) else 0} tris, {os.path.getsize(path)//1024} KB'); return s.g

# ---- shapes
def ball(c, r, sub=2):
    v,f = ico(sub); return v*np.array(r)*1.0+np.array(c),f
def dome(c, r, ymin=0., sub=3, thick=0):
    """the part of an ellipsoid above ymin (-1..1): helmets, caps, pauldrons"""
    v,f = ico(sub); v = v.copy(); v[:,1] = np.maximum(v[:,1],ymin); return v*np.array(r)+np.array(c),f
def ring(c, r, h, t, n=16, teeth=0):
    a = np.arange(n)*2*np.pi/n; V=[]; f=[]
    for rr,yy in ((1,0),(1,h),(1-t,h),(1-t,0)):
        V.append(np.stack([np.cos(a)*r[0]*rr,np.full(n,yy)+(teeth*(np.arange(n)%2) if yy else 0),np.sin(a)*r[1]*rr],1)+np.array(c))
    for k in range(4):
        for i in range(n): p,q=k*n+i,k*n+(i+1)%n; u,w=((k+1)%4)*n+i,((k+1)%4)*n+(i+1)%n; f+=[[p,u,w],[p,w,q]]
    return np.concatenate(V),np.array(f)
def strand(p, l, r, R, sway=.25):
    p=np.array(p,float); q=[p]
    for i in range(4): p=p+np.array([R.uniform(-1,1)*sway*l/4,-l/4,R.uniform(-1,1)*sway*l/4]); q.append(p)
    return curve(q,[r,r*1.1,r,r*.7,r*.1],4,.35)
def horn(b, pts, r, sides=8): return curve([np.array(b)+np.array(p) for p in pts],[r*(1-i/(len(pts)-1))+.0015 for i in range(len(pts))],sides)
def shroom(p, d, h, r):
    F=frame(d); top=np.array(p)+F[2]*h; v,f=dome((0,0,0),(r,r*.6,r),-.12,2); v=v[:,[0,2,1]]@F+top; return curve([p,(np.array(p)+top)/2,top],[r*.28,r*.22,r*.25],6),(v,f)
def luma(l, a, b, c, g=1.): l=np.clip(l,0,1)**g; return ramp(l,[(0,np.array(a)/255),(.45,np.array(b)/255),(1,np.array(c)/255)])
def mix(a, b, m): m=np.clip(m,0,1)[...,None] if np.ndim(m)==2 else m; return a*(1-m)+b*m
green = lambda h: np.clip((h[...,0]-.105)/.03,0,1)*np.clip((.42-h[...,0])/.04,0,1)*np.clip((h[...,1]-.12)*8,0,1)
skin_ = lambda h,l: np.clip(1-np.abs(((h[...,0]+.5)%1)-.54)/.06,0,1)*np.clip((l-.42)*7,0,1)

# ---- the monsters. d = models dir
def bandit_leader(d):
    m=M(d+'/bandit_m.glb',1); m.reshape(Spine2=(1.14,1,1.12),LeftArm=(1,1.18,1.18),RightArm=(1,1.18,1.18))
    m.tex(lambda i,l,h,S: mix(mix(i*.62,luma(l*1.5,(12,6,8),(92,16,20),(190,60,46)),np.clip(1-np.abs(h[...,0]-.27)/.16,0,1)*.95),i,skin_(h,l)))
    for sd in (1,):
        m.put(dome((.225,1.435,-.03),(.115,.10,.125),-.15),'iron','LeftArm','RightArm'); m.put(ring((.225,1.415,-.03),(.122,.132),.022,.12,18),'gold','LeftArm','RightArm')
        for a,l_ in ((-.05,.13),(.02,.16),(.08,.12)): m.put(prism((.235,1.50,-.03+a),(.75,1,a*3),l_,.021,.012,5,.6),'iron','LeftArm','RightArm')
    m.put(ring((0,1.695,.0),(.128,.142),.03,.12,16,.038),'gold','Head'); m.put(prism((0,1.715,.137),(0,1,.1),.05,.016,.016,4,.5),'ember','Head')
    for a in np.linspace(-2.6,2.6,24): m.put(prism((np.sin(a)*.12,1.49,-.035-np.cos(a)*.10),(np.sin(a),.25,-np.cos(a)),.10,.030,.022,4,.7,m.R.rand()),'fur','Spine2')
    for x in (-.12,-.04,.04,.12): m.put(curve([(x,1.42,-.17),(x*1.2,1.15,-.22),(x*1.4,.85,-.25),(x*1.5,.58+abs(x),-.27)],[.060,.075,.085,.03],6,.16),'cloth','cape')
    return m
def raider(d):
    m=M(d+'/bandit_m.glb',2); m.reshape(Spine1=(1.08,1,1.08),LeftForeArm=(1,1.25,1.25),RightForeArm=(1,1.25,1.25))
    m.tex(lambda i,l,h,S: mix(luma(l*1.7+noise(S,S,10,5)*.16,(8,22,28),(44,98,104),(170,196,180)),i*[.75,.95,.95],skin_(h,l)))
    for k in range(34):
        s_=m.R.choice([-1,1]); b='LeftArm' if s_>0 else 'RightArm'; a=m.R.uniform(-1.3,1.3); e=m.R.uniform(.1,1.4); n=np.array([np.cos(e)*np.cos(a)*s_,np.sin(e),np.cos(e)*np.sin(a)]); c=np.array([s_*.20,1.425,-.03])+n*[.085,.085,.10]; m.put(prism(c-n*.01,n,m.R.uniform(.02,.045),m.R.uniform(.016,.028),.010,6,.05),'shell',b)
    for s_ in (1,-1):
        for t in ((.5,1,.1),(.9,.7,-.4),(.1,1,-.6)):
            t=np.array(t)*[s_,1,1]; m.put(horn((s_*.215,1.49,-.03),[(0,0,0),t*.06,t*.11+[s_*.02,.02,0],t*.13+[s_*.03,.07,0]],.017,6),'coral','LeftArm' if s_>0 else 'RightArm')
    m.put(dome((0,1.66,-.012),(.135,.145,.150),.12),'shell','Head'); 
    for z in np.linspace(-.10,.11,7): m.put(prism((0,1.79-abs(z)*.35,z),(0,1,-.55),.12-abs(z)*.35,.012,.006,4,.7),'coral','Head')
    for k in range(22): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.17,1.02,np.sin(a)*.14-.03),m.R.uniform(.18,.40),.017,m.R),'moss','Hips')
    for k in range(9): m.put(strand((m.R.uniform(-.16,.16),1.47,-.13),m.R.uniform(.2,.45),.016,m.R),'moss','Spine2')
    return m
def marauder(d):
    m=M(d+'/bandit_m.glb',3); m.reshape(Spine2=(1.2,1,1.18),LeftArm=(1,1.3,1.3),RightArm=(1,1.3,1.3),LeftForeArm=(1,1.2,1.2),RightForeArm=(1,1.2,1.2))
    m.tex(lambda i,l,h,S: mix(luma(l*1.75,(34,14,8),(168,104,54),(240,208,150)),luma(l*1.6,(24,6,4),(150,34,16),(220,90,40)),np.clip(1-np.abs(h[...,0]-.27)/.13,0,1)))
    m.put(dome((0,1.655,-.008),(.138,.150,.155),.05),'gold','Head'); m.put(prism((0,1.70,.146),(0,-1,.12),.12,.018,.012,4,.4),'gold','Head')
    m.put(horn((.115,1.72,0),[(0,0,0),(.07,.02,0),(.13,.07,.02),(.155,.15,.05),(.13,.23,.08)],.036),'bone','Head','Head')
    m.put(dome((.225,1.43,-.03),(.125,.11,.14),-.1),'gold','LeftArm','RightArm')
    for a in (-.08,-.02,.04,.10): m.put(prism((.25,1.50,-.03+a),(.7,1,a*2),.11,.02,.017,5,.5),'ember','LeftArm','RightArm')
    m.put(curve([(.12,1.35,.13),(0,1.29,.165),(-.12,1.35,.13)],[.010,.012,.010],6),'gold','Spine2'); m.put(prism((0,1.315,.165),(0,-1,.05),.07,.028,.030,5,.6),'ember','Spine2')
    for x in (-.09,0,.09): m.put(curve([(x,1.0,.115),(x*1.1,.85,.155),(x*1.2,.62+abs(x)*.6,.17)],[.040,.046,.012],6,.25),'cloth','Hips')
    for z in np.linspace(-.12,.0,3): m.put(prism((0,1.80+z*.25,z),(0,1,-.5),.14,.024,.018,5,.6),'ember','Head')
    return m
def gob_skin(a,b,c,ta,tb,tc,seed=0,amt=.12):
    return lambda i,l,h,S: mix(luma(l*1.9+(noise(S,S,14,seed)-.5)*amt,ta,tb,tc),luma(l*1.55+(noise(S,S,18,seed+1)-.5)*amt*1.5,a,b,c),green(h))
def goblin_highland(d):
    m=M(d+'/goblin_m.glb',4); m.reshape(LeftArm=(1,1.4,1.4),RightArm=(1,1.4,1.4),LeftForeArm=(1,1.35,1.35),RightForeArm=(1,1.35,1.35),Spine2=(1.2,1,1.15),Head=(.92,.96,1))
    m.tex(gob_skin((40,18,10),(158,98,56),(226,178,124),(20,26,16),(66,84,48),(140,150,96),3))
    for a in np.linspace(-2.7,2.7,22): m.put(prism((np.sin(a)*.10,.825,-.045-np.cos(a)*.075),(np.sin(a),.35,-np.cos(a)),.085,.026,.018,4,.7,m.R.rand()),'fur','Spine2')
    m.put(ring((0,1.0,.03),(.135,.125),.028,.12,16),'leather','Head')
    for i,x in enumerate(np.linspace(-.9,.9,7)): 
        b=(np.sin(x)*.11,1.02,.0-np.cos(x)*.075); dd=(np.sin(x)*.8,1,-.45); m.put(prism(b,dd,.20-abs(x)*.05,.008,.022,4,.45,.8,.25),('cloth','white','black')[i%3],'Head')
    m.put(horn((.035,.905,.19),[(0,0,0),(.012,.02,.018),(.018,.055,.02)],.010,6),'bone','Head','Head')
    m.put(dome((.155,.79,-.045),(.065,.055,.07),-.1,2),'leather','LeftArm','RightArm')
    m.put(curve([(.13,.80,.02),(.03,.67,.115),(-.11,.53,.10)],[.012]*3,6,.5),'leather','Spine1')
    for t in np.linspace(.1,.9,5): m.put(prism((.12-.2*t,.79-.24*t,.055+.07*np.sin(t*3)),(0,-1,.4),.04,.008,.006,4,.6),'bone','Spine1')
    return m
def goblin_frost(d):
    m=M(d+'/goblin_m.glb',5); m.reshape(Head=(1,1.06,1),Spine1=(1.05,1,1.05))
    m.tex(gob_skin((10,24,62),(72,132,190),(202,234,250),(60,70,88),(168,184,200),(244,248,252),7,.2))
    for i,z in enumerate(np.linspace(.09,-.09,7)): m.put(prism((0,1.075-abs(z)*.3,z),(0,1,-.35-i*.12),.17-abs(z)*.5,.018,.021,5,.45,i),'ice','Head')
    for i in range(12): 
        x=m.R.uniform(-.10,.10); y=m.R.uniform(.64,.82); m.put(prism((x,y,-.09),(x*4,.5+m.R.rand()*.5,-1),m.R.uniform(.07,.17),.016,.02,5,.4,i),'ice','Spine2')
    for i in range(4): m.put(prism((.14+i*.012,.80,-.075+i*.025),(.6,1,(i-1.5)*.35),.07+.03*(i%2),.013,.016,5,.4,i),'ice','LeftArm','RightArm')
    for a in np.linspace(0,6.28,20,endpoint=False): m.put(prism((np.cos(a)*.105,.80,np.sin(a)*.085-.03),(np.cos(a),-.15,np.sin(a)),.06,.024,.02,4,.6,a),'white','Spine2')
    for x in np.linspace(-.05,.05,6): m.put(prism((x,.872,.165-abs(x)*.6),(0,-1,.05),.05+.05*(1-abs(x)*18),.008,.006,5,.7),'ice','Head')
    m.put(prism((.30,.765,-.045),(0,1,-.5),.06,.018,.018,5,.5),'ice','LeftForeArm','RightForeArm')
    return m
def goblin_mire(d):
    m=M(d+'/goblin_m.glb',6); m.reshape(Spine=(1.35,1,1.75,0,0,.015),Spine1=(1.28,1,1.5,0,0,.01),Hips=(1.2,1,1.3),Head=(1.12,.92,1.04,0,-.01,.01),LeftArm=(1,.85,.85),RightArm=(1,.85,.85))
    m.tex(gob_skin((10,14,8),(70,78,40),(150,152,84),(12,10,8),(52,44,28),(104,96,62),11,.4))
    for x,y,z,dx,h,r in ((.10,.83,-.06,.5,.05,.050),(.145,.80,-.02,1,.03,.034),(-.11,.82,-.07,-.6,.045,.043),(.02,.80,-.115,0,.05,.055),(-.06,.70,-.13,-.4,.035,.040),(.08,.68,-.13,.5,.03,.032),(-.15,.795,-.05,-1,.03,.028)):
        for q in shroom((x,y,z),(dx,1,-.55),h,r): m.put(q,'fung','Spine2')
    for x,y,z,r in ((.05,1.040,.0,.040),(-.03,1.045,-.03,.030),(.0,1.035,.055,.022)):
        for q in shroom((x,y-.01,z),(x*4,1,z*2),.035,r): m.put(q,'fung','Head')
    for k in range(18): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.115,.80,np.sin(a)*.08-.03),m.R.uniform(.12,.28),.012,m.R),'moss','Spine2')
    for k in range(14): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.15,.50,np.sin(a)*.135),m.R.uniform(.12,.24),.013,m.R),'moss','Hips')
    for k in range(6): m.put(strand((m.R.uniform(-.05,.05),.885,.155),m.R.uniform(.07,.14),.008,m.R),'moss','Head')
    return m
def goblin_king(d):
    m=M(d+'/goblin_chief_m.glb',7); m.reshape(Spine=(1.3,1,1.5),Spine1=(1.25,1,1.3),Spine2=(1.2,1,1.15),LeftArm=(1,1.35,1.35),RightArm=(1,1.35,1.35))
    m.tex(gob_skin((14,20,8),(82,104,36),(180,190,96),(26,6,8),(116,24,24),(196,84,54),13))
    m.put(ring((0,1.40,.03),(.16,.15),.045,.10,14,.07),'gold','Head')
    for a in (0,1.05,-1.05): m.put(prism((np.sin(a)*.155,1.415,.03+np.cos(a)*.145),(np.sin(a),.0,np.cos(a)),.022,.018,.018,4,.5),'ember','Head')
    m.put(dome((.205,1.075,-.06),(.115,.10,.12),-.15),'iron','LeftArm','RightArm')
    for z in (-.10,-.03,.04): m.put(prism((.24,1.14,-.05+z),(.7,1,z*3),.13,.020,.015,5,.6),'bone','LeftArm','RightArm')
    v,f=ball((0,.80,.205),(.045,.052,.045)); m.put((v,f),'bone','Spine'); 
    for x in (-.018,.018): m.put(ball((x,.81,.243),(.012,.014,.01),1),'black','Spine')
    m.put(curve([(.17,1.08,.04),(.10,.93,.175),(0,.86,.215),(-.10,.93,.175),(-.17,1.08,.04)],[.010]*5,6),'gold','Spine1')
    m.put(horn((.05,1.225,.26),[(0,0,0),(.02,.03,.025),(.028,.08,.025)],.015,6),'gold','Head','Head')
    for a in np.linspace(-2.4,2.4,18): m.put(prism((np.sin(a)*.14,1.115,-.06-np.cos(a)*.10),(np.sin(a),.2,-np.cos(a)),.11,.034,.026,4,.7,m.R.rand()),'fur','Spine2')
    for x in (-.12,0,.12): m.put(curve([(x,1.05,-.17),(x*1.2,.80,-.24),(x*1.4,.45+abs(x)*.5,-.27)],[.085,.10,.035],6,.16),'cloth','cape')
    return m
def warden(d):
    m=M(d+'/goblin_chief_m.glb',8); m.reshape(Spine2=(1.45,1.05,1.4),Spine1=(1.3,1,1.3),LeftArm=(1,1.7,1.7),RightArm=(1,1.7,1.7),LeftForeArm=(1,1.7,1.7),RightForeArm=(1,1.7,1.7),LeftHand=(1.2,1.4,1.4),RightHand=(1.2,1.4,1.4),Head=(.62,.86,.9),LeftLeg=(1.4,1,1.4),RightLeg=(1.4,1,1.4))
    def t(i,l,h,S):
        n=noise(S,S,12,21); cr=np.clip(1-np.abs(noise(S,S,7,22)-.5)*34,0,1); o=luma(l*1.35+(n-.5)*.5+.05,(20,28,30),(84,100,98),(172,184,170)); o=mix(o,np.array([.10,.95,.86]),cr*.85); return mix(o,np.array([60,78,36])/255,np.clip(noise(S,S,5,23)*4-2.3,0,.7))
    m.tex(t)
    for s_,b in ((1,'LeftArm'),(-1,'RightArm')):
        v,f=dome((s_*.25,1.08,-.05),(.17,.15,.17),-.25); v=v+np.sin(v*47)*.007; m.put((v,f),'stone',b)
        for t_ in ((.3,1,.3),(.8,.8,-.1),(.2,1,-.6),(1,.4,.4)):
            t_=np.array(t_)*[s_,1,1]; m.put(horn((s_*.26,1.17,-.05),[(0,0,0),t_*.10,t_*.17+[s_*.03,.03,0],t_*.20+[s_*.02,.12,.02]],.030,6),'coral',b)
        for k in range(12): a=m.R.uniform(0,6.28); m.put(prism((s_*.25+np.cos(a)*.13,1.05,-.05+np.sin(a)*.15),(np.cos(a),.1,np.sin(a)),.04,.03,.014,6,.05),'shell',b)
        m.put(ring((s_*.53,1.0,-.055),(.01,.01),.0,.1,6),'stone',b)
    v,f=dome((0,1.27,.02),(.155,.235,.185),-.05); m.put((v+np.sin(v*41)*.006,f),'stone','Head')
    m.put(ball((0,1.255,.185),(.105,.022,.03),2),'teal','Head')
    for a in np.linspace(-1.5,1.5,7): m.put(horn((np.sin(a)*.11,1.42,-.01),[(0,0,0),(np.sin(a)*.05,.08,-.02),(np.sin(a)*.12,.15,-.02),(np.sin(a)*.13,.27-abs(a)*.05,-.01)],.026,6),'coral','Head')
    m.put(prism((0,.99,.20),(0,-1,.12),.15,.055,.05,6,.4),'teal','Spine2'); m.put(ring((0,.985,.13),(.0,.0),0,.1,6),'stone','Spine2')
    for x in (-.12,.12): v,f=dome((x,.93,.13),(.115,.14,.085),-.8,2); m.put((v,f),'stone','Spine2')
    for k in range(26): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.20,.66,np.sin(a)*.16),m.R.uniform(.2,.42),.024,m.R),'moss','Hips')
    return m
def wolf_highland(d):
    m=M(d+'/wolf.glb',9); m.reshape(Chest=(1.25,1.12,1),Neck1=(1.25,1.15,1),Spine2=(1.1,1.05,1),EarL=(1,.75,1),EarR=(1,.75,1),UpperArmL=(1.2,1,1.15),UpperArmR=(1.2,1,1.15),Tail3=(1.4,1.2,1.4),Tail4=(1.4,1.2,1.3))
    m.tex(lambda i,l,h,S: mix(luma(l*1.25+.06+(noise(S,S,20,31)-.5)*.12,(24,28,40),(150,158,172),(246,248,250)),i,np.clip((h[...,1]-.62)*8,0,1)*np.clip((l-.45)*8,0,1)))
    for k in range(110): # ruff and back ridge
        t=m.R.rand(); 
        if k<70: a=m.R.uniform(-2.5,2.5); z=m.R.uniform(.22,.47); top=np.interp(z,[.2,.33,.41,.5],[.668,.715,.74,.785]); b=None; p=(np.sin(a)*(.118-(z-.22)*.1),top-.125+np.cos(a)*.122,z); dd=(np.sin(a),np.cos(a)*.7,-1.6)
        else: z=m.R.uniform(-.42,.2); p=(m.R.uniform(-.02,.02),np.interp(z,[-.42,-.2,.1,.2],[.612,.634,.638,.655])-.006,z); dd=(m.R.uniform(-.3,.3),.42,-1); b=None
        m.put(prism(p,dd,m.R.uniform(.09,.15),.024,.017,4,.7,m.R.rand(),.5),'white' if m.R.rand()<.65 else 'stone',b)
    for s_ in (1,): m.put(curve([(.085,.63,.38),(0,.545,.43),(-.085,.63,.38)],[.02,.03,.02],6),'white',None)
    return m
def spider_reach(d):
    m=M(d+'/spider.glb',10); m.reshape(abdomen=(1.35,1.3,1.35),thorax=(1.1,1.1,1.1)); g=m.g; S=512
    n=noise(S,S,8,41); u=np.linspace(0,1,S); st=np.clip(np.sin((u[None]*9+n*1.6)*6.283)*3-1.2,0,1); im=luma(n*.9+.05,(6,26,34),(26,86,96),(140,190,176)); im=mix(im,np.array([236,214,150])/255,st*.8)
    t=g.texture(Image.fromarray((np.clip(im,0,1)*255).astype('u1')),'chitin'); pb=g.j['materials'][0]['pbrMetallicRoughness']; pb['baseColorTexture']={'index':t}; pb['baseColorFactor']=[1,1,1,1]
    for k in (1,2): g.j['materials'][k]['emissiveFactor']=[.05,1,.8]; g.j['materials'][k]['pbrMetallicRoughness']['baseColorFactor']=[.02,.3,.26,1]
    pr=g.j['meshes'][0]['primitives'][0]['attributes']; v=g.get(pr['POSITION']); jo=g.get(pr['JOINTS_0']); w=g.get(pr['WEIGHTS_0']); ab=v[(w*(jo==m.names.index('abdomen'))).sum(1)>.6]; lo,hi=ab.min(0),ab.max(0); c=(lo+hi)/2; r=(hi-lo)/2; print('abdomen',lo,hi)
    for z in np.linspace(-.75,.6,6):
        for a in (-.8,0,.8): e=np.sqrt(1-z*z); n_=np.array([np.sin(a)*e,np.cos(a)*e,z]); m.put(horn(c+n_*r*.9,[(0,0,0),n_*.05+[0,.01,-.01],n_*.09+[0,.015,-.045]],.020,6),'coral' if a else 'shell','abdomen')
    for k in range(22): a=m.R.uniform(-1.5,1.5); z=m.R.uniform(-.8,.8); e=np.sqrt(1-z*z); n_=np.array([np.sin(a)*e,np.cos(a)*e,z]); m.put(prism(c+n_*r*.92,n_,.03,.022,.010,6,.05),'shell','abdomen')
    for l_ in ('leg1','leg2','leg3','leg4'):
        for q in ('.001','.002'):
            for s_ in 'LR':
                b=f'{l_}_{s_}{q}'
                if b in m.names: p=m.J[b]; m.put(prism(p+np.array([0,.0,0]),(0,1,0),.07,.013,.010,5,.7),'coral',b)
    return m
def zombie_drowned(d):
    m=M(d+'/zombie_m.glb',11); m.reshape(Spine=(1.42,1,2.0,0,0,.02),Spine1=(1.32,1,1.7,0,0,.01),Hips=(1.22,1,1.3),Spine2=(1.15,1,1.2),LeftArm=(1,1.35,1.35),RightArm=(1,1.35,1.35),LeftUpLeg=(1.25,1,1.25),RightUpLeg=(1.25,1,1.25),Head=(1.1,1.02,1.08))
    m.tex(lambda i,l,h,S: mix(luma(l*1.25+(noise(S,S,9,51)-.5)*.35,(8,24,28),(70,122,112),(190,214,180)),i*[.5,.35,.5],np.clip((h[...,1]-.45)*4,0,1)*(np.abs(((h[...,0]+.5)%1)-.5)<.06)))
    for k in range(20): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.085,1.70,np.sin(a)*.095-.0),m.R.uniform(.18,.42),.017,m.R),'moss','Head')
    for k in range(16): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.17,1.0,np.sin(a)*.15),m.R.uniform(.2,.42),.020,m.R),'moss','Hips')
    for k in range(9): m.put(strand((m.R.uniform(-.2,.2),1.46,m.R.choice([-.12,.06])),m.R.uniform(.2,.5),.017,m.R),'moss','Spine2')
    for k in range(30):
        s_=m.R.choice([-1,1]); a=m.R.uniform(0,6.28); e=m.R.uniform(0,1.4); n_=np.array([np.cos(a)*np.cos(e),np.sin(e),np.sin(a)*np.cos(e)]); c=np.array([s_*.19,1.42,-.06])+n_*[.06,.05,.065]; m.put(prism(c-n_*.01,n_,m.R.uniform(.02,.045),m.R.uniform(.018,.03),.011,6,.05),'shell','LeftArm' if s_>0 else 'RightArm')
    m.put(curve([(.20,1.44,-.0),(.10,1.25,.16),(-.05,1.08,.22),(-.18,.98,.12)],[.016]*4,6),'leather','Spine1'); m.put(curve([(-.05,1.08,.235),(-.05,.98,.255),(0,.94,.255),(.05,.98,.25),(.03,.99,.25)],[.011,.013,.014,.009,.002],6),'iron','Spine')
    return m
def skeleton_captain(d):
    m=M(d+'/skeleton_m.glb',12); g=m.g; S=512; n=noise(S,S,10,61); im=luma(n*.8+.1,(34,22,14),(136,104,66),(214,188,140)); t=g.texture(Image.fromarray((np.clip(im,0,1)*255).astype('u1')),'oldbone'); pb=g.j['materials'][0]['pbrMetallicRoughness']; pb['baseColorTexture']={'index':t}; pb['baseColorFactor']=[1,1,1,1]
    pr=g.j['meshes'][0]['primitives'][0]['attributes']; v=g.get(pr['POSITION']); jo=g.get(pr['JOINTS_0']); w=g.get(pr['WEIGHTS_0']); 
    def box(b): q=v[(w*(jo==m.names.index(b))).sum(1)>.6]; return q.min(0),q.max(0)
    lo,hi=box('Head'); c=(lo+hi)/2; r=(hi-lo)/2; print('head',lo,hi)
    m.put(dome((c[0],c[1]+r[1]*.12,c[2]-.004),(r[0]*1.28,r[1]*1.02,r[2]*1.20),.05),'iron','Head'); m.put(ring((c[0],c[1]+r[1]*.10,c[2]-.004),(r[0]*1.34,r[2]*1.26),.022,.12,18),'gold','Head')
    for z in np.linspace(-1.0,.95,13): m.put(prism((0,c[1]+r[1]*(.12+.98*np.sqrt(max(0,1-z*z*.8))),c[2]+z*r[2]*1.05),(0,1,-.45),.13,.013,.020,4,.4,.8,.45),'cloth','Head')
    m.put(prism((0,c[1]+r[1]*.2,c[2]+r[2]*1.22),(0,-1,.05),.085,.012,.009,4,.4),'gold','Head')
    for x in (-.024,.024): m.put(ball((x,c[1]-r[1]*.02,c[2]+r[2]*.72),(.013,.012,.012),2),'teal','Head')
    a=m.J['LeftArm']
    lo,hi=box('LeftArm'); print('arm',lo,hi); X=max(lo[0]+.02,.15)
    m.put(dome((X+.02,hi[1]-.01,(lo[2]+hi[2])/2),(.105,.085,.11),-.15),'iron','LeftArm','RightArm'); m.put(ring((X+.02,hi[1]-.032,(lo[2]+hi[2])/2),(.111,.116),.018,.1,16),'gold','LeftArm','RightArm'); m.put(prism((X+.04,hi[1]+.06,(lo[2]+hi[2])/2),(.6,1,0),.11,.018,.013,5,.6),'iron','LeftArm','RightArm')
    lo,hi=box('Spine2'); print('chest',lo,hi); z=hi[2]
    v2,f2=ico(3); keep=v2.copy(); keep[:,2]=np.maximum(keep[:,2],-.2); m.put((keep*[.165,.155,.075]+[0,1.30,z-.066],f2),'iron','Spine2'); m.put(prism((0,1.39,z+.006),(0,-1,0),.13,.03,.03,4,.5,.8,.4),'gold','Spine2')
    for x in (-.13,-.045,.045,.13): m.put(curve([(x,1.42,-.13),(x*1.2,1.1,-.19),(x*1.35,.78,-.23),(x*1.5,.42+abs(x)*1.1+m.R.rand()*.08,-.25)],[.060,.075,.085,.02],6,.16),'cloth','cape')
    m.put(ring((0,.985,-.01),(.145,.115),.05,.1,18),'leather','Hips'); m.put(prism((0,1.01,.105),(0,0,1),.02,.03,.03,6,.2),'gold','Hips')
    for x in (-.09,0,.09): m.put(curve([(x,.99,.105),(x*1.1,.85,.13),(x*1.15,.72,.14)],[.036,.042,.03],6,.2),'leather','Hips')
    return m
# ---- the dungeons (2026-12-27)
def bone_(m,seed,a,b,c):
    """another colour of bone"""
    g=m.g; n=noise(512,512,10,seed); im=luma(n*.8+.1,a,b,c); t=g.texture(Image.fromarray((np.clip(im,0,1)*255).astype('u1')),'bone'); pb=g.j['materials'][0]['pbrMetallicRoughness']; pb['baseColorTexture']={'index':t}; pb['baseColorFactor']=[1,1,1,1]
def box_(m,b):
    pr=m.g.j['meshes'][0]['primitives'][0]['attributes']; v=m.g.get(pr['POSITION']); jo=m.g.get(pr['JOINTS_0']); w=m.g.get(pr['WEIGHTS_0']); q=v[(w*(jo==m.names.index(b))).sum(1)>.6]; return q.min(0),q.max(0)
def head_(m): lo,hi=box_(m,'Head'); return (lo+hi)/2,(hi-lo)/2
def eyes_(m,sw):
    c,r=head_(m)
    for x in (-.024,.024): m.put(ball((x,c[1]-r[1]*.02,c[2]+r[2]*.72),(.013,.012,.012),2),sw,'Head')
def robe(m,sw,x0=.15,low=.12,n=16,w=.05,open_=0):
    """a long robe from the belt down, hung on the hips"""
    for k in range(n):
        a=2*np.pi*(k+.5)/n
        if open_ and abs(np.sin(a/2-np.pi/4))<open_: continue
        d=np.array([np.cos(a),0,np.sin(a)*.85]); m.put(curve([(0,1.02,0)+d*x0*.92,(0,.72,0)+d*x0*1.25,(0,.40,0)+d*x0*1.55,(0,low+m.R.rand()*.07,0)+d*x0*1.75],[w,w*1.2,w*1.35,w*.5],5,.3),sw,'Hips')
def chest_(m,sw,trim):
    lo,hi=box_(m,'Spine2'); z=hi[2]; v,f=ico(3); k=v.copy(); k[:,2]=np.maximum(k[:,2],-.85); m.put((k*[.178,.17,.115]+[0,1.28,z-.095],f),sw,'Spine2'); m.put(ring((0,1.43,z-.10),(.105,.085),.03,.18,16),trim,'Spine2'); m.put(ring((0,.985,-.01),(.155,.125),.05,.1,18),trim,'Hips'); return z
def pads(m,sw,trim,r=(.105,.085,.11)):
    lo,hi=box_(m,'LeftArm'); X=max(lo[0]+.02,.15)+.02; z=(lo[2]+hi[2])/2; m.put(dome((X,hi[1]-.01,z),r,-.15),sw,'LeftArm','RightArm'); m.put(ring((X,hi[1]-.032,z),(r[0]*1.06,r[2]*1.06),.018,.1,16),trim,'LeftArm','RightArm')
def skeleton_crypt(d):
    m=M(d+'/skeleton_m.glb',21); bone_(m,71,(22,28,22),(92,104,80),(176,182,150)); c,r=head_(m)
    m.put(dome((c[0],c[1]+r[1]*.16,c[2]-.004),(r[0]*1.24,r[1]*.95,r[2]*1.17),.05),'iron','Head'); m.put(prism((0,c[1]+r[1]*.2,c[2]+r[2]*1.18),(0,-1,.05),.07,.012,.009,4,.4),'iron','Head'); eyes_(m,'teal')
    pads(m,'iron','leather',(.09,.07,.10)); m.put(ring((0,.985,-.01),(.145,.115),.045,.1,18),'leather','Hips')
    for k in range(13): a=m.R.uniform(0,6.28); m.put(strand((np.cos(a)*.145,.99,np.sin(a)*.12),m.R.uniform(.25,.5),.024,m.R),'moss' if k%3 else 'cloth','Hips')
    for k in range(6): m.put(strand((m.R.uniform(-.13,.13),1.42,m.R.choice([-.10,.05])),m.R.uniform(.15,.4),.016,m.R),'moss','Spine2')
    return m
def skeleton_sister(d):
    m=M(d+'/skeleton_m.glb',22); bone_(m,72,(60,64,70),(170,176,180),(236,240,238)); c,r=head_(m); robe(m,'stone',.14,.10); chest_(m,'stone','gold')
    m.put(dome((c[0],c[1]+r[1]*.10,c[2]-.012),(r[0]*1.36,r[1]*1.12,r[2]*1.22),.02),'white','Head'); m.put(ring((c[0],c[1]+r[1]*.12,c[2]-.008),(r[0]*1.40,r[2]*1.28),.02,.1,18),'gold','Head')
    for a in np.linspace(.75,5.53,13): x,z=np.sin(a)*r[0]*1.30,np.cos(a)*r[2]*1.16; m.put(curve([(x,c[1]+.02,c[2]+z),(x*1.35,c[1]-.16,c[2]+z*1.35-.02),(x*1.5,c[1]-.40,c[2]+z*1.5-.05),(x*1.5,c[1]-.60-m.R.rand()*.06,c[2]+z*1.55-.06)],[.034,.042,.044,.014],5,.3),'white','Head' if 0 else 'Spine2' if abs(x)<0 else 'Head')
    eyes_(m,'teal'); m.put(curve([(-.10,1.42,.07),(-.05,1.25,.135),(0,1.16,.15),(.05,1.25,.135),(.10,1.42,.07)],[.008]*5,5),'gold','Spine2'); m.put(prism((0,1.16,.155),(0,-1,.1),.07,.020,.010,4,.8),'gold','Spine2'); return m
def skeleton_abbot(d):
    m=M(d+'/skeleton_m.glb',23); bone_(m,73,(18,26,26),(70,92,86),(160,180,160)); c,r=head_(m); robe(m,'cloth',.17,.08,18,.056); z=chest_(m,'cloth','gold'); pads(m,'cloth','gold',(.125,.10,.13))
    for s_ in (1,-1): v,f=prism((0,c[1]+r[1]*.35,c[2]+s_*.018),(0,1,s_*-.02),.27,r[0]*1.35,.030,6,.18); m.put((v,f),'white','Head')
    m.put(ring((c[0],c[1]+r[1]*.30,c[2]-.004),(r[0]*1.32,r[2]*1.24),.045,.12,20),'gold','Head'); m.put(prism((0,c[1]+r[1]*.6,c[2]+.058),(0,1,-.12),.15,.012,.008,4,.8),'gold','Head'); m.put(prism((-.0,c[1]+r[1]*1.35,c[2]+.052),(1,0,0),.05,.010,.008,4,.8),'gold','Head','Head')
    eyes_(m,'teal'); 
    for x in (-.055,.055): m.put(curve([(x,1.44,z+.0),(x*1.1,1.2,z+.04),(x*1.15,.98,.16),(x*1.3,.62,.23),(x*1.4,.36,.27)],[.028]*4+[.024],4,.25),'white','Hips' if 0 else 'Spine1')
    for x in (-.15,-.05,.05,.15): m.put(curve([(x,1.44,-.13),(x*1.2,1.1,-.20),(x*1.35,.7,-.25),(x*1.5,.22+m.R.rand()*.06,-.30)],[.065,.085,.095,.03],6,.16),'moss' if abs(x)>.1 else 'cloth','cape')
    return m
def nemes(m,a,b,scale=1.):
    """striped royal head cloth"""
    c,r=head_(m); m.put(dome((c[0],c[1]+r[1]*.12,c[2]-.012),(r[0]*1.36*scale,r[1]*1.04,r[2]*1.22),.03),a,'Head'); m.put(ring((c[0],c[1]+r[1]*.14,c[2]-.008),(r[0]*1.40*scale,r[2]*1.28),.026,.1,18),b,'Head')
    for s_ in (1,-1):
        for k in range(5): y=c[1]-.01-k*.042; m.put(prism((s_*(r[0]*1.25+k*.007),y,c[2]-.03+k*.008),(s_*.18,-1,.12),.040,.036,.030+k*.004,6,.95),a if k%2 else b,'Head')
    m.put(prism((0,c[1]+r[1]*.3,c[2]+r[2]*1.22),(0,1,.4),.06,.012,.016,5,.4),b,'Head')
def skeleton_tomb(d):
    m=M(d+'/skeleton_m.glb',24); bone_(m,74,(66,40,18),(190,146,86),(244,214,150)); nemes(m,'cloth','gold'); eyes_(m,'ember'); lo,hi=box_(m,'Spine2'); z=hi[2]
    for k,(q,sw) in enumerate(((.115,'gold'),(.145,'teal'),(.175,'gold'))): m.put(ring((0,1.44-k*.030,z-.105),(q,q*.80),.028,.16,20),sw,'Spine2')
    m.put(ring((0,.985,-.01),(.148,.118),.05,.1,18),'gold','Hips')
    for x in (-.05,0,.05): m.put(curve([(x,.99,.108),(x*1.2,.80,.135),(x*1.3,.56,.14)],[.030,.036,.022],6,.2),'white' if x else 'gold','Hips')
    for k in range(9): a=np.pi*(.95+k*.14); m.put(curve([(np.cos(a)*.14,.99,np.sin(a)*.115),(np.cos(a)*.17,.8,np.sin(a)*.14),(np.cos(a)*.19,.62,np.sin(a)*.16)],[.034,.040,.018],5,.25),'white','Hips')
    return m
def zombie_tomb(d):
    m=M(d+'/zombie_m.glb',25)
    def f(i,l,h,S):
        n=noise(S,S,14,81); y=np.linspace(0,1,S)[:,None]; x=np.linspace(0,1,S)[None]; q=((y*30+np.sin(x*17)*.35+n*1.3)%1); w=luma(.45+l*.5+(n-.5)*.35,(70,50,30),(182,152,106),(236,216,176)); return w*(1-.55*np.clip(1-np.abs(q-.5)*0-np.minimum(q,1-q)*9,0,1))[...,None]
    m.tex(f)
    for b,p,l_ in (('Head',(.05,1.62,-.10),.35),('Head',(-.06,1.58,-.09),.28),('LeftForeArm',None,.3),('RightForeArm',None,.34),('LeftArm',None,.25),('Spine1',(.12,1.15,.1),.4),('Hips',(-.13,.98,.08),.45),('Hips',(.12,.98,-.1),.4),('Hips',(.02,.98,.13),.35)): m.put(strand(m.J[b] if p is None else p,l_,.013,m.R,.5),'white',b)
    m.put(ring((0,.985,.0),(.165,.135),.05,.1,18),'gold','Hips'); return m
def skeleton_king(d):
    m=M(d+'/skeleton_m.glb',26); bone_(m,75,(8,7,10),(46,40,44),(120,104,92)); nemes(m,'gold','ember',1.06); eyes_(m,'ember'); c,r=head_(m); z=chest_(m,'gold','ember'); pads(m,'gold','ember',(.135,.105,.14)); robe(m,'cloth',.15,.30,14,.05)
    m.put(ring((0,c[1]+r[1]*.55,c[2]-.01),(r[0]*1.2,r[2]*1.12),.05,.12,18,.05),'gold','Head')
    a=np.linspace(0,2*np.pi,25)[:-1]; o=np.array([0,c[1]+r[1]*1.0+.17,c[2]-.02]); m.put(curve([o+[np.cos(t)*.105,np.sin(t)*.105,0] for t in np.r_[a,a[0]]],[.013]*25,6),'gold','Head'); v,f=ball(o,(.090,.090,.012),3); m.put((v,f),'dark' if 'dark' in NAMES else 'iron','Head')
    for k in range(12): t=k*np.pi/6; q=np.array([np.cos(t),np.sin(t),0]); m.put(prism(o+q*.112,q,.055 if k%2 else .085,.014,.009,4,.2),'gold','Head')
    for s_ in (1,-1): m.put(prism((s_*.02,c[1]+r[1]*.9,c[2]-.02),(s_*.25,1,0),.09,.012,.012,5,.7),'gold','Head')
    for x in (-.16,-.055,.055,.16): m.put(curve([(x,1.44,-.13),(x*1.25,1.1,-.20),(x*1.4,.7,-.26),(x*1.55,.16+m.R.rand()*.08,-.30)],[.070,.090,.100,.03],6,.16),'cloth','cape')
    return m
ALL=[('bandit_leader_m',bandit_leader),('raider_m',raider),('marauder_m',marauder),('goblin_highland_m',goblin_highland),('goblin_frost_m',goblin_frost),('goblin_mire_m',goblin_mire),('goblin_king_m',goblin_king),('warden_m',warden),('wolf_highland',wolf_highland),('spider_reach',spider_reach),('zombie_drowned_m',zombie_drowned),('skeleton_captain_m',skeleton_captain)]
ALL+=[('skeleton_crypt_m',skeleton_crypt),('skeleton_sister_m',skeleton_sister),('skeleton_abbot_m',skeleton_abbot),('skeleton_tomb_m',skeleton_tomb),('zombie_tomb_m',zombie_tomb),('skeleton_king_m',skeleton_king)]
if __name__=='__main__':
    d=sys.argv[1]; only=sys.argv[3].split(',') if len(sys.argv)>3 else None; L=[(n,f(d).save(f'{d}/{n}.glb',n)) for n,f in ALL if not only or n in only]
    if len(sys.argv)>2:
        W=Image.new('RGB',(420*min(6,len(L)),420*2*((len(L)+5)//6)))
        for i,(n,g) in enumerate(L):
            for k,y in enumerate((25,-150)): W.paste(render(g,420,y,8,'Idle' if k==0 else 'Run',0 if k==0 else .4),(i%6*420,(i//6*2+k)*420))
        W.save(sys.argv[2])
