"""Six phases of the lateral stop in camera coordinates."""
import numpy as np


def solve(p, f, phase):
    assert f in (148, 149, 156, 157)
    b = p['bones']
    sign = 1 if f < 156 else -1
    # Ease the pelvis towards the extended skate as the inside knee loads.
    # Measure from the planted foot so the earlier four-phase compression
    # doesn't add a second bounce. Keep both registered ankles and wrists.
    anchor = np.array(b['Skate.L' if sign > 0 else 'Skate.R'][0])
    if f == 157:
        anchor[1] -= 1.
    rise = (7.25, 6.04, 5.12, 5.34, 6.05, 6.97)[phase]
    transfer = (2.24, 2.82, 3.56, 4.12, 4.45, 4.66)[phase]
    hip = np.array([anchor[0]+sign*transfer, anchor[1]+rise, -.47])
    hips = hip - b['Pelvis'][0]
    chest = np.array(b['Spine'][1])
    lean = (-1.84, -1.57, -1.12, -.77, -.43, -.16)[phase]
    target = hip + [sign*lean, (7.88 if sign > 0 else 8.67), 2.95]
    shoulders = target - chest

    def shift(name, start, end):
        bone = b[name]
        bone[:2] = [(bone[0]+start).tolist(), (bone[1]+end).tolist()]

    def bend(upper, lower, delta):
        root, joint = np.asarray(b[upper][:2])
        end = np.array(b[lower][1])
        a, c = joint-root, joint-end
        root += delta
        axis = end-root
        span = np.linalg.norm(axis)
        axis /= span
        pole = joint + .5*delta - root
        pole -= axis * (axis @ pole)
        along = (span**2 + a@a - c@c)/(2*span)
        radius = np.sqrt(max(0., a@a - along**2))
        joint = root + along*axis + pole*(radius/np.linalg.norm(pole))
        b[upper][:2] = [root.tolist(), joint.tolist()]
        b[lower][0] = joint.tolist()

    # With the far glove across the body the shoulder must roll forward
    # to keep the near sleeve from pulling completely straight.
    offsets = {}
    for side in ('.L', '.R'):
        offset = shoulders.copy()
        if sign < 0 and side == '.L':
            clav = b['Clavicle.L']
            vec = np.subtract(clav[1], clav[0])
            rolled = np.array([-3.34, -.48, 1.56])
            offset += rolled*np.linalg.norm(vec)/np.linalg.norm(rolled) - vec
        arm = np.asarray(b['UpperArm'+side][:2])
        wrist = np.array(b['Forearm'+side][1])
        reach = np.linalg.norm(arm[1]-arm[0])+np.linalg.norm(wrist-arm[1])
        width = np.linalg.norm(arm[0]-chest)
        for _ in range(10):
            gap = wrist - (arm[0]+offset)
            span = np.linalg.norm(gap)
            if span <= reach-.32:
                break
            vec = arm[0]+offset+gap*(1.-(reach-.34)/span)-target
            offset = target + vec*width/np.linalg.norm(vec) - arm[0]
        offsets[side] = offset

    shift('Pelvis', hips, hips)
    shift('Spine', hips, shoulders)
    head = shoulders + np.array([sign*.38, -.2, .14])
    shift('Neck', shoulders, head)
    shift('Head', head, head)
    b['Head'][2] = sign*(.81, .59, .38, .31, .48, .72)[phase]
    for side, offset in offsets.items():
        shift('Hip'+side, hips, hips)
        bend('Thigh'+side, 'Shin'+side, hips)
        shift('Clavicle'+side, shoulders, offset)
        bend('UpperArm'+side, 'Forearm'+side, offset)

    # Keep one edge planted while the other skate sweeps into the stop.
    # Return it towards the hip before the outgoing stride.
    amount=(.50,.24,.08,0.,.14,.42)[phase]
    if amount:
        side='.R' if sign>0 else '.L'
        skate=b['Skate'+side]
        root,knee=np.array(b['Thigh'+side][:2])
        foot=np.array(skate[0])
        delta=(anchor-foot)*amount
        delta[1]=.55*amount
        end=foot+delta
        a=np.linalg.norm(knee-root)
        c=np.linalg.norm(knee-foot)
        axis=end-root
        span=np.linalg.norm(axis)
        axis/=span
        pole=knee-root
        pole-=axis*(axis@pole)
        along=(span**2+a*a-c*c)/(2*span)
        joint=root+along*axis+pole*np.sqrt(max(0.,a*a-along*along))/np.linalg.norm(pole)
        b['Thigh'+side][1]=joint.tolist()
        b['Shin'+side][:2]=[joint.tolist(),end.tolist()]
        shift('Skate'+side,delta,delta)
        assert abs(np.linalg.norm(joint-root)-a)<.01 and abs(np.linalg.norm(joint-end)-c)<.01
    return p
