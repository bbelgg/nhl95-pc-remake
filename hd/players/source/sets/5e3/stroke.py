"""The Stage 5D forward stroke, and an evenly loaded glide that stands taller.

Hips settle and rock over the pushing skate and the trailing skate reaches
further back. The stick, blade and gloves stay where the native pose has them.
"""
import copy
import math
import numpy as np

import centers

# How much a coasting skater straightens up, in original pixels at the head.
# The original glide stands this much taller than its strides, limited so the
# head stays within 96 % of the original height, like the other skaters.
RISE = {15: 1.7, 25: 1.7, 40: 1.1, 55: .7, 60: 1., 70: .85, 75: .35}


def unit(v):
    return v / max(np.linalg.norm(v), 1e-8)


def solve(p, f):
    p = copy.deepcopy(p)
    b = p['bones']
    heading = (f % 40)//5*math.pi/4
    sn, cs = math.sin(heading), math.cos(heading)
    F = np.array([sn, .52*cs, -.854*cs])
    S = np.array([cs, -.52*sn, .854*sn])
    U = np.array([0., .854, .52])
    old = np.array(b['Pelvis'][0])
    if f % 5:
        a = (((f % 5-1)*2+p.get('tick', 0)*.20) % 8)*math.pi/4
        rock, load = math.cos(a), (1.-math.cos(2*a))*.5
        delta = (S*.92*rock+U*(.56*load-.77))*.75
    else:
        delta = np.zeros(3)
    tip = delta*.84+F*.35

    def shift(name, *by):
        for i, adj in enumerate(by):
            b[name][i] = (np.asarray(b[name][i])+adj).tolist()
    shift('Pelvis', delta, delta)
    shift('Spine', delta, tip)
    shift('Neck', tip, tip*.78)
    shift('Head', tip*.78, tip*.78)
    for side in ('.L', '.R'):
        shift('Clavicle'+side, tip, tip)
        shift('UpperArm'+side, tip, tip*.4)
        shift('Forearm'+side, tip*.4, np.zeros(3))
    # Which hip is on which side of the body, from the projected separation.
    sign = 1 if (np.asarray(b['Thigh.R'][0])-b['Thigh.L'][0]) @ S >= 0 else -1
    for side, s in (('.L', -sign), ('.R', sign)):
        hip = old+delta+S*(s*1.76)
        ankle0 = np.array(b['Skate'+side][0])
        knee0 = np.array(b['Shin'+side][0])
        reach = max(0., min(1., (old-ankle0) @ F*.17))
        ankle = ankle0+S*s*(.42+.86*reach)-F*reach*.95+U*reach*.35
        axis = ankle-hip
        pole = F+.16*S*s
        pole -= axis*(pole @ axis)/max(.001, axis @ axis)
        bend = np.clip(math.sqrt(max(0., 6.55**2-(axis @ axis)*.25)), 1.6, 3.85)
        knee = ((hip+ankle)*.5+unit(pole)*bend)*.55+knee0*.45
        b['Hip'+side] = [(old+delta).tolist(), hip.tolist()]
        b['Thigh'+side] = [hip.tolist(), knee.tolist()]
        b['Shin'+side] = [knee.tolist(), ankle.tolist()]
        skate = b['Skate'+side]
        skate[1] = (np.array(skate[1])+ankle-ankle0).tolist()
        skate[0] = ankle.tolist()
        if len(skate) > 2:
            skate[2] -= s*.12*reach
    if f in RISE:
        centers.RISE[f] = RISE[f]
        p = centers.solve(p, f)
    return p
