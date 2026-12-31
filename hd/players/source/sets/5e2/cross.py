"""Projected ankle paths for the diagonal-to-profile crossover."""
import math
import numpy as np

FRAMES = (86, 87, 89, 90)

# Local camera coordinates, x trailing and y raised. Keep the outside
# runner behind for the first half of the transfer, clear the loaded
# runner before setting it down, then allow the inside edge to recover.
# Rows give outside x/y and inside x/y in native rig units.
DIAGONAL = (
    (3.2, .2, -3.2, 1.8),
    (5.0, .3, -4.6, .1),
    (4.4, .9, -4.3, -.3),
    (2.6, 2.0, -3.4, -.7),
    (-.7, 3.2, -1.7, -1.1),
    (-3.6, 1.6, .9, -.8),
    (-3.8, .2, 2.1, 1.5),
    (-.5, -.5, .2, 3.8),
)
PROFILE = (
    (2.8, 1.2, -2.4, .4),
    (4.0, 2.6, -2.6, -1.2),
    (3.6, 2.9, -2.5, -1.2),
    (2.2, 3.2, -2.0, -1.2),
    (-.6, 3.1, -.4, -1.3),
    (-3.3, 1.2, 2.3, -.9),
    (-3.8, -.6, 2.6, 1.4),
    (-.7, -1.1, .9, 3.4),
)


def solve(p, f, phase):
    if f not in FRAMES:
        return p
    b = p['bones']
    diag = f in (87, 89)
    mirror = 1 if f in (86, 87) else -1
    # Anchor in registered sprite coordinates across changes of source cel.
    cx, cy = {87: (-2., 4.3), 89: (-5., .4),
              86: (-4., 3.5), 90: (.5, 1.7)}[f]
    x, y = p['size'][2:]
    path = (DIAGONAL if diag else PROFILE)[int(phase) % 8]
    yaw = f % 8 * math.pi / 4.
    sn, cs = math.sin(yaw), math.cos(yaw)
    forward = np.array([sn, .52*cs, -.854*cs])
    lateral = np.array([cs, -.52*sn, .854*sn])
    outside = '.R' if f == 87 else '.L'
    for side in ('.L', '.R'):
        i = 0 if side == outside else 2
        skate = b['Skate'+side]
        old = np.array(skate[0])
        ankle = np.array([x+cx+mirror*path[i], -y+cy+path[i+1], old[2]])
        hip = np.array(b['Thigh'+side][0])
        axis = ankle-hip
        sign = np.sign((hip-b['Pelvis'][0]) @ lateral)
        pole = forward + .18*sign*lateral
        pole -= axis * (pole @ axis / (axis @ axis))
        bend = np.clip(math.sqrt(max(0., 6.55**2 - .25*(axis @ axis))), 1.6, 4.42)
        knee = .5*(hip+ankle) + pole*(bend/np.linalg.norm(pole))
        b['Thigh'+side][1] = knee.tolist()
        b['Shin'+side][:2] = [knee.tolist(), ankle.tolist()]
        skate[:2] = [ankle.tolist(), (skate[1]+(ankle-old)).tolist()]
    return p
