"""Builds hd/pack/live: the 3D skater of view/hd/live.gd and all his poses in one file.

    <a Python with numpy, such as Blender's> tools/live/model.py [folder of tools/live/poses.py]

Without a folder the poses are those of hd/players/poses.tar.xz. Needs brotli. A larger pack in hd_pack/
(docs/HD.md) gets the same model.

The body is made of rigid parts. Every vertex belongs to one part and is given in that
part's rest coordinates: y runs along the bone, z is the front. A pose is one matrix a part."""
import hashlib, json, math, subprocess, sys, tarfile, tempfile, zlib
from pathlib import Path
import numpy as np
ROOT = Path(__file__).resolve().parents[2]
PARTS = ['Pelvis', 'Spine', 'Neck', 'Head', 'UpperArm.L', 'UpperArm.R', 'Forearm.L', 'Forearm.R', 'Hand.L', 'Hand.R',
         'Thigh.L', 'Thigh.R', 'Shin.L', 'Shin.R', 'Skate.L', 'Skate.R', 'Shaft', 'Blade']
# What a vertex is painted as (live.gdshader).
TORSO, SLEEVE, CUFF, SOCK, PANTS, HELMET, SKIN, HAIR, INK, GLOVE, PALM, BOOT, STEEL, WOOD, TAPE, VISOR, LACE, PAD, MASK, MITT = range(20)
LENGTH = {'Pelvis': 1., 'Spine': 5.64, 'Neck': 3.34, 'UpperArm': 5.08, 'Forearm': 5.08, 'Thigh': 5.24, 'Shin': 7.86, 'Shaft': 24.28, 'Blade': 4.}
# The goalie was modelled on a pose with other bones.
KEEPER = {'Pelvis': 1., 'Spine': 5.9, 'Neck': 4.5, 'UpperArm.L': 4.7, 'UpperArm.R': 4.52, 'Forearm.L': 4.69, 'Forearm.R': 4.52,
          'Thigh.L': 5.14, 'Thigh.R': 5.38, 'Shin.L': 7.5, 'Shin.R': 7.93, 'Shaft': 18.18, 'Blade': 6.}
pos, nor, uv, info, tri = [], [], [], [], []
keeper = False


def length(part):
    return KEEPER[part] if keeper else LENGTH[part.split('.')[0]]


def add(part, v, f, role, p=None, w=None):
    v = np.asarray(v, float)
    f = np.asarray(f, int)
    # Smooth normals, also across the seam of a closed ring.
    key = np.unique(np.round(v, 4), axis=0, return_inverse=True)[1].ravel()
    n = np.zeros((key.max() + 1, 3))
    c = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    for i in range(3):
        np.add.at(n, key[f[:, i]], c)
    n = n[key]
    if (n * (v - v.mean(0))).sum() < 0:
        n, f = -n, f[:, ::-1]
    n /= np.maximum(np.linalg.norm(n, axis=1), 1e-9)[:, None]
    start = sum(map(len, pos))
    pos.append(v)
    nor.append(n)
    uv.append(np.zeros((len(v), 2)) if p is None else np.asarray(p, float))
    info.append(np.column_stack((np.full(len(v), PARTS.index(part)), np.zeros(len(v)) if w is None else w, np.full(len(v), role))))
    tri.append(f + start)


def grid(rows, cols):
    """Triangles of a rows x cols sheet."""
    a = (np.arange(rows - 1)[:, None] * cols + np.arange(cols - 1)).ravel()
    return np.vstack((np.column_stack((a, a + cols, a + cols + 1)), np.column_stack((a, a + cols + 1, a + 1))))


