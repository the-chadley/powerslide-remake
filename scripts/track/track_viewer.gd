extends Node3D
## Track and car viewer: pick a track, see the full 12-car starting grid, and
## fly around it. The front car uses the car and paint job picked in the UI;
## the rest of the grid uses the game's drivers and their own paint jobs.
##
## Controls: hold right mouse to look, WASD to move, Q/E down/up,
## Shift faster, mouse wheel changes speed, L toggles lighting mode,
## C returns the camera to the front car.
##
## Command line (after "--"):
##   --track=<folder>        open this track, e.g. --track=desert
##   --car=<car name>        front car, e.g. --car=mustang
##   --skin=<driver>         its paint job, e.g. --skin=pablo
##   --camera=<grid|high|overview>  starting camera
##   --screenshot=<png path> save a screenshot after loading, then quit
##   --powerslide-dir=<path> game install folder

const LOOK_SENSITIVITY := 0.003

var game := GameData.new()
var track_builder := TrackBuilder.new()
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
var _camera_mode := "grid"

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
	var err := game.open(dir)
	if err != OK:
		status_label.text = "Could not open the game's data files (%s)" % error_string(err)
		return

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
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			want_track = arg.trim_prefix("--track=")
		elif arg.begins_with("--car="):
			want_car = arg.trim_prefix("--car=")
		elif arg.begins_with("--skin="):
			want_skin = arg.trim_prefix("--skin=")
		elif arg.begins_with("--camera="):
			_camera_mode = arg.trim_prefix("--camera=")
		elif arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")

	car_list.select(maxi(0, _index_of(cars, "name", want_car)))
	_fill_skins(want_skin)
	track_list.select(maxi(0, _index_of(tracks, "folder", want_track)))

	track_list.item_selected.connect(func(_i: int) -> void: _load_track())
	car_list.item_selected.connect(func(_i: int) -> void:
		_fill_skins("")
		_build_grid())
	skin_list.item_selected.connect(func(_i: int) -> void: _build_grid())
	light_button.button_pressed = track_builder.faithful_lighting
	light_button.toggled.connect(_on_lighting_toggled)

	if not tracks.is_empty():
		_load_track()

	if _screenshot_path != "":
		_take_screenshot_and_quit.call_deferred()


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
	current_track = track_builder.build(game.data, t.folder, t.de2)
	if current_track == null:
		status_label.text = "Failed to load %s" % t.de2
		return
	add_child(current_track)

	var aabb := current_track.get_aabb()
	camera.far = maxf(aabb.size.length() * 2.0, 1000.0)
	speed = clampf(aabb.size.length() / 40.0, 10.0, 500.0)

	grid = StartGrid.load(game.data, t.folder)
	_build_grid()

	if _camera_mode != "overview" and not grid.is_empty():
		_camera_to_pole(_camera_mode == "high")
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

	# Slot 0: the car picked in the UI. Other slots: the game's drivers in order.
	var lineup: Array = []
	lineup.append([cars[car_list.selected], skin_list.get_item_text(skin_list.selected) if skin_list.selected >= 0 else "base"])
	for d in drivers:
		if lineup.size() >= grid.size():
			break
		var ci := _index_of(cars, "name", d.car)
		if ci >= 0 and game.list_skins(cars[ci].folder).has(String(d.name).to_lower()):
			lineup.append([cars[ci], String(d.name).to_lower()])

	for i in mini(grid.size(), lineup.size()):
		var car := car_builder.build(game, lineup[i][0], lineup[i][1])
		if car == null:
			continue
		car.transform = grid[i]
		grid_root.add_child(car)


func _camera_to_pole(high := false) -> void:
	var t := grid[0]
	var back := t.basis.z.normalized()  # cars face -Z
	var up := t.basis.y.normalized()
	camera.position = t.origin + (back * 40.0 + up * 70.0 if high else back * 26.0 + up * 9.0)
	camera.look_at(t.origin + up * 2.0, up)
	_sync_angles()


func _sync_angles() -> void:
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	camera.rotation = Vector3(_pitch, _yaw, 0)


func _on_lighting_toggled(on: bool) -> void:
	track_builder.faithful_lighting = on
	if track_list.selected >= 0:
		_load_track()


func _unhandled_input(event: InputEvent) -> void:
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
					_camera_to_pole()


func _process(delta: float) -> void:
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


func _take_screenshot_and_quit() -> void:
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_screenshot_path)
	print("Saved screenshot to ", _screenshot_path)
	get_tree().quit()
