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
##
## Styled as rusty analog instruments to suit the game: riveted plates of
## rusted steel (a noise texture made at start-up, nothing loaded) and a
## round rev counter with a pitted bezel, ticks, a red zone, a needle, shift
## lamps, an odometer-style speed window and a gear plate.

const ACCENT := Color(0.93, 0.47, 0.16)
const PANEL := Color(0.07, 0.045, 0.03, 0.80)
const TEXT := Color(0.96, 0.91, 0.80)
const MUTED := Color(0.78, 0.66, 0.54)
const RUST_DARK := Color(0.16, 0.075, 0.035)
const RUST := Color(0.50, 0.21, 0.08)
const RUST_LIGHT := Color(0.74, 0.40, 0.16)
const FACE := Color(0.075, 0.06, 0.05)
const NEEDLE := Color(0.98, 0.62, 0.20)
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
var _rust: Texture2D
var _bold: Font


func _init() -> void:
	name = "ModernHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rust = _make_rust(256)


## Seamless rusted-steel texture: blotchy rust over pitted dark metal.
static func _make_rust(px: int) -> Texture2D:
	var blotch := FastNoiseLite.new()
	blotch.seed = 7
	blotch.frequency = 0.012
	blotch.fractal_octaves = 4
	var pits := FastNoiseLite.new()
	pits.seed = 21
	pits.noise_type = FastNoiseLite.TYPE_CELLULAR
	pits.frequency = 0.06
	var a := blotch.get_seamless_image(px, px)
	var b := pits.get_seamless_image(px, px)
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	for y in px:
		for x in px:
			var t := a.get_pixel(x, y).r
			var pit := b.get_pixel(x, y).r
			var c := RUST_DARK.lerp(RUST, smoothstep(0.25, 0.6, t)).lerp(RUST_LIGHT, smoothstep(0.62, 0.85, t))
			c = c.darkened(0.35 * (1.0 - smoothstep(0.0, 0.25, pit)))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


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


## A riveted plate: rusted steel frame around a dark, readable centre.
func _panel(r: Rect2) -> void:
	var u := size.y / 1080.0
	var rim := 7.0 * u
	draw_texture_rect(_rust, r, true, Color(1, 1, 1, 0.95))
	draw_rect(r, Color(0, 0, 0, 0.55), false, 2.0 * u)
	var inner := r.grow(-rim)
	draw_rect(inner, PANEL)
	draw_rect(inner, Color(RUST_LIGHT, 0.35), false, 1.5 * u)
	for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
		var at: Vector2 = c + (r.get_center() - c).sign() * rim * 0.55
		_rivet(at, 2.6 * u)


func _rivet(at: Vector2, rad: float) -> void:
	draw_circle(at + Vector2(0.6, 0.8) * rad * 0.5, rad, Color(0, 0, 0, 0.6))
	draw_circle(at, rad, Color(0.55, 0.42, 0.32))
	draw_circle(at - Vector2(0.35, 0.35) * rad, rad * 0.4, Color(0.9, 0.8, 0.65, 0.8))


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
		draw_polyline(pts, Color(TEXT, 0.8), 4.0 * u, true)
		# Start/finish line.
		var a := pts[0]
		var dir := _seg_dir[0] if not _seg_dir.is_empty() else Vector2.RIGHT
		var side := Vector2(-dir.y, dir.x) * 9.0 * u
		draw_line(a - side, a + side, ACCENT, 3.0 * u)
	for i in _race.vehicles.size():
		if i == _race.player_index:
			continue
		draw_circle(c + _top(_race.vehicles[i].pos) * k, 5.0 * u, MUTED)
	var me := c + _top(_vehicle.pos) * k
	var h := Vector2(_vehicle.rot.z.x, -_vehicle.rot.z.z).normalized()
	var side := Vector2(-h.y, h.x)
	draw_colored_polygon(PackedVector2Array([me + h * 11 * u, me - h * 7 * u + side * 7 * u, me - h * 7 * u - side * 7 * u]), ACCENT)


