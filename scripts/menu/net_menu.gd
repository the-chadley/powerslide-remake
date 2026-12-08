class_name NetMenu
extends Control
## The Multiplayer screens, over the front end (scripts/net/net.gd does the
## networking):
##   Start     Host a game, Join by address (typed, remembered), and the
##             games found on the LAN
##   Lobby     everyone in the game with their car and driver; your car and
##             driver; for the host the mode (race or Fox and Hounds),
##             track, laps or fox time, AI cars and their difficulty, and
##             Start. Guests wait for the host to start.
## Up / Down choose, Left / Right change, Enter / A select, Esc / B back
## (leaving the game, from the lobby). The mouse works too.

signal closed

const ORANGE := Color(1.0, 0.55, 0.15)
const CREAM := Color(0.96, 0.91, 0.80)
const MUTED := Color(0.75, 0.66, 0.56)
const GREEN := Color(0.45, 0.95, 0.4)
const PANEL := Vector2(1500, 900)
const FOX_TRACKS := ["foxnhound1 track", "foxnhound2 track"]

var game: GameData
## folder -> [driver keys], from the front end.
var drivers_for: Callable
## car folder -> menu name; driver key -> menu name.
var car_title: Callable
var driver_title: Callable

var _page := "start"         # start, connecting, lobby
var _row := 0
var _rows: Array[Dictionary] = []
var _menu: MenuInput
var _title_font: Font
var _typing := false
var _text := ""
var _typing_from := 0
var _note := ""
var _note_until := 0
var _hit: Array = []
var _car_i := 0
var _driver_i := 0
var _sound_move: AudioStreamPlayer
var _sound_pick: AudioStreamPlayer


func _init() -> void:
	name = "NetMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Impact", "Haettenschweiler", "Arial Black"])
	_title_font = f
	_menu = MenuInput.new()
	_menu.enabled = false
	_menu.command.connect(_on_command)
	add_child(_menu)


func _ready() -> void:
	add_to_group(Prompts.GROUP)
	NetLink.n().lobby_changed.connect(func() -> void:
		if NetLink.n().active and not NetLink.n().players.is_empty() and _page != "lobby":
			_page = "lobby"
			_row = 0
		_refresh())
	NetLink.n().joined.connect(func() -> void:
		_page = "lobby"
		_row = 0
		_refresh())
	NetLink.n().failed.connect(func(reason: String) -> void:
		_page = "start"
		_flash(reason)
		_refresh())
	NetLink.n().ended.connect(func(reason: String) -> void:
		if visible:
			_page = "start"
			_flash(reason)
			_refresh())


func set_sounds(move: AudioStream, pick: AudioStream) -> void:
	for k in 2:
		var p := AudioStreamPlayer.new()
		p.stream = [move, pick][k]
		p.bus = "Effects"
		add_child(p)
		if k == 0:
			_sound_move = p
		else:
			_sound_pick = p


func open() -> void:
	visible = true
	_page = "lobby" if NetLink.n().active and not NetLink.n().players.is_empty() else "start"
	_row = 0
	_typing = false
	_pick_me_from_settings()
	NetLink.n().listen(_page == "start")
	_refresh()
	_menu.enabled = true


func close() -> void:
	visible = false
	_menu.enabled = false
	NetLink.n().listen(false)
	closed.emit()


func is_open() -> bool:
	return visible


# --- You ----------------------------------------------------------------------

func _cars() -> PackedStringArray:
	var out := PackedStringArray()
	var v := game.settings.get_string("", "available cars").strip_edges().trim_prefix("{").trim_suffix("}")
	for part in v.split(",", false):
		out.append(part.strip_edges().to_lower())
	return out


func _drivers() -> PackedStringArray:
	var cars := _cars()
	return PackedStringArray(drivers_for.call(cars[clampi(_car_i, 0, cars.size() - 1)]))


func _pick_me_from_settings() -> void:
	var cars := _cars()
	_car_i = maxi(0, cars.find(GameSettings.net_car))
	_driver_i = maxi(0, _drivers().find(GameSettings.net_driver))


