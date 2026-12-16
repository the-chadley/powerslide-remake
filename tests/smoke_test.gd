extends SceneTree
## Headless check that every track in the install parses and builds.
## Run: godot --headless --path . --script res://tests/smoke_test.gd

func _init() -> void:
	var dir := GameInstall.find_install_dir()
	if dir == "":
		printerr("FAIL: Powerslide install not found")
		quit(1)
		return
	var archive := PFArchive.new()
	var err := archive.open(dir.path_join("data.pf"))
	if err != OK:
		printerr("FAIL: open data.pf: ", error_string(err))
		quit(1)
		return
	print("data.pf: %d files" % archive.list_files().size())

	var failures := 0
	for t in TrackBuilder.list_tracks(archive):
		var start := Time.get_ticks_msec()
		var bytes := archive.read_file("data/tracks/%s/%s" % [t.folder, t.de2])
		var de2 := DE2Mesh.parse(bytes)
		if de2 == null:
			printerr("FAIL: ", t.de2)
			failures += 1
			continue
		var mesh := TrackBuilder.build_mesh(de2)
		var missing := 0
		for s in mesh.get_surface_count():
			if TexImage.load_from_archive(archive, "data/tracks/%s/textures" % t.folder, mesh.surface_get_name(s)) == null:
				missing += 1
		print("%-14s %-22s verts=%d parts=%d lods=%d surfaces=%d missing_tex=%d %dms" % [
			t.folder, t.de2, de2.vertices.size(), de2.parts.size(), de2.highest_lod_parts.size(),
			mesh.get_surface_count(), missing, Time.get_ticks_msec() - start])

	var game := GameData.new()
	if game.open(dir) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	print("powerslide.str: %d tracks, %d cars, %d drivers" % [
		game.list_tracks().size(), game.list_cars().size(), game.list_drivers().size()])
	var builder := CarBuilder.new()
	for car in game.list_cars():
		var skins := game.list_skins(car.folder)
		var missing_skins := 0
		for skin in skins:
			if TexImage.load_from_archive(game.data, "data/cars/%s/textures/default/%s" % [car.folder, skin], String(car.texture).to_lower()) == null:
				missing_skins += 1
		var node := builder.build(game, car, skins[0] if skins.size() > 0 else "base")
		var wheels := 0
		if node:
			for child in node.get_children():
				if String(child.name).begins_with("Wheel"):
					wheels += 1
			node.free()
		else:
			failures += 1
		var params := game.car_params(car.folder)
		print("%-10s %-14s wheels=%d skins=%d missing_skins=%d wheelbase_front=%s" % [
			car.name, car.de2, wheels, skins.size(), missing_skins,
			params.get_vector3("", "wheelbase front") if params else "none"])
		if wheels != 4 or missing_skins > 0 or params == null:
			failures += 1
	for t in game.list_tracks():
		var g := StartGrid.load(game.data, t.folder)
		if g.size() != StartGrid.MAX_SLOTS:
			printerr("FAIL: %s start grid has %d slots" % [t.folder, g.size()])
			failures += 1
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
