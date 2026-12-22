"""python3 -I inspect_glb.py <file.glb> <out_dir>: what is inside, read as data only; writes its pictures to out_dir."""
import json,struct,sys,os
p,out=sys.argv[1:3]; b=open(p,'rb').read()
assert b[:4]==b'glTF'; n=struct.unpack('<I',b[12:16])[0]; j=json.loads(b[20:20+n]); bs=20+n+8
print('=====',os.path.basename(p),len(b)); print('asset',json.dumps(j['asset'].get('extras')))
print('external uris:',[x.get('uri','')[:60] for x in j.get('images',[])+j.get('buffers',[]) if x.get('uri')],'extensions',j.get('extensionsUsed'))
A=j['accessors']; tri={}
for m in j['meshes']:
    for q in m['primitives']:
        k=q.get('material'); tri[k]=tri.get(k,0)+A[q['indices']]['count']//3
for i,m in enumerate(j.get('materials',[])):
    pb=m.get('pbrMetallicRoughness',{}); t=lambda d:d.get('index') if d else None
    print('  mat',i,m.get('name'),'tris',tri.get(i,0),m.get('alphaMode','OPAQUE'),'col',[round(c,2) for c in pb.get('baseColorFactor',[1,1,1,1])],'m/r',round(pb.get('metallicFactor',1),2),round(pb.get('roughnessFactor',1),2),'tex',t(pb.get('baseColorTexture')),t(pb.get('metallicRoughnessTexture')),t(m.get('normalTexture')),t(m.get('emissiveTexture')),'emis',[round(c,2) for c in m.get('emissiveFactor',[0,0,0])])
print('nodes',len(j['nodes']),'meshes',len(j['meshes']),'tris',sum(tri.values()),'anims',len(j.get('animations',[])),'skins',len(j.get('skins',[])))
print('  names:',', '.join(sorted({x.get('name','') for x in j['nodes'] if x.get('name')}))[:1100])
os.makedirs(out,exist_ok=True)
for i,im in enumerate(j.get('images',[])):
    v=j['bufferViews'][im['bufferView']]; s=bs+v.get('byteOffset',0); e={'image/png':'png','image/jpeg':'jpg'}.get(im.get('mimeType'),'bin')
    open(f'{out}/{i:02d}.{e}','wb').write(b[s:s+v['byteLength']])
print('images',[(i,im.get('name'),im.get('mimeType')) for i,im in enumerate(j.get('images',[]))])
