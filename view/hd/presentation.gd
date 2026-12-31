extends RefCounted
# Paint over the original render tree. Never advance motion, interpolate an
# entity, or ask the simulation what to draw. Replay also uses the chosen cel.
var game:Node
var base:String
var active=false
var modern=true
var kit:Shader
var native:Shader
var ice:Texture2D
var rubber:ShaderMaterial
var old_puck:Material
var official=Sprite2D.new()
var atlas:Texture2D
var sprites={}
var discs={}
var pools=[]
var shade:Texture2D
var last_ref:Texture2D
var last_puck:Texture2D
var knit:Texture2D
var nets=[]
var crowd
var native_nets=[]

func art(file:String):
    var img=HdAssets.image(base+"/art/"+file+".png")
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func _init(path:String,host:Node,local:String):
    base=path
    game=host
    native=game.badges[0].ink.shader
    kit=preload("res://view/hd/jersey.gdshader")
    ice=game.hd.arena
    knit=art("knit")
    var goal=preload("res://view/hd/goal.gdshader")
    var atlas_net=art("goals")
    for j in 2:
        var mat=ShaderMaterial.new()
        mat.shader=goal
        mat.set_shader_parameter("goals",atlas_net)
        mat.set_shader_parameter("near_end",j==1)
        nets.append(mat)
        native_nets.append(game.sprites[12+j].material)
    rubber=ShaderMaterial.new()
    rubber.shader=preload("res://view/hd/puck.gdshader")
    old_puck=game.sprites[14].material
    # Resource identity handles replays, in which the current live frame may
    # have nothing to do with the displayed one.
    var bank=game.hd.banks[2]
    var cells=JSON.parse_string(FileAccess.get_file_as_string(local+"/official.json"))
    atlas=ImageTexture.create_from_image(HdAssets.image(local+"/official.png"))
    for k in cells:
        if bank.has(int(k)):
            var b=cells[k]
            # Restore the former 256-square centred pivot using the trim.
            var rect=Rect2(b[0],b[1],b[2],b[3])
            sprites[bank[int(k)][0]]=[rect, Vector2(b[4],b[5])+rect.size*.5-Vector2(128,192)]
    var boxes=[Vector4(0,25,30,40),Vector4(0,15,25,40),Vector4(10,10,20,40),Vector4(10,15,35,40),
        Vector4(0,25,30,40),Vector4(5,15,30,40),Vector4(10,15,35,40),Vector4(5,30,35,40),
        Vector4(5,15,35,40),Vector4(5,15,35,40)]
    for j in boxes.size():discs[bank[394+j][0]]=boxes[j]
    official.name="StripedOfficial"
    official.texture=atlas
    official.region_enabled=true
    official.region_filter_clip_enabled=true
    official.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
    official.offset=Vector2(0,-64)
    # The original official is 4% shorter than the skaters. The HD skaters are
    # drawn a little small, so he is too.
    official.scale=Vector2.ONE*.93
    var blend=CanvasItemMaterial.new()
    blend.blend_mode=CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
    official.material=blend
    official.visible=false
    game.sprites[16].add_child(official)
    var image=Image.create_empty(128,64,false,Image.FORMAT_RGBA8)
    for y in 64:
        for x in 128:
            var d=Vector2((x-63.5)/64.,(y-31.5)/32.).length_squared()
            var alpha=pow(maxf(0.,1.-d),2.8)
            image.set_pixel(x,y,Color(1.,1.,1.,alpha))
    shade=ImageTexture.create_from_image(image)
    for j in 13:
        var shadows=[]
        for k in 5:
            var patch=Sprite2D.new()
            patch.texture=shade
            patch.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
            patch.z_index=-404
            patch.visible=false
            patch.self_modulate=Color(.08,.20,.37,.19 if k==0 else .30)
            game.world.add_child(patch)
            shadows.append(patch)
        pools.append(shadows)
    crowd=preload("res://view/hd/crowd.gd").new(game.hd.bowl,base,preload("res://view/hd/seats.gdshader"))
    switch(true)

func switch(enabled:bool):
    active=enabled
    crowd.switch(enabled)
    if enabled:game.rink.texture=ice
    elif game.rink.texture==ice:game.rink.texture=game.hd.arena
    for j in 2:
        game.sprites[12+j].material=nets[j] if enabled else native_nets[j]
    for badge in game.badges:
        badge.ink.shader=kit if enabled else native
        if enabled:badge.ink.set_shader_parameter("knit",knit)
        # Both shaders share Main's original uniform contract. Rebind the
        # displayed frame immediately, even when toggling in a paused match.
        if not badge.last_patch.is_empty():
            var saved=badge.last_patch
            badge.last_patch=[]
            badge.apply(saved,badge.last_crest,badge.last_dark,badge.last_value,badge.get_parent())
    if not active:
        official.visible=false
        game.sprites[16].self_modulate.a=1.
        game.sprites[14].material=old_puck
        for pool in pools:
            for patch in pool:patch.visible=false
        last_ref=null
        last_puck=null

func pool_at(s:Sprite2D,pos:Vector2,radius:Vector2):
    s.position=pos
    s.scale=radius/Vector2(64,32)
    s.visible=true

func grounding():
    for j in 12:
        var src=game.sprites[j]
        var b=game.badges[j]
        var pp=pools[j]
        var n=0
        if src.visible and b.visible and src.material==b.ink:
            var sum=Vector2.ZERO
            for point in b.contacts:
                if n==4:break
                var where=src.transform*(b.transform*Vector2(point[0],point[1]))
                n+=1
                sum+=where
                pool_at(pp[n],where,Vector2(clampf(point[2]*.16,2.4,5.1),1.25))
            var mid=sum/n if n else src.transform*b.position
            pool_at(pp[0],mid+Vector2(.6,.12),Vector2(14.2,5.5))
        else:
            pp[0].visible=false
        for k in range(n+1,5):pp[k].visible=false

func sync():
    var use_hd=modern and game.hd_enabled and (game.rink.texture==game.hd.arena or game.rink.texture==ice)
    if use_hd!=active:switch(use_hd)
    if not active:return
    if game.rink.texture!=ice:game.rink.texture=ice
    var ref=game.sprites[16]
    if ref.texture!=last_ref:
        last_ref=ref.texture
        official.visible=sprites.has(last_ref)
        ref.self_modulate.a=0. if official.visible else 1.
        if official.visible:
            official.region_rect=sprites[last_ref][0]
            official.offset=sprites[last_ref][1]
    var pp=pools[12]
    if official.visible and ref.visible:
        pool_at(pp[0],ref.position+Vector2(.3,1.),Vector2(13.,6.))
        pool_at(pp[1],ref.position+Vector2(0,1.3),Vector2(6.7,3.8))
    else:
        pp[0].visible=false
        pp[1].visible=false
    var puck=game.sprites[14]
    if puck.texture!=last_puck:
        last_puck=puck.texture
        if discs.has(last_puck):
            var b=discs[last_puck]
            var r=.5*Vector2(b.z-b.x,b.w-b.y)
            var p=puck.get_rect().position+Vector2(b.x,b.y)+r
            rubber.set_shader_parameter("bounds",Vector4(p.x,p.y,r.x,r.y))
            puck.material=rubber
        else:puck.material=old_puck
    grounding()
