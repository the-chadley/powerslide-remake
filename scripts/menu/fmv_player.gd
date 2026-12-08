class_name FmvPlayer
extends CanvasLayer
## Plays a list of the original's videos (see Fmv) full screen over
## everything, 4:3 in the middle, then emits finished and frees itself.
## Any key, button or click skips to the next clip; Esc, Backspace, B or
## Start skips the rest. A clip not yet converted is converted first (a few
## seconds, first time only, in the background while earlier
## clips play); without FFmpeg, or headless, nothing plays.

signal finished

var _clips: Array = []
var _video: VideoStreamPlayer
var _note: Label
var _done := false
var _waiting := false     # for a clip being converted


static func play(parent: Node, clips: Array) -> FmvPlayer:
	var p := FmvPlayer.new()
	p._clips = clips.duplicate()
	parent.add_child(p)
	return p


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(back)
	var box := AspectRatioContainer.new()
	box.ratio = 4.0 / 3.0
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_video = VideoStreamPlayer.new()
	_video.expand = true
	_video.bus = "Effects"
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video.finished.connect(_next)
	box.add_child(_video)
	_note = Label.new()
	_note.set_anchors_preset(Control.PRESET_CENTER)
	_note.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_note.grow_vertical = Control.GROW_DIRECTION_BOTH
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.add_theme_font_size_override("font_size", 22)
	_note.add_theme_color_override("font_color", Color(0.85, 0.75, 0.6))
	add_child(_note)
	if DisplayServer.get_name() == "headless" or not Fmv.available():
		_clips.clear()
	else:
		Fmv.prepare_all(_clips)
	_next.call_deferred()


func _next() -> void:
	if _done:
		return
	_video.stop()
	if _clips.is_empty():
		_finish()
		return
	var clip: String = _clips.pop_front()
	var path := Fmv.ready_path(clip)
	if path == "":
		_note.text = "Preparing the original's videos (first time only)
Any key to skip"
		Fmv.prepare_all([clip] + _clips)
		_waiting = true
		while path == "" and Fmv.preparing() and not _done:
			await get_tree().process_frame
			path = Fmv.ready_path(clip)
		_waiting = false
		_note.text = ""
		if _done:
			queue_free()
			return
	if path == "":
		_next()
		return
	var stream := VideoStreamTheora.new()
	stream.file = path
	_video.stream = stream
	_video.play()


func _input(event: InputEvent) -> void:
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventJoypadButton and event.pressed) \
		or (event is InputEventMouseButton and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	var all := false
	if event is InputEventKey:
		all = (event as InputEventKey).physical_keycode in [KEY_ESCAPE, KEY_BACKSPACE]
	elif event is InputEventJoypadButton:
		all = (event as InputEventJoypadButton).button_index in [JOY_BUTTON_B, JOY_BUTTON_START]
	if all or _note.text != "":
		# Skipping while a clip is being converted skips the rest too
		# (the conversion carries on in the background).
		_clips.clear()
	_next()


func _finish() -> void:
	if _done:
		return
	_done = true
	_video.stop()
	set_process_input(false)
	visible = false
	finished.emit()
	if not _waiting:
		queue_free()
