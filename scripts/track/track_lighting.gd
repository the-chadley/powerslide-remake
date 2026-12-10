class_name TrackLighting
extends Node
## Lights the cars to match each track's original look.
##
## The tracks keep the 1998 lighting baked into their vertex colours: that is
## what gives each one its mood, and the art was painted for it. What was
## missing is everything around the cars, which Godot lights: a default grey
## sky and a sun from a fixed angle, so the cars didn't sit in
## the scene. This reads the light back out of the baked colours instead:
##
##   * The sun. Fitting the baked brightness of every triangle against the
##     way it faces (brightness = ambient + sun . normal, by least squares)
##     gives the direction the original's light came from, its colour, how
##     strong it was against the ambient, and the ambient's colour. Many
##     tracks' baked light is painted rather than a sun (flat, or from lamps):
##     only a clear reading places the sun and lets the track shade the cars;
##     otherwise a default sun is used. The night Speedway gets floodlight
##     and a dark sky, and enclosed tracks (lots of ceiling, the mineshaft)
##     lamp light from above. The colours only tint the lights a little, and
##     the light on the cars is held to a range that keeps every paint job
##     readable.
##   * The sky. A procedural sky tinted to that ambient, its ground half the
##     colour of the track's own ground, so reflections and ambient light on
##     the paint carry the track's colours. Its sun disc follows the fitted sun.
##   * Shadows. The cars cast shadows on the track (track_baked.gdshader
##     draws the baked art exactly as before but darkens where a car blocks
##     the sun), and on Medium and up the track's bridges, tunnels and cliffs
##     shade the cars.
##   * Local light. Every triangle's baked brightness against what the fit
##     expects for its slope says how shaded that spot is; the paint's
##     colour is dimmed by it under bridges and in tunnels.
##   * Reflections. On Medium and up, a reflection probe that follows your car
##     captures the track itself, so the paint reflects the canyon walls
##     rather than an empty sky.
##   * Extras by quality: reflections that follow the car smoothly (High),
##     ambient occlusion, glow on the brightest highlights, screen-space
##     reflections and sharper shadows (Ultra).
##
## Everything has a fallback for the Compatibility (OpenGL) renderer, which
## has no SSAO, SSR or glow there: they are left off and the rest still works.
## Quality Classic puts back the remake's first lighting.

enum Quality { CLASSIC, LOW, MEDIUM, HIGH, ULTRA }

## The track's own render layer (layer 11), so the scene's sun can skip it
## and the track-only light below can reach only it.
const TRACK_LAYER := 1 << 10
const ALL_LAYERS := (1 << 20) - 1

## Per quality: directional shadow atlas size, soft shadow filter, shadow
## distance (metres), shadow splits.
const SHADOW_ATLAS := [0, 2048, 4096, 4096, 8192]
const SHADOW_FILTER := [
	RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
	RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
	RenderingServer.SHADOW_QUALITY_SOFT_ULTRA]
const SHADOW_DISTANCE := [0.0, 60.0, 100.0, 140.0, 200.0]

## Where the sun goes when the track's shapes can't tell (towards the sun).
const DEFAULT_SUN := Vector3(0.45, 0.75, -0.48)

var quality := Quality.HIGH
## The scene's sun (it lights the cars) and environment.
var sun: DirectionalLight3D
var world_env: WorldEnvironment
## Returns the cars (Array of Node3D) and the one to follow for reflections.
var get_cars: Callable
var get_player: Callable

var _track: MeshInstance3D
## True when the track draws its baked lighting (the usual); false when it is
## lit by the scene (the track viewer's L key).
var _baked := true
var _info := {}
var _classic_env: Environment
var _classic_sun := Transform3D()
var _track_shade: DirectionalLight3D
var _probe: ReflectionProbe
var _probe_step := 40.0
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
## The new sky's entry in TrackSky.SKIES, or {} for the plain one.
var _sky := {}
## Car node -> {"meshes": [GeometryInstance3D], "light": smoothed local light}.
var _car_state := {}
var _tick := 0
var _materials := {}   # StandardMaterial3D -> ShaderMaterial
## The track's high detail (TrackDetail.Quality), and the folder it's from.
var detail := TrackDetail.Quality.OFF
var track_folder := ""

var _baked_shader: Shader


## The best quality the renderer is likely to run well: High on Vulkan,
## Direct3D and Metal, Low on the Compatibility renderer.
static func default_quality() -> int:
	return Quality.LOW if is_compatibility() else Quality.HIGH


static func is_compatibility() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## The quality from the settings (or the default for the renderer).
static func setting_quality() -> int:
	return default_quality() if GameSettings.lighting < 0 else clampi(GameSettings.lighting, 0, Quality.ULTRA)


