extends SceneTree
## Headless check of the tracks' high detail: the splat maps, the tyre ruts
## and, with a Powerslide install, the stones and grass beside the tracks.
## Run: godot --headless --path . --script res://tests/detail_test.gd

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	# Half tarmac, half sand.
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(TrackDetail.SAND_C)
	img.fill_rect(Rect2i(0, 0, 32, 64), TrackDetail.TAR_C)
	var splat := TrackDetail.splat_image(img, [[TrackDetail.ASPHALT, TrackDetail.TAR_C], [TrackDetail.SAND, TrackDetail.SAND_C]])
	_check(splat.get_pixel(20, 64).r > 0.95 and splat.get_pixel(108, 64).g > 0.95, "splat map tells tarmac from sand")
	_check(TrackDetail.rule_for("alpine", "al_tx_ice").has("gloss") and TrackDetail.rule_for("desert", "seaview_b").is_empty(), "ice has a rule, a sign doesn't")
	_check(TrackDetail.wall_for("desert", "hs_walls")[0] == TrackDetail.STONE, "a brick house is brick")
	_check(TrackDetail.wall_for("desert", "seaview_b").is_empty() and TrackDetail.wall_for("desert", "sandt3dcopy").is_empty(), "a sign or the sand is not a wall")
	for l: String in TrackDetail.WALL_LAYERS:
		_check(load("res://assets/walls/%s.webp" % l) is Texture2D, "wall material " + l)

	var ruts := TyreTracks.new()
	ruts.roll(0, Vector3.ZERO, 1.0, 1.0)
	_check(ruts.tile_count() == 0, "no ruts without a material to show them")
	ruts._made = true
	ruts.materials = [ShaderMaterial.new()] as Array[ShaderMaterial]
	for i in 12:
		ruts.roll(0, Vector3(-20 + i * 4, 0, 10), 1.0, 1.0)
	_check(ruts.tile_count() == 2, "a rut crosses from one tile to the next (%d)" % ruts.tile_count())
	var px: PackedByteArray = ruts.near.tiles[Vector2i(0, 0)]
	_check(px[20 * TyreTracks.TILE + 10] < 60, "pressed in (%d)" % px[20 * TyreTracks.TILE + 10])
	_check(px[23 * TyreTracks.TILE + 10] > TyreTracks.FLAT, "with a ridge beside it (%d)" % px[23 * TyreTracks.TILE + 10])
	_check(px[40 * TyreTracks.TILE + 10] == TyreTracks.FLAT, "and flat ground beyond")
	var before := ruts.tile_count()
	ruts.roll(1, Vector3.ZERO, 1.0, 1.0)
	ruts.roll(1, Vector3(150, 0, 0), 1.0, 1.0)
	_check(ruts.tile_count() == before, "none when a car is put back on the track")
	ruts.clear()
	_check(ruts.tile_count() == 0, "a new race starts clean")

	for folder: String in TrackSky.SKIES:
		_check(ResourceLoader.exists("res://assets/sky/%s.webp" % TrackSky.SKIES[folder].sky), "%s has its sky" % folder)
	_check(TrackSky.key("speedway", true) == "speedway_night" and TrackSky.key("mf", true) == "mf", "the night Speedway has its own sky")
	var back := Image.create(8, 80, false, Image.FORMAT_RGBA8)
	back.fill(Color.WHITE)
	back.fill_rect(Rect2i(0, 60, 8, 20), Color.BLACK)
	var mask := TrackSky.skyline_mask(back, 0.5, 0.2)
	_check(mask.get_pixel(4, 40).r < 0.1 and mask.get_pixel(4, 70).r > 0.9, "a backdrop keeps its skyline and loses its sky")

	var dir := GameInstall.find_install_dir()
	if dir != "":
		var game := GameData.new()
		game.open(dir)
		for t: Dictionary in TrackBuilder.list_tracks(game.data):
			if not TrackDetail.has_track(t.folder):
				continue
			var track := TrackBuilder.new().build(game.data, t.folder, t.de2)
			var lines := PackedVector3Array()
			var driver := AIDriverData.load(game.data, t.folder, "medium", 0)
			if driver:
				for p in driver.line_pos:
					lines.append(Coords.position(p))
			var scatter := TrackScatter.new()
			scatter.build(track, t.folder, TrackLighting.analyse(track.mesh), lines)
			var count: int = scatter.get_meta("count", 0)
			var clear := true
			for n in scatter.get_children():
				# (A headless MultiMesh doesn't keep its transforms.)
				for at: Vector3 in n.get_meta("places"):
					for q in lines:
						if Vector2(at.x - q.x, at.z - q.z).length() < TrackScatter.CLEAR - 0.1:
							clear = false
			_check((count > 500 or not t.folder.to_lower() in ["desert", "alpine"]) and clear, "%s: %d stones and tufts, all clear of the line" % [t.folder, count])
			scatter.free()
			track.free()
	print("FAILURES: %d" % failures)
	quit(1 if failures else 0)
