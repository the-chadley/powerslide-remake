class_name PhysicsVehicle
extends RefCounted
## The original game's car physics: one rigid body driven by impulses from
## four sphere wheels on spring/damper splines, four roof spheres and a body
## sphere, with tyre grip from per-surface traction curves.
##
## Port of PhysicsVehicle, PhysicsWheels, PhysicsRoofs and PhysicsBody from
## dm999/powerslideremake (MIT, (c) 2024 Dmitry Polubotko), which in turn
## reproduces the 1998 executable's routines. Runs at a fixed 60 steps per
## second. All state is in the game's left-handed world space; convert with
## Coords only for display.
##
## Wheel order: 0 rear right, 1 rear left, 2 front right, 3 front left.

const W := 4
const SHIFT_VALUES := 6

var setup: VehicleSetup
var track: TrackCollision
var engine: CarEngine

# Pose (left-handed). rot's columns are the car's X (right), Y (up), Z (forward).
var pos := Vector3.ZERO
var rot := Basis.IDENTITY
var start_pos := Vector3.ZERO
var start_rot := Basis.IDENTITY
var start_suspension: Array[Vector3] = []

var impulse_linear := Vector3.ZERO
var impulse_linear_inc := Vector3.ZERO
var impulse_rot := Vector3.ZERO
var impulse_rot_prev := Vector3.ZERO
var impulse_rot_inc := Vector3.ZERO

var velocity_mod := 0.0
var cog_shift := Vector3.ZERO
var cog_global := Vector3.ZERO
var _cog_shift_values: Array[Vector3] = []
var _cog_shift_index := 0
var _core_base_global := Vector3.ZERO
var _core_base_global_prev := Vector3.ZERO
var _max_collision_distance := 0.0
var slip_stream_factor := 0.0

# Driver inputs.
var throttle := 0.0
var brakes := 0.0
var hand_brakes := 0.0
var steer_left := false
var steer_right := false
## Analog steering from a stick, -1 full right to 1 full left; used instead
## of the left/right buttons when non-zero.
var steer_axis := 0.0
var steering_original := 0.0
var _steering_increment := 0.0
var steering_additional := 0.0
var collision_steering_additional := 0.0
var _throttle_adjuster_counter := 0
var _throttle_adjuster := 0.0
var race_started := false

# AI opponents (see AIDriver). The scales stay 1.0 for human drivers.
var ai: AIDriver
## Driven on another machine in a network race (scripts/net): the world
## doesn't integrate it; NetCar sets its pose and speed from the network,
## and local cars still bump into it.
var remote := false
var ai_velocity_scale := 1.0
var ai_throttle_scale := 1.0
var ai_traction_scale := 1.0
## Set by PhysicsWorld before each step for the AI's benefit.
var world_cars: Array[PhysicsVehicle] = []
var world_race_on := false
var world_after_start := 0
## PhysicsWorld ran this step's AI already, before the cars stepped together.
var ai_done := false
var _turn_over_value := 0
## Sound triggers, refreshed every step: the roof or body hit the track
## (and the surface it hit, -1 if unknown), and the hardest car-to-car hit
## as a closing speed in speedometer units (0 if none).
var hull_hit := false
var hull_hit_terrain := -1
var car_hit_speed := 0.0
var _hull_terrain := -1
## True for a step in which the car fell off the world and went back to its grid spot.
var fell_off := false
## Set by PhysicsWorld; puts crashed-out cars back on the track (modern extra).
var recovery: CarRecovery

# Wheels.
var w_global := PackedVector3Array()
var w_susp_point := PackedVector3Array()
var w_susp_global_prev := PackedVector3Array()
var w_susp_global := PackedVector3Array()
var w_susp2_global := PackedVector3Array()
var w_susp_rot := PackedVector3Array()
var w_susp_world := PackedVector3Array()
var w_susp_height := PackedFloat64Array()
var w_susp_height_prev := PackedFloat64Array()
var w_normal_weighted := PackedVector3Array()
var w_spring := PackedFloat64Array()
var w_steering := PackedFloat64Array()
var w_velocity := PackedFloat64Array()
var w_spin := PackedFloat64Array()
var w_impulse_linear := PackedVector3Array()
var w_impulse_tangent := PackedVector3Array()
var w_avg_normal := PackedVector3Array()
var w_impulse_resulted := PackedFloat64Array()
var w_terrain := PackedInt32Array()
var w_collided: Array[bool] = []

