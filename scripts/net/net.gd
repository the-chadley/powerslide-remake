extends Node
## Network play (autoload "Net"), as the original had it: one player hosts
## on their own PC and the others join, over a LAN or anything that looks
## like one (Tailscale, ZeroTier) or by address with the host's UDP port
## open. Godot's ENet does the connections.
##
## Who does what:
##   - The host keeps the lobby (players, their cars, the track, laps, AI
##     cars, mode), starts the race, says when the lights start, drives any
##     AI cars and, in Fox and Hounds, keeps the rules (who is the fox).
##   - Every machine drives its own car with the full physics, so steering
##     is instant, and sends its state 30 times a second; the others show
##     it through NetCar. Bumps are worked out by each car's own machine.
##   - When a car crosses the line its machine sends its race time, so
##     every board agrees.
## Every player needs their own Powerslide install, as the remake does; the
## host turns away anyone whose remake speaks a different PROTOCOL.
##
## On a LAN the host announces the game on DISCOVERY_PORT once a second;
## the join screen lists what it hears.

signal lobby_changed
signal joined
signal failed(reason: String)
signal ended(reason: String)
signal race_starting
signal go_received
signal state_received(index: int, step: int, state: PackedFloat32Array)
signal finished_received(index: int, total: float, best: float)
signal fox_received(state: Dictionary)
signal left_race(index: int)

const PORT := NetLink.PORT
const DISCOVERY_PORT := NetLink.DISCOVERY_PORT
## Bump when anything sent over the network, or the physics, changes.
const PROTOCOL := 1
const MAX_PLAYERS := NetLink.MAX_PLAYERS
const MAX_CARS := NetLink.MAX_CARS
const ANNOUNCE := "PSREMAKE"
const RACE_SCENE := "res://scenes/track_viewer.tscn"

var active := false
var is_host := false
## Peer id -> {name, car, skin, folder}. The host is id 1.
var players := {}
## The host's choices: mode "race" or "fox", track section and folder,
## laps, fox minutes, AI cars and their difficulty (0-3).
var settings := {"mode": "race", "track": "desert track parameters", "folder": "desert", "laps": 3,
	"fox": 2, "ai": 0, "difficulty": 1}
## The race grid, set when the host starts: [{id, car, skin, name, slot}]
## front to back; id 0 is an AI car (slot = its brain), slot -1 a player.
var grid: Array = []
var in_race := false
var go := false
## Games heard on the LAN: "ip" -> {name, players, track, seen}.
var games := {}

var _peer: ENetMultiplayerPeer
var _udp: PacketPeerUDP
var _announce_at := 0.0
var _loaded := {}
var _go_timer := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void:
		_close()
		failed.emit("Couldn't reach the host"))
	multiplayer.server_disconnected.connect(func() -> void:
		_close()
		ended.emit("The host left"))
	_debug_args.call_deferred()


## For tests and trying it on one PC (two copies of the game):
##   --net-host  or  --net-join=<address>   host or join at once
##   --net-name= --net-car= --net-skin=     this player
##   --net-track=<folder> --net-laps=<n> --net-ai=<n> --net-mode=fox --net-fox=<min>
##   --net-start=<players>                 host: start when this many are in
var _auto_start := 0
var _debug_game: GameData


func _debug_args() -> void:
	var me := {"name": GameSettings.player_name, "car": "feral max", "skin": "", "folder": "feral max"}
	var mode := ""
	var addr := ""
	var s := {}
	for arg in OS.get_cmdline_user_args():
		if arg == "--net-host":
			mode = "host"
		elif arg.begins_with("--net-join="):
			mode = "join"
			addr = arg.trim_prefix("--net-join=")
		elif arg.begins_with("--net-name="):
			me.name = arg.trim_prefix("--net-name=")
		elif arg.begins_with("--net-car="):
			me.car = arg.trim_prefix("--net-car=")
			me.folder = me.car
		elif arg.begins_with("--net-skin="):
			me.skin = arg.trim_prefix("--net-skin=")
		elif arg.begins_with("--net-track="):
			s.folder = arg.trim_prefix("--net-track=")
		elif arg.begins_with("--net-laps="):
			s.laps = int(arg.trim_prefix("--net-laps="))
		elif arg.begins_with("--net-ai="):
			s.ai = int(arg.trim_prefix("--net-ai="))
		elif arg == "--net-mode=fox":
			s.mode = "fox"
		elif arg.begins_with("--net-fox="):
			s.fox = int(arg.trim_prefix("--net-fox="))
		elif arg.begins_with("--net-start="):
			_auto_start = int(arg.trim_prefix("--net-start="))
	if mode == "host":
		host(me)
		if s.has("folder"):
			_debug_game = GameData.new()
			_debug_game.open(GameInstall.find_install_dir())
			for t in _debug_game.list_tracks():
				if String(t.folder) == s.folder:
					s.track = t.section
					break
		set_settings(s)
	elif mode == "join":
		join(addr, me)


func my_id() -> int:
	return multiplayer.get_unique_id() if active else 0


