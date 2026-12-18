extends Node3D
## Quick race: pick a track, car and difficulty, then race the original
## game's AI opponents after the Ready / Set / Go countdown. As in the
## original you start at the back of the grid; Stunt, Luge and the two
## Fox and Hound tracks have no opponents, so there you drive alone.
##
## Driving: arrows steer, throttle and brake, Space handbrake, A/Z gear
## up/down (automatic box: Z twice for reverse), R restarts the race.
## Controller (XInput/Xbox layout): right trigger accelerate, left trigger
## brake, left stick or d-pad steer, A handbrake, RB/LB gear up/down,
## Y change view, Back restart.
## F switches between the chase camera and a free camera (right mouse to
## look, WASD to move, Q/E down/up, Shift faster, wheel changes speed).
## V (controller Y) cycles the original's four views: bumper, chase low,
## chase and chase close. L toggles lighting mode, C puts the free camera
## behind your car. F1 cycles the HUD: modern (the original dash strip
## only in the bumper view), the original dash in every view, or off.
## F4 turns the cockpit's mirror on or off.
## The track and car menu hides when the lights go green; Tab shows it.
## Esc or controller Start pauses the race (scripts/menu/pause_menu.gd):
## Resume, Restart race, Quit to main menu (or Quit game when started
## without the menus). Losing window focus pauses as well.
##
## The race runs the track's number of laps (powerslide.str "num laps").
## Once you are over the line the camera moves to the track's finish camera,
## the AI drives your car on, and after 10 s (or Enter / controller A) the
## results board comes up.
##
## Command line (after "--"):
##   --track=<folder>        open this track, e.g. --track=desert (or its
##                           name, e.g. --track="Speedway Night Track Parameters")
##   --car=<car name>        your car, e.g. --car=mustang
##   --skin=<driver>         its paint job, e.g. --skin=pablo
##   --difficulty=<easy|medium|hard|insane>  opponents (default medium)
##   --camera=<bumper|low|chase|close|grid|overview>  starting camera
##   --drive=<seconds>       skip the countdown and hold the throttle this
##                           long before a screenshot
##   --steer=<left|right>    and steer while doing so (from halfway)
##   --wait=<seconds>        wait this long before a screenshot
##   --laps=<n>              race this many laps instead of the track's own
##   --fox=<minutes>         Fox and Hounds: first to this long as the fox
##   --autopilot             the AI drives your car (for demos and tests)
##   --screenshot=<png path> save a screenshot after loading, then quit
##   --powerslide-dir=<path> game install folder
##   --lighting=<classic|low|medium|high|ultra>  override Options > Display >
##                           Lighting (for comparison shots)
##   --detail=<original|medium|high>  override Options > Display > Track detail
##   --cars=<original|hd>    and Options > Display > Cars; --hud=<modern|dash|off>
##                           the HUD (both for comparison shots)
##   --camera=line:<0..1>    a fixed camera beside the racing line, this far
##                           round the lap (for comparison shots); no HUD or cars
##   --look-back             before the screenshot, pause and look at the ground
##                           your car has just driven over
##   --camera=tex:<name>     the same, in front of something with this texture

const LOOK_SENSITIVITY := 0.003

var game := GameData.new()
var track_builder := TrackBuilder.new()
var lighting := TrackLighting.new()
var car_builder := CarBuilder.new()
var tracks: Array = []
var cars: Array = []
var drivers: Array = []
var current_track: MeshInstance3D
var grid_root: Node3D
var grid: Array[Transform3D] = []
var speed := 40.0
var _yaw := 0.0
var _pitch := 0.0
var _screenshot_path := ""
var _camera_mode := "chase"
var _drive_seconds := 0.0
var _auto_steer := ""
var _wait_seconds := 0.0
var _laps_override := 0
var _autopilot := false
## --replay=<file>: every car follows a race logged from the 1998 game.
var _replay: RaceReplay
## Started from the front end (scripts/menu): no debug menu, Esc and the
## results lead back to the menus.
var _from_menu := false
## Time trial: you alone on the track, whatever track it is.
var _time_trial := false

# Physics.
var collision: TrackCollision
var world: PhysicsWorld
var player: PhysicsVehicle
var car_nodes: Array[Node3D] = []
var audio: RaceAudio
## Dust, snow spray, tyre smoke, skid marks and exhaust (cosmetic only).
var effects: RaceEffects
## Stones and dry grass beside the track.
var scatter := TrackScatter.new()
var lap_track: LapTrack
var race: RaceProgress
var race_hud: RaceHud
var modern_hud: ModernHud
var cockpit_hud: CockpitHud
## 0 modern, 1 original dash, 2 off.
var hud_mode := 0
const HUD_MODES := ["Modern HUD", "Original dash", "HUD off"]
## Tab keeps the menu up through the race.
var _menu_pinned := false
var results: RaceResults
var pause_menu: PauseMenu
## Each car's driver and car name, in world.vehicles order.
var car_drivers: Array[String] = []
var car_names: Array[String] = []
var _finish_cam := Vector3.ZERO
var _finish_handled := false
var _results_rng := RandomNumberGenerator.new()
var _track_section := ""
## The player's car folder (for personal bests).
var _player_folder := ""
## Championship race (RaceConfig.championship), and its final results,
## worked out once at the finish so the board shows the same order.
var _championship := false
## The original's loading screen while the race builds (from the menus).
var _loading: LoadingScreen
var _final_results: Array[Dictionary] = []
## Fox and Hounds (scripts/race/fox_hounds.gd): minutes to win, 0 = a race.
var _fox_minutes := 0.0
var fox: FoxHounds
var fox_hud: FoxHud
var _fox_marker: Label3D
var _fox_was := -1
const FOX_OPPONENTS := 3
## Network race (scripts/net): the grid comes from Net; other machines'
## cars (and, away from the host, the AI cars) are NetCars by car index.
var _net := false
var _net_cars := {}
var _net_names: Array[String] = []
var _net_sent_finish := {}
var _fox_sent_at := 0
var _physics_steps := 0
var race_cam := RaceCamera.new()
var _cam_prev := Transform3D.IDENTITY
var _cam_cur := Transform3D.IDENTITY
var hud: Label
var countdown_label: Label
var difficulty_list: OptionButton
var _difficulty := "medium"
var _player_index := 0
var _lighting_override := -1
var _detail_override := -1
## Countdown timings in seconds, from data/misc/racecrud.str.
var _ready_at := 0.2
var _set_at := 4.2
var _go_at := 6.2
var _go_shown_for := 1.5

## Tracks the original runs without opponents.
## Shown briefly when the player's car is put back on track.
var _recovery_note := ""
var _recovery_note_until := 0

const SOLO_TRACKS := ["stunt track", "luge track", "foxnhound1 track", "foxnhound2 track"]

@onready var camera: Camera3D = $Camera3D
@onready var track_list: OptionButton = %TrackList
@onready var car_list: OptionButton = %CarList
@onready var skin_list: OptionButton = %SkinList
@onready var status_label: Label = %Status
@onready var light_button: CheckButton = %FaithfulLighting