# Roofs and body.
var r_global := PackedVector3Array()
var r_global_prev := PackedVector3Array()
var r_impulse_linear := PackedVector3Array()
var b_global := Vector3.ZERO
var b_global_prev := Vector3.ZERO

var _dist := [0.0]


func _init(s: VehicleSetup, t: TrackCollision, start_position: Vector3, start_axes: Basis,
		suspension: Array[Vector3] = []) -> void:
	setup = s
	track = t.for_car() if t else null   # its own collision lists: cars step on threads
	engine = CarEngine.new(s)
	start_pos = start_position
	start_rot = start_axes
	start_suspension = suspension
	# Packed arrays are values, so each one is resized by name.
	w_global.resize(W); w_susp_point.resize(W); w_susp_global_prev.resize(W)
	w_susp_global.resize(W); w_susp2_global.resize(W); w_susp_rot.resize(W)
	w_susp_world.resize(W); w_normal_weighted.resize(W); w_impulse_linear.resize(W)
	w_impulse_tangent.resize(W); w_avg_normal.resize(W)
	w_susp_height.resize(W); w_susp_height_prev.resize(W); w_spring.resize(W)
	w_steering.resize(W); w_velocity.resize(W); w_spin.resize(W); w_impulse_resulted.resize(W)
	w_terrain.resize(W)
	w_collided.resize(W)
	r_global.resize(W)
	r_global_prev.resize(W)
	r_impulse_linear.resize(W)

	_max_collision_distance = 0.0
	for q in W:
		var c := setup.wheel_connection[q]
		_max_collision_distance = maxf(_max_collision_distance, c.length() + setup.wheel_radius[q])
		_max_collision_distance = maxf(_max_collision_distance, (c - Vector3(0, setup.max_travel, 0)).length() + setup.wheel_radius[q])
	for q in W:
		_max_collision_distance = maxf(_max_collision_distance, setup.roof_pos[q].length() + setup.roof_radius[q])

	reposition_to_start()


func reposition_to_start() -> void:
	reposition_to(start_pos, start_rot, start_suspension)


## Puts the car, stopped, at a pose in the game's space.
func reposition_to(p: Vector3, r: Basis, suspension: Array[Vector3]) -> void:
	pos = p
	rot = r
	impulse_linear = Vector3.ZERO
	impulse_linear_inc = Vector3.ZERO
	impulse_rot = Vector3.ZERO
	impulse_rot_prev = Vector3.ZERO
	impulse_rot_inc = Vector3.ZERO
	cog_shift = Vector3.ZERO
	_cog_shift_values.clear()
	for i in SHIFT_VALUES:
		_cog_shift_values.append(Vector3.ZERO)
	_cog_shift_index = 0
	for q in W:
		w_susp_global[q] = pos
		var sd := suspension[q] if q < suspension.size() else Vector3.ZERO
		w_susp_height[q] = sd.x
		w_susp_height_prev[q] = sd.x
		w_spring[q] = 1.0
		w_steering[q] = sd.y
		w_velocity[q] = sd.z
		w_collided[q] = false
		w_spin[q] = 0.0
		w_terrain[q] = -1
		w_normal_weighted[q] = Vector3.ZERO
		r_global[q] = pos
		r_global_prev[q] = pos
	b_global = Vector3.ZERO
	cog_global = pos + rot * setup.cog
	_core_base_global = pos + rot * setup.core_base
	_core_base_global_prev = _core_base_global


## The lights went green: physics starts integrating and first gear goes
## in (with the original's launch boost from the revs on the grid).
func start_race() -> void:
	race_started = true
	gear_up()
	if ai:
		ai.race_started()


