shader_type spatial;
// The track in high detail (see track_detail.gd). It keeps the original's
// layout, colours and baked 1998 lighting, as track_baked.gdshader does, and
// adds what the old textures couldn't hold:
//   * ground materials (sand, snow, mud, rock...) at close range, laid over
//     the original texture by a splat map worked out from its colours;
//   * relief: the materials' bumps are lit by the track's own sun, as a ratio
//     against the flat surface, so the baked mood stays;
//   * parallax with self shadow near the camera, so the ground has depth;
//   * sun glint on ice, wet tarmac and snow crystals;
//   * walls and signs: the texture's own relief.
// The cars' shadows arrive in light(), exactly as in track_baked.gdshader.
render_mode cull_back, diffuse_lambert, specular_disabled, ambient_light_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float shadow_strength = 0.6;
uniform vec3 shadow_tint = vec3(0.85, 0.9, 1.0);

// Ground materials: colour against its own average (0.5 = same) and height;
// normal and roughness.
uniform sampler2DArray detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
// Per material: tile size (world units, about 5 to the metre), depth of the
// relief (units), normal strength, gloss.
uniform vec4 layer_params[6];
// Which material each of the splat map's channels is (-1: none).
uniform sampler2D splat_tex : filter_linear_mipmap, repeat_enable;
uniform ivec4 splat_layers = ivec4(-1);
uniform bool has_splat = false;
// The texture's own relief, for walls, signs and cliffs.
uniform sampler2D relief_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_relief = false;
uniform float relief_strength = 1.0;
// What buildings are made of: normal, colour (0.5 = same), roughness. And how
// far out each bit of the wall stands, from the texture's brightness.
uniform sampler2DArray wall_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform int wall_layer = -1;
uniform vec4 wall_params = vec4(14.0, 1.0, 1.0, 0.0);
uniform bool wall_turn = false;
uniform sampler2D height_tex : filter_linear_mipmap, repeat_enable;
uniform bool has_height = false;
uniform vec2 height_range = vec2(0.0, 1.0);
uniform float wall_depth = 0.0;
uniform bool wall_glass = false;
// How much coarser to read the original's colours (its fine grain gives way
// to the new material's), and gloss for ice and the like.
uniform float base_bias = 0.0;
uniform float detail_strength = 1.0;
uniform float gloss = 0.0;
uniform float sparkle = 0.0;
// The sun, as TrackLighting reads it from the baked light.
uniform vec3 sun_dir = vec3(0.4, 0.75, -0.5);
uniform vec3 sun_color : source_color = vec3(1.0);
uniform vec3 sky_color : source_color = vec3(0.5, 0.6, 0.75);
uniform float sun_share = 0.65;
uniform int parallax_steps = 12;
uniform float parallax_range = 140.0;
// Ruts from the cars' tyres (see tyre_tracks.gd).
uniform sampler2DArray tracks_tex : filter_linear, repeat_disable;
uniform bool has_tracks = false;
uniform ivec2 tracks_origin = ivec2(0);
// The same, four times coarser and further (tiles four times the size).
uniform sampler2DArray far_tracks_tex : filter_linear, repeat_disable;
uniform ivec2 far_tracks_origin = ivec2(0);
const float TRACK_TILE = 64.0;
const int TRACK_WINDOW = 16;
// Depth of the deepest rut, in world units.
const float TRACK_DEPTH = 0.75;

varying vec3 wpos;
varying vec3 wnormal;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

// The tyre ruts at a spot: -1 (deepest) to 0 (untouched) to about 0.5 (ridge).
float ruts(vec2 p) {
	ivec2 t = ivec2(floor(p / TRACK_TILE));
	ivec2 r = t - tracks_origin;
	if (r.x < 0 || r.y < 0 || r.x >= TRACK_WINDOW || r.y >= TRACK_WINDOW) {
		return 0.0;
	}
	ivec2 m = t - TRACK_WINDOW * ivec2(floor(vec2(t) / float(TRACK_WINDOW)));
	float v = textureLod(tracks_tex, vec3(fract(p / TRACK_TILE), float(m.y * TRACK_WINDOW + m.x)), 0.0).r;
	return (v * 255.0 - 128.0) / 127.0;
}

