extends RefCounted

# TEAMS.DB order. The DOS palettes guide the colour families, with deeper
# blues, lifted blacks and slightly off-white fabric for the shaded templates.
# Each row holds home and road [body, yoke, trim, accent, helmet] and, where they
# are not as the body, [sleeves, socks]; then
# pants, pad leather, stripe pattern and pad pattern. Pad details use the
# selected jersey's trim and accent. Leather and graphics are art direction.
const W = "f8fafc"
const K = "23252c"
const S = "b8c2ce"
const G = "ffb924"
const R = "dc192f"
const B = "164898"
const N = "132953"

enum Stripe { BAND, SPLIT, EDGED, DOUBLE, CUFF, ANGLED, CANADIENS, RANGERS, SKATE, DUCKS, BLUES }
enum Pad { RAILS, BARS, SLASH, CHEVRON, PANEL, STACK }

const KITS = {
    "BOS": [[W, W, G, K, W], [K, K, G, W, K, K, G], K, "28282c", Stripe.SPLIT, Pad.RAILS],
    "BUF": [[W, B, B, "ffce25", W], [B, B, "ffce25", W, B], B, "f3edde", Stripe.EDGED, Pad.BARS],
    "CGY": [[W, R, R, G, W], [R, W, W, G, K], K, "f7f1e7", Stripe.ANGLED, Pad.STACK],
    "CHI": [[W, W, R, K, W], [R, R, W, K, K], K, "ece9e2", Stripe.EDGED, Pad.PANEL],
    "DET": [[W, W, R, W, W, R, W], [R, R, W, W, R], R, "f5f4ed", Stripe.BAND, Pad.RAILS],
    "EDM": [[W, B, B, "fa7024", W], [B, "fa7024", W, "fa7024", B], B, "edeadd", Stripe.EDGED, Pad.CHEVRON],
    "HFD": [[W, W, "00835d", N, W], [N, N, W, "00835d", N], N, "e6ebe7", Stripe.SPLIT, Pad.SLASH],
    "LA":  [[W, W, K, S, W], [K, K, S, W, K], K, "363941", Stripe.EDGED, Pad.STACK],
    "DAL": [[W, K, "007a53", K, W], [K, K, "00875d", W, K], K, "f2efe4", Stripe.CUFF, Pad.CHEVRON],
    "MTL": [[W, R, R, N, W], [R, R, N, W, B], B, "f7f5eb", Stripe.CANADIENS, Pad.BARS],
    "NJ":  [[W, K, K, R, W], [R, K, K, W, K], K, "dddcd7", Stripe.EDGED, Pad.SLASH],
    "NYI": [[W, W, B, "ff771b", W], [B, B, "ff771b", W, B], B, "f3eee1", Stripe.CUFF, Pad.RAILS],
    "NYR": [[W, B, R, B, W], [B, B, R, W, B], R, "f6f4eb", Stripe.RANGERS, Pad.STACK],
    "OTT": [[W, W, K, R, W, K, W], [K, K, R, W, K], K, "26262c", Stripe.SKATE, Pad.BARS],
    "PHI": [[W, "f45516", K, "f45516", W], ["f45516", W, K, W, K], K, "eee9df", Stripe.BAND, Pad.PANEL],
    "PIT": [[W, G, G, K, W], [K, K, G, W, K], K, "f4eede", Stripe.SKATE, Pad.SLASH],
    "QUE": [[W, W, "0976da", R, W], ["0976da", "0976da", W, R, "0976da"], "0976da", "e6edf2", Stripe.DOUBLE, Pad.CHEVRON],
    "STL": [[W, W, B, B, W], [B, B, G, R, B], B, "f1ecde", Stripe.BLUES, Pad.STACK],
    "SJ":  [[W, W, "008995", K, W], ["008995", "008995", S, K, K], K, "e0e5e7", Stripe.EDGED, Pad.SLASH],
    "TB":  [[W, K, B, K, W], [K, W, B, W, K], K, "333a46", Stripe.SKATE, Pad.CHEVRON],
    "TOR": [[W, W, "103981", "103981", W], ["103981", "103981", W, W, "103981"], "103981", "eff2f4", Stripe.DOUBLE, Pad.RAILS],
    "VAN": [[W, W, "e43819", G, W], [K, K, "e43819", G, K], K, "29292d", Stripe.SKATE, Pad.STACK],
    "WSH": [[W, R, R, N, W], [R, W, W, N, R], N, "efede5", Stripe.CUFF, Pad.PANEL],
    "WPG": [[W, W, B, R, W], [B, B, R, W, B], R, "f5f1ea", Stripe.SPLIT, Pad.BARS],
    "ANA": [[W, W, "562044", "00978e", W], ["562044", "562044", W, "00978e", "562044"], "562044", "eee8df", Stripe.DUCKS, Pad.CHEVRON],
    "FLA": [[W, R, G, R, W], [R, N, N, G, N], N, "ede7dc", Stripe.SKATE, Pad.SLASH],
    # Original ASW is always dark and ASE always white. Supply a matching
    # alternate for each so either conference can wear either jersey.
    "ASW": [[W, "59349a", K, "00999c", W], [K, "59349a", W, "00999c", K], K, "363442", Stripe.ANGLED, Pad.PANEL],
    "ASE": [[W, "00999c", K, "59349a", W], ["007f87", K, W, "59349a", K], K, "ebeef2", Stripe.ANGLED, Pad.STACK],
}

# Gloves match the dark helmet, except where listed.
const GLOVES = {"WSH": N}
# The Flyers' shoulder color runs down the sleeves.
const YOKES = {"PHI": 1.2}

static func apply(ink: ShaderMaterial, name: String, away: bool) -> void:
    var row: Array = KITS.get(name.strip_edges().to_upper(), [])
    if row.is_empty():
        return
    var kit: Array = row[int(away)]
    ink.set_shader_parameter("body_color", Color(kit[0]))
    ink.set_shader_parameter("sleeve_color", Color(kit[1]))
    ink.set_shader_parameter("arm_color", Color(kit[5] if kit.size() > 5 else kit[0]))
    ink.set_shader_parameter("sock_color", Color(kit[6] if kit.size() > 6 else kit[0]))
    ink.set_shader_parameter("trim_color", Color(kit[2]))
    ink.set_shader_parameter("secondary_color", Color(kit[3]))
    ink.set_shader_parameter("helmet_color", Color(kit[4]))
    ink.set_shader_parameter("pants_color", Color(row[2]))
    ink.set_shader_parameter("glove_color", Color(GLOVES.get(name.strip_edges().to_upper(), row[1][4])))
    ink.set_shader_parameter("yoke_end", YOKES.get(name.strip_edges().to_upper(), .875))
    ink.set_shader_parameter("pad_color", Color(row[3]))
    ink.set_shader_parameter("road_jersey", away)
    ink.set_shader_parameter("stripe_style", row[4])
    ink.set_shader_parameter("pad_style", row[5])
