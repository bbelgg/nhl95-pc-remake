extends RefCounted
# Install a presentation adapter after Main has loaded the actual matchup.
# The two stock HD banks are light/dark geometry templates, never team IDs.
var game
var base
var pack
var baseline
var official
var hidden=Shader.new()
var binder
var active=false
var modern=true
var painted=[]
var last_number=[]
var last_page=[]
var bank={}
var keeper_cells={}
var bench_mirrors={}
var maps={}
var atlas
var margins={}
var variants={}
var approaches={}
var carrier=-1
var puck_centre := Vector2.ZERO   # painted centre in rink coordinates, also used by the blade
var mask=ShaderMaterial.new()
var star_mask=ShaderMaterial.new()      # the same for the star of the puck carrier, as an outline
var gloss=ShaderMaterial.new()          # whiter, shinier ice
var keys={}
var edges={}
var palette
var identities=[]
var logos=["",""]
var fallback_count=0
var ink_count=0
var ready=false

var hook
const Illustrated=preload("res://view/hd/illustrated.gd")
const KIT=Illustrated.SHADER
var illustrated     # the poses and the officials
var ice             # spray, skate marks, reflections and nets that give
var goal            # light, crowd, camera and card of a goal

# Resolve the current view before changing any live sprites. The same match
# can display another pair of teams during intermission. `kits` holds a name,
# a jersey and a logo for each side, from wardrobe.gd.
static func select(host, stage, kits:Array, wanted:bool):
    if wanted and stage==null and HdAssets.available():
        var candidate=new()
        if candidate.prepare(host):
            stage=candidate
        else:
            push_warning("HD artwork incomplete. Using classic graphics.")
    if stage==null or not wanted:
        if stage and host.hd!=null:
            stage.baseline.switch(false)
            stage.pack.bowl.layer.visible=false
        host.hd=null
        host.apply_art()
        if stage:
            host.take_picture()
            stage.sync()
        return stage
    stage.identities=[kits[0][0],kits[1][0]]
    stage.logos=[kits[0][2],kits[1][2]]
    stage.pack.identities=stage.identities
    stage.pack.jerseys=[kits[0][1],kits[1][1]]
    stage.pack.dark.assign([kits[0][1]==1,kits[1][1]==1])
    stage.install()
    if not stage.ready:stage.attach()
    return stage

func prepare(host)->bool:
    game=host
    base=HdAssets.root
    var look=Illustrated.open()
    if look==null:return false
    pack=preload("res://view/hd/geometry.gd").open()
    if pack==null:return false
    binder=preload("res://view/hd/kit.gd")
    binder.prepare(base)
    preload("res://view/hd/official.gd").route(pack,base)
    for side in 2:
        for record in pack.banks[side].values(): register(record[0])
        for frame in [264,265]:
            var texture=pack.banks[side][frame][0]
            edges[texture]=[Vector2(11,104),Vector2(98,114)] if frame==264 else [Vector2(10,101),Vector2(84,114)]
    for phases in pack.motion.samples.values():
        for pair in phases.values():
            for record in pair:register(record[0])
    atlas=preload("res://view/hd/atlas.gd").new()
    if not atlas.restore(self,look.kept):return false
    if not apply_saves():return false
    preload("res://view/hd/official.gd").bench(self)
    if keeper_cells.size()!=16 or bank.size()!=8158:return false
    # The base for 1071 faces the camera mid-dive. Use the existing
    # last registered motion sample for both lead-in cels, retaining
    # the native pivot and converting the phase border to base margins.
    for side in 2:
        for frame in [1070,1071]:
            var record=pack.motion.samples[frame][4][side]
            var cell=bank[record[0]]
            var alternate=cell.duplicate()
            margins[alternate]=margins[cell]+record[2]
            keeper_cells[pack.banks[side][frame][0]]=alternate
    keys.clear()
    illustrated=look
    return true

