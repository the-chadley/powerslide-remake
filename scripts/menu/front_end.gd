class_name FrontEnd
extends Control
## The game's opening menus, rebuilt from the original front end's own
## artwork (gameshell.pf, with patch.pf taking precedence as in the game):
##   Title        the original title screen
##   Mode         Single Race, Championship, Time Trial, Options, Exit
##   Difficulty   Novice, Advanced, Expert, Insane
##   Track        the twelve tracks with their cards and descriptions
##   Car          the seven cars, with the original stat bars
##   Driver       the car's drivers, portraits and bios
## then the race (scenes/track_viewer.tscn), which comes back here after the
## results. Names follow the original menus (dm999/powerslideremake's tables,
## MIT, checked against the original gameshell.pgs).
##
## Laid out on a stage 1080 units high scaled to the window: 1920 wide at
## 16:9, wider on ultrawide screens, where the card row uses the extra width
## and the headings, details and hints stay in a centred 1920 column. Keyboard, mouse and
## controller: left/right (or the stick) to choose, Enter / A to pick,
## Esc / B to go back; on the track screen up/down changes the laps.
## The menu music is the original's "game shell cd track".
##
## Started with race arguments (--track=... etc., as the tests and
## screenshots use), it goes straight to the race scene. For checking the
## menus: --menu-step=<mode|difficulty|track|car|driver|options[tab]> opens on that step
## and --menu-shot=<png path> saves a screenshot after a moment and quits;
## --menu-go picks the selected card on that step (on the driver step that
## starts the race, where --screenshot etc. then apply as usual).

enum Step { TITLE, MODE, DIFFICULTY, TRACK, CAR, DRIVER }
const STEP_TITLES := ["", "Mode", "Difficulty", "Track", "Car", "Driver"]
const RACE_SCENE := "res://scenes/track_viewer.tscn"
const STAGE := Vector2(1920, 1080)     # the column; the stage is at least this
const ORANGE := Color(1.0, 0.55, 0.15)
const CREAM := Color(0.96, 0.91, 0.80)
const MUTED := Color(0.75, 0.66, 0.56)
const GREEN := Color(0.45, 0.95, 0.4)

## Original track card for each track section (dm999's table).
const TRACK_CARDS := {
	"desert track": "track1.bmp", "speedway track": "track0.bmp", "dam": "track4.bmp",
	"mountain forest track": "track7.bmp", "mineshaft": "track5.bmp", "alpine track": "track3.bmp",
	"city track": "track2.bmp", "nutopia track": "track6.bmp", "stunt track": "track9.bmp",
	"luge track": "track8.bmp", "foxnhound2 track": "track11.bmp", "foxnhound1 track": "track10.bmp",
}
## Car folder -> [menu name, card, stat bars].
const CAR_ART := {
	"feral max": ["Warthog", "car0_1.bmp", "carst0.bmp"],
	"mustang": ["Big Heaver", "car1_0.bmp", "carst1.bmp"],
	"pickup": ["Pickup", "car5_0.bmp", "carst5.bmp"],
	"exotic": ["Sabre", "car3_0.bmp", "carst3.bmp"],
	"orc": ["Orc", "car2_0.bmp", "carst2.bmp"],
	"skeeto": ["Skeeto", "car4_0.bmp", "carst4.bmp"],
	"supercar": ["Supercar", "car6_0.bmp", "carst6.bmp"],
}
const STAT_NAMES := ["Mass", "Power", "Acceleration", "Traction", "Top speed", "Aerodynamics", "Stability"]
## Driver -> [menu name, bio folder].
const DRIVER_NAMES := {
	"frantic": ["Fran Tick", "twitch"], "cyber": ["Cyberasta", "rasta!"], "radiation": ["Radiation Boy", "the kid"],
	"zig": ["Blade", "blade"], "zag": ["Chain", "chain"], "beryl": ["Feryl", "feryl"], "stig": ["Stig Mata", "stig"],
	"dodgy": ["Dodgy Dave", "dodgy"], "pepper": ["Boris", "boris"], "colonel": ["Colonel Slanders", "slur"],
	"furnace": ["Furnace Chan", "burner"], "pablo": ["Pablo Martinez", "diablo"], "dwayne": ["Dwayne Schmitt", "gimp"],
	"massie": ["Chopper", "chopper"], "jean": ["Jean-Marc Laplace", "skidkid"], "hemp": ["Hemp Girl", "roach"],
	"hardy": ["Hardy Buckmeister", "hardbuck"], "bill": ["William Grates", "bill"], "upjohn": ["Upjohn Worthington", "upjohn"],
	"bendito": ["Bendito Mescalini", "trip"], "marl": ["Mal Burro", "snort"], "yukio": ["Yukio", "yukio"],
	"bimbeau": ["Bimbeau Escargeaugeau", "bimbeau"], "miki": ["Miki Yamamoto", "buggirl"], "rosie": ["Rosie Crippler", "tootsie"],
	"cinnamon": ["Cinnamon Conrad", "spicey"], "crayz": ["CrayZ 1000", "crayz"], "mad": ["Mad Vlad Alexovich", "mad vlad"],
	"max": ["Max Alexovich", "the axe"], "driverx": ["Driver X", "x"], "chuck": ["Chuck Schmitt", "schmuck"],
	"punch": ["Punch", "punch"], "mach": ["Mach", ""], "armadillo": ["Armadillo", ""], "alter": ["Alter", ""],
	"komodo": ["Komodo", ""], "panther": ["Panther", ""], "volt": ["Volt", ""], "razer": ["Razer", ""], "argon": ["Argon", ""],
}
const DIFFICULTY_TEXT := [
	["Novice", "Easy-going opponents. Good for learning the tracks."],
	["Advanced", "Opponents who know the racing line and use it."],
	["Expert", "Fast, aggressive opponents who rarely make mistakes."],
	["Insane", "The original's toughest AI. Expect to be pushed off the road."],
]
const SOLO_TRACKS := ["stunt track", "luge track", "foxnhound1 track", "foxnhound2 track"]