def lathe(part, rings, role, depth=1., n=14, fold=0., coords=None, w=None, bulge=None):
    """rings: (t along the bone, radius). The seam has its own column for the print."""
    kind = part.split('.')[0]
    t = np.array([r[0] for r in rings])
    r = np.array([r[1] for r in rings])
    a = np.linspace(-math.pi, math.pi, n + 1)
    T, A = np.meshgrid(t, a, indexing='ij')
    radius = r[:, None] * (1 + fold * (np.sin(A * 5 + T * 2) + .55 * np.cos(A * 3 - T * 3)))
    x, z = radius * np.sin(A), radius * depth * np.cos(A)
    if bulge:
        z = z + bulge(T, A)
    v = np.column_stack((x.ravel(), (T * length(part)).ravel(), z.ravel()))
    f = grid(len(t), n + 1)
    keep = [q for q in f if len({tuple(np.round(v[i], 5)) for i in q}) == 3]
    p = coords(T.ravel(), A.ravel()) if coords else None
    add(part, v, keep, role, p, None if w is None else w(T.ravel()))


def ball(part, center, size, role, n=12, rings=8, power=1., clip=None, w=None, turn=0., tilt=0., coords=None):
    """An ellipsoid, or with a lower power a rounded box."""
    lat = np.linspace(-math.pi / 2, math.pi / 2, rings + 1)
    lon = np.linspace(-math.pi, math.pi, n + 1)
    P, L = np.meshgrid(lat, lon, indexing='ij')
    s = lambda q: np.sign(q) * np.abs(q) ** power
    v = np.column_stack(((s(np.cos(P)) * s(np.sin(L))).ravel(), s(np.sin(P)).ravel(), (s(np.cos(P)) * s(np.cos(L))).ravel())) * size
    if clip:
        v = clip(v)
    if tilt:
        c, q = math.cos(tilt), math.sin(tilt)
        v = np.column_stack((v[:, 0], v[:, 1] * c - v[:, 2] * q, v[:, 1] * q + v[:, 2] * c))
    if turn:
        c, q = math.cos(turn), math.sin(turn)
        v = np.column_stack((v[:, 0] * c - v[:, 1] * q, v[:, 0] * q + v[:, 1] * c, v[:, 2]))
    v = v + center
    f = grid(rings + 1, n + 1)
    f = [q for q in f if len({tuple(np.round(v[i], 5)) for i in q}) == 3]
    add(part, v, f, role, coords(v) if coords else None, None if w is None else w(v))


def torso():
    """The sweater, from its hem over the pants to the collar. live.gdshader bends it between hips and chest."""
    if keeper:
        rings = [(-.20, 4.5), (-.15, 4.62), (.02, 4.5), (.2, 4.2), (.36, 4.05), (.52, 4.2), (.69, 4.45), (.85, 4.6),
                 (.95, 4.4), (1.02, 3.6), (1.08, 2.7), (1.14, 2.2), (1.2, 2.0), (1.21, 0.)]
    else:
        # Slim at the waist, square at the shoulders, a standing collar. The hem hangs loose over the pants.
        rings = [(-.25, 3.74), (-.22, 3.90), (-.15, 3.88), (-.04, 3.74), (.08, 3.54), (.2, 3.36), (.32, 3.27), (.44, 3.34), (.56, 3.50),
                 (.68, 3.70), (.79, 3.84), (.88, 3.82), (.95, 3.52), (1.00, 2.95), (1.05, 2.25), (1.10, 1.82), (1.17, 1.68), (1.20, 1.60), (1.205, 0.)]
    def print_at(t, a):
        # The hem's stripes stay at the hem.
        low = np.where(t < .045, .045 + (t - .045) * (.205 / .345), t) if not keeper else t
        return np.column_stack((.5 + a / 1.44, .5 - (low - .57) / .69))
    start = len(pos)
    # The back of the shoulders is fuller than the chest is deep.
    # Round about the hips, where it lies on the pants.
    shape = lambda t, a: np.maximum(-np.cos(a), 0) * -.28 * np.exp(-((t - .72) / .22) ** 2) * (not keeper) + np.where(np.cos(a) > 0, .66, .56) * np.cos(a) * np.clip((.22 - t) / .30, 0, 1)
    lathe('Spine', rings, TORSO, .72 if keeper else .70, 18, .02, print_at, None, shape)
    if not keeper:
        # The collar stands higher behind the neck.
        v = pos[start]
        v[:, 1] += np.clip((v[:, 1] / length('Spine') - 1.02) / .12, 0, 1) * np.clip(-v[:, 2] / 1.0, -.35, 1.) * .62


