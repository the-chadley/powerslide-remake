class_name StartGrid
extends RefCounted
## Reads a track's starting positions from data/tracks/<folder>/record/carN.phy.
##
## Layout, from PHYLoader in dm999/powerslideremake (MIT):
##   u32            unknown
##   f32[3] x 3     car's local X, Y, Z axes in world space (left-handed)
##   f32[3]         position
##   f32[3] x 4     initial angular / linear impulses and increments
##   f32, f32, u32  unknown, unknown, gear
##   4 x (f32[3], f32[2]) per-wheel suspension state, front left first

const MAX_SLOTS := 12


## Returns up to 12 Transform3D in Godot space; slot 0 is pole position.
static func load(archive: PFArchive, track_folder: String) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for slot in load_raw(archive, track_folder):
		var r: Basis = slot.rot
		out.append(Transform3D(Coords.basis_from_axes(r.x, r.y, r.z), Coords.position(slot.pos)))
	return out


## Start records in the game's own (left-handed) space:
## {"pos": Vector3, "rot": Basis (columns = car X, Y, Z axes),
##  "suspension": Array[Vector3] per wheel (height, steering, wheel speed),
##  in physics wheel order rear right, rear left, front right, front left}.
static func load_raw(archive: PFArchive, track_folder: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in MAX_SLOTS:
		var b := archive.read_file("data/tracks/%s/record/car%d.phy" % [track_folder, i])
		if b.size() < 192:
			break
		var v := func(off: int) -> Vector3:
			return Vector3(b.decode_float(off), b.decode_float(off + 4), b.decode_float(off + 8))
		var rot := Basis(v.call(4), v.call(16), v.call(28)).orthonormalized()
		var susp: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		for w in 4:
			susp[3 - w] = v.call(112 + w * 20)
		out.append({"pos": v.call(40), "rot": rot, "suspension": susp})
	return out
