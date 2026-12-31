extends Node
## A match without its view: the simulation the scripted front end runs at full speed (App.gd
## "simgame") so the screens about a game (box score, game statistics) can be shown and tested.

var sim: Sim
var db: Database = null                    # what the pause menu and its pages ask a match for
var sfx_on := true
var set_home := RosterSets.ORIGINAL
var set_away := RosterSets.ORIGINAL
var appearance_home := -1
var appearance_away := -1

## Scripted-UI stub: the holder has no match view, so the intermission
## highlight scene cannot play on the ice; report the picked score as the
## scene's result so the scores around the league still show.
func play_highlight(_a: int, _b: int, goals: Array, _period: int) -> Array:
	await get_tree().process_frame
	return [0, goals]
