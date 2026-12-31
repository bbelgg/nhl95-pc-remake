extends SceneTree
# The HD look in the game against a classic match: same controls, simulation, camera
# and replay. Checks every pose the look picks and that it puts everything back.
# Modes: --verify, --two, --shots, --cpu.
var pose
const IMPACTS=[0x681,0x6d9,0x993,0x5c1,0x5d9,0x5f1,0x609,0x621,0xed7,0xf0f,0xf55,0xf9b,0xfe1,0x1027,0x1055]
var impact_frames={}
var impacts={}
var changed=0
var replay_changes=0
var before_pose=[]
var before_shadows=[]
var moved_shadows=0
var failures=0
var mirrored=[0,0]
var hands=[0,0]
var counts=[0,0]
var phases=0
var motion_textures={}
var releases=0
var shifts=0
var cpu="--cpu" in OS.get_cmdline_user_args()
var two="--two" in OS.get_cmdline_user_args()
var away="--shots" in OS.get_cmdline_user_args()
var stage
var preview
const WIRES=["up","right","down","left","a","b","c","x"]
const MASKS=[1,2,4,8,16,32,64,128]

func _initialize():
    run.call_deferred()

func make_game(modern=false):
    var game=load("res://view/Main.tscn").instantiate()
    game.config={"home":0,"away":4,"user1":1,"user2":0,"anthem":false,"camera":1}
    if away:game.config={"home":3,"away":14,"user1":2,"user2":0,"anthem":false,"camera":1}
    if cpu:game.config={"home":12,"away":9,"user1":0,"user2":0,"anthem":false,"camera":1,"period_length":300}
    if two:game.config.user2=2
    game.hd_enabled=modern
    game.process_mode=Node.PROCESS_MODE_DISABLED
    root.add_child(game)
    return game

func drive(mask,prefix="p1_"):
    for i in WIRES.size():
        var action = prefix+WIRES[i]
        if mask & MASKS[i]: Input.action_press(action)
        else: Input.action_release(action)

# Check real action wires independently of the two synchronized games.
func validate_inputs():
    var controls=Controls.new()
    var masks=[1,3,2,6,4,12,8,9,0]
    for direction in masks.size():
        drive(masks[direction])
        for tick in 3:
            check(controls.step()==[direction,8,0,0],tick,"direction "+str(direction))
    for mask in [16,32,64,128,16|32]:
        var button=64 if mask==(16|32) else mask
        drive(mask)
        check(controls.step()==[8|button,8,button,0],mask,"button edge")
        drive(0)
        for tick in 2:
            check(controls.step()==[8|button,8,0,0],mask,"sample hold")
        for tick in 3:
            check(controls.step()==[8,8,0,0],mask,"button release")

func script_mask(t):
    if away and t in [6410,6415,6420]:return 32
    if t < 195: return 0
    if t < 213: return 4 | 16
    if t < 255: return 1
    if t < 270: return 1 | 32
    # Change every nine ticks, including direct reversals and diagonals.
    var mask = [2,8,2,8,1,4,1,4,3,12,9,6,0][int((t-270)/9)%13]
    var phase = (t-270)%150
    if phase in range(24,30): mask |= 16
    if phase in range(60,75): mask |= 32
    if phase in range(108,114): mask |= 64
    return mask

func advance(game):
    if cpu:
        game._physics_process(1.0/60)
        if not game.hd_enabled:game.settle_view()     # (it has no HD stage that would)
        game.announcer._process(1.0/60)
        return [8,8,0,0]
    var c = game.controls.step()
    game.sim.step(c[0],c[1],c[2],c[3])
    game.sim.message_frame()
    game._update_view()
    return c

func snapshot(sim):
    var data = [sim.step_count,sim.clock_seconds,sim.clock_sub,sim.user1_slot,sim.user2_slot,
                sim.puck_carrier,sim.pass_target,sim.action_shot,sim.shot_power,
                sim.shot_in_flight,sim.last_shooter]
    for e in sim.entities:
        data.append([e.x,e.y,e.z,e.vx,e.vy,e.vz,e.facing,e.anim,e.anim_pos,
                     e.frame,e.flags,e.flags2,e.roster_idx,e.left_handed,e.state()])
    return data

