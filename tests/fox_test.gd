extends SceneTree
## Headless check of Fox and Hounds: the rules (catching passes the fox on,
## the new fox is safe for a moment, first to the target time wins), the
## chasing AI really closes on the fox on both arenas (this is what pins
## ChaseDriver.STEER_SIGN), a full game with AI in every car produces
## catches, and the race scene sets the mode up and shows the fox board.
## Run: godot --headless --path . --script res://tests/fox_test.gd

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	# Rules.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var r := FoxHounds.new(3, 10.0, rng)
	r.fox = 0
	r.fox_since = -10.0   # past the opening head start
	var far: Array[Vector3] = [Vector3.ZERO, Vector3(100, 0, 0), Vector3(0, 0, 100)]
	for i in 60:
		r.step(far, 1.0 / 60.0)
	_check(r.fox == 0 and is_equal_approx(r.fox_time[0], 1.0), "the fox banks time while free")
	var close: Array[Vector3] = [Vector3.ZERO, Vector3(5, 0, 0), Vector3(0, 0, 100)]
	r.step(close, 1.0 / 60.0)
	_check(r.fox == 1 and r.catches.size() == 1, "touching the fox makes you the fox")
	var back: Array[Vector3] = [Vector3(5, 0, 0), Vector3(5, 0, 1), Vector3(0, 0, 100)]
	for i in 60:
		r.step(back, 1.0 / 60.0)
	_check(r.fox == 1, "the new fox is safe for %d s" % FoxHounds.IMMUNE_SECONDS)
	for i in 300:
		r.step(back, 1.0 / 60.0)
	_check(r.fox == 0, "then it can be caught back")
	var w := FoxHounds.new(2, 2.0, rng)
	w.fox = 1
	for i in 200:
		w.step(far.slice(0, 2), 1.0 / 60.0)
	_check(w.is_over() and w.winner == 1 and w.standings()[0].index == 1, "first to the target time wins")

	var game := GameData.new()
	game.open(GameInstall.find_install_dir())
	for t in game.list_tracks():
		var sec := String(t.section).to_lower()
		if sec.begins_with("foxnhound"):
			_chase(game, t)
			_game(game, t)

	# Menus: Fox and Hounds > difficulty > the two arenas, up/down sets the time.
	RaceConfig.menu_state = {}
	RaceConfig.active = false
	var fe: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(fe)
	await process_frame
	fe._go(FrontEnd.Step.MODE)
	fe._sel[FrontEnd.Step.MODE] = fe._items.map(func(it: Dictionary) -> String: return str(it.key)).find("fox")
	fe._pick()
	fe._pick()
	_check(fe._step == FrontEnd.Step.TRACK and fe._items.size() == 2, "Fox and Hounds offers its two arenas")
	fe._on_command("up")
	fe._on_command("up")
	fe._pick()
	fe._pick()
	fe._pick()
	_check(fe._loading and RaceConfig.fox_minutes == 4 and RaceConfig.track_folder.begins_with("foxnhound"),
		"up twice: 4 minutes, and the game starts (%d min, %s)" % [RaceConfig.fox_minutes, RaceConfig.track_folder])
	fe.queue_free()
	await process_frame

	# The race scene in fox mode.
	RaceConfig.active = true
	RaceConfig.track_folder = "foxnhound1"
	RaceConfig.track_section = ""
	RaceConfig.car_name = "feral max"
	RaceConfig.skin = ""
	RaceConfig.difficulty = "medium"
	RaceConfig.laps = 0
	RaceConfig.time_trial = false
	RaceConfig.championship = false
	RaceConfig.fox_minutes = 1
	var race: Node = load("res://scenes/track_viewer.tscn").instantiate()
	root.add_child(race)
	for i in 10:
		await process_frame
	# The loading screen holds the race until it has faded.
	_check(is_instance_valid(race._loading) and paused, "the loading screen is up and holds the race")
	while is_instance_valid(race._loading):
		await process_frame
	_check(not paused, "then the race goes")
	var chasers := 0
	for v: PhysicsVehicle in race.world.vehicles:
		if v.ai is ChaseDriver:
			chasers += 1
	_check(race.fox != null and race.race == null and race.world.vehicles.size() == 4 and chasers == 3,
		"the scene: 4 cars, 3 chasing AI, no lap race (%d cars, %d chasers)" % [race.world.vehicles.size(), chasers])
	_check(race.fox_hud.visible and race._fox_marker.visible, "fox HUD and marker are up")
	race.world.start_race()
	race.fox.fox_time[race.fox.fox] = 59.9
	for i in 20:
		await physics_frame
	_check(race.fox.is_over() and race._finish_handled, "the game ends at the target time")
	race._show_results()
	_check(race.results.visible, "the fox board comes up")
	race.queue_free()
	RaceConfig.active = false
	RaceConfig.fox_minutes = 0
	for i in 30:
		await process_frame
	print("FAILURES: ", failures)
	quit(1 if failures else 0)


