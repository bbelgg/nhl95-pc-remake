"""Build articulated players and render evaluated armature poses with Cycles."""
import json
import math
import sys
from pathlib import Path
import bpy
import numpy as np
from mathutils import Matrix, Vector
sys.path.insert(0,str(Path(__file__).resolve().parent))
import studio
from skating import base_id, stride_id, SAMPLES

sc = studio.sc
out = Path('tmp/rig').resolve()
poses = {int(k):p for k,p in json.loads((out/'poses.json').read_text()).items()}
roots=[]
studio.equipment(roots)
bpy.context.view_layer.update()
deps=bpy.context.evaluated_depsgraph_get()
pieces=[]
helmet=studio.material('Helmet',(.9,.93,.97),.25)
mask=studio.material('Paint',(.74,.02,.03),.31)
for root in roots:
    part=[]
    for child in root.children:
        obj=child.evaluated_get(deps)
        mesh=obj.to_mesh()
        mesh.calc_loop_triangles()
        material=child.data.materials[0]
        if root==roots[0] and material.name=='Enamel' and max(child.dimensions)>17:
            material=helmet
        if root==roots[2] and material.name=='Chicago':
            material=mask
        part.append(([obj.matrix_world @ v.co for v in mesh.vertices],
                     [tuple(f.vertices) for f in mesh.loop_triangles],material))
        obj.to_mesh_clear()
    pieces.append(part)
for root in roots:
    for child in list(root.children):
        bpy.data.objects.remove(child,do_unlink=True)
    bpy.data.objects.remove(root,do_unlink=True)

def mat(name,rgb,rough=.52):
    return studio.material(name,tuple((v/255)**2.2 for v in rgb),rough)

cloth=mat('Jersey',(245,248,255))
stripe=mat('Stripe',(218,14,30))
yoke=mat('Shoulders',(245,248,255))
trim=mat('Trim',(20,23,29))
accent=mat('Pad piping',(214,22,32))
pad=mat('Pad leather',(230,224,208))
ink=mat('Stitch',(9,12,18))
pants=mat('Hockey pants',(38,44,55))
edge=mat('Binding',(78,85,96))
wood=mat('Maple',(232,153,65))
tape=mat('Stick tape',(30,33,38))

def kit(name):
    chi=name.startswith('3-')
    home=name.endswith('0')
    white=(248,250,255)
    black=(24,26,34)
    team=(220,17,30) if chi else (255,83,9)
    body=white if home else team
    contrast=team if home else white
    for m,c in [(cloth,body),(stripe,contrast),(yoke,body if chi else contrast),
                (accent,team),(mask,team),(helmet,white if home else black),(trim,black if home or not chi else white)]:
        m.node_tree.nodes.get('Principled BSDF').inputs['Base Color'].default_value=(
            *((v/255)**2.2 for v in c),1)

def parent(name):
    suffix=name[-2:] if '.' in name else ''
    key=name.split('.')[0]
    p={'Pelvis':None,'Spine':'Pelvis','Neck':'Spine','Head':'Neck',
       'Clavicle':'Spine','UpperArm':'Clavicle'+suffix,'Forearm':'UpperArm'+suffix,
       'Hand':'Forearm'+suffix,'Hip':'Pelvis','Thigh':'Hip'+suffix,
       'Shin':'Thigh'+suffix,'Skate':'Shin'+suffix,'Shaft':'Pelvis','Blade':'Shaft'}
    return p[key]

def transform(data,pivot):
    start,end=map(Vector,data[:2])
    d=end-start
    if len(data)==4:
        rot=(Matrix.Rotation(data[3],4,'Z') @
             Matrix.Rotation(math.asin(d.z/d.length),4,'X') @
             Matrix.Rotation(data[2],4,'Y'))
    elif len(data)==3:
        rot=Matrix.Rotation(math.atan2(d.z,d.y),4,'X') @ Matrix.Rotation(data[2],4,'Y')
    else:
        rot=d.to_track_quat('Y','Z').to_matrix().to_4x4()
    rot.translation=start-pivot
    return rot,d.length

