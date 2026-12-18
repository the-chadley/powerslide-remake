class_name GameSettings
extends RefCounted
## The player's settings, saved to user://settings.cfg (a Godot ConfigFile;
## on Windows %APPDATA%\Godot\app_userdata\Powerslide Remake). Static, so
## every scene reads the same values; load() runs once, on first use.
##
## Sections and keys:
##   [game]     player_name, transmission, camera, pause_on_focus_loss, original_unlocks,
##              intro_videos
##   [video]    ffmpeg (optional path to ffmpeg, for the original's videos)
##   [display]  window_mode, window_size, vsync, msaa, render_scale, show_fps, lighting, cars
##   [sound]    master, music, effects (0-10, as the original's sliders),
##              race_music, music_choice
##   [hud]      style, glass, mirror
##   [controls] pad_deadzone, and one key and one controller binding per
##              driving action (see ACTIONS)
##
## Driving controls are InputMap actions. Each holds at most one keyboard
## key and one controller input (a button, or a stick / trigger direction);
## the race reads them through pressed() and strength(). The d-pad always
## steers and the menus keep their fixed keys, so a bad binding can't lock
## anyone out.

const PATH := "user://settings.cfg"
static var _path := ""

## Driving actions: [action, label, default key, default pad input].
## Pad inputs are "button:<JoyButton>" or "axis:<JoyAxis>:<+1|-1>".
const ACTIONS := [
	["accelerate", "Accelerate", KEY_UP, "axis:%d:1" % JOY_AXIS_TRIGGER_RIGHT],
	["brake", "Brake / reverse", KEY_DOWN, "axis:%d:1" % JOY_AXIS_TRIGGER_LEFT],
	["steer_left", "Steer left", KEY_LEFT, "axis:%d:-1" % JOY_AXIS_LEFT_X],
	["steer_right", "Steer right", KEY_RIGHT, "axis:%d:1" % JOY_AXIS_LEFT_X],
	["handbrake", "Handbrake", KEY_SPACE, "button:%d" % JOY_BUTTON_A],
	["gear_up", "Gear up", KEY_A, "button:%d" % JOY_BUTTON_RIGHT_SHOULDER],
	["gear_down", "Gear down", KEY_Z, "button:%d" % JOY_BUTTON_LEFT_SHOULDER],
	["change_view", "Change view", KEY_V, "button:%d" % JOY_BUTTON_Y],
	["recover", "Back on track", KEY_T, "button:%d" % JOY_BUTTON_X],
	["restart", "Restart race", KEY_R, "button:%d" % JOY_BUTTON_BACK],
]
## Keys that stay with the game and the menus.
const RESERVED_KEYS := [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_BACKSPACE, KEY_F1, KEY_F2, KEY_F4, KEY_TAB, KEY_M]
const RESERVED_BUTTONS := [JOY_BUTTON_START, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT,
	JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]

const WINDOW_MODES := ["Windowed", "Borderless fullscreen", "Fullscreen"]
const WINDOW_SIZES := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1080),
	Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160)]
## The game draws at a locked 60 frames a second, the physics rate (an
## uncapped frame rate with v-sync off ran the GPU flat out on the pause
## screen and could crash the driver).
const FPS := 60
## Anti-aliasing: MSAA, or FXAA / SMAA (one cheap pass over the finished
## picture, for slow GPUs). New entries go on the end: settings store the index.
const MSAA := ["Off", "2x", "4x", "8x", "FXAA", "SMAA"]
## The 3D view drawn at a fraction of the window's resolution and upscaled
## (AMD FSR 1 on Vulkan), the biggest saving on a slow GPU. Menus and HUD
## stay sharp at full resolution.
const RENDER_SCALES := [1.0, 0.85, 0.75, 0.67, 0.5]
const RENDER_SCALE_NAMES := ["100%", "85%", "75%", "67%", "50%"]
## TrackLighting.Quality: Classic is the remake's first lighting, unchanged.
const LIGHTING := ["Classic", "Low", "Medium", "High", "Ultra"]
const HUD_STYLES := ["Modern", "Original dash", "Off"]
const CAMERAS := ["Bumper", "Chase low", "Chase", "Chase close"]
## The original's music list (powerslide.str "english music tracks"):
## 0 plays each track's own tune; n plays music/<n + 1>.mp3.
const MUSIC := ["Track's own", "Point of Departure", "Madam E", "Filth", "Against the Grain", "Manic",
	"Oppress & Persecute", "Counter Attack", "Wok & Roll"]