def body():
    torso()
    if keeper:
        lathe('Pelvis', [(-3.1, 0.), (-3., 3.1), (-2.2, 4.1), (-.45, 4.2), (.25, 3.9), (.3, 0.)], PANTS, .8, 16, .015,
              lambda t, a: np.column_stack((a / math.pi, -t / 3.)))
    else:
        lathe('Pelvis', [(-2.5, 0.), (-2.35, 2.0), (-1.7, 3.05), (-.6, 3.45), (.4, 3.25), (.9, 3.0), (.95, 0.)], PANTS, .80, 16, .015,
              lambda t, a: np.column_stack((a / math.pi, -t / 3.)))
    lathe('Neck', [(-.2, 1.45), (.6, 1.36), (1., 1.3)], SKIN, 1., 10)
    for side in '.L', '.R':
        mirror = 1 if side == '.L' else -1
        if keeper:
            sleeve = [(-.42, .0), (-.40, .95), (-.3, 1.85), (-.1, 2.3), (.16, 2.4), (.38, 2.3), (.64, 2.2), (.9, 2.1), (1.08, 1.95), (1.24, 1.3), (1.28, 0.)]
            cuff = [(-.24, .0), (-.2, 1.3), (-.04, 2.), (.2, 2.05), (.48, 1.98), (.68, 1.86), (.8, 1.8), (.84, 1.5), (.85, 0.)]
            thigh = [(-.33, 0.), (-.3, 1.5), (-.12, 2.3), (.25, 2.68), (.54, 2.62), (.72, 2.62), (.78, 2.5), (.79, 0.)]
        else:
            # The shoulder cap is round and low, so that the shoulders slope from the neck.
            sleeve = [(-.31, .0), (-.29, .75), (-.21, 1.35), (-.06, 1.74), (.14, 1.84), (.36, 1.74), (.62, 1.60), (.88, 1.52), (1.04, 1.40), (1.17, .95), (1.2, 0.)]
            cuff = [(-.20, .0), (-.17, .95), (-.03, 1.42), (.2, 1.46), (.48, 1.36), (.68, 1.26), (.8, 1.22), (.84, 1.05), (.85, 0.)]
            thigh = [(-.30, 0.), (-.27, 1.3), (-.10, 2.02), (.20, 2.24), (.50, 2.18), (.70, 2.16), (.77, 2.08), (.79, 0.)]
        lathe('UpperArm' + side, sleeve, SLEEVE, .97, 12, .02, lambda t, a: np.column_stack((.5 - a / 1.76, .5 + (t - .12) / .65)))
        lathe('Forearm' + side, cuff, CUFF, .98, 12, .02,
              lambda t, a: np.column_stack((a / math.pi, (t * length('Forearm.L') + 1.22) / 6.3)), lambda t: np.clip(t, 0, 1) ** 2)
        lathe('Thigh' + side, thigh, PANTS, .98, 14, .02, lambda t, a: np.column_stack((a / math.pi, 1. + t)))
        by = 1. if keeper else .83
        lathe('Thigh' + side, [(.7, 2.1 * by), (.81, 2.12 * by), (1.05, 2.08 * by), (1.22, 1.5 * by)], SOCK, .98, 12, 0.,
              lambda t, a: np.column_stack((a / math.pi, t * 0. - .5)))
        skate(side)
        if keeper:
            continue
        # The shin guard under the sock gives the knee and the front of the leg their edge, the calf the back.
        knee = lambda t, a: np.maximum(np.cos(a), 0) ** 2 * (.50 * np.exp(-((t + .02) / .13) ** 2) + .26 * np.exp(-((t - .45) / .3) ** 2)) \
            - np.maximum(-np.cos(a), 0) ** 2 * .34 * np.exp(-((t - .36) / .20) ** 2)
        lathe('Shin' + side, [(-.24, 0.), (-.22, 1.15), (-.1, 1.72), (.02, 1.84), (.13, 1.80), (.30, 1.72), (.51, 1.64), (.74, 1.46), (.91, 1.30), (1.02, 1.24), (1.04, 0.)],
              SOCK, .97, 14, .01, lambda t, a: np.column_stack((a / math.pi, (t * 7.86 + 2.04) / 9.9)), None, knee)
        gloves(side, mirror)
    if keeper:
        return armour()
    head()
    # The shaft is a thin flat bar: 3 x 2 cm on a man of 185. A little tape ends it in a knob.
    lathe('Shaft', [(-.10, 0.), (-.099, .40), (-.082, .40), (-.076, .29), (.09, .28)], TAPE, .8, 8, 0.,
          lambda t, a: np.column_stack((t, a)), lambda t: np.minimum(t, 0))
    lathe('Shaft', [(.09, .25), (.4, .25), (.8, .245), (1.0, .27), (1.02, .24)], WOOD, .75, 8, 0., lambda t, a: np.column_stack((t, a)))
    # The blade: x is up from the ice, y from heel to toe, slightly curved. Four times as long as high.
    blade(5.75, .80)


