extends RefCounted
## Reads a zip file without the engine's own reader, which the browser's engine does not have, and trusts
## nothing in it: names, sizes and checksums are checked before a file is given out. A packed file is raw
## deflate; with a gzip head, and the checksum and length that the zip has anyway, the engine unpacks it.
##
##   const ZipFile := preload("res://loaders/ZipFile.gd")

const END := 0x06054b50
const ENTRY := 0x02014b50
const LOCAL := 0x04034b50
const GZIP_HEAD := [0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3]

var sizes := {}                    # name -> bytes when unpacked. Folders are left out
var _bytes := PackedByteArray()
var _at := {}                      # name -> [method, checksum, packed size, place of its local head]

## false when it is no zip, or one with what no pack needs: encryption, several disks, zip64, another packing
func open(bytes: PackedByteArray) -> bool:
	_bytes = bytes
	sizes.clear()
	_at.clear()
	var end := bytes.size() - 22
	while end >= maxi(0, bytes.size() - 22 - 0xffff) and bytes.decode_u32(end) != END:
		end -= 1
	if end < 0 or bytes.decode_u32(end) != END:
		return false
	var count := bytes.decode_u16(end + 10)
	var at := bytes.decode_u32(end + 16)
	for i in count:
		if at + 46 > end or bytes.decode_u32(at) != ENTRY:
			return false
		var name_size := bytes.decode_u16(at + 28)
		var next := at + 46 + name_size + bytes.decode_u16(at + 30) + bytes.decode_u16(at + 32)
		var method := bytes.decode_u16(at + 10)
		var packed := bytes.decode_u32(at + 20)
		var size := bytes.decode_u32(at + 24)
		var place := bytes.decode_u32(at + 42)
		if next > end or bytes.decode_u16(at + 8) & 1 or not method in [0, 8] or place + 30 + packed > end or size >= 0x7fffffff:
			return false
		var name := bytes.slice(at + 46, at + 46 + name_size).get_string_from_utf8()
		if _at.has(name):
			return false
		if not name.ends_with("/"):
			sizes[name] = size
			_at[name] = [method, bytes.decode_u32(at + 16), packed, place]
		at = next
	return true

## the file, null when it is not there or damaged
func read(name: String) -> Variant:
	if not _at.has(name):
		return null
	var row: Array = _at[name]
	var place: int = row[3]
	if _bytes.decode_u32(place) != LOCAL:
		return null
	var from := place + 30 + _bytes.decode_u16(place + 26) + _bytes.decode_u16(place + 28)
	if from + row[2] > _bytes.size():
		return null
	var data := _bytes.slice(from, from + row[2])
	var size: int = sizes[name]
	if size == 0:
		return PackedByteArray() if row[1] == 0 else null
	if row[0] == 0:
		return data if data.size() == size and data.compress(FileAccess.COMPRESSION_GZIP).slice(-8).decode_u32(0) == row[1] else null
	var gzip := PackedByteArray(GZIP_HEAD)
	gzip.append_array(data)
	var tail := PackedByteArray()
	tail.resize(8)
	tail.encode_u32(0, row[1])
	tail.encode_u32(4, size)
	gzip.append_array(tail)
	var out := gzip.decompress(size, FileAccess.COMPRESSION_GZIP)
	return out if out.size() == size else null
