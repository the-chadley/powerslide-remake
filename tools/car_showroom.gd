extends SceneTree
## Renders one car, Classic and Enhanced side by side, from four angles, for
## comparing the two (not part of the game).
##   godot --path . --script res://tools/car_showroom.gd -- --car=pickup --skin=punch --out=/tmp/pickup
## Writes <out>_<view>.png. Needs a window (not --headless).

var _args := {"car": "pickup", "skin": "base", "out": "user://showroom"}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			_args[a.trim_prefix("--").get_slice("=", 0)] = a.get_slice("=", 1)
	_run.call_deferred()


func _run() -> void:
	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) != OK:
		printerr("No Powerslide install")
		quit(1)
		return
	var car: Dictionary = {}
	for c in game.list_cars():
		if c.folder == _args.car or c.name == _args.car:
			car = c
			break
	root.size = Vector2i(1600, 800)
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment.ssao_enabled = true
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	(floor_mesh.mesh as PlaneMesh).size = Vector2(200, 200)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.45, 0.42, 0.38)
	floor_mesh.material_override = fm
	world.add_child(floor_mesh)

	var classic := CarBuilder.new()
	var enhanced := CarBuilder.new()
	enhanced.enhance = true
	var params := game.car_params(car.folder)
	var cog := params.get_vector3("", "centre of gravity")
	var front := params.get_vector3("", "wheelbase front")
	var radii := params.get_floats("", "wheel radii")
	var lift := -(front.y - cog.y) + radii[0]   # wheels on the floor
	for i in 2:
		var node := (classic if i == 0 else enhanced).build(game, car, _args.skin)
		node.position = Vector3(-7.5 if i == 0 else 7.5, lift, 0)
		if _args.get("only", "") != ("classic" if i == 0 else "enhanced") and _args.has("only"):
			node.visible = false
		world.add_child(node)
	var cam := Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	var views := {"front34": Vector3(14, 9, -30), "rear34": Vector3(-14, 11, 30), "front": Vector3(0, 6, -40), "top": Vector3(0, 40, -12)}
	for v: String in views:
		cam.position = views[v]
		cam.look_at(Vector3(0, 2, 0))
		for f in 4:
			await process_frame
		var img := root.get_texture().get_image()
		img.save_png(String(_args.out) + "_" + v + ".png")
		print("Saved ", String(_args.out) + "_" + v + ".png")
	quit()
