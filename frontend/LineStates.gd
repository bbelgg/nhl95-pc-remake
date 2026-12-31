class_name LineStates
extends RefCounted
## Dressed/scratched partition helpers for a team's line table.
##
## The scratch tail (0x28-0x2f) is the explicit scratched set; every valid
## roster player not in it is dressed, including a dressed reserve with no
## active assignment. The table legitimately references one player in several
## places (his even-strength line plus power-play / penalty-kill /
## extra-attacker units), so a player in any active slot (0x00-0x27) is always
## dressed. That active-slot guard is a legacy/corrupt-table safeguard: a valid
## table never puts a dressed player in the tail, but an old save may, and an
## active player must never be reported scratched. Kept free of
## FrontEnd/GameFiles so it can be unit tested.

## roster indices referenced by any active lineup slot (0x00-0x27)
static func dressed_rosters(lt: PackedByteArray) -> Dictionary:
	var out := {}
	for s in mini(0x28, lt.size()):
		var r := int(lt[s])
		if r >= 0 and r < 28:
			out[r] = true
	return out

## true when roster index r is scratched (state 2) in the loaded states
static func is_scratched(st: PackedByteArray, r: int) -> bool:
	return r >= 0 and r < st.size() and st[r] == 2

## mark scratch-tail and session-scratch players state 2. A player referenced by
## any active lineup slot is dressed and stays state 3 even if a stale tail or
## scratch list also names him.
static func apply_scratches(st: PackedByteArray, lt: PackedByteArray, extra: Array = []) -> void:
	var dressed := dressed_rosters(lt)
	if lt.size() >= 0x30:
		for k in 8:
			var r := int(lt[0x28 + k])
			if r >= 0 and r < 28 and st[r] != 0 and not dressed.has(r):
				st[r] = 2
	for e in extra:
		var r := int(e)
		if r >= 0 and r < 28 and st[r] != 0 and not dressed.has(r):
			st[r] = 2