## Before the start: the car stays put, but its engine can rev.
func hold_on_grid() -> void:
	if ai:
		engine.rpm = 8000.0
	impulse_linear = Vector3.ZERO
	impulse_linear_inc = Vector3.ZERO
	impulse_rot = Vector3.ZERO
	impulse_rot_inc = Vector3.ZERO


func gear_up() -> void:
	if not race_started:
		return
	engine.gear_up()
	# Launch boost from the revs: human drivers only, as in the original.
	if engine.gear == 1 and ai == null:
		_throttle_adjuster_counter = 180
		_throttle_adjuster = (engine.rpm - 6200.0) * 0.00025
		_set_back_velocity(engine.rpm * setup.gear_ratio_main * setup.gear_ratio[0])


func gear_down() -> void:
	if not race_started:
		return
	engine.gear_down()
	if engine.gear == -1:
		_set_back_velocity(-engine.rpm * setup.gear_ratio_main * setup.gear_ratio[0])
		if ai == null:
			_throttle_adjuster_counter = 180
			_throttle_adjuster = (engine.rpm - 6200.0) * 0.00025


func _set_back_velocity(v: float) -> void:
	w_velocity[0] = v
	w_velocity[1] = v


## Speed in the units the original speedometer shows.
func speedometer() -> float:
	return velocity_mod * 58.0


func adjust_impulse_inc(rot_axis: Vector3, impulse: Vector3) -> void:
	impulse_rot_inc += impulse.cross(rot_axis)
	impulse_linear_inc += impulse


# --- main step -----------------------------------------------------------

func time_step() -> void:
	car_hit_speed = 0.0
	_hull_terrain = -1
	_wheels_init_step()
	for q in W:
		r_global_prev[q] = r_global[q]
	b_global_prev = b_global
	_core_base_global_prev = _core_base_global

	if ai and not ai_done:
		ai.step(world_cars, world_race_on, world_after_start)
	ai_done = false
	var steer := _adjust_steering()
	w_steering[2] = steer
	w_steering[3] = steer

	if race_started:
		_integrate()

	var lin_mod := impulse_linear.length()
	velocity_mod = maxf(lin_mod * setup.inv_mass, 0.0001)
	pos += impulse_linear * setup.velocity_scale * ai_velocity_scale * setup.inv_mass
	impulse_linear *= (slip_stream_factor - 1.0) * setup.air_density_translation * lin_mod + 1.0

	fell_off = _fall_off_restore()

	var rot_mod := impulse_rot.length()
	if rot_mod > 0.00001:
		var n := impulse_rot.normalized()
		var angle := 1.0 / _moment_proj(n) * rot_mod * ai_velocity_scale
		var y := _rotate_axis(rot.y, n, angle)
		var z := _rotate_axis(rot.z, n, angle)
		rot = Basis(y.cross(z), y, z).orthonormalized()
		impulse_rot *= setup.air_density_rot

	_core_base_global = pos + rot * setup.core_base
	track.gather(pos, _core_base_global_prev, _max_collision_distance)

	var gravity_vel := Vector3(0, -setup.gravity, 0)
	impulse_linear_inc.y += setup.mass * -setup.gravity

	if race_started:
		_integrate()

	_calc_wheel_roof_impulses()

	var shift_value := Vector3.ZERO
	var process_shift := _wheels_process()
	if process_shift:
		for q in W:
			shift_value += w_normal_weighted[q]
		shift_value = shift_value.normalized()
		var weight := 100.0
		for q in W:
			weight = minf(weight, w_normal_weighted[q].dot(shift_value))
		weight = weight * 0.16666667 if weight >= 0.0 else 0.0
		shift_value *= weight
	else:
		cog_shift *= 0.999
	cog_shift += shift_value - _cog_shift_values[_cog_shift_index]
	_cog_shift_values[_cog_shift_index] = shift_value
	_cog_shift_index = (_cog_shift_index + 1) % SHIFT_VALUES

	var turned_over := false
	if not fell_off:
		turned_over = _roofs_process()
		turned_over = _body_process() or turned_over
	_turn_over_restore(turned_over)
	hull_hit = turned_over
	hull_hit_terrain = _hull_terrain
	_calc_transmission()
	_wheels_calc_physics(gravity_vel)

	impulse_linear_inc.y -= setup.mass * -setup.gravity
	impulse_linear_inc += setup.mass * gravity_vel

	cog_global = pos + cog_shift + rot * setup.cog

	for q in W:
		w_spin[q] = fmod(w_spin[q] + w_velocity[q] * setup.inv_mass * 1.27 / setup.wheel_radius[q], TAU)


