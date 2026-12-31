extends RefCounted
# The illustrated poses and officials over the base cels of stage.gd.
# stage.sync() first puts back the base cels, updates them, and then this
# picks a pose for each skater from what is displayed. It reads the match and
# the sprites, and changes only the painted children and their ice shadows.
const SHADER := preload("res://view/hd/illustrated.gdshader")
const FILES := ["book.json","poses.bin","kept.bin","official.json","official.png"]

var pages={}        # colour page -> print map
var groups={}       # pose key -> {phase: [cell, margins, boots, pivot]}
var native={}       # displayed key -> corrected cell for the plain pose
var referee=null    # the officials' own page: [texture, {frame: [region, offset, boots, lifted]}]
var calls={}        # displayed official texture -> his entry
var judged=[]       # what restore() puts back on him
var reverse={}
var names={}        # displayed texture -> its key
var walk={}         # slot -> [position, stride phase]
var turns={}        # slot -> [frame, age, step, key, key before the turn]
var hits={}         # slot -> [frame, first step, animation]
var saved=[]        # what restore() puts back
var arrival=preload("res://view/hd/arrival.gd").new()
var clock=LIVE
var played={}       # [slot, recorded frame] -> its walk and turn, so scrubbing repeats it
enum {LIVE, REPLAY, HIGHLIGHT}
var changed=0
var live=null       # the 3D skaters, when the pack and the engine have them
var kept=""         # the base cels still in use, in a file of their own

static func open():
    var folder=HdAssets.root+"/stage5/"
    var info=JSON.parse_string(FileAccess.get_file_as_string(folder+"manifest.json")) if FileAccess.file_exists(folder+"manifest.json") else null
    # The keys name cells of one base bake.
    if not info is Dictionary or info.get("version")!=2 or info.get("base")!=HdAssets.stamp or not info.get("files") is Dictionary:return null
    for part in FILES:
        var name=part if info.files.has(part) else part.get_basename()+".webp"
        if not info.files.has(name) or not HdAssets.intact(folder+name,info.files[name]):return null
    var look=new()
    if not look.load_pack(folder):return null
    look.live=preload("res://view/hd/live.gd").open()
    if look.live==null and HdAssets.slim:return null
    return look

func load_pack(folder)->bool:
    kept=folder+"kept.bin"
    var book=JSON.parse_string(FileAccess.get_file_as_string(folder+"book.json"))
    if not book is Dictionary or not book.has_all(["poses","native","reverse"]):return false
    var found=preload("res://view/hd/pages.gd").read(folder+"poses.bin",HdAssets.stamp)
    if found.is_empty():return false
    var art=[]
    for pair in found[0]:
        art.append(pair[0])
        pages[pair[0]]=pair[1]
    for id in book.poses:
        var key=id.get_slice("#",0)
        if not groups.has(key):groups[key]={}
        groups[key][int(id.get_slice("#",1))]=cel(book.poses[id],art)
    for key in book.native:native[key]=cel(book.native[key],art)
    reverse=book.reverse
    var page=HdAssets.texture(folder+"official.png")
    var cels=JSON.parse_string(FileAccess.get_file_as_string(folder+"official.json"))
    if page==null or not cels is Dictionary:return false
    referee=[page,{}]
    for f in cels:
        var a=cels[f]
        var rect=Rect2(a[0],a[1],a[2],a[3])
        # His tile is 256 square with the native pivot at 128, 192.
        referee[1][int(f)]=[rect,Vector2(a[4],a[5])+rect.size*.5-Vector2(128,192),a[6]]
    return not groups.is_empty() and not native.is_empty()

func cel(a,art):
    var tex=AtlasTexture.new()
    tex.atlas=art[int(a[0])]
    tex.region=Rect2(a[1],a[2],a[3],a[4])
    var m=a[5]
    var p=a[6]
    var feet=[]
    for boot in a[7]:feet.append(Vector2(boot[0]+p[0]+m[0],boot[1]+p[1]+m[1]))
    return [tex,m,feet,Vector2(p[0],p[1])]

func name_of(tex):
    if not names.has(tex):
        names[tex]=tex.atlas.resource_path.get_file()+":%d,%d"%[tex.region.position.x,tex.region.position.y]
    return names[tex]

func forget():
    if live!=null:live.forget()
    arrival.forget()
    walk.clear()
    turns.clear()
    hits.clear()
    played.clear()

func restore():
    if live!=null:live.restore()
    arrival.restore()
    if not judged.is_empty():
        var man=judged[0]
        man.texture=judged[1]
        man.region_rect=judged[2]
        man.offset=judged[3]
        for patch in judged[4]:
            patch[0].position=patch[1]
            patch[0].scale=patch[2]
            patch[0].visible=patch[3]
        judged.clear()
    for entry in saved:
        entry[0].texture=entry[1]
        entry[0].offset=entry[2]
        entry[0].material.set_shader_parameter("print_map",entry[3])
        entry[0].material.set_shader_parameter("front",entry[4])
        for pair in entry[5]:pair[0].position=pair[1]
    saved.clear()

