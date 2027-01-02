#!/usr/bin/env python3
# compare.py live rebuilt : where two builds differ. Only dates and checksums should, when the source and the tools are the same.
import sys
a,b=(open(f,'rb').read() for f in sys.argv[1:3])
print('sizes',len(a),len(b))
g=[]
for i in range(min(len(a),len(b))):
    if a[i]!=b[i]:
        if g and i-g[-1][1]<24: g[-1][1]=i
        else: g.append([i,i])
print(len(g),'places differ')
for s,e in g[:60]:
    print(hex(s),e-s+1,a[max(0,s-12):e+8][:60],'|',b[max(0,s-12):e+8][:60])
