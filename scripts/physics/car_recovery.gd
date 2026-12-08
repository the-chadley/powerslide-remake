class_name CarRecovery
extends RefCounted
## Puts a car that has crashed out back on the track. This is a modern extra,
## not part of the original game: there, a car stuck on its roof relied on
## the physics' own self-righting push, a wedged AI car reversed out, and a
## car that fell off the world went back to its grid spot.
##
## How a crash-out is spotted (all only once the race is on):
##   upside down  - roof-side up for 5 s; the original's self-righting push
##                  starts after about 1 s, so this only catches cars it
##                  couldn't flip.
##   stuck        - moved less than 25 units in 6 s. For the player only time
##                  spent pressing throttle or brake counts, so waiting on
##                  purpose never triggers it.
##   wrong way    - AI only: heading against the racing line for 8 s
##                  (an AI car that has lost its line).
##   fell off     - left the track's bounds (the original sent the car to the
##                  grid; it now goes to its last good spot instead).
##   requested    - the player pressed the reset key.
##
## While driving cleanly (all four wheels down, upright, going forwards and,
## where there is a racing line, roughly along it) the car drops a
## "breadcrumb" every half second. A reset puts the car, stopped, on the
## breadcrumb from about 1.5 s before the trouble, skipping any spot another
## car is sitting on. Crashing again soon after goes back further each time.

const CRUMB_EVERY := 30        # steps between breadcrumbs (0.5 s)
const CRUMBS := 16             # 8 s of history
const CRUMB_SKIP := 3          # go back this many breadcrumbs (1.5 s)
const UPSIDE_STEPS := 300      # 5 s
const UPSIDE_UP_Y := 0.2       # car's up axis below this counts as over
const STUCK_STEPS := 360       # 6 s
const STUCK_DISTANCE := 25.0
const WRONG_WAY_STEPS := 480   # 8 s
const CLEAR_DISTANCE := 12.0   # keep this far from other cars on a reset
const REPEAT_STEPS := 1200     # another reset within 20 s counts as a repeat
const REPEAT_SKIP := 4         # each repeat goes back 2 s further

var vehicle: PhysicsVehicle
## The track's racing line (left-handed game space); empty on tracks without
## one. Only used to judge direction.
var line_pos := PackedVector3Array()
var line_tangent := PackedVector3Array()

## Set for the step a reset happened, with why (see above), else "".
var reset_reason := ""
var resets := 0

var _crumbs: Array[Dictionary] = []
var _step := 0
var _upside := 0
var _stuck_steps := 0
var _stuck_from := Vector3.ZERO
var _wrong_way := 0
var _requested := false
var _last_reset_step := -100000
var _repeats := 0


func _init(v: PhysicsVehicle) -> void:
	vehicle = v
	_stuck_from = v.pos


## Ask for a reset on the next step (the player's reset key).
func request() -> void:
	_requested = true


## Call once per physics step, after the car has stepped.
func step(cars: Array[PhysicsVehicle], race_on: bool) -> void:
	reset_reason = ""
	var v := vehicle
	if v.fell_off:
		# The car is back on its grid spot already; prefer the last good spot.
		if race_on and not _crumbs.is_empty():
			_reset_to_crumb(cars, "fell off")
		return
	if not race_on or not v.race_started:
		return
	_step += 1

	var reason := ""
	if _requested:
		reason = "requested"
	_requested = false

	# Upside down or on its side.
	_upside = _upside + 1 if v.rot.y.y < UPSIDE_UP_Y else 0
	if reason == "" and _upside > UPSIDE_STEPS:
		reason = "upside down"

	# Stuck: little movement over a window of trying.
	var trying := v.ai != null or v.throttle > 0.1 or v.brakes > 0.1
	if trying:
		_stuck_steps += 1
		if _stuck_steps >= STUCK_STEPS:
			if reason == "" and v.pos.distance_to(_stuck_from) < STUCK_DISTANCE:
				reason = "stuck"
			_stuck_steps = 0
			_stuck_from = v.pos

	# Breadcrumbs and the AI's wrong-way check share the racing-line lookup.
	if _step % CRUMB_EVERY == 0 or (v.ai != null and _step % 15 == 0):
		var along := _along_line()
		if v.ai != null and _step % 15 == 0:
			_wrong_way = _wrong_way + 15 if along < -0.3 else 0
			if reason == "" and _wrong_way > WRONG_WAY_STEPS:
				reason = "wrong way"
		if _step % CRUMB_EVERY == 0 and _driving_cleanly(along):
			_crumbs.append({"pos": v.pos, "rot": v.rot, "susp": _suspension(),
				"line_index": v.ai._prev_index if v.ai else -1})
			if _crumbs.size() > CRUMBS:
				_crumbs.pop_front()

	if reason != "":
		_reset_to_crumb(cars, reason)


func _driving_cleanly(along: float) -> bool:
	var v := vehicle
	for q in PhysicsVehicle.W:
		if not v.w_collided[q]:
			return false
	if v.rot.y.y < 0.8:
		return false
	# Going forwards at a decent speed (speedometer units).
	if v.speedometer() < 30.0 or v.impulse_linear.dot(v.rot.z) <= 0.0:
		return false
	return along > 0.3


## How well the car's heading lines up with the racing line nearby:
## 1 along it, -1 against it, and 1 where there is no line.
func _along_line() -> float:
	if line_pos.is_empty():
		return 1.0
	var p := vehicle.pos
	var best := 0
	var best_d := INF
	for q in line_pos.size():
		var d := p.distance_squared_to(line_pos[q])
		if d < best_d:
			best_d = d
			best = q
	var heading := Vector3(vehicle.rot.z.x, 0.0, vehicle.rot.z.z).normalized()
	var t := Vector3(line_tangent[best].x, 0.0, line_tangent[best].z).normalized()
	return heading.dot(t)


func _suspension() -> Array[Vector3]:
	var s: Array[Vector3] = []
	for q in PhysicsVehicle.W:
		s.append(Vector3(vehicle.w_susp_height[q], 0.0, 0.0))
	return s


func _reset_to_crumb(cars: Array[PhysicsVehicle], reason: String) -> void:
	var v := vehicle
	var line_index := -1
	if _crumbs.is_empty():
		v.reposition_to_start()
	else:
		# Crashing again at the same place: start further back each time.
		_repeats = _repeats + 1 if _step - _last_reset_step < REPEAT_STEPS else 0
		var i := maxi(_crumbs.size() - 1 - CRUMB_SKIP - _repeats * REPEAT_SKIP, 0)
		while i > 0 and _occupied(cars, _crumbs[i].pos):
			i -= 1
		var c: Dictionary = _crumbs[i]
		# Later breadcrumbs led to the crash, so drop them.
		_crumbs.resize(i + 1)
		v.reposition_to(c.pos, c.rot, c.susp)
		line_index = c.line_index
	v.after_recovery(line_index)
	_last_reset_step = _step
	_upside = 0
	_stuck_steps = 0
	_stuck_from = v.pos
	_wrong_way = 0
	resets += 1
	reset_reason = reason


func _occupied(cars: Array[PhysicsVehicle], p: Vector3) -> bool:
	for o in cars:
		if o != vehicle and o.pos.distance_to(p) < CLEAR_DISTANCE:
			return true
	return false
