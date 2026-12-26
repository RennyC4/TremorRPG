"""how grassy the ground is painted at a world position (0..1), from the baked mask"""
import numpy as np; from PIL import Image; from paths import TEX
_m=None
def grass(x,y):
    global _m
    if _m is None: _m=np.asarray(Image.open(TEX+'tremor_grass_mask.png').convert('RGB'))[...,0]/255.
    return float(_m[int(min(2047,max(0,(y+32768)/32))),int(min(2047,max(0,(x+32768)/32)))])