func _integrate() -> void:
	impulse_linear += impulse_linear_inc
	impulse_linear_inc = Vector3.ZERO
	impulse_rot += impulse_rot_inc
	impulse_rot_inc = Vector3.ZERO


func _moment_proj(axis: Vector3) -> float:
	var t := rot * axis
	return setup.moment_of_inertia.dot(t * t)


static func _rotate_axis(axis: Vector3, n: Vector3, angle: float) -> Vector3:
	var proj := n * axis.dot(n)
	var diff := axis - proj
	var cr := n.cross(diff)
	var r := cos(angle) * diff - sin(angle) * cr + proj
	return r.normalized() if r.length_squared() > 0.0 else r


static func _tangent(normal: Vector3, v: Vector3) -> Vector3:
	return v - v.dot(normal) * normal


func _adjust_steering() -> float:
	if ai == null:
		_steer_towards_input()
	steering_original = clampf(steering_original, -1.0, 1.0)
	var sign_ := -1.0 if steering_original < 0.0 else 1.0
	var a := absf(steering_original)
	var s := (pow(a * 1.0526316, 1.2) if ai else setup.steering.get_point(a)) * sign_ * 0.95
	var imp := impulse_linear.length()
	if imp < 15.0:
		s *= 1.0 - (15.0 - imp) * -0.04
	s -= steering_additional
	steering_additional = collision_steering_additional
	collision_steering_additional = 0.0
	return clampf(s, -0.95, 0.95)


## Human input: the wheel turns towards the requested direction at the
## original's rate rather than jumping there.
func _steer_towards_input() -> void:
	var dir := 0.0
	if steer_left:
		dir = 1.0
	if steer_right:
		dir = -1.0
	if steer_axis != 0.0:
		dir = clampf(steer_axis, -1.0, 1.0)
	if steering_original == dir:
		_steering_increment = 0.0
	else:
		_steering_increment += 1.0
	var w := minf(0.07 - _steering_increment * -0.005, 0.35)
	if steering_original < dir:
		steering_original += w if steering_original >= 0.0 else w * 2.0
		steering_original = minf(steering_original, dir)
	else:
		steering_original -= w if steering_original <= 0.0 else w * 2.0
		steering_original = maxf(steering_original, dir)


func _calc_transmission() -> void:
	var avg := _wheels_calc_velocity()
	engine.process(avg, throttle)
	var p := engine.get_power(throttle * ai_throttle_scale, impulse_linear.length())
	_wheels_calc_velocity_more(p, engine.gear)


func _calc_wheel_roof_impulses() -> void:
	impulse_rot_prev = impulse_rot
	var n := impulse_rot.normalized()
	var mp := _moment_proj(n)
	var recip := 1.0 / mp if mp != 0.0 else 0.0
	var spinning := impulse_rot.length() != 0.0
	for q in W:
		w_impulse_linear[q] = impulse_linear
		r_impulse_linear[q] = impulse_linear
		if not spinning:
			continue
		var t := _tangent(n, w_susp_point[q])
		if t != Vector3.ZERO:
			w_impulse_linear[q] = t.cross(impulse_rot_prev) * (setup.mass * recip) + impulse_linear
		var tr := _tangent(n, rot * setup.roof_pos[q])
		if tr != Vector3.ZERO:
			r_impulse_linear[q] = tr.cross(impulse_rot_prev) * (setup.mass * recip) + impulse_linear


func _turn_over_restore(turned_over: bool) -> void:
	if turned_over:
		if _turn_over_value >= 0:
			_turn_over_value += 2
		if _turn_over_value > 60:
			_turn_over_value = -1
	if _turn_over_value < 0:
		_adjust_rot(Vector3.UP, rot.y, 500.0 / (impulse_rot.length() + 2.0))
		_turn_over_value -= 1
		if _turn_over_value < -200:
			_turn_over_value = 0
	if _turn_over_value > 0:
		_turn_over_value -= 1