func check(ok,t,what):
    if not ok:
        if failures < 5: print("Mismatch at ",t," ",what)
        failures += 1

func source_state(src):
    return [src.transform,src.visible,src.texture,src.offset,src.flip_h,src.flip_v]

func painted_state(child):
    return [child.visible,child.texture,child.offset,child.material.get_shader_parameter("print_map"),
            child.material.get_shader_parameter("front"),child.transform,child.flip_h,child.flip_v]

func official_state():
    var man=stage.baseline.official
    # (not his size: live.gd sets it anew for every picture, a little slimmer for the painted one)
    return [man.visible,man.texture,man.region_rect,man.offset,man.position]

func shadow_state(pool):
    return pool.map(func(patch):return [patch.visible,patch.transform])

func apply_pose(game,t,replaying=false):
    # The adapter on its own first, then the look by hand, then both as in a match.
    stage.illustrated=null
    pose.restore()
    stage.sync()
    before_pose.clear()
    for j in 12:
        var child=stage.painted[j]
        if child.visible:check(child.texture==stage.cell_for(j),t,"baseline frame")
        before_pose.append(painted_state(child))
    var sources=game.sprites.map(source_state)
    before_shadows=stage.baseline.pools.map(shadow_state)
    before_official=official_state()
    pose.apply(game,stage)
    if before_official[0] and game.sprites[16].visible and pose.calls.has(game.sprites[16].texture):
        officials+=1
        check(stage.baseline.official.texture==pose.referee[0],t,"official not redrawn")
        check(stage.baseline.pools[12][1].visible and stage.baseline.pools[12][2].visible,t,"official without boot shadows")
    check(sources==game.sprites.map(source_state),t,"source sprite modified")
    for box in game.box_sprites:
        if box.visible:check(not empty(box.texture),t,"empty cel in the box")
    for j in 12:
        var child=stage.painted[j]
        check(child.visible==before_pose[j][0],t,"visibility")
        for i in stage.baseline.pools[j].size():
            var patch=stage.baseline.pools[j][i]
            var prior=before_shadows[j][i]
            check(patch.transform.is_finite(),t,"invalid shadow transform")
            if patch.visible and patch.position!=prior[1].origin and pose.live:
                # The live skates carry their shadows, so these move at every step.
                check(child.visible and patch.position.distance_to(game.sprites[j].position+pose.arrival.lead.get(j,Vector2.ZERO))<30.,t,"shadow away from its man")
                moved_shadows+=1
            elif patch.visible and patch.position!=prior[1].origin:
                check(child.visible and (child.texture!=before_pose[j][1] or pose.arrival.lead.get(j,Vector2.ZERO)!=Vector2.ZERO),t,"shadow moved without pose change")
                moved_shadows+=1
        if not child.visible or not before_pose[j][0]:continue
        if child.texture!=before_pose[j][1]:
            if replaying:replay_changes+=1
            else:changed+=1
        check(child.material.shader==preview,t,"missing preview shader")
        var page=child.texture.atlas
        check(not empty(child.texture),t,"empty cel shown")
        check(stage.maps.has(page) or pose.pages.has(page),t,"missing atlas")
        check(child.material.get_shader_parameter("print_map")==(pose.pages[page] if pose.pages.has(page) else stage.maps.get(page)),t,"wrong print map")
        check(child.offset.is_finite(),t,"invalid pivot")

# On the way to a draw the drawn player glides onto his spot. He never hops, stays
# near his real place, and is exactly on it whenever the puck is in play.
var drawn={}
var arrivals=0
var game_hops=0
var coasted=0
func inspect_arrivals(game,t):
    for j in [0,1,2,3,4,5,6,7,8,9,10,11,16]:
        var src=game.sprites[j]
        var child=stage.painted[j] if j<12 else stage.baseline.official
        var by=pose.arrival.lead.get(j,Vector2.ZERO)
        var at=src.position+child.position*src.scale
        check(at.is_equal_approx(src.position+by),t,"drawn place")
        check(by.length()<13,t,"drawn too far from the player")
        if by!=Vector2.ZERO:
            arrivals+=1
            check(game.sim.play_stopped,t,"drawn off his place in play")
        if j<12 and pose.arrival.coasting(j) and child.visible:coasted+=1
        if drawn.has(j) and src.visible and child.visible and drawn[j][2]:
            var hop=src.position.distance_to(drawn[j][1])
            if hop>4 and hop<12:     # farther is a cut straight to the draw
                game_hops+=1
                check(at.distance_to(drawn[j][0])<=4.5,t,"drawn hop")
        drawn[j]=[at,src.position,src.visible and child.visible]

