"""Signposts to the dungeons (2026-12-27), same boards as gen4.py. python dungeon_signs.py   prints the entities for decor.ent"""
import sys,os,re,math,numpy as np
H=os.path.dirname(os.path.abspath(__file__)); sys.path[:0]=[H,H+'/../maps']
import mdl
from PIL import Image,ImageDraw,ImageFont
from trace import terr
s=open(H+'/gen4.py').read(); FT=re.search(r"FT='([^']+)'",s+open(H+'/mdl.py').read()); FT=FT[1] if FT and os.path.exists(FT[1]) else '/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf'
wood=mdl.nz(1024,512,2,9,(1,14)); grain=mdl.nz(1024,512,6,10,(1,20)); exec(s[s.index('def signmodel'):s.index('# no signpost')])
D=H+'/../../../models/'
for x,y,n,t,lv,(tx,ty) in((15890,-1960,'crypt_n','The Drowned Crypt','Levels 20 - 28',(17600,-5700)),(16160,-5900,'crypt_w','The Drowned Crypt','Levels 20 - 28',(17600,-5700)),(-18760,-10010,'tomb','Tomb of the Sun King','Levels 33 - 41',(-19600,-10176))):
    a=math.degrees(math.atan2(ty-y,tx-x)); signmodel(D+f'sign_{n}.glb',[(t,a,False),(lv,a,True)]); print('{\n"classname" "misc_model"\n"model" "models/sign_%s.glb"\n"origin" "%d %d %d"\n"angles" "0 0 0"\n}'%(n,x,y,round(terr(x,y))))