## After CarRecovery moved the car: no self-righting push left over, a
## forward gear, and the AI looks for its racing line afresh.
## line_index: where the AI was on its racing line at that spot (-1 to search).
func after_recovery(line_index: int) -> void:
	_turn_over_value = 0
	collision_steering_additional = 0.0
	cog_global = pos + rot * setup.cog
	_core_base_global = pos + rot * setup.core_base
	_core_base_global_prev = _core_base_global
	if race_started and engine.gear < 1:
		engine.gear = 1
	if ai:
		ai.reset_state(line_index)


func _adjust_rot(a: Vector3, b: Vector3, val: float) -> void:
	var up_diff := a - b
	val *= up_diff.length()
	if val != 0.0:
		impulse_rot_inc += (up_diff * val).cross(b)


func _fall_off_restore() -> bool:
	var m := 50.0
	var bmin := track.bounds_min
	var bmax := track.bounds_max
	var out := false
	if bmax.x + m < pos.x or bmax.z + m < pos.z or bmin.x - m > pos.x \
			or bmin.y - m > pos.y or bmin.z - m > pos.z:
		reposition_to_start()
		out = true
	var ceiling := bmax.y * 1.2
	if ceiling < pos.y:
		pos.y = ceiling
	return out


# --- wheels --------------------------------------------------------------

func _wheels_init_step() -> void:
	var rot_val := setup.max_travel * 0.5 * rot.y
	for q in W:
		w_global[q] = pos + rot * setup.wheel_connection[q]
		w_susp_global_prev[q] = w_susp_global[q]
		w_susp_global[q] = w_global[q] - rot_val
		w_susp2_global[q] = w_susp_global[q] - rot_val
		w_susp_point[q] = w_susp2_global[q] - pos
		w_susp_height_prev[q] = w_susp_height[q]
		w_impulse_tangent[q] = Vector3.ZERO
		w_avg_normal[q] = Vector3.UP
		w_impulse_resulted[q] = 0.0
		w_terrain[q] = -1
		w_collided[q] = false


## Returns whether the centre-of-gravity shift should be applied.
func _wheels_process() -> bool:
	var process_shift := true
	var shift_param := 0.0
	for q in range(W - 1, -1, -1):
		var avg_pos := (w_susp_global[q] + w_susp_global_prev[q]) * 0.5
		var avg_len := (w_susp_global[q] - w_susp_global_prev[q]).length() * 0.5 \
			- setup.max_travel * -0.5 + setup.wheel_radius[q]
		var hit := track.collide_sphere(w_susp2_global[q], setup.wheel_radius[q], 0.00001, avg_pos, avg_len, _dist)
		if hit < 0:
			w_susp_height[q] = _suspension_length(setup.max_travel * 2.0, q)
			continue

		var abc := track.corners(hit)
		var n := track.found_normal[hit]
		var proj_up := rot.y.dot(n)
		var susp: float
		if proj_up <= 0.0:
			susp = w_susp_height_prev[q]
			shift_param = 0.0
		else:
			susp = (w_global[q].dot(n) - (abc[0].dot(n) + setup.wheel_radius[q])) / proj_up
			if susp < 0.0:
				shift_param = -(proj_up * susp) - 0.25
		if process_shift:
			if shift_param <= 0.0:
				process_shift = false
			else:
				w_normal_weighted[q] = n * shift_param

		susp = _suspension_length(susp, q)
		w_susp_height[q] = susp
		w_susp_rot[q] = rot * (setup.wheel_connection[q] - Vector3(0, susp, 0))
		w_susp_world[q] = pos + w_susp_rot[q]
		w_terrain[q] = track.terrain_type_at(hit, w_susp_world[q])

		var avg_normal := Vector3.ZERO
		var final_distance := _average_collision_normal(rot.y, q)
		avg_normal = _avg_normal_out
		w_impulse_tangent[q] = _tangent(n, w_impulse_linear[q])

		var susp_weight := setup.front_suspension if q >= 2 else 1.0
		final_distance = maxf(final_distance, 0.0)
		var rising := 1.0
		var imp_proj := -w_impulse_linear[q].dot(avg_normal)
		if imp_proj < 0.0:
			imp_proj = -imp_proj
			rising = -setup.rising_damp
		var d_dv := setup.ug_ddv.get_point(final_distance)
		var v_dv := setup.ug_vdv.get_point(imp_proj) * d_dv * rising
		var d_d := setup.ug_dd.get_point(final_distance) + v_dv
		var result := clampf((setup.ug_vv.get_point(imp_proj) * rising + d_d) * susp_weight, 0.0, 100.0)
		w_avg_normal[q] = avg_normal
		w_impulse_resulted[q] = result

		var inc := avg_normal * result
		adjust_impulse_inc(w_susp_rot[q], inc)
		if q >= 2:
			var xd := rot.x.dot(inc)
			var zd := rot.z.dot(inc)
			if q == 2:
				steering_additional -= (zd - xd) * 0.02
			else:
				steering_additional -= (zd + xd) * -0.02
		w_collided[q] = true
	return process_shift


