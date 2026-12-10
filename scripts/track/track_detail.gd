class_name TrackDetail
extends RefCounted
## High detail for the tracks: new ground materials over the original layout,
## relief on walls and cliffs, and sharpened textures where there are some.
##
## The original's textures keep deciding where things are and what colour
## they are. For each one that is ground, a splat map is worked out from its
## colours when the track loads (tarmac is the dark grey, sand the yellow, and
## so on; RULES below), and track_detail.gdshader lays the materials in
## assets/ground (CC0) over it at close range. Walls, signs and rock take
## their relief from their own texture's brightness.
##
## Sharpened textures (tools/upscale_textures.py) are read from hd_textures/
## next to the project or the program; without them the originals are used.

enum Quality { OFF, MEDIUM, HIGH }
const QUALITY_NAMES := ["Original", "Medium", "High"]

const LAYERS := ["sand", "gravel", "asphalt", "snow", "mud", "rock"]
enum { SAND, GRAVEL, ASPHALT, SNOW, MUD, ROCK }
## Tile size and relief depth in world units (about 5 to the metre), normal
## strength, gloss.
const LAYER_PARAMS: Array[Vector4] = [
	Vector4(26, 0.35, 1.0, 0.0),
	Vector4(22, 0.2, 1.1, 0.05),
	Vector4(14, 0.08, 1.0, 0.3),
	Vector4(30, 0.6, 1.0, 0.12),
	Vector4(16, 0.4, 1.1, 0.25),
	Vector4(40, 0.6, 1.3, 0.08),
]

## Ground, by track folder and texture name (wildcards; first match wins):
## which materials, each with the colour it has in the original texture. Keys
## besides "mix": bias (read the old texture coarser), relief (its own
## relief's strength), gloss.
const SAND_C := Color8(236, 202, 130)
const WSAND_C := Color8(208, 190, 152)
const TAR_C := Color8(62, 60, 50)
const REDROCK_C := Color8(104, 70, 66)
const SNOW_C := Color8(222, 228, 236)
const SNOWTAR_C := Color8(128, 130, 134)
const MUD_C := Color8(66, 44, 26)
const ALPROCK_C := Color8(92, 92, 104)
const ICE_C := Color8(160, 190, 215)
const RULES := {
	"desert": [
		["sandt3dcopy", {"mix": [[SAND, SAND_C]], "bias": 2.0}],
		["wsandtiled2", {"mix": [[GRAVEL, WSAND_C]], "bias": 1.5}],
		["wsandtiled*", {"mix": [[GRAVEL, WSAND_C], [SAND, SAND_C]], "bias": 1.0}],
		["redrock*", {"mix": [[ROCK, REDROCK_C]], "relief": 1.3}],
		["road*", {"mix": [[ASPHALT, TAR_C], [SAND, SAND_C], [ROCK, REDROCK_C]]}],
		["startline*", {"mix": [[ASPHALT, TAR_C], [SAND, SAND_C], [ROCK, REDROCK_C]]}],
	],
	"alpine": [
		["al_tx_ice", {"mix": [], "relief": 0.5, "gloss": 0.85}],
		["al_tx_ice_snow*", {"mix": [], "relief": 0.5, "gloss": 0.6}],
		["icey_snow_base*", {"mix": [[SNOW, SNOW_C]], "bias": 2.0}],
		["al_tx_snow_base*", {"mix": [[SNOW, SNOW_C]], "bias": 2.0}],
		["*brown*_snow", {"mix": [[SNOW, SNOW_C], [ROCK, MUD_C]], "bias": 1.0}],
		["al_tx_road*", {"mix": [[ASPHALT, SNOWTAR_C], [SNOW, SNOW_C]]}],
		["al_tx_gravel_snow*", {"mix": [[ASPHALT, SNOWTAR_C], [SNOW, SNOW_C]]}],
		["al_tx_mud_road_snow*", {"mix": [[MUD, MUD_C], [SNOW, SNOW_C]]}],
		["al_tx_mudjw3_blend*", {"mix": [[MUD, Color8(120, 105, 95)], [SNOW, SNOW_C]]}],
		["al_tx_mud_area*", {"mix": [[ROCK, Color8(150, 150, 150)], [MUD, Color8(95, 75, 65)]], "relief": 0.7}],
		["al_tx_mud*", {"mix": [[MUD, MUD_C]], "bias": 0.5}],
		["al_tx_water_rock*", {"mix": [[ROCK, ALPROCK_C]], "relief": 1.0, "gloss": 0.35}],
		["al_tx_rock4tosnow", {"mix": [[ROCK, ALPROCK_C], [SNOW, SNOW_C]], "relief": 0.8}],
		["al_tx_snow_cliff*", {"mix": [[ROCK, Color8(130, 128, 122)], [SNOW, SNOW_C]], "relief": 1.0}],
		["al_tx_dark_rock*", {"mix": [[ROCK, ALPROCK_C]], "relief": 1.2}],
		["al_tx_ice*join", {"mix": [[ROCK, ALPROCK_C], [SNOW, SNOW_C]], "relief": 0.8}],
		["al_tx_icensnow*", {"mix": [[ROCK, ALPROCK_C], [SNOW, SNOW_C]], "relief": 0.8}],
		["al_tx_hwy_mud_cliff*", {"mix": [[ROCK, ALPROCK_C]], "relief": 1.0}],
	],
}
## Not walls: lamps and the like, left alone.
const PLAIN := ["*halogen*", "*_bg_*", "*bgobject*", "*sky*"]

