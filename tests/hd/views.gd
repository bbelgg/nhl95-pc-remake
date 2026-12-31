extends SceneTree
var base=OS.get_cmdline_user_args()[0]
var game
var stage
var board=SubViewport.new()
func _initialize():
    root.set_flag(Window.FLAG_NO_FOCUS,true)
    run.call_deferred()

func report(label):
    stage.sync()
    game._update_view()
    stage.sync()
    var colors=[]
    for j in [1,7]:
        var s=stage.painted[j]
        colors.append([s.visible,s.material.get_shader_parameter("body_color"),s.material.get_shader_parameter("road_jersey")])
    print("KIT ",label," ",stage.identities," sim ",game.sim.opt_jersey," active ",colors)
    var road=label in ["swapped","restored"]
    if colors[0][2]!=road or colors[1][2]==road:push_error("Bad jersey "+label)
    for draw in 3:await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_jpg(base+"/tmp/hd-review/"+label+".jpg",.96)

func run():
    game=load("res://view/Main.tscn").instantiate()
    game.config={"home":12,"away":9,"user1":1,"user2":2,"anthem":false,"camera":1}
    game.hd_enabled=true
    root.add_child(game)
    game.set_physics_process(false)
    stage=game.hd_stage
    await report("default")
    game.sim.opt_jersey[0]=1
    game.sim.opt_jersey[1]=0
    game.apply_jerseys()
    await report("swapped")
    game.play_highlight(0,4,[0,0],1)
    for t in 36:
        if game.mode==game.Mode.HIGHLIGHT:
            game._highlight_step()
            stage.sync()
    await report("highlight36")
    if game.mode==game.Mode.HIGHLIGHT:game.highlight_over.emit()
    await report("restored")
    board.size=Vector2i(1280,720)
    board.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(board)
    var bg=ColorRect.new()
    bg.size=board.size
    bg.color=Color("dfecf6")
    board.add_child(bg)
    var ids=[[1070,1071,974,424],[975,976,977,427]]
    var stamps=[0,3,5,7,9,10,11,12,13,14,31,32,34,36,39,42]
    var step=0
    for direction in 2:
        for side in 2:
            var j=5+side*6
            var e=game.sim.entities[j]
            e.line_slot=0
            e.anim=4637
            e.heading=(6+direction)<<16
            var flip=side==1
            if flip:e.flags4|=Entity.F4_MIRROR
            else:e.flags4&=~Entity.F4_MIRROR
            stage.pack.motion.previous.clear()
            var t=0
            var axis=Vector2(220+640*side,228+360*direction)
            if flip:axis.x+=200
            var label=Label.new()
            label.text="Direction %d   /   %s"%[6+direction,stage.identities[side]]
            label.position=Vector2(16+640*side,8+360*direction)
            label.add_theme_color_override("font_color",Color("1a3654"))
            board.add_child(label)
            for n in 4:
                var f=ids[direction][n]
                var duration=[6,5,21,11][n]
                for h in duration:
                    e.frame=f
                    e.anim_pos=n*2
                    e.anim_hold=duration-1-h
                    game.sim.step_count+=1
                    game._update_view()
                    stage.sync()
                    var sprite=stage.painted[j]
                    if t in stamps:
                        var tile=Sprite2D.new()
                        tile.position=axis
                        tile.centered=false
                        tile.texture=sprite.texture
                        tile.offset=sprite.offset
                        tile.flip_h=sprite.flip_h
                        tile.material=sprite.material.duplicate()
                        tile.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
                        var k=stamps.find(t)
                        if not side and not direction:
                            var container=Node2D.new()
                            container.name="Phase"+str(k)
                            board.add_child(container)
                        board.get_node("Phase"+str(k)).add_child(tile)
                        print("POSE ",direction," ",side," ",t," ",f," ",stage.pack.motion.previous[j][6]," visible ",sprite.visible," gear ",sprite.material.get_shader_parameter("goalie")," offset ",sprite.offset)
                    t+=1
    for k in stamps.size():
        for q in stamps.size():board.get_node("Phase"+str(q)).visible=q==k
        await RenderingServer.frame_post_draw
        board.get_texture().get_image().save_png(base+"/tmp/hd-review/save-%02d.png"%stamps[k])
    board.queue_free()
    stage=null
    var ok=await load("res://tests/hd/shutdown.gd").release(self,game)
    print("RELEASED ",ok)
    quit(0 if ok else 1)
