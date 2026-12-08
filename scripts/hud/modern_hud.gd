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
## Analog instruments, styled per car after each car's original rev counter
## (theme_for): riveted metal plates (noise textures made at start-up,
## nothing loaded) and a round rev counter with a bezel, ticks, a red zone,
## a needle, shift lamps, a speed window and a gear plate.
##   Feral Max   chrome bezel, silver face with a red splatter, red LED speed
##   Mustang     pitted rust bezel and face, cream numerals (the rusty look)
##   Exotic      thin polished chrome, silver face, teal swirl and accents
##   Orc         chrome bezel, deep red face, green triangle markers
##   Skeeto      chrome bezel, olive face, yellow-green LCD
##   Pickup      brass bezel ringed with rivets, dark face, orange needle
##   Supercar    carbon bezel, black face, neon ticks in the driver's colour

const RUST_DARK := Color(0.16, 0.075, 0.035)
const RUST := Color(0.50, 0.21, 0.08)
const RUST_LIGHT := Color(0.74, 0.40, 0.16)
## The rusty theme; every other theme overrides parts of it.
const BASE_THEME := {
	"bezel": "rust",                       # material: rust, chrome, brass, olive, carbon
	"bevel": 0.25,                         # light catching the bezel's top left
	"face_ratio": 0.86,                    # face radius / dial radius
	"face": Color(0.075, 0.06, 0.05),
	"face_tex": "",                        # material for the face, tinted by face
	"face_alpha": 0.6,                     # face opacity in glass mode (light faces keep more)
	"face_ring": Color(0.74, 0.40, 0.16, 0.6),
	"decor": "",                           # splatter, swirl
	"decor_color": Color.WHITE,
	"tick": Color(0.93, 0.86, 0.72),
	"red_tick": Color(1.0, 0.45, 0.35),
	"red_arc": Color(0.78, 0.1, 0.06, 0.9),
	"numeral": Color(0.93, 0.86, 0.72),
	"numeral_shadow": Color(0, 0, 0, 0.0),
	"markers": "",                         # triangles: major ticks as triangles
	"marker_color": Color.WHITE,
	"glow": false,                         # neon ticks
	"label": Color(0.78, 0.66, 0.54),
	"needle": Color(0.98, 0.62, 0.20),
	"hub": Color(0.50, 0.21, 0.08),
	"window": Color(0.02, 0.015, 0.01),
	"window_text": Color(0.98, 0.62, 0.20),
	"window_rim": Color(0.74, 0.40, 0.16, 0.7),
	"rivets": 2,
	"rivet": Color(0.55, 0.42, 0.32),
	"panel": "rust",
	"panel_fill": Color(0.07, 0.045, 0.03, 0.80),
	"panel_edge": Color(0.74, 0.40, 0.16, 0.35),
	"accent": Color(0.93, 0.47, 0.16),
	"text": Color(0.96, 0.91, 0.80),
	"muted": Color(0.78, 0.66, 0.54),
}
## Supercar drivers each had their own neon colour on the original tacho.
const SUPERCAR_COLOURS := {
	"mach": Color(0.25, 1.0, 0.55), "armadillo": Color(1.0, 0.85, 0.15),
	"alter": Color(1.0, 0.52, 0.12), "komodo": Color(0.3, 0.72, 1.0),
	"panther": Color(0.78, 0.8, 0.85), "volt": Color(0.22, 0.5, 1.0),
	"razer": Color(1.0, 0.22, 0.2), "argon": Color(0.72, 0.38, 1.0),
}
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
## See-through instruments, like the floating gauges of modern racers:
## faces and plates let the track show through. Toggled in the viewer (F2).
var glass := true
var _t: Dictionary = BASE_THEME
var _materials := {}                      # material name -> Texture2D, made once


func _init() -> void:
	name = "ModernHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The HUD style for a car (its folder, as "feral max") and driver.