var game := GameData.new()
var _shell := PFArchive.new()
var _patch := PFArchive.new()
var _tex := {}                      # file -> Texture2D
var _error := ""

var _step := Step.TITLE
var _items: Array[Dictionary] = []  # cards on the current step
var _sel := {}                      # Step -> selected index
var _scroll := 0.0                  # animated carousel centre (card index)
var _cursor := 0.0                  # animated selection (card index)
var _fade := 1.0                    # step change fade-in
var _time := 0.0
var _hit: Array = []                # [Rect2 in stage space, item index]
var _loading := false
var _loading_frames := 0

var _mode := "single"               # single or time trial
var _difficulty := 1
var _track := {}                    # chosen entries from game lists
var _car_folder := ""
var _laps := {}                     # track section -> laps chosen

var _title_font: Font
var _font: Font
var _over: AudioStreamPlayer
var _down: AudioStreamPlayer
var _music: AudioStreamPlayer
var _menu_input: MenuInput
var _options: OptionsMenu


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	get_tree().paused = false
	GameSettings.ensure_loaded()
	GameSettings.apply_display(get_viewport())
	if _wants_race_directly():
		get_tree().change_scene_to_file.call_deferred(RACE_SCENE)
		return
	var title := SystemFont.new()
	title.font_names = PackedStringArray(["Impact", "Haettenschweiler", "Arial Black"])
	_title_font = title
	_font = get_theme_default_font()
	var dir := GameInstall.find_install_dir()
	if dir == "" or game.open(dir) != OK:
		_error = "Powerslide install not found. Run with -- --powerslide-dir=<folder> or set POWERSLIDE_DIR."
		return
	_shell.open(dir.path_join("gameshell.pf"))
	_patch.open(dir.path_join("patch.pf"))
	_over = _sound("data/gameshell/over.its")
	_down = _sound("data/gameshell/down.its")
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	var cd := int(game.settings.get_string("", "game shell cd track", "0"))
	var mp3_path := dir.path_join("music").path_join("%d.mp3" % cd)
	if cd > 0 and FileAccess.file_exists(mp3_path):
		var mp3 := AudioStreamMP3.new()
		mp3.data = FileAccess.get_file_as_bytes(mp3_path)
		mp3.loop = true
		_music.stream = mp3
		_music.volume_db = linear_to_db(0.6)
		_music.play()
	_menu_input = MenuInput.new()
	_menu_input.command.connect(_on_command)
	add_child(_menu_input)
	_options = OptionsMenu.new()
	_options.set_sounds(_over.stream, _down.stream)
	_options.closed.connect(func() -> void:
		_menu_input.set_deferred("enabled", true))
	add_child(_options)
	_restore()
	grab_focus()
	_debug_args()


