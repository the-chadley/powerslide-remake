class_name VehicleSetup
extends RefCounted
## A car's tuning, read from the game's settings exactly as the original does
## (port of the InitialVehicleSetup loading in PSBaseCar, dm999/powerslideremake,
## MIT). Values are looked up in the car's own params.str/graphs.str, then the
## track's, then the global defaults. All vectors are in the game's
## left-handed car space.
##
## Wheel order everywhere: 0 rear right, 1 rear left, 2 front right, 3 front left.

const WHEELS := 4

var collision_radius := 0.0
var cog := Vector3.ZERO           # from car origin to centre of gravity (negated "centre of gravity")
var core_base := Vector3.ZERO
var cockpit := Vector3.ZERO
var wheel_connection: Array[Vector3] = []   # per wheel, relative to car origin
var wheel_radius := PackedFloat64Array()
var roof_pos: Array[Vector3] = []
var roof_radius := PackedFloat64Array()
var body_radius := 0.0
var body_base := Vector3.ZERO

var air_density_translation := 0.0
var air_density_rot := 0.0
var mass := 1.0
var inv_mass := 1.0
var moment_of_inertia := Vector3.ONE
var gravity := 0.03

var idle_revs_start := 1000.0
var idle_revs_end := 1500.0
var gear_ratio_main := 0.02
var gear_ratio := PackedFloat64Array()
var change_up := PackedFloat64Array()
var change_down := PackedFloat64Array()

var max_travel := 1.4
var front_suspension := 1.0
var rising_damp := 1.0
var front_brake := 1.0
var back_brake := 1.0
var velocity_scale := 1.0
var transmission_drag := 0.0
var diff_slip := 0.0
var front_wheel_drive := 0.0
var acceleration_factor := 0.0
var turn_finish := 0.5
var high_front_traction := 1.0
var low_front_traction := 1.0
var high_rear_traction := 1.0
var low_rear_traction := 1.0
var wheel_velocity_sub := 0.0
var oversteer := 1.0

var ug_dd: PSSpline
var ug_vv: PSSpline
var ug_ddv: PSSpline
var ug_vdv: PSSpline
var velocity_splines: Array[PSSpline] = []
var power: PSSpline
var suspension_traction: PSSpline
var steering: PSSpline
var collision_dd: PSSpline
var collision_vv: PSSpline
var collision_ddv: PSSpline
var collision_vdv: PSSpline

## Engine sound: pitch and volume against revs for the low, mid and high
## samples (graphs.str "frequency N" / "volume N", 11 points, one per 1000 rpm).
## Pitch points are already multiplied by their hscale, as the reference does.
var sound_pitch: Array[PackedFloat64Array] = []
var sound_volume: Array[PackedFloat64Array] = []

var _car: StrSettings
var _track: StrSettings
var _default: StrSettings
var _car_g: StrSettings
var _track_g: StrSettings
var _default_g: StrSettings


static func load(game: GameData, car_folder: String, track_section: String) -> VehicleSetup:
	var s := VehicleSetup.new()
	s._load(game, car_folder, track_section)
	return s


