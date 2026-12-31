class_name LeagueSchedule
## The Custom League schedule model, split out of sim/League.gd: conferences,
## divisions, matchup frequencies and the schedule generator. Static and
## pure; League (build_custom_schedule) and the setup screens call it.

## Custom League schedule model: conferences, divisions, matchup frequencies
## --------------------------------------------------------------------------------------------
##
## Interpretation (shared by the setup UI, the generator, the hub, the
## schedule page and the standings):
## - Every team belongs to exactly one conference and one division; each
##   division belongs to exactly one conference (see division_confs); a
##   conference may hold several divisions.
## - `Conferences` counts conferences (1-2). `Divisions` counts TOTAL
##   divisions across the entire league (1-8), never per conference, and
##   must be at least the conference count.
## - One conference: all teams belong to it. Two conferences: the teams
##   split as evenly as possible (conference 1 takes the extra team).
## - Divisions spread over the conferences as evenly as possible (earlier
##   conferences take the extras); divisions are numbered globally 1..D.
## - Conference/division assignment is manual per team (setup submenu) with
##   automatic defaults; changing the configuration keeps still-valid
##   assignments and deterministically reassigns only the invalid teams.
##   A team's division always belongs to its assigned conference.
## - Division Games: target games vs each same-division opponent.
##   Conference Games: target games vs each same-conference opponent
##   (including same-division ones: pairs use the larger applicable target,
##   never the sum).
## - Cross-conference opponents: one game each (no setting in this version).
## - Frequencies are targets, not hard constraints: the generator balances
##   total games per team and reports which pair types gained extra games.

const SCHED_KEYS := ["conf", "div", "cgames", "dgames", "xgames"]

## schedule setting definition: key -> {label, min, max}; values wrap in range.
## Cross-Conference Games defaults to 1, the hardcoded cross-conference
## target all previous versions used, so legacy configurations behave
## exactly as before.
static func sched_defs() -> Array:
	return [
		{"key": "conf", "label": "Conferences", "min": 1, "max": 2},
		{"key": "div", "label": "Divisions", "min": 1, "max": 8},
		{"key": "cgames", "label": "Conference Games", "min": 1, "max": 8},
		{"key": "dgames", "label": "Division Games", "min": 1, "max": 8},
		{"key": "xgames", "label": "Cross-Conference Games", "min": 1, "max": 8},
	]

## fresh schedule state (defaults: one conference, one division, one game each)
static func sched_default() -> Dictionary:
	return {"conf": 1, "div": 1, "cgames": 1, "dgames": 1, "xgames": 1}

## cycle one schedule value with wrap in [min, max]; returns the new value
static func cycle_sched(state: Dictionary, key: String, dir: int) -> int:
	var lo := 1
	var hi := 8
	for d in sched_defs():
		if (d as Dictionary)["key"] == key:
			lo = int((d as Dictionary)["min"])
			hi = int((d as Dictionary)["max"])
			break
	var span := hi - lo + 1
	var v := lo + ((int(state.get(key, lo)) - lo + (1 if dir >= 0 else -1) + span) % span)
	state[key] = v
	return v

## display row for a custom team: "<name> - <user|CPU> - <conf> - <div>"
## (1-based conference and division, matching the submenu)
static func custom_row(name: String, user: String, conf: int, div: int) -> String:
	return "%s - %s - %d - %d" % [name, user if user != "" else "CPU", conf, div]

## canonical division-to-conference map (see the model above): divisions
## 1..div_total spread over conf conferences as evenly as possible (earlier
## conferences take the extras); returns {divnum: 0-based conf}. Every
## division belongs to exactly one conference; with fewer divisions than
## conferences the later conferences own no division.
static func division_confs(conf: int, div_total: int) -> Dictionary:
	var out := {}
	conf = maxi(1, conf)
	div_total = maxi(1, div_total)
	var base := div_total / conf
	var rem := div_total % conf
	var d := 1
	for c in conf:
		var g := base + (1 if c < rem else 0)
		for k in g:
			out[d] = c
			d += 1
	return out

