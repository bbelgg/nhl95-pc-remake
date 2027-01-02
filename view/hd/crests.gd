extends RefCounted
# Build once during match preparation. A team's own file in its roster pack comes first: SM27-TAP.svg or .png, with SM27-TAP-dark for dark backgrounds and
# SM27-TAP-light for the others if it needs them. The 1994-95
# teams have files too (NHL95-BOS), and without them CTLOGO's full-size frontend marks, which use CTBKGD's palette and
# drawshape_remap transparency, including opaque black.
static var _logos: Shpi
static var _palette: PackedColorArray
static var _cache := {}
static var _cloth: Image
static var _cloth_id := -1
const SIZE := Vector2i(256,192)
const ORIGINAL := "NHL95-"   # the files of the 1994-95 clubs
const EDGED := ["WSH"]   # game logos too dark for the scoreboard

# `file` is a set and team code like SM27-TAP, and `name` the tag of a 1994-95 team.
static func make(file:String, name:String, on_dark:bool, source:Texture2D, fabric:Texture2D) -> Texture2D:
    var cloth_id := fabric.get_instance_id() if fabric else 0
    if cloth_id != _cloth_id:
        _cache.clear()
        _cloth_id = cloth_id
        _cloth = fabric.get_image() if fabric else null
        if _cloth:
            if _cloth.is_compressed():
                _cloth.decompress()
            _cloth.clear_mipmaps()
            _cloth.resize(SIZE.x,SIZE.y,Image.INTERPOLATE_LANCZOS)
    var path := own(file,name,on_dark)
    name = _original(name)
    var id := path if path != "" else name
    if not _cache.has(id):
        var mark := _read(path) if path != "" else null
        if not mark:
            mark = _mark(name)
        _cache[id] = _finish(mark) if mark else null
    return _cache[id] if _cache[id] else source

# The logo on the dark scoreboard.
static func board(file:String, name:String, source:Texture2D, fabric:Texture2D) -> Texture2D:
    var plain := make(file,name,true,source,fabric)
    name = _original(name)
    if name not in EDGED or own(file,name,true) != "" or plain == source:
        return plain
    var id := name+"-edged"
    if not _cache.has(id):
        _cache[id] = _finish(_edged(_mark(name)))
    return _cache[id]

# What a team wears on its chest in place of its logo, from a file like NYR-chest-light.png (-dark on
# a dark jersey) that keeps its margins: the picture is as wide and high as SIZE. Else the logo.
static func chest(name:String, on_dark:bool, logo:Texture2D) -> Texture2D:
    if name == "":
        return logo
    var id := "%s-chest-%d" % [name,int(on_dark)]
    if not _cache.has(id):
        var path := find(name.replace(":","-")+"-chest",on_dark)
        # A club with a logo of its own has changed since 1994-95, and its chest too.
        if path == "" and (":" not in name or find(name.replace(":","-"),on_dark) == ""):
            path = find(_original(name).replace(":","-")+"-chest",on_dark)
        var mark := _open(path) if path != "" else null
        if mark:
            mark.fix_alpha_edges()
            mark.generate_mipmaps()
        _cache[id] = ImageTexture.create_from_image(mark) if mark else null
    return _cache[id] if _cache[id] else logo

# The mark with a thin white edge.
static func _edged(mark:Image) -> Image:
    var area := Rect2i(Vector2i.ZERO,mark.get_size())
    var white := mark.duplicate() as Image
    for y in area.size.y:
        for x in area.size.x:
            var c := mark.get_pixel(x,y)
            # The small white print needs no edge.
            white.set_pixel(x,y,Color(1,1,1,0.0 if c.get_luminance() > .8 else c.a))
    var result := Image.create_empty(area.size.x+6,area.size.y+6,false,Image.FORMAT_RGBA8)
    for step in [[-3,0],[3,0],[0,-3],[0,3],[-2,-2],[2,-2],[-2,2],[2,2]]:
        result.blend_rect(white,area,Vector2i(3+step[0],3+step[1]))
    result.blend_rect(mark,area,Vector2i(3,3))
    return result

