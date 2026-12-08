class_name PauseMenu
extends Control
## The in-race pause menu: Start (or Esc) pauses the whole race (physics,
## AI, lap timers, the countdown and every sound stop with the scene tree)
## and offers Resume, Restart race, Options and Quit to main menu. Start, Esc or B
## resumes; up/down or the stick choose, A or Enter picks; the mouse works
## too. Styled like the front end and the HUD plates.

signal resumed
signal restart_requested
signal quit_requested

const ITEMS := ["Resume", "Restart race", "Options", "Quit to main menu"]
const ORANGE := Color(1.0, 0.55, 0.15)
const CREAM := Color(0.96, 0.91, 0.80)
const MUTED := Color(0.75, 0.66, 0.56)

## Without a menu to go back to (started straight into a race), the last
## item quits the game instead.
var quit_label := "Quit to main menu"
var _sel := 0
var _input: MenuInput
var _title_font: Font
var _rects: Array[Rect2] = []
var _sound_move: AudioStreamPlayer
var _sound_pick: AudioStreamPlayer
## The Options screen, opened over the pause menu.
var options: OptionsMenu


func _init() -> void:
	add_to_group(Prompts.GROUP)
	name = "PauseMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Impact", "Haettenschweiler", "Arial Black"])
	_title_font = f
	_input = MenuInput.new()
	_input.enabled = false
	_input.command.connect(_on_command)
	add_child(_input)
	options = OptionsMenu.new()
	options.closed.connect(func() -> void:
		if visible:
			_input.set_deferred("enabled", true)
			queue_redraw())
	add_child(options)


## Optional menu sounds (the front end's over / down samples).
func set_sounds(move: AudioStream, pick: AudioStream) -> void:
	for p: AudioStreamPlayer in [_sound_move, _sound_pick]:
		if p:
			p.queue_free()
	_sound_move = _player(move)
	_sound_pick = _player(pick)
	options.set_sounds(move, pick)


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	p.bus = "Effects"
	add_child(p)
	return p


## A network race can't stop for one player: the menu opens over it.
var keep_running := false


func is_open() -> bool:
	return visible


func open() -> void:
	if visible:
		return
	_sel = 0
	visible = true
	_input.enabled = true
	get_tree().paused = not keep_running
	queue_redraw()


func close() -> void:
	visible = false
	options.close()
	_input.enabled = false
	get_tree().paused = false


func _on_command(cmd: String) -> void:
	match cmd:
		"up": _move(-1)
		"down": _move(1)
		"accept": _pick()
		"back", "start":
			close()
			resumed.emit()


func _move(d: int) -> void:
	var i := clampi(_sel + d, 0, ITEMS.size() - 1)
	if i != _sel:
		_sel = i
		if _sound_move:
			_sound_move.play()
		queue_redraw()


func _pick() -> void:
	if _sound_pick:
		_sound_pick.play()
	var which := _sel
	if which == 2:
		_input.enabled = false
		options.open()
		return
	close()
	match which:
		0: resumed.emit()
		1: restart_requested.emit()
		3: quit_requested.emit()


func _gui_input(event: InputEvent) -> void:
	if options.is_open():
		return
	if event is InputEventMouseMotion:
		for i in _rects.size():
			if _rects[i].has_point(event.position) and i != _sel:
				_sel = i
				queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in _rects.size():
			if _rects[i].has_point(event.position):
				_sel = i
				_pick()
				break
	accept_event()


func _draw() -> void:
	if options.is_open():
		return
	var u := size.y / 1080.0
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
	var w := 640.0 * u
	var h := 500.0 * u
	var panel := Rect2((size.x - w) * 0.5, (size.y - h) * 0.5, w, h)
	draw_rect(panel, Color(0.05, 0.035, 0.025, 0.92))
	draw_rect(Rect2(panel.position, Vector2(6 * u, h)), ORANGE)
	draw_rect(panel, Color(ORANGE, 0.4), false, 1.5 * u)
	draw_string(_title_font, panel.position + Vector2(48, 92) * u, "PAUSED", HORIZONTAL_ALIGNMENT_LEFT, -1, int(72 * u), CREAM)
	_rects.clear()
	for i in ITEMS.size():
		var label: String = quit_label if i == 3 else ITEMS[i]
		var r := Rect2(panel.position + Vector2(36, 140 + i * 78) * u, Vector2(w - 72 * u, 64 * u))
		_rects.append(r)
		var on := i == _sel
		if on:
			draw_rect(r, Color(ORANGE, 0.22))
			draw_rect(Rect2(r.position, Vector2(4 * u, r.size.y)), ORANGE)
		draw_string(_title_font, r.position + Vector2(24, 46) * u, label.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1,
			int(38 * u), ORANGE if on else CREAM)
	draw_string(font, Vector2(panel.position.x, panel.end.y + 40 * u), Prompts.bar([["Up / Down", "Choose", "D-pad"], ["Enter", "Select"], ["Esc", "Resume", "Start / B"]]),
		HORIZONTAL_ALIGNMENT_CENTER, w, int(20 * u), MUTED)