func _ready() -> void:
	var dir := GameInstall.find_install_dir()
	if dir == "":
		status_label.text = "Powerslide install not found. Run with -- --powerslide-dir=<folder> or set POWERSLIDE_DIR."
		return
	GameSettings.ensure_loaded()
	GameSettings.apply_display(get_viewport())
	var err := game.open(dir)
	if err != OK:
		status_label.text = "Could not open the game's data files (%s)" % error_string(err)
		return

	audio = RaceAudio.new(game.data)
	add_child(audio)
	effects = RaceEffects.new(GameSettings.effects_quality as RaceEffects.Quality)
	add_child(effects)
	add_child(scatter)
	tracks = game.list_tracks()
	cars = game.list_cars()
	drivers = game.list_drivers()
	for t in tracks:
		track_list.add_item(t.name)
	for c in cars:
		car_list.add_item(c.name)

	var want_track := "desert"
	var want_car := "feral max"
	var want_skin := ""
	race_cam.set_view(GameSettings.camera)
	hud_mode = GameSettings.hud_style
	audio.music_on = GameSettings.race_music
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			want_track = arg.trim_prefix("--track=")
		elif arg.begins_with("--car="):
			want_car = arg.trim_prefix("--car=")
		elif arg.begins_with("--skin="):
			want_skin = arg.trim_prefix("--skin=")
		elif arg.begins_with("--camera="):
			_camera_mode = arg.trim_prefix("--camera=")
			var vi := ["bumper", "low", "chase", "close"].find(_camera_mode)
			if vi >= 0:
				race_cam.set_view(vi)
				_camera_mode = "chase"
		elif arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")
		elif arg.begins_with("--drive="):
			_drive_seconds = float(arg.trim_prefix("--drive="))
		elif arg.begins_with("--steer="):
			_auto_steer = arg.trim_prefix("--steer=")
		elif arg.begins_with("--wait="):
			_wait_seconds = float(arg.trim_prefix("--wait="))
		elif arg.begins_with("--laps="):
			_laps_override = int(arg.trim_prefix("--laps="))
		elif arg.begins_with("--fox="):
			_fox_minutes = float(arg.trim_prefix("--fox="))
		elif arg == "--autopilot":
			_autopilot = true
		elif arg.begins_with("--replay="):
			_replay = RaceReplay.load_file(arg.trim_prefix("--replay="))
		elif arg.begins_with("--difficulty="):
			_difficulty = arg.trim_prefix("--difficulty=").to_lower()
		elif arg.begins_with("--cars="):
			GameSettings.hd_cars = arg.trim_prefix("--cars=").to_lower() != "original"
		elif arg.begins_with("--hud="):
			hud_mode = maxi(["modern", "dash", "off"].find(arg.trim_prefix("--hud=")), 0)
		elif arg.begins_with("--detail="):
			_detail_override = TrackDetail.QUALITY_NAMES.map(func(l: String) -> String: return l.to_lower()) \
				.find(arg.trim_prefix("--detail=").to_lower())
		elif arg.begins_with("--lighting="):
			_lighting_override = GameSettings.LIGHTING.map(func(l: String) -> String: return l.to_lower()) \
				.find(arg.trim_prefix("--lighting=").to_lower())
	if RaceConfig.active:
		_from_menu = true
		want_track = RaceConfig.track_folder
		want_car = RaceConfig.car_name
		want_skin = RaceConfig.skin
		_difficulty = RaceConfig.difficulty
		_laps_override = RaceConfig.laps
		_time_trial = RaceConfig.time_trial
		_championship = RaceConfig.championship
		_fox_minutes = RaceConfig.fox_minutes
		_net = RaceConfig.net and NetLink.n().active
	if _from_menu and _screenshot_path == "":
		_open_loading_screen()
	if _net:
		NetLink.n().state_received.connect(_on_net_state)
		NetLink.n().finished_received.connect(_on_net_finished)
		NetLink.n().fox_received.connect(_on_net_fox)
		NetLink.n().left_race.connect(_on_net_left)
		NetLink.n().ended.connect(_on_net_ended)

	var crud := StrSettings.from_archive(game.store, "data/misc/racecrud.str")
	if crud:
		_ready_at = crud.get_float("on-grid parameters", "ready left start", _ready_at)
		_set_at = crud.get_float("on-grid parameters", "set left start", _set_at)
		_go_at = crud.get_float("on-grid parameters", "go left start", _go_at)
		_go_shown_for = crud.get_float("on-grid parameters", "go left length", _go_shown_for)

	difficulty_list = OptionButton.new()
	for d in RaceLineup.DIFFICULTIES:
		difficulty_list.add_item("Opponents: " + d)
	difficulty_list.select(maxi(0, RaceLineup.DIFFICULTIES.find(_difficulty)))
	difficulty_list.focus_mode = Control.FOCUS_NONE
	difficulty_list.item_selected.connect(func(i: int) -> void:
		_difficulty = RaceLineup.DIFFICULTIES[i]
		_build_grid())
	car_list.get_parent().get_parent().add_child(difficulty_list)
	car_list.get_parent().get_parent().move_child(difficulty_list, car_list.get_parent().get_index() + 1)

	countdown_label = Label.new()
	countdown_label.add_theme_font_size_override("font_size", 96)
	countdown_label.add_theme_color_override("font_outline_color", Color.BLACK)
	countdown_label.add_theme_constant_override("outline_size", 12)
	countdown_label.set_anchors_preset(Control.PRESET_CENTER)
	countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	countdown_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	countdown_label.offset_top = -160
	$UI.add_child(countdown_label)

	# Arrows, Space and the controller drive the car, so the menus must never
	# hold focus (Godot also lets a gamepad move UI focus).
	for c: Control in [track_list, car_list, skin_list, light_button]:
		c.focus_mode = Control.FOCUS_NONE

	race_hud = RaceHud.new()
	$UI.add_child(race_hud)
	$UI.move_child(race_hud, 0)
	modern_hud = ModernHud.new()
	modern_hud.glass = GameSettings.glass
	$UI.add_child(modern_hud)
	$UI.move_child(modern_hud, 0)
	cockpit_hud = CockpitHud.new()
	$UI.add_child(cockpit_hud)
	$UI.move_child(cockpit_hud, 0)
	fox_hud = FoxHud.new()
	fox_hud.visible = false
	$UI.add_child(fox_hud)
	$UI.move_child(fox_hud, 0)
	_fox_marker = Label3D.new()
	_fox_marker.text = "FOX"
	_fox_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_fox_marker.no_depth_test = true
	_fox_marker.fixed_size = true
	_fox_marker.pixel_size = 0.0012
	_fox_marker.font_size = 48
	_fox_marker.outline_size = 12
	_fox_marker.modulate = Color(1.0, 0.55, 0.15)
	_fox_marker.visible = false
	add_child(_fox_marker)
	results = RaceResults.new()
	results.allow_again = not _net
	$UI.add_child(results)
	pause_menu = PauseMenu.new()
	pause_menu.quit_label = "Quit to main menu" if _from_menu else "Quit game"
	pause_menu.keep_running = _net
	var shell := PFArchive.new()
	if shell.open(dir.path_join("gameshell.pf")) == OK:
		pause_menu.set_sounds(ITSSound.load(shell, "data/gameshell/over.its", false),
			ITSSound.load(shell, "data/gameshell/down.its", false))
	pause_menu.restart_requested.connect(func() -> void:
		if player and _net:
			player.recovery.request()
		elif player:
			_reset_player())
	pause_menu.options.on_change = _apply_settings
	lighting.setup($Sun, $WorldEnvironment)
	lighting.get_cars = func() -> Array: return car_nodes
	lighting.get_player = func() -> Node3D: return car_nodes[_player_index] if _player_index < car_nodes.size() else null
	lighting.quality = _lighting_quality()
	lighting.detail = _track_detail()
	add_child(lighting)
	pause_menu.quit_requested.connect(func() -> void:
		if _from_menu:
			_to_menu()
		else:
			get_tree().quit())
	$UI.add_child(pause_menu)

	hud = Label.new()
	hud.add_theme_font_size_override("font_size", 28)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 6)
	hud.anchor_top = 1.0
	hud.anchor_bottom = 1.0
	hud.offset_left = 16
	hud.offset_top = -56
	$UI.add_child(hud)

	car_list.select(maxi(0, _index_of(cars, "name", want_car)))
	_fill_skins(want_skin)
	var ti := _index_of(tracks, "section", RaceConfig.track_section) if _from_menu else -1
	if ti < 0:
		ti = _index_of(tracks, "section", want_track)
	track_list.select(maxi(0, ti if ti >= 0 else _index_of(tracks, "folder", want_track)))
	if _from_menu:
		$UI/Panel.visible = false

	track_list.item_selected.connect(func(_i: int) -> void: _load_track())
	car_list.item_selected.connect(func(_i: int) -> void:
		_fill_skins("")
		_build_grid())
	skin_list.item_selected.connect(func(_i: int) -> void: _build_grid())
	light_button.button_pressed = track_builder.faithful_lighting
	light_button.toggled.connect(_on_lighting_toggled)

	if not tracks.is_empty():
		_load_track()
	if is_instance_valid(_loading):
		# The race waits for the loading screen to go (not a network race:
		# there the host's go signal sets the start).
		if not _net:
			get_tree().paused = true
			_loading.finished.connect(func() -> void:
				if not pause_menu.visible:
					get_tree().paused = false)
		_loading.done()
	if _net:
		NetLink.n().loaded()

	if _screenshot_path != "":
		_take_screenshot_and_quit.call_deferred()


