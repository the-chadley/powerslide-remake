class_name SkidPool
extends MultiMeshInstance3D
## Skid marks: short flat strips laid on the track under sliding wheels, kept
## in a ring in one MultiMesh. They stay for the whole race: only when the ring
## is full do the oldest fade away, as new ones are laid.
##
## Per instance: the transform places a 1x1 strip (X across the tyre, Z along
## the mark, Y the track's normal); the colour is the mark's colour and
## strength; custom data is (its place in the ring, 0 to 1).

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform float at;

varying float v_alpha;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	// How far back round the ring (0 newest, 1 next to be replaced).
	float age = fract(at - INSTANCE_CUSTOM.x);
	v_alpha = COLOR.a * (age > 0.998 ? 1.0 : 1.0 - smoothstep(0.9, 0.99, age));
}

void fragment() {
	float across = abs(UV.x * 2.0 - 1.0);
	float edge = 1.0 - across * across * across * across;
	// Tread: faint lines along the mark.
	float tread = 0.85 + 0.15 * sin(UV.x * 31.0);
	ALBEDO = to_linear(COLOR.rgb);
	ALPHA = clamp(v_alpha * edge * tread, 0.0, 1.0);
}
"""

var capacity := 0
var _next := 0
var _used := 0
var _mat: ShaderMaterial


func _init(count: int) -> void:
	name = "SkidMarks"
	capacity = maxi(count, 1)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	var shader := Shader.new()
	shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	# Before the puffs (PuffPool), so smoke covers the marks.
	_mat.render_priority = 0
	plane.material = _mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = plane
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	multimesh = mm


## Lays a strip from a to b (world space) on a surface with this normal.
## lift raises it off the track to stop it flickering into the surface.
func add(a: Vector3, b: Vector3, normal: Vector3, width: float, color: Color, lift: float) -> void:
	if not (a.is_finite() and b.is_finite() and normal.is_finite()):
		return
	var along := b - a
	var length := along.length()
	if length < 0.0001:
		return
	var n := normal.normalized() if normal.length_squared() > 0.0 else Vector3.UP
	var dir := along / length
	var side := n.cross(dir)
	if side.length_squared() < 0.000001:
		return
	side = side.normalized()
	# Overlap the strips a touch so a curved mark has no gaps.
	var basis := Basis(side * width, n, dir * length * 1.08)
	multimesh.set_instance_transform(_next, Transform3D(basis, (a + b) * 0.5 + n * lift))
	multimesh.set_instance_color(_next, color)
	multimesh.set_instance_custom_data(_next, Color(float(_next) / capacity, 0, 0, 0))
	_next = (_next + 1) % capacity
	if _used < capacity:
		_used += 1
		multimesh.visible_instance_count = _used


func clear() -> void:
	_next = 0
	_used = 0
	multimesh.visible_instance_count = 0


## Once a frame.
func advance(_delta: float) -> void:
	_mat.set_shader_parameter("at", float(_next) / capacity)


func used() -> int:
	return _used
