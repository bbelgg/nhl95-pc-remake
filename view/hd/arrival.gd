extends RefCounted
# The last steps to a faceoff spot, for the drawn players.
# The match lets a player creep to about ten pixels from his spot, with his legs
# still running, and then puts him on it in one step. Here the drawn player lets
# his skates run and glides onto the spot. Reads the match, never writes to it.
const NEAR := 26.0      # rink pixels from the spot: past the braking
const PACE := .5        # slowest drawn glide, pixels a step
const SOFT := .12       # share of the way left that he covers in a step at the end
const AHEAD := 11.0     # never drawn farther from the real place: the game's own last hop
# Players to the draw. The referee also when he fetches the puck or points at the net.
const WALKS := [Entity.State.ALL_GOTO_FACEOFF,Entity.State.REF_GOTO_FACEOFF,Entity.State.REF_PICKUP,Entity.State.REF_POINT_GOAL]
var path={}             # slot -> where he is drawn
var lead={}             # slot -> drawn minus real place in the world, for the labels
var moved=[]            # what restore() puts back

func forget():
    path.clear()

func restore():
    for i in range(moved.size()-1,-1,-1):
        var m=moved[i]
        # Main may have placed a marker again since.
        if m[0].position==m[2]:m[0].position=m[1]
    moved.clear()
    lead.clear()

# Once for every step of the match, however often it is drawn.
func follow(slot,e,now):
    var p=path.get(slot)
    if e.frame<0:
        path.erase(slot)
        return
    # (before the first step in the state the target is still the old one)
    var lining=e.state() in WALKS and not (e.flags&Entity.F_STATE_ENTERED)
    var real=Vector2(e.x,e.y)/65536.0
    if p!=null and (now<p.step or now>p.step+30):p=null
    if p==null:
        path[slot]={"step":now,"from":real,"to":real,"was":real,"real":real,"coast":false,"tick":Engine.get_physics_frames()}
        return
    var n=now-p.step
    if n==0:
        # Another tick without a step (a pause, or an online match that waits): he stands.
        if p.tick!=Engine.get_physics_frames():
            p.from=p.to
            p.was=p.real
        return
    p.tick=Engine.get_physics_frames()
    var speed=real.distance_to(p.real)/n
    var goal=Vector2(e.target_x,e.target_y)
    p.from=p.to
    if lining and real.distance_to(goal)<NEAR:
        if speed<.6:p.coast=true
        p.to=ease_to(p.to,goal,speed if speed<3. else PACE,n)
    else:
        p.coast=false
        p.to=real+ease_to(p.to-p.real,Vector2.ZERO,PACE,n)
    if real.distance_to(p.real)>12.:
        # A cut: the game put him somewhere else.
        p.from=real
        p.to=real
        p.real=real
    p.to=real+(p.to-real).limit_length(AHEAD)
    p.step=now
    p.was=p.real
    p.real=real

func ease_to(a:Vector2,b:Vector2,speed:float,n:int)->Vector2:
    return a.move_toward(b,minf(maxf(speed,PACE),maxf(.15,a.distance_to(b)*SOFT))*n)

func away(p)->bool:
    return p.to!=p.real or p.from!=p.was

func coasting(slot)->bool:
    return path.has(slot) and path[slot].coast

# Move a drawn player with everything that belongs to him.
func place(game,slot,src,child,shadows):
    var scene=game.picture
    var p=path.get(slot)
    if p==null or not away(p):return
    # Whole pixels of the view, or of the screen when the motion is smooth, like Main.
    var at=p.to.floor()
    if scene.glide!=null:at=p.from.lerp(p.to,scene.fraction)
    at=Vector2(at.x+game.WORLD_X,game.WORLD_Y-at.y)
    if scene.glide!=null:at=scene.on_pixel(at)
    var by=at-src.position
    if by.is_zero_approx():return
    lead[slot]=by
    shift(child,by/src.scale)
    for patch in shadows:
        if patch.visible:shift(patch,by)
    for m in 3:
        if game.markers[m].visible and game.marker_on[m]==slot:shift(game.markers[m],by)

func shift(node,by):
    var was=node.position
    node.position=was+by
    moved.append([node,was,node.position])
