extends RefCounted
## Writing player data so that a crash, a full disk or a closed browser tab never leaves a half
## written file: everything goes to `<name>.tmp` beside the target first, is checked, and is then
## renamed over it. Several files that belong together (a league) go through write_set(): once all
## of them are staged a journal names them, so an interrupted change is finished by recover().
##
##   const SafeFile := preload("res://loaders/SafeFile.gd")

const TMP := ".tmp"
const JOURNAL := "COMMIT.JNL"

## bytes to path; false (and the old file untouched) when it could not be written
static func write(path: String, bytes: PackedByteArray) -> bool:
	if not _stage(path + TMP, bytes):
		return false
	return _over(path + TMP, path)

## files {name: PackedByteArray} into dir (made when missing), all of them or none. A name may have one
## folder before it ("STATS/3.STS").
static func write_set(dir: String, files: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		return false
	# (an older change first: do not mix the two. What one left that never got its journal waits for the next
	# reading: looking for it here takes long among the thousands of files of a long season)
	if FileAccess.file_exists(dir.path_join(JOURNAL)) and not recover(dir):
		return false
	var names := PackedStringArray()
	for n in files:
		if "/" in str(n):
			DirAccess.make_dir_recursive_absolute(dir.path_join(str(n)).get_base_dir())
		if not _stage(dir.path_join(str(n) + TMP), files[n]):
			names.append(str(n))
			for m in names:
				DirAccess.remove_absolute(dir.path_join(m + TMP))
			return false
		names.append(str(n))
	if not write(dir.path_join(JOURNAL), "\n".join(names).to_utf8_buffer()):
		for m in names:
			DirAccess.remove_absolute(dir.path_join(m + TMP))
		return false
	return recover(dir)

## finish a write_set() that was interrupted after its journal was written, and drop the staged files
## of one that was not. Call it before reading the files. False when a rename failed (the journal
## stays, so the next call tries again).
static func recover(dir: String) -> bool:
	var journal := dir.path_join(JOURNAL)
	if FileAccess.file_exists(journal):
		var names := FileAccess.get_file_as_string(journal).split("\n", false)
		for n in names:
			var tmp := dir.path_join(n + TMP)
			# (no staged file: it was renamed before the interruption)
			if FileAccess.file_exists(tmp) and not _over(tmp, dir.path_join(n)):
				return false
		return DirAccess.remove_absolute(journal) == OK
	_drop_staged(dir)
	for sub in DirAccess.get_directories_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray():
		_drop_staged(dir.path_join(sub))
	return true

## A folder with all that is in it. Hidden files too: Finder leaves a .DS_Store in a folder that somebody looked
## at, and the folder would stay. A link goes, not what it leads to.
static func erase(path: String) -> void:
	var dir := DirAccess.open(path) if DirAccess.dir_exists_absolute(path) else null
	if dir == null:
		return
	dir.include_hidden = true
	for name in dir.get_directories():
		if dir.is_link(name):
			dir.remove(name)
		else:
			erase(path.path_join(name))
	for name in dir.get_files():
		dir.remove(name)
	DirAccess.remove_absolute(path)

static func _drop_staged(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d != null:
		for n in d.get_files():
			if n.ends_with(TMP):
				d.remove(n)

static func _stage(path: String, bytes: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.flush()
	var ok := f.get_error() == OK and f.get_length() == bytes.size()
	f.close()
	if not ok:
		DirAccess.remove_absolute(path)
	return ok

static func _over(from: String, to: String) -> bool:
	return DirAccess.rename_absolute(from, to) == OK
