extends Node3D
## Simple track viewer: pick a track, fly around it.
##
## Controls: hold right mouse to look, WASD to move, Q/E down/up,
## Shift faster, mouse wheel changes speed, L toggles lighting mode.
##
## Command line (after "--"):
##   --track=<folder>        open this track, e.g. --track=desert
##   --screenshot=<png path> save a screenshot after loading, then quit
##   --powerslide-dir=<path> game install folder

const LOOK_SENSITIVITY := 0.003

var archive := PFArchive.new()
var builder := TrackBuilder.new()
var tracks: Array = []
var current_track: MeshInstance3D
var speed := 40.0
var _yaw := 0.0
var _pitch := 0.0
var _screenshot_path := ""

@onready var camera: Camera3D = $Camera3D
@onready var track_list: OptionButton = %TrackList
@onready var status_label: Label = %Status
@onready var light_button: CheckButton = %FaithfulLighting


func _ready() -> void:
	var dir := GameInstall.find_install_dir()
	if dir == "":
		status_label.text = "Powerslide install not found. Run with -- --powerslide-dir=<folder> or set POWERSLIDE_DIR."
		return
	var err := archive.open(dir.path_join("data.pf"))
	if err != OK:
		status_label.text = "Could not open data.pf (%s)" % error_string(err)
		return

	tracks = TrackBuilder.list_tracks(archive)
	for t in tracks:
		track_list.add_item("%s / %s" % [t.folder, t.de2])
	track_list.item_selected.connect(_load_track_index)
	light_button.button_pressed = builder.faithful_lighting
	light_button.toggled.connect(_on_lighting_toggled)

	var wanted := "desert"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--track="):
			wanted = arg.trim_prefix("--track=")
		elif arg.begins_with("--screenshot="):
			_screenshot_path = arg.trim_prefix("--screenshot=")

	var idx := 0
	for i in tracks.size():
		if tracks[i].folder == wanted:
			idx = i
			break
	if not tracks.is_empty():
		track_list.select(idx)
		_load_track_index(idx)

	if _screenshot_path != "":
		_take_screenshot_and_quit.call_deferred()


func _load_track_index(i: int) -> void:
	var t: Dictionary = tracks[i]
	var start := Time.get_ticks_msec()
	if current_track:
		current_track.queue_free()
		current_track = null
	current_track = builder.build(archive, t.folder, t.de2)
	if current_track == null:
		status_label.text = "Failed to load %s" % t.de2
		return
	add_child(current_track)

	var aabb := current_track.get_aabb()
	var center := aabb.get_center()
	camera.position = center + Vector3(0, aabb.size.y * 0.5 + aabb.size.length() * 0.15, aabb.size.z * 0.35)
	camera.look_at(center)
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	camera.far = maxf(aabb.size.length() * 2.0, 1000.0)
	speed = clampf(aabb.size.length() / 40.0, 10.0, 500.0)

	var tri_count := 0
	for s in current_track.mesh.get_surface_count():
		tri_count += current_track.mesh.surface_get_array_len(s) / 3
	status_label.text = "%s: %d triangles, %d textures, loaded in %d ms" % [
		t.de2, tri_count, current_track.mesh.get_surface_count(), Time.get_ticks_msec() - start]


func _on_lighting_toggled(on: bool) -> void:
	builder.faithful_lighting = on
	var i := track_list.selected
	if i >= 0:
		_load_track_index(i)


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
		if (event as InputEventKey).physical_keycode == KEY_L:
			light_button.button_pressed = not light_button.button_pressed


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
