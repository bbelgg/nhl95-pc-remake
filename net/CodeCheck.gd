class_name CodeCheck
extends LinkCheck
## A trial of the codes (CodeExchange) without the menus, for two people in two homes and for tests/web/code.mjs: one
## opens the page with ?linkcheck=invite, the other one with ?linkcheck=reply (and &stun=HOST:PORT for another STUN
## server than the page's). When the connection is there, the pages exchange datagrams as in LinkCheck and say what came.

var codes: CodeLink
var exchange: CodeExchange

func _init(what: String, stun: String) -> void:
	super(null, what, stun)
	exchange = CodeExchange.new(what == "invite", stun)
	codes = exchange.codes
	link = codes

func poll(now_ms: float) -> void:
	if _started < 0.0:
		_started = now_ms
	if not link.is_open() or _said == "":
		exchange.poll(now_ms)
		if exchange.left:
			exchange.left = false
			codes.close()
			codes.state = "failed"
			codes.why = "went back"
	else:
		link.poll(now_ms)
	if link.state != _said:
		_said = link.state
		print("linkcheck: ", link.state, " " + link.why if link.why != "" else "")
	if not link.is_open():
		return
	if _sent == 0:
		codes.say("hello from the one with ?linkcheck=" + how)
	if not over:
		_exchange(now_ms)
	for word in codes.heard:
		print("linkcheck: heard ", word)
	codes.heard.clear()
	exchange.show(_page())

func _page() -> Array:
	if not over:
		return ["Connected", "Testing the connection for ten seconds.", "", ""]
	var words := "%d of %d test messages arrived. There and back takes %d ms." % [result.came, COUNT, roundi(result.rtt_ms)]
	if how == "invite":            # (the other one's time has the wait for the friend in it)
		words += " The connection opened %.1f s after the reply." % (result.open_ms / 1000.0)
	return ["It works", words, "", ""]