func _debug_args() -> void:
	var shot := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--menu-step="):
			var want := arg.trim_prefix("--menu-step=").to_lower()
			if want.begins_with("options"):
				# --menu-step=options or options2 (the tab, from 0).
				_go(Step.MODE)
				open_options()
				_options._set_tab(int(want.trim_prefix("options")))
				continue
			var i := STEP_TITLES.map(func(s: String) -> String: return s.to_lower()).find(want)
			_go(Step.TRACK)
			_track = _items[0].key
			_car_folder = "mustang"
			_go(i if i > 0 else Step.TITLE)
		elif arg.begins_with("--menu-shot="):
			shot = arg.trim_prefix("--menu-shot=")
		elif arg == "--menu-go":
			_pick.call_deferred()
	if shot != "":
		await get_tree().create_timer(1.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot)
		get_tree().quit()


## Stop the menu music cleanly, so nothing is left playing at exit.
func _exit_tree() -> void:
	if _music:
		_music.stop()
		_music.stream = null


## Command-line race arguments skip the menus (tests, screenshots, demos).
static func _wants_race_directly() -> bool:
	if RaceConfig.active or OS.get_cmdline_user_args().has("--menu-go"):
		return false
	for arg in OS.get_cmdline_user_args():
		for flag in ["--track=", "--car=", "--skin=", "--screenshot=", "--drive=", "--autopilot", "--laps=", "--difficulty="]:
			if arg.begins_with(flag):
				return true
	return false


