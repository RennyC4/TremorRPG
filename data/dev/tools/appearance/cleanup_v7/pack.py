from clean import *
def pack(g,tex,src,dst):
    d=open(src,'rb').read(); n=struct.unpack('<I',d[12:16])[0]; j=json.loads(d[20:20+n]); bo=20+n+8; blob=d[bo:]
    iv=j['images'][0]['bufferView']; f=io.BytesIO(); Image.fromarray((tex.clip(0,1)*255+.5).astype('u1')).save(f,'PNG',compress_level=9); img=f.getvalue(); parts=[]; off=0
    order=sorted(range(len(j['bufferViews'])),key=lambda i:j['bufferViews'][i].get('byteOffset',0))
    for i in order:
        v=j['bufferViews'][i]; q=img if i==iv else blob[v.get('byteOffset',0):v.get('byteOffset',0)+v['byteLength']]
        v['byteOffset']=off; v['byteLength']=len(q); q+=b'\0'*(-len(q)%4); parts.append(q); off+=len(q)
    j['images'][0]['mimeType']='image/png'; j['buffers'][0]['byteLength']=off; J=json.dumps(j,separators=(',',':')).encode(); J+=b' '*(-len(J)%4); B=b''.join(parts)
    open(dst,'wb').write(b'glTF'+struct.pack('<II',2,28+len(J)+len(B))+struct.pack('<I',len(J))+b'JSON'+J+struct.pack('<I',len(B))+b'BIN\0'+B)
if __name__=='__main__':
    import os; os.makedirs('/tmp/new',exist_ok=True)
    for g in sys.argv[1]:
        z=np.load(f'/tmp/w_{g}.npz'); pack(g,z['t'],D+f'models/player_{g}.glb',f'/tmp/new/player_{g}.glb'); Image.fromarray((z['m'].clip(0,1)*255+.5).astype('u1')).save(f'/tmp/new/tremor_body_mask_{g}.png')