def blade(end, high):
    y = np.linspace(-.30, end, 13)
    ring = []
    for q in y:
        s = np.clip((q + .30) / (end + .30), 0, 1)
        up = high * (.86 + .14 * min(1., s / .5)) * (1. - .85 * max(0., (s - .80) / .20) ** 2)
        thick = .20 * (1 - .5 * s)
        curve = .62 * s * s        # to his forehand: everybody here shoots left
        low = -.62 if s < .86 else -.62 + (s - .86) * 4.5
        for x, z in ((low, thick), (up, thick * .8), (up, -thick * .8), (low, -thick), (low, thick)):
            ring.append((x, q, z - curve))
    v = np.array(ring)
    f = grid(len(y), 5)
    v = np.vstack((v, v[:5].mean(0), v[-5:].mean(0)))
    a, b = len(v) - 2, len(v) - 1
    f = np.vstack((f, [(a, i + 1, i) for i in range(4)], [(b, len(v) - 7 + i, len(v) - 6 + i) for i in range(4)]))
    add('Blade', v, f, TAPE, np.column_stack((v[:, 1], v[:, 0])))


def armour():
    side = lambda v: np.column_stack((v[:, 0] / 5.7 + .5, (v[:, 1] + 1.9) / 11.2))
    for part in 'Shin.L', 'Shin.R':
        ball(part, (0, 3.65, .35), (2.85, 5.65, 1.65), PAD, 16, 12, .42, coords=side)
        ball(part, (0, -.3, 1.25), (2.5, 1.0, 1.05), PAD, 12, 6, .6, coords=side)
    pad = lambda v: np.column_stack((v[:, 0] / 5.4 + .5, v[:, 1] / 6.4 + .5))
    catcher()
    ball('Hand.R', (0, 0, 0.), (1.8, 2.1, 1.6), GLOVE, 12, 7, .8)
    ball('Hand.R', (0, -.1, 1.75), (2.6, 3.1, .62), MITT, 12, 7, .45, coords=pad)
    ball('Head', (0, -.35, 0), (2.8, 3.35, 3.2), MASK, 24, 18, .92)
    ball('Head', (0, -2.9, 1.3), (1.55, 1.05, 1.6), MASK, 12, 6, .8)
    lathe('Shaft', [(-.14, 0.), (-.139, .46), (-.11, .46), (-.1, .32), (0., .30)], TAPE, 1., 8, 0., lambda t, a: np.column_stack((t, a)))
    lathe('Shaft', [(0., .30), (.5, .30), (.58, .82), (1.04, .88)], WOOD, .42, 8, 0., lambda t, a: np.column_stack((t, a)))
    blade(6.6, 1.0)


