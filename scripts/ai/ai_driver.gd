class_name AIDriver
extends RefCounted
## Drives a car the way the original game's opponents do: a small neural
## network reads where the racing line goes next, how the car is moving and
## where the nearest car ahead is, and outputs steering and throttle. Includes
## the original's track-specific nudges and its reverse-out-when-stuck logic.
## Port of AIUtils from dm999/powerslideremake (MIT). All in left-handed space.

const STUCK_DISTANCE := 20.0
const STUCK_STEPS := 120       # 2 s at 60 Hz
const REVERSE_STEPS := 180     # 3 s
const REVERSE_DISTANCE := 30.0

var data: AIDriverData
var vehicle: PhysicsVehicle
var is_speedway := false
var is_mineshaft := false

var _prev_index := 0
var _index_ready := false
var _prev_rot := Vector3.ZERO
var _distance := 0.0
var _prev_pos := Vector3.ZERO
var _has_prev_pos := false
var _stuck_steps := 0
var _reverse := false
var _reverse_steps := 0


func _init(d: AIDriverData, v: PhysicsVehicle) -> void:
	data = d
	vehicle = v
	v.ai = self
	v.ai_velocity_scale = d.velocity_scale
	v.ai_throttle_scale = d.impulse_scale
	v.ai_traction_scale = d.traction_coeff


func race_started() -> void:
	_stuck_steps = 0


## After the car was put back on the track: find the racing line afresh and
## forget any reversing in progress. line_index: where on the racing line the
## car was at that spot, so it doesn't latch onto a section on another level;
## -1 searches the whole line.
func reset_state(line_index: int) -> void:
	_index_ready = line_index >= 0
	_prev_index = maxi(line_index, 0)
	_prev_rot = Vector3.ZERO
	_has_prev_pos = false
	_distance = 0.0
	_stuck_steps = 0
	_reverse = false
	_reverse_steps = 0


## Called by the vehicle each physics step, before steering is applied.
## others: every car in the race (for overtaking); race_on: the lights are green.
func step(others: Array[PhysicsVehicle], race_on: bool, after_start: int) -> void:
	var v := vehicle
	if not _index_ready:
		_prev_index = _closest_point(v.pos)
		_index_ready = true

	_calc_features(others)
	_inference()
	var accel := data.slot_matrix[16][0]
	var steer := data.slot_matrix[17][0]
	var brakes := 0.0

	# adjustInferenceResults
	accel = minf(accel, data.acceleration_coeff)
	if is_mineshaft and _prev_index > 46 and _prev_index <= 50:
		accel = 1.0
	accel = minf(accel, 1.0)
	if accel < 0.0:
		if data.hack_type > 2:
			brakes = clampf(-0.5 - accel, 0.0, 1.0)
		accel = 0.0
	steer = clampf(steer, -0.95, 0.95)
	if after_start < 60 and is_speedway:
		var limit := after_start * 0.01586499980092049
		steer = clampf(steer, -limit, limit)

	if not race_on:
		return

	# Anti-stuck: if the car has barely moved along its heading for 2 s,
	# back out in reverse for up to 3 s or 30 units.
	var heading := Vector3(v.rot.z.x, 0.0, v.rot.z.z)
	if not _has_prev_pos:
		_prev_pos = v.pos
		_has_prev_pos = true
	_distance += absf(heading.dot(v.pos - _prev_pos))
	_prev_pos = v.pos
	_stuck_steps += 1
	if _stuck_steps > STUCK_STEPS and not _reverse:
		if _distance < STUCK_DISTANCE:
			_reverse = true
			_reverse_steps = 0
		_stuck_steps = 0
		_distance = 0.0

	if _reverse:
		_reverse_steps += 1
		v.steering_original = 0.0
		v.throttle = 1.0
		v.brakes = 0.0
		if v.engine.gear > -1:
			v.gear_down()
		if v.engine.gear > -1:
			v.gear_down()
		if _reverse_steps > REVERSE_STEPS or _distance > REVERSE_DISTANCE:
			if v.engine.gear < 1:
				v.gear_up()
			if v.engine.gear < 1:
				v.gear_up()
			_reverse = false
			_stuck_steps = 0
			_distance = 0.0
			_index_ready = false
			_prev_rot = Vector3.ZERO
	else:
		v.steering_original = steer
		v.throttle = accel
		v.brakes = brakes


# --- features ------------------------------------------------------------

