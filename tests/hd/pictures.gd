extends SceneTree
# Pictures of the same seeded moments of HD matches, to see that work on the view changed nothing.
# Take them before and after, with a screen and a fixed clock, then compare them pixel by pixel:
#   godot --path . --fixed-fps 144 --disable-vsync --audio-driver Dummy --script tests/hd/pictures.gd -- take FOLDER SCENE
#   godot --headless --path . --script tests/hd/pictures.gd -- compare FOLDER1 FOLDER2 [FOLDER3 for the differences]
# --fixed-fps 20 takes three steps for each picture. The match goes through its own _process and
# _physics_process, so this is what a player sees. SCENES has the names; one to a run, or the clock of the second begins anywhere.
const SCENES={
    # a man with the keys, names on the ice, a replay and the pause screen's way back
    "play":{"config":{"home":12,"away":9,"user1":1,"user2":2,"camera":1},"steps":1500,"every":31,"pad":true,"replay":900,"pause":1200},
    # the computer alone: goals, penalties, line changes, the breaks
    "long":{"config":{"home":12,"away":9,"user1":0,"user2":0,"camera":1,"period_length":300},"steps":7000,"every":101},
    "road":{"config":{"home":3,"away":14,"user1":0,"user2":1,"camera":0},"steps":1500,"every":53,"pad":true},
    "old":{"config":{"home":24,"away":21,"user1":1,"user2":0,"camera":2,"jersey_home":1,"jersey_away":0},"steps":1200,"every":53},
    # a goal in the first seconds, and the men in the boxes
    "goal":{"config":{"home":12,"away":9,"user1":0,"user2":0,"camera":1},"steps":760,"every":17,"goal":200},
    "boxes":{"config":{"home":5,"away":20,"user1":0,"user2":0,"camera":1},"steps":1900,"every":43,"boxes":true},
    # the Cup, and the teams of another game on this ice
    "cup":{"config":{"home":12,"away":9,"user1":0,"user2":0,"camera":1},"steps":3000,"every":67,"cup":true},
    "highlight":{"config":{"home":12,"away":9,"user1":0,"user2":0,"camera":1},"steps":60,"every":60,"highlight":[0,4]}}

# Two men at the keys. Not through Input: a window that loses the focus lets every key go.
class Keys extends Controls:
    var pads=[DeterminismCheck.Pad.new(11),DeterminismCheck.Pad.new(22)]
    var now=[8,8,0,0]
    func step()->Array:
        for p in 2:
            var c=pads[p].next()
            now[p]=c[0]
            now[p+2]=c[1]
        return now.duplicate()

var args=OS.get_cmdline_user_args()
var folder=""
var game
var taken=0

func _initialize():
    if args[0]=="compare":
        compare.call_deferred()
        return
    root.set_flag(Window.FLAG_NO_FOCUS,true)
    take.call_deferred()

func take():
    folder=args[1]
    DirAccess.make_dir_recursive_absolute(folder)
    root.size=Vector2i(1440,810)
    root.content_scale_size=Vector2i(384,216)
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    root.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP
    await play(args[2],SCENES[args[2]])
    print("PICTURES ",taken)
    quit()

func play(name,how):
    seed(95)
    game=load("res://view/Main.tscn").instantiate()
    game.config=how.config.duplicate()
    game.config.anthem=false
    game.hd_enabled=true
    root.add_child(game)
    game.glide=Glide.new()
    game.call("apply_art" if game.has_method("apply_art") else "_apply_art")
    if game.hd_stage==null or not game.hd_stage.ready:
        push_error("no HD graphics")
        quit(1)
        return
    if how.has("pad"):game.controls=Keys.new()
    if how.has("cup"):cup()
    var fouls=[[60,7],[61,2],[700,8]] if how.has("boxes") else []
    var next=1
    while game.sim.step_count<how.steps and not game.sim.finished:
        await process_frame
        var now=game.sim.step_count
        if not fouls.is_empty() and now>=fouls[0][0] and not game.sim.play_stopped and game.sim.puck_carrier>=0:
            Rules.maybe_queue_infraction(game.sim,game.sim.entities[fouls.pop_front()[1]],Rules.INF_TRIPPING)
        if how.has("goal") and now>=how.goal:
            await physics_frame     # (before a step, not between a step and its picture)
            shoot()
            how=how.duplicate()
            how.erase("goal")
        if now>=next:
            next=now-now%int(how.every)+int(how.every)
            await shot("%s-%05d"%[name,now])
        if how.has("replay") and now>=how.replay:
            how=how.duplicate()
            how.erase("replay")
            await replay(name)
        if how.has("pause") and now>=how.pause:
            how=how.duplicate()
            how.erase("pause")
            await pause(name)
    if how.has("highlight"):
        game.play_highlight(how.highlight[0],how.highlight[1],[2,1],1)
        for n in 6:
            var until=game.steps_done+40
            while game.mode==game.Mode.HIGHLIGHT and game.steps_done<until:await process_frame
            if game.mode==game.Mode.HIGHLIGHT:await shot("%s-other-%d"%[name,n])
        if game.mode==game.Mode.HIGHLIGHT:game.highlight_over.emit()
        await process_frame
        game.mode=game.Mode.MATCH
        if game.has_method("cover"):game.cover(false)
        game.front_busy=false
        for n in 3:await process_frame
        await shot(name+"-back")
    var ok=await load("res://tests/hd/shutdown.gd").release(self,game)
    if not ok:push_error("the match stayed")