# The corrected sticks use the same timeline and native anchor as the
# original keys. Only the rendered margins and print coordinates differ.
func apply_saves()->bool:
    var folder=base+"/shortstick/"
    var book=JSON.parse_string(FileAccess.get_file_as_string(folder+"book.json"))
    var pads=JSON.parse_string(FileAccess.get_file_as_string(folder+"margins.json"))
    if not book is Dictionary or book.size()!=84 or not pads is Dictionary:return false
    var pages=[]
    for i in 2:
        var color=HdAssets.texture(folder+"color%d.png"%i) if not HdAssets.slim else atlas.blank
        var uv=HdAssets.texture(folder+"uv%d.png"%i) if not HdAssets.slim else maps[atlas.blank]
        if not color or not uv or color.get_size()!=uv.get_size():return false
        pages.append(color)
        maps[color]=uv
    for name in book:
        var parts=name.split("@",true,1)
        if not keys.has(parts[0]) or not pads.has(name):return false
        var rect=book[name]
        var pad=pads[name]
        var cell=AtlasTexture.new()
        cell.atlas=pages[int(rect[0])]
        cell.region=Rect2(rect[1],rect[2],rect[3],rect[4])
        cell.filter_clip=true
        margins[cell]=Vector4(pad[0],pad[1],pad[2],pad[3])
        var expected=cell.region.size-Vector2(pad[0]+pad[2],pad[1]+pad[3])
        var target=keeper_cells if parts.size()>1 else bank
        var applied=false
        for tex in keys[parts[0]]:
            if tex.region.size!=expected:continue
            if not target.has(tex):return false
            target[tex]=cell
            applied=true
        if not applied:return false
    return true

func attach():
    hidden.code="shader_type canvas_item; void vertex(){VERTEX=vec2(0.0);}"
    baseline=preload("res://view/hd/presentation.gd").new(base,game,base)
    official=baseline.official
    baseline.crowd=preload("res://view/hd/stands.gd").new(baseline.crowd)
    bench_colors()
    hook=preload("res://view/hd/late_sync.gd").install(game,sync)
    # The first draw of each stoppage clip would otherwise decode a whole
    # bank on the main thread. Use the host cache without advancing the panel.
    if DisplayServer.get_name()!="headless" and game.panel_view!=null:
        for i in Tables.announcer_ppv_names.size():game.panel_view._frames(i)
    warm_pages()
    for j in 12:
        var child=Sprite2D.new()
        child.name="IntegratedPlayer"
        child.visible=false
        child.centered=false
        child.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
        child.material=ShaderMaterial.new()
        game.sprites[j].add_child(child)
        painted.append(child)
        last_number.append(-1)
        last_page.append(null)
    if illustrated.live!=null:
        illustrated.live.attach(game,self)
        box=preload("res://view/hd/box.gd").new(game,self,illustrated.live)
        presenter=preload("res://view/hd/presenter.gd").new(game,self,illustrated.live)
        benches=preload("res://view/hd/bench.gd").new(game,self,illustrated.live)
        baseline.crowd.seat(benches)
    ice=preload("res://view/hd/ice.gd").new(game,self)
    goal=preload("res://view/hd/goal.gd").new(game,self)
    ready=true
    mask.shader = Shader.new()
    mask.shader.code = """
shader_type canvas_item;
render_mode unshaded;
uniform vec2 viewport;
uniform vec2 puck;
uniform vec2 radius;
uniform vec2 shadow;
uniform float camera_scale;
uniform bool hollow=false;
void fragment() {
    if(hollow){
        // Only its rim is solid, so that the ice, the skates and the puck show.
        float in_side=1.;
        for(int i=0;i<8;i++){
            float a=float(i)*.7853982;
            in_side=min(in_side,texture(TEXTURE,UV+vec2(cos(a)*3.6,sin(a)*2.6)*TEXTURE_PIXEL_SIZE).a);
        }
        COLOR.a*=mix(1.,.16,smoothstep(.2,.8,in_side));
    }
    vec2 at = SCREEN_UV * viewport;
    float p = length((at - puck) / radius);
    float s = length((at - shadow) / (camera_scale * vec2(4.0, 2.0)));
    COLOR.a *= smoothstep(0.95, 1.2, min(p, s));
}
"""
    star_mask.shader=mask.shader
    star_mask.set_shader_parameter("hollow",true)
    gloss.shader=preload("res://view/hd/rink.gdshader")


