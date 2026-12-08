class_name RaceAudio
extends Node
## The race's sound: every car's engine, your tyres on each surface, crashes,
## the start beeps and the track's music. All of it is loaded from the
## original install at runtime.
##
## Port of the sound side of dm999/powerslideremake (MIT): SoundsProcesser,
## PSControllableCar::processSounds and BaseRaceMode::processSounds.
##   - Your car plays three engine loops (low, mid, high), each pitched and
##     faded by the car's own "frequency N" / "volume N" curves against revs.
##     Opponents play just the high loop at half volume. Engines are placed on
##     the cars in 3D, fading over distance like the reference (30 units).
##   - Tyre noise: the loop for the surface under your rear left wheel, louder
##     the more that wheel slips against the car's speed.
##   - Crashes (not wired up in the reference, so the triggers are new): a
##     surface crash when your roof or body hits the track hard, and the two
##     crash samples for car-to-car hits by closing speed.
##   - Ready / Set / Go beeps, and the track's "cd track" from powerslide.str,
##     played from the install's music/<n>.mp3.
## Every sample plays at its own rate from its file, times the car's pitch
## curve. The reference plays all samples at 22050 Hz and halves some by ear
## (engine low and mid, crashes) or doubles them (beeps); with the files' own
## rates those fudges aren't needed, and engines whose samples are recorded
## at about 10 kHz no longer come out twice as high.
const ENGINE_DISTANCE := 30.0
const SURFACES := 7

var sound_volume := 1.0
var music_volume := 0.7
var music_on := true

var _archive: PFArchive
var _engines: Array[Dictionary] = []   # {vehicle, players: [low, mid, high] (null if absent)}
var _player: PhysicsVehicle
var _terrains: Array[Dictionary] = []

var _surface: Array[AudioStreamPlayer] = []
var _surface_crash: Array[AudioStreamPlayer] = []
var _roll: AudioStreamPlayer
var _crash1: AudioStreamPlayer
var _crash2: AudioStreamPlayer
var _beeps: Array[AudioStreamPlayer] = []
var _music: AudioStreamPlayer
var _music_track := -1

var _prev_surface := 0
var _beep_stage := 0
var _prev_speed := 0.0
var _engine_streams := {}   # car folder -> [low, mid, high]


func _init(archive: PFArchive) -> void:
	_archive = archive
	name = "RaceAudio"


func _ready() -> void:
	for q in SURFACES:
		_surface.append(_one_shot("data/sfx/surfaces/8bsurf%d.its" % q, true))
		if q < SURFACES - 1:
			_surface_crash.append(_one_shot("data/sfx/surfaces/8bsurfcrash%d.its" % q, false))
	_roll = _one_shot("data/sfx/surfaces/8broll0.its", true)
	_crash1 = _one_shot("data/sfx/crashes/8bcrash1.its", false)
	_crash2 = _one_shot("data/sfx/crashes/8bcrash2.its", false)
	for i in 3:
		_beeps.append(_one_shot("data/sfx/beeps/8bst%d.its" % (i + 1), false))
	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = "Music"
	add_child(_music)


func _one_shot(path: String, loop: bool) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = ITSSound.load(_archive, path, loop)
	p.name = path.get_file().get_basename()
	p.bus = "Effects"
	add_child(p)
	return p


## Called when a race (or restart) is set up. cars and car_nodes line up;
## folders are the car folders under data/cars, for the engine samples.
func setup_race(cars: Array[PhysicsVehicle], car_nodes: Array[Node3D], folders: Array[String],
		player: PhysicsVehicle, terrains: Array[Dictionary]) -> void:
	stop_effects()
	_engines.clear()
	_player = player
	_terrains = terrains
	_beep_stage = 0
	_prev_speed = 0.0
	for i in cars.size():
		var v := cars[i]
		var streams: Array = _engine_samples(folders[i])
		var players: Array = [null, null, null]
		for k in 3:
			if streams[k] == null or (v != player and k < 2):
				continue
			var p := AudioStreamPlayer3D.new()
			p.name = "Engine%d" % k
			p.stream = streams[k]
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			p.unit_size = ENGINE_DISTANCE
			p.max_db = 0.0
			p.bus = "Effects"
			p.position = Vector3.ZERO
			car_nodes[i].add_child(p)
			players[k] = p
		_engines.append({"vehicle": v, "players": players})


func _engine_samples(folder: String) -> Array:
	if not _engine_streams.has(folder):
		var base := "data/cars/%s/sfx/enggears/" % folder
		_engine_streams[folder] = [
			ITSSound.load(_archive, base + "eng_low.its", true),
			ITSSound.load(_archive, base + "eng_mid.its", true),
			ITSSound.load(_archive, base + "eng_high.its", true)]
	return _engine_streams[folder]


