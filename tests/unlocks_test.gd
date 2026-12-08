extends SceneTree
## Headless check of the optional original unlocks: off, everything is
## open; on, a fresh save has three tracks, four cars and Novice, and each
## championship win opens what the original opened. Uses its own save and
## settings files.
## Run: godot --headless --path . --script res://tests/unlocks_test.gd

const SAVE := "user://unlocks_test.cfg"
const SETTINGS := "user://unlocks_settings_test.cfg"
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _open(fe: FrontEnd, step: FrontEnd.Step) -> PackedStringArray:
	fe._sel.erase(step)
	fe._go(step)
	var out := PackedStringArray()
	for it in fe._items:
		if it.enabled:
			out.append(str(it.key.folder) if it.key is Dictionary else str(it.key))
	return out


func _run() -> void:
	for p in [SAVE, SETTINGS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	SaveData.use_file(SAVE)
	GameSettings.use_file(SETTINGS)
	_check(not GameSettings.original_unlocks, "off by default")
	RaceConfig.menu_state = {}
	RaceConfig.active = false
	var fe: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(fe)
	await process_frame
	fe._mode = "single"
	_check(_open(fe, FrontEnd.Step.TRACK).size() == 12 and _open(fe, FrontEnd.Step.CAR).size() == 7, "off: every track and car")

	GameSettings.original_unlocks = true
	_check(_open(fe, FrontEnd.Step.DIFFICULTY) == PackedStringArray(["0"]), "on: Novice only")
	var tracks := _open(fe, FrontEnd.Step.TRACK)
	_check(tracks.size() == 5, "on: 3 tracks and the 2 fox arenas (%s)" % [tracks])
	var cars := _open(fe, FrontEnd.Step.CAR)
	_check(cars == PackedStringArray(["feral max", "mustang", "exotic", "orc"]), "on: four cars (%s)" % [cars])
	_check(fe._items[fe._sel[FrontEnd.Step.CAR]].enabled, "the cursor starts on an open card")
	SaveData.set_progress("awards", [Championship.WIN])
	_check(_open(fe, FrontEnd.Step.TRACK).size() == 7 and _open(fe, FrontEnd.Step.DIFFICULTY).size() == 2, "Novice win: 2 more tracks and Advanced")
	SaveData.set_progress("awards", [Championship.WIN, Championship.WIN + 1])
	_check(_open(fe, FrontEnd.Step.TRACK).size() == 11 and _open(fe, FrontEnd.Step.CAR).size() == 6, "Advanced win: 4 more tracks, Pickup and Skeeto")
	SaveData.set_progress("awards", [Championship.WIN, Championship.WIN + 1, Championship.WIN + 2])
	_check(_open(fe, FrontEnd.Step.TRACK).size() == 12 and _open(fe, FrontEnd.Step.CAR).size() == 7
		and _open(fe, FrontEnd.Step.DIFFICULTY).size() == 4, "Expert win: everything")
	fe.queue_free()
	GameSettings.original_unlocks = false
	GameSettings.use_file(GameSettings.PATH)
	SaveData.use_file("user://save.cfg")
	for i in 30:
		await process_frame
	for p in [SAVE, SETTINGS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
