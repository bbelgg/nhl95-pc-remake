class_name FriendScreen
extends RefCounted
## "Play a friend": the page before the codes of a match without any server (docs/CODE-PLAY-PLAN.md). One player
## invites, the other one has got a code; the rest is the page's panel (CodeExchange) and then the room, which is
## the online one's page (OnlineScreen on a CodeRoom). FrontMenu.open_friend runs it.

const PRIVACY := "Your browsers connect straight to each other and see each other's IP address."
const ABOUT := {
	"invite": "The game makes a code. Send it to your friend in any chat, and paste the reply that comes back.\n\nYou play the home team, with the settings of Play a game.",
	"reply": "Paste the code that your friend sent. The game makes a reply for you to send back.\n\nYou play the away team, with your friend's settings.",
	"name": "The name your friend sees.",
}

var name: String
var stun: String                   # the server that is asked for this browser's public address, "": none
var sel := 0

func _init(player: String, stun_server: String) -> void:
	name = player
	stun = stun_server

func rows() -> Array:
	return [["invite", "Invite a friend", ""], ["reply", "I have a code", ""], ["name", "My name", name]].map(func(r):
		var out := MenuSheet.row(r[1], r[2])
		out["action"] = r[0]
		return out)

func page() -> Dictionary:
	var act := str(rows()[sel]["action"])
	var text: String = ABOUT[act]
	if act != "name":
		text += "\n\n" + PRIVACY + (" To make a code, your browser asks %s for your address, so that server sees it too." % stun.get_slice(":", 0) if stun != ""
			else " This version of the game works only in the same home network.")
	return {"title": "Play a friend", "rows": rows(), "sel": sel, "help": ["Playing as %s" % name, text],
		"hints": [["move", "Move"], ["confirm", "Choose"], ["escape", "Back"]]}

func point(at: int) -> void:
	if at >= 0 and at < rows().size():
		sel = at

## an action on the page: "" or what was chosen: invite, reply, name, back
func act(what: String) -> String:
	match what:
		"north":
			sel = posmod(sel - 1, rows().size())
		"south":
			sel = posmod(sel + 1, rows().size())
		"confirm":
			return str(rows()[sel]["action"])
		"escape":
			return "back"
	return ""
