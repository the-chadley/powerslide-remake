shader_type spatial;
// A rebuilt (HD) car: its own paint, rust and bare metal, with the track's
// dirt over it. The dirt lies thickest low down, behind the wheels and in
// the corners, with a little dust on the flat tops.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// The track's ground colour and how much of it sticks (0 = a clean car).
uniform vec3 dirt_color : source_color = vec3(0.35, 0.27, 0.2);
uniform float dirt_amount = 0.0;
uniform bool wheel = false;
// How lit the spot the car stands on is (see track_lighting.gd).
instance uniform float local_light = 1.0;
instance uniform float local_light_direct = 0.0;

varying vec3 pos;
varying vec3 nrm;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	pos = VERTEX;
	nrm = NORMAL;
}

void fragment() {
	vec3 paint = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	float n = noise(pos * 1.1) * 0.5 + noise(pos * 3.3) * 0.3 + noise(pos * 9.0) * 0.2;
	float d;
	if (wheel) {
		d = 0.05 + n * 0.5 + (1.0 - orm.b) * 0.15;
	} else {
		float low = 1.0 - smoothstep(-1.2, 3.2, pos.y + (n - 0.5) * 2.4);
		float crevice = 1.0 - orm.r;
		float top = max(normalize(nrm).y, 0.0) * smoothstep(0.45, 0.8, n) * 0.4;
		float back = smoothstep(5.0, 11.0, pos.z) * 0.35 * n;
		d = low * (0.35 + n * 0.75) + crevice * 0.45 + top + back;
	}
	d = clamp(d * dirt_amount, 0.0, 0.85);
	ALBEDO = mix(paint, dirt_color * (0.75 + n * 0.5), d) * mix(1.0, local_light, local_light_direct);
	METALLIC = orm.b * (1.0 - d);
	ROUGHNESS = mix(orm.g, 0.95, d);
	SPECULAR = mix(0.3, 0.1, d);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = 1.0 - d * 0.4;
	AO = orm.r * local_light;
	AO_LIGHT_AFFECT = 0.15;
}