# The tape is shown as with the buttons of the VCR, but in even steps.
func replay(name):
    game.set_physics_process(false)
    game._start_replay(false)
    game.sim.replay.press(Replay.B_PLAY,1)
    game.sim.replay.seek(60,false,game.sim)
    game._update_view()
    for n in 8:
        for t in 6:
            game.sim.replay.seek(1,false,game.sim)
            game._update_view()
            await process_frame
        await shot("%s-tape-%d"%[name,n])
    game._end_replay()
    game.set_physics_process(true)
    for n in 3:await process_frame
    await shot(name+"-tape-over")

# The front end's screen comes over the match and goes: another size of window, nothing else.
func pause(name):
    game.mode=game.Mode.PAUSED
    game.front_busy=true
    root.content_scale_size=Vector2i(640,480)
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
    for n in 30:await process_frame
    root.content_scale_size=Vector2i(384,216)
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    game.front_busy=false
    game.mode=game.Mode.MATCH
    for n in 3:await process_frame
    await shot(name+"-back")

# The puck in the far net off a man's stick.
func shoot():
    var sim=game.sim
    sim.last_touch_slot=3
    sim.puck.x=0
    sim.puck.y=236<<16
    sim.puck.z=0
    Rules.score_goal(sim,sim.entities[Entity.Slot.NET_TOP])

# The last second of a final that the home team decides.
func cup():
    var sim=game.sim
    var po=PackedByteArray()
    for g in 7:po.append_array(PackedByteArray([0,0,1,2,3 if g<3 else 0xff,1 if g<3 else 0xff]))
    sim.cup_series=po
    sim.period=2
    sim.clock_seconds=5
    sim.teams[0].goals=1

func shot(name):
    # the names fade by the clock of the computer: here they are always settled
    game._hd_label_seen.fill(0)
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png("%s/%s.png"%[folder,name])
    taken+=1

func compare():
    var names={}
    for at in [args[1],args[2]]:
        for f in DirAccess.get_files_at(at):
            if f.ends_with(".png"):names[f]=int(names.get(f,0))+1
    var same=0
    var other=[]
    for f in names:
        if names[f]<2:
            other.append(f+" only in one")
            continue
        var a=Image.load_from_file(args[1].path_join(f))
        var b=Image.load_from_file(args[2].path_join(f))
        if a.get_data()==b.get_data():
            same+=1
            continue
        var n=0
        var most=0
        var from=Vector2i(99999,99999)
        var to=Vector2i(-1,-1)
        var show=Image.create_empty(a.get_width(),a.get_height(),false,Image.FORMAT_RGB8)
        for y in a.get_height():
            for x in a.get_width():
                var p=a.get_pixel(x,y)
                var q=b.get_pixel(x,y)
                if p==q:continue
                n+=1
                most=maxi(most,roundi(maxf(maxf(absf(p.r-q.r),absf(p.g-q.g)),absf(p.b-q.b))*255))
                from=from.min(Vector2i(x,y))
                to=to.max(Vector2i(x,y))
                show.set_pixel(x,y,Color.WHITE)
        other.append("%s: %d pixels, at most by %d, within %s-%s"%[f,n,most,from,to])
        if args.size()>3:
            DirAccess.make_dir_recursive_absolute(args[3])
            show.save_png(args[3].path_join(f))
    print("COMPARE same ",same,", different ",other.size())
    for line in other:print("  ",line)
    quit(0 if other.is_empty() else 1)
