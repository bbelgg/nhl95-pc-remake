"""Skating and draw stances. The simulation owns every frame boundary."""
from copy import deepcopy
from math import sin, cos, radians, atan2
import numpy as np


def draw_stance(i, row):
    b = row['bones']
    l,t,r,bottom = row['bounds']
    back = i >= 364
    phase = (i-359)%5
    direction = -1 if back else 1
    # Keep both runners planted through the wait, dip and sweep.
    cx = (l+r)/2
    wide = (r-l)*.39
    reach = [0,-1,-.4,.4,1.4][phase] * direction
    root = np.array([cx,-bottom+9,0.])
    neck = np.array([cx+reach,-bottom+14,4.2*direction])
    head = neck+[reach*.45,2.1,direction*3.3]
    b['Pelvis'] = [root.tolist(), (root+[0,1,0]).tolist()]
    b['Spine'] = [root.tolist(),neck.tolist()]
    b['Neck'] = [neck.tolist(),head.tolist()]
    b['Head'] = [head.tolist(),(head+[0,.72,.694]).tolist(),radians((180 if back else 0)+reach*9)]
    row['facing'] = 2 if back else 1
    row['action'] = 'draw'
    heel = np.array(b['Blade'][0])
    # Lower both gloves for the draw. Keep the heel fixed even when
    # the blade is occluded on the far side of the dot.
    top = neck + [(-1 if not back else 1)*5,-3,direction*3]
    if phase in (0,4):
        top[1] -= 1
    if back and phase in (2,3):
        top[0] += 2
    if back and phase in (2,3):
        heel[1] = -bottom+9
        b['Blade'][0] = heel.tolist()
        b['Blade'][1] = (heel+[1,0,0]).tolist()
    axis = heel-top
    span = np.linalg.norm(axis)
    f = min(.83,7.4/span)
    if f*span < 5.3:
        top[1] += 2
        axis = heel-top
        f = min(.88,6/np.linalg.norm(axis))
    b['Shaft'] = [top.tolist(),heel.tolist()]
    row['grips'] = {}
    for side,s in zip('LR',(-1,1)):
        k = '.'+side
        joint = root + [s*2,0,0]
        knee = root + [s*wide*.81,-2.8,direction*4.5]
        ankle = root + [s*wide,-6.5,-direction*1.2]
        arm = neck+[s*3.8,0,0]
        frac = 0. if s == -direction else float(f)
        row['grips']['Hand'+k] = frac
        palm = top+frac*axis
        elbow = (arm+palm)/2+[s*2.7,.3,-direction*2]
        cuff = elbow-palm
        cuff /= np.linalg.norm(cuff)
        for key,a,c in [('Hip',root,joint),('Thigh',joint,knee),('Shin',knee,ankle),
                        ('Clavicle',neck,arm),('UpperArm',arm,elbow),('Forearm',elbow,palm),
                        ('Hand',palm,palm+cuff)]:
            b[key+k]=[a.tolist(),c.tolist()]
        b['Skate'+k]=[ankle.tolist(),(ankle+[0,.96,.28]).tolist(),radians((180 if back else 0)+direction*s*30)]
    return row


# A normal hold has eleven simulation ticks. The first is the base sprite.
SAMPLES = 10
FIRST = 2000


def stride_id(frame, tick):
    return FIRST + frame*SAMPLES + tick-1


def base_id(key):
    return (key-FIRST)//SAMPLES if key >= FIRST else key


def unit(v):
    return v / max(np.linalg.norm(v), .001)


def limb(a, c, pole, length):
    """Two equal links, bending in the pole plane."""
    delta = c-a
    axis = unit(delta)
    offset = unit(pole-axis*(axis@pole))
    height = np.sqrt(max(.55, length**2 - .25*(delta@delta)))
    return (a+c)*.5 + offset*height


def link(b, name, a, c):
    b[name] = [a.tolist(), c.tolist()]


def orient(b, name, a, yaw, roll):
    link(b, name, a, a+np.array([-.96*sin(roll),.96*cos(roll),.28]))
    b[name].extend([radians(yaw),float(roll)])


