"""Bake the forward glide and stride poses that Stage 5 still lacks.

Every displayed cel of frames 0-79 gets the Stage 5D stroke, then the arm and
knee corrections of Stage 5E.1. Poses approved in 5D and 5E.1 are left alone.
  bake.py -- <v14-stage4b> skating with PART=team0, team1, audit or glides
"""
import ctypes as C,struct,zlib,subprocess
import os, sys, math, json,copy
PART=os.environ.get('PART','')
from pathlib import Path
work=Path(__file__).resolve().parent
out=work/{'glides':'probe','audit':'audit'}.get(PART,PART)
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
for folder in [work.parent/'5f1',work.parent/'5e1',work]:sys.path.insert(0,str(folder))
import arms,legs,stroke
approved={k.rsplit('#',1)[0] for k in json.loads((work.parent/'5d/refined/skating/book.json').read_text())}
def native_pose(k):
    r=rows[k]
    return lunge.correct(r['frame'],grip.fit(copy.deepcopy(originals[k] if '@' in k else r['pose'])))
# The stride must be the approved Stage 5D one, bone for bone.
text=(work.parent/'5d/bake.py').read_text()
context=dict(globals())
exec(text[text.index('def solve('):text.index('# Keep color')],context)
same=0
for k in list(rows):
    f=rows[k]['frame']
    if f>=80 or f%5==0 or rows[k]['bank']!='motion':continue
    rows[k+'#0']=rows[k]
    a,b=context['solve'](native_pose(k),k+'#0')['bones'],stroke.solve(native_pose(k),f)['bones']
    del rows[k+'#0']
    assert a.keys()==b.keys()
    for n in a:
        for u,v in zip(a[n],b[n]):assert np.allclose(u,v,atol=1e-6),(k,n,u,v)
    same+=1
print('AUDIT strides equal to 5D',same,flush=True)
prepared={}
audit={}
from collections import Counter
counts=Counter()
for k in list(rows):
    r=rows[k]
    f=r['frame']
    # The plain bank of these frames is never displayed: the motion bank has them all.
    if f>=80 or r['bank']!='motion' or k in approved:continue
    if PART=='glides' and (f%5 or '@' in k):continue
    if PART.startswith('team') and r['team']!=int(PART[4:]):continue
    source=originals[k] if '@' in k else r['pose']
    p=stroke.solve(native_pose(k),f)
    held={n:np.array(p['bones'][n][:2]) for n in ('Blade','Shaft','Skate.L','Skate.R')}
    issues=arms.solve(p,f)+legs.solve(p,f)
    b=p['bones']
    assert all(np.allclose(b[n][:2],v) for n,v in held.items()),k
    assert all(np.isfinite(np.array(v[:2],dtype=float)).all() for v in b.values()),k
    for side in ('.L','.R'):
        for a,c in [('UpperArm','Forearm'),('Forearm','Hand'),('Thigh','Shin'),('Shin','Skate')]:
            assert np.linalg.norm(np.subtract(b[a+side][1],b[c+side][0]))<.01,(k,a+side)
    name=k+'#0'
    rows[name]=r
    data[name]=source
    prepared[name]=p
    audit[name]=[f,r['team'],issues]
    counts['glide' if f%5==0 else 'stride']+=1
    counts.update(issues)
(out/'changes.json').write_text(json.dumps(audit))
(out/'pivots.json').write_text(json.dumps({k:[p['size'][i+2]*5+p['pad'][i] for i in [0,1]] for k,p in data.items()}))
print('AUDIT',dict(counts),len(data),flush=True)
if PART=='audit':sys.exit(0)
# Keep color and material-ID passes in identical rectangles.
page=0
exec(compile('page=0\n'+baker[baker.index('for team,goal in'):],str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index('for group in args[1:]:'):].replace("root/'art'/group","out/group").replace("root/'materials'/group","out/'maps'").replace('if dest.exists():continue',''),str(here/'equipment.py'),'exec'))
(out/'boots.json').write_text(json.dumps(footmarks))