func _calc_features(others: Array[PhysicsVehicle]) -> void:
	var m := data.slot_matrix
	var v := vehicle
	var feature3 := m[18][0] + (1.0 if data.hack_type == 1 else 0.25)
	var feature4 := m[19][0] + 1.0
	var pos := v.pos
	var rx := v.rot.x
	var ry := v.rot.y
	var rz := v.rot.z
	var imp := v.impulse_linear

	var closest := _relative_closest_point(pos)
	var frac_index := closest
	var frac := 0.0
	var fr := _frac_index(closest, pos)
	frac_index = fr[0]
	frac = fr[1]
	var sf := _spline_features(pos, imp, frac, frac_index, absf(feature3), absf(feature4))

	if data.hack_type == 1:
		m[2][0] = sf.out10
		m[3][0] = sf.out11
		m[8][0] = rx.dot(imp) * v.setup.inv_mass
		m[9][0] = ry.dot(imp) * v.setup.inv_mass
		m[10][0] = rz.dot(imp) * v.setup.inv_mass
	else:
		var imp_len := imp.length()
		var vel := v.setup.inv_mass * imp_len * 0.333
		m[2][0] = sf.out10 - vel
		m[3][0] = sf.out11 - vel
		var va := Vector3.ZERO
		var vb := Vector3.ZERO
		if imp_len != 0.0:
			va = imp / imp_len
			vb = va.cross(ry)
		m[8][0] = atan2(rz.dot(vb), rz.dot(va))
		m[9][0] = atan2(sf.out12.dot(vb), sf.out12.dot(va))
		m[10][0] = atan2(sf.out13.dot(vb), sf.out13.dot(va))

	m[0][0] = atan2(rx.dot(sf.out6), rz.dot(sf.out6)) * sf.out8
	m[1][0] = atan2(rx.dot(sf.out7), rz.dot(sf.out7)) * sf.out9

	var v34 := 1.0 / sqrt(rz.z * rz.z + rz.x * rz.x)
	m[4][0] = ry.x * (v34 * rz.z) + ry.z * (v34 * -rz.x)
	m[5][0] = rz.y
	m[6][0] = ry.y
	m[7][0] = rz.dot(_prev_rot) * 15.0
	m[11][0] = 1.0
	m[12][0] = randf_range(-1.0, 1.0)

	# Nearest car ahead, for overtaking.
	var best := INF
	var ahead := Vector3.ZERO
	var found := false
	for o in others:
		var d := o.pos - pos
		if rz.dot(d) > 0.0:
			var sq := d.length_squared()
			if sq < best and sq != 0.0:
				best = sq
				ahead = d
				found = true
	if found:
		m[13][0] = atan2(rx.dot(ahead), rz.dot(ahead))
		var a15 := m[13][0] + PI
		if a15 > PI:
			a15 -= TAU
		m[15][0] = a15 * 0.5
		var dl := maxf(ahead.length(), 0.0001)
		m[14][0] = 25.0 / dl
		var p := pow(m[14][0], data.multiplier.x)
		m[13][0] *= p
		m[15][0] *= p
	else:
		m[13][0] = 0.0
		m[14][0] = 0.0
		m[15][0] = 0.0

	_prev_rot = rx


func _inference() -> void:
	_mul_rows(20, data.slot_matrix.size() - 1)
	_mul_rows(16, 19)


func _mul_rows(from_row: int, to_row: int) -> void:
	var m := data.slot_matrix
	for q in range(from_row, to_row + 1):
		var row := m[q]
		var rm := data.remapper[q]
		var f0 := m[rm[0]][0]
		var f1 := m[rm[1]][0]
		var f2 := m[rm[2]][0]
		var f3 := m[rm[3]][0]
		var f4 := m[rm[4]][0]
		var act := data.activation[rm[5]]
		var res := ((row[2] + row[5]) * f0 + (row[8] + row[11]) * f1 + (row[14] + row[17]) * f2
			+ (row[20] + row[23]) * f3 + (row[26] + row[29]) * f4) * act[0]
		var sign_ := 1.0
		if res < 0.0:
			sign_ = -1.0
			res = -res
		if res == 0.0:
			res = 0.0001
		if res < 20.0:
			var idx := int(res)
			row[0] = lerpf(act[idx + 9], act[idx + 10], res - idx) * sign_
		else:
			row[0] = act[29] * sign_
		# The original reads the inputs again here, after this row's value
		# changed, so a row that feeds itself sees its new value.
		if rm[0] == q: f0 = row[0]
		if rm[1] == q: f1 = row[0]
		if rm[2] == q: f2 = row[0]
		if rm[3] == q: f3 = row[0]
		if rm[4] == q: f4 = row[0]
		row[5] = (row[0] * row[3] * f0 + row[5]) * row[4]
		row[11] = (row[0] * row[9] * f1 + row[11]) * row[10]
		row[17] = (row[0] * row[15] * f2 + row[17]) * row[16]
		row[23] = (row[0] * row[21] * f3 + row[23]) * row[22]
		row[29] = (row[0] * row[27] * f4 + row[29]) * row[28]
		m[q] = row   # packed arrays are values: write the row back


# --- racing line -----------------------------------------------------------

func _closest_point(p: Vector3) -> int:
	var best := 0
	var best_d := INF
	for q in data.line_pos.size():
		var d := p.distance_squared_to(data.line_pos[q])
		if d < best_d:
			best_d = d
			best = q
	return best