## divisions owned by one conference (ascending), possibly empty
static func conf_divisions(conf: int, div_total: int, c: int) -> Array:
	var out := []
	var m := division_confs(conf, div_total)
	for d in div_total:
		if int(m.get(d + 1, -1)) == c:
			out.append(d + 1)
	return out

## automatic conference/division assignment (defaults under manual edits):
## sorted team order split evenly between conferences (conference 1 takes
## the extra team), each conference's teams filled into its divisions in
## order (earlier divisions take the extras). Returns {idx: {"conf":
## 0-based, "div": global 1-based}}. Total over the roster; teams landing
## in a division-less conference (div_total < conf) take division 1 as a
## placeholder the Done validation rejects.
static func auto_assign(teams: Array, conf: int, div_total: int) -> Dictionary:
	var order := teams.duplicate()
	order.sort()
	var out := {}
	if order.is_empty():
		return out
	conf = maxi(1, conf)
	div_total = maxi(1, div_total)
	var n := order.size()
	var base := n / conf
	var rem := n % conf
	var at := 0
	for c in conf:
		var m := base + (1 if c < rem else 0)
		var owned := conf_divisions(conf, div_total, c)
		for k in m:
			var dv := 1
			if not owned.is_empty():
				var per := m / owned.size()
				var xr := m % owned.size()
				var acc := 0
				for j in owned.size():
					var g := per + (1 if j < xr else 0)
					if k < acc + g:
						dv = owned[j]
						break
					acc += g
			var t: int = order[at]
			out[t] = {"conf": c, "div": dv}
			at += 1
	return out

## pair kind of two assigned teams (division wins over conference)
static func pair_kind(a: Dictionary, b: Dictionary) -> String:
	if a["conf"] != b["conf"]:
		return "cross"
	if a["div"] != b["div"]:
		return "conf"
	return "div"

