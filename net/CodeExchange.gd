class_name CodeExchange
extends RefCounted
## Two people pass on codes until their browsers are connected (docs/CODE-PLAY-PLAN.md): drives a CodeLink and the
## page's panel (tools/web/code.js), which the game itself does not draw, because only a real text field gets the
## clipboard. For the menu's "Play a friend" (FrontMenu) and the trial page (CodeCheck). It is over when `codes` is
## open, or when the player chose Back: `left`.

const SITE_NOTE := "Your browsers connect straight to each other and see each other's IP address. Keep this page open."

var codes: CodeLink
var inviting := false
var left := false
var panel: Object                  # window.nhl95Code; the tests have their own
var _shown := []                   # what the panel shows
var _begun := false

func _init(invites: bool, stun: String, code_link: CodeLink = null, on: Object = null) -> void:
	inviting = invites
	codes = code_link if code_link != null else CodeLink.new(stun)
	panel = on if on != null else JavaScriptBridge.get_interface("nhl95Code")

## once a frame; it polls the link too
func poll(now_ms: float) -> void:
	if inviting and not _begun:
		codes.invite(now_ms)
	_begun = true
	codes.poll(now_ms)
	var pasted := str(panel.given)
	if pasted != "":
		panel.given = ""
		var wrong := codes.take(pasted, now_ms)
		if wrong != "" and codes.state != "failed":
			panel.say(CodeLink.WRONG[wrong])
	if bool(panel.left):
		panel.left = false
		left = true
	else:
		show(page())

## [title, text, code to send, words over the field to paste into] on the panel, when it is something new
func show(what: Array) -> void:
	if what != _shown:
		_shown = what
		panel.show(what[0], what[1], what[2], what[3])

func page() -> Array:
	match codes.state:
		"open":
			return ["Connected", "The game goes on.", "", ""]
		"failed":
			return ["No connection", ("Go back and make a new invite." if inviting else "Go back, and ask your friend for a new code.") + " If it never works, one of your networks lets no direct connection through. Try another network, such as a phone's.", "", ""]
		"offered":
			return ["Invite a friend", SITE_NOTE, codes.code, "Then paste the reply here"]
		"answered":
			if not inviting:
				return ["Send the reply", SITE_NOTE + " Come back to it when you have sent the reply. The game goes on when your friend has pasted it.", codes.code, ""]
			return ["Connecting", "This takes some seconds.", "", ""]
		"idle":
			if not inviting:
				return ["I have a code", SITE_NOTE, "", "Paste your friend's code here"]
	return ["One moment", "Making the code.", "", ""]

## the panel gives way to the game; show() brings it back
func hide() -> void:
	_shown = []
	left = false
	panel.hide()

## without a connection: the codes stop working
func close() -> void:
	hide()
	codes.close()
