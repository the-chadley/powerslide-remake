class_name Prompts
extends RefCounted
## Button prompts that follow what you last touched: keyboard names after a
## key or the mouse, controller buttons (Xbox layout) after a pad. MenuInput
## and the race watch the input; screens that show prompts join the
## "prompts" group and are redrawn when the device changes.

const GROUP := "prompts"
const GAP := "      "

## Keyboard name -> controller name, for the prompts the screens use.
const PAD := {
	"Enter": "A", "Esc": "B", "Backspace": "B", "Delete": "X", "Tab": "Back",
	"Left / Right": "D-pad", "Up / Down": "D-pad up / down", "Page Up / Down": "LB / RB",
}

static var pad := false


## Note what was used; true if that changed the device.
static func note(event: InputEvent) -> bool:
	var was := pad
	if event is InputEventKey and event.pressed:
		pad = false
	elif event is InputEventMouseButton and event.pressed:
		pad = false
	elif event is InputEventJoypadButton and event.pressed:
		pad = true
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5:
		pad = true
	return pad != was


## Redraw the screens showing prompts (after note() says it changed).
static func refresh(tree: SceneTree) -> void:
	tree.call_group(GROUP, "queue_redraw")


## A key as shown now: "Enter" or "A". pad_name overrides the table.
static func key(name: String, pad_name := "") -> String:
	if not pad:
		return name
	return pad_name if pad_name != "" else PAD.get(name, name)


## A row of prompts: [[key, label], [key, label, pad name], ...].
static func bar(items: Array) -> String:
	var parts := PackedStringArray()
	for it: Array in items:
		parts.append("%s  %s" % [key(it[0], it[2] if it.size() > 2 else ""), it[1]])
	return GAP.join(parts)
