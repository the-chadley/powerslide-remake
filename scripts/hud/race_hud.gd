class_name RaceHud
extends Control
## The original's in-race dashboard, drawn from the game's own artwork at
## runtime: the dash strip along the bottom for your driver's car, the
## position slider with every car's icon, the rev counter (needle, shift
## lamps and speed digits) and the gear, position, lap and lap-time digits
## in the dash font. Also the finish sign and the lap messages.
##
## Port of UIRace from dm999/powerslideremake (MIT). Everything is laid out
## from the viewport size with the original's proportions, and the per-driver
## numbers come from data/misc/racecrud.str "<driver> dash parameters"
## (positions given on a 640x480 screen, texture regions out of 255).

const FONT_CELL := 37.0 / 255.0
const FONT_ROWS := [[0.0, 0.238], [0.239, 0.476], [0.477, 0.714]]

var dash_visible := true

var _vehicle: PhysicsVehicle
var _race: RaceProgress
var _icons: Array[Texture2D] = []

var _dash: Texture2D
var _bar: Texture2D
var _tacho: Texture2D
var _font: Texture2D
var _speed_digits: Array[Texture2D] = []
var _finish_signs: Array[Texture2D] = []

# From racecrud.str, for the driver.
var _p := {}
var _lamp_ranges: Array[float] = []
var _lamp_screens: Array[Rect2] = []   # 640x480
var _lamp_regions: Array[Rect2] = []   # texture pixels
var _pickup := false
var _message_colour := Color.WHITE

var _messages: Array[String] = []
## Race time each message appeared; they show for MESSAGE_SECONDS, then fade.
var _message_at: Array[float] = []
const MESSAGE_SECONDS := 4.0
const MESSAGE_FADE := 1.0
var _messages_seen := 0


func _init() -> void:
	name = "RaceHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Loads the artwork for the player's driver (e.g. "frantic"). icon_drivers
## names each car's driver, in the race's car order, for the slider icons.
func setup(game: GameData, driver: String, icon_drivers: Array[String], track_section: String) -> void:
	var crud := StrSettings.from_archive(game.store, "data/misc/racecrud.str")
	var sec := driver + " dash parameters"
	if not crud.has_section(sec):
		sec = "frantic dash parameters"
	var cs := driver + " parameters"
	_dash = _tga(game.data, "data/misc/dashes/" + crud.get_string(sec, "dash file", "max_dash.tga"))
	_bar = _tex(game.data, "data/misc/dashes/%s_m_3.tex" % game.settings.get_string(cs, "dash texture", "max.tex").to_lower().get_basename())
	var tacho_img := TexImage.decode(game.data.read_file("data/misc/tachos/%s_m_1.tex" % crud.get_string(sec, "tacho file 1").to_lower().get_basename()))
	_tacho = ImageTexture.create_from_image(tacho_img) if tacho_img else null
	var font_img := TexImage.decode(game.data.read_file("data/misc/font_set_1_m_1.tex"))
	if font_img:
		_font = ImageTexture.create_from_image(_glow_to_alpha(font_img))
	_finish_signs.clear()
	for i in 4:
		_finish_signs.append(_tex(game.data, "data/misc/%d_m_1.tex" % (i + 1)))

	_p = {
		"tacho_region": _region(crud.get_floats(sec, "tacho texture region 1")),
		"needle": crud.get_floats(sec, "needle texture region 1"),
		"needle_x": crud.get_float(sec, "needle centre 1 x", 590.0),
		"needle_y": crud.get_float(sec, "needle centre 1 y", 430.0),
		"needle_offset": crud.get_float(sec, "needle offset 1"),
		"needle_top": crud.get_float(sec, "needle width top 1", 3.7),
		"needle_bottom": crud.get_float(sec, "needle width bottom 1", 3.7),
		"needle_size": crud.get_float(sec, "needle size 1", 32.7),
		"zero_angle": crud.get_float(sec, "revs zero angle", 223.0) - 90.0,
		"delta_10k": crud.get_float(sec, "revs 10k delta angle", -200.0),
		"digits": [crud.get_floats(sec, "speed digit units 1"), crud.get_floats(sec, "speed digit tens 1"),
			crud.get_floats(sec, "speed digit hundreds 1")],
	}
	# Speed digits sit on their side in the tacho texture, 0 to 9 down a
	# column ("speed digit texture 1" = {right x, top y, left x, digit height}).
	_speed_digits.clear()
	var sd := crud.get_floats(sec, "speed digit texture 1")
	if tacho_img and sd.size() == 4:
		var x0 := int(minf(sd[0], sd[2]))
		var w := int(absf(sd[0] - sd[2]))
		for d in 10:
			var cell := tacho_img.get_region(Rect2i(x0, int(sd[1] + sd[3] * d), w, int(sd[3])))
			cell.rotate_90(COUNTERCLOCKWISE)
			_speed_digits.append(ImageTexture.create_from_image(cell))

	_pickup = crud.get_string(sec, "pickup hack") == "1"
	var lamps := int(crud.get_float(sec, "num tacho lights"))
	_lamp_ranges.clear()
	_lamp_screens.clear()
	_lamp_regions.clear()
	for q in lamps + (1 if _pickup else 0):
		var s := crud.get_floats(sec, "tacho 1 lights screen %d" % q)
		var r := crud.get_floats(sec, "tacho 1 lights %d" % q)
		if s.size() < 4 or r.size() < 4:
			continue
		_lamp_screens.append(Rect2(s[0], s[1], s[2] - s[0], s[3] - s[1]))
		_lamp_regions.append(_region(r))
		if q < lamps and (not _pickup or q < 1):
			_lamp_ranges.append(crud.get_float(sec, "tacho rev range %d" % q))

	# Slider icons from gameshell.pf, black keyed out and facing the other way.
	_icons.clear()
	var shell := PFArchive.new()
	if shell.open(game.install_dir.path_join("gameshell.pf")) == OK:
		for d in icon_drivers:
			var file := game.settings.get_string(d + " parameters", "icon", "car0_0s.bmp")
			_icons.append(_icon(shell, "data/gameshell/" + file))
	var col := game.settings.get_floats(track_section, "timetrial lap colour")
	if col.size() == 3:
		_message_colour = Color8(int(col[0]), int(col[1]), int(col[2]))
	_messages.clear()
	_message_at.clear()
	_messages_seen = 0