func _me() -> Dictionary:
	var folder: String = _cars()[_car_i]
	var ds := _drivers()
	var driver: String = ds[clampi(_driver_i, 0, ds.size() - 1)] if not ds.is_empty() else ""
	var car := game.settings.get_string(driver + " parameters", "car", folder)
	return {"name": GameSettings.player_name, "car": car, "skin": driver, "folder": folder}


func _me_changed() -> void:
	var me := _me()
	GameSettings.net_car = me.folder
	GameSettings.net_driver = me.skin
	GameSettings.save()
	NetLink.n().set_me(me)


# --- Rows ---------------------------------------------------------------------

func _refresh() -> void:
	_rows.clear()
	match _page:
		"start":
			_rows.append({"label": "Host a game", "press": _host,
				"help": "Others join you by your PC's address (on Tailscale, its Tailscale address), or find you on the LAN. Windows may ask to let the game through the firewall."})
			_rows.append({"label": "Join by address", "address": true,
				"help": "Select, then type the host's address (an IP or name, optionally :port)."})
			var keys: Array = NetLink.n().games.keys()
			keys.sort()
			for k: String in keys:
				var g: Dictionary = NetLink.n().games[k]
				_rows.append({"label": "Join %s's game" % g.get("name", "?"),
					"value": "%d player%s · %s" % [int(g.players), "" if int(g.players) == 1 else "s", String(g.track).capitalize()],
					"press": _join.bind(k), "help": "Found on your network at " + k})
			if keys.is_empty():
				_rows.append({"label": "Looking for games on your network...", "dim": true})
		"connecting":
			_rows.append({"label": "Connecting...", "dim": true, "help": "Back to give up."})
		"lobby":
			_rows.append({"label": "Your car", "value": func() -> String: return car_title.call(_cars()[_car_i]),
				"change": func(d: int) -> void:
					_car_i = wrapi(_car_i + d, 0, _cars().size())
					_driver_i = 0
					_me_changed()})
			_rows.append({"label": "Your driver", "value": func() -> String:
					var ds := _drivers()
					return driver_title.call(ds[clampi(_driver_i, 0, ds.size() - 1)]) if not ds.is_empty() else "",
				"change": func(d: int) -> void:
					_driver_i = wrapi(_driver_i + d, 0, maxi(_drivers().size(), 1))
					_me_changed()})
			if NetLink.n().is_host:
				var s: Dictionary = NetLink.n().settings
				var fox: bool = s.mode == "fox"
				_rows.append({"label": "Mode", "value": "Fox and Hounds" if fox else "Race",
					"change": func(_d: int) -> void:
						var to_fox: bool = NetLink.n().settings.mode != "fox"
						var t: Dictionary = _tracks(to_fox)[0]
						NetLink.n().set_settings({"mode": "fox" if to_fox else "race", "track": t.section, "folder": t.folder,
							"laps": int(game.settings.get_string(t.section, "num laps", "3"))})})
				_rows.append({"label": "Track", "value": _track_name(s.track),
					"change": func(d: int) -> void:
						var list := _tracks(NetLink.n().settings.mode == "fox")
						var i := 0
						for k in list.size():
							if list[k].section == NetLink.n().settings.track:
								i = k
						var t: Dictionary = list[wrapi(i + d, 0, list.size())]
						NetLink.n().set_settings({"track": t.section, "folder": t.folder,
							"laps": int(game.settings.get_string(t.section, "num laps", "3"))})})
				if fox:
					_rows.append({"label": "Time as the fox to win", "value": "%d min" % int(s.fox),
						"change": func(d: int) -> void: NetLink.n().set_settings({"fox": clampi(int(NetLink.n().settings.fox) + d, 1, 10)})})
				else:
					_rows.append({"label": "Laps", "value": str(s.laps),
						"change": func(d: int) -> void: NetLink.n().set_settings({"laps": clampi(int(NetLink.n().settings.laps) + d, 1, 20)})})
				_rows.append({"label": "AI cars", "value": str(s.ai),
					"change": func(d: int) -> void:
						NetLink.n().set_settings({"ai": clampi(int(NetLink.n().settings.ai) + d, 0, NetLink.MAX_CARS - NetLink.n().players.size())}),
					"help": "Opponents driven by the original's AI, run on your PC."})
				_rows.append({"label": "AI difficulty", "value": ["Novice", "Advanced", "Expert", "Insane"][int(s.difficulty)],
					"change": func(d: int) -> void: NetLink.n().set_settings({"difficulty": wrapi(int(NetLink.n().settings.difficulty) + d, 0, 4)})})
				_rows.append({"label": "Start the race", "press": func() -> void: NetLink.n().start_race(game), "start": true})
			else:
				_rows.append({"label": "Waiting for the host to start", "dim": true})
			_rows.append({"label": "Leave the game", "press": func() -> void:
				NetLink.n().leave()
				_page = "start"
				NetLink.n().listen(true)
				_row = 0
				_refresh()})
	_row = clampi(_row, 0, maxi(_rows.size() - 1, 0))