def targets(i):
    w,h,x,y=poses[i]['size']
    row=poses[i]
    frames={k:transform(v,Vector((x,-y,0))) for k,v in row['bones'].items()}
    if ('source' in row or row.get('grip_rig')) and not row['goal']:
        a,b=map(Vector,row['bones']['Shaft'])
        for hand,frac in row['grips'].items():
            m,length=frames[hand]
            cuff=m.col[1].xyz
            across=(b-a).normalized()
            normal=across.cross(cuff).normalized()
            if frac>0:
                normal.negate()
            m.col[0].xyz=cuff.cross(normal)
            m.col[2].xyz=normal
    return frames

def build(goal):
    title='Goalie' if goal else 'Skater'
    rest=targets(418 if goal else 20)
    arm=bpy.data.armatures.new(title)
    rig=bpy.data.objects.new(title,arm)
    sc.collection.objects.link(rig)
    bpy.context.view_layer.objects.active=rig
    bpy.ops.object.mode_set(mode='EDIT')
    for key,(m,length) in rest.items():
        b=arm.edit_bones.new(key)
        b.head=m.translation
        b.tail=m @ Vector((0,length,0))
        b.align_roll(m.col[2].xyz)
        if parent(key):
            b.parent=arm.edit_bones[parent(key)]
        b.inherit_scale='NONE'
    bpy.ops.object.mode_set(mode='OBJECT')
    arm.display_type='STICK'
    verts,faces,indices,materials=[],[],[],[]
    weights={}
    def submit(v,f,material):
        if material not in materials:
            materials.append(material)
        start=len(verts)
        verts.extend(matrix @ Vector(p) for p in v)
        faces.extend(tuple(start+j for j in face) for face in f)
        indices.extend([materials.index(material)]*len(f))
    def lathe(rows,depth=.84,fold=.025,offset=(0,0,0),n=24):
        # Elliptical sections with a lightly gathered fabric surface.
        rings=[]
        for t,r,m in rows:
            ring=[]
            for j in range(n):
                theta=2*math.pi*j/n
                radius=r*(1+fold*(math.sin(theta*7+t*2)+.55*math.cos(theta*4-t*3)))
                ring.append((offset[0]+radius*math.cos(theta),offset[1]+t*length,
                             offset[2]+radius*depth*math.sin(theta)))
            if rings:
                submit(rings[-1]+ring,[(j,n+j,n+(j+1)%n,(j+1)%n) for j in range(n)],m)
            rings.append(ring)
        submit(rings[0],[tuple(range(n))],rows[0][2])
        submit(rings[-1],[tuple(reversed(range(n)))],rows[-1][2])
    def box(c,size,m):
        x,y,z=c
        w,h,d=size
        submit([(x+s*w,y+t*h,z+u*d) for u in (-1,1) for t in (-1,1) for s in (-1,1)],
               [(0,2,3,1),(4,5,7,6),(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6)],m)
    def gear(index,scale,offset=(0,0,0)):
        for v,f,m in pieces[index]:
            submit([p*scale+Vector(offset) for p in v],f,m)
    for name,(matrix,length) in rest.items():
        start=len(verts)
        part=name.split('.')[0]
        if part=='Head':
            gear(2 if goal else 0,.084 if goal else .083)
        elif part=='Neck':
            lathe([(-.2,1.65,ink),(.6,1.6,ink),(1,1.45,pad)])
        elif part=='Spine':
            lathe([(-.16,4.35,ink),(-.11,4.55,trim),(-.04,4.58,cloth),
                   (.045,4.48,stripe),(.10,4.5,trim),(.14,4.45,cloth),
                   (.2,4.3,cloth),(.36,4.1,cloth),(.47,4.26,cloth),
                   (.69,4.55,cloth),(.82,4.85,cloth),(.85,4.87,trim),
                   (.97,5.04,yoke),(1.05,4.88,yoke),(1.15,3.8,yoke),
                   (1.20,2.1,yoke),(1.24,1.8,ink)],.74,.043)
        elif part=='Pelvis':
            lathe([(-3,3.25,pants),(-2.2,4.18,pants),(-.45,4.4,pants),
                   (-.28,4.39,edge),(.25,4.15,ink)],.8)
        elif part=='UpperArm':
            lathe([(-.42,.85,yoke),(-.32,1.72,yoke),(-.1,2.26,yoke),
                   (.16,2.37,yoke),(.34,2.28,yoke),(.38,2.27,trim),
                   (.64,2.18,cloth),(.69,2.17,trim),(.83,2.16,stripe),
                   (.9,2.06,trim),(1.06,1.98,cloth),(1.29,1.2,cloth)],.97)
        elif part=='Forearm':
            lathe([(-.24,1.2,cloth),(-.04,2,cloth),(.2,2.04,cloth),
                   (.26,2,trim),(.41,2,stripe),(.48,2,trim),(.68,1.91,cloth),
                   (.8,1.82,cloth),(.86,1.88,ink),(1,1.54,ink)],.98)
        elif part=='Hand':
            if goal:
                if name.endswith('.L'):
                    box((0,0,1.9),(2.32,3.35,.4),ink)
                    box((0,0,2.3),(2.14,3.15,.22),pad)
                    for t in (-2.45,2.45):
                        box((0,t,2.54),(2.1,.29,.12),accent)
                else:
                    for q in range(-2,3):
                        box((q*.78,.9,2.02),(.31,1.15,.23),trim)
                lathe([(-2.9,1,ink),(-2.4,2.4,trim),(-1.9,2.7,pad),
                       (-1.6,2.8,accent),(.8,2.72,pad),(1.1,2.7,ink),
                       (1.45,2.56,accent),(2.6,1.85,pad)],.76)
            else:
                gear(4,.052)
        elif part=='Thigh':
            lathe([(-.33,1.4,pants),(-.12,2.28,pants),(.25,2.66,pants),
                   (.54,2.56,pants),(.68,2.47,pants),(.705,2.48,edge),
                   (.75,2.45,ink),(.81,2.1,cloth),(1.05,2.04,cloth),
                   (1.22,1.48,cloth)],.98)
        elif part=='Shin':
            if goal:
                rows=[(-.25,2.25,ink),(-.19,2.65,accent)]
                for t in (0,.18,.36,.83,1.06):
                    rows.extend([(t-.05,2.78,pad),(t-.02,2.66,pad),(t,2.62,trim)])
                rows.extend([(1.13,2.7,accent),(1.22,2.35,ink)])
                lathe(rows,.79,.01)
                for t in (0,.18,.36,.83):
                    box((0,t*length,2.05),(1.72,.1,.09),trim)
                for t in (-1,1):
                    box((t*1.86,.48*length,1.83),(.2,.6*length,.25),accent)
                for side in (-1,1):
                    lathe([(-.19,.4,accent),(1.14,.42,accent)],1,.01,(side*2.35,0,1.15))
            else:
                lathe([(-.26,1.12,cloth),(-.1,2.03,cloth),(.13,2.19,cloth),
                       (.30,2.05,cloth),(.36,2,trim),(.51,1.97,stripe),
                       (.57,1.92,trim),(.74,1.78,cloth),(.91,1.59,cloth),
                       (1,1.42,ink)],.97)
        elif part=='Skate':
            gear(5,.058,(0,-.7,.3))
        elif part=='Shaft':
            lathe([(-.14,.49,ink),(-.09,.47,tape),(.66,.38,wood),
                   (.69,.44,ink),(.72,.42,stripe),(1.01,.75 if goal else .4,wood)],1,0,n=8)
        elif part=='Blade':
            lathe([(-.08,.54,wood),(0,.91,tape),(.93,.93,tape),(1.09,.62,tape)],.42,0)
        if len(verts)>start:
            weights[name]=list(range(start,len(verts)))
    mesh=bpy.data.meshes.new(title+' uniform')
    mesh.from_pydata(verts,[],faces)
    for m in materials:
        mesh.materials.append(m)
    mesh.polygons.foreach_set('material_index',np.array(indices,dtype='i'))
    mesh.polygons.foreach_set('use_smooth',np.ones(len(faces),bool))
    mesh.update()
    body=bpy.data.objects.new(title+' body',mesh)
    sc.collection.objects.link(body)
    body.parent=rig
    for name,ids in weights.items():
        body.vertex_groups.new(name=name).add(ids,1,'REPLACE')
    body.modifiers.new('Skeleton','ARMATURE').object=rig
    global owned,local_coords
    owned=weights
    local_coords={}
    for key in ('Spine','UpperArm.L','UpperArm.R','Forearm.L','Forearm.R','Shaft'):
        m,length=rest[key]
        inv=m.inverted()
        coords=np.array([inv@verts[j] for j in owned[key]])
        coords[:,1]/=length
        local_coords[key]=coords
    return rig,body