def catcher():
    """The catching glove, as big as the rules allow: about 45 cm from the heel to the T and 115 cm round.
    Fingers +y, the thumb at -x, the pocket open to +z. live.gdshader paints it by the place: u is 0 in the
    middle of the pocket, 1 on the rim and 2 in the middle of the back; 3 is the cuff, 4 the hand behind it."""
    # Round the edge from the heel: up the fingers, the T across the top, down the thumb.
    edge = np.array([(.2, -2.75), (1.5, -2.55), (2.35, -1.75), (2.8, -.5), (2.98, .9), (2.86, 2.2), (2.35, 3.2), (1.6, 3.62), (.95, 3.45),
                     (.0, 3.36), (-.85, 3.2), (-1.45, 3.3), (-2.1, 2.85), (-2.5, 1.9), (-2.62, .7), (-2.45, -.6), (-1.95, -1.75), (-1.1, -2.55)])
    m, n = len(edge), 44
    at = np.linspace(0, m, n + 1)
    k = at.astype(int)
    t = (at - k)[:, None]
    a, b, c, d = (edge[(k + q) % m] for q in (-1, 0, 1, 2))
    edge = .5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3)
    deep = np.array((-.15, .85))        # the bottom of the pocket: high, between the thumb and the first finger
    x, y = edge.T
    # It is folded along a line from the heel to the T: fingers and thumb come forward, heel and T less.
    rim = 1.25 + .75 * np.clip(np.abs(x + .15) / 2.6, 0, 1) ** 1.3 - .35 * np.clip(-y / 2.8, 0, 1)
    # How thick it is: the fingers and the thumb are padded, the web is not.
    web = np.clip((y - .2) / 2., 0, 1) * np.clip(1.5 - np.abs(x + .15) / 1.1, 0, 1)
    rings = [(0., .02, 0), (.2, .2, 0), (.4, .4, 0), (.6, .6, 0), (.78, .78, 0), (.90, .90, 0), (.97, .965, 0), (1., 1., .5), (1.05, .985, 1),
             (1.15, .92, 1), (1.3, .78, 1), (1.5, .55, 1), (1.75, .28, 1), (2., .02, 1)]
    v, p = [], []
    for u, r, back in rings:
        q = deep + (edge - deep) * r
        front = rim * r ** 2.4 + .95         # before the end of the sleeve
        thick = (.85 - .45 * web) * (1 - .25 * r ** 6)
        z = front - back * thick * (1.15 if back == 1 else 1.)
        v.append(np.column_stack((q, z)))
        p.append(np.column_stack((np.full(n + 1, u), at / m)))
    v, p = np.vstack(v), np.vstack(p)
    f = grid(len(rings), n + 1)
    # Closed in the middle of both sides.
    v = np.vstack((v, v[:n].mean(0), v[-n - 1:-1].mean(0)))
    p = np.vstack((p, (0., 0.), (2., 0.)))
    last = len(v) - 1
    top = (len(rings) - 1) * (n + 1)
    f = np.vstack((f, [(last - 1, i, i + 1) for i in range(n)], [(last, top + i + 1, top + i) for i in range(n)]))
    add('Hand.L', v, f, MITT, p)
    flat = lambda u: lambda v: np.column_stack((np.full(len(v), u), v[:, 1]))
    # The cuff, one stiff piece round the wrist, a little wider at its end; and the hand in its strap behind.
    ball('Hand.L', (-.05, -3.05, .65), (1.72, 1.20, 1.18), MITT, 14, 8, .5, lambda v: v * np.column_stack((1.06 - .10 * v[:, 1] / 1.25, np.ones(len(v)), 1.06 - .10 * v[:, 1] / 1.25)), coords=flat(3.))
    ball('Hand.L', (.15, -.80, -.30), (1.75, 1.95, 1.10), MITT, 12, 7, .75, coords=flat(4.))


