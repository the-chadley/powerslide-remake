class_name PhysicsWorld
extends RefCounted
## Steps every car at the original's fixed 60 Hz and handles car-to-car
## bumps and slipstreaming. Port of Physics from dm999/powerslideremake (MIT).

const STEP_HZ := 60

var track: TrackCollision
var vehicles: Array[PhysicsVehicle] = []
var collision_dd: PSSpline
var collision_vv: PSSpline
var collision_ddv: PSSpline
var collision_vdv: PSSpline


## The track's racing line, for CarRecovery to judge direction. Set before
## adding cars; leave empty on tracks without one.
var line_pos := PackedVector3Array()
var line_tangent := PackedVector3Array()
## Turn off to see the original's behaviour (no putting cars back on track).
var recovery_enabled := true
## Step the cars on worker threads (tests can compare with it off).
var threaded := true


func add(v: PhysicsVehicle) -> void:
	vehicles.append(v)
	v.recovery = CarRecovery.new(v)
	v.recovery.line_pos = line_pos
	v.recovery.line_tangent = line_tangent
	if collision_dd == null:
		collision_dd = v.setup.collision_dd
		collision_vv = v.setup.collision_vv
		collision_ddv = v.setup.collision_ddv
		collision_vdv = v.setup.collision_vdv


## False until the lights go green; cars sit still on the grid until then.
var race_on := false
## Physics steps since the start.
var after_start := 0


## Breaks the vehicle <-> AI reference cycles so everything can be freed.
func clear() -> void:
	for v in vehicles:
		v.ai = null
		v.recovery = null
		v.world_cars = []
	vehicles.clear()


## Green light: every car is released at once.
func start_race() -> void:
	race_on = true
	after_start = 0
	for v in vehicles:
		v.start_race()


func step() -> void:
	var local: Array[PhysicsVehicle] = []
	for v in vehicles:
		v.world_cars = vehicles
		v.world_race_on = race_on
		v.world_after_start = after_start
		if not v.remote:
			local.append(v)
	if threaded and local.size() > 1 and OS.get_processor_count() > 1:
		# The drivers look at the other cars, so they decide first, one at a
		# time; then each car moves on its own thread (it touches only its
		# own state and its own TrackCollision lists). The cars then meet in
		# _car_collisions, one at a time again.
		for v in local:
			if v.ai:
				v.ai.step(vehicles, race_on, after_start)
				v.ai_done = true
		var task := WorkerThreadPool.add_group_task(func(i: int) -> void: local[i].time_step(),
			local.size(), -1, true, "Car physics")
		WorkerThreadPool.wait_for_group_task_completion(task)
	else:
		for v in local:
			v.time_step()
	if race_on:
		for v in vehicles:
			if v.race_started and not v.remote:
				_car_collisions(v)
		for v in vehicles:
			if not v.remote:
				_slip_stream(v)
		if recovery_enabled:
			for v in vehicles:
				if not v.remote:
					v.recovery.step(vehicles, race_on)
		after_start += 1
	else:
		for v in vehicles:
			if not v.remote:
				v.hold_on_grid()


func _car_collisions(a: PhysicsVehicle) -> void:
	for b in vehicles:
		if b == a:
			continue
		var cog_diff := b.cog_global - a.cog_global
		if cog_diff.length_squared() > 4225.0:
			continue
		var radius := b.setup.collision_radius + a.setup.collision_radius - 2.0 + 1.0
		var ad := cog_diff.abs()
		if not (radius >= ad.x and radius >= ad.y and radius >= ad.z and radius * radius > cog_diff.length_squared()):
			continue
		var more := b.setup.collision_radius + a.setup.collision_radius - 6.0 - 2.0 + 1.0
		more *= more
		var sub := Vector3.ZERO
		var add_ := Vector3.ZERO
		var distance := 0.0
		var hits := 0
		var av := Vector3.ZERO
		var bv := Vector3.ZERO
		# Each car is two spheres, 3 units ahead and behind its COG.
		for i in 4:
			match i:
				0:
					av = a.cog_global - a.rot.z * -3.0
					bv = b.cog_global - b.rot.z * -3.0
				1:
					bv = b.cog_global - b.rot.z * 3.0
				2:
					av = a.cog_global - a.rot.z * 3.0
				3:
					bv = b.cog_global - b.rot.z * -3.0
			var sq := (bv - av).length_squared()
			if sq < more:
				sub -= cog_diff * -0.5
				if sq > distance:
					distance = more - sq
				hits += 1
				add_ += cog_diff * -1.0 / sqrt(sq)
		if hits == 0:
			continue
		sub *= 1.0 / hits
		add_ = add_.normalized()
		var imp_diff := b.impulse_linear - a.impulse_linear
		var vel := maxf(imp_diff.dot(add_), 0.0)
		var recip := imp_diff.length_squared()
		if recip > 0.0:
			recip = 1.0 / sqrt(recip)
		imp_diff = imp_diff.normalized()
		var vm := vel * recip * 0.7
		add_ = (add_ * (1.0 - vm) + imp_diff * vm).normalized()
		var vdv := collision_vdv.get_point(vel)
		var ddv := collision_ddv.get_point(distance) * vdv
		var dd := collision_dd.get_point(distance) + ddv
		var final := minf(collision_vv.get_point(vel) + dd, 100.0)
		var impulse := add_ * final
		a.adjust_impulse_inc(sub, impulse)
		var closing := (b.impulse_linear * b.setup.inv_mass - a.impulse_linear * a.setup.inv_mass).length() * 58.0
		a.car_hit_speed = maxf(a.car_hit_speed, closing)
		a.collision_steering_additional = a.rot.x.dot(impulse) * 0.02


func _slip_stream(a: PhysicsVehicle) -> void:
	a.slip_stream_factor = 0.0
	for b in vehicles:
		if b == a:
			continue
		var d := b.pos - a.pos
		if d.length_squared() >= 4225.0:
			continue
		var dl := d.length()
		var b_imp := b.impulse_linear.length()
		var w := dl * b_imp
		dl = (maxf(dl, 10.0) - 10.0) * 0.018181818
		if w > 0.0:
			w = b.impulse_linear.dot(d) / w - (dl - (1.0 - dl) * -0.7)
			if w > 0.0:
				w = minf(w * b_imp * 0.015, 0.6)
				a.slip_stream_factor = maxf(a.slip_stream_factor, w)
