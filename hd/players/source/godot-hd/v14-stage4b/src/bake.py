"""Bake registered V14 sprites in Blender. Does not write to the HD project."""
import sys, os, math, json, time
from pathlib import Path
import bpy
import numpy as np
start = time.monotonic()
args = sys.argv[sys.argv.index('--')+1:]
root = Path(args[0]).resolve()
host = Path(os.environ["HD_ROOT"])
os.chdir(host)
sys.path[:0] = [str(root.parent/'native-hd-v14/src'),str(host/'tools/hd')]
import grip, lunge, hands, carry
# The imported rig also has a standalone CLI keyed on the last argument.
# Always select library mode, never the host project bake commands.
sys.argv.append("stage2_library")
import rig as R
art = root/'art'
refit = "--refit" in args
sc = R.sc
sc.render.image_settings.file_format='PNG'
sc.render.image_settings.color_mode='RGBA'
sc.render.image_settings.compression=28
sc.render.threads_mode='FIXED'
sc.render.threads=2 if args[1]=='base' else 4
sc.render.use_persistent_data=False
sc.cycles.max_bounces=0
sc.cycles.use_adaptive_sampling=False
sc.world.color=(.38,.415,.495)
for obj in sc.objects:
    if obj.type=='MESH':
        obj.hide_render=True
group=args[1]
rows=json.loads((root/'tmp/index.json').read_text())
data={k:v.pop('pose') for k,v in rows.items() if (group=='base' or not v['approved']) and v['bank']==group}
if group=='goalie':
    data={k:dict(v['pose'],goal=True) for k,v in rows.items() if v['bank']=='base' and
          (372<=v['frame']<=375 or 974<=v['frame']<=977)}
    assert len(data)==16
if group=='collision':
    sys.path.insert(0,str(root/'src'))
    import collision
    data={k:v['pose'] for k,v in rows.items() if v['bank']=='base' and v['frame'] in collision.POSES}
if group=='grip':
    sys.path.insert(0,str(root/'src'))
    import grip_front
    data={k:v['pose'] for k,v in rows.items() if v['bank']=='base' and v['frame'] in grip_front.FRAMES}
if group=='base':
    # Include the hand-position variants of the base frames as well.
    previous=root.parent/'native-hd-v14/tmp'
    poses=json.loads((previous/'poses.json').read_text())
    carry.extend(previous,poses,rows)
    data.update({k:v for k,v in poses.items() if '@' in k and v['bank']=='base'})
art=root/group if group=='grip' else art/group
art.mkdir(exist_ok=True)
book={}
margins={}
rest={i:R.poses[i] for i in (20,418)}
bounds=[
    [(86,10,285,287),(386,10,614,286),(667,10,925,288),(995,10,1225,284),(1326,10,1534,287)],
    [(84,310,292,600),(377,309,618,596),(663,309,928,597),(995,307,1234,597),(1321,311,1541,598)],
    [(75,619,281,941),(366,623,608,941),(668,619,919,938),(992,615,1237,927),(1326,620,1540,866)]]

def fabric(label,atlas,gain,rough,ambient=0):
    m=R.studio.material(label,(1,1,1),rough)
    ns=m.node_tree.nodes
    link=m.node_tree.links.new
    coord=ns.new('ShaderNodeAttribute')
    coord.attribute_name='PrintArt'
    tex=ns.new('ShaderNodeTexImage')
    tex.image=bpy.data.images.load(str(root.parent/'native-hd-v14/art'/(atlas+'.png')),check_existing=True)
    link(coord.outputs['Vector'],tex.inputs['Vector'])
    mix=ns.new('ShaderNodeMixRGB')
    mix.blend_type='MULTIPLY'
    mix.inputs[0].default_value=1
    mix.inputs[2].default_value=(*gain,1)
    link(tex.outputs['Color'],mix.inputs[1])
    surface=ns.get('Principled BSDF')
    link(mix.outputs[0],surface.inputs['Base Color'])
    if ambient:
        link(tex.outputs['Color'],surface.inputs['Emission Color'])
        surface.inputs['Emission Strength'].default_value=ambient
    surface.inputs['Specular IOR Level'].default_value=.28
    return m