def stick_grip(i, row, origin, neck, forward, lateral, up, facing, drive, sway, end):
    """The source skater shoots left. F4_MIRROR supplies the opposite grip."""
    b=row['bones']
    # L/R bone suffixes follow the screen, not anatomical handedness.
    # anatomical right is the upper glove, even on a backhand turn.
    across=lateral*facing
    top=origin+forward*6.4+up*2.7-across*(.5-.38*sway)
    top[1]=11.3+origin[1]+.32*drive+.25*forward[1]
    # Carry the butt beside the hip on the long down-ice reach.
    carry=max(0.,-forward[1]/.51)**4
    top-=across*(3.65*carry)
    top[1]-=.68*carry
    # The blade's screen-space heel and toe stay registered. Extend the
    # stick in depth on a foreshortened view to keep the wrists apart.
    if row['blade']:
        tip=np.array(b['Blade'][1])
        # On these two turns the tape crosses the near side of the kit.
        # Set depth before solving the arms, never drag a wrist afterwards.
        depth={66:15.,88:8.5}.get(i,forward[2]*12.)
        tip[2]+=depth-end[2]
        end[2]=depth
        link(b,'Blade',end,tip)
    shoulders={}
    for s in (-1,1):
        reach=-.65 if s==-facing else 1.12
        shoulders[s]=neck+s*3.84*lateral + (.42*s*drive+reach)*forward
        if s==facing:
            shoulders[s]+=carry*(-1.05*across+1.35*forward-.6*up)
    # Slide the lower glove before moving the butt. Limit both reaches
    # together, preserving the heel even for the far side of a turn.
    gap=6.7+.23*drive
    for _ in range(12):
        axis=unit(end-top)
        if np.linalg.norm(end-top)<7.6:
            top=end-axis*7.6
        lower=top+gap*axis
        excess=lower-shoulders[facing]
        if np.linalg.norm(excess)>9.85:
            correction=excess-9.85*unit(excess)
            gap=max(5.45,gap-.55*max(0.,correction@axis))
            top-=.82*correction
        upper=top-shoulders[-facing]
        if np.linalg.norm(upper)>9.95:
            top=shoulders[-facing]+9.95*unit(upper)
    delta=end-top
    link(b,'Shaft',top,end)
    row['grips']={}
    for s,k in zip((-1,1),('.L','.R')):
        upper=s==-facing
        arm=shoulders[s]
        f=0 if upper else min(.82,gap/np.linalg.norm(delta))
        palm=top+f*delta
        if row['shaft']:
            row['grips']['Hand'+k]=float(f)
        pole=s*lateral*(1.35 if upper else .85)-.62*forward-.78*up
        elbow=limb(arm,palm,pole,5.08)
        link(b,'Clavicle'+k,neck,arm)
        link(b,'UpperArm'+k,arm,elbow)
        link(b,'Forearm'+k,elbow,palm)
        # Bend at the wrist so the shaft crosses the knuckles instead of
        # running lengthwise through the glove.
        axis=unit(delta)
        cuff=unit(elbow-palm)
        cuff=unit(cuff-.76*axis*(axis@cuff))
        link(b,'Hand'+k,palm,palm+cuff)


