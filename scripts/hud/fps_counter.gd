class_name FpsCounter
extends CanvasLayer
## Frames per second in the top-right corner (Options > Display > Frame rate
## counter, or --show-fps). Lives on the root viewport, so it stays across
## the menus and races. --fps-log also prints the average every 5 seconds
## (to stderr, which is unbuffered).

const NODE_NAME := "FpsCounter"

var _label: Label
var _log := false
var _log_frames := 0
var _log_start := 0


## Shows or hides the counter on the window's root viewport.
static func attach(viewport: Viewport, on: bool) -> void:
	var root := viewport.get_tree().root if viewport.get_tree() else null
	if root == null:
		return
	var existing := root.get_node_or_null(NODE_NAME)
	if on and existing == null:
		var c := FpsCounter.new()
		c.name = NODE_NAME
		root.add_child.call_deferred(c)
	elif not on and existing:
		existing.queue_free()


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.offset_left = -160
	_label.offset_right = -10
	_label.offset_top = 6
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	_log = OS.get_cmdline_user_args().has("--fps-log")
	_log_start = Time.get_ticks_msec()
	if _log:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func _process(_delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	_label.text = "%d FPS" % fps
	_label.modulate = Color(0.5, 1.0, 0.5) if fps >= 58 else (Color(1.0, 0.85, 0.3) if fps >= 45 else Color(1.0, 0.4, 0.4))
	if _log:
		_log_frames += 1
		var ms := Time.get_ticks_msec() - _log_start
		if ms >= 5000:
			var vp := get_viewport().get_viewport_rid()
			printerr("FPS average: %.1f  process %.1f ms  physics %.1f ms  cpu-render %.1f ms  gpu %.1f ms  draws %d  prims %dk  objs %d" % [
				_log_frames * 1000.0 / ms,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
				RenderingServer.viewport_get_measured_render_time_gpu(vp),
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
			_log_frames = 0
			_log_start = Time.get_ticks_msec()