func _sound(path: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	for a: PFArchive in [_patch, _shell]:
		if a.has_file(path):
			p.stream = ITSSound.load(a, path, false)
			break
	p.volume_db = linear_to_db(0.7)
	p.bus = "Effects"
	add_child(p)
	return p


## Back from a race: same choices, on the track screen.
func _restore() -> void:
	var m := RaceConfig.menu_state
	if m.is_empty():
		_go(Step.TITLE)
		return
	_mode = m.get("mode", "single")
	_difficulty = m.get("difficulty", 1)
	_laps = m.get("laps", {})
	_sel = m.get("sel", {}).duplicate()
	_car_folder = m.get("car_folder", "")
	_go(Step.TRACK)


# --- Art ---------------------------------------------------------------

## A front-end bitmap, from patch.pf if it has one, else gameshell.pf.
func _art(file: String) -> Texture2D:
	if _tex.has(file):
		return _tex[file]
	var tex: Texture2D = null
	var path := "data/gameshell/" + file
	for a: PFArchive in [_patch, _shell]:
		if a.has_file(path):
			var img := Image.new()
			if img.load_bmp_from_buffer(a.read_file(path)) == OK:
				tex = ImageTexture.create_from_image(img)
			break
	_tex[file] = tex
	return tex


func _text_file(path: String) -> String:
	for a: PFArchive in [_patch, _shell, game.data]:
		if a.has_file(path):
			# Latin-1 text ("fiancé").
			var bytes := a.read_file(path)
			var s := ""
			for b in bytes:
				s += String.chr(b)
			return s.strip_edges()
	return ""


# --- Steps -------------------------------------------------------------

func _go(step: Step) -> void:
	_step = step
	_items = _build_items(step)
	var i: int = _sel.get(step, _default_selection(step))
	_sel[step] = clampi(i, 0, maxi(_items.size() - 1, 0))
	_cursor = _sel[step]
	_scroll = _view_target()
	_fade = 0.0


func _default_selection(step: Step) -> int:
	match step:
		Step.MODE: return 1          # Single Race
		Step.DIFFICULTY: return 1    # Advanced, the original's default opponents
	return 0


func _build_items(step: Step) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match step:
		Step.MODE:
			out.append({"key": "champ", "name": "Championship", "strip": "champ.bmp", "frames": 4, "enabled": false,
				"desc": "The original's cups, race by race with points. Coming in a later update."})
			out.append({"key": "single", "name": "Single Race", "strip": "single.bmp", "frames": 4, "enabled": true,
				"desc": "One race against the original's AI drivers on the track of your choice."})
			out.append({"key": "time trial", "name": "Time Trial", "strip": "time.bmp", "frames": 4, "enabled": true,
				"desc": "Just you and the clock. Set your best lap with no one in the way."})
			out.append({"key": "options", "name": "Options", "strip": "option.bmp", "frames": 4, "enabled": true,
				"desc": "Controls, sound, display and HUD settings. Also in the pause menu during a race."})
			out.append({"key": "exit", "name": "Exit", "strip": "exit.bmp", "frames": 4, "enabled": true,
				"desc": "Leave Powerslide."})
		Step.DIFFICULTY:
			for k in 4:
				out.append({"key": k, "name": DIFFICULTY_TEXT[k][0], "strip": "chatroom/dif%d.bmp" % (k + 1), "frames": 4,
					"enabled": true, "desc": DIFFICULTY_TEXT[k][1]})
		Step.TRACK:
			var all := game.list_tracks()
			for sec in _list("available tracks"):
				for t: Dictionary in all:
					if String(t.section).to_lower() == sec.to_lower() + " parameters":
						var section := String(t.section)
						var solo := SOLO_TRACKS.has(sec.to_lower())
						out.append({"key": t, "name": t.name, "card": TRACK_CARDS.get(sec.to_lower(), "track.bmp"),
							"enabled": true, "solo": solo, "section": section,
							"desc": _text_file("data/tracks/%s/english.blah" % t.folder)})
		Step.CAR:
			for folder in _list("available cars"):
				var art: Array = CAR_ART.get(folder.to_lower(), [folder.capitalize(), "card.bmp", ""])
				var desc := "%d drivers" % _drivers_for(folder.to_lower()).size()
				var best := SaveData.best_lap(String(_track.get("section", "")), folder.to_lower())
				if best > 0.0:
					desc += ". Your best lap on %s in it: %s" % [_track.name, RaceProgress.time_text(best)]
				out.append({"key": folder.to_lower(), "name": art[0], "card": art[1], "stats": art[2], "enabled": true,
					"desc": desc})
		Step.DRIVER:
			for d in _drivers_for(_car_folder):
				var names: Array = DRIVER_NAMES.get(d, [d.capitalize(), ""])
				var icon := game.settings.get_string(d + " parameters", "icon", "car0_0s.bmp")
				var m := RegEx.create_from_string("car(\\d+)_(\\d+)s").search(icon)
				var portrait := "card.bmp"
				if m:
					var ci := int(m.get_string(1))
					var di := int(m.get_string(2))
					portrait = ("car%d_%d.bmp" if ci >= 6 else "char%d_%d.bmp") % [ci, di]
				var bio := ""
				if names[1] != "":
					bio = _text_file("data/gameshell/bios/%s/english.blah" % names[1])
				out.append({"key": d, "name": names[0], "card": portrait, "enabled": true,
					"desc": bio if bio != "" else "Drives the %s." % CAR_ART.get(_car_folder, [_car_folder])[0]})
	return out


func _list(key: String) -> PackedStringArray:
	var v := game.settings.get_string("", key).strip_edges().trim_prefix("{").trim_suffix("}")
	var out := PackedStringArray()
	for part in v.split(",", false):
		out.append(part.strip_edges())
	return out


## Drivers of a base car, in the original's character order.
func _drivers_for(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	for d in _list("available characters"):
		var car := game.settings.get_string(d + " parameters", "car").to_lower()
		var car_folder := game.settings.get_folder_name(car + " parameters", "base directory").to_lower()
		if car_folder == folder:
			out.append(d.to_lower())
	return out


func _pick() -> void:
	if _items.is_empty():
		return
	var item := _items[_sel[_step]]
	if not item.enabled:
		return
	_down.play()
	match _step:
		Step.MODE:
			match item.key:
				"exit":
					get_tree().quit()
				"options":
					open_options()
				"time trial":
					_mode = "time trial"
					_go(Step.TRACK)
				_:
					_mode = "single"
					_go(Step.DIFFICULTY)
		Step.DIFFICULTY:
			_difficulty = item.key
			_go(Step.TRACK)
		Step.TRACK:
			_track = item.key
			_go(Step.CAR)
		Step.CAR:
			_car_folder = item.key
			_sel.erase(Step.DRIVER)
			_go(Step.DRIVER)
		Step.DRIVER:
			_start_race(item.key)


func open_options() -> void:
	_menu_input.enabled = false
	_options.open()


func _back() -> void:
	_over.play()
	match _step:
		Step.MODE: _go(Step.TITLE)
		Step.DIFFICULTY: _go(Step.MODE)
		Step.TRACK: _go(Step.MODE if _mode == "time trial" else Step.DIFFICULTY)
		Step.CAR: _go(Step.TRACK)
		Step.DRIVER: _go(Step.CAR)


func _laps_for(section: String) -> int:
	return _laps.get(section, int(game.settings.get_string(section, "num laps", "3")))


func _start_race(driver: String) -> void:
	RaceConfig.active = true
	RaceConfig.track_folder = _track.folder
	RaceConfig.track_section = _track.section
	RaceConfig.car_name = game.settings.get_string(driver + " parameters", "car")
	RaceConfig.skin = driver
	RaceConfig.difficulty = RaceLineup.DIFFICULTIES[_difficulty]
	RaceConfig.time_trial = _mode == "time trial"
	RaceConfig.laps = _laps_for(_track.section)
	RaceConfig.menu_state = {"mode": _mode, "difficulty": _difficulty, "laps": _laps, "sel": _sel.duplicate(),
		"car_folder": _car_folder}
	_loading = true
	_loading_frames = 0
	var tween := create_tween()
	tween.tween_property(_music, "volume_db", -40.0, 0.6)


# --- Input -------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if _loading or _error != "" or (_options and _options.is_open()):
		return
	if event is InputEventMouseMotion:
		var p := _to_stage((event as InputEventMouseMotion).position)
		for h in _hit:
			if (h[0] as Rect2).has_point(p) and h[1] != _sel.get(_step, 0):
				_sel[_step] = h[1]
				_over.play()
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if _step == Step.TITLE:
			_down.play()
			_go(Step.MODE)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_back()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			var p := _to_stage(mb.position)
			for h in _hit:
				if (h[0] as Rect2).has_point(p):
					_sel[_step] = h[1]
					_pick()
					break
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_move(-1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_move(1)
		accept_event()


## Keyboard and controller, through MenuInput (stick and d-pad repeat
## one card at a time; nothing depends on GUI focus).
func _on_command(cmd: String) -> void:
	if _loading or _error != "" or _options.is_open():
		return
	if _step == Step.TITLE:
		if cmd in ["accept", "start"]:
			_down.play()
			_go(Step.MODE)
		return
	match cmd:
		"left": _move(-1)
		"right": _move(1)
		"up":
			if _step == Step.TRACK:
				_change_laps(1)
		"down":
			if _step == Step.TRACK:
				_change_laps(-1)
		"accept": _pick()
		"back", "start": _back()


func _move(d: int) -> void:
	var i: int = clampi(_sel.get(_step, 0) + d, 0, maxi(_items.size() - 1, 0))
	if i != _sel.get(_step, 0):
		_sel[_step] = i
		_over.play()


func _change_laps(d: int) -> void:
	var item := _items[_sel[_step]]
	_laps[item.section] = clampi(_laps_for(item.section) + d, 1, 20)
	_over.play()


func _to_stage(p: Vector2) -> Vector2:
	var k := _stage_scale()
	return (p - (size - _stage() * k) * 0.5) / k


func _stage_scale() -> float:
	var st := _stage()
	return minf(size.x / st.x, size.y / st.y)


## The stage: 1080 high, as wide as the window's shape allows (never
## narrower than 16:9).
func _stage() -> Vector2:
	if size.y <= 0.0:
		return STAGE
	return Vector2(maxf(STAGE.x, STAGE.y * size.x / size.y), STAGE.y)


# --- Frame -------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	_fade = minf(_fade + delta * 4.0, 1.0)
	_scroll = lerpf(_scroll, _view_target(), 1.0 - exp(-delta * 10.0))
	_cursor = lerpf(_cursor, float(_sel.get(_step, 0)), 1.0 - exp(-delta * 14.0))
	if _loading:
		_loading_frames += 1
		if _loading_frames == 30:   # let "Loading" show, and the music fade
			get_tree().change_scene_to_file(RACE_SCENE)
	queue_redraw()


## Spacing between cards on the stage.
func _spacing() -> float:
	if _items.is_empty():
		return 1.0
	var base := _card_size(_items[0])
	if _step == Step.MODE or _step == Step.DIFFICULTY:
		return base.x + 72.0
	return base.x * 0.82 + 36.0


## The carousel keeps the row filled: it follows the selection but stops
## at either end, so the first card sits at the left rather than alone in
## the middle. Mode and difficulty cards all fit, so they stay centred.
func _view_target() -> float:
	var n := _items.size()
	if _step == Step.MODE or _step == Step.DIFFICULTY:
		return (n - 1) * 0.5
	var half := floorf((_stage().x - 240.0) / _spacing() * 0.5 - 0.5)
	if n - 1 <= half * 2.0:
		return (n - 1) * 0.5
	return clampf(float(_sel.get(_step, 0)), half, n - 1 - half)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	if _title_font == null and _error == "":
		return   # skipping straight to a race
	if _error != "":
		draw_string(_font, Vector2(40, size.y * 0.5), _error, HORIZONTAL_ALIGNMENT_LEFT, size.x - 80, 24, CREAM)
		return
	if _step == Step.TITLE:
		_draw_title()
		return
	_draw_background()
	var k := _stage_scale()
	var origin := (size - _stage() * k) * 0.5
	draw_set_transform(origin, 0.0, Vector2(k, k))
	_hit.clear()
	_draw_cards()
	# Everything else in the centred 1920 column.
	draw_set_transform(origin + Vector2((_stage().x - STAGE.x) * 0.5 * k, 0.0), 0.0, Vector2(k, k))
	_draw_header()
	_draw_details()
	_draw_footer()
	if _loading:
		draw_rect(Rect2(-STAGE * 2.0, STAGE * 5.0), Color(0, 0, 0, minf(_loading_frames / 20.0, 0.8)))
		_label(Vector2(0, 560), "Loading " + String(_track.name), 56, CREAM, HORIZONTAL_ALIGNMENT_CENTER, STAGE.x, true)
	draw_set_transform(Vector2.ZERO)


func _draw_title() -> void:
	var tex := _art("em.bmp")
	if tex:
		# The logo band of the 640 x 480 title (black above and below),
		# fitted to the window and raised to leave room for the prompt.
		var src := Rect2(0, 72, 640, 336)
		var k := minf(size.x / src.size.x, size.y * 0.8 / src.size.y) * (1.0 + 0.01 * sin(_time * 0.3))
		var dst := Rect2(Vector2((size.x - src.size.x * k) * 0.5, size.y * 0.42 - src.size.y * k * 0.5), src.size * k)
		draw_texture_rect_region(tex, dst, src)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.15))
	var k2 := _stage_scale()
	draw_set_transform((size - _stage() * k2) * 0.5 + Vector2((_stage().x - STAGE.x) * 0.5 * k2, 0.0), 0.0, Vector2(k2, k2))
	var a := 0.7 + 0.3 * sin(_time * 3.0)
	_label(Vector2(0, 1000), "PRESS ENTER OR A TO START", 40, Color(CREAM, a), HORIZONTAL_ALIGNMENT_CENTER, STAGE.x, true)
	draw_set_transform(Vector2.ZERO)


func _draw_background() -> void:
	var tex := _art("bg.bmp")
	if tex == null:
		return
	# Cover the window, drifting slowly; the 640 x 480 art's bottom row of
	# boxes (the original's button slots) is cropped off.
	var src := Rect2(0, 0, 640, 380)
	var k := maxf(size.x / src.size.x, size.y / src.size.y) * 1.08
	var drift := Vector2(sin(_time * 0.05), cos(_time * 0.04)) * size * 0.02
	var dst := Rect2((size - src.size * k) * 0.5 + drift, src.size * k)
	draw_texture_rect_region(tex, dst, src, Color(0.75, 0.7, 0.68))
	# Darken towards the bottom, where the details panel sits.
	var grad := PackedColorArray([Color(0, 0, 0, 0.25), Color(0, 0, 0, 0.25), Color(0, 0, 0, 0.8), Color(0, 0, 0, 0.8)])
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, size.y), Vector2(0, size.y)]),
		PackedColorArray([grad[0], grad[1], grad[2], grad[3]]))


