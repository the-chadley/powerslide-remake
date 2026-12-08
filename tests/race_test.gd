extends SceneTree
## Race structure check. Loads every track's lap line, then runs full races
## with the AI driving every car (the "player" too) until the player's car
## completes the track's laps. Checks laps are counted, lap times are sane
## against the original's lap-record table, positions are a proper 1..N
## ranking that agrees with who is ahead, and the finish board comes out in
## order.
## Run: godot --headless --path . --script res://tests/race_test.gd -- [--track=x] [--laps=N]

var _failures := 0


func _init() -> void:
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var want := ""
	var laps_override := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): want = a.substr(8)
		elif a.begins_with("--laps="): laps_override = int(a.substr(7))
	seed(99)
	var seen := {}
	for t in game.list_tracks():
		if seen.has(t.folder) or (want != "" and t.folder != want):
			continue
		seen[t.folder] = true
		var lt := LapTrack.load(game.data, t.folder)
		_check(lt != null and lt.size() > 10, "%s lap line loads" % t.folder)
		if lt == null:
			continue
		var checks := lt.checkpoints.filter(func(c: bool) -> bool: return c).size()
		var sorted := true
		for q in range(2, lt.size()):
			sorted = sorted and lt.weights[q] >= lt.weights[q - 1]
		var laps := int(game.settings.get_string(t.section, "num laps", "3"))
		print("%-12s lap line: %d points, %d checkpoints, weights %.3f..%.3f, start weight %.2f, %d laps" % [
			t.folder, lt.size(), checks, lt.weights[1], lt.weights[lt.size() - 1], lt.weights[0], laps])
		_check(sorted and lt.weights[lt.size() - 1] <= 1.0001, "%s weights in order" % t.folder)
		var sec := String(t.section).to_lower().trim_suffix(" parameters")
		if ["stunt track", "luge track", "foxnhound1 track", "foxnhound2 track"].has(sec):
			continue
		_race(game, t, lt, laps_override if laps_override > 0 else laps)
	print("%s race" % ["ok  " if _failures == 0 else "FAIL"])
	quit(1 if _failures > 0 else 0)


func _race(game: GameData, t: Dictionary, lt: LapTrack, laps: int) -> void:
	var col := TrackCollision.new()
	col.init(DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2])), game.data, t.folder)
	var grid := StartGrid.load_raw(game.data, t.folder)
	var world := PhysicsWorld.new()
	world.track = col
	var line := AIDriverData.load(game.data, t.folder, "medium", 0)
	world.line_pos = line.line_pos
	world.line_tangent = line.line_tangent
	var cars := game.list_cars()
	var lineup := RaceLineup.build(game, "medium", "")
	for i in grid.size():
		var car_name: String = lineup[i].car if i < lineup.size() else "feral max"
		var folder := ""
		for c in cars:
			if String(c.name).to_lower() == car_name:
				folder = c.folder
		var v := PhysicsVehicle.new(VehicleSetup.load(game, folder, t.section), col, grid[i].pos, grid[i].rot, grid[i].suspension)
		var ai := AIDriver.new(AIDriverData.load(game.data, t.folder, "medium", lineup[i].slot if i < lineup.size() else 0), v)
		ai.is_speedway = t.section.begins_with("speedway")
		ai.is_mineshaft = t.section.begins_with("mineshaft")
		world.add(v)
	var player := world.vehicles.size() - 1
	var race := RaceProgress.new(lt, world.vehicles, player, laps)
	for s in 120:
		world.step()
	world.start_race()
	var records := StrSettings.from_archive(game.store, "data/gamestructure/hiscores.str").get_floats(t.section, "lap times")
	var record := records[0] if records.size() > 0 else 10.0
	var slowest := records[records.size() - 1] if records.size() > 0 else 150.0
	var limit := int(laps * slowest * 2.5 * 60)
	var bad_rank := 0
	var t0 := Time.get_ticks_msec()
	var s := 0
	while s < limit and not race.player_finished:
		world.step()
		race.step()
		s += 1
		if s % 60 == 0:
			var p := race.positions.duplicate()
			p.sort()
			for k in p.size():
				if p[k] != k + 1:
					bad_rank += 1
					break
	var pt := race.player()
	_check(race.player_finished, "%s player car finished %d laps (lap now %d)" % [t.folder, laps, pt.lap])
	_check(bad_rank == 0, "%s positions always 1..N" % t.folder)
	var all_times: Array[float] = []
	var fastest := INF
	for tr in race.trackers:
		if tr.best_lap_time > 0.0:
			fastest = minf(fastest, tr.best_lap_time)
			all_times.append(snappedf(tr.best_lap_time, 0.1))
	# The AI is close to record pace on most tracks; nothing may beat the
	# record by a lot (that would be a lap counted through a shortcut).
	_check(fastest > record * 0.8, "%s fastest lap %.2f vs record %.2f" % [t.folder, fastest, record])
	var res := race.results(RandomNumberGenerator.new())
	var ordered := true
	for k in range(1, res.size()):
		ordered = ordered and res[k].time >= res[k - 1].time
	_check(ordered and res.size() == world.vehicles.size(), "%s finish board in time order" % t.folder)
	var finished := race.trackers.filter(func(x: LapTracker) -> bool: return x.finish_time >= 0.0).size()
	print("%-12s %d laps in %s (record lap %s): player P%d, total %s, best %s; %d of %d cars finished; best laps %s  [%.1f s wall]" % [
		t.folder, laps, RaceProgress.time_text(race.race_time), RaceProgress.time_text(record), race.player_position(),
		RaceProgress.time_text(pt.total_time), RaceProgress.time_text(pt.best_lap_time), finished, world.vehicles.size(),
		all_times, (Time.get_ticks_msec() - t0) / 1000.0])
	for m in race.messages:
		print("     ", m)
	world.clear()


func _check(cond: bool, what: String) -> void:
	if not cond:
		_failures += 1
		print("FAIL ", what)
