class_name CockpitHud
extends Control
## The in-car view's cockpit: a picture of the car's dashboard and window
## frame over the view ahead, with the race's numbers drawn into its blank
## instruments:
##   round gauge    revs (needle, red zone, shift lamps) and speed
##   small window   gear
##   left screen    position, the cars just ahead and behind, mini-map
##   mirror         the view behind (CockpitMirror)
##   right screen   lap, lap time (the last lap's for 3 s after the line), best
## Coloured with the car's own ModernHud theme.
##
## Pictures are assets/cockpits/<car>.webp (the windows transparent), with
## <car>.json saying where the instruments are, as fractions of the picture:
##   dial   [centre x, centre y, radius (of the height)]
##   left, right, gear   [x, y, width, height]
##   pitch  how far to tip the view down so the road clears the dashboard
##   mirror the colour of the mirror's frame
## A car without one keeps the original dash strip. tools/cockpit makes them.

var _modern: ModernHud        # the race, the theme and the map come from here
var _picture: Texture2D
var _spots := {}
var _font: Font
var _tint := Color.WHITE
var mirror := CockpitMirror.new()

static var _cache := {}


func _init() -> void:
	name = "CockpitHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mirror)


## Call after the modern HUD's setup. tint: the light inside the car.
func setup(modern: ModernHud, car_folder: String, tint := Color.WHITE) -> void:
	_modern = modern
	_tint = tint
	var c := load_cockpit(car_folder)
	_picture = c.get("picture")
	_spots = c.get("spots", {})
	mirror.set_look(Color.html(_spots.get("mirror", "#1c1c1e")), tint)


func available() -> bool:
	return _picture != null and _modern != null and _modern._vehicle != null


## Degrees the view tips down.
func pitch() -> float:
	return float(_spots.get("pitch", 8.0))


## {"picture": Texture2D, "spots": Dictionary}, or {} if the car has none.
static func load_cockpit(car_folder: String) -> Dictionary:
	var key := car_folder.to_lower()
	if _cache.has(key):
		return _cache[key]
	var out := {}
	var path := "res://assets/cockpits/%s" % key.replace(" ", "_")
	if key != "" and ResourceLoader.exists(path + ".webp"):
		var picture := load(path + ".webp") as Texture2D
		var spots = JSON.parse_string(FileAccess.get_file_as_string(path + ".json"))
		if picture and spots is Dictionary:
			out = {"picture": picture, "spots": spots}
		else:
			push_warning("Could not read the cockpit " + path)
	_cache[key] = out
	return out


func _process(_delta: float) -> void:
	mirror.visible = GameSettings.mirror and available()
	if visible:
		queue_redraw()


func _rect(key: String) -> Rect2:
	var r: Array = _spots.get(key, [0, 0, 0, 0])
	return Rect2(Vector2(r[0], r[1]) * size, Vector2(r[2], r[3]) * size)


func _draw() -> void:
	if not available() or size.y < 100.0:
		return
	if _font == null:
		_font = get_theme_default_font()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	draw_texture_rect(_picture, Rect2(Vector2.ZERO, size), false, _tint)
	if _spots.has("dial"):
		_draw_dial()
	if _spots.has("gear"):
		_draw_gear(_rect("gear"))
	if _modern._race == null:
		return
	if _spots.has("left"):
		_draw_position(_rect("left"))
	if _spots.has("right"):
		_draw_lap(_rect("right"))


