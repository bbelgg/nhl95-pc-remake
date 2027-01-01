extends SceneTree
# Every place that shows a team's players wears the same kit: the ice, both benches
# and the penalty boxes, for each team of every roster set in each jersey. The kits
# keep to the classic palettes. Needs hd_pack.
#   godot --headless --path . --script tests/hd/colors.gd
const Styles=preload("res://view/hd/styles.gd")
const Recipes=preload("res://view/hd/recipes.gd")
const Wardrobe=preload("res://view/hd/wardrobe.gd")
const PARTS=["body_color","sleeve_color","trim_color","secondary_color","helmet_color","pants_color","glove_color","arm_color","sock_color"]
var failures=0

func _initialize():run.call_deferred()

func check(ok,what):
    if ok:return
    failures+=1
    if failures<20:print("FAIL ",what)

func wears(material):
    return PARTS.map(func(part):return material.get_shader_parameter(part))

# The same colour, give or take the toning down.
func alike(a,b):
    if maxf(absf(a.r-b.r),maxf(absf(a.g-b.g),absf(a.b-b.b)))<.3:return true
    if minf(a.s,b.s)<.4 or minf(a.v,b.v)<.2:return false
    return absf(wrapf(a.h-b.h,-.5,.5))<.12

# Every team of every set has a kit of its own, in the colours of its classic one.
func teams():
    var files=RosterSets.palette_files(root.get_node("GameFiles").read_raw("homepals.bin"),root.get_node("GameFiles").read_raw("awaypals.bin"),true)
    var rink=root.get_node("GameFiles").read_raw("rinkpal.qfs")
    var found=[]
    for set_index in RosterSets.installed():
        var base=RosterSets.exhibition_database(set_index)
        for team in base.team_count():
            var info=base.load_team(team)
            if info==null or info.abbrev.strip_edges()=="":continue
            for jersey in 2:
                var pick=Wardrobe.pick(team,set_index,jersey)
                var who="%d %s %d"%[set_index,info.abbrev,jersey]
                check(pick[0]!="",who+" has no kit")
                check(pick[0].get_slice(":",pick[0].get_slice_count(":")-1)==info.abbrev.strip_edges(),who+" wears "+pick[0])
                check(pick[2]==("" if set_index==0 else pick[2].get_slice("-",0)+"-"+info.abbrev.strip_edges()),who+" looks for logo "+pick[2])
                found.append(pick)
                var kit=Recipes.find(pick[0],pick[1]==1)
                # Clubs with a new look keep the old one in the classic graphics.
                if kit.is_empty() or RosterSets.logo_index(team,set_index)>=0:continue
                var record=RosterSets.palette_index(team,set_index)
                var classic=GamePalette.build(rink,files[0],files[1],record,record,jersey,jersey)
                var table=classic.table(0,false)
                for part in [[0,0xa6],[1,0xa3],[2,0x9d],[5,0xbf],[6,0xb2],[7,0xb6]]:
                    var want=classic.colors[table[part[1]]]
                    check(alike(Color(kit[3][part[0]]),want),"%s part %d is %s, classic %s"%[who,part[0],kit[3][part[0]],want.to_html(false)])
    return found

