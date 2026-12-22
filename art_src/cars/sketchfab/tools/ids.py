"""blender -b --factory-startup -P ids.py -- <glb> <out.png> <view a|b> <name,name,...>: one small picture per named part, the part in red, the rest pale."""
import bpy,sys,os,math
from mathutils import Vector
import numpy as np
glb,out,view,names=sys.argv[sys.argv.index('--')+1:][:4]; names=names.split(',')
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=glb)
sc=bpy.context.scene; ms=[o for o in bpy.data.objects if o.type=='MESH']
def mat(n,c,a):
    m=bpy.data.materials.new(n); m.use_nodes=True; nt=m.node_tree; nt.nodes.clear(); o=nt.nodes.new('ShaderNodeOutputMaterial'); d=nt.nodes.new('ShaderNodeBsdfDiffuse'); d.inputs[0].default_value=(*c,1); t=nt.nodes.new('ShaderNodeBsdfTransparent'); x=nt.nodes.new('ShaderNodeMixShader'); x.inputs[0].default_value=a; nt.links.new(t.outputs[0],x.inputs[1]); nt.links.new(d.outputs[0],x.inputs[2]); nt.links.new(x.outputs[0],o.inputs[0]); return m
red=mat('r',(1,.03,.02),1); pale=mat('p',(.5,.55,.6),.10)
lo=Vector((1e9,)*3); hi=-lo
for o in ms:
    a=np.empty(len(o.data.vertices)*3,np.float32); o.data.vertices.foreach_get('co',a)
    for q in a.reshape(-1,3)[::max(1,len(a)//1200)]:
        p=o.matrix_world@Vector(q.tolist()); lo=Vector(map(min,lo,p)); hi=Vector(map(max,hi,p))
c=(lo+hi)/2; r=(hi-lo).length
w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; next(n for n in w.node_tree.nodes if n.type=='BACKGROUND').inputs[0].default_value=(1,1,1,1)
cam=bpy.data.objects.new('c',bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera=cam; cam.data.clip_end=r*100; cam.data.clip_start=r/1000
v=Vector({'a':(1,-1.25,.5),'b':(1,1.25,.5),'s':(1,0,0),'t':(0.01,0,1)}[view]).normalized(); cam.location=c+v*r*1.4; cam.data.lens=52; cam.rotation_euler=(-v).to_track_quat('-Z','Y').to_euler()
sc.render.engine='CYCLES'; sc.cycles.samples=6; sc.cycles.use_denoising=False; sc.cycles.transparent_max_bounces=32
pr=bpy.context.preferences.addons['cycles'].preferences; pr.compute_device_type='METAL'; pr.get_devices()
for x in pr.devices: x.use=True
sc.cycles.device='GPU'; sc.render.resolution_x,sc.render.resolution_y=480,270
def setm(o,m): 
    o.data.materials.clear(); o.data.materials.append(m)
for o in ms: setm(o,pale)
d=out+'_d'; os.makedirs(d,exist_ok=True)
for i,n in enumerate(names):
    g=[o for o in ms if o.name in n.split('+')]
    for o in g: setm(o,red)
    sc.render.filepath='%s/%02d.png'%(d,i); bpy.ops.render.render(write_still=True)
    for o in g: setm(o,pale)