keeper=fabric('Trap and cage','keeper',(.42,.42,.42),.34,.72)
head=fabric('Helmet and face','helmets',(.34,.34,.34),.35,.76)
jersey=fabric('Game knit','materials',(1.13,1.14,1.16),.69,.06)
orange=fabric('Orange knit','materials',(1.34,.83,.63),.64,.075)
nylon=fabric('Quilted pants','materials',(1.5,1.65,1.95),.48,.04)
leather=fabric('Leather pads','materials',(1.27,1.34,1.42),.34,.07)
pads=fabric('Piping','pads',(1.15,1.18,1.24),.59,.05)
maple=fabric('Shaft grain','pads',(1.05,.95,.92),.54)
def vertices(mesh):
    a=np.empty((len(mesh.vertices),3),dtype='f')
    mesh.vertices.foreach_get('co',a.ravel())
    return a

def normalized(points):
    return (points-points.min(0))/np.maximum(np.ptp(points,axis=0),.0001)

def unit(v):
    return v/max(np.linalg.norm(v),1e-6)

def build(goal):
    global arm, body, owned, local, first_vertex, original
    arm,body=R.build(goal)
    body.hide_render=True
    owned={k:np.asarray(v) for k,v in R.owned.items()}
    co=vertices(body.data)
    local={}
    for name,ids in owned.items():
        inverse=np.array(arm.data.bones[name].matrix_local.inverted())
        local[name]=co[ids] @ inverse[:3,:3].T+inverse[:3,3]
    loops=np.empty(len(body.data.loops),dtype='i')
    body.data.loops.foreach_get('vertex_index',loops)
    offsets=np.empty(len(body.data.polygons),dtype='i')
    body.data.polygons.foreach_get('loop_start',offsets)
    first_vertex=loops[offsets]
    original=np.empty(len(offsets),dtype='i')
    body.data.polygons.foreach_get('material_index',original)

