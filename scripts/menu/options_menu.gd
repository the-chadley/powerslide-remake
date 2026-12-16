class_name OptionsMenu
extends Control
## The Options screen, from the main menu or the pause menu: Game,
## Display, Sound, HUD and Controls tabs over GameSettings. Every change
## applies at once and is saved when the screen closes.
##   Up / Down choose a row, Left / Right change it (or pick the keyboard
##   or controller column on a control), Enter / A rebinds a control,
##   Page Up / Page Down or LB / RB switch tabs, Esc / B / Start close.
## While rebinding, the next key, button, trigger or stick push is taken;
## Esc cancels. The mouse works throughout.

signal closed

const TABS := ["Game", "Display", "Sound", "HUD", "Controls"]
const ORANGE := Color(1.0, 0.55, 0.15)
const CREAM := Color(0.96, 0.91, 0.80)
const MUTED := Color(0.75, 0.66, 0.56)
const PANEL := Vector2(1280, 860)

var _tab := 0
var _row := 0
var _col := 0                 # controls: 0 keyboard, 1 controller
var _rows: Array[Dictionary] = []
var _menu: MenuInput
var _title_font: Font
var _capture := ""            # action being rebound, "" when not
var _capture_from := 0        # frame the capture started (its own press is ignored)
var _text := ""               # the name being typed (capture "@name")
var _note := ""
var _note_until := 0
var _hit: Array = []          # [Rect2, what, index, delta]
var _sound_move: AudioStreamPlayer
var _sound_pick: AudioStreamPlayer
## Set by the race: called after a change so it shows at once.
var on_change: Callable


func _init() -> void:
	add_to_group(Prompts.GROUP)
	name = "OptionsMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Impact", "Haettenschweiler", "Arial Black"])
	_title_font = f
	_menu = MenuInput.new()
	_menu.enabled = false
	_menu.command.connect(_on_command)
	add_child(_menu)


func set_sounds(move: AudioStream, pick: AudioStream) -> void:
	_sound_move = _player(move)
	_sound_pick = _player(pick)


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = "Effects"
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(p)
	return p


func open() -> void:
	GameSettings.ensure_loaded()
	visible = true
	_tab = 0
	_row = 0
	_col = 0
	_capture = ""
	_build()
	_menu.enabled = true
	queue_redraw()


func close() -> void:
	if not visible:
		return
	visible = false
	_menu.enabled = false
	_capture = ""
	GameSettings.save()
	closed.emit()


func is_open() -> bool:
	return visible


# --- Rows ---------------------------------------------------------------------

