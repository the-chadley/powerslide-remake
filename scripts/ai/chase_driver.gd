class_name ChaseDriver
extends AIDriver
## An opponent for Fox and Hounds, which the original only played between
## people (its AI raced lines, it never chased). Instead of the racing-line
## network it steers straight for a target: as a hound, where the fox is
## heading; as the fox, the point of the arena furthest from the hounds
## (picked from the track's lap line points every couple of seconds).
## Keeps the base driver's anti-stuck reversing.
##
## Game space is left-handed; the car faces rot.z and steering_original is
## positive to the left (see STEER_SIGN, checked by tests/fox_test.gd).

const STEER_SIGN := -1.0
const RETARGET_STEPS := 120
const LEAD_MAX := 1.0          # s of fox movement a hound aims ahead

var rules: FoxHounds
var points := PackedVector3Array()   # places on the arena the fox runs to
var index := 0                       # this car in rules / the world
var _target := Vector3.ZERO
var _retarget := 0
var _last_fox_pos := Vector3.ZERO
var _fox_vel := Vector3.ZERO
var _last_fox: PhysicsVehicle


func _init(d: AIDriverData, v: PhysicsVehicle, r: FoxHounds, i: int, arena: PackedVector3Array) -> void:
	super(d, v)
	rules = r
	index = i
	points = arena


func reset_state(_line_index: int) -> void:
	_reverse = false
	_stuck_steps = 0
	_distance = 0.0
	_retarget = 0


func step(others: Array[PhysicsVehicle], race_on: bool, _after_start: int) -> void:
	var v := vehicle
	if not race_on:
		return
	# Anti-stuck, as the racing AI: back out if barely moving for 2 s.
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
		v.steering_original = -_steer_to(_target)   # swing the nose round
		v.throttle = 1.0
		v.brakes = 0.0
		while v.engine.gear > -1:
			v.gear_down()
		if _reverse_steps > REVERSE_STEPS or _distance > REVERSE_DISTANCE:
			while v.engine.gear < 1:
				v.gear_up()
			_reverse = false
			_stuck_steps = 0
			_distance = 0.0
		return
	_choose_target(others)
	var steer := _steer_to(_target)
	v.steering_original = clampf(steer, -0.95, 0.95)
	# Ease off for tight turns; the fox keeps its foot down more.
	var turn := absf(steer)
	v.throttle = 1.0 if turn < 0.5 else (0.75 if rules.fox == index else 0.55)
	v.brakes = 0.0
	if v.engine.gear < 1:
		v.gear_up()


func _choose_target(others: Array[PhysicsVehicle]) -> void:
	var fox: PhysicsVehicle = others[rules.fox] if rules.fox >= 0 and rules.fox < others.size() else null
	if fox == null:
		return
	if rules.fox != index:
		# Hound: aim where the fox is going.
		if _last_fox_pos == Vector3.ZERO or _last_fox == null or _last_fox != fox:
			_last_fox_pos = fox.pos
			_fox_vel = Vector3.ZERO
		_last_fox = fox
		_fox_vel = _fox_vel.lerp((fox.pos - _last_fox_pos) * PhysicsWorld.STEP_HZ, 0.1)
		_last_fox_pos = fox.pos
		var dist := vehicle.pos.distance_to(fox.pos)
		var lead := clampf(dist / maxf(vehicle.velocity_mod * 60.0, 20.0), 0.0, LEAD_MAX)
		_target = fox.pos + _fox_vel * lead
		return
	# Fox: every couple of seconds, run for the arena point furthest from
	# the nearest hound (weighing a little against long trips).
	_retarget -= 1
	if _retarget > 0 and vehicle.pos.distance_to(_target) > 15.0:
		return
	_retarget = RETARGET_STEPS
	var best := -INF
	for p in points:
		var near := INF
		for i in others.size():
			if i != index:
				near = minf(near, others[i].pos.distance_to(p))
		var score := near - 0.3 * vehicle.pos.distance_to(p)
		if score > best:
			best = score
			_target = p


## -1..1 towards a point: positive turns left.
func _steer_to(p: Vector3) -> float:
	var v := vehicle
	var fwd := Vector3(v.rot.z.x, 0.0, v.rot.z.z).normalized()
	var to := Vector3(p.x - v.pos.x, 0.0, p.z - v.pos.z)
	if to.length_squared() < 1.0 or fwd.length_squared() < 0.01:
		return 0.0
	to = to.normalized()
	var side := fwd.cross(to).y            # which side the target is on
	var ang := atan2(side, fwd.dot(to))
	return clampf(ang * 1.6, -1.0, 1.0) * STEER_SIGN