func _tracks(fox: bool) -> Array:
	var out := []
	for t: Dictionary in game.list_tracks():
		var sec := String(t.section).to_lower().trim_suffix(" parameters")
		if FOX_TRACKS.has(sec) == fox and not ["stunt track", "luge track"].has(sec) and not t.name.contains("night"):
			out.append(t)
	return out


func _track_name(section: String) -> String:
	for t: Dictionary in game.list_tracks():
		if t.section == section:
			return t.name
	return section


func _host() -> void:
	var err: Error = NetLink.n().host(_me())
	if err != OK:
		_flash("Couldn't host on port %d (%s). Is another copy hosting?" % [NetLink.PORT, error_string(err)])
		return
	NetLink.n().listen(false)
	var t: Dictionary = _tracks(false)[0]
	NetLink.n().set_settings({"mode": "race", "track": t.section, "folder": t.folder,
		"laps": int(game.settings.get_string(t.section, "num laps", "3"))})
	_page = "lobby"
	_row = 0
	_refresh()


func _join(address: String) -> void:
	GameSettings.net_address = address
	GameSettings.save()
	if NetLink.n().join(address, _me()) != OK:
		_flash("Couldn't start connecting to " + address)
		return
	NetLink.n().listen(false)
	_page = "connecting"
	_refresh()


func _flash(text: String) -> void:
	_note = text
	_note_until = Time.get_ticks_msec() + 4000


# --- Input --------------------------------------------------------------------

func _on_command(cmd: String) -> void:
	if _typing:
		return
	match cmd:
		"up": _move(-1)
		"down": _move(1)
		"left": _change(-1)
		"right": _change(1)
		"accept": _accept()
		"back", "start": _back()


func _move(d: int) -> void:
	var r := clampi(_row + d, 0, maxi(_rows.size() - 1, 0))
	if r != _row:
		_row = r
		_play(_sound_move)


func _change(d: int) -> void:
	if _rows.is_empty() or not _rows[_row].has("change"):
		return
	_rows[_row].change.call(d)
	_play(_sound_move)
	_refresh()


func _accept() -> void:
	if _rows.is_empty():
		return
	var row := _rows[_row]
	if row.has("address"):
		_typing = true
		_text = GameSettings.net_address
		_typing_from = Engine.get_process_frames()
		_menu.enabled = false
		_play(_sound_pick)
	elif row.has("press"):
		_play(_sound_pick)
		row.press.call()
	elif row.has("change"):
		_change(1)


func _back() -> void:
	_play(_sound_pick)
	if _page == "start":
		close()
	else:
		NetLink.n().leave()
		_page = "start"
		NetLink.n().listen(true)
		_row = 0
		_refresh()