def dress(mesh,p,team):
    co=vertices(mesh)
    hands.hold(co,p,owned,local,R)
    if group=="grip":
        grip_front.slide(co,owned,R.local_coords)
    # Constrain helmet scale around the neck through the native tall/narrow cels.
    ids=owned['Head']
    # Fit and print in helmet space through the roll.
    axes=p.get('head_axes')
    xy=co[ids,:2]
    if axes is not None:xy=xy @ axes
    extent=np.ptp(xy,axis=0)
    width=np.clip(extent[0],5.65,7.05)
    height=np.clip(extent[1],width*1.04,width*1.27)
    anchor=xy.min(0)+extent*[.5,.20]
    # Multipart skaters have a collapsed head in the legs-only pass.
    if extent.min()>1e-5:
        xy=anchor+(xy-anchor)*([width,height]/extent)
        co[ids,:2]=xy if axes is None else xy @ axes.T
    if p['goal']:
        hand=owned['Hand.R']
        g=co[hand]
        pivot=g.mean(0)
        co[hand]=pivot+(g-pivot)*[1.21,1.12,1.]
    art_uv=np.zeros_like(co)
    layer=np.full(len(co),-1,dtype='i')
    labels={m.name:j for j,m in enumerate(mesh.materials)}
    slots={}
    def index(m):
        if m not in slots:
            slots[m]=len(mesh.materials)
            mesh.materials.append(m)
        return slots[m]
    for part,ids in owned.items():
        kind=part.split('.')[0]
        u,v=normalized(local[part][:,:2]).T
        if kind=='Head':
            yaw=p['bones']['Head'][2]
            angle=math.atan2(math.sin(yaw),math.cos(yaw))
            face=int(round(abs(angle)*4/math.pi))
            x0,y0,x1,y1=bounds[2 if p['goal'] else team][face]
            u,v=normalized(xy).T
            if angle<0:
                u=1-u
            # Keep the brow below the crown from the high game camera.
            u=.5+(u-.5)*.945
            v=.5+(v-.5)*.925+.038*np.sin(math.pi*v)
            art_uv[ids,0]=(x0+(x1-x0)*u)/1619
            art_uv[ids,1]=1-(y1-(y1-y0)*v)/971
            layer[ids]=index(head)
            if p['goal'] and face<=2:
                art_uv[ids,0]=(.5 if face!=1 else 0)+.064+.372*u
                art_uv[ids,1]=(.5 if face==0 else 0)+.01+.48*v
                layer[ids]=index(keeper)
            continue
        if kind=='Shaft':
            u=.75+.21*local[part][:,0]; v=.018+.461*v
        elif kind=='Hand':
            if p['goal']:
                u=.515+.47*u; v=.515+.47*v
                if part=='Hand.L':
                    layer[ids]=index(pads)
                else:
                    u,v=normalized(co[ids,:2]).T
                    u=.008+.484*u; v=.51+.48*v
                    layer[ids]=index(keeper)
            else:
                u=.51+.48*u; v=.49-.48*v
        elif kind=='Shin' and p['goal']:
            u=.008+.48*u; v=.995-.49*v
            layer[ids]=index(pads)
        else:
            if kind in ('Thigh','Shin','UpperArm','Forearm'):
                v=1-v
            u=.01+.48*u; v=.51+.48*v
            if kind in ('Pelvis','Thigh'):
                v-=.5
        art_uv[ids,0]=u
        art_uv[ids,1]=v
    # Assign separate attributes to the rings bordering stripes and cuffs.
    indices=original.copy()
    for name,material,orange_cell in [
        ('Jersey',orange if team else jersey,team),
        ('Shoulders',jersey,False),('Hockey pants',nylon,False),
        ('Leather',leather,False),('Maple',maple,False)]:
        if name not in labels: continue
        choose=(original==labels[name]) & (layer[first_vertex]<0)
        indices[choose]=index(material)
        if orange_cell or name=='Jersey':
            # UVs on an evaluated ring are split by material.
            offsets=np.empty(len(mesh.polygons),dtype='i')
            mesh.polygons.foreach_get('loop_start',offsets)
            loops=np.empty(len(mesh.loops),dtype='i')
            mesh.loops.foreach_get('vertex_index',loops)
            vi=np.unique(loops[np.repeat(choose,np.diff(np.r_[offsets,len(loops)]))])
            if orange_cell:
                art_uv[vi,0]+=.5
            art_uv[vi,1]=.5+np.mod(art_uv[vi,1],.5)
    assign=layer[first_vertex]>=0
    indices[assign]=layer[first_vertex[assign]]
    mesh.polygons.foreach_set('material_index',indices)
    mesh.vertices.foreach_set('co',co.ravel())
    attr=mesh.attributes.new('PrintArt','FLOAT_VECTOR','POINT')
    attr.data.foreach_set('vector',art_uv.ravel())
    mesh.update()
    assert np.all(np.isfinite(co))
    return co

def goalie_pose(item,pose):
    # The low save wraps from 1071 back to 974. The original base bank
    # classifies those last four cels as skaters. Use the end of each
    # matching HD dive phase, registered at the original base pivot.
    frame=item['frame']
    if frame>=974:
        end=max((r['pose'] for r in rows.values() if r['frame']==frame
                 and r['bank']=='dive' and r['team']==item['team']),key=lambda p:p['tick'])
        assert end['goal'] and pose['size']==end['size']
        return dict(end,pad=pose['pad'])
    # Goalie-only door transitions have no intermediate poses.
    return dict(pose,goal=True,grips={'Hand.L':0.0})

