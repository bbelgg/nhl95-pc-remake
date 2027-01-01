extends SceneTree
# HD in an online match (docs/ONLINE.md), in one process and without a server: a player
# with HD, another one and the authority over a simulated network. Then the rows that the
# authority sealed are played again, one step a frame, with HD and with classic graphics.
# The states must be the same. Stride timing may differ, but no pose may blink.
#   godot --headless --path . --script tests/hd/online.gd -- [seed]
const STEPS := 5400
const LINKS := [[25.0,15.0,.02],[60.0,25.0,.03]]     # one way ms, jitter ms, loss
var failures := 0

class Link:
    var queue := []
    var rng := RandomNumberGenerator.new()
    var way: Array
    func _init(w:Array,s:int):
        way=w
        rng.seed=s
    func send(now:float,box:Array[PackedByteArray],to:int):
        for d in box:
            if rng.randf()>=way[2]:queue.append([now+way[0]+rng.randf()*way[1],d,to])
        box.clear()
    func due(now:float)->Array:
        var out=queue.filter(func(q):return q[0]<=now)
        queue=queue.filter(func(q):return q[0]>now)
        out.sort_custom(func(a,b):return a[0]<b[0])
        return out

# The player's connection, with the other player and the server inside it.
class Loop extends NetSession:
    var server := Authority.new(7)
    var other := NetClient.new(7,2)
    var pad: DeterminismCheck.Pad
    var up: Link
    var down: Link
    var rng := RandomNumberGenerator.new()
    var now := 0.0
    var digests := {}
    func _init(c:Dictionary,way:Array,s:int):
        super("ws://127.0.0.1:9/none",7,1,c)
        pad=DeterminismCheck.Pad.new(s+1)
        up=Link.new(way,s+2)
        down=Link.new(way,s+3)
        rng.seed=s+4
        server.start(0.0)
        state="playing"
    func poll(_now:float,row:int=8):
        # A display is never quite in step with the clock, and now and then a frame is late.
        now+=16.0+rng.randf()*1.4+(34.0 if rng.randf()<.004 else 0.0)
        server.advance(now)
        for d in server.outbox:
            var one:Array[PackedByteArray]=[d]
            var two:Array[PackedByteArray]=[d]
            down.send(now,one,0)
            down.send(now,two,1)
        server.outbox.clear()
        for q in down.due(now):(client if q[2]==0 else other).receive(q[1])
        client.advance(now,row)
        other.advance(now,pad.next()[0])
        up.send(now,client.outbox,0)
        up.send(now,other.outbox,0)
        for q in up.due(now):server.receive(q[1],now)
        if client.digest_tick>0:digests[client.digest_tick]=client.digest

# The sealed rows again, one a frame.
class Tape extends NetSession:
    var rows: Array
    func _init(c:Dictionary,r:Array):
        super("ws://127.0.0.1:9/none",7,1,c)
        rows=r
        rollback_on=false
        state="playing"
    func poll(_now:float,_row:int=8):
        for seat in 2:client.sealed[seat].append(rows[seat][client.sealed[seat].size()])

class Slow:
    var state := "ready"
    var problem := ""
    var mounting := ""
    func want(_sets):pass
    func here(_set):return true
    func files(_set):return "stage5/not-there.bin"
    func mount(_folder,_names):mounting="busy"

func _initialize():
    run.call_deferred()

func check(ok:bool,what:String):
    print("ok   " if ok else "FAIL ",what)
    if not ok:failures+=1

func open(session:NetSession,modern:bool):
    var game=load("res://view/Main.tscn").instantiate()
    game.config=session.config
    game.online=session
    game.hd_enabled=modern
    root.add_child(game)
    current_scene=game
    game.set_physics_process(false)
    game.announcer.set_process(false)
    return game

