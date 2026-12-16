class_name CarBuilder
extends RefCounted
## Builds a car from the player's install: body and four wheels from the car's
## .de2, paint job from textures/default/<driver>/, wheel positions from the
## car's params.str.
##
## Car .de2 files hold 5 logical parts (each with LODs). Following
## dm999/powerslideremake (MIT): part 4 is the body and parts 0-3 the wheels.
## Wheel positions come from "wheelbase front/back" minus "centre of gravity",
## mirrored in X for the other side. Front wheels use the first "wheel radii"
## value, rear wheels the second.
##
## With the Cars option on HD, a car that has a rebuilt model (HdCars) is drawn
## with that instead, on the same nodes, so it drives exactly the same.

const BODY_PART := 4
## Mesh part for each wheel, in physics order: rear right, rear left,
## front right, front left. Nodes are named Wheel0..Wheel3 in this order.
const WHEEL_PARTS := [3, 2, 1, 0]

var _mesh_cache: Dictionary = {}
var _texture_cache: Dictionary = {}


## car: an entry from GameData.list_cars(). skin: a driver folder or "base".
## Returns a Node3D whose origin is the car's reference point, facing -Z.
func build(game: GameData, car: Dictionary, skin: String) -> Node3D:
	GameSettings.ensure_loaded()
	var hd := HdCars.get_car(car.folder) if GameSettings.hd_cars else {}
	if not hd.is_empty():
		return _build_hd(game, car, skin, hd)
	var meshes := _get_meshes(game, car)
	if meshes.is_empty():
		return null
	var params := game.car_params(car.folder)

	var root := Node3D.new()
	root.name = "%s (%s)" % [car.name, skin]

	var mat := _make_material(game, car, skin)

	# Resting layout: the body mesh is centred on the centre of gravity.
	var layout := _layout(params)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = meshes[BODY_PART]
	body.material_override = mat
	body.position = Coords.position(-layout.cog)
	root.add_child(body)

	for i in 4:
		var wheel := MeshInstance3D.new()
		wheel.name = "Wheel%d" % i
		wheel.mesh = meshes[WHEEL_PARTS[i]]
		wheel.material_override = mat
		wheel.position = layout.wheels[i]
		root.add_child(wheel)
	return root


## Same nodes as build(), drawn with the rebuilt model. Its body is made in
## the car node's own space; each wheel hangs under its Wheel node, which
## the physics moves, turned round on the left side.
func _build_hd(game: GameData, car: Dictionary, skin: String, hd: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "%s (%s)" % [car.name, skin]
	root.set_meta("hd", true)
	var layout := _layout(game.car_params(car.folder))
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = hd.body
	_set_skin(body, HdCars.get_skin(car.folder, skin, "Body"))
	root.add_child(body)
	_shadow_only(body, hd.body_shadow)
	for i in 4:
		var wheel := Node3D.new()
		wheel.name = "Wheel%d" % i
		wheel.position = layout.wheels[i]
		root.add_child(wheel)
		var model := MeshInstance3D.new()
		model.name = "Model"
		model.mesh = hd.front if i >= 2 else hd.rear
		if i % 2 == 1:
			model.basis = Basis(Vector3.UP, PI)
		_set_skin(model, HdCars.get_skin(car.folder, skin, "WheelFront" if i >= 2 else "WheelRear"))
		wheel.add_child(model)
		_shadow_only(model, hd.front_shadow if i >= 2 else hd.rear_shadow)
	return root


## The model stops casting its shadow; a simple copy beside it casts it.
func _shadow_only(model: MeshInstance3D, shadow: Mesh) -> void:
	if shadow == null:
		return
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var caster := MeshInstance3D.new()
	caster.name = "Shadow"
	caster.mesh = shadow
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	caster.transform = model.transform
	model.get_parent().add_child(caster)


func _set_skin(mi: MeshInstance3D, tex: Texture2D) -> void:
	if tex == null:
		return
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, HdCars.repaint(mi.mesh.surface_get_material(s) as ShaderMaterial, tex))


## {"cog": game units, "wheels": the four wheel centres in Godot space}.
func _layout(params: StrSettings) -> Dictionary:
	var cog := Vector3.ZERO
	var front := Vector3.ZERO
	var back := Vector3.ZERO
	if params:
		cog = params.get_vector3("", "centre of gravity")
		front = params.get_vector3("", "wheelbase front")
		back = params.get_vector3("", "wheelbase back")

	# The wheel positions are given relative to the centre of gravity.
	var wheels: Array[Vector3] = []
	for w: Vector3 in [back, Vector3(-back.x, back.y, back.z), front, Vector3(-front.x, front.y, front.z)]:
		wheels.append(Coords.position(w - cog))
	return {"cog": cog, "wheels": wheels}


func _get_meshes(game: GameData, car: Dictionary) -> Dictionary:
	var key: String = car.folder + "/" + car.de2
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var de2 := DE2Mesh.parse(game.data.read_file("data/cars/%s/%s" % [car.folder, car.de2]))
	var out := {}
	if de2 != null and de2.highest_lod_parts.size() >= 5:
		for logical in 5:
			out[logical] = TrackBuilder.build_mesh(de2, PackedInt32Array([de2.highest_lod_parts[logical]]))
	else:
		push_error("Could not read car mesh " + key)
	_mesh_cache[key] = out
	return out


func _make_material(game: GameData, car: Dictionary, skin: String) -> StandardMaterial3D:
	# Car meshes carry per-corner bytes in their vertex colour slot that are
	# not usable colours, so they are ignored and the scene lights the car.
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.roughness = 0.45
	mat.metallic_specular = 0.6
	var tex := _load_skin(game, car, skin)
	if tex:
		mat.albedo_texture = tex
	else:
		mat.albedo_color = Color(1, 0, 1)
	return mat


func _load_skin(game: GameData, car: Dictionary, skin: String) -> Texture2D:
	var folder := "data/cars/%s/textures/default/%s" % [car.folder, skin]
	var key := folder + "/" + String(car.texture)
	if _texture_cache.has(key):
		return _texture_cache[key]
	var img := TexImage.load_from_archive(game.data, folder, String(car.texture).to_lower())
	if img == null:
		img = TexImage.load_from_archive(game.data, "data/cars/%s/textures/default/base" % car.folder, String(car.texture).to_lower())
	var tex: Texture2D = null
	if img:
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	_texture_cache[key] = tex
	return tex