func register(tex):
    var pos=tex.region.position
    var key=tex.atlas.resource_path.get_file()+":%d,%d"%[pos.x,pos.y]
    if not keys.has(key):keys[key]=[]
    keys[key].append(tex)

# The bench wears what the painter puts on the skaters.
const BENCH=["body_color","sleeve_color","trim_color","secondary_color","helmet_color","pants_color","glove_color","arm_color","sock_color"]

func bench_colors():
    var kits=PackedColorArray()
    var ends=PackedFloat32Array()
    var styles=PackedInt32Array()
    var road=[]
    for side in 2:
        var ink=ShaderMaterial.new()
        ink.shader=KIT
        binder.colors(ink,palette,side,pack.worn[side],identities[side],pack.jerseys[side]==1)
        for name in BENCH:kits.append(ink.get_shader_parameter(name))
        ends.append(ink.get_shader_parameter("yoke_end"))
        styles.append(int(ink.get_shader_parameter("stripe_style")) if ink.get_shader_parameter("stripe_style")!=null else 0)
        road.append(pack.jerseys[side]==1)
    var material=baseline.crowd.mask
    material.set_shader_parameter("kits",kits)
    material.set_shader_parameter("yoke_end",ends)
    material.set_shader_parameter("stripe_style",styles)
    material.set_shader_parameter("road_jersey",road)
    # Half way between the last visitor and the first home player.
    var seats=[INF,-INF]
    for row in pack.bowl._rows[1]:seats[0]=minf(seats[0],row[1][0][0].position.y)
    for row in pack.bowl._rows[2]:seats[1]=maxf(seats[1],row[1][0][0].end.y)
    material.set_shader_parameter("aisle",(seats[0]+seats[1])*.5)

func install():
    if game.hd!=null and game.hd!=pack and game.hd.bowl!=null:game.hd.bowl.detach()
    game.hd=pack
    last_number.fill(-1)
    last_page.fill(null)
    palette=game.palette
    for side in 2:
        var source=game.hud.crests[side]
        if not source:source=ImageTexture.create_from_image(Image.create_empty(4,4,false,Image.FORMAT_RGBA8))
        var name=identities[side]
        pack.crests[side]=binder.board(logos[side],name,source)
        pack.codes[side]=game.sim.teams[side].info.abbrev if pack.crests[side]==source and not game.hud.crests[side] and game.sim.teams[side].info else ""
        pack.worn[side]=binder.logo(logos[side],name,binder.is_dark(name,pack.jerseys[side]==1),source)
        if side==0:pack.ice=binder.logo(logos[side],name,false,source)
    if baseline:bench_colors()
    game.apply_art()
    if DisplayServer.get_name()!="headless" and not game.overlay.draw.is_connected(warm_labels):
        game.overlay.draw.connect(warm_labels,CONNECT_ONE_SHOT)

# First use of a surname can rasterize several outlined glyphs in the
# middle of a pass. Prime the same font on the same canvas at match load.
func warm_labels():
    var canvas=game.overlay
    var font=ThemeDB.fallback_font
    var names={}
    for team in game.sim.teams:
        for name in team.last_names:
            if not str(name).is_empty():names[str(name)]=true
    canvas.draw_set_transform(Vector2(-4096,-4096),0,HdPack.UNIT)
    for size in [25,32]:
        var labels=names.keys() if size==32 else []
        labels.append("0123456789 GDLCRX")
        for label in labels:
            var pos=Vector2(-200,size)
            canvas.draw_string_outline(font,pos,label,HORIZONTAL_ALIGNMENT_CENTER,400,size,6)
            canvas.draw_string(font,pos,label,HORIZONTAL_ALIGNMENT_CENTER,400,size)
    canvas.draw_set_transform(Vector2.ZERO)

