"""Place the gloves in the native rig's camera plane before registration."""

from math import dist, hypot, sin, sqrt


def _add(a, b, weight=1.0):
    return [x + weight*y for x, y in zip(a, b)]


def _unit(v):
    length = max(hypot(*v), 1e-8)
    return [x / length for x in v]


def _reject(v, axis):
    return _add(v, axis, -sum(x*y for x, y in zip(v, axis)))


# Heel offsets from the skate pivot (right, down) and projected toe
# slope. The renderer mirrors the complete registered pose for a lefty.
# Keep the rear diagonal above the pivot to convey depth on the ice.
_SKATE = {
    5: (16, -4, -.48), 10: (17, 2, 0), 30: (-17, 2, 0), 35: (-16, -4, -.48),
    65: (-12, 5, .47),
    80: (-11, -3, -.65), 81: (16, -1, -.26),
    86: (-22, 0, .28), 87: (-20, -3, -.32), 88: (11, 1, -.55),
    94: (-19, 1, 0), 95: (-17, -4, -.43),
}
for phase, swing in enumerate((0., 1., 0., -1.)):
    # A shallow sweep over each four-frame cycle avoids a different
    # apparent stick length at each foot contact.
    _SKATE[51+phase] = (18+swing, .5+swing*.5, -.08)
    _SKATE[56+phase] = (14+swing, 5+swing*.6, .48)
    _SKATE[61+phase] = (10+swing, 4+swing*.5, .42)
    _SKATE[66+phase] = (-14-swing, 5+swing*.6, .48)
    _SKATE[71+phase] = (-18-swing, .5+swing*.5, -.08)
    if phase < 3:
        _SKATE[76+phase] = (-17-swing, -5+swing*.5, -.55)


def _skate_blade(pose, bones, source):
    dx, dy, slope = _SKATE[source]
    x, y = pose['size'][2:]
    z = bones['Shaft'][1][2]
    if source == 66:
        z = 7.3  # Same depth as the rest of the diagonal cycle.
    heel = [x+dx, -y-dy, z]
    ux, uy = _unit([1 if dx > 0 else -1, slope])
    toe = _add(heel, [ux, -uy, 0], 4.4)
    bones['Blade'] = [heel, toe]
    # Registration fits the evaluated tape into this screen-space box.
    # Update it together with the rig so registration preserves the sweep.
    cx, cy = heel[0]+2.2*ux, -heel[1]+2.2*uy
    w, h = .68+2.1*abs(ux), .86+1.9*abs(uy)
    return heel, [cx-w, cy-h, cx+w, cy+h]