# New files came, or some went.
static func forget() -> void:
    _cache.clear()

# The file of a club, or that of the 1994-95 club it is (NHL95-BOS), else "". Without one the
# game's own small picture is enlarged.
static func own(file:String, name:String, on_dark:bool) -> String:
    var path := find(file,on_dark)
    return path if path != "" or name == "" else find(ORIGINAL+_original(name),on_dark)

# The best file for a team, or "". A pack can name another whose
# logo a club without one wears (logos_also).
static func find(file:String, on_dark:bool) -> String:
    for stem: String in places(file):
        for ending in ["-dark" if on_dark else "-light",""]:
            for kind in [".svg",".png",".webp"]:
                var path: String = stem+ending+kind
                if FileAccess.file_exists(path):
                    return path
    return ""

# Where the logo of a team may be, the best first, without the ending.
static func places(file:String) -> Array:
    if file == "":
        return []
    var out := _worn(file)
    out.append(HdAssets.logos.path_join(file))
    for pack: RosterPacks.Pack in RosterPacks.with_guests():
        if file.ends_with("-chest") or file.begins_with(pack.tag+"-"):
            out.append_array(_in(pack,file))
        if file.begins_with(pack.tag+"-"):
            HdDownload.shown(pack)
            var other := also(pack)
            if other:
                out.append_array(_in(other,other.tag+file.trim_prefix(pack.tag)))
    return out

# In the packs of only looks: BOS.png for NHL95-BOS and for the BOS of another pack, BOS-chest for what a club of 1994-95 has on its chest
static func _worn(file:String) -> Array:
    var out := []
    for one: RosterPacks.Pack in RosterPacks.looks:
        var of := RosterPacks.set_of_looks(one)
        var tag := ORIGINAL if of == RosterSets.ORIGINAL else RosterPacks.of(of).tag+"-" if of > 0 else ""
        if tag != "" and file.begins_with(tag):
            out.append((one.dir+"logos").path_join(file.trim_prefix(tag)))
        elif of == RosterSets.ORIGINAL and file.ends_with("-chest") and file.count("-") == 1:
            out.append((one.dir+"logos").path_join(file))
    return out

# In one pack. Those of the readable format need no tag before the team: TAP.png
static func _in(pack:RosterPacks.Pack, file:String) -> Array:
    var names := [file]
    if pack.format==RosterPacks.READABLE and file.begins_with(pack.tag+"-"):
        names.append(file.trim_prefix(pack.tag+"-"))
    var out := []
    for folder: String in HdAssets.pictures(pack,"logos"):
        out.append_array(names.map(func(n:String)->String:return folder.path_join(n)))
    return out

# The pack whose logos the clubs of this one may wear, null without one
static func also(pack:RosterPacks.Pack) -> RosterPacks.Pack:
    for other: RosterPacks.Pack in RosterPacks.all().values() if pack.logos_also != "" else []:
        if other.tag == pack.logos_also:
            return other
    return null

static func _read(path:String) -> Image:
    var img := _open(path)
    return img.get_region(img.get_used_rect()) if img else null

static func _open(path:String) -> Image:
    var data := FileAccess.get_file_as_bytes(path)
    var img := Image.new()
    var error := OK
    if path.ends_with(".svg"):
        error = img.load_svg_from_buffer(data)
        if error == OK and not img.is_empty():
            var size := img.get_size()
            error = img.load_svg_from_buffer(data,1024.0/maxi(size.x,size.y))
    elif path.ends_with(".webp"):
        error = img.load_webp_from_buffer(data)
    else:
        error = img.load_png_from_buffer(data)
    if error != OK or img.is_empty() or img.is_invisible():
        push_warning("Unusable logo: "+path)
        return null
    img.convert(Image.FORMAT_RGBA8)
    return img