func bind_cell(parts,expected,cell):
    for tex in keys[parts[0]]:
        if expected != tex.region.size: continue
        if parts.size()==1:
            bank[tex] = cell
        elif parts[1]=="keeper":
            keeper_cells[tex]=cell
        else:
            var table = approaches if parts[1].begins_with("?") else variants
            var xy = parts[1].trim_prefix("?").split(",")
            if not table.has(tex): table[tex] = {}
            table[tex][Vector2i(int(xy[0]),int(xy[1]))] = cell

func cell_for(j:int):
    var src = game.sprites[j]
    var tex = src.texture
    var fallback = bank.get(tex,tex)
    if not active or not modern: return tex
    if keeper_cells.has(tex) and game.picture.entities[j].line_slot==0:
        return keeper_cells[tex]
    var reach = modern and carrier<0 and approaches.has(tex) and game.sprites[14].visible and not game.sim.faceoff_pending
    if not reach and (j!=carrier or not variants.has(tex)): return fallback
    var camera = game.world.transform
    var delta = (camera*game.sprites[14].position*5.).round() - (camera*src.position*5.).round()
    return choose(tex,delta,src.flip_h,src.flip_v,reach)

func choose(tex,delta,flip_x,flip_y,reach=false):
    var fallback=bank.get(tex,tex)
    if flip_x: delta.x = -delta.x
    if flip_y: delta.y = -delta.y
    var target=Vector2i(delta)
    var options=approaches[tex] if reach else variants[tex]
    if options.has(target): return options[target]
    # Other live plays can land between the sampled offsets.
    var distance=18*18
    for point in options:
        var d=point.distance_squared_to(target)
        if d<distance:
            distance=d
            fallback=options[point]
    return fallback