func _load(game: GameData, car_folder: String, track_section: String) -> void:
	var sub := game.settings.get_folder_name(track_section, "data subdirectory")
	_car = _str(game, "data/cars/%s/data/default/params.str" % car_folder)
	_track = _str(game, "data/cars/global/data/%s/params.str" % sub)
	_default = _str(game, "data/cars/global/data/default/params.str")
	_car_g = _str(game, "data/cars/%s/data/default/graphs.str" % car_folder)
	_track_g = _str(game, "data/cars/global/data/%s/graphs.str" % sub)
	_default_g = _str(game, "data/cars/global/data/default/graphs.str")
	var misc := _str(game, "data/misc/car_misc.str")

	collision_radius = _f("collision radius")
	cog = -_v3("centre of gravity")
	core_base = _v3("core base")
	cockpit = _v3("cockpit")

	# Wheels: positions are relative to the centre of gravity in the files.
	var back := _car.get_vector3("", "wheelbase back")
	var front := _car.get_vector3("", "wheelbase front")
	wheel_connection = [
		back + cog,
		Vector3(-back.x, back.y, back.z) + cog,
		front + cog,
		Vector3(-front.x, front.y, front.z) + cog,
	]
	var radii := _car.get_floats("", "wheel radii")
	var r_front := radii[0] if radii.size() > 0 else 2.0
	var r_back := radii[1] if radii.size() > 1 else 2.0
	wheel_radius = PackedFloat64Array([r_back, r_back, r_front, r_front])

	var roof_back := _car.get_vector3("", "roof back")
	var roof_front := _car.get_vector3("", "roof front")
	roof_pos = [roof_back, Vector3(-roof_back.x, roof_back.y, roof_back.z),
		roof_front, Vector3(-roof_front.x, roof_front.y, roof_front.z)]
	var rb := _car.get_float("", "roof back radius")
	var rf := _car.get_float("", "roof front radius")
	roof_radius = PackedFloat64Array([rb, rb, rf, rf])
	body_radius = _car.get_float("", "body radius")
	body_base = _car.get_vector3("", "body base 0")

	air_density_translation = _f("air density translation")
	air_density_rot = _f("air density rotation")
	mass = _f("mass")
	inv_mass = 1.0 / mass
	moment_of_inertia = _v3("moment of inertia")
	gravity = misc.get_float("", "gravity force", 0.03) if misc else 0.03

	idle_revs_start = _f("idle revs start")
	idle_revs_end = _f("idle revs end")
	gear_ratio_main = _f("gear rev ratio")
	gear_ratio = _arr("rev ratio")
	change_down = _arr("change down")
	change_up = _arr("change up")

	max_travel = _f("max travel")
	front_suspension = _f("front suspension")
	rising_damp = _f("rising damp")
	front_brake = _f("front brake")
	back_brake = _f("back brake")
	velocity_scale = _f("velocity scale")
	transmission_drag = _f("transmission drag")
	diff_slip = _f("diff slip")
	front_wheel_drive = _f("front wheel drive")
	acceleration_factor = _f("acceleration factor")
	turn_finish = _f("turn finish")
	high_front_traction = _f("high front traction")
	low_front_traction = _f("low front traction")
	high_rear_traction = _f("high rear traction")
	low_rear_traction = _f("low rear traction")
	wheel_velocity_sub = _f("wheel velocity sub")
	# Normal (not easy) difficulty, scaled by [drive options] oversteer.
	oversteer = 1.0 * game.settings.get_float("drive options", "oversteer", 1.0)

	ug_dd = _spline("wheel under ground d_d")
	ug_vv = _spline("wheel under ground v_v")
	ug_ddv = _spline("wheel under ground d_dv")
	ug_vdv = _spline("wheel under ground v_dv")
	velocity_splines.clear()
	for i in 16:
		velocity_splines.append(_spline("traction for velocity %d" % i))
	power = _spline("rev power")
	suspension_traction = _spline("suspension traction")
	steering = _spline("Steer")
	collision_dd = _spline("collision d_d")
	collision_vv = _spline("collision v_v")
	collision_ddv = _spline("collision d_dv")
	collision_vdv = _spline("collision v_dv")
	sound_pitch.clear()
	sound_volume.clear()
	for i in 3:
		var g := _pick("frequency %d" % i, true)
		var pts := g.get_floats("", "frequency %d" % i)
		var h := _pick("frequency %d hscale" % i, true).get_float("", "frequency %d hscale" % i, 1.0)
		for k in pts.size():
			pts[k] *= h
		sound_pitch.append(pts)
		sound_volume.append(_pick("volume %d" % i, true).get_floats("", "volume %d" % i))


func _str(game: GameData, path: String) -> StrSettings:
	var s := StrSettings.from_archive(game.store, path)
	return s if s else StrSettings.new()


func _pick(key: String, graphs := false) -> StrSettings:
	var chain := [_car_g, _track_g, _default_g] if graphs else [_car, _track, _default]
	for s: StrSettings in chain:
		if s.has_key("", key):
			return s
	return chain[2]


func _f(key: String) -> float:
	return _pick(key).get_float("", key)


func _v3(key: String) -> Vector3:
	return _pick(key).get_vector3("", key)


func _arr(key: String) -> PackedFloat64Array:
	return _pick(key).get_floats("", key)


func _spline(key: String) -> PSSpline:
	var g := _pick(key, true)
	return PSSpline.make(g.get_floats("", key),
		_pick(key + " hscale", true).get_float("", key + " hscale"),
		_pick(key + " vscale", true).get_float("", key + " vscale"))
