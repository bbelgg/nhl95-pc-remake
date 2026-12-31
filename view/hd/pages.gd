extends RefCounted
# Colour pages and their print maps in one file, both teams on the same art.
# Colours are BC3 blocks, which the graphics card reads as they are: one byte a
# pixel instead of four. Print maps hold coordinates and part numbers, so they
# stay exact.
const MAGIC := 0x32474448   # "HDG2". The first format had its page count here.
const MAX_SIDE := 2048
const FORMATS := [Image.FORMAT_DXT5, Image.FORMAT_RGB8]

static func write(path: String, stamp: String, pages: Array, rows: Array) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var mark := (stamp + "\n").to_utf8_buffer()
	f.store_buffer(mark)
	f.store_32(MAGIC)
	f.store_32(pages.size())
	for pair in pages:
		f.store_32(pair[0].get_width())
		f.store_32(pair[0].get_height())
		for i in 2:
			if pair[i].get_format() != FORMATS[i] or pair[i].get_size() != pair[0].get_size():
				return false
			var data: PackedByteArray = pair[i].get_data().compress(FileAccess.COMPRESSION_ZSTD)
			f.store_32(data.size())
			f.store_buffer(data)
	f.store_var(rows)
	f.store_buffer(mark)
	return f.get_error() == OK

# [[[colour, print map], ...], rows], or an empty array for an unusable file.
static func read(path: String, stamp: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	var mark := (stamp + "\n").to_utf8_buffer()
	if f == null or f.get_length() < mark.size() * 2 + 8 or f.get_buffer(mark.size()) != mark:
		return []
	var start := f.get_position()
	f.seek_end(-mark.size())
	if f.get_buffer(mark.size()) != mark:
		return []
	f.seek(start)
	if f.get_32() != MAGIC:
		return []
	var count := f.get_32()
	if count < 1 or count > 128:
		return []
	var pages := []
	for n in count:
		var w := f.get_32()
		var h := f.get_32()
		if w < 4 or h < 4 or w > MAX_SIDE or h > MAX_SIDE or w % 4 or h % 4:
			return []
		var pair := []
		for i in 2:
			var length := f.get_32()
			var size := w * h * (1 if i == 0 else 3)
			if length < 1 or length > f.get_length() - f.get_position():
				return []
			var data := f.get_buffer(length).decompress(size, FileAccess.COMPRESSION_ZSTD)
			if data.size() != size:
				return []
			pair.append(ImageTexture.create_from_image(Image.create_from_data(w, h, false, FORMATS[i], data)))
		pages.append(pair)
	var rows = f.get_var()
	if not rows is Array or f.get_position() != f.get_length() - mark.size():
		return []
	return [pages, rows]
