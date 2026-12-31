"""Re-pose the registered 3D player. Render only skating cels used by the preview."""
import ctypes as C,struct,zlib,subprocess
import sys, math, json,copy
from pathlib import Path
work=Path(__file__).resolve().parent
out=work/"refined"
out.mkdir(exist_ok=True)
sys.dont_write_bytecode=True
here=Path(sys.argv[sys.argv.index('--')+1]).resolve()/'src'
baker=(here/'bake.py').read_text()
equipment=(here/'equipment.py').read_text()
# Reuse original material setup, mesh, IK registration, crease normals and camera.
src=baker[:baker.index('def render(')]
src=src.replace('art = root/\'art\'','art=out').replace("    i=p['pose_id']","    p=solve(p,key)\n    i=p['pose_id']").replace("if group in ('base','collision','grip','goalie')","if True")
src=src.replace('    co=dress(mesh,p,item[\'team\'])',"""    co=dress(mesh,p,item['team'])
    footmarks[key]=[]
    for side in ['.L','.R']:
        a=co[owned['Skate'+side]]
        footmarks[key].append([float(a[:,0].mean()*5),float(-a[:,1].min()*5)])""")
exec(compile(src,str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index("sys.path.insert(0,str(here))"):equipment.index('for group in args[1:]:')],str(here/'equipment.py'),'exec'))
exec(compile(baker[baker.index('def render('):baker.index('page=0')].replace('else 16','else 10'),str(here/'bake.py'),'exec'))
sc.cycles.use_denoising=False
footmarks={}
previous=root.parent/'native-hd-v14/tmp'
originals=json.loads((previous/'poses.json').read_text())
carry.extend(previous,originals,rows)
allkeys=set()
for video in ['play','drill']:
    for t,j,f,k,*rest0 in json.loads((work/(video+'.json')).read_text()):
        if t>=0 and (80<=f<=95 or 160<=f<=183 or (f<80 and f%5!=0)):
            allkeys.add(k)
for key in sorted(allkeys):
    row=rows[key];f=row['frame']
    q=originals[key] if '@' in key else row['pose']
    n=8 if (80<=f<=95 or f>=144) and row['bank']=='base' or (80<=f<=95 and f not in [91,92,93] and '@' not in key) else 1
    if 80<=f<=95 and '@' in key:n=4
    for i in range(n):
        k=key+'#'+str(i)
        rows[k]=row
        data[k]=q
