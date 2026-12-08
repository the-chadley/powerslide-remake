class_name CarEngine
extends RefCounted
## Engine revs, automatic gearbox and power output. Port of PSCarEngine from
## dm999/powerslideremake (MIT). Gears: -1 reverse, 0 neutral, 1-4 forward.

var setup: VehicleSetup
var gear := 0
var rpm := 0.0
var automatic := true


func _init(s: VehicleSetup) -> void:
	setup = s


func gear_count() -> int:
	return setup.gear_ratio.size()


func process(wheels_average_vel: float, throttle: float) -> void:
	var s := setup
	if gear <= 0:
		if gear == 0:
			rpm = rpm * 0.975 - (s.idle_revs_start - throttle * -11000.0) * -0.02
		else:
			rpm = _rpm_for(absf(wheels_average_vel), 0)
	else:
		rpm = _rpm_for(absf(wheels_average_vel), gear - 1, true)

	if automatic and gear > 0:
		if rpm < s.change_down[gear - 1]:
			gear -= 1
		if gear > 0 and rpm > s.change_up[gear - 1]:
			gear += 1
		gear = clampi(gear, 1, gear_count())


func _rpm_for(abs_vel: float, ratio_index: int, inclusive := false) -> float:
	var s := setup
	var idle_vel := s.gear_ratio_main * s.gear_ratio[0] * s.idle_revs_end
	var above := abs_vel >= idle_vel if inclusive else abs_vel > idle_vel
	if above:
		return abs_vel / (s.gear_ratio_main * s.gear_ratio[ratio_index])
	return abs_vel / idle_vel * (s.idle_revs_end - s.idle_revs_start) + s.idle_revs_start


func gear_up() -> void:
	if automatic:
		if gear <= 0 and gear < gear_count():
			gear += 1
	elif gear < gear_count():
		gear += 1


func gear_down() -> void:
	if automatic:
		if gear > 1:
			gear = 0
		elif gear > -1:
			gear -= 1
	elif gear > -1:
		gear -= 1


func get_power(throttle: float, impulse_linear_mod: float) -> float:
	var s := setup
	var p := 0.0
	if gear > 0:
		p = s.power.get_point(rpm - s.idle_revs_start) * s.acceleration_factor * throttle
		p /= s.gear_ratio_main * s.gear_ratio[gear - 1]
		if gear < gear_count() and rpm > 7500.0:
			p *= maxf((10000.0 - rpm) * 0.0004, 0.0)
		if impulse_linear_mod < 40.0:
			p *= 1.0 - (40.0 - impulse_linear_mod) * -0.0125
	elif gear == -1:
		p = s.power.get_point(rpm - s.idle_revs_start) * s.acceleration_factor * throttle
		p /= s.gear_ratio_main * s.gear_ratio[0]
		if impulse_linear_mod < 40.0:
			p *= 1.0 - (40.0 - impulse_linear_mod) * -0.0125
		p = maxf(p, 0.0)
	return p