var _avg_normal_out := Vector3.UP


func _average_collision_normal(up: Vector3, q: int) -> float:
	var r := setup.wheel_radius[q]
	var wheel_rad := r * 4.0
	var wheel_rad_sq := wheel_rad * wheel_rad
	var wheel_rad_sq_mul := r * r * 15.8
	var final_distance := 0.0
	var avg := Vector3.ZERO
	for hi in track.sphere_hits:
		var distance := -track.found_distance[hi]
		var n := track.found_normal[hi]
		var proj_up := maxf(up.dot(n), 0.0)
		distance -= (1.0 - proj_up) * setup.max_travel * -0.7
		final_distance = maxf(final_distance, distance)

		var abc := track.corners(hi)
		var a_c: Vector3 = abc[0] - abc[2]
		var b_a: Vector3 = abc[1] - abc[0]
		var c_b: Vector3 = abc[2] - abc[1]
		var d1 := a_c.dot(b_a)
		var d2 := c_b.dot(b_a)
		var d3 := a_c.dot(c_b)
		var dot: float
		var val_a: float
		var val_b: Vector3
		if -d1 < -d2:
			if -d1 <= -d3:
				dot = c_b.length_squared(); val_a = d2 * d2 / dot; val_b = b_a
			else:
				dot = b_a.length_squared(); val_a = d1 * d1 / dot; val_b = a_c
		else:
			if -d3 <= -d2:
				dot = b_a.length_squared(); val_a = d1 * d1 / dot; val_b = a_c
			else:
				dot = a_c.length_squared(); val_a = d3 * d3 / dot; val_b = c_b
		var length := minf(sqrt(maxf(val_b.length_squared() - val_a, 0.0)), wheel_rad)
		var val_wheel := sqrt(dot) if dot < wheel_rad_sq else wheel_rad
		var lw := length * val_wheel
		var ip := maxf(-w_impulse_linear[q].dot(n), 0.0)
		var mul := 8.0 - ip * -0.2
		if lw < wheel_rad_sq_mul:
			mul = 8.0
		avg += n * (lw * mul)
	_avg_normal_out = avg.normalized() if avg.length_squared() > 0.0 else Vector3.UP
	return final_distance


func _suspension_length(length: float, q: int) -> float:
	if length > 0.0:
		if length < setup.max_travel:
			w_spring[q] = maxf(w_spring[q] * 0.95, 1.0)
			return length
		w_spring[q] = 1.0
		return setup.max_travel
	w_spring[q] = minf(w_spring[q] * 1.015, 2.0)
	return 0.0


