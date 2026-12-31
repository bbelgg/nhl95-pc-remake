"""Projected body poses in the original skater's pivot coordinates."""
import math
import numpy as np

def vec(*v):return np.array(v,dtype=float)
def unit(v):return v/max(.0001,np.linalg.norm(v))

def check(b,step,board):
    # Edge pressure leads the shoulder. Keep gloves and both runners registered.
    load=([.35,.72,1.,.88] if board else [.75,1.,.88,.6,.35,.12])[step]
    sign=np.sign(b['Head'][0][0]-b['Pelvis'][0][0])
    offset=vec(sign*.74,-1.15,.22)*load
    upper=vec(sign*1.98,-1.48,.5)*load
    def move(name,a,z):
        for i,d in enumerate((a,z)):b[name][i]=np.array(b[name][i])+d
    move('Pelvis',offset,offset)
    move('Spine',offset,upper)
    move('Neck',upper,upper*.9)
    move('Head',upper*.9,upper*.9)
    for side,s in [('.L',-1),('.R',1)]:
        bend=vec(sign*.9+s*.56,-.52,.68)*load
        move('Hip'+side,offset,offset)
        move('Thigh'+side,offset,bend)
        move('Shin'+side,bend,0)
        move('Clavicle'+side,upper,upper)
        move('UpperArm'+side,upper,upper*.48)
        move('Forearm'+side,upper*.48,0)

def pose(p,f,segment,step,anim):
    b=p['bones']
    if segment in (5,-1):
        if segment==-1:
            # The legacy contact tile has a negative horizontal pivot.
            # Keep its painted player on the ice side of the near boards.
            dx=-(17.5+step*.5)
            for name,bone in b.items():
                for end in (0,1):bone[end]=np.asarray(bone[end])+vec(dx,0.,0.)
            p['blade']=[q+dx if i%2==0 else q for i,q in enumerate(p['blade'])]
        check(b,step,segment==-1)
        return p
    board=anim==3995
    direction=5 if anim==1665 else 2 if board else f-336 if segment==4 else (f-272)//4
    side=-1 if direction>4 else 1
    # Roll onto one hip, absorb the hit and recoil. The long native
    # grounded interval is quiet through the middle.
    landing={1:129,2:72,4:-68,5:111,7:-129}[direction]
    t=step/3.
    if segment==0:
        drop=.06+.24*t
        tuck=.22+.22*t
        rise=0.
    elif segment==1:
        drop=.4+.53*t
        tuck=.56+.25*t
        rise=0.
    elif segment==2:
        drop=[1.,1.04,1.015,.99,.99,.99,.99,.99,.98,.95,.89,.8][step]
        tuck=[.71,.59,.46,.32,.2,.11,.08,.08,.18,.36,.52,.7][step]
        rise=[0,0,0,0,0,0,0,0,.03,.08,.16,.28][step]
    elif segment==3:
        drop=.68-.5*t
        tuck=.86+.12*math.sin(math.pi*t)
        rise=.38+.39*t
    else:
        drop=.13*(1-t)
        tuck=.8-.64*t
        rise=.81+.19*t
    roll=math.radians(landing*drop+side*tuck*8.)
    cs,sn=math.cos(roll),math.sin(roll)
    rot=np.array([[cs,-sn],[sn,cs]])
    p['head_axes']=rot
    x,y=p['size'][2:]
    height=9.6*(1.-drop) if segment<2 else (1.1+7.7*rise**1.65)
    center=vec(x+side*(1.3*tuck),-y+height,0)
    if board:center[0]-=2.05*drop
    def point(a,c,d):return center+np.r_[rot @ [a,c],d]
    # The shoulder rolls before the hips, and the helmet turns away as
    # the free glove takes weight. Yaw drives the illustrated helmet atlas.
    facing={1:1,2:1,5:-1,4:-1,7:-1}[direction]
    end={1:148,2:73,5:48,4:15,7:134}[direction]
    yaw=facing*math.radians((1-rise)*(55+23*drop+18*tuck)+rise*end)
    if anim==1665:
        yaw=-math.radians((1-rise)*(61+91*drop)+rise*end)
    chest=7.15-1.6*tuck
    neck=point(side*tuck*1.85,chest,1.15+tuck*1.9)
    head=point(side*tuck*2.35,chest+3.72-.65*tuck,2.4+2.6*tuck)
    b['Pelvis']=[center,point(0,1,0)]
    b['Spine']=[center,neck]
    b['Neck']=[neck,head]
    b['Head']=[head,head+vec(0,.96,.28),yaw,roll]
    # Tuck behind the shoulder when the glove braces for a rear view.
    if direction in (1,7) and rise>.35:
        b['Head'][2]=facing*math.radians(104+54*rise)
    heel=np.array(b['Blade'][0])
    for endpt in b['Blade']:endpt[2]=6.
    heel[2]=6.
    # Place the gripping hand on the tape side of the projected shaft.
    bearing=(heel[:2]-center[:2])@rot
    grip=1 if bearing[0]>=0 else -1
    overhead=bearing[1]>11.
    top=point(5.8*grip if overhead else -3.2*grip,6.4 if overhead else 2.4,6.)
    b['Shaft']=[top,heel]
    p['grips']={}
    for suffix,s in [('.L',-1),('.R',1)]:
        lead=s==side
        hip=point(1.95*s,0,0)
        knee=point(s*(3.25+1.35*tuck),-5.65+tuck*(3.9 if lead else .9),2.6+3*tuck)
        ankle=point(s*(4.35+tuck),-11.65+tuck*(5.6 if lead else 1.4)+s*.86,-.4)
        # One knee folds under the body. The second skate plants before
        # the pelvis rises, without extending the native recovery window.
        weight=max(0.,min(1.,(rise-.08)/.49))
        if weight:
            plant=vec(x+s*(4.85 if lead else 4.1),-y+1.3+(0 if lead else 1.4),.15)
            brace=vec(x+s*(5.25 if lead else 3.8),-y+(4.5 if lead else 1.4)+max(0.,rise-.76)*16,4.)
            ankle=ankle*(1-weight)+weight*plant
            knee=knee*(1-weight)+weight*brace
        if board:
            ankle[0]=min(ankle[0],x+6.85)
            knee[0]=min(knee[0],x+6.)
        if direction in (1,7) and rise>.35:
            knee[2]-=6.*weight
            ankle[2]-=1.5*weight
        b['Hip'+suffix]=[center,hip]
        b['Thigh'+suffix]=[hip,knee]
        b['Shin'+suffix]=[knee,ankle]
        b['Skate'+suffix]=[ankle,ankle+vec(0,.96,.28),s*.61,roll*(1-weight)+s*.18*drop]
        shoulder=neck+point(s*3.86,-.43,0)-center
        if s==(grip if overhead else -grip):
            palm=top
            p['grips']['Hand'+suffix]=0.
            elbow=point(s*7.,4.75 if overhead else 3.,3.)
        else:
            palm=point(s*(8.9-2.25*tuck),.6+1.15*tuck,2.2)
            palm=palm*(1-weight)+weight*vec(x+s*7.,-y+1.3+max(0.,rise-.69)*24.,3.)
            elbow=(shoulder+palm)*.5+point(s*2.35,.15,1.25)-center
        b['Clavicle'+suffix]=[neck,shoulder]
        b['UpperArm'+suffix]=[shoulder,elbow]
        b['Forearm'+suffix]=[elbow,palm]
        b['Hand'+suffix]=[palm,palm+unit(elbow-palm)]
    return p
