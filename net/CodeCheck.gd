class_name CodeCheck
extends LinkCheck
## A trial of the codes (CodeExchange) without the menus, for two people in two homes and for tests/web/code.mjs: one
## opens the page with ?linkcheck=invite, the other one with ?linkcheck=reply (and &stun=HOST:PORT for another STUN
## server than the page's). When the connection is there, the pages exchange datagrams as in LinkCheck and say what came.
## Then, with &give=ID at one and &get=ID at the other, a roster pack goes over it (PackShare, tests/web/share.mjs).

var codes: CodeLink
var exchange: CodeExchange
var wanted := ""                   # the ID of the pack to get from the other one
var _shared := ""                  # what was printed of it
var _asked_ms := 0.0

func _init(what: String, stun: String, give := "", get_pack := "") -> void:
	super(null, what, stun)
	exchange = CodeExchange.new(what == "invite", stun)
	codes = exchange.codes
	link = codes
	wanted = get_pack
	link.packs.offered = give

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
	if over:
		_share(now_ms)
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

func _share(now_ms: float) -> void:
	var packs := link.packs
	if wanted != "" and link.is_open():
		packs.ask(wanted)
		wanted = ""
		_asked_ms = now_ms
	packs.work()
	var said := packs.state
	match packs.state:
		"coming":
			said += " %d %%" % (floori(packs.through * 10.0) * 10)
		"failed":
			said += " " + packs.why
		"done":
			said += " %s, version %d" % [packs.name, packs.version]
	if said != _shared:
		_shared = said
		print("linkcheck: pack %s, %d bytes after %.1f s" % [said, packs.came, (now_ms - _asked_ms) / 1000.0])

func _page() -> Array:
	if not over:
		return ["Connected", "Testing the connection for ten seconds.", "", ""]
	var words := "%d of %d test messages arrived. There and back takes %d ms." % [result.came, COUNT, roundi(result.rtt_ms)]
	if how == "invite":            # (the other one's time has the wait for the friend in it)
		words += " The connection opened %.1f s after the reply." % (result.open_ms / 1000.0)
	return ["It works", words, "", ""]
