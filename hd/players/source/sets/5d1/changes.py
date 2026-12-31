"""Small corrective poses in rig space, before registering the sprite."""
import numpy as np
from math import atan2,sin,cos,radians

def carry_shoulders(p,previous,blend):
    b=p['bones']
    old=previous['bones']
    weight=(0.,.21,.48)[blend]
    # Compare in native pivot space. Sprite padding changes with direction.
    def origin(q):
        x,y=q['size'][2:]
        return np.array([x,-y,0.])
    offset=origin(p)-origin(previous)
    def displacement(name,i):
        raw=np.array(old[name][i])+offset-b[name][i]
        return weight*np.clip(raw,[-6.,-3.5,-2.],[6.,3.5,2.])
    def move(name,d0,d1):
        for i,d in enumerate((d0,d1)):
            b[name][i]=(np.asarray(b[name][i])+d).tolist()
    neck=displacement('Spine',1)
    head=displacement('Head',0)
    move('Spine',np.zeros(3),neck)
    move('Neck',neck,head)
    move('Head',head,head)
    diff=old['Head'][2]-b['Head'][2]
    b['Head'][2]+=np.clip(atan2(sin(diff),cos(diff)),-radians(44),radians(44))*weight
    for side in ['.L','.R']:
        name='Clavicle'+side
        v=np.subtract(b[name][1],b[name][0])
        u=np.subtract(old[name][1],old[name][0])
        # Do not collapse opposing projected shoulders through the chest.
        if np.dot(u,v)<0:u=-u
        axis=(1-weight)*v+weight*u
        shoulder=neck+axis*np.linalg.norm(v)/max(np.linalg.norm(axis),1e-5)-v
        move(name,neck,shoulder)
        move('UpperArm'+side,shoulder,shoulder*.4)
        move('Forearm'+side,shoulder*.4,np.zeros(3))

def split_runners(pair,phase):
    # Raise only the recovering skate as it passes behind the loaded leg.
    # Work in projected coordinates so diagonal views retain their stagger.
    outer,inner=pair[-1],pair[1]
    near=max(0.,1.-abs(outer[0]-inner[0])/5.6)
    if phase in [1,2,3,4]:moving,plant=outer,inner
    else:moving,plant=inner,outer
    if phase in (0,4):return
    rise=min(2.15,max(0.,3.5-(moving[1]-plant[1])))
    moving[1]+=near*rise
    moving[0]+=near*np.clip((moving[0]-plant[0])*.65,-1.05,1.05)
