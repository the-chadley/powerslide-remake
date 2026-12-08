class_name Coords
extends RefCounted
## Converts the original game's left-handed coordinates to Godot's
## right-handed ones by mirroring Z. Mesh triangles also need their winding
## reversed (see TrackBuilder.build_mesh).


static func position(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)


## Converts a rotation whose columns are the object's local X, Y, Z axes in
## the game's world space. Mirroring both sides (S * R * S, S = diag(1,1,-1))
## keeps it a proper rotation.
static func basis_from_axes(x_axis: Vector3, y_axis: Vector3, z_axis: Vector3) -> Basis:
	return Basis(position(x_axis), position(y_axis), -position(z_axis))
