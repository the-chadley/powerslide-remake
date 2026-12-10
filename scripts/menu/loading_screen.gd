class_name LoadingScreen
extends CanvasLayer
## The original's loading screen (data/misc/loading in data.pf), laid out as
## dm999/powerslideremake's UIBackgroundLoaderProgressTracks (MIT): on a
## 640x480 board, the riveted background, the track's picture band
## (140..328), its name (133, 341), the opponents' difficulty badge top left,
## the track record holder and time, and the progress bar (85..555 at
## 381..399, end caps from end.tga).
##
## In a championship the band is the season instead: one slice per round
## (thirds, fifths or eighths of the band, each the slice of that round's
## track), the round being loaded lit and the others dark.
##
## The board is drawn 4:3 in the middle of the screen over a dim, stretched
## copy of itself. The race calls progress() as it builds: each call redraws
## at once (the build is one long frame), then done() fades it out.
##
## It draws straight into its own canvas item on the RenderingServer, not
## through a Control's draw signal: queue_redraw() only runs at the end of
## the frame, which during the build is after the track has loaded, so the
## board would not show until then. RenderingServer.force_draw() then puts
## each step on screen while the build blocks.

## Faded out (just before it goes).
signal finished

const BOARD := Vector2(640, 480)
const TRACK_BAND := Rect2(0, 140, 640, 188)
const TITLE_AT := Vector2(133, 341)
const BAR := Rect2(85, 381, 470, 18)
const BADGE := ["easy", "medium", "hard", "insane"]
## Season slices: the slice art by track folder.
const SLICE := {"desert": "desert", "speedway": "speedway", "dam": "dam", "mf": "mountain forest",
	"mineshaft": "mineshaft", "alpine": "alpine", "citytrack": "city", "nutopia": "nutopia"}
const DIVS := {3: "thirds", 5: "fifths", 8: "eighths"}

var _view: Control
var _bg: Texture2D
var _band: Texture2D
var _title: Texture2D
var _badge: Texture2D
var _end: Texture2D
var _middle: Texture2D
var _slices: Array = []        # [texture, lit]
var _record := ""
var _progress := 0.0
var _alpha := 1.0
var _data: PFArchive
var _ci: RID
var _shown := false


## Show it for a race on the given track. difficulty: "easy".."insane", or
## "" for no badge (Time Trial). season: championship track folders in
## order and the round being loaded (else empty, -1).
static func open(parent: Node, data: PFArchive, folder: String, difficulty: String, record: String,
		season: PackedStringArray = [], round := -1) -> LoadingScreen:
	var s := LoadingScreen.new()
	s._data = data
	s._bg = s._tga("data/misc/loading/background.tga")
	s._band = s._tga("data/tracks/%s/misc/loading/loading.tga" % folder)
	s._title = s._tga("data/tracks/%s/misc/loading/text-english.tga" % folder)
	if BADGE.has(difficulty):
		s._badge = s._tga("data/misc/loading/%s-english.tga" % difficulty)
	s._end = s._tga("data/misc/loading/end.tga")
	s._middle = s._tga("data/misc/loading/middle.tga")
	s._record = record
	if DIVS.has(season.size()):
		for i in season.size():
			var name: String = SLICE.get(season[i].to_lower(), "")
			var lit := i == round
			var tex := s._tga("data/misc/loading/%s/%s-%s.tga" % [DIVS[season.size()], name, "light" if lit else "dark"]) \
				if name != "" else null
			s._slices.append([tex, lit])
	parent.add_child(s)
	s.progress(0.05)
	return s


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_view = Control.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_view)
	_ci = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(_ci, get_canvas())
	get_viewport().size_changed.connect(_redraw)


func _exit_tree() -> void:
	if _ci.is_valid():
		RenderingServer.free_rid(_ci)
		_ci = RID()


func _tga(path: String) -> Texture2D:
	if _data == null or not _data.has_file(path):
		return null
	var img := Image.new()
	if img.load_tga_from_buffer(_data.read_file(path)) != OK:
		return null
	return ImageTexture.create_from_image(img)


