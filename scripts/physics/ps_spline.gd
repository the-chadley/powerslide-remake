class_name PSSpline
extends RefCounted
## The game's 11-point piecewise-linear curves (graphs.str), e.g. tyre grip
## against slip speed or engine power against revs. Input is multiplied by
## hscale, output by vscale; beyond the last point the final segment is
## extended. Port of PSSpline from dm999/powerslideremake (MIT).

var values := PackedFloat64Array()
var h_scale := 1.0
var v_scale := 1.0


static func make(points: PackedFloat64Array, hscale: float, vscale: float) -> PSSpline:
	var s := PSSpline.new()
	s.values = points
	s.h_scale = hscale
	s.v_scale = vscale
	return s


func get_point(x: float) -> float:
	var n := values.size()
	if n < 2:
		return 0.0
	x *= h_scale
	var whole := floorf(x) if x >= 0.0 else ceilf(x)  # truncation, like modf
	var frac := x - whole
	var index := int(whole)
	if whole < 0.0:
		index = 0
		frac = 0.0
	if index < n - 1:
		return ((1.0 - frac) * values[index] + frac * values[index + 1]) * v_scale
	return ((values[n - 1] - values[n - 2]) * ((index - n + 1) + frac) + values[n - 1]) * v_scale
