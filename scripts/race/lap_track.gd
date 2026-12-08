class_name LapTrack
extends RefCounted
## The track's lap line from data/tracks/<folder>/graphst/laptrack.lpf: a loop
## of points with a "weight" (how far round the lap, 0 to 1) and checkpoint
## flags. Cars are placed on it to count laps and rank the field.
##
## Port of LLTLoader from dm999/powerslideremake (MIT). File layout:
##   u32 flag (0 or 1), "LLTINFO\0", u32 checkpoint count, u32 extra (flag 1),
##   u32 count3, u32 point count, then 40 bytes per point:
##   u32 is_checkpoint, f32 x, y, z, f32 weight, u32 next, u32 prev, f32 dir xyz.
## Positions stay in the game's own (left-handed) space, like the physics.
## Point 0 is the start/finish line; the rest are put in weight order, as in
## the reference. On Luge only point 133 counts as a checkpoint and the lap
## starts at point 1, as in the reference.

var positions := PackedVector3Array()
var weights := PackedFloat32Array()
var checkpoints: Array[bool] = []
var is_luge := false
## Segment q runs from positions[q] to positions[q + 1] (the last wraps to 0).
var seg_len := PackedFloat32Array()


static func load(archive: PFArchive, folder: String) -> LapTrack:
	var b := archive.read_file("data/tracks/%s/graphst/laptrack.lpf" % folder)
	if b.size() < 32:
		return null
	var flag := b.decode_u32(0)
	if flag > 1 or b.slice(4, 11).get_string_from_ascii() != "LLTINFO":
		return null
	var o := 16
	if flag >= 1:
		o += 4
	o += 4   # count3
	var count := b.decode_u32(o)
	o += 4
	if count < 3 or o + count * 40 > b.size():
		return null
	var pts: Array[Dictionary] = []
	for q in count:
		var p := o + q * 40
		pts.append({
			"check": b.decode_u32(p) == 1,
			"pos": Vector3(b.decode_float(p + 4), b.decode_float(p + 8), b.decode_float(p + 12)),
			"weight": b.decode_float(p + 16),
		})
	var first: Dictionary = pts[0]
	var rest := pts.slice(1)
	rest.sort_custom(func(a: Dictionary, c: Dictionary) -> bool: return a.weight < c.weight)
	var t := LapTrack.new()
	t.is_luge = folder.to_lower() == "luge"
	for p: Dictionary in [first] + rest:
		t.positions.append(p.pos)
		t.weights.append(p.weight)
		t.checkpoints.append(p.check)
	if t.is_luge and count > 133:
		for q in t.checkpoints.size():
			t.checkpoints[q] = q == 133
	for q in count:
		t.seg_len.append(t.positions[q].distance_to(t.positions[(q + 1) % count]))
	return t


func size() -> int:
	return positions.size()


## Closest point on segment q to p.
func project(q: int, p: Vector3) -> Vector3:
	var a := positions[q]
	var c := positions[(q + 1) % positions.size()]
	var d := c - a
	var length := d.length()
	if length < 0.0001:
		return a
	d /= length
	return a + d * clampf((p - a).dot(d), 0.0, length)