func _open_loading_screen() -> void:
	var folder := RaceConfig.track_folder
	var section := RaceConfig.track_section
	var record := ""
	var table := SaveData.records(game, section)
	if not table.is_empty() and not _fox_minutes > 0.0:
		record = "%s  %s" % [FrontEnd._record_name(table[0]), RaceProgress.time_text(float(table[0].time))]
	var season := PackedStringArray()
	var round := -1
	if _championship:
		var champ := Championship.current()
		if champ:
			for sec in champ.tracks:
				season.append(game.settings.get_folder_name(sec, "base directory"))
			round = champ.races_done
	var solo := _time_trial or _fox_minutes > 0.0 or SOLO_TRACKS.has(section.to_lower().trim_suffix(" parameters"))
	_loading = LoadingScreen.open(self, game.data, folder, "" if solo else _difficulty, record, season, round)
	_loading.progress(0.1)


func _load_step(p: float) -> void:
	if is_instance_valid(_loading):
		_loading.progress(p)


func _index_of(list: Array, key: String, value: String) -> int:
	for i in list.size():
		if String(list[i][key]).to_lower() == value.to_lower():
			return i
	return -1


func _fill_skins(prefer: String) -> void:
	skin_list.clear()
	if car_list.selected < 0:
		return
	var skins := game.list_skins(cars[car_list.selected].folder)
	for s in skins:
		skin_list.add_item(s)
	# The requested paint job, else the first driver's rather than "base".
	var pick := skins.find(prefer.to_lower())
	if pick < 0:
		pick = 0
		for i in skins.size():
			if skins[i] != "base":
				pick = i
				break
	if skin_list.item_count > 0:
		skin_list.select(pick)


func _load_track() -> void:
	var t: Dictionary = tracks[track_list.selected]
	var start := Time.get_ticks_msec()
	if current_track:
		current_track.queue_free()
		current_track = null
	_load_step(0.15)
	current_track = track_builder.build(game.data, t.folder, t.de2)
	_load_step(0.55)
	if current_track == null:
		status_label.text = "Failed to load %s" % t.de2
		return
	add_child(current_track)
	# Static collision used only for the chase camera's line of sight.
	current_track.create_trimesh_collision()
	_load_step(0.65)

	var aabb := current_track.get_aabb()
	camera.far = maxf(aabb.size.length() * 2.0, 1000.0)
	speed = clampf(aabb.size.length() / 40.0, 10.0, 500.0)

	_track_section = t.section
	collision = TrackCollision.new()
	collision.init(DE2Mesh.parse(game.data.read_file("data/tracks/%s/%s" % [t.folder, t.de2])), game.data, t.folder)
	grid = StartGrid.load(game.data, t.folder)
	lap_track = LapTrack.load(game.data, t.folder)
	_finish_cam = game.settings.get_vector3(t.section, "finish camera pos")
	_load_step(0.75)
	lighting.track_folder = t.folder
	lighting.apply(current_track, track_builder.faithful_lighting, t.section)
	_build_grid()
	_load_step(0.95)
	_build_scatter()

	if _camera_mode == "chase":
		race_cam.reset()
	elif _camera_mode.begins_with("tex:"):
		_camera_to_texture(_camera_mode.trim_prefix("tex:"))
	elif _camera_mode.begins_with("line:"):
		_camera_to_line(float(_camera_mode.trim_prefix("line:")))
	elif _camera_mode != "overview" and not grid.is_empty():
		_camera_to_pole(_camera_mode == "grid_high")
	else:
		var center := aabb.get_center()
		camera.position = center + Vector3(0, aabb.size.y * 0.5 + aabb.size.length() * 0.15, aabb.size.z * 0.35)
		camera.look_at(center)
		_sync_angles()

	var tri_count := 0
	for s in current_track.mesh.get_surface_count():
		tri_count += current_track.mesh.surface_get_array_len(s) / 3
	status_label.text = "%s: %d triangles, %d textures, %d cars, loaded in %d ms" % [
		t.name, tri_count, current_track.mesh.get_surface_count(), grid.size(), Time.get_ticks_msec() - start]