func sync():
    if not ready:return
    game.settle_view()     # (Main has done it, except where a tool drives the match by hand)
    if illustrated!=null:illustrated.restore()
    if game.hd==pack:
        baseline.sync()
        baseline.crowd.refresh()
    active=game.hd==pack and baseline.active
    game.overlay.position.y=11.0 if active else 0.0
    var scene=game.picture
    carrier=scene.carrier
    fallback_count=0
    ink_count=0
    for j in 12:
        var src=game.sprites[j]
        var badge=game.badges[j]
        var child=painted[j]
        if not (active and src.visible and src.material==badge.ink and not badge.last_patch.is_empty() and src.texture is AtlasTexture):
            if child.visible:
                child.visible=false
                src.self_modulate.a=1.
                badge.ink.shader=baseline.kit if baseline.active else baseline.native
                if src.material==badge.ink and not badge.last_patch.is_empty():
                    var saved=badge.last_patch
                    badge.last_patch=[]
                    badge.apply(saved,badge.last_crest,badge.last_dark,badge.last_value,src)
            continue
        var side=int(j>=6)
        var cell=cell_for(j)
        var fallback=cell==src.texture
        if fallback:fallback_count+=1
        else:ink_count+=1
        var patch=badge.last_patch
        var mat=child.material
        var frame=scene.entities[j].frame
        var goalie=(frame>=406 and frame<=553) or (frame>=978 and frame<=1071) or (
            ((frame>=372 and frame<=375) or (frame>=974 and frame<=977)) and scene.entities[j].line_slot==0)
        var flip_h=src.flip_h!=bench_mirrors.has(src.texture)
        var rebound=mat.shader!=KIT or last_number[j]!=badge.last_value or child.flip_h!=flip_h or not child.visible
        if badge.ink.shader!=hidden:badge.ink.shader=hidden
        if not child.visible:
            src.self_modulate.a=0.
            child.visible=true
        var m=margins.get(cell,Vector4.ZERO)
        var offset=src.offset-Vector2(m.z if src.flip_h else m.x,m.w if src.flip_v else m.y)
        if child.offset!=offset:child.offset=offset
        # A held cel can move every tick without changing its printed jersey.
        if rebound or child.texture!=cell or child.flip_v!=src.flip_v:
            child.flip_h=flip_h
            child.flip_v=src.flip_v
            child.texture=cell
            if mat.shader!=KIT:
                mat.shader=KIT
                if mat.has_meta(&"palette"):mat.remove_meta(&"palette")
                mat.set_shader_parameter("knit",baseline.knit)
            var page=patch[1] if fallback else maps[cell.atlas]
            if rebound or last_page[j]!=page:
                mat.set_shader_parameter("print_map",page)
                mat.set_shader_parameter("detail",not fallback)
                last_page[j]=page
            # All replacement cels show the back of the sweater, including
            # the door poses whose original badge metadata faces forward.
            mat.set_shader_parameter("front",patch[0]==1 and not (goalie and keeper_cells.has(src.texture)))
            mat.set_shader_parameter("goalie",goalie)
            if rebound:
                last_number[j]=badge.last_value
                mat.set_shader_parameter("digits",patch[2])
                binder.bind(game,j,child,child,fallback)
        if modern and edges.has(src.texture):
            for foot in 2:
                var point=edges[src.texture][foot]
                if src.flip_h:point.x=src.texture.get_width()-point.x
                if src.flip_v:point.y=src.texture.get_height()-point.y
                baseline.pool_at(baseline.pools[j][foot+1],src.transform*(src.offset+point),Vector2(3.9,1.58))
    if active:
        sync_boxes()
        # The third marker is the carrier star. Keep the two control
        # rings and their off-screen arrows at the host's original size.
        var star=game.markers[2]
        if star.visible:star.scale=HdPack.UNIT*0.9
        clearance(scene.entities)
        game.rink.material=gloss
    else:
        for b in game.box_sprites:
            if b.material!=null and b.material in box_inks:b.material=null
        if game.overlay.material==mask:game.overlay.material=game.hd_name_ink if baseline.active else null
        for marker in game.markers:
            if marker.material==mask or marker.material==star_mask:marker.material=null
        if game.rink.material==gloss:game.rink.material=null
    if illustrated!=null:
        if active:illustrated.apply(game,self)
        else:illustrated.forget()
    if box!=null:
        if active:box.sync()
        else:box.off()
    if presenter!=null:
        if active and illustrated!=null:presenter.sync(illustrated.live.moment)
        else:presenter.off()
    if benches!=null and illustrated!=null and active and benches.sync(illustrated.live.moment,baseline.crowd):baseline.crowd.bowl.layer.queue_redraw()
    if ice!=null:ice.sync()
    if goal!=null:
        if active:goal.sync(ice.shown)
        else:goal.off()

# Main places the world: the goal camera may come closer.
func look(eye:Vector2)->Vector2:
    return goal.look(eye) if goal!=null else eye

# How far a player is drawn from his sprite.
func lead(slot:int)->Vector2:
    return illustrated.arrival.lead.get(slot,Vector2.ZERO) if illustrated!=null else Vector2.ZERO

# Main owns three fixed seats per side. All three use the same front
# view and have no roster number in the scene, so share one material.
var box_inks=[null,null]
var box                  # the live men who sit there instead (box.gd)
var benches              # the live men on both benches (bench.gd)
var presenter            # who brings the Stanley Cup (presenter.gd)

