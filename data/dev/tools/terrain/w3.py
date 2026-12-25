import sys,os,subprocess,glob,math,shutil,re,time; sys.path.insert(0,'/home/claude/work')
import numpy as np; from PIL import Image; from rend import Bsp
D='/tmp/ft3/data/'; EN='/home/claude/src44/upstream/engine/release/fteqw-gl'; DV='/home/claude/deliver/data/'
def env():
    os.makedirs(D+'data',exist_ok=True); os.makedirs(D+'maps',exist_ok=True); os.makedirs(D+'bsps',exist_ok=True)
    for f in('default.fmf','fullchain.pem','privkey.pem'): shutil.copy('/tmp/ft/'+f,'/tmp/ft3/')
    for f in('csprogs.dat','qwprogs.dat','default.cfg'): shutil.copy('/tmp/ft2/data/'+f,D+f) if not os.path.exists(D+f) else 0
    for d in('textures','scripts','glsl','models'):
        os.makedirs(D+d,exist_ok=True)
        for f in glob.glob('/tmp/ft/data/'+d+'/*'):
            t=D+d+'/'+os.path.basename(f)
            if not os.path.lexists(t): os.symlink(f,t)
        for f in glob.glob(DV+d+'/*'):
            t=D+d+'/'+os.path.basename(f)
            if os.path.lexists(t): os.remove(t)
            shutil.copy(f,t)
    for f in glob.glob('/home/claude/newtex/tr_*'): 
        t=D+'textures/'+os.path.basename(f)
        if any(x in f for x in('alpine','alpsnow','snowdrift','snowpath','icelake','scree')): shutil.copy(f,t)
    for f in('tremor_grass_height.png','tremor_grass_mask.png','tremor_water_shore.png','tremor_rocks_mask.png'):
        s='/tmp/b3/data/textures/'+f; t=D+'textures/'+f
        if os.path.lexists(t): os.remove(t)
        if os.path.exists(s): shutil.copy(s,t)
    for f in('world.pk3','world2.pk3'): shutil.copy(DV+f,D+f)
def props(L,extra=()):
    """L: (model,(x,y,z),yaw)"""
    pr=[];kd=[];H={}
    for m,o,a in L:
        src=next(p for p in(DV+m,'/home/claude/out/'+os.path.basename(m),'/home/claude/repo/r/data/'+m) if os.path.exists(p)); shutil.copy(src,D+m)
        pr.append(f'{m} {o[0]} {o[1]} {o[2]} {a}')
        if m not in H: H[m]=[dict(re.findall(r'"([^"]+)" "([^"]*)"',q)) for q in re.findall(r'\{([^}]*)\}',Bsp(D+m).ents)]
        for k in H[m]:
            if k['classname']=='misc_model' and k.get('model','').endswith('.glb'):   # child misc_models
                c=[float(x) for x in k['origin'].split()]; t=math.radians(a); kd.append(f"{k['model']} {o[0]+c[0]*math.cos(t)-c[1]*math.sin(t)} {o[1]+c[0]*math.sin(t)+c[1]*math.cos(t)} {o[2]+c[2]} {a+float(k.get('angles','0 0 0').split()[1])} n")
            if k.get('model','').startswith('*') and 'trigger' not in k['classname']:
                c=[float(x) for x in k.get('origin','0 0 0').split()]; t=math.radians(a); kd.append(f"{k['model']}:{m} {o[0]+c[0]*math.cos(t)-c[1]*math.sin(t)} {o[1]+c[0]*math.sin(t)+c[1]*math.cos(t)} {o[2]+c[2]} {a} {'n' if 'illus' in k['classname'] else 's'}")
    for m,o,a in extra: kd.append(f'{m} {o[0]} {o[1]} {o[2]} {a} n')
    for d in(D,D+'data/'): open(d+'props.txt','w').write('\n'.join(pr)+'\n'); open(d+'kids.txt','w').write('\n'.join(kd)+'\n')
H=np.load('/home/claude/terr/H.npy')
def gz(x,y):
    from scipy.ndimage import map_coordinates as mc
    return float(mc(H,[[(y+32768)/64],[(x+32768)/64]],order=1,mode='nearest')[0])
