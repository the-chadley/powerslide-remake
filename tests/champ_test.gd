extends SceneTree
## Headless check of the championship: the original's tracks per
## difficulty, points, standings, awards (win, win every race, last every
## race, Ratbag's hot lap), saving a championship in progress, and the menu
## flow into a championship race and back. Uses its own save file.
## Run: godot --headless --path . --script res://tests/champ_test.gd

const TEST_PATH := "user://champ_test.cfg"
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _order(player_place: int, n := 12) -> Array:
	var out := []
	var others := ["frantic", "cyber", "radiation", "zig", "zag", "beryl", "stig", "pepper", "colonel", "furnace", "pablo"]
	for i in n:
		if i == player_place - 1:
			out.append({"driver": "dodgy", "player": true})
		else:
			out.append({"driver": others.pop_front(), "player": false})
	return out


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	SaveData.use_file(TEST_PATH)
	var game := GameData.new()
	game.open(GameInstall.find_install_dir())

	var c := Championship.start(game, 0, "mustang", "mustang", "dodgy")
	_check(c.tracks == PackedStringArray(["desert track parameters", "speedway track parameters", "dam parameters"]),
		"Novice is Sand Blaster, Speedway and the Dam (%s)" % [c.tracks])
	_check(Championship.start(game, 1, "mustang", "mustang", "dodgy").tracks.size() == 5
		and Championship.start(game, 3, "mustang", "mustang", "dodgy").tracks.size() == 8, "5 races on Advanced, 8 on Insane")
	c.add_race(game, _order(1), 70.0)
	c.add_race(game, _order(1), 20.0)
	_check(c.points[Championship.PLAYER] == 20 and c.points["frantic"] == 14 and not c.is_finished(), "10 points a win, 7 for second")
	c.store()
	var back := Championship.current()
	_check(back != null and back.races_done == 2 and back.points[Championship.PLAYER] == 20, "a championship in progress is saved")
	c.add_race(game, _order(1), 39.0)
	_check(c.is_finished() and c.player_place() == 1, "won after 3 races")
	_check(c.awards.has(Championship.WIN) and c.awards.has(Championship.WIN_EVERY)
		and c.awards.has(Championship.HOT_TIME + 2), "awards: the win, every race, and the Dam hot lap (%s)" % [c.awards])
	_check(Championship.award_text(game, Championship.WIN) == "You have been awarded an apple for winning the Novice Championship",
		"award text as the original")
	c.store()
	_check(SaveData.get_progress("awards", []).has(Championship.WIN), "awards are kept")

	var last := Championship.start(game, 2, "orc", "orc", "dodgy")
	for i in 8:
		last.add_race(game, _order(12), 0.0)
	_check(last.is_finished() and last.awards == [Championship.LAST_EVERY] and last.player_place() > 6,
		"last in every race: the brussel sprout (%s)" % [last.awards])
	var expert := Championship.start(game, 2, "orc", "orc", "dodgy")
	for i in 8:
		expert.add_race(game, _order(2 if i == 0 else 1), 0.0)
	_check(expert.awards.has(Championship.WIN + 2) and not expert.awards.has(Championship.WIN_EVERY + 2)
		and expert.awards.has(Championship.EXPERT_CAR + 4), "Expert win in the Orc, not every race (%s)" % [expert.awards])
	Championship.clear_current()
	_check(Championship.current() == null, "retiring clears it")

	# Menus: Championship > Advanced > car > driver > the championship screen.
	RaceConfig.menu_state = {}
	RaceConfig.active = false
	var fe: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(fe)
	await process_frame
	fe._go(FrontEnd.Step.MODE)
	fe._sel[FrontEnd.Step.MODE] = 0
	fe._pick()
	_check(fe._step == FrontEnd.Step.DIFFICULTY and fe._mode == "champ", "Championship asks the difficulty")
	fe._pick()
	_check(fe._step == FrontEnd.Step.CAR, "then the car, no track")
	fe._sel[FrontEnd.Step.CAR] = 1   # Big Heaver
	fe._pick()
	fe._pick()
	_check(fe._step == FrontEnd.Step.CHAMP and fe._champ and fe._champ.tracks.size() == 5 and fe._items.size() == 5,
		"the championship screen with its 5 races")
	await process_frame
	fe._pick()
	_check(fe._loading and RaceConfig.championship and RaceConfig.track_section == "desert track parameters"
		and RaceConfig.car_name.begins_with("mustang"), "race 1 starts on Sand Blaster in the Big Heaver")
	fe.queue_free()
	await process_frame

	# The race scores the round.
	var race: Node = load("res://scenes/track_viewer.tscn").instantiate()
	root.add_child(race)
	for i in 10:
		await process_frame
	race.race.player().best_lap_time = 60.0
	race.race.player().total_time = 200.0
	race._on_player_finished()
	var after := Championship.current()
	_check(after.races_done == 1 and after.history.size() == 1 and after.points.size() == 12, "a finished race scores the round")
	race._on_player_finished()
	_check(Championship.current().races_done == 1, "and only once")
	race.queue_free()
	for i in 10:
		await process_frame

	# Back in the menus: the championship screen, on race 2.
	var fe2: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(fe2)
	await process_frame
	_check(fe2._step == FrontEnd.Step.CHAMP and fe2._sel[FrontEnd.Step.CHAMP] == 1, "back to the championship, race 2 next")
	await process_frame
	fe2._retire()
	fe2._retire()
	_check(Championship.current() == null and fe2._step == FrontEnd.Step.MODE, "retire twice gives it up")
	fe2.queue_free()
	RaceConfig.active = false
	RaceConfig.championship = false
	RaceConfig.menu_state = {}
	for i in 30:
		await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
