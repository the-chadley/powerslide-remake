shader_type sky;
// A photographed sky (see track_sky.gd): the upper half of a panorama, its
// sun turned to the track's, with haze along the horizon.

// 8192 wide, from straight up to 6 degrees below the horizon; its sun is in
// the middle.
uniform sampler2D sky_tex : source_color, filter_linear, repeat_enable;
uniform float energy = 1.0;
uniform float turn = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float grade = 0.0;
uniform vec3 grade_low : source_color = vec3(1.0);
uniform vec3 grade_high : source_color = vec3(1.0);
uniform float haze = 0.4;
uniform vec3 haze_color : source_color = vec3(0.7);
uniform vec3 ground = vec3(0.2);

void sky() {
	float up = asin(clamp(EYEDIR.y, -1.0, 1.0));
	float u = (atan(EYEDIR.x, EYEDIR.z) - turn) / TAU;
	// Turned so a higher u is to the right, as the panorama was shot.
	u = 0.5 - u;
	float v = clamp((PI * 0.5 - up) / radians(96.0), 0.001, 0.985);
	vec3 c = textureLod(sky_tex, vec2(u, v), 0.0).rgb;
	float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
	if (grade > 0.0) {
		// The clouds' light and shade in the original sky's colours.
		vec3 g = mix(grade_low, grade_high, smoothstep(0.02, 0.42, up));
		c = mix(c, g * pow(lum / 0.35, 1.4), grade);
	}
	c *= tint * energy;
	if (AT_CUBEMAP_PASS) {
		// The photograph stops at white; reflections want the sun brighter.
		c *= 1.0 + 3.0 * smoothstep(0.85, 1.0, lum);
	}
	float h = haze * exp(-max(up, 0.0) * 9.0);
	c = mix(c, haze_color, h);
	c = mix(c, ground, smoothstep(0.0, -0.09, up));
	// Dither, so soft gradients don't band.
	float noise = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) - 0.5;
	COLOR = max(c + noise / 255.0 * sqrt(max(c, vec3(0.002))), vec3(0.0));
}