## A row: {label, value: Callable -> String, change: Callable(int), [bind: action],
## [press: Callable], [help]}.
func _build() -> void:
	_rows.clear()
	match _tab:
		0:
			_rows.append({"label": "Your name", "name": true, "value": func() -> String: return GameSettings.player_name,
				"help": "Shown in the lap records. Select, then type it."})
			_choice("Transmission", ["Automatic", "Manual"], func() -> int: return 0 if GameSettings.transmission == "auto" else 1,
				func(i: int) -> void: GameSettings.transmission = "auto" if i == 0 else "manual",
				"Manual: change gear yourself (Gear up / Gear down); in neutral, Gear down again for reverse.")
			_choice("Starting camera", GameSettings.CAMERAS, func() -> int: return GameSettings.camera,
				func(i: int) -> void: GameSettings.camera = i, "The view each race starts in; change view in a race to switch.")
			_choice("Pause when the window loses focus", ["On", "Off"], func() -> int: return 0 if GameSettings.pause_on_focus_loss else 1,
				func(i: int) -> void: GameSettings.pause_on_focus_loss = i == 0)
			_choice("Original unlocks", ["Off", "On"], func() -> int: return 1 if GameSettings.original_unlocks else 0,
				func(i: int) -> void: GameSettings.original_unlocks = i == 1,
				"On: start with three tracks, four cars and Novice, and win championships to open the rest, as the original did.")
			_choice("Intro videos", ["On", "Off"], func() -> int: return 0 if GameSettings.intro_videos else 1,
				func(i: int) -> void: GameSettings.intro_videos = i == 0,
				"The Ratbag logo and the Powerslide intro at start-up. Any key skips them.")
		1:
			_choice("Window", GameSettings.WINDOW_MODES, func() -> int: return GameSettings.window_mode,
				func(i: int) -> void:
					GameSettings.window_mode = i
					_apply_display(),
				"Borderless fullscreen fills the screen at its own resolution and alt-tabs instantly.")
			var sizes := GameSettings.window_sizes()
			_choice("Window size", sizes.map(func(v: Vector2i) -> String: return "%d x %d" % [v.x, v.y]),
				func() -> int: return maxi(0, sizes.find(GameSettings.window_size)),
				func(i: int) -> void:
					GameSettings.window_size = sizes[i]
					_apply_display(),
				"Used in windowed mode. The menus and HUD scale to any size and shape, ultrawide included.")
			_choice("V-sync", ["On", "Off"], func() -> int: return 0 if GameSettings.vsync else 1,
				func(i: int) -> void:
					GameSettings.vsync = i == 0
					_apply_display(),
				"On stops tearing. Off lowers input lag a little.")
			_choice("Anti-aliasing", GameSettings.MSAA, func() -> int: return GameSettings.msaa,
				func(i: int) -> void:
					GameSettings.msaa = i
					_apply_display(),
				"Smooths the edges of the cars and tracks. 2x to 8x: MSAA, sharpest. FXAA and SMAA: one pass over the picture, much lighter on a slow graphics card (FXAA lightest, a little softer).")
			_choice("Render scale", GameSettings.RENDER_SCALE_NAMES, func() -> int: return GameSettings.render_scale,
				func(i: int) -> void:
					GameSettings.render_scale = i
					_apply_display(),
				"Draws the 3D view at a lower resolution and upscales it (FSR), the biggest speed-up on a slow graphics card. Menus and HUD stay sharp.")
			_choice("Frame rate counter", ["Off", "On"], func() -> int: return 1 if GameSettings.show_fps else 0,
				func(i: int) -> void:
					GameSettings.show_fps = i == 1
					_apply_display(),
				"Shows frames per second in the corner. The game aims for 60.")
			_choice("Cars", ["HD", "Classic"], func() -> int: return 0 if GameSettings.hd_cars else 1,
				func(i: int) -> void: GameSettings.hd_cars = i == 0,
				"HD: rebuilt models, for the cars that have one. Classic: the original models. Takes effect from the next race.")
			_choice("Lighting", GameSettings.LIGHTING,
				func() -> int: return TrackLighting.default_quality() if GameSettings.lighting < 0 else GameSettings.lighting,
				func(i: int) -> void: GameSettings.lighting = i,
				"Sun, sky and shadows matched to each track's original lighting. Low: car shadows. Medium: adds shadows from the track and reflections of it in the paint. High: smoother reflections. Ultra: ambient occlusion, glow, sharper shadows and screen-space reflections. Classic: as before.")
			_choice("Track detail", TrackDetail.QUALITY_NAMES, func() -> int: return GameSettings.track_detail,
				func(i: int) -> void: GameSettings.track_detail = i,
				"New ground, rock and wall surfaces over the original tracks, and new skies. Medium leaves out the depth effect on the ground. Original: the 1998 textures. Needs Lighting above Classic.")
			_choice("Effects", RaceEffects.QUALITY_NAMES, func() -> int: return GameSettings.effects_quality,
				func(i: int) -> void: GameSettings.effects_quality = i,
				"Dust, snow spray, tyre smoke, skid marks and exhaust. Low draws fewer.")
		2:
			_slider("Master volume", func() -> int: return GameSettings.master, func(v: int) -> void: GameSettings.master = v)
			_slider("Music volume", func() -> int: return GameSettings.music, func(v: int) -> void: GameSettings.music = v)
			_slider("Effects volume", func() -> int: return GameSettings.effects, func(v: int) -> void: GameSettings.effects = v,
				"Engines, tyres, crashes, start beeps and menu sounds.")
			_choice("Music in races", ["On", "Off"], func() -> int: return 0 if GameSettings.race_music else 1,
				func(i: int) -> void: GameSettings.race_music = i == 0, "M also turns it on and off during a race.")
			_choice("Race music", GameSettings.MUSIC, func() -> int: return GameSettings.music_choice,
				func(i: int) -> void: GameSettings.music_choice = i,
				"The original's soundtrack. Track's own plays the tune each track came with.")
		3:
			_choice("HUD", GameSettings.HUD_STYLES, func() -> int: return GameSettings.hud_style,
				func(i: int) -> void: GameSettings.hud_style = i,
				"Modern: gauges in each car's style, standings and mini-map (the original dash in the bumper view). F1 also changes it.")
			_choice("Modern HUD look", ["See-through", "Solid"], func() -> int: return 0 if GameSettings.glass else 1,
				func(i: int) -> void: GameSettings.glass = i == 0, "F2 also changes it.")
			_choice("Rear-view mirror", ["On", "Off"], func() -> int: return 0 if GameSettings.mirror else 1,
				func(i: int) -> void: GameSettings.mirror = i == 0, "In the cockpit view. F4 also turns it on and off.")
		4:
			for a: Array in GameSettings.ACTIONS:
				_rows.append({"label": a[1], "bind": a[0]})
			_rows.append({"label": "Stick dead zone", "value": func() -> String: return "%d%%" % GameSettings.pad_deadzone,
				"change": func(d: int) -> void: GameSettings.pad_deadzone = clampi(GameSettings.pad_deadzone + d * 5, 5, 40),
				"help": "How far the stick moves before the car steers."})
			_rows.append({"label": "Reset controls to defaults", "value": func() -> String: return "",
				"press": func() -> void:
					GameSettings.reset_to_defaults(true)
					_flash("Controls reset")})
	_row = clampi(_row, 0, _rows.size() - 1)


