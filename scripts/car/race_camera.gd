class_name RaceCamera
extends RefCounted
## The original game's four driving views: the bumper (in-car) view and three
## chase views at different heights and distances, with the original's lag
## and its pull-in when the track gets between camera and car.
## Port of CameraMan from dm999/powerslideremake (MIT). Works in the game's
## left-handed space at the physics rate; the caller converts for display.

enum View { BUMPER, CHASE_LOW, CHASE_MID, CHASE_CLOSE }
const VIEW_NAMES := ["Bumper", "Chase low", "Chase", "Chase close"]
## The original starts on the middle chase view (ChassisB).
const DEFAULT_VIEW := View.CHASE_MID
const CAM_STEP := 7.0

var view: View = DEFAULT_VIEW
## Camera pose (left-handed): position and axes (x right, y up, z forward).
var pos := Vector3.ZERO
var rot_x := Vector3.RIGHT
var rot_y := Vector3.UP
var rot_z := Vector3.BACK

## Casts a ray from a to b (left-handed); returns the hit point or null.
var raycast: Callable

var _switched := true
var _base := Vector2.ZERO
var _p2 := Vector2.ZERO
var _p3 := Vector3.ZERO
var _offset := Vector3.ZERO
var _dist := 0.0
var _angle := 0.0
var _flat_z := Vector3.ZERO
var _flat_z_y := 0.0
var _shift := Vector3.ZERO


func set_view(v: View) -> void:
	view = v
	_switched = true


func next_view() -> void:
	set_view(((view + 1) % 4) as View)


## Snap to the car next update instead of easing (after a restart).
func reset() -> void:
	_switched = true


func update(car: PhysicsVehicle) -> void:
	var rx := car.rot.x
	var ry := car.rot.y
	var rz := car.rot.z
	var cog := car.cog_global

	if view == View.BUMPER:
		pos = cog + car.rot * car.setup.cockpit
		rot_x = rx
		rot_y = ry
		rot_z = rz
		_switched = true
		return

	if _switched:
		_recalc(car.setup)
		_flat_z = Vector3(rz.x, 0.0, rz.z)
	else:
		var shift := (cog - _shift).normalized()
		var diff := maxf(absf(acos(clampf(_flat_z_y, -1.0, 1.0)) - acos(clampf(rz.y, -1.0, 1.0))), 0.01)
		diff = 1.0 + diff * 100.0
		_flat_z.x = shift.x + _p3.z * rz.x * 2.0 / diff
		_flat_z.z = shift.z + _p3.z * rz.z * 2.0 / diff
	if _flat_z.x != 0.0 or _flat_z.z != 0.0:
		_flat_z.y = 0.0
		_flat_z = _flat_z.normalized()
	else:
		_flat_z = Vector3.RIGHT
	_flat_z_y = rz.y
	_shift = cog - _flat_z * 50.0

	# Aim from a point above the car's core towards where the camera wants
	# to be, behind and above; stop short if the track is in the way.
	var behind := cog - _flat_z * _p2.y
	var off := rx * _offset.x + ry * _offset.y + rz * _offset.z
	var from := cog + off
	var dir := (behind + Vector3(0.0, _p2.x, 0.0) - from).normalized()
	var target := from + dir * _dist
	if raycast.is_valid():
		var hit = raycast.call(from, from + dir * (_dist + CAM_STEP))
		if hit != null:
			target = hit - (hit - from).normalized() * CAM_STEP

	var look := (cog - target).normalized()
	var pitch_axis := Vector3(look.z, 0.0, -look.x).normalized()
	look = PhysicsVehicle._rotate_axis(look, pitch_axis, _angle).normalized()
	var up := Vector3(-look.z, 0.0, look.x).normalized().cross(look)

	if _switched:
		_switched = false
		pos = target
		rot_y = up
		rot_z = look
	else:
		pos += (target - pos) * _p3.x
		rot_y += (up - rot_y) * _p3.y
		rot_z = (rot_z + (look - rot_z) * _p3.y).normalized()
	rot_x = rot_y.cross(rot_z).normalized()
	rot_y = rot_z.cross(rot_x).normalized()


func _recalc(s: VehicleSetup) -> void:
	match view:
		View.CHASE_LOW:
			_base = Vector2(18.5, 10.0)
			_p2 = Vector2(6.0, 26.5)
			_p3 = Vector3(0.6, 0.8, 0.714286)
		View.CHASE_MID:
			_base = Vector2(15.5, 10.0)
			_p2 = Vector2(10.0, 26.5)
			_p3 = Vector3(0.6, 0.8, 0.714286)
		_:
			_base = Vector2(10.6, 0.0)
			_p2 = Vector2(10.5, 19.0)
			_p3 = Vector3(0.6, 0.9, 0.909091)
	_offset = s.core_base - s.cog
	_dist = Vector3(_offset.x, _p2.x - _offset.y, -_p2.y - _offset.z).length()
	_angle = atan2(_base.x - _p2.x, _base.y + _p2.y) + atan2(_p2.x, _p2.y)
