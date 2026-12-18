class_name RaceReplay
extends RefCounted
## Plays back a race logged from the 1998 game (tools/video/ps98/race_log.py):
## every car is posed where the original had it on each step, so a video of
## the remake matches the original frame for frame. The cars are remote (no
## physics of their own); speed, wheel spin and revs are worked out from how
## far each car moved, for the HUD, wheels and engine sound.
##
## The log is in the original's own coordinates, as the remake's physics is:
## per car the x axis, up, forward and position, 60 steps a second from the
## green light.

var cars := 0
var player := 0
var _frames: Array = []
var _first_tick := 1
var _vehicles: Array[PhysicsVehicle] = []
var _prev: Array[Vector3] = []


static func load_file(path: String) -> RaceReplay:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not d is Dictionary:
		return null
	var r := RaceReplay.new()
	r.cars = int(d.cars)
	r.player = int(d.get("player", r.cars - 1))
	r._frames = d.frames
	r._first_tick = int(d.get("first_tick", 1))
	return r


func attach(vehicles: Array[PhysicsVehicle]) -> void:
	_vehicles = vehicles
	_prev.clear()
	for v in vehicles:
		v.remote = true
		_prev.append(v.pos)


## Pose every car for this many steps after the green light.
func apply(after_start: int) -> void:
	if _frames.is_empty():
		return
	var i := clampi(after_start + 1 - _first_tick, 0, _frames.size() - 1)
	var f: Array = _frames[i]
	for k in mini(cars, _vehicles.size()):
		var o := k * 12
		var v := _vehicles[k]
		var x := Vector3(f[o], f[o + 1], f[o + 2])
		var y := Vector3(f[o + 3], f[o + 4], f[o + 5])
		var z := Vector3(f[o + 6], f[o + 7], f[o + 8])
		var p := Vector3(f[o + 9], f[o + 10], f[o + 11])
		var moved := p - _prev[k]
		_prev[k] = p
		v.pos = p
		v.rot = Basis(x, y, z)
		v.cog_shift = Vector3.ZERO
		var s := v.setup
		v.velocity_mod = maxf(moved.length() / s.velocity_scale, 0.0001)
		var ahead := moved.dot(z) / s.velocity_scale
		v.impulse_linear = moved / (s.velocity_scale * s.inv_mass)
		for q in 4:
			v.w_spin[q] = fmod(v.w_spin[q] + ahead * 1.27 / s.wheel_radius[q], TAU)
		if v.engine.gear <= 0:
			v.engine.gear = 1
		v.engine.process(ahead / s.inv_mass, 1.0)
		v.cog_global = v.pos + v.rot * s.cog
		v.race_started = true
