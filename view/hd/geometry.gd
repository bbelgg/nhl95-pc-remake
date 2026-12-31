extends RefCounted
# Keep the host's bank merging, recovery, timing and choose() implementation.
# Player pages only identify source rectangles. The stage supplies visible art.
const KITS := ["3-0", "14-1"]

static func open() -> HdPack:
    var pack := HdPack.new()
    pack.bowl = HdArena.open(3, 14, 0, 1)
    if pack.bowl == null:
        return null
    pack.arena = pack.bowl.arena
    pack.glass = pack.bowl.glass
    pack.dark = [false, true]
    var numbers := HdAssets.texture(HdAssets.root + "/baked/numbers.png")
    if numbers == null:
        return null
    pack.motion = Motion.new()
    for team in 2:
        pack.crests.append(null)
        if not pack.motion.add_team(pack, team, numbers):
            return null
    if not pack.shared():
        return null
    if not pack.motion.load_bank(KITS, pack.banks, pack.patches) or pack.motion.invalid:
        return null
    return pack

class Motion extends "res://view/hd/HdMotion.gd":
    var pages := {}
    var invalid := false

    func page(name: String, region: Rect2) -> Texture2D:
        if not pages.has(name):
            var identity := PlaceholderTexture2D.new()
            # Separate namespace per pack to avoid colliding with real cached resources.
            identity.resource_path = "res://v14-geometry/%d/%s" % [get_instance_id(), name]
            pages[name] = identity
        var texture: PlaceholderTexture2D = pages[name]
        texture.size = texture.size.max(region.end)
        return texture

    func cell(name: String, region: Rect2) -> AtlasTexture:
        var tex := AtlasTexture.new()
        tex.atlas = page(name, region)
        tex.region = region
        tex.filter_clip = true
        return tex

    func add_team(pack: HdPack, team: int, numbers: Texture2D) -> bool:
        var rows = JSON.parse_string(FileAccess.get_file_as_string(ROOT + KITS[team] + ".json"))
        if not rows is Dictionary or rows.is_empty():
            return false
        var frames := {}
        var badges := {}
        var last_file := ""
        var image: Image
        for key in rows:
            var r: Array = rows[key]
            if r.size() < 7:
                return false
            var region := Rect2(r[1], r[2], r[3], r[4])
            var tex := cell("%s-%d.png" % [KITS[team], r[0]], region)
            frames[int(key)] = [tex, Vector2i(r[5], r[6])]
            if r.size()<=7 or r[7].is_empty():
                # Effects and shared official aliases bypass the player shader.
                var file := ROOT + "%s-%d.png" % [KITS[team],r[0]]
                if last_file!=file:
                    last_file=file
                    image=HdAssets.image(ProjectSettings.globalize_path(file))
                if image==null:return false
                tex.atlas=ImageTexture.create_from_image(image.get_region(Rect2i(region)))
                tex.region=Rect2(Vector2.ZERO,region.size)
            else:
                var uv := page("uv-%d.png" % r[0], region)
                badges[int(key)] = [r[7][0], uv, numbers, team == 1, r[7][2]]
                if r[7].size() == 4:
                    badges[int(key)].append(r[7][3])
        pack.banks.append(frames)
        pack.patches.append(badges)
        return true

    func _load_pages(bank: String, kits: Array, banks: Array, patches: Array) -> bool:
        # V14 needs complete mappings even for the host's optional banks.
        var ok := read_rows(bank, kits, banks, patches)
        invalid = invalid or not ok
        return ok

    func read_rows(bank: String, kits: Array, banks: Array, patches: Array) -> bool:
        var spec = JSON.parse_string(FileAccess.get_file_as_string(ROOT + bank + ".json"))
        if not spec is Dictionary or spec.get("version") != 1 or not spec.get("rows") is Dictionary:
            return false
        var generation := str(spec.get("generation", ""))
        if generation.length() != 16 or not generation.is_valid_hex_number(false):
            return false
        for key in spec.rows:
            var r: Array = spec.rows[key]
            if r.size() != 11 or r[10].size() != 4 or r[7].size() != 4:
                return false
            var frame := int(r[8])
            var tick := int(r[9])
            var region := Rect2(r[1], r[2], r[3], r[4])
            var pad := Vector4(r[10][0], r[10][1], r[10][2], r[10][3])
            var filename := "move-" + generation + "-%s-" + str(int(r[0])) + ".png"
            var uv := page(filename % "uv", region)
            var pair := []
            for team in 2:
                if not patches[team].has(frame):
                    return false
                var base: Array = banks[team][frame]
                if base[1] != Vector2i(r[5], r[6]) or base[0].get_size() + Vector2(pad.x + pad.z, pad.y + pad.w) != region.size:
                    return false
                var patch: Array = patches[team][frame].duplicate()
                patch[0] = r[7][0]
                patch[1] = uv
                patch.resize(6)
                patch[5] = r[7][3]
                pair.append([cell(filename % kits[team], region), patch, pad, int(key)])
            if not samples.has(frame):
                samples[frame] = {}
            samples[frame][tick] = pair
        return not spec.rows.is_empty()
