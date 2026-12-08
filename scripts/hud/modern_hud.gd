class_name ModernHud
extends Control
## The remake's own race HUD for the chase views (the original dash strip
## covers the bottom of the screen, and with it part of your car):
##   top left      position, and a small standings tower with the cars just
##                 ahead and behind and the time gaps to them
##   bottom left   mini-map: the track's lap line seen from above, a dot for
##                 every car, yours highlighted
##   top right     lap, current lap time (the last lap's for 3 s after the
##                 line, as on the original dash) and best lap
##   bottom right  compact rev dial with speed and gear
##   top centre    next-corner hint: chevrons and the way it turns, fading in
##                 ahead of sharp bends; a "Wrong way" banner if you turn round
## It replaces the original's red direction arrow. Drawn every frame from
## RaceProgress; nothing here affects the race.

const ACCENT := Color(0.93, 0.36, 0.16)
const PANEL := Color(0.04, 0.04, 0.05, 0.62)
const TEXT := Color(0.96, 0.96, 0.96)
const MUTED := Color(0.72, 0.72, 0.74)
const REDLINE := 7500.0
const MAX_RPM := 10000.0
const BEND_MIN := deg_to_rad(40.0)
const HINT_FROM := 40.0      # distance ahead (units) the hint looks from
const HINT_TO := 420.0       # and to
const WRONG_WAY_SECONDS := 1.5

var _vehicle: PhysicsVehicle
var _race: RaceProgress
var _track: LapTrack
var _names: Array[String] = []
var _map_points := PackedVector2Array()   # lap line, top-down, unit square
var _map_scale := 1.0
var _map_origin := Vector2.ZERO
var _seg_dir: Array[Vector2] = []         # top-down direction of each segment
var _seg_turn := PackedFloat32Array()     # signed turn at the start of each segment (right +)
var _wrong_way := 0.0
var _hint_alpha := 0.0
var _hint := {}                           # {dir, chevrons, distance}
var _font: Font


func _init() -> void:
	name = "ModernHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(vehicle: PhysicsVehicle, race: RaceProgress, track: LapTrack, names: Array[String]) -> void:
	_vehicle = vehicle
	_race = race
	_track = track
	_names = names
	_wrong_way = 0.0
	_hint_alpha = 0.0
	_hint = {}
	_map_points.clear()
	_seg_dir.clear()
	_seg_turn.clear()
	if track == null:
		return
	# Top-down: x right, the game's z (forward) up the screen.
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in track.positions:
		var q := Vector2(p.x, -p.z)
		lo = lo.min(q)
		hi = hi.max(q)
	var span := maxf(hi.x - lo.x, hi.y - lo.y)
	_map_scale = 1.0 / maxf(span, 1.0)
	_map_origin = (lo + hi) * 0.5
	for p in track.positions:
		_map_points.append(_top(p))
	var n := track.size()
	for q in n:
		var a := track.positions[q]
		var b := track.positions[(q + 1) % n]
		_seg_dir.append(Vector2(b.x - a.x, -(b.z - a.z)).normalized())
	for q in n:
		var prev := _seg_dir[(q - 1 + n) % n]
		var cur := _seg_dir[q]
		# Screen y points down, so a positive cross is a clockwise (right) turn.
		_seg_turn.append(atan2(prev.x * cur.y - prev.y * cur.x, prev.dot(cur)))


## Game position to the mini-map's unit square, centred on 0.
func _top(p: Vector3) -> Vector2:
	return (Vector2(p.x, -p.z) - _map_origin) * _map_scale


func _process(delta: float) -> void:
	if _vehicle and _race and _track:
		_update_direction(delta)
	queue_redraw()


func _update_direction(delta: float) -> void:
	var t := _race.player()
	var seg := t.segment()
	# Wrong way: heading against the lap line while moving.
	var heading := Vector2(_vehicle.rot.z.x, -_vehicle.rot.z.z).normalized()
	var against := heading.dot(_seg_dir[seg]) < -0.5 and _vehicle.speedometer() > 15.0
	_wrong_way = _wrong_way + delta if against and _vehicle.race_started else 0.0
	# Next sharp bend ahead along the lap line.
	var n := _track.size()
	var on_line := _track.project(seg, _vehicle.pos)
	var dist := -on_line.distance_to(_track.positions[seg])
	var found := {}
	var q := seg
	for k in n:
		dist += _track.seg_len[q]
		q = (q + 1) % n
		if dist > HINT_TO:
			break
		if dist < HINT_FROM or absf(_seg_turn[q]) < deg_to_rad(10.0):
			continue
		# Add up the bend: turns the same way within the next 180 units.
		var total := 0.0
		var run := 0.0
		var r := q
		while run < 180.0:
			if signf(_seg_turn[r]) == signf(_seg_turn[q]):
				total += _seg_turn[r]
			run += _track.seg_len[r]
			r = (r + 1) % n
			if r == q:
				break
		if absf(total) >= BEND_MIN:
			var deg := rad_to_deg(absf(total))
			found = {"dir": signf(total), "chevrons": 1 if deg < 70.0 else (2 if deg < 110.0 else 3), "distance": dist}
			break
	if not found.is_empty():
		_hint = found
	var want := 0.0 if found.is_empty() or _wrong_way > 0.0 else 1.0
	_hint_alpha = move_toward(_hint_alpha, want, delta * 3.0)