def bake(key,x,y):
    item=rows[key]
    pose=data[key]
    if group=='goalie':pose=goalie_pose(item,pose)
    # Base strides share the V14 heel and toe offsets with their subframes.

    if group=='base' and item['frame'] in grip._SKATE:
        pose=dict(pose,bank='motion')
    p=lunge.correct(item['frame'],grip.fit(pose))
    if group=='collision':
        p=collision.pose(item['frame'],p)
    if group=='grip':
        p=grip_front.rest(p)
    i=p['pose_id']
    R.poses[i]=p
    R.pose(arm,i)
    bpy.context.view_layer.update()
    mesh=bpy.data.meshes.new_from_object(body.evaluated_get(R.deps))
    # Apply the same world-to-sprite projection as the in-between poses.
    # A legacy alpha box describes a crop, not the size of the skeleton.
    # Leave multipart legs in their individually registered source pass.
    if group in ('base','collision','grip','goalie') and p.get('review')!='fragment':
        R.poses[i]=dict(p,source=item['frame'])
    R.register(mesh,i)
    co=dress(mesh,p,item['team'])
    obj=bpy.data.objects.new(key,mesh)
    sc.collection.objects.link(obj)
    px,py=p['size'][2:]
    l,t=p['pad'][:2]
    obj.location=((x+l)/5+px,-(y+t)/5-py,0)
    w,h=item['rect'][2:]
    xy=co[:,:2]*[5,-5]+[l+5*px,t+5*py]
    over=np.r_[-xy.min(0),xy.max(0)-[w,h]]
    # Signed overscan trims transparent padding without moving the native pivot.
    margins[key]=(np.maximum(0,np.ceil(over+2)) if group=='motion' else np.ceil(over+3)).astype(int).tolist()
    return obj

def render(objs,n,w,h):
    sc.render.resolution_x=w
    sc.render.resolution_y=h
    R.studio.cam.data.ortho_scale=max(w,h)/5
    R.studio.cam.location.xy=(w/10,-h/10)
    for name in ('color','uv'):
        if name=='uv':
            for ob in objs:
                for j in range(len(ob.data.materials)):
                    ob.data.materials[j]=R.uv_pass
        sc.view_settings.view_transform='Raw' if name=='uv' else 'Standard'
        sc.cycles.samples=2 if name=='uv' else 16
        sc.render.filter_size=.45 if name=='uv' else 1.5
        sc.render.filepath=str(art/f'{name}{n}.png')
        bpy.ops.render.render(write_still=True)
    for ob in objs:
        mesh=ob.data
        bpy.data.objects.remove(ob,do_unlink=True)
        bpy.data.meshes.remove(mesh)
    print('page',n,len(objs),w,h,round(time.monotonic()-start,1),flush=True)

page=0
if group!='grip' and (art/'book.json').exists():
    book=json.loads((art/'book.json').read_text())
    margins=json.loads((art/'margins.json').read_text())
    page=max(r[0] for r in book.values())+1
for team,goal in [(0,False),(1,False),(0,True),(1,True)]:
    keys=[key for key,p in data.items() if p['goal']==goal and rows[key]['team']==team and
          (rows[key]['frame'] in grip._SKATE and len(p['grips'])==2 if refit else key not in book)]
    if not keys: continue
    keys.sort(key=lambda k:-rows[k]['rect'][3])
    R.poses.update(rest)
    build(goal)
    R.kit('14-1' if team else '3-0')
    batch=24 if goal else 36
    for offset in range(0,len(keys),batch):
        objects=[]
        x=y=width=height=5
        for key in keys[offset:offset+batch]:
            obj=bake(key,0,0)
            l,t,r,b=margins[key]
            w,h=map(int,rows[key]['rect'][2:])
            w+=l+r
            h+=t+b
            if x+w>1320:
                x,y=5,height
            obj.location.x+=(x+l)/5
            obj.location.y-=(y+t)/5
            objects.append(obj)
            book[key]=[page,x,y,w,h]
            x+=w+10
            width=max(width,x)
            height=max(height,y+h+10)
        render(objects,page,width,height)
        page+=1
        for label,record in [('margins',margins),('book',book)]:
            temp=art/(label+'.tmp')
            temp.write_text(json.dumps(record))
            temp.replace(art/(label+'.json'))
print('Finished',len(book),'cells',flush=True)