func _build_grid() -> void:
	if grid_root:
		grid_root.queue_free()
	grid_root = Node3D.new()
	grid_root.name = "Grid"
	add_child(grid_root)
	if grid.is_empty() or cars.is_empty():
		return

	var player_entry := [cars[car_list.selected], skin_list.get_item_text(skin_list.selected) if skin_list.selected >= 0 else "base"]
	var folder: String = tracks[track_list.selected].folder
	var fox_mode := _fox_minutes > 0.0
	var solo := not fox_mode and (_time_trial or SOLO_TRACKS.has(_track_section.to_lower().trim_suffix(" parameters")))

	# The original's grid: opponents in positions 0-10, you at the back.
	# Each entry: [car dict, paint job, AI slot or -1 for you].
	var lineup: Array = []
	if _net:
		solo = false
		_net_names.clear()
		var me: int = NetLink.n().my_index()
		for k in NetLink.n().grid.size():
			var e: Dictionary = NetLink.n().grid[k]
			var ci := maxi(_index_of(cars, "name", e.car), 0)
			var skin: String = e.skin if game.list_skins(cars[ci].folder).has(String(e.skin)) else "base"
			var slot: int = e.slot if e.id == 0 else (-1 if k == me else -2)
			lineup.append([cars[ci], skin, slot, String(e.skin) if e.skin != "" else _driver_of(cars[ci], skin)])
			_net_names.append(String(e.name))
		if me < 0:
			lineup.append([player_entry[0], player_entry[1], -1, _driver_of(player_entry[0], player_entry[1])])
			_net_names.append(GameSettings.player_name)
	elif not solo:
		for e in RaceLineup.build(game, _difficulty, player_entry[1]):
			if lineup.size() >= grid.size() - 1 or (fox_mode and lineup.size() >= FOX_OPPONENTS) \
					or (_replay and lineup.size() >= _replay.cars - 1):
				break
			var ci := _index_of(cars, "name", e.car)
			if ci >= 0:
				var skin: String = e.character if game.list_skins(cars[ci].folder).has(e.character) else "base"
				lineup.append([cars[ci], skin, e.slot, e.character])
	if not _net:
		_player_index = lineup.size()
		lineup.append([player_entry[0], player_entry[1], -1, _driver_of(player_entry[0], player_entry[1])])

	if world:
		world.clear()
	world = PhysicsWorld.new()
	world.track = collision
	var count := mini(grid.size(), lineup.size())
	var fox_rng := _results_rng
	if _net:
		fox_rng = RandomNumberGenerator.new()
		fox_rng.seed = int(NetLink.n().get_meta("fox_seed", 0))
	fox = FoxHounds.new(count, _fox_minutes * 60.0, fox_rng) if fox_mode else null
	if fox and _net and not NetLink.n().is_host:
		fox.follower = true
	_net_cars.clear()
	_net_sent_finish.clear()
	_fox_was = -1
	if not solo and not fox_mode:
		# Racing line for putting crashed cars back on track facing the right way.
		var line := AIDriverData.load(game.data, folder, _difficulty, 0)
		if line:
			world.line_pos = line.line_pos
			world.line_tangent = line.line_tangent
	player = null
	car_nodes.clear()
	car_drivers.clear()
	car_names.clear()
	var car_folders: Array[String] = []
	var raw := StartGrid.load_raw(game.data, folder)
	for i in mini(grid.size(), lineup.size()):
		var car := car_builder.build(game, lineup[i][0], lineup[i][1])
		if car == null:
			continue
		var setup := VehicleSetup.load(game, lineup[i][0].folder, _track_section)
		var v := PhysicsVehicle.new(setup, collision, raw[i].pos, raw[i].rot, raw[i].suspension)
		if lineup[i][2] == -1:
			player = v
			_player_index = world.vehicles.size()
		elif lineup[i][2] == -2 or (_net and not NetLink.n().is_host):
			_net_cars[world.vehicles.size()] = NetCar.new(v)
		else:
			var brain := AIDriverData.load(game.data, folder, _difficulty, lineup[i][2])
			if brain and fox_mode:
				ChaseDriver.new(brain, v, fox, world.vehicles.size(), lap_track.positions if lap_track else PackedVector3Array())
			elif brain:
				var ai := AIDriver.new(brain, v)
				ai.is_speedway = _track_section.to_lower().begins_with("speedway")
				ai.is_mineshaft = _track_section.to_lower().begins_with("mineshaft")
		world.add(v)
		car_nodes.append(car)
		car_folders.append(lineup[i][0].folder)
		car_drivers.append(lineup[i][3])
		car_names.append(String(lineup[i][0].name).capitalize())
		grid_root.add_child(car)
		_apply_car_pose(world.vehicles.size() - 1)
		car.reset_physics_interpolation()
	_physics_steps = 0
	race_cam.reset()
	audio.setup_race(world.vehicles, car_nodes, car_folders, player, collision.terrains)
	effects.tracks.use_materials(lighting.rut_materials())
	effects.setup(world.vehicles, collision, PartGraph.load_track(game.data, folder), game.data, folder)
	_play_music()
	_player_folder = car_folders[_player_index] if player and _player_index < car_folders.size() else ""
	if player:
		player.engine.automatic = GameSettings.transmission != "manual"
	race = null
	if lap_track and player and not fox_mode:
		race = RaceProgress.new(lap_track, world.vehicles, _player_index,
			_laps_override if _laps_override > 0 else int(game.settings.get_string(_track_section, "num laps", "3")))
	_finish_handled = false
	_final_results.clear()
	results.visible = false
	# Hidden when recording with Movie Maker (tools/video/record_remake.ps1).
	$UI/Panel.visible = not _from_menu and not OS.has_feature("movie")
	race_hud.setup(game, car_drivers[_player_index] if _player_index < car_drivers.size() else "frantic", car_drivers, _track_section)
	race_hud.set_race(player, race)
	var names: Array[String] = []
	for d in car_drivers:
		names.append(d.capitalize())
	fox_hud.setup(fox, world.vehicles, _display_names(), _player_index)
	_fox_marker.visible = fox != null
	var me := _player_index if player else -1
	modern_hud.show_map = not SOLO_TRACKS.has(_track_section.to_lower().trim_suffix(" parameters"))
	var map_brain := AIDriverData.load(game.data, folder, _difficulty, 0)
	modern_hud.setup(player, race, lap_track, names,
		car_folders[me] if me >= 0 and me < car_folders.size() else "",
		car_drivers[me] if me >= 0 and me < car_drivers.size() else "",
		map_brain.line_pos if map_brain else PackedVector3Array())
	cockpit_hud.setup(modern_hud, _player_folder, Color(0.5, 0.52, 0.6) if lighting._info.get("night", false) or lighting._info.get("enclosed", false) else Color.WHITE)
	if _replay:
		_replay.attach(world.vehicles)
	elif _autopilot:
		_give_player_to_ai()
	if _drive_seconds > 0.0:
		world.start_race()


## The driver whose dash and icon go with a car and paint job: the paint
## job's own driver, or for the base paint the first driver of that car.
func _driver_of(car: Dictionary, skin: String) -> String:
	if game.settings.has_section(skin + " parameters"):
		return skin
	for d in drivers:
		if String(d.car).to_lower() == String(car.name).to_lower():
			return String(d.name).to_lower()
	return "frantic"


## The cars and their AI and recovery helpers point at each other, so the
## world has to be cleared for them to be freed when the game closes.
func _exit_tree() -> void:
	race = null
	if race_hud:
		race_hud.set_race(null, null)
	if modern_hud:
		modern_hud.setup(null, null, null, [])
	if world:
		world.clear()
		world = null
	player = null


