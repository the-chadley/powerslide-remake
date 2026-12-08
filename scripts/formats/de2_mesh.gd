class_name DE2Mesh
extends RefCounted
## Reader for Powerslide .de2 meshes (tracks and cars).
##
## Format, ported from DE2Loader in dm999/powerslideremake (MIT, (c) 2024
## Dmitry Polubotko). Sections are separated by the marker 0x12345678 and are
## located by scanning for it, exactly as the reference loader does:
##
##   NUL-terminated string, u32
##   u32 vertex count, float[3] per vertex          (left-handed)
##   marker, u32 count, float[2] per decal UV
##   marker, u32 count, (float u, float v, u32 0x00BBGGRR) per prelit UV
##   marker, u32 count, (float u, v, w, u8 r, g, b) per lit UV, 15 bytes each;
##           only used when the prelit count is 0
##   marker, u32 count, 36-byte light records
##   marker, u32 part count; per part (marker before every part but the first):
##           u32 is_main, u32 tri count,
##           per tri u16 v0 v1 v2, t0 t1 t2, flags, texture index
##           u32 has_tree; if set, the part's collision tree: f32[6] AABB,
##           u16 child count, children (or s16 triangle index if none).
##           Child nodes store their box compactly: f32 scale, u8[6] offsets
##           from the parent's min corner, u16 child count, then children or
##           an s16 triangle index.
##   2 markers, view hierarchy: f32[6] AABB, u16 child count, children or
##           an s16 part index
##   marker, u32 count, (u32 len, chars) texture paths
##   marker, u32 count, (u32 len, chars) terrain names
##   marker, u32 real part count; per real part u32 LOD count and
##           (u32 part index, f32, f32, u32 tris) per LOD, highest first
##
## A triangle uses the decal UV set when (flags & 3) == 0.

const MARKER := 0x12345678

var vertices := PackedVector3Array()
var decal_uvs := PackedVector2Array()
var uvs := PackedVector2Array()
var uv_colors := PackedColorArray()
## Each part: {"is_main": int, "tris": PackedInt32Array}, 8 ints per triangle:
## v0 v1 v2 t0 t1 t2 flags texture_index
var parts: Array = []
var texture_paths := PackedStringArray()
var terrain_names := PackedStringArray()
## For each logical part, the index into `parts` of its most detailed LOD.
var highest_lod_parts := PackedInt32Array()
var lights: Array = []
## Collision trees (left-handed game space), flattened: one entry per node.
## Children of a node are reached via col_first then col_next.
var col_min := PackedVector3Array()
var col_max := PackedVector3Array()
var col_first := PackedInt32Array()
var col_next := PackedInt32Array()
var col_index := PackedInt32Array()   # triangle (part trees) or part (view tree), -1 if none
## Per part: root node of its triangle tree, or -1.
var part_tree_root := PackedInt32Array()
## Root of the view hierarchy, whose leaves are part indices.
var view_root := -1

var _d: PackedByteArray
var _p := 0


static func parse(bytes: PackedByteArray) -> DE2Mesh:
	var m := DE2Mesh.new()
	if not m._parse(bytes):
		return null
	return m


## Texture names (lower case, no extension) as the game's .tex files are named.
func texture_base_name(index: int) -> String:
	if index < 0 or index >= texture_paths.size():
		return ""
	return texture_paths[index].replace("\\", "/").get_file().get_basename().to_lower()


