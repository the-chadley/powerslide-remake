class_name PartGraph
extends RefCounted
## The original's wheel particle settings for one track, read from the
## player's install: data/tracks/<track>/graphst/partgraph.txt.
##
## One block per terrain type (0-15, the same types as terrain.txt), laid out
## as dm999/powerslideremake (MIT) reads it in ParticlesLoader:
##   R1 G1 B1 R2 G2 B2      start and end colour, 0-255
##   index1, index2         (sprite numbers; not used here)
##   AGESTEP, DRAG, GRAVITY, C1, C2, C3, RANDMAX
##   [WIDTH]                only in some files; the line starts with W
##   ALPHA, SIZE
##   SKID s0 .. s10         how much comes off the wheel against slip, 0 to 1
##   two more lines
## A surface whose SKID values s1..s10 are all zero throws nothing up (in the
## original that is tarmac and the like).

const TYPES := 16
const SKID_POINTS := 11

## Per terrain type: {color_start, color_end, visible, skid (11 floats, scaled
## so the busiest surface on the track peaks at 1), and the raw numbers by
## name for later tuning: agestep, drag, gravity, alpha, size}.
var surfaces: Array[Dictionary] = []
## False when the track has no partgraph.txt (then nothing throws up dust).
var loaded := false


func _init() -> void:
	for i in TYPES:
		surfaces.append(_blank())


static func _blank() -> Dictionary:
	var skid := PackedFloat32Array()
	skid.resize(SKID_POINTS)
	return {"color_start": Color(0.5, 0.5, 0.5), "color_end": Color(0.5, 0.5, 0.5),
		"visible": false, "skid": skid, "agestep": 0.0, "drag": 0.0, "gravity": 0.0,
		"alpha": 0.0, "size": 0.0}


static func load_track(archive: PFArchive, track_folder: String) -> PartGraph:
	var path := "data/tracks/%s/graphst/partgraph.txt" % track_folder
	if archive == null or not archive.has_file(path):
		return PartGraph.new()
	return parse(archive.read_file(path).get_string_from_ascii())


static func parse(text: String) -> PartGraph:
	var g := PartGraph.new()
	var lines := text.replace("\r", "").split("\n")
	var at := 0
	var peak := 0.0
	for i in TYPES:
		if at >= lines.size():
			break
		var s: Dictionary = g.surfaces[i]
		var rgb := _numbers(lines[at])
		at += 1
		if rgb.size() >= 6:
			s.color_start = Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
			s.color_end = Color8(int(rgb[3]), int(rgb[4]), int(rgb[5]))
		at += 2   # index1, index2
		s.agestep = _first(lines, at)
		s.drag = _first(lines, at + 1)
		s.gravity = _first(lines, at + 2)
		at += 7   # AGESTEP DRAG GRAVITY C1 C2 C3 RANDMAX
		if at < lines.size() and lines[at].strip_edges().to_upper().begins_with("W"):
			at += 1   # WIDTH
		s.alpha = _first(lines, at)
		s.size = _first(lines, at + 1)
		at += 2
		var skid := PackedFloat32Array()
		skid.resize(SKID_POINTS)
		if at < lines.size():
			var nums := _numbers(lines[at])
			for k in mini(SKID_POINTS, nums.size()):
				skid[k] = maxf(nums[k], 0.0)
		at += 3   # SKID and the two lines after it
		s.visible = false
		for k in range(1, SKID_POINTS):
			if skid[k] != 0.0:
				s.visible = true
			peak = maxf(peak, skid[k])
		s.skid = skid
		g.loaded = true
	if peak > 0.0:
		for s in g.surfaces:
			var skid: PackedFloat32Array = s.skid
			for k in SKID_POINTS:
				skid[k] = minf(skid[k] / peak, 1.0)
			s.skid = skid
	return g


## How much a wheel on this terrain throws up at this slip (both 0 to 1).
func amount(terrain_type: int, slip: float) -> float:
	if terrain_type < 0 or terrain_type >= surfaces.size():
		return 0.0
	var s: Dictionary = surfaces[terrain_type]
	if not s.visible:
		return 0.0
	var skid: PackedFloat32Array = s.skid
	var f := clampf(slip, 0.0, 1.0) * (SKID_POINTS - 1)
	var k := mini(int(f), SKID_POINTS - 2)
	return lerpf(skid[k], skid[k + 1], f - k)


## A terrain type's settings; an unknown type (-1) throws nothing up.
func surface(terrain_type: int) -> Dictionary:
	if terrain_type < 0 or terrain_type >= surfaces.size():
		return _blank()
	return surfaces[terrain_type]


## The numbers on a line, skipping any words (labels such as "SKID").
static func _numbers(line: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for tok in line.strip_edges().replace("\t", " ").replace(",", " ").split(" ", false):
		if tok.is_valid_float() or tok.is_valid_int():
			out.append(tok.to_float())
	return out


static func _first(lines: PackedStringArray, i: int) -> float:
	if i < 0 or i >= lines.size():
		return 0.0
	var n := _numbers(lines[i])
	return n[0] if n.size() > 0 else 0.0