static var _loaded := false
static var _cfg := ConfigFile.new()
static var _display_applied := false

static var player_name := "Player"     # for the lap records
static var transmission := "auto"     # auto or manual, as the original
static var camera := 2                # RaceCamera.View, default Chase
static var pause_on_focus_loss := true
## The original's locked tracks, cars and difficulties (scripts/core/unlocks.gd).
static var original_unlocks := false
static var intro_videos := true
## The Powerslide folder the player browsed to (GameInstall reads it too).
static var install_dir := ""
## FFmpeg, if it isn't on PATH or from winget (for the original's videos).
static var ffmpeg_path := ""
## Multiplayer: the last address joined, and your car and driver there.
static var net_address := ""
static var net_car := "feral max"
static var net_driver := ""
static var window_mode := 0
static var window_size := Vector2i(1600, 900)
static var vsync := true
static var msaa := 1
static var render_scale := 0        # RENDER_SCALES index
static var show_fps := false
static var lighting := -1             # LIGHTING; -1 picks one for the renderer
## Dust, snow, smoke and skid marks: 0 off, 1 low, 2 high (RaceEffects.Quality).
static var effects_quality := 2
## Cars: the HD models (hd_cars/, where there is one) or the original ones.
static var hd_cars := true
## Ground and wall detail (TrackDetail.Quality): 0 original, 1 medium, 2 high.
static var track_detail := 2
static var master := 10
static var music := 7                 # the original's defaults: 7 of 10
static var effects := 7
static var race_music := true
static var music_choice := 0
static var hud_style := 0
static var glass := true
static var mirror := true
static var pad_deadzone := 15         # percent


## Reads the file (once), sets up the audio buses and the driving actions.
static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_cfg = ConfigFile.new()
	_cfg.load(file_path())   # a missing file just leaves the defaults
	player_name = _cfg.get_value("game", "player_name", player_name)
	transmission = _cfg.get_value("game", "transmission", transmission)
	camera = _cfg.get_value("game", "camera", camera)
	pause_on_focus_loss = _cfg.get_value("game", "pause_on_focus_loss", pause_on_focus_loss)
	original_unlocks = _cfg.get_value("game", "original_unlocks", original_unlocks)
	intro_videos = _cfg.get_value("game", "intro_videos", intro_videos)
	install_dir = _cfg.get_value("game", "install_dir", install_dir)
	ffmpeg_path = _cfg.get_value("video", "ffmpeg", ffmpeg_path)
	net_address = _cfg.get_value("net", "address", net_address)
	net_car = _cfg.get_value("net", "car", net_car)
	net_driver = _cfg.get_value("net", "driver", net_driver)
	window_mode = _cfg.get_value("display", "window_mode", window_mode)
	window_size = _cfg.get_value("display", "window_size", window_size)
	vsync = _cfg.get_value("display", "vsync", vsync)
	msaa = _cfg.get_value("display", "msaa", msaa)
	render_scale = clampi(int(_cfg.get_value("display", "render_scale", render_scale)), 0, RENDER_SCALES.size() - 1)
	show_fps = bool(_cfg.get_value("display", "show_fps", show_fps))
	lighting = _cfg.get_value("display", "lighting", lighting)
	track_detail = clampi(int(_cfg.get_value("display", "track_detail", track_detail)), 0, 2)
	effects_quality = clampi(int(_cfg.get_value("display", "effects", effects_quality)), 0, 2)
	hd_cars = bool(_cfg.get_value("display", "hd_cars", hd_cars))
	master = _cfg.get_value("sound", "master", master)
	music = _cfg.get_value("sound", "music", music)
	effects = _cfg.get_value("sound", "effects", effects)
	race_music = _cfg.get_value("sound", "race_music", race_music)
	music_choice = _cfg.get_value("sound", "music_choice", music_choice)
	hud_style = _cfg.get_value("hud", "style", hud_style)
	glass = _cfg.get_value("hud", "glass", glass)
	mirror = _cfg.get_value("hud", "mirror", mirror)
	pad_deadzone = _cfg.get_value("controls", "pad_deadzone", pad_deadzone)
	if OS.has_feature("movie"):
		_movie_settings()
	_setup_buses()
	_setup_actions()
	apply_audio()


