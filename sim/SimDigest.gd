class_name SimDigest
## A 64-bit fingerprint of a match's state, for online play: two machines that ran the same
## steps with the same inputs must hold the same digest (a difference is a desync). It covers
## the script variables of the Sim, of its 17 entities and of its two teams that hold plain
## values (numbers, flags, strings, packed arrays and arrays without objects); objects other
## than the entities and teams (the replay buffer, the crowd records, loaded databases) are
## left out. The bytes are var_to_bytes, so the digest is the same on every platform.

const PLAIN := [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2, TYPE_VECTOR2I,
	TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY,
	TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY]

## what a step hands the view to play (sounds, songs): emptied by whoever plays them, whenever
## it does, so not part of the match's state
const OUTPUTS := ["sfx_queue", "music_queue"]

static func of(sim: Sim) -> int:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	_add(ctx, sim)
	for e in sim.entities:
		_add(ctx, e)
	for t in sim.teams:
		_add(ctx, t)
	return ctx.finish().decode_s64(0)

## the digest as 16 hex digits (logs, desync reports)
static func hex(sim: Sim) -> String:
	return PackedInt64Array([of(sim)]).to_byte_array().hex_encode()

static var _names := {}     # script -> [the names of its variables, 1 for each to check on each use]

static func _add(ctx: HashingContext, obj: Object) -> void:
	if obj == null:
		ctx.update(PackedByteArray([0]))
		return
	var known := _names_of(obj)
	var names: Array[StringName] = known[0]
	var check: PackedByteArray = known[1]
	var values := []
	values.resize(names.size())
	var n := 0
	var i := 0
	for name in names:
		var v = obj.get(name)
		if check[i] == 0 or _plain(v):
			values[n] = v
			n += 1
		i += 1
	values.resize(n)
	ctx.update(var_to_bytes(values))

## The variables of an object's script that can hold a plain value, in the order of its property
## list, kept per script (the list is slow to make). One declared with a plain type always holds
## one; an array or a variable without a type must be looked at each time; the others never do.
static func _names_of(obj: Object) -> Array:
	var script: Script = obj.get_script()
	if _names.has(script):
		return _names[script]
	var names: Array[StringName] = []
	var check := PackedByteArray()
	for p in obj.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or OUTPUTS.has(p.name):
			continue
		var always: bool = p.type in PLAIN
		if always or p.type == TYPE_ARRAY or p.type == TYPE_NIL:
			names.append(StringName(p.name))
			check.append(0 if always else 1)
	_names[script] = [names, check]
	return _names[script]

static func _plain(v) -> bool:
	var t := typeof(v)
	return _plain_array(v) if t == TYPE_ARRAY else t in PLAIN

static func _plain_array(a: Array) -> bool:
	for v in a:
		var t := typeof(v)
		# (the types between: object, callable, signal, dictionary)
		if t >= TYPE_OBJECT and t <= TYPE_ARRAY and (t != TYPE_ARRAY or not _plain_array(v)):
			return false
	return true

## every plain variable as "owner.name=value" lines (desync hunting: diff two machines' dumps)
static func dump(sim: Sim) -> PackedStringArray:
	var out := PackedStringArray()
	_dump(out, "sim", sim)
	for i in sim.entities.size():
		_dump(out, "e%d" % i, sim.entities[i])
	for i in sim.teams.size():
		_dump(out, "t%d" % i, sim.teams[i])
	return out

static func _dump(out: PackedStringArray, owner: String, obj: Object) -> void:
	if obj == null:
		return
	for p in obj.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var v = obj.get(p.name)
		var t := typeof(v)
		if t in PLAIN or (t == TYPE_ARRAY and _plain_array(v)):
			# floats exactly (var_to_str rounds): their bits
			var text := var_to_str(v)
			if t == TYPE_FLOAT:
				text = PackedFloat64Array([v]).to_byte_array().hex_encode()
			out.append("%s.%s=%s" % [owner, p.name, text])
