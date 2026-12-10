class_name RaceEffects
extends Node3D
## What the cars throw up and leave behind: dust, gravel and snow off the
## wheels, tyre smoke on hard ground, skid marks and exhaust puffs.
##
## Cosmetic only. It reads the cars' state after each physics step and never
## writes to it, so it can't change a race or a network game. Cars driven on
## another machine (PhysicsVehicle.remote) don't run wheel physics here, so
## their wheels are touched against the track locally to find the surface,
## and their wheel spin is worked out from the spin the network sends.
##
## What each surface throws up, and in what colours, comes from the track's
## own partgraph.txt in the player's install (see PartGraph). Hard surfaces
## that throw nothing up give tyre smoke instead when a wheel slides or
## spins hard enough.
##
## Sizes and speeds are set in wheel radii so they suit the game's units.
##
## Light: the tracks carry the original's lighting baked into their vertex
## colours, so the puffs and marks take the baked light of the ground under
## each car. Smoke in a dark tunnel is dark, not glowing white.

enum Quality { OFF, LOW, HIGH }
const QUALITY_NAMES := ["Off", "Low", "High"]

## Slip (in speedometer units, as RaceAudio measures tyre noise) at which a
## wheel counts as fully sliding.
const SLIP_FULL := 90.0
## Above this much slip a hard surface starts to smoke.
const SMOKE_FROM := 0.45
## Above this much slip a wheel leaves a mark.
const SKID_FROM := 0.3
## Puffs per physics step from a fully sliding rear wheel at High.
const DUST_RATE := 1.6
const SMOKE_RATE := 0.5
const SMOKE_COLOR := Color(0.86, 0.86, 0.84, 0.3)
const SMOKE_END := Color(0.72, 0.72, 0.72)
const EXHAUST_COLOR := Color(0.32, 0.31, 0.3, 0.3)
const EXHAUST_END := Color(0.55, 0.55, 0.55)
## A surface's "roll" (terrain.txt) that counts as fully soft: the softest
## ground on most of the original's tracks.
const ROLL_SOFTEST := 0.0017
const SKID_TARMAC := Color(0.05, 0.05, 0.05, 0.55)

var quality := Quality.HIGH:
	set(q):
		quality = q
		visible = q != Quality.OFF
		if q == Quality.OFF:
			clear()

var puffs: PuffPool
var skids: SkidPool
## Ruts in soft ground, where the track is drawn in high detail.
var tracks := TyreTracks.new()
var part_graph := PartGraph.new()

var _cars: Array[PhysicsVehicle] = []
var _track: TrackCollision
var _state: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _dist := [0.0]
## Per terrain type, 0 (hard) to 1 (softest on this track); see _softness_table.
var softness := PackedFloat32Array()
## Typical open-air baked brightness on this track (reported by the test).
var _light_ref := 1.0
## Light of the ground under the car being worked on (see _car_light).
var _light := Color.WHITE
## Average colour of the texture under that car (alpha 0 when unknown).
var _ground := Color(1, 1, 1, 0)
var _archive: PFArchive
var _tex_folder := ""
var _ground_cache := {}   # texture index -> average Color
## How far dust leans from the track's particle colour towards the ground's
## own texture colour, and how much brighter it is than that mix.
const DUST_GROUND := 0.75
const DUST_LIFT := 1.05
## How often (in physics steps) each car looks up the light under it.
const LIGHT_EVERY := 4
## Ground whose baked light is at least this bright counts as full light;
## darker ground darkens the effects in proportion.
const LIGHT_FULL := 0.8
## How much of the baked light's colour tints the effects.
const LIGHT_TINT := 0.25
## Counters for tests: puffs emitted by kind.
var counts := {"dust": 0, "smoke": 0, "exhaust": 0, "skid": 0}


func _init(q := Quality.HIGH) -> void:
	name = "RaceEffects"
	puffs = PuffPool.new(4096)
	skids = SkidPool.new(2048)
	add_child(puffs)
	add_child(skids)
	quality = q
	_rng.randomize()


## archive and track_folder (optional) let the dust take on the colour of
## the ground's own textures.
func setup(cars: Array[PhysicsVehicle], track: TrackCollision, graph: PartGraph,
		archive: PFArchive = null, track_folder := "") -> void:
	_archive = archive
	_tex_folder = "data/tracks/%s/textures" % track_folder if track_folder != "" else ""
	_ground_cache.clear()
	_cars = cars
	_track = track
	part_graph = graph if graph else PartGraph.new()
	softness = _softness_table(track, part_graph)
	_light_ref = _reference_light(track)
	_state.clear()
	for i in cars.size():
		var st := _new_state(cars[i])
		st.light_tick = i % LIGHT_EVERY   # spread the look-ups over the steps
		_state.append(st)
	clear()