func _text(r: Rect2, s: String, px: float, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	# Vertically centred in r, shrunk if it's too wide.
	var fs := maxi(int(px), 6)
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if w > r.size.x and w > 0.0:
		fs = maxi(int(fs * r.size.x / w), 6)
	var y := r.get_center().y + (_font.get_ascent(fs) - _font.get_descent(fs)) * 0.5
	draw_string(_font, Vector2(r.position.x, y), s, align, -1.0 if align == HORIZONTAL_ALIGNMENT_LEFT else r.size.x + 1.0, fs, col)


## A colour that reads on the instruments' black glass.
func _lit(key: String) -> Color:
	var c: Color = _modern._t[key]
	c.a = 1.0
	if c.get_luminance() < 0.2:
		c = c.lightened(0.5)
	return c


func _draw_dial() -> void:
	var v := _modern._vehicle
	var d: Array = _spots.dial
	var c := Vector2(d[0], d[1]) * size
	# Round in the picture; follows the picture's stretch on wide screens.
	var r := Vector2(size.y * float(d[2]) * (size.x / size.y) / (16.0 / 9.0), size.y * float(d[2]))
	var ry := r.y
	var tick := _lit("tick")
	var red := Color(1.0, 0.22, 0.14)
	var start := deg_to_rad(150.0)
	var sweep := deg_to_rad(240.0)
	var arc := PackedVector2Array()
	for k in 17:
		arc.append(c + Vector2.from_angle(start + sweep * lerpf(ModernHud.REDLINE / ModernHud.MAX_RPM, 1.0, k / 16.0)) * r * 0.9)
	draw_polyline(arc, Color(red, 0.75), ry * 0.06, true)
	for k in 21:
		var dir := Vector2.from_angle(start + sweep * k / 20.0)
		var major := k % 2 == 0
		var col := tick if k < 15 else red
		draw_line(c + dir * r * (0.80 if major else 0.87), c + dir * r * 0.95, col, ry * (0.03 if major else 0.015), true)
		if major:
			var at := c + dir * r * 0.65
			_text(Rect2(at - Vector2(ry, ry) * 0.12, Vector2(ry, ry) * 0.24), str(k / 2), ry * 0.18, col, HORIZONTAL_ALIGNMENT_CENTER)
	var rpm := clampf(v.engine.rpm, 0.0, ModernHud.MAX_RPM * 1.03)
	# Needle, then the speed over its tail.
	var dir := Vector2.from_angle(start + sweep * rpm / ModernHud.MAX_RPM)
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([c + side * r * 0.035, c + dir * r * 0.88 + side * r * 0.01,
		c + dir * r * 0.88 - side * r * 0.01, c - side * r * 0.035]), _needle())
	draw_circle(c, ry * 0.09, (_modern._t.hub as Color).darkened(0.2))
	draw_circle(c, ry * 0.055, Color(0.05, 0.05, 0.05))
	var speed := mini(int(absf(v.speedometer())), 999)
	_text(Rect2(c + Vector2(-0.6, 0.28) * r, Vector2(1.2, 0.36) * r), str(speed), ry * 0.42, _lit("text"), HORIZONTAL_ALIGNMENT_CENTER)
	_text(Rect2(c + Vector2(-0.6, 0.62) * r, Vector2(1.2, 0.2) * r), "km/h", ry * 0.15, _lit("muted"), HORIZONTAL_ALIGNMENT_CENTER)
	# Shift lamps above the hub.
	var lamps := [[6000.0, Color(0.2, 0.9, 0.3)], [7500.0, Color(1.0, 0.8, 0.15)], [8800.0, Color(1.0, 0.18, 0.1)]]
	for k in 3:
		var at := c + Vector2((k - 1) * 0.17, -0.34) * r
		var lc: Color = lamps[k][1]
		var on: bool = rpm > lamps[k][0]
		if on:
			draw_circle(at, ry * 0.075, Color(lc, 0.3))
		draw_circle(at, ry * 0.045, lc if on else lc.darkened(0.8))


func _needle() -> Color:
	var n: Color = _modern._t.needle
	return n if n.get_luminance() > 0.2 else n.lightened(0.3)


