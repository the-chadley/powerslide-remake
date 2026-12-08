extends SceneTree
## Headless check of the records and progress file: the original's lap
## record tables seeded from hiscores.str, entering laps (and not in a
## supercar), personal bests, Speedway at night sharing Speedway's table,
## saving and reading back, and a finished race entering its laps. Uses
## its own file, so the player's records are untouched.
## Run: godot --headless --path . --script res://tests/save_test.gd

const TEST_PATH := "user://save_test.cfg"
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	SaveData.use_file(TEST_PATH)
	var game := GameData.new()
	game.open(GameInstall.find_install_dir())
	var desert := "desert track parameters"
	var table := SaveData.records(game, desert)
	_check(table.size() == 12 and is_equal_approx(float(table[0].time), 54.4) and table[0].name == "Rasputin",
		"desert's records start as the original's table (%d entries)" % table.size())
	_check(SaveData.records(game, "stunt track parameters").is_empty(), "stunt starts with no records, as the original")
	_check(SaveData.enter_record(game, desert, "Chad", "pablo", 100.0) == -1, "a slow lap isn't a record")
	_check(SaveData.enter_record(game, desert, "Chad", "pablo", 57.0) == 2, "57 s goes in 3rd")
	_check(SaveData.enter_record(game, desert, "Chad", "pablo", 50.0) == 0, "50 s is the new track record")
	table = SaveData.records(game, desert)
	_check(table.size() == 12 and table[0].name == "Chad" and is_equal_approx(float(table[11].time), 72.0),
		"the table keeps 12, best first")
	_check(SaveData.enter_record(game, "speedway night track parameters", "Chad", "pablo", 13.0) == 0
		and SaveData.records(game, "speedway track parameters")[0].name == "Chad", "night Speedway shares Speedway's table")
	_check(SaveData.enter_lap(desert, "mustang", 60.0) and not SaveData.enter_lap(desert, "mustang", 61.0)
		and SaveData.enter_lap(desert, "mustang", 59.0) and SaveData.best_lap(desert, "mustang") == 59.0, "personal best lap")
	SaveData.enter_lap(desert, "orc", 58.5)
	var any := SaveData.best_lap_any(desert)
	_check(any.time == 58.5 and any.car == "orc", "best lap in any car")
	_check(SaveData.enter_race(desert, 3, 180.0) and not SaveData.enter_race(desert, 3, 181.0)
		and SaveData.best_race(desert, 3) == 180.0 and SaveData.best_race(desert, 5) == 0.0, "best race per lap count")
	SaveData.set_progress("cup", {"round": 2})
	SaveData.save()
	SaveData.use_file(TEST_PATH)   # forget, read back
	_check(SaveData.records(game, desert)[0].name == "Chad" and SaveData.best_lap(desert, "mustang") == 59.0
		and SaveData.get_progress("cup", {}).get("round") == 2, "records and progress survive a save and reload")

	# A finished race enters its best lap and race time.
	GameSettings.ensure_loaded()
	var old_name := GameSettings.player_name
	GameSettings.player_name = "Tester"
	var race: Node = load("res://scenes/track_viewer.tscn").instantiate()
	root.add_child(race)
	for i in 10:
		await process_frame
	var t: LapTracker = race.race.player()
	t.best_lap_time = 40.0
	t.last_lap_time = 40.0
	t.total_time = 130.0
	race._on_player_lap()
	race._on_player_finished()
	var msgs: Array[String] = race.race.messages
	_check(SaveData.records(game, desert)[0].name == "Tester" and SaveData.best_race(desert, race.race.laps) == 130.0,
		"a finished race enters the records")
	_check(msgs.any(func(m: String) -> bool: return m.begins_with("Track record updated"))
		and msgs.any(func(m: String) -> bool: return m.begins_with("Personal best lap")), "and says so (%s)" % [msgs])
	race.queue_free()
	GameSettings.player_name = old_name
	for i in 30:
		await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
