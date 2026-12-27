"""Prints the blacksmithing table (dev/src/sh_smithing.qc) with what the materials and the item are worth, and fails if a recipe
would make gold: materials sold as they are must bring at least as much as the finished item.   python recipes.py"""
import os,re,sys
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../../')
def price(n): return float(re.search(r'^price=([\d.]+)',open(R+'data/itm/'+n.lower().replace(' ','')+'.txt',encoding='latin1').read(),re.M)[1])
ORE=['','Copper Ore','Iron Ore','Iron Ore','Mithril Ore','Sunstone Ore','Titan Ore']; WOOD=['','Lumber','Hardwood','Hardwood','Elderwood','Frostpine','Frostpine']; bad=0
for n,t,o,w,m in re.findall(r'\{"([^"]+)", (\d+), (\d+), (\d+), (\d+)\}',open(R+'dev/src/sh_smithing.qc').read()):
    t,o,w,m=int(t),int(o),int(w),int(m); a=o*price(ORE[t])+w*price(WOOD[t]); b=price(n)*m; bad+=a<b
    print(f'{n:20} {o:3} {ORE[t]:13} {w:3} {WOOD[t]:10} worth {a:6g}   item {b:6g}{"   <-- MAKES GOLD" if a<b else ""}')
sys.exit(bad>0)
