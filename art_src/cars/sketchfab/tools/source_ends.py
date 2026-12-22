import bpy,sys,mathutils,math
a=sys.argv[sys.argv.index('--')+1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a[0])
pts=[o.matrix_world@mathutils.Vector(c) for o in bpy.data.objects if o.type=='MESH' for c in o.bound_box]
lo=[min(p[i] for p in pts) for i in range(3)]; hi=[max(p[i] for p in pts) for i in range(3)]
print('BOX',lo,hi)
c=mathutils.Vector([(l+h)/2 for l,h in zip(lo,hi)]); L=max(h-l for l,h in zip(lo,hi))
long=0 if hi[0]-lo[0]>hi[1]-lo[1] else 1
sc=bpy.context.scene; sc.render.engine='BLENDER_WORKBENCH'; sc.display.shading.light='STUDIO'; sc.display.shading.color_type='MATERIAL'; sc.display.shading.show_cavity=True
sc.render.resolution_x=1200; sc.render.resolution_y=700
cam=bpy.data.objects.new('c',bpy.data.cameras.new('c')); sc.collection.objects.link(cam); sc.camera=cam
cam.data.type='ORTHO'; cam.data.ortho_scale=(hi[1-long]-lo[1-long])*1.05; cam.data.clip_end=L*10; cam.data.clip_start=L/1000
for k,s in enumerate((1,-1)):
    d=mathutils.Vector((0,0,0)); d[long]=s
    cam.location=c+d*L*2; cam.rotation_euler=(-d).to_track_quat('-Z','Z').to_euler()
    sc.render.filepath=f"{a[1]}_{k}.png"; bpy.ops.render.render(write_still=True)
