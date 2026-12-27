from clean import *
from scipy.ndimage import binary_dilation
def run(g,stage):
    z=np.load(f'/tmp/w_{g}.npz'); b=Body(g); b.mask=z['m']; j,p=load(D+f'models/eyelids{stage}_{g}.glb'); p=p[0]; P,U=p['pos'],p['uv']; old=np.asarray(p['tex'].convert('RGB')).astype('f4')/255; H,W=old.shape[:2]; out=old.copy(); mk=np.zeros_like(old)
    for t in(0,1):
        s=(U[:,0]>=.5)==bool(t); ax=np.polyfit(P[s,0],U[s,0]*W,1); ay=np.polyfit(P[s,1],U[s,1]*H,1); e=max(np.abs(np.polyval(ax,P[s,0])-U[s,0]*W).max(),np.abs(np.polyval(ay,P[s,1])-U[s,1]*H).max())
        X=(np.arange(t*512,t*512+512)+.5-ax[1])/ax[0]; Y=(np.arange(512)+.5-ay[1])/ay[0]; k=int(np.argmin([abs(X.mean()-q['c'][0]) for q in EYES[g]])); print(g,stage,t,'fit err px',round(float(e),3),'eye',k)
        assert ax[0]>0 and ay[0]<0
        c=front_chart(b,(X[0]-.5/ax[0],X[-1]+.5/ax[0],Y[-1]+.5/ay[0],Y[0]-.5/ay[0]),1,nohair=b.mask); c.W=c.H=512; a=c.view(z['t']); m=c.view(z['m']); XX,YY=np.meshgrid(X,Y)
        E=EYES[g][k]; x=(XX-E['c'][0])*1000; y=(YY-E['c'][1])*1000; bg0,_,ins=eye_paint(g,k,XX,YY,a)
        x0,x1=E['x']; q=np.clip((x-x0)/(x1-x0),0,1); base=E['yc'][0]+(E['yc'][1]-E['yc'][0])*q; w_=np.where(q<.46,.5*q/.46,.5+.5*(q-.46)/.54); A=np.sin(np.pi*w_); yu=base+(E['top']-base)*A**.75; yl=base+(E['bot']-base)*A**.85
        ye=yu-(yu-yl)*(.55 if stage==1 else 1.02); xin=ss(-1.2,.6,np.minimum(x-x0,x1-x))
        hole=(np.minimum(yu+1.6-y,y-yl+1.4)>0)&(x>x0-1.5)&(x<x1+1.5); sk=cv2.GaussianBlur(fill(a,c.alpha&~hole),(0,0),4)
        cov=ss(-.5,.5,y-ye)*ss(-.8,.4,yu+1.3-y)*xin; shade=.90+.10*np.clip((y-ye)/5,0,1)-.10*np.exp(-((y-yu-.2)/.8)**2)
        r=a*(1-cov[...,None])+sk*shade[...,None]*cov[...,None]; la=np.exp(-((y-ye+.05)/.7)**2)*xin*(.85 if g=='f' else .75); r=r*(1-la[...,None])+np.array([.06,.04,.035])*la[...,None]
        n=m.copy(); n[...,2]*=(1-cov)*(1-la); n[...,0]=np.maximum(n[...,0],cov); n[...,1]=0; r=np.where(c.alpha[...,None],r,old[:,t*512:t*512+512]); out[:,t*512:t*512+512]=r; mk[:,t*512:t*512+512]=np.where(c.alpha[...,None],n,[1,0,0])
    pack(g,out,D+f'models/eyelids{stage}_{g}.glb',f'/tmp/new/eyelids{stage}_{g}.glb'); Image.fromarray((mk.clip(0,1)*255+.5).astype('u1')).save(f'/tmp/new/tremor_eyelid_mask_{stage}_{g}.png'); return out,mk
from pack import pack
o=[]
for g in 'mf':
    for st in(1,2):
        a,m=run(g,st); o+=[a,m]
Image.fromarray((np.concatenate([np.concatenate(o[i:i+2],1) for i in range(0,8,2)],0).clip(0,1)*255).astype('u1')).resize((1600,1600)).save('/tmp/lids.png')
for g in 'mf':
    z=np.load(f'/tmp/w_{g}.npz'); t,m=z['t'],z['m']; b=Body(g); c=b.cov
    print(g,'SKINREF',t[c&(m[...,0]>.9)].mean(0).round(4),'HAIR',t[c&(m[...,1]>.9)].mean(0).round(4),'HAIRLUM',(t[c&(m[...,1]>.9)]@LUM).mean().round(4),'EYE',np.average(t[c],axis=0,weights=m[c][:,2]**2).round(4))
