class_name CarEnhancer
extends RefCounted
## Enhanced cars: the original car's own shape, from the player's install,
## drawn with modern shading. Nothing derived from the original files is
## stored in the project; everything here is made at load time on the
## player's machine.
##
##   * Mesh: the original triangles with normals smoothed across edges flatter
##     than SMOOTH_ANGLE, so curved panels shade smoothly and hard creases
##     stay sharp.
##   * Paint: the driver's 256x256 texture upscaled 4x. With Real-ESRGAN
##     (realesrgan-ncnn-vulkan, BSD licence) installed this is an AI upscale,
##     run once per paint job and kept in user://hd_cars on this machine;
##     without it, a Lanczos upscale with sharpening is made at load time.
##     Real-ESRGAN is looked for at [video] upscaler in settings.cfg, on PATH,
##     then in user://tools/realesrgan/.
##   * Relief: a normal map worked out from the texture's brightness, so
##     panel lines, rivets and grilles catch the light.
##   * Material (car_paint.gdshader): roughness and metal read from the
##     texture (bright, grey areas shine like bare metal, dark grime is
##     matt), a clear coat, and fine procedural scratches and flakes.

const SMOOTH_ANGLE := 50.0
const UPSCALE := 4
const CACHE := "user://hd_cars"
const UPSCALER_MODEL := "realesrgan-x4plus"

static var _upscaler := "?"
static var _thread: Thread
static var _mutex := Mutex.new()

static var _shader: Shader
static var _detail: Texture2D
static var _grain: Texture2D


## A copy of mesh with smoothed normals (non-indexed triangle surfaces).
static func smooth_mesh(mesh: ArrayMesh, angle_deg := SMOOTH_ANGLE) -> ArrayMesh:
	var out := ArrayMesh.new()
	var cos_limit := cos(deg_to_rad(angle_deg))
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := idx.size() if idx.size() > 0 else verts.size()
		# Face normal of every triangle, and which triangles touch each place.
		var corner_pos := PackedVector3Array()
		corner_pos.resize(count)
		for c in count:
			corner_pos[c] = verts[idx[c] if idx.size() > 0 else c]
		var face_n := PackedVector3Array()
		face_n.resize(count / 3)
		for t in count / 3:
			var a := corner_pos[t * 3]
			var b := corner_pos[t * 3 + 1]
			var c2 := corner_pos[t * 3 + 2]
			# Weighted by area: a cross product's length is twice the area.
			face_n[t] = (c2 - a).cross(b - a)
		var at := {}
		for c in count:
			var key := (corner_pos[c] * 1000.0).round()
			if not at.has(key):
				at[key] = PackedInt32Array()
			(at[key] as PackedInt32Array).append(c / 3)
		var normals := PackedVector3Array()
		normals.resize(count)
		for c in count:
			var own := face_n[c / 3].normalized()
			var sum := Vector3.ZERO
			for t: int in at[(corner_pos[c] * 1000.0).round()]:
				var n := face_n[t]
				if n.normalized().dot(own) >= cos_limit:
					sum += n
			normals[c] = sum.normalized() if sum.length() > 0.0 else own
		# Rebuild as a plain triangle list with the new normals.
		var new_arrays := []
		new_arrays.resize(Mesh.ARRAY_MAX)
		new_arrays[Mesh.ARRAY_VERTEX] = corner_pos
		new_arrays[Mesh.ARRAY_NORMAL] = normals
		for slot in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
			var src = arrays[slot]
			if src == null:
				continue
			if idx.size() == 0:
				new_arrays[slot] = src
			else:
				var dst = src.duplicate()
				dst.resize(count)
				for c in count:
					dst[c] = src[idx[c]]
				new_arrays[slot] = dst
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arrays)
		var st := SurfaceTool.new()
		st.create_from(out, out.get_surface_count() - 1)
		st.generate_tangents()
		var tangent_mesh := st.commit()
		out.clear_surfaces()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tangent_mesh.surface_get_arrays(0))
	return out


## {"albedo", "normal"}: Texture2Ds made from an original car texture.
## cache_name names the AI-upscaled copy kept in CACHE (e.g. "pickup_punch").
static func enhance_texture(img: Image, cache_name := "") -> Dictionary:
	var albedo := _ai_upscale(img, cache_name) if cache_name != "" else null
	if albedo == null:
		albedo = _plain_upscale(img)
	albedo.generate_mipmaps()

	var height := albedo.duplicate() as Image
	height.clear_mipmaps()
	height.convert(Image.FORMAT_L8)
	height.convert(Image.FORMAT_RGBA8)
	height.bump_map_to_normal_map(6.0)
	height.generate_mipmaps()
	return {"albedo": ImageTexture.create_from_image(albedo), "normal": ImageTexture.create_from_image(height)}


static func _plain_upscale(img: Image) -> Image:
	var src := img.duplicate() as Image
	src.clear_mipmaps()
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width() * UPSCALE
	var h := src.get_height() * UPSCALE
	# Soften the 16-bit banding a little before the upscale.
	var out := src.duplicate() as Image
	out.resize(src.get_width() * 2, src.get_height() * 2, Image.INTERPOLATE_CUBIC)
	out.resize(w, h, Image.INTERPOLATE_LANCZOS)
	_sharpen(out, src, w, h)
	return out