static func theme_for(car_folder: String, driver: String) -> Dictionary:
	var o := {}
	match car_folder.to_lower().rstrip("0123456789").strip_edges():
		"feral max":
			o = {"bezel": "chrome", "bevel": 0.45, "face": Color(0.84, 0.84, 0.86), "face_tex": "chrome", "face_alpha": 0.8,
				"face_ring": Color(0.35, 0.35, 0.38, 0.8), "decor": "splatter", "decor_color": Color(0.78, 0.06, 0.05, 0.8),
				"tick": Color(0.1, 0.09, 0.09), "red_tick": Color(0.75, 0.05, 0.03), "red_arc": Color(0.8, 0.05, 0.03, 0.9),
				"numeral": Color(0.1, 0.09, 0.09), "label": Color(0.25, 0.22, 0.22), "needle": Color(0.9, 0.08, 0.05),
				"hub": Color(0.72, 0.73, 0.76), "window": Color(0.14, 0.01, 0.01), "window_text": Color(1.0, 0.18, 0.12),
				"window_rim": Color(0.55, 0.56, 0.6), "rivets": 2, "rivet": Color(0.68, 0.7, 0.73),
				"panel": "chrome", "panel_fill": Color(0.06, 0.05, 0.05, 0.82), "panel_edge": Color(0.85, 0.2, 0.15, 0.5),
				"accent": Color(0.95, 0.16, 0.1), "text": Color(0.96, 0.95, 0.95), "muted": Color(0.72, 0.7, 0.7)}
		"mustang":
			o = {"face": Color(0.55, 0.5, 0.45), "face_tex": "rust", "face_alpha": 0.75, "numeral_shadow": Color(0, 0, 0, 0.7),
				"face_ring": Color(0.1, 0.05, 0.02, 0.8), "label": Color(0.93, 0.86, 0.72),
				"window": Color(0.2, 0.03, 0.02), "needle": Color(0.95, 0.85, 0.6), "rivets": 4}
		"exotic":
			var teal := Color(0.18, 0.78, 0.82)
			o = {"bezel": "chrome", "bevel": 0.55, "face_ratio": 0.9, "face": Color(0.8, 0.82, 0.85), "face_tex": "chrome", "face_alpha": 0.8,
				"face_ring": Color(0.3, 0.32, 0.36, 0.8), "decor": "swirl", "decor_color": teal,
				"tick": Color(0.12, 0.13, 0.15), "red_tick": Color(0.75, 0.08, 0.06), "red_arc": Color(0.8, 0.1, 0.08, 0.8),
				"numeral": Color(0.12, 0.13, 0.15), "label": Color(0.3, 0.32, 0.36), "needle": Color(0.9, 0.12, 0.08),
				"hub": Color(0.75, 0.77, 0.8), "window": Color(0.16, 0.02, 0.02), "window_text": Color(1.0, 0.3, 0.2),
				"window_rim": teal, "rivets": 0, "rivet": Color(0.7, 0.72, 0.75),
				"panel": "chrome", "panel_fill": Color(0.04, 0.06, 0.07, 0.82), "panel_edge": Color(teal, 0.5),
				"accent": teal, "text": Color(0.94, 0.97, 0.98), "muted": Color(0.62, 0.72, 0.75)}
		"orc":
			var green := Color(0.3, 0.82, 0.3)
			o = {"bezel": "chrome", "bevel": 0.45, "face": Color(0.42, 0.05, 0.04),
				"face_ring": Color(0.2, 0.02, 0.02, 0.9), "tick": Color(0.97, 0.95, 0.92), "red_tick": Color(1.0, 0.8, 0.2),
				"red_arc": Color(1.0, 0.7, 0.1, 0.75), "numeral": Color(0.97, 0.95, 0.92), "numeral_shadow": Color(0, 0, 0, 0.5),
				"markers": "triangles", "marker_color": green, "label": Color(0.95, 0.75, 0.7),
				"needle": Color(0.97, 0.95, 0.92), "hub": Color(0.72, 0.73, 0.76),
				"window": Color(0.74, 0.78, 0.74), "window_text": Color(0.1, 0.12, 0.1), "window_rim": Color(0.6, 0.62, 0.66),
				"rivets": 6, "rivet": Color(0.68, 0.7, 0.73),
				"panel": "chrome", "panel_fill": Color(0.12, 0.02, 0.02, 0.82), "panel_edge": Color(green, 0.5),
				"accent": green, "text": Color(0.97, 0.95, 0.92), "muted": Color(0.85, 0.65, 0.62)}
		"skeeto":
			var lime := Color(0.8, 0.9, 0.2)
			o = {"bezel": "chrome", "bevel": 0.45, "face": Color(0.85, 0.85, 0.7), "face_tex": "olive", "face_alpha": 0.72,
				"face_ring": Color(0.1, 0.1, 0.02, 0.8), "tick": Color(0.98, 0.95, 0.6), "red_tick": Color(1.0, 0.35, 0.2),
				"numeral": Color(0.98, 0.96, 0.82), "numeral_shadow": Color(0, 0, 0, 0.6), "label": Color(0.95, 0.92, 0.7),
				"needle": Color(1.0, 0.95, 0.3), "hub": Color(0.75, 0.77, 0.8),
				"window": Color(0.72, 0.8, 0.18), "window_text": Color(0.12, 0.14, 0.04), "window_rim": Color(0.6, 0.62, 0.66),
				"rivets": 0, "rivet": Color(0.7, 0.72, 0.75),
				"panel": "olive", "panel_fill": Color(0.06, 0.07, 0.02, 0.82), "panel_edge": Color(lime, 0.45),
				"accent": lime, "text": Color(0.97, 0.97, 0.88), "muted": Color(0.78, 0.8, 0.6)}
		"pickup":
			o = {"bezel": "brass", "bevel": 0.3, "face": Color(0.09, 0.08, 0.06),
				"face_ring": Color(0.85, 0.68, 0.32, 0.6), "tick": Color(0.95, 0.88, 0.7), "numeral": Color(0.95, 0.88, 0.7),
				"label": Color(0.8, 0.7, 0.5), "needle": Color(1.0, 0.5, 0.1), "hub": Color(0.6, 0.45, 0.18),
				"window": Color(0.72, 0.74, 0.72), "window_text": Color(0.1, 0.1, 0.1), "window_rim": Color(0.85, 0.68, 0.32, 0.8),
				"rivets": 14, "rivet": Color(0.7, 0.55, 0.3),
				"panel": "brass", "panel_fill": Color(0.07, 0.055, 0.03, 0.82), "panel_edge": Color(0.85, 0.68, 0.32, 0.4),
				"accent": Color(1.0, 0.55, 0.15), "text": Color(0.97, 0.92, 0.8), "muted": Color(0.8, 0.7, 0.52)}
		"supercar":
			var neon: Color = SUPERCAR_COLOURS.get(driver.to_lower(), Color(0.25, 1.0, 0.55))
			o = {"bezel": "carbon", "bevel": 0.2, "face_ratio": 0.92, "face": Color(0.025, 0.025, 0.03),
				"face_ring": Color(neon, 0.5), "tick": neon, "red_tick": Color(1.0, 0.2, 0.15), "red_arc": Color(1.0, 0.15, 0.1, 0.55),
				"numeral": neon, "glow": true, "label": Color(neon, 0.7), "needle": Color(0.95, 0.97, 1.0),
				"hub": Color(0.12, 0.12, 0.14), "window": Color(0.03, 0.02, 0.0), "window_text": Color(1.0, 0.68, 0.12),
				"window_rim": Color(neon, 0.6), "rivets": 0, "rivet": Color(0.3, 0.3, 0.33),
				"panel": "carbon", "panel_fill": Color(0.02, 0.02, 0.025, 0.82), "panel_edge": Color(neon, 0.45),
				"accent": neon, "text": Color(0.95, 0.96, 0.98), "muted": Color(0.62, 0.64, 0.68)}
	return BASE_THEME.merged(o, true)


