class_name GameData
extends RefCounted
## Opens the original game's archives and master settings file, and answers
## "which tracks, cars and drivers exist". All reads are from the player's
## install; nothing is copied.

var install_dir := ""
var data := PFArchive.new()    # meshes, textures, track data
var store := PFArchive.new()   # .str settings files
var settings: StrSettings      # powerslide.str


func open(dir: String) -> Error:
	install_dir = dir
	var err := data.open(dir.path_join("data.pf"))
	if err != OK:
		return err
	err = store.open(dir.path_join("store.pf"))
	if err != OK:
		return err
	settings = StrSettings.from_archive(store, "powerslide.str")
	return OK if settings != null else ERR_FILE_CORRUPT


## Tracks as {"section", "name", "folder", "de2"}, in the game's order.
func list_tracks() -> Array:
	var out: Array = []
	for sec in settings.section_names:
		var base := settings.get_string(sec, "base directory").to_lower()
		if not base.contains("tracks"):
			continue
		var folder := settings.get_folder_name(sec, "base directory")
		var de2 := settings.get_string(sec, "de2 filename")
		if de2 == "" or not data.has_file("data/tracks/%s/%s" % [folder, de2]):
			continue
		var display := settings.get_string(sec, "english", sec.trim_suffix(" parameters"))
		# The night Speedway has the same English name as the day one; it
		# isn't in the original's "available tracks" list (a hidden variant).
		if sec.to_lower().contains("night") and not display.to_lower().contains("night"):
			display += " (night)"
		out.append({"section": sec, "name": display, "folder": folder, "de2": de2})
	return out


## Cars as {"section", "name", "folder", "de2", "texture"}.
func list_cars() -> Array:
	var out: Array = []
	for sec in settings.section_names:
		var base := settings.get_string(sec, "base directory").to_lower()
		if not base.contains("cars"):
			continue
		var folder := settings.get_folder_name(sec, "base directory")
		var de2 := settings.get_string(sec, "de2 filename")
		if de2 == "" or not data.has_file("data/cars/%s/%s" % [folder, de2]):
			continue
		out.append({
			"section": sec,
			"name": sec.trim_suffix(" parameters"),
			"folder": folder,
			"de2": de2,
			"texture": settings.get_string(sec, "texture name"),
		})
	return out


## Drivers as {"name", "car"}: each driver has a car and their own paint job,
## stored as data/cars/<car folder>/textures/default/<driver>/.
func list_drivers() -> Array:
	var out: Array = []
	for sec in settings.section_names:
		var car := settings.get_string(sec, "car")
		if car == "":
			continue
		out.append({"name": sec.trim_suffix(" parameters"), "car": car})
	return out


## Paint jobs available for a car folder (driver names plus "base").
func list_skins(car_folder: String) -> PackedStringArray:
	var root := "data/cars/%s/textures/default/" % car_folder.to_lower()
	var seen := {}
	for p in data.list_files(root):
		var skin := p.trim_prefix(root).get_slice("/", 0)
		seen[skin] = true
	var out := PackedStringArray(seen.keys())
	out.sort()
	return out


## Per-car tuning file (wheel positions, mass, gears...), from store.pf.
func car_params(car_folder: String) -> StrSettings:
	return StrSettings.from_archive(store, "data/cars/%s/data/default/params.str" % car_folder)
