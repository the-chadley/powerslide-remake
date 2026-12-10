extends SceneTree
## Plain pictures of an original car for the image stage, plus its sizes.
##   godot --path <remake> --script refviews.gd -- --car=pickup --skin=punch --out=<folder>
## front/left/rear/top are flat (orthographic) at one shared scale, so they can
## be painted back onto a model exactly; front34/rear34 have perspective.
## car.json gets the car's bounds, wheel centres and radii (Godot axes).
var a := {"car": "pickup", "skin": "base", "out": "."}

func _initialize() -> void:
	for s in OS.get_cmdline_user_args():
		if s.begins_with("--") and s.contains("="):
			a[s.trim_prefix("--").get_slice("=", 0)] = s.get_slice("=", 1)
	_run.call_deferred()

func _run() -> void:
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("No Powerslide install"); quit(1); return
	var car := {}
	for c in game.list_cars():
		if c.folder == a.car:
			car = c
			break
	if car.is_empty():
		printerr("No car called ", a.car); quit(1); return
	root.size = Vector2i(1024, 1024)
	var w := Node3D.new(); root.add_child(w)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.8, 0.8, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.7
	w.add_child(env)
	for r: Vector3 in [Vector3(-50, 35, 0), Vector3(-30, 200, 0)]:
		var l := DirectionalLight3D.new(); l.rotation_degrees = r; l.light_energy = 0.6; w.add_child(l)
	var node := CarBuilder.new().build(game, car, a.skin)
	w.add_child(node)
	var box := AABB(); var first := true
	var info := {"wheels": [], "radii": Array(game.car_params(car.folder).get_floats("", "wheel radii"))}
	for m in node.get_children():
		var b: AABB = m.transform * m.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
		if String(m.name).begins_with("Wheel"):
			info.wheels.append([m.position.x, m.position.y, m.position.z])
		else:
			info.body = [b.position.x, b.position.y, b.position.z, b.size.x, b.size.y, b.size.z]
	info.box = [box.position.x, box.position.y, box.position.z, box.size.x, box.size.y, box.size.z]
	var mid := box.get_center(); var span: float = maxf(box.size.x, maxf(box.size.y, box.size.z)) * 1.14
	info.view_span = span
	var f := FileAccess.open(String(a.out) + "/car.json", FileAccess.WRITE); f.store_string(JSON.stringify(info, "\t")); f.close()
	var cam := Camera3D.new(); w.add_child(cam)
	# camera direction, orthographic?
	var views := {"front": [Vector3(0, 0, -1), true], "left": [Vector3(-1, 0, 0), true], "rear": [Vector3(0, 0, 1), true], "top": [Vector3(0, 1, 0), true],
		"front34": [Vector3(-0.75, 0.42, -1), false], "rear34": [Vector3(-0.6, 0.6, 1), false]}
	for v: String in views:
		var d: Vector3 = views[v][0].normalized()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL if views[v][1] else Camera3D.PROJECTION_PERSPECTIVE
		cam.size = span; cam.fov = 25; cam.near = 0.5; cam.far = 400
		cam.position = mid + d * (100.0 if views[v][1] else span * 2.3)
		cam.look_at(mid, Vector3(1, 0, 0) if v == "top" else Vector3.UP)
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_png(String(a.out) + "/" + v + ".png")
	quit()