## Recording with Movie Maker (tools/video/record_remake.ps1): full quality
## and no FPS counter, whatever the player's own settings. --look=classic
## turns every new visual off, for a like-for-like look at the original.
static func _movie_settings() -> void:
	var classic := OS.get_cmdline_user_args().has("--look=classic")
	render_scale = 0
	show_fps = false
	lighting = 0 if classic else LIGHTING.size() - 1
	track_detail = 0 if classic else 2
	effects_quality = 0 if classic else 2
	hd_cars = not classic


static func save() -> void:
	ensure_loaded()
	if OS.has_feature("movie"):
		return   # the recording's settings are not the player's
	_cfg.set_value("game", "player_name", player_name)
	_cfg.set_value("game", "transmission", transmission)
	_cfg.set_value("game", "camera", camera)
	_cfg.set_value("game", "pause_on_focus_loss", pause_on_focus_loss)
	_cfg.set_value("game", "original_unlocks", original_unlocks)
	_cfg.set_value("game", "intro_videos", intro_videos)
	if install_dir != "":
		_cfg.set_value("game", "install_dir", install_dir)
	if ffmpeg_path != "":
		_cfg.set_value("video", "ffmpeg", ffmpeg_path)
	_cfg.set_value("net", "address", net_address)
	_cfg.set_value("net", "car", net_car)
	_cfg.set_value("net", "driver", net_driver)
	_cfg.set_value("display", "window_mode", window_mode)
	_cfg.set_value("display", "window_size", window_size)
	_cfg.set_value("display", "vsync", vsync)
	if _cfg.has_section_key("display", "max_fps"):
		_cfg.erase_section_key("display", "max_fps")
	_cfg.set_value("display", "msaa", msaa)
	_cfg.set_value("display", "render_scale", render_scale)
	_cfg.set_value("display", "show_fps", show_fps)
	_cfg.set_value("display", "lighting", lighting)
	_cfg.set_value("display", "effects", effects_quality)
	_cfg.set_value("display", "hd_cars", hd_cars)
	_cfg.set_value("display", "track_detail", track_detail)
	_cfg.set_value("sound", "master", master)
	_cfg.set_value("sound", "music", music)
	_cfg.set_value("sound", "effects", effects)
	_cfg.set_value("sound", "race_music", race_music)
	_cfg.set_value("sound", "music_choice", music_choice)
	_cfg.set_value("hud", "style", hud_style)
	_cfg.set_value("hud", "glass", glass)
	_cfg.set_value("hud", "mirror", mirror)
	_cfg.set_value("controls", "pad_deadzone", pad_deadzone)
	for a: Array in ACTIONS:
		_cfg.set_value("controls", a[0] + "_key", key_of(a[0]))
		_cfg.set_value("controls", a[0] + "_pad", pad_of(a[0]))
	_cfg.save(file_path())


static func file_path() -> String:
	return _path if _path != "" else PATH


## Use another settings file from now on (tests), read from it.
static func use_file(path: String) -> void:
	_path = path
	reload_file()


## Read the file again.
static func reload_file() -> void:
	_loaded = false
	ensure_loaded()


## Back to the defaults (not saved until save()).
static func reset_to_defaults(controls_only := false) -> void:
	ensure_loaded()
	for a: Array in ACTIONS:
		_bind(a[0], a[2], a[3])
	if controls_only:
		pad_deadzone = 15
		return
	player_name = "Player"
	transmission = "auto"
	camera = 2
	pause_on_focus_loss = true
	original_unlocks = false
	intro_videos = true
	window_mode = 0
	window_size = Vector2i(1600, 900)
	vsync = true
	msaa = 1
	render_scale = 0
	show_fps = false
	lighting = -1
	track_detail = 2
	master = 10
	music = 7
	effects = 7
	race_music = true
	music_choice = 0
	hud_style = 0
	glass = true
	mirror = true
	pad_deadzone = 15
	apply_audio()


# --- Audio ------------------------------------------------------------------

## Music and Effects buses under Master; every player picks one.
static func _setup_buses() -> void:
	for bus in ["Music", "Effects"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")


static func apply_audio() -> void:
	_set_bus("Master", master)
	_set_bus("Music", music)
	_set_bus("Effects", effects)


static func _set_bus(bus: String, level: int) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, level <= 0)
	# Ten steps, gentler at the bottom like a fader (quadratic in amplitude).
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(pow(level / 10.0, 2.0), 0.0001)))


