extends SceneTree
## Headless check of the front end: every step has its cards, every card's
## original art and text loads, and every driver's car exists, so any pick
## can start a race. Also checks the menus come back on the track screen
## after a race.
## Run: godot --headless --path . --script res://tests/menu_test.gd

func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var fe: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(fe)
	await process_frame
	if fe._error != "":
		printerr("FAIL: ", fe._error)
		quit(1)
		return
	var failures := 0
	var cars := fe.game.list_cars()
	var tracks := fe.game.list_tracks()
	for step in [FrontEnd.Step.MODE, FrontEnd.Step.DIFFICULTY, FrontEnd.Step.TRACK, FrontEnd.Step.CAR]:
		fe._go(step)
		if fe._items.is_empty():
			printerr("FAIL: no cards on ", FrontEnd.STEP_TITLES[step])
			failures += 1
		for item in fe._items:
			var art: String = item.get("strip", item.get("card", ""))
			if fe._art(art) == null:
				printerr("FAIL: art ", art, " for ", item.name)
				failures += 1
			if item.has("stats") and fe._art(item.stats) == null:
				printerr("FAIL: stats ", item.stats)
				failures += 1
		print("%-10s %d cards" % [FrontEnd.STEP_TITLES[step], fe._items.size()])
	fe._go(FrontEnd.Step.TRACK)
	if fe._items.size() != 12:
		printerr("FAIL: expected 12 tracks, got ", fe._items.size())
		failures += 1
	for item in fe._items:
		if item.desc == "" and not item.solo:
			printerr("FAIL: no description for ", item.name)
			failures += 1
	var drivers := 0
	for folder in FrontEnd.CAR_ART:
		fe._car_folder = folder
		fe._go(FrontEnd.Step.DRIVER)
		if fe._items.is_empty():
			printerr("FAIL: no drivers for ", folder)
			failures += 1
		for item in fe._items:
			drivers += 1
			if fe._art(item.card) == null:
				printerr("FAIL: portrait ", item.card, " for ", item.key)
				failures += 1
			var car := fe.game.settings.get_string(item.key + " parameters", "car")
			var found := false
			for c in cars:
				if String(c.name).to_lower() == car.to_lower():
					found = true
			if not found:
				printerr("FAIL: driver ", item.key, " car ", car, " not in the car list")
				failures += 1
		print("%-10s %d drivers" % [folder, fe._items.size()])
	if drivers != 40:
		printerr("FAIL: expected 40 drivers, got ", drivers)
		failures += 1
	# Coming back from a race lands on the track screen with the same picks.
	fe._go(FrontEnd.Step.TRACK)
	fe._track = fe._items[3].key
	fe._sel[FrontEnd.Step.TRACK] = 3
	fe._start_race("dodgy")
	if RaceConfig.car_name != "mustang" or RaceConfig.track_section != String(fe._track.section):
		printerr("FAIL: race config ", RaceConfig.car_name, " ", RaceConfig.track_section)
		failures += 1
	fe._loading = false
	fe.queue_free()
	await process_frame
	var back: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(back)
	await process_frame
	if back._step != FrontEnd.Step.TRACK or back._sel.get(FrontEnd.Step.TRACK, -1) != 3:
		printerr("FAIL: menus did not come back on the same track")
		failures += 1
	# The records table opens on the track screen and closes again.
	back._on_command("alt")
	if not back._records_open:
		printerr("FAIL: X / Delete didn't open the lap records")
		failures += 1
	back._on_command("back")
	if back._records_open or back._step != FrontEnd.Step.TRACK:
		printerr("FAIL: back should close the records and stay on the track screen")
		failures += 1
	# Prompts follow the last device used.
	var key := InputEventKey.new()
	key.pressed = true
	var pad := InputEventJoypadButton.new()
	pad.pressed = true
	Prompts.note(key)
	var kb_bar := Prompts.bar([["Enter", "Select"], ["Esc", "Back"]])
	var changed := Prompts.note(pad)
	var pad_bar := Prompts.bar([["Enter", "Select"], ["Esc", "Back"]])
	if kb_bar != "Enter  Select      Esc  Back" or pad_bar != "A  Select      B  Back" or not changed:
		printerr("FAIL: prompts: '%s' / '%s'" % [kb_bar, pad_bar])
		failures += 1
	Prompts.note(key)
	back.queue_free()
	for k in 5:   # let the audio server drop the menu music's playback
		await process_frame
	RaceConfig.active = false
	RaceConfig.menu_state = {}
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
