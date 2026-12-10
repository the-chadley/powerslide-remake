class_name TrackSky
extends RefCounted
## New skies for the tracks: photographed panoramas (assets/sky, CC0) in place
## of the original's painted backdrops, and haze towards the horizon. Shown
## with the track detail on Medium or High.
##
## The panoramas only lend their clouds where a track's own sky had a strong
## colour (the sunset on Devil's Elbow, the fires behind the stunt arena):
## "grade" turns them to the original's colours, from the horizon up.

## By track folder ("_night" added for the night Speedway):
##   sky      the panorama
##   energy   how bright
##   turn     degrees added to the sun's direction
##   tint     colour it is multiplied by
##   grade    [how much, colour at the horizon, colour higher up]
##   haze     [most haze (0 to 1), distance it is reached at, its colour]
##   gone     the original's sky textures, no longer drawn
##   skyline  textures with a silhouette at the bottom that stays:
##            [name, rows of sky at the top (0 to 1), brightest the silhouette is]
##   fade     textures whose top melts into the new sky: [name, clear above, solid below]
const SKIES := {
	"desert": {"sky": "rustig_koppie", "energy": 1.0, "haze": [0.4, 5000.0, Color8(222, 208, 190)]},
	"alpine": {"sky": "kloppenheim_07", "energy": 0.55, "tint": Color8(190, 208, 245), "haze": [0.45, 5000.0, Color8(104, 116, 142)]},
	"dam": {"sky": "kloofendal_48d_partly_cloudy", "energy": 0.9, "haze": [0.14, 9000.0, Color8(160, 165, 178)], "gone": ["cloud3 copy"]},
	"mf": {"sky": "industrial_sunset", "energy": 1.0, "grade": [1.0, Color8(235, 92, 14), Color8(34, 20, 56)],
		"haze": [0.35, 14000.0, Color8(120, 52, 26)], "gone": ["mf_bg_*"]},
	"mineshaft": {"sky": "qwantani_moonrise", "energy": 0.25, "tint": Color8(200, 200, 215)},
	"citytrack": {"sky": "scythian_tombs", "energy": 0.6, "tint": Color8(255, 226, 176)},
	"nutopia": {"sky": "qwantani_night", "energy": 0.3, "grade": [0.7, Color8(52, 46, 70), Color8(12, 14, 30)]},
	"speedway": {"sky": "kloofendal_38d_partly_cloudy", "energy": 0.75, "haze": [0.35, 9000.0, Color8(190, 180, 190)], "gone": ["sky_grad"]},
	"speedway_night": {"sky": "qwantani_night", "energy": 0.4, "grade": [0.8, Color8(92, 50, 24), Color8(12, 10, 14)],
		"gone": ["sw_bg_night*", "sky_grad"]},
	"stunt": {"sky": "overcast_soil", "energy": 0.6, "grade": [0.97, Color8(255, 130, 8), Color8(120, 52, 3)],
		"skyline": [["stunt_bg_stacks", 0.5, 0.14]]},
	"luge": {"sky": "mud_road", "energy": 1.0, "haze": [0.12, 20000.0, Color8(205, 212, 225)], "fade": [["bg 3", 0.02, 0.36]]},
	"foxnhound1": {"sky": "citrus_orchard_road", "energy": 1.0, "grade": [0.8, Color8(225, 70, 98), Color8(172, 108, 160)],
		"skyline": [["foxnhounds_bg_3", 0.75, 0.14]]},
	"foxnhound2": {"sky": "kloofendal_48d_partly_cloudy", "energy": 1.0, "gone": ["fh2_bg_gradient", "fh2_tx_cloud"]},
}

static var _shader: Shader
static var _skyline_shader: Shader


static func key(folder: String, night: bool) -> String:
	folder = folder.to_lower()
	return folder + "_night" if night and SKIES.has(folder + "_night") else folder


## The new sky for a track, or {} if it keeps its own.
static func entry(folder: String, night: bool) -> Dictionary:
	return SKIES.get(key(folder, night), {})


## The sky's material; to_sun turns the panorama's sun to the track's.
static func material(sky: Dictionary, to_sun: Vector3, ground: Color) -> ShaderMaterial:
	var tex := load("res://assets/sky/%s.webp" % sky.sky) as Texture2D
	if tex == null:
		return null
	if _shader == null:
		_shader = load("res://scripts/track/track_sky.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("sky_tex", tex)
	mat.set_shader_parameter("energy", sky.get("energy", 1.0))
	mat.set_shader_parameter("turn", atan2(to_sun.x, to_sun.z) + deg_to_rad(sky.get("turn", 0.0)))
	mat.set_shader_parameter("tint", sky.get("tint", Color.WHITE))
	var grade: Array = sky.get("grade", [0.0, Color.WHITE, Color.WHITE])
	mat.set_shader_parameter("grade", grade[0])
	mat.set_shader_parameter("grade_low", grade[1])
	mat.set_shader_parameter("grade_high", grade[2])
	var haze: Array = sky.get("haze", [0.0, 1.0, Color.WHITE])
	mat.set_shader_parameter("haze", minf(haze[0] * 1.6, 0.8))
	mat.set_shader_parameter("haze_color", haze[2])
	mat.set_shader_parameter("ground", ground.srgb_to_linear() * 0.5 if haze[0] == 0.0 else haze[2].srgb_to_linear())
	return mat


## The material for a backdrop texture of the original's under the new sky,
## or null for anything else.
static func backdrop(sky: Dictionary, tex_name: String, original: Texture2D) -> ShaderMaterial:
	var n := tex_name.strip_edges().to_lower()
	var top := -1.0
	var dark := 0.0
	for pat: String in sky.get("gone", []):
		if n.match(pat):
			top = 2.0
	for s: Array in sky.get("skyline", []):
		if n.match(s[0]):
			top = s[1]
			dark = s[2]
	var fade := Vector2.ZERO
	for f: Array in sky.get("fade", []):
		if n.match(f[0]):
			top = 2.0
			fade = Vector2(f[1], f[2])
	if top < 0.0 or original == null:
		return null
	if _skyline_shader == null:
		_skyline_shader = load("res://scripts/track/track_skyline.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = _skyline_shader
	mat.set_shader_parameter("albedo_tex", original)
	mat.set_shader_parameter("fade", fade)
	if top < 1.0:
		mat.set_shader_parameter("mask_tex", ImageTexture.create_from_image(skyline_mask(original.get_image(), top, dark)))
		mat.set_shader_parameter("has_mask", true)
	return mat


## White where a backdrop's silhouette is: in each column, everything below
## the first few dark pixels.
static func skyline_mask(source: Image, top: float, dark: float) -> Image:
	var img := source.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGB8)
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create_empty(w, h, false, Image.FORMAT_L8)
	for x in w:
		var start := h
		var run := 0
		for y in range(int(top * h), h):
			run = run + 1 if img.get_pixel(x, y).get_luminance() < dark else 0
			if run >= maxi(2, h / 80):
				start = y - run + 1
				break
		for y in range(start, h):
			out.set_pixel(x, y, Color.WHITE)
	return out