func _init() -> void:
	name = "TrackLighting"


## Remembers the scene's own sun and environment, for Classic.
func setup(scene_sun: DirectionalLight3D, scene_env: WorldEnvironment) -> void:
	sun = scene_sun
	world_env = scene_env
	_classic_env = scene_env.environment
	_classic_sun = scene_sun.transform


## Lights a newly loaded track. baked is false when its materials are lit by
## the scene rather than showing their baked lighting.
func apply(track: MeshInstance3D, baked := true, section := "") -> void:
	if _track != track:
		_materials.clear()
	_track = track
	_baked = baked
	_car_state.clear()
	_info = analyse(track.mesh, section.to_lower().contains("night")) if track else {}
	if not _info.is_empty():
		HdCars.set_dirt(_info.dirt, 0.35)
	_refresh()


func set_quality(q: int) -> void:
	quality = clampi(q, 0, Quality.ULTRA) as Quality
	_refresh()


## The track's materials that can show tyre ruts.
func rut_materials() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if _track and _baked:
		for s in _track.mesh.get_surface_count():
			var m := _track.get_surface_override_material(s) as ShaderMaterial
			if m and m.get_shader_parameter("has_splat"):
				out.append(m)
	return out


func set_detail(d: int) -> void:
	detail = d as TrackDetail.Quality
	_refresh()


## What the fit found, for the status line and tests.
func info() -> Dictionary:
	return _info


