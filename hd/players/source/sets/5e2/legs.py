"""Repair reversed knee bends in registered sprite coordinates."""
import math
import numpy as np


def solve(p, f):
    if p.get("approved") or p.get("partial") or f in (264, 265):
        return []
    b = p["bones"]
    head = b.get("Head", ())
    if len(head) < 3:
        return []
    issues = []
    for side in (".L", ".R"):
        thigh = b.get("Thigh" + side)
        shin = b.get("Shin" + side)
        skate = b.get("Skate" + side, ())
        if not thigh or not shin or len(skate) < 3:
            continue
        hip, knee, ankle = np.asarray([thigh[0], shin[0], skate[0]], dtype=float)
        axis = ankle - hip
        # A low save or a prone player can legitimately fold the leg back.
        # Require a loaded leg and agreement between helmet and blade yaw.
        if axis[1] > -5 or math.cos(head[2] - skate[2]) < .75:
            continue
        bend = knee - hip
        bend -= axis * (bend @ axis / (axis @ axis))
        if any(bend[0]*math.sin(yaw) + bend[2]*math.cos(yaw) >= -1
               for yaw in (head[2], skate[2])):
            continue
        # Reflect in the hip-ankle plane perpendicular to the forward
        # component of flexion. Preserve both lengths and the pad stagger.
        pole = np.array([math.sin(head[2]), 0., math.cos(head[2])])
        pole -= axis * (pole @ axis / (axis @ axis))
        fixed = knee - 2 * pole * (bend @ pole / (pole @ pole))
        thigh[1] = fixed.tolist()
        shin[0] = fixed.tolist()
        issues.append("reversed_knee" + side)
    return issues
