class_name RaceProgress
extends RefCounted
## Laps, positions and the finish for a whole race. Port of LapController,
## BaseRaceMode::onLapFinished and FinishBoard from dm999/powerslideremake
## (MIT).
##   - Every car has a LapTracker. Positions: more laps first, then further
##     round the current lap.
##   - The race is over for you when you complete the track's "num laps"
##     (powerslide.str). Opponents keep driving; each one's time is frozen
##     when it completes the same number of laps.
##   - Results, as the original's finish board: cars that finished ahead of
##     you with their own times, you, then the cars still out on track in
##     their running order, each given the time of the car ahead plus 1 to
##     10 seconds (and, if it has no lap of its own yet, a best lap 1 to 2
##     seconds slower than the car ahead's).

var laps := 3
var trackers: Array[LapTracker] = []
var vehicles: Array[PhysicsVehicle] = []
var player_index := 0
## 1-based position of each car, same order as vehicles.
var positions: PackedInt32Array = []
var player_finished := false
## Race time (s) when the player finished, or -1.
var player_finished_at := -1.0
## Lines for a small message panel: "Lap finished 1: [00:41.20]" and so on.
var messages: Array[String] = []
var race_time := 0.0

## For time gaps: per car, the race time it reached each 1/GAP_BUCKETS of
## a lap (index = laps done x GAP_BUCKETS + way round).
const GAP_BUCKETS := 100
var _reached_at: Array[PackedFloat32Array] = []

var _steps := 0


func _init(track: LapTrack, cars: Array[PhysicsVehicle], player: int, lap_count: int) -> void:
	laps = maxi(lap_count, 1)
	vehicles = cars
	player_index = player
	for v in cars:
		trackers.append(LapTracker.new(track))
		_reached_at.append(PackedFloat32Array())
	positions.resize(cars.size())
	for i in cars.size():
		positions[i] = i + 1


## Call each physics step once the race is on.
func step() -> void:
	_steps += 1
	race_time = _steps / float(PhysicsWorld.STEP_HZ)
	for i in vehicles.size():
		var t := trackers[i]
		if t.finish_time >= 0.0 and i != player_index:
			continue   # an opponent that has finished keeps driving, untimed
		t.step(vehicles[i].pos, race_time)
		var reached := _reached_at[i]
		var b := _bucket(i)
		if reached.size() <= b:
			while reached.size() <= b:
				reached.append(race_time)
			_reached_at[i] = reached
		if not t.lap_completed:
			continue
		var done := t.lap - 1
		if done >= laps and t.finish_time < 0.0:
			t.finish_time = t.total_time
		if i == player_index and not player_finished:
			if done <= laps:
				messages.append("Lap finished %d: [%s]" % [done, time_text(t.last_lap_time)])
			if done == laps:
				player_finished = true
				player_finished_at = race_time
				messages.append("Race finished: [%s]" % time_text(t.total_time))
	_rank()


func _rank() -> void:
	var order: Array = range(vehicles.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var ta := trackers[a]
		var tb := trackers[b]
		# Finished cars by finish time, ahead of everyone still racing.
		if (ta.finish_time >= 0.0) != (tb.finish_time >= 0.0):
			return ta.finish_time >= 0.0
		if ta.finish_time >= 0.0:
			return ta.finish_time < tb.finish_time
		if ta.lap != tb.lap:
			return ta.lap > tb.lap
		return ta.lap_position > tb.lap_position)
	for k in order.size():
		positions[order[k]] = k + 1


func _bucket(i: int) -> int:
	return maxi(int(trackers[i].progress() * GAP_BUCKETS), 0)


## Seconds between car i and the player: positive when i is ahead (how long
## ago it was where the player is now), negative when behind. NAN if unknown.
func gap_to_player(i: int) -> float:
	if i == player_index:
		return 0.0
	if positions[i] < positions[player_index]:
		var b := _bucket(player_index)
		var a := _reached_at[i]
		return race_time - a[b] if b < a.size() else NAN
	var bi := _bucket(i)
	var p := _reached_at[player_index]
	return -(race_time - p[bi]) if bi < p.size() else NAN


## Car index at a 1-based position, or -1.
func car_at(position: int) -> int:
	for i in positions.size():
		if positions[i] == position:
			return i
	return -1


func player() -> LapTracker:
	return trackers[player_index]


func player_position() -> int:
	return positions[player_index]


## The finish board once the player is over the line: entries
## {index, position, time, best, estimated}, in finishing order.
func results(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var order: Array = range(vehicles.size())
	order.sort_custom(func(a: int, b: int) -> bool: return positions[a] < positions[b])
	var out: Array[Dictionary] = []
	for i: int in order:
		var t := trackers[i]
		out.append({"index": i, "position": out.size() + 1,
			"time": t.finish_time if t.finish_time >= 0.0 else t.total_time,
			"best": t.best_lap_time, "estimated": t.finish_time < 0.0})
	for k in range(1, out.size()):
		var e := out[k]
		if not e.estimated:
			continue
		e.time = out[k - 1].time + rng.randf_range(1.0, 10.0)
		if e.best == 0.0:
			e.best = e.time if laps == 1 else out[k - 1].best + rng.randf_range(1.0, 2.0)
	return out


## "MM:SS.CC", as the original shows times.
static func time_text(seconds: float) -> String:
	var cs := roundi(maxf(seconds, 0.0) * 100.0)
	return "%02d:%02d.%02d" % [cs / 6000, (cs / 100) % 60, cs % 100]
