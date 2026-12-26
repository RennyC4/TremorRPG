import struct,numpy as np,re
from PIL import Image
from rend import Bsp
from paths import *
H=None
def terr(x,y):
    global H
    if H is None:
        a=np.asarray(Image.open(TEX+'tremor_grass_height.png').convert('RGB')).astype(float); H=(a[...,0]*256+a[...,1])/8-2048
    u=(x+32768)/64;v=(y+32768)/64;i=int(u);j=int(v);fu=u-i;fv=v-j
    i=min(max(i,0),H.shape[1]-2);j=min(max(j,0),H.shape[0]-2)
    return (H[j,i]*(1-fu)+H[j,i+1]*fu)*(1-fv)+(H[j+1,i]*(1-fu)+H[j+1,i+1]*fu)*fv
class Tr:
    def __init__(s,p):
        b=s.b=Bsp(p); d=b.d;L=b.L
        cd=np.dtype([('p','<i4'),('c','<i4' if b.two else '<i2',2)]); s.cl=np.frombuffer(d,cd,L[9][1]//cd.itemsize,L[9][0])
        nd=np.dtype([('p','<i4'),('c','<i4',2),('mm','<f4',6),('f','<i4',2)]) if b.two else np.dtype([('p','<i4'),('c','<i2',2),('mm','<i2',6),('f','<u2',2)])
        s.nd=np.frombuffer(d,nd,L[5][1]//nd.itemsize,L[5][0])
        ld=np.dtype([('ct','<i4'),('v','<i4'),('r','V%d'%(36 if b.two else 20))]); s.lf=np.frombuffer(d,ld,L[10][1]//ld.itemsize,L[10][0])
    def cont(s,p,hull=1,m=0):
        n=int(s.b.m[m]['h'][hull])
        T=s.cl if hull else s.nd
        lim=len(T)
        while n>=0:
            q=T[n]; pl=s.b.pl[q['p']]; c=int(q['c'][0 if float(np.dot(pl['n'],p))-pl['d']>=0 else 1])
            if not s.b.two and c>=lim and hull: c-=65536
            n=c
        return n if hull else int(s.lf[-1-n]['ct'])
    def floor(s,x,y,z0,z1,hull=1,st=2):
        z=z0
        while z>z1:
            if s.cont((x,y,z),hull)!=-1: return z+st
            z-=st
        return None