# What decides a player's picture, and the picture.
func look(game,pages:Dictionary)->Array:
    var out=[]
    var stage=game.hd_stage
    for j in 12:
        var e=game.sim.entities[j]
        var child=stage.painted[j]
        if not child.visible:
            out.append(null)
            continue
        var tex=child.texture
        var src=game.sprites[j].texture
        out.append([[e.frame,e.x,e.y,e.anim,e.anim_hold,e.anim_pos,e.flags4&Entity.F4_MIRROR,e.roster_idx],
            [src.region.position,pages.get(src.atlas,-1)] if src is AtlasTexture else null,
            [tex.region.position,pages.get(tex.atlas,-1)],stage.lead(j)])
    return out

func pages_of(stage)->Dictionary:
    var out={}
    for page in stage.maps.keys()+stage.illustrated.pages.keys():out[page]=out.size()
    return out

var holder:=-1
var held:=0         # frames he has had the puck

# Check the blade sent to the shader during a settled carry, between pickups and shots.
func blade_contact(game)->int:
    var stage=game.hd_stage
    var live=stage.illustrated.live
    var j=stage.carrier
    held=held+1 if j==holder else 0
    holder=j
    if held<9:return -1
    if live==null or j<0 or j>=12 or not live.men[j][0].visible:return -1
    var m=live.men[j][2]
    if m.arms<.99 or m.follow<.99 or m.shot>.01 or m.draw>.01 or m.part>.01:return -1
    var i=j*live.ROW*4+16+7*16
    var toe=Vector3(live.now[i+4],live.now[i+5],live.now[i+6])
    var heel=Vector2(live.now[i+3],live.now[i+7])
    var end=heel+Vector2(toe.x,toe.y)*live.BLADE_LONG
    var disc=m.own(stage.puck_centre-game.sprites[j].position-stage.lead(j))
    var gap=disc.distance_to(Geometry2D.get_closest_point_to_segment(disc,heel,end))
    return int(abs(toe.dot(live.UP))<.1 and gap>.6 and gap<3.5)

func play(session:NetSession,modern:bool)->Array:
    var game=open(session,modern)
    if modern and (game.hd_stage==null or not game.hd_stage.ready):
        check(false,"HD is there")
        return []
    var pages=pages_of(game.hd_stage) if modern else {}
    var frames=[]           # [step, steps since the frame before, corrected, looks]
    var digests={}
    var n=0
    var rolled=0
    var carries=0
    var misses=0
    while session.client.stepped<STEPS and n<STEPS*2:
        var before=session.game.steps
        game._physics_process(1.0/60.0)
        if modern:
            game.hd_stage.sync()
            var contact=blade_contact(game)
            if contact>=0:
                carries+=1
                misses+=1-contact
            var rb=session.rollback.rollbacks if session.rollback!=null else 0
            frames.append([session.game.steps,session.game.steps-before,rb>rolled,look(game,pages)])
            rolled=rb
        if session is Tape and session.client.digest_tick>0:digests[session.client.digest_tick]=session.client.digest
        n+=1
        if n%300==0:await process_frame
    if modern and game.hd_stage.illustrated.live!=null:
        check(carries>0 and misses==0,"blade stays flat at the puck edge: %d of %d frames"%[carries-misses,carries])
    if session.rollback!=null:
        print("     ",session.rollback.rollbacks," corrections, ",session.rollback.restepped," steps played again, ",
            frames.filter(func(f):return f[1]!=1).size()," uneven frames of ",frames.size())
    if session is Loop:digests=session.digests
    var result=[frames,digests]
    current_scene=null
    session.game.finish()
    game.queue_free()
    for i in 4:await process_frame
    return result

