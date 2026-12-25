import sys; sys.argv=['x','/home/claude/newtex/','/home/claude/repo/r/data/textures/']
from mktex import *
def rockbase(seed,cols,st=.35):
    d1,d2,i=worley(seed,30); e1=sm(0,26,d2-d1); D1,D2,I=worley(seed+20,170); e2=sm(0,10,D2-D1); r=rng(seed); a=r.random(3000)
    n=fbm(seed+1,1.7,3,200); f=fbm(seed+2,.9,20); sl=fbm(seed+3,1.8,2,60,ax=1.6,ay=.6)
    tilt=(a[i%3000]-.5)*(X-512)/200+(a[(i+77)%3000]-.5)*(Y-512)/200; tilt=np.sin(tilt*2)*.2
    h=.45*e1+.22*e2+.10*n+.09*sl+tilt*.6+f*.02; v=.42+.16*(a[i%3000]-.5)+.10*(a[I%3000]-.5)+.13*n+.05*f+.07*sl
    c=ramp(v,cols)*(.55+.33*e1+.12*e2)[...,None]*ao(h,14,1.)[...,None]
    return c,h,n,f
def photo(n): return np.asarray(Image.open(SRC+n).convert('RGB').resize((N,N),Image.LANCZOS),np.float32)
p=photo('cliff.jpg'); L=p.mean(2); L=(L-blur(L,120)); L/=L.std(); n=fbm(1200,1.9,3,120)
c=ramp(.46+.15*L+.05*n,[(48,50,56),(96,98,104),(136,137,140),(182,180,176)]); c=lerp(c,p*.8,.22); li=sm(.9,2.,fbm(1210,1.6,4,120)); c=lerp(c,np.array((122.,120.,92.)),li*.35)
h=.5+.12*L+.05*n; save('tr_alpine',c,h,5)
sn=sm(-.15,.75,-blur(L,3)*.8+.45*fbm(1220,1.8,3,60)+.35); sr=ramp(.7+.08*n,[(186,198,216),(226,232,241),(248,250,253)]); save('tr_alpsnow',lerp(c*.95,sr*.90,sn),h*(1-sn)+sn*(.75+n*.03),5)
p=photo('dirt.jpg'); L=p.mean(2); L=(L-blur(L,150)); L/=L.std(); save('tr_scree',lerp(ramp(.45+.17*L,[(66,60,54),(118,109,98),(164,154,140),(206,198,184)]),p*1.25,.3),.5+.12*L,5)
n=fbm(1240,2.1,2,60); w=np.sin((Y/N*2*np.pi*9)+fbm(1241,2.4,1,14)*2.2)*.5; f=fbm(1242,.8,30); g=fbm(1243,.4,150)
save('tr_snowdrift',ramp(.62+.12*n+.10*w+.02*f,[(176,192,218),(216,226,240),(244,247,252)])*(1+.02*g)[...,None]*.94,n*.12+w*.16+f*.01,5)
# trodden snow with earth and boot marks
n=fbm(1260,1.9,3,120); f=fbm(1261,.9,30); m=sm(-.1,.9,n+.25*f); r=rng(1262); p=np.zeros((N,N),np.float32)
for k in range(120):
    x,y=r.random(2)*N; a=r.uniform(-.4,.4)+np.pi/2*(r.random()<.3); dx=(X-x+N/2)%N-N/2; dy=(Y-y+N/2)%N-N/2; u=dx*np.cos(a)+dy*np.sin(a); v=-dx*np.sin(a)+dy*np.cos(a); p=np.maximum(p,1-sm(.6,1.1,np.hypot(u/16,v/38)))
c=lerp(ramp(.6+.1*n,[(170,180,196),(214,220,230),(236,239,243)]),ramp(.5+.2*f,[(74,64,56),(118,104,92)]),m*.75); save('tr_snowpath',c*(1-.25*p)[...,None],n*-.06-p*.18+f*.02,5)
# lake ice: clear blue, white fractures, snow dust
a,b,_=worley(1280,9); cr=np.exp(-((b-a)/2.2)**2); a2,b2,_=worley(1290,60); c2=np.exp(-((b2-a2)/1.5)**2)*sm(-.2,1,fbm(1281,2,2,20)); n=fbm(1282,2.1,2,50); f=fbm(1283,1.,10)
c=ramp(.45+.16*n+.03*f,[(52,96,124),(98,150,176),(150,192,210)]); c=lerp(c,np.array((226.,238.,246.)),np.clip(cr*.8+c2*.45,0,1)); c=lerp(c,np.array((232.,238.,246.)),.75*sm(.7,1.7,fbm(1284,1.9,2,40))); save('tr_icelake',c,-cr*.2-c2*.08+n*.02,4)