var before_official=[]
var officials=0
func restore_pose(t):
    var man=official_state()
    var picked=stage.painted.map(painted_state)
    pose.restore()
    check(stage.painted.map(painted_state)==before_pose,t,"pose not restored")
    check(stage.baseline.pools.map(shadow_state)==before_shadows,t,"shadows not restored")
    check(official_state()==before_official,t,"official not restored")
    stage.illustrated=pose
    stage.sync()
    check(stage.painted.map(painted_state)==picked,t,"the match shows another pose")
    check(official_state()==man,t,"the match shows another official")

func replay_state(r):
    var f=r.frame
    var state=[r.read,r.mode,f.camera_x,f.camera_y,f.puck_carrier,f.user1_slot,f.user2_slot]
    for e in f.entities:state.append([e.xi,e.yi,e.zi,e.flags4,e.frame,e.line_slot,e.number])
    return state

func inspect_match(game,ref,t):
    var sim=game.sim
    check(snapshot(sim)==snapshot(ref.sim),t,"simulation")
    check(game.world.transform==ref.world.transform,t,"camera")
    counts[0]+=stage.ink_count
    counts[1]+=stage.fallback_count
    check(stage.active and stage.modern and stage.fallback_count==0,t,"inactive stage or template fallback")
    for j in 12:
        var src=game.sprites[j]
        if not src.visible:continue
        var child=stage.painted[j]
        if not game.badges[j].last_patch.is_empty():check(child.visible,t,"missing player")
        if not child.visible:continue
        check(child.material.shader==preview,t,"missing preview shader")
        var e=sim.entities[j]
        if impact_frames.has(e.anim) and impact_frames[e.anim].has(e.frame):
            if not impacts.has(e.anim):impacts[e.anim]=[0,0]
            impacts[e.anim][1]+=1
            if child.texture!=before_pose[j][1]:impacts[e.anim][0]+=1
        var hand=int(e.left_handed)
        hands[hand]+=1
        mirrored[int(child.flip_h)]+=1
        check(src.flip_h==ref.sprites[j].flip_h and child.flip_h==(src.flip_h!=stage.bench_mirrors.has(src.texture)),t,"mirroring")
        check(child.material.get_shader_parameter("shirt_number")==e.number,t,"number")
        if child.texture!=before_pose[j][1]:
            if motion_textures.has(src.texture):phases+=1
            continue
        var m=stage.margins.get(child.texture,Vector4.ZERO)
        check(child.offset==src.offset-Vector2(m.z if src.flip_h else m.x,m.w if src.flip_v else m.y),t,"pivot")
        check(child.texture!=src.texture and stage.bank.has(src.texture),t,"unpainted player")
        if motion_textures.has(src.texture):phases+=1

# The same recorded frame shows the same pose however it is reached.
func scrub(game):
    var tape=game.sim.replay
    tape.press(Replay.B_PLAY,1)
    tape.begin_playback()
    pose.forget()
    var shown={}
    var stops=0
    var deepest=0
    for pass_no in 3:
        for n in tape.frame_count()-1:
            tape.seek(1 if pass_no!=1 else -1,false,null)
            game._update_view()
            stage.sync()
            var now=stage.painted.map(painted_state).map(func(p):return p.slice(0,4))
            if shown.has(tape.read):check(now==shown[tape.read],n,"scrubbing changed a recorded pose")
            shown[tape.read]=now
            for j in 12:
                var turn=pose.turns.get(j,[-1,0])
                if turn[0]>=144 and turn[0]<160:
                    stops+=1
                    deepest=maxi(deepest,turn[1])
    check(shown.size()>100 and stops>0 and deepest>=10,shown.size(),"no long stop in the replay")
    print("SCRUB frames ",shown.size()," stop samples ",stops," longest age ",deepest)