func _draw() -> void:
	if _vehicle == null:
		return
	if _font == null:
		_font = get_theme_default_font()
	var vw := size.x
	var vh := size.y
	var u := vh / 1080.0   # layout unit: 1 px at 1080p
	_draw_dial(vw, vh, u)
	if _race == null:
		return
	_draw_standings(u)
	_draw_lap(vw, u)
	if _track:
		_draw_map(vh, u)
		_draw_direction(vw, vh, u)


func _panel(r: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(int(r.size.y * 0.08) + 4)
	draw_style_box(sb, r)


func _text(at: Vector2, s: String, px: float, col := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(_font, at, s, align, width, int(px), col)


func _draw_standings(u: float) -> void:
	var x := 28.0 * u
	var y := 28.0 * u
	var w := 250.0 * u
	var pos := _race.player_position()
	var total := _race.vehicles.size()
	_panel(Rect2(x, y, w, 96.0 * u))
	var ord := RaceResults._ordinal(pos)
	_text(Vector2(x + 20 * u, y + 74 * u), ord, 64.0 * u, TEXT)
	var ord_w := _font.get_string_size(ord, HORIZONTAL_ALIGNMENT_LEFT, -1, int(64.0 * u)).x
	_text(Vector2(x + 32 * u + ord_w, y + 74 * u), "/ %d" % total, 34.0 * u, MUTED)
	# Two ahead, you, one behind (more ahead when you lead the field's tail).
	var rows: Array[int] = []
	for p in range(pos - 2, pos + 2):
		if p >= 1 and p <= total:
			rows.append(p)
	var ry := y + 108.0 * u
	var row_h := 34.0 * u
	_panel(Rect2(x, ry, w, row_h * rows.size() + 12 * u))
	for k in rows.size():
		var i := _race.car_at(rows[k])
		if i < 0:
			continue
		var me := i == _race.player_index
		var base := Vector2(x + 14 * u, ry + 6 * u + row_h * (k + 1) - 9 * u)
		if me:
			draw_rect(Rect2(x + 4 * u, ry + 6 * u + row_h * k, w - 8 * u, row_h), Color(ACCENT, 0.35))
		_text(base, str(rows[k]), 24.0 * u, MUTED)
		_text(base + Vector2(34 * u, 0), "You" if me else (_names[i] if i < _names.size() else "Car %d" % (i + 1)), 24.0 * u, TEXT)
		if not me:
			var g := _race.gap_to_player(i)
			var s := "" if is_nan(g) else "%+.1f" % g
			_text(Vector2(x, base.y), s, 22.0 * u, MUTED, HORIZONTAL_ALIGNMENT_RIGHT, w - 14 * u)


func _draw_lap(vw: float, u: float) -> void:
	var w := 260.0 * u
	var x := vw - w - 28.0 * u
	var y := 28.0 * u
	_panel(Rect2(x, y, w, 132.0 * u))
	var t := _race.player()
	var lap := clampi(t.lap, 1, _race.laps)
	_text(Vector2(x + 20 * u, y + 46 * u), "Lap", 26.0 * u, MUTED)
	_text(Vector2(x + 76 * u, y + 46 * u), "%d / %d" % [lap, _race.laps], 34.0 * u, TEXT)
	var shown := t.lap_time if _vehicle.race_started else 0.0
	var col := TEXT
	if t.lap > 1 and t.last_lap_at >= 0.0 and _race.race_time - t.last_lap_at < 3.0:
		shown = t.last_lap_time
		col = ACCENT
	_text(Vector2(x + 20 * u, y + 88 * u), RaceProgress.time_text(shown), 34.0 * u, col)
	_text(Vector2(x + 20 * u, y + 120 * u), "Best " + (RaceProgress.time_text(t.best_lap_time) if t.best_lap_time > 0.0 else "--:--.--"), 22.0 * u, MUTED)


func _draw_map(vh: float, u: float) -> void:
	var s := 260.0 * u
	var box := Rect2(28.0 * u, vh - s - 28.0 * u, s, s)
	_panel(box)
	var c := box.get_center()
	var k := s * 0.86
	var pts := PackedVector2Array()
	for p in _map_points:
		pts.append(c + p * k)
	if pts.size() > 1:
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.75), 4.0 * u, true)
		# Start/finish line.
		var a := pts[0]
		var dir := _seg_dir[0] if not _seg_dir.is_empty() else Vector2.RIGHT
		var side := Vector2(-dir.y, dir.x) * 9.0 * u
		draw_line(a - side, a + side, ACCENT, 3.0 * u)
	for i in _race.vehicles.size():
		if i == _race.player_index:
			continue
		draw_circle(c + _top(_race.vehicles[i].pos) * k, 5.0 * u, Color(0.75, 0.78, 0.82))
	var me := c + _top(_vehicle.pos) * k
	var h := Vector2(_vehicle.rot.z.x, -_vehicle.rot.z.z).normalized()
	var side := Vector2(-h.y, h.x)
	draw_colored_polygon(PackedVector2Array([me + h * 11 * u, me - h * 7 * u + side * 7 * u, me - h * 7 * u - side * 7 * u]), ACCENT)