func _draw_gear(r: Rect2) -> void:
	var g := _modern._vehicle.engine.gear
	_text(r.grow(-r.size.y * 0.06), "R" if g < 0 else ("N" if g == 0 else str(g)), r.size.y * 0.8, _lit("accent"), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_position(box: Rect2) -> void:
	var race := _modern._race
	var r := box.grow(-box.size.y * 0.08)
	var has_map := _modern.show_map and _modern._map_points.size() > 1
	var words := r
	if has_map:
		words.size.x *= 0.54
	var pos := race.player_position()
	var total := race.vehicles.size()
	var top := Rect2(words.position, Vector2(words.size.x, words.size.y * 0.5))
	_text(Rect2(top.position, Vector2(top.size.x * 0.62, top.size.y)), RaceResults._ordinal(pos), top.size.y * 0.95, _lit("accent"))
	_text(Rect2(top.position + Vector2(top.size.x * 0.64, 0), Vector2(top.size.x * 0.36, top.size.y)), "/ %d" % total, top.size.y * 0.5, _lit("muted"))
	# The car ahead and the car behind, with the gaps.
	for k in 2:
		var p := pos - 1 if k == 0 else pos + 1
		var i := race.car_at(p) if p >= 1 and p <= total else -1
		if i < 0:
			continue
		var row := Rect2(words.position + Vector2(0, words.size.y * (0.54 + 0.23 * k)), Vector2(words.size.x, words.size.y * 0.22))
		var nm := _modern._names[i] if i < _modern._names.size() else "Car %d" % (i + 1)
		var gap := race.gap_to_player(i)
		_text(Rect2(row.position, Vector2(row.size.x * 0.66, row.size.y)), "%d %s" % [p, nm], row.size.y * 0.85, _lit("text"))
		if not is_nan(gap):
			_text(Rect2(row.position + Vector2(row.size.x * 0.68, 0), Vector2(row.size.x * 0.32, row.size.y)), "%+.1f" % gap,
				row.size.y * 0.8, _lit("muted"), HORIZONTAL_ALIGNMENT_RIGHT)
	if has_map:
		_draw_map(Rect2(r.position + Vector2(r.size.x * 0.58, 0), Vector2(r.size.x * 0.42, r.size.y)))


func _draw_map(r: Rect2) -> void:
	var k := minf(r.size.x, r.size.y) * 0.95
	var c := r.get_center()
	var pts := PackedVector2Array()
	for p in _modern._map_points:
		pts.append(c + p * k)
	pts.append(pts[0])
	var w := maxf(k * 0.025, 1.5)
	draw_polyline(pts, Color(_lit("text"), 0.7), w, true)
	var race := _modern._race
	for i in race.vehicles.size():
		if i != race.player_index:
			draw_circle(c + _modern._top(race.vehicles[i].pos) * k, w * 1.3, _lit("muted"))
	draw_circle(c + _modern._top(_modern._vehicle.pos) * k, w * 2.0, _lit("accent"))


func _draw_lap(box: Rect2) -> void:
	var race := _modern._race
	var r := box.grow(-box.size.y * 0.08)
	var t := race.player()
	var row := func(from: float, height: float) -> Rect2:
		return Rect2(r.position + Vector2(0, r.size.y * from), Vector2(r.size.x, r.size.y * height))
	var lap_row: Rect2 = row.call(0.0, 0.32)
	_text(Rect2(lap_row.position, Vector2(r.size.x * 0.4, lap_row.size.y)), "Lap", lap_row.size.y * 0.7, _lit("muted"))
	_text(lap_row, "%d / %d" % [clampi(t.lap, 1, race.laps), race.laps], lap_row.size.y * 0.85, _lit("text"), HORIZONTAL_ALIGNMENT_RIGHT)
	var shown := t.lap_time if _modern._vehicle.race_started else 0.0
	var col := _lit("text")
	if t.lap > 1 and t.last_lap_at >= 0.0 and race.race_time - t.last_lap_at < 3.0:
		shown = t.last_lap_time
		col = _lit("accent")
	var time_row: Rect2 = row.call(0.33, 0.42)
	_text(time_row, RaceProgress.time_text(shown), time_row.size.y * 0.9, col, HORIZONTAL_ALIGNMENT_RIGHT)
	var best_row: Rect2 = row.call(0.77, 0.23)
	_text(Rect2(best_row.position, Vector2(r.size.x * 0.4, best_row.size.y)), "Best", best_row.size.y * 0.85, _lit("muted"))
	_text(best_row, RaceProgress.time_text(t.best_lap_time) if t.best_lap_time > 0.0 else "--:--.--", best_row.size.y * 0.85, _lit("muted"), HORIZONTAL_ALIGNMENT_RIGHT)