func _apply_car_pose(i: int) -> void:
	var v := world.vehicles[i]
	var node := car_nodes[i]
	node.transform = v.root_transform()
	for q in 4:
		(node.get_node("Wheel%d" % q) as Node3D).transform = v.wheel_local_transform(q)


func _physics_process(_delta: float) -> void:
	if world == null or player == null:
		return
	if _net and not NetLink.n().go:
		# Everyone loads at their own pace; the lights wait for the host.
		world.step()
		for i in world.vehicles.size():
			_apply_car_pose(i)
		_update_race_camera()
		return
	for i: int in _net_cars:
		(_net_cars[i] as NetCar).apply(world.after_start)
	if _replay and world.race_on:
		_replay.apply(world.after_start)
	var t := _physics_steps / float(PhysicsWorld.STEP_HZ)
	if not world.race_on and t >= _go_at:
		world.start_race()
		if OS.has_feature("movie"):
			print("MOVIE_GO_FRAME=%d" % Engine.get_frames_drawn())   # record_remake.ps1 trims to this
	if world.race_on and $UI/Panel.visible and not _menu_pinned:
		$UI/Panel.visible = false
	if player.ai != null:
		pass   # over the line: the AI drives your car on
	elif pause_menu.visible:
		# A network race carries on under the pause menu: hands off.
		player.throttle = 0.0
		player.brakes = 0.0
		player.hand_brakes = 0.0
		player.steer_left = false
		player.steer_right = false
		player.steer_axis = 0.0
	elif _drive_seconds > 0.0 and not _autopilot:
		player.throttle = 1.0
		var steering := _physics_steps > _drive_seconds * 30.0
		player.steer_left = steering and _auto_steer == "left"
		player.steer_right = steering and _auto_steer == "right"
	else:
		# Keyboard and controller together; whichever is pushed further wins.
		# Keys and buttons are full on; triggers and sticks are analog. A
		# digital steer (key, button, d-pad) uses the physics' own ramp.
		player.throttle = 1.0 if GameSettings.pressed("accelerate") else GameSettings.strength("accelerate")
		player.brakes = 1.0 if GameSettings.pressed("brake") else GameSettings.strength("brake")
		player.hand_brakes = 1.0 if GameSettings.pressed("handbrake") or GameSettings.strength("handbrake") > 0.5 else 0.0
		var dpad := _dpad()
		player.steer_left = GameSettings.pressed("steer_left") or dpad < 0
		player.steer_right = GameSettings.pressed("steer_right") or dpad > 0
		# Physics wants left positive.
		player.steer_axis = 0.0 if player.steer_left or player.steer_right else GameSettings.strength("steer_left") - GameSettings.strength("steer_right")
	world.step()
	_physics_steps += 1
	if _net and world.race_on:
		_net_send()
		_net_report_check()
	if fox and world.race_on:
		_step_fox()
	if race and world.race_on:
		race.step()
		if race.player().lap_completed and player.ai == null:
			_on_player_lap()
		if race.player_finished and not _finish_handled:
			_on_player_finished()
		if _finish_handled and not results.visible and race.race_time - race.player_finished_at > 10.0:
			_show_results()
	audio.countdown(_countdown_stage())
	audio.update()
	for i in world.vehicles.size():
		_apply_car_pose(i)
		if world.vehicles[i].recovery.reset_reason != "":
			car_nodes[i].reset_physics_interpolation()
			if world.vehicles[i] == player:
				race_cam.reset()
				_recovery_note = "Back on track (%s)" % player.recovery.reset_reason
				_recovery_note_until = Time.get_ticks_msec() + 2000
	_update_race_camera()
	effects.step(_cam_cur.origin if _camera_mode == "chase" else camera.global_position)


# --- Controls ---------------------------------------------------------------
# Driving controls come from GameSettings (Options > Controls): one key and
# one controller input per action. The d-pad always steers as well. Fixed:
# Esc / Start pause, Enter / A / B on the results board, F1 F2 F4 M Tab and the
# free camera keys.

## -1 left, 1 right, 0 neither, from any controller's d-pad.
func _dpad() -> int:
	for d in GameSettings._pads():
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_LEFT):
			return -1
		if Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_RIGHT):
			return 1
	return 0


## A bound action's key or button was just pressed. True if handled.
func _on_action_event(event: InputEvent) -> bool:
	if player == null:
		return false
	var chase := _camera_mode == "chase"
	if GameSettings.is_event(event, "gear_up") and (chase or event is InputEventJoypadButton):
		player.gear_up()
	elif GameSettings.is_event(event, "gear_down") and (chase or event is InputEventJoypadButton):
		player.gear_down()
	elif GameSettings.is_event(event, "change_view"):
		_next_view()
	elif GameSettings.is_event(event, "recover"):
		player.recovery.request()
	elif GameSettings.is_event(event, "restart"):
		if _net:
			player.recovery.request()
		else:
			_reset_player()
	else:
		return false
	return true


func _on_pad_button(button: JoyButton) -> void:
	if player == null:
		return
	match button:
		JOY_BUTTON_A:
			if _from_menu and results.visible:
				_to_menu()
			elif _finish_handled:
				_show_results()
		JOY_BUTTON_B:
			if _from_menu and results.visible:
				_to_menu()
		JOY_BUTTON_START:
			if _from_menu and results.visible:
				_to_menu()
			else:
				_open_pause()


## The pause menu, unless the loading screen is still up.
func _open_pause() -> void:
	if not is_instance_valid(_loading):
		pause_menu.open()


## After a change in Options (from the pause menu): show it at once.
func _apply_settings() -> void:
	hud_mode = GameSettings.hud_style
	modern_hud.glass = GameSettings.glass
	effects.quality = GameSettings.effects_quality as RaceEffects.Quality
	audio.music_on = GameSettings.race_music
	_play_music()
	if player and player.ai == null:
		player.engine.automatic = GameSettings.transmission != "manual"
	if lighting.quality != _lighting_quality():
		lighting.set_quality(_lighting_quality())


	if lighting.detail != _track_detail():
		lighting.set_detail(_track_detail())
	effects.tracks.use_materials(lighting.rut_materials())
	scatter.visible = _scatter_wanted()


func _scatter_wanted() -> bool:
	return _track_detail() == TrackDetail.Quality.HIGH and _lighting_quality() != TrackLighting.Quality.CLASSIC \
		and TrackDetail.supported()


func _build_scatter() -> void:
	scatter.visible = _scatter_wanted()
	var folder: String = tracks[track_list.selected].folder
	if not TrackDetail.has_track(folder) or not TrackDetail.supported():
		scatter.build(null, folder, {}, PackedVector3Array())
		return
	var lines := PackedVector3Array()
	for slot in 11:
		var line := AIDriverData.load(game.data, folder, _difficulty, slot)
		if line:
			for i in line.line_pos.size():
				# Points between, so there are no gaps in the line.
				var a := line.line_pos[i]
				var b := line.line_pos[(i + 1) % line.line_pos.size()]
				for k in 4:
					lines.append(Coords.position(a.lerp(b, k / 4.0)))
	scatter.build(current_track, folder, lighting.info(), lines)


