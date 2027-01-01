extends RefCounted
# Kits of the teams outside the 1994-95 league, from the roster packs (RosterPacks.kit), by the pack's tag
# and the team's code. The classic palettes of the pack guide the colors, toned down like the kits in
# styles.gd. The home and the road jersey each have: body, shoulders, sleeves, stripe, second stripe,
# helmet, pants, socks.
const Styles = preload("res://view/hd/styles.gd")
const DARK = "23252c"      # gloves

static func has(name: String) -> bool:
    return not RosterPacks.kit(name).is_empty()

# Stripe pattern, pad pattern, pad leather and the colors of the jersey. An unknown pattern is a plain one.
static func find(name: String, away: bool) -> Array:
    var kit := RosterPacks.kit(name)
    if kit.is_empty():
        return []
    return [Styles.Stripe.get(kit.get("stripe"), Styles.Stripe.BAND), Styles.Pad.get(kit.get("pads"), Styles.Pad.RAILS),
        kit.leather, kit.road if away else kit.home]

static func apply(ink: ShaderMaterial, name: String, away: bool) -> bool:
    var row := find(name, away)
    if row.is_empty():
        return false
    var kit: Array = row[3]
    var parts := ["body_color", "sleeve_color", "arm_color", "trim_color", "secondary_color", "helmet_color", "pants_color", "sock_color"]
    for i in parts.size():
        ink.set_shader_parameter(parts[i], Color(kit[i]))
    # A kit can tell the color of its gloves. Else they match the pants, without yellow, orange or silver ones.
    var gloves := Color(kit[6]) if Color(kit[6]).get_luminance() < .3 else Color(DARK)
    ink.set_shader_parameter("glove_color", Color(RosterPacks.kit(name).get("gloves", gloves)))
    ink.set_shader_parameter("yoke_end", .875)
    ink.set_shader_parameter("pad_color", Color(row[2]))
    ink.set_shader_parameter("road_jersey", away)
    ink.set_shader_parameter("stripe_style", row[0])
    ink.set_shader_parameter("pad_style", row[1])
    return true
