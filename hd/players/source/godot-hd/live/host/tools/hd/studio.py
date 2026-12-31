"""Blender offline studio. World XY is the rink image, +Z points toward camera."""
import bpy
import numpy as np
from pathlib import Path
import math
import sys
from mathutils import Vector

cache = Path("tmp/models").resolve()
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
sc.cycles.samples = 4
sc.cycles.max_bounces = 0
sc.cycles.use_denoising = False
sc.render.film_transparent = True
sc.render.resolution_percentage = 100
sc.view_settings.view_transform = 'Standard'
sc.world = bpy.data.worlds.new("Arena")
sc.world.color = (.32,.35,.41)
bpy.ops.object.camera_add(location=(0,0,500))
cam = sc.camera = bpy.context.object
cam.data.type = 'ORTHO'
cam.data.clip_end = 2000

def sun(direction, energy):
    bpy.ops.object.light_add(type='SUN')
    obj = bpy.context.object
    obj.rotation_euler = Vector(direction).to_track_quat('Z','Y').to_euler()
    obj.data.energy = energy
    obj.data.angle = .12

sun((-.55,.85,1),3.1)
sun((1,.2,.3),1.25)
sun((-.3,-1,.1),.6)

def material(name, color, rough=.48):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get('Principled BSDF')
    b.inputs['Base Color'].default_value = (*color,1)
    b.inputs['Roughness'].default_value = rough
    return m

def render(path, w, h):
    sc.render.resolution_x, sc.render.resolution_y = w,h
    cam.data.ortho_scale = max(w,h)
    cam.location.xy = (w/2,-h/2)
    sc.render.filepath = str(cache/path)
    bpy.ops.render.render(write_still=True)

