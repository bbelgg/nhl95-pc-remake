extends RefCounted
# Which kit a team of any roster set wears: [name, jersey, logo]. The name is a key
# of styles.gd or, for a pack, of recipes.gd, and jersey 1 is the second jersey of that row. An
# empty name leaves the colors to the classic palette. The logo is a file name for
# crests.gd.
const Styles = preload("res://view/hd/styles.gd")
const Recipes = preload("res://view/hd/recipes.gd")

# `team` counts within the roster set.
static func pick(team: int, roster_set: int, jersey: int) -> Array:
    var look := RosterSets.appearance(team, roster_set)
    var names := Styles.KITS.keys()
    var pack := RosterPacks.of(roster_set)
    var name := pack.tag + ":" + code(team, roster_set) if pack else ""
    var logo := name.replace(":", "-")
    if look[0] >= 0 and look[0] < names.size():
        # A 1994-95 identity. Its logo file goes by the same code: NHL27-LA. A few
        # clubs have a new kit in today's NHL, which reads most old ones from the
        # other side.
        var old: String = names[look[0]]
        if pack and pack.format == RosterPacks.READABLE:
            # these go by the team's own code throughout
            return [name, jersey, logo] if Recipes.has(name) else [old, jersey if look[1] < names.size() else 1 - jersey, logo]
        name = pack.tag + ":" + old if pack else old
        logo = name.replace(":", "-") if pack else ""
        if Recipes.has(name):
            return [name, jersey, logo]
        return [old, jersey if look[1] < names.size() else 1 - jersey, logo]
    return [name if Recipes.has(name) else "", jersey, logo]

static func code(team: int, roster_set: int) -> String:
    var pack := RosterPacks.of(roster_set)
    return pack.teams[team].code if pack and team >= 0 and team < pack.teams.size() else ""
