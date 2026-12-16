class_name TrackCollision
extends RefCounted
## Sphere-versus-track collision and surface types, ported from
## CollisionDetection and StaticMeshProcesser in dm999/powerslideremake (MIT).
## Everything here is in the original game's left-handed coordinates.
##
## Usage per car per step: gather() the triangles near the car once, then
## collide_sphere() for each wheel, roof point and body sphere.

const NO_HIT := 1.0e20

var de2: DE2Mesh
## Per part: face normal of every triangle.
var tri_normals: Array[PackedVector3Array] = []
## Track bounds (root of the view hierarchy).
var bounds_min := Vector3.ZERO
var bounds_max := Vector3.ZERO

## Surface properties for terrain types 0-15 (from graphst/terrain.txt).
var terrains: Array[Dictionary] = []
## Terrain map name -> {"w", "h", "px": PackedByteArray of types 0-15}
var terrain_maps: Dictionary = {}

# Triangles gathered for the current car.
var found_part := PackedInt32Array()
var found_tri := PackedInt32Array()
var found_node := PackedInt32Array()
var found_normal := PackedVector3Array()
var found_distance := PackedFloat64Array()
var found_far := PackedByteArray()
## Indices into found_* of triangles the last collide_sphere() penetrated.
var sphere_hits := PackedInt32Array()

var _max_dist_sq := 0.0


## Another TrackCollision over the same track, with its own found_* lists,
## so that each car can collide on its own thread (PhysicsWorld.step).
func for_car() -> TrackCollision:
	var t := TrackCollision.new()
	t.de2 = de2
	t.tri_normals = tri_normals
	t.bounds_min = bounds_min
	t.bounds_max = bounds_max
	t.terrains = terrains
	t.terrain_maps = terrain_maps
	return t


func init(mesh: DE2Mesh, archive: PFArchive, track_folder: String) -> void:
	de2 = mesh
	tri_normals.clear()
	for part in de2.parts:
		var tris: PackedInt32Array = part.tris
		var normals := PackedVector3Array()
		normals.resize(tris.size() / 8)
		for t in normals.size():
			var a := de2.vertices[tris[t * 8]]
			var b := de2.vertices[tris[t * 8 + 1]]
			var c := de2.vertices[tris[t * 8 + 2]]
			normals[t] = (c - a).cross(b - a).normalized()
		tri_normals.append(normals)

	if de2.view_root >= 0:
		bounds_min = de2.col_min[de2.view_root]
		bounds_max = de2.col_max[de2.view_root]

	_load_terrain_table(archive, "data/tracks/%s/graphst/terrain.txt" % track_folder)
	for n in de2.terrain_names:
		if n != "" and not terrain_maps.has(n):
			# Names are the artists' paths, e.g. C:\DesertTrack\sand.tra; the
			# maps live in the track's terrains folder under the bare file name.
			var file := n.replace("\\", "/").get_file().to_lower()
			var m := _load_terrain_map(archive.read_file("data/tracks/%s/terrains/%s" % [track_folder, file]))
			if not m.is_empty():
				terrain_maps[n] = m


func terrain(index: int) -> Dictionary:
	return terrains[clampi(index, 0, terrains.size() - 1)]


# --- broad phase ---------------------------------------------------------

## Collects triangles whose tree boxes come within `distance` of `pos`.
## core_base marks triangles facing away from the car's core as ignorable.
func gather(pos: Vector3, core_base: Vector3, distance: float) -> void:
	found_part.clear()
	found_tri.clear()
	found_node.clear()
	found_normal.clear()
	found_distance.clear()
	found_far.clear()
	_max_dist_sq = distance * distance
	if de2.view_root < 0:
		return
	var c := de2.col_first[de2.view_root]
	while c >= 0:
		_broad(c, pos)
		c = de2.col_next[c]

	for i in found_part.size():
		var tris: PackedInt32Array = de2.parts[found_part[i]].tris
		var a := de2.vertices[tris[found_tri[i] * 8]]
		found_far[i] = 1 if (core_base - a).dot(found_normal[i]) <= 0.0 else 0


func _outside_sq(node: int, pos: Vector3) -> float:
	# Faithful to the original, including the quirk that the z term is
	# stored in y.
	var mx := de2.col_max[node] - pos
	var mn := pos - de2.col_min[node]
	var r := Vector3.ZERO
	if mn.x < 0.0: r.x = mn.x
	if mx.x < 0.0: r.x = mx.x
	if mn.y < 0.0: r.y = mn.y
	if mx.y < 0.0: r.y = mx.y
	if mn.z < 0.0: r.y = mn.z
	if mx.z < 0.0: r.y = mx.z
	return r.length_squared()


