"""V14 impact poses in native sprite coordinates. Keep blade and pivot registration."""
import math
import numpy as np


# Roll in the image plane, shoulder height and projected leg reach.
# The two heavy-hit banks are shared between four approach directions each.
POSES = {
    273: (130, 6, 9),
    275: (18, 6, 8),
    624: (12, 7, 9), 625: (62, 6, 8), 626: (126, 7, 10), 627: (166, 8, 11),
    628: (-168, 7, 8), 629: (-128, 7, 10), 630: (-57, 6, 9), 631: (-13, 8, 11),
    907: (-18, 6, 8),
}
for direction in range(8):
    POSES[274+4*direction] = (180-45*direction, 7.3, 10)


def pose(frame, row):
    degrees, rise, reach = POSES[frame]
    angle = math.radians(degrees)
    c, s = math.cos(angle), math.sin(angle)
    rot = np.array([[c, -s], [s, c]])
    bones = row['bones']
    origin = np.array(bones['Pelvis'][0])
    row['head_axes'] = rot

    def point(x, y, z):
        return origin + np.r_[rot @ [x, y], z]

    neck = point(0, rise, 1)
    head = point(.3, rise+3.6, 2.4)
    bones['Pelvis'] = [origin, point(0, 1, 0)]
    bones['Spine'] = [origin, neck]
    bones['Neck'] = [neck, head]
    bones['Head'] = [head, head+np.array([0, .96, .28]), 0., angle]

    # Reaching over the helmet on landing keeps the original blade beyond
    # the crown. For the tumbling poses the stick crosses the chest.
    # The stock back-facing samples put the blade behind the body. Roll it
    # onto the glove side without changing its registered XY endpoints.
    for endpoint in bones['Blade']:
        endpoint[2] = 7.
    heel = np.array(bones['Blade'][0])
    direction = (heel[:2]-origin[:2]) @ rot
    side = 1 if direction[0] > 0 else -1
    overhead = direction[1] > 13 and abs(direction[0]) < 13
    top = point(5*side, 8, 6) if overhead else point(-3*side, 3, 6)
    bones['Shaft'] = [top, heel]
    row['grips'] = {}
    for suffix, sign in (('.L', -1), ('.R', 1)):
        hip = point(2*sign, 0, 0)
        knee = point(4*sign, -reach*.46+sign, 4-sign)
        boot = point(5.5*sign, -reach+1.6*sign, -.7)
        bones['Hip'+suffix] = [origin, hip]
        bones['Thigh'+suffix] = [hip, knee]
        bones['Shin'+suffix] = [knee, boot]
        bones['Skate'+suffix] = [boot, boot+[0, .96, .28], sign*.68, angle]

        shoulder = point(3.7*sign, rise-.5, 1)
        if overhead and sign != side:
            elbow = point(8*sign, 5, 1)
            palm = point(10*sign, 1, 1)
        else:
            fraction = 0 if overhead or sign != side else min(.62, 6/math.dist(top, heel))
            row['grips']['Hand'+suffix] = fraction
            palm = top + fraction*(heel-top)
            elbow = point(7.5*sign, 6 if overhead else 3.5, 2.7)
        bones['Clavicle'+suffix] = [neck, shoulder]
        bones['UpperArm'+suffix] = [shoulder, elbow]
        bones['Forearm'+suffix] = [elbow, palm]
        bones['Hand'+suffix] = [palm, palm+(elbow-palm)/math.dist(elbow, palm)]
    return row