// The same from the coarse map.
float far_ruts(vec2 p) {
	float size = TRACK_TILE * 4.0;
	ivec2 t = ivec2(floor(p / size));
	ivec2 r = t - far_tracks_origin;
	if (r.x < 0 || r.y < 0 || r.x >= TRACK_WINDOW || r.y >= TRACK_WINDOW) {
		return 0.0;
	}
	ivec2 m = t - TRACK_WINDOW * ivec2(floor(vec2(t) / float(TRACK_WINDOW)));
	float v = textureLod(far_tracks_tex, vec3(fract(p / size), float(m.y * TRACK_WINDOW + m.x)), 0.0).r;
	return (v * 255.0 - 128.0) / 127.0;
}

// Height (0 to 1 of `depth`) of the blended ground at a spot, seen from above.
float ground_height(vec2 p, vec2 dx, vec2 dy, vec4 w, ivec4 ids, float depth, float rut_depth) {
	float h = 0.0;
	for (int i = 0; i < 4; i++) {
		if (w[i] > 0.08 && ids[i] >= 0) {
			vec4 lp = layer_params[ids[i]];
			h += w[i] * textureGrad(detail_tex, vec3(p / lp.x, float(ids[i])), dx / lp.x, dy / lp.x).a * lp.y;
		}
	}
	if (rut_depth > 0.0) {
		// A rut presses the ground's own bumps flat.
		float r = ruts(p);
		h = h * (1.0 + 0.8 * min(r, 0.0)) + (1.0 + r) * rut_depth;
		h = min(h, depth);
	}
	return h / depth;
}

void add_layer(int id, vec2 p, vec2 dx, vec2 dy, float w, inout vec4 det, inout vec3 nr) {
	vec4 lp = layer_params[id];
	float l = float(id);
	vec4 d = textureGrad(detail_tex, vec3(p / lp.x, l), dx / lp.x, dy / lp.x);
	// A second, larger and turned copy breaks up the tiling.
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float s2 = lp.x * 4.7;
	vec4 d2 = textureGrad(detail_tex, vec3(turn * p / s2, l), turn * dx / s2, turn * dy / s2);
	vec3 n = textureGrad(normal_tex, vec3(p / lp.x, l), dx / lp.x, dy / lp.x).xyz;
	vec3 n2 = textureGrad(normal_tex, vec3(turn * p / s2, l), turn * dx / s2, turn * dy / s2).xyz;
	// The copy's slope, turned back into this one's axes (y runs up in the map).
	vec2 b = n2.xy * 2.0 - 1.0;
	vec2 b_img = vec2(b.x, -b.y) * turn;
	det += w * vec4(mix(d.rgb, d2.rgb, 0.4), d.a);
	nr += w * vec3((n.xy * 2.0 - 1.0 + vec2(b_img.x, -b_img.y) * 0.8) * lp.z, n.z);
}

// 0 (set right back) to 1 (level with the wall).
float wall_height(vec2 uv, vec2 dx, vec2 dy) {
	return smoothstep(height_range.x, mix(height_range.x, height_range.y, 0.75), textureGrad(height_tex, uv, dx, dy).r);
}

