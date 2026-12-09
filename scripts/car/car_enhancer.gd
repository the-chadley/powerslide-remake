class_name CarEnhancer
extends RefCounted
## Enhanced cars: the original car's own shape, from the player's install,
## drawn with modern shading. Nothing derived from the original files is
## stored in the project; everything here is made at load time on the
## player's machine.
##
##   * Mesh: each original triangle becomes a curved patch (PN triangles,
##     split TESSELLATION times along each edge, so 36 triangles for one).
##     Edges flatter than SMOOTH_ANGLE curve to follow the surface, so
##     curved panels, arches and wheels round out; sharper edges stay
##     straight creases. The original corners never move, and neighbouring
##     patches share their edges exactly, so there are no gaps. Normals are
##     then smoothed the same way.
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
const TESSELLATION := 6
const UPSCALE := 4
const CACHE := "user://hd_cars"
const UPSCALER_MODEL := "realesrgan-x4plus"

static var _upscaler := "?"
static var _thread: Thread
static var _mutex := Mutex.new()

static var _shader: Shader
static var _detail: Texture2D
static var _grain: Texture2D


## A curved, finer copy of mesh (see the header), with smoothed normals.
static func refine_mesh(mesh: ArrayMesh, level := TESSELLATION, angle_deg := SMOOTH_ANGLE) -> ArrayMesh:
	var flat := ArrayMesh.new()
	var cos_limit := cos(deg_to_rad(angle_deg))
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var uvs_in: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var count := idx.size() if idx.size() > 0 else verts.size()
		var pos := PackedVector3Array()
		var uv := PackedVector2Array()
		pos.resize(count)
		uv.resize(count)
		for c in count:
			var vi := idx[c] if idx.size() > 0 else c
			pos[c] = verts[vi]
			uv[c] = uvs_in[vi] if vi < uvs_in.size() else Vector2.ZERO
		var tris := count / 3
		var face_n := PackedVector3Array()
		face_n.resize(tris)
		for t in tris:
			face_n[t] = (pos[t * 3 + 2] - pos[t * 3]).cross(pos[t * 3 + 1] - pos[t * 3]).normalized()
		# Smoothed normal at each corner, over the faces near its own angle.
		var at := {}
		for c in count:
			var key := _key(pos[c])
			if not at.has(key):
				at[key] = []
			(at[key] as Array).append(c / 3)
		var corner_n := PackedVector3Array()
		corner_n.resize(count)
		for c in count:
			var own := face_n[c / 3]
			var sum := Vector3.ZERO
			for t: int in at[_key(pos[c])]:
				if face_n[t].dot(own) >= cos_limit:
					sum += face_n[t]
			corner_n[c] = sum.normalized() if sum.length() > 0.0 else own
		# Each edge's two inner control points, agreed by both its triangles.
		var edges := {}
		for t in tris:
			for e in 3:
				var a := t * 3 + e
				var b := t * 3 + (e + 1) % 3
				var k := _edge_key(pos[a], pos[b])
				if not edges.has(k):
					edges[k] = []
				(edges[k] as Array).append([a, b, t])
		var ctrl := {}
		for k: String in edges:
			var list: Array = edges[k]
			var a: int = list[0][0]
			var b: int = list[0][1]
			var pa := pos[a]
			var pb := pos[b]
			var curved := list.size() == 2 and face_n[list[0][2]].dot(face_n[list[1][2]]) >= cos_limit
			var na := corner_n[a]
			var nb := corner_n[b]
			if curved:
				# The other triangle's corners for the same two places.
				var o: Array = list[1]
				var oa: int = o[0] if pos[o[0]].is_equal_approx(pa) else o[1]
				var ob: int = o[1] if oa == o[0] else o[0]
				na = (na + corner_n[oa]).normalized()
				nb = (nb + corner_n[ob]).normalized()
			var near_a := (2.0 * pa + pb) / 3.0
			var near_b := (pa + 2.0 * pb) / 3.0
			if curved:
				near_a -= (pb - pa).dot(na) * na / 3.0
				near_b -= (pa - pb).dot(nb) * nb / 3.0
			ctrl[k] = [pa, near_a, near_b]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for t in tris:
			var p := [pos[t * 3], pos[t * 3 + 1], pos[t * 3 + 2]]
			var q := [uv[t * 3], uv[t * 3 + 1], uv[t * 3 + 2]]
			var b := {}   # control point "ijk" (i+j+k = 3) -> position
			b["300"] = p[0]
			b["030"] = p[1]
			b["003"] = p[2]
			for e in 3:
				var i0 := e
				var i1 := (e + 1) % 3
				var cp: Array = ctrl[_edge_key(p[i0], p[i1])]
				var c0: Vector3 = cp[1] if (cp[0] as Vector3).is_equal_approx(p[i0]) else cp[2]
				var c1: Vector3 = cp[2] if (cp[0] as Vector3).is_equal_approx(p[i0]) else cp[1]
				b[_ijk(i0, 2, i1, 1)] = c0
				b[_ijk(i0, 1, i1, 2)] = c1
			var e_avg: Vector3 = (b["210"] + b["120"] + b["021"] + b["012"] + b["102"] + b["201"]) / 6.0
			var v_avg: Vector3 = (p[0] + p[1] + p[2]) / 3.0
			b["111"] = e_avg + (e_avg - v_avg) / 2.0
			# Evaluate on a grid and emit the small triangles.
			var grid := {}
			for i in level + 1:
				for j in level + 1 - i:
					var k := level - i - j
					var u := float(i) / level
					var v := float(j) / level
					var w := float(k) / level
					var pt: Vector3 = b["300"] * u * u * u + b["030"] * v * v * v + b["003"] * w * w * w \
						+ 3.0 * (b["210"] * u * u * v + b["120"] * u * v * v + b["201"] * u * u * w \
						+ b["102"] * u * w * w + b["021"] * v * v * w + b["012"] * v * w * w) \
						+ 6.0 * b["111"] * u * v * w
					grid[Vector2i(i, j)] = [pt, q[0] * u + q[1] * v + q[2] * w]
			for i in level:
				for j in level - i:
					_emit(st, grid[Vector2i(i, j)], grid[Vector2i(i + 1, j)], grid[Vector2i(i, j + 1)])
					if i + j < level - 1:
						_emit(st, grid[Vector2i(i + 1, j)], grid[Vector2i(i + 1, j + 1)], grid[Vector2i(i, j + 1)])
		st.commit(flat)
	return smooth_mesh(flat, angle_deg)


static func _emit(st: SurfaceTool, a: Array, b: Array, c: Array) -> void:
	# a, b, c turn the same way as the original triangle's corners.
	for corner: Array in [a, b, c]:
		st.set_uv(corner[1])
		st.add_vertex(corner[0])


static func _key(p: Vector3) -> Vector3i:
	return Vector3i((p * 1000.0).round())


static func _edge_key(a: Vector3, b: Vector3) -> String:
	var ka := _key(a)
	var kb := _key(b)
	if ka < kb:
		return "%s|%s" % [ka, kb]
	return "%s|%s" % [kb, ka]


## Control point name with weight wa on corner ia and wb on corner ib.
static func _ijk(ia: int, wa: int, ib: int, wb: int) -> String:
	var w := [0, 0, 0]
	w[ia] = wa
	w[ib] = wb
	return "%d%d%d" % w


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
			var key := _key(corner_pos[c])
			if not at.has(key):
				at[key] = []
			(at[key] as Array).append(c / 3)
		var normals := PackedVector3Array()
		normals.resize(count)
		for c in count:
			var own := face_n[c / 3].normalized()
			var sum := Vector3.ZERO
			for t: int in at[_key(corner_pos[c])]:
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
