"""Generate per-pose grip targets from native, screen-space puck offsets."""
import math,json
from copy import deepcopy

def steer(p,dx,dy):
    q=deepcopy(p)
    q['carry']=True
    b=q['bones']
    x,y=q['size'][2:]
    # The runner-side edge cradles the black disc. Across the body the
    # toe rolls through a forward angle, instead of flipping left to right.
    side=math.tanh(dx/39.)
    front=1 if dy>=-12 else -1
    # A long reach opens the face and lets the disc run toward the toe.
    # Use local offsets so a mirrored pose has the same contact point.
    reach=math.tanh((math.hypot(dx,dy)-78.)/21.)
    angle=math.asin(side)+.19*reach
    ux=math.sin(angle)
    uy=front*math.cos(angle)
    face=math.tanh(dx/19.)
    edge=1.1*face
    # Keep the puck near the toe while swapping faces across the body.
    slide=1.27+(.25+1.24*reach-1.27)*face*face
    cx=x+dx/5+edge*front*uy-slide*ux
    cy=y+dy/5-edge*front*ux-slide*uy
    z=max(7.5,b['Blade'][0][2]) if front>0 else b['Blade'][0][2]
    heel=[cx-2.12*ux,-cy+2.12*uy,z]
    toe=[cx+2.12*ux,-cy-2.12*uy,z]
    halfx=.82+1.94*abs(ux)
    halfy=.78+1.72*abs(uy)
    q['blade']=[cx-halfx,cy-halfy,cx+halfx,cy+halfy]
    b['Blade']=[heel,toe]
    top=b['Shaft'][0]
    # Let the hands lead the change across the hips, even on a held cel.
    top[0]=.60*top[0]+.40*(b['Pelvis'][0][0]+2.5*side-1.6)
    if front>0: top[2]=max(top[2],5.7)
    # Reach across the hips by bringing the near shoulder forward.
    if p.get('source') in (83,84) and dx<25:
        weight=min(1.,(25.-dx)/75.)
        sx,sy,sz=b['UpperArm.R'][0]
        shoulder=[sx-4.9*weight,sy-1.9*weight,sz+3.6*weight]
        b['Clavicle.R'][1]=b['UpperArm.R'][0]=shoulder
        top[1]+=weight*min(0.,b['Pelvis'][0][1]+1.-top[1])
        top[0]+=1.3*weight
    b['Shaft']=[top,heel]
    return q

def extend(tmp,data,rows):
    for track,file in [('dot','dot'),('play','review')]:
        puck={int(s[1]):list(map(float,s[2:])) for line in (tmp/f'carry-{file}.out').read_text().splitlines() if line.startswith('C ') for s in [line.split()]}
        for _,j,key,num,t,flip,x,y,*_ in json.loads((tmp/f'{track}-base-track.json').read_text()):
            if t not in puck or j!=puck[t][0] or num==33:continue
            base=data[key]
            if not base.get('blade') or not base['shaft'] or len(base['grips'])!=2:continue
            dx,dy=round(puck[t][3]-x)*(-1 if flip else 1),round(puck[t][4]-y)
            if math.hypot(dx,dy)>155:continue
            alt=f'{key}@{dx},{dy}'
            data[alt]=steer(base,dx,dy)
            rows[alt]=rows[key]

    # Reach for a loose puck before the engine assigns a carrier. Bake only
    # local offsets seen in the preview, never a playback-time lookup.
    import grip
    for track,file in [('dot','dot'),('play','review')]:
        puck={int(s[1]):list(map(float,s[2:])) for line in (tmp/f'carry-{file}.out').read_text().splitlines() if line.startswith('C ') for s in [line.split()]}
        for _,j,key,num,t,flip,x,y,*_ in json.loads((tmp/f'{track}-base-track.json').read_text()):
            if t not in puck or puck[t][0]!=-1 or num==33:continue
            base=data[key]
            if base.get('action') not in ('stride','edge') or not base.get('blade') or not base['shaft'] or len(base['grips'])!=2:continue
            dx,dy=round(puck[t][3]-x)*(-1 if flip else 1),round(puck[t][4]-y)
            distance=math.hypot(dx,dy)
            if distance>180 or dy<0 or distance<30:continue
            alt=f'{key}@?{dx},{dy}'
            if alt in data:continue
            # Roll across the front of the skates, keeping the toe on the ice.
            start=grip.fit(base)
            l,u,r,v=start['blade']
            sx=(l+r)*2.5-base['size'][2]*5
            sy=(u+v)*2.5-base['size'][3]*5
            w=min(1.,(185.-distance)/107.)
            w=w*w*(3.-2.*w)
            scale=min(1.,79./distance)
            tx=sx*(1.-w)+dx*scale*w
            ty=sy*(1.-w)+max(12.,dy*scale)*w+math.sin(math.pi*w)*28.
            data[alt]=steer(base,tx,ty)
            data[alt]['approach']=True
            rows[alt]=rows[key]
