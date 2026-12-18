extends SceneTree
## Writes each track's racing line and starting grid, in the original game's
## own coordinates, to tools/video/ps98/lines/<folder>.json for the bot.
## Run: godot --headless --path . --script res://tools/video/ps98/export_lines.gd

func _init() -> void:
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("Powerslide install not found")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tools/video/ps98/lines"))
	for t in game.list_tracks():
		var brain := AIDriverData.load(game.data, t.folder, "hard", 0)
		if brain == null:
			continue
		var line := []
		for v in brain.line_pos:
			line.append([v.x, v.y, v.z])
		var grid := []
		for s in StartGrid.load_raw(game.data, t.folder):
			grid.append([s.pos.x, s.pos.y, s.pos.z])
		var f := FileAccess.open("res://tools/video/ps98/lines/%s.json" % t.folder, FileAccess.WRITE)
		f.store_string(JSON.stringify({"name": t.name, "section": t.section, "line": line, "grid": grid}))
		print(t.folder, " ", line.size())
	quit()