def poses():
    fabric = material('Neutral fabric',(.49,)*3)
    files = sorted(cache.glob('*.npz'),key=lambda f:int(f.stem))
    assert len(files)==856
    for start in range(0,len(files),40):
        target = f'light-{start}.png'
        coords,polys = [],[]
        count = 0
        layout = []
        for j,f in enumerate(files[start:start+40]):
            with np.load(f) as inp:
                z,valid = inp['arr_0'],inp['arr_1']
            h,w = z.shape
            x,y = (j%8)*384+4,(j//8)*384+4
            assert max(w,h)<=376
            layout.append((int(f.stem),x,y,w,h))
            yy,xx=np.where(valid[:-1,:-1])
            q=yy*w+xx
            used,ix=np.unique((q[:,None]+[0,w,w+1,1]).ravel(),return_inverse=True)
            coords.append(np.column_stack((used%w+x+.5,-(used//w+y+.5),z.ravel()[used])))
            polys.append(ix+count)
            count+=len(used)
        mesh = bpy.data.meshes.new("Uniforms")
        mesh.vertices.add(count)
        mesh.vertices.foreach_set('co',np.concatenate(coords).astype('f').ravel())
        loops=np.concatenate(polys).astype('i').ravel()
        mesh.loops.add(len(loops))
        mesh.loops.foreach_set('vertex_index',loops)
        mesh.polygons.add(len(loops)//4)
        mesh.polygons.foreach_set('loop_start',np.arange(0,len(loops),4,dtype='i'))
        mesh.polygons.foreach_set('use_smooth',np.ones(len(loops)//4,dtype=bool))
        mesh.update(calc_edges=True)
        obj = bpy.data.objects.new('Poses',mesh)
        sc.collection.objects.link(obj)
        mesh.materials.append(fabric)
        np.savetxt(cache/f'layout-{start}.txt',layout,fmt='%d')
        render(target,3072,1920)
        bpy.data.objects.remove(obj,do_unlink=True)
        bpy.data.meshes.remove(mesh)

if sys.argv[-1]=='poses':
    poses()

def equipment(collect=None):
    from mathutils import Euler
    ink = material('Graphite',(.007,.009,.017))
    leather = material('Leather',(.026,.034,.05))
    silver = material('Steel',(.5,.57,.65),.23)
    white = material('Enamel',(.91,.94,1),.29)
    dark = material('Black shell',(.016,.022,.035),.27)
    skin = material('Skin',(.9,.435,.21))
    beard = material('Stubble',(.39,.17,.086))
    mouth = material('Lip',(.17,.032,.018))
    red = material('Chicago',(.76,.013,.024),.3)
    orange = material('Philadelphia',(1,.15,.008),.3)
    gold = material('Gold',(1,.54,.04))
    def root(name):
        ob = bpy.data.objects.new(name,None)
        sc.collection.objects.link(ob)
        return ob
    def shape(mat,pos,size,edge=0,rot=(0,0,0)):
        if edge:
            bpy.ops.mesh.primitive_cube_add(size=2)
        else:
            bpy.ops.mesh.primitive_uv_sphere_add(segments=24,ring_count=16)
        o = bpy.context.object
        o.parent = parent
        o.location = pos
        o.rotation_euler = rot
        o.data.materials.append(mat)
        o.name = mat.name
        for v in o.data.vertices:
            v.co = [v.co[n]*size[n] for n in range(3)]
        if edge:
            mod=o.modifiers.new('Rolled edge','BEVEL')
            mod.width=edge
            mod.segments=4
            mod.harden_normals=True
        else:
            for p in o.data.polygons:
                p.use_smooth=True
    def tube(mat,width,*points):
        line=bpy.data.curves.new('Piping','CURVE')
        line.dimensions='3D'
        line.bevel_depth=width
        line.bevel_resolution=3
        spline=line.splines.new('POLY')
        spline.points.add(len(points)-1)
        for point,xyz in zip(spline.points,points):
            point.co=(*xyz,1)
        o=bpy.data.objects.new(mat.name,line)
        sc.collection.objects.link(o)
        o.parent=parent
        line.materials.append(mat)
    def place(row,angles):
        if collect is not None:
            collect.append(parent)
            return
        children=list(parent.children)
        for col,angle in enumerate(angles):
            base=parent if col==0 else root(parent.name)
            if col:
                for child in children:
                    ob=child.copy()
                    sc.collection.objects.link(ob)
                    ob.parent=base
            base.location=(col*128+64,-row*128-64,0)
            base.rotation_euler=Euler((.41,math.radians(angle),0),'YXZ')
    for row,shell in enumerate([white,dark,red,orange]):
        is_mask=row>=2
        parent=root(('Goalie' if is_mask else 'Skater')+' '+shell.name)
        shape(beard,(0,-11,2),(22,32,25))
        shape(material("Hair",(.039,.017,.011)),(0,-12,-11),(23,19,19))
        shape(ink,(0,-7,-23),(24,6,9),4)
        shape(skin,(0,-10,5),(21,26,24))
        shape(skin,(0,-33,14),(12,8,10))
        shape(skin,(0,-17,29),(4,7,5))
        shape(mouth,(0,-27,24),(8,2,2))
        shape(ink,(0,-28,24),(6,1.3,2))
        for s in (-1,1):
            shape(skin,(s*20,-13,1),(4,8,6))
            shape(white,(s*9,-11,26),(5,2.4,1.8))
            shape(ink,(s*8,-11,27),(2.3,2.5,2))
            shape(ink,(s*10,-8,26),(7,1.6,2),0,(0,0,s*.28))
            tube(ink,1.7,(s*23,-6,9),(s*18,-29,12),(s*10,-40,14),(0,-41,15))
        shape(ink,(0,10,0),(31,28,35))
        shape(shell,(0,14,-1),(32,28,36))
        shape(shell,(0,6,-5),(31,13,31),10)
        shape(shell,(0,4,25),(25,6,12),5)
        shape(ink,(0,0,35),(19,1,1))
        for s in (-1,1):
            shape(shell,(s*26,-3,1),(5,14,12),4)
            shape(ink,(s*31,-6,2),(1,5,4))
            shape(silver,(s*31,0,9),(1.6,2,2))
            for z in (-16,-10,-4):
                shape(ink,(s*30,14,z),(2,5,1.4))
            for x in (8,16):
                shape(shell,(s*x,20,-1),(3,23-x*.25,29))
                shape(ink,(s*x,38-x*.26,10),(1.6,2,6))
            shape(ink,(s*11,8,-35),(7,1.5,1))
        if is_mask:
            shape(dark,(0,-20,10),(27,27,26))
            shape(shell,(0,-39,19),(20,11,19),9)
            shape(white,(0,-2,-27),(22,26,9),8)
            for s in (-1,1):
                shape(shell,(s*23,-17,9),(7,25,17),6,(0,0,-s*.2))
                for y in (-10,7,21):
                    tube(ink,3,(s*25,y,-13),(s*17,y,-37),(0,y,-37))
                for j in range(3):
                    tube(gold if row==2 else white,1.7,(s*(4+j*5),9,36-j*2),
                         (s*(10+j*5),28-j*2,28-j*4),(s*(12+j*4),40-j*3,0))
                for x in (4,13,21):
                    tube(silver,1.25,(s*x,3,36-x*.2),(s*x,-15,43-x*.32),(s*x*.74,-36,40-x*.2))
            for y in (-4,-17,-25,-33):
                tube(silver,1.4,(-27,y,20),(-20,y,36),(0,y,43),(20,y,36),(27,y,20))
        place(row,[0,35,70,105,145,180])
    parent=root('Gauntlet')
    shape(ink,(0,-4,0),(34,31,26),14)
    for k in range(4):
        x=(k-1.5)*15
        shape(leather,(x,-13,24),(7,17,7),5)
        shape(leather,(x,6,24),(7,8,8),5)
        tube(silver,.75,(x-4,9,31),(x+3,9,31))
    shape(ink,(0,28,0),(37,14,29),7)
    shape(red,(0,25,29),(30,4,1),1)
    tube(white,1.3,(-32,33,29),(32,33,29))
    shape(leather,(-29,-4,15),(12,19,14))
    place(4,[0,55,115,180])
    parent=root('Boot')
    shape(ink,(0,8,-14),(20,31,23),9)
    shape(dark,(0,-8,6),(21,17,43),13)
    for y in range(5):
        z=32-y*5
        for s in (-1,1):
            tube(white,1.4,(-13,4+y*4,z),(13,4+y*4+s*4,z-4))
    for z in (-22,28):
        shape(white,(0,-31,z),(8,9,10),4)
    shape(silver,(0,-41,4),(3,4,47),3)
    tube(white,2,(0,-37,-39),(0,-37,45))
    place(5,[0,30,60,90,135,180])
    if collect is not None:
        return
    sc.cycles.samples=16
    render('gear.png',768,768)
    bpy.ops.wm.save_as_mainfile(filepath=str(cache/'equipment.blend'))

if sys.argv[-1]=='gear':
    equipment()
