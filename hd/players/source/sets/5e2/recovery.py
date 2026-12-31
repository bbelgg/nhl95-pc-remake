"""Recover the stick from the grounded 326 cel into the moving 30 cel."""
import numpy as np


def unit(v):
    return v / max(np.linalg.norm(v), 1e-8)


def solve(p, segment, step, target):
    """Adjust the eight rising keys of anim 1665, in unflipped rig space."""
    if segment not in (3, 4):
        return p
    b = p['bones']
    end = target['bones']
    x, y = p['size'][2:]
    tx, ty = target['size'][2:]
    pivot = np.array([x, -y, 0.])
    shift = pivot - [tx, -ty, 0.]
    i = 4*(segment-3) + step
    t = (.10, .23, .36, .49, .62, .75, .88, .97)[i]

    # Roll the blade around its centre. The evaluated tape is fitted to
    # a screen-space rectangle, so the rectangle must follow both endpoints.
    start = pivot + [-28., -20.5, 6.]
    finish = np.mean(end['Blade'], axis=0) + shift
    centre = (1-t)*start + t*finish
    angle = np.deg2rad(-57 - 123*t)
    axis = np.array([np.cos(angle), np.sin(angle), 0.])
    half = (2.5 - .3*t)*axis
    heel = centre - half
    b['Blade'] = [heel, centre + half]
    w, h = [.68, .86] + np.abs(axis[:2])*[2.1, 1.9]
    cx, cy = centre[:2]*[1,-1]
    p['blade'] = [cx-w, cy-h, cx+w, cy+h]

    # Keep the original glove on the butt throughout the rise. The other
    # glove comes off the ice and reaches for its skating grip.
    top = (1-t)*(pivot + [-7.95,-2.96,6.]) + t*(end['Shaft'][0]+shift)
    b['Shaft'] = [top, heel]
    p['grips'] = {'Hand.L': 0.}
    reach = target['grips']['Hand.R']
    turn = (0.,0.,0.,0.,.16,.41,.69,.91)[i]
    for side in ('.L', '.R'):
        hand, arm = 'Hand'+side, 'UpperArm'+side
        shoulder = (1-turn)*np.asarray(b[arm][0]) + turn*(end[arm][0]+shift)
        b['Clavicle'+side][1] = shoulder
        if side == '.L':
            palm = top
            pole = np.array([-3.,-1.,-1.])
        else:
            contact = top + reach*(heel-top)
            gather = (0.,0.,0.,0.,.12,.4,.76,1.)[i]
            free = pivot + [(3.2,4.2,4.,2.,0.,-2.,-4.,-6.)[i],5.,3.]
            palm = (1-gather)*free + gather*contact
            pole = np.array([3.,1.,1.5])
            if gather == 1.:
                p['grips'][hand] = reach
        # Bend around the shoulder-palm line and favour the outgoing
        # sleeve orientation once the skater turns back into the stride.
        line = unit(palm-shoulder)
        mid = (shoulder+palm)*.5
        pole = (1-turn)*pole + turn*(end[arm][1]+shift-mid)
        radius = np.sqrt(max(1., 5.3**2 - np.sum((mid-palm)**2)))
        elbow = mid + radius*unit(pole - line*(pole@line))
        b[arm] = [shoulder, elbow]
        b['Forearm'+side] = [elbow, palm]
        b[hand] = [palm, palm+unit(elbow-palm)]
    return p
