extends SceneTree
## Headless check of controller and keyboard handling in the menus and the
## in-race pause menu, with simulated pad events on device 0.
## Run: godot --headless --path . --script res://tests/input_test.gd

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _button(b: JoyButton, pressed: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = b
	e.pressed = pressed
	Input.parse_input_event(e)


func _axis(a: JoyAxis, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = a
	e.axis_value = v
	Input.parse_input_event(e)


func _tap(b: JoyButton) -> void:
	_button(b, true)
	await process_frame
	await process_frame
	_button(b, false)
	await process_frame
	await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	RaceConfig.menu_state = {}
	var fe: FrontEnd = load("res://scenes/front_end.tscn").instantiate()
	root.add_child(fe)
	await process_frame
	await _tap(JOY_BUTTON_A)
	_check(fe._step == FrontEnd.Step.MODE, "A on the title opens the mode screen")
	var start: int = fe._sel[fe._step]
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_check(fe._sel[fe._step] == start + 1, "a d-pad tap moves one card")
	# A brief stick push moves exactly one card.
	_axis(JOY_AXIS_LEFT_X, -0.9)
	await _wait(0.2)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await process_frame
	_check(fe._sel[fe._step] == start, "a short stick push moves one card")
	await _tap(JOY_BUTTON_A)
	_check(fe._step == FrontEnd.Step.DIFFICULTY, "A on Single Race opens difficulty")
	await _tap(JOY_BUTTON_A)
	_check(fe._step == FrontEnd.Step.TRACK, "A picks a difficulty")
	# Holding the stick repeats, a step at a time, not every frame.
	_axis(JOY_AXIS_LEFT_X, 1.0)
	await _wait(0.8)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await process_frame
	var moved: int = fe._sel[fe._step]
	_check(moved >= 3 and moved <= 6, "holding the stick for 0.8 s moves a few tracks (%d)" % moved)
	var laps := fe._laps_for(fe._items[moved].section)
	await _tap(JOY_BUTTON_DPAD_UP)
	_check(fe._laps_for(fe._items[moved].section) == laps + 1, "d-pad up adds a lap")
	await _tap(JOY_BUTTON_B)
	_check(fe._step == FrontEnd.Step.DIFFICULTY, "B goes back")
	fe.queue_free()
	await process_frame

	# Pause menu.
	var pm := PauseMenu.new()
	root.add_child(pm)
	var resumed := [0]
	var restarts := [0]
	var quits := [0]
	pm.resumed.connect(func() -> void: resumed[0] += 1)
	pm.restart_requested.connect(func() -> void: restarts[0] += 1)
	pm.quit_requested.connect(func() -> void: quits[0] += 1)
	pm.open()
	_check(paused and pm.is_open(), "opening the pause menu pauses the game")
	await _tap(JOY_BUTTON_START)
	_check(not paused and resumed[0] == 1, "Start resumes")
	pm.open()
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	_check(not paused and restarts[0] == 1, "Restart race")
	pm.open()
	_axis(JOY_AXIS_LEFT_Y, 1.0)
	await _wait(0.6)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await process_frame
	await _tap(JOY_BUTTON_A)
	_check(not paused and quits[0] == 1, "Quit to main menu")
	pm.queue_free()

	# In a race: Start pauses physics, AI and timers; Start again resumes.
	var race: Node = load("res://scenes/track_viewer.tscn").instantiate()
	root.add_child(race)
	await _wait(1.0)
	var before: int = race._physics_steps
	await _tap(JOY_BUTTON_START)
	_check(race.pause_menu.is_open() and paused, "Start pauses the race")
	var held: int = race._physics_steps
	await _wait(0.5)
	_check(race._physics_steps == held and held >= before and before > 0, "the race stands still while paused (%d, %d, %d)" % [before, held, race._physics_steps])
	await _tap(JOY_BUTTON_START)
	await _wait(0.3)
	_check(not paused and race._physics_steps > held, "Start resumes the race")
	race.queue_free()
	for k in 5:
		await process_frame
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