## Loading has got this far (0..1): redraw now.
func progress(p: float) -> void:
	_progress = clampf(maxf(p, _progress), 0.0, 1.0)
	if not _ci.is_valid():
		return
	_redraw()
	if DisplayServer.get_name() != "headless":
		RenderingServer.force_draw()
		if not _shown:
			# The first frame can be held back by the swap chain: draw it
			# twice so the board is up before the build goes on.
			RenderingServer.force_draw()
			_shown = true


## Loaded: hold a moment at full, then fade out and go.
func done(hold := 0.35) -> void:
	_progress = 1.0
	_redraw()
	var tw := create_tween()
	tw.tween_interval(hold)
	tw.tween_method(func(a: float) -> void:
		_alpha = a
		_redraw(), 1.0, 0.0, 0.4)
	tw.tween_callback(finished.emit)
	tw.tween_callback(queue_free)


func _redraw() -> void:
	if not _ci.is_valid():
		return
	var ci := _ci
	RenderingServer.canvas_item_clear(ci)
	var size := get_viewport().get_visible_rect().size
	var scale := minf(size.x / BOARD.x, size.y / BOARD.y)
	var origin := (size - BOARD * scale) * 0.5
	var a := _alpha
	RenderingServer.canvas_item_add_rect(ci, Rect2(Vector2.ZERO, size), Color(0, 0, 0, a))
	if _bg:
		# Fill the sides with a dim stretch of the board.
		_bg.draw_rect(ci, Rect2(Vector2.ZERO, size), false, Color(0.32, 0.3, 0.3, a))
	var r := func(x: float, y: float, w: float, h: float) -> Rect2:
		return Rect2(origin + Vector2(x, y) * scale, Vector2(w, h) * scale)
	var white := Color(1, 1, 1, a)
	if _bg:
		_bg.draw_rect(ci, r.call(0, 0, BOARD.x, BOARD.y), false, white)
	if not _slices.is_empty():
		var w := TRACK_BAND.size.x / _slices.size()
		for i in _slices.size():
			var t: Texture2D = _slices[i][0]
			if t:
				t.draw_rect(ci, r.call(i * w, TRACK_BAND.position.y, w, TRACK_BAND.size.y), false, white)
	elif _band:
		_band.draw_rect(ci, r.call(TRACK_BAND.position.x, TRACK_BAND.position.y, TRACK_BAND.size.x, TRACK_BAND.size.y),
			false, white)
	if _title:
		_title.draw_rect(ci, r.call(TITLE_AT.x, TITLE_AT.y, 363, 40), false, white)
	if _badge:
		_badge.draw_rect(ci, r.call(0, 0, 280, 119), false, white)
	# The bar: a left cap (end.tga mirrored), the fill, the right cap.
	var fill := BAR.size.x * _progress
	if _end and _middle:
		var left_cap: Rect2 = r.call(BAR.position.x - 16, BAR.position.y, 16, BAR.size.y)
		_end.draw_rect_region(ci, left_cap, Rect2(_end.get_width(), 0, -_end.get_width(), _end.get_height()), white)
		_middle.draw_rect(ci, r.call(BAR.position.x, BAR.position.y, fill, BAR.size.y), false, white)
		_end.draw_rect(ci, r.call(BAR.position.x + fill, BAR.position.y, 16, BAR.size.y), false, white)
	if _record != "":
		var font := ThemeDB.fallback_font
		var fs := int(15 * scale)
		var at: Vector2 = origin + Vector2(0, 436) * scale
		font.draw_string_outline(ci, at, _record, HORIZONTAL_ALIGNMENT_CENTER, BOARD.x * scale, fs, int(3 * scale), Color(0, 0, 0, a))
		font.draw_string(ci, at, _record, HORIZONTAL_ALIGNMENT_CENTER, BOARD.x * scale, fs, white)