func set_race(vehicle: PhysicsVehicle, race: RaceProgress) -> void:
	_vehicle = vehicle
	_race = race
	_messages.clear()
	_message_at.clear()
	_messages_seen = 0


func toggle() -> void:
	dash_visible = not dash_visible


func _process(_delta: float) -> void:
	if _race and _race.messages.size() > _messages_seen:
		for i in range(_messages_seen, _race.messages.size()):
			_messages.push_front(_race.messages[i])
			_message_at.push_front(_race.race_time)
		_messages_seen = _race.messages.size()
	# Lap times come up briefly, as in modern racers, rather than staying.
	while not _messages.is_empty() and _race and _race.race_time - _message_at[-1] > MESSAGE_SECONDS + MESSAGE_FADE:
		_messages.pop_back()
		_message_at.pop_back()
	queue_redraw()


func _draw() -> void:
	if _vehicle == null:
		return
	var vw := size.x
	var vh := size.y
	if dash_visible and _dash:
		_draw_dash(vw, vh)
	if _race and _race.player_finished:
		var sign := _finish_signs[clampi(_race.player_position(), 1, 4) - 1]
		if sign:
			var s := vw / 10.0
			draw_texture_rect(sign, Rect2(vw / 3.0, vh / 2.0 - s / 2.0, s, s), false)
	var font := get_theme_default_font()
	var fs := maxi(int(22.0 * vh / 768.0), 14)
	# Newest on top. The original puts these top left, where this build has
	# its track and car menu, so they sit top centre.
	for i in _messages.size():
		var age := _race.race_time - _message_at[i] if _race else 0.0
		var a := clampf((MESSAGE_SECONDS + MESSAGE_FADE - age) / MESSAGE_FADE, 0.0, 1.0)
		var at := Vector2(0, vh * 0.2 + (fs + 4) * i)
		draw_string_outline(font, at, _messages[i], HORIZONTAL_ALIGNMENT_CENTER, vw, fs, 4, Color(0, 0, 0, a))
		draw_string(font, at, _messages[i], HORIZONTAL_ALIGNMENT_CENTER, vw, fs, Color(_message_colour, a))


