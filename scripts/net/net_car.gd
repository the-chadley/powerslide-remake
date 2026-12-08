class_name NetCar
extends RefCounted
## A car driven on another machine, as this machine sees it: the states that
## arrive (about 30 a second) are kept in a short buffer and the car is shown
## a little in the past (DELAY steps), blended between the two states either
## side, which hides network jitter. If nothing new has come for a moment it
## carries on in a straight line for up to EXTRAPOLATE steps, then waits.
##
## A state is one PackedFloat32Array (see pack): position, the three axes,
## centre-of-gravity sway, momentum, speed, revs, gear, front-wheel steering,
## and each wheel's spin and suspension.
##
## Clocks: every machine counts physics steps from the green light
## (PhysicsWorld.after_start), and states carry the sender's count. The
## offset between the sender's count and ours is taken from the freshest
## state seen (packets only ever arrive late), easing back slowly so a
## single fast packet doesn't stick.

const DELAY := 6              # steps behind the newest state (100 ms)
const EXTRAPOLATE := 15       # steps to coast on with no new state
const KEEP := 40              # states kept
const SIZE := 30

var vehicle: PhysicsVehicle
var _steps: PackedInt32Array = []
var _states: Array[PackedFloat32Array] = []
var _offset := 0.0
var _has_offset := false
## Local step count when the last state arrived (to notice a dropped car).
var last_heard := 0


func _init(v: PhysicsVehicle) -> void:
	vehicle = v
	v.remote = true


static func pack(v: PhysicsVehicle) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(SIZE)
	var k := 0
	for vec: Vector3 in [v.pos, v.rot.x, v.rot.y, v.rot.z, v.cog_shift, v.impulse_linear]:
		a[k] = vec.x
		a[k + 1] = vec.y
		a[k + 2] = vec.z
		k += 3
	a[18] = v.velocity_mod
	a[19] = v.engine.rpm
	a[20] = v.engine.gear
	a[21] = v.w_steering[2]
	for q in 4:
		a[22 + q] = v.w_spin[q]
		a[26 + q] = v.w_susp_height[q]
	return a


## A state from the network: step is the sender's count, now ours.
func push(step: int, state: PackedFloat32Array, now: int) -> void:
	if state.size() != SIZE:
		return
	last_heard = now
	var o := float(step - now)
	if not _has_offset or o > _offset:
		_offset = o
		_has_offset = true
	# In order; a late duplicate or an old one is dropped.
	var at := _steps.size()
	while at > 0 and _steps[at - 1] > step:
		at -= 1
	if at > 0 and _steps[at - 1] == step:
		return
	_steps.insert(at, step)
	_states.insert(at, state)
	while _steps.size() > KEEP:
		_steps.remove_at(0)
		_states.remove_at(0)


## Pose the car for our step count now.
func apply(now: int) -> void:
	if _states.is_empty():
		return
	_offset -= 0.002   # ease back towards the slowest recent delivery
	var t := now + _offset - DELAY
	var n := _steps.size()
	var s: PackedFloat32Array
	if t <= _steps[0]:
		s = _states[0]
	elif t >= _steps[n - 1]:
		s = _states[n - 1]
		if n >= 2:
			var span := float(_steps[n - 1] - _steps[n - 2])
			var ahead := minf(t - _steps[n - 1], EXTRAPOLATE)
			if span > 0.0 and ahead > 0.0:
				s = _blend(_states[n - 2], _states[n - 1], 1.0 + ahead / span)
	else:
		var i := 1
		while _steps[i] < t:
			i += 1
		s = _blend(_states[i - 1], _states[i], (t - _steps[i - 1]) / float(_steps[i] - _steps[i - 1]))
	_pose(s)


static func _blend(a: PackedFloat32Array, b: PackedFloat32Array, f: float) -> PackedFloat32Array:
	var out := a.duplicate()
	for k in SIZE:
		if k >= 22 and k < 26:
			out[k] = lerp_angle(a[k], b[k], f)
		elif k == 20:
			out[k] = b[k] if f >= 0.5 else a[k]
		else:
			out[k] = lerpf(a[k], b[k], f)
	return out


func _pose(s: PackedFloat32Array) -> void:
	var v := vehicle
	v.pos = Vector3(s[0], s[1], s[2])
	var x := Vector3(s[3], s[4], s[5])
	var y := Vector3(s[6], s[7], s[8])
	var z := Vector3(s[9], s[10], s[11]).normalized()
	# Blending bends the axes: straighten them, keeping the axes' handedness.
	y = (y - z * y.dot(z)).normalized()
	var side := y.cross(z)
	x = side if side.dot(x) >= 0.0 else -side
	v.rot = Basis(x, y, z)
	v.cog_shift = Vector3(s[12], s[13], s[14])
	v.impulse_linear = Vector3(s[15], s[16], s[17])
	v.velocity_mod = s[18]
	v.engine.rpm = s[19]
	v.engine.gear = int(s[20])
	v.w_steering[2] = s[21]
	v.w_steering[3] = s[21]
	for q in 4:
		v.w_spin[q] = s[22 + q]
		v.w_susp_height[q] = s[26 + q]
	v.cog_global = v.pos + v.cog_shift + v.rot * v.setup.cog
	v.race_started = true