func _world(game: GameData, t: Dictionary) -> Array:
	var col := TrackCollision.new()
	col.init(DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2])), game.data, t.folder)
	var grid := StartGrid.load_raw(game.data, t.folder)
	var world := PhysicsWorld.new()
	world.track = col
	var lt := LapTrack.load(game.data, t.folder)
	return [world, grid, lt.positions if lt else PackedVector3Array()]


func _car(game: GameData, t: Dictionary, world: PhysicsWorld, g: Dictionary) -> PhysicsVehicle:
	var v := PhysicsVehicle.new(VehicleSetup.load(game, game.list_cars()[0].folder, t.section), world.track, g.pos, g.rot, g.suspension)
	world.add(v)
	return v


## One hound chasing a fox that sits still somewhere off its nose: it must
## close the gap and catch it.
func _chase(game: GameData, t: Dictionary) -> void:
	var made := _world(game, t)
	var world: PhysicsWorld = made[0]
	var grid: Array = made[1]
	var fox_car := _car(game, t, world, grid[grid.size() - 1])
	var hound := _car(game, t, world, grid[0])
	var rules := FoxHounds.new(2, 600.0, RandomNumberGenerator.new())
	rules.fox = 0
	rules.fox_since = -10.0
	ChaseDriver.new(AIDriverData.load(game.data, t.folder, "medium", 0), hound, rules, 1, made[2])
	for s in 120:
		world.step()
	world.start_race()
	var start := hound.pos.distance_to(fox_car.pos)
	var closest := start
	var s := 0
	while s < 60 * 40 and rules.fox == 0:
		world.step()
		rules.step([fox_car.pos, hound.pos] as Array[Vector3], 1.0 / 60.0)
		closest = minf(closest, hound.pos.distance_to(fox_car.pos))
		s += 1
	_check(rules.fox == 1, "%s: a hound catches a parked fox %d units away (closest %.0f, %.1f s)" % [t.folder, start, closest, s / 60.0])
	world.clear()


## A whole game, AI in all 8 cars: the fox changes hands.
func _game(game: GameData, t: Dictionary) -> void:
	var made := _world(game, t)
	var world: PhysicsWorld = made[0]
	var grid: Array = made[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var rules := FoxHounds.new(mini(8, grid.size()), 600.0, rng)
	for i in rules.cars:
		var v := _car(game, t, world, grid[i])
		ChaseDriver.new(AIDriverData.load(game.data, t.folder, "medium", i), v, rules, i, made[2])
	for s in 120:
		world.step()
	world.start_race()
	var t0 := Time.get_ticks_msec()
	for s in 60 * 90:
		world.step()
		var pos: Array[Vector3] = []
		for v in world.vehicles:
			pos.append(v.pos)
		rules.step(pos, 1.0 / 60.0)
	var holders := {}
	for c in rules.catches:
		holders[c[1]] = true
	_check(rules.catches.size() >= 3 and holders.size() >= 2,
		"%s: 90 s of AI play, %d catches between %d cars [%.1f s wall]" % [t.folder, rules.catches.size(), holders.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	world.clear()
