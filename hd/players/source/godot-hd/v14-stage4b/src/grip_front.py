"""Open the elbows in the upright front view without moving the stick."""

FRAMES = {172, 173, 369, 370, 380, 381}


def rest(pose):
    bones = pose['bones'].copy()
    for side in ('.L', '.R'):
        shoulder = bones['UpperArm'+side][0]
        x, y, z = shoulder
        palm = bones['Hand'+side][0]
        if side == '.L':
            elbow = [x+1.9, y-5.2, z+1.3]
        else:
            elbow = [x+2.9, y-5.4, z+.8]
        bones['UpperArm'+side] = [shoulder, elbow]
        bones['Forearm'+side] = [elbow, palm]
    return dict(pose, bones=bones)


def slide(co, owned, local):
    # After registration the shaft's two end cap centres give its final
    # camera-space direction. Slide the hands along the wood, tapering
    # the sleeve adjustment to zero at each elbow.
    a, b = co[owned['Shaft'][-16:]].reshape(2, 8, 3).mean(1)
    for side, fraction in (('.L', .054), ('.R', .035)):
        shift = (b-a)*fraction
        fore = 'Forearm'+side
        co[owned['Hand'+side]] += shift
        co[owned[fore]] += local[fore][:, 1, None].clip(0, 1)*shift
