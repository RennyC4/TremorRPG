"""files.pkl + world.hmp -> world.pk3 / world2.pk3"""
import pickle,zipfile,sys
R='/home/claude/repo/r/data/'; F=pickle.load(open('/home/claude/terr/out/files.pkl','rb')); O='/home/claude/deliver/data/'
import os; HM='/home/claude/terr/out/world.hmp'; hmp=open(HM,'rb').read() if os.path.exists(HM) else zipfile.ZipFile(R+'world.pk3').read('maps/world.hmp')
for p in('world.pk3','world2.pk3'):
    with zipfile.ZipFile(O+p,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
        for n in zipfile.ZipFile(R+p).namelist(): z.writestr(n,hmp if n.endswith('.hmp') else F.pop(n))
    print(p,os.path.getsize(O+p))
assert not F,F.keys()