def gloves(side, mirror):
    """A closed left glove round a shaft along x, the blade at -x: back of the hand +z, cuff +y, thumb at -x.
    The right one is its mirror image in z. The cuff is on the forearm: the hand turns in it."""
    part, arm = 'Hand' + side, 'Forearm' + side
    def roll(c, s, role=GLOVE, n=9, rings=6, power=.75, turn=0., tilt=0.):
        ball(part, (c[0], c[1], c[2] * mirror), s, role, n, rings, power, turn=turn, tilt=tilt * mirror)
    # What the hand closes on: nothing is seen through it. Then the back of the hand.
    roll((.08, -.20, .05), (1.72, 1.05, .92), GLOVE, 12, 7, .7)
    roll((.05, .55, .98), (1.80, .92, .62), GLOVE, 12, 7, .65)
    roll((.08, 1.38, .72), (1.72, .46, .80), GLOVE, 12, 6, .7)
    # Four fingers right round the shaft: over the knuckles, under it, up the palm side, and the tips
    # in the heel of the hand.
    for k in range(4):
        x = (k - 1.5) * .90 + .10
        long = (.0, .12, .08, -.12)[k]
        roll((x, -.50 - long * .3, 1.02), (.50, .72, .52), power=.72, tilt=.35)
        roll((x, -1.20 - long, .10), (.49, .52, .90))
        roll((x, -.52 - long * .3, -.98), (.48, .80, .48), tilt=.12)
        roll((x, .48 + long * .8, -1.06), (.46, .62, .46), tilt=-.22)
    roll((.12, 1.12, -.62), (1.56, .58, .62), PALM, 12, 6, .7)
    # The thumb: a thick base from the wrist, then round the shaft and over the first two fingers.
    roll((-1.50, .85, -.42), (.72, .85, .84), n=10, turn=-.45)
    roll((-1.86, .02, -1.02), (.58, .90, .56), n=10, turn=.12)
    roll((0, 1.75, 0.), (1.55, .95, 1.35), GLOVE, 12, 7, .8)
    ball(arm, (0, 4.25, 0.), (1.42, 1.05, 1.36), GLOVE, 14, 6, .65)
    ball(arm, (0, 3.45, 0.), (1.54, .26, 1.48), PALM, 14, 5, .65)


def skate(side):
    part = 'Skate' + side
    ball(part, (0, -.15, -.42), (1.12, 1.75, 1.4), BOOT, 10, 7, .8)
    ball(part, (0, -1.18, .75), (1.1, .92, 2.25), BOOT, 10, 7, .75)
    ball(part, (0, -.3, .95), (.62, .72, 1.15), LACE, 8, 5, .8, tilt=.62)
    for z in (-.95, 1.85):
        ball(part, (0, -2.45, z), (.42, .62, .62), LACE, 7, 4, .7)
    ball(part, (0, -3.02, .5), (.2, .34, 3.05), STEEL, 6, 6, .6)


def head():
    part = 'Head'
    # Face, ears and hair, then the shell with its ear pieces and the visor on top.
    ball(part, (0, -.75, .35), (1.98, 2.5, 2.12), SKIN, 16, 12, .92)
    ball(part, (0, -2.75, 1.0), (1.18, .75, 1.05), SKIN, 10, 6, .9)
    ball(part, (0, -1.35, 2.42), (.36, .5, .46), SKIN, 7, 5)
    for s in (-1, 1):
        ball(part, (s * 1.98, -.75, .05), (.34, .72, .55), SKIN, 7, 5)
    ball(part, (0, -1.15, -.85), (2.02, 1.7, 1.6), HAIR, 12, 7, .9)
    ball(part, (0, -2.35, -.95), (1.72, 1.35, 1.12), HAIR, 12, 7, .9)     # down the nape to the collar
    def shell(v):
        v = v.copy()
        front = np.clip(v[:, 2] / 2.9, 0, 1)
        floor = -.62 + .95 * front                 # higher over the brow than behind the ears
        v[:, 1] = np.maximum(v[:, 1], floor)
        return v
    ball(part, (0, .72, -.12), (2.62, 2.55, 2.95), HELMET, 18, 14, .86, shell)
    ball(part, (0, 1.12, 2.35), (1.95, .3, .75), HELMET, 12, 5, .8)
    for s in (-1, 1):
        ball(part, (s * 2.3, -.35, -.2), (.38, 1.12, 1.15), HELMET, 9, 6, .75)
        ball(part, (s * 2.58, -.45, -.1), (.16, .42, .42), INK, 7, 4)
        # The strap from the ear piece to the chin.
        a, b = np.array((s * 2.18, -1.2, .05)), np.array((s * .55, -3.42, 1.25))
        ring = []
        for q in np.linspace(0, 1, 5):
            c = a * (1 - q) + b * q + np.array((s * .28, 0, .25)) * math.sin(math.pi * q)
            for e in range(6):
                g = e * 2 * math.pi / 5
                ring.append(c + np.array((math.cos(g) * .17, 0, math.sin(g) * .2)))
        add(part, ring, grid(5, 6), INK)
    # Half visor, a sheet that hangs from the brow in front of the eyes.
    a = np.linspace(-1.25, 1.25, 11)
    y = np.array((1.05, .35, -.35, -.95))
    Y, A = np.meshgrid(y, a, indexing='ij')
    v = np.column_stack((2.52 * np.sin(A).ravel(), (Y - .12 * np.abs(A) * 0).ravel(), (.1 + 2.95 * np.cos(A) - .06 * (1.05 - Y)).ravel()))
    add(part, v, grid(4, 11), VISOR, np.column_stack((A.ravel(), Y.ravel())))