func _choice(label: String, options: Array, get_i: Callable, set_i: Callable, help := "") -> void:
	_rows.append({"label": label, "help": help,
		"value": func() -> String: return String(options[clampi(get_i.call(), 0, options.size() - 1)]),
		"change": func(d: int) -> void: set_i.call(wrapi(get_i.call() + d, 0, options.size()))})


func _slider(label: String, get_v: Callable, set_v: Callable, help := "") -> void:
	_rows.append({"label": label, "help": help, "slider": get_v,
		"value": func() -> String: return str(get_v.call()),
		"change": func(d: int) -> void:
			set_v.call(clampi(get_v.call() + d, 0, 10))
			GameSettings.apply_audio()})


func _apply_display() -> void:
	GameSettings.apply_display(get_viewport(), true)


func _changed() -> void:
	if on_change.is_valid():
		on_change.call()
	queue_redraw()


func _flash(text: String) -> void:
	_note = text
	_note_until = Time.get_ticks_msec() + 1600


# --- Input --------------------------------------------------------------------

func _on_command(cmd: String) -> void:
	if _capture != "":
		return
	match cmd:
		"up": _move_row(-1)
		"down": _move_row(1)
		"left": _left_right(-1)
		"right": _left_right(1)
		"prev_tab": _set_tab(_tab - 1)
		"next_tab": _set_tab(_tab + 1)
		"accept": _accept()
		"back", "start":
			_play(_sound_pick)
			close()


func _move_row(d: int) -> void:
	var r := clampi(_row + d, 0, _rows.size() - 1)
	if r != _row:
		_row = r
		_play(_sound_move)
		queue_redraw()


func _set_tab(t: int) -> void:
	t = wrapi(t, 0, TABS.size())
	if t != _tab:
		_tab = t
		_row = 0
		_build()
		_play(_sound_move)
		queue_redraw()


func _left_right(d: int) -> void:
	var row := _rows[_row]
	if row.has("bind"):
		_col = clampi(_col + d, 0, 1)
		_play(_sound_move)
	elif row.has("change"):
		row.change.call(d)
		_play(_sound_move)
		_changed()
	queue_redraw()