func _draw_dash(vw: float, vh: float) -> void:
	var tacho_w := vw / 5.73
	var tacho_h := vh / 4.73
	var dash_h := tacho_h / 1.7
	var dash_top := vh - dash_h
	var bar_h := dash_h / 1.8

	# Position slider: the bar texture repeated ten times, the cars on it.
	if _bar:
		var tile := vw / 10.0
		for i in 10:
			draw_texture_rect(_bar, Rect2(tile * i, dash_top, tile + 0.5, bar_h), false)
	if _race and not _icons.is_empty():
		_draw_slider(vw, dash_top, dash_h, bar_h)
	draw_texture_rect(_dash, Rect2(0, dash_top, vw, dash_h), false)

	# Rev counter.
	var sx := vw / 640.0
	var sy := vh / 480.0
	if _tacho:
		draw_texture_rect_region(_tacho, Rect2(vw - tacho_w, vh - tacho_h, tacho_w, tacho_h), _p.tacho_region)
		var rpm := _vehicle.engine.rpm
		var lit := -1
		for q in _lamp_ranges.size():
			if rpm > _lamp_ranges[q]:
				lit = q
		for q in [lit, lit + 1 if _pickup and lit >= 0 else -1]:
			if q >= 0 and q < _lamp_screens.size():
				var s: Rect2 = _lamp_screens[q]
				draw_texture_rect_region(_tacho, Rect2(s.position * Vector2(sx, sy), s.size * Vector2(sx, sy)), _lamp_regions[q])
		_draw_speed(sx, sy)
		_draw_needle(sx, sy, rpm)

	# Dash digits.
	var w := tacho_w * 0.14
	var h := tacho_h * 0.25
	var ws := w * 0.8
	var hs := h * 0.8
	var top := dash_top + h * 1.1
	var top_s := dash_top + hs * 1.45
	var right := vw - tacho_w
	var g := _vehicle.engine.gear
	_glyph("r" if g < 0 else ("n" if g == 0 else str(g % 10)), right - w, top, w, h)
	if _race == null:
		return
	var pt := _race.player()
	var lap := clampi(pt.lap, 1, _race.laps)
	_glyph(str(lap % 10), right - w * 20.5, top, w, h)
	if lap > 9:
		_glyph(str(lap / 10 % 10), right - w * 21.5, top, w, h)
	_glyph("/", right - w * 19.5, top_s, ws, hs)
	if _race.laps > 9:
		_glyph(str(_race.laps % 10), right - w * 17.5, top_s, ws, hs)
		_glyph(str(_race.laps / 10 % 10), right - w * 18.5, top_s, ws, hs)
	else:
		_glyph(str(_race.laps), right - w * 18.5, top_s, ws, hs)
	var total := _race.vehicles.size()
	var pos := _race.player_position()
	var anchor := right - w * 26.5
	if total >= 10:
		_glyph(str(total % 10), anchor, top_s, ws, hs)
		_glyph(str(total / 10 % 10), anchor - w, top_s, ws, hs)
	else:
		_glyph(str(total), anchor - w, top_s, ws, hs)
	_glyph("/", anchor - w * 2.0, top_s, ws, hs)
	_glyph(str(pos % 10), anchor - w * 3.0, top, w, h)
	if pos >= 10:
		_glyph(str(pos / 10 % 10), anchor - w * 4.0, top, w, h)
	# Lap time; the last lap's for 3 s after crossing the line.
	var t := pt.lap_time
	if pt.lap > 1 and pt.last_lap_at >= 0.0 and _race.race_time - pt.last_lap_at < 3.0:
		t = pt.last_lap_time
	if not _vehicle.race_started:
		t = 0.0
	var text := RaceProgress.time_text(t)   # MM:SS.CC
	var lefts := [12.8, 11.8, -1.0, 10.3, 9.3, -1.0, 7.8, 6.8]
	for k in text.length():
		if lefts[k] < 0.0 or (k == 0 and text[0] == "0"):
			continue
		_glyph(text[k], right - w * lefts[k], top, w, h)


func _draw_slider(vw: float, dash_top: float, dash_h: float, bar_h: float) -> void:
	var car_w := vw / 18.0
	var car_h := dash_h / 4.0
	var top := dash_top + bar_h / 20.0
	var centre := vw / 3.0 + car_w
	var me := _race.player()
	for i in _race.vehicles.size():
		if i == _race.player_index or i >= _icons.size() or _icons[i] == null:
			continue
		var t := _race.trackers[i]
		var ai_lap := t.lap
		var ai_pos := t.lap_position + 1.0 - me.lap_position
		if ai_pos >= 1.0:
			ai_lap += 1
			ai_pos -= 1.0
		var left := centre
		if ai_lap == me.lap:
			left *= ai_pos
		elif ai_lap == me.lap + 1:
			left += left * ai_pos
		else:
			continue
		draw_texture_rect(_icons[i], Rect2(left, top, car_w, car_h), false)
	if _race.player_index < _icons.size() and _icons[_race.player_index]:
		draw_texture_rect(_icons[_race.player_index], Rect2(centre, top, car_w, car_h), false)


