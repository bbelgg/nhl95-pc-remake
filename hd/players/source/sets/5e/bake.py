"""Re-pose the registered 3D player. Render only skating cels used by the preview."""
import ctypes as C,struct,zlib,subprocess
import sys, math, json,copy
from pathlib import Path
work=Path(__file__).resolve().parent
out=work/"final"
out.mkdir(exist_ok=True)
sys.dont_write_bytecode=True
here=Path(sys.argv[sys.argv.index('--')+1]).resolve()/'src'
baker=(here/'bake.py').read_text()
equipment=(here/'equipment.py').read_text()
# Reuse original material setup, mesh, IK registration, crease normals and camera.
src=baker[:baker.index('def render(')]
src=src.replace('art = root/\'art\'','art=out').replace("    i=p['pose_id']","    p=solve(p,key)\n    i=p['pose_id']").replace("if group in ('base','collision','grip','goalie')","if True")
src=src.replace('    co=dress(mesh,p,item[\'team\'])',"""    co=dress(mesh,p,item['team'])
    footmarks[key]=[]
    for side in ['.L','.R']:
        a=co[owned['Skate'+side]]
        footmarks[key].append([float(a[:,0].mean()*5),float(-a[:,1].min()*5)])""")
exec(compile(src,str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index("sys.path.insert(0,str(here))"):equipment.index('for group in args[1:]:')],str(here/'equipment.py'),'exec'))
exec(compile(baker[baker.index('def render('):baker.index('page=0')].replace('else 16','else 10'),str(here/'bake.py'),'exec'))
sc.cycles.use_denoising=False
footmarks={}
previous=root.parent/'native-hd-v14/tmp'
originals=json.loads((previous/'poses.json').read_text())
carry.extend(previous,originals,rows)
sys.path.insert(0,str(work))
import impact
requests={}
for video in ['pair','angle','boards','side']:
    for k,v in json.loads((work/(video+'-requests.json')).read_text()).items():
        if '~fall' in k:requests[k]=v
for variant,(base,f,segment,step,anim) in sorted(requests.items()):
    k=variant+'#0'
    rows[k]=rows[base]
    data[k]=originals[base] if '@' in base else rows[base]['pose']
(out/'pivots.json').write_text(json.dumps({k:[p['size'][i+2]*5+p['pad'][i] for i in [0,1]] for k,p in data.items()}))
print('REQUEST',len(data),'cells',flush=True)
def solve(p,key):
    base,f,segment,step,anim=requests[key.rsplit('#',1)[0]]
    return impact.pose(copy.deepcopy(p),f,segment,step,anim)
# Keep color and material-ID passes in identical rectangles.
page=0
exec(compile('page=0\n'+baker[baker.index('for team,goal in'):],str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index('for group in args[1:]:'):].replace("root/'art'/group","out/group").replace("root/'materials'/group","out/'maps'").replace('if dest.exists():continue',''),str(here/'equipment.py'),'exec'))
(out/'boots.json').write_text(json.dumps(footmarks))
