"""Offline skid compression for the Stage 5D.1 preview."""
from copy import deepcopy
from math import cos, sin, pi, sqrt
import numpy as np


def solve(p, f, phase):
    pose = deepcopy(p)
    bones = pose['bones']
    # Each heading has a pair of blade registrations. Both share the skid axis.
    angle = ((f - 144) // 2) * pi / 4
    skid = np.array([sin(angle), .52*cos(angle), -.854*cos(angle)])
    up = np.array([0., .854, .52])
    # Catch the edges, compress, then ease the shoulders back over the feet.
    depth = (.48, 1.24, 1.51, 1.02)[phase]
    lean = (.43, 1.15, .95, .40)[phase]
    hips = -depth*up - .62*lean*skid
    shoulders = hips - lean*skid
    head = shoulders + .17*lean*skid

    def shift(name, start, end):
        bone = bones[name]
        bone[0] = (bone[0] + start).tolist()
        bone[1] = (bone[1] + end).tolist()

    def bend(upper, lower, offset):
        # Keep the original bend plane and segment lengths wherever reachable.
        # The distal end is the registered wrist or ankle and never moves.
        root, joint = map(np.asarray, bones[upper][:2])
        end = np.asarray(bones[lower][1])
        a, b = joint-root, joint-end
        root = root + offset
        axis = end-root
        span = max(np.linalg.norm(axis), 1e-6)
        axis /= span
        pole = joint + .5*offset - root
        pole -= axis * (axis @ pole)
        along = np.clip((span*span + a@a - b@b)/(2*span), .2*span, .8*span)
        radius = sqrt(max(.25, a@a - along*along))
        joint = root + axis*along + pole*(radius/max(np.linalg.norm(pole), 1e-6))
        bones[upper][:2] = [root.tolist(), joint.tolist()]
        bones[lower][0] = joint.tolist()

    shift('Pelvis', hips, hips)
    shift('Spine', hips, shoulders)
    shift('Neck', shoulders, head)
    shift('Head', head, head)
    for side in ('.L', '.R'):
        shift('Hip'+side, hips, hips)
        bend('Thigh'+side, 'Shin'+side, hips)
        shift('Clavicle'+side, shoulders, shoulders)
        bend('UpperArm'+side, 'Forearm'+side, shoulders)
    return pose