def poses(folder):
    """The plain poses first; the later, corrected sets replace those with the same name."""
    names, table, rows, seen = {}, [], [], {}
    for name in ['5e1-0', '5e1-1', '5e1-2', '5d', '5d1', '5e', '5e2', '5e3-team0', '5f1']:
        a = np.load(folder / (name + '.npy')).reshape(-1, 18, 5, 3)
        for m, q in zip(a, json.loads((folder / (name + '.json')).read_text())):
            key, frame, team, bank, goal, left, right, action, review, shaft, blade, facing, tick = q
            key = key.replace('~base#', '#')
            m = orient(m, goal)
            if not goal and own_sides(m):
                left, right = right, left
            if not goal:
                close_hands(m, bool(shaft))
            data = np.round(m, 3).astype('<f2').tobytes()
            if data not in seen:
                seen[data] = len(rows)
                rows.append(m)
                kind = int(bool(shaft)) + 2 * int(bool(blade)) + 4 * int(bool(review)) + 8 * int(bool(action)) + 16 * goal
                table.append([left, right, kind, frame])
            names[key] = seen[data]
    return names, np.array(rows), np.array(table, dtype='<f4')


def unit(v):
    return v / max(np.linalg.norm(v), 1e-9)


def orient(m, goal):
    """The round parts of the old rig always turned the same side to the camera.
    Turn them with the man: chest and hips with his face, legs with their skates,
    sleeves outwards."""
    m = m.astype(float).copy()
    if np.abs(m[1, :3]).max() < 1e-4:
        return m
    ahead = m[3, 2]
    spine = m[1, 3] + m[1, 1] * 3
    for i in (0, 1, 2, 4, 5) if goal else (0, 1, 2, 4, 5, 10, 11, 12, 13):
        front = ahead
        if i in (4, 5):
            across = (m[5, 3] - m[4, 3]) * (1 if i == 5 else -1)
            front = across if np.linalg.norm(across) > .5 else m[i, 3] - spine
        if i in (10, 11, 12, 13):
            front = m[14 + i % 2, 2]
        y = unit(m[i, 1])
        z = front - y * front.dot(y)
        if np.linalg.norm(z) < .12 * np.linalg.norm(front):
            z = m[i, 2]
        z = unit(z)
        x = np.cross(y, z)
        m[i, 0], m[i, 2] = x * np.linalg.norm(m[i, 0]), z * np.linalg.norm(m[i, 2])
    if goal and np.abs(m[16, 1]).max() > 1e-3:
        # One stick for every save: its length above and below the blocker.
        top, heel = m[16, 3], m[17, 3]
        line = heel - top
        far = np.linalg.norm(line)
        way = line / max(far, 1e-6)
        held = min(max((m[9, 3] - top).dot(way), 0.), far)
        hand = top + way * held
        top, heel = hand - way * min(held, 4.5), hand + way * min(far - held, 15.5)
        m[16, 1] = (heel - top) / KEEPER['Shaft']
        m[16, 3], m[16, 4] = top, 0
        m[17, 1] = unit(m[17, 1]) * min(np.linalg.norm(m[17, 1]), 1.)
        m[17, 3] = heel
    return m


UP = np.array((0, .854, .52))       # as in live.gd
WRIST = 1.6                         # from the middle of the palm


def slide(v, n):
    return v - n * v.dot(n)