## Side of the splat maps, in pixels.
const SPLAT_SIZE := 128

static var _shader: Shader
static var _details: Texture2DArray
static var _normals: Texture2DArray
static var _cache_folder := ""
static var _cache := {}   # texture name -> {"tex", "splat", "relief"}


static func supported() -> bool:
	return not TrackLighting.is_compatibility()


## Whether this track has been given high detail.
static func has_track(folder: String) -> bool:
	return RULES.has(folder.to_lower())


## The material for one of the track's textures, or null to keep the plain
## one. original is the texture from the player's install.
static func material(folder: String, tex_name: String, original: Texture2D, quality: int) -> ShaderMaterial:
	if quality == Quality.OFF or original == null or not supported() or not has_track(folder):
		return null
	_load_layers()
	if _details == null:
		return null
	folder = folder.to_lower()
	if _cache_folder != folder:
		_cache.clear()
		_cache_folder = folder
	var rule := rule_for(folder, tex_name)
	var made: Dictionary = _cache.get(tex_name, {})
	if made.is_empty():
		made = _prepare(folder, tex_name, original, rule)
		_cache[tex_name] = made
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("albedo_tex", made.tex)
	mat.set_shader_parameter("detail_tex", _details)
	mat.set_shader_parameter("normal_tex", _normals)
	mat.set_shader_parameter("layer_params", LAYER_PARAMS)
	if made.splat:
		mat.set_shader_parameter("has_splat", true)
		mat.set_shader_parameter("splat_tex", made.splat)
		mat.set_shader_parameter("splat_layers", made.layers)
		# The sharpened texture is four times the size: two mips more.
		var bias: float = rule.get("bias", 0.0)
		mat.set_shader_parameter("base_bias", bias + (made.mips if bias > 0.0 else 0.0))
	if made.relief:
		mat.set_shader_parameter("has_relief", true)
		mat.set_shader_parameter("relief_tex", made.relief)
		mat.set_shader_parameter("relief_strength", rule.get("relief", 0.8))
	mat.set_shader_parameter("gloss", rule.get("gloss", 0.0))
	mat.set_shader_parameter("parallax_steps", 14 if quality == Quality.HIGH else 0)
	return mat


## What RULES says about a texture: {} for a wall or sign, and
## {"plain": true} for one to leave alone.
static func rule_for(folder: String, tex_name: String) -> Dictionary:
	var n := tex_name.strip_edges().to_lower()
	for pat: String in PLAIN:
		if n.match(pat):
			return {"plain": true}
	for r: Array in RULES.get(folder, []):
		if n.match(r[0]):
			return r[1]
	return {}


static func _prepare(folder: String, tex_name: String, original: Texture2D, rule: Dictionary) -> Dictionary:
	var out := {"tex": original, "splat": null, "relief": null, "layers": Vector4i(-1, -1, -1, -1), "mips": 0.0}
	var img := original.get_image()
	if rule.get("plain", false):
		return out
	var sharp := _sharp_image(folder, tex_name)
	if sharp:
		out.mips = log(float(sharp.get_width()) / img.get_width()) / log(2.0)
		out.tex = ImageTexture.create_from_image(sharp)
	var mix: Array = rule.get("mix", [])
	if not mix.is_empty():
		for i in mix.size():
			out.layers[i] = mix[i][0]
		out.splat = ImageTexture.create_from_image(splat_image(img, mix))
	if mix.is_empty() or rule.has("relief"):
		out.relief = _relief(sharp if sharp else img)
	return out


