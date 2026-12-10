shader_type spatial;
// One of the original's painted backdrops under the new sky (see
// track_sky.gd): only its silhouette is drawn, or nothing at all.
render_mode cull_back, unshaded, shadows_disabled, depth_draw_never;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask_tex : filter_linear, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool has_mask = false;
uniform vec2 fade = vec2(0.0);

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	float a = 1.0;
	if (fade.y > 0.0) {
		a = smoothstep(fade.x, fade.y, fract(UV.y));
	} else if (!has_mask || texture(mask_tex, UV).r < 0.5) {
		discard;
	}
	ALBEDO = texture(albedo_tex, UV).rgb * albedo_color.rgb * srgb_to_linear(COLOR.rgb);
	ALPHA = a;
}