## A seamless 256 px metal texture, made on first use.
func _material(kind: String) -> Texture2D:
	if not _materials.has(kind):
		_materials[kind] = _make_material(kind, 256)
	return _materials[kind]


static func _make_material(kind: String, px: int) -> Texture2D:
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	if kind == "carbon":
		# Woven carbon: 8 px cells, threads alternating across and down.
		for y in px:
			for x in px:
				var across := ((x / 8) + (y / 8)) % 2 == 0
				var f := float((x if across else y) % 8) / 8.0
				var v := 0.05 + 0.09 * sin(f * PI)
				img.set_pixel(x, y, Color(v, v, v * 1.08))
		return ImageTexture.create_from_image(img)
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
	var dark := RUST_DARK
	var mid := RUST
	var light := RUST_LIGHT
	var pit_depth := 0.35
	match kind:
		"brass":
			dark = Color(0.22, 0.14, 0.05)
			mid = Color(0.58, 0.42, 0.17)
			light = Color(0.86, 0.70, 0.36)
			pit_depth = 0.3
		"olive":
			dark = Color(0.2, 0.2, 0.06)
			mid = Color(0.4, 0.4, 0.12)
			light = Color(0.58, 0.58, 0.2)
			pit_depth = 0.15
		"chrome":
			dark = Color(0.36, 0.37, 0.4)
			mid = Color(0.62, 0.64, 0.67)
			light = Color(0.9, 0.91, 0.94)
			pit_depth = 0.0
			# Brushed: fine noise smeared along each row (wrapping, so seamless).
			var fine := FastNoiseLite.new()
			fine.seed = 3
			fine.frequency = 0.08
			a = fine.get_seamless_image(px, px)
			var smeared := Image.create(px, px, false, Image.FORMAT_RGBA8)
			var reach := 24
			for y in px:
				var sum := 0.0
				for x in range(-reach, reach + 1):
					sum += a.get_pixel((x + px) % px, y).r
				for x in px:
					var v := sum / (reach * 2 + 1)
					smeared.set_pixel(x, y, Color(v, v, v))
					sum += a.get_pixel((x + reach + 1) % px, y).r - a.get_pixel((x - reach + px) % px, y).r
			a = smeared
	for y in px:
		for x in px:
			var t := a.get_pixel(x, y).r
			var c := dark.lerp(mid, smoothstep(0.25, 0.6, t)).lerp(light, smoothstep(0.62, 0.85, t))
			if kind == "chrome":
				c = dark.lerp(light, clampf((t - 0.3) * 2.5, 0.0, 1.0))
			if pit_depth > 0.0:
				c = c.darkened(pit_depth * (1.0 - smoothstep(0.0, 0.25, b.get_pixel(x, y).r)))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func setup(vehicle: PhysicsVehicle, race: RaceProgress, track: LapTrack, names: Array[String],
		car_folder := "", driver := "") -> void:
	_t = theme_for(car_folder, driver)
	if vehicle:
		for kind: String in [_t.bezel, _t.panel, _t.face_tex]:
			if kind != "":
				_material(kind)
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
	if _vehicle == null or size.y < 100.0:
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
	var frame_alpha := 0.75 if glass else 0.95
	var fill: Color = _t.panel_fill
	if glass:
		fill.a *= 0.55
	draw_texture_rect(_material(_t.panel), r, true, Color(1, 1, 1, frame_alpha))
	draw_rect(r, Color(0, 0, 0, 0.55), false, 2.0 * u)
	var inner := r.grow(-rim)
	draw_rect(inner, fill)
	draw_rect(inner, _t.panel_edge, false, 1.5 * u)
	for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
		var at: Vector2 = c + (r.get_center() - c).sign() * rim * 0.55
		_rivet(at, 2.6 * u)


