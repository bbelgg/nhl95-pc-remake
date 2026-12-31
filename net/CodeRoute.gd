class_name CodeRoute
extends MatchRoute
## The way of the matches in a CodeRoom: always the link that the players' codes opened. The link lives as long as the
## room, which closes it.

func wanted() -> bool:
	return link.is_open()

func poll(now_ms: float) -> void:
	_run(now_ms)

func hear(_m: Dictionary, _now_ms: float) -> void:
	pass

func direct() -> bool:
	return link.is_open()

func text() -> Array:
	return [["Connection", "Direct"], ["Delay", "%d ms" % roundi(direct_ms()) if direct_ms() >= 0.0 else "measuring"]]

## the link is the room's: the other one's match is told instead
func decline(session: int, seat: int) -> void:
	link.farewell = Wire.pack(Wire.BYE, session, Wire.bye(Authority.slot_of(seat)))
	for i in 3:
		link.send(link.farewell)

func close() -> void:
	pass
