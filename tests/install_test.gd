extends SceneTree
## Headless check of finding the player's Powerslide folder: a picked folder
## one level off (inside the install, above it, a Steam library) still finds
## it, and Steam's libraryfolders.vdf is read. Needs no Powerslide install.
## Run: godot --headless --path . --script res://tests/install_test.gd

func _init() -> void:
	var failures := 0
	var root := OS.get_user_data_dir().path_join("install_test")
	var lib := root.path_join("SteamLibrary")
	var game := lib.path_join("steamapps/common/Powerslide")
	DirAccess.make_dir_recursive_absolute(game.path_join("music"))
	for f in ["data.pf", "store.pf"]:
		FileAccess.open(game.path_join(f), FileAccess.WRITE).close()

	var picks := {
		game: game,
		game + "/": game,
		game.replace("/", "\\"): game,
		game.path_join("music"): game,
		game.get_base_dir(): game,
		lib.path_join("steamapps"): game,
		lib: game,
		root: "",
		"": "",
	}
	for pick: String in picks:
		var got := GameInstall.resolve_pick(pick)
		if got.replace("\\", "/") != String(picks[pick]):
			printerr("FAIL: picked '%s', got '%s', want '%s'" % [pick, got, picks[pick]])
			failures += 1

	var vdf := '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"C:\\\\Program Files (x86)\\\\Steam"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"D:\\\\SteamLibrary"\n\t}\n}\n'
	var libs := GameInstall.parse_library_folders(vdf)
	if libs != PackedStringArray(["C:/Program Files (x86)/Steam", "D:/SteamLibrary"]):
		printerr("FAIL: library folders ", libs)
		failures += 1

	for f in ["data.pf", "store.pf"]:
		DirAccess.remove_absolute(game.path_join(f))
	print("install_test: ", "OK" if failures == 0 else "%d failures" % failures)
	quit(1 if failures else 0)