## Plays the track's music: install_dir/music/<cd track>.mp3, looped.
func play_music(install_dir: String, cd_track: int) -> void:
	if cd_track == _music_track and _music.playing:
		return
	_music.stop()
	_music_track = cd_track
	var path := install_dir.path_join("music").path_join("%d.mp3" % cd_track)
	if cd_track <= 0 or not FileAccess.file_exists(path):
		_music.stream = null
		return
	var mp3 := AudioStreamMP3.new()
	mp3.data = FileAccess.get_file_as_bytes(path)
	mp3.loop = true
	_music.stream = mp3
	_music.volume_db = linear_to_db(music_volume)
	if music_on:
		_music.play()


func toggle_music() -> void:
	music_on = not music_on
	if music_on and _music.stream:
		_music.play()
	else:
		_music.stop()


func stop_effects() -> void:
	for p in _surface + _surface_crash + _beeps:
		p.stop()
	for p in [_roll, _crash1, _crash2]:
		if p:
			p.stop()


## Start beeps: stage 1 Ready, 2 Set, 3 Go. Each plays once per race.
func countdown(stage: int) -> void:
	if stage > _beep_stage and stage >= 1 and stage <= 3:
		_beep_stage = stage
		_play(_beeps[stage - 1])


## Call once per physics step after the world has stepped.
func update() -> void:
	for e in _engines:
		_update_engine(e.vehicle, e.players)
	if _player:
		_update_surface(_player)
		_update_crashes(_player)


func _update_engine(v: PhysicsVehicle, players: Array) -> void:
	var rpm := v.engine.rpm
	var s := v.setup
	for k in 3:
		var p: AudioStreamPlayer3D = players[k]
		if p == null:
			continue
		var pitch := _curve(s.sound_pitch[k], rpm) if k < s.sound_pitch.size() else 1.0
		var gain := 0.5
		if v == _player:
			gain = _curve(s.sound_volume[k], rpm) if k < s.sound_volume.size() else 1.0
		p.pitch_scale = clampf(pitch, 0.05, 8.0)
		p.volume_db = linear_to_db(maxf(gain * sound_volume, 0.0001))
		if not p.playing:
			p.play()


func _update_surface(v: PhysicsVehicle) -> void:
	var on_ground := v.w_collided[0] or v.w_collided[1] or v.w_collided[2] or v.w_collided[3]
	var t := v.w_terrain[1]   # rear left wheel, as in the reference
	if not on_ground or t < 0 or t >= _terrains.size():
		_stop_surfaces()
		return
	var speed := v.speedometer()
	var slip := absf(absf(v.w_velocity[1]) - speed)
	var gain := clampf(slip / 100.0, 0.0, 1.0) * sound_volume
	var terrain: Dictionary = _terrains[t]
	if int(terrain.get("sound3", 1)) == 0:
		_surface[_prev_surface].stop()
		if not _roll.playing:
			_roll.play()
		_roll.pitch_scale = clampf(speed / 200.0, 0.05, 1.0)
		_roll.volume_db = linear_to_db(maxf(gain, 0.0001))
		return
	_roll.stop()
	var idx := int(terrain.get("sound1", 0))
	if idx < 0 or idx >= SURFACES:
		_stop_surfaces()
		return
	if idx != _prev_surface:
		_surface[_prev_surface].stop()
	_prev_surface = idx
	var p := _surface[idx]
	if not p.playing:
		p.play()
	p.volume_db = linear_to_db(maxf(gain, 0.0001))


func _stop_surfaces() -> void:
	for p in _surface:
		p.stop()
	_roll.stop()


func _update_crashes(v: PhysicsVehicle) -> void:
	var speed := v.speedometer()
	var change := absf(speed - _prev_speed)
	_prev_speed = speed
	# Roof or body slammed into the track: that surface's crash sound.
	if v.hull_hit and change > 10.0:
		var t := v.hull_hit_terrain if v.hull_hit_terrain >= 0 else 0
		var idx := int(_terrains[t].get("sound2", 0)) if t < _terrains.size() else 0
		if idx >= 0 and idx < _surface_crash.size():
			var busy := false
			for p in _surface_crash:
				busy = busy or p.playing
			if not busy:
				_play(_surface_crash[idx])
	# Car-to-car: the reference's bands of closing speed.
	if v.car_hit_speed > 50.0:
		if not _crash2.playing:
			_play(_crash2)
	elif v.car_hit_speed > 20.0:
		if not _crash1.playing and not _crash2.playing:
			_play(_crash1)


func _play(p: AudioStreamPlayer) -> void:
	if p.stream == null:
		return
	p.volume_db = linear_to_db(maxf(sound_volume, 0.0001))
	p.play()


## The reference's LinearController: points every 1000 rpm, clamped at both ends.
static func _curve(points: PackedFloat64Array, rpm: float) -> float:
	var n := points.size()
	if n == 0:
		return 1.0
	var x := rpm / 1000.0
	if x <= 0.0:
		return points[0]
	if x >= n - 1:
		return points[n - 1]
	var i := int(x)
	return lerpf(points[i], points[i + 1], x - i)