## deterministic balanced schedule for a Custom league (the Original
## schedule is untouched; see build_schedule). Model: teams are vertices,
## games are edges of an undirected multigraph (repeat games are repeat
## edges); every vertex ends with the same degree (games per team).
##
## Inputs: included team indices, conference/division counts, per-pair
## target frequencies (see the model above), and the teams' explicit
## conference/division assignments ({idx: {"conf", "div"}}; empty means the
## automatic defaults). Output: {ok, error, fixtures ([{home, away, slot}]
## in schedule order), games (per team), assignment (the used map), notes
## (which pair types gained balancing games, and why)}.
##
## Pair targets: same division uses the larger of Division Games and
## Conference Games (never their sum); same conference another division
## uses Conference Games; cross-conference pairs play once.
##
## Method: start from the target multigraph, then add whole games (never
## remove: every team keeps at least its target games) until every degree
## matches the max, always extending a pair whose both ends still need games
## — the pair currently furthest below its target first, so counts stay
## close to their targets. For odd rosters equal totals must be even
## (handshaking: n*d even), so the target rounds up to even there. Home and
## away start with the lower team home, then any game whose home team sits
## more than two diff points above its away team flips: each flip strictly
## lowers the sum of squared diffs, so the pass ends balanced for every
## team. Games deal into the first slot where both teams are free, so no
## team doubles up and the order is fully deterministic (no randomness:
## same inputs always give the same fixtures).
static func generate_schedule(teams: Array, conf: int, div: int, cgames: int, dgames: int, assign: Dictionary = {}, xgames: int = 1) -> Dictionary:
	var fail := func(msg: String) -> Dictionary:
		return {"ok": false, "error": msg, "fixtures": [], "games": 0, "assignment": {}, "notes": []}
	var seen := {}
	for t in teams:
		if not (t is int) or t < 0 or t > 25 or seen.has(t):
			return fail.call("invalid team list")
		seen[t] = true
	if teams.size() < 2:
		return fail.call("need at least two teams")
	if teams.size() > 26:
		return fail.call("too many teams")
	var cfgs := [["conferences", conf, 1, 2], ["divisions", div, 1, 8],
		["conference games", cgames, 1, 8], ["division games", dgames, 1, 8],
		["cross-conference games", xgames, 1, 8]]
	for tc in cfgs:
		if int(tc[1]) < int(tc[2]) or int(tc[1]) > int(tc[3]):
			return fail.call("invalid %s" % tc[0])
	if div < conf:
		return fail.call("divisions below conferences")
	if assign.is_empty():
		assign = auto_assign(teams, conf, div)
	else:
		var dc := division_confs(conf, div)
		for t in teams:
			if not (assign.get(t, {}) as Dictionary).has("conf") \
					or not (assign.get(t, {}) as Dictionary).has("div"):
				return fail.call("team missing assignment")
			var a: Dictionary = assign[t]
			if int(a["conf"]) < 0 or int(a["conf"]) >= conf \
					or int(a["div"]) < 1 or int(a["div"]) > div \
					or int(dc.get(int(a["div"]), -1)) != int(a["conf"]):
				return fail.call("invalid assignment")
	var n := teams.size()
	var order := teams.duplicate()
	order.sort()
	var counts := {}
	var kinds := {}
	for i in n:
		for j in range(i + 1, n):
			var aa: Dictionary = assign[order[i]]
			var bb: Dictionary = assign[order[j]]
			var k := "cross"
			var g := xgames
			if int(aa["conf"]) == int(bb["conf"]):
				k = "conf"
				g = cgames
				if int(aa["div"]) == int(bb["div"]):
					k = "div"
					g = maxi(dgames, cgames)
			var key := "%d,%d" % [i, j]
			counts[key] = g
			kinds[key] = k
	var deg := []
	deg.resize(n)
	deg.fill(0)
	for key in counts:
		var parts := (key as String).split(",")
		var i := int(parts[0])
		var j := int(parts[1])
		deg[i] += int(counts[key])
		deg[j] += int(counts[key])
	var target: int = deg.max()
	if n % 2 == 1 and target % 2 == 1:
		target += 1
	var need := []
	for i in n:
		need.append(target - deg[i])
	var added := {"div": 0, "conf": 0, "cross": 0}
	var guard := 0
	while true:
		var best := ""
		var best_count := 1 << 30
		var best_need := -1
		for i in n:
			if need[i] <= 0:
				continue
			for j in range(i + 1, n):
				if need[j] <= 0:
					continue
				var key := "%d,%d" % [i, j]
				var c: int = counts[key]
				var ns: int = need[i] + need[j]
				if c < best_count or (c == best_count and ns > best_need):
					best = key
					best_count = c
					best_need = ns
		if best == "":
			break
		counts[best] += 1
		var parts := best.split(",")
		need[int(parts[0])] -= 1
		need[int(parts[1])] -= 1
		added[kinds[best]] += 1
		guard += 1
		if guard > 100000:
			return fail.call("schedule did not balance")
	var homes := []
	homes.resize(n)
	homes.fill(0)
	var away_count := []
	away_count.resize(n)
	away_count.fill(0)
	var meeting := []
	var keys := counts.keys()
	keys.sort()
	for key in keys:
		var parts := (key as String).split(",")
		var i := int(parts[0])
		var j := int(parts[1])
		for c in int(counts[key]):
			homes[i] += 1
			away_count[j] += 1
			meeting.append([i, j])
	# balance home and away (see the method above): flip any game whose home
	# team leads its away team by more than two diff points; the squared sum
	# strictly falls per flip, so this always terminates
	var diff := []
	for i in n:
		diff.append(homes[i] - away_count[i])
	var guard2 := 0
	var moved := true
	while moved:
		moved = false
		for g in meeting:
			if diff[g[0]] - diff[g[1]] > 2:
				diff[g[0]] -= 2
				diff[g[1]] += 2
				homes[g[0]] -= 1
				away_count[g[0]] += 1
				homes[g[1]] += 1
				away_count[g[1]] -= 1
				var t: int = g[0]
				g[0] = g[1]
				g[1] = t
				moved = true
		guard2 += 1
		if guard2 > 10000:
			return fail.call("home and away did not balance")
	# order the games into rounds so repeat opponents are spread across the
	# schedule instead of grouped. Each round is a matching over the teams
	# still owing games; a team meets the opponent it has faced least often
	# (then the one it has faced longest ago), so it normally meets every
	# opponent once before meeting any twice. Every game still appears exactly
	# once, so the counts, home/away balance and pair targets are untouched:
	# only the schedule order changes. The teams' parent indices (g[0], g[1])
	# are preserved and mapped through `order` at the end.
	var pair_games := {}   # "a,b" (a < b) -> Array of [home, away], in meeting order
	var pair_index := {}   # "a,b" -> the next unused game's position
	var team_left := []
	team_left.resize(n)
	team_left.fill(0)
	for g in meeting:
		var a0: int = mini(int(g[0]), int(g[1]))
		var b0: int = maxi(int(g[0]), int(g[1]))
		var pk0 := "%d,%d" % [a0, b0]
		if not pair_games.has(pk0):
			pair_games[pk0] = []
			pair_index[pk0] = 0
		(pair_games[pk0] as Array).append([int(g[0]), int(g[1])])
		team_left[a0] += 1
		team_left[b0] += 1
	var met := {}      # "a,b" -> meetings scheduled so far
	var last := {}     # "a,b" -> the round of the last meeting
	var fixtures := []
	var total_left := meeting.size()
	var round := 0
	while total_left > 0:
		var free := {}
		for i in n:
			if team_left[i] > 0:
				free[i] = true
		var order_teams: Array = []
		for i in n:
			order_teams.append(i)
		order_teams.sort_custom(func(x: int, y: int) -> bool:
			if team_left[x] != team_left[y]:
				return team_left[x] > team_left[y]
			return x < y)
		var made := false
		for a: int in order_teams:
			if not free.has(a) or team_left[a] <= 0:
				continue
			var best := -1
			var best_met := 1 << 30
			var best_gap := -1
			for b in n:
				if b == a or not free.has(b) or team_left[b] <= 0:
					continue
				var lo: int = mini(a, b)
				var hi: int = maxi(a, b)
				var pk := "%d,%d" % [lo, hi]
				if not pair_games.has(pk) or int(pair_index[pk]) >= (pair_games[pk] as Array).size():
					continue
				var m := int(met.get(pk, 0))
				var gap := round - int(last.get(pk, -1))
				if m < best_met or (m == best_met and gap > best_gap) \
						or (m == best_met and gap == best_gap and b < best):
					best = b
					best_met = m
					best_gap = gap
			if best < 0:
				continue
			var pk2 := "%d,%d" % [mini(a, best), maxi(a, best)]
			var games_for: Array = pair_games[pk2]
			var pi := int(pair_index[pk2])
			var game: Array = games_for[pi]
			pair_index[pk2] = pi + 1
			met[pk2] = int(met.get(pk2, 0)) + 1
			last[pk2] = round
			fixtures.append({"home": order[int(game[0])], "away": order[int(game[1])], "slot": round})
			free.erase(a)
			free.erase(best)
			team_left[a] -= 1
			team_left[best] -= 1
			total_left -= 1
			made = true
		if not made:
			break
		round += 1
	# defensive fallback: every round matches at least its first free team, so
	# this never fires, but a game must never be dropped. Each leftover game
	# takes its own fresh round (no team can then appear twice in it)
	for key in pair_games:
		var games_for2: Array = pair_games[key]
		while int(pair_index[key]) < games_for2.size():
			var game2: Array = games_for2[int(pair_index[key])]
			pair_index[key] = int(pair_index[key]) + 1
			fixtures.append({"home": order[int(game2[0])], "away": order[int(game2[1])], "slot": round})
			round += 1
	var lap := {"div": "same-division", "conf": "same-conference", "cross": "cross-conference"}
	var notes := []
	for k in ["div", "conf", "cross"]:
		if int(added[k]) > 0:
			notes.append("added %d %s games to balance totals" % [int(added[k]), str(lap[k])])
	if n % 2 == 1:
		notes.append("odd roster of %d: %d games each (even totals); open slots are byes" % [n, target])
	return {"ok": true, "error": "", "fixtures": fixtures, "games": target,
		"assignment": assign, "notes": notes}
