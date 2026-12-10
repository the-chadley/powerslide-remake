class_name TyreTracks
extends RefCounted
## Ruts the wheels press into soft ground (sand, snow, mud): a height map of
## the ground seen from above, which track_detail.gdshader reads for its
## relief and parallax. Cosmetic only; the physics never sees it.
##
## The map is kept in square tiles, made as cars first drive over them, all
## round the track, so ruts stay for the whole race. The shader sees a window
## of WINDOW x WINDOW tiles around the camera, as the layers of a texture
## array (a tile's layer is its position modulo WINDOW); only tiles that
## changed are uploaded. There are two such maps: a fine one for nearby, and
## one FAR times coarser so ruts can be seen a long way off.
##
## A pixel is 128 where the ground is untouched, less in a rut, more on the
## ridge pushed up beside it.

const TILE := 128          # pixels
const CELL := 0.5          # world units a pixel
const WINDOW := 16
const FAR := 4
const FLAT := 128
## Ground softer than this (RaceEffects.softness) takes ruts.
const SOFT_FROM := 0.2

## One map.
class Level:
	var cell := CELL
	var texture := Texture2DArray.new()
	var tiles := {}    # Vector2i -> PackedByteArray
	var dirty := {}    # Vector2i of tiles to upload
	var marked := {}   # layers of the texture that aren't flat
	var origin := Vector2i(1 << 20, 0)

	func _init(size: float) -> void:
		cell = size

	## Presses a rut from a to b (pixels). ridge: with ridges beside it.
	func stamp(a: Vector2, b: Vector2, half: float, depth: float, ridges: bool, flat: PackedByteArray) -> void:
		var outer := half * 1.9 + 0.5 if ridges else half + 0.5
		var x0 := floori(minf(a.x, b.x) - outer)
		var x1 := ceili(maxf(a.x, b.x) + outer)
		var y0 := floori(minf(a.y, b.y) - outer)
		var y1 := ceili(maxf(a.y, b.y) + outer)
		var d := (b - a)
		var length := d.length()
		d /= length
		var rut := FLAT - int(120.0 * depth)
		var ridge := FLAT + int(70.0 * depth)
		# One tile at a time, so each is changed in place.
		for ty in range(y0 >> 7, (y1 >> 7) + 1):
			for tx in range(x0 >> 7, (x1 >> 7) + 1):
				var t := Vector2i(tx, ty)
				var had := tiles.has(t)
				var px: PackedByteArray = tiles[t] if had else flat.duplicate()
				var changed := false
				tiles[t] = null   # so px isn't shared, and isn't copied
				for y in range(maxi(y0, ty * TILE), mini(y1, ty * TILE + TILE - 1) + 1):
					for x in range(maxi(x0, tx * TILE), mini(x1, tx * TILE + TILE - 1) + 1):
						var rx := x + 0.5 - a.x
						var ry := y + 0.5 - a.y
						var along := rx * d.x + ry * d.y
						if along < -0.5 or along > length + 0.5:
							continue
						var off := absf(rx * d.y - ry * d.x)
						if off > outer:
							continue
						var i := (y & 127) * TILE + (x & 127)
						var now := px[i]
						if off < half:
							# The rut, rounded towards its edges.
							var e := off / half
							var h := rut + int((FLAT - rut) * e * e * 0.6)
							if h < now:
								px[i] = h
								changed = true
						elif ridges and now >= FLAT - 30:
							var e := 1.0 - absf((off - half) / (outer - half) * 2.0 - 1.0)
							var h := FLAT + int((ridge - FLAT) * e)
							if h > now:
								px[i] = h
								changed = true
				if changed or had:
					tiles[t] = px
				else:
					tiles.erase(t)
				if changed:
					dirty[t] = true


var near := Level.new(CELL)
var far := Level.new(CELL * FAR)
## Materials to tell where the window is (TrackDetail's).
var materials: Array[ShaderMaterial] = []
## Press the ruts on a worker thread, so a field of cars costs the race
## nothing (off for tests, which look at once).
var threaded := false