# The match clock is still in a highlight. Poses must age there anyway.
func highlight(game):
    var before=game.sim.step_count
    game.play_highlight(0,4,[0,0],1)
    var e=game.sim.entities[1]
    e.facing=4      # towards the camera: this fall has every step drawn
    Anim.set_animation(e,1753)
    e.frame_wait=0
    e.flags|=Entity.F_BUSY
    var clocks={}
    var cels={}
    for t in 90:
        if game.mode!=game.Mode.HIGHLIGHT:break
        game._highlight_step()
        stage.sync()
        check(stage.illustrated==pose and pose.clock==pose.HIGHLIGHT,t,"highlight look")
        if pose.hits.has(1):
            clocks[game.steps_done-pose.hits[1][1]]=true
            cels[stage.painted[1].texture]=true
    check(game.sim.step_count==before,0,"the match clock moved")
    check(clocks.size()>10 and cels.size()>6,clocks.size(),"falls froze in a highlight")
    print("HIGHLIGHT fall ages ",clocks.size()," cels ",cels.size())
    if game.mode==game.Mode.HIGHLIGHT:game.highlight_over.emit()
    await process_frame

# Head height of the original faceoff centers over the ice anchor, in original pixels.
const HEADS={359:18,360:21,361:19,362:18,363:19,364:18,365:18,366:18,367:17,368:18}

# Every cel of both centers is redrawn, on the puck too, and stands as tall as the original.
func validate_centers(game):
    var folder=HdAssets.root+"/stage5/"
    var book=JSON.parse_string(FileAccess.get_file_as_string(folder+"book.json")).native
    var art={}
    var cels=0
    for f in HEADS:
        var shape=game.frames[f]
        for side in 2:
            var tex=game.hd.texture(f,side,shape)
            var keys=[pose.name_of(tex)]
            for d in stage.variants.get(tex,{}):keys.append(keys[0]+"@%d,%d"%[d.x,d.y])
            check(not stage.approaches.has(tex),f,"faceoff cel with an approach")
            for key in keys:
                if not book.has(key) or pose.groups.has(key):
                    check(false,f,"faceoff center not redrawn "+key)
                    continue
                var a=book[key]
                var cel=pixels(pose.native[key][0].atlas,art).get_region(Rect2i(a[1],a[2],a[3],a[4]))
                var top=(cel.get_used_rect().position.y-a[5][1]-a[6][1])*HdPack.UNIT.y
                check(a[6][1]==shape.center_y*HdPack.SCALE,f,"faceoff pivot")
                check(absf(top+HEADS[f])<1.1,f,"faceoff height %.1f %s"%[top,key])
                cels+=1
    print("CENTERS cels ",cels)
    check(cels>=20,cels,"faceoff coverage")

# A glide or stride never drops back to the older art, on the puck or off it.
func validate_skating(game):
    var cels={}
    for f in 80:
        for tick in 11:
            for side in 2:
                var tex=game.hd.motion.lookup(f,tick,side)[0]
                var keys=[pose.name_of(tex)]
                for d in stage.variants.get(tex,{}):keys.append(keys[0]+"@%d,%d"%[d.x,d.y])
                for d in stage.approaches.get(tex,{}):keys.append(keys[0]+"@?%d,%d"%[d.x,d.y])
                for key in keys:
                    check(pose.groups.has(key),f,"skating cel not redrawn "+key)
                    cels[key]=true
    print("SKATING cels ",cels.size())
    check(cels.size()>=1100,cels.size(),"skating coverage")

# The first and last row that hold more than a few pixels of the figure.
func figure_rows(img,original):
    var top=-1
    var end=-1
    for y in img.get_height():
        var n=0
        for x in img.get_width():
            var c=img.get_pixel(x,y)
            # The original cels carry their ice shadow, light blue or dark red.
            if original and ((c.b>.75 and c.r<.52 and c.g>.35) or (c.r>.2 and c.r<.3 and c.g<.02 and c.b<.02)):continue
            if c.a>.78:n+=1
        if n>(1 if original else 4):
            if top<0:top=y
            end=y+1
    return Vector2(top,end)

