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
## relief's strength), gloss, scatter (false: no stones or grass).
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
	"dam": [
		["dam_tx_cracked_redmud", {"mix": [[MUD, Color8(128, 128, 128)]], "relief": 1.2}],
		["dam_tx_dirt_road_rough*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "bias": 1.0}],
		["dam_tx_dirt_road*", {"mix": [[SAND, Color8(160, 135, 115)], [GRAVEL, Color8(75, 58, 42)]]}],
		["dam_tx_dirtjw2", {"mix": [[MUD, Color8(128, 128, 128)]]}],
		["dam_tx_grav*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "bias": 0.5}],
		["dam_tx_dam_raceline*_blend", {"mix": [[MUD, Color8(128, 128, 128)]], "relief": 1.0}],
		["dam_tx_dam_raceline*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 1.0}],
		["dam_tx_startline*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.8}],
		["dam_tx_pipe_*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 1.0}],
		["dam_tx_tunnel_ground*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6}],
		["mf_tx_cliff*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
		["dam_tx_here_warze2", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
	],
	"mf": [
		["mf_tx_road_gravel_trashed", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "bias": 1.0}],
		["mf_tx_road*", {"mix": [[ASPHALT, Color8(118, 112, 108)], [GRAVEL, Color8(82, 74, 68)]]}],
		["mf_tx_startfinish*", {"mix": [[ASPHALT, Color8(118, 112, 108)], [GRAVEL, Color8(82, 74, 68)]]}],
		["mf_tx_carpark*", {"mix": [[ASPHALT, Color8(128, 128, 128)]]}],
		["mf_tx_mud", {"mix": [[MUD, Color8(128, 128, 128)]], "bias": 0.5}],
		["mf_tx_gravelmud*", {"mix": [[ASPHALT, Color8(95, 88, 82)], [MUD, Color8(78, 60, 46)]]}],
		["mf_tx_gravel_leaves*", {"mix": [[ASPHALT, Color8(95, 92, 85)], [GRAVEL, Color8(62, 50, 42)]]}],
		["mf_tx_cliff_o_mud*", {"mix": [[ROCK, Color8(125, 115, 95)], [MUD, Color8(88, 68, 52)]], "relief": 0.8}],
		["mf_tx_cliff*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
	],
	"mineshaft": [
		["ms_tx_road_gravel", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "bias": 0.5}],
		["ms_tx_road_start*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.7}],
		["ms_tx_road_*", {"mix": [[ASPHALT, Color8(85, 82, 75)], [GRAVEL, Color8(140, 118, 95)]]}],
		["ms_tx_railway*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.9}],
		["ms_tx_rock_wall_lightbrown_blend", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "bias": 0.5}],
		["ms_tx_outside_g*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "bias": 0.5}],
		["ms_tx_outside_looseore*", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["ms_tx_ore_blend", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["ms_tx_smallcave_gravel*", {"scatter": false, "mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["ms_tx_tunnel_gravel*", {"scatter": false, "mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["ms_tx_cave_slime*", {"mix": [[MUD, Color8(128, 128, 128)]], "scatter": false, "gloss": 0.6}],
		["ms_tx_cave_dirt_slime*", {"mix": [[MUD, Color8(128, 128, 128)]], "scatter": false, "gloss": 0.4}],
		["ms_tx_cave_dirt_gravel*", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["ms_tx_cave_dirt*", {"mix": [[MUD, Color8(128, 128, 128)]], "scatter": false, "bias": 0.5}],
		["ms_tx_cave_mud*", {"mix": [[MUD, Color8(128, 128, 128)]], "scatter": false, "bias": 0.5, "gloss": 0.35}],
		["ms_tx_tunnel_ground*", {"mix": [[ASPHALT, Color8(128, 128, 128)]]}],
		["ms_tx_steel_bridge*", {"mix": [], "relief": 0.6, "gloss": 0.2}],
		["ms_tx_rock_*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
		["ms_tx_cave_rock*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
		["ms_tx_mine_*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.0}],
		["ms_tx_outside_internal_wall*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.0}],
	],
	"speedway": [
		["grass", {"mix": [[MUD, Color8(128, 128, 128)]], "bias": 0.5}],
		["outer_final2*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "scatter": false, "relief": 0.6}],
		["middle_final*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "scatter": false, "relief": 0.6}],
		["center_dirt", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "scatter": false, "relief": 0.5}],
		["inside2p", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "scatter": false, "relief": 0.6}],
	],
	"stunt": [
		["stunt_tx_bitumen", {"mix": [[ASPHALT, Color8(128, 128, 128)]]}],
		["stunt_tx_dirt*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.6}],
		["stunt_tx_cliff*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
		["stunt_tx_concrete", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6}],
		["stunt_tx_opensewer*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6}],
		["stunt_tx_footpath*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.8}],
	],
	"luge": [
		["luge_tx_snow_base*", {"mix": [[SNOW, Color8(128, 128, 128)]], "bias": 2.0}],
		["luge_tx_markerlines", {"mix": [[SNOW, Color8(128, 128, 128)]]}],
		["luge_tx_ice", {"mix": [], "relief": 0.5, "gloss": 0.8}],
		["luge_tx_cliff*", {"mix": [[SNOW, Color8(225, 225, 235)], [ROCK, Color8(95, 92, 105)]], "relief": 1.0}],
	],
	"foxnhound1": [
		["foxnhounds_tx_concrete*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6}],
		["foxnhounds_tx_footpath*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.8}],
	],
	"foxnhound2": [
		["fh2_tx_dirt", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["fh2_tx_slime*", {"mix": [[MUD, Color8(128, 128, 128)]], "gloss": 0.6}],
	],
	"citytrack": [
		["rc_tx_ground_road*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.4}],
		["rc_tx_ground_sidewalk", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 1.0}],
		["rc_tx_ground_footpath*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.8}],
		["rc_tx_ground_concrete", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6}],
		["rc_tx_carparkfloor*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "gloss": 0.25}],
		["rc_tx_dirtditch*", {"mix": [[MUD, Color8(128, 128, 128)]], "relief": 0.6}],
		["rc_tx_newpark*", {"mix": [[MUD, Color8(128, 128, 128)]], "bias": 0.5}],
		["rc_tx_opensewer_ground*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.8}],
		["rc_tx_opensewer_rubble", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.8}],
		["rc_tx_ground_rock", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.0}],
	],
	"nutopia": [
		["nu_tx_road_gravel", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["nu_tx_road_*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.7, "gloss": 0.3}],
		["nu_tx_tunnel_road", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6}],
		["nu_tx_startfinish*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.6, "gloss": 0.3}],
		["nu_tx_groove", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 1.0, "gloss": 0.35}],
		["nu_tx_ground_sidewalk*", {"mix": [[ASPHALT, Color8(128, 128, 128)]], "relief": 0.8}],
		["nu_tx_cave_dirt", {"mix": [[MUD, Color8(128, 128, 128)]], "scatter": false, "bias": 0.5}],
		["nu_tx_dirt_road_rough*", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["nu_tx_dirt_road*", {"mix": [[SAND, Color8(175, 155, 130)], [GRAVEL, Color8(110, 95, 75)]]}],
		["nu_tx_dirtgravel", {"mix": [[GRAVEL, Color8(128, 128, 128)]]}],
		["nu_tx_swamp*", {"mix": [[GRAVEL, Color8(128, 128, 128)]], "relief": 0.9}],
		["nu_tx_bridge_blend*", {"mix": [], "relief": 1.0}],
		["nu_tx_cliff*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.2}],
		["nu_tx_rock*", {"mix": [[ROCK, Color8(128, 128, 128)]], "relief": 1.0}],
	],
}
## Not walls: lamps and the like, left alone.
const PLAIN := ["*halogen*", "*_bg_*", "*bgobject*", "*sky*"]

## Buildings and other made things get the grain of what they are made of
## (assets/walls), by texture name (wildcards; first match wins, so signs and
## painted pictures come first, as NONE). Besides the material: deep (how far
## dark bits such as windows are set back, in world units), glass (true: the
## dark bits reflect the sky), turn (true: the grain runs level).
const WALL_LAYERS := ["concrete", "wood", "metal", "stone", "plaster"]
enum { CONCRETE, WOOD, METAL, STONE, PLASTER, NONE }
## Tile size in world units (about 5 to the metre), normal strength, colour
## strength, gloss.
const WALL_PARAMS: Array[Vector4] = [
	Vector4(13, 1.3, 1.0, 0.0),
	Vector4(9, 1.3, 1.0, 0.04),
	Vector4(16, 1.2, 1.0, 0.3),
	Vector4(9, 1.1, 0.9, 0.0),
	Vector4(16, 1.2, 1.0, 0.06),
]
const WALLS := [
	[NONE, {}, ["*sign*", "*billboard*", "*logo*", "*graf*", "*_code", "*cheat*", "*wanted*", "defaulttexture",
		"*light*", "*clock_face*", "*whatson*", "*ticketmachines*", "*timetable*", "*finish*", "*marker*", "*vine*",
		"*tarp*", "*snowtop*", "*waterfall*", "*snake*", "*level_3*", "*city_central*", "*background*",
		"*timer*", "*sky*", "*mountains*", "*cloud*", "*arrow*", "mf_tx_fences*", "*treerings*", "*bark0*", "*seats_*", "lights"]],
	# Dark windows in bright buildings.
	[PLASTER, {"deep": 1.2, "glass": true}, ["rc_tx_residential_*window*", "rc_tx_smallshops1c_wallwindow", "rc_tx_smallshops1b_front",
		"rc_tx_smallshops3a_windows", "rc_tx_firestation_*", "rc_tx_casino_walltop", "rc_tx_museum_*level"]],
	[STONE, {"deep": 0.8, "glass": true}, ["rc_tx_smallshops1a_*win"]],
	[CONCRETE, {"deep": 1.6, "glass": true}, ["rc_tx_corporate1_outer_wall", "rc_tx_corporate2_uppertile*", "rc_tx_corporate3_window*",
		"rc_tx_genericbuilding*", "rc_tx_corporate7_window", "rc_tx_corporate8_window", "rc_tx_technologycentre_uppertile",
		"rc_tx_smallshops2b_win", "rc_tx_smallshops2b_centreglass"]],
	[METAL, {"deep": 0.6, "glass": true}, ["fact_wins", "stunt_tx_window", "stunt_tx_steel_wall_windows", "ms_tx_crusher_second_floor",
		"*hex_window*", "*hexwindows*", "*neptuneplaza_window*", "*micro_cola_window", "gs3_glass*", "*crane_window*"]],
	[CONCRETE, {"deep": 0.4, "glass": true}, ["stunt_tx_warehouse_viewing", "gs_o_wall*"]],
	# Wood.
	[WOOD, {"deep": 0.4, "turn": true}, ["al_tx_chalet*", "al_tx_hutside*", "luge_tx_chalet*", "*police_woodfloor*"]],
	[WOOD, {"deep": 0.4}, ["mf_tx_shed*", "*_shedwood*", "*pumpshed*", "*woodb*", "*wood*", "*hut_underoof*", "luge_tx_fence", "*bridge_rail*",
		"mf_tx_bridge_left", "mf_tx_bridge_right", "rc_tx_cinema_centrewins", "rc_tx_smallshops1c_door", "seating1f", "seats", "wr_roof",
		"ms_tx_support*", "luge_tx_bridge", "*_wood_x_beams"]],
	# Brick and stone.
	[STONE, {"deep": 0.5}, ["hs_*", "church*", "warechurch", "wl_bricks", "wtow_sides", "*brick*", "*bridge_rock*", "*carpark_innerwall*", "*police_wall*",
		"*museum_roof*", "*casino_wallmid*", "*casino_entry*", "al_tx_bridge*", "*corporate7_ damaged*", "*technologycentre_con*",
		"nu_tx_cliff*", "*corporate2_tiled*", "ms_tx_retainning_wall"]],
	# Metal.
	[METAL, {"deep": 0.35}, ["fact_*", "red roof", "tk_side", "wr_*", "metal15", "aircon", "stunt_tx_*steel*", "stunt_tx_galv*", "stunt_tx_warehouse_lower",
		"stunt_tx_train", "stunt_tx_walkway*", "stunt_tx_lift", "*galvanised*", "*armco*", "*shed*", "*steel*", "*tin3*", "*vent*", "*aircon*",
		"*iron*", "*conveyor*", "*conveyer*", "*truck*", "*train*", "*metal*", "*crane*", "*lift*", "*door*", "*pipe*", "*beam*", "*girder*", "*duct*",
		"*grill*", "*raterpilla*", "*snowplow*", "*garagedoor*", "*radioactive*", "*monorail*", "*fan_*", "*fence*", "*reinforce*", "*dumpster*",
		"*phone*", "*bin_*", "*postbox*", "*signalbox*", "*trafficlight*", "*aluminium*", "*smallshops1b_roof*", "*worldtrade_wall*", "speed_w_walls*",
		"roof_hole", "gs7_*", "nu_tx_*", "fh2_tx_*", "foxnhounds_tx_tall*", "foxnhounds_tx_groove", "foxnhounds_tx_corp*", "*neutopia*",
		"*tunnel_wall_blue*", "lt_pole", "*trnsptble*", "*halogen*", "*_hut_gutter*"]],
	# Painted walls.
	[PLASTER, {}, ["shp_*", "*residential*", "*smallshops*", "*corporate7*", "*cinema*", "*casino*", "*firestation*", "*shoppingcenter*",
		"foxnhounds_tx_yellow*", "*constructionwall*", "ms_tx_crusher_lower*"]],
	# The rest of these tracks' walls.
	[CONCRETE, {}, ["rc_tx_*", "dam_tx_*", "ms_tx_*", "mf_tx_tunnel*", "stunt_tx_*", "foxnhounds_tx_*", "wtow_*", "divider*", "barriersigns",
		"al_tx_tunnel*", "al_tx_barrier", "*wall*", "*cement*", "terraced*", "under_roof*", "concrete*", "sign_backs", "stack32"]],
]

## Side of the splat maps, in pixels.
const SPLAT_SIZE := 128

static var _shader: Shader
static var _details: Texture2DArray
static var _normals: Texture2DArray
static var _walls: Texture2DArray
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
	if made.wall >= 0:
		var wall: Dictionary = made.wall_rule
		mat.set_shader_parameter("wall_tex", _walls)
		mat.set_shader_parameter("wall_layer", made.wall)
		mat.set_shader_parameter("wall_params", WALL_PARAMS[made.wall])
		mat.set_shader_parameter("wall_turn", wall.get("turn", false))
		if made.height:
			mat.set_shader_parameter("has_height", true)
			mat.set_shader_parameter("height_tex", made.height)
			mat.set_shader_parameter("height_range", made.range)
			mat.set_shader_parameter("wall_depth", wall.get("deep", 0.0) if quality == Quality.HIGH else 0.0)
			mat.set_shader_parameter("wall_glass", wall.get("glass", false))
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


## What a wall, building or other made thing is made of: [material, {...}] as
## in WALLS, or [] for nothing in particular.
static func wall_for(folder: String, tex_name: String) -> Array:
	if not rule_for(folder, tex_name).is_empty():
		return []
	var n := tex_name.strip_edges().to_lower()
	for w: Array in WALLS:
		for pat: String in w[2]:
			if n.match(pat):
				return [] if w[0] == NONE else [w[0], w[1]]
	return []


static func _prepare(folder: String, tex_name: String, original: Texture2D, rule: Dictionary) -> Dictionary:
	var out := {"tex": original, "splat": null, "relief": null, "layers": Vector4i(-1, -1, -1, -1), "mips": 0.0,
		"wall": -1, "wall_rule": {}, "height": null, "range": Vector2(0, 1)}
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
	var wall := wall_for(folder, tex_name)
	if not wall.is_empty() and _walls:
		out.wall = wall[0]
		out.wall_rule = wall[1]
		if wall[1].has("deep"):
			_set_height(out, sharp if sharp else img)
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


## How far out each bit of a wall stands: the texture's brightness, and the
## range it spans.
static func _set_height(out: Dictionary, img: Image) -> void:
	var h := img.duplicate() as Image
	h.clear_mipmaps()
	if h.is_compressed():
		h.decompress()
	h.convert(Image.FORMAT_L8)
	var tiny := h.duplicate() as Image
	tiny.resize(32, 32, Image.INTERPOLATE_LANCZOS)
	var all := tiny.get_data()
	all.sort()
	var lo := all[all.size() / 20] / 255.0
	var hi := all[all.size() * 3 / 4] / 255.0
	if hi - lo < 0.06:
		return   # nothing stands out
	var side := clampi(h.get_width(), 64, 256)
	h.resize(side, side, Image.INTERPOLATE_LANCZOS)
	h.generate_mipmaps()
	out.height = ImageTexture.create_from_image(h)
	out.range = Vector2(lo, hi)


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
			OS.get_executable_path().get_base_dir().path_join("hd_textures"),
			OS.get_executable_path().get_base_dir().path_join("../../../hd_textures").simplify_path(), "user://hd_textures"]:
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
	var walls: Array[Image] = []
	for l: String in WALL_LAYERS:
		var img := (load("res://assets/walls/%s.webp" % l) as Texture2D).get_image()
		if img.is_compressed():
			img.decompress()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		walls.append(img)
	_walls = Texture2DArray.new()
	if _walls.create_from_images(walls) != OK:
		_walls = null
	_details = Texture2DArray.new()
	_normals = Texture2DArray.new()
	if _details.create_from_images(details) != OK or _normals.create_from_images(normals) != OK:
		push_error("Could not build the ground materials")
		_details = null
