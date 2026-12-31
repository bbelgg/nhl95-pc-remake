"""Bake the ten faceoff center poses at their original height."""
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
src=src.replace('art = root/\'art\'','art=out').replace("    i=p['pose_id']","    p=prepared[key]\n    i=p['pose_id']").replace("if group in ('base','collision','grip','goalie')","if True")
src=src.replace("    p=lunge.correct(item['frame'],grip.fit(pose))","    p=pose")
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
import centers
prepared={}
audit={}
records={}
for k in list(rows):
    r=rows[k]
    f=r['frame']
    if f not in centers.RISE:continue
    # The @ keys are the same cels with the blade steered onto the puck.
    source=centers.behind(originals[k],r['pose']) if '@' in k else r['pose']
    assert '@' not in k or r['pose']['facing']!=1,k
    p=centers.solve(lunge.correct(f,grip.fit(copy.deepcopy(source))),f)
    b=p['bones']
    assert all(np.isfinite(np.array(v[:2],dtype=float)).all() for v in b.values()),k
    name=k+'~base#0'
    rows[name]=r
    data[name]=source
    prepared[name]=p
    records[name]=[f,r['team']]
    audit[name]=[f,p['stretch'],p['bounds']]
    print('POSE',k,f,p['stretch'],flush=True)
assert sum('@' not in k for k in prepared)==20
(out/'review.json').write_text(json.dumps(records))
(out/'changes.json').write_text(json.dumps(audit,default=lambda x:x.tolist()))
(out/'pivots.json').write_text(json.dumps({k:[p['size'][i+2]*5+p['pad'][i] for i in [0,1]] for k,p in data.items()}))
print('AUDIT',len(data),flush=True)
if '--audit' in sys.argv:sys.exit(0)
# Keep color and material-ID passes in identical rectangles.
page=0
exec(compile('page=0\n'+baker[baker.index('for team,goal in'):],str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index('for group in args[1:]:'):].replace("root/'art'/group","out/group").replace("root/'materials'/group","out/'maps'").replace('if dest.exists():continue',''),str(here/'equipment.py'),'exec'))
(out/'boots.json').write_text(json.dumps(footmarks))