func _draw_speed(sx: float, sy: float) -> void:
	if _speed_digits.size() < 10:
		return
	var speed := int(absf(_vehicle.speedometer()))
	var shown := [true, speed >= 10, speed >= 100]
	for k in 3:
		var r: PackedFloat64Array = _p.digits[k]
		if not shown[k] or r.size() < 4:
			continue
		var d := speed / int(pow(10, k)) % 10
		draw_texture_rect(_speed_digits[d], Rect2(r[0] * sx, r[1] * sy, (r[2] - r[0]) * sx, (r[3] - r[1]) * sy), false)


## A textured quad pointing straight up from the hub, turned to the revs:
## 1000 rpm at the zero angle, then linear to 10000 rpm (counter-clockwise
## angles with y up, as in the original).
func _draw_needle(sx: float, sy: float, rpm: float) -> void:
	var n: PackedFloat64Array = _p.needle
	if n.size() < 8:
		return
	var zero: float = _p.zero_angle
	var angle := deg_to_rad(lerpf(zero, zero + _p.delta_10k, clampf((rpm - 1000.0) / 9000.0, 0.0, 1.0)))
	var c := Vector2(_p.needle_x * sx, _p.needle_y * sy)
	var up := Vector2(-sin(angle), -cos(angle))
	var across := Vector2(cos(angle), -sin(angle))
	var off: float = _p.needle_offset * sy
	var length: float = _p.needle_size * sy
	var wb: float = _p.needle_bottom * sx / 2.0
	var wt: float = _p.needle_top * sx / 2.0
	var tsz := _tacho.get_size()
	var u0 := n[0] / 255.0 * tsz.x
	var v0 := n[1] / 255.0 * tsz.y
	var u1 := n[6] / 255.0 * tsz.x
	var v1 := n[7] / 255.0 * tsz.y
	var pts := PackedVector2Array([c + up * off - across * wb, c + up * off + across * wb,
		c + up * (off + length) + across * wt, c + up * (off + length) - across * wt])
	var uvs := PackedVector2Array([Vector2(u0, v1) / tsz, Vector2(u1, v1) / tsz, Vector2(u1, v0) / tsz, Vector2(u0, v0) / tsz])
	draw_polygon(pts, PackedColorArray([Color.WHITE]), uvs, _tacho)


## One character from the dash font.
func _glyph(ch: String, x: float, y: float, w: float, h: float) -> void:
	if _font == null:
		return
	var col := -1
	var row := 0
	if ch >= "0" and ch <= "9":
		var d := int(ch)
		col = d if d <= 5 else d - 6
		row = 0 if d <= 5 else 1
	else:
		match ch:
			"/": col = 4; row = 1
			"-": col = 0; row = 2
			":": col = 1; row = 2
			"r": col = 2; row = 2
			"n": col = 3; row = 2
	if col < 0:
		return
	var tsz := _font.get_size()
	var src := Rect2(col * FONT_CELL * tsz.x, FONT_ROWS[row][0] * tsz.y,
		FONT_CELL * tsz.x, (FONT_ROWS[row][1] - FONT_ROWS[row][0]) * tsz.y)
	draw_texture_rect_region(_font, Rect2(x, y, w, h), src)


## Texture region out of 255 (x0, y0, x1, y1), as pixels of a 256 texture.
static func _region(r: PackedFloat64Array) -> Rect2:
	if r.size() < 4:
		return Rect2()
	var k := 256.0 / 255.0
	return Rect2(r[0] * k, r[1] * k, (r[2] - r[0]) * k, (r[3] - r[1]) * k)


static func _tex(archive: PFArchive, path: String) -> Texture2D:
	var img := TexImage.decode(archive.read_file(path))
	return ImageTexture.create_from_image(img) if img else null


static func _tga(archive: PFArchive, path: String) -> Texture2D:
	var img := Image.new()
	if img.load_tga_from_buffer(archive.read_file(path)) != OK:
		return null
	return ImageTexture.create_from_image(img)


static func _icon(archive: PFArchive, path: String) -> Texture2D:
	var img := Image.new()
	if img.load_bmp_from_buffer(archive.read_file(path)) != OK:
		return null
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.r8 < 8 and c.g8 < 8 and c.b8 < 8:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	img.flip_x()
	return ImageTexture.create_from_image(img)


## The dash font is light glyphs on black, drawn by the original with colour
## blending; brightness becomes alpha here.
static func _glow_to_alpha(img: Image) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			# The black around the glyphs is about 0.07; treat that as clear.
			var a := clampf((maxf(c.r, maxf(c.g, c.b)) - 0.08) / 0.92, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return img