# The official stands on the ice where the original does, in every cel.
func validate_officials(game):
    check(pose.referee!=null and pose.referee[1].size()==218,0,"officials coverage")
    if pose.referee==null:return
    var page=pose.referee[0].get_image()
    var total=0.
    var cels=0
    for f in pose.referee[1]:
        var a=pose.referee[1][f]
        check(stage.pack.banks[2].has(f) and stage.baseline.sprites.has(stage.pack.banks[2][f][0]),f,"unknown official")
        check(Rect2(Vector2.ZERO,page.get_size()).encloses(a[0]) and a[2].size()==2,f,"official cel")
        # 699-702 show no official in the original, and in 787-810 he is down.
        if (f>=699 and f<=702) or (f>=787 and f<=810):continue
        var shape=game.frames[f]
        var was=figure_rows(game._texture(f,-1,false).get_image(),true)-Vector2.ONE*shape.center_y
        var now=(figure_rows(page.get_region(Rect2i(a[0])),false)+Vector2.ONE*(a[1].y-a[0].size.y*.5))*HdPack.UNIT.y*stage.baseline.official.scale.y
        check(absf(now.y-was.y)<5.,f,"official off the ice %.1f"%(now.y-was.y))
        check(absf(now.x-was.x)<8.,f,"official height %.1f"%(now.x-was.x))
        total+=absf(now.y-was.y)
        cels+=1
    print("OFFICIALS cels ",cels," boots off by ",snappedf(total/cels,.01))
    check(cels==190 and total/cels<.8,cels,"officials on the ice")

func digest(cell,images):
    var out=[]
    for page in [cell.atlas,stage.maps[cell.atlas]]:
        out.append(hash(pixels(page,images).get_region(Rect2i(cell.region)).get_data()))
    return out

func pixels(page,images):
    if not images.has(page):
        images[page]=page.get_image()
        if images[page].is_compressed():images[page].decompress()
    return images[page]

func empty(tex):
    return tex is AtlasTexture and tex.atlas==stage.atlas.blank

# Both teams draw from the same art, so a dark cel is its light twin unless it was
# drawn on its own. Every page is compressed, with an exact print map.
func validate_sharing():
    var twins=[0,0]
    for r in stage.atlas.rows:
        if r[1]>=0 and "14-1" in r[0]:twins[0]+=1
    var lights={}
    for r in stage.atlas.rows:
        if not "14-1" in r[0]:lights[[r[0],r[4]]]=r
    for r in stage.atlas.rows:
        var light=lights.get([r[0].replace("14-1","3-0"),r[4]])
        if r[1]<0 or not "14-1" in r[0] or light==null or light[1]<0:continue
        twins[1]+=1
        check(r[1]==light[1] and r[2]==light[2] and r[3]==light[3],0,"dark cel not shared "+r[0])
    var pages=stage.atlas.pages+pose.pages.keys()
    for page in pages:
        var map=pose.pages.get(page,stage.maps.get(page))
        check(page.get_format()==Image.FORMAT_DXT5 and map.get_format()==Image.FORMAT_RGB8,0,"page format")
        check(page.get_size()==map.get_size() and int(page.get_width())%4==0 and int(page.get_height())%4==0,0,"page size")
    print("SHARED dark cels ",twins[1]," of ",twins[0]," pages ",pages.size())
    check(twins[1]>3200,twins[1],"sharing")

func validate_motion():
    var base_cells={}
    for side in 2:
        for frame in stage.pack.patches[side]:
            var texture=stage.pack.banks[side][frame][0]
            check(stage.bank.has(texture),frame,"missing base texture")
            base_cells[texture]=true
    check(base_cells.size()==1708,0,"base coverage")
    check(stage.bench_mirrors.size()==8,0,"bench alias count")
    for side in 2:
        for f in range(876,880):
            var frames=stage.pack.banks[side]
            var tex=frames[f][0]
            var mirror=stage.bank[tex]
            var forward=stage.bank[frames[f+4][0]]
            check(stage.bench_mirrors.has(tex) and mirror.atlas==forward.atlas and mirror.region==forward.region,f,"bench artwork")
    for tex in stage.bank:
        var cel=stage.bank[tex]
        var pad=stage.margins[cel]
        check(cel.get_size()==tex.get_size()+Vector2(pad.x+pad.z,pad.y+pad.w),0,"packed pivot")
        check(stage.maps.has(cel.atlas) and (empty(cel) or Rect2(Vector2.ZERO,cel.atlas.get_size()).encloses(cel.region)),0,"packed texture")
        if empty(cel):
            var key=pose.name_of(tex)
            check((pose.groups.has(key) or pose.native.has(key)) and not stage.bench_mirrors.has(tex),0,"missing cel without a pose "+key)
    var samples=stage.pack.motion.samples
    for frame in samples:
        for tick in samples[frame]:
            var pair=samples[frame][tick]
            check(pair.size()==2,frame,"missing motion side")
            for record in pair:
                var tex=record[0]
                motion_textures[tex]=true
                var cell=stage.bank.get(tex)
                check(cell!=null and cell!=tex and stage.maps.has(cell.atlas) and stage.margins.has(cell),
                    frame,"missing painted phase "+str(tick))
    # Keeper replaces twelve old motion phases for each team.
    print("MOTION frames ",samples.size()," textures ",motion_textures.size())
    check(samples.size()==369 and motion_textures.size()==6450,0,"motion coverage")

