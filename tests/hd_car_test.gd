extends SceneTree
## HD cars: every car with an HD model builds with the same node layout and
## wheel places as the original, takes each driver's paint, and the Classic
## setting brings back the original.
##   godot --headless --path . --script res://tests/hd_car_test.gd

var failures := 0


func _init() -> void:
	var dir := GameInstall.find_install_dir()
	if dir == "":
		printerr("FAIL: no Powerslide install found")
		quit(1)
		return
	var game := GameData.new()
	if game.open(dir) != OK:
		printerr("FAIL: open game data")
		quit(1)
		return
	var builder := CarBuilder.new()
	var hd_count := 0
	for car in game.list_cars():
		var hd := builder.get_hd(car.folder)
		if hd.is_empty():
			continue
		hd_count += 1
		for skin in game.list_skins(car.folder):
			builder.use_hd = true
			var a := builder.build(game, car, skin)
			builder.use_hd = false
			var b := builder.build(game, car, skin)
			_check(a != null and b != null, "%s %s builds" % [car.name, skin])
			if a == null or b == null:
				continue
			_check(a.get_meta("hd", false) and not b.get_meta("hd", false), "%s: HD and Classic differ" % car.name)
			for n in ["Body", "Wheel0", "Wheel1", "Wheel2", "Wheel3"]:
				var na := a.get_node_or_null(n) as Node3D
				var nb := b.get_node_or_null(n) as Node3D
				_check(na != null and nb != null, "%s: node %s" % [car.name, n])
				if na and nb:
					_check(na.position.is_equal_approx(nb.position), "%s: %s at the original's place" % [car.name, n])
			var body := a.get_node("Body") as MeshInstance3D
			var painted := false
			for s in body.mesh.get_surface_count():
				var m := body.mesh.surface_get_material(s)
				if m and m.resource_name.to_lower() == "paint":
					painted = body.get_surface_override_material(s) != null
			_check(painted, "%s %s: paint applied" % [car.name, skin])
			# Wheels: the model's radius matches params.str.
			var radii := game.car_params(car.folder).get_floats("", "wheel radii")
			for i in 4:
				var model := a.get_node("Wheel%d/Model" % i) as MeshInstance3D
				var r := model.mesh.get_aabb().size.y * 0.5 * model.transform.basis.get_scale().y
				var want: float = radii[0] if i >= 2 else radii[1]
				_check(absf(r - want) < 0.01, "%s: wheel %d radius %.3f (want %.3f)" % [car.name, i, r, want])
			print("%-10s %-8s HD ok: body %d surfaces" % [car.name, skin, body.mesh.get_surface_count()])
			a.free()
			b.free()
	_check(hd_count > 0, "at least one HD car")
	print("HD cars: %d. FAILURES: %d" % [hd_count, failures])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		printerr("FAIL: " + what)
		failures += 1
