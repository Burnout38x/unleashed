"""blender -b --factory-startup -P look.py -- <glb> <out_prefix>: renders a source file as it came, side, front and rear, and prints its parts."""
import bpy,sys,math,os
from mathutils import Vector
glb,out=sys.argv[sys.argv.index('--')+1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
sc=bpy.context.scene; dg=bpy.context.evaluated_depsgraph_get()
ms=[o for o in bpy.data.objects if o.type=='MESH']
lo=Vector((1e9,)*3); hi=-lo
for o in ms:
    for c in o.bound_box:
        p=o.matrix_world@Vector(c); lo=Vector(map(min,lo,p)); hi=Vector(map(max,hi,p))
d=hi-lo; c=(lo+hi)/2; print('[look]',os.path.basename(glb),'size',[round(x,3) for x in d],'min',[round(x,3) for x in lo])
for o in sorted(ms,key=lambda o:-len(o.data.polygons)):
    bb=[o.matrix_world@Vector(q) for q in o.bound_box]; a=[min(p[i] for p in bb) for i in range(3)]; b=[max(p[i] for p in bb) for i in range(3)]
    print('[part] %-44s %7d %-30s x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f'%(o.name[:44],len(o.data.polygons),','.join(m.name for m in o.data.materials if m)[:30],*[v for i in range(3) for v in (a[i],b[i])]))
w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True
env=w.node_tree.nodes.new('ShaderNodeTexEnvironment'); env.image=bpy.data.images.load(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','..','..','card','sky.hdr'))
w.node_tree.links.new(env.outputs[0],next(n for n in w.node_tree.nodes if n.type=='BACKGROUND').inputs[0])
cam=bpy.data.objects.new('c',bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera=cam
sc.render.engine='CYCLES'; sc.cycles.samples=16; sc.cycles.use_denoising=True
try:
    pr=bpy.context.preferences.addons['cycles'].preferences; pr.compute_device_type='METAL'; pr.get_devices()
    for x in pr.devices: x.use=True
    sc.cycles.device='GPU'
except Exception as e: print(e)
sc.render.resolution_x,sc.render.resolution_y=800,450; r=d.length
cam.data.clip_start=r/1000; cam.data.clip_end=r*100
for n,v in {'a':(1,-1.25,.42),'b':(1,1.25,.5),'c':(1,0,.05) if d.y>d.x else (0,-1,.05)}.items():
    v=Vector(v).normalized(); cam.location=c+v*r*1.45; cam.data.lens=50; cam.rotation_euler=(-v).to_track_quat('-Z','Y').to_euler()
    sc.render.filepath=out+'_'+n+'.png'; bpy.ops.render.render(write_still=True)