# --- Hosting and joining -------------------------------------------------------

## Start a game on this PC. me: {name, car, skin, folder}.
func host(me: Dictionary) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = true
	players = {1: me}
	grid.clear()
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	_udp.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	lobby_changed.emit()
	return OK


## Join the game at address (name or IP, optional :port).
func join(address: String, me: Dictionary) -> Error:
	leave()
	var host_name := address.strip_edges()
	var port := PORT
	if host_name.count(":") == 1:
		port = int(host_name.get_slice(":", 1))
		host_name = host_name.get_slice(":", 0)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(host_name, port)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	active = true
	is_host = false
	players = {}
	set_meta("me", me)
	return OK


func leave() -> void:
	if active:
		_close()


func _close() -> void:
	if _peer:
		_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_peer = null
	_udp = null
	active = false
	is_host = false
	in_race = false
	go = false
	players = {}
	grid.clear()


func _on_connected() -> void:
	var me: Dictionary = get_meta("me", {})
	_hello.rpc_id(1, PROTOCOL, me.merged({"version": NetLink.version()}, true))


func _on_peer_connected(_id: int) -> void:
	pass   # the joiner says hello first


func _on_peer_disconnected(id: int) -> void:
	if not players.has(id):
		return
	players.erase(id)
	if in_race:
		for i in grid.size():
			if grid[i].id == id:
				left_race.emit(i)
	if is_host:
		_send_lobby()
	lobby_changed.emit()


@rpc("any_peer", "reliable")
func _hello(protocol: int, me: Dictionary) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if protocol != PROTOCOL:
		_refused.rpc_id(id, "The host runs a different version of the remake")
		_kick_later(id)
		return
	if String(me.get("version", "")) != NetLink.version():
		_refused.rpc_id(id, "The host runs version %s of the remake and you have %s: everyone needs the same build"
			% [NetLink.version(), String(me.get("version", "?"))])
		_kick_later(id)
		return
	if in_race:
		_refused.rpc_id(id, "A race is on; try again when it's over")
		_kick_later(id)
		return
	if players.size() >= MAX_PLAYERS:
		_refused.rpc_id(id, "The game is full")
		_kick_later(id)
		return
	players[id] = _clean(me)
	_send_lobby()
	lobby_changed.emit()
	if _auto_start > 0 and players.size() >= _auto_start:
		if _debug_game == null:
			_debug_game = GameData.new()
			_debug_game.open(GameInstall.find_install_dir())
		start_race.call_deferred(_debug_game)


func _kick_later(id: int) -> void:
	await get_tree().create_timer(0.5).timeout
	if _peer and is_host:
		_peer.disconnect_peer(id)


@rpc("authority", "reliable")
func _refused(reason: String) -> void:
	_close()
	failed.emit(reason)


static func _clean(me: Dictionary) -> Dictionary:
	return {"name": String(me.get("name", "Player")).left(16), "car": String(me.get("car", "")),
		"skin": String(me.get("skin", "")), "folder": String(me.get("folder", ""))}


# --- Lobby -------------------------------------------------------------------

func _send_lobby() -> void:
	_lobby.rpc(players, settings)


@rpc("authority", "reliable")
func _lobby(p: Dictionary, s: Dictionary) -> void:
	var first := players.is_empty()
	players = p
	settings = s
	lobby_changed.emit()
	if first:
		joined.emit()


## This player's car and driver changed.
func set_me(me: Dictionary) -> void:
	if not active:
		return
	if is_host:
		players[1] = _clean(me)
		_send_lobby()
		lobby_changed.emit()
	else:
		_set_me.rpc_id(1, me)