def pose(rig,i,frame=None):
    world={}
    for name,(m,length) in targets(i).items():
        b=rig.pose.bones[name]
        m=m @ Matrix.Diagonal((1,length/b.bone.length,1,1))
        world[name]=m
        args={}
        if b.parent:
            args=dict(parent_matrix=world[b.parent.name],parent_matrix_local=b.parent.bone.matrix_local)
        b.matrix_basis=b.bone.convert_local_to_pose(m,b.bone.matrix_local,invert=True,**args)
        if frame is not None:
            for path in ('location','rotation_quaternion','scale'):
                b.keyframe_insert(data_path=path,frame=frame,group=name)
    return world

def uv_material():
    m=mat('Jersey coordinates',(255,255,255))
    nodes=m.node_tree.nodes
    links=m.node_tree.links
    src=nodes.new('ShaderNodeAttribute')
    src.attribute_name='Print'
    emit=nodes.new('ShaderNodeEmission')
    links.new(src.outputs['Color'],emit.inputs['Color'])
    links.new(emit.outputs[0],nodes.get('Material Output').inputs[0])
    return m

uv_pass=uv_material()


def register(mesh,i):
    # Work on the evaluated mesh before ray tracing. All coordinates in this
    # function are in the sprite's XY plane, in original game units.
    data=poses[i]
    w,h,x,y=data['size']
    verts=np.empty((len(mesh.vertices),3),dtype='f')
    mesh.vertices.foreach_get('co',verts.ravel())
    xy=verts[:,:2]
    xy[:,1]*=-1
    xy+=[x,y]
    def group(name):
        return np.asarray(owned[name])
    blade=group('Blade')
    shaft=group('Shaft')
    actor=np.ones(len(verts),bool)
    actor[blade]=actor[shaft]=False
    def fit(ids,box):
        low=xy[ids].min(0)
        size=np.maximum(np.ptp(xy[ids],axis=0),.001)
        scale=(np.array(box[2:])-box[:2])/size
        offset=box[:2]-low*scale
        if data.get('action') and ids is actor:
            # Leave space along the longer axis instead of stretching
            # a diving player to fill both dimensions. Anchor loaded edges.
            scale=np.minimum(scale,scale.min()*1.14)
            slack=np.array(box[2:])-box[:2]-size*scale
            offset=box[:2]-low*scale+slack*[.5,1 if data['action'] in ('edge','ready','draw','stride') else .5]
        if ids is actor and data.get('action')=='draw':
            # Preserve equipment size across narrow recovery frames. The
            # original tile and pivot are fixed, but its transparent
            # margin can accommodate the trailing runner.
            scale=np.minimum([.94,1.02],[w/size[0],(box[3]-box[1])/size[1]])
            center=(box[0]+box[2])*.5
            left=np.clip(center-size[0]*scale[0]*.5,0,max(0,w-size[0]*scale[0]))
            offset=np.array([left,box[3]-size[1]*scale[1]])-low*scale
        xy[ids]=xy[ids]*scale+offset
        return scale,offset
    if data.get('review')=='fragment':
        # These three tiles are just the legs of a multipart sprite.
        for key in owned:
            if key.split('.')[0] not in ('Pelvis','Thigh','Shin','Skate'):
                actor[group(key)]=False
        verts[~actor]=0
    if 'source' in data:
        scale=np.full(2,.94)
        offset=np.array([x,y])*(1-scale)
        xy[actor]=xy[actor]*scale+offset
    else:
        scale,offset=fit(actor,data['bounds'])
    if data.get('action')=='salute':
        # The raised stick has no ice contact to register.
        xy[blade]=xy[blade]*scale+offset
    elif data['blade']:
        bs,bo=fit(blade,data['blade'])
        l,t,r,b=data['blade']
        assert np.allclose(xy[blade].min(0),[l,t],atol=.001)
        assert np.allclose(xy[blade].max(0),[r,b],atol=.001)
    else:
        verts[blade]=0
    if data['shaft']:
        # Solve the shaft through the registered palm and tape heel.
        # Keep the second palm attached, blending its shift to zero
        # at the elbow so the sleeve remains continuous.
        start,end=np.array(data['bones']['Shaft'])*[1,-1,1]
        def body_point(p):
            return np.r_[p[:2]*scale+offset,p[2]]
        heel=body_point(end)
        if data['blade']:
            heel[:2]=end[:2]*bs+bo
            # The paddle crosses the pads in these saves. Pivot the
            # shaft about the blocker to keep the tape in front.
            source=data.get('source',base_id(i))
            if source in (429,460,472,995,1041) or (source==66 and 'source' not in data):
                dz=9. if source==66 else verts[actor,2].max()-verts[blade,2].min()+.2
                verts[blade,2]+=dz
                heel[2]+=dz
        first=min(data['grips'].values())
        top=(body_point(start+(end-start)*first)-first*heel)/(1-first)
        t=local_coords['Shaft'][:,1,None]
        verts[shaft]+=(1-t)*(top-start)+t*(heel-end)
        # Sample the centres of the two eight-sided end caps from
        # the deformed mesh, independently of the armature targets.
        cap0,cap1=verts[shaft[-16:]].reshape(2,8,3).mean(axis=1)
        for hand,f in data['grips'].items():
            palm=body_point(np.array(data['bones'][hand][0])*[1,-1,1])
            delta=top+f*(heel-top)-palm
            arm='Forearm'+hand[-2:]
            verts[group(hand)]+=delta
            verts[group(arm)]+=np.clip(local_coords[arm][:,1,None],0,1)*delta
            actual=cap0+(cap1-cap0)*((f+.14)/1.15)
            assert np.linalg.norm(actual-palm-delta)<.001, (i,hand,actual,palm+delta)
    else:
        verts[shaft]=0
    if 'source' in data:
        # Measure the actual evaluated mesh, including the corrected gloves.
        points=xy[actor | np.isin(np.arange(len(xy)), list(shaft) if data['shaft'] else [])]
        if data.get("blade") or data.get("action")=="salute":
            points=np.vstack((points,xy[blade]))
        lo=np.floor(points.min(0)*5-3).astype(int)
        hi=np.ceil(points.max(0)*5+3).astype(int)
        pad=np.maximum(0,[-lo[0],-lo[1],hi[0]-5*w,hi[1]-5*h])
        def bounds(k):
            a=xy[group(k)]*5
            return np.r_[a.min(0),a.max(0)].tolist()
        metrics[i]=dict(pad=pad.tolist(),scale=scale.tolist(),offset=offset.tolist(),
                        bounds={k:bounds(k) for k in ('Head','Pelvis','Hand.L','Hand.R','Skate.L','Skate.R','Blade')})
    xy-=[x,y]
    xy[:,1]*=-1
    mesh.vertices.foreach_set('co',verts.ravel())
    # Render a data pass with ink coordinates on the actual curved fabric.
    # All other parts, including the gloves and shaft, occlude the print.
    colors=np.zeros((len(verts),4),dtype='f')
    colors[:,3]=1
    for name in ('Spine','UpperArm.L','UpperArm.R'):
        ids=group(name)
        local=local_coords[name]
        angle=np.arctan2(local[:,0],local[:,2])
        if name=='Spine':
            yaw=data['bones']['Head'][2]
            turn=math.sin(yaw)*(.46 if data['facing']==1 else -.37)
            u=.5+(angle-turn)/1.44
            v=.5-(local[:,1]-.57)/.69
            code=1
        else:
            u=.5+angle/1.76
            v=.5-(local[:,1]-.12)/.65
            code=.51
        colors[ids,0]=.5+(u-.5)*.30
        colors[ids,1]=.5+(v-.5)*.30
        colors[ids,2]=code
    colors[blade,2]=.23
    attr=mesh.color_attributes.new(name='Print',type='FLOAT_COLOR',domain='POINT')
    attr.data.foreach_set('color',colors.ravel())
    mesh.update()