func run():
    OS.set_environment("NHL_ONLINE_BOT","11")
    var start=int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args() else 100
    for way in LINKS:
        print("One way ",way[0]," ms, jitter ",way[1]," ms, loss ",way[2]*100," %")
        var config=OnlineMatch.config({"home":3,"away":14,"period_length":60})
        var live=Loop.new(config,way,start)
        var online=await play(live,true)
        var rows=live.server.rows
        var again=await play(Tape.new(config.duplicate(),rows),true)
        var classic=await play(Tape.new(config.duplicate(),rows),false)
        if online.is_empty() or again.is_empty():break
        var same=0
        var wrong=0
        for t in online[1]:
            if not classic[1].has(t):continue
            if classic[1][t]==online[1][t] and again[1][t]==online[1][t]:same+=1
            else:wrong+=1
        check(wrong==0 and same>=STEPS/60-2,"HD online, HD and classic play the same match: %d of %d digests"%[same,same+wrong])
        compare(online[0],again[0])
        var base=blinks(online[0],1)
        check(base[0]==0,"no pose blinks after a correction or an uneven frame "+str(base[1]))
        var drawn=[blinks(online[0],2)[0],blinks(again[0],2)[0]]
        check(drawn[0]<=drawn[1]+3,"the finished picture blinks no more than offline: %d, offline %d"%drawn)
    # Files that come too late leave a player with classic graphics, not the others waiting.
    HdDownload.reset(Slow.new())
    HdDownload._wanted=1
    var began=Time.get_ticks_msec()
    var came=await HdDownload.mount(self,[],.3)
    check(not came and Time.get_ticks_msec()-began<2000,"an online match does not wait for slow files")
    HdDownload.reset()
    print("HD ONLINE ","FAIL (%d)"%failures if failures else "PASS")
    quit(1 if failures else 0)

func compare(online:Array,again:Array):
    var by_step={}
    for f in again:by_step[f[0]]=f[3]
    var seen=0
    var base=0
    var pose=0
    var lead=0.0
    var kinds={}
    var run_now=[]
    run_now.resize(12)
    run_now.fill(0)
    var longest=0
    for f in online:
        var other=by_step.get(f[0])
        if other==null:continue
        for j in 12:
            var a=f[3][j]
            var b=other[j]
            if a==null or b==null or a[0]!=b[0]:
                run_now[j]=0
                continue
            seen+=1
            lead=maxf(lead,a[3].distance_to(b[3]))
            if a[1]!=b[1]:base+=1
            if a[2]!=b[2]:
                pose+=1
                run_now[j]+=1
                longest=maxi(longest,run_now[j])
                var kind=("goalie " if j%6==0 else "skater ")+str(a[0][0])
                kinds[kind]=kinds.get(kind,0)+1
            else:run_now[j]=0
    var worst=kinds.keys()
    worst.sort_custom(func(a,b):return kinds[a]>kinds[b])
    print("     same player drawn otherwise: %d of %d (%.2f %%), base cel %d, longest %d frames, farthest %.1f px"%[pose,seen,100.0*pose/maxi(seen,1),base,longest,lead])
    print("     mostly ",worst.slice(0,6).map(func(k):return "%s x%d"%[k,kinds[k]]))

# A picture that is there for one or two frames between two equal ones, while the match
# shows the same cel all the time.
func blinks(frames:Array,part:int)->Array:
    var count=0
    var kinds={}
    for j in 12:
        for i in range(1,frames.size()-2):
            var a=frames[i-1][3][j]
            var b=frames[i][3][j]
            if a==null or b==null or a[part]==b[part] or a[0][0]!=b[0][0]:continue
            for k in [1,2]:
                var c=frames[i+k][3][j]
                if c==null or c[0][0]!=a[0][0]:break
                if c[part]==a[part]:
                    count+=1
                    var kind=("goalie " if j%6==0 else "skater ")+str(a[0][0])
                    kinds[kind]=kinds.get(kind,0)+1
                    break
    var worst=kinds.keys()
    worst.sort_custom(func(x,y):return kinds[x]>kinds[y])
    return [count,worst.slice(0,8).map(func(k):return "%s x%d"%[k,kinds[k]])]
