class_name GoalieRebound
extends RefCounted

const ATT_GLOVE_HAND := 0
const ATT_GLOVE_LEFT := 1
const ATT_GLOVE_RIGHT := 2
const ATT_STICK_LEFT := 3
const ATT_STICK_RIGHT := 4
const ATT_PUCK_CONTROL := 5
const ATT_SPEED := 6
const ATT_AGILITY := 7
const ATT_WEIGHT := 8
const ATT_OFFENSIVE_AWARENESS := 10
const ATT_DEFENSIVE_AWARENESS := 11

const ATTRIBUTE_WEIGHTS := [
	[ATT_PUCK_CONTROL, 30],
	[ATT_GLOVE_HAND, 15],
	[ATT_GLOVE_LEFT, 10],
	[ATT_GLOVE_RIGHT, 10],
	[ATT_STICK_LEFT, 10],
	[ATT_STICK_RIGHT, 10],
	[ATT_AGILITY, 10],
	[ATT_DEFENSIVE_AWARENESS, 5],
	[ATT_SPEED, 0],
	[ATT_WEIGHT, 0],
	[ATT_OFFENSIVE_AWARENESS, 0],
]

static func quality_from_ratings(ratings: PackedByteArray) -> float:
	var score := 0.0
	for pair in ATTRIBUTE_WEIGHTS:
		var weight := int(pair[1])
		if weight == 0:
			continue
		var at := int(pair[0])
		var raw := 0
		if at >= 0 and at < ratings.size():
			raw = clampi(int(ratings[at]), 0, 15)
		score += float(raw) * float(weight) / 100.0
	return clampf(score / 15.0, 0.0, 1.0)

static func quality_from_player(player) -> float:
	if player == null:
		return 0.0
	return quality_from_ratings(player.ratings)

class Cache extends RefCounted:
	var qualities: Dictionary = {}
	var identities: Dictionary = {}

	func build(teams: Array) -> void:
		qualities.clear()
		identities.clear()
		for t in 2:
			_build_team(teams[t] if t < teams.size() else null, t)

	func _build_team(team, t: int) -> void:
		var ids := {}
		var info = team.info if team != null else null
		if info != null:
			for r in range(25, 28):
				var p = info.player(r)
				if p == null or not p.goalie:
					continue
				var key = _identity(p, t, r)
				ids[r] = key
				if not qualities.has(key):
					qualities[key] = GoalieRebound.quality_from_player(p)
		identities[t] = ids

	func quality_for_slot(t: int, r: int) -> float:
		var ids = identities.get(t, null)
		if ids == null or not ids.has(r):
			return 0.0
		return float(qualities.get(ids[r], 0.0))

	func identity_for_slot(t: int, r: int):
		var ids = identities.get(t, null)
		if ids == null:
			return null
		return ids.get(r, null)

	func has_slot(t: int, r: int) -> bool:
		var ids = identities.get(t, null)
		return ids != null and ids.has(r)

	static func _identity(p, t: int, r: int):
		if p.key >= 0:
			return p.key
		return "team%d:roster%d" % [t, r]