func _accept() -> void:
	var row := _rows[_row]
	_play(_sound_pick)
	if row.has("bind"):
		_capture = row.bind
		_capture_from = Engine.get_process_frames()
		_menu.enabled = false
	elif row.has("name"):
		_capture = "@name"
		_text = GameSettings.player_name
		_capture_from = Engine.get_process_frames()
		_menu.enabled = false
	elif row.has("press"):
		row.press.call()
		_changed()
	elif row.has("change"):
		row.change.call(1)
		_changed()
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or _capture == "":
		return
	get_viewport().set_input_as_handled()
	if Engine.get_process_frames() <= _capture_from + 1:
		return   # the press that started the capture
	if _capture == "@name":
		_type(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		if key == KEY_ESCAPE:
			_end_capture("")
		elif _col != 0:
			_flash("Press a controller button, trigger or stick")
		elif GameSettings.RESERVED_KEYS.has(key):
			_flash("%s is kept for the menus and HUD" % GameSettings.key_name(key))
		else:
			GameSettings.set_key(_capture, key)
			_end_capture("%s: %s" % [_label_of(_capture), GameSettings.key_name(key)])
	elif _col == 1 and (event is InputEventJoypadButton and event.pressed or event is InputEventJoypadMotion):
		if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START:
			_end_capture("")
			return
		var pad := GameSettings.pad_string(event)
		if pad != "":
			GameSettings.set_pad(_capture, pad)
			_end_capture("%s: %s" % [_label_of(_capture), GameSettings.pad_name(pad)])
	elif _col == 0 and event is InputEventJoypadButton and event.pressed:
		_flash("Press a key (Esc cancels)")


## Typing the player's name: letters, Backspace, Enter keeps, Esc cancels.
func _type(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		var b := (event as InputEventJoypadButton).button_index
		if b == JOY_BUTTON_B or b == JOY_BUTTON_START:
			_end_capture("")
		elif b == JOY_BUTTON_A:
			_keep_name()
		return
	if not (event is InputEventKey and event.pressed):
		return
	var k := event as InputEventKey
	match k.physical_keycode:
		KEY_ESCAPE:
			_end_capture("")
		KEY_ENTER, KEY_KP_ENTER:
			_keep_name()
		KEY_BACKSPACE:
			_text = _text.left(-1)
		_:
			if k.unicode >= 32 and _text.length() < 16 and not "{},|".contains(char(k.unicode)):
				_text += char(k.unicode)


func _keep_name() -> void:
	var t := _text.strip_edges()
	if t != "":
		GameSettings.player_name = t
	_end_capture("Name: " + GameSettings.player_name)


func _end_capture(note: String) -> void:
	_capture = ""
	if note != "":
		_flash(note)
		_play(_sound_pick)
	# Let the stick settle before the menu reads it again.
	_menu.set_deferred("enabled", true)
	_changed()


func _label_of(action: String) -> String:
	for a: Array in GameSettings.ACTIONS:
		if a[0] == action:
			return a[1]
	return action


func _gui_input(event: InputEvent) -> void:
	accept_event()
	if _capture != "":
		return
	var p := Vector2.ZERO
	if event is InputEventMouse:
		p = _to_panel((event as InputEventMouse).position)
	if event is InputEventMouseMotion:
		for h in _hit:
			if (h[0] as Rect2).has_point(p) and h[1] == "row" and h[2] != _row:
				_row = h[2]
				queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_move_row(-1)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_move_row(1)
			return
		# Most specific first: arrows and cells are added after their rows.
		for n in range(_hit.size() - 1, -1, -1):
			var h: Array = _hit[n]
			if not (h[0] as Rect2).has_point(p):
				continue
			match h[1]:
				"tab":
					_set_tab(h[2])
				"arrow":
					_row = h[2]
					_left_right(h[3])
				"cell":
					_row = h[2]
					_col = h[3]
					_accept()
				"row":
					_row = h[2]
					if not _rows[_row].has("bind"):
						_accept()
				"close":
					close()
			return


# --- Drawing ------------------------------------------------------------------

func _scale() -> float:
	return minf(size.x / 1920.0, size.y / 1080.0)


func _origin() -> Vector2:
	return (size - PANEL * _scale()) * 0.5


func _to_panel(p: Vector2) -> Vector2:
	return (p - _origin()) / _scale()


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.88))
	var k := _scale()
	draw_set_transform(_origin(), 0.0, Vector2(k, k))
	_hit.clear()
	var font := get_theme_default_font()
	var panel := Rect2(Vector2.ZERO, PANEL)
	draw_rect(panel, Color(0.05, 0.035, 0.025, 0.94))
	draw_rect(Rect2(Vector2.ZERO, Vector2(6, PANEL.y)), ORANGE)
	draw_rect(panel, Color(ORANGE, 0.4), false, 1.5)
	draw_string(_title_font, Vector2(48, 92), "OPTIONS", HORIZONTAL_ALIGNMENT_LEFT, -1, 72, CREAM)
	# Tabs.
	var x := 48.0
	for t in TABS.size():
		var label: String = TABS[t].to_upper()
		var w := _title_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
		var on := t == _tab
		draw_string(_title_font, Vector2(x, 160), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, ORANGE if on else MUTED)
		if on:
			draw_rect(Rect2(x, 170, w, 4), ORANGE)
		_hit.append([Rect2(x - 10, 120, w + 20, 60), "tab", t, 0])
		x += w + 48
	draw_string(font, Vector2(x + 10, 158), Prompts.key("Page Up / Down") + "  Tabs", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(MUTED, 0.7))
	draw_line(Vector2(36, 186), Vector2(PANEL.x - 36, 186), Color(ORANGE, 0.3), 1.0)
	# Rows.
	var y := 210.0
	var row_h := 54.0
	var value_x := 760.0
	if _tab == 4:
		draw_string(font, Vector2(value_x, y + 18), "KEYBOARD", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, MUTED)
		draw_string(font, Vector2(value_x + 250, y + 18), "CONTROLLER", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, MUTED)
		y += 30
		row_h = 40.0
	for i in _rows.size():
		var row := _rows[i]
		var r := Rect2(36, y, PANEL.x - 72, row_h - 6)
		var on := i == _row
		if on:
			draw_rect(r, Color(ORANGE, 0.18))
			draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ORANGE)
		_hit.append([r, "row", i, 0])
		var base := y + row_h * 0.5 + 6
		draw_string(font, Vector2(64, base + 2), row.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 26 if _tab != 4 else 22,
			ORANGE if on else CREAM)
		if row.has("bind"):
			_draw_binding(row.bind, i, Vector2(value_x, y), row_h - 6, on, font)
		elif row.has("press"):
			pass
		else:
			_draw_value(row, i, Vector2(value_x, y), row_h - 6, on, font)
		y += row_h
	# Help line for the current row, or the rebinding prompt.
	var help := ""
	if _capture == "@name":
		help = "Type your name, Enter to keep it, Esc to cancel"
	elif _capture != "":
		help = ("Press a key for %s  (Esc cancels)" if _col == 0 else
			"Press a controller button, or push a trigger or stick, for %s  (Start cancels)") % _label_of(_capture)
	elif Time.get_ticks_msec() < _note_until:
		help = _note
	elif not _rows.is_empty():
		help = _rows[_row].get("help", "")
		if _rows[_row].has("bind"):
			help = "Left / Right choose keyboard or controller, Select to change. The d-pad always steers too."
	draw_line(Vector2(36, PANEL.y - 110), Vector2(PANEL.x - 36, PANEL.y - 110), Color(ORANGE, 0.3), 1.0)
	draw_multiline_string(font, Vector2(64, PANEL.y - 72), help, HORIZONTAL_ALIGNMENT_LEFT, PANEL.x - 128, 22, 2,
		ORANGE if _capture != "" else Color(CREAM, 0.9))
	var hints := Prompts.bar([["Up / Down", "Choose", "D-pad"], ["Left / Right", "Change", "D-pad"], ["Enter", "Select"], ["Esc", "Back"]])
	draw_string(font, Vector2(0, PANEL.y - 22), hints, HORIZONTAL_ALIGNMENT_CENTER, PANEL.x, 19, Color(MUTED, 0.8))
	draw_set_transform(Vector2.ZERO)