func _track_detail() -> TrackDetail.Quality:
	return (_detail_override if _detail_override >= 0 else GameSettings.track_detail) as TrackDetail.Quality


func _lighting_quality() -> int:
	return _lighting_override if _lighting_override >= 0 else TrackLighting.setting_quality()


func _play_music() -> void:
	var own := int(game.settings.get_string(_track_section, "cd track", "0"))
	audio.play_music(game.install_dir, GameSettings.music_track(own))


# --- Network race (scripts/net) -------------------------------------------------

## Every other step (30 a second): this car's state, and the host's AI cars.
func _net_send() -> void:
	var step := world.after_start
	if step % 2 == 0:
		NetLink.n().send_state(_player_index, step, NetCar.pack(player))
		if NetLink.n().is_host:
			var idx := PackedInt32Array()
			var states := []
			for i in world.vehicles.size():
				if i != _player_index and not _net_cars.has(i) and world.vehicles[i].ai != null:
					idx.append(i)
					states.append(NetCar.pack(world.vehicles[i]))
			if not idx.is_empty():
				NetLink.n().send_ai_states(step, idx, states)
	if race:
		# Race times as each car this machine drives crosses the line.
		for i in race.trackers.size():
			if _net_cars.has(i) or _net_sent_finish.has(i) or race.trackers[i].finish_time < 0.0:
				continue
			if i != _player_index and not NetLink.n().is_host:
				continue
			_net_sent_finish[i] = true
			NetLink.n().send_finished(i, race.trackers[i].finish_time, race.trackers[i].best_lap_time)
	if fox and NetLink.n().is_host and (fox.fox != _fox_was or step - _fox_sent_at >= 30 or fox.is_over()):
		_fox_sent_at = step
		NetLink.n().send_fox(fox.to_dict())


## Tests (tests/net_test.gd): with --net-report, once every player's car
## is over the line (or the fox game is won), print what this machine saw
## and quit.
var _report_from := 0


func _net_report_check() -> void:
	if not OS.get_cmdline_user_args().has("--net-report") or not _finish_handled:
		return
	if _report_from == 0:
		_report_from = Time.get_ticks_msec()
	var done := true
	if race:
		for k in NetLink.n().grid.size():
			if NetLink.n().grid[k].id != 0 and race.trackers[k].finish_time < 0.0:
				done = false
	if not done and Time.get_ticks_msec() - _report_from < 120000:
		return
	var cars_seen := []
	for i in world.vehicles.size():
		var t: LapTracker = race.trackers[i] if race else null
		cars_seen.append({"name": _display_names()[i], "remote": _net_cars.has(i), "pos": [world.vehicles[i].pos.x, world.vehicles[i].pos.z],
			"finish": t.finish_time if t else -1.0, "lap": t.lap if t else 0})
	var rep := {"me": _player_index, "host": NetLink.n().is_host, "cars": cars_seen}
	if fox:
		rep.fox = fox.to_dict()
		rep.fox.fox_time = Array(fox.fox_time)
		rep.catches = fox.catches.size()
	print("NETREPORT " + JSON.stringify(rep))
	set_physics_process(false)
	get_tree().create_timer(3.0).timeout.connect(get_tree().quit)


func _on_net_state(index: int, step: int, state: PackedFloat32Array) -> void:
	if _net_cars.has(index) and world:
		(_net_cars[index] as NetCar).push(step, state, world.after_start)


func _on_net_finished(index: int, total: float, best: float) -> void:
	if race == null or index < 0 or index >= race.trackers.size() or index == _player_index:
		return
	race.trackers[index].finish_time = total
	race.trackers[index].total_time = total
	race.trackers[index].best_lap_time = best
	if results.visible and fox == null:
		_final_results = race.results(_results_rng)
		results.show_results(tracks[track_list.selected].name, _final_results, _display_names(),
			car_names, _player_index, race.laps)


func _on_net_fox(state: Dictionary) -> void:
	if fox:
		fox.from_dict(state)


## A player left mid-race: their car is parked out of the way.
func _on_net_left(index: int) -> void:
	if index < 0 or index >= world.vehicles.size() or index == _player_index:
		return
	_net_cars.erase(index)
	var v := world.vehicles[index]
	v.remote = true
	v.pos = Vector3(0, -100000, 0)
	v.cog_global = v.pos
	car_nodes[index].visible = false
	_recovery_note = "%s left the race" % _display_names()[index]
	_recovery_note_until = Time.get_ticks_msec() + 2500


func _on_net_ended(reason: String) -> void:
	_net = false
	_recovery_note = reason
	_recovery_note_until = Time.get_ticks_msec() + 3000
	get_tree().create_timer(3.0).timeout.connect(_to_menu)


# --- Fox and Hounds ------------------------------------------------------------

func _step_fox() -> void:
	var positions: Array[Vector3] = []
	for v in world.vehicles:
		positions.append(v.pos)
	fox.step(positions, 1.0 / PhysicsWorld.STEP_HZ)
	if fox.fox != _fox_was:
		if _fox_was >= 0:
			var who := "You" if fox.fox == _player_index else _display_names()[fox.fox]
			_recovery_note = "%s caught the fox!" % who
			_recovery_note_until = Time.get_ticks_msec() + 2500
		_fox_was = fox.fox
	if fox.is_over() and not _finish_handled:
		_finish_handled = true
		get_tree().create_timer(3.0).timeout.connect(_show_results)


# --- Records (scripts/core/save_data.gd) ---------------------------------------

## Demo, test and screenshot runs leave the player's records alone.
func _keeps_records() -> bool:
	return not _autopilot and _drive_seconds <= 0.0 and _screenshot_path == "" and not _net


func _on_player_lap() -> void:
	var t := race.player()
	if _keeps_records() and SaveData.enter_lap(_track_section, _player_folder, t.last_lap_time):
		race.messages.append("Personal best lap: [%s]" % RaceProgress.time_text(t.last_lap_time))
		SaveData.save()


## As the original: the race's best lap goes in the track's lap records
## (not in a supercar), and the race time against your best.
func _enter_records() -> void:
	if not _keeps_records():
		return
	var t := race.player()
	if SaveData.enter_race(_track_section, race.laps, t.total_time):
		race.messages.append("Best %d-lap race: [%s]" % [race.laps, RaceProgress.time_text(t.total_time)])
	if not _player_folder.to_lower().begins_with("supercar"):
		var driver := car_drivers[_player_index] if _player_index < car_drivers.size() else ""
		var place := SaveData.enter_record(game, _track_section, GameSettings.player_name, driver, t.best_lap_time)
		if place == 0:
			race.messages.append("Track record updated: [%s]" % RaceProgress.time_text(t.best_lap_time))
		elif place > 0:
			race.messages.append("Lap records: %s place" % _ordinal(place + 1))
	SaveData.save()


static func _ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dth" % n
	return "%d%s" % [n, ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]]


