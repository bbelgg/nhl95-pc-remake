"""Conservative skater arm corrections in rig camera coordinates."""
import numpy as np


def unit(v):
    return v / max(np.linalg.norm(v), 1e-8)


def solve(p, f):
    if (p.get('goal') or p.get('partial') or not p.get('shaft')
            or p.get('bank') not in ('motion', 'base', 'release')
            or p.get('action') == 'draw' or not p.get('grips')
            or not (0 <= f < 96 or 144 <= f < 184 or p.get('bank') == 'release')):
        return []
    b = p['bones']
    axis = unit(np.subtract(*b['Shaft']))
    issues = []
    for side in ('.L', '.R'):
        hand = 'Hand'+side
        upper, fore = 'UpperArm'+side, 'Forearm'+side
        shoulder, elbow = np.asarray(b[upper][:2], dtype=float)
        palm = np.asarray(b[hand][0], dtype=float)
        if hand not in p['grips']:
            # In profile the old elbow led the glove, reversing the bend.
            # Swing the upper arm behind the torso and let the glove
            # follow below the elbow through the four stride keys.
            source = p.get('source', f)
            if (p['action'] != 'stride' or p.get('carry')
                    or source not in (51,52,53,54,66,71,72,73,74)):
                continue
            back = 1 if source >= 66 else -1
            swing = (1., .5, 0., .5)[source%5-1]
            outward = unit(shoulder - np.asarray(b['Spine'][1]))
            elbow = shoulder + 5.2*unit(np.array([back*(3.4+1.6*swing),
                                                  -3.1+2.25*swing, 0.]) + outward*1.25)
            cuff = unit(np.array([back*(2.15-2.55*swing), 4.7, 0.]) - outward*.45)
            palm = elbow - 5.2*cuff
            issues.append('free_arm')
        else:
            # Keep both hands registered. Allow a shallow elbow bend
            # when a fully extended sleeve lies parallel to the shaft.
            wrist = unit(elbow-palm)
            if abs(wrist@axis) < (.95 if p.get('bank') == 'release' else .91):
                continue
            line = unit(palm-shoulder)
            center = shoulder + line*((elbow-shoulder)@line)
            radius = elbow-center
            radius = unit(radius)*max(np.linalg.norm(radius),2.45)
            theta = np.deg2rad(np.arange(-85, 86, 5))[:, None]
            candidates = center + np.cos(theta)*radius + np.sin(theta)*np.cross(line,radius)
            bend = np.abs((candidates-palm)@axis)/np.maximum(np.linalg.norm(candidates-palm,axis=1),1e-8)
            travel = np.linalg.norm(candidates-elbow,axis=1)
            inward = (elbow-candidates)@unit(shoulder-np.asarray(b['Spine'][1]))
            cost = (np.maximum(0.,bend-.67)**2 + .002*travel**2
                    + .012*np.maximum(0.,inward-.45)**2
                    + .025*np.maximum(0.,candidates[:,1]-shoulder[1])**2)
            i = np.argmin(cost)
            if bend[i] > abs(wrist@axis)-.075:
                continue
            elbow = candidates[i]
            cuff = unit(elbow-palm-axis*((elbow-palm)@axis))
            issues.append('grip_wrist')
        b[upper] = [shoulder.tolist(), elbow.tolist()]
        b[fore] = [elbow.tolist(), palm.tolist()]
        b[hand] = [palm.tolist(), (palm+cuff).tolist()]
    return sorted(set(issues))