func clear() -> void:
	if puffs:
		puffs.clear()
	if skids:
		skids.clear()
	tracks.clear()
	for s in _state:
		s.prev_pos = Vector3.INF
		for q in 4:
			s.skid_from[q] = Vector3.INF


func _new_state(v: PhysicsVehicle) -> Dictionary:
	var acc := PackedFloat32Array()
	acc.resize(4)
	var spin := PackedFloat32Array()
	spin.resize(4)
	for q in 4:
		spin[q] = v.w_spin[q]
	return {"prev_pos": Vector3.INF, "vel": Vector3.ZERO, "dust": acc.duplicate(),
		"smoke": acc.duplicate(), "exhaust": 0.0, "gear": v.engine.gear, "prev_spin": spin,
		"skid_from": [Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF],
		"light": Color.WHITE, "light_tick": 0, "ground": Color(1, 1, 1, 0)}


func _process(delta: float) -> void:
	puffs.advance(delta)
	skids.advance(delta)


## Call once per physics step after the cars have moved. camera_pos thins
## out the effects of cars far from the camera.
func step(camera_pos: Vector3) -> void:
	if quality == Quality.OFF or _track == null:
		return
	var density := 1.0 if quality == Quality.HIGH else 0.4
	for i in mini(_cars.size(), _state.size()):
		_step_car(_cars[i], _state[i], camera_pos, density, i)
	tracks.update(camera_pos)


func _step_car(v: PhysicsVehicle, st: Dictionary, camera_pos: Vector3, density: float, index := 0) -> void:
	var root := v.root_transform()
	var r := float(v.setup.wheel_radius[0])
	# Velocity from how far the car moved this step (works for every car,
	# including ones that arrive over the network).
	var prev: Vector3 = st.prev_pos
	st.prev_pos = root.origin
	if prev == Vector3.INF or prev.distance_to(root.origin) > r * 40.0:
		# First step, or the car was put back on the track.
		st.vel = Vector3.ZERO
		for q in 4:
			st.skid_from[q] = Vector3.INF
			st.prev_spin[q] = v.w_spin[q]
		return
	var vel: Vector3 = (root.origin - prev) * PhysicsWorld.STEP_HZ
	st.vel = vel

	var d := camera_pos.distance_to(root.origin)
	var lod := clampf(r * 90.0 / maxf(d, 0.001), 0.12, 1.0) * density
	var right := root.basis.x
	var up := root.basis.y
	# Sideways slide in speedometer units.
	var to_speedo := 58.0 / (PhysicsWorld.STEP_HZ * maxf(v.setup.velocity_scale, 0.0001))
	var lateral := absf(vel.dot(right)) * to_speedo
	var speed := v.speedometer()

	_light = _car_light(v, st)
	_ground = st.ground
	var contacts := _contacts(v)
	for q in 4:
		var wheel_v := _wheel_velocity(v, st, q)
		var c: Dictionary = contacts[q]
		if not c.hit:
			st.skid_from[q] = Vector3.INF
			tracks.lift(index * 4 + q)
			continue
		var slide := maxf(lateral, absf(absf(wheel_v) - speed))
		var slip := clampf(slide / SLIP_FULL, 0.0, 1.0)
		var wheel := root * v.wheel_local_transform(q)
		var wr := float(v.setup.wheel_radius[q])
		var contact := wheel.origin - up * wr
		var normal: Vector3 = c.normal
		var rear := q < 2
		var surf := part_graph.surface(c.terrain)
		var soft := softness[c.terrain] if c.terrain >= 0 and c.terrain < softness.size() else 0.0

		# Ruts: deeper in softer ground, and when sliding.
		var ruts := tracks.active() and soft > TyreTracks.SOFT_FROM
		# The rear wheels follow the front ones: far cars need only those.
		if ruts and (rear or lod > 0.9):
			tracks.roll(index * 4 + q, contact, wr * 0.45, (0.35 + 0.35 * slip) * (0.5 + 0.8 * soft), camera_pos)
		else:
			tracks.lift(index * 4 + q)

		# Dust, gravel, snow: some just from rolling on it at speed, more
		# when sliding, as much as the track's curve says. The softer the
		# ground, the more it throws up, even when just rolling.
		var roll := clampf(speed / 220.0, 0.0, 1.0) * (0.15 + 0.45 * soft)
		var amount := part_graph.amount(c.terrain, maxf(slip, roll))
		if amount > 0.0:
			st.dust[q] += amount * DUST_RATE * (0.5 + 1.3 * soft) * lod * (1.0 if rear else 0.45)
			while st.dust[q] >= 1.0:
				st.dust[q] -= 1.0
				_emit_dust(contact, vel, up, root.basis.z, wr, surf, slip, soft)
		elif slip > SMOKE_FROM and soft < 0.5:
			# Hard ground: tyre smoke.
			var s := (slip - SMOKE_FROM) / (1.0 - SMOKE_FROM)
			st.smoke[q] += s * SMOKE_RATE * lod * (1.0 if rear else 0.5)
			while st.smoke[q] >= 1.0:
				st.smoke[q] -= 1.0
				_emit_smoke(contact, vel, up, wr, s)

		# Skid marks.
		if slip > SKID_FROM and lod > 0.2 and not ruts:
			var from: Vector3 = st.skid_from[q]
			if from == Vector3.INF:
				st.skid_from[q] = contact
			elif from.distance_squared_to(contact) > wr * wr * 0.8:
				var col := SKID_TARMAC
				if surf.visible:
					var base: Color = surf.color_start
					col = Color(base.r * 0.45, base.g * 0.45, base.b * 0.45, 0.5)
				col.a *= clampf((slip - SKID_FROM) / 0.3, 0.25, 1.0)
				skids.add(from, contact, normal, wr * 0.7, _lit(col), wr * 0.04)
				counts.skid += 1
				st.skid_from[q] = contact
		else:
			st.skid_from[q] = Vector3.INF

	_step_exhaust(v, st, root, r, lod)