func _broad(node: int, pos: Vector3) -> void:
	if _max_dist_sq < _outside_sq(node, pos):
		return
	var c := de2.col_first[node]
	if c >= 0:
		while c >= 0:
			_broad(c, pos)
			c = de2.col_next[c]
		return
	var part := de2.col_index[node]
	if part < 0 or part >= de2.part_tree_root.size():
		return
	var root := de2.part_tree_root[part]
	if root < 0:
		return
	var k := de2.col_first[root]
	while k >= 0:
		_narrow(k, pos, part)
		k = de2.col_next[k]


func _narrow(node: int, pos: Vector3, part: int) -> void:
	if _max_dist_sq < _outside_sq(node, pos):
		return
	var c := de2.col_first[node]
	if c >= 0:
		while c >= 0:
			_narrow(c, pos, part)
			c = de2.col_next[c]
		return
	var tri := de2.col_index[node]
	if tri < 0 or tri >= tri_normals[part].size():
		return
	found_part.append(part)
	found_tri.append(tri)
	found_node.append(node)
	found_normal.append(tri_normals[part][tri])
	found_distance.append(0.0)
	found_far.append(0)


# --- narrow phase --------------------------------------------------------

## Tests a sphere against the gathered triangles. Returns the index (into
## found_*) of the deepest hit, or -1. `out_dist[0]` receives its distance.
## Also fills sphere_hits with every penetrated triangle.
func collide_sphere(center: Vector3, radius: float, tol: float,
		avg_pos: Vector3, avg_len: float, out_dist: Array) -> int:
	sphere_hits.clear()
	var min_dist := tol
	var best := -1
	for q in found_part.size():
		if found_far[q] != 0 or _outside_average(avg_pos, avg_len, q):
			continue
		var res := _collide(center, radius, q, tol if min_dist > 0.0 else 0.0)
		if res < 0.0:
			found_distance[q] = res
			sphere_hits.append(q)
		if _abs_less(res, min_dist):
			min_dist = res
			best = q
	out_dist[0] = min_dist
	return best


func _outside_average(avg_pos: Vector3, avg_len: float, q: int) -> bool:
	var node := found_node[q]
	var mx := de2.col_max[node] - avg_pos + Vector3.ONE * avg_len
	var mn := avg_pos - de2.col_min[node] + Vector3.ONE * avg_len
	return mn.x < 0.0 or mn.y < 0.0 or mn.z < 0.0 or mx.x < 0.0 or mx.y < 0.0 or mx.z < 0.0


static func _abs_less(found: float, tol: float) -> bool:
	if tol >= 0.0:
		return found < tol
	return found < 0.0 and found > tol


## Corners of a gathered triangle as the original names them: A=v0, C=v1, B=v2.
func corners(q: int) -> Array[Vector3]:
	var tris: PackedInt32Array = de2.parts[found_part[q]].tris
	var t := found_tri[q] * 8
	return [de2.vertices[tris[t]], de2.vertices[tris[t + 2]], de2.vertices[tris[t + 1]]]  # A, B, C


func corner_uvs(q: int) -> Array[Vector2]:
	var tris: PackedInt32Array = de2.parts[found_part[q]].tris
	var t := found_tri[q] * 8
	return [_uv(tris[t + 3]), _uv(tris[t + 5]), _uv(tris[t + 4])]  # A, B, C


func _uv(i: int) -> Vector2:
	return de2.uvs[i] if i < de2.uvs.size() else Vector2.ZERO


