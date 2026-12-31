class_name MatchSnapshot
extends RefCounted
## A saved state of an online match (OnlineMatch), for rollback: take() copies everything a later
## match step can depend on, restore() puts it back into the same objects, after which the same
## sealed rows step the match into exactly the same states as the first time.
##
##     var snap := MatchSnapshot.take(game)   # before stepping on predicted rows
##     ...                                    # steps
##     snap.restore(game)                     # back to the saved state (the snapshot stays valid:
##                                            # it can be restored again)
##
## What it holds:
## - the script variables of the Sim, of its 17 entities, of its two teams, of the replay ring
##   (Replay) and of the crowd figures (Crowd.Record), each by value: arrays, dictionaries and
##   packed arrays are copied (deep), on take and again on restore, so neither the match nor the
##   snapshot shares a container with the other (packed arrays are references in Godot 4);
## - the line table of each team's roster (Database.TeamInfo.line_table): the line changes of an
##   injury write it during a match (Lines.pick_player_for_position);
## - the state of OnlineMatch.rng (PuckLogic.rng during its steps: the dangerous rebounds draw from
##   it; Sim.random keeps its seed in a Sim variable);
## - OnlineMatch.steps and the buttons of the last rows (_prev), and the SpeechClock (the
##   announcer's busy steps, and `heard`, the sentences not yet taken by the sound layer).
##
## What it shares (never written during a match step): the rosters (TeamInfo but its line table,
## Database.Player), the goalie rebound cache (GoalieRebound.Cache, built from the rosters at
## new_game), the static settings of MatchSettings (written only by the menus and
## OnlineMatch.apply_statics), the decoded replay frame (Replay.frame: each seek makes a new one) and
## the data tables (Tables). The identities of the objects stay: the entities, the teams, the
## replay ring and puck / shadow / referee are the same objects after a restore (the view holds
## them).

## the stored script variables not copied by name: the properties computed from others (a
## getter / setter without storage of its own) and the objects handled separately
const SKIP := {
	"Sim": ["puck_stuck_timer", "puck_goal_timer", "faceoff_timer",
		"entities", "teams", "puck", "shadow", "referee", "team_info", "replay",
		"goalie_rebound_cache", "crowd"],
	"Entity": ["react_timer", "flags3", "xi", "yi", "zi", "facing", "spin"],
	"Team": ["info"],
	"Replay": [],
	"Record": [],
}

static var _copiers := {}   # script -> the script written for it by _copier

var _sim: Array
var _entities: Array = []
var _teams: Array = []
var _line_tables: Array = []   # per team: a copy of info.line_table, or null without a roster
var _replay: Array
var _crowd: Array = []         # per crowd figure: its variables
var _rng_state := 0
var _steps := 0
var _prev: PackedInt32Array
var _speech_left := 0
var _speech_heard: Array

## the state of the match now
static func take(game: OnlineMatch) -> MatchSnapshot:
	var s := MatchSnapshot.new()
	var sim := game.sim
	s._sim = _copier(sim, "Sim").take(sim)
	s._entities = _take_all(sim.entities, "Entity")
	s._teams = _take_all(sim.teams, "Team")
	for t in sim.teams:
		s._line_tables.append(t.info.line_table.duplicate() if t.info != null else null)
	s._replay = _copier(sim.replay, "Replay").take(sim.replay)
	s._crowd = _take_all(sim.crowd, "Record")
	s._rng_state = game.rng.state
	s._steps = game.steps
	s._prev = game._prev.duplicate()
	s._speech_left = game.speech.left
	s._speech_heard = game.speech.heard.duplicate(true)
	return s

## puts the saved state back into the match (its own objects); the snapshot can be restored again
func restore(game: OnlineMatch) -> void:
	var sim := game.sim
	_copier(sim, "Sim").put(sim, _sim)
	_put_all(sim.entities, "Entity", _entities)
	_put_all(sim.teams, "Team", _teams)
	for i in _teams.size():
		var t: Team = sim.teams[i]
		if _line_tables[i] != null and t.info != null:
			t.info.line_table = _line_tables[i].duplicate()
	_copier(sim.replay, "Replay").put(sim.replay, _replay)
	# Crowd.reset makes new records: keep the ones there when the count matches
	if sim.crowd.size() != _crowd.size():
		var fresh := []
		for i in _crowd.size():
			fresh.append(Crowd.Record.new())
		sim.crowd = fresh
	_put_all(sim.crowd, "Record", _crowd)
	game.rng.state = _rng_state
	game.steps = _steps
	game._prev = _prev.duplicate()
	game.speech.left = _speech_left
	game.speech.heard = _speech_heard.duplicate(true)

## the values of the variables of each object (all of one script), containers copied
static func _take_all(objects: Array, kind: String) -> Array:
	var out := []
	if objects.is_empty():
		return out
	var copier := _copier(objects[0], kind)
	for o in objects:
		out.append(copier.take(o))
	return out

static func _put_all(objects: Array, kind: String, values: Array) -> void:
	if values.is_empty():
		return
	var copier := _copier(objects[0], kind)
	for i in values.size():
		copier.put(objects[i], values[i])

## The script that copies the variables of an object's script, with two functions: take(o), the
## values in an array, and put(o, v), the values back into the object; both copy the containers.
## It is written from the property list on first use (a few ms for the Sim) and kept: naming each
## variable in the code takes a quarter of the time of a loop over get() and set(), and no list
## kept by hand can go stale.
static func _copier(obj: Object, kind: String) -> Object:
	var script: Script = obj.get_script()
	if _copiers.has(script):
		return _copiers[script]
	var skip: Array = SKIP[kind]
	var take_code := ""
	var put_code := ""
	var n := 0
	for p in obj.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not (p.name in skip):
			take_code += "\t\t%s,\n" % _copy_code("o." + p.name, p.type)
			put_code += "\to.%s = %s\n" % [p.name, _copy_code("v[%d]" % n, p.type)]
			n += 1
	var copier := GDScript.new()
	copier.source_code = COPIER % [take_code, put_code]
	var err := copier.reload()
	assert(err == OK, "snapshot: no copier for %s" % kind)
	_copiers[script] = copier
	return copier

const COPIER := """extends RefCounted
static func take(o) -> Array:
	return [
%s	]
static func put(o, v: Array) -> void:
%s	pass
static func any(x):
	if typeof(x) == TYPE_ARRAY or typeof(x) == TYPE_DICTIONARY:
		return x.duplicate(true)
	return x.duplicate() if typeof(x) > TYPE_ARRAY else x
"""

## the code for a copy of a value of a variable with this declared type (TYPE_NIL: any value)
static func _copy_code(value: String, type: int) -> String:
	if type == TYPE_NIL:
		return "any(%s)" % value
	if type == TYPE_ARRAY or type == TYPE_DICTIONARY:
		return value + ".duplicate(true)"
	return value + ".duplicate()" if type > TYPE_ARRAY else value