## Puffs from the wheels: thrown back and up, picking up some of the car's
## speed, in the surface's colours.
func _emit_dust(at: Vector3, car_vel: Vector3, up: Vector3, backwards: Vector3, r: float,
		surf: Dictionary, slip: float, soft: float) -> void:
	var back := -car_vel.normalized() if car_vel.length_squared() > r * r else backwards
	var spread := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.2, 1), _rng.randf_range(-1, 1))
	var vel := car_vel * _rng.randf_range(0.15, 0.4) + back * r * _rng.randf_range(2.0, 6.0) \
		+ up * r * _rng.randf_range(3.0, 7.0) * (0.6 + slip) + spread * r * 2.5
	var start: Color = _dust_color(surf.color_start)
	start.a = _rng.randf_range(0.45, 0.7)
	var pos := at + up * r * 0.3 + spread * r * 0.3
	puffs.emit(pos, vel, _lit(start), _lit(_dust_color(surf.color_end)), _rng.randf_range(0.8, 1.6),
		r * _rng.randf_range(0.9, 1.4), r * _rng.randf_range(3.5, 5.5) * (0.8 + 0.5 * soft), 2.2, r * 6.0)
	counts.dust += 1


func _emit_smoke(at: Vector3, car_vel: Vector3, up: Vector3, r: float, strength: float) -> void:
	var spread := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0, 1), _rng.randf_range(-1, 1))
	var vel := car_vel * _rng.randf_range(0.1, 0.25) + up * r * _rng.randf_range(1.0, 3.0) + spread * r * 1.5
	var c := SMOKE_COLOR
	c.a *= 0.5 + strength * 0.5
	puffs.emit(at + up * r * 0.9, vel, _lit(c), _lit(SMOKE_END), _rng.randf_range(1.8, 3.0),
		r * 1.2, r * _rng.randf_range(5.0, 7.0), 1.6, -r * 0.6)
	counts.smoke += 1


## A faint haze at high revs and a darker puff on each gear change.
func _step_exhaust(v: PhysicsVehicle, st: Dictionary, root: Transform3D, r: float, lod: float) -> void:
	var gear := v.engine.gear
	var shifted: bool = gear != st.gear and v.race_started
	st.gear = gear
	var revving := v.engine.rpm > 7200.0 and (v.throttle > 0.5 or v.remote)
	if not shifted and not revving:
		st.exhaust = 0.0
		return
	# Behind the back axle, near the ground, in the middle.
	var rear := (v.setup.wheel_connection[0] + v.setup.wheel_connection[1]) * 0.5
	rear.z -= r * 1.6
	rear.y += r * 0.4
	var at := root * Coords.position(rear)
	var back := root.basis.z   # Godot's -Z is the car's forward
	var n := 0
	if shifted:
		n = 3
	else:
		st.exhaust += 0.12 * lod
		while st.exhaust >= 1.0:
			st.exhaust -= 1.0
			n += 1
	for k in n:
		var c := EXHAUST_COLOR
		if shifted:
			c.a = 0.45
		var vel: Vector3 = st.vel * 0.6 + back * r * _rng.randf_range(2.0, 4.0) \
			+ Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0, 1), _rng.randf_range(-1, 1)) * r
		puffs.emit(at, vel, _lit(c), _lit(EXHAUST_END), _rng.randf_range(0.6, 1.1), r * 0.5, r * 2.5, 3.0, -r * 1.0)
		counts.exhaust += 1


