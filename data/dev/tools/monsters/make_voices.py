#!/usr/bin/env python3
"""Second attack / death clip and two quiet idle clips for every monster voice set, cut and re-pitched from that
set's own recordings (see CREDITS.txt). python3 make_voices.py <sound/monsters dir>. Existing files are kept."""
import os, sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import resample, butter, sosfilt
SR=44100
def load(p):
    r,x=wavfile.read(p); x=x.astype(float)/32768; x=x.mean(1) if x.ndim>1 else x
    x=x if r==SR else resample(x,int(len(x)*SR/r)); a=np.abs(x); k=np.nonzero(a>a.max()*.02)[0]; return x[k[0]:k[-1]+1]
def pitch(x,f): return resample(x,max(64,int(len(x)/f)))
def lp(x,f): return sosfilt(butter(2,f/(SR/2),output='sos'),x)
def hp(x,f): return sosfilt(butter(2,f/(SR/2),'high',output='sos'),x)
def fade(x,a=.004,b=.06):
    x=x.copy(); i=min(int(a*SR),len(x)//4); o=min(int(b*SR),len(x)//2); x[:i]*=np.linspace(0,1,i); x[-o:]*=np.linspace(1,0,o)**1.5; return x
def lay(*L):
    n=max(int(d*SR)+len(x) for x,g,d in L); y=np.zeros(n)
    for x,g,d in L: k=int(d*SR); y[k:k+len(x)]+=x*g
    return y
rms=lambda x: np.sqrt((x**2).mean())
def save(p,x,ref,g=1.):
    if os.path.exists(p): return 0
    x=fade(x); x=x*rms(ref)/(rms(x)+1e-9)*g; x*=min(1,.95/np.abs(x).max()); wavfile.write(p,SR,(x*32767).astype('<i2')); return 1
def main(d):
    n=0; sets=['','goblin_','goblin_chief_']+[x+'_' for x in 'bandit_leader frost_goblin mire_goblin highland_goblin marauder raider warden zombie drowned_zombie skeleton skeleton_captain wolf highland_wolf spider reach_spider'.split()]
    for i,s in enumerate(sets):
        g=lambda e: load(f'{d}/{s}{e}.wav')
        a,p,k,v=g('attack1'),g('pain1'),g('death1'),g('sight1'); f=1+((i*7)%5-2)*.012
        if s=='goblin_chief_': n+=save(f'{d}/{s}sight2.wav',lay((pitch(v,.88),1,0),(pitch(a,.8),.35,.05)),v); n+=save(f'{d}/{s}pain2.wav',pitch(p,1.1),p)
        p2=g('pain2'); v2=g('sight2')
        n+=save(f'{d}/{s}attack2.wav',lay((pitch(a,.90*f),1,0),(hp(pitch(p2,1.12),500),.30,.03)),a)
        n+=save(f'{d}/{s}death2.wav',lay((pitch(p,.92*f),.9,0),(pitch(k,.87*f),1,min(.16,len(p)/SR*.4))),k)
        x=pitch(v2,.80*f)[:int(1.5*SR)]; n+=save(f'{d}/{s}idle1.wav',lp(fade(x,.03,.4),2600),v,.75)
        x=pitch(p,.70*f)[:int(1.1*SR)]; y=pitch(a,.72)[:int(.9*SR)]; n+=save(f'{d}/{s}idle2.wav',lp(lay((fade(x,.02,.3),1,0),(fade(y,.03,.3),.6,.34)),2200),v,.7)
    print(n,'clips written')
if __name__=='__main__': main(sys.argv[1])