## Where each material of the mix is, from how near each pixel's colour is to
## the colour that material has in this texture. One channel per material.
static func splat_image(img: Image, mix: Array) -> Image:
	if mix.size() == 1:
		var one := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		one.fill(Color(1, 0, 0, 0))
		return one
	var src := img.duplicate() as Image
	src.clear_mipmaps()
	src.convert(Image.FORMAT_RGBA8)
	src.resize(SPLAT_SIZE, SPLAT_SIZE, Image.INTERPOLATE_BILINEAR)
	var data := src.get_data()
	var out := PackedByteArray()
	out.resize(SPLAT_SIZE * SPLAT_SIZE * 4)
	var cols: Array[Vector3] = []
	for m: Array in mix:
		var c: Color = m[1]
		cols.append(Vector3(c.r, c.g, c.b))
	for i in SPLAT_SIZE * SPLAT_SIZE:
		var p := Vector3(data[i * 4], data[i * 4 + 1], data[i * 4 + 2]) / 255.0
		var best := 1e9
		var ds := PackedFloat32Array()
		for c in cols:
			var d := p.distance_squared_to(c)
			ds.append(d)
			best = minf(best, d)
		var sum := 0.0
		for k in ds.size():
			ds[k] = exp((best - ds[k]) / 0.02)
			sum += ds[k]
		for k in ds.size():
			out[i * 4 + k] = int(ds[k] / sum * 255.0 + 0.5)
	var res := Image.create_from_data(SPLAT_SIZE, SPLAT_SIZE, false, Image.FORMAT_RGBA8, out)
	res.generate_mipmaps()
	return res


## A normal map from the texture's own brightness.
static func _relief(img: Image) -> Texture2D:
	var h := img.duplicate() as Image
	h.clear_mipmaps()
	if h.is_compressed():
		h.decompress()
	h.convert(Image.FORMAT_L8)
	# Coarser than the texture: the finest grain is speckle, not shape.
	var side := clampi(h.get_width(), 64, 512)
	h.resize(side, side, Image.INTERPOLATE_LANCZOS if side < h.get_width() else Image.INTERPOLATE_CUBIC)
	h.convert(Image.FORMAT_RGBA8)
	h.bump_map_to_normal_map(side / 90.0)
	h.generate_mipmaps()
	return ImageTexture.create_from_image(h)


## The sharpened copy of a texture on this PC, or null.
static func _sharp_image(folder: String, tex_name: String) -> Image:
	for root: String in [ProjectSettings.globalize_path("res://hd_textures"),
			OS.get_executable_path().get_base_dir().path_join("hd_textures"), "user://hd_textures"]:
		var path := root.path_join(folder).path_join(tex_name + ".jpg")
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(path)
			if img and not img.is_empty():
				img.generate_mipmaps()
				return img
	return null


static func _load_layers() -> void:
	if _shader:
		return
	_shader = load("res://scripts/track/track_detail.gdshader")
	var details: Array[Image] = []
	var normals: Array[Image] = []
	for l: String in LAYERS:
		var d := load("res://assets/ground/%s_detail.webp" % l) as Texture2D
		var n := load("res://assets/ground/%s_normal.webp" % l) as Texture2D
		if d == null or n == null:
			push_error("Missing ground material %s" % l)
			return
		for pair: Array in [[d, details, Image.FORMAT_RGBA8], [n, normals, Image.FORMAT_RGB8]]:
			var img := (pair[0] as Texture2D).get_image()
			if img.is_compressed():
				img.decompress()
			img.clear_mipmaps()
			img.convert(pair[2])
			img.generate_mipmaps()
			(pair[1] as Array[Image]).append(img)
	_details = Texture2DArray.new()
	_normals = Texture2DArray.new()
	if _details.create_from_images(details) != OK or _normals.create_from_images(normals) != OK:
		push_error("Could not build the ground materials")
		_details = null
