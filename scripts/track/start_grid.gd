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
##   4 x (f32[3], f32[2]) per-wheel suspension state

const MAX_SLOTS := 12


## Returns up to 12 Transform3D in Godot space; slot 0 is pole position.
static func load(archive: PFArchive, track_folder: String) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in MAX_SLOTS:
		var b := archive.read_file("data/tracks/%s/record/car%d.phy" % [track_folder, i])
		if b.size() < 52:
			break
		var f := func(idx: int) -> float: return b.decode_float(4 + idx * 4)
		var x := Vector3(f.call(0), f.call(1), f.call(2))
		var y := Vector3(f.call(3), f.call(4), f.call(5))
		var z := Vector3(f.call(6), f.call(7), f.call(8))
		var pos := Vector3(f.call(9), f.call(10), f.call(11))
		out.append(Transform3D(Coords.basis_from_axes(x, y, z).orthonormalized(), Coords.position(pos)))
	return out
