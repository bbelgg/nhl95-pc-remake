class_name PackParcel
extends RefCounted
## A roster pack as a zip file for the other player of a room (net/PackShare.gd), made file by file, so that it can go
## out while the rest is still packed. Faces and masks go as WebP, about an eighth of the size; the lists in the pack may go on saying .png
## (view/hd/faces.gd). Everything else goes as it is, and PackInstall reads the zip like one from a file.

const ZipFile := preload("res://loaders/ZipFile.gd")
const PHOTO := 0.85                # quality: of the goal card's photo
const FACE := 0.9                  # and of the face on the ice. Masks are exact: a few flat colors are smaller so
const UTF8 := 0x800                # the names of a zip's files are in UTF-8

var _folder: PackInstall._Folder
var _names: Array = []             # still to go
var _count := 0                    # of the files that went
var _list := PackedByteArray()     # the zip's own list of them, which comes last
var _size := 0                     # of what went
var _all := 0                      # bytes on this computer: of all files, and of those that went
var _done := 0
var _over := false

func _init(dir: String) -> void:
	_folder = PackInstall._Folder.new()
	_folder.open(dir)
	var here := _folder.sizes
	_names = here.keys().filter(func(n: String) -> bool: return PackInstall.wanted(n) and not (_shrinks(n.get_basename() + ".png") \
		and n.ends_with(".webp") and here.has(n.get_basename() + ".png")))      # the game takes the PNG of two
	_names.sort_custom(func(a: String, b: String) -> bool: return a == "pack.json" if (a == "pack.json") != (b == "pack.json") else a < b)
	for n: String in _names:
		_all += here[n]

## about how many bytes it will be, without packing it
static func guess(dir: String) -> int:
	var sizes := PackParcel.new(dir)._folder.sizes
	var sum := 0
	for n: String in sizes:
		if PackInstall.wanted(n):
			@warning_ignore("integer_division")
			sum += sizes[n] / 7 if _shrinks(n) else sizes[n]
	return sum

func over() -> bool:
	return _over

## how much of it went, 0 to 1
func through() -> float:
	return 1.0 if _over else float(_done) / maxi(_all, 1)

## the zip's next piece. Empty when a file cannot be read, or when it is over
func more() -> PackedByteArray:
	if _over:
		return PackedByteArray()
	if _names.is_empty():
		_over = true
		return _end()
	var name: String = _names.pop_front()
	var data = _folder.read(name)
	if data == null:
		_over = true
		return PackedByteArray()
	_done += data.size()
	if _shrinks(name):
		var small := _smaller(name, data)
		if not small.is_empty() and small.size() < data.size():
			name = name.get_basename() + ".webp"
			data = small
	return _entry(name, data)

static func _shrinks(name: String) -> bool:
	return name.ends_with(".png") and name.get_slice("/", 0) in ["faces", "masks"]

static func _smaller(name: String, data: PackedByteArray) -> PackedByteArray:
	var img := Image.new()
	if PackInstall.picture_side(data, "png") < 1 or img.load_png_from_buffer(data) != OK:
		return PackedByteArray()
	return img.save_webp_to_buffer(name.begins_with("faces/"), PHOTO if name.ends_with("-photo.png") else FACE)

func _entry(name: String, data: PackedByteArray) -> PackedByteArray:
	# the engine packs into gzip, which is raw deflate between a head and the checksum
	var gzip := data.compress(FileAccess.COMPRESSION_GZIP) if not data.is_empty() else PackedByteArray()
	var checksum := gzip.decode_u32(gzip.size() - 8) if not data.is_empty() else 0
	var packed := gzip.slice(ZipFile.GZIP_HEAD.size(), -8)
	var method := 8
	if packed.size() >= data.size():
		packed = data
		method = 0
	var called := name.to_utf8_buffer()
	var facts := PackedByteArray()       # the same in both heads
	facts.resize(26)
	facts.encode_u16(0, 20)
	facts.encode_u16(2, UTF8)
	facts.encode_u16(4, method)
	facts.encode_u16(8, 0x21)            # 1 January 1980
	facts.encode_u32(10, checksum)
	facts.encode_u32(14, packed.size())
	facts.encode_u32(18, data.size())
	facts.encode_u16(22, called.size())
	_list.append_array(_number(ZipFile.ENTRY, 4) + _number(20, 2) + facts + _number(0, 10) + _number(_size, 4) + called)
	_count += 1
	var out := _number(ZipFile.LOCAL, 4) + facts + called + packed
	_size += out.size()
	return out

func _end() -> PackedByteArray:
	return _list + _number(ZipFile.END, 4) + _number(0, 4) + _number(_count, 2) + _number(_count, 2) + _number(_list.size(), 4) \
		+ _number(_size, 4) + _number(0, 2)

static func _number(value: int, size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	for i in mini(size, 4):
		out[i] = (value >> (8 * i)) & 0xff
	return out