func _wheels_calc_velocity() -> float:
	var t := throttle * 1.3
	var b := brakes
	var bh := hand_brakes * 2.6
	if velocity_mod < 0.4:
		bh *= 0.5
		if bh > b:
			b = bh
		if velocity_mod < 0.05:
			b *= velocity_mod * 20.0
			bh *= velocity_mod * 20.0
	for q in W:
		var f := b * setup.front_brake if q >= 2 else (b + bh) * setup.back_brake
		if w_velocity[q] < 0.0:
			w_velocity[q] += f
		else:
			w_velocity[q] -= f
	var avg := (w_velocity[0] + w_velocity[1]) * 0.5
	w_velocity[0] = (1.0 - setup.diff_slip) * avg + setup.diff_slip * w_velocity[0]
	w_velocity[1] = (1.0 - setup.diff_slip) * avg + setup.diff_slip * w_velocity[1]
	return avg


func _wheels_calc_velocity_more(p: float, gear: int) -> void:
	var fwd := setup.front_wheel_drive
	for q in W:
		var share := fwd if q >= 2 else 1.0 - fwd
		if gear > 0:
			w_velocity[q] += (p - setup.transmission_drag * w_velocity[q]) * share
		elif gear == -1:
			w_velocity[q] -= (p + setup.transmission_drag * w_velocity[q]) * share
	for q in W:
		if w_collided[q] and w_terrain[q] != -1:
			var roll: float = track.terrain(w_terrain[q]).roll
			w_velocity[q] -= w_velocity[q] * roll * (0.4 if q >= 2 else 0.6)


func _wheels_calc_physics(_gravity_vel: Vector3) -> void:
	var s := setup
	var throttle_add := 1.0 if throttle != 0.0 else 0.0
	var turn_finish := maxf(absf(w_steering[3] * 1.0526316) - throttle_add * 0.125, 0.0)
	turn_finish = turn_finish / s.turn_finish if turn_finish <= s.turn_finish else 1.0

	var low_front := (1.0 - s.oversteer) * s.low_front_traction * -0.11
	var rear_traction := s.low_rear_traction - low_front
	var front_traction := low_front + s.low_front_traction
	var b := hand_brakes if hand_brakes > 0.0 else brakes
	b *= 0.17
	rear_traction += (s.high_rear_traction - s.low_rear_traction) * turn_finish - b
	front_traction += (s.high_front_traction - s.low_front_traction) * turn_finish + b

	for q in range(W - 1, -1, -1):
		if not w_collided[q]:
			continue
		var terr := track.terrain(w_terrain[q])
		var vspline: PSSpline = s.velocity_splines[clampi(int(terr.velocity_index), 0, 15)]
		var an := w_avg_normal[q]
		var fwd := _tangent(an, rot.z).normalized()
		var cs := cos(w_steering[q])
		var sn := sin(w_steering[q])
		var susp_traction := s.suspension_traction.get_point(
			w_impulse_resulted[q] * 4.0 / (s.mass * s.gravity))
		var heading := fwd.cross(an) * sn + cs * fwd
		var velocity := heading * w_velocity[q] - w_impulse_tangent[q] * s.inv_mass * 33.0
		var traction := (front_traction if q >= 2 else rear_traction) * susp_traction * ai_traction_scale

		var vel_mod := velocity.length()
		velocity = velocity.normalized()
		var vs := vspline.get_point(vel_mod)
		var v_proj := heading * heading.dot(velocity)
		var v_proj_diff := velocity - v_proj
		var vs2 := vspline.get_point(v_proj.length() * vel_mod) * float(terr.lat)
		var vs3 := vspline.get_point(v_proj_diff.length() * vel_mod)
		var v_proj_weighted := v_proj * (vs2 + float(terr.combined) * vs) * traction
		var final_traction := (vs3 * float(terr.param) + vs * float(terr.param2)) * traction
		var accel := (1.15 - throttle * 0.15) if q >= 2 else (1.1 - throttle * 0.1)
		var v_proj_diff_weight := v_proj_diff * final_traction * accel

		if _throttle_adjuster_counter > 0 and _throttle_adjuster > 0.0:
			var lw := v_proj_weighted.length()
			if lw > 0.25:
				var neg := maxf(0.25 - lw, 0.125)
				var wc := float(_throttle_adjuster_counter) * _throttle_adjuster * 0.0055555557
				v_proj_weighted *= (neg / lw) * wc + 1.0 - wc

		if vel_mod > 0.0:
			var final_vel := v_proj_weighted + v_proj_diff_weight
			if q >= 2:
				steering_additional -= rot.y.cross(heading).dot(final_vel) * -0.02
			adjust_impulse_inc(w_susp_rot[q], final_vel)
			w_velocity[q] -= s.wheel_velocity_sub * heading.dot(final_vel)

	if _throttle_adjuster_counter > 0:
		_throttle_adjuster_counter -= 1