func validate_tracks(game):
    var index=JSON.parse_string(FileAccess.get_file_as_string(HdAssets.root+"/src/inventory.json"))
    var tracks=0
    var cells=0
    var team_art=0
    var skipped={}
    for item in index.records:
        var id=int(item.id)
        if id in IMPACTS:
            impact_frames[id]={}
            for direction in item.raw:
                for key in direction:impact_frames[id][int(key[0])]=true
        var player=int(item.slot)<12
        for direction in item.raw:
            tracks+=1
            for key in direction:
                var f=int(key[0])
                for side in ([0,1] if player else [-1]):
                    var tex=game.hd.texture(f,side,game.frames[f])
                    if tex==null:
                        skipped[f]=true
                        continue
                    cells+=1
                    if player and game.hd.patches[side].has(f):
                        check(stage.bank.has(tex),f,"missing V14 base pose")
                        team_art+=1
                    if item.group=="Official":
                        check(stage.baseline.sprites.has(tex),f,"official lookup")
    print("TRACKS ",tracks," resolved references ",cells," player references ",team_art," native fallbacks ",skipped.keys())
    # The game's own art stands in for these alone (tests/hd/colors.gd).
    var plain=preload("res://view/hd/official.gd").PLAIN
    check(tracks==952 and skipped.size()==plain.size() and skipped.has_all(plain),0,"track coverage")
    check(stage.baseline.sprites.size()==223,0,"official coverage")
    for table in [stage.approaches,stage.variants]:
        for tex in table:
            for d in table[tex]:
                for flip in [false,true]:
                    var delta=Vector2(-d.x if flip else d.x,d.y)
                    check(stage.choose(tex,delta,flip,false,table==stage.approaches)==table[tex][d],0,"stick mirror")

# Separate scripted contact drill after the normal match. Start the same native
# animations on both sides, then let both simulations advance under no input.
func contact_drill(game,ref):
    impacts.clear()
    var animations=[0x681,0x6d9,0x993,0x5c1,0xed7]
    for match_view in [game,ref]:
        for side in 2:
            for i in animations.size():
                var e=match_view.sim.entities[side*6+i]
                e.flags|=Entity.F_BUSY
                e.frame_wait=0
                e.facing=side*4
                Anim.set_animation(e,animations[i])
    for t in 100:
        var want=advance(ref)
        check(advance(game)==want,t,"drill input")
        apply_pose(game,t)
        inspect_match(game,ref,t)
        restore_pose(t)
        check(game.sim.replay.buf==ref.sim.replay.buf,t,"drill replay recording")
    print("SCRIPTED impact [changed,total] by animation id ",impacts)
    for id in animations.slice(0,3):
        check(impacts.has(id),id,"missing scripted fall")

