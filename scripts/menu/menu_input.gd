class_name MenuInput
extends Node
## Menu navigation from keyboard and controller, as plain commands:
## left, right, up, down, accept, back, start, prev_tab, next_tab.
##   Keyboard: arrows, Enter / Space (accept), Esc / Backspace (back).
##   Controller: d-pad or left stick, A (accept), B (back), Start (start).
##   Tabs: Page Up / Page Down or LB / RB. Alt (screen-specific): X or Delete.
## The stick and held d-pad / arrow keys repeat after a short delay, one
## step at a time, so a push moves one card rather than racing along.
## Works whether or not anything has GUI focus, and while the game is
## paused (process mode always). Set enabled to false to ignore input.

signal command(name: String)

const DEADZONE := 0.5
const FIRST_REPEAT := 0.35
const REPEAT := 0.11

var enabled := true
var _held := ""          # direction held on the stick or d-pad
var _held_for := 0.0
var _next_repeat := 0.0


func _init() -> void:
	name = "MenuInput"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	if Prompts.note(event):
		Prompts.refresh(get_tree())
	if not enabled:
		return
	var cmd := ""
	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		match k.physical_keycode:
			KEY_LEFT: cmd = "left"
			KEY_RIGHT: cmd = "right"
			KEY_UP: cmd = "up"
			KEY_DOWN: cmd = "down"
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: cmd = "accept" if not k.echo else ""
			KEY_ESCAPE: cmd = "start" if not k.echo else ""
			KEY_BACKSPACE: cmd = "back" if not k.echo else ""
			KEY_PAGEUP: cmd = "prev_tab" if not k.echo else ""
			KEY_PAGEDOWN: cmd = "next_tab" if not k.echo else ""
			KEY_DELETE, KEY_X: cmd = "alt" if not k.echo else ""
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_A: cmd = "accept"
			JOY_BUTTON_B: cmd = "back"
			JOY_BUTTON_START: cmd = "start"
			JOY_BUTTON_LEFT_SHOULDER: cmd = "prev_tab"
			JOY_BUTTON_RIGHT_SHOULDER: cmd = "next_tab"
			JOY_BUTTON_X: cmd = "alt"
			# The d-pad is polled in _process, with the stick, for repeats.
	if cmd != "":
		get_viewport().set_input_as_handled()
		command.emit(cmd)


func _process(delta: float) -> void:
	if not enabled:
		_held = ""
		return
	var dir := _pad_direction()
	if dir == "":
		_held = ""
		return
	if dir != _held:
		_held = dir
		_held_for = 0.0
		_next_repeat = FIRST_REPEAT
		command.emit(dir)
		return
	_held_for += delta
	if _held_for >= _next_repeat:
		_next_repeat += REPEAT
		command.emit(dir)


## The direction the first connected pad's d-pad or left stick points, if any.
static func _pad_direction() -> String:
	var pads := Input.get_connected_joypads()
	if not pads.has(0):
		pads.append(0)   # harmless when nothing is plugged in; lets tests feed device 0
	for d in pads:
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_LEFT): return "left"
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_RIGHT): return "right"
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_UP): return "up"
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_DOWN): return "down"
		var x := Input.get_joy_axis(d, JOY_AXIS_LEFT_X)
		var y := Input.get_joy_axis(d, JOY_AXIS_LEFT_Y)
		if maxf(absf(x), absf(y)) < DEADZONE:
			continue
		if absf(x) >= absf(y):
			return "right" if x > 0.0 else "left"
		return "down" if y > 0.0 else "up"
	return ""
