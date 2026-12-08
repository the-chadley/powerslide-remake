class_name PFArchive
extends RefCounted
## Reader for Powerslide .pf archives (data.pf, gameshell.pf, ...).
##
## Format, ported from PFLoader in dm999/powerslideremake (MIT, (c) 2024
## Dmitry Polubotko), and checked against the retail data.pf:
##
##   Last 4 bytes of the file: u32 offset of the directory.
##   Directory: u32 entry count, then entries until 4 bytes before EOF:
##     char[]  name, NUL terminated
##     u32     next      index of the next sibling entry
##     u32     child     0xFFFFFFFF for a file, else index of the folder's
##                       first child entry
##     file entries only:
##       u32   offset    absolute offset of the file data
##       u32   length
##       u16   unknown
##   Entry 0 is "." and its "next" is the first entry of the root folder.
##
## The archive is opened read-only and only the directory is kept in memory;
## file contents are read on demand.

const FILE_MARKER := 0xFFFFFFFF

var path: String = ""
## Lower-case "folder/sub/file.ext" -> Vector2i(offset, length)
var _files: Dictionary = {}
var _file: FileAccess


func open(archive_path: String) -> Error:
	close()
	_file = FileAccess.open(archive_path, FileAccess.READ)
	if _file == null:
		return FileAccess.get_open_error()
	path = archive_path

	var size := _file.get_length()
	if size < 8:
		return ERR_FILE_CORRUPT
	_file.seek(size - 4)
	var dir_offset := _file.get_32()
	if dir_offset + 4 > size - 4:
		return ERR_FILE_CORRUPT

	_file.seek(dir_offset)
	var dir := _file.get_buffer(size - dir_offset)
	var entries := _parse_directory(dir)
	if entries.is_empty():
		return ERR_FILE_CORRUPT
	_index(entries, entries[0].next, "")
	return OK


func close() -> void:
	_file = null
	_files.clear()
	path = ""


func has_file(file_path: String) -> bool:
	return _files.has(_normalise(file_path))


func get_file_size(file_path: String) -> int:
	var e: Variant = _files.get(_normalise(file_path))
	return -1 if e == null else (e as Vector2i).y


## Returns the file's bytes, or an empty array if it is not in the archive.
func read_file(file_path: String) -> PackedByteArray:
	var e: Variant = _files.get(_normalise(file_path))
	if e == null or _file == null:
		return PackedByteArray()
	var v := e as Vector2i
	_file.seek(v.x)
	return _file.get_buffer(v.y)


## All file paths, optionally only those under a folder (e.g. "data/tracks").
func list_files(under_folder: String = "") -> PackedStringArray:
	var prefix := _normalise(under_folder)
	if prefix != "" and not prefix.ends_with("/"):
		prefix += "/"
	var out := PackedStringArray()
	for k: String in _files.keys():
		if prefix == "" or k.begins_with(prefix):
			out.append(k)
	out.sort()
	return out


static func _normalise(p: String) -> String:
	return p.replace("\\", "/").to_lower().trim_prefix("/")


func _parse_directory(dir: PackedByteArray) -> Array:
	var entries: Array = []
	var pos := 4  # skip the entry count
	var end := dir.size() - 4
	while pos < end:
		var name_end := dir.find(0, pos)
		if name_end < 0:
			break
		var entry_name := dir.slice(pos, name_end).get_string_from_ascii()
		pos = name_end + 1
		var next := dir.decode_u32(pos)
		var child := dir.decode_u32(pos + 4)
		pos += 8
		var e := {"name": entry_name, "next": next, "child": child, "offset": 0, "length": 0}
		if child == FILE_MARKER:
			e.offset = dir.decode_u32(pos)
			e.length = dir.decode_u32(pos + 4)
			pos += 10
		entries.append(e)
	return entries


func _index(entries: Array, first: int, prefix: String) -> void:
	# Walk siblings iteratively and recurse into folders. A visited set guards
	# against malformed archives that loop.
	var idx := first
	var guard := {}
	while idx >= 0 and idx < entries.size() and not guard.has(idx):
		guard[idx] = true
		var e: Dictionary = entries[idx]
		var n: String = e.name
		if e.child == FILE_MARKER:
			_files[(prefix + n).to_lower()] = Vector2i(e.offset, e.length)
		elif n != "." and n != "..":
			_index(entries, e.child, prefix + n + "/")
		idx = e.next