func _relative_closest_point(p: Vector3) -> int:
	var n := data.line_pos.size()
	var ret := _prev_index
	var nxt := (ret + 1) % n
	var prv := (ret - 1 + n) % n
	var d_cur := p.distance_squared_to(data.line_pos[ret])
	var d_next := p.distance_squared_to(data.line_pos[nxt])
	var d_prev := p.distance_squared_to(data.line_pos[prv])
	if d_next > d_cur:
		var guard := 0
		while d_prev < d_cur and guard < n:
			d_cur = d_prev
			ret = prv
			prv = (prv - 1 + n) % n
			d_prev = p.distance_squared_to(data.line_pos[prv])
			guard += 1
	else:
		var guard := 0
		while true:
			d_cur = d_next
			ret = nxt
			nxt = (nxt + 1) % n
			d_next = p.distance_squared_to(data.line_pos[nxt])
			guard += 1
			if not (d_next < d_cur) or guard >= n:
				break
	_prev_index = ret
	return ret


## Returns [segment start index, fraction along it].
func _frac_index(closest: int, p: Vector3) -> Array:
	var n := data.line_pos.size()
	var prv := (closest - 1 + n) % n
	var nxt := (closest + 1) % n
	var dc := (p - data.line_pos[closest]).dot(data.line_tangent[closest])
	if dc <= 0.0:
		var dp := (p - data.line_pos[prv]).dot(data.line_tangent[prv])
		if dp >= 0.0:
			return [prv, dp / (dp - dc)]
		return [prv, 0.0]
	var dn := (p - data.line_pos[nxt]).dot(data.line_tangent[nxt])
	if dn <= 0.0:
		return [closest, dc / (dc - dn)]
	return [nxt, 0.0]


## Catmull-Rom weights the original uses for a fraction t.
static func _weights(t: float) -> Vector4:
	var t2 := t * t
	var t3 := t2 * t
	return Vector4(t3 * -0.5 + t * -0.5 + t2,
		t3 * 1.5 + t2 * -2.5 + 1.0,
		t3 * -1.5 + t * 0.5 + t2 + t2,
		t3 * 0.5 + t2 * -0.5)


func _blend(arr: PackedVector3Array, base: int, w: Vector4) -> Vector3:
	var n := arr.size()
	return arr[(base + n - 1) % n] * w.x + arr[base % n] * w.y \
		+ arr[(base + 1) % n] * w.z + arr[(base + 2) % n] * w.w


func _spline_features(pos: Vector3, imp: Vector3, frac: float, fi: int, f3: float, f4: float) -> Dictionary:
	var v := vehicle
	var out := {"out12": Vector3.ZERO, "out13": Vector3.ZERO}

	if data.hack1 > 0.0 or data.hack2 > 0.0:
		var x := frac - 0.050000001
		var whole := int(x)   # truncates toward zero like modf
		var w := _weights(x - whole)
		var base := fi + whole
		var diff := _blend(data.line_pos, base, w) - pos
		if data.hack1 > 0.0:   # Mineshaft: pull towards the line
			var sq := diff.length_squared()
			var mul := 1.0 if sq <= 4900.0 else 70.0 / sqrt(sq)
			var mul2 := mul * v.setup.mass * v.velocity_mod * data.hack1 * 45.0
			v.impulse_linear_inc.x += diff.x * mul2
			v.impulse_linear_inc.z += diff.z * mul2
		if data.hack2 > 0.0:   # Dam, city: steer momentum along the line
			v.velocity_mod = maxf(v.velocity_mod, 0.00001)
			var t := _blend(data.line_tangent, base, w)
			var t2 := Vector2(t.x, t.z) - Vector2(imp.x, imp.z) / (v.setup.mass * v.velocity_mod)
			var d2 := Vector2(diff.x, diff.z)
			var mul := v.setup.mass * v.velocity_mod * data.hack2
			if t2.dot(d2) <= 0.0:
				mul /= d2.length_squared() * data.hack_multiplier + 1.0
			v.impulse_linear_inc.x += t2.x * mul
			v.impulse_linear_inc.z += t2.y * mul

	var a := f3 + frac
	var ia := int(a)
	var wa := _weights(a - ia)
	var b := f4 + frac
	var ib := int(b)
	var wb := _weights(b - ib)

	out.out6 = _blend(data.line_pos, fi + ia, wa) - pos
	var ma := _blend(data.line_magic, fi + ia, wa)
	out.out8 = ma.x
	out.out10 = ma.z
	out.out7 = _blend(data.line_pos, fi + ib, wb) - pos
	var mb := _blend(data.line_magic, fi + ib, wb)
	out.out9 = mb.y
	out.out11 = mb.z
	if data.hack_type != 1:
		out.out12 = _blend(data.line_tangent, fi + ia, wa)
		out.out13 = _blend(data.line_tangent, fi + ib, wb)
	return out