def go(V,size=(960,540),tag='w',frames=25,extra=()):
    """V: (eye xyz, target xyz, fov); z None = ground+80"""
    L=[]
    for e,a,f in V:
        e=list(e);a=list(a)
        if isinstance(e[2],str): e[2]=max(gz(*e[:2]),4)+float(e[2])
        if isinstance(a[2],str): a[2]=max(gz(*a[:2]),4)+float(a[2])
        d=[a[i]-e[i] for i in range(3)]; L.append(f'{e[0]} {e[1]} {e[2]} {-math.degrees(math.atan2(d[2],math.hypot(d[0],d[1]))):.2f} {math.degrees(math.atan2(d[1],d[0])):.2f} {f}')
    for d in(D,D+'data/'): open(d+'shots.txt','w').write('\n'.join(L)+'\n')
    for f in glob.glob(D+'**/shot_*',recursive=True): os.remove(f)
    lf=open('/tmp/e3.txt','w')
    c=['xvfb-run','-a','-s',f'-screen 0 {size[0]}x{size[1]}x24',EN,'-basedir','/tmp/ft3','-window','-width',str(size[0]),'-height',str(size[1]),'+set','t_notest','1','+set','t_frames',str(frames),'+set','vid_conautoscale','1','+set','r_wateralpha','0.6','+set','pr_csqc_formenus','0','+set','sv_cheats','1','+set','con_notifylines','0','+set','scr_centertime','0',*extra,'+map','world.hmp']
    p=subprocess.Popen(c,stdin=subprocess.DEVNULL,stdout=lf,stderr=lf,env={**os.environ,'LIBGL_ALWAYS_SOFTWARE':'1','SDL_VIDEODRIVER':'x11'})
    try: p.wait(timeout=int(os.environ.get('T','110')))
    except subprocess.TimeoutExpired: subprocess.run(['pkill','-9','fteqw-gl'])
    r=[]
    for i in range(len(L)):
        g=glob.glob(D+f'**/shot_{i}.*',recursive=True)
        if g: im=Image.open(g[0]).convert('RGB'); im.save(f'/home/claude/shots/{tag}_{i}.jpg',quality=90); r.append(im)
        else: print('missing',i)
    return r
def sheet(ims,fn,cols=2,w=960):
    h=int(w*ims[0].height/ims[0].width); S=Image.new('RGB',(cols*w,h*((len(ims)+cols-1)//cols)))
    for i,m in enumerate(ims): S.paste(m.resize((w,h)),(i%cols*w,i//cols*h))
    S.save(fn,quality=88)
def scene(V,rad=7000,extra_m=()):
    """props and models from the delivered .ent files near the cameras"""
    from pathlib import Path
    kv=lambda s:dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"',s)); L=[];X=[]
    cams=[c for v in V for c in(v[0][:2],)]
    for f in('structs','decor','trees','mining','bonfires'):
        for b in re.findall(r'\{([^{}]*)\}',open(DV+'area_ents/elderfen/'+f+'.ent').read()):
            e=kv(b)
            if 'origin' not in e: continue
            o=[float(q) for q in e['origin'].split()]; d=min(math.hypot(o[0]-c[0],o[1]-c[1]) for c in cams); y=float(e.get('angles','0 0 0').split()[1]); c=e['classname']
            if c=='set_prop' and d<rad*1.6: L.append((e['model'],o,0 if 'rocks1' in e['model'] else y))
            elif c=='misc_model' and d<rad*.6: X.append((e['model'],o,y))
            elif 'tree' in c and d<rad*.55: X.append(('models/tree2.glb' if c[-1]=='2' else 'models/tree_frost.glb' if e.get('level')=='4' else 'models/tree.glb',(o[0],o[1],o[2]-4),y))
            elif 'ore' in c and d<2500: X.append(('models/ore_copper.glb',o,y))
            elif c=='set_bonfire' and d<4000: X.append(('models/bonfire.glb',o,y))
            elif c=='set_chest' and d<4000: X.append(('models/treasure_chest.glb',o,y))
    L.append(('bsps/enter_dun1.bsp',(-2096,8145,458),0)); print('scene',len(L),len(X)); props(L,X)
FOG=('+fog','0.02','0.55','0.65','0.75')