# Which file a team's logo comes from. Uses files of its own, since the real ones are private.
func logos():
    var crests=preload("res://view/hd/crests.gd")
    var kept=HdAssets.logos
    HdAssets.logos=ProjectSettings.globalize_path("res://tmp/hd-review/logos")
    DirAccess.make_dir_recursive_absolute(HdAssets.logos)
    # Each pack has its logos in its own folder: here folders of the test's own.
    var folders={}
    var dirs={}
    for pack in RosterPacks.all().values():
        dirs[pack]=pack.dir
        pack.dir=HdAssets.logos+"/"+pack.id+"/"
        folders[pack.tag]=pack.dir+"logos/"
        DirAccess.make_dir_recursive_absolute(folders[pack.tag])
    var root=HdAssets.root
    HdAssets.root=HdAssets.logos+"/none"
    for name in ["SM27-TAP","SM27-TAP-dark","SM27-HPK","SM94-HPK","NHL27-PIT","SM27-LUK","SM27-LUK-light"]:
        var mark=Image.create(40,20,false,Image.FORMAT_RGBA8)
        mark.fill_rect(Rect2i(4,4,30,10),Color.RED)
        mark.save_png(folders[name.get_slice("-",0)]+name+".png")
    var broken=FileAccess.open(folders["INT"]+"INT-FIN.png",FileAccess.WRITE)
    broken.store_string("no picture");broken.close()
    for row in [["SM27-TAP",false,"SM27-TAP"],["SM27-TAP",true,"SM27-TAP-dark"],["SM94-TAP",true,"SM27-TAP-dark"],
            ["SM94-HPK",true,"SM94-HPK"],["SM27-HPK",true,"SM27-HPK"],["NHL27-PIT",false,"NHL27-PIT"],["SM94-LUK",false,"SM27-LUK-light"],["SM27-LUK",true,"SM27-LUK"],["PIT",false,""],["SM27-KAR",false,""],["",false,""]]:
        var found=crests.find(row[0],row[1]).get_file().get_basename()
        check(found==row[2],"logo of %s is %s, not %s"%[row[0],found,row[2]])
    # The clubs of 1994-95 have files of their own, which the same club in a pack wears too where the pack has none.
    var classic_mark=Image.create(40,20,false,Image.FORMAT_RGBA8)
    classic_mark.fill(Color.BLUE);classic_mark.save_png(HdAssets.logos+"/NHL95-PIT.png")
    for row in [["","PIT","NHL95-PIT"],["NHL27-PIT","NHL27:PIT","NHL27-PIT"],["","BOS",""],["",""  ,""]]:
        check(crests.own(row[0],row[1],true).get_file().get_basename()==row[2],"%s does not wear %s"%row.slice(1))
    # A club that is in both NHL sets keeps its old logo in the old one.
    for set_index in [0,3]:
        for team in RosterSets.exhibition_database(set_index).team_count():
            var pick=Wardrobe.pick(team,set_index,0)
            if pick[0]=="PIT":check((crests.find(pick[2],false)!="")==(set_index!=0),"PIT logo in set %d"%set_index)
    var blank=ImageTexture.create_from_image(Image.create(4,4,false,Image.FORMAT_RGBA8))
    var made=crests.make("SM27-TAP","SM27:TAP",false,blank,null)
    check(made!=blank and made.get_size()==Vector2(crests.SIZE),"a logo file is not used")
    check(crests.make("SM27-KAR","SM27:KAR",false,blank,null)==blank,"a missing logo is not blank")
    # What a team wears on its chest in place of the logo, by the jersey, with its margins.
    for ending in ["-light","-dark"]:
        var mark=Image.create(256,192,false,Image.FORMAT_RGBA8)
        mark.fill_rect(Rect2i(100,80,20,10),Color.BLUE if ending=="-light" else Color.WHITE)
        mark.save_png(HdAssets.logos+"/PIT-chest"+ending+".png")
    for road in [false,true]:
        var worn=crests.chest("PIT",road,blank)
        check(worn!=blank and worn.get_size()==Vector2(256,192) and worn.get_image().get_pixel(105,85)==(Color.WHITE if road else Color.BLUE),"the chest of PIT, road %s"%road)
    check(crests.chest("MTL",false,blank)==blank and crests.chest("",false,blank)==blank,"a chest without a file is not the logo")
    print("The next errors, about a file that is not a PNG, are expected")
    check(crests.make("INT-FIN","INT:FIN",false,blank,null)==blank,"a broken logo is not blank")
    HdAssets.logos=kept
    HdAssets.root=root
    for pack in dirs:pack.dir=dirs[pack]
    crests.forget()
    if FileAccess.file_exists(kept+"/NYR-chest-light.png"):
        for set_index in [0,3]:
            for team in RosterSets.exhibition_database(set_index).team_count():
                for jersey in 2:
                    var pick=Wardrobe.pick(team,set_index,jersey)
                    var worn=crests.chest(pick[0],pick[1]==1,blank)
                    check((worn!=blank)==(pick[0]=="NYR" or set_index==0 and (pick[0]=="WSH" or pick[0]=="PIT" and pick[1]==1)),"the chest of %s in set %d"%[pick,set_index])

# The highlight of another game shows the teams of the database, not of the sets on the ice.
func highlight():
    var game=load("res://view/Main.tscn").instantiate()
    var S=1
    game.config={"home":12,"away":1,"set_home":S,"set_away":S,"db_home":RosterSets.exhibition_database(S),"db_away":RosterSets.exhibition_database(S),"user1":0,"user2":0,"anthem":false,"camera":1}
    game.hd_enabled=true
    root.add_child(game)
    game.set_physics_process(false);game.set_process(false);game.announcer.set_process(false)
    check(game.hd_stage.identities==["SM94:KAR","SM94:HPK"],"the match wears "+str(game.hd_stage.identities))
    var there=[game.db.load_team(5).abbrev.strip_edges(),game.db.load_team(20).abbrev.strip_edges()]
    game.play_highlight(5,20,[1,1],1)
    check(game.hd_stage.identities==there,"the highlight of %s wears %s"%[there,game.hd_stage.identities])
    game.highlight_over.emit()
    check(game.hd_stage.identities==["SM94:KAR","SM94:HPK"],"after the highlight the match wears "+str(game.hd_stage.identities))
    await load("res://tests/hd/shutdown.gd").release(self,game)

