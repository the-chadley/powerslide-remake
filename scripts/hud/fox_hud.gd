class_name FoxHud
extends Control
## Fox and Hounds on screen: who the fox is (and that it's you), the
## distance to the fox when you're hunting, everyone's time as the fox
## against the target, and a radar with the fox in orange. Drawn in the
## modern HUD's plate style; scales with the window.

const ORANGE := Color(1.0, 0.55, 0.15)
const CREAM := Color(0.96, 0.91, 0.80)
const MUTED := Color(0.75, 0.66, 0.56)
const RADAR_RANGE := 260.0     # game units from the centre to the edge

var rules: FoxHounds
var vehicles: Array[PhysicsVehicle] = []
var names: Array[String] = []
var player := 0
var _font: Font
var _title: Font


func _init() -> void:
	name = "FoxHud"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Impact", "Haettenschweiler", "Arial Black"])
	_title = f


func setup(r: FoxHounds, cars: Array[PhysicsVehicle], who: Array[String], me: int) -> void:
	rules = r
	vehicles = cars
	names = who
	player = me
	visible = r != null


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


static func clock(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d" % [s / 60, s % 60]


func _draw() -> void:
	if rules == null or size.y < 100.0 or vehicles.is_empty():
		return
	if _font == null:
		_font = get_theme_default_font()
	var u := size.y / 1080.0
	# Banner: you're the fox, or who to catch and how far.
	var banner := ""
	var col := CREAM
	if rules.is_over():
		banner = "YOU WIN!" if rules.winner == player else "%s WINS" % names[rules.winner].to_upper()
		col = ORANGE
	elif rules.fox == player:
		banner = "YOU ARE THE FOX" + ("  (safe)" if rules.is_immune() else "")
		col = ORANGE
	elif rules.fox >= 0:
		var d := vehicles[player].pos.distance_to(vehicles[rules.fox].pos)
		banner = "CATCH %s  ·  %d m" % [names[rules.fox].to_upper(), roundi(d * 0.5)]
	var bw := 760.0 * u
	var br := Rect2((size.x - bw) * 0.5, 24 * u, bw, 64 * u)
	draw_rect(br, Color(0.05, 0.035, 0.025, 0.55))
	draw_rect(Rect2(br.position, Vector2(5 * u, br.size.y)), ORANGE)
	draw_string(_title, Vector2(br.position.x, br.position.y + 48 * u), banner, HORIZONTAL_ALIGNMENT_CENTER, bw, int(40 * u), col)
	# Times as the fox, best first.
	var rows := rules.standings()
	var x := size.x - 380 * u
	var y := 110 * u
	var h := (54 + mini(rows.size(), 8) * 34) * u
	draw_rect(Rect2(x, y, 356 * u, h), Color(0.05, 0.035, 0.025, 0.55))
	draw_rect(Rect2(x, y, 5 * u, h), ORANGE)
	draw_string(_title, Vector2(x + 20 * u, y + 36 * u), "TIME AS FOX  ·  TO %s" % clock(rules.target_seconds),
		HORIZONTAL_ALIGNMENT_LEFT, -1, int(24 * u), MUTED)
	for k in mini(rows.size(), 8):
		var i: int = rows[k].index
		var ry := y + (54 + k * 34) * u
		var c := ORANGE if i == player else CREAM
		var frac := clampf(rows[k].seconds / rules.target_seconds, 0.0, 1.0)
		draw_rect(Rect2(x + 20 * u, ry + 6 * u, 316 * u * frac, 26 * u), Color(ORANGE, 0.22))
		var label := names[i] + (" (you)" if i == player else "")
		if i == rules.fox:
			label = "FOX  " + label
		draw_string(_font, Vector2(x + 28 * u, ry + 26 * u), label, HORIZONTAL_ALIGNMENT_LEFT, 230 * u, int(20 * u), c)
		draw_string(_font, Vector2(x + 250 * u, ry + 26 * u), clock(rows[k].seconds), HORIZONTAL_ALIGNMENT_RIGHT, 80 * u, int(20 * u), c)
	# Radar, centred on you, your heading up.
	var rc := Vector2(size.x - 200 * u, y + h + 190 * u)
	var rr := 160 * u
	draw_circle(rc, rr, Color(0.05, 0.035, 0.025, 0.5))
	draw_arc(rc, rr, 0, TAU, 48, Color(ORANGE, 0.5), 2.0 * u)
	var me := vehicles[player]
	var fwd := Vector2(me.rot.z.x, me.rot.z.z).normalized()
	for i in vehicles.size():
		var d := vehicles[i].pos - me.pos
		var flat := Vector2(d.x, d.z)
		# Rotate so the car's heading points up the screen (checked against
		# the view: a fox ahead-left shows ahead-left).
		var p := Vector2(flat.dot(Vector2(fwd.y, -fwd.x)), -flat.dot(fwd)) / RADAR_RANGE * rr
		if p.length() > rr:
			p = p.normalized() * rr
		var dot := ORANGE if i == rules.fox else (CREAM if i == player else MUTED)
		draw_circle(rc + p, (9.0 if i == rules.fox else 5.0) * u, dot)
