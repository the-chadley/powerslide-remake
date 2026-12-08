class_name LapTracker
extends RefCounted
## One car's progress round the lap line: which lap it is on, how far round
## (0 to 1), and its lap times. Port of LapUtils from dm999/powerslideremake
## (MIT).
##   - The car is matched to the closest lap-line segment, searching the whole
##     line once and then walking forwards or back from the last match (a new
##     full search if it ends up more than 200 units away).
##   - Lap position is the segment's weight plus the way along it. A jump of
##     more than half a lap is ignored (a shortcut through the middle of the
##     track), unless it lands near the start.
##   - Checkpoints have to be passed in order; with them all passed, reaching
##     the start/finish segment completes the lap.
##   - Lap 0 is the run up to the line from the grid; crossing it the first
##     time makes it lap 1.
## Times count physics steps, so they follow game time exactly.

const RESEARCH_DISTANCE := 200.0

var track: LapTrack
var lap := 0
var lap_position := 0.0
## Seconds.
var lap_time := 0.0
var last_lap_time := 0.0
var best_lap_time := 0.0
var total_time := 0.0
## Set on the step a lap was completed.
var lap_completed := false
## Game time (s) when the last lap was completed, or -1.
var last_lap_at := -1.0
## Total race time when the car finished, or -1 while racing.
var finish_time := -1.0

var _passed: Array[bool] = []
var _seg := 0
var _seg_ready := false
var _pos_ready := false
var _lap_steps := 0


func _init(t: LapTrack) -> void:
	track = t
	_passed.resize(t.size())
	_passed.fill(false)


## Call each physics step once the race is on. now: race time in seconds.
func step(car_pos: Vector3, now: float) -> void:
	lap_completed = false
	_lap_steps += 1
	lap_time = _lap_steps / float(PhysicsWorld.STEP_HZ)
	var seg := _closest_segment(car_pos)
	var n := track.size()
	var on_line := track.project(seg, car_pos)
	var length := track.seg_len[seg]
	var frac := on_line.distance_to(track.positions[seg]) / length if length > 0.0001 else 0.0
	var next := (seg + 1) % n
	var pos: float
	if seg != 0:
		pos = track.weights[seg] + (track.weights[next] - track.weights[seg]) * frac
	else:
		pos = track.weights[next] * frac
	if absf(pos - lap_position) < 0.5 or pos < 0.2 or not _pos_ready:
		lap_position = pos
		_pos_ready = true
	_lap_time(seg, now)


## The lap-line segment the car was last matched to.
func segment() -> int:
	return _seg


## Laps done plus the way round this one: a single number to rank by.
func progress() -> float:
	return lap + lap_position


func _lap_time(index: int, now: float) -> void:
	var reference := 133 if track.is_luge else 0
	var reference_new_lap := 1 if track.is_luge else 0
	var previous_passed := true
	for q in maxi(index - 1, 0):
		if track.checkpoints[q] and not _passed[q]:
			previous_passed = false
			break
	if previous_passed:
		_passed[index] = true
	var all_passed := true
	for q in _passed.size():
		if track.checkpoints[q] and not _passed[q]:
			all_passed = false
			break
	if all_passed and index == reference:
		_passed.fill(false)
		last_lap_time = lap_time
		total_time += last_lap_time
		if best_lap_time == 0.0 or best_lap_time > last_lap_time:
			best_lap_time = last_lap_time
		_lap_steps = 0
		lap += 1
		lap_completed = true
		last_lap_at = now
	if lap == 0 and index == reference_new_lap:
		lap += 1


func _closest_segment(p: Vector3) -> int:
	var n := track.size()
	if not _seg_ready:
		var best := INF
		for q in n:
			var d := track.project(q, p).distance_squared_to(p)
			if d < best:
				best = d
				_seg = q
		_seg_ready = true
		return _seg
	var cur := _seg
	var nxt := (cur + 1) % n
	var prv := (cur - 1 + n) % n
	var d_cur := p.distance_squared_to(track.project(cur, p))
	var d_next := p.distance_squared_to(track.project(nxt, p))
	var d_prev := p.distance_squared_to(track.project(prv, p))
	var guard := 0
	if d_next > d_cur:
		while d_prev < d_cur and guard < n:
			d_cur = d_prev
			cur = prv
			prv = (prv - 1 + n) % n
			d_prev = p.distance_squared_to(track.project(prv, p))
			guard += 1
	else:
		while d_next < d_cur and guard < n:
			d_cur = d_next
			cur = nxt
			nxt = (nxt + 1) % n
			d_next = p.distance_squared_to(track.project(nxt, p))
			guard += 1
	_seg = cur
	if sqrt(d_cur) > RESEARCH_DISTANCE:
		_seg_ready = false
	return _seg