func _draw_dial(vw: float, vh: float, u: float) -> void:
	var r := 108.0 * u
	var c := Vector2(vw - r - 44.0 * u, vh - r - 36.0 * u)
	_panel(Rect2(c - Vector2(r, r) - Vector2(16, 16) * u, Vector2(r, r) * 2.0 + Vector2(32, 26) * u))
	# 240 degree arc from lower left, clockwise over the top, to lower right.
	var start := deg_to_rad(150.0)
	var sweep := deg_to_rad(240.0)
	var rpm := clampf(_vehicle.engine.rpm, 0.0, MAX_RPM)
	var red_at := start + sweep * REDLINE / MAX_RPM
	var width := 10.0 * u
	draw_arc(c, r - width, start, start + sweep, 64, Color(1, 1, 1, 0.18), width, true)
	draw_arc(c, r - width, red_at, start + sweep, 24, Color(0.85, 0.12, 0.1, 0.55), width, true)
	var to := start + sweep * rpm / MAX_RPM
	draw_arc(c, r - width, start, to, 64, ACCENT if rpm < REDLINE else Color(1.0, 0.2, 0.12), width, true)
	var speed := int(absf(_vehicle.speedometer()))
	_text(Vector2(c.x - r, c.y + 18 * u), str(speed), 64.0 * u, TEXT, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	_text(Vector2(c.x - r, c.y + 48 * u), "km/h", 22.0 * u, MUTED, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	var g := _vehicle.engine.gear
	var gear := "R" if g < 0 else ("N" if g == 0 else str(g))
	_text(Vector2(c.x - r, c.y + r - 2 * u), gear, 36.0 * u, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)


func _draw_direction(vw: float, vh: float, u: float) -> void:
	var cx := vw * 0.5
	var y := 70.0 * u
	if _wrong_way > WRONG_WAY_SECONDS:
		var blink := fmod(_wrong_way, 0.8) < 0.55
		var w := 360.0 * u
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.75, 0.08, 0.06, 0.85 if blink else 0.6)
		sb.set_corner_radius_all(int(10 * u))
		draw_style_box(sb, Rect2(cx - w / 2.0, y - 46 * u, w, 70 * u))
		_text(Vector2(cx - w / 2.0, y + 6 * u), "Wrong way", 44.0 * u, TEXT, HORIZONTAL_ALIGNMENT_CENTER, w)
		return
	if _hint_alpha <= 0.01 or _hint.is_empty():
		return
	var a := _hint_alpha
	var dir: float = _hint.dir
	var n: int = _hint.chevrons
	var size_px := 34.0 * u
	var gap := 26.0 * u
	var total_w := gap * (n - 1)
	for k in n:
		var x := cx - total_w / 2.0 + gap * k
		var tip := Vector2(x + dir * size_px * 0.45, y)
		var back := Vector2(x - dir * size_px * 0.45, 0.0)
		var pts := PackedVector2Array([back + Vector2(0, y - size_px * 0.6), tip, back + Vector2(0, y + size_px * 0.6)])
		draw_polyline(pts, Color(0, 0, 0, 0.5 * a), 12.0 * u, true)
		draw_polyline(pts, Color(ACCENT, a), 7.0 * u, true)
	var label: String = ["", "", "Sharp ", "Hairpin "][n] + ("right" if dir > 0 else "left")
	label = label.capitalize() if n == 1 else label
	_text(Vector2(cx - 150 * u, y + 52 * u), label, 22.0 * u, Color(TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, 300 * u)