func _parse(bytes: PackedByteArray) -> bool:
	_d = bytes
	_p = _d.find(0)
	if _p < 0:
		return false
	_p += 1 + 4

	var nv := _u32()
	vertices.resize(nv)
	for i in nv:
		vertices[i] = Vector3(_f32(), _f32(), _f32())

	if not _find_marker():
		return false
	var nd := _u32()
	decal_uvs.resize(nd)
	for i in nd:
		decal_uvs[i] = Vector2(_f32(), _f32())

	if not _find_marker():
		return false
	var npl := _u32()
	if npl > 0:
		uvs.resize(npl)
		uv_colors.resize(npl)
		for i in npl:
			uvs[i] = Vector2(_f32(), _f32())
			var c := _u32()
			uv_colors[i] = Color8(c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF)

	if not _find_marker():
		return false
	var nl := _u32()
	if npl == 0:
		uvs.resize(nl)
		uv_colors.resize(nl)
		for i in nl:
			uvs[i] = Vector2(_f32(), _f32())
			_p += 4  # third texture coordinate, unused
			uv_colors[i] = Color8(_d[_p], _d[_p + 1], _d[_p + 2])
			_p += 3

	if not _find_marker():
		return false
	var nlights := _u32()
	for i in nlights:
		var pos := Vector3(_f32(), _f32(), _f32())
		var col := Color(_f32(), _f32(), _f32())
		var r_in := _f32()
		var r_out := _f32()
		_p += 4
		lights.append({"position": pos, "color": col, "range_in": r_in, "range_out": r_out})

	if not _find_marker():
		return false
	var nparts := _u32()
	for q in nparts:
		if q != 0 and not _find_marker():
			return false
		var is_main := _u32()
		var nt := _u32()
		var tris := PackedInt32Array()
		tris.resize(nt * 8)
		for i in nt * 8:
			tris[i] = _d.decode_u16(_p)
			_p += 2
		parts.append({"is_main": is_main, "tris": tris})
		part_tree_root.append(_read_part_tree())

	# View hierarchy: two markers, then a recursive AABB tree.
	if not _find_marker() or not _find_marker():
		return false
	view_root = _read_view_node()

	if not _find_marker():
		return false
	texture_paths = _read_strings()

	if not _find_marker():
		return false
	terrain_names = _read_strings()

	if not _find_marker():
		return false
	var real := _u32()
	highest_lod_parts.resize(real)
	for q in real:
		var lods := _u32()
		for w in lods:
			var part_index := _u32()
			_p += 12
			if w == 0:
				highest_lod_parts[q] = part_index

	_d = PackedByteArray()
	return true


func _new_node(mn: Vector3, mx: Vector3) -> int:
	col_min.append(mn)
	col_max.append(mx)
	col_first.append(-1)
	col_next.append(-1)
	col_index.append(-1)
	return col_min.size() - 1


func _add_child(parent: int, child: int, last: int) -> void:
	if last < 0:
		col_first[parent] = child
	else:
		col_next[last] = child


func _read_part_tree() -> int:
	var has_tree := _u32()
	if has_tree == 0:
		return -1
	var root := _new_node(Vector3(_f32(), _f32(), _f32()), Vector3(_f32(), _f32(), _f32()))
	var count := _d.decode_u16(_p)
	_p += 2
	if count == 0:
		col_index[root] = _d.decode_s16(_p)
		_p += 2
	else:
		var last := -1
		for i in count:
			var c := _read_packed_node(col_min[root])
			_add_child(root, c, last)
			last = c
	return root


func _read_packed_node(parent_min: Vector3) -> int:
	var scale := _f32()
	var b := _d.slice(_p, _p + 6)
	_p += 6
	var node := _new_node(
		parent_min + scale * Vector3(b[0], b[1], b[2]),
		parent_min + scale * Vector3(b[3], b[4], b[5]))
	var count := _d.decode_u16(_p)
	_p += 2
	if count == 0:
		col_index[node] = _d.decode_s16(_p)
		_p += 2
	else:
		var last := -1
		for i in count:
			var c := _read_packed_node(col_min[node])
			_add_child(node, c, last)
			last = c
	return node


func _read_view_node() -> int:
	var node := _new_node(Vector3(_f32(), _f32(), _f32()), Vector3(_f32(), _f32(), _f32()))
	var count := _d.decode_u16(_p)
	_p += 2
	if count == 0:
		col_index[node] = _d.decode_s16(_p)
		_p += 2
	else:
		var last := -1
		for i in count:
			var c := _read_view_node()
			_add_child(node, c, last)
			last = c
	return node


func _read_strings() -> PackedStringArray:
	var n := _u32()
	var out := PackedStringArray()
	for i in n:
		var length := _u32()
		out.append(_d.slice(_p, _p + length).get_string_from_ascii())
		_p += length
	return out


## Moves past the next 0x12345678 marker. Scans byte by byte, like the original.
func _find_marker() -> bool:
	var size := _d.size()
	while true:
		var i := _d.find(0x78, _p)
		if i < 0 or i + 4 > size:
			return false
		if _d.decode_u32(i) == MARKER:
			_p = i + 4
			return true
		_p = i + 1
	return false


func _u32() -> int:
	var v := _d.decode_u32(_p)
	_p += 4
	return v


func _f32() -> float:
	var v := _d.decode_float(_p)
	_p += 4
	return v
