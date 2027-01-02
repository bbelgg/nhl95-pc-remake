class_name SetNames
extends RefCounted
## The teams and players of every set that is here, for the league maker: it can then make logos, faces and masks for
## them (docs/PACKS.md#looks-for-teams-that-are-there). Only names, numbers and positions, no ratings.

static func text() -> String:
	return JSON.stringify({"nhl95_names": 1, "sets": RosterSets.installed().map(of).filter(func(row: Dictionary) -> bool: return not row.is_empty())})

## As a file beside the player's downloads, for a page that is not beside the game. Its path, "" when it cannot be written
static func save(folder := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)) -> String:
	var path := folder.path_join("nhl95-teams.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_string(text()):
		return ""
	return path

static func of(number: int) -> Dictionary:
	var db := RosterSets.exhibition_database(number)
	if db == null:
		return {}
	var pack := RosterPacks.of(number)
	var codes: Array = pack.teams.map(func(t: Dictionary) -> String: return t.code) if pack != null else PackBuild.rules().originals
	var teams := []
	for t in mini(codes.size(), db.team_count()):
		var team := db.load_team(t)
		var men := []
		for m: Database.Player in team.skaters + team.goalies:
			if m != null:
				men.append([m.first, m.last, m.number, m.position])
		teams.append({"code": codes[t], "name": team.city.strip_edges(), "short": team.name.strip_edges(), "men": men})
	return {"set": pack.id if pack != null else RosterSets.ORIGINAL_ID, "name": RosterSets.roster_set_name(number), "teams": teams}
