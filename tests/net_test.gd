extends SceneTree
## Two copies of the game on this PC, headless, over the network: one
## hosts, one joins, and both race a lap of Sand Blaster with the AI
## driving each player's car, plus 2 AI cars from the host. Then a Fox and
## Hounds game on the first arena. Checks both copies saw the same grid,
## each saw the other's car move round the track, and the finishing times
## agree; in Fox and Hounds, that both agree who held the fox.
## Run: godot --headless --path . --script res://tests/net_test.gd

var failures := 0
var godot := OS.get_executable_path()


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _spawn(args: PackedStringArray) -> Dictionary:
	var all := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--"])
	all.append_array(args)
	return OS.execute_with_pipe(godot, all, false)


## Reads both copies' output until each prints its NETREPORT, or time runs out.
func _reports(procs: Array, seconds: float) -> Array:
	var out := [null, null]
	var buf := ["", ""]
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000.0 and (out[0] == null or out[1] == null):
		for k in 2:
			var f: FileAccess = procs[k].stdio
			var chunk := f.get_buffer(65536)
			if chunk.size() > 0:
				buf[k] += chunk.get_string_from_utf8()
			while buf[k].contains("\n"):
				var line: String = buf[k].get_slice("\n", 0)
				buf[k] = buf[k].substr(line.length() + 1)
				if line.begins_with("NETREPORT "):
					out[k] = JSON.parse_string(line.trim_prefix("NETREPORT "))
				elif line.contains("ERROR") or line.contains("SCRIPT"):
					print("  [%s] %s" % [["host", "join"][k], line])
		await process_frame
	for p: Dictionary in procs:
		if OS.is_process_running(p.pid):
			OS.kill(p.pid)
	return out


func _run() -> void:
	# A race: host + one player + 2 AI.
	var host := _spawn(["--net-host", "--net-name=Hosty", "--net-start=2", "--net-track=desert", "--net-laps=1",
		"--net-ai=2", "--autopilot", "--net-report"])
	await create_timer(3.0).timeout
	var guest := _spawn(["--net-join=127.0.0.1", "--net-name=Guesty", "--net-car=mustang", "--net-skin=dodgy",
		"--autopilot", "--net-report"])
	var r := await _reports([host, guest], 240.0)
	_check(r[0] != null and r[1] != null, "both copies raced to the end")
	if r[0] != null and r[1] != null:
		var h: Dictionary = r[0]
		var g: Dictionary = r[1]
		_check(h.cars.size() == 4 and g.cars.size() == 4, "4 cars on both: 2 AI and the 2 players (%d, %d)" % [h.cars.size(), g.cars.size()])
		_check(h.me == 3 and g.me == 2 or h.me == 2 and g.me == 3, "each drives its own car (host %d, guest %d)" % [h.me, g.me])
		_check(h.cars[h.me].name == "Hosty" and g.cars[g.me].name == "Guesty" and h.cars[g.me].name == "Guesty",
			"names from the lobby")
		var remote_ok := true
		for c: Dictionary in g.cars:
			if c.name != "Guesty" and not c.remote:
				remote_ok = false
		_check(remote_ok and not h.cars[0].remote and h.cars[g.me].remote, "the host drives the AI; the guest sees them over the network")
		var agree := true
		for i in 4:
			var a: float = h.cars[i].finish
			var b: float = g.cars[i].finish
			if a >= 0.0 and b >= 0.0 and absf(a - b) > 0.05:
				agree = false
		_check(h.cars[g.me].finish > 0.0 and g.cars[h.me].finish > 0.0 and agree,
			"each saw the other finish, with the same times (host %s, guest %s)" % [[h.cars.map(func(c: Dictionary) -> float: return c.finish)], [g.cars.map(func(c: Dictionary) -> float: return c.finish)]])
		var gap := Vector2(h.cars[g.me].pos[0], h.cars[g.me].pos[1]).distance_to(Vector2(g.cars[g.me].pos[0], g.cars[g.me].pos[1]))
		_check(gap < 60.0, "the guest's car is where the guest put it, as the host sees it (%.0f units apart)" % gap)

	# Fox and Hounds: 2 players and 2 AI, 1 minute to win.
	host = _spawn(["--net-host", "--net-name=Hosty", "--net-start=2", "--net-track=foxnhound1", "--net-mode=fox", "--net-fox=1",
		"--net-ai=2", "--autopilot", "--net-report"])
	await create_timer(3.0).timeout
	guest = _spawn(["--net-join=127.0.0.1", "--net-name=Guesty", "--autopilot", "--net-report"])
	r = await _reports([host, guest], 240.0)
	_check(r[0] != null and r[1] != null, "Fox and Hounds played to the end on both")
	if r[0] != null and r[1] != null:
		_check(r[0].fox.winner == r[1].fox.winner and r[0].fox.winner >= 0, "both agree who won (%d, %d)" % [r[0].fox.winner, r[1].fox.winner])
		_check(r[0].catches >= 1, "the fox changed hands (%d catches)" % r[0].catches)
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