func _rivet(at: Vector2, rad: float) -> void:
	draw_circle(at + Vector2(0.6, 0.8) * rad * 0.5, rad, Color(0, 0, 0, 0.6))
	var rc: Color = _t.rivet
	draw_circle(at, rad, rc)
	draw_circle(at - Vector2(0.35, 0.35) * rad, rad * 0.4, Color(rc.lightened(0.6), 0.8))


func _text(at: Vector2, s: String, px: float, col := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(_font, at, s, align, width, int(px), col)


func _draw_standings(u: float) -> void:
	var x := 28.0 * u
	var y := 28.0 * u
	var w := 250.0 * u
	var pos := _race.player_position()
	var total := _race.vehicles.size()
	_panel(Rect2(x, y, w, 96.0 * u))
	var ord := RaceResults._ordinal(pos)
	_text(Vector2(x + 20 * u, y + 74 * u), ord, 64.0 * u, _t.text)
	var ord_w := _font.get_string_size(ord, HORIZONTAL_ALIGNMENT_LEFT, -1, int(64.0 * u)).x
	_text(Vector2(x + 32 * u + ord_w, y + 74 * u), "/ %d" % total, 34.0 * u, _t.muted)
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
			draw_rect(Rect2(x + 4 * u, ry + 6 * u + row_h * k, w - 8 * u, row_h), Color(_t.accent, 0.35))
		_text(base, str(rows[k]), 24.0 * u, _t.muted)
		_text(base + Vector2(34 * u, 0), "You" if me else (_names[i] if i < _names.size() else "Car %d" % (i + 1)), 24.0 * u, _t.text)
		if not me:
			var g := _race.gap_to_player(i)
			var s := "" if is_nan(g) else "%+.1f" % g
			_text(Vector2(x, base.y), s, 22.0 * u, _t.muted, HORIZONTAL_ALIGNMENT_RIGHT, w - 14 * u)


func _draw_lap(vw: float, u: float) -> void:
	var w := 260.0 * u
	var x := vw - w - 28.0 * u
	var y := 28.0 * u
	_panel(Rect2(x, y, w, 132.0 * u))
	var t := _race.player()
	var lap := clampi(t.lap, 1, _race.laps)
	_text(Vector2(x + 20 * u, y + 46 * u), "Lap", 26.0 * u, _t.muted)
	_text(Vector2(x + 76 * u, y + 46 * u), "%d / %d" % [lap, _race.laps], 34.0 * u, _t.text)
	var shown := t.lap_time if _vehicle.race_started else 0.0
	var col: Color = _t.text
	if t.lap > 1 and t.last_lap_at >= 0.0 and _race.race_time - t.last_lap_at < 3.0:
		shown = t.last_lap_time
		col = _t.accent
	_text(Vector2(x + 20 * u, y + 88 * u), RaceProgress.time_text(shown), 34.0 * u, col)
	_text(Vector2(x + 20 * u, y + 120 * u), "Best " + (RaceProgress.time_text(t.best_lap_time) if t.best_lap_time > 0.0 else "--:--.--"), 22.0 * u, _t.muted)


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
		draw_polyline(pts, Color(_t.text, 0.8), 4.0 * u, true)
		# Start/finish line.
		var a := pts[0]
		var dir := _seg_dir[0] if not _seg_dir.is_empty() else Vector2.RIGHT
		var side := Vector2(-dir.y, dir.x) * 9.0 * u
		draw_line(a - side, a + side, _t.accent, 3.0 * u)
	for i in _race.vehicles.size():
		if i == _race.player_index:
			continue
		draw_circle(c + _top(_race.vehicles[i].pos) * k, 5.0 * u, _t.muted)
	var me := c + _top(_vehicle.pos) * k
	var h := Vector2(_vehicle.rot.z.x, -_vehicle.rot.z.z).normalized()
	var side := Vector2(-h.y, h.x)
	draw_colored_polygon(PackedVector2Array([me + h * 11 * u, me - h * 7 * u + side * 7 * u, me - h * 7 * u - side * 7 * u]), _t.accent)


func _draw_dial(vw: float, vh: float, u: float) -> void:
	var r := 150.0 * u
	var c := Vector2(vw - r - 36.0 * u, vh - r - 30.0 * u)
	# Bezel, with light catching its top left, then the face.
	var face := r * float(_t.face_ratio)
	if glass:
		# A ring of bezel and its shadow, so the face can be see-through.
		draw_arc(c + Vector2(3, 4) * u, (r + face) * 0.5 + 2.0 * u, 0.0, TAU, 96, Color(0, 0, 0, 0.4), r - face + 4.0 * u, true)
		_textured_ring(c, face, r, _material(_t.bezel), Color(1, 1, 1, 0.92))
	else:
		_textured_circle(c + Vector2(3, 4) * u, r + 4.0 * u, null, Color(0, 0, 0, 0.5))
		_textured_circle(c, r, _material(_t.bezel), Color.WHITE)
	var bevel: float = _t.bevel
	draw_arc(c, r - 3.0 * u, deg_to_rad(160), deg_to_rad(300), 48, Color(1, 1, 1, bevel), 4.0 * u, true)
	draw_arc(c, r - 3.0 * u, deg_to_rad(-20), deg_to_rad(120), 48, Color(0, 0, 0, bevel), 4.0 * u, true)
	draw_arc(c, r - 1.0 * u, 0.0, TAU, 96, Color(0, 0, 0, 0.6), 2.0 * u, true)
	draw_arc(c, face + 2.0 * u, deg_to_rad(-20), deg_to_rad(120), 48, Color(1, 1, 1, bevel * 0.8), 3.0 * u, true)
	var face_col: Color = _t.face
	if glass:
		face_col.a = _t.face_alpha
	if _t.face_tex != "":
		_textured_circle(c, face, _material(_t.face_tex), face_col)
	else:
		draw_circle(c, face, face_col)
	_draw_decor(c, face, u)
	draw_arc(c, face, 0.0, TAU, 96, _t.face_ring, 2.0 * u, true)
	_draw_bezel_rivets(c, r, u)
	# 240 degrees from lower left, clockwise over the top, to lower right.
	var start := deg_to_rad(150.0)
	var sweep := deg_to_rad(240.0)
	var red_at := start + sweep * REDLINE / MAX_RPM
	var glow: bool = _t.glow
	if glow:
		draw_arc(c, face * 0.92, start, red_at, 64, Color(_t.tick, 0.35), 2.0 * u, true)
	draw_arc(c, face * 0.86, red_at, start + sweep, 32, _t.red_arc, 7.0 * u, true)
	for k in 21:
		var a := start + sweep * k / 20.0
		var dir := Vector2.from_angle(a)
		var major := k % 2 == 0
		var col: Color = _t.tick if k < 15 else _t.red_tick
		var inner := c + dir * face * (0.72 if major else 0.79)
		var outer := c + dir * face * 0.9
		var width := (3.0 if major else 1.5) * u
		if glow:
			draw_line(inner, outer, Color(col, 0.25), width * 3.5, true)
		if major and _t.markers == "triangles":
			var side := Vector2(-dir.y, dir.x) * face * 0.055
			draw_colored_polygon(PackedVector2Array([outer + side, outer - side, c + dir * face * 0.74]),
				_t.marker_color if k < 15 else _t.red_tick)
		else:
			draw_line(inner, outer, col, width, true)
		if major:
			var at := c + dir * face * 0.58 + Vector2(-20, 9) * u
			var ncol: Color = _t.numeral if k < 15 else _t.red_tick
			if glow:
				ncol = col
			var sh: Color = _t.numeral_shadow
			if sh.a > 0.0:
				_text(at + Vector2(2, 2) * u, str(k / 2), 24.0 * u, sh, HORIZONTAL_ALIGNMENT_CENTER, 40.0 * u)
			_text(at, str(k / 2), 24.0 * u, ncol, HORIZONTAL_ALIGNMENT_CENTER, 40.0 * u)
	_text(Vector2(c.x - r, c.y - face * 0.24), "x1000 rpm", 14.0 * u, _t.label, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	# Shift lamps, set into the top of the bezel.
	var rpm := clampf(_vehicle.engine.rpm, 0.0, MAX_RPM * 1.05)
	var lamps := [[6000.0, Color(0.2, 0.9, 0.3)], [7500.0, Color(1.0, 0.8, 0.15)], [8800.0, Color(1.0, 0.18, 0.1)]]
	for k in 3:
		var at := c + Vector2((k - 1) * 22.0 * u, -(r + face) * 0.5)
		var on: bool = rpm > lamps[k][0]
		var lc: Color = lamps[k][1]
		draw_circle(at, 8.0 * u, Color(0.03, 0.02, 0.02))
		if on:
			draw_circle(at, 11.0 * u, Color(lc, 0.3))
		draw_circle(at, 6.0 * u, lc if on else lc.darkened(0.8))
		if on:
			draw_circle(at - Vector2(2, 2) * u, 2.0 * u, Color(1, 1, 1, 0.7))
	# Speed window and the gear plate.
	var speed := int(absf(_vehicle.speedometer()))
	var win := Rect2(c + Vector2(-50, 34) * u, Vector2(100, 42) * u)
	draw_rect(win, _t.window)
	draw_rect(win, _t.window_rim, false, 2.0 * u)
	var wt: Color = _t.window_text
	if glow:
		_text(Vector2(win.position.x, win.end.y - 7 * u), "%03d" % mini(speed, 999), 34.0 * u, Color(wt, 0.3), HORIZONTAL_ALIGNMENT_CENTER, win.size.x)
	_text(Vector2(win.position.x, win.end.y - 7 * u), "%03d" % mini(speed, 999), 32.0 * u, wt, HORIZONTAL_ALIGNMENT_CENTER, win.size.x)
	_text(Vector2(c.x - r, win.end.y + 18 * u), "km/h", 15.0 * u, _t.label, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	var g := _vehicle.engine.gear
	var gear := "R" if g < 0 else ("N" if g == 0 else str(g))
	var plate := Rect2(c + Vector2(r * 0.66, r * 0.52), Vector2(50, 56) * u)
	_panel(plate)
	_text(Vector2(plate.position.x, plate.end.y - 10 * u), gear, 34.0 * u, _t.accent, HORIZONTAL_ALIGNMENT_CENTER, plate.size.x)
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
	if glow:
		draw_line(tail, tip, Color(_t.tick, 0.3), 9.0 * u, true)
	draw_colored_polygon(needle, _t.needle)
	var hub: Color = _t.hub
	draw_circle(c, 13.0 * u, hub)
	draw_circle(c, 9.0 * u, hub.darkened(0.6))
	draw_circle(c - Vector2(3, 3) * u, 3.0 * u, Color(1, 1, 1, 0.5))


## A textured ring between two radii (the bezel around a see-through face).
func _textured_ring(c: Vector2, inner: float, outer: float, tex: Texture2D, col: Color) -> void:
	var steps := 64
	for k in steps:
		var a0 := Vector2.from_angle(TAU * k / steps)
		var a1 := Vector2.from_angle(TAU * (k + 1) / steps)
		var pts := PackedVector2Array([c + a0 * outer, c + a1 * outer, c + a1 * inner, c + a0 * inner])
		var uvs := PackedVector2Array()
		for p in pts:
			uvs.append(Vector2(0.5, 0.5) + (p - c) / (outer * 2.0))
		draw_polygon(pts, PackedColorArray([col]), uvs, tex)


## Rivets round the bezel, clear of the shift lamps at the top.
func _draw_bezel_rivets(c: Vector2, r: float, u: float) -> void:
	var n: int = _t.rivets
	var ring := (r + r * float(_t.face_ratio)) * 0.5
	if n == 2:
		for deg in [30.0, 150.0]:
			_rivet(c + Vector2.from_angle(deg_to_rad(deg)) * ring, 3.0 * u)
		return
	for k in n:
		# From just right of the lamps, clockwise round to just left of them.
		var deg := -55.0 + 290.0 * k / maxf(n - 1, 1)
		_rivet(c + Vector2.from_angle(deg_to_rad(deg)) * ring, 3.0 * u)


## Face artwork after the original tachos: Feral Max's red splatter, the
## Exotic's swirl.
func _draw_decor(c: Vector2, face: float, u: float) -> void:
	var col: Color = _t.decor_color
	match _t.decor:
		"splatter":
			var rng := RandomNumberGenerator.new()
			rng.seed = 1997
			for k in 34:
				var a := rng.randf() * TAU
				var reach := face * rng.randf_range(0.35, 0.97)
				var half := rng.randf_range(0.03, 0.1)
				var root := face * 0.12
				draw_colored_polygon(PackedVector2Array([
					c + Vector2.from_angle(a - half * 2.0) * root,
					c + Vector2.from_angle(a) * reach,
					c + Vector2.from_angle(a + half * 2.0) * root]), Color(col, col.a * rng.randf_range(0.4, 1.0)))
				if rng.randf() < 0.5:
					draw_circle(c + Vector2.from_angle(a) * reach, face * rng.randf_range(0.015, 0.04), Color(col, col.a * 0.8))
			draw_circle(c, face * 0.2, Color(col, col.a * 0.7))
		"swirl":
			for k in 6:
				var rad := face * (0.14 + 0.07 * k)
				draw_arc(c, rad, deg_to_rad(-70 + k * 8), deg_to_rad(60 + k * 12), 32, Color(col, 0.75 - k * 0.1), 3.0 * u, true)


## A filled circle, textured with a material or flat-coloured when tex is null.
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
		_text(Vector2(cx - w / 2.0, y + 6 * u), "Wrong way", 44.0 * u, _t.text, HORIZONTAL_ALIGNMENT_CENTER, w)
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
		draw_polyline(pts, Color(_t.accent, a), 7.0 * u, true)
	var label: String = ["", "", "Sharp ", "Hairpin "][n] + ("right" if dir > 0 else "left")
	label = label.capitalize() if n == 1 else label
	_text(Vector2(cx - 150 * u, y + 52 * u), label, 22.0 * u, Color(_t.text, a), HORIZONTAL_ALIGNMENT_CENTER, 300 * u)
