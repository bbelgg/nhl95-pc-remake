extends RefCounted
## The team ratings of the scouting report (TEAMS.DB +0x2dc) made from the players, for the teams of
## the newer roster sets: theirs were all the same, 0, or those of the 1994 club in their place.
##
## Each is a line fitted to the 26 clubs of NHL 94-95: the mean of the ratings named, over the places
## in the lines (a man with two places counts twice). Penalty killing and power play stay as stored:
## the match itself uses them.

# byte of the record: [bytes of the skaters' ATT.DB records, slope, start]
const SKATERS := {
	4: [[4, 7, 10], 2.478, -14.23],      # shooting
	5: [[1, 2], 3.396, -23.49],          # skating
	6: [[9, 10], 2.268, -13.63],         # passing
	7: [[11], 1.296, -4.59],             # defense
	8: [[5, 12], 2.923, -17.97],         # checking
}
const GOALIE := 10
const OVERALL := 11
const PLACES := 18                      # four forward lines and three pairs
const LEAST := 2
const MOST := 10

## byte -> rating; {} for a team without skaters in its lines or without a goalie
static func of(info: Database.TeamInfo) -> Dictionary:
	var men := Array(info.line_table.slice(0, PLACES)).map(func(r): return info.player(r) if r < 25 else null).filter(
		func(p): return p != null)
	var goalies := info.goalies.filter(func(p): return p != null)
	if men.is_empty() or goalies.is_empty():
		return {}
	var out := {}
	for b: int in SKATERS:
		var sum := 0.0
		for p: Database.Player in men:
			for k: int in SKATERS[b][0]:
				sum += p.ratings[k]
		out[b] = _whole(SKATERS[b][1] * sum / men.size() / SKATERS[b][0].size() + SKATERS[b][2])
	out[GOALIE] = _whole(0.029 * goalies.map(func(p): return League.goalie_strength(p.ratings)).max() + 0.73)
	out[OVERALL] = _whole(0.907 * out.values().reduce(func(a, b): return a + b) / out.size() + 0.155)
	return out

static func _whole(x: float) -> int:
	return clampi(roundi(x), LEAST, MOST)
