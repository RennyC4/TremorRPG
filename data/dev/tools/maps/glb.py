import json,struct,numpy as np,io
from PIL import Image
from paths import DATA
M=DATA+'/models/'
def load(n):
    d=open(M+n,'rb').read(); jl=struct.unpack_from('<I',d,12)[0]; j=json.loads(d[20:20+jl]); bo=20+jl+8; bn=d[bo:]
    CT={5120:'i1',5121:'u1',5122:'<i2',5123:'<u2',5125:'<u4',5126:'<f4'};NC={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}
    def acc(i):
        a=j['accessors'][i];v=j['bufferViews'][a['bufferView']];o=v.get('byteOffset',0)+a.get('byteOffset',0);n=NC[a['type']];dt=np.dtype(CT[a['componentType']]);st=v.get('byteStride',0) or dt.itemsize*n
        if st==dt.itemsize*n: r=np.frombuffer(bn,dt,a['count']*n,o).reshape(-1,n)
        else: r=np.stack([np.frombuffer(bn,dt,n,o+k*st) for k in range(a['count'])])
        return r
    def mat(nd):
        if 'matrix' in nd: return np.array(nd['matrix'],float).reshape(4,4).T
        m=np.eye(4); x,y,z,w=nd.get('rotation',[0,0,0,1]); R=np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
        m[:3,:3]=R*np.array(nd.get('scale',[1,1,1])); m[:3,3]=nd.get('translation',[0,0,0]); return m
    out=[]
    def rec(i,m):
        nd=j['nodes'][i]; m=m@mat(nd)
        if 'mesh' in nd:
            for p in j['meshes'][nd['mesh']]['primitives']:
                P=acc(p['attributes']['POSITION']).astype(float)
                if 'skin' in nd: mm=np.eye(4)
                else: mm=m
                P=P@mm[:3,:3].T+mm[:3,3]
                UV=acc(p['attributes']['TEXCOORD_0']).astype(float) if 'TEXCOORD_0' in p['attributes'] else np.zeros((len(P),2))
                I=acc(p['indices']).ravel() if 'indices' in p else np.arange(len(P)); im=None;col=(1,1,1,1)
                if 'material' in p:
                    b=j['materials'][p['material']].get('pbrMetallicRoughness',{}); col=b.get('baseColorFactor',col)
                    if 'baseColorTexture' in b:
                        t=j['images'][j['textures'][b['baseColorTexture']['index']]['source']]
                        if 'bufferView' in t: v=j['bufferViews'][t['bufferView']]; im=bn[v.get('byteOffset',0):][:v['byteLength']]
                out.append((P,UV,I,im,col))
        for c in nd.get('children',[]): rec(c,m)
    for r in j['scenes'][j.get('scene',0)]['nodes']: rec(r,np.eye(4))
    return out
if __name__=='__main__':
    import os
    for f in sorted(os.listdir(M)):
        if f.endswith('.glb'):
            o=load(f); P=np.concatenate([x[0] for x in o]); print(f,'min',P.min(0).round(2),'max',P.max(0).round(2),'tris',sum(len(x[2])//3 for x in o))