func run():
    seed(9503)
    validate_inputs()
    drive(0)
    var ref=make_game()
    var game=make_game(true)
    stage=game.hd_stage
    if stage==null or ref.hd!=null:
        push_error("Expected HD and classic match views")
        quit(1)
        return
    pose=stage.illustrated
    var shown=stage.atlas.rows.filter(func(r):return r[1]>=0).size()
    print("BANK cels ",shown," of ",stage.atlas.rows.size())
    check(shown>6000 and shown<stage.atlas.rows.size(),0,"base cels")
    preview=pose.SHADER
    stage.sync()
    validate_motion()
    validate_sharing()
    validate_tracks(game)
    if not (cpu or two or away):
        validate_centers(game)
        validate_skating(game)
        validate_officials(game)
    var ticks=8515 if cpu else (6450 if away else 1500)
    var shooters=[0,0]
    var p2_changes=0
    for t in ticks:
        drive(0 if cpu else script_mask(t))
        if two:drive(script_mask(t+63),"p2_")
        var shooting=game.sim.action_shot
        var old=game.sim.user1_slot
        var want=advance(ref)
        var got=advance(game)
        check(want==got,t,"input")
        if two and got[1]!=8:p2_changes+=1
        if old!=game.sim.user1_slot:shifts+=1
        if shooting and not game.sim.action_shot and game.sim.shot_in_flight and game.sim.last_shooter==old and old>=0:
            releases+=1
            shooters[int(game.sim.entities[old].left_handed)]+=1
            print("RELEASE ",t," slot ",old," hand ",game.sim.entities[old].left_handed)
        apply_pose(game,t)
        inspect_match(game,ref,t)
        inspect_arrivals(game,t)
        restore_pose(t)
        check(game.sim.replay.buf==ref.sim.replay.buf,t,"replay recording")
    drive(0)
    if two:
        drive(0,"p2_")
        check(p2_changes>0,ticks,"P2 inputs")
        check(game.sim.replay.frame_count()>0,ticks,"replay captured")
        var before=snapshot(game.sim)
        ref._start_replay(false)
        game._start_replay(false)
        ref.sim.replay.press(Replay.B_PLAY,1)
        game.sim.replay.press(Replay.B_PLAY,1)
        var seen={}
        for t in 45:
            ref._replay_step(2)
            game._replay_step(2)
            ref.settle_view()       # (it has no HD stage that would)
            apply_pose(game,t,true)
            seen[game.sim.replay.read]=true
            check(replay_state(game.sim.replay)==replay_state(ref.sim.replay),t,"replay state")
            check(game.world.transform==ref.world.transform,t,"replay camera")
            check(snapshot(game.sim)==before,t,"live simulation during replay")
            for child in stage.painted:
                if child.visible:check(child.material.shader==preview,t,"replay preview shader")
            check(stage.active and stage.ink_count>0 and stage.fallback_count==0,t,"replay art")
            restore_pose(t)
        check(replay_changes>0,ticks,"no replay pose changes")
        check(seen.size()>1,ticks,"replay did not advance")
        scrub(game)
        print("REPLAY distinct frames ",seen.size()," pose changes ",replay_changes)
        ref._end_replay()
        game._end_replay()
        apply_pose(game,ticks)
        restore_pose(ticks)
        check(game.sim.replay.buf==ref.sim.replay.buf,ticks,"replay recording changed")
        check(snapshot(game.sim)==before,ticks,"replay mutated live match")
        print("P2 active samples ",p2_changes," replay steps 45")
    if away:check(shooters.min()>0,ticks,"both shooting sides")
    print("CONTROLS ",ticks," ticks, handedness ",hands," mirrored ",mirrored," V14/template ",counts," phase samples ",phases," releases ",releases," switches ",shifts)
    check(hands.min()>0 and mirrored.min()>0 and phases>0 and counts[0]>0 and counts[1]==0 and (cpu or shifts>0),ticks,"match coverage")
    print("POSE changed painted texture samples ",changed," repositioned shadows ",moved_shadows)
    check(changed>0,ticks,"selector never changed a live texture")
    check(moved_shadows>0,ticks,"shadow adjustment untested")
    print("LIVE impact [changed,total] by animation id ",impacts)
    if cpu:
        print("REFEREE ticks ",officials)
        check(officials>5000,ticks,"official not shown")
        print("ARRIVALS game hops ",game_hops," shifted samples ",arrivals," coasting samples ",coasted)
        check(game_hops>10 and arrivals>100 and coasted>100,ticks,"no arrivals seen")
        check(impacts.get(1753,[0])[0]>0,ticks,"no live backward falls changed")
    elif not two and not away:
        contact_drill(game,ref)
    if two:await highlight(game)
    pose=null
    stage=null
    game.queue_free()
    ref.queue_free()
    await process_frame
    await process_frame
    print("VERIFY failures ",failures)
    quit(1 if failures else 0)