func _draw_dial(vw: float, vh: float, u: float) -> void:
	var r := 150.0 * u
	var c := Vector2(vw - r - 36.0 * u, vh - r - 30.0 * u)
	# Pitted rust bezel, then the dark face.
	_textured_circle(c + Vector2(3, 4) * u, r + 4.0 * u, null, Color(0, 0, 0, 0.5))
	_textured_circle(c, r, _rust, Color.WHITE)
	draw_arc(c, r - 1.0 * u, 0.0, TAU, 96, Color(0, 0, 0, 0.6), 2.0 * u, true)
	var face := r * 0.86
	draw_circle(c, face, FACE)
	draw_arc(c, face, 0.0, TAU, 96, Color(RUST_LIGHT, 0.6), 2.0 * u, true)
	_rivet(c + Vector2(r * 0.93, 0).rotated(deg_to_rad(30)), 3.0 * u)
	_rivet(c + Vector2(-r * 0.93, 0).rotated(deg_to_rad(-30)), 3.0 * u)
	# 240 degrees from lower left, clockwise over the top, to lower right.
	var start := deg_to_rad(150.0)
	var sweep := deg_to_rad(240.0)
	var red_at := start + sweep * REDLINE / MAX_RPM
	draw_arc(c, face * 0.86, red_at, start + sweep, 32, Color(0.78, 0.1, 0.06, 0.9), 7.0 * u, true)
	for k in 21:
		var a := start + sweep * k / 20.0
		var dir := Vector2.from_angle(a)
		var major := k % 2 == 0
		var col := Color(0.93, 0.86, 0.72) if k < 15 else Color(1.0, 0.45, 0.35)
		draw_line(c + dir * face * (0.72 if major else 0.79), c + dir * face * 0.9, col, (3.0 if major else 1.5) * u, true)
		if major:
			_text(c + dir * face * 0.58 + Vector2(-20, 9) * u, str(k / 2), 24.0 * u, col, HORIZONTAL_ALIGNMENT_CENTER, 40.0 * u)
	_text(Vector2(c.x - r, c.y - face * 0.24), "x1000 rpm", 14.0 * u, MUTED, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	# Shift lamps, set into the top of the bezel.
	var rpm := clampf(_vehicle.engine.rpm, 0.0, MAX_RPM * 1.05)
	var lamps := [[6000.0, Color(0.2, 0.9, 0.3)], [7500.0, Color(1.0, 0.8, 0.15)], [8800.0, Color(1.0, 0.18, 0.1)]]
	for k in 3:
		var at := c + Vector2((k - 1) * 22.0 * u, -r * 0.93)
		var on: bool = rpm > lamps[k][0]
		var lc: Color = lamps[k][1]
		draw_circle(at, 8.0 * u, Color(0.03, 0.02, 0.02))
		draw_circle(at, 6.0 * u, lc if on else lc.darkened(0.8))
		if on:
			draw_circle(at - Vector2(2, 2) * u, 2.0 * u, Color(1, 1, 1, 0.7))
	# Odometer-style speed window and the gear plate.
	var speed := int(absf(_vehicle.speedometer()))
	var win := Rect2(c + Vector2(-50, 34) * u, Vector2(100, 42) * u)
	draw_rect(win, Color(0.02, 0.015, 0.01))
	draw_rect(win, Color(RUST_LIGHT, 0.7), false, 2.0 * u)
	_text(Vector2(win.position.x, win.end.y - 7 * u), "%03d" % mini(speed, 999), 32.0 * u, NEEDLE, HORIZONTAL_ALIGNMENT_CENTER, win.size.x)
	_text(Vector2(c.x - r, win.end.y + 18 * u), "km/h", 15.0 * u, MUTED, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	var g := _vehicle.engine.gear
	var gear := "R" if g < 0 else ("N" if g == 0 else str(g))
	var plate := Rect2(c + Vector2(r * 0.66, r * 0.52), Vector2(50, 56) * u)
	_panel(plate)
	_text(Vector2(plate.position.x, plate.end.y - 10 * u), gear, 34.0 * u, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, plate.size.x)
	# Needle: tapered, with a shadow, from behind the hub.
	var a := start + sweep * minf(rpm, MAX_RPM * 1.03) / MAX_RPM
	var d := Vector2.from_angle(a)
	var side := Vector2(-d.y, d.x)
	var tip := c + d * face * 0.86
	var tail := c - d * face * 0.16
	var shadow := Vector2(3, 4) * u
	var needle := PackedVector2Array([tail + side * 5.0 * u, tip + side * 1.2 * u, tip - side * 1.2 * u, tail - side * 5.0 * u])
	var shadowed := PackedVector2Array()
	for p in needle:
		shadowed.append(p + shadow)
	draw_colored_polygon(shadowed, Color(0, 0, 0, 0.45))
	draw_colored_polygon(needle, NEEDLE)
	draw_circle(c, 13.0 * u, RUST)
	draw_circle(c, 9.0 * u, Color(0.12, 0.08, 0.06))
	draw_circle(c - Vector2(3, 3) * u, 3.0 * u, Color(1, 0.9, 0.75, 0.5))


## A filled circle, textured with the rust or flat-coloured when tex is null.
func _textured_circle(c: Vector2, r: float, tex: Texture2D, col: Color) -> void:
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for k in 64:
		var d := Vector2.from_angle(TAU * k / 64.0)
		pts.append(c + d * r)
		uvs.append(Vector2(0.5, 0.5) + d * 0.5)
	if tex:
		draw_polygon(pts, PackedColorArray([col]), uvs, tex)
	else:
		draw_colored_polygon(pts, col)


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
