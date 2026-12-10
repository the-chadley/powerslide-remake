class_name PuffPool
extends MultiMeshInstance3D
## A ring of soft camera-facing puffs (dust, snow spray, tyre and exhaust
## smoke) drawn in one MultiMesh. Each puff is written once when it is
## emitted; its flight (start velocity, air drag, gravity), growth, colour
## change and fade are worked out in the shader from its age, so there is no
## per-frame cost on the CPU. Works the same on every renderer, including
## Compatibility. When the ring is full the oldest puff is reused.
##
## Per instance: the transform's origin is the start position, basis X the
## start velocity, basis Y the end colour, basis Z (drag, gravity, seed); the
## instance colour is the start colour and alpha; custom data is (birth time,
## lifetime, start size, end size). Everything is in Godot's world space.

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform float now;

varying vec4 v_col;

// Colours arrive as sRGB (like the track's baked vertex colours, which its
// material converts too); the shader works in linear light.
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
varying float v_seed;

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 v0 = MODEL_MATRIX[0].xyz;
	vec3 c1 = MODEL_MATRIX[1].xyz;
	vec3 prm = MODEL_MATRIX[2].xyz;
	float t = max(now - INSTANCE_CUSTOM.x, 0.0);
	float life = max(INSTANCE_CUSTOM.y, 0.001);
	float a = t / life;
	float k = max(prm.x, 0.01);
	float e = exp(-k * t);
	vec3 g = vec3(0.0, -prm.y, 0.0);
	vec3 p = p0 + v0 * (1.0 - e) / k + g * (t / k - (1.0 - e) / (k * k));
	float ac = clamp(a, 0.0, 1.0);
	float size = mix(INSTANCE_CUSTOM.z, INSTANCE_CUSTOM.w, sqrt(ac));
	if (a < 0.0 || a > 1.0) {
		size = 0.0;
	}
	float ang = prm.z * 6.2831 + t * (fract(prm.z * 7.31) - 0.5) * 1.5;
	vec2 q = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang))) * VERTEX.xy;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = p + (right * q.x + up * q.y) * size;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
	// Dead or broken puffs: put every corner outside the view so the GPU
	// drops the quad (no zero-area or NaN triangles reach the rasteriser).
	if (size <= 0.0 || any(isnan(world)) || any(isinf(world))) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
	float fade = smoothstep(0.0, 0.06, ac) * (1.0 - ac) * (1.0 - ac);
	v_col = vec4(mix(to_linear(COLOR.rgb), to_linear(c1), ac), COLOR.a * fade);
	v_seed = prm.z * 40.0;
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = dot(d, d);
	float soft = clamp(1.0 - r, 0.0, 1.0);
	soft *= soft;
	// A little lumpiness so the puffs don't read as perfect discs.
	float lumps = 0.78 + 0.22 * sin(d.x * 5.1 + v_seed) * sin(d.y * 4.3 - v_seed * 0.7);
	ALBEDO = v_col.rgb * (0.92 + 0.08 * lumps);
	ALPHA = clamp(v_col.a * soft * lumps, 0.0, 1.0);
}
"""

var capacity := 0
var now := 0.0
var _next := 0
var _used := 0
var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()


func _init(count: int) -> void:
	name = "Puffs"
	capacity = maxi(count, 1)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# The shader moves the puffs, so the node's own bounds mean nothing.
	custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var shader := Shader.new()
	shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	# After the skid marks, so marks never show through a cloud.
	_mat.render_priority = 1
	quad.material = _mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	multimesh = mm
	_rng.randomize()


## Starts a puff. Positions and velocities in world space (units per second);
## gravity is how fast it falls (negative rises); drag slows it (per second).
func emit(pos: Vector3, vel: Vector3, color_start: Color, color_end: Color,
		life: float, size_start: float, size_end: float, drag: float, gravity: float) -> void:
	if not (pos.is_finite() and vel.is_finite()) or life <= 0.0:
		return
	var b := Basis(vel, Vector3(color_end.r, color_end.g, color_end.b),
		Vector3(drag, gravity, _rng.randf()))
	multimesh.set_instance_transform(_next, Transform3D(b, pos))
	multimesh.set_instance_color(_next, color_start)
	multimesh.set_instance_custom_data(_next, Color(now, life, size_start, size_end))
	_next = (_next + 1) % capacity
	if _used < capacity:
		_used += 1
		multimesh.visible_instance_count = _used


## Clears every puff (a restart or a new track).
func clear() -> void:
	_next = 0
	_used = 0
	multimesh.visible_instance_count = 0


func advance(delta: float) -> void:
	now += delta
	_mat.set_shader_parameter("now", now)


## How many puffs have been emitted and not yet reused (for tests).
func used() -> int:
	return _used
