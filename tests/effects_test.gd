extends SceneTree
## Headless check of the wheel effects (dust, snow, smoke, skid marks).
##   1. Parses a made-up partgraph.txt and checks the numbers come out right
##      (needs no install).
##   2. With the install: prints each track's partgraph surfaces, then drives
##      the pole car flat out with a handbrake slide and a remote copy of
##      another car, and checks that something was thrown up and that the
##      effects never touched the physics.
## Run: godot --headless --path . --script res://tests/effects_test.gd [-- --track=<section>]

const SAMPLE := """200 180 140 150 130 100
1
2
AGESTEP 0.05
DRAG 0.9
GRAVITY 0.3
C1 1
C2 1
C3 1
RANDMAX 10
WIDTH 2
ALPHA 0.5
SIZE 3
SKID 0 0 1 2 3 4 4 4 4 4 4
x
y
10 10 10 20 20 20
0
0
0
0
0
0
0
0
0
0
0
SKID 0 0 0 0 0 0 0 0 0 0 0
x
y
"""


func _init() -> void:
	var failures := _parse_test()
	var dir := GameInstall.find_install_dir()
	if dir == "":
		print("No Powerslide install: only the parser was checked")
		quit(1 if failures > 0 else 0)
		return
	var game := GameData.new()
	if game.open(dir) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var want := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="):
			want = a.substr(8)
	for t in game.list_tracks():
		if want != "" and t.section != want and t.folder != want:
			continue
		failures += _track_test(game, t)
	print("effects_test: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)


func _parse_test() -> int:
	var f := 0
	var g := PartGraph.parse(SAMPLE)
	var s0 := g.surface(0)
	var s1 := g.surface(1)
	if not g.loaded:
		printerr("FAIL: sample not loaded"); f += 1
	if not s0.visible or s1.visible:
		printerr("FAIL: visibility ", s0.visible, " ", s1.visible); f += 1
	if not (s0.color_start as Color).is_equal_approx(Color8(200, 180, 140)):
		printerr("FAIL: colour ", s0.color_start); f += 1
	if not is_equal_approx(s0.size, 3.0) or not is_equal_approx(s0.alpha, 0.5):
		printerr("FAIL: alpha/size after WIDTH ", s0.alpha, " ", s0.size); f += 1
	if not is_equal_approx(g.amount(0, 1.0), 1.0) or not is_equal_approx(g.amount(0, 0.35), 0.625):
		printerr("FAIL: skid curve ", g.amount(0, 1.0), " ", g.amount(0, 0.35)); f += 1
	if g.amount(1, 1.0) != 0.0 or g.amount(-1, 1.0) != 0.0:
		printerr("FAIL: hard surface throws dust"); f += 1
	print("partgraph parser: %s" % ("ok" if f == 0 else "FAILED"))
	return f


func _track_test(game: GameData, t: Dictionary) -> int:
	var graph := PartGraph.load_track(game.data, t.folder)
	var de2 := DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2]))
	var col := TrackCollision.new()
	col.init(de2, game.data, t.folder)
	var soft := RaceEffects._softness_table(col, graph)
	print("%s (%s): partgraph %s" % [t.name, t.folder, "found" if graph.loaded else "MISSING"])
	for i in PartGraph.TYPES:
		var s := graph.surface(i)
		if s.visible:
			print("  terrain %2d  soft=%.2f roll=%s  %s -> %s  skid=%s  drag=%s gravity=%s size=%s" % [i, soft[i], col.terrain(i).roll,
				(s.color_start as Color).to_html(false), (s.color_end as Color).to_html(false),
				s.skid, s.drag, s.gravity, s.size])

	var grid := StartGrid.load_raw(game.data, t.folder)
	if grid.size() < 2:
		return 0
	var cars := game.list_cars()
	var setup := VehicleSetup.load(game, cars[0].folder, t.section)
	# Two identical worlds; only one gets effects. They must stay identical.
	var worlds: Array[PhysicsWorld] = []
	for w in 2:
		var world := PhysicsWorld.new()
		world.track = col
		world.recovery_enabled = false
		for i in 2:
			world.add(PhysicsVehicle.new(setup, col, grid[i].pos, grid[i].rot, grid[i].suspension))
		world.start_race()
		worlds.append(world)
	var fx := RaceEffects.new()
	root.add_child(fx)
	fx.setup(worlds[0].vehicles, col, graph, game.data, t.folder)
	# The second car is shown as if it came over the network.
	var mirror := PhysicsVehicle.new(setup, col, grid[1].pos, grid[1].rot, grid[1].suspension)
	mirror.remote = true
	var fx_remote := RaceEffects.new()
	root.add_child(fx_remote)
	var remote_cars: Array[PhysicsVehicle] = [mirror]
	fx_remote.setup(remote_cars, col, graph)

	for s in 480:
		for world in worlds:
			var v := world.vehicles[0]
			v.throttle = 1.0 if s > 20 else 0.0
			v.steer_left = s > 120 and s < 300
			v.hand_brakes = 1.0 if s > 150 and s < 200 else 0.0
			var o := world.vehicles[1]
			o.throttle = 1.0 if s > 20 else 0.0
			o.steer_right = s > 200
			world.step()
		var src := worlds[0].vehicles[1]
		var st := NetCar.pack(src)
		var nc := NetCar.new(mirror)
		nc.push(s, st, s)
		nc._pose(st)
		var cam := Coords.position(worlds[0].vehicles[0].pos) + Vector3(0, 3, 6)
		fx.step(cam)
		fx_remote.step(cam)
		fx.puffs.advance(1.0 / 60.0)
		fx.skids.advance(1.0 / 60.0)

	var f := 0
	var a := worlds[0].vehicles[0]
	var b := worlds[1].vehicles[0]
	if not a.pos.is_equal_approx(b.pos) or not a.rot.is_equal_approx(b.rot):
		printerr("FAIL: effects changed the physics on ", t.folder); f += 1
	print("  local:  dust=%d smoke=%d exhaust=%d skid=%d (live puffs %d, marks %d)" % [
		fx.counts.dust, fx.counts.smoke, fx.counts.exhaust, fx.counts.skid, fx.puffs.used(), fx.skids.used()])
	print("  light: track reference %.2f, under the car at the end %s, ground colour %s" % [
		fx._light_ref, fx._state[0].light, (fx._state[0].ground as Color).to_html(false)])
	print("  remote: dust=%d smoke=%d exhaust=%d skid=%d" % [
		fx_remote.counts.dust, fx_remote.counts.smoke, fx_remote.counts.exhaust, fx_remote.counts.skid])
	if fx.counts.dust + fx.counts.smoke + fx.counts.skid == 0:
		printerr("FAIL: a handbrake slide on %s threw nothing up" % t.folder); f += 1
	fx.queue_free()
	fx_remote.queue_free()
	return f
