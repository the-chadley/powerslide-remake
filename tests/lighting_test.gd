extends SceneTree
## Headless check of TrackLighting's reading of the original's baked light:
## on a made-up track lit by a known sun it must find that sun's direction,
## colour and strength and the ambient, a flat track must fall back to the
## default sun, and the quality setting must default by renderer. With a
## Powerslide install it also reads every real track and prints what it
## found (sun direction and elevation, energies, contrast, night), which is
## what to look at when a track's lighting looks wrong.
## Run: godot --headless --path . --script res://tests/lighting_test.gd

var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


## A ball of faces, each lit as the original lit: ambient + sun * max(n.s, 0).
func _lit_ball(to_sun: Vector3, amb: float, sun: float, tint: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 3000:
		var n := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 1), rng.randf_range(-1, 1)).normalized()
		var t1 := n.cross(Vector3(0.3, 0.1, 0.9)).normalized()
		var t2 := n.cross(t1)
		var lin := amb + sun * maxf(n.dot(to_sun), 0.0)
		var c := Color(lin * tint.r, lin * tint.g, lin * tint.b).linear_to_srgb()
		for v: Vector3 in [n * 50.0, n * 50.0 + t2, n * 50.0 + t1]:
			st.set_color(c)
			st.add_vertex(v)
	return st.commit()


func _run() -> void:
	var to_sun := Vector3(0.6, 0.6, -0.5).normalized()
	var info := TrackLighting.analyse(_lit_ball(to_sun, 0.15, 0.6, Color(1.0, 0.9, 0.8)))
	_check(info.sun_dir.dot(to_sun) > 0.995, "finds the baked sun's direction (%s)" % info.sun_dir)
	_check(absf(info.sun_color.g - 0.9) < 0.02 and absf(info.sun_color.b - 0.8) < 0.02, "and its colour (%s)" % info.sun_color)
	_check(absf(info.sun_energy - 0.6 * TrackLighting.CAR_LIGHT_SCALE) < 0.05, "and its strength (%.2f)" % info.sun_energy)
	_check(absf(info.contrast - 0.8) < 0.03, "sun against ambient (%.2f)" % info.contrast)
	_check(info.face_light.size() == 3000 and Array(info.face_light).min() > 0.95, "every face reads as in the open")
	_check(info.night > 0.99, "a sunny track isn't night")

	var dim := TrackLighting.analyse(_lit_ball(to_sun, 0.02, 0.06, Color(0.7, 0.8, 1.0)))
	_check(dim.night < 0.1, "a dim track reads as night (%.2f)" % dim.night)

	# Flat ground only: the sun's direction can't be read.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector3 in [Vector3(0, 0, 0), Vector3(100, 0, 100), Vector3(100, 0, 0)]:
		st.set_color(Color(0.8, 0.8, 0.8))
		st.add_vertex(v)
	var flat := TrackLighting.analyse(st.commit())
	_check(flat.sun_dir.dot(TrackLighting.DEFAULT_SUN.normalized()) > 0.99, "a flat track keeps the default sun")
	_check(flat.sun_energy > 0.3 and flat.ambient_energy > 0.1, "and a daylight split of sun and ambient")

	_check(TrackLighting.setting_quality() >= 0, "a lighting quality is chosen")

	var game := GameData.new()
	if game.open(GameInstall.find_install_dir()) == OK:
		var builder := TrackBuilder.new()
		for t: Dictionary in game.list_tracks():
			var mi := builder.build(game.data, t.folder, t.de2)
			if mi == null:
				continue
			var i := TrackLighting.analyse(mi.mesh)
			_check(not i.is_empty(), "%-12s sun %s (%2.0f deg up), sun %.2f, ambient %.2f, contrast %.2f, day %.2f" % [
				t.folder, i.sun_dir, rad_to_deg(asin(i.sun_dir.y)), i.sun_energy, i.ambient_energy, i.contrast, i.night])
			mi.free()
	else:
		print("(no Powerslide install: skipped the real tracks)")
	print("%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
