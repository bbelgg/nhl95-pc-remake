"""Raise the faceoff centers to the height of the original sprites.

Rig camera coordinates: +y up, one unit is one original pixel. The blade stays
where it is and the skates stay on their ice line. Bone lengths of the arms and
legs are kept; only their joints move.
"""
import copy
import numpy as np

# Units to add at the head. The registered box then sets the exact height.
RISE = {359: 2.9, 360: 5.8, 361: 3.9, 362: 2.9, 363: 3.9,
        364: 2.9, 365: 2.9, 366: 3.9, 367: 2.9, 368: 2.9}

# Extra room between the stick and the hips, so no glove shows through them.
CLEAR = 1.6

# How far a player drops the lower shoulder towards the ice.
ROLL = 1.5


def behind(steered, plain):
    """Keep the stick in front of a player who faces away from the camera.

    The steering step brings it to the camera side, over his back.
    """
    p = copy.deepcopy(steered)
    b = p['bones']
    b['Shaft'][0] = list(plain['bones']['Shaft'][0])
    b['Shaft'][0][2] -= CLEAR
    z = plain['bones']['Blade'][0][2]-CLEAR
    b['Shaft'][1][2] = z
    for end in b['Blade'][:2]:
        end[2] = z
    return p


def joint(root, end, old_root, old_joint, old_end):
    """Two-bone IK, bending the way the old joint did."""
    a = np.linalg.norm(old_joint-old_root)
    c = np.linalg.norm(old_joint-old_end)
    axis = end-root
    span = np.linalg.norm(axis)
    axis = axis/span
    pole = old_joint-.5*(old_root+old_end)
    pole = pole-axis*(axis@pole)
    if span >= a+c:
        k = a/(a+c)
        return root+axis*span*k
    along = (span**2+a*a-c*c)/(2*span)
    return root+along*axis+pole/np.linalg.norm(pole)*np.sqrt(max(0., a*a-along**2))


def solve(p, f):
    p = copy.deepcopy(p)
    old = {k: [np.asarray(q, dtype=float) for q in v[:2]] for k, v in p['bones'].items()}
    b = p['bones']
    rise = RISE[f]
    up = np.array([0., 1., 0.])
    face = 1. if p['facing'] == 1 else -1.
    hips = up*rise*.58
    # Less fold in the back: the shoulders come up and in over the hips.
    chest = up*rise + np.array([0., 0., -face*.30*rise])

    def put(name, a, c):
        b[name][:2] = [a.tolist(), c.tolist()]

    pelvis = old['Pelvis'][0]+hips
    neck = old['Neck'][0]+chest
    put('Pelvis', pelvis, old['Pelvis'][1]+hips)
    put('Spine', pelvis, neck)
    put('Neck', neck, old['Neck'][1]+chest)
    put('Head', old['Head'][0]+chest, old['Head'][1]+chest)

    for side in ('.L', '.R'):
        hip = old['Hip'+side][1]+hips
        ankle = old['Skate'+side][0]
        knee = joint(hip, ankle, old['Thigh'+side][0], old['Thigh'+side][1], ankle)
        put('Hip'+side, pelvis, hip)
        put('Thigh'+side, hip, knee)
        put('Shin'+side, knee, ankle)

    # The butt of the stick follows the hips. The blade does not move.
    # With the blade down on the dot the top glove is up by the chest instead.
    top, heel = old['Shaft']
    down = f in (360, 361, 362)
    top = top+(chest*[1., 1., 0.] if down else hips)
    if not p['blade']:
        heel = heel+hips
        put('Blade', old['Blade'][0]+hips, old['Blade'][1]+hips)
    put('Shaft', top, heel)
    if down:
        # The lower glove goes as far down the shaft as the arm allows.
        side = max(p['grips'], key=p['grips'].get)
        arm = side[-2:]
        reach = sum(np.linalg.norm(np.subtract(*old[k+arm])) for k in ('UpperArm', 'Forearm'))
        shoulder = old['UpperArm'+arm][0]+chest
        low = p['grips'][side]
        while low > .3 and np.linalg.norm(top+low*(heel-top)-shoulder) > reach-.35+ROLL:
            low -= .005
        p['grips'] = dict(p['grips'], **{side: low})
    for side in ('.L', '.R'):
        shoulder = old['UpperArm'+side][0]+chest
        palm = top+p['grips']['Hand'+side]*(heel-top)
        reach = sum(np.linalg.norm(np.subtract(*old[k+side])) for k in ('UpperArm', 'Forearm'))
        gap = palm-shoulder
        over = np.linalg.norm(gap)-(reach-.35)
        if over > 0:
            # Roll the shoulder down towards a low hand, as a player does.
            shoulder = shoulder+gap/np.linalg.norm(gap)*over
        elbow = joint(shoulder, palm, old['UpperArm'+side][0], old['UpperArm'+side][1], old['Forearm'+side][1])
        put('Clavicle'+side, neck, shoulder)
        put('UpperArm'+side, shoulder, elbow)
        put('Forearm'+side, elbow, palm)
        cuff = (elbow-palm)/np.linalg.norm(elbow-palm)
        put('Hand'+side, palm, palm+cuff)
        p.setdefault('stretch', {})[side] = round(max(0., over), 2)
    return p