def fit(pose: dict) -> dict:
    source = pose.get('source', pose.get('pose_id'))
    # Rear three-quarter glide uses a single wrist. Keep the glove on its
    # existing pivot and let the stick extend toward the far edge of the ice.
    if source==89 and pose.get('bank')=='base' and pose.get('action')=='edge' and len(pose.get('grips',{}))==1:
        bones=pose['bones'].copy()
        top=bones['Shaft'][0]
        x,y=pose['size'][2:]
        heel=[x+17.,-y+1.6,-5.8]
        bones['Shaft']=[top,heel]
        bones['Blade']=[heel,_add(heel,[4.1,1.3,0])]
        return dict(pose,bones=bones,blade=[x+16.3,y-3.8,x+21.8,y-.65])
    # Retain bespoke lunges, falls, one-handed reaches and goalies.
    if (pose.get('goal') or not pose.get('shaft') or len(pose.get('grips', {})) != 2
            or source in (264, 265, 272, 273, 274)):
        return pose

    bones = pose['bones'].copy()
    upper, lower = sorted(pose['grips'], key=pose['grips'].get)
    start, heel = bones['Shaft']
    skating = pose.get('bank') == 'motion' and not pose.get('carry') and source in _SKATE
    if skating:
        heel, blade = _skate_blade(pose, bones, source)
        pose = dict(pose, blade=blade)
    waist = bones['Pelvis'][0]
    draw = pose.get('action') == 'draw'
    shot = pose.get('bank') == 'release'
    forward = sin(bones['Head'][2])
    facing = 1 if pose['facing'] == 1 else -1

    # Lower the butt progressively as it approaches shoulder height.
    # Let the hands lead a turn instead of folding back into the chest.
    excess = max(0., start[1]-waist[1]-(1.4 if shot else .55))
    drop = excess * (.42 if shot else .86)
    top = _add(start, [0 if draw else .39*forward, -1, .14*facing], drop)
    # Side-on sprint cycles use the top hand alone. The free glove
    # follows the shoulder through the stride, including mirrored views.
    sprint = (pose.get('action') == 'stride' and not shot and not pose.get('carry')
              and source in (51, 52, 53, 54, 66, 71, 72, 73, 74))
    if sprint:
        shoulder = bones['UpperArm'+lower[-2:]][0]
        swing = {1: 4.2, 2: 2.8, 3: 1.6, 4: 2.8}[source % 5]
        if forward > 0:
            free = _add(shoulder, [-forward*(swing+4.3), -4.1, -1.2])
        else:
            free = _add(shoulder, [-forward*(swing+2.2), -5.6, 1.3])
        if source == 66 and not skating:
            # Depth alone hides most of this short diagonal in projection.
            top = _add(top, [-2.4, 3.2, .4])
        else:
            top = _add(top, [-.7*forward, 1., .35])
    elif not draw and not shot and pose.get('blade'):
        # Keep a visible run of wood below the lower glove on short views.
        delta = _add(top, heel, -1)
        top = _add(top, _unit([delta[0], delta[1], 0]),
                   max(0., min(3., 12.6-hypot(*delta[:2]))))
    gap = dist(bones[upper][0], bones[lower][0])
    if draw:
        gap = max(7.4, gap)
    elif not shot:
        gap = max(6.95, min(7.45, gap+.5-.07*excess))

    # Slide the butt toward a reaching shoulder if necessary. Rotate
    # around the fixed heel each iteration, keeping the top grip at zero.
    for _ in range(9):
        axis = _unit(_add(heel, top, -1))
        span = dist(top, heel)
        fraction = min(.83, gap/max(span, .001))
        palm = _add(top, axis, span*fraction)
        for hand, target in ((lower, palm), (upper, top)):
            if sprint and hand == lower:
                continue
            arm = bones['UpperArm'+hand[-2:]][0]
            reach = _add(arm, target, -1)
            top = _add(top, _unit(reach), .8*max(0., hypot(*reach)-11.1))

    shaft = _add(heel, top, -1)
    axis = _unit(shaft)
    bones['Shaft'] = [top, heel]
    grips = {upper: 0., lower: min(.83, gap/max(.001, hypot(*shaft)))}
    if sprint:
        del grips[lower]
    for hand in (upper, lower):
        side = hand[-2:]
        shoulder, old_elbow = bones['UpperArm'+side][:2]
        palm = free if hand not in grips else _add(top, shaft, grips[hand])
        reach = _add(palm, shoulder, -1)
        # Keep the original bend plane through the skating cycle, biasing
        # the elbow outward and down as the upper hand leaves the chest.
        bend = _add(old_elbow, shoulder, -1)
        pole = [-1 if side == '.L' else 1, -.65, -.45*facing]
        if hand not in grips:
            pole = [-forward, -.5, .45*facing]
        bend = _reject(_add(bend, pole, 1.8), _unit(reach))
        height = sqrt(max(.64, 5.2**2 - .25*hypot(*reach)**2))
        elbow = _add(_add(shoulder, reach, .5), _unit(bend), height)
        wrist = _add(elbow, palm, -1)
        cuff = _unit(_reject(wrist, axis) if hand in grips else wrist)
        bones['UpperArm'+side] = [shoulder, elbow]
        bones['Forearm'+side] = [elbow, palm]
        bones[hand] = [palm, _add(palm, cuff)]
    return dict(pose, bones=bones, grips=grips)
