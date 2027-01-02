extends RefCounted
## A year's statistics made from the ratings, for the players who have none. The game simulation
## (League.sim_game) runs on last year's statistics, and those of the generated roster sets are all
## zero: nobody shot, every game ended 0-0 and a play-off game never ended.
##
## Each formula is c * (the mean of the card's ratings / 5) ^ p, fitted to the 612 skaters of NHL 94-95
## (their statistics scaled to 84 games, weighted by games). The original has a formula too
## (PlayerForm, for a player made in the registry), but it gives twice the penalties and 40 % more
## shots than its own players have.

# [the bytes of ATT.DB, p, c] for a forward and a defenceman
const GOALS := [[[10, 4, 7], 3.8, 0.000945], [[10, 4, 7], 3.9, 0.000439]]
const ASSISTS := [[[10, 9], 3.2, 0.00636], [[10, 9], 3.0, 0.01181]]
const PENALTIES := [[[12], 3.2, 0.0223], [[12], 2.6, 0.1181]]
const SHOTS := [[[10, 4], 2.7, 0.1337], [[10, 4], 2.9, 0.0817]]
const GAMES := 84
# a goalie: the shots of a first goalie's year, goals per 1000 shots by League.goalie_strength
const GOALIE_SHOTS := 1500
const GOALIE_RANGE := Vector2(70, 150)       # the best and the worst of NHL 94-95
const NEUTRAL := 7

## `career` with statistics for the players of the league's teams who have none. Meant for a copy that is
## not saved: a player's card shows no invented year. Nothing else changes.
static func fill(l: League, career: PackedByteArray) -> void:
	var key := l.file("KEY")
	var att := l.file("ATT")
	for t in l.places():
		for r in 28:
			var k := l.key_of(t, r)
			var at := l.key_i32(k, 0x28)
			if k < 0 or at < 0 or at + 0x14 > career.size():
				continue
			var a := l.key_i32(k, 0x24)
			var size := 0x10 if r >= 25 else 0x14
			var ratings := att.slice(a, a + size) if a >= 0 and a + size <= att.size() else PackedByteArray()
			if ratings.is_empty():
				ratings.resize(size)
				ratings.fill(NEUTRAL)
			if r >= 25:
				if career.decode_u16(at + 0x12) == 0:
					_goalie(career, at, ratings)
			elif career.decode_u16(at) == 0:
				_skater(career, at, ratings, 1 if key[k + 2] == 0x44 else 0)

static func _skater(career: PackedByteArray, at: int, ratings: PackedByteArray, defence: int) -> void:
	var goals := _rate(GOALS[defence], ratings)
	var assists := _rate(ASSISTS[defence], ratings)
	career.encode_u16(at, GAMES)
	career.encode_u16(at + 2, goals)
	career.encode_u16(at + 4, assists)
	career.encode_u16(at + 6, goals + assists)
	career.encode_u16(at + 0xc, _rate(PENALTIES[defence], ratings))
	career.encode_u16(at + 0xe, maxi(_rate(SHOTS[defence], ratings), goals * 4))

static func _goalie(career: PackedByteArray, at: int, ratings: PackedByteArray) -> void:
	var per_1000 := clampf(151.3 - 0.2665 * League.goalie_strength(ratings), GOALIE_RANGE.x, GOALIE_RANGE.y)
	career.encode_u16(at + 0xe, roundi(GOALIE_SHOTS * per_1000 / 1000.0))
	career.encode_u16(at + 0x12, GOALIE_SHOTS)

static func _rate(formula: Array, ratings: PackedByteArray) -> int:
	var mean := 0.0
	for b: int in formula[0]:
		mean += float(ratings[b] + 5) / (formula[0] as Array).size()
	return roundi(formula[2] * pow(mean, formula[1]))
