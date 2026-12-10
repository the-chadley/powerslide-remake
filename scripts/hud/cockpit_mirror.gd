class_name CockpitMirror
extends Control
## The cockpit's rear-view mirror: a second camera looking out of the back of
## your car, shown left to right swapped in a framed glass at the top of the
## windscreen. F4 or Options > HUD turns it off (GameSettings.mirror).

## How wide it sees, in degrees.
const VIEW := 40.0
## And how far down it tips.
const PITCH := 1.5
## The glass and frame, as fractions of the screen's height.
const WIDTH := 0.5
const HEIGHT := 0.135
const TOP := 0.05

var _view: SubViewport
var _camera: Camera3D
var _rect: ColorRect
var _seen_env: Environment
## Nothing nearer than this shows.
var near := 0.5


func _init() -> void:
	name = "CockpitMirror"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view = SubViewport.new()
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.msaa_3d = Viewport.MSAA_2X
	_view.mesh_lod_threshold = 2.0
	_view.positional_shadow_atlas_size = 0
	_camera = Camera3D.new()
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.fov = VIEW
	_view.add_child(_camera)
	add_child(_view)
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_rect.material = mat
	add_child(_rect)


func _ready() -> void:
	_camera.current = true
	(_rect.material as ShaderMaterial).set_shader_parameter("rear", _view.get_texture())


## The colour of the frame and the light inside the car.
func set_look(frame: Color, tint: Color) -> void:
	var m := _rect.material as ShaderMaterial
	m.set_shader_parameter("frame", Vector3(frame.r, frame.g, frame.b))
	m.set_shader_parameter("light", Vector3(tint.r, tint.g, tint.b))


## Every frame in the cockpit. from: your car, looking ahead. env: the race's.
func look(from: Transform3D, main: Camera3D, env: Environment) -> void:
	var b := from.basis.orthonormalized()
	b = b.rotated(b.y, PI)
	_camera.global_transform = Transform3D(b.rotated(b.x, -deg_to_rad(PITCH)), from.origin)
	_camera.far = main.far
	_camera.near = maxf(near, 0.05)
	if env != _seen_env:
		_seen_env = env
		# The same light and sky, without the costly extras.
		var e: Environment = env.duplicate() if env else null
		if e:
			e.ssr_enabled = false
			e.ssao_enabled = false
			e.ssil_enabled = false
			e.sdfgi_enabled = false
			e.glow_enabled = false
			e.volumetric_fog_enabled = false
		_camera.environment = e


## Draws only while it can be seen.
func _process(_delta: float) -> void:
	var on := is_visible_in_tree() and size.y > 100.0
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if not on:
		return
	var glass := Vector2(minf(WIDTH * size.y, size.x * 0.4), HEIGHT * size.y)
	_rect.position = Vector2((size.x - glass.x) * 0.5, 0.0)
	_rect.size = Vector2(glass.x, TOP * size.y + glass.y)
	var m := _rect.material as ShaderMaterial
	m.set_shader_parameter("box", _rect.size / size.y)
	m.set_shader_parameter("top", TOP)
	var px := Vector2i((glass * get_viewport().get_screen_transform().get_scale()).round())
	if _view.size != px:
		_view.size = px


const SHADER := "shader_type canvas_item;
uniform sampler2D rear : filter_linear;
uniform vec3 frame = vec3(0.1);
uniform vec3 light = vec3(1.0);
uniform vec2 box = vec2(0.5, 0.19);   // the whole rectangle, in screen heights
uniform float top = 0.05;             // where the mirror starts; its stalk is above

float round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float speck(vec2 p) {
	return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * box;
	float px = fwidth(p.y);
	vec2 half_size = vec2(box.x, box.y - top) * 0.5;
	vec2 c = p - vec2(half_size.x, top + half_size.y);
	// A touch narrower at the bottom.
	c.x *= 1.0 + 0.05 * (c.y / half_size.y + 1.0) * 0.5;
	float d = round_box(c, half_size - 0.002, 0.035);
	float rim = 0.012;
	// Stalk.
	float s = max(abs(p.x - half_size.x) - mix(0.030, 0.014, clamp(p.y / top, 0.0, 1.0)), p.y - top - 0.005);
	float grain = speck(p * 900.0) * 0.06 + speck(p * 260.0) * 0.06;
	vec3 metal = frame * (0.8 + grain);
	// Rounded edge lit from above.
	float across = clamp(-d / rim, 0.0, 1.0);
	float bump = cos(across * 3.1416);
	float up = -c.y / half_size.y;
	vec3 rim_col = metal * (0.75 + 0.55 * bump * up) + 0.10 * pow(max(1.0 - abs(across - 0.35) * 3.0, 0.0), 2.0) * max(up, 0.0);
	vec3 stalk_col = metal * (0.45 + 0.5 * (1.0 - abs(p.x - half_size.x) / 0.03));
	// Glass.
	vec2 inner = half_size - rim;
	vec2 g = c / inner * 0.5 + 0.5;
	vec3 glass = texture(rear, vec2(1.0 - g.x, g.y)).rgb * vec3(0.90, 0.94, 0.95);
	float edge = smoothstep(rim - px, rim + px, -d);
	glass *= mix(0.55, 1.0, smoothstep(rim, rim + 0.012, -d));
	vec3 col = mix(rim_col * light, glass, edge);
	float a = 1.0 - smoothstep(-px, px, d);
	float sa = 1.0 - smoothstep(-px, px, s);
	COLOR = vec4(mix(stalk_col * light, col, a), max(a, sa));
}
"
