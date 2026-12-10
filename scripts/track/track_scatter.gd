class_name TrackScatter
extends Node3D
## Small stones and dry grass strewn over a track's open ground, away from
## the racing lines. Cosmetic only: nothing here can be hit, so it is all
## small. Placed the same way every time.
##
## Each one takes the baked light of the ground it stands on, and the stones
## cast the sun's shadow on the track (TrackLighting's track shade).

## Ground (TrackDetail's material) to [things per 10000 square units, share
## of them that are stones, stone colour, grass colour].
const GROUND := {
	TrackDetail.SAND: [60.0, 0.4, Color8(205, 135, 92), Color8(205, 175, 105)],
	TrackDetail.GRAVEL: [90.0, 0.7, Color8(200, 155, 115), Color8(200, 172, 110)],
	TrackDetail.SNOW: [40.0, 0.5, Color8(130, 130, 142), Color8(165, 145, 112)],
	TrackDetail.MUD: [70.0, 0.6, Color8(140, 130, 122), Color8(160, 138, 92)],
}
## Clear of the racing lines by this much; looked for only within about REACH.
const CLEAR := 45.0
const REACH := 330.0
const CHUNK := 260.0
## Nothing is drawn further off than this; see also the shader, which grows
## each thing out of the ground with distance, so none of them pops in.
const SEE := 1150.0
const MOST := 40000

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 sun_dir;
uniform float sun_share = 0.6;
uniform float bright = 1.0;
uniform bool grass = false;
varying vec3 wn;
varying flat vec3 tint;
void vertex() {
	// Full size up close, then smaller with distance, until it is gone at
	// about the size of a pixel: big things further off than small ones.
	vec3 place = MODEL_MATRIX[3].xyz;
	float size = max(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[2].xyz));
	float gone = clamp(size * (grass ? 380.0 : 650.0), 450.0, 1100.0);
	VERTEX *= 1.0 - smoothstep(gone * 0.4, gone, distance(place, MAIN_CAM_INV_VIEW_MATRIX[3].xyz));
	wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	tint = INSTANCE_CUSTOM.rgb;
	if (grass) {
		vec3 at = MODEL_MATRIX[3].xyz;
		float sway = sin(TIME * 2.2 + at.x * 0.07 + at.z * 0.05) * 0.12 * UV.y * UV.y;
		VERTEX.x += sway;
	}
}
void fragment() {
	vec3 n = normalize(wn);
	float d = grass ? 0.8 : max(dot(n, normalize(sun_dir)), 0.0) * 1.35;
	float low = mix(0.55, 1.0, clamp(UV.y * (grass ? 1.0 : 2.0), 0.0, 1.0));
	ALBEDO = tint * COLOR.rgb * (1.0 - sun_share + sun_share * d) * low * bright;
}
"""


## Fills this node for a track. track is its mesh, folder its name, info
## what TrackLighting found, lines the racing lines (Godot coordinates).
func build(track: MeshInstance3D, folder: String, info: Dictionary, lines: PackedVector3Array) -> void:
	for c in get_children():
		c.queue_free()
	if track == null or lines.is_empty() or info.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(folder)
	var clumps := FastNoiseLite.new()
	clumps.seed = 5
	clumps.frequency = 0.006
	# The racing lines by grid square, to look up distances fast.
	var near := {}
	for p in lines:
		var k := Vector2i(floori(p.x / CLEAR), floori(p.z / CLEAR))
		if not near.has(k):
			near[k] = PackedVector2Array()
		near[k].append(Vector2(p.x, p.z))
	var wide := {}
	for p in lines:
		var k := Vector2i(floori(p.x / REACH), floori(p.z / REACH))
		for y in range(-1, 2):
			for x in range(-1, 2):
				wide[k + Vector2i(x, y)] = true
	# chunk -> [stones, grass], each a list of [transform, colour]
	var chunks := {}
	var total := 0
	var mesh := track.mesh as ArrayMesh
	for s in mesh.get_surface_count():
		var rule := TrackDetail.rule_for(folder.to_lower(), mesh.surface_get_name(s))
		var mix: Array = rule.get("mix", []) if rule.get("scatter", true) else []
		if mix.size() != 1 or not GROUND.has(mix[0][0]):
			continue
		var kind: Array = GROUND[mix[0][0]]
		var arrays := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var col: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var count := idx.size() if not idx.is_empty() else v.size()
		for t in range(0, count - 2, 3):
			var ia := idx[t] if not idx.is_empty() else t
			var ib := idx[t + 1] if not idx.is_empty() else t + 1
			var ic := idx[t + 2] if not idx.is_empty() else t + 2
			var cr := (v[ic] - v[ia]).cross(v[ib] - v[ia])
			var area := cr.length() * 0.5
			if area < 1.0:
				continue
			var n := cr / (area * 2.0)
			if n.y < 0.8:
				continue
			var mid := (v[ia] + v[ib] + v[ic]) / 3.0
			if not wide.has(Vector2i(floori(mid.x / REACH), floori(mid.z / REACH))):
				continue
			var want: float = minf(area / 10000.0 * kind[0], 400.0)
			var how_many := int(want) + (1 if rng.randf() < fposmod(want, 1.0) else 0)
			for i in how_many:
				if total >= MOST:
					break
				var r1 := sqrt(rng.randf())
				var r2 := rng.randf()
				var wa := 1.0 - r1
				var wb := r1 * (1.0 - r2)
				var wc := r1 * r2
				var at := v[ia] * wa + v[ib] * wb + v[ic] * wc
				if clumps.get_noise_2d(at.x, at.z) < rng.randf_range(0.0, 0.45) or _near_line(near, at):
					continue
				var light := col[ia] * wa + col[ib] * wb + col[ic] * wc if not col.is_empty() else Color.WHITE
				var stone: bool = rng.randf() < kind[1]
				var c: Color = kind[2] if stone else kind[3]
				c = c.srgb_to_linear() * light.srgb_to_linear() * rng.randf_range(0.8, 1.2)
				var size := (0.35 + 1.5 * pow(rng.randf(), 2.5)) if stone else rng.randf_range(1.3, 2.8)
				var b := Basis(Vector3.UP, rng.randf() * TAU)
				if stone:
					b = Basis(Quaternion(Vector3.UP, n)) * b
					b = b.scaled_local(Vector3(size, size * rng.randf_range(0.5, 0.85), size * rng.randf_range(0.7, 1.2)))
				else:
					b = b.scaled_local(Vector3.ONE * size)
				var key := Vector3i(floori(at.x / CHUNK), floori(at.z / CHUNK), (rng.randi() % 3) if stone else 3)
				if not chunks.has(key):
					chunks[key] = []
				chunks[key].append([Transform3D(b, at), c])
				total += 1
	var meshes: Array[Mesh] = [_stone(1), _stone(2), _stone(3), _tuft()]
	var mats := []
	var sh := Shader.new()
	sh.code = SHADER
	for g in 2:
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("grass", g == 1)
		m.set_shader_parameter("sun_dir", info.sun_dir)
		m.set_shader_parameter("sun_share", clampf(info.contrast, 0.4, 0.75))
		mats.append(m)
	for key: Vector3i in chunks:
		var items: Array = chunks[key]
		var middle := Vector3.ZERO
		for e: Array in items:
			middle += (e[0] as Transform3D).origin / items.size()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = meshes[key.z]
		mm.instance_count = items.size()
		for i in items.size():
			var x: Transform3D = items[i][0]
			x.origin -= middle
			mm.set_instance_transform(i, x)
			mm.set_instance_custom_data(i, items[i][1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = middle
		node.set_meta("places", PackedVector3Array(items.map(func(e: Array) -> Vector3: return (e[0] as Transform3D).origin)))
		node.material_override = mats[1 if key.z == 3 else 0]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.z < 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# (Measured to the middle of the chunk.)
		node.visibility_range_end = SEE + CHUNK
		add_child(node)
	set_meta("count", total)


static func _near_line(near: Dictionary, at: Vector3) -> bool:
	var k := Vector2i(floori(at.x / CLEAR), floori(at.z / CLEAR))
	var p := Vector2(at.x, at.z)
	for y in range(-1, 2):
		for x in range(-1, 2):
			if near.has(k + Vector2i(x, y)):
				for q: Vector2 in near[k + Vector2i(x, y)]:
					if p.distance_squared_to(q) < CLEAR * CLEAR:
						return true
	return false


## A lumpy stone about 2 units across, sunk a little into the ground.
static func _stone(seed_: int) -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 9
	ball.rings = 5
	var noise := FastNoiseLite.new()
	noise.seed = seed_
	noise.frequency = 0.55
	var a := ball.get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)   # flat faces, like broken rock
	for i in idx:
		var p := v[i] * (1.0 + 0.55 * noise.get_noise_3dv(v[i] * 2.0))
		p.y += 0.25
		st.set_color(Color.WHITE)
		st.set_uv(Vector2(0.0, clampf(p.y, 0.0, 1.0)))
		st.add_vertex(p)
	st.generate_normals()
	return st.commit()


## A tuft of dry grass: thin bent blades fanning out.
static func _tuft() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 16:
		var turn := Basis(Vector3.UP, rng.randf() * TAU)
		var lean := rng.randf_range(0.15, 0.75)
		var tall := rng.randf_range(0.7, 1.5)
		var root := turn * Vector3(rng.randf_range(0.0, 0.15), 0, 0)
		var w := 0.045
		var shade := rng.randf_range(0.75, 1.15)
		var pts := [root + turn * Vector3(0, 0, -w), root + turn * Vector3(0, 0, w),
			root + turn * Vector3(lean * 0.4, tall * 0.6, w * 0.7), root + turn * Vector3(lean * 0.4, tall * 0.6, -w * 0.7),
			root + turn * Vector3(lean, tall, 0)]
		var ys := [0.0, 0.0, 0.6, 0.6, 1.0]
		for k: int in [0, 1, 2, 0, 2, 3, 3, 2, 4]:
			st.set_color(Color(shade, shade, shade))
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0, ys[k]))
			st.add_vertex(pts[k])
	return st.commit()