func _input(event: InputEvent) -> void:
	if not visible or not _typing:
		return
	get_viewport().set_input_as_handled()
	if Engine.get_process_frames() <= _typing_from + 1:
		return
	if event is InputEventJoypadButton and event.pressed:
		var b := (event as InputEventJoypadButton).button_index
		if b == JOY_BUTTON_B or b == JOY_BUTTON_START:
			_stop_typing()
		elif b == JOY_BUTTON_A:
			_typed()
		return
	if not (event is InputEventKey and event.pressed):
		return
	var k := event as InputEventKey
	match k.physical_keycode:
		KEY_ESCAPE:
			_stop_typing()
		KEY_ENTER, KEY_KP_ENTER:
			_typed()
		KEY_BACKSPACE:
			_text = _text.left(-1)
		_:
			if k.unicode > 32 and _text.length() < 64:
				_text += char(k.unicode)


func _typed() -> void:
	_stop_typing()
	if _text.strip_edges() != "":
		_join(_text.strip_edges())


func _stop_typing() -> void:
	_typing = false
	_menu.set_deferred("enabled", true)


func _gui_input(event: InputEvent) -> void:
	accept_event()
	if _typing:
		return
	var p := Vector2.ZERO
	if event is InputEventMouse:
		p = (( event as InputEventMouse).position - _origin()) / _scale()
	if event is InputEventMouseMotion:
		for h in _hit:
			if (h[0] as Rect2).has_point(p) and h[1] == "row" and h[2] != _row:
				_row = h[2]
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_back()
			return
		for n in range(_hit.size() - 1, -1, -1):
			var h: Array = _hit[n]
			if (h[0] as Rect2).has_point(p):
				_row = h[2]
				if h[1] == "arrow":
					_change(h[3])
				else:
					_accept()
				return


# --- Drawing ------------------------------------------------------------------

func _scale() -> float:
	return minf(size.x / 1920.0, size.y / 1080.0)


func _origin() -> Vector2:
	return (size - PANEL * _scale()) * 0.5


