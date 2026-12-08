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
	quit(1 if failures else 0)
