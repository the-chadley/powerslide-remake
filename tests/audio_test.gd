extends SceneTree
## Checks the race audio loads from the install: every .its sample the race
## uses, every car's engine curves (pitch kept in a sane range from idle to
## the limiter), and each track's music. Then drives a short race on one
## track with the audio running and reports which sounds played.
## Run: godot --headless --path . --script res://tests/audio_test.gd -- [--track=desert]

var _failures := 0


func _initialize() -> void:
	await process_frame   # the root is only in the tree once the loop runs
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var want := "desert"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): want = a.substr(8)

	# Shared samples.
	var paths: Array[String] = ["data/sfx/surfaces/8broll0.its", "data/sfx/crashes/8bcrash1.its", "data/sfx/crashes/8bcrash2.its"]
	for q in 7:
		paths.append("data/sfx/surfaces/8bsurf%d.its" % q)
		if q < 6:
			paths.append("data/sfx/surfaces/8bsurfcrash%d.its" % q)
	for i in 3:
		paths.append("data/sfx/beeps/8bst%d.its" % (i + 1))
	var rates := {}
	for p in paths:
		var s := ITSSound.load(game.data, p)
		_check(s != null and s.data.size() > 1000, "sample %s" % p)
		if s:
			rates[p.get_file()] = s.mix_rate
	print("sample rates: ", rates)

	# Engines and their curves.
	var section := ""
	for t in game.list_tracks():
		if t.folder == want: section = t.section
	for c in game.list_cars():
		var setup := VehicleSetup.load(game, c.folder, section)
		var line := "%-14s" % c.name
		for k in 3:
			var s := ITSSound.load(game.data, "data/cars/%s/sfx/enggears/eng_%s.its" % [c.folder, ["low", "mid", "high"][k]], true)
			_check(s != null and s.loop_mode == AudioStreamWAV.LOOP_FORWARD, "%s engine %d" % [c.name, k])
			_check(setup.sound_pitch.size() == 3 and setup.sound_pitch[k].size() == 11, "%s pitch curve %d" % [c.name, k])
			_check(setup.sound_volume.size() == 3 and setup.sound_volume[k].size() == 11, "%s volume curve %d" % [c.name, k])
			if s == null or setup.sound_pitch.size() < 3:
				continue
			var lo := RaceAudio._curve(setup.sound_pitch[k], 1000.0)
			var hi := RaceAudio._curve(setup.sound_pitch[k], 10000.0)
			_check(lo > 0.2 and hi < 3.0 and hi >= lo, "%s engine %d pitch %.2f..%.2f" % [c.name, k, lo, hi])
			line += "  %s %dHz pitch %.2f-%.2f" % [["low", "mid", "high"][k], s.mix_rate, lo, hi]
		print(line)

	# Music per track.
	var seen := {}
	for t in game.list_tracks():
		var cd := int(game.settings.get_string(t.section, "cd track", "0"))
		var path := game.install_dir.path_join("music").path_join("%d.mp3" % cd)
		if seen.has(cd):
			continue
		seen[cd] = true
		var ok := FileAccess.file_exists(path)
		var length := 0.0
		if ok:
			var mp3 := AudioStreamMP3.new()
			mp3.data = FileAccess.get_file_as_bytes(path)
			length = mp3.get_length()
		_check(ok and length > 30.0, "music %d.mp3 (%s)" % [cd, t.folder])
		print("music %d.mp3: %.0f s" % [cd, length])

	_race(game, want, section)
	print("%s audio" % ["ok  " if _failures == 0 else "FAIL"])
	quit(1 if _failures > 0 else 0)


func _race(game: GameData, folder: String, section: String) -> void:
	var track: Dictionary
	for t in game.list_tracks():
		if t.folder == folder: track = t
	var col := TrackCollision.new()
	col.init(DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [folder, track.de2])), game.data, folder)
	var grid := StartGrid.load_raw(game.data, folder)
	var world := PhysicsWorld.new()
	world.track = col
	var nodes: Array[Node3D] = []
	var folders: Array[String] = []
	var cars := game.list_cars()
	var root3d := Node3D.new()
	root.add_child(root3d)
	for i in 4:
		var c: Dictionary = cars[i]
		var v := PhysicsVehicle.new(VehicleSetup.load(game, c.folder, section), col, grid[i].pos, grid[i].rot, grid[i].suspension)
		world.add(v)
		var n := Node3D.new()
		root3d.add_child(n)
		nodes.append(n)
		folders.append(c.folder)
	var player := world.vehicles[3]
	var audio := RaceAudio.new(game.data)
	root.add_child(audio)
	audio.setup_race(world.vehicles, nodes, folders, player, col.terrains)
	world.start_race()
	var surfaces := {}
	var hulls := 0
	for s in 900:
		player.throttle = 1.0
		player.steer_left = s > 300 and s < 420
		world.step()
		audio.update()
		var t := player.w_terrain[1]
		if t >= 0:
			surfaces[t] = surfaces.get(t, 0) + 1
		if player.hull_hit:
			hulls += 1
	var engines := 0
	for e in audio._engines:
		for p in e.players:
			if p and p.playing:
				engines += 1
	_check(engines == 3 + 3, "engine loops playing: %d of 6" % engines)
	print("race on %s: engine loops playing=%d, rear-left wheel surfaces (terrain: steps)=%s, hull hits=%d" % [folder, engines, surfaces, hulls])
	audio.queue_free()
	root3d.queue_free()
	world.clear()


func _check(cond: bool, what: String) -> void:
	if not cond:
		_failures += 1
		print("FAIL ", what)