// The wall's grain, seen along one axis: slope, colour, roughness.
vec4 wall_grain(vec2 p, vec2 dx, vec2 dy) {
	vec2 q = wall_turn ? vec2(p.y, -p.x) : p;
	vec2 qx = wall_turn ? vec2(dx.y, -dx.x) : dx;
	vec2 qy = wall_turn ? vec2(dy.y, -dy.x) : dy;
	float s = wall_params.x;
	vec4 a = textureGrad(wall_tex, vec3(q / s, float(wall_layer)), qx / s, qy / s);
	// A larger copy, so the tiling doesn't show.
	float s2 = s * 4.3;
	vec4 b = textureGrad(wall_tex, vec3(q / s2 + 0.37, float(wall_layer)), qx / s2, qy / s2);
	vec2 n = (a.xy * 2.0 - 1.0) + (b.xy * 2.0 - 1.0) * 0.8;
	n.y = -n.y;   // along p now, which runs down
	n = wall_turn ? vec2(-n.y, n.x) : n;
	return vec4(n * wall_params.y, a.b * b.b * 4.0, (a.a + b.a) * 0.5);
}

void fragment() {
	vec3 N = normalize(wnormal);
	vec3 to_cam = CAMERA_POSITION_WORLD - wpos;
	float dist = length(to_cam);
	vec3 V = to_cam / max(dist, 0.001);
	vec3 S = normalize(sun_dir);

	// Windows and the like are set back into their wall.
	vec2 uv = UV;
	vec2 uvx = dFdx(UV);
	vec2 uvy = dFdy(UV);
	float wall_h = 1.0;
	if (has_height) {
		float vn = dot(V, N);
		float near = 1.0 - smoothstep(250.0, 500.0, dist);
		if (wall_depth > 0.0 && near > 0.01 && vn > 0.08) {
			vec3 p1 = dFdx(wpos);
			vec3 p2 = dFdy(wpos);
			vec3 q1 = cross(p2, N);
			vec3 q2 = cross(N, p1);
			float det = dot(p1, q1);
			if (abs(det) > 1e-12) {
				vec3 slide = -(V - N * vn) / max(vn, 0.3) * wall_depth * near;
				vec2 go = vec2(dot(q1 * uvx.x + q2 * uvy.x, slide), dot(q1 * uvx.y + q2 * uvy.y, slide)) / det;
				float at = 1.0;
				float prev = 1.0;
				float prev_gap = 0.0;
				for (int k = 0; k < 10; k++) {
					float gap = wall_height(uv + go * (1.0 - at), uvx, uvy) - at;
					if (gap >= 0.0) {
						at = mix(at, prev, clamp(gap / max(gap - prev_gap, 0.0001), 0.0, 1.0));
						break;
					}
					prev_gap = gap;
					prev = at;
					at = max(at - 0.1, 0.0);
				}
				uv += go * (1.0 - at);
			}
		}
		wall_h = wall_height(uv, uvx, uvy);
	}

	vec3 base = textureGrad(albedo_tex, uv, uvx * exp2(base_bias), uvy * exp2(base_bias)).rgb * albedo_color.rgb;
	vec3 baked = srgb_to_linear(COLOR.rgb);

	vec3 n = N;
	float shade = 1.0;
	float g = gloss;
	vec3 detail = vec3(1.0);
	float snowish = sparkle;

	if (has_splat) {
		vec4 w = texture(splat_tex, UV);
		ivec4 ids = splat_layers;
		for (int i = 0; i < 4; i++) {
			if (ids[i] < 0) {
				w[i] = 0.0;
			}
		}
		w /= max(w.x + w.y + w.z + w.w, 0.001);
		vec3 ddx = dFdx(wpos);
		vec3 ddy = dFdy(wpos);

		// Let the taller bits of each material poke through where two meet.
		vec4 hs = vec4(0.0);
		for (int i = 0; i < 4; i++) {
			if (w[i] > 0.02 && w[i] < 0.98) {
				vec4 lp = layer_params[ids[i]];
				hs[i] = textureGrad(detail_tex, vec3(wpos.xz / lp.x, float(ids[i])), ddx.xz / lp.x, ddy.xz / lp.x).a;
			}
		}
		vec4 hw = w + hs * 0.35 * step(0.02, w);
		float top = max(max(hw.x, hw.y), max(hw.z, hw.w)) - 0.25;
		hw = max(hw - top, vec4(0.0)) * step(0.02, w);
		w = hw / max(hw.x + hw.y + hw.z + hw.w, 0.001);

		// Which way it faces: ground from above, cliffs from the sides.
		vec3 tri = pow(abs(N), vec3(5.0));
		tri /= tri.x + tri.y + tri.z;

		// Parallax on the ground near the camera.
		vec2 p = wpos.xz;
		float rut_depth = has_tracks && tri.y > 0.5 && dist < 190.0 ? TRACK_DEPTH : 0.0;
		float near = 1.0 - smoothstep(parallax_range * 0.5, parallax_range, dist);
		float vn = dot(V, N);
		if (near > 0.01 && tri.y > 0.6 && vn > 0.04 && parallax_steps > 0) {
			float depth = 0.0001;
			for (int i = 0; i < 4; i++) {
				if (ids[i] >= 0) {
					depth += w[i] * layer_params[ids[i]].y;
				}
			}
			depth += rut_depth;
			vec3 vt = (V - N * vn) / max(vn, 0.16);
			vec2 slide = -vt.xz * depth * near;
			float step_h = 1.0 / float(parallax_steps);
			// Start from a different depth at each pixel, so steps don't band.
			float layer_h = 1.0 - step_h * hash13(vec3(FRAGCOORD.xy, 1.0));
			float prev_gap = 0.0;
			float prev_h = 1.0;
			float at = 1.0;
			for (int k = 0; k <= parallax_steps; k++) {
				float h = ground_height(p + slide * (1.0 - layer_h), ddx.xz, ddy.xz, w, ids, depth, rut_depth);
				float gap = h - layer_h;
				if (gap >= 0.0) {
					at = mix(layer_h, prev_h, clamp(gap / max(gap - prev_gap, 0.0001), 0.0, 1.0));
					break;
				}
				prev_gap = gap;
				prev_h = layer_h;
				at = layer_h;
				layer_h = max(layer_h - step_h, 0.0);
			}
			p += slide * (1.0 - at);
			// Bumps shade what is behind them from the sun.
			float sn = dot(S, N);
			if (sn > 0.05) {
				vec3 st = (S - N * sn) / max(sn, 0.2);
				float here = ground_height(p, ddx.xz, ddy.xz, w, ids, depth, rut_depth);
				float block = 0.0;
				for (int k = 1; k <= 4; k++) {
					float up = float(k) * 0.14;
					float h = ground_height(p + st.xz * depth * up, ddx.xz, ddy.xz, w, ids, depth, rut_depth);
					block = max(block, h - here - up);
				}
				shade *= 1.0 - clamp(block * 4.0, 0.0, 0.55) * near * sun_share;
			}
		}

		vec4 det = vec4(0.0);
		vec3 wn = vec3(0.0);
		float rough = 0.0;
		float lg = 0.0;
		for (int i = 0; i < 4; i++) {
			if (w[i] < 0.02 || ids[i] < 0) {
				continue;
			}
			// Mud is nearly black in the original: lift it so its stones show.
			base += ids[i] == 4 ? w[i] * vec3(0.03, 0.02, 0.012) : vec3(0.0);
			lg += w[i] * layer_params[ids[i]].w;
			snowish += ids[i] == 3 ? w[i] : 0.0;
			if (tri.y > 0.03) {
				vec3 nr = vec3(0.0);
				add_layer(ids[i], p, ddx.xz, ddy.xz, w[i] * tri.y, det, nr);
				wn += vec3(nr.x, 0.0, -nr.y);
				rough += nr.z;
			}
			if (tri.x > 0.03) {
				vec3 nr = vec3(0.0);
				add_layer(ids[i], vec2(wpos.z, -wpos.y), vec2(ddx.z, -ddx.y), vec2(ddy.z, -ddy.y), w[i] * tri.x, det, nr);
				wn += vec3(0.0, nr.y, nr.x);
				rough += nr.z;
			}
			if (tri.z > 0.03) {
				vec3 nr = vec3(0.0);
				add_layer(ids[i], vec2(wpos.x, -wpos.y), vec2(ddx.x, -ddx.y), vec2(ddy.x, -ddy.y), w[i] * tri.z, det, nr);
				wn += vec3(nr.x, nr.y, 0.0);
				rough += nr.z;
			}
		}
		float rut = 0.0;
		if (has_tracks && tri.y > 0.5 && dist < 1700.0) {
			// Close up, the fine map; further off it melts into the coarse one.
			float far = 1.0 - smoothstep(280.0, 440.0, dist);
			rut = far > 0.0 ? ruts(p) * far : 0.0;
			rut += far < 1.0 ? far_ruts(wpos.xz) * (1.0 - far) * (1.0 - smoothstep(1000.0, 1700.0, dist)) : 0.0;
			vec2 slope = vec2(ruts(p + vec2(0.35, 0.0)) - ruts(p - vec2(0.35, 0.0)),
					ruts(p + vec2(0.0, 0.35)) - ruts(p - vec2(0.0, 0.35))) / 0.7 * TRACK_DEPTH * far;
			wn *= 1.0 + 0.6 * min(rut, 0.0);
			wn += vec3(-slope.x, 0.0, -slope.y);
			// Pressed ground is darker, turned-up ground a little lighter.
			shade *= 1.0 + (rut < 0.0 ? 0.22 : 0.12) * rut;
		}
		detail = mix(vec3(1.0), det.rgb * 2.0, detail_strength);
		// Hollows are a little darker than crests.
		shade *= mix(1.0, 0.8 + 0.4 * det.a, 0.6 * (1.0 - smoothstep(60.0, 400.0, dist)));
		n = normalize(n + wn);
		g = max(g, lg * (1.3 - rough));
	}

	if (has_relief) {
		// Tangents from how the texture lies on the surface.
		vec3 p1 = dFdx(wpos);
		vec3 p2 = dFdy(wpos);
		vec2 t1 = dFdx(UV);
		vec2 t2 = dFdy(UV);
		vec3 q1 = cross(p2, N);
		vec3 q2 = cross(N, p1);
		vec3 T = q1 * t1.x + q2 * t2.x;
		vec3 B = q1 * t1.y + q2 * t2.y;
		float flip = dot(cross(p1, p2), N) < 0.0 ? -1.0 : 1.0;
		float m = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-20)) * flip;
		vec2 r = textureGrad(relief_tex, uv, uvx, uvy).xy * 2.0 - 1.0;
		n = normalize(n + (T * m * r.x - B * m * r.y) * relief_strength);
	}

	float wall_gloss = 0.0;
	if (wall_layer >= 0) {
		vec3 dx = dFdx(wpos);
		vec3 dy = dFdy(wpos);
		vec3 tri = pow(abs(N), vec3(6.0));
		tri /= tri.x + tri.y + tri.z;
		vec3 slope = vec3(0.0);
		vec2 cr = vec2(0.0);
		if (tri.x > 0.04) {
			vec4 w = wall_grain(vec2(wpos.z, -wpos.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y));
			slope += vec3(0.0, -w.y, w.x) * tri.x;
			cr += w.zw * tri.x;
		}
		if (tri.y > 0.04) {
			vec4 w = wall_grain(wpos.xz, dx.xz, dy.xz);
			slope += vec3(w.x, 0.0, w.y) * tri.y;
			cr += w.zw * tri.y;
		}
		if (tri.z > 0.04) {
			vec4 w = wall_grain(vec2(wpos.x, -wpos.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y));
			slope += vec3(w.x, -w.y, 0.0) * tri.z;
			cr += w.zw * tri.z;
		}
		cr /= tri.x * step(0.04, tri.x) + tri.y * step(0.04, tri.y) + tri.z * step(0.04, tri.z);
		// Not on the glass.
		float solid = wall_glass ? smoothstep(0.2, 0.7, wall_h) : 1.0;
		n = normalize(n + slope * solid);
		detail *= mix(1.0, cr.x, wall_params.z * solid);
		wall_gloss = wall_params.w * (1.0 - cr.y) * solid;
		g = max(g, wall_gloss);
	}

	// Relief light: what the sun gives these bumps against the flat surface.
	float amb = 1.0 - sun_share;
	float flat_light = amb + sun_share * max(dot(N, S), 0.0);
	float lit = amb * (0.75 + 0.25 * n.y) / (0.75 + 0.25 * N.y) + sun_share * max(dot(n, S), 0.0);
	float relief = clamp(lit / max(flat_light, 0.12), 0.35, 2.0);

	// Snow lets light through: softer shade, and blue in it.
	float sn_w = clamp(snowish, 0.0, 1.0);
	float r_s = mix(relief * shade, 1.0 + (relief * shade - 1.0) * 0.9, sn_w);
	vec3 rel = mix(vec3(r_s), pow(vec3(r_s), vec3(1.1, 1.0, 0.88)), sn_w);
	vec3 c = base * detail * baked * rel;

	// Glint: the sun on gloss, and the sky at a low angle. The baked light
	// says how much sun gets here.
	float sun_here = clamp(dot(baked, vec3(0.3333)) * 1.2, 0.0, 1.0);
	vec3 H = normalize(V + S);
	float fres = 0.04 + 0.96 * pow(1.0 - max(dot(n, V), 0.0), 5.0);
	if (g > 0.01) {
		float power = mix(8.0, 180.0, g);
		float spec = pow(max(dot(n, H), 0.0), power) * (power + 8.0) / 25.0 * step(0.0, dot(N, S));
		c += sun_color * spec * g * fres * sun_here * 1.5;
		c = mix(c, srgb_to_linear(sky_color) * mix(0.4, 1.0, sun_here), clamp(fres * g * 0.8, 0.0, 0.6));
	}
	if (wall_glass) {
		// Windows: the sky in them, more at a glancing angle, less where the
		// original's light says it is dark.
		float pane = 1.0 - smoothstep(0.1, 0.45, wall_h);
		// Each pane sits a little differently.
		vec3 gn = normalize(N + (vec3(hash13(floor(wpos / 9.0)), hash13(floor(wpos / 9.0) + 5.0), hash13(floor(wpos / 9.0) + 9.0)) - 0.5) * 0.05);
		vec3 rd = reflect(-V, gn);
		float gf = 0.1 + 0.9 * pow(1.0 - max(dot(gn, V), 0.0), 5.0);
		vec3 sky = srgb_to_linear(sky_color) * mix(0.25, 1.0, smoothstep(-0.05, 0.3, rd.y));
		float there = mix(0.25, 1.0, sun_here);
		c = mix(c, sky * there, pane * clamp(gf, 0.0, 0.7));
		c += sun_color * pow(max(dot(rd, S), 0.0), 400.0) * pane * sun_here * 2.0;
	}
	if (snowish > 0.01 && dist < 70.0) {
		// Snow crystals: a few tiny facets flash as you pass.
		vec3 cell = floor(wpos * 16.0);
		float r1 = hash13(cell);
		vec3 facet = normalize(vec3(r1, hash13(cell + 17.0), hash13(cell + 41.0)) * 2.0 - 1.0);
		float flash = smoothstep(0.99, 1.0, abs(dot(facet, H))) * (1.0 - smoothstep(15.0, 70.0, dist));
		c += sun_color * flash * snowish * sun_here * 0.9;
	}

	ALBEDO = c;
	EMISSION = c;
	METALLIC = 0.0;
	ROUGHNESS = 1.0;
}

void light() {
	float facing = smoothstep(0.0, 0.25, dot(NORMAL, LIGHT));
	float shade = (1.0 - ATTENUATION) * facing * shadow_strength;
	DIFFUSE_LIGHT -= shade * (vec3(1.0) - (vec3(1.0) - shadow_tint) * 0.5);
}
