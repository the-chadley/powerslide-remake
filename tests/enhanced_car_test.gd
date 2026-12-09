extends SceneTree
## Enhanced cars: every car builds with the same node layout and wheel places
## as the original, with smoothed meshes and the enhanced material. Cars with
## a rebuilt model (assets/cars/<folder>/<folder>.glb) keep the original's
## layout, size and wheel radius and take the driver's colours.
##   godot --headless --path . --script res://tests/enhanced_car_test.gd

var failures := 0


func _init() -> void:
	var dir := GameInstall.find_install_dir()
	var game := GameData.new()
	if dir == "" or game.open(dir) != OK:
		printerr("FAIL: no Powerslide install found")
		quit(1)
		return
	var enhanced := CarBuilder.new()
	enhanced.enhance = true
	var classic := CarBuilder.new()
	for car in game.list_cars():
		var skins := game.list_skins(car.folder)
		var start := Time.get_ticks_msec()
		for skin in skins:
			var a := enhanced.build(game, car, skin)
			var b := classic.build(game, car, skin)
			_check(a != null and b != null, "%s %s builds" % [car.name, skin])
			if a == null or b == null:
				continue
			if a.has_meta("hd"):
				_check_hd(car, a, b)
				a.free()
				b.free()
				continue
			for n in ["Body", "Wheel0", "Wheel1", "Wheel2", "Wheel3"]:
				var na := a.get_node_or_null(n) as MeshInstance3D
				var nb := b.get_node_or_null(n) as MeshInstance3D
				_check(na != null and nb != null, "%s: node %s" % [car.name, n])
				if na == null or nb == null:
					continue
				_check(na.position.is_equal_approx(nb.position), "%s: %s at the original's place" % [car.name, n])
				var ea := na.mesh.get_aabb()
				var eb := nb.mesh.get_aabb()
				_check((ea.position - eb.position).length() < 0.35 and (ea.end - eb.end).length() < 0.35,
					"%s: %s keeps the original's size (%s vs %s)" % [car.name, n, ea, eb])
				_check(na.mesh.get_faces().size() > nb.mesh.get_faces().size() * 20, "%s: %s is refined" % [car.name, n])
				_check(na.material_override is ShaderMaterial, "%s: %s has the enhanced material" % [car.name, n])
			a.free()
			b.free()
		print("%-10s %d paint jobs enhanced in %d ms" % [car.name, skins.size(), Time.get_ticks_msec() - start])
	print("Upscaler: %s" % (CarEnhancer.upscaler() if CarEnhancer.upscaler() != "" else "none (plain upscale)"))
	print("FAILURES: ", failures)
	quit(1 if failures else 0)


func _check_hd(car: Dictionary, a: Node3D, b: Node3D) -> void:
	for n in ["Body", "Wheel0", "Wheel1", "Wheel2", "Wheel3"]:
		var na := a.get_node_or_null(n) as MeshInstance3D
		var nb := b.get_node_or_null(n) as MeshInstance3D
		_check(na != null and nb != null, "%s: node %s" % [car.name, n])
		if na == null or nb == null:
			return
		_check(na.position.is_equal_approx(nb.position), "%s: %s at the original's place" % [car.name, n])
	var body := a.get_node("Body") as MeshInstance3D
	var ea := body.mesh.get_aabb()
	var eb := (b.get_node("Body") as MeshInstance3D).mesh.get_aabb()
	for k in 3:
		_check(absf(ea.size[k] - eb.size[k]) < eb.size[k] * 0.15,
			"%s: rebuilt body within 15%% of the original's size (%s vs %s)" % [car.name, ea.size, eb.size])
	_check(body.mesh.get_faces().size() / 3 > 20000, "%s: rebuilt body is detailed" % car.name)
	var painted := false
	for s in body.mesh.get_surface_count():
		if body.get_surface_override_material(s) != null:
			painted = true
	_check(painted, "%s: rebuilt body takes the driver's colours" % car.name)
	for i in 4:
		var w := a.get_node("Wheel%d" % i)
		var model := w.get_node_or_null("Model") as MeshInstance3D
		_check(model != null, "%s: Wheel%d has a model" % [car.name, i])
		if model == null:
			continue
		var orig := (b.get_node("Wheel%d" % i) as MeshInstance3D).mesh.get_aabb()
		var dia := model.mesh.get_aabb().size.y * model.transform.basis.get_scale().y
		_check(absf(dia - orig.size.y) < orig.size.y * 0.1,
			"%s: Wheel%d keeps the original's diameter (%.2f vs %.2f)" % [car.name, i, dia, orig.size.y])


func _check(ok: bool, what: String) -> void:
	if not ok:
		printerr("FAIL: " + what)
		failures += 1
