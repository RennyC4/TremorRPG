from clean import *
b=Body('m'); w=Work(b)
# --- head / collar
sh=w.open(head(b,2400*S,1100*S)); full=np.ones(sh,bool)
w.inpaint(poly(sh,[(1462,358),(1560,362),(1562,392),(1500,392),(1452,374)]),fe=10)
nape=poly(sh,[(0,600),(170,600),(170,640),(0,646)])|poly(sh,[(2210,600),(2400,600),(2400,646),(2250,652),(2215,642)]); w.setm(nape,[0,1,0])
collar=[(0,690),(140,692),(210,712),(290,752),(350,786),(400,812),(440,828),(470,838),(475,838)]
hx=np.arange(sh[1])
sd=-signed(sh,collar+[(2400,838)])
w.edge(sd,(hx[None]<472*S)&full,True,34,70,.32)
low=(sd<0)&(hx[None]<470*S)&(np.mgrid[0:sh[0],0:sh[1]][0]<900*S); w.setm(low,[0,0,0])
w.setm(poly(sh,[(400,818),(470,842),(520,868),(640,960),(640,1010),(430,900)]),[0,0,0])
collr=[(0,860),(1885,860),(1930,860),(1985,838),(2040,800),(2100,760),(2200,714),(2270,692),(2400,690)]
sd=-signed(sh,collr); w.edge(sd,(hx[None]>1893*S)&full,True,34,26,.32)
neck=[(0,838),(472,838),(520,862),(600,881),(900,885),(1500,885),(1750,881),(1840,866),(1893,848),(2400,848)]
sd=-signed(sh,neck); w.edge(sd,(hx[None]>476*S)&(hx[None]<1890*S)&full,True,16,10,.3)
w.close()
# --- arms
for sd_,yy in((1,398),(-1,394)):
    sh=w.open(arm(b,sd_,1000*S,1000*S,.15,.75)); l=signed(sh,[(0,yy),(1000,yy)])
    w.edge(l,np.ones(sh,bool),True,(60 if sd_<0 else 34)*S,8,.3,hem=9); w.close(.008)
face=lambda P: 1-np.exp(-(((P[:,0])/.05)**2+((P[:,1]-1.60)/.075)**2)**2)*(P[:,2]>.0)
even_skin(w,face,.018,.75,.45)
even_hair(w,.012,.75)
do_eyes(w)
np.savez('/tmp/w_m.npz',t=w.tex,m=w.mask)

o=[]
for sd in(1,-1):
    c=arm(b,sd,1000,1000,.15,.75); a=c.view(w.tex); m=c.view(w.mask); save(a,'/tmp/t1.png'); save((a+m)/2,'/tmp/t2.png'); o+=[Image.open('/tmp/t1.png').copy(),Image.open('/tmp/t2.png').copy()]
sheet(o,4).resize((2000,500)).save('/tmp/arm_m2.png')
