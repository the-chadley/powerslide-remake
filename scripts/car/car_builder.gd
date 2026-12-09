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
## With enhance on (Options > Display > Car models: Enhanced), the same
## original meshes and paint jobs are drawn through CarEnhancer: smoothed
## normals, upscaled textures and modern materials. The node layout (Body,
## Wheel0..Wheel3) is the same either way.
##
## Rebuilt cars: in Enhanced, a car with res://assets/cars/<folder>/<folder>.glb
## (an original model made for the remake, see tools/blender/) is drawn from
## it instead: its "Body", "WheelFront" and "WheelRear" meshes, placed and
## sized from the player's params.str so it drives exactly like the original.
## Materials named "Paint" and "Accent" take each driver's colours from
## skins.json beside the .glb.

const BODY_PART := 4
## Mesh part for each wheel, in physics order: rear right, rear left,
## front right, front left. Nodes are named Wheel0..Wheel3 in this order.
const WHEEL_PARTS := [3, 2, 1, 0]
const HD_ROOT := "res://assets/cars"

## Draw the cars through CarEnhancer.
var enhance := false

var _mesh_cache: Dictionary = {}
var _texture_cache: Dictionary = {}
var _material_cache: Dictionary = {}
var _hd_cache: Dictionary = {}


## car: an entry from GameData.list_cars(). skin: a driver folder or "base".
## Returns a Node3D whose origin is the car's reference point, facing -Z.
func build(game: GameData, car: Dictionary, skin: String) -> Node3D:
	var hd := get_hd(car.folder) if enhance else {}
	var meshes := {}
	if hd.is_empty():
		meshes = _get_enhanced_meshes(game, car) if enhance else _get_meshes(game, car)
		if meshes.is_empty():
			return null
	var params := game.car_params(car.folder)

	var root := Node3D.new()
	root.name = "%s (%s)" % [car.name, skin]
	if not hd.is_empty():
		root.set_meta("hd", true)

	var mat: Material = null
	if hd.is_empty():
		mat = _make_enhanced_material(game, car, skin) if enhance else _make_material(game, car, skin)

	var cog := Vector3.ZERO
	var front := Vector3.ZERO
	var back := Vector3.ZERO
	if params:
		cog = params.get_vector3("", "centre of gravity")
		front = params.get_vector3("", "wheelbase front")
		back = params.get_vector3("", "wheelbase back")

	# Resting layout: the body mesh is centred on the centre of gravity, the
	# wheel positions are given relative to it.
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.position = Coords.position(-cog)
	root.add_child(body)
	if hd.is_empty():
		body.mesh = meshes[BODY_PART]
		body.material_override = mat
	else:
		body.mesh = hd.body
		_paint(body, hd, skin)

	var offsets := [back, Vector3(-back.x, back.y, back.z), front, Vector3(-front.x, front.y, front.z)]
	var radii := params.get_floats("", "wheel radii") if params else PackedFloat64Array()
	for i in 4:
		var wheel := MeshInstance3D.new()
		wheel.name = "Wheel%d" % i
		wheel.position = Coords.position(offsets[i] - cog)
		root.add_child(wheel)
		if hd.is_empty():
			wheel.mesh = meshes[WHEEL_PARTS[i]]
			wheel.material_override = mat
		else:
			# The wheel node stays the contact point the physics and effects
			# use; the model hangs under it, turned round for the left side
			# and scaled to the radius in params.str.
			var front_wheel := i >= 2
			var m: Mesh = hd.front if front_wheel else hd.rear
			var model := MeshInstance3D.new()
			model.name = "Model"
			model.mesh = m
			var r := m.get_aabb().size.y * 0.5
			var want := r
			if radii.size() >= 2:
				want = radii[0] if front_wheel else radii[1]
			var b := Basis.IDENTITY.scaled(Vector3.ONE * (want / r if r > 0.0 else 1.0))
			if i % 2 == 1:
				b = Basis(Vector3.UP, PI) * b
			model.transform = Transform3D(b, Vector3.ZERO)
			_paint(model, hd, skin)
			wheel.add_child(model)
	return root


## The rebuilt model for a car folder as {"body", "front", "rear": Mesh,
## "skins": Dictionary}, or {} if there is none.
func get_hd(folder: String) -> Dictionary:
	var key := folder.to_lower()
	if _hd_cache.has(key):
		return _hd_cache[key]
	var out := {}
	var path := "%s/%s/%s.glb" % [HD_ROOT, key, key]
	if ResourceLoader.exists(path):
		var scene := load(path) as PackedScene
		var inst := scene.instantiate() if scene else null
		if inst:
			var body := _find_mesh(inst, "Body")
			var front := _find_mesh(inst, "WheelFront")
			var rear := _find_mesh(inst, "WheelRear")
			if body and front and rear:
				out = {"body": body, "front": front, "rear": rear, "skins": _load_skins(path.get_base_dir())}
			else:
				push_error("%s needs Body, WheelFront and WheelRear meshes" % path)
			inst.free()
	_hd_cache[key] = out
	return out


static func _find_mesh(root: Node, node_name: String) -> Mesh:
	var n := root.find_child(node_name, true, false)
	if n is MeshInstance3D:
		return (n as MeshInstance3D).mesh
	if n:
		for c in n.get_children():
			if c is MeshInstance3D:
				return (c as MeshInstance3D).mesh
	return null


static func _load_skins(dir: String) -> Dictionary:
	var path := dir.path_join("skins.json")
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


## Gives the "Paint" and "Accent" surfaces the driver's colours.
func _paint(mi: MeshInstance3D, hd: Dictionary, skin: String) -> void:
	var skins: Dictionary = hd.skins
	var colours: Variant = skins.get(skin.to_lower(), skins.get("default", null))
	if not colours is Dictionary:
		return
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if src == null:
			continue
		var slot := src.resource_name.to_lower()
		if not (colours as Dictionary).has(slot):
			continue
		var key := "%s|%s|%s" % [mi.mesh.get_rid().get_id(), s, colours[slot]]
		var mat: BaseMaterial3D = _material_cache.get(key)
		if mat == null:
			mat = src.duplicate() as BaseMaterial3D
			mat.albedo_color = Color.html(String(colours[slot]))
			_material_cache[key] = mat
		mi.set_surface_override_material(s, mat)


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


func _get_enhanced_meshes(game: GameData, car: Dictionary) -> Dictionary:
	var key: String = "enhanced:" + car.folder + "/" + car.de2
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var src := _get_meshes(game, car)
	var out := {}
	for k: int in src:
		out[k] = CarEnhancer.refine_mesh(src[k])
	_mesh_cache[key] = out
	return out


func _make_enhanced_material(game: GameData, car: Dictionary, skin: String) -> Material:
	var key := "%s/%s" % [car.folder, skin]
	if _material_cache.has(key):
		return _material_cache[key]
	var used_skin := skin
	var img := TexImage.load_from_archive(game.data, "data/cars/%s/textures/default/%s" % [car.folder, skin],
		String(car.texture).to_lower())
	if img == null:
		used_skin = "base"
		img = TexImage.load_from_archive(game.data, "data/cars/%s/textures/default/base" % car.folder,
			String(car.texture).to_lower())
	var mat: Material
	if img:
		mat = CarEnhancer.material(CarEnhancer.enhance_texture(img, "%s_%s" % [car.folder, used_skin]))
	else:
		mat = _make_material(game, car, skin)
	_material_cache[key] = mat
	return mat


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