var _last := {}    # car * 4 + wheel -> last contact
var _queue := []   # [from, to, half width, depth], waiting for the thread
var _task := -1
var _flat := PackedByteArray()
var _flat_image: Image
var _made := false


func _init() -> void:
	_flat.resize(TILE * TILE)
	_flat.fill(FLAT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


## The textures are only made once there is something to show them on.
func use_materials(mats: Array[ShaderMaterial]) -> void:
	materials = mats
	if mats.is_empty():
		return
	if not _made:
		_flat_image = Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8, _flat)
		var layers: Array[Image] = []
		for i in WINDOW * WINDOW:
			layers.append(_flat_image)
		near.texture.create_from_images(layers)
		far.texture.create_from_images(layers)
		_made = true
	for m in mats:
		m.set_shader_parameter("tracks_tex", near.texture)
		m.set_shader_parameter("far_tracks_tex", far.texture)
		m.set_shader_parameter("has_tracks", true)
		m.set_shader_parameter("tracks_origin", near.origin)
		m.set_shader_parameter("far_tracks_origin", far.origin)


func active() -> bool:
	return _made and not materials.is_empty()


func clear() -> void:
	_finish()
	_queue.clear()
	_last.clear()
	for l: Level in [near, far]:
		l.tiles.clear()
		l.dirty.clear()
		l.origin = Vector2i(1 << 20, 0)   # uploads the whole window again


func lift(key: int) -> void:
	_last.erase(key)


## A wheel (key: car * 4 + wheel) is on the ground here.
func roll(key: int, at: Vector3, half_width: float, depth: float) -> void:
	if not active() or not at.is_finite():
		return
	if depth <= 0.0:
		_last.erase(key)
		return
	var b := Vector2(at.x, at.z)
	if not _last.has(key):
		_last[key] = b
		return
	var a: Vector2 = _last[key]
	var len2 := a.distance_squared_to(b)
	if len2 < 0.25:
		return
	_last[key] = b
	if len2 > 400.0:
		return   # put back on the track
	_queue.append([a, b, half_width, clampf(depth, 0.0, 1.0)])
	if not threaded:
		_press(_queue)
		_queue = []


func _press(list: Array) -> void:
	for s: Array in list:
		near.stamp(s[0] / near.cell, s[1] / near.cell, s[2] / near.cell, s[3], true, _flat)
		# Coarse: as wide as a pixel at least, and shallower to make up for it.
		var half: float = s[2] / far.cell
		far.stamp(s[0] / far.cell, s[1] / far.cell, maxf(half, 0.75), s[3] * clampf(half / 0.75, 0.4, 1.0), false, _flat)


## Waits for the thread.
func _finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Once a frame: follow the camera and upload what changed.
func update(camera: Vector3) -> void:
	if not active():
		return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		_finish()
	_show(near, camera, "tracks_origin")
	_show(far, camera, "far_tracks_origin")
	if not _queue.is_empty():
		_task = WorkerThreadPool.add_task(_press.bind(_queue), false, "Tyre tracks")
		_queue = []


func _show(l: Level, camera: Vector3, uniform: String) -> void:
	var o := Vector2i((Vector2(camera.x, camera.z) / (TILE * l.cell)).round()) - Vector2i.ONE * (WINDOW / 2)
	var window := Rect2i(o, Vector2i.ONE * WINDOW)
	var changed := l.dirty
	if o != l.origin:
		var old := Rect2i(l.origin, Vector2i.ONE * WINDOW)
		for ty in range(o.y, o.y + WINDOW):
			for tx in range(o.x, o.x + WINDOW):
				if not old.has_point(Vector2i(tx, ty)):
					changed[Vector2i(tx, ty)] = true
		l.origin = o
		for m in materials:
			m.set_shader_parameter(uniform, o)
	for t: Vector2i in changed:
		if window.has_point(t):
			var layer := posmod(t.y, WINDOW) * WINDOW + posmod(t.x, WINDOW)
			if l.tiles.has(t):
				l.texture.update_layer(Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8, l.tiles[t]), layer)
				l.marked[layer] = true
			elif l.marked.erase(layer):
				l.texture.update_layer(_flat_image, layer)
	l.dirty = {}


func tile_count() -> int:
	return near.tiles.size()