func _draw_header() -> void:
	# Breadcrumb of the steps this mode goes through.
	var steps: Array = [Step.MODE, Step.TRACK, Step.CAR, Step.DRIVER] if _mode == "time trial" or _step == Step.MODE \
		else [Step.MODE, Step.DIFFICULTY, Step.TRACK, Step.CAR, Step.DRIVER]
	var x := 120.0
	for s: int in steps:
		var on := s == _step
		var done := s < _step
		var col := ORANGE if on else (CREAM if done else Color(MUTED, 0.6))
		var t: String = STEP_TITLES[s].to_upper()
		_label(Vector2(x, 78), t, 24, col, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		var w := _title_font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		if on:
			draw_rect(Rect2(x, 88, w, 4), ORANGE)
		x += w + 46
		if s != steps[-1]:
			draw_line(Vector2(x - 32, 70), Vector2(x - 20, 70), Color(MUTED, 0.6), 2.0)
	var heading: String = "Choose your " + STEP_TITLES[_step].to_lower()
	if _step == Step.MODE:
		heading = "Powerslide"
	_label(Vector2(120, 186), heading.to_upper(), 84, CREAM, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var sub := ""
	match _step:
		Step.TRACK: sub = ("Time trial" if _mode == "time trial" else "Single race, " + DIFFICULTY_TEXT[_difficulty][0])
		Step.CAR: sub = String(_track.name)
		Step.DRIVER: sub = "%s  ·  %s" % [_track.name, CAR_ART.get(_car_folder, [_car_folder])[0]]
	if sub != "":
		_label(Vector2(124, 232), sub, 28, MUTED)


## Card size on the stage for the current step's art.
func _card_size(item: Dictionary) -> Vector2:
	if item.has("strip"):
		var t := _art(item.strip)
		if t == null:
			return Vector2(200, 200)
		var frame := Vector2(t.get_width(), t.get_height() / float(item.frames))
		return frame * (230.0 / frame.y if _step == Step.MODE else 200.0 / frame.y)
	var tex := _art(item.card)
	var s := Vector2(tex.get_size()) if tex else Vector2(310, 220)
	return s * (440.0 / s.y if _step == Step.DRIVER else 300.0 / s.y)


func _draw_cards() -> void:
	if _items.is_empty():
		return
	var cy := 470.0 if _step != Step.DRIVER else 480.0
	var sel: int = _sel.get(_step, 0)
	var spacing := _spacing()
	for i in _items.size():
		var item := _items[i]
		var off := (i - _scroll) * spacing
		var focus := maxf(0.0, 1.0 - absf(i - _cursor))
		var k := 0.82 + 0.18 * focus
		var sz := _card_size(item) * k
		var c := Vector2(_stage().x * 0.5 + off, cy)
		var r := Rect2(c - sz * 0.5, sz)
		if r.end.x < -100 or r.position.x > _stage().x + 100:
			continue
		var a := (0.45 + 0.55 * focus) * _fade
		if not item.enabled:
			a *= 0.6
		var selected := i == sel
		if selected:
			# Glow behind the chosen card.
			for g in 4:
				draw_rect(r.grow(6.0 + g * 6.0), Color(ORANGE, 0.10 * (1.0 - g / 4.0) * _fade))
		if item.has("strip"):
			var t := _art(item.strip)
			if t:
				var fh := t.get_height() / float(item.frames)
				var frame := 3 if not item.enabled else (2 if selected else 0)
				draw_texture_rect_region(t, r, Rect2(0, fh * frame, t.get_width(), fh), Color(1, 1, 1, a))
		else:
			var t := _art(item.card)
			if t:
				draw_texture_rect(t, r, false, Color(1, 1, 1, a))
			draw_rect(r, Color(ORANGE if selected else Color(0, 0, 0), a), false, 3.0 if selected else 2.0)
		if item.get("solo", false) and _mode != "time trial":
			_badge(Vector2(r.end.x - 12, r.position.y + 12), "SOLO", a)
		# Name under small icon cards; the big cards carry theirs in the panel.
		if item.has("strip"):
			_label(Vector2(r.position.x - 40, r.end.y + 44), item.name.to_upper(), 30,
				Color(ORANGE if selected else CREAM, a), HORIZONTAL_ALIGNMENT_CENTER, r.size.x + 80, true)
		_hit.append([r, i])


func _badge(top_right: Vector2, text: String, a: float) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 20
	var r := Rect2(top_right - Vector2(w, 0), Vector2(w, 30))
	draw_rect(r, Color(0, 0, 0, 0.7 * a))
	draw_rect(r, Color(ORANGE, a), false, 2.0)
	_label(r.position + Vector2(10, 22), text, 18, Color(ORANGE, a))


func _draw_details() -> void:
	if _items.is_empty():
		return
	var item := _items[_sel.get(_step, 0)]
	var panel := Rect2(120, 770, STAGE.x - 240, 232)
	# A plate in the HUD's style: dark glass with an orange edge.
	draw_rect(panel, Color(0.05, 0.035, 0.025, 0.78 * _fade))
	draw_rect(Rect2(panel.position, Vector2(6, panel.size.y)), Color(ORANGE, _fade))
	draw_rect(panel, Color(ORANGE, 0.35 * _fade), false, 1.5)
	var x := panel.position.x + 36
	var y := panel.position.y + 58
	var text_w := panel.size.x - 72
	var right := ""
	match _step:
		Step.TRACK:
			var laps := _laps_for(item.section)
			right = "Laps  %d   (up/down to change)" % laps
			text_w -= 420
			if item.solo or _mode == "time trial":
				_label(Vector2(panel.end.x - 420, y + 42), "No opponents" if not item.solo else "Solo track: no opponents", 24, MUTED)
			else:
				_label(Vector2(panel.end.x - 420, y + 42), "11 opponents, " + DIFFICULTY_TEXT[_difficulty][0], 24, MUTED)
			var lines := _record_lines(item.section, laps)
			for q in lines.size():
				_label(Vector2(panel.end.x - 420, y + 90 + q * 34), lines[q], 22, Color(CREAM, 0.85 * _fade))
		Step.CAR:
			text_w -= 520
			_draw_stats(item, Vector2(panel.end.x - 500, panel.position.y + 18))
	var name_col := ORANGE if item.enabled else MUTED
	_label(Vector2(x, y), String(item.name).to_upper(), 46, Color(name_col, _fade), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	if right != "":
		_label(Vector2(panel.end.x - 420, y), right, 26, Color(CREAM, _fade))
	var desc: String = item.get("desc", "")
	draw_multiline_string(_font, Vector2(x, y + 40), desc, HORIZONTAL_ALIGNMENT_LEFT, text_w, 21, 4,
		Color(CREAM, 0.9 * _fade))


## Lap record, your best lap and your best race on a track.
func _record_lines(section: String, laps: int) -> PackedStringArray:
	var out := PackedStringArray()
	var table := SaveData.records(game, section)
	if not table.is_empty():
		var e: Dictionary = table[0]
		out.append("Lap record  %s  %s" % [RaceProgress.time_text(e.time), _record_name(e)])
	var mine := SaveData.best_lap_any(section)
	if not mine.is_empty():
		out.append("Your best lap  %s  %s" % [RaceProgress.time_text(mine.time), CAR_ART.get(mine.car, [String(mine.car).capitalize()])[0]])
	var race := SaveData.best_race(section, laps)
	if race > 0.0:
		out.append("Your best %d laps  %s" % [laps, RaceProgress.time_text(race)])
	return out


## A records entry's name: the player's, or for the original's made-up
## entries the driver's menu name.
static func _record_name(e: Dictionary) -> String:
	var n := String(e.get("name", ""))
	if n == "" or n.to_lower() == String(e.get("character", "")).to_lower():
		return DRIVER_NAMES.get(String(e.get("character", "")).to_lower(), [n.capitalize()])[0]
	return n


## The original's stat bars for a car, with their names.
func _draw_stats(item: Dictionary, at: Vector2) -> void:
	var t := _art(item.stats) if item.stats != "" else null
	if t == null:
		return
	var h := 154.0
	var k := h / t.get_height()
	var r := Rect2(at + Vector2(170, 0), Vector2(t.get_width() * k, h))
	draw_texture_rect(t, r, false, Color(1, 1, 1, _fade))
	var row := h / STAT_NAMES.size()
	for q in STAT_NAMES.size():
		_label(at + Vector2(0, row * q + row * 0.72), STAT_NAMES[q], 17, Color(MUTED, _fade), HORIZONTAL_ALIGNMENT_RIGHT, 160)


func _draw_footer() -> void:
	var hints := "Left / Right  Choose      Enter / A  Select      Esc / B  Back"
	if _step == Step.TRACK:
		hints = "Left / Right  Choose      Up / Down  Laps      Enter / A  Select      Esc / B  Back"
	_label(Vector2(0, 1050), hints, 22, Color(MUTED, 0.85), HORIZONTAL_ALIGNMENT_CENTER, STAGE.x)


func _label(at: Vector2, text: String, px: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, title := false) -> void:
	var f := _title_font if title else _font
	draw_string(f, at + Vector2(2, 2), text, align, width, px, Color(0, 0, 0, col.a * 0.6))
	draw_string(f, at, text, align, width, px, col)