## The mp3 number for a track whose own "cd track" is own_track.
static func music_track(own_track: int) -> int:
	ensure_loaded()
	return own_track if music_choice <= 0 else music_choice + 1


# --- Display ----------------------------------------------------------------

## Applies the window settings, once per run unless forced (the options
## screen forces it when something changes). Does nothing headless.
static func apply_display(viewport: Viewport, force := false) -> void:
	ensure_loaded()
	if viewport:
		var aa := clampi(msaa, 0, MSAA.size() - 1)
		viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][aa] if aa <= 3 \
			else Viewport.MSAA_DISABLED
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 4 \
			else (Viewport.SCREEN_SPACE_AA_SMAA if aa == 5 else Viewport.SCREEN_SPACE_AA_DISABLED)
		var scale: float = RENDER_SCALES[clampi(render_scale, 0, RENDER_SCALES.size() - 1)]
		viewport.scaling_3d_scale = scale
		# FSR 1 needs Forward+ or Mobile; Compatibility can only stretch.
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR \
			if scale >= 1.0 or TrackLighting.is_compatibility() else Viewport.SCALING_3D_MODE_FSR
		FpsCounter.attach(viewport, show_fps or OS.get_cmdline_user_args().has("--show-fps") \
			or OS.get_cmdline_user_args().has("--fps-log"))
	Engine.max_fps = FPS
	if DisplayServer.get_name() == "headless" or OS.has_feature("movie") or (_display_applied and not force):
		return
	_display_applied = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	match window_mode:
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var screen := DisplayServer.window_get_current_screen()
			var usable := DisplayServer.screen_get_usable_rect(screen)
			var s := Vector2i(mini(window_size.x, usable.size.x), mini(window_size.y, usable.size.y))
			DisplayServer.window_set_size(s)
			DisplayServer.window_set_position(usable.position + (usable.size - s) / 2)


## Window sizes that fit the current screen.
static func window_sizes() -> Array:
	var out := []
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen()) \
		if DisplayServer.get_name() != "headless" else Vector2i(3840, 2160)
	for s: Vector2i in WINDOW_SIZES:
		if s.x <= screen.x and s.y <= screen.y:
			out.append(s)
	if out.is_empty():
		out.append(WINDOW_SIZES[0])
	return out


# --- Controls ---------------------------------------------------------------

static func _setup_actions() -> void:
	for a: Array in ACTIONS:
		if not InputMap.has_action(a[0]):
			InputMap.add_action(a[0], 0.2)
		var key: int = _cfg.get_value("controls", a[0] + "_key", a[2])
		var pad: String = _cfg.get_value("controls", a[0] + "_pad", a[3])
		_bind(a[0], key, pad)


static func _bind(action: String, key: int, pad: String) -> void:
	InputMap.action_erase_events(action)
	if key != KEY_NONE:
		var k := InputEventKey.new()
		k.physical_keycode = key as Key
		InputMap.action_add_event(action, k)
	var e := pad_event(pad)
	if e:
		InputMap.action_add_event(action, e)


static func key_of(action: String) -> int:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			return (e as InputEventKey).physical_keycode
	return KEY_NONE


static func pad_of(action: String) -> String:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton:
			return "button:%d" % (e as InputEventJoypadButton).button_index
		if e is InputEventJoypadMotion:
			var m := e as InputEventJoypadMotion
			return "axis:%d:%d" % [m.axis, 1 if m.axis_value > 0.0 else -1]
	return ""


static func pad_event(pad: String) -> InputEvent:
	var p := pad.split(":")
	if p.size() == 2 and p[0] == "button":
		var b := InputEventJoypadButton.new()
		b.device = -1
		b.button_index = int(p[1]) as JoyButton
		return b
	if p.size() == 3 and p[0] == "axis":
		var m := InputEventJoypadMotion.new()
		m.device = -1
		m.axis = int(p[1]) as JoyAxis
		m.axis_value = float(p[2])
		return m
	return null


## Binds a key to an action; an action that had that key loses it (and
## takes this action's old key instead, so nothing is left unbound).
static func set_key(action: String, key: int) -> void:
	var old := key_of(action)
	for a: Array in ACTIONS:
		if a[0] != action and key_of(a[0]) == key:
			_bind(a[0], old, pad_of(a[0]))
	_bind(action, key, pad_of(action))


