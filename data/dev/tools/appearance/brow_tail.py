import sys; sys.path[:0]=['/home/claude/tremorrpg/data/dev/tools/greaves']
import numpy as np,io,json,struct
from make_greaves import glb_load,tex_image
from PIL import Image
p='/home/claude/tremorrpg/data/models/player_m.glb'; j,b=glb_load(p); im=tex_image(j,b); mode=im.mode; A=np.asarray(im.convert('RGBA')).astype(float); z=np.load('/tmp/brow_m.npz'); m,pos=z['m'],z['pos']; C=A[m]
rng=np.random.default_rng(1); hair=rng.uniform(.82,1.18,len(pos))
for sg in (1,-1):
    x=pos[:,0]*sg; u=np.clip((x-.040)/(.0685-.040),0,1); c=np.interp(x,[.040,.048,.055,.062,.0685],[1.6490,1.6496,1.6478,1.6442,1.6402]); h=.0029*(1-u**1.6)+.0004
    a=np.clip((h-np.abs(pos[:,1]-c))/.0011+.35,0,1)*np.clip((x-.040)/.006,0,1)*(x<.0690)*(pos[:,2]>.03)*np.clip((1.04-u)*4,0,1)*(.90+.1*np.sin(x*4200+pos[:,1]*2600))
    a=np.clip(a,0,.92)[:,None]; C[:,:3]=C[:,:3]*(1-a)+np.array([58,38,26])*hair[:,None]*a
A[m]=C; out=Image.fromarray(np.clip(A,0,255).astype('u1')).convert(mode); f=io.BytesIO(); out.save(f,'PNG'); new=f.getvalue()
raw=open(p,'rb').read(); l=struct.unpack('<I',raw[12:16])[0]; J=json.loads(raw[20:20+l]); B=raw[28+l:]; views=[B[v.get('byteOffset',0):v.get('byteOffset',0)+v['byteLength']] for v in J['bufferViews']]
t=J['materials'][J['meshes'][0]['primitives'][0]['material']]['pbrMetallicRoughness']['baseColorTexture']['index']; views[J['images'][J['textures'][t]['source']]['bufferView']]=new; o=bytearray()
for v,d in zip(J['bufferViews'],views): o+=b'\0'*(-len(o)%4); v['byteOffset'],v['byteLength']=len(o),len(d); o+=d
o+=b'\0'*(-len(o)%4); J['buffers'][0]['byteLength']=len(o); s=json.dumps(J,separators=(',',':')).encode(); s+=b' '*(-len(s)%4)
open(p,'wb').write(struct.pack('<4sII',b'glTF',2,28+len(s)+len(o))+struct.pack('<I4s',len(s),b'JSON')+s+struct.pack('<I4s',len(o),b'BIN\0')+o); print(len(raw),len(s)+len(o))