func _refresh() -> void:
	if sun == null or world_env == null:
		return
	if quality == Quality.CLASSIC or _info.is_empty():
		_restore_classic()
		return
	var compat := is_compatibility()
	var q := quality
	var i := _info

	# The sun, from the fit.
	var to_sun: Vector3 = i.sun_dir
	sun.transform = Transform3D(Basis.looking_at(-to_sun, Vector3.FORWARD if absf(to_sun.y) > 0.99 else Vector3.UP), Vector3.ZERO)
	sun.light_color = i.sun_color
	sun.light_energy = i.sun_energy
	sun.light_specular = 1.0
	# Soft edges by blur, not by the sun's size: a sized sun (PCSS) sampled
	# the shadow so sparsely that it left fine dots all over the paint.
	sun.light_angular_distance = 0.0
	sun.shadow_enabled = true
	sun.shadow_blur = lerpf(1.5, 3.0, 1.0 - i.contrast)   # softer on hazy tracks
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == Quality.LOW else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = SHADOW_DISTANCE[q]
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.5
	# The baked track isn't lit by the sun; the cars and everything else are.
	sun.light_cull_mask = ALL_LAYERS & ~TRACK_LAYER if _baked else ALL_LAYERS
	# From Medium the track shades the cars too (tunnels, bridges, cliffs),
	# where the baked light clearly came from a sun.
	var track_shades: bool = not _baked or (q >= Quality.MEDIUM and i.confident and not i.enclosed)
	sun.shadow_caster_mask = ALL_LAYERS if track_shades else ALL_LAYERS & ~TRACK_LAYER
	# The track's shade never takes all the sun (the baked shade is open to
	# the sky too), so driving into it isn't a sudden drop.
	sun.shadow_opacity = 0.75 if track_shades else 1.0
	RenderingServer.directional_shadow_atlas_set_size(SHADOW_ATLAS[q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(SHADOW_FILTER[q])

	_sky = TrackSky.entry(track_folder, i.night) if detail != TrackDetail.Quality.OFF \
			and _baked and TrackDetail.supported() else {}
	_setup_track_shade(q)
	_setup_track_materials()
	_setup_environment(q, compat)
	_setup_probe(q, compat)
	_forget_freed_cars()
	for car: Node3D in _car_state.keys():
		_set_car_light(car, 1.0)


## A second sun in the same place that reaches only the track, with almost
## no light, whose shadow map holds only the cars: track_baked.gdshader turns
## its shadow into the cars' shadows on the baked ground.
func _setup_track_shade(q: int) -> void:
	if not _baked or is_compatibility():
		if _track_shade:
			_track_shade.visible = false
		return
	if _track_shade == null:
		_track_shade = DirectionalLight3D.new()
		_track_shade.name = "TrackShade"
		_track_shade.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		_track_shade.light_specular = 0.0
		_track_shade.light_energy = 0.001
		_track_shade.shadow_enabled = true
		add_child(_track_shade)
	_track_shade.visible = true
	_track_shade.transform = sun.transform
	_track_shade.light_cull_mask = TRACK_LAYER
	_track_shade.shadow_caster_mask = ALL_LAYERS & ~TRACK_LAYER
	_track_shade.shadow_blur = sun.shadow_blur * 1.5
	_track_shade.shadow_bias = 0.03
	_track_shade.shadow_normal_bias = 1.0
	_track_shade.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_track_shade.directional_shadow_max_distance = SHADOW_DISTANCE[q] * 0.8


func _setup_track_materials() -> void:
	if _track == null:
		return
	if not _baked:
		_track.layers = 1
		for s in _track.mesh.get_surface_count():
			_track.set_surface_override_material(s, null)
		return
	_track.layers = TRACK_LAYER
	if is_compatibility():
		# OpenGL draws shadowed lights in extra passes that can't take light
		# away, so the track keeps its plain unshaded material (no car
		# shadows on the ground there).
		for s in _track.mesh.get_surface_count():
			_track.set_surface_override_material(s, null)
		return
	if _baked_shader == null:
		_baked_shader = load("res://scripts/track/track_baked.gdshader")
	for s in _track.mesh.get_surface_count():
		var src := _track.mesh.surface_get_material(s) as StandardMaterial3D
		if src == null:
			continue
		var key := [src, detail]
		var mat: ShaderMaterial = _materials.get(key)
		if mat == null:
			if not _sky.is_empty():
				mat = TrackSky.backdrop(_sky, _track.mesh.surface_get_name(s), src.albedo_texture)
			if mat == null:
				mat = TrackDetail.material(track_folder, _track.mesh.surface_get_name(s), src.albedo_texture, detail)
			if mat == null:
				mat = ShaderMaterial.new()
				mat.shader = _baked_shader
				mat.set_shader_parameter("albedo_tex", src.albedo_texture)
			mat.set_shader_parameter("albedo_color", src.albedo_color)
			_materials[key] = mat
		if mat.shader != _baked_shader:
			mat.set_shader_parameter("sun_dir", _info.sun_dir)
			mat.set_shader_parameter("sun_color", _info.sun_color)
			mat.set_shader_parameter("sky_color", _info.sky_horizon)
			mat.set_shader_parameter("sun_share", clampf(_info.contrast, 0.4, 0.75) if _info.confident else 0.4)
		mat.set_shader_parameter("shadow_strength", _info.shadow_strength)
		mat.set_shader_parameter("shadow_tint", _info.shadow_tint)
		_track.set_surface_override_material(s, mat)


func _setup_environment(q: int, compat: bool) -> void:
	var i := _info
	if _env == null:
		_env = Environment.new()
		_env.background_mode = Environment.BG_SKY
		_env.sky = Sky.new()
		_sky_mat = ProceduralSkyMaterial.new()
		_env.sky.sky_material = _sky_mat
		_env.sky.process_mode = Sky.PROCESS_MODE_QUALITY
		_env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	_sky_mat.sky_top_color = i.sky_top
	_sky_mat.sky_horizon_color = i.sky_horizon
	_sky_mat.ground_horizon_color = i.sky_horizon.lerp(i.ground, 0.6)
	_sky_mat.ground_bottom_color = i.ground
	_sky_mat.sun_angle_max = 20.0
	_sky_mat.sun_curve = 0.1
	_sky_mat.energy_multiplier = 1.0

	# The scene's tonemapping is kept (Filmic), so the baked track looks as it
	# did; glow only catches what is brighter than white (sun on the paint).
	var e := _env
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.0
	# Ambient from a colour rather than the sky, so a blue sky or orange sand
	# can't tint the paint; reflections still show the sky (and the probe).
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = i.ambient_color
	e.ambient_light_energy = i.ambient_energy / maxf(_lum(Color(i.ambient_color).srgb_to_linear()), 0.3)
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	e.ssao_enabled = q >= Quality.ULTRA and not compat
	e.ssao_radius = 1.2
	e.ssao_intensity = 1.6
	e.ssao_power = 1.5
	e.ssao_detail = 0.5
	e.ssil_enabled = false
	e.ssr_enabled = q >= Quality.ULTRA and not compat
	e.ssr_max_steps = 48
	e.ssr_fade_in = 0.2
	e.ssr_fade_out = 2.0
	e.ssr_depth_tolerance = 0.4
	e.glow_enabled = q >= Quality.ULTRA
	e.glow_intensity = 0.3
	e.glow_strength = 1.0
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = 2.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	for level in 7:
		e.set_glow_level(level, 1.0 if level in [2, 3, 4] else 0.0)

	# No haze: some tracks paint their own sky into the scenery (the sunset
	# on Devil's Elbow), and distance haze greyed it out.
	e.fog_enabled = false
	e.sky.sky_material = _sky_mat
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = i.fog_color
	e.fog_light_energy = 1.0
	e.fog_sun_scatter = 0.08 * i.contrast
	e.fog_density = -log(1.0 - 0.15) / maxf(i.size * 0.7, 100.0)
	e.fog_aerial_perspective = 0.4
	e.fog_sky_affect = 0.0
	e.volumetric_fog_enabled = false
	if not _sky.is_empty():
		var mat := TrackSky.material(_sky, i.sun_dir, i.ground)
		if mat:
			e.sky.sky_material = mat
		# The new skies blend into it, so here haze does no harm.
		if _sky.has("haze"):
			e.fog_enabled = true
			e.fog_mode = Environment.FOG_MODE_DEPTH
			e.fog_light_color = _sky.haze[2]
			e.fog_sun_scatter = 0.0
			e.fog_aerial_perspective = 0.0
			e.fog_density = _sky.haze[0]
			e.fog_depth_begin = 60.0
			e.fog_depth_end = _sky.haze[1]
			e.fog_depth_curve = 0.8
	e.sdfgi_enabled = false
	world_env.environment = e


## A reflection probe around your car that sees only the track, so the paint
## reflects the scenery (not underground, where it only sees dark rock).
func _setup_probe(q: int, compat: bool) -> void:
	# Not underground: there the probe sees only dark rock and the paint,
	# black cars above all, loses the light it needs to read.
	var want: bool = q >= Quality.MEDIUM and not compat and _baked and not _info.enclosed
	if not want:
		if _probe:
			_probe.queue_free()
			_probe = null
		return
	if _probe == null:
		_probe = ReflectionProbe.new()
		_probe.name = "CarReflections"
		add_child(_probe)
	_probe.size = Vector3(260, 120, 260)
	_probe.max_distance = clampf(_info.size * 0.6, 300.0, 1500.0)
	_probe.cull_mask = TRACK_LAYER
	_probe.interior = false
	_probe.box_projection = false
	_probe.enable_shadows = false
	_probe.intensity = 1.0
	_probe.blend_distance = 10.0
	# Reflections only: as an ambient source the probe replaced the cars'
	# ambient light with the darker, bluer light it captured.
	_probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	# High and Ultra follow the car and capture every frame; Medium moves in
	# 40 m steps and captures once at each (cheaper, but a step can pop).
	_probe.update_mode = ReflectionProbe.UPDATE_ALWAYS if q >= Quality.HIGH else ReflectionProbe.UPDATE_ONCE
	_probe_step = 0.0 if q >= Quality.HIGH else 40.0
	_probe.top_level = true


func _restore_classic() -> void:
	if sun:
		sun.transform = _classic_sun
		sun.light_color = Color.WHITE
		sun.light_energy = 1.0
		sun.light_angular_distance = 0.0
		sun.shadow_enabled = true
		sun.shadow_blur = 1.0
		sun.shadow_opacity = 1.0
		sun.light_cull_mask = ALL_LAYERS
		sun.shadow_caster_mask = ALL_LAYERS
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 100.0
	RenderingServer.directional_shadow_atlas_set_size(4096, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	if world_env and _classic_env:
		world_env.environment = _classic_env
	if _track_shade:
		_track_shade.visible = false
	if _probe:
		_probe.queue_free()
		_probe = null
	if _track:
		_track.layers = 1
		for s in _track.mesh.get_surface_count():
			_track.set_surface_override_material(s, null)
	_forget_freed_cars()
	for car: Node3D in _car_state.keys():
		_set_car_light(car, 1.0)


func _physics_process(_delta: float) -> void:
	if quality == Quality.CLASSIC or _info.is_empty() or not get_cars.is_valid():
		return
	var player: Node3D = get_player.call() if get_player.is_valid() else null
	if _probe and is_instance_valid(player):
		var at := player.global_position + Vector3.UP * 2.0
		if _probe_step > 0.0:
			at = (at / _probe_step).round() * _probe_step
			if at.distance_to(_probe.global_position) > 1.0:
				_probe.global_position = at
		else:
			_probe.global_position = at
	# Local light: a few cars a frame, each ten times a second or so.
	var cars: Array = get_cars.call()
	if cars.is_empty() or _track == null:
		return
	if _tick % 600 == 0:
		_forget_freed_cars()
	var face_light: PackedFloat32Array = _info.face_light
	var space := _track.get_world_3d().direct_space_state
	var per_tick := maxi(1, ceili(cars.size() / 6.0))
	for k in per_tick:
		_tick += 1
		var entry: Variant = cars[_tick % cars.size()]
		if not is_instance_valid(entry) or (entry as Node3D).is_queued_for_deletion():
			continue
		var car := entry as Node3D
		var target := 1.0
		var from := car.global_position + Vector3.UP * 1.0
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 12.0)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit.collider is Node and (hit.collider as Node).get_parent() == _track:
			var fi: int = hit.get("face_index", -1)
			if fi >= 0 and fi < face_light.size():
				# Never all the way: the cars must stay readable.
				target = lerpf(0.7 if _info.enclosed else 0.45, 1.0, face_light[fi])
		var state: Dictionary = _car_state.get(car, {})
		var now: float = state.get("light", target)
		_set_car_light(car, lerpf(now, target, 0.5))


func _forget_freed_cars() -> void:
	for car: Variant in _car_state.keys():
		if not is_instance_valid(car):
			_car_state.erase(car)


## Dims the car to the light where it is. A car drawn with StandardMaterial3D
## (the original models) gets its own copies of its materials, darkened
## through their colour; a shader with a local_light instance uniform takes
## it directly (ambient and reflections only, as AO).
func _set_car_light(car: Node3D, value: float) -> void:
	var state: Dictionary = _car_state.get(car, {})
	if not state.has("parts"):
		var parts: Array = []   # [MeshInstance3D, surface or -1 for a shader, material, base colour]
		var stack: Array[Node] = [car]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			var mi := n as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			for surf in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(surf)
				if mat is ShaderMaterial and (mat as ShaderMaterial).shader \
						and (mat as ShaderMaterial).shader.code.contains("local_light"):
					parts.append([mi, -1, null, Color.WHITE])
					break
				if mat is StandardMaterial3D:
					var own := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					mi.set_surface_override_material(surf, own)
					parts.append([mi, surf, own, own.albedo_color])
		state.parts = parts
		_car_state[car] = state
	state.light = value
	# Without the track's shadows the shade dims the sun on the car as well.
	var direct := 0.0 if (quality >= Quality.MEDIUM and _info.get("confident", false)) else 0.5
	if quality == Quality.CLASSIC:
		value = 1.0
		direct = 0.0
	# Through the colour the sun dims too, so take only part of the shade.
	var tint := lerpf(1.0, value, 0.6)
	for part: Array in state.parts:
		var mi: MeshInstance3D = part[0]
		if not is_instance_valid(mi):
			continue
		if part[1] < 0:
			mi.set_instance_shader_parameter("local_light", value)
			mi.set_instance_shader_parameter("local_light_direct", direct)
		else:
			var base: Color = part[3]
			(part[2] as StandardMaterial3D).albedo_color = Color(base.r * tint, base.g * tint, base.b * tint, base.a)


## Reads the original's light back out of the track's baked vertex colours.
## Returns sun_dir (towards the sun), sun_color, sun_energy, ambient_energy,
## contrast (0 flat to 1 hard sun), sky and ground colours, and face_light: for
## every triangle in the order of the mesh's faces (as its trimesh collision
## numbers them), how lit it is against the fit for its slope (1 in the open).
static func analyse(mesh: ArrayMesh, night_track := false) -> Dictionary:
	if mesh == null or mesh.get_surface_count() == 0:
		return {}
	# Normal equations for lum_rgb = a + b . n, weighted by triangle area.
	var m := []
	var r := []
	for row in 4:
		m.append([0.0, 0.0, 0.0, 0.0])
		r.append([0.0, 0.0, 0.0])
	var faces_n := PackedVector3Array()
	var faces_c := PackedColorArray()
	var faces_w := PackedFloat32Array()
	var ground := Vector3.ZERO
	var ground_w := 0.0
	var dirt := Vector3.ZERO
	var dirt_w := 0.0
	var up_area := 0.0
	var ceiling_area := 0.0
	var total_w := 0.0
	var lum_sum := 0.0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var tex_mean := _texture_mean(mesh.surface_get_material(s))
		var count := idx.size() if not idx.is_empty() else verts.size()
		for t in range(0, count - 2, 3):
			var ia := idx[t] if not idx.is_empty() else t
			var ib := idx[t + 1] if not idx.is_empty() else t + 1
			var ic := idx[t + 2] if not idx.is_empty() else t + 2
			var cr := (verts[ib] - verts[ia]).cross(verts[ic] - verts[ia])
			var area := cr.length() * 0.5
			var n := cr.normalized() if area > 0.0 else Vector3.UP
			var c := Color.WHITE
			if not cols.is_empty():
				var ca := cols[ia].srgb_to_linear()
				var cb := cols[ib].srgb_to_linear()
				var cc := cols[ic].srgb_to_linear()
				c = Color((ca.r + cb.r + cc.r) / 3.0, (ca.g + cb.g + cc.g) / 3.0, (ca.b + cb.b + cc.b) / 3.0)
			var w := sqrt(area)   # big ground triangles shouldn't drown the rest
			faces_n.append(n)
			faces_c.append(c)
			faces_w.append(w)
			if area <= 0.0:
				continue
			var x := [1.0, n.x, n.y, n.z]
			var y := [c.r, c.g, c.b]
			for a in 4:
				for b in 4:
					m[a][b] += w * x[a] * x[b]
				for ch in 3:
					r[a][ch] += w * x[a] * y[ch]
			total_w += w
			lum_sum += w * _lum(c)
			if n.y > 0.7:
				ground += Vector3(c.r * tex_mean.r, c.g * tex_mean.g, c.b * tex_mean.b) * w
				ground_w += w
				# What sticks to the cars: not the water.
				var dirt_c := tex_mean.linear_to_srgb()
				if not (dirt_c.s > 0.3 and dirt_c.h > 0.45 and dirt_c.h < 0.75):
					var dw := w * _lum(c)
					dirt += Vector3(tex_mean.r, tex_mean.g, tex_mean.b) * dw
					dirt_w += dw
	if total_w <= 0.0:
		return {}
	# The cross product's sign depends on the winding; ground faces up.
	var up_sum := 0.0
	for n in faces_n:
		up_sum += n.y
	var flip := up_sum < 0.0
	# Ceilings (roofs of tunnels and mineshafts) against open ground.
	for k in faces_n.size():
		var ny := -faces_n[k].y if flip else faces_n[k].y
		var a2 := faces_w[k] * faces_w[k]
		if ny > 0.6:
			up_area += a2
		elif ny < -0.6:
			ceiling_area += a2
	# (Read with the brightness below: open tracks have bridges and stands.)
	var ceilinged := ceiling_area > 0.25 * up_area
	if flip:
		for k in faces_n.size():
			faces_n[k] = -faces_n[k]
		for a in 4:
			for b in 4:
				if (a == 0) != (b == 0):
					m[a][b] = -m[a][b]
			if a > 0:
				for ch in 3:
					r[a][ch] = -r[a][ch]
	var b_lum := _sun_vector(_solve(m, r))
	var to_sun := b_lum.normalized() if b_lum.length() > 0.001 else Vector3.UP
	# A nearly flat track (all ground, few walls) can't tell where the sun
	# was: keep a default one, up and to one side.
	var spread_x := 0.0
	var spread_z := 0.0
	var wsum := 0.0
	for k in faces_n.size():
		spread_x += faces_w[k] * faces_n[k].x * faces_n[k].x
		spread_z += faces_w[k] * faces_n[k].z * faces_n[k].z
		wsum += faces_w[k]
	var directional := wsum > 0.0 and minf(spread_x, spread_z) / wsum > 0.01
	if not directional:
		to_sun = DEFAULT_SUN
	# The faces facing away from that sun get no light from it, which bends a
	# straight fit; fit again over only the faces that face it.
	for pass_i in (2 if directional else 0):
		for a in 4:
			for b in 4:
				m[a][b] = 0.0
			for ch in 3:
				r[a][ch] = 0.0
		for k in faces_n.size():
			var n := faces_n[k]
			if n.dot(to_sun) < 0.1:
				continue
			var w := faces_w[k]
			var x := [1.0, n.x, n.y, n.z]
			var c := faces_c[k]
			for a in 4:
				for b in 4:
					m[a][b] += w * x[a] * x[b]
				for ch in 3:
					r[a][ch] += w * x[a] * c[ch]
		var again := _sun_vector(_solve(m, r))
		if again.length() > 0.001:
			to_sun = again.normalized()
	var amb := Color(0, 0, 0)
	# Keep the sun in the sky, high enough to light the cars and low enough
	# to draw them a shadow. A fit that puts it lower than 15 degrees isn't
	# reading a sun.
	var raw_elev := asin(clampf(to_sun.y, -1.0, 1.0))
	if raw_elev < deg_to_rad(15.0) or night_track:
		directional = false
		to_sun = DEFAULT_SUN.normalized()
	var elev := clampf(asin(clampf(to_sun.y, -1.0, 1.0)), deg_to_rad(30.0), deg_to_rad(65.0))
	var flat := Vector3(to_sun.x, 0.0, to_sun.z)
	flat = flat.normalized() if flat.length() > 0.001 else Vector3(0.5, 0.0, -0.866)
	to_sun = (flat * cos(elev) + Vector3.UP * sin(elev)).normalized()
	# The linear fit finds the direction; baked light is a clamped cosine
	# (nothing from behind), so refit ambient and sun strength to
	# lum = ambient + sun * max(n . to_sun, 0), per channel.
	var s00 := 0.0
	var s01 := 0.0
	var s11 := 0.0
	var t0 := [0.0, 0.0, 0.0]
	var t1 := [0.0, 0.0, 0.0]
	for k in faces_n.size():
		var w := faces_w[k]
		var d := maxf(faces_n[k].dot(to_sun), 0.0)
		var c := faces_c[k]
		s00 += w
		s01 += w * d
		s11 += w * d * d
		for ch in 3:
			t0[ch] += w * c[ch]
			t1[ch] += w * d * c[ch]
	var det := s00 * s11 - s01 * s01
	var sun_rgb := Color(0, 0, 0)
	if s00 > 0.0 and det / (s00 * s00) < 0.004:
		# Every face turned the same way to the sun: the split between sun and
		# ambient can't be read, so take a typical clear day's (65 % sun).
		var mean_d := maxf(s01 / s00, 0.3)
		for ch in 3:
			var lit: float = t0[ch] / s00
			sun_rgb[ch] = lit * 0.65 / mean_d
			amb[ch] = lit * 0.35
	elif absf(det) > 1e-9:
		for ch in 3:
			var sun_ch: float = (s00 * t1[ch] - s01 * t0[ch]) / det
			var amb_ch: float = (t0[ch] - s01 * sun_ch) / s00
			sun_rgb[ch] = maxf(sun_ch, 0.0)
			amb[ch] = maxf(amb_ch, 0.0)
	var sun_l := maxf(_lum(sun_rgb), 0.0)
	var amb_l := maxf(_lum(amb), 0.02)
	# A sunlit, upward-facing surface's baked brightness.
	var top_l := maxf(amb_l + sun_l * maxf(to_sun.y, 0.0), 0.05)
	var contrast := clampf(sun_l / (sun_l + amb_l), 0.0, 1.0)
	# Many tracks' baked light is painted rather than a sun (flat, or from
	# lamps): only a clear reading steers the shadows and the track's shade.
	var day := 0.0 if night_track else clampf((top_l - 0.12) / 0.25, 0.0, 1.0)
	# Underground: a lot of ceiling, and dark.
	var enclosed := ceilinged and day < 0.5 and not night_track
	var confident := directional and contrast >= 0.4 and not enclosed
	if enclosed:
		to_sun = Vector3(0.2, 0.95, -0.2).normalized()

	# Every face's light against what the fit says for its slope.
	var face_light := PackedFloat32Array()
	face_light.resize(faces_n.size())
	for k in faces_n.size():
		var n := faces_n[k]
		var expect := amb_l + sun_l * maxf(n.dot(to_sun), 0.0)
		face_light[k] = clampf(_lum(faces_c[k]) / maxf(expect, 0.02), 0.15, 1.0)

	# The baked colours are often strongly tinted (orange desert, blue ice);
	# on the paint that turns a purple car magenta, so the lights take only a
	# hint of it.
	var sun_color := Color.WHITE.lerp(_normalised(sun_rgb, Color(1.0, 0.97, 0.9)), 0.3)
	var amb_color := Color(0.9, 0.93, 1.0).lerp(_normalised(amb, Color(0.8, 0.85, 1.0)), 0.25)
	var g := ground / ground_w if ground_w > 0.0 else Vector3(0.3, 0.28, 0.25)
	var ground_col := Color(g.x, g.y, g.z).linear_to_srgb()
	var d := dirt / dirt_w if dirt_w > 0.0 else Vector3(0.1, 0.07, 0.045)
	var dirt_col := Color(d.x, d.y, d.z).linear_to_srgb()
	# The sky: the default procedural blue, tinted a little to the ambient,
	# darker at dusk and dark at night.
	var sky_top := Color(0.36, 0.5, 0.74).lerp(amb_color * Color(0.6, 0.7, 0.9), 0.2)
	var sky_horizon := Color(0.68, 0.7, 0.72).lerp(amb_color * Color(0.85, 0.85, 0.85), 0.2)
	sky_top = Color(0.01, 0.015, 0.04).lerp(sky_top, day)
	sky_horizon = Color(0.03, 0.035, 0.06).lerp(sky_horizon, day)

	# How much light reaches the cars. The baked brightness sets it, held to a
	# range that keeps every paint readable; how it splits between sun and
	# ambient follows the fit where it read a sun.
	var total := clampf(top_l * 2.2, 1.15, 1.6)
	# At most 65 % sun, so a car in shade keeps its colour and detail.
	var sun_frac := clampf(contrast, 0.5, 0.65) if confident else 0.6
	if night_track:
		# Floodlights: white light from high up, a dark sky.
		total = 1.25
		sun_frac = 0.7
		sun_color = Color(1.0, 0.97, 0.92)
		amb_color = Color(0.75, 0.8, 0.95)
	elif enclosed:
		# Underground, lit by lamps: from above, warm, and never from a sun
		# the rock would block.
		total = clampf(top_l * 2.2, 1.1, 1.4)
		sun_frac = 0.5
		sun_color = Color(1.0, 0.9, 0.75).lerp(sun_color, 0.5)
	var aabb := mesh.get_aabb()
	return {
		"sun_dir": to_sun,
		"sun_color": sun_color,
		"sun_energy": total * sun_frac / maxf(_lum(sun_color.srgb_to_linear()), 0.3),
		"ambient_color": amb_color,
		"ambient_energy": total * (1.0 - sun_frac),
		"contrast": contrast,
		"confident": confident,
		"enclosed": enclosed,
		"night": night_track,
		"day": day,
		"sky_top": sky_top,
		"sky_horizon": sky_horizon,
		"ground": ground_col,
		"dirt": dirt_col,
		"fog_color": sky_horizon.lerp(ground_col, 0.25),
		# Cars shading the ground: the fit's own darkness where it read a sun.
		"shadow_strength": clampf(contrast, 0.45, 0.65) if confident else 0.55,
		"shadow_tint": Vector3(amb_color.r, amb_color.g, amb_color.b),
		"size": aabb.size.length(),
		"face_light": face_light,
		"top_light": top_l,
	}


## The luminance's direction term from a fit's coefficients (rows 1-3).
static func _sun_vector(coef: Array) -> Vector3:
	var v := Vector3.ZERO
	var weights := [0.2126, 0.7152, 0.0722]
	for ch in 3:
		v += Vector3(coef[1][ch], coef[2][ch], coef[3][ch]) * weights[ch]
	return v


static func _lum(c: Color) -> float:
	return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722


## Scales a colour so its brightest channel is 1 (a light's colour, not its
## strength).
static func _normalised(c: Color, fallback: Color) -> Color:
	var mx := maxf(c.r, maxf(c.g, c.b))
	if mx < 0.01:
		return fallback
	return Color(maxf(c.r / mx, 0.0), maxf(c.g / mx, 0.0), maxf(c.b / mx, 0.0))


## The average colour of a material's texture (linear), from a small copy.
static func _texture_mean(mat: Material) -> Color:
	var sm := mat as StandardMaterial3D
	if sm == null or sm.albedo_texture == null:
		return Color(0.5, 0.5, 0.5)
	var img := sm.albedo_texture.get_image()
	if img == null or img.is_empty():
		return Color(0.5, 0.5, 0.5)
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(4, 4, Image.INTERPOLATE_BILINEAR)
	var sum := Color(0, 0, 0)
	for y in 4:
		for x in 4:
			var p := img.get_pixel(x, y).srgb_to_linear()
			sum += Color(p.r, p.g, p.b, 0.0)
	return Color(sum.r / 16.0, sum.g / 16.0, sum.b / 16.0)


## Solves the 4x4 system m . x = r for three right-hand sides (Gaussian
## elimination with partial pivoting). A nearly singular system (a flat
## track) leaves the direction terms at zero.
static func _solve(m_in: Array, r_in: Array) -> Array:
	var m := m_in.duplicate(true)
	var r := r_in.duplicate(true)
	for i in 4:
		m[i][i] += 1e-6 * (1.0 + absf(m[0][0]))   # ridge, for flat tracks
	for col in 4:
		var piv := col
		for row in range(col + 1, 4):
			if absf(m[row][col]) > absf(m[piv][col]):
				piv = row
		if absf(m[piv][col]) < 1e-12:
			continue
		var tm = m[col]; m[col] = m[piv]; m[piv] = tm
		var tr = r[col]; r[col] = r[piv]; r[piv] = tr
		for row in 4:
			if row == col:
				continue
			var f: float = m[row][col] / m[col][col]
			for k in 4:
				m[row][k] -= f * m[col][k]
			for ch in 3:
				r[row][ch] -= f * r[col][ch]
	var out := []
	for i in 4:
		var d: float = m[i][i]
		out.append([r[i][0] / d if absf(d) > 1e-12 else 0.0, r[i][1] / d if absf(d) > 1e-12 else 0.0,
			r[i][2] / d if absf(d) > 1e-12 else 0.0])
	return out
