"""World layout: every named feature in world coordinates."""
import numpy as np
from scipy.ndimage import distance_transform_edt as edt, gaussian_filter as gf, zoom
N=1024; DX=64.; OR=-32768.
XX,YY=np.meshgrid(OR+np.arange(N)*DX,OR+np.arange(N)*DX); XX=XX.astype(np.float32);YY=YY.astype(np.float32)
def noise(scale,seed,oct=4,gain=.5,ridge=False,n=N):
    """fractal value noise, scale = feature size in world units, -1..1"""
    rng=np.random.default_rng(seed); out=np.zeros((n,n),np.float32); a=1;tot=0
    for o in range(oct):
        s=scale/2**o/ DX; 
        if s<1.5: break
        k=int(np.ceil(n/s))+4; g=rng.uniform(-1,1,(k,k)).astype(np.float32)
        z=np.arange(n)/s; 
        from scipy.ndimage import map_coordinates as mc
        ox,oy=rng.uniform(0,1,2)
        gy,gx=np.meshgrid(z+1+oy,z+1+ox,indexing='ij'); v=mc(g,[gy,gx],order=3,mode='nearest')*1.4
        if ridge: v=1-2*np.abs(v)
        out+=a*v; tot+=a; a*=gain
    return out/tot
def seg(pts,closed=False,wob=None):
    """distance to polyline, param along 0..1"""
    P=np.array(pts,np.float32); 
    if closed: P=np.vstack([P,P[:1]])
    X,Y=(XX,YY) if wob is None else (XX+wob[0],YY+wob[1])
    best=np.full((N,N),1e9,np.float32); t=np.zeros((N,N),np.float32); L=np.r_[0,np.cumsum(np.hypot(*np.diff(P,axis=0).T))]
    for i in range(len(P)-1):
        a,b=P[i],P[i+1]; d=b-a; u=np.clip(((X-a[0])*d[0]+(Y-a[1])*d[1])/(d@d),0,1); q=np.hypot(X-a[0]-u*d[0],Y-a[1]-u*d[1])
        m=q<best; best[m]=q[m]; t[m]=((L[i]+u*(L[i+1]-L[i]))/L[-1])[m]
    return best,t
disc=lambda x,y,r:np.hypot(XX-x,YY-y)<r
def smooth(e0,e1,v): t=np.clip((v-e0)/(e1-e0),0,1); return t*t*(3-2*t)
# --- mountains: name, points, half width, uplift (relative), closed
RANGES=[
 ('Frostfall Peaks',[(3500,25800),(9000,26600),(16000,25900),(21500,24600),(24300,20500)],4300,1.0),
 ('Frost Divide',[(7500,21500),(8800,17800),(9300,14800)],2300,.75),
 ('East Spur',[(24500,18500),(24800,13500),(24600,9000)],2000,.62),
 ('Caldera',[(-10800,9400),(-11000,12500),(-8800,16000),(-4500,17800),(800,18000),(5200,16800),(7000,14600)],2500,.95),
 ('Caldera South',[(-9600,6600),(-6500,6300),(-3600,6500)],1700,.85),
 ('Caldera South East',[(1600,6700),(4600,7400),(6000,9300)],1900,.85),
 ('Crownspine',[(-20500,27200),(-13000,25800),(-5500,24200)],4000,.95),
 ('Highland Wall',[(-28000,27000),(-28800,20500),(-27600,15500),(-28300,11500)],2300,.6),
 ('Verdant Divide',[(-13800,20500),(-14000,16500)],1500,.45),
 ('The Anvil',[(-26500,3500),(-26800,-1500),(-25500,-6000)],3300,.8),
 ('Red Wall',[(-29000,-13500),(-26300,-21000),(-19000,-24600),(-11500,-22800)],2900,.72),
 ('Sunset Divide',[(-9600,200),(-10800,-3300)],1700,.6),
 ('Sunset Divide S',[(-11200,-8600),(-10200,-13500),(-8800,-17500)],1900,.65),
 ('Westwatch',[(-6200,900),(-6350,-2400)],1100,.55),
 ('Millback',[(-2700,-6100),(400,-5600),(1800,-4700)],1300,.5),
 ('Titan Spine',[(8800,-10800),(12300,-14500),(12600,-19800),(16500,-24300)],3900,1.0),
 ('Mire Hills',[(17800,-17200),(22000,-17800)],1900,.5),
 ('Heartwood Hills',[(7600,-1800),(10800,-4600)],2100,.5),
 ('Midlands',[(12300,6300),(13900,4600)],1700,.55),
 ('Eastwatch',[(24500,4600),(23400,1900)],1700,.5),
 ('Southmoor',[(-6500,-23000),(-4900,-18200)],1700,.45),
]
SUMMITS=[ # name,x,y,radius,uplift
 ('Rimefang',15600,25500,4300,1.35),('Hoarhorn',22300,22300,2900,1.05),('Greywatch',5200,25200,2700,.95),('Crown Peak',-9400,25000,3700,1.2),('Old Shepherd',-16500,26200,2700,.95),
 ('Calder Crest',6700,16100,2700,1.15),('Westrim',-10400,12700,2300,1.0),('The Titan',12500,-17400,4300,1.4),('Little Titan',15200,-23200,2700,1.0),('The Anvil',-26300,-2300,3300,1.05),
 ('Red Throne',-24300,-22000,3000,1.05),('Sunfall',-9900,-13000,2000,.8)]
# --- rivers: points, half width (world units), bed
RIVERS=[
 ('Longwater',[(17600,-100),(14800,1700),(11800,1900),(9000,3200),(6500,3700),(3500,4400)],330),
 ('Longwater West',[(-7200,3700),(-10500,4700),(-13500,5700),(-17500,6500),(-22500,8000),(-27000,8300),(-32000,9400)],340),
 ('Reach Mouth',[(20300,-300),(22300,-2500),(25200,-3300),(30000,-4200)],330),
 ('Caldera Run',[(3000,12000),(6200,12000),(8300,10600),(8900,7400),(8000,4700),(7600,3600)],280),
 ('Frostmelt',[(15900,11000),(13800,9600),(11300,9500),(8700,9300)],260),
 ('Elderbrook',[(-4200,1200),(-4250,-2600),(-4900,-6300),(-4000,-9200),(-2600,-13000),(300,-15600)],270),
 ('Mere Outflow',[(2700,-18300),(3600,-22000),(3000,-26000),(4200,-32000)],300),
 ('Pondlink',[(1700,700),(2300,2300),(2600,4000)],210),
 ('Mirewater',[(17300,-7800),(19900,-10200),(22800,-11900),(26000,-10900),(30000,-10500)],270),
 ('Sunscar Wash',[(-17500,6500),(-18600,3600),(-19800,1100)],260),
]
LAKES=[ # name,x,y,rx,ry
 ('Stillmere',1500,-17000,2700,2000),('Oasis of Dunewatch',-14900,-7700,760,600),('Hidden Oasis',-21700,-15600,900,700),
 ('North Oasis',-20000,700,700,620),('Mire Pool',22600,-12000,900,700),('Highland Tarn',-22300,17600,900,700)]
ICE=[('Lake Rime',17400,11300,1500,900),('Mirror Tarn',12300,19700,950,800)]
# --- discs where the old terrain stays exactly (settlements that were built onto it)
KEEP=[('town1',-2194,-2046,1950),('mill',-2142,-4028,900),('bridge1',-1125,3535,1000),('enter_dun1',-2096,8145,750),('camp',-6500,14600,1350),
 ('dunewatch',-17664,-10240,1750),('frosthaven',15104,14080,1750),('falls',19328,1024,1350)]