def trophy(i):
    # The celebration frames have silverware above the gloves. Model
    # its silhouette separately so it never registers as tape or a cuff.
    w,h,x,y=poses[i]['size']
    a,b={
        216:((3,4),(20,4)),217:((5,3),(18,9)),218:((6,7),(13,3)),
        219:((5,9),(19,3)),220:((2,4),(19,4)),221:((4,4),(17,10)),
        222:((5,3),(12,7)),223:((5,10),(19,4)),358:((6,2),(6,20)),
    }[i]
    start=Vector((a[0]-x,y-a[1],3))
    axis=Vector((b[0]-a[0],a[1]-b[1],0))
    normal=Vector((-axis.y,axis.x,0)).normalized()
    verts,faces=[],[]
    for t,r in [(0,2.4),(.05,2.55),(.12,1.8),(.16,1.25),(.25,1.2),(.27,1.8),
                (.31,1.8),(.33,1.55),(.43,1.6),(.45,2.55),(.96,3.2),(1,3.15)]:
        n=len(verts)
        for j in range(24):
            phi=math.tau*j/24
            verts.append(start+t*axis+r*(math.cos(phi)*normal+Vector((0,0,math.sin(phi)))))
            if n:
                k=(j+1)%24
                faces.append((n-24+j,n-24+k,n+k,n+j))
    mesh=bpy.data.meshes.new('Cup')
    mesh.from_pydata(verts,[],faces+[tuple(range(24)),tuple(range(n,n+24))])
    mesh.materials.append(silver)
    prop=bpy.data.objects.new('Cup',mesh)
    sc.collection.objects.link(prop)
    return prop

