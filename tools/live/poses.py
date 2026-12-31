"""Exports the poses of the HD players for the live 3D skater (view/hd/live.gd).

Runs in Blender. Reuses the pose solvers of the approved pictures (hd/players/source), poses
the same model, and writes how each rigid part ends up: an affine matrix, and one
direction that bends a part's far end. Nothing is rendered. Needs a C compiler (cc).

    OUT=<folder> Blender -b --factory-startup --python tools/live/poses.py -- 5e1

The sets: 5d, 5d1, 5e, 5e1, 5e2, 5e3 team0 and 5f1. 5e1 is the large one: SHARE=0/3, 1/3 and 2/3
make it in three parts at the same time. The results are in hd/players/poses.tar.xz.
"""
import os, sys, json, time, lzma, shutil, subprocess
from pathlib import Path
name = sys.argv[sys.argv.index('--') + 1]
OUT = Path(os.environ['OUT']).resolve()
# A copy to work in: the solvers write beside themselves.
source = OUT / ('source-%s-%s' % (name, os.environ.get('SHARE', '').replace('/', '-')))
shutil.rmtree(source, ignore_errors=True)
shutil.copytree(Path(__file__).resolve().parents[2] / 'hd/players/source', source)
N, TMP = source / 'godot-hd', source / 'sets'
stage = N / 'v14-stage4b'
(stage / 'tmp/index.json').write_bytes(lzma.decompress((stage / 'tmp/index.json.xz').read_bytes()))
# The model's old pictures give color only: a clear pixel stands in for each.
dot = bytes.fromhex('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000b49444154789c6360000200000500017a5eab3f0000000049454e44ae426082')
(N / 'native-hd-v14/art').mkdir()
for picture in ('helmets', 'keeper', 'materials', 'pads'):
    (N / 'native-hd-v14/art' / (picture + '.png')).write_bytes(dot)
subprocess.run(['cc', '-shared', '-fPIC', '-O3', str(stage / 'src/project.c'), '-o', str(stage / 'tmp/project.dylib')], check=True)
os.environ['HD_ROOT'] = str(N / 'live/host')
sys.dont_write_bytecode = True
work = TMP / name
text = (work / 'bake.py').read_text()
out = OUT / ('scratch-' + name)
(out / 'skating').mkdir(parents=True, exist_ok=True)
def swap(a, b, count=1):
    global text
    assert text.count(a) >= count, a
    text = text.replace(a, b)
swap('work=Path(__file__).resolve().parent', 'work=Path(%r)' % str(work))
line = next(l for l in text.splitlines() if l.startswith('out=work'))
swap(line, 'out=Path(%r)' % str(out))
if name == '5e1':
    swap('    if not issues:return\n', '')   # every plain pose, not only the corrected ones
if name == '5e3':
    os.environ['PART'] = sys.argv[-1]
text = text[:text.index('# Keep color and material')]
sys.argv = sys.argv[:sys.argv.index('--') + 1] + [str(N / 'v14-stage4b'), 'skating']
sys.path.insert(0, str(work))
space = {'__name__': 'live', '__file__': str(work / 'bake.py')}
exec(compile(text, str(work / 'bake.py'), 'exec'), space)
import numpy as np
globals().update({k: space[k] for k in ('build', 'bake', 'rows', 'data', 'R', 'rest', 'bpy', 'vertices', 'hands')})
prepared = space.get('prepared', {})
PARTS = ['Pelvis', 'Spine', 'Neck', 'Head', 'UpperArm.L', 'UpperArm.R', 'Forearm.L', 'Forearm.R', 'Hand.L', 'Hand.R',
         'Thigh.L', 'Thigh.R', 'Shin.L', 'Shin.R', 'Skate.L', 'Skate.R', 'Shaft', 'Blade']

def features(goal):
    """Per part: rest coordinates, and how far along the bend each vertex is."""
    table = {}
    for part in PARTS:
        v = np.asarray(space['local'][part], dtype=float)
        kind = part.split('.')[0]
        w = np.zeros(len(v))
        if kind == 'Forearm':
            w = np.clip(R.local_coords[part][:, 1], 0, 1) ** 2
        if kind == 'Hand' and not goal:
            v = hands._pads(v, R.pieces[4])
            b = np.clip((v[:, 1] - .25) / 1.55, 0, 1)
            w = b * b * (3 - 2 * b)
        if kind == 'Shaft':
            t = R.local_coords[part][:, 1]
            w = np.minimum(t, 0)
        f = np.column_stack((v, np.ones(len(v)), w))
        table[part] = (np.asarray(space['owned'][part]), f, np.linalg.pinv(f))
    return table

keys = [k for k in data if '@' not in k or '@keeper' in k]
share = os.environ.get('SHARE')
if share:
    a, b = map(int, share.split('/'))
    keys = keys[a::b]
start = time.monotonic()
result, meta, worst = [], [], {}
for goal in (False, True):
    chosen = [k for k in keys if bool(data[k]['goal']) == goal]
    if not chosen:
        continue
    R.poses.update(rest)
    build(goal)
    table = features(goal)
    np.savez(OUT / ('rest-%d.npz' % goal), **{p: table[p][1] for p in PARTS})
    for n, k in enumerate(chosen):
        obj = bake(k, 0, 0)
        co = vertices(obj.data).astype(float)
        row = np.zeros((18, 15), dtype='f')
        for i, part in enumerate(PARTS):
            ids, f, inverse = table[part]
            m = inverse @ co[ids]
            err = np.abs(f @ m - co[ids]).max()
            if err > worst.get(part, (0,))[0]:
                worst[part] = (round(float(err), 3), k)
            row[i] = m.ravel()
        result.append(row)
        p = prepared.get(k, data[k])
        grips = p.get('grips') or {}
        meta.append([k, rows[k]['frame'], rows[k]['team'], rows[k]['bank'], int(goal), grips.get('Hand.L', -1), grips.get('Hand.R', -1),
                     p.get('action') or '', p.get('review') or '', int(bool(p.get('shaft'))), int(bool(p.get('blade'))), p.get('facing'), p.get('tick', 0)])
        me = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(me)
        if n % 500 == 0:
            print('LIVE', name, goal, n, len(chosen), round(time.monotonic() - start), flush=True)
tag = name + ('-' + os.environ['PART'] if name == '5e3' else '') + ('-' + share[0] if share else '')
np.save(OUT / (tag + '.npy'), np.array(result))
(OUT / (tag + '.json')).write_text(json.dumps(meta))
print('LIVE DONE', tag, len(result), worst, round(time.monotonic() - start), flush=True)
os.chdir(OUT)      # the solvers work inside the copy
shutil.rmtree(source, ignore_errors=True)
