extends SceneTree
# Keep the normal game frontend and match lifecycle. Sync after interpolation.
var args=OS.get_cmdline_user_args()
var base=args[0]
var stage
var entry
var active_game
var testing="--smoke" in args

func _initialize():
    if testing:root.set_flag(Window.FLAG_NO_FOCUS,true)
    start.call_deferred()

func start():
    entry=load("res://view/App.tscn").instantiate()
    node_added.connect(added)
    root.add_child(entry)
    current_scene=entry
    for i in 45:await process_frame
    if not entry.front:
        push_error("No frontend")
        quit(1)
        return
    for run in 3:
        var pair=[[12,9],[12,9],[24,21]][run]
        var cfg={"home":pair[0],"away":pair[1],"user1":1,"line_auto":true,"user2":0,"camera":1,"anthem":false,"jersey_home":int(run==2),"jersey_away":int(run!=2)}
        var start_ms=Time.get_ticks_msec()
        # Direct play_match_async skips FrontMenu.settle_before_workflow.
        # Hide its separate presentation layer until this match returns.
        for child in entry.front.get_children():
            if child is CanvasLayer and child.layer==30:child.visible=false
        enter(cfg)
        await process_frame
        print("MATCH ",run," ",stage.identities," first ms ",Time.get_ticks_msec()-start_ms," glide ",active_game.glide!=null)
        var old=weakref(active_game)
        var old_stage=weakref(stage)
        for t in [190,225,250,316,380]+([630,720,815,920] if run==1 else []):
            for n in 1200:
                if active_game.sim.step_count>=t:break
                if n%120==0:print("WAIT ",t," current ",active_game.sim.step_count," mode ",active_game.mode," busy ",active_game.front_busy," game ",active_game.steps_done," paused ",paused)
                if n==1199:
                    push_error("No tick progress")
                    break
                await process_frame
            if t==225 or t==250:
                var e=InputEventKey.new()
                e.keycode=KEY_G
                e.pressed=true
                active_game._unhandled_input(e)
            if t==190:Input.action_press("p1_up")
            if t==316:
                Input.action_release("p1_up")
                Input.action_press("p1_left")
            await process_frame
            await process_frame
            for child in entry.front.get_children():
                if child is CanvasLayer and child.layer==30:child.visible=false
            RenderingServer.force_draw(false)
            var expected=t!=225
            var count=stage.painted.filter(func(p):return p.visible).size()
            print("DRAW ",run," ",t," ",active_game.sim.step_count," HD ",stage.active," players ",count," fallback ",stage.fallback_count," texture bytes ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
            if stage.active!=expected or (count>0)!=expected or (expected and stage.fallback_count!=0):
                push_error("Mode discrepancy")
            if stage.active and stage.illustrated.saved.is_empty():
                push_error("No illustrated poses")
            var image=root.get_texture().get_image()
            image.save_jpg(base+"/tmp/hd-review/live%d-%d.jpg"%[run,t],.96)
        Input.action_release("p1_left")
        entry.match_finished(2)
        for i in 10:await process_frame
        for child in entry.front.get_children():
            if child is CanvasLayer and child.layer==30:child.visible=true
        print("RETURN ",run," menu ",entry.front.layer.visible," released ",old.get_ref()==null," stage released ",old_stage.get_ref()==null," bytes ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
        if old.get_ref()!=null or old_stage.get_ref()!=null:push_error("Match retained")
    # Leave via the real menu. Freeing the tree here strands suspended UI calls.
    # Escape, down to Exit, Enter.
    entry.front.ui.keys.append_array([0x1b,0x5000,0xd])
    create_timer(10).timeout.connect(exit_timeout)

func exit_timeout():
    push_error("Menu did not quit")
    quit(1)

func enter(cfg):
    await entry.play_match_async(cfg)

func added(node):
    if node.scene_file_path=="res://view/Main.tscn":
        node.ready.connect(attach.bind(node),CONNECT_ONE_SHOT)

func attach(game):
    if not game.assets_ok or game.badges.size()!=12:return
    active_game=game
    stage=game.hd_stage
    game.tree_exiting.connect(detach.bind(game),CONNECT_ONE_SHOT)

func detach(game):
    if game!=active_game:return
    active_game=null
    stage=null
