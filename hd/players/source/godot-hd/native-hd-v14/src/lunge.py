"""Two native keys of the forward reach, in rig.py sprite coordinates."""

from copy import deepcopy
from math import dist


def correct(frame: int, pose: dict) -> dict:
    if frame not in (264, 265):
        return pose

    row = deepcopy(pose)
    bones = row["bones"]
    # XY is the camera plane (+Y up), +Z points toward the camera. Keep
    # the loaded skate down as the shoulders roll forward over the knees.
    if frame == 264:
        pelvis, neck, head = [10, -11, 0], [10.3, -5.8, 3.6], [10.6, -4, 6]
        knees = ([4, -14, 3.4], [15, -15.6, 3.2])
        ankles = ([3.6, -18.4, -1], [17.6, -20.6, -0.5])
        top = [14, -10.2, 8.3]
    else:
        pelvis, neck, head = [8.6, -12, 0], [8, -8, 5], [7.6, -6.4, 7.5]
        knees = ([3.5, -14.5, 3.5], [13.8, -16.3, 3.5])
        ankles = ([2.9, -18.6, -1.4], [16.4, -21.2, -0.6])
        top = [11.8, -13.6, 9.6]

    bones["Pelvis"] = [pelvis, [pelvis[0], pelvis[1]+1, 0]]
    bones["Spine"] = [pelvis, neck]
    bones["Neck"] = [neck, head]
    bones["Head"] = [head, [head[0], head[1]+0.8, head[2]+0.6], 0.0]

    # Regrip along the shaft, leaving the original contact and tape intact.
    heel = bones["Blade"][0]
    bones["Shaft"] = [top, heel]
    row["grips"] = {"Hand.L": 0.0, "Hand.R": 5.6 / dist(top, heel)}
    for side, sign, knee, ankle in zip((".L", ".R"), (-1, 1), knees, ankles):
        hip = [pelvis[0]+2*sign, pelvis[1], 0]
        bones["Hip"+side] = [pelvis, hip]
        bones["Thigh"+side] = [hip, knee]
        bones["Shin"+side] = [knee, ankle]
        bones["Skate"+side] = [ankle, [ankle[0], ankle[1]+0.96, ankle[2]+0.28],
                               bones["Skate"+side][2]]

        # The upper glove crosses the chest below the chin. Keep the
        # lower elbow outside the lead knee, with both cuffs on the arms.
        fraction = row["grips"]["Hand"+side]
        palm = [a + fraction*(b-a) for a, b in zip(top, heel)]
        if side == ".L":
            shoulder = [neck[0]-3.4, neck[1]-0.6, neck[2]+1.6]
            elbow = [top[0]-5.1, top[1]-0.2, top[2]-0.8]
        else:
            shoulder = [neck[0]+3.7, neck[1]-0.8, neck[2]+0.3]
            elbow = [shoulder[0]+2, (shoulder[1]+palm[1])/2, shoulder[2]+1.6]
        length = dist(palm, elbow)
        cuff = [a + (b-a)/length for a, b in zip(palm, elbow)]
        bones["Clavicle"+side] = [neck, shoulder]
        bones["UpperArm"+side] = [shoulder, elbow]
        bones["Forearm"+side] = [elbow, palm]
        bones["Hand"+side] = [palm, cuff]
    return row
