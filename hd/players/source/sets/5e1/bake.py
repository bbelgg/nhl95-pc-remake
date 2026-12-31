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
for sibling in ['5d1','5e']:sys.path.insert(0,str(work.parent/sibling))
import brakes,changes,impact
from collections import Counter
if not (work/'arms.py').exists() or not (work/'legs.py').exists():raise RuntimeError('missing solver')
import arms,legs
def source_pose(k):
    return originals[k] if '@' in k else rows[k]['pose']
def load_json(path):return json.loads(path.read_text())
def solve_from(sibling,config):
    text=(work.parent/sibling/'bake.py').read_text()
    context=dict(globals(),requests=config)
    exec(text[text.index('def solve('):text.index('# Keep color')],context)
    return context['solve']
turns={}
for clip in ('play','drill'):turns.update(load_json(work.parent/'5d1'/(clip+'-requests.json')))
dsolve=solve_from('5d',{})
tsolve=solve_from('5d1',turns)
falls={}
for clip in ('angle','pair','boards','side'):
    falls.update(load_json(work.parent/'5e'/(clip+'-requests.json')))
prepared={}
audit={}
counts=Counter()
records={}
flags=Counter()
def check(k,base,bank,pose):
    r=rows[base]
    rows[k]=r
    f=r['frame']
    q=copy.deepcopy(pose)
    if bank=='native' and r['bank']=='base' and f in grip._SKATE:q['bank']='motion'
    p=lunge.correct(f,grip.fit(q))
    if bank=='native' and r['bank']=='base':
        if f in collision.POSES:p=collision.pose(f,p)
        elif f in grip_front.FRAMES:p=grip_front.rest(p)
    if bank=='5d':p=dsolve(p,k)
    if bank=='5d1':p=tsolve(p,k)
    if bank=='5e':
        _,f,segment,step,anim=falls[k.rsplit('#',1)[0]]
        p=impact.pose(p,f,segment,step,anim)
    b=p['bones']
    fixed={name:np.array(b[name][:2]) for name in ['Blade','Shaft','Skate.L','Skate.R']}
    counts[bank]+=1
    issues=arms.solve(p,f)+([] if r.get('approved') else legs.solve(p,f))
    for name,val in fixed.items():
        assert np.allclose(b[name][:2],val), (name,k)
    assert all(np.isfinite(np.array(v[:2])).all() for v in b.values()),k
    records[k]=[bank,f,r['team'],issues]
    if not issues:return
    flags.update(issues)
    rows[k]=r
    data[k]=q
    prepared[k]=p
    audit[k]=[bank,f,issues]
keys=list(rows)
for base in keys:
    r=rows[base]
    if 'pose' not in r and base not in originals:continue
    q=source_pose(base)
    check(base+'~base#0',base,'native',q)
    if r['bank']=='base' and (372<=r['frame']<=375 or 974<=r['frame']<=977):
        check(base+'@keeper~base#0',base,'keeper',goalie_pose(r,q))
for bank,folder in [('5d','refined'),('5d1','refined'),('5e','final')]:
    for k in load_json(work.parent/bank/folder/'skating/book.json'):
        key=k.rsplit('#',1)[0]
        base=key if bank=='5d' else (turns if bank=='5d1' else falls)[key][0]
        check(k,base,bank,source_pose(base))
(out/'review.json').write_text(json.dumps(records))
(out/'changes.json').write_text(json.dumps(audit))
(out/'pivots.json').write_text(json.dumps({k:[p['size'][i+2]*5+p['pad'][i] for i in [0,1]] for k,p in data.items()}))
print('AUDIT',dict(counts),dict(flags),len(data),flush=True)
if '--audit' in sys.argv:sys.exit(0)
# Keep color and material-ID passes in identical rectangles.
page=0
exec(compile('page=0\n'+baker[baker.index('for team,goal in'):],str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index('for group in args[1:]:'):].replace("root/'art'/group","out/group").replace("root/'materials'/group","out/'maps'").replace('if dest.exists():continue',''),str(here/'equipment.py'),'exec'))
(out/'boots.json').write_text(json.dumps(footmarks))