# --- roofs and body --------------------------------------------------------

func _contact_impulse(n: Vector3, impulse: Vector3, distance: float, q: int, point: Vector3) -> Vector3:
	# Shared by roof and body spheres: friction along the surface plus a
	# push out along the normal, both from the spring splines.
	var terrain_type := track.terrain_type_at(q, point)
	if terrain_type == -1:
		return Vector3.INF
	var terr := track.terrain(terrain_type)
	var s := setup
	var vel_t := _tangent(n, impulse) * s.inv_mass * -33.0
	var ip := -impulse.dot(n)
	var mult := 1.0
	if ip < 0.0:
		ip = -ip
		mult = -s.rising_damp * 0.8
	var vm := vel_t.length()
	if vm > 0.0:
		vel_t = vel_t.normalized() * (s.velocity_splines[clampi(int(terr.velocity_index), 0, 15)] as PSSpline).get_point(vm)
	var result := mult * s.ug_vdv.get_point(ip) * s.ug_ddv.get_point(distance) \
		+ mult * s.ug_vv.get_point(ip) + s.ug_dd.get_point(distance)
	result = minf(result, 100.0)
	return vel_t + n * result


func _roofs_process() -> bool:
	var collided := false
	for q in W:
		var roof_rot := rot * setup.roof_pos[q]
		r_global[q] = pos + roof_rot
		roof_rot -= rot.y * 1.2
		var avg_pos := (r_global[q] + r_global_prev[q]) * 0.5
		var avg_len := (r_global[q] - r_global_prev[q]).length() * 0.5 + setup.roof_radius[q]
		var hit := track.collide_sphere(r_global[q], setup.roof_radius[q], 0.00001, avg_pos, avg_len, _dist)
		if hit < 0:
			continue
		collided = true
		_hull_terrain = track.terrain_type_at(hit, r_global[q])
		var imp := _contact_impulse(track.found_normal[hit], r_impulse_linear[q], -float(_dist[0]) + 1.7, hit, r_global[q])
		if imp != Vector3.INF:
			adjust_impulse_inc(roof_rot, imp)
	return collided


func _body_process() -> bool:
	var body_rot := rot * setup.body_base
	b_global = pos + body_rot
	body_rot -= rot.y * 1.2
	var diff := b_global - b_global_prev
	var derive := diff * setup.mass
	var avg_pos := (b_global + b_global_prev) * 0.5
	var avg_len := diff.length() * 0.5 + setup.body_radius
	var hit := track.collide_sphere(b_global, setup.body_radius, 0.00001, avg_pos, avg_len, _dist)
	if hit < 0:
		return false
	_hull_terrain = track.terrain_type_at(hit, b_global)
	var imp := _contact_impulse(track.found_normal[hit], derive, -float(_dist[0]) + 1.7 + 2.7, hit, b_global)
	if imp != Vector3.INF:
		adjust_impulse_inc(body_rot, imp)
	return true


# --- display -------------------------------------------------------------
# The car node sits at the car origin; its children are laid out as
# CarBuilder makes them (body centred on the COG, wheels Wheel0..Wheel3).

## Car origin in Godot space, including the centre-of-gravity sway.
func root_transform() -> Transform3D:
	return Transform3D(Coords.basis_from_axes(rot.x, rot.y, rot.z), Coords.position(pos + cog_shift))


## Wheel q relative to the car node: suspension travel, steering and spin.
func wheel_local_transform(q: int) -> Transform3D:
	var b := Basis.IDENTITY
	if q >= 2:
		b = Basis(Vector3.UP, w_steering[q])
	b = b * Basis(Vector3.RIGHT, -w_spin[q])
	return Transform3D(b, Coords.position(setup.wheel_connection[q] - Vector3(0, w_susp_height[q], 0)))