func apply(game,stage):
    if not saved.is_empty():restore()
    var scene=game.picture
    if scene.kind!=clock:
        forget()
        clock=scene.kind
    var now=scene.step
    if clock==LIVE:
        for j in range(12)+[Entity.Slot.REFEREE]:arrival.follow(j,game.sim.entities[j],now)
    for j in stage.painted.size():
        var child=stage.painted[j]
        if not child.visible:
            turns.erase(j)
            hits.erase(j)
            walk.erase(j)
            continue
        var src=game.sprites[j]
        if src.texture is AtlasTexture:pose(stage,j,src,child,scene.entities[j],now)
        if clock==LIVE:arrival.place(game,j,src,child,stage.baseline.pools[j])
    officiate(game,stage)
    var official=stage.baseline.official
    if clock==LIVE and official.visible and game.sprites[Entity.Slot.REFEREE].visible:
        arrival.place(game,Entity.Slot.REFEREE,game.sprites[Entity.Slot.REFEREE],official,stage.baseline.pools[12])
    if live!=null:live.apply(game,stage,now+(scene.fraction if scene.glide!=null and clock==LIVE else 0.))

# The redrawn official, with a shadow under each boot instead of one below him.
func officiate(game,stage):
    if referee==null:return
    var man=stage.baseline.official
    var ref=game.sprites[Entity.Slot.REFEREE]
    if not man.visible or not ref.visible:return
    if calls.is_empty():
        for f in referee[1]:
            if stage.pack.banks[2].has(f):calls[stage.pack.banks[2][f][0]]=referee[1][f]
    var cel=calls.get(ref.texture)
    if cel==null:return
    var pools=stage.baseline.pools[12]
    var before=[]
    for patch in pools:before.append([patch,patch.position,patch.scale,patch.visible])
    judged=[man,man.texture,man.region_rect,man.offset,before]
    man.texture=referee[0]
    man.region_rect=cel[0]
    man.offset=cel[1]
    var middle=Vector2.ZERO
    for i in 2:
        var boot=cel[2][i]
        var at=ref.transform*(man.scale*(Vector2(boot[0],boot[1])-Vector2(128,192)))
        middle+=at*.5
        # A skate in the air leaves a smaller mark.
        stage.baseline.pool_at(pools[i+1],at,Vector2(4.4,1.7)*clampf(1.35-.12*boot[2],.45,1.1))
    stage.baseline.pool_at(pools[0],middle+Vector2(.6,.12),Vector2(13.6,5.4))

