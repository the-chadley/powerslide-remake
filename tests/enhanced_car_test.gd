extends SceneTree
## Enhanced cars: every car builds with the same node layout and wheel places
## as the original, with smoothed meshes and the enhanced material.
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


func _check(ok: bool, what: String) -> void:
	if not ok:
		printerr("FAIL: " + what)
		failures += 1
