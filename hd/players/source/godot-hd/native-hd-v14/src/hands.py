"""Reorient the skater's gauntlets after blade registration."""

import numpy as np


def _unit(v):
    return v / max(np.linalg.norm(v), 1e-6)


def _pads(glove, pieces):
    # rig.build submits the Gauntlet children in mesh order. Move whole
    # pads so the raised seams stay with their respective knuckles.
    result = glove.copy()
    offset = 0
    for vertices, _, material in pieces:
        pad = result[offset:offset+len(vertices)]
        offset += len(vertices)
        if not len(pad):
            continue
        center = (pad.max(0)+pad.min(0))*.5
        if material.name.startswith('Leather'):
            if center[0] < -1.35:  # Opposing thumb, clear of the index pad.
                pad[:, 0] -= .26
                pad[:, 1] -= .16
                pad[:, 2] += .22
            else:
                pad[:, 0] = .83*pad[:, 0] + .23*center[0]
                pad[:, 2] += .11
        elif material.name.startswith('Steel'):
            pad[:, 0] += .06*center[0]
            pad[:, 2] += .11
    return result


def hold(co, p, owned, local, R):
    if p['goal'] or not p['shaft'] or not p.get('grips'):
        return
    shaft = owned['Shaft']
    a, b = co[shaft[-16:]].reshape(2, 8, 3).mean(1)
    axis = (b-a)/1.15
    anchor = a+.14*axis
    d = _unit(axis)
    draw = p.get('action') == 'draw'
    # Keep the original cap rings and tape materials, extending only the
    # negative end. Flare the knob just outside the pinky.
    t = R.local_coords['Shaft'][:, 1, None]
    radial = co[shaft] - (anchor+t*axis)
    co[shaft] += np.minimum(t, 0)*(3.22/.14*d-axis)
    co[shaft] += np.where(t < -.12, .43, np.where(t < 0, .17, 0))*radial

    for name in ('Hand.L', 'Hand.R'):
        fore = 'Forearm'+name[-2:]
        u = R.local_coords[fore][:, 1]
        arm = co[owned[fore]]
        elbow = arm[np.abs(u+.04) < .01].mean(0)
        f = p['grips'].get(name)
        if f is None:
            # Let the free hand hang along the forearm, rolled slightly
            # inward. Its wrist already follows the registered sleeve.
            palm = arm[np.abs(u-1) < .01].mean(0)
            wrist = y = _unit(elbow-palm)
            x = _unit(np.cross(y, [0., .25, 1.]))
            z = _unit(np.cross(x, y))
        else:
            palm = anchor+f*axis
            wrist = _unit(elbow-palm)
            x = d*(-1 if f == 0 or draw else 1)
            tangent = wrist-np.dot(wrist, d)*d
            if np.linalg.norm(tangent) < .025:
                tangent = np.cross(d, np.eye(3)[np.argmin(np.abs(d))])
            y = _unit(tangent)
            z = _unit(np.cross(x, y))
            if (z[2] < 0) == (f == 0 or draw):
                z = -z
        glove = _pads(local[name], R.pieces[4])
        q = glove @ np.stack((.88*x, .95*y, .96*z))
        # Keep the fingers fixed on the shaft while turning the cuff.
        blend = np.clip((glove[:, 1:2]-.25)/1.55, 0, 1)
        q += blend*blend*(3-2*blend)*(wrist-y)*1.48
        co[owned[name]] = palm+q
        co[owned[fore]] += np.clip(u[:, None], 0, 1)**2*wrist*.8