func pose(stage,j,src,child,actor,now):
    if live!=null:live.picks.erase(j)
    var last=walk.get(j,[src.position,0.0])
    var traveled=src.position.distance_to(last[0])
    var old=turns.get(j,[-1,0,-1,"",""])
    # An online match can take a few steps between two pictures.
    var flows=traveled<6*(clampi(now-old[2],1,4) if clock==LIVE and old[2]>=0 else 1)
    var phase=fmod(last[1]+traveled*.215,8.) if flows else 0.
    walk[j]=[src.position,phase]
    var known=played.get([j,now]) if clock==REPLAY else null
    if known!=null:
        phase=known[0][1]
        walk[j]=known[0]
    var key=name_of(src.texture)
    for table in [stage.variants,stage.approaches]:
        if table.has(src.texture):
            var xy=table[src.texture].find_key(child.texture)
            if xy!=null and live==null:key+="@"+("?" if table==stage.approaches else "")+"%d,%d"%[xy.x,xy.y]
    var f=int(actor.frame)
    # Legs still running at the faceoff spot: the glide of the same heading.
    var coast=clock==LIVE and f<80 and f%5!=0 and arrival.coasting(j)
    if coast:
        f=f%40-f%5
        key=name_of(stage.game.hd.motion.lookup(f,0,int(j>=6))[0])
    var shown=key

    # A new heading is immediate. Only the shoulder counter-rotation and the
    # transfer of pressure carry over the next few ticks.
    var stop=f>=144 and f<160
    var turn=f>=80 and f<=95
    var carry_over=(stop and old[0]>=144 and old[0]<160) or (turn and f==old[0])
    var age=old[1]+maxi(0,now-old[2]) if carry_over and flows else 0
    var incoming=old[4] if age>0 else (old[3] if old[0]>=0 and old[0]<96 and flows else "")
    if f==old[0] and now==old[2]:
        # A fast display draws one step several times.
        age=old[1]
        incoming=old[4]
    if known!=null:
        age=known[1][1]
        incoming=known[1][4]
    turns[j]=[f,age,now,key,incoming]
    if clock==REPLAY and known==null:played[[j,now]]=[walk[j],turns[j]]
    if turn or stop:
        var n=groups.get(key,{}).size()
        var leg=int(phase*n/8.) if n>1 else 0
        var blend=mini(3,int(age/4.0)) if stop else (2 if age<2 else (1 if age<4 else 0))
        if stop or blend==0:incoming=""
        var variant=key+"~%d-%d-"%[leg,blend]+incoming
        var braking=key+"~load"
        if stop and groups.has(braking):
            # The same tick always chooses the same cel, even during a pause.
            var load_phase=0
            for threshold in [3,6,10,17,21]:
                if age>=threshold:load_phase+=1
            key=braking
            phase=8.0*(load_phase+.25)/6.
        elif groups.has(variant):key=variant

    # Recorded sprites contain a cel but no collision or hold cursor.
    var anim=int(actor.anim) if actor is Entity else -1
    # The simulation clears the animation one tick before replacing its final cel.
    if f==341 and hits.has(j) and hits[j][0]==341 and hits[j][2]==1665:anim=1665
    var fall=anim in [1665,1753,2451] and f>=272 and f<344
    var check_hit=anim in [1473,1497,1521,1545,3799] and ((f>=224 and f<=255) or (f>=888 and f<=903))
    var boards=anim==3995 and f in [947,910,281,282,283,338]
    var low=false       # on the ice or rising from it: one shadow under the body
    if fall or check_hit or boards:
        var prev=hits.get(j,[-1,now,-1])
        var start=prev[1] if prev[0]==f and prev[2]==anim and now>=prev[1] else now
        hits[j]=[f,start,anim]
        var ticks=now-start
        var segment=5 if check_hit else (4 if f>=336 else (f-272)%4)
        if boards:segment=[947,910,281,282,283,338].find(f)-1
        var step=mini(3,int(ticks/2.0))
        if segment==2:
            low=true
            step=0
            for threshold in ([2,5,8,11,15,20,27,36,43,49,53] if boards else [2,5,9,15,24,39,69,82,89,94,98]):
                if ticks>=threshold:step+=1
        if segment==5:step=mini(5,int(ticks/4.0))
        var variant=key+"~fall%d-%d-%d"%[anim,segment,step]
        if groups.has(variant):
            key=variant
            low=low or segment==3
    else:hits.erase(j)

    if live!=null:
        # The goalie has frames of his own among those he shares with the skaters.
        if stage.keeper_cells.has(src.texture) and actor.line_slot==0:
            key=key+"@keeper" if f<1070 else name_of(stage.pack.motion.samples[f][4][int(j>=6)][0])
        live.picks[j]=key+"#0"
    if not groups.has(key):
        if native.has(shown):
            var plain=native[shown]
            swap(src,child,plain,child.material.get_shader_parameter("front"))
        return
    # The original backward stride switches to a front view for one cel.
    # Keep the direction and pivot of the back-facing glide through the cut.
    var back=reverse.has(key) and not src.flip_h
    var choices=groups[reverse[key] if back else key]
    var leg_phase=int(phase*choices.size()/8.)%choices.size()
    var picked=choices[leg_phase]
    if live!=null:live.picks[j]=(reverse[key] if back else key)+"#%d"%leg_phase
    var patches=swap(src,child,picked,false if back else child.material.get_shader_parameter("front"))
    if back or coast:
        # Another cel than the sprite's: place it by its own pivot. Main mirrors
        # about the pivot's pixel, five texels wide.
        child.offset=-picked[3]-Vector2(picked[1][0],picked[1][1])
        if src.flip_h:child.offset.x=5.-child.texture.get_width()-child.offset.x
    var pools=stage.baseline.pools[j]
    if low and pools[0].visible:
        patches.append([pools[0],pools[0].position])
        pools[0].position=src.position+Vector2(.5,.2)
    for i in 2:
        var patch=pools[i+1]
        if not patch.visible:continue
        patches.append([patch,patch.position])
        var pt=picked[2][i]
        if src.flip_h:pt.x=child.texture.get_width()-pt.x
        if src.flip_v:pt.y=child.texture.get_height()-pt.y
        patch.position=src.transform*(child.offset+pt)

func swap(src,child,art,front):
    var patches=[]
    var ink=child.material
    saved.append([child,child.texture,child.offset,ink.get_shader_parameter("print_map"),ink.get_shader_parameter("front"),patches])
    var m=art[1]
    child.texture=art[0]
    child.offset=src.offset-Vector2(m[2] if src.flip_h else m[0],m[3] if src.flip_v else m[1])
    ink.set_shader_parameter("print_map",pages[art[0].atlas])
    ink.set_shader_parameter("front",front)
    changed+=1
    return patches
