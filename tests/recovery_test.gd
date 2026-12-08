extends SceneTree
## Crash recovery (a modern extra) on every track, with the player's car:
##   requested   - drive 4 s, press reset: the car must land upright, near
##                 where it was driving, and drive on.
##   upside down - flip the car onto its roof just after the start: it must
##                 end up on its wheels within 15 s (the original's own
##                 self-righting push, or the 5 s reset).
##   wall        - full throttle straight ahead for 20 s: when the car hits
##                 something and stops, it must be put back and move again.
## Run: godot --headless --path . --script res://tests/recovery_test.gd -- [--track=x]

func _init() -> void:
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var want := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): want = a.substr(8)
	var failures := 0
	var seen := {}
	for t in game.list_tracks():
		if want != "" and t.section != want and t.folder != want:
			continue
		if seen.has(t.folder):
			continue
		seen[t.folder] = true
		failures += _track(game, t)
	quit(1 if failures > 0 else 0)


func _world(game: GameData, t: Dictionary, col: TrackCollision) -> PhysicsWorld:
	var grid := StartGrid.load_raw(game.data, t.folder)
	var w := PhysicsWorld.new()
	w.track = col
	var sec := String(t.section).to_lower().trim_suffix(" parameters")
	if not ["stunt track", "luge track", "foxnhound1 track", "foxnhound2 track"].has(sec):
		var line := AIDriverData.load(game.data, t.folder, "medium", 0)
		if line:
			w.line_pos = line.line_pos
			w.line_tangent = line.line_tangent
	var car: Dictionary = game.list_cars()[0]
	var v := PhysicsVehicle.new(VehicleSetup.load(game, car.folder, t.section), col, grid[0].pos, grid[0].rot, grid[0].suspension)
	w.add(v)
	w.start_race()
	return w


func _track(game: GameData, t: Dictionary) -> int:
	var col := TrackCollision.new()
	col.init(DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2])), game.data, t.folder)
	var notes: Array[String] = []
	var ok := true

	# Requested reset after driving.
	var w := _world(game, t, col)
	var v := w.vehicles[0]
	for s in 240:
		v.throttle = 1.0
		w.step()
	var before := v.pos
	v.recovery.request()
	w.step()
	var asked := v.recovery.reset_reason == "requested"
	var jump := v.pos.distance_to(before)
	var start := v.pos
	for s in 120:
		v.throttle = 1.0
		w.step()
	var req_ok := asked and jump < 600.0 and v.rot.y.y > 0.7 and v.pos.distance_to(start) > 10.0
	notes.append("request: jump=%.0f then moved=%.0f up=%.2f%s" % [jump, v.pos.distance_to(start), v.rot.y.y, "" if req_ok else " <-"])
	ok = ok and req_ok
	w.clear()

	# Upside down just after the start.
	w = _world(game, t, col)
	v = w.vehicles[0]
	for s in 60:
		w.step()
	v.pos += Vector3(0, 4, 0)
	v.rot = Basis(-v.rot.x, -v.rot.y, v.rot.z)
	# No throttle: just wait to be put right.
	var righted_at := -1
	var how := "self-righted"
	for s in 900:
		w.step()
		if v.recovery.reset_reason != "":
			how = v.recovery.reset_reason
		if v.rot.y.y > 0.8 and righted_at < 0:
			righted_at = s
	var up_ok := v.rot.y.y > 0.7 and righted_at >= 0
	notes.append("upside down: %s after %.1fs, up=%.2f%s" % [how, righted_at / 60.0, v.rot.y.y, "" if up_ok else " <-"])
	ok = ok and up_ok
	w.clear()

	# Full throttle straight ahead until something stops the car.
	w = _world(game, t, col)
	v = w.vehicles[0]
	var resets := 0
	var reasons := {}
	var moved_after := 0.0
	var after_from := Vector3.ZERO
	for s in 1200:
		v.throttle = 1.0
		w.step()
		if v.recovery.reset_reason != "":
			resets += 1
			reasons[v.recovery.reset_reason] = true
			after_from = v.pos
		elif resets > 0:
			moved_after = maxf(moved_after, v.pos.distance_to(after_from))
	notes.append("wall: resets=%d %s moved after=%.0f" % [resets, reasons.keys(), moved_after])
	ok = ok and (resets == 0 or moved_after > 10.0)
	w.clear()

	print("%s %-12s %s" % ["ok  " if ok else "FAIL", t.folder, "   ".join(notes)])
	return 0 if ok else 1
