from mapgeo import *
import collections,time
want=sys.argv[1:]
for n in sorted({p[0] for p in placements()}):
    if want and n not in want: continue
    t=time.time(); B,E,C=load(n); PLC=[p for p in placements() if p[0]==n]; bad=collections.Counter(); det=[]
    for _,o,a in PLC:
        for ci,c in enumerate(C):
            g=min((lambda W:(W[:,2]-np.maximum(terr(W[:,0],W[:,1]),-9999)).min())(xf(B[i]['V'],o,a)) for i in c)
            if g>1.5: bad[ci]+=1; det.append((round(float(g),1),ci))
    print(n,'brushes',len(B),'clusters',len(C),'placed',len(PLC),'floating cluster placements',len(det),round(time.time()-t))
    seen=set()
    if len(PLC)<=12:
        for g,ci in sorted(det,reverse=True)[:60]:
            c=C[ci]; V=np.concatenate([B[i]['V'] for i in c]); print('   gap',g,'n',len(c),'min',V.min(0).round(),'max',V.max(0).round(),collections.Counter(t for i in c for t in B[i]['tex']).most_common(2),B[c[0]]['kv'].get('classname'))