func _on_player_finished() -> void:
	_finish_handled = true
	_enter_records()
	_final_results = race.results(_results_rng)
	if _championship:
		_score_championship()
	if player.ai == null:
		_give_player_to_ai()


func _give_player_to_ai() -> void:
	var brain := AIDriverData.load(game.data, tracks[track_list.selected].folder, _difficulty, 0)
	if brain:
		player.throttle = 0.0
		player.brakes = 0.0
		player.hand_brakes = 0.0
		player.steer_left = false
		player.steer_right = false
		player.steer_axis = 0.0
		player.engine.automatic = true
		if fox:
			ChaseDriver.new(brain, player, fox, _player_index, lap_track.positions if lap_track else PackedVector3Array())
			return
		var ai := AIDriver.new(brain, player)
		ai.is_speedway = _track_section.to_lower().begins_with("speedway")
		ai.is_mineshaft = _track_section.to_lower().begins_with("mineshaft")
		ai.reset_state(-1)


## Back to the front end, which opens on the track screen.
func _to_menu() -> void:
	get_tree().paused = false
	if RaceConfig.net:
		NetLink.n().end_race()
		RaceConfig.net = false
		RaceConfig.menu_state = {"mode": "net"}
	get_tree().change_scene_to_file("res://scenes/front_end.tscn")


## Losing the window (alt-tab) pauses a race in progress.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and player and pause_menu and not results.visible and GameSettings.pause_on_focus_loss and not _net and _screenshot_path == "" and not _autopilot:
		_open_pause()


## The finishing order into the championship's points (once per round).
func _score_championship() -> void:
	var champ := Championship.current()
	if champ == null or champ.is_finished() or champ.current_track() != _track_section:
		return
	var order := []
	for e in _final_results:
		order.append({"driver": car_drivers[e.index], "player": e.index == _player_index})
	var before: int = champ.points.get(Championship.PLAYER, 0)
	champ.add_race(game, order, race.player().best_lap_time)
	champ.store()
	race.messages.append("Championship: +%d points" % (int(champ.points.get(Championship.PLAYER, 0)) - before))


func _show_results() -> void:
	if fox and not results.visible:
		var rows := []
		var who := _display_names()
		for e in fox.standings():
			rows.append({"name": who[e.index], "car": car_names[e.index], "seconds": e.seconds, "me": e.index == _player_index})
		results.show_fox(tracks[track_list.selected].name, rows, fox.target_seconds)
		return
	if race == null or results.visible:
		return
	if _final_results.is_empty() or _net:
		_final_results = race.results(_results_rng)
	results.show_results(tracks[track_list.selected].name, _final_results, _display_names(),
		car_names, _player_index, race.laps)


func _display_names() -> Array[String]:
	if _net and _net_names.size() == car_drivers.size():
		return _net_names.duplicate()
	var out: Array[String] = []
	for d in car_drivers:
		out.append(d.capitalize())
	return out


func _gear_name() -> String:
	match player.engine.gear:
		-1: return "R"
		0: return "N"
	return str(player.engine.gear)


func _reset_player() -> void:
	_build_grid()


## 0 before the countdown, then 1 Ready, 2 Set, 3 Go (and after).
func _countdown_stage() -> int:
	var t := _physics_steps / float(PhysicsWorld.STEP_HZ)
	if world.race_on and t < _go_at:
		return 0   # countdown skipped
	if t >= _go_at:
		return 3
	if t >= _set_at:
		return 2
	if t >= _ready_at:
		return 1
	return 0


func _countdown_text() -> String:
	if world == null:
		return ""
	if _net and not NetLink.n().go:
		return "Waiting for the other players"
	var t := _physics_steps / float(PhysicsWorld.STEP_HZ)
	if t < _ready_at or (world.race_on and t < _go_at):
		return ""   # not yet, or the countdown was skipped
	if t < _set_at:
		return "Ready"
	if t < _go_at:
		return "Set"
	if t < _go_at + _go_shown_for:
		return "Go!"
	return ""

func _camera_to_pole(high := false) -> void:
	var t := grid[mini(_player_index, grid.size() - 1)]
	var back := t.basis.z.normalized()  # cars face -Z
	var up := t.basis.y.normalized()
	camera.position = t.origin + (back * 40.0 + up * 70.0 if high else back * 26.0 + up * 9.0)
	camera.look_at(t.origin + up * 2.0, up)
	_sync_angles()


func _sync_angles() -> void:
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	camera.rotation = Vector3(_pitch, _yaw, 0)


## A fixed camera a little above the racing line, for comparison shots.
func _camera_to_line(at: float) -> void:
	$UI.visible = false
	if grid_root:
		grid_root.visible = false
	var line := AIDriverData.load(game.data, tracks[track_list.selected].folder, _difficulty, 0)
	if line == null or line.line_pos.is_empty():
		return
	var i := int(at * line.line_pos.size()) % line.line_pos.size()
	var pos := Coords.position(line.line_pos[i])
	camera.position = pos + Vector3.UP * 9.0
	camera.look_at(camera.position + Coords.position(line.line_tangent[i]).normalized() * 10.0 + Vector3.DOWN * 2.0)
	_sync_angles()


## A fixed camera facing the biggest triangle with this texture.
func _camera_to_texture(tex_name: String) -> void:
	$UI.visible = false
	if grid_root:
		grid_root.visible = false
	for s in current_track.mesh.get_surface_count():
		if not current_track.mesh.surface_get_name(s).match(tex_name):
			continue
		var v: PackedVector3Array = current_track.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		var best := 0.0
		for t in range(0, v.size() - 2, 3):
			var cr := (v[t + 2] - v[t]).cross(v[t + 1] - v[t])
			if cr.length() > best:
				best = cr.length()
				var mid := (v[t] + v[t + 1] + v[t + 2]) / 3.0
				camera.position = mid + cr.normalized() * sqrt(best) * 1.1 + Vector3.UP * 2.0
				camera.look_at(mid)
		_sync_angles()
		return


func _on_lighting_toggled(on: bool) -> void:
	track_builder.faithful_lighting = on
	if track_list.selected >= 0:
		_load_track()


