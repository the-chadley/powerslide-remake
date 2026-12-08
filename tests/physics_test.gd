extends SceneTree
## Headless physics check: drops the grid on a track and drives the pole car.
## Run: godot --headless --path . --script res://tests/physics_test.gd -- --track=<section>

func _init() -> void:
	var dir := GameInstall.find_install_dir()
	var game := GameData.new()
	if game.open(dir) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var want := ""
	var steps := 600
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="):
			want = a.substr(8)
		elif a.begins_with("--steps="):
			steps = int(a.substr(8))
	var tracks := game.list_tracks()
	var failures := 0
	for t in tracks:
		if want != "" and t.section != want and t.folder != want:
			continue
		failures += _run(game, t, steps)
	quit(1 if failures > 0 else 0)


func _run(game: GameData, t: Dictionary, steps: int) -> int:
	var t0 := Time.get_ticks_msec()
	var de2 := DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2]))
	var col := TrackCollision.new()
	col.init(de2, game.data, t.folder)
	var grid := StartGrid.load_raw(game.data, t.folder)
	var world := PhysicsWorld.new()
	world.track = col
	world.recovery_enabled = false   # the original's physics only
	var cars := game.list_cars()
	for i in grid.size():
		var car: Dictionary = cars[i % cars.size()]
		var setup := VehicleSetup.load(game, car.folder, t.section)
		var v := PhysicsVehicle.new(setup, col, grid[i].pos, grid[i].rot, grid[i].suspension)
		world.add(v)
	var setup_ms := Time.get_ticks_msec() - t0
	var player := world.vehicles[0]
	# Everyone is live; the rest of the grid sits on the handbrake.
	world.start_race()
	for v in world.vehicles:
		if v != player:
			v.hand_brakes = 1.0
	var start := player.pos
	var start_heading := player.rot.z
	t0 = Time.get_ticks_msec()
	var min_y := INF
	var upright := true
	var max_speed := 0.0
	var grid_drift := 0.0
	for s in steps:
		player.throttle = 1.0 if s > 30 else 0.0
		world.step()
		# Parked cars must settle on their start spots. Judged over the first
		# 2 s: later, on ice or steep mud, a car on the handbrake can slide.
		if s == 120:
			for i in range(1, world.vehicles.size()):
				grid_drift = maxf(grid_drift, (world.vehicles[i].pos - grid[i].pos).length())
		min_y = minf(min_y, player.pos.y)
		max_speed = maxf(max_speed, player.speedometer())
		# Driving straight eventually meets a wall; judge the first 2.5 s.
		if s < 150 and player.rot.y.y < 0.7:
			upright = false
		if s % 60 == 0:
			print("  t=%4.1fs pos=%s speed=%5.1f gear=%d rpm=%5.0f susp=%s up=%s" % [
				s / 60.0, player.pos.snappedf(0.1), player.speedometer(), player.engine.gear,
				player.engine.rpm, player.w_susp_height, player.rot.y.snappedf(0.01)])
	var run_ms := Time.get_ticks_msec() - t0
	var moved := (player.pos - start).length()
	# Steering: holding left must turn the car to the left (towards -X in
	# the game's space, where +X is the car's right).
	player.reposition_to_start()
	var heading_change := 0.0
	for s in 120:
		player.throttle = 1.0
		player.steer_left = s >= 90
		if s == 90:
			start_heading = player.rot.z
		world.step()
	heading_change = start_heading.signed_angle_to(player.rot.z, Vector3.UP)
	# Luge is ice all over: cars slide on the grid and turn less.
	var ice: bool = t.folder == "luge"
	var turns_left := heading_change < (-0.05 if ice else -0.1)
	player.steer_left = false
	var ok := moved > 50.0 and upright and grid_drift < (4.0 if ice else 2.0) and player.pos.is_finite() and turns_left
	print("%s %-14s cars=%d setup=%dms %d steps=%dms (%.2f ms/step) moved=%.1f top=%.1f grid_drift=%.2f upright=%s left_turn=%.2f" % [
		"ok  " if ok else "FAIL", t.folder, world.vehicles.size(), setup_ms, steps, run_ms,
		float(run_ms) / steps, moved, max_speed, grid_drift, upright, heading_change])
	world.clear()
	return 0 if ok else 1