## The AI-upscaled copy from CACHE. With wait, it is made now if it isn't
## there yet. null if there is none.
static func _ai_upscale(img: Image, cache_name: String, wait := false) -> Image:
	var dir := ProjectSettings.globalize_path(CACHE)
	var done := dir.path_join(cache_name + "_x4.png")
	if FileAccess.file_exists(done):
		var cached := Image.load_from_file(done)
		if cached:
			cached.convert(Image.FORMAT_RGBA8)
			return cached
	var exe := upscaler()
	if exe == "" or not wait:
		# Loading a race never runs the upscaler (prepare_all does, in the
		# background); a paint job not done yet gets the plain upscale.
		return null
	_mutex.lock()
	if FileAccess.file_exists(done):
		_mutex.unlock()
		return _ai_upscale(img, cache_name)
	DirAccess.make_dir_recursive_absolute(dir)
	var src_path := dir.path_join(cache_name + "_src.png")
	var src := img.duplicate() as Image
	src.clear_mipmaps()
	src.convert(Image.FORMAT_RGB8)
	src.save_png(src_path)
	var tmp := dir.path_join(cache_name + "_x4.tmp.png")
	var models := exe.get_base_dir().path_join("models")
	var output := []
	var code := OS.execute(exe, ["-i", src_path, "-o", tmp, "-n", UPSCALER_MODEL, "-m", models], output, true)
	DirAccess.remove_absolute(src_path)
	if code != 0 or not FileAccess.file_exists(tmp):
		_mutex.unlock()
		push_warning("Real-ESRGAN failed on %s: %s" % [cache_name, "".join(output).strip_edges()])
		return null
	DirAccess.rename_absolute(tmp, done)
	_mutex.unlock()
	var up := Image.load_from_file(done)
	if up:
		up.convert(Image.FORMAT_RGBA8)
	return up


## AI-upscales every car's paint jobs in the background (once; later runs
## find them in CACHE), so races don't wait for it. Does nothing without
## the upscaler.
static func prepare_all() -> void:
	if upscaler() == "" or (_thread != null and _thread.is_alive()):
		return
	var dir := GameInstall.find_install_dir()
	if dir == "":
		return
	if _thread != null:
		_thread.wait_to_finish()
	_thread = Thread.new()
	_thread.start(func() -> void:
		var game := GameData.new()
		if game.open(dir) != OK:
			return
		for car: Dictionary in game.list_cars():
			for skin in game.list_skins(car.folder):
				var name := "%s_%s" % [car.folder, skin]
				if FileAccess.file_exists(ProjectSettings.globalize_path(CACHE).path_join(name + "_x4.png")):
					continue
				var img := TexImage.load_from_archive(game.data,
					"data/cars/%s/textures/default/%s" % [car.folder, skin], String(car.texture).to_lower())
				if img:
					_ai_upscale(img, name, true))


## Wait for the background upscaling (at exit).
static func finish() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## Path to realesrgan-ncnn-vulkan, or "" if it isn't installed.
static func upscaler() -> String:
	if _upscaler != "?":
		return _upscaler
	_upscaler = ""
	GameSettings.ensure_loaded()
	var name := "realesrgan-ncnn-vulkan" + (".exe" if OS.get_name() == "Windows" else "")
	var candidates: Array[String] = []
	if GameSettings.upscaler_path != "":
		candidates.append(GameSettings.upscaler_path)
	for p in OS.get_environment("PATH").split(";" if OS.get_name() == "Windows" else ":", false):
		candidates.append(p.path_join(name))
	candidates.append(ProjectSettings.globalize_path("user://tools/realesrgan").path_join(name))
	for c in candidates:
		if FileAccess.file_exists(c):
			_upscaler = c
			break
	return _upscaler


## Unsharp mask: adds back detail lost to the smoothing, using a blurred copy
## (a down-and-up resize is a cheap blur).
static func _sharpen(img: Image, small: Image, w: int, h: int) -> void:
	var blur := small.duplicate() as Image
	blur.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var data := img.get_data()
	var bd := blur.get_data()
	for i in data.size():
		if i % 4 == 3:
			continue
		data[i] = clampi(int(data[i] + (data[i] - bd[i]) * 0.6), 0, 255)
	img.set_data(w, h, false, Image.FORMAT_RGBA8, data)


static func material(maps: Dictionary) -> ShaderMaterial:
	if _shader == null:
		_shader = load("res://scripts/car/car_paint.gdshader")
	if _detail == null:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.08
		noise.fractal_octaves = 3
		var nt := NoiseTexture2D.new()
		nt.width = 512
		nt.height = 512
		nt.seamless = true
		nt.as_normal_map = true
		nt.bump_strength = 4.0
		nt.noise = noise
		_detail = nt
	if _grain == null:
		var gn := FastNoiseLite.new()
		gn.frequency = 0.15
		gn.fractal_octaves = 4
		var gt := NoiseTexture2D.new()
		gt.width = 512
		gt.height = 512
		gt.seamless = true
		gt.noise = gn
		_grain = gt
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("albedo_tex", maps.albedo)
	mat.set_shader_parameter("normal_tex", maps.normal)
	mat.set_shader_parameter("detail_normal", _detail)
	mat.set_shader_parameter("grain_tex", _grain)
	return mat