func _unhandled_input(event: InputEvent) -> void:
	if _on_action_event(event):
		return
	if event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			_on_pad_button(jb.button_index)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed else Input.MOUSE_MODE_VISIBLE
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			speed *= 1.2
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			speed /= 1.2
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * LOOK_SENSITIVITY
		_pitch = clampf(_pitch - mm.relative.y * LOOK_SENSITIVITY, -1.55, 1.55)
		camera.rotation = Vector3(_pitch, _yaw, 0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_L:
				light_button.button_pressed = not light_button.button_pressed
			KEY_C:
				if not grid.is_empty():
					_camera_mode = "free"
					_camera_to_pole()
			KEY_F:
				_camera_mode = "free" if _camera_mode == "chase" else "chase"
				race_cam.reset()
				if _camera_mode == "free":
					_sync_angles()
					car_nodes[_player_index].visible = true
			KEY_M:
				audio.toggle_music()
				GameSettings.race_music = audio.music_on
				GameSettings.save()
			KEY_TAB:
				$UI/Panel.visible = not $UI/Panel.visible
				_menu_pinned = $UI/Panel.visible
			KEY_F1:
				hud_mode = (hud_mode + 1) % HUD_MODES.size()
				GameSettings.hud_style = hud_mode
				GameSettings.save()
				_recovery_note = HUD_MODES[hud_mode]
				_recovery_note_until = Time.get_ticks_msec() + 1200
			KEY_F2:
				modern_hud.glass = not modern_hud.glass
				GameSettings.glass = modern_hud.glass
				GameSettings.save()
				_recovery_note = "HUD: see-through" if modern_hud.glass else "HUD: solid"
				_recovery_note_until = Time.get_ticks_msec() + 1200
			KEY_F4:
				GameSettings.mirror = not GameSettings.mirror
				GameSettings.save()
			KEY_ENTER, KEY_KP_ENTER:
				if _from_menu and results.visible:
					_to_menu()
				elif _finish_handled:
					_show_results()
			KEY_ESCAPE:
				if _from_menu and results.visible:
					_to_menu()
				else:
					_open_pause()


func _process(delta: float) -> void:
	if fox and fox.fox >= 0 and fox.fox < car_nodes.size():
		_fox_marker.global_position = car_nodes[fox.fox].global_position + Vector3.UP * 3.0
		_fox_marker.visible = not fox.is_over()
	if player:
		var bumper := _camera_mode == "chase" and race_cam.view == RaceCamera.View.BUMPER
		var cockpit := _in_cockpit()
		cockpit_hud.visible = cockpit
		race_hud.dash_visible = hud_mode == 1 or (hud_mode == 0 and bumper and not cockpit)
		modern_hud.visible = hud_mode == 0 and not bumper
		hud.visible = false
		hud.text = "%3d   gear %s   %4.0f rpm      %s" % [roundi(player.speedometer()), _gear_name(), player.engine.rpm,
			RaceCamera.VIEW_NAMES[race_cam.view] if _camera_mode == "chase" else "Free camera"]
		countdown_label.text = _countdown_text()
		if Time.get_ticks_msec() < _recovery_note_until:
			countdown_label.text = _recovery_note
	if _camera_mode == "chase" and not car_nodes.is_empty():
		_update_chase_camera(delta)
		return
	var dir := Vector3.ZERO
	dir.z -= Input.get_action_strength("move_forward")
	dir.z += Input.get_action_strength("move_back")
	dir.x -= Input.get_action_strength("move_left")
	dir.x += Input.get_action_strength("move_right")
	dir.y += Input.get_action_strength("move_up")
	dir.y -= Input.get_action_strength("move_down")
	if dir != Vector3.ZERO:
		var mult := 4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
		camera.translate(dir.normalized() * speed * mult * delta)


## In the in-car view with the modern HUD, sitting in a car that has a
## cockpit (and not watching from the finish camera).
func _in_cockpit() -> bool:
	return hud_mode == 0 and _camera_mode == "chase" and race_cam.view == RaceCamera.View.BUMPER \
		and cockpit_hud.available() and not (_finish_handled and _finish_cam != Vector3.ZERO)


## Where the rear-view mirror looks from: up by the roof, half way to the
## tail. It starts at the tail (the camera's near plane), so that a car
## alongside you stays out of it.
func _mirror_spot() -> Transform3D:
	var car: Node3D = car_nodes[_player_index]
	if not car.has_meta("tail"):
		var end := Vector3.ZERO
		for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
			end = end.max((car.global_transform.affine_inverse() * m.global_transform * m.get_aabb()).end)
		car.set_meta("tail", end)
		print_verbose("Mirror: %s, car's end at %s" % [_player_folder, end])
	var corner: Vector3 = car.get_meta("tail")
	cockpit_hud.mirror.near = corner.z * 0.5
	return car.global_transform.translated_local(Vector3(0.0, corner.y * 0.9, corner.z * 0.5))


func _next_view() -> void:
	if _camera_mode == "chase":
		race_cam.next_view()
		GameSettings.camera = race_cam.view
		GameSettings.save()
	_camera_mode = "chase"


## Runs at the physics rate, like the original's camera.
func _update_race_camera() -> void:
	if race_cam.raycast.is_null():
		race_cam.raycast = _ray_lh
	var was_snapped := race_cam._switched
	race_cam.update(player)
	_cam_prev = _cam_cur
	_cam_cur = Transform3D(Coords.basis_from_axes(race_cam.rot_x, race_cam.rot_y, race_cam.rot_z),
		Coords.position(race_cam.pos))
	if was_snapped:
		_cam_prev = _cam_cur
	# In the bumper view you sit inside the car, so it is hidden.
	car_nodes[_player_index].visible = race_cam.view != RaceCamera.View.BUMPER or _camera_mode != "chase"


## Ray against the track in the game's space; returns the hit or null.
func _ray_lh(a: Vector3, b: Vector3) -> Variant:
	var q := PhysicsRayQueryParameters3D.create(Coords.position(a), Coords.position(b))
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	return Coords.position(hit.position)


func _update_chase_camera(_delta: float) -> void:
	if _finish_handled and _finish_cam != Vector3.ZERO:
		# Over the line: the track's finish camera watches your car.
		camera.position = Coords.position(_finish_cam)
		camera.look_at(car_nodes[_player_index].global_position + Vector3.UP * 2.0)
		car_nodes[_player_index].visible = true
		return
	var f := Engine.get_physics_interpolation_fraction()
	camera.transform = _cam_prev.interpolate_with(_cam_cur, f)
	if _in_cockpit():
		# Tipped down so the road shows above the dashboard.
		camera.rotate_object_local(Vector3.RIGHT, -deg_to_rad(cockpit_hud.pitch()))
		cockpit_hud.mirror.look(_mirror_spot(), camera, $WorldEnvironment.environment)
	car_nodes[_player_index].visible = race_cam.view != RaceCamera.View.BUMPER


func _take_screenshot_and_quit() -> void:
	for i in 10:
		await get_tree().process_frame
	if _drive_seconds > 0.0:
		await get_tree().create_timer(_drive_seconds).timeout
	if _wait_seconds > 0.0:
		await get_tree().create_timer(_wait_seconds).timeout
	# The GPU's time for a frame, averaged over half a second.
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var ms := 0.0
	for i in 34:
		await RenderingServer.frame_post_draw
		if i >= 4:
			ms += RenderingServer.viewport_get_measured_render_time_gpu(rid) / 30.0
	print("GPU %.2f ms a frame, physics %.2f ms" % [ms, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	if OS.get_cmdline_user_args().has("--look-back"):
		_camera_mode = "free"
		get_tree().paused = true
		$UI.visible = false
		var car := car_nodes[_player_index]
		camera.global_position = car.global_position - car.global_basis.z * 6.0 + Vector3.UP * 13.0
		camera.look_at(car.global_position + car.global_basis.z * 45.0)
		effects.puffs.visible = false
		for i in 5:
			await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_screenshot_path)
	print("Saved screenshot to ", _screenshot_path)
	get_tree().quit()