## How soft each terrain type is, 0 (hard) to 1, from the track's
## terrain.txt: its rolling resistance ("roll", which drags the wheels in the
## physics too) on one fixed scale for every track, so the same ground
## scores the same everywhere. Hard surfaces (tarmac, ice, metal) smoke when
## the tyres slide; soft ones (sand, mud, snow) throw up more spray. Surfaces
## that the track's partgraph gives no particles count as hard.
static func _softness_table(track: TrackCollision, graph: PartGraph) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(PartGraph.TYPES)
	if track == null or track.terrains.is_empty():
		return out
	for i in PartGraph.TYPES:
		if graph.surface(i).visible:
			out[i] = clampf(float(track.terrain(i).roll) / ROLL_SOFTEST, 0.0, 1.0)
	return out


## The track's particle colour leaned towards the ground under the car, so
## sand dust reads as that sand (alpha kept).
func _dust_color(c: Color) -> Color:
	if _ground.a <= 0.0:
		return c
	var m := c.lerp(Color(_ground.r, _ground.g, _ground.b, c.a), DUST_GROUND)
	return Color(minf(m.r * DUST_LIFT, 1.0), minf(m.g * DUST_LIFT, 1.0), minf(m.b * DUST_LIFT, 1.0), c.a)


## Average colour of a gathered triangle's texture, worked out once per
## texture (opaque pixels only). Alpha 0 when it can't be read.
func _ground_color(hit: int) -> Color:
	if _archive == null or _tex_folder == "":
		return Color(1, 1, 1, 0)
	var tris: PackedInt32Array = _track.de2.parts[_track.found_part[hit]].tris
	var ti := tris[_track.found_tri[hit] * 8 + 7]
	if _ground_cache.has(ti):
		return _ground_cache[ti]
	var out := Color(1, 1, 1, 0)
	var name_ := _track.de2.texture_base_name(ti)
	var img: Image = TexImage.load_from_archive(_archive, _tex_folder, name_) if name_ != "" else null
	if img:
		if img.is_compressed():
			img.decompress()
		var sum := Color(0, 0, 0, 0)
		var n := 0.0
		var step := maxi(1, maxi(img.get_width(), img.get_height()) / 32)
		for y in range(0, img.get_height(), step):
			for x in range(0, img.get_width(), step):
				var p := img.get_pixel(x, y)
				if p.a < 0.5:
					continue
				sum += Color(p.r, p.g, p.b, 0)
				n += 1.0
		if n > 0.0:
			out = Color(sum.r / n, sum.g / n, sum.b / n, 1.0)
	_ground_cache[ti] = out
	return out


## A colour under the current car's light (alpha kept).
func _lit(c: Color) -> Color:
	return Color(c.r * _light.r, c.g * _light.g, c.b * _light.b, c.a)


