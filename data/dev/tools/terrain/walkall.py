from w3 import *; import pickle
env(); P=pickle.load(open('g3.pkl','rb')); C=pickle.load(open('caves.pkl','rb')); T=[]
from roads import BRIDGES
def path(n,Q):
    T.append('go %s %.0f %.0f %.0f'%(n,*Q[0])); T.extend('to x %.0f %.0f %.0f'%tuple(q) for q in Q[1:])
def g_(x,y): return (x,y,gz(x,y)+8)
for (a,b),q in P['PATHS'].items(): n=(a+'>'+b).replace(' ','_').replace("'",''); path(n,[g_(*p[:2]) for p in list(q[::3])+[q[-1]]])
for n,q in P['SPUR'].items(): path('spur_'+n.strip().replace(' ','_').replace("'",'')+('2' if n[-1]==' ' else ''),[g_(*p[:2]) for p in list(q[::3])+[q[-1]]])
for n,x,y,yaw in BRIDGES:
    t=math.radians(yaw); d=(-math.sin(t),math.cos(t)); path('bridge_'+n.replace(' ','_'),[g_(x+d[0]*s,y+d[1]*s) if abs(s)>560 else (x+d[0]*s,y+d[1]*s,140) for s in(-750,-600,-300,0,300,600,750)])
for c in C['CAVES']:
    x,y,z=c['mouth'];d=c['dir']; Q=[g_(x-d[0]*300,y-d[1]*300),(x,y,z+4),(x+d[0]*110,y+d[1]*110,z+4)]
    if 'mouth2' in c: r=c['rooms'][0]; Q+=[(x+192,y+570,z),(r[0],r[1],z),(c['mouth2'][0]-192,c['mouth2'][1]-570,z),(c['mouth2'][0],c['mouth2'][1]-110,z),(c['mouth2'][0],c['mouth2'][1]+360,z)]
    path('cave_'+c['name'].replace(' ','_').replace("'",''),Q)
DU=lambda x,y:g_(-17664+x,-10240+y)
path('dune_gate',[DU(0,-1900),DU(0,-1700),(-17664,-11840,95),(-17664,-11600,92),(-17664,-11300,92),(-17664,-10900,92)]); path('dune_gate_side',[DU(60,-1900),(-17604,-11840,95),(-17604,-11400,92),(-17604,-10900,92)])
TW=lambda x,y,z=20:(-2194+x,-2046+y,60+z)
for i,q in enumerate((((-100,1500),(-60,1100),(-144,880),(-144,600),(-224,420),(180,160),(-224,-120),(-640,160)),((-224,-120),(384,120)),((-640,160),(-560,300),(-224,420),(-80,380)),((-1000,-500),(-1000,-150),(-700,-40),(-420,-150)),((700,-150),(320,-60),(180,160)),((-560,300),(-620,150),(-544,176)))): path('town_%d'%i,[TW(*p) if abs(p[1])<1100 else g_(-2194+p[0],-2046+p[1]) for p in q])
T.append('go end 0 0 3000')
if len(sys.argv)>1:   # town folk spots, read from cl_townfolk.qc
    T=[]; q=open('/home/claude/repo/r/data/dev/src/client/cl_townfolk.qc',encoding='latin1').read(); O=[(-2194,-2046,60),(-17664,-10240,70),(15104,14080,230),(0,-1024,2600)]
    body=lambda n: q[q.index(n):q.index('\n};',q.index(n))]
    def sets(n):
        b=body(n); r=[[],[],[],[]]; cur=[]
        for part in re.split(r'(?=\tif \(tf_town)|\n\t}\n',b):
            pts=[tuple(map(float,m)) for m in re.findall(r"TF_World\('(\S+) (\S+) (\S+)'\)",part)]
            if 'tf_town == TF_T_AETHERION' in part: r[3]=pts
            elif 'tf_town != TF_T_ELDERFEN' in part: r[1]=r[2]=pts
            elif 'tf_town == TF_T_DUNEWATCH' in part: r[1]=pts
            elif 'tf_town == TF_T_FROSTHAVEN' in part: r[2]=pts
            elif pts: r[0]=pts
        return r
    for n,l in(('vector TF_Waypoint(','way'),('vector TF_Exit(','exit'),('TF_StandSpot =','stand')):
        for t,P_ in enumerate(sets(n)):
            for i,p in enumerate(P_): T.append('spot %s_%d_%d %g %g %g'%(l,t,i,*[p[k]+O[t][k] for k in range(3)]))
    W_=sets('vector TF_Waypoint('); X_=sets('vector TF_Exit(')
    for t in(1,2,3): 
        for i,p in enumerate(W_[t][1:]+X_[t]): path('folk_%d_%d'%(t,i+1),[tuple(q_[k]+O[t][k] for k in range(3)) for q_ in(W_[t][0],p)])
    T.append('go end 0 0 3000')
for d in(D,D+'data/'): open(d+'tests.txt','w').write('\n'.join(T)+'\n')
V=[((0,0,0),(0,0,0),90)]; import w3
kv=lambda s:dict(re.findall(r'"?(\w+)"?\s+"([^"]*)"',s)); L=[]
for f in('structs','decor'):
    for b in re.findall(r'\{([^{}]*)\}',open(DV+'area_ents/elderfen/'+f+'.ent').read()):
        e=kv(b)
        if e.get('classname')=='set_prop' and ('aetherion' not in e['model'] or len(sys.argv)>1): L.append((e['model'],[float(q) for q in e['origin'].split()],0 if 'rocks1' in e['model'] else float(e.get('angles','0 0 0').split()[1])))
L.append(('bsps/enter_dun1.bsp',(-2096,8145,458),0)); props(L); print('props',len(L),'tests',len(T))
lf=open('/tmp/w3.txt','w'); p=subprocess.Popen([EN,'-basedir','/tmp/ft3','-dedicated','+set','t_notest','0','+set','pr_maxloops','0','+map','world.hmp'],stdin=subprocess.DEVNULL,stdout=lf,stderr=lf)
for _ in range(int(os.environ.get('T','240'))):
    time.sleep(1); r=open('/tmp/w3.txt',errors='replace').read()
    if 'TESTS DONE' in r or p.poll() is not None: break
p.kill(); r=re.sub(r'\x1b\[[0-9;]*m','',open('/tmp/w3.txt',errors='replace').read()); open('/tmp/walk3.log','w').write(r)
W=re.findall(r'WALKED (\S+) bad (\d+)',r); print('routes',len(W),'clean',sum(b=='0' for _,b in W),'done','TESTS DONE' in r)
for n,b in W:
    if b!='0': print(n,b,'|',' ; '.join(l[:110] for l in r.split('\n') if n+' ' in l and l[0]=='W' and 'WALKED' not in l)[:560])
print('\n'.join(l for l in r.split('\n') if re.search('rror|unaway|bad',l) and 'WALK' not in l)[:600])