func sync_boxes():
    for index in game.box_sprites.size():
        var b=game.box_sprites[index]
        if not b.visible or not bank.has(b.texture):continue
        b.texture=bank[b.texture]
        var trim=margins[b.texture]
        b.offset-=Vector2(trim.x,trim.y)
        var side=int(index>=3)
        var ink=box_inks[side]
        if ink==null:
            ink=ShaderMaterial.new()
            box_inks[side]=ink
            ink.shader=KIT
            ink.set_shader_parameter("knit",baseline.knit)
            ink.set_shader_parameter("front",true)
            ink.set_shader_parameter("detail",true)
            ink.set_shader_parameter("yoke_line",-.24)
        ink.set_shader_parameter("print_map",maps[b.texture.atlas])
        binder.colors(ink,palette,side,pack.worn[side],identities[side],pack.jerseys[side]==1)
        b.material=ink

func clearance(entities):
    # Keep the host's label and shadow clearance, extending it to the stars.
    # The disc's painted centre can differ from its pivot as the puck tumbles.
    var puck = game.sprites[14]
    var camera = game.world.transform
    var scale = camera.get_scale()
    var outside = Vector2(-100,-100)
    var centre = outside
    var radius = Vector2(3.65,3.2)*scale
    if puck.visible:
        puck_centre = puck.position
        if puck.material==baseline.rubber:
            var b = baseline.rubber.get_shader_parameter("bounds")
            puck_centre = puck.transform*Vector2(b.x,b.y)
            radius = radius.max((Vector2(b.z,b.w)*puck.scale+Vector2.ONE)*scale)
        centre = camera*puck_centre
    var shadow = game.sprites[15]
    var show_shadow = shadow.visible and entities[15].frame==393
    for ink in [mask,star_mask]:
        ink.set_shader_parameter("viewport",game.get_viewport_rect().size)
        ink.set_shader_parameter("camera_scale",scale.x)
        ink.set_shader_parameter("puck",centre)
        ink.set_shader_parameter("radius",radius)
        ink.set_shader_parameter("shadow",camera*shadow.position-scale*.5 if show_shadow else outside)
    gloss.set_shader_parameter("eye",camera.affine_inverse()*(game.get_viewport_rect().size*.5)/Vector2(384,592))
    game.overlay.material = mask
    for marker in game.markers: marker.material = mask
    game.markers[2].material = star_mask

# Touch every colour and print page once before the match starts. No I/O,
# delayed position sampling or simulation steps on the pre-draw path.
func warm_pages():
    if DisplayServer.get_name()=="headless":return
    var surface=SubViewport.new()
    surface.size=Vector2i(128,128)
    surface.disable_3d=true
    surface.render_target_update_mode=SubViewport.UPDATE_ONCE
    game.add_child(surface)
    var shader=Shader.new()
    shader.code="""
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D ink;
void fragment(){
    COLOR=vec4((texture(TEXTURE,UV).rgb+texture(ink,UV).rgb)*0.5,1.0);
}
"""
    var n=0
    for page in maps:
        var tile=Sprite2D.new()
        tile.centered=false
        tile.position=Vector2(n%32,n/32)*4
        tile.texture=page
        tile.scale=Vector2(3,3)/page.get_size()
        tile.material=ShaderMaterial.new()
        tile.material.shader=shader
        tile.material.set_shader_parameter("ink",maps[page])
        surface.add_child(tile)
        n+=1
    RenderingServer.frame_post_draw.connect(surface.queue_free,CONNECT_ONE_SHOT)

func release():
    if goal!=null:goal.release()
    goal=null
    if ice!=null:ice.release()
    ice=null
    if presenter!=null:presenter.release()
    presenter=null
    if box!=null:box.release()
    box=null
    if benches!=null:benches.release()
    benches=null
    ready=false
    if illustrated!=null:illustrated.restore()
    illustrated=null
    if is_instance_valid(hook):hook.sync=Callable()
    if baseline and is_instance_valid(pack.bowl.layer):
        baseline.crowd.switch(false)
