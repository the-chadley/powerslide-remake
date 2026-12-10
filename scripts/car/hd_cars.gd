class_name HdCars
extends RefCounted
## Rebuilt car models, read from a local hd_cars folder (beside project.godot,
## or beside the game's executable). A car without one is drawn with its
## original model.
##
##   hd_cars/<car>/<car>.glb                        Body, WheelFront, WheelRear
##   hd_cars/<car>/skins/<driver>_<part>.jpg        that driver's paint job
##
## The files are read as they are, without Godot's importer: the folder holds
## a .gdignore so the editor leaves it alone.

## The track's dirt on every HD car: its colour, and how much (0 to 1).
static var dirt_color := Color(0.35, 0.27, 0.2)
static var dirt_amount := 0.0

static var _shader: Shader
static var _materials: Array[WeakRef] = []
static var _cars := {}
static var _skins := {}


static func folder() -> String:
	for dir: String in [ProjectSettings.globalize_path("res://hd_cars"), OS.get_executable_path().get_base_dir().path_join("hd_cars"),
			OS.get_executable_path().get_base_dir().path_join("../../../hd_cars").simplify_path()]:  # beside a Mac .app
		if DirAccess.dir_exists_absolute(dir):
			return dir
	return ""


## {"body", "front", "rear": Mesh} for a car folder, or {} if there's no model.
static func get_car(car: String) -> Dictionary:
	var key := car.to_lower()
	if _cars.has(key):
		return _cars[key]
	var out := {}
	var path := folder().path_join(key).path_join(key + ".glb")
	if folder() != "" and FileAccess.file_exists(path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) == OK:
			var scene := doc.generate_scene(state)
			var body := _mesh(scene, "Body")
			var front := _mesh(scene, "WheelFront")
			var rear := _mesh(scene, "WheelRear")
			if body and front and rear:
				out = {"body": body, "front": front, "rear": rear}
			scene.free()
		if out.is_empty():
			push_warning("Could not read the HD model " + path)
	_cars[key] = out
	return out


## A driver's own paint for one part of a car, or null to keep the model's.
static func get_skin(car: String, driver: String, part: String) -> Texture2D:
	var key := "%s/skins/%s_%s.jpg" % [car.to_lower(), driver.to_lower(), part]
	if _skins.has(key):
		return _skins[key]
	var tex: Texture2D = null
	var path := folder().path_join(key)
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_skins[key] = tex
	return tex


## Sets the dirt the cars pick up, from a track's ground colour.
static func set_dirt(ground: Color, amount: float) -> void:
	# Dark or night ground would read as soot and white as fog: keep the hue,
	# hold the brightness.
	var c := ground
	c.v = clampf(c.v, 0.22, 0.45)
	c.s *= 0.85
	dirt_color = c
	dirt_amount = amount
	var live: Array[WeakRef] = []
	for ref in _materials:
		var mat := ref.get_ref() as ShaderMaterial
		if mat:
			_dirty(mat)
			live.append(ref)
	_materials = live


## A copy of a car material with another paint texture.
static func repaint(mat: ShaderMaterial, tex: Texture2D) -> ShaderMaterial:
	var own := mat.duplicate() as ShaderMaterial
	own.set_shader_parameter("albedo_tex", tex)
	_materials.append(weakref(own))
	_dirty(own)
	return own


static func _dirty(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("dirt_color", dirt_color)
	mat.set_shader_parameter("dirt_amount", dirt_amount)


static func _car_material(src: BaseMaterial3D, wheel: bool) -> ShaderMaterial:
	if _shader == null:
		_shader = load("res://scripts/car/hd_car.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	mat.set_shader_parameter("orm_tex", src.roughness_texture)
	mat.set_shader_parameter("normal_tex", src.normal_texture)
	mat.set_shader_parameter("wheel", wheel)
	_materials.append(weakref(mat))
	_dirty(mat)
	return mat


static func _mesh(scene: Node, part: String) -> Mesh:
	if scene == null:
		return null
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.name == part:
			for s in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(s) as BaseMaterial3D
				if mat:
					mi.mesh.surface_set_material(s, _car_material(mat, part != "Body"))
			return mi.mesh
	return null