func _process(_delta: float) -> void:
	if not visible:
		return
	# The LAN list changes as games come and go.
	if _page == "start" and not _typing:
		var shown := 0
		for r in _rows:
			if String(r.label).begins_with("Join ") and r.has("press"):
				shown += 1
		if shown != NetLink.n().games.size():
			_refresh()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.88))
	var k := _scale()
	draw_set_transform(_origin(), 0.0, Vector2(k, k))
	_hit.clear()
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color(0.05, 0.035, 0.025, 0.94))
	draw_rect(Rect2(Vector2.ZERO, Vector2(6, PANEL.y)), ORANGE)
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color(ORANGE, 0.4), false, 1.5)
	var title: String = "MULTIPLAYER" if _page != "lobby" else ("YOUR GAME" if NetLink.n().is_host else "LOBBY")
	draw_string(_title_font, Vector2(48, 92), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 72, CREAM)
	draw_string(font, Vector2(52, 140), "Playing as %s  (change your name in Options)" % GameSettings.player_name,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 20, MUTED)
	draw_line(Vector2(36, 166), Vector2(PANEL.x - 36, 166), Color(ORANGE, 0.3), 1.0)
	var list_w := 900.0 if _page == "lobby" else PANEL.x - 72
	var y := 190.0
	for i in _rows.size():
		var row := _rows[i]
		var r := Rect2(36, y, list_w, 48)
		var on := i == _row
		var dim: bool = row.get("dim", false)
		if on and not dim:
			draw_rect(r, Color(ORANGE, 0.18))
			draw_rect(Rect2(r.position, Vector2(4, r.size.y)), ORANGE)
		_hit.append([r, "row", i, 0])
		var col := MUTED if dim else (GREEN if row.get("start", false) else (ORANGE if on else CREAM))
		draw_string(font, Vector2(64, y + 33), row.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)
		if row.has("address"):
			var box := Rect2(480, y + 5, list_w - 470, 38)
			var t := _text if _typing else GameSettings.net_address
			if _typing and int(Time.get_ticks_msec() / 400) % 2 == 0:
				t += "_"
			draw_rect(box, Color(0, 0, 0, 0.45))
			draw_rect(box, Color(ORANGE, 1.0 if _typing else 0.25), false, 2.0 if _typing else 1.0)
			draw_string(font, Vector2(box.position.x + 14, y + 32), t, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 20, 22, col)
		elif row.has("value"):
			var v: String = row.value.call() if row.value is Callable else String(row.value)
			var vx := list_w - 360.0
			if row.has("change"):
				for a in [[Rect2(vx, y, 40, 48), -1], [Rect2(vx + 320, y, 40, 48), 1]]:
					var c: Vector2 = (a[0] as Rect2).get_center()
					var sgn: float = a[1]
					draw_colored_polygon(PackedVector2Array([c + Vector2(8 * sgn, 0), c + Vector2(-6 * sgn, -10), c + Vector2(-6 * sgn, 10)]),
						Color(col, 0.9 if on else 0.4))
					_hit.append([a[0], "arrow", i, a[1]])
			draw_string(font, Vector2(vx + 40, y + 33), v, HORIZONTAL_ALIGNMENT_CENTER, 280, 22, col)
		y += 54
	if _page == "lobby":
		_draw_players(font)
	var help := ""
	if Time.get_ticks_msec() < _note_until:
		help = _note
	elif _typing:
		help = "Type the host's address, Enter to join, Esc to cancel"
	elif not _rows.is_empty():
		help = _rows[_row].get("help", "")
	draw_line(Vector2(36, PANEL.y - 134), Vector2(PANEL.x - 36, PANEL.y - 134), Color(ORANGE, 0.3), 1.0)
	draw_multiline_string(font, Vector2(64, PANEL.y - 98), help, HORIZONTAL_ALIGNMENT_LEFT, PANEL.x - 128, 22, 2,
		ORANGE if Time.get_ticks_msec() < _note_until else Color(CREAM, 0.9))
	var hints := Prompts.bar([["Up / Down", "Choose", "D-pad"], ["Left / Right", "Change", "D-pad"], ["Enter", "Select"],
		["Esc", "Leave" if _page == "lobby" else "Back"]])
	draw_string(font, Vector2(0, PANEL.y - 22), hints, HORIZONTAL_ALIGNMENT_CENTER, PANEL.x, 19, Color(MUTED, 0.8))
	draw_set_transform(Vector2.ZERO)


func _draw_players(font: Font) -> void:
	var x := 980.0
	var y := 190.0
	draw_string(_title_font, Vector2(x, y + 30), "PLAYERS  %d / %d" % [NetLink.n().players.size(), NetLink.MAX_PLAYERS],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 30, MUTED)
	y += 56
	var ids: Array = NetLink.n().players.keys()
	ids.sort()
	for id: int in ids:
		var p: Dictionary = NetLink.n().players[id]
		var me: bool = id == NetLink.n().my_id()
		draw_rect(Rect2(x, y, 480, 64), Color(ORANGE, 0.14 if me else 0.06))
		draw_string(font, Vector2(x + 16, y + 28), String(p.name) + (" (host)" if id == 1 else "") + (" (you)" if me else ""),
			HORIZONTAL_ALIGNMENT_LEFT, 450, 22, ORANGE if me else CREAM)
		draw_string(font, Vector2(x + 16, y + 54), "%s  ·  %s" % [car_title.call(String(p.folder)), driver_title.call(String(p.skin))],
			HORIZONTAL_ALIGNMENT_LEFT, 450, 18, MUTED)
		y += 72
	if int(NetLink.n().settings.ai) > 0:
		draw_string(font, Vector2(x + 16, y + 28), "+ %d AI car%s" % [int(NetLink.n().settings.ai), "" if int(NetLink.n().settings.ai) == 1 else "s"],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, MUTED)


func _play(p: AudioStreamPlayer) -> void:
	if p and p.stream:
		p.play()