func _draw_value(row: Dictionary, i: int, at: Vector2, h: float, on: bool, font: Font) -> void:
	var w := 420.0
	var col := ORANGE if on else CREAM
	var mid := at.y + h * 0.5
	# Arrows either side (not on the name box).
	if row.has("name"):
		_draw_name(row, i, at, h, on, font, w, col, mid)
		return
	var la := Rect2(at.x, at.y, 40, h)
	var ra := Rect2(at.x + w - 40, at.y, 40, h)
	for a in [[la, -1], [ra, 1]]:
		var c: Vector2 = (a[0] as Rect2).get_center()
		var s: float = a[1]
		draw_colored_polygon(PackedVector2Array([c + Vector2(8 * s, 0), c + Vector2(-6 * s, -10), c + Vector2(-6 * s, 10)]),
			Color(col, 0.9 if on else 0.4))
		_hit.append([a[0], "arrow", i, a[1]])
	if row.has("slider"):
		var v: int = row.slider.call()
		var bar := Rect2(at.x + 54, mid - 8, w - 108, 16)
		draw_rect(bar, Color(0, 0, 0, 0.5))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * v / 10.0, bar.size.y)), Color(ORANGE, 0.85 if on else 0.55))
		for q in range(1, 10):
			draw_line(Vector2(bar.position.x + bar.size.x * q / 10.0, bar.position.y), Vector2(bar.position.x + bar.size.x * q / 10.0, bar.end.y), Color(0, 0, 0, 0.6), 2.0)
		draw_string(font, Vector2(at.x + w + 16, mid + 9), str(v), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)
	else:
		draw_string(font, Vector2(at.x + 40, mid + 9), row.value.call(), HORIZONTAL_ALIGNMENT_CENTER, w - 80, 24, col)