func _collide(sp: Vector3, radius: float, q: int, _tol: float) -> float:
	var res := NO_HIT
	var abc := corners(q)
	var pa: Vector3 = abc[0]
	var pb: Vector3 = abc[1]
	var pc: Vector3 = abc[2]
	var n := found_normal[q]
	var d_a := (sp - pa).dot(n)
	if d_a > radius:
		return res
	var an := n.abs()
	var dp := sp - d_a * n

	var p1: float; var p11: float; var p111: float; var p1111: float
	var p2: float; var p222: float; var p2222: float
	var p3: float; var p33: float; var p333: float; var p33_1: float; var p3333: float

	if an.x > an.y and an.x > an.z:
		if n.x >= 0.0:
			p1 = dp.y - pb.y; p11 = pc.z - pb.z; p111 = dp.z - pb.z; p1111 = pc.y - pb.y
			p2 = dp.z - pc.z; p222 = dp.y - pc.y; p2222 = pa.z - pc.z
			p3 = dp.y - pa.y; p33 = dp.z - pa.z; p333 = pa.y - pc.y; p33_1 = pb.z - pa.z; p3333 = pb.y - pa.y
		else:
			p1 = dp.z - pb.z; p11 = pc.y - pb.y; p111 = dp.y - pb.y; p1111 = pc.z - pb.z
			p2 = dp.y - pc.y; p222 = dp.z - pc.z; p2222 = pa.y - pc.y
			p3 = dp.z - pa.z; p33 = dp.y - pa.y; p333 = pa.z - pc.z; p33_1 = pb.y - pa.y; p3333 = pb.z - pa.z
	elif an.y <= an.z:
		if n.z <= 0.0:
			p1 = dp.y - pb.y; p11 = pc.x - pb.x; p111 = dp.x - pb.x; p1111 = pc.y - pb.y
			p2 = dp.x - pc.x; p222 = dp.y - pc.y; p2222 = pa.x - pc.x
			p3 = dp.y - pa.y; p33 = dp.x - pa.x; p333 = pa.y - pc.y; p33_1 = pb.x - pa.x; p3333 = pb.y - pa.y
		else:
			p1 = dp.x - pb.x; p11 = pc.y - pb.y; p111 = dp.y - pb.y; p1111 = pc.x - pb.x
			p2 = dp.y - pc.y; p222 = dp.x - pc.x; p2222 = pa.y - pc.y
			p3 = dp.x - pa.x; p33 = dp.y - pa.y; p333 = pa.x - pc.x; p33_1 = pb.y - pa.y; p3333 = pb.x - pa.x
	else:
		if n.y <= 0.0:
			p1 = dp.x - pb.x; p11 = pc.z - pb.z; p111 = dp.z - pb.z; p1111 = pc.x - pb.x
			p2 = dp.z - pc.z; p222 = dp.x - pc.x; p2222 = pa.z - pc.z
			p3 = dp.x - pa.x; p33 = dp.z - pa.z; p333 = pa.x - pc.x; p33_1 = pb.z - pa.z; p3333 = pb.x - pa.x
		else:
			p1 = dp.z - pb.z; p11 = pc.x - pb.x; p111 = dp.x - pb.x; p1111 = pc.z - pb.z
			p2 = dp.x - pc.x; p222 = dp.z - pc.z; p2222 = pa.x - pc.x
			p3 = dp.z - pa.z; p33 = dp.x - pa.x; p333 = pa.z - pc.z; p33_1 = pb.x - pa.x; p3333 = pb.z - pa.z

	var p22 := -p333
	var flags := 0
	if p3 * p33_1 + p33 * -p3333 <= 0.0: flags |= 1
	if p1 * p11 + p111 * -p1111 <= 0.0: flags |= 2
	if p2 * p22 + p222 * p2222 <= 0.0: flags |= 4

	var r2 := radius * radius
	var dot := 0.0
	match flags:
		1: dot = (dp - pc).length_squared()
		2: dot = (dp - pa).length_squared()
		3: dot = _seg_dist_sq(dp, pc, pa)
		4: dot = (dp - pb).length_squared()
		5: dot = _seg_dist_sq(dp, pb, pc)
		6: dot = _seg_dist_sq(dp, pa, pb)
		7: return d_a - radius
		_: return res
	if dot < r2:
		res = d_a - sqrt(r2 - dot)
	return res


static func _seg_dist_sq(p: Vector3, a: Vector3, b: Vector3) -> float:
	var d := p - a
	var e := b - a
	var k := d.dot(e)
	return d.length_squared() - k * k / e.length_squared()


# --- surface type --------------------------------------------------------

## Terrain type (0-15) under a point on gathered triangle q, or -1.
func terrain_type_at(q: int, point: Vector3) -> int:
	var tris: PackedInt32Array = de2.parts[found_part[q]].tris
	var tex_index := tris[found_tri[q] * 8 + 7]
	var map_name := de2.terrain_names[tex_index] if tex_index < de2.terrain_names.size() else ""
	var m: Dictionary = terrain_maps.get(map_name, {})
	if m.is_empty():
		return -1
	var abc := corners(q)
	var uv := corner_uvs(q)
	var tc := find_tex_coordinates(found_normal[q], point, abc[0], abc[1], abc[2], uv[0], uv[1], uv[2])
	var fx: float = (m.w - 1.0) * tc.x
	var fy: float = (m.h - 1.0) * tc.y
	var px := int(fx + 0.5) if fx - floorf(fx) > 0.5 else int(fx)
	var py := int(fy + 0.5) if fy - floorf(fy) > 0.5 else int(fy)
	px = clampi(px, 0, m.w - 1)
	py = clampi(py, 0, m.h - 1)
	return clampi((m.px as PackedByteArray)[py * m.w + px], 0, 15)


