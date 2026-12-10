shader_type spatial;
// Enhanced original cars (see car_enhancer.gd): the upscaled original paint
// job with roughness, metal and clear coat read from its colours, a relief
// normal map made from its brightness, and fine procedural surface detail.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain_tex : filter_linear_mipmap, repeat_enable;
uniform float grain_strength = 0.22;
uniform float relief = 0.8;
uniform float detail_scale = 9.0;
uniform float detail_strength = 0.18;
// How much of the sky and reflections reach the car where it is: under
// a bridge, in a tunnel or a mineshaft the original's baked lighting is
// darker, and track_lighting.gd sets this from it. 1 in the open.
instance uniform float local_light = 1.0;
// How much of that also dims the sun (used when the track casts no shadows).
instance uniform float local_light_direct = 0.0;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	float sat = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
	// Bright, colourless areas read as bare or polished metal; dark areas as
	// grime and rubber; the rest as painted panels.
	float metal = smoothstep(0.45, 0.75, lum) * (1.0 - smoothstep(0.05, 0.18, sat));
	float grime = 1.0 - smoothstep(0.08, 0.3, lum);
	// Fine grain and grime, so the smooth upscale keeps a worn surface.
	float g = texture(grain_tex, UV * detail_scale).r;
	float g2 = texture(grain_tex, UV * detail_scale * 3.7).r;
	float wear = (g * 0.6 + g2 * 0.4) - 0.5;
	c *= 1.0 + wear * grain_strength * (0.6 + grime);
	ALBEDO = c;
	METALLIC = metal * 0.85;
	ROUGHNESS = clamp(mix(mix(0.38, 0.22, metal), 0.85, grime) + wear * 0.25, 0.05, 1.0);
	CLEARCOAT = (1.0 - grime) * (1.0 - metal) * 0.8;
	CLEARCOAT_ROUGHNESS = 0.15;
	SPECULAR = 0.5;
	AO = clamp(local_light, 0.0, 1.0);
	AO_LIGHT_AFFECT = local_light_direct;

	vec3 n = texture(normal_tex, UV).rgb * 2.0 - 1.0;
	vec3 d = texture(detail_normal, UV * detail_scale).rgb * 2.0 - 1.0;
	n.xy = n.xy * relief + d.xy * detail_strength * (0.5 + grime);
	NORMAL_MAP = normalize(n) * 0.5 + 0.5;
}
