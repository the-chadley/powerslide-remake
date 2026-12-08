class_name RaceResults
extends PanelContainer
## The results board shown after you finish: every driver in finishing
## order with race time and best lap. Times for drivers still out on track
## are estimated the way the original's finish board does it (see
## RaceProgress.results); they are shown in grey.


var _hint: Label
var _again := ""
## No "again" in a network race (the host starts the next one).
var allow_again := true


func _init() -> void:
	add_to_group(Prompts.GROUP)
	name = "RaceResults"
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.03, 0.03, 0.85)
	style.border_color = Color(0.45, 0.1, 0.1)
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(18)
	add_theme_stylebox_override("panel", style)
	visible = false


## entries: from RaceProgress.results. names/cars: per car index.
func show_results(track_name: String, entries: Array[Dictionary], names: Array[String], cars: Array[String],
		player_index: int, laps: int) -> void:
	for c in get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "%s  -  %d lap%s" % [track_name, laps, "" if laps == 1 else "s"]
	title.add_theme_font_size_override("font_size", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for h in ["", "Driver", "Car", "Race time", "Best lap"]:
		grid.add_child(_cell(h, Color(0.85, 0.7, 0.4), 18))
	for e in entries:
		var i: int = e.index
		var me := i == player_index
		var col := Color(1.0, 0.85, 0.2) if me else (Color(0.6, 0.6, 0.6) if e.estimated else Color.WHITE)
		grid.add_child(_cell(_ordinal(e.position), col, 20))
		grid.add_child(_cell(names[i] + (" (you)" if me else ""), col, 20))
		grid.add_child(_cell(cars[i], col, 20))
		grid.add_child(_cell(RaceProgress.time_text(e.time), col, 20))
		grid.add_child(_cell(RaceProgress.time_text(e.best) if e.best > 0.0 else "-", col, 20))
	_hint = Label.new()
	_again = "Race again"
	_hint.text = _hint_text()
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate = Color(0.8, 0.8, 0.8)
	box.add_child(_hint)
	visible = true


## Fox and Hounds: rows [{name, car, seconds, me}], most time as the fox first.
func show_fox(track_name: String, rows: Array, target: float) -> void:
	for c in get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "%s  -  Fox and Hounds, first to %s" % [track_name, FoxHud.clock(target)]
	title.add_theme_font_size_override("font_size", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for h in ["", "Driver", "Car", "Time as fox"]:
		grid.add_child(_cell(h, Color(0.85, 0.7, 0.4), 18))
	for k in rows.size():
		var e: Dictionary = rows[k]
		var col := Color(1.0, 0.85, 0.2) if e.me else Color.WHITE
		grid.add_child(_cell(_ordinal(k + 1), col, 20))
		grid.add_child(_cell(String(e.name) + (" (you)" if e.me else ""), col, 20))
		grid.add_child(_cell(e.car, col, 20))
		grid.add_child(_cell(FoxHud.clock(e.seconds), col, 20))
	_hint = Label.new()
	_again = "Play again"
	_hint.text = _hint_text()
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate = Color(0.8, 0.8, 0.8)
	box.add_child(_hint)
	visible = true


func _hint_text() -> String:
	var items := [["Enter", "Continue"]]
	if allow_again:
		items.append(["R", _again, "Back"])
	return Prompts.bar(items)


## The device changed (Prompts group): update the hint.
func _draw() -> void:
	if is_instance_valid(_hint):
		_hint.text = _hint_text()


func _cell(text: String, col: Color, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	return l


static func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1: suffix = "st"
			2: suffix = "nd"
			3: suffix = "rd"
	return "%d%s" % [n, suffix]
