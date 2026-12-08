class_name FoxHounds
extends RefCounted
## The rules of the original's Fox and Hounds, from its manual: one car is
## the fox and the rest chase it; the car that catches the fox becomes the
## fox; the first to spend 4 minutes as the fox wins. The manual leaves the
## details open, so the remake chooses: the first fox is drawn at random;
## a hound catches the fox by touching it (centres within CATCH_DISTANCE);
## a new fox can't be caught for IMMUNE_SECONDS, so the old one can't tag
## straight back. The target time is set on the track screen (1 to 10
## minutes, 4 as the original).

const CATCH_DISTANCE := 20.0     # centres when two cars touch nose to tail are ~16 apart
const IMMUNE_SECONDS := 5.0

var cars := 0
var target_seconds := 240.0
var fox := -1
## Seconds each car has spent as the fox.
var fox_time := PackedFloat32Array()
var winner := -1
var time := 0.0
## Race time the current fox was caught (or started).
var fox_since := 0.0
## Each catch: [time, new fox, old fox].
var catches: Array = []
## Away from the host in a network game: only the clock runs here; the
## host decides catches and the winner (from_dict).
var follower := false


func _init(count: int, seconds: float, rng: RandomNumberGenerator) -> void:
	cars = count
	target_seconds = seconds
	fox_time.resize(count)
	fox = rng.randi_range(0, count - 1) if count > 0 else -1


func is_over() -> bool:
	return winner >= 0


## One physics step with every car's position (game space).
func step(positions: Array[Vector3], dt: float) -> void:
	if winner >= 0 or fox < 0:
		return
	time += dt
	fox_time[fox] += dt
	if follower:
		fox_time[fox] = minf(fox_time[fox], target_seconds - 0.01)
		return
	if fox_time[fox] >= target_seconds:
		winner = fox
		return
	if time - fox_since < IMMUNE_SECONDS:
		return
	var best := -1
	var best_d := CATCH_DISTANCE
	for i in cars:
		if i == fox:
			continue
		var d := positions[i].distance_to(positions[fox])
		if d < best_d:
			best_d = d
			best = i
	if best >= 0:
		catches.append([time, best, fox])
		fox = best
		fox_since = time


func is_immune() -> bool:
	return time - fox_since < IMMUNE_SECONDS


## Cars by time as the fox, most first: [{index, seconds}].
func standings() -> Array:
	var out := []
	for i in cars:
		out.append({"index": i, "seconds": fox_time[i]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.seconds > b.seconds)
	return out


## For the network: the host's state, and taking it on.
func to_dict() -> Dictionary:
	return {"fox": fox, "fox_time": fox_time, "winner": winner, "time": time, "fox_since": fox_since}


func from_dict(d: Dictionary) -> void:
	fox = int(d.get("fox", fox))
	var t: PackedFloat32Array = d.get("fox_time", fox_time)
	if t.size() == cars:
		fox_time = t
	winner = int(d.get("winner", winner))
	time = float(d.get("time", time))
	fox_since = float(d.get("fox_since", fox_since))
