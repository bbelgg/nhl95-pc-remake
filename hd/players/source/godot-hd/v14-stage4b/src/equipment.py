"""Blender offline garment coordinates, sharing the unchanged V14 mesh evaluation."""
import sys, pathlib, ctypes as C,struct,zlib,subprocess
here=pathlib.Path(__file__).resolve().parent
src=(here/'bake.py').read_text()
# Reuse the production rig up to the point where it would run Cycles.
exec(compile(src[:src.index('def render(')],str(here/'bake.py'),'exec'))
sys.path.insert(0,str(here))
import collision,grip_front
lib=C.CDLL(str(root/'tmp/project.dylib'))
lib.project.restype=None
lib.project.argtypes=[C.c_int,C.c_int,C.c_void_p,C.c_void_p,C.c_void_p,C.c_int,C.c_void_p,C.c_void_p]
def chunk(t,b):
    return struct.pack('>I',len(b))+t+b+struct.pack('>I',zlib.crc32(t+b))
def write(path,a):
    h,w,_=a.shape
    raw=np.pad(a.reshape(h,w*3),((0,0),(1,0))).tobytes()
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>2I5B',w,h,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw,2))+chunk(b'IEND',b''))
def init(goal):
    global tri,attrs
    R.poses.update(rest)
    build(goal)
    mesh=body.data
    mesh.calc_loop_triangles()
    tri=np.empty((len(mesh.loop_triangles),3),dtype='i')
    mesh.loop_triangles.foreach_get('vertices',tri.ravel())
    attrs=np.zeros((len(mesh.vertices),3),dtype='f')
    for key,ids in owned.items():
        kind=key.split('.')[0]
        code={'Head':102,'Thigh':82,'Pelvis':82,'Hand':164,'Forearm':20,'Shin':189 if goal else 41}.get(kind,0)
        if not code:continue
        coords=normalized(local[key][:,:2])
        attrs[ids,:2]=coords*255
        attrs[ids,2]=code
def cell(key,wh,margin):
    obj=bake(key,0,0)
    mesh=obj.data
    a=vertices(mesh)
    a[:,0]=a[:,0]*5+obj.location.x*5+margin[0]
    a[:,1]=-a[:,1]*5-obj.location.y*5+margin[1]
    w,h=wh
    out=np.zeros((h,w,3),dtype='uint8')
    z=np.full((h,w),-1000,dtype='f')
    lib.project(w,h,a.ctypes.data,attrs.ctypes.data,tri.ctypes.data,len(tri),out.ctypes.data,z.ctypes.data)
    bpy.data.objects.remove(obj,do_unlink=True)
    bpy.data.meshes.remove(mesh)
    return out
for group in args[1:]:
    if group=='--':continue
    path=root/'art'/group
    if group=='grip':path=root/group
    if group=='approved':path=root.parent/'native-hd-v14/art'
    idx=json.loads((path/'book.json').read_text())
    margins_in=json.loads((path/'margins.json').read_text()) if (path/'margins.json').exists() else {}
    output=root/'materials'/group
    output.mkdir(exist_ok=True)
    mode=None
    for page in sorted(set(r[0] for r in idx.values())):
        dest=output/f'uv{page}.png'
        if dest.exists():continue
        labels=[k for k,r in idx.items() if r[0]==page and (group!='approved' or k.startswith('move-'))]
        if not labels:continue
        source=path/dest.name
        w,h=struct.unpack('>II',source.read_bytes()[16:24])
        pix=np.frombuffer(subprocess.check_output(['/opt/homebrew/bin/ffmpeg','-v','error','-i',str(source),'-pix_fmt','rgb24','-f','rawvideo','-']),dtype='uint8').reshape(h,w,3).copy()
        for key in labels:
            if key not in data:
                if key in rows and 'pose' in rows[key]: data[key]=rows[key]['pose']
                elif key in poses:data[key]=poses[key]
                else:print('Missing',key);continue
            goal=group=='goalie' or data[key]['goal']
            if goal!=mode:init(goal);mode=goal
            _,x,y,cw,ch=idx[key]
            mask=cell(key,(cw,ch),margins_in.get(key,[0]*4))
            sub=pix[y:y+ch,x:x+cw]
            valid=(sub[:,:,2]<8)&(mask[:,:,2]>0)
            sub[valid]=mask[valid]
        write(dest,pix)
        print('PROJECT',group,page,len(labels),round(time.monotonic()-start,1),flush=True)