## Texture coordinates of `point` on triangle ABC (original routine 4617C0).
static func find_tex_coordinates(n: Vector3, point: Vector3, pa: Vector3, pb: Vector3, pc: Vector3,
		ta: Vector2, tb: Vector2, tc: Vector2) -> Vector2:
	var dot_p := -(point.dot(n) - pa.dot(n))
	var proj := dot_p * Vector2(n.x, n.z) + Vector2(point.x, point.z)
	var an := n.abs()
	var sw := 0
	if an.x <= an.y:
		sw = 2 if an.y <= an.z else 1
	else:
		sw = 1 if an.x <= an.z else 0
	var va: float; var vb: float; var vc: float; var vd: float; var ve: float; var vf: float
	if sw == 0:
		va = pa.y; vb = pc.z; vc = pa.z; vd = pb.z; ve = pc.y; vf = pb.y
	elif sw == 1:
		va = pa.x; vb = pc.z; vc = pa.z; vd = pb.z; ve = pc.x; vf = pb.x
	else:
		va = pa.x; vb = pc.y; vc = pa.y; vd = pb.y; ve = pc.x; vf = pb.x
	var d_dc := vd - vc
	var d_ea := ve - va
	var d_bc := vb - vc
	var d_fa := vf - va
	var denom := d_fa * d_bc - d_dc * d_ea
	if denom == 0.0:
		denom = 1.0
	var w := 1.0 / denom
	var dpj := proj - Vector2(va, vc)
	var dpw := dpj * Vector2(d_bc, d_fa)
	var cx := (dpw.x - dpj.y * d_ea) * w
	var cy := (dpw.y - dpj.x * d_dc) * w
	var res := (tc - ta) * cy + (tb - ta) * cx + ta
	res.x = _wrap01(res.x)
	res.y = _wrap01(res.y)
	return res


static func _wrap01(v: float) -> float:
	if v < 0.0:
		return (v - (ceilf(v))) + 1.0
	if v > 1.0:
		return v - floorf(v)
	return v


func _load_terrain_table(archive: PFArchive, path: String) -> void:
	terrains.clear()
	for i in 16:
		terrains.append({"velocity_index": i, "roll": 0.0, "long": 1.0, "lat": 1.0,
			"combined": 1.0, "param": 0.0, "param2": 0.0, "sound1": 0, "sound2": 0, "sound3": 1})
	var text := archive.read_file(path).get_string_from_ascii()
	var lines := text.split("\n")
	# Lines 0-3: dominance order and sound indices. Lines 4-19: surfaces.
	# Sound indices per surface: 1 rolling/skid loop, 2 crash, 3 (0 = use
	# the generic rolling sound instead of the surface loop).
	for k in 3:
		if 1 + k >= lines.size():
			break
		var nums := lines[1 + k].strip_edges().split(" ", false)
		for i in mini(16, nums.size()):
			terrains[i]["sound%d" % (k + 1)] = nums[i].to_int()
	for i in 16:
		if 4 + i >= lines.size():
			break
		var nums := lines[4 + i].strip_edges().replace(";", ",").split(",", false)
		if nums.size() < 6:
			continue
		var t: Dictionary = terrains[i]
		t.roll = nums[0].to_float()
		t.long = nums[1].to_float()
		t.lat = nums[2].to_float()
		t.combined = nums[3].to_float()
		t.param = nums[4].to_float()
		t.param2 = nums[5].to_float()


## .tra terrain maps: u32 version (0), u32 height, u32 width, then 4 bits per
## pixel. Like the reference, each pixel takes the low nibble of its byte.
static func _load_terrain_map(b: PackedByteArray) -> Dictionary:
	if b.size() < 12 or b.decode_u32(0) != 0:
		return {}
	var h := b.decode_u32(4)
	var w := b.decode_u32(8)
	if h > 512 or w > 512 or h == 0 or w == 0 or b.size() < 12 + h * w / 2:
		return {}
	var px := PackedByteArray()
	px.resize(w * h)
	for y in h:
		for x in w:
			px[y * w + x] = b[12 + y * (w / 2) + x / 2] & 0xF
	return {"w": w, "h": h, "px": px}