func _draw_name(row: Dictionary, i: int, at: Vector2, h: float, on: bool, font: Font, w: float, col: Color, mid: float) -> void:
	var typing := _capture == "@name" and on
	var text: String = _text if typing else row.value.call()
	if typing and int(Time.get_ticks_msec() / 400) % 2 == 0:
		text += "_"
	var box := Rect2(at.x, at.y + 3, w, h - 6)
	draw_rect(box, Color(0, 0, 0, 0.45))
	draw_rect(box, Color(ORANGE, 1.0 if typing else 0.25), false, 2.0 if typing else 1.0)
	draw_string(font, Vector2(at.x, mid + 9), text, HORIZONTAL_ALIGNMENT_CENTER, w, 24, col)
	_hit.append([box, "cell", i, 0])


func _draw_binding(action: String, i: int, at: Vector2, h: float, on: bool, font: Font) -> void:
	for c in 2:
		var r := Rect2(at.x + c * 250, at.y + 3, 230, h - 6)
		var sel := on and c == _col
		var waiting := sel and _capture != ""
		draw_rect(r, Color(0, 0, 0, 0.45))
		draw_rect(r, Color(ORANGE, 1.0 if sel else 0.25), false, 2.0 if sel else 1.0)
		var text := GameSettings.key_name(GameSettings.key_of(action)) if c == 0 else GameSettings.pad_name(GameSettings.pad_of(action))
		if waiting:
			text = "..." if int(Time.get_ticks_msec() / 400) % 2 == 0 else ""
		draw_string(font, Vector2(r.position.x, r.get_center().y + 7), text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 20,
			ORANGE if sel else CREAM)
		_hit.append([r, "cell", i, c])


func _play(p: AudioStreamPlayer) -> void:
	if p and p.stream:
		p.play()
