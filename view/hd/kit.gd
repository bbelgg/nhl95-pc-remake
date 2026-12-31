extends RefCounted

static var styles
static var recipes
static var crests
static var fabric:Texture2D
static var twill:Texture2D

static func prepare(base):
    if fabric:return
    styles=preload("res://view/hd/styles.gd")
    recipes=preload("res://view/hd/recipes.gd")
    crests=preload("res://view/hd/crests.gd")
    var img=HdAssets.image(base+"/materials/hockey.png")
    var half_size=img.get_width()/2
    twill=ImageTexture.create_from_image(img.get_region(Rect2i(half_size,0,half_size,half_size)))
    img.convert(Image.FORMAT_L8)
    img.generate_mipmaps()
    fabric=ImageTexture.create_from_image(img)

static func logo(file,name,on_dark,source):
    return crests.make(file,name,on_dark,source,twill)

static func board(file,name,source):
    return crests.board(file,name,source,twill)

# A dark sweater needs the logo that is made for a dark background.
static func is_dark(name,away)->bool:
    var row=recipes.find(name,away)
    if row.is_empty() and not styles.KITS.has(name):return false
    return Color(styles.KITS[name][int(away)][0] if row.is_empty() else row[3][0]).get_luminance()<.35

static func bind(game, j: int, child: Sprite2D, src: Sprite2D, fallback := false) -> void:
    var side := 0 if j < 6 else 1
    var ink := child.material as ShaderMaterial
    var palette = game.palette
    var crest = game.hd.worn[side]
    ink.set_shader_parameter("shirt_number", game.picture.entities[j].number)
    ink.set_shader_parameter("mirrored", src.flip_h)
    ink.set_shader_parameter("detail", not fallback)
    colors(ink,palette,side,crest,game.hd.identities[side],game.hd.jerseys[side]==1)

static func colors(ink:ShaderMaterial,palette,side:int,crest,name,away) -> void:
    crest=crests.chest(name,away,crest)
    if ink.has_meta(&"palette") and ink.get_meta(&"palette") == palette and ink.get_meta(&"side", -1) == side \
            and ink.get_meta("away",null)==away and ink.get_shader_parameter("crest") == crest:
        return
    var remap: PackedByteArray = palette.table(side, false)
    var body: Color = palette.colors[remap[0xa5]]
    var sleeve: Color = palette.colors[remap[0x9c]]
    var trim: Color = palette.colors[remap[0xa8]]
    if trim.is_equal_approx(body):
        trim = palette.colors[remap[0xab]]
    ink.set_meta(&"palette", palette)
    ink.set_meta(&"side", side)
    ink.set_shader_parameter("body_color", body)
    ink.set_shader_parameter("sleeve_color", sleeve)
    ink.set_shader_parameter("arm_color", palette.colors[remap[0x92]])
    ink.set_shader_parameter("sock_color", palette.colors[remap[0xb5]])
    ink.set_shader_parameter("trim_color", trim)
    ink.set_shader_parameter("crest", crest)
    ink.set_shader_parameter("has_crest", crest != null)

    ink.set_meta("away",away)
    ink.set_shader_parameter("swatches",fabric)
    ink.set_shader_parameter("secondary_color",sleeve)
    ink.set_shader_parameter("helmet_color",body)
    ink.set_shader_parameter("pants_color",Color("23252c"))
    ink.set_shader_parameter("glove_color",Color("23252c"))
    ink.set_shader_parameter("yoke_end",.875)
    ink.set_shader_parameter("pad_color",Color("ede7dc"))
    ink.set_shader_parameter("road_jersey",away)
    ink.set_shader_parameter("stripe_style",0)
    ink.set_shader_parameter("pad_style",0)
    if not recipes.apply(ink,name,away):styles.apply(ink,name,away)