(out/'pivots.json').write_text(json.dumps({k:[p['size'][i+2]*5+p['pad'][i] for i in [0,1]] for k,p in data.items()}))
print('REQUEST',len(data),'cells',flush=True)
def solve(p,key):
    p=copy.deepcopy(p)
    b=p['bones'];f=rows[key]['frame']
    phase=int(key.rsplit('#',1)[1])
    turning=80<=f<96
    reverse=f>=160
    # Ground coordinates. Front, lateral and vertical axes are projected
    # into the same three-quarter camera used for the jersey and stick.
    direction=(f%8 if turning else (f-160)//3 if f>=160 else (f-144)%8 if reverse else (f%40)//5)
    heading=direction*math.pi/4
    sn,cs=math.sin(heading),math.cos(heading)
    F=np.array([sn,.52*cs,-.854*cs])
    S=np.array([cs,-.52*sn,.854*sn])
    U=np.array([0.,.854,.52])
    old=np.array(b['Pelvis'][0])
    # Hips track a pressure transfer while the stick, blade and gloves remain fixed.
    d=-1 if f<88 else 1
    if turning:
        n=4 if '@' in key else 8
        phase=(phase*8//n if n==4 else phase)
        if f in (91,92,93) and p.get('bank')=='motion' and n==8:
            phase=min(7,int(p.get('tick',0)))
    if not turning and not reverse:
        phase=((f%5-1)*2+p.get('tick',0)*.20)%8
    a=phase*math.pi/4.
    rock=math.cos(a)
    load=(1.-math.cos(2*a))*.5
    delta=S*(d*(1.15+.56*rock) if turning else .92*rock)+U*(.56*load-.77)
    if not turning and not reverse:delta*=.75
    # Couple shoulder and pelvic lean without moving the registered grip.
    tip=delta*.84+(S*d*.94 if turning else F*.35)
    def shift(name,start,end):
        for i,adj in enumerate((start,end)):b[name][i]=(np.asarray(b[name][i])+adj).tolist()
    shift('Pelvis',delta,delta)
    shift('Spine',delta,tip)
    shift('Neck',tip,tip*.78)
    shift('Head',tip*.78,tip*.78)
    for side in ['.L','.R']:
        shift('Clavicle'+side,tip,tip)
        shift('UpperArm'+side,tip,tip*.4)
        shift('Forearm'+side,tip*.4,np.zeros(3))
    # Resolve which anatomical hip is on the outside using the pose's own
    # projected hip separation, including rear-facing views.
    dot=np.dot(np.asarray(b['Thigh.R'][0])-b['Thigh.L'][0],S)
    sign=1 if dot>=0 else -1
    # Feet are centered around the existing support point. Keep projected
    # standing height consistent across asymmetric source rectangles.
    ref=np.mean([b['Skate.L'][0],b['Skate.R'][0]],axis=0)
    base=np.array([ref[0],min(b['Skate.L'][0][1],b['Skate.R'][0][1])+1.,ref[2]])
    for side,s in [('.L',-sign),('.R',sign)]:
        hip=old+delta+S*(s*1.76)
        ankle0=np.array(b['Skate'+side][0])
        knee0=np.array(b['Shin'+side][0])
        if turning:
            # One blade holds the arc, the outside boot lifts and passes
            # in front, then the inside edge pushes under the body.
            if s==-d:
                across=[-5.0,-4.7,-2.4,.6,2.4,2.0,-.7,-3.1][phase]
                height=[0,.6,2.45,2.3,.7,0,0,0][phase]
            else:
                across=[2.5,2.35,1.8,.7,-.35,-1.3,1.15,2.6][phase]
                height=[0,0,0,0,0,1.2,2.25,1.05][phase]
            # Register the weighted skate nearer the pelvis in profile.
            # Retain part of the native stagger through the transition.
            reach=np.clip((old[0]+delta[0]-ref[0])*sn,-2.8,3.8)*.70
            base_x=base+np.array([sn*reach,-.72,0.])
            # Widen the passage front to back so both runners read at game size.
            along=([-3.6,-4.25,-2.1,2.4,4.7,3.95,1.4,-1.7] if s==-d else [3.1,2.4,.4,-2.7,-4.15,-3.85,-1.3,1.9])[phase]
            aim=base_x+S*(d*across*1.10)+F*along+U*height
            ankle=aim*.82+ankle0*.18
            yaw=-d*.19+.10*math.sin(a)
        elif reverse:
            sweep=.5+.5*rock*s
            ankle=base+S*s*(2.15+3.45*sweep)+F*(s*math.sin(a)*2.5)+U*(.6*(1.-sweep))
            ankle=.84*ankle+.16*ankle0
            yaw=s*.35*math.sin(a)
        else:
            # Preserve the forward stroke and extend its trailing skate.
            reach=max(0.,min(1.,np.dot(old-ankle0,F)*.17))
            ankle=ankle0+S*s*(.42+.86*reach)-F*reach*.95+U*reach*.35
            yaw=-s*.12*reach
        # Bent knee leads over the supporting runner. Do not straighten
        # the leg into a rigid rod when seen in profile.
        axis=ankle-hip
        pole=F+.16*S*s
        pole-=axis*np.dot(pole,axis)/max(.001,np.dot(axis,axis))
        bend=np.clip(math.sqrt(max(0.,6.55**2-np.dot(axis,axis)*.25)),1.6,3.85)
        knee=(hip+ankle)*.5+unit(pole)*bend
        if not (turning or reverse):knee=knee*.55+knee0*.45
        b['Hip'+side]=[(old+delta).tolist(),hip.tolist()]
        b['Thigh'+side]=[hip.tolist(),knee.tolist()]
        b['Shin'+side]=[knee.tolist(),ankle.tolist()]
        skate=b['Skate'+side]
        skate[1]=(np.array(skate[1])+ankle-ankle0).tolist()
        skate[0]=ankle.tolist()
        if len(skate)>2:skate[2]+=yaw
        if len(skate)>3 and turning:skate[3]=skate[3]*.43-d*.18*cs
    return p
# Keep color and material-ID passes in identical rectangles.
page=0
exec(compile('page=0\n'+baker[baker.index('for team,goal in'):],str(here/'bake.py'),'exec'))
exec(compile(equipment[equipment.index('for group in args[1:]:'):].replace("root/'art'/group","out/group").replace("root/'materials'/group","out/'maps'").replace('if dest.exists():continue',''),str(here/'equipment.py'),'exec'))
(out/'boots.json').write_text(json.dumps(footmarks))
