shader_type spatial;
// The original track art with its 1998 baked lighting, drawn exactly as the
// unshaded material draws it, except that it catches the cars' shadows (see
// track_lighting.gd). The scene's lights add nothing: the baked colour is
// the emission, and the only light that reaches this layer takes light away
// where a car blocks it.
render_mode cull_back, diffuse_lambert, specular_disabled, ambient_light_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
// How much a car's shadow darkens the ground (0 to 1), and its colour: a
// shadow is lit by the sky, so it keeps a little of the sky's blue.
uniform float shadow_strength = 0.6;
uniform vec3 shadow_tint = vec3(0.85, 0.9, 1.0);

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	// Vertex colours are sRGB, as the unshaded material reads them.
	vec3 c = texture(albedo_tex, UV).rgb * albedo_color.rgb * srgb_to_linear(COLOR.rgb);
	ALBEDO = c;
	EMISSION = c;
	METALLIC = 0.0;
	ROUGHNESS = 1.0;
}

void light() {
	// Only surfaces that face the sun can be shaded by a car; the baked
	// lighting already darkens the rest.
	float facing = smoothstep(0.0, 0.25, dot(NORMAL, LIGHT));
	float shade = (1.0 - ATTENUATION) * facing * shadow_strength;
	// The final colour is ALBEDO * DIFFUSE_LIGHT + EMISSION, so taking light
	// away here darkens the baked colour.
	DIFFUSE_LIGHT -= shade * (vec3(1.0) - (vec3(1.0) - shadow_tint) * 0.5);
}