## The baked light of the ground under the car, 0 to 1 per channel, looked
## up every few steps and eased so it doesn't flicker between triangles.
func _car_light(v: PhysicsVehicle, st: Dictionary) -> Color:
	st.light_tick += 1
	if st.light_tick < LIGHT_EVERY:
		return st.light
	st.light_tick = 0
	var reach := v.setup.wheel_connection[0].length() + v.setup.max_travel + v.setup.wheel_radius[0] * 3.0
	_track.gather(v.pos, v.pos + v.rot * v.setup.core_base, reach)
	# A sphere around the middle of the wheels, big enough to reach the ground.
	var mid := Vector3.ZERO
	for q in 4:
		mid += v.setup.wheel_connection[q]
	var centre := v.pos + v.rot * (mid * 0.25)
	var radius := v.setup.max_travel + float(v.setup.wheel_radius[0]) * 2.5
	var hit := _track.collide_sphere(centre, radius, 0.00001, centre, radius * 1.5, _dist)
	if hit < 0:
		return st.light
	var raw := _triangle_light(hit)
	if raw.a <= 0.0:
		return st.light   # a decal: it carries no baked light
	# The baked light as the track itself is drawn with it (not against the
	# track's own average: on the mineshaft everything is dark). Ground at
	# LIGHT_FULL or brighter keeps the effects' own colours. A little of the
	# light's tint is kept (lamp-lit tunnels go warm) without turning sunny
	# dust muddy.
	var lum := maxf(raw.r, maxf(raw.g, raw.b))
	var level := clampf(lum / LIGHT_FULL, 0.0, 1.0)
	var hue := Color(raw.r, raw.g, raw.b) / maxf(maxf(raw.r, maxf(raw.g, raw.b)), 0.001)
	var tint := Color.WHITE.lerp(hue, LIGHT_TINT)
	var now := Color(tint.r * level, tint.g * level, tint.b * level)
	st.light = (st.light as Color).lerp(now, 0.6)
	var g := _ground_color(hit)
	if g.a > 0.0:
		st.ground = g if (st.ground as Color).a <= 0.0 else (st.ground as Color).lerp(g, 0.5)
	return st.light


## Average baked colour of a gathered triangle; alpha 0 for decals.
func _triangle_light(hit: int) -> Color:
	var de2 := _track.de2
	var tris: PackedInt32Array = de2.parts[_track.found_part[hit]].tris
	var t := _track.found_tri[hit] * 8
	if (tris[t + 6] & 3) == 0:
		return Color(1, 1, 1, 0)
	var sum := Color(0, 0, 0)
	for k in 3:
		var ci := tris[t + 3 + k]
		var c := de2.uv_colors[ci] if ci < de2.uv_colors.size() else Color.WHITE
		sum += Color(c.r, c.g, c.b)
	return Color(sum.r / 3.0, sum.g / 3.0, sum.b / 3.0, 1.0)


## The brightness of open ground on this track: the 85th percentile of the
## baked vertex colours' brightness (so a few hot spots don't set it).
static func _reference_light(track: TrackCollision) -> float:
	if track == null or track.de2 == null or track.de2.uv_colors.is_empty():
		return 1.0
	var lum := PackedFloat32Array()
	var cols := track.de2.uv_colors
	var stride := maxi(1, cols.size() / 4000)
	for i in range(0, cols.size(), stride):
		lum.append(maxf(cols[i].r, maxf(cols[i].g, cols[i].b)))
	lum.sort()
	return clampf(lum[int(lum.size() * 0.85)], 0.05, 1.0)


## Which wheels touch the ground, on what terrain type, and the ground's
## normal (world space). Local cars already know from their physics step;
## remote cars are touched against the track here.
func _contacts(v: PhysicsVehicle) -> Array:
	var out := []
	if not v.remote:
		for q in 4:
			out.append({"hit": v.w_collided[q], "terrain": v.w_terrain[q],
				"normal": Coords.position(v.w_avg_normal[q])})
		return out
	var reach := 0.0
	for q in 4:
		reach = maxf(reach, v.setup.wheel_connection[q].length() + v.setup.wheel_radius[q] * 2.0 + v.setup.max_travel)
	# The physics gathers triangles again before each car's own step, so
	# borrowing the track's scratch lists between steps is safe.
	_track.gather(v.pos, v.pos + v.rot * v.setup.core_base, reach)
	for q in 4:
		var r := float(v.setup.wheel_radius[q]) * 1.3
		var centre := v.pos + v.rot * (v.setup.wheel_connection[q] - Vector3(0, v.w_susp_height[q], 0))
		var hit := _track.collide_sphere(centre, r, 0.00001, centre, r * 1.5, _dist)
		if hit < 0:
			out.append({"hit": false, "terrain": -1, "normal": Vector3.UP})
			continue
		var t := _track.terrain_type_at(hit, centre)
		out.append({"hit": true, "terrain": t, "normal": Coords.position(_track.found_normal[hit])})
	return out


## The wheel's rim speed in the physics' own units. Remote cars only send
## their spin angle, so it is worked out from how far that turned.
func _wheel_velocity(v: PhysicsVehicle, st: Dictionary, q: int) -> float:
	var spin := v.w_spin[q]
	var turned := wrapf(spin - st.prev_spin[q], -PI, PI)
	st.prev_spin[q] = spin
	if not v.remote:
		return v.w_velocity[q]
	var k := v.setup.inv_mass * 1.27 / maxf(float(v.setup.wheel_radius[q]), 0.0001)
	return turned / k if k != 0.0 else 0.0