# A team of a pack that is as in 1994-95 (NHL87:BOS) has the logo of the game's own team too.
static func _original(name:String) -> String:
    for pack: RosterPacks.Pack in RosterPacks.with_guests() if ":" in name else []:
        for team: Dictionary in pack.teams if name.begins_with(pack.tag+":") else []:
            if team.code == name.get_slice(":",1) and team.original >= 0:
                return preload("res://view/hd/styles.gd").KITS.keys()[team.original]
    return name

static func _mark(tag:String) -> Image:
    if not _logos:
        var files = Engine.get_main_loop().root.get_node_or_null("GameFiles")
        if not files:
            return null
        _logos = Shpi.parse(files.read_bank("ctlogo"))
        var background := Shpi.parse(files.read_bank("ctbkgd"))
        if background:
            _palette = background.palette()
    if not _logos or _palette.size() < 256:
        return null
    var shape := _logos.find(tag) if tag != "" and tag.length() <= 4 else null
    if not shape or not shape.is_image():
        return null
    var img := Shpi.indexed_to_image(shape.pixels,shape.width,shape.height,_palette,255)
    return _smooth_diagonals(img.get_region(img.get_used_rect()))

static func _finish(mark:Image) -> Texture2D:
    # Extend colors under transparency before sampling to avoid black fringes.
    mark.fix_alpha_edges()
    var scale := minf((SIZE.x-8.0)/mark.get_width(),(SIZE.y-8.0)/mark.get_height())
    mark.resize(roundi(mark.get_width()*scale),roundi(mark.get_height()*scale),Image.INTERPOLATE_CUBIC if scale>1 else Image.INTERPOLATE_LANCZOS)
    var offset := (SIZE-mark.get_size())/2
    var output := Image.create_empty(SIZE.x,SIZE.y,false,Image.FORMAT_RGBA8)
    for y in mark.get_height():
        var row := maxi(0,y-1)
        for x in mark.get_width():
            var c := mark.get_pixel(x,y)
            var alpha := c.a
            if c.a < 0.06:
                continue
            var p := offset + Vector2i(x,y)
            var light := 0.0
            if _cloth:
                # Local difference keeps the weave without tinting the club colors.
                light = (_cloth.get_pixelv(p).r-_cloth.get_pixelv(p-Vector2i.ONE).r)*0.22
            var edge := c.a-mark.get_pixel(maxi(0,x-1),row).a
            var tint := clampf(light+edge*0.095,-0.1,0.12)
            c = c.lerp(Color.WHITE if tint>0 else Color.BLACK,absf(tint))
            c.a = smoothstep(0.06,0.94,alpha)
            output.set_pixelv(p,c)
    output.fix_alpha_edges()
    output.generate_mipmaps()
    var texture := ImageTexture.create_from_image(output)
    return texture

# Scale2x joins matching diagonal neighbors before the final filtered resize.
# Opposing matches are left untouched to protect narrow strokes and dots.
static func _smooth_diagonals(img:Image) -> Image:
    var w := img.get_width()
    var h := img.get_height()
    var result := Image.create_empty(w*2,h*2,false,Image.FORMAT_RGBA8)
    for y in h:
        for x in w:
            var c := img.get_pixel(x,y)
            var n := img.get_pixel(x,maxi(0,y-1))
            var s := img.get_pixel(x,mini(h-1,y+1))
            var e := img.get_pixel(mini(w-1,x+1),y)
            var west := img.get_pixel(maxi(0,x-1),y)
            var corner := n!=s and e!=west
            result.set_pixel(2*x,2*y,n if corner and n==west else c)
            result.set_pixel(2*x+1,2*y,n if corner and n==e else c)
            result.set_pixel(2*x,2*y+1,s if corner and s==west else c)
            result.set_pixel(2*x+1,2*y+1,s if corner and s==e else c)
    return result
