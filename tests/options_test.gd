extends SceneTree
## Headless check of the settings file and the Options screen: saving and
## reloading, volume sliders on the audio buses, rebinding keys and
## controller inputs (with swaps), the bound controls driving a car,
## Options from the pause menu, and manual gears reaching the race.
## Uses its own settings file, so the player's own settings are untouched.
## Run: godot --headless --path . --script res://tests/options_test.gd

const TEST_PATH := "user://settings_test.cfg"
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _key(k: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = pressed
	Input.parse_input_event(e)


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


func _frames(n := 3) -> void:
	for i in n:
		await process_frame


func _tap_key(k: Key) -> void:
	_key(k, true)
	await _frames()
	_key(k, false)
	await _frames()


func _tap(b: JoyButton) -> void:
	_button(b, true)
	await _frames()
	_button(b, false)
	await _frames()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	GameSettings.use_file(TEST_PATH)
	_check(GameSettings.file_path() == TEST_PATH, "test settings file in use")
	GameSettings.reset_to_defaults()
	_check(GameSettings.key_of("accelerate") == KEY_UP and GameSettings.pad_of("handbrake") == "button:%d" % JOY_BUTTON_A,
		"default bindings")
	_check(AudioServer.get_bus_index("Music") > 0 and AudioServer.get_bus_index("Effects") > 0, "music and effects buses")

	# Save and read back.
	GameSettings.transmission = "manual"
	GameSettings.music = 3
	GameSettings.music_choice = 4
	GameSettings.window_size = Vector2i(2560, 1440)
	GameSettings.set_key("handbrake", KEY_SHIFT)
	GameSettings.render_scale = 2
	GameSettings.show_fps = true
	GameSettings.save()
	GameSettings.render_scale = 0
	GameSettings.show_fps = false
	GameSettings.transmission = "auto"
	GameSettings.music = 9
	GameSettings.reset_to_defaults(true)
	GameSettings.reload_file()
	_check(GameSettings.transmission == "manual" and GameSettings.music == 3 and GameSettings.music_choice == 4
		and GameSettings.window_size == Vector2i(2560, 1440), "settings survive a save and reload")
	_check(GameSettings.key_of("handbrake") == KEY_SHIFT, "a rebound key survives a save and reload")
	_check(GameSettings.render_scale == 2 and GameSettings.show_fps, "render scale and FPS counter survive a save and reload")
	var vp := get_root()
	GameSettings.apply_display(vp, true)
	_check(is_equal_approx(vp.scaling_3d_scale, 0.75), "render scale applies to the 3D view")
	_check(GameSettings.music_track(7) == 5 and (func() -> bool:
		GameSettings.music_choice = 0
		return GameSettings.music_track(7) == 7).call(), "race music choice picks the mp3")
	GameSettings.reset_to_defaults()

	# The Options screen.
	var om := OptionsMenu.new()
	root.add_child(om)
	om.open()
	await _frames()
	_check(om._tab == 0 and om._rows.size() == 6, "opens on the Game tab")
	await _tap(JOY_BUTTON_RIGHT_SHOULDER)
	await _tap(JOY_BUTTON_RIGHT_SHOULDER)
	_check(om._tab == 2, "RB moves through the tabs")
	var music_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))
	await _tap(JOY_BUTTON_DPAD_LEFT)
	_check(GameSettings.master == 9 and AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")) < music_db,
		"left turns the master volume down on the bus")
	for i in 9:
		await _tap(JOY_BUTTON_DPAD_LEFT)
	_check(GameSettings.master == 0 and AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "volume 0 mutes")
	await _tap(JOY_BUTTON_LEFT_SHOULDER)
	await _tap(JOY_BUTTON_LEFT_SHOULDER)
	# Type a name.
	await _tap_key(KEY_ENTER)
	for c in ["BACKSPACE", "BACKSPACE", "BACKSPACE", "BACKSPACE", "BACKSPACE", "BACKSPACE"]:
		await _tap_key(KEY_BACKSPACE)
	for k: Key in [KEY_R, KEY_A, KEY_S, KEY_P]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.unicode = OS.get_keycode_string(k).unicode_at(0)
		e.pressed = true
		Input.parse_input_event(e)
		await _frames(2)
	await _tap_key(KEY_ENTER)
	_check(GameSettings.player_name == "RASP" and om._capture == "", "typing a name for the lap records")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_check(GameSettings.transmission == "manual", "right changes the transmission")

	# Rebind accelerate to W from the keyboard column.
	await _tap(JOY_BUTTON_LEFT_SHOULDER)
	_check(om._tab == 4, "LB wraps round to Controls")
	_key(KEY_ENTER, true)
	await _frames()
	_key(KEY_ENTER, false)
	await _frames()
	_check(om._capture == "accelerate", "Enter starts rebinding accelerate")
	await _tap_key(KEY_W)
	_check(om._capture == "" and GameSettings.key_of("accelerate") == KEY_W, "W is now accelerate")
	# Taking a key that's in use swaps the two.
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_key(KEY_ENTER, true)
	await _frames()
	_key(KEY_ENTER, false)
	await _frames()
	await _tap_key(KEY_W)
	_check(GameSettings.key_of("brake") == KEY_W and GameSettings.key_of("accelerate") == KEY_DOWN,
		"binding a key in use swaps it")
	# Reserved keys are refused.
	_key(KEY_ENTER, true)
	await _frames()
	_key(KEY_ENTER, false)
	await _frames()
	await _tap_key(KEY_F1)
	_check(om._capture == "brake" and GameSettings.key_of("brake") == KEY_W, "F1 can't be bound")
	await _tap_key(KEY_ESCAPE)
	_check(om._capture == "" and om.is_open(), "Esc cancels rebinding")
	# Controller column: handbrake (row 4) to B, then to the right trigger.
	for i in 3:
		await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_A)
	_check(om._capture == "handbrake" and om._col == 1, "A starts rebinding the controller handbrake")
	await _tap(JOY_BUTTON_B)
	_check(GameSettings.pad_of("handbrake") == "button:%d" % JOY_BUTTON_B, "B is now the handbrake")
	await _tap(JOY_BUTTON_A)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await _frames()
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _frames()
	_check(GameSettings.pad_of("handbrake") == "axis:%d:1" % JOY_AXIS_TRIGGER_RIGHT
		and GameSettings.pad_of("accelerate") == "button:%d" % JOY_BUTTON_B, "RT to the handbrake swaps with accelerate")
	# The bindings drive: keys, buttons and triggers (menu input off, so B
	# doesn't close the screen).
	om._menu.enabled = false
	_key(KEY_W, true)
	_button(JOY_BUTTON_B, true)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.8)
	await _frames()
	_check(GameSettings.pressed("brake") and GameSettings.pressed("accelerate") and GameSettings.strength("handbrake") > 0.7,
		"bound key, button and trigger read as pressed")
	_key(KEY_W, false)
	_button(JOY_BUTTON_B, false)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_LEFT_X, -0.1)
	await _frames()
	_check(not GameSettings.pressed("brake") and GameSettings.strength("steer_left") == 0.0, "released, and the stick dead zone holds")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await _frames()
	om._menu.enabled = true
	# Reset controls (last row).
	for i in 12:
		await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	_check(GameSettings.key_of("accelerate") == KEY_UP and GameSettings.pad_of("handbrake") == "button:%d" % JOY_BUTTON_A,
		"reset controls to defaults")
	await _tap(JOY_BUTTON_B)
	_check(not om.is_open() and FileAccess.file_exists(TEST_PATH), "B closes and saves")
	om.queue_free()

	# From the pause menu: Options keeps the race paused; closing returns.
	var pm := PauseMenu.new()
	root.add_child(pm)
	pm.open()
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	_check(pm.options.is_open() and paused, "Options from the pause menu, still paused")
	await _tap(JOY_BUTTON_B)
	_check(not pm.options.is_open() and pm.is_open() and paused, "closing Options returns to the pause menu")
	await _tap(JOY_BUTTON_START)
	_check(not paused, "Start resumes")
	pm.queue_free()

	# Manual gears reach the race, and the menus' settings apply there.
	GameSettings.transmission = "manual"
	GameSettings.hud_style = 1
	GameSettings.camera = 0
	var race: Node = load("res://scenes/track_viewer.tscn").instantiate()
	root.add_child(race)
	await _frames(10)
	_check(race.player and not race.player.engine.automatic, "manual transmission in the race")
	_check(race.hud_mode == 1 and race.race_cam.view == 0, "HUD style and starting camera from the settings")
	GameSettings.transmission = "auto"
	race._apply_settings()
	_check(race.player.engine.automatic, "changing it from the pause menu applies at once")
	race.queue_free()
	await _frames(30)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
