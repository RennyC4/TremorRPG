"""No grass or loose stones inside the dungeon entrances (2026-12-27): clears their floor in the two baked masks, nothing else.
A full re-bake (tools/grass, tools/rocks) does the same. python dungeon_ground.py"""
import numpy as np
from PIL import Image
from paths import TEX
for f in('tremor_grass_mask.png','tremor_rocks_mask.png'):
    a=np.asarray(Image.open(TEX+f)).copy(); b=a.copy()
    for x0,y0,x1,y1 in((17360,-5560,17840,-4730),(-20940,-10540,-19740,-9810),(8380,-20560,9160,-19840),(-1500,23150,-1250,23410)):
        i=[int(round((q+32768)/32)) for q in(x0,y0,x1,y1)]; print(f,'was',a[i[1]:i[3],i[0]:i[2]].reshape(-1,3).max(0)); a[i[1]:i[3]+1,i[0]:i[2]+1,0]=0
    Image.fromarray(a).save(TEX+f); print('changed',int((a!=b).any(2).sum()))