@rpc("any_peer", "reliable")
func _set_me(me: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if is_host and players.has(id):
		players[id] = _clean(me)
		_send_lobby()
		lobby_changed.emit()


## Host: change the track, laps, mode and so on.
func set_settings(s: Dictionary) -> void:
	if not is_host:
		return
	settings.merge(s, true)
	_send_lobby()
	lobby_changed.emit()


# --- Starting a race -----------------------------------------------------------

## Host: build the grid (AI cars at the front from the original lineup for
## the difficulty, then the players) and send everyone to the race.
func start_race(game: GameData) -> void:
	if not is_host:
		return
	var out := []
	var fox: bool = settings.mode == "fox"
	var ai := clampi(int(settings.ai), 0, MAX_CARS - players.size())
	if ai > 0:
		for e in RaceLineup.build(game, RaceLineup.DIFFICULTIES[int(settings.difficulty)], ""):
			if out.size() >= ai:
				break
			out.append({"id": 0, "car": e.car, "skin": e.character, "name": String(e.character).capitalize(), "slot": e.slot})
	var ids := players.keys()
	ids.sort()
	for id: int in ids:
		var p: Dictionary = players[id]
		out.append({"id": id, "car": p.car, "skin": p.skin, "name": p.name, "slot": -1})
	_start.rpc(out, settings, randi() if fox else 0)


@rpc("authority", "call_local", "reliable")
func _start(g: Array, s: Dictionary, fox_seed: int) -> void:
	grid = g
	settings = s
	set_meta("fox_seed", fox_seed)
	in_race = true
	go = false
	_loaded.clear()
	_go_timer = 0.0
	RaceConfig.active = true
	RaceConfig.net = true
	RaceConfig.track_section = s.track
	RaceConfig.track_folder = s.folder
	RaceConfig.laps = int(s.laps)
	RaceConfig.difficulty = RaceLineup.DIFFICULTIES[int(s.difficulty)]
	RaceConfig.fox_minutes = int(s.fox) if s.mode == "fox" else 0
	RaceConfig.time_trial = false
	RaceConfig.championship = false
	var me := my_index()
	if me >= 0:
		RaceConfig.car_name = grid[me].car
		RaceConfig.skin = grid[me].skin
	race_starting.emit()
	get_tree().change_scene_to_file.call_deferred(RACE_SCENE)


## This machine's car on the grid, or -1.
func my_index() -> int:
	var id := my_id()
	for i in grid.size():
		if grid[i].id == id:
			return i
	return -1


## Race scene: the track is loaded and the cars are on the grid.
func loaded() -> void:
	if is_host:
		_mark_loaded(1)
	else:
		_loaded_rpc.rpc_id(1)


@rpc("any_peer", "reliable")
func _loaded_rpc() -> void:
	_mark_loaded(multiplayer.get_remote_sender_id())


func _mark_loaded(id: int) -> void:
	if not is_host:
		return
	_loaded[id] = true
	for p: int in players:
		if not _loaded.has(p):
			return
	_go.rpc()


@rpc("authority", "call_local", "reliable")
func _go() -> void:
	if go:
		return
	go = true
	go_received.emit()


## Back in the lobby after a race (everyone, when the host leaves the board).
func end_race() -> void:
	in_race = false
	go = false
	RaceConfig.net = false


# --- During the race ----------------------------------------------------------

## This machine's car state, about 30 times a second.
func send_state(index: int, step: int, state: PackedFloat32Array) -> void:
	if active:
		_state.rpc(index, step, state)


## Host: the AI cars' states, together.
func send_ai_states(step: int, indexes: PackedInt32Array, states: Array) -> void:
	if active and is_host:
		_ai_states.rpc(step, indexes, states)


@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func _state(index: int, step: int, state: PackedFloat32Array) -> void:
	state_received.emit(index, step, state)


@rpc("authority", "unreliable_ordered", "call_remote", 2)
func _ai_states(step: int, indexes: PackedInt32Array, states: Array) -> void:
	for k in indexes.size():
		state_received.emit(indexes[k], step, states[k])


func send_finished(index: int, total: float, best: float) -> void:
	if active:
		_finished.rpc(index, total, best)


@rpc("any_peer", "call_remote", "reliable")
func _finished(index: int, total: float, best: float) -> void:
	finished_received.emit(index, total, best)


## Host, Fox and Hounds: who's the fox and everyone's time.
func send_fox(state: Dictionary) -> void:
	if active and is_host:
		_fox.rpc(state)


@rpc("authority", "call_remote", "reliable")
func _fox(state: Dictionary) -> void:
	fox_received.emit(state)


# --- LAN announcements ---------------------------------------------------------

func _process(delta: float) -> void:
	if is_host and _udp and not in_race:
		_announce_at -= delta
		if _announce_at <= 0.0:
			_announce_at = 1.0
			var info := {"v": PROTOCOL, "ver": NetLink.version(), "name": String(players.get(1, {}).get("name", "Host")),
				"players": players.size(), "track": String(settings.track).trim_suffix(" parameters"), "port": PORT}
			_udp.put_packet((ANNOUNCE + JSON.stringify(info)).to_utf8_buffer())
	if is_host and in_race and not go:
		# Anyone who hasn't loaded in 30 s is left behind.
		_go_timer += delta
		if _go_timer > 30.0:
			_go.rpc()
	if _listen:
		while _listen.get_available_packet_count() > 0:
			var text := _listen.get_packet().get_string_from_utf8()
			var ip := _listen.get_packet_ip()
			if not text.begins_with(ANNOUNCE):
				continue
			var info: Variant = JSON.parse_string(text.trim_prefix(ANNOUNCE))
			if info is Dictionary and int(info.get("v", 0)) == PROTOCOL:
				info.seen = Time.get_ticks_msec()
				games["%s:%d" % [ip, int(info.get("port", PORT))]] = info
		for k in games.keys():
			if Time.get_ticks_msec() - int(games[k].seen) > 3500:
				games.erase(k)


var _listen: PacketPeerUDP


## Join screen: listen for games on the LAN (or stop).
func listen(on: bool) -> void:
	if on and _listen == null:
		_listen = PacketPeerUDP.new()
		if _listen.bind(DISCOVERY_PORT) != OK:
			_listen = null   # another copy on this PC is listening
	elif not on and _listen:
		_listen.close()
		_listen = null
		games.clear()
