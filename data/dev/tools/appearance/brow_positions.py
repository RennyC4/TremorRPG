import sys; sys.path[:0]=['/home/claude/tremorrpg/data/dev/tools/greaves','/home/claude/tremorrpg/data/dev/tools/tiers']
import numpy as np; from make_tiers import raster,glb_load,acc_f,acc_raw,tex_image
from PIL import Image
D='/home/claude/tremorrpg/data/models/'
for s in 'mf':
    j,b=glb_load(D+f'player_{s}.glb'); print(s,[(len(m['primitives'])) for m in j['meshes']],[im.get('mimeType') for im in j['images']],[im.get('uri') for im in j['images']])
    pr=j['meshes'][0]['primitives'][0]; at=pr['attributes']; P=acc_f(j,b,at['POSITION']); U=acc_f(j,b,at['TEXCOORD_0'])%1; F=acc_raw(j,b,pr['indices']).reshape(-1,3).astype(int); im=tex_image(j,b).convert('RGB'); W=im.size[0]; print(im.size)
    eye={'m':1.632,'f':1.578}[s]; k=(P[F][:,:,1].min(1)>eye-.03)&(P[F][:,:,2].max(1)>.0)&(P[F][:,:,1].max(1)<eye+.09); G=F[k]; T,B=raster(U,G,W); m=T>=0; pos=(P[G[T[m]]]*B[m][:,:,None]).sum(1); np.savez(f'/tmp/brow_{s}.npz',m=m,pos=pos); A=np.asarray(im).astype(float); lum=A[m]@[.3,.59,.11]
    for x0 in np.arange(.012,.075,.006):
        for sg in (1,-1):
            q=(np.abs(pos[:,0]*sg-x0)<.002)&(pos[:,1]>eye+.012)&(pos[:,1]<eye+.055)
            if q.sum()>5:
                y=pos[q,1]; l=lum[q]; d=l<np.median(l)*.62; print(s,sg,round(x0,3),q.sum(),'dark',d.sum(),(y[d].min().round(4),y[d].max().round(4),pos[q,2][d].mean().round(3)) if d.sum() else '',end=' | ')
    print()
