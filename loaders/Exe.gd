class_name Exe
## The data object of HOCKEY.EXE (the LE image behind the DOS/4GW stub) at its linear address with
## the internal 32 bit fixups applied, so the front end can read the original tables (menu records,
## button lists, team order, screen coordinates, strings, sound driver tables) at the addresses the
## decompiled code uses: Exe.str_at(0xc35f3), Exe.i32(0xd227c + 16 * i), Exe.str_ptr(0xd21c0 + 4 * k).
## The bytes come from data/exe_data.bin (tools/extract/extract_exe_data.py), not from the executable:
## "NHLD", u32 object count, per object u32 base, u32 virtual size, u32 stored size, the bytes
## (the trailing zero bytes of the BSS are not stored). Everything is static and read on first use.

const DATA_PATH := "res://data/exe_data.bin"

static var _objects: Array = []        # [base, PackedByteArray] of the data objects
static var _loaded := false
static var ok := false

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("data/exe_data.bin missing, run tools/extract/extract.py")
		return
	if f.get_buffer(4).get_string_from_ascii() != "NHLD":
		push_error("data/exe_data.bin: not an executable data dump")
		return
	var count := f.get_32()
	for i in count:
		var base := f.get_32()
		var vsize := f.get_32()
		var stored := f.get_32()
		var data := f.get_buffer(stored)
		data.resize(vsize)
		_objects.append([base, data])
	ok = not _objects.is_empty()

static func _at(addr: int) -> Array:
	_load()
	for o in _objects:
		var d: PackedByteArray = o[1]
		if addr >= o[0] and addr < o[0] + d.size():
			return [d, addr - o[0]]
	return []

static func u8(addr: int) -> int:
	var r := _at(addr)
	return r[0][r[1]] if not r.is_empty() else 0

static func i8(addr: int) -> int:
	var v := u8(addr)
	return v - 256 if v >= 128 else v

static func u16(addr: int) -> int:
	var r := _at(addr)
	return r[0].decode_u16(r[1]) if not r.is_empty() and r[1] + 2 <= r[0].size() else 0

static func i16(addr: int) -> int:
	var r := _at(addr)
	return r[0].decode_s16(r[1]) if not r.is_empty() and r[1] + 2 <= r[0].size() else 0

static func u32(addr: int) -> int:
	var r := _at(addr)
	return r[0].decode_u32(r[1]) if not r.is_empty() and r[1] + 4 <= r[0].size() else 0

static func i32(addr: int) -> int:
	var r := _at(addr)
	return r[0].decode_s32(r[1]) if not r.is_empty() and r[1] + 4 <= r[0].size() else 0

static func bytes(addr: int, n: int) -> PackedByteArray:
	var r := _at(addr)
	if r.is_empty():
		return PackedByteArray()
	return (r[0] as PackedByteArray).slice(r[1], r[1] + n)

## the zero terminated (latin-1) string at addr
static func str_at(addr: int, maxlen: int = 256) -> String:
	var r := _at(addr)
	if r.is_empty():
		return ""
	var d: PackedByteArray = r[0]
	var e: int = r[1]
	while e < d.size() and d[e] != 0 and e - r[1] < maxlen:
		e += 1
	return d.slice(r[1], e).get_string_from_ascii() if _ascii(d, r[1], e) else _latin1(d.slice(r[1], e))

static func _ascii(d: PackedByteArray, a: int, b: int) -> bool:
	for i in range(a, b):
		if d[i] >= 0x80:
			return false
	return true

static func _latin1(b: PackedByteArray) -> String:
	var s := ""
	for c in b:
		s += char(c)
	return s

## the string a pointer at addr points to
static func str_ptr(addr: int) -> String:
	var p := u32(addr)
	return str_at(p) if p != 0 else ""

## count pointers to strings from addr
static func str_table(addr: int, count: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i in count:
		out.append(str_ptr(addr + 4 * i))
	return out
