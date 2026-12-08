class_name AIDriverData
extends RefCounted
## One AI driver's brain and racing line for a track, from
## data/tracks/<folder>/ai/<difficulty>/slotN (a small neural network) and
## recN (the racing line plus tuning). Port of AILoader from
## dm999/powerslideremake (MIT). Everything is in the game's left-handed space.

const DIFFICULTY_FOLDERS := {
	"easy": "chareasy", "medium": "charmedium", "hard": "charhard", "insane": "charinsane",
}

# Network: rows of 39 floats (column 0 is the row's live value), activation
# tables of 31 floats, and for each row which 5 inputs and which activation it uses.
var slot_matrix: Array[PackedFloat64Array] = []
var activation: Array[PackedFloat64Array] = []
var remapper: Array[PackedInt32Array] = []
var multiplier := Vector3.ZERO

# Racing line.
var line_pos := PackedVector3Array()
var line_tangent := PackedVector3Array()
var line_magic := PackedVector3Array()

var hack_type := 0
var acceleration_coeff := 1.0
var velocity_scale := 1.0
var traction_coeff := 1.0
var impulse_scale := 1.0
var hack1 := 0.0
var hack2 := 0.0
var hack_multiplier := 0.0


static func load(archive: PFArchive, track_folder: String, difficulty: String, slot: int) -> AIDriverData:
	var dir := "data/tracks/%s/ai/%s/" % [track_folder, DIFFICULTY_FOLDERS.get(difficulty, "charmedium")]
	var slot_bytes := archive.read_file(dir + "slot%d" % slot)
	var rec_bytes := archive.read_file(dir + "rec%d" % slot)
	if slot_bytes.is_empty() or rec_bytes.is_empty():
		return null
	var d := AIDriverData.new()
	d._read_slot(slot_bytes)
	d._read_rec(rec_bytes)
	if d.line_pos.size() < 4 or d.slot_matrix.size() < 21:
		return null
	return d


func _read_slot(b: PackedByteArray) -> void:
	var rows := b.decode_u32(8)
	var o := 32
	for q in rows:
		var row := PackedFloat64Array()
		row.resize(39)
		for i in 39:
			row[i] = b.decode_float(o + i * 4)
		o += 39 * 4
		row[0] += randf_range(-1.0, 1.0)
		slot_matrix.append(row)
	for q in 5:
		var a := PackedFloat64Array()
		a.resize(31)
		for i in 31:
			a[i] = b.decode_float(o + i * 4)
		o += 31 * 4
		activation.append(a)
	o += (2 * 48 + 5 * 12 + 3 * 3 + 1) * 4   # unused blocks
	multiplier = Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))
	o += 12
	for q in rows:
		var r := PackedInt32Array()
		r.resize(6)
		for i in 6:
			r[i] = b.decode_u32(o + i * 4)
		o += 24
		remapper.append(r)


func _read_rec(b: PackedByteArray) -> void:
	hack_type = b.decode_s32(4)
	acceleration_coeff = b.decode_float(8)
	velocity_scale = b.decode_float(12)
	traction_coeff = b.decode_float(16)
	impulse_scale = b.decode_float(20)
	hack1 = b.decode_float(24)
	hack2 = b.decode_float(28)
	hack_multiplier = b.decode_float(32)
	var o := 36
	var more := b.decode_u32(o)
	o += 4
	while more != 0 and o + 4 <= b.size():
		var count := b.decode_u32(o)
		o += 4
		for q in count:
			var v := func(k: int) -> Vector3:
				return Vector3(b.decode_float(o + k * 4), b.decode_float(o + k * 4 + 4), b.decode_float(o + k * 4 + 8))
			line_pos.append(v.call(0))
			line_tangent.append(v.call(3))
			line_magic.append(v.call(6))
			o += 36
		if o + 4 > b.size():
			break
		more = b.decode_u32(o)
		o += 4