func run():
    var looks=0
    var frames=0
    var game=load("res://view/Main.tscn").instantiate()
    game.config={"home":0,"away":1,"user1":0,"user2":0,"anthem":false}
    game.hd_enabled=true
    root.add_child(game)
    game.set_physics_process(false)
    game.set_process(false)
    var stage=game.hd_stage
    check(stage!=null,"no HD graphics")
    if stage==null:
        quit(1)
        return
    stage.hook.set_process(false)
    for t in 60:game._physics_process(1./60)
    # Frames without a print map cannot be dyed. The game's own art must not differ
    # between the teams there, or the HD copy shows the raw palette.
    for side in 2:
        for f in game.frames:
            if f<0 or stage.pack.patches[side].has(f) or stage.pack.texture(f,side,game.frames[f])==null:continue
            frames+=1
            var one=game._texture(f,0,false).get_image()
            check(one.get_data()==game._texture(f,1,false).get_image().get_data(),"frame %d has no team colors"%f)
    # Every man on a bench sits on his own team's side, with his arm raised too.
    var aisle=stage.baseline.crowd.mask.get_shader_parameter("aisle")
    for side in 2:
        var rows=stage.pack.bowl._rows[1+side]
        check(rows.size()==8,"bench seats")
        for row in rows:
            var foot=row[1][0][0].end.y
            check(foot-121>aisle if side==0 else foot<aisle,"seat %d sits on the wrong side"%row[0])
    var picks=teams()
    for i in picks.size():
        var pair=[picks[i],picks[(i+3)%picks.size()]]
        stage.identities=[pair[0][0],pair[1][0]]
        stage.pack.identities=stage.identities
        stage.pack.jerseys=[pair[0][1],pair[1][1]]
        stage.last_number.fill(-1)
        for child in stage.painted:
            if child.material.has_meta(&"palette"):child.material.remove_meta(&"palette")
        for ink in stage.box_inks:
            if ink!=null and ink.has_meta(&"palette"):ink.remove_meta(&"palette")
        stage.bench_colors()
        for j in 12:
            var e=game.sim.entities[j]
            e.frame=34
            e.line_slot=2
        game._update_view()
        game._update_box([3,3])
        stage.sync()
        var seats=stage.baseline.crowd.mask
        var kits=seats.get_shader_parameter("kits")
        for side in 2:
            var who="%s %s"%[stage.identities[side],["home","road"][stage.pack.jerseys[side]]]
            var row=Styles.KITS.get(stage.identities[side],[])
            var recipe=Recipes.find(stage.identities[side],stage.pack.jerseys[side]==1)
            var skater=stage.painted[side*6+2]
            check(skater.visible,who+" skater missing")
            var kit=wears(skater.material)
            check(kit[0]==Color(recipe[3][0] if row.is_empty() else row[stage.pack.jerseys[side]][0]) and kit[5]==Color(recipe[3][6] if row.is_empty() else row[2]),who+" on the ice")
            for n in PARTS.size():check(Color(kits[side*PARTS.size()+n]).is_equal_approx(kit[n]),who+" bench "+PARTS[n])
            check(seats.get_shader_parameter("stripe_style")[side]==skater.material.get_shader_parameter("stripe_style"),who+" bench stripes")
            check(is_equal_approx(seats.get_shader_parameter("yoke_end")[side],skater.material.get_shader_parameter("yoke_end")),who+" bench yoke")
            check(seats.get_shader_parameter("road_jersey")[side]==(stage.pack.jerseys[side]==1),who+" bench jersey")
            for n in 3:
                var man=game.box_sprites[side*3+n]
                check(man.visible and man.material==stage.box_inks[side] and wears(man.material)==kit,who+" penalty box")
            looks+=1
    logos()
    await highlight()
    print("COLORS kits ",looks," plain frames ",frames," failures ",failures)
    game.queue_free()
    await process_frame
    quit(mini(failures,1))
