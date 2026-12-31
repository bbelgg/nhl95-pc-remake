class_name PostGameMenu
extends RefCounted
## Stripped-down post-game menu: the in-game menu's destinations with only the
## seven entries valid after the final whistle, in spec order. The action names
## are the in-game menu's own (InGameMenu.PAGES), so the FrontEnd routes
## them to the existing GameScreens implementations through the shared
## _pause_new_enter path; navigation and selection mirror InGameMenu. Every
## entry is always enabled: nothing here is team-specific, and all screens are
## read-only summaries of the finished game.

const ITEMS := [
	"Continue",
	"Quit to desktop",
	"Game statistics",
	"Penalty summary",
	"Scoring summary",
	"Scouting report",
	"Team scratches",
]

## the in-game menu's action names for the same destinations (see
## InGameMenu.PAGES): routed, not reimplemented.
const ACTIONS := [
	"sports",
	"exit",
	"stats",
	"penalty",
	"scoring",
	"scouting",
	"scratches",
]

var sel := 0

func n_items() -> int:
	return ITEMS.size()

func label_at(i: int) -> String:
	return InGameMenu.quit_text(str(ITEMS[clampi(i, 0, ITEMS.size() - 1)]), OS.has_feature("web"))

func action_at(i: int) -> String:
	return str(ACTIONS[clampi(i, 0, ACTIONS.size() - 1)])

## every entry is always available post-game
static func enabled_list() -> Array:
	var out: Array = []
	for i in ITEMS.size():
		out.append(true)
	return out

func enabled_at(i: int) -> bool:
	return true

## move the selection dir steps, wrapping around the seven entries
func move(dir: int) -> void:
	var n := n_items()
	var step := 1 if dir >= 0 else -1
	sel = (sel + step + n) % n

## select entry i directly; missing rows refuse
func select(i: int) -> bool:
	if i < 0 or i >= n_items():
		return false
	sel = i
	return true

## the action for the current selection. Takes the in-game menu's enable
## arguments (ignored: every entry is always available) so the shared
## _pause_new_enter path drives both menus.
func activate(_user_home := true, _user_away := true) -> String:
	if sel < 0 or sel >= n_items():
		return ""
	return action_at(sel)