def skating(i, row, fraction=0):
    """One periodic motion in rink coordinates, independent of tile extents."""
    if 359 <= i <= 368:
        return draw_stance(i,row)
    if 80<=i<96 and i not in (89,91,92,93):
        # Keep the existing planted feet and lean on the other edge keys.
        # The one-handed reach on 89 remains a primary pose.
        b=row['bones']
        yaw=b['Head'][2]
        front,side=cos(yaw),sin(yaw)
        facing=1 if row['facing']==1 else -1
        forward=np.array([side,-.51*front,.86*front])
        lateral=np.array([front,.51*side,-.86*side])*facing
        x,y=row['size'][2:]
        stick_grip(i,row,np.array([x,-y,0.]),np.array(b['Spine'][1]),forward,lateral,
                   np.array([0,.86,.51]),facing,0,0,np.array(b['Blade'][0]))
        return row
    turn = i in (91,92,93)
    if i >= 80 and not turn:
        return row
    if fraction:
        row=deepcopy(row)
    b=row['bones']
    # 56 follows the skating cycle, never the older isolated edge key.
    row['action']='edge' if turn else ('stride' if i%5 else 'ready')
    w,h,x,y=row['size']
    direction=i//5%8
    yaw=[180,135,82,45,0,-45,-82,-135][direction]
    if turn:
        direction = 3 if i==91 else 5 if i==93 else 4
        yaw = {91:35-28*fraction,92:-1-22*fraction,93:-27-18*fraction}[i]
    front,side=cos(radians(yaw)),sin(radians(yaw))
    facing=1 if front>=0 else -1
    row['facing']=1 if facing>0 else 2
    # Forward and transverse axes on the ice, projected into the
    # orthographic camera. Lateral weight transfer leads the recovering foot.
    forward=np.array([side,-.51*front,.86*front])
    lateral=np.array([front,.51*side,-.86*side])*facing
    up=np.array([0,.86,.51])
    phase=(i%5-1+fraction)*np.pi/2
    moving=i%5!=0 and not turn
    drive=cos(phase) if moving else 0
    sway=sin(phase-.85) if moving else 0
    rise=.42*cos(2*phase+.3) if moving else .45
    origin=np.array([x,-y,0.])
    root=origin+[side*.9,10.85-.92*front+rise,0]+lateral*(.98*sway)
    if turn:
        lean = {91:1.1-.58*fraction,92:.1+.44*fraction,93:.56-.29*fraction}[i]
        root += [-lean,-.35-.3*lean,0]
    neck=root+forward*4.25+[0,6.6,0]-lateral*(.46*sway)
    if turn:
        neck[0] -= .68*lean
    # In the rear view lean into the stride in depth. Keep the high
    # far-side blade clear of the helmet without drawing tape over it.
    if front<0:
        neck += [0,2.4*front,2.15*front]
    head=neck+forward*1.7+[0,3.38+min(0,front)*1.6,.35]-lateral*(.34*sway)
    link(b,'Pelvis',root,root+unit(neck-root))
    link(b,'Spine',root,neck)
    link(b,'Neck',neck,head)
    orient(b,'Head',head,yaw+3*drive,-side*.1+.04*sway)

    # A bent, loaded leg moves underneath the pelvis. The opposite leg
    # extends, then returns off the ice on a separate arc.
    for sign,key in zip((-1,1),'LR'):
        k='.'+key
        push=max(0.,sign*drive)**1.4
        recovery=max(0.,sign*sin(phase))**2 if moving else 0
        joint=root+sign*2.08*lateral
        spread=3.65 if not moving else 2.65+5.05*push-1.0*recovery
        trail=(5.65*push+1.6*recovery-1.7*max(0.,-sign*drive)) if moving else sign*1.5
        ankle=origin+sign*spread*lateral-forward*trail+up*(2.3+1.45*recovery)
        if turn:
            ankle += [1.2*sign+lean*.65,0,0]

        knee=limb(joint,ankle,forward+sign*.31*lateral,5.88)
        bank=.26*sign*push-.18*side+.13*sway
        for part,a,c in [('Hip',root,joint),('Thigh',joint,knee),('Shin',knee,ankle)]:
            link(b,part+k,a,c)
        orient(b,'Skate'+k,ankle,yaw+sign*(12+19*push),bank)

    end=np.array(b['Blade'][0])
    if not row['blade']:
        end=origin+([-3,1,6] if i==67 else [-1,19,-6])
        link(b,'Blade',end,end+[1,0,0])
    stick_grip(i,row,origin,neck,forward,lateral,up,facing,drive,sway,end)
    return row


def primary_pose(i, row, fraction=0):
    """Sample push, recovery, opposite push and recovery in player space."""
    if 359 <= i <= 368:
        return draw_stance(i,row)
    if i >= 80:
        return row
    if fraction:
        row=deepcopy(row)
    b=row['bones']
    if i != 56:
        row['action']='stride' if i%5 else 'ready'
    yaw=[180,135,81,45,0,-45,-81,-135][i//5%8]
    front,side=cos(radians(yaw)),sin(radians(yaw))
    root=np.array(b['Spine'][0])
    direction=1 if front>=0 else -1
    phase=(i%5-1+fraction)*np.pi/2
    drive=cos(phase) if i%5 else 0
    # Bend the supporting knee under the hip. The unloaded foot returns
    # through the centre line before its next push.
    for sign,key in zip((-1,1),('L','R')):
        k='.'+key
        push=max(0.,sign*drive)
        recovery=max(0.,sin(phase)*sign) if i%5 else 0
        z=-sign*side*direction
        joint=root+[2*sign,0,1.45*z]
        width=3.9 if i%5==0 else 2.45+5.25*push-1.6*recovery
        trail=1.5+5.7*push+2.6*recovery
        dx=sign*width*(.62+.38*abs(front))-side*trail
        if abs(side)>.8:
            dx = sign*1.35 + side*(1.9-10*push-4.1*recovery)
        ankle=root+[dx,-10.7+front*trail*.51+recovery*3.3,z*2.3-front*trail]
        knee=(joint+ankle)*.5+[side*(3.25-1.75*push)+sign*.9,1.3+recovery,front*(4-2*push)]
        bank=np.clip(atan2(ankle[0]-knee[0],knee[1]-ankle[1])*.52,-.65,.65)
        for part,a,c in [('Hip',root,joint),('Thigh',joint,knee),('Shin',knee,ankle)]:
            b[part+k]=[a.tolist(),c.tolist()]
        tip=ankle+[-sin(bank)*.96,cos(bank)*.96,.28]
        b['Skate'+k]=[ankle.tolist(),tip.tolist(),radians(yaw+sign*(15+18*push)),float(bank)]
    return row