def own_sides(m):
    """The pictures from the front had his left arm and leg on his right. Every limb goes to its own side."""
    arms = False
    for limb, parts, trunk in ((4, (4, 6, 8), 1), (10, (10, 12, 14), 0)):
        if (m[limb, 3] - m[limb + 1, 3]).dot(m[trunk, 0]) < 0:
            for k in parts:
                m[[k, k + 1]] = m[[k + 1, k]]
            arms = arms or limb == 4
    return arms


def close_hands(m, stick):
    """The closed glove of live.gd's arm() for the hands of a drawn pose, its thumb to the blade."""
    axis = unit(m[17, 3] - m[16, 3]) if stick else UP
    for s in (0, 1):
        elbow, palm = m[6 + s, 3], m[8 + s, 3]
        if np.linalg.norm(elbow - palm) < .5:
            continue
        wrist = unit(elbow - palm)
        off = palm - m[16, 3]
        held = stick and np.linalg.norm(slide(off, axis)) < 1.6 and -2 < off.dot(axis) < 20
        if held:
            tilt = min(math.asin(min(abs(wrist.dot(axis)), 1.)), .35)
            y = unit(slide(wrist, axis)) * math.cos(tilt) + axis * math.sin(tilt) * np.sign(wrist.dot(axis))
            t = unit(slide(axis, y))
        else:
            y, t = wrist, unit(slide(UP * .5 + m[1, 2], wrist))
        m[8 + s, 0], m[8 + s, 1], m[8 + s, 2], m[8 + s, 4] = -t, y, np.cross(-t, y), 0
        end = palm + y * WRIST
        line = (end - elbow) / LENGTH['Forearm']
        n = unit(line)
        z = unit(slide(m[6 + s, 2], n))
        m[6 + s, 0], m[6 + s, 1], m[6 + s, 2], m[6 + s, 4] = np.cross(n, z), line, z, 0


def finish():
    """The parts of one man as buffers."""
    p, n, u, i, f = map(np.vstack, (pos, nor, uv, info, tri))
    print('model', len(p), 'vertices', len(f), 'triangles')
    for a in (pos, nor, uv, info, tri):
        a.clear()
    return [p.astype('<f4').tobytes(), n.astype('<f4').tobytes(), u.astype('<f4').tobytes(), i.astype('<f4').tobytes(), f.astype('<i4').tobytes()]


body()
blobs = finish()
keeper = True
body()
blobs += finish()
if len(sys.argv) > 1:
    names, rows, table = poses(Path(sys.argv[1]))
else:
    with tempfile.TemporaryDirectory() as folder, tarfile.open(ROOT / 'hd/players/poses.tar.xz') as packed:
        packed.extractall(folder, filter='data')
        names, rows, table = poses(Path(folder))
print('poses', len(rows), 'names', len(names))
half = np.zeros((len(rows), 18, 4, 4), dtype='<f2')
half[:, :, :3, :3] = rows[:, :, :3]
half[:, :, 0, 3], half[:, :, 1, 3], half[:, :, 2, 3] = rows[:, :, 3, 0], rows[:, :, 3, 1], rows[:, :, 3, 2]
half[:, :, 3, :3] = rows[:, :, 4]
blobs += [table.tobytes(), half.tobytes(), json.dumps(names, separators=(',', ':')).encode()]
data = b''.join(len(b).to_bytes(4, 'little') + b for b in blobs)
size = len(data).to_bytes(4, 'little')
small = subprocess.run(['brotli', '-q', '11', '-w', '24', '-c'], input=data, capture_output=True, check=True).stdout
(ROOT / 'hd/pack/live/live.bin').write_bytes(b'NHL95LV2' + size + small)
print('live.bin', len(small), 'bytes')
out = ROOT / 'hd_pack/live'
if out.exists():
    (out / 'live.bin').write_bytes(b'NHL95LV1' + size + zlib.compress(data, 9))
    stamp = json.loads((ROOT / 'hd_pack/manifest.json').read_text())['stamp']
    (out / 'manifest.json').write_text(json.dumps({'version': 3, 'base': stamp, 'files': {'live.bin': hashlib.sha256((out / 'live.bin').read_bytes()).hexdigest()}}, indent=2))