silver=mat('Silver',(190,197,208),.26)

def render(ids,body,rig,name):
    objects=[]
    for j,i in enumerate(ids):
        expected=pose(rig,i)
        bpy.context.view_layer.update()
        for key,m in expected.items():
            error=(rig.pose.bones[key].head-m.translation).length
            if error>.001:
                raise ValueError((i,key,error))
        evaluated=body.evaluated_get(deps)
        mesh=bpy.data.meshes.new_from_object(evaluated)
        register(mesh,i)
        obj=bpy.data.objects.new(str(i),mesh)
        sc.collection.objects.link(obj)
        x,y=poses[i]['size'][2:4]
        obj.location=(j%4*88+6+x,-(j//4*88+6+y),0)
        if 'source' in poses[i]:
            obj.location=(j%4*88+44,-(j//4*88+44+(20 if mode=="celebrate" else 0)),0)
        objects.append(obj)
        if poses[i].get('review')=='cup':
            prop=trophy(i)
            prop.location=obj.location
            objects.append(prop)
    body.hide_render=True
    studio.cache=out
    styles=['3-0','14-1','14-0','3-1']
    if mode=='proof':
        styles=['3-0' if poses[ids[0]]['goal'] else '14-1']
    for style in styles:
        kit(style)
        draw(name,style)
    for ob in objects:
        for index in range(len(ob.data.materials)):
            ob.data.materials[index]=uv_pass
    sc.view_settings.view_transform='Raw'
    sc.cycles.samples=2
    sc.render.filter_size=.45
    draw(name,'uv')
    sc.render.filter_size=1.5
    sc.view_settings.view_transform='Standard'
    sc.cycles.samples=8
    body.hide_render=False
    for ob in objects:
        mesh=ob.data
        bpy.data.objects.remove(ob,do_unlink=True)
        bpy.data.meshes.remove(mesh)

def draw(name,style):
    sc.render.resolution_x=sc.render.resolution_y=1760
    studio.cam.data.ortho_scale=352
    studio.cam.location.xy=(176,-176)
    sc.render.filepath=str(out/f'{name}-{style}.png')
    bpy.ops.render.render(write_still=True)

def crest(rig):
    # Jersey decals in the editable Blender file. Godot draws its own
    # non-mirrored badge after it knows the team and the live shirt number.
    bone=rig.data.bones['Spine']
    vertices=[]
    uv=[]
    for j in range(9):
        for k in range(13):
            x=(k/12-.5)*4.45
            y=(.53+(j/8-.5)*.51)*bone.length
            z=3.63-.081*x*x
            vertices.append(bone.matrix_local@Vector((x,y,z)))
            uv.append((k/12,j/8))
    faces=[(q,q+1,q+14,q+13) for j in range(8) for q in range(j*13,j*13+12)]
    mesh=bpy.data.meshes.new('Chest embroidery')
    mesh.from_pydata(vertices,[],faces)
    layer=mesh.uv_layers.new()
    for loop in mesh.loops:
        layer.data[loop.index].uv=uv[loop.vertex_index]
    obj=bpy.data.objects.new(rig.name+' badge',mesh)
    sc.collection.objects.link(obj)
    obj.parent=rig
    obj.vertex_groups.new(name='Spine').add(list(range(len(vertices))),1,'REPLACE')
    obj.modifiers.new('Follow jersey','ARMATURE').object=rig
    m=mat(rig.name+' crest',(255,255,255))
    mesh.materials.append(m)
    tree=m.node_tree
    tex=tree.nodes.new('ShaderNodeTexImage')
    bsdf=tree.nodes.get('Principled BSDF')
    tree.links.new(tex.outputs['Color'],bsdf.inputs['Base Color'])
    tree.links.new(tex.outputs['Alpha'],bsdf.inputs['Alpha'])
    return obj,tex

badges=[]
sc.cycles.samples=8
mode=sys.argv[-1]
base_ids=list(poses)
if mode=='animate':
    spec=json.loads(Path('tmp/rush/bank/motion.json').read_text())
    poses.update({int(k):p for k,p in spec['rows'].items() if int(k)>=2000})
metrics={}
if mode in ('proof','bank','celebrate','release','keeper','cover','set_turn','dive','dive_return','dive_side'):
    out=Path({'release':'tmp/release','keeper':'tmp/save','cover':'tmp/save','set_turn':'tmp/save','dive':'tmp/dive','dive_return':'tmp/dive','dive_side':'tmp/dive'}.get(mode,'tmp/rush'),mode).resolve()
    spec=json.loads((out/'motion.json').read_text())
    motion={int(k):v for k,v in spec['rows'].items()}
    poses.update(motion)
for goal in (False,True):
    rig,body=build(goal)
    if mode in ('proof','bank','celebrate','release','keeper','cover','set_turn','dive','dive_return','dive_side'):
        keys=[i for i in motion if poses[i]['goal']==goal]
        for start in range(0,len(keys),16):
            chunk=keys[start:start+16]
            name=f'move-{int(goal)}-{start}'
            path=out/f'{name}.json'
            path.unlink(missing_ok=True)
            render(chunk,body,rig,name)
            path.write_text(json.dumps(dict(generation=spec['generation'],ids=chunk,
                                           metrics={k:metrics[k] for k in chunk})))
        body.hide_render=True
        continue
    ids=[i for i in base_ids if poses[i]['goal']==goal]
    if mode=='sample':
        ids=[406,407,408,409,410,411,412,418,423,434,440,484,511,546,978,1001] if goal else [0,16,20,35,56,83,84,85,91,92,93,127,128,129,139,598]
    if mode in ('sample','all','refresh'):
        for start in range(0,len(ids),16):
            if mode=='refresh' and not set(ids[start:start+16]).intersection(map(int,sys.argv[sys.argv.index('--')+1:-1])):
                continue
            chunk=ids[start:start+16]
            prefix='sample' if mode=='sample' else 'all'
            name=f'{prefix}-{int(goal)}-{start}'
            (out/f'{name}.json').write_text(json.dumps(chunk))
            render(chunk,body,rig,name)
    body.hide_render=True
    if mode=='animate':
        body.hide_render=False
        rig.location=(-18 if not goal else 18,0,0)
        rig.hide_set(True)
        badge,tex=crest(rig)
        badges.append(tex)
        rig['Source frames']='Frame 101 + sprite ID. Frames 1-44 are a looping motion preview.'
        # Match each live tick in the 44-tick skating loop.
        if goal:
            keys=[(1,6094)]+[(j+2,stride_id(472,j)) for j in range(1,6)]
            keys += [(j+36,stride_id(409,j)) for j in range(1,6)]
        else:
            # Negative IDs are local aliases for the HD tick-zero keys.
            for i in range(16,20):
                poses[-i]=spec['rows'][str(i)]
            keys=[(1+j*11+tick, stride_id(i,tick) if tick else -i)
                  for j,i in enumerate(range(16,20)) for tick in range(SAMPLES+1)]
        keys += [(i+101,i) for i in ids if poses[i]['visible']]
        for frame,i in keys:
            pose(rig,i,frame)
            badge.hide_render=badge.hide_viewport=abs(poses[i]['bones']['Head'][2])>1.3
            badge.keyframe_insert(data_path='hide_render',frame=frame)
            badge.keyframe_insert(data_path='hide_viewport',frame=frame)
        action=rig.animation_data.action
        action.name=rig.name+' | Source poses'
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for k in curve.keyframe_points:
                            k.interpolation='CONSTANT'
        print('Keyed',rig.name,len(ids),flush=True)

if mode=='animate':
    sc.frame_start=1
    sc.frame_end=max(base_ids)+101
    sc.frame_preview_start=1
    sc.frame_preview_end=44
    sc.use_preview_range=True
    sc.render.fps=60
    sc.timeline_markers.new('Skating / saves',frame=1)
    sc.timeline_markers.new('Sprite 0',frame=101)
    sc.timeline_markers.new('Sprite 406',frame=507)
    sc.frame_set(1)
    sc.render.resolution_x=1440
    sc.render.resolution_y=900
    studio.cam.location.xy=(0,8)
    studio.cam.data.ortho_scale=77
    sc.cycles.samples=24
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            area.spaces.active.region_3d.view_perspective='CAMERA'
            area.spaces.active.shading.type='MATERIAL'
            area.spaces.active.overlay.show_overlays=False
    for style in ['3-0','14-1','14-0','3-1']:
        kit(style)
        image=bpy.data.images.load(str(Path('assets/hd/crest-'+style.split('-')[0]+'.png').resolve()),check_existing=True)
        if not image.packed_file:
            image.pack()
        for tex in badges:
            tex.image=image
        for m in bpy.data.materials:
            if m.node_tree and (node:=m.node_tree.nodes.get('Principled BSDF')):
                m.diffuse_color=node.inputs['Base Color'].default_value
        sc.render.filepath=str(out/f'preview-{style}.png')
        bpy.ops.wm.save_as_mainfile(filepath=str(out/f'Players-{style}.blend'),compress=True)
        if style in ('3-0','14-1'):
            bpy.ops.render.render(write_still=True)