static func set_pad(action: String, pad: String) -> void:
	var old := pad_of(action)
	for a: Array in ACTIONS:
		if a[0] != action and pad_of(a[0]) == pad:
			_bind(a[0], key_of(a[0]), old)
	_bind(action, key_of(action), pad)


## A controller input as a pad binding string, or "" if it can't be one.
static func pad_string(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		var b := (event as InputEventJoypadButton).button_index
		return "" if RESERVED_BUTTONS.has(b) else "button:%d" % b
	if event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		if absf(m.axis_value) < 0.6:
			return ""
		return "axis:%d:%d" % [m.axis, 1 if m.axis_value > 0.0 else -1]
	return ""


## Whether a key or button bound to the action is held (any controller).
static func pressed(action: String) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and Input.is_physical_key_pressed((e as InputEventKey).physical_keycode):
			return true
		if e is InputEventJoypadButton:
			for d in _pads():
				if Input.is_joy_button_pressed(d, (e as InputEventJoypadButton).button_index):
					return true
	return false


## How far a stick or trigger bound to the action is pushed its way, 0 to 1,
## rescaled past the dead zone so it starts gently. Buttons count as 1.
static func strength(action: String) -> float:
	var best := 0.0
	var dz := pad_deadzone / 100.0
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion:
			var m := e as InputEventJoypadMotion
			var triggers := m.axis == JOY_AXIS_TRIGGER_LEFT or m.axis == JOY_AXIS_TRIGGER_RIGHT
			var zone := 0.05 if triggers else dz
			for d in _pads():
				var v := Input.get_joy_axis(d, m.axis) * signf(m.axis_value)
				if v > zone:
					best = maxf(best, (v - zone) / (1.0 - zone))
		elif e is InputEventJoypadButton:
			for d in _pads():
				if Input.is_joy_button_pressed(d, (e as InputEventJoypadButton).button_index):
					best = 1.0
	return clampf(best, 0.0, 1.0)


## Whether a just-pressed event is this action's key or button.
static func is_event(event: InputEvent, action: String) -> bool:
	if event is InputEventKey:
		var k := event as InputEventKey
		return k.pressed and not k.echo and k.physical_keycode == key_of(action)
	if event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		return b.pressed and pad_of(action) == "button:%d" % b.button_index
	return false


static func _pads() -> Array[int]:
	var pads := Input.get_connected_joypads()
	if not pads.has(0):
		pads.append(0)   # lets tests feed device 0
	return pads


# --- Names for the options screen -------------------------------------------

static func key_name(key: int) -> String:
	if key == KEY_NONE:
		return "-"
	return OS.get_keycode_string(key)


const BUTTON_NAMES := {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back", JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_LEFT_STICK: "Left stick click",
	JOY_BUTTON_RIGHT_STICK: "Right stick click", JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_MISC1: "Share", JOY_BUTTON_PADDLE1: "Paddle 1", JOY_BUTTON_PADDLE2: "Paddle 2",
	JOY_BUTTON_PADDLE3: "Paddle 3", JOY_BUTTON_PADDLE4: "Paddle 4", JOY_BUTTON_TOUCHPAD: "Touchpad"}
const AXIS_NAMES := {JOY_AXIS_LEFT_X: ["Left stick left", "Left stick right"],
	JOY_AXIS_LEFT_Y: ["Left stick up", "Left stick down"],
	JOY_AXIS_RIGHT_X: ["Right stick left", "Right stick right"],
	JOY_AXIS_RIGHT_Y: ["Right stick up", "Right stick down"],
	JOY_AXIS_TRIGGER_LEFT: ["LT", "LT"], JOY_AXIS_TRIGGER_RIGHT: ["RT", "RT"]}


static func pad_name(pad: String) -> String:
	var p := pad.split(":")
	if p.size() == 2 and p[0] == "button":
		return BUTTON_NAMES.get(int(p[1]), "Button %s" % p[1])
	if p.size() == 3 and p[0] == "axis":
		var names: Array = AXIS_NAMES.get(int(p[1]), ["Axis %s -" % p[1], "Axis %s +" % p[1]])
		return names[1 if int(p[2]) > 0 else 0]
	return "-"
