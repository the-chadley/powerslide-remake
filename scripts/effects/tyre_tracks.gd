class_name TyreTracks
extends RefCounted
## Ruts the wheels press into soft ground (sand, snow, mud): a height map of
## the ground seen from above, which track_detail.gdshader reads for its
## relief and parallax. Cosmetic only; the physics never sees it.
##
## The map is kept in square tiles, made as cars first drive over them, so
## ruts stay for the whole race. The shader sees a window of WINDOW x WINDOW
## tiles around the camera, as the layers of a texture array (a tile's layer
## is its position modulo WINDOW); only tiles that changed are uploaded.
##
## A pixel is 128 where the ground is untouched, less in a rut, more on the
## ridge pushed up beside it.

const TILE := 128          # pixels
const CELL := 0.5          # world units a pixel
const WINDOW := 6
const FLAT := 128
## Cars further than this from the camera leave no ruts.
const REACH := 180.0
## Ground softer than this (RaceEffects.softness) takes ruts.
const SOFT_FROM := 0.2

class Tile:
	var px := PackedByteArray()
	var dirty := true

var texture := Texture2DArray.new()
## Materials to tell where the window is (TrackDetail's).
var materials: Array[ShaderMaterial] = []

var _tiles := {}   # Vector2i -> Tile
var _origin := Vector2i(1 << 20, 0)
var _last := {}    # car * 4 + wheel -> last contact
var _flat := PackedByteArray()
var _made := false


func _init() -> void:
	_flat.resize(TILE * TILE)
	_flat.fill(FLAT)


## The texture is only made once there is something to show it on.
func use_materials(mats: Array[ShaderMaterial]) -> void:
	materials = mats
	if mats.is_empty():
		return
	if not _made:
		var blank := Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8, _flat)
		var layers: Array[Image] = []
		for i in WINDOW * WINDOW:
			layers.append(blank)
		texture.create_from_images(layers)
		_made = true
	for m in mats:
		m.set_shader_parameter("tracks_tex", texture)
		m.set_shader_parameter("has_tracks", true)
		m.set_shader_parameter("tracks_origin", _origin)


func active() -> bool:
	return _made and not materials.is_empty()


func clear() -> void:
	_tiles.clear()
	_last.clear()
	_origin = Vector2i(1 << 20, 0)   # uploads the whole window again


func lift(key: int) -> void:
	_last.erase(key)


## A wheel (key: car * 4 + wheel) is on the ground here.
func roll(key: int, at: Vector3, half_width: float, depth: float, camera: Vector3) -> void:
	if not active() or not at.is_finite():
		return
	if depth <= 0.0 or absf(at.x - camera.x) > REACH or absf(at.z - camera.z) > REACH:
		_last.erase(key)
		return
	var b := Vector2(at.x, at.z) / CELL
	if not _last.has(key):
		_last[key] = b
		return
	var a: Vector2 = _last[key]
	var len2 := a.distance_squared_to(b)
	if len2 < 1.0:
		return
	_last[key] = b
	if len2 > 1600.0:
		return   # put back on the track
	_stamp(a, b, half_width / CELL, clampf(depth, 0.0, 1.0))


func _stamp(a: Vector2, b: Vector2, half: float, depth: float) -> void:
	var outer := half * 1.9 + 0.5
	var x0 := floori(minf(a.x, b.x) - outer)
	var x1 := ceili(maxf(a.x, b.x) + outer)
	var y0 := floori(minf(a.y, b.y) - outer)
	var y1 := ceili(maxf(a.y, b.y) + outer)
	var d := (b - a)
	var length := d.length()
	d /= length
	var rut := FLAT - int(120.0 * depth)
	var ridge := FLAT + int(70.0 * depth)
	var tile: Tile = null
	var tile_at := Vector2i(1 << 20, 0)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var rx := x + 0.5 - a.x
			var ry := y + 0.5 - a.y
			var along := rx * d.x + ry * d.y
			if along < -0.5 or along > length + 0.5:
				continue
			var off := absf(rx * d.y - ry * d.x)
			if off > outer:
				continue
			var t := Vector2i(x >> 7, y >> 7)
			if t != tile_at:
				tile_at = t
				tile = _tiles.get(t)
				if tile == null:
					tile = Tile.new()
					tile.px = _flat.duplicate()
					_tiles[t] = tile
				tile.dirty = true
			var i := (y & 127) * TILE + (x & 127)
			var now := tile.px[i]
			if off < half:
				# The rut, rounded towards its edges.
				var e := off / half
				var h := rut + int((FLAT - rut) * e * e * 0.6)
				if h < now:
					tile.px[i] = h
			elif now >= FLAT - 30:
				var e := 1.0 - absf((off - half) / (outer - half) * 2.0 - 1.0)
				var h := FLAT + int((ridge - FLAT) * e)
				if h > now:
					tile.px[i] = h


## Once a frame: follow the camera and upload what changed.
func update(camera: Vector3) -> void:
	if not active():
		return
	var size := TILE * CELL
	var o := Vector2i((Vector2(camera.x, camera.z) / size).round()) - Vector2i.ONE * (WINDOW / 2)
	var moved := o != _origin
	for ty in range(o.y, o.y + WINDOW):
		for tx in range(o.x, o.x + WINDOW):
			var t := Vector2i(tx, ty)
			var entered := moved and not Rect2i(_origin, Vector2i.ONE * WINDOW).has_point(t)
			var tile: Tile = _tiles.get(t)
			if not entered and (tile == null or not tile.dirty):
				continue
			var img := Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8, tile.px if tile else _flat)
			texture.update_layer(img, posmod(ty, WINDOW) * WINDOW + posmod(tx, WINDOW))
			if tile:
				tile.dirty = false
	if moved:
		_origin = o
		for m in materials:
			m.set_shader_parameter("tracks_origin", o)


func tile_count() -> int:
	return _tiles.size()
