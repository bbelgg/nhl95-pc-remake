extends SceneTree

func _initialize():
    run.call_deferred()

func clear(folder):
    if not DirAccess.dir_exists_absolute(folder):return
    for file in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(file))
    DirAccess.remove_absolute(folder)

# A pack whose poses are missing, incomplete or altered shows classic graphics.
func poses(game,event,real):
    var folder=HdAssets.root.path_join("stage5")
    for file in HdAssets.REQUIRED+["live/manifest.json","live/live.bin"]:
        DirAccess.make_dir_recursive_absolute(HdAssets.root.path_join(file).get_base_dir())
        DirAccess.copy_absolute(real.path_join(file),HdAssets.root.path_join(file))
    for damage in ["missing","incomplete","altered"]:
        clear(folder)
        if damage!="missing":
            DirAccess.make_dir_recursive_absolute(folder)
            DirAccess.copy_absolute(real+"/stage5/manifest.json",folder+"/manifest.json")
        if damage=="altered":
            for file in DirAccess.get_files_at(real+"/stage5"):DirAccess.copy_absolute(real+"/stage5/"+file,folder.path_join(file))
            var book=FileAccess.open(folder+"/book.json",FileAccess.READ_WRITE)
            book.store_8(32)
            book.close()
        assert(HdAssets.available(),"the base pack is sound")
        game._unhandled_input(event)
        assert(game.hd==null and game.hd_stage==null and game.rink.texture==game.classic_rink,damage)
    clear(folder)
    # an installed pack of before the players' 3D model is not used
    clear(HdAssets.root.path_join("live"))
    assert(not HdAssets.available(),"an old pack is ignored")
    for file in HdAssets.REQUIRED:DirAccess.remove_absolute(HdAssets.root.path_join(file))
    print("POSES FALLBACK PASS")

func run():
    var real=HdAssets.root
    HdAssets.root=ProjectSettings.globalize_path("res://tmp/hd-review/incomplete")
    DirAccess.make_dir_recursive_absolute(HdAssets.root)
    DirAccess.copy_absolute(real+"/manifest.json",HdAssets.root+"/manifest.json")
    var game=load("res://view/Main.tscn").instantiate()
    game.config={"home":12,"away":9,"user1":1,"user2":2,"anthem":false,"camera":1}
    game.hd_enabled=true
    root.add_child(game)
    game.set_physics_process(false)
    game._update_view()
    assert(game.hd==null and game.rink.texture==game.classic_rink)
    var event=InputEventKey.new()
    event.pressed=true
    event.keycode=KEY_G
    poses(game,event,real)
    HdAssets.root=real
    event.keycode=KEY_F11
    game._unhandled_input(event)
    assert(game.hd==null)
    event.keycode=KEY_G
    event.meta_pressed=true
    game._unhandled_input(event)
    assert(game.hd==null)
    event.meta_pressed=false
    event.echo=true
    game._unhandled_input(event)
    assert(game.hd==null)
    event.echo=false
    for expected in [true,false,true]:
        game._unhandled_input(event)
        game.hd_stage.sync()
        assert(game.hd_stage.active==expected)
        assert((game.rink.texture!=game.classic_rink)==expected)
    game.hd_enabled=false
    game.select_art.call()
    game._update_view()
    assert(game.hd==null and game.rink.texture==game.classic_rink and not game.hd_stage.active)
    game.hd_enabled=true
    game.select_art.call()
    game._update_view()
    game.hd_stage.sync()
    assert(game.hd_stage.active and game.hd_stage.illustrated!=null)
    if await load("res://tests/hd/shutdown.gd").release(self,game):
        print("FALLBACK PASS")
        quit()
    else:quit(1)
