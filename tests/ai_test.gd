extends SceneTree
## Headless AI race: 11 opponents on every track, player parked at the back.
## Checks that every AI car makes progress round its racing line.
## Run: godot --headless --path . --script res://tests/ai_test.gd -- [--track=x] [--difficulty=medium] [--seconds=60]

var _recovery := true


func _init() -> void:
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var want := ""
	var difficulty := "medium"
	var seconds := 60.0
	var solo := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): want = a.substr(8)
		elif a.begins_with("--difficulty="): difficulty = a.substr(13)
		elif a.begins_with("--seconds="): seconds = float(a.substr(10))
		elif a == "--solo": solo = true
		elif a == "--no-recovery": _recovery = false
	seed(1234)
	var failures := 0
	var seen := {}
	for t in game.list_tracks():
		if want != "" and t.section != want and t.folder != want:
			continue
		if seen.has(t.folder):
			continue
		var sec := String(t.section).to_lower().trim_suffix(" parameters")
		if ["stunt track", "luge track", "foxnhound1 track", "foxnhound2 track"].has(sec):
			continue   # the original runs these without opponents
		seen[t.folder] = true
		failures += _race(game, t, difficulty, int(seconds * 60), solo)
	quit(1 if failures > 0 else 0)


## solo: each car gets its own copy of the track with nobody else on it.
func _race(game: GameData, t: Dictionary, difficulty: String, steps: int, solo := false) -> int:
	var col := TrackCollision.new()
	col.init(DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2])), game.data, t.folder)
	var grid := StartGrid.load_raw(game.data, t.folder)
	var world := PhysicsWorld.new()
	world.track = col
	world.recovery_enabled = _recovery
	var line_data := AIDriverData.load(game.data, t.folder, difficulty, 0)
	world.line_pos = line_data.line_pos
	world.line_tangent = line_data.line_tangent
	var solo_worlds: Array[PhysicsWorld] = []
	var cars := game.list_cars()
	var lineup := RaceLineup.build(game, difficulty, "")
	var drivers: Array[AIDriver] = []
	for i in grid.size():
		var car_name: String = lineup[i].car if i < lineup.size() else "feral max"
		var folder := ""
		for c in cars:
			if String(c.name).to_lower() == car_name:
				folder = c.folder
		var setup := VehicleSetup.load(game, folder, t.section)
		var v := PhysicsVehicle.new(setup, col, grid[i].pos, grid[i].rot, grid[i].suspension)
		if i < lineup.size():
			var d := AIDriverData.load(game.data, t.folder, difficulty, lineup[i].slot)
			if d == null:
				printerr("FAIL: no AI data for %s slot %d" % [t.folder, lineup[i].slot])
				return 1
			var ai := AIDriver.new(d, v)
			ai.is_speedway = t.section.begins_with("speedway")
			ai.is_mineshaft = t.section == "mineshaft"
			drivers.append(ai)
		if solo:
			var w := PhysicsWorld.new()
			w.track = col
			w.recovery_enabled = _recovery
			w.line_pos = world.line_pos
			w.line_tangent = world.line_tangent
			w.add(v)
			solo_worlds.append(w)
		world.add(v)
	if solo:
		for i in range(world.vehicles.size() - 1, -1, -1):
			if world.vehicles[i].ai == null:
				world.vehicles.remove_at(i)
	# Countdown on the grid, then go.
	var worlds: Array[PhysicsWorld] = solo_worlds
	if not solo:
		worlds = [world]
	for w in worlds:
		for s in 120:
			w.step()
		w.start_race()

	var line_steps: Array[int] = []
	var prev_idx: Array[int] = []
	for d in drivers:
		line_steps.append(0)
		prev_idx.append(-1)
	var t0 := Time.get_ticks_msec()
	var reasons := {}
	for s in steps:
		for w in worlds:
			w.step()
		for v in world.vehicles:
			if v.recovery and v.recovery.reset_reason != "":
				reasons[v.recovery.reset_reason] = reasons.get(v.recovery.reset_reason, 0) + 1
		for i in drivers.size():
			var d := drivers[i]
			var n := d.data.line_pos.size()
			var idx := d._prev_index
			if prev_idx[i] >= 0:
				var diff := idx - prev_idx[i]
				if diff > n / 2: diff -= n
				elif diff < -n / 2: diff += n
				line_steps[i] += diff
			prev_idx[i] = idx
	var ms := Time.get_ticks_msec() - t0
	var laps: Array[float] = []
	var worst := INF
	var total := 0.0
	for i in drivers.size():
		var l := float(line_steps[i]) / drivers[i].data.line_pos.size()
		laps.append(snappedf(l, 0.01))
		worst = minf(worst, l)
		total += l
	var upright := 0
	for v in world.vehicles:
		if v.rot.y.y > 0.5:
			upright += 1
	# Pace check against the original's default lap-record table (slowest
	# entry), and most of the field must keep up. A straggler or two is
	# normal: the original AI crashes too.
	var records := StrSettings.from_archive(game.store, "data/gamestructure/hiscores.str").get_floats(t.section, "lap times")
	var slowest := records[records.size() - 1] if records.size() > 0 else 150.0
	var sorted := laps.duplicate()
	sorted.sort()
	var median: float = sorted[sorted.size() / 2]
	var min_needed := median * 0.5
	var expected := steps / 60.0 / slowest
	var keeping_up := laps.filter(func(l: float) -> bool: return l >= min_needed).size()
	var ok := median >= expected * 0.8 and keeping_up >= drivers.size() - 4
	for i in drivers.size():
		var v := drivers[i].vehicle
		if float(line_steps[i]) / drivers[i].data.line_pos.size() < min_needed or v.rot.y.y < 0.5 or v.recovery.resets > 0:
			print("   car %d (%s, slot %d): pos=%s line_idx=%d/%d off_line=%.0f speed=%.0f gear=%d up=%.2f reversing=%s resets=%d" % [
				i, lineup[i].car, lineup[i].slot, v.pos.snappedf(1), drivers[i]._prev_index, drivers[i].data.line_pos.size(),
				v.pos.distance_to(drivers[i].data.line_pos[drivers[i]._prev_index]), v.speedometer(), v.engine.gear, v.rot.y.y, drivers[i]._reverse, v.recovery.resets])
	print("%s %-12s %s %ds: median laps=%.2f (records pace %.2f) keeping up=%d/11 avg=%.2f worst=%.2f upright=%d/12 %.2f ms/step  %s" % [
		"ok  " if ok else "FAIL", t.folder, difficulty, steps / 60, median, expected, keeping_up, total / drivers.size(), worst, upright,
		float(ms) / steps, laps])
	if not reasons.is_empty():
		print("     back on track: %s" % [reasons])
	for w in worlds:
		w.clear()
	world.clear()
	return 0 if ok else 1
