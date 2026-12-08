class_name Championship
extends RefCounted
## The original's championship (port of dm999/powerslideremake
## gamelogic/Championship, MIT): the first tracks of powerslide.str's
## "available tracks", raced in order, 3 for Novice, 5 for Advanced and 8
## for Expert and Insane, with your chosen car and driver against the
## difficulty's lineup. Points per finishing place: 10, 7, 5, 3, 2, 1.
## At the end the leaderboard decides the awards, the original's fruit:
## winning the championship, winning every race, winning Expert or Insane
## in each car, coming last in every race, and beating Ratbag's own hot
## lap on a track (racetimes.str "emergent gun times").
##
## The original also unlocked tracks and cars as you won; the installed
## game ships with everything unlocked, and so does the remake unless
## Options > Original unlocks is on (scripts/core/unlocks.gd).
##
## In progress, the championship lives in SaveData (key "current"), so it
## can be carried on after quitting the game; awards are kept under
## "awards" for good.

const POINTS := [10, 7, 5, 3, 2, 1]
const ROUNDS := [3, 5, 8, 8]          # per difficulty: Novice, Advanced, Expert, Insane

## Award ids as the original's fruit indexes, with their names and reasons.
const FRUIT := ["an apple", "a banana", "an orange", "a strawberry", "a tangelo", "a peach", "a passionfruit",
	"cherries", "a papaya", "a mango", "a raspberry", "a brussel sprout"]
const REASONS := ["winning the Novice Championship", "winning the Advanced Championship",
	"winning the Expert Championship", "winning the Insane Championship",
	"placing first in every race in the Novice Championship",
	"placing first in every race in the Advanced Championship",
	"placing first in every race in the Expert Championship",
	"placing first in every race in the Insane Championship",
	"winning the Expert Championship with the %s", "winning the Insane Championship with the %s",
	"beating Ratbag's hot time on %s", "coming last in every race..."]
const WIN := 0
const WIN_EVERY := 4
const EXPERT_CAR := 8        # + car index (7 cars)
const INSANE_CAR := 15       # + car index
const HOT_TIME := 22         # + track index (8 tracks)
const LAST_EVERY := 30

var difficulty := 0
var car_name := ""           # car section, e.g. "mustang2"
var car_folder := ""         # base car, e.g. "mustang"
var driver := ""             # e.g. "pablo"
var tracks: PackedStringArray = []   # track sections, in race order
var races_done := 0                # next race (= races done)
## Points of each driver (by driver key); the player's under PLAYER.
var points := {}
## Per race done: [{driver, player, place, points}] in finishing order.
var history: Array = []
## Award ids won in this championship (after the last race).
var awards: Array = []
## The trophy and award videos have been shown for this finish.
var videos_shown := false
## Hot laps beaten during it: award ids, kept for the end.
var hot_laps: Array = []

const PLAYER := "@player"


## A new championship for the difficulty (0-3) with this car and driver.
static func start(game: GameData, level: int, car: String, folder: String, who: String) -> Championship:
	var c := Championship.new()
	c.difficulty = clampi(level, 0, 3)
	c.car_name = car
	c.car_folder = folder
	c.driver = who
	var avail := _list(game.settings.get_string("", "available tracks"))
	for i in mini(ROUNDS[c.difficulty], avail.size()):
		c.tracks.append(avail[i] + " parameters")
	return c


static func _list(v: String) -> PackedStringArray:
	var out := PackedStringArray()
	for part in v.strip_edges().trim_prefix("{").trim_suffix("}").split(",", false):
		out.append(part.strip_edges())
	return out


func is_finished() -> bool:
	return races_done >= tracks.size()


func current_track() -> String:
	return tracks[mini(races_done, tracks.size() - 1)]


## Points for a race: order is [{driver, player}] in finishing order.
## best_lap is the player's, for the hot lap award.
func add_race(game: GameData, order: Array, best_lap: float) -> void:
	var race := []
	for i in order.size():
		var e: Dictionary = order[i]
		var p: int = POINTS[i] if i < POINTS.size() else 0
		var key: String = PLAYER if e.player else String(e.driver)
		points[key] = int(points.get(key, 0)) + p
		race.append({"driver": e.driver, "player": e.player, "place": i + 1, "points": p})
	history.append(race)
	var t := hot_lap_award(game, tracks[races_done], best_lap)
	if t >= 0 and not hot_laps.has(t):
		hot_laps.append(t)
	races_done += 1
	if is_finished():
		awards = _final_awards(game, order.size())


## Standings: [{driver, player, points}], most points first (the player
## ahead on equal points, as the original's sort leaves it).
func leaderboard() -> Array:
	var out := []
	for k in points:
		out.append({"driver": driver if k == PLAYER else k, "player": k == PLAYER, "points": points[k]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.points != b.points:
			return a.points > b.points
		return a.player and not b.player)
	return out


func player_place() -> int:
	var board := leaderboard()
	for i in board.size():
		if board[i].player:
			return i + 1
	return board.size()


func _final_awards(game: GameData, cars_in_race: int) -> Array:
	var out := []
	var board := leaderboard()
	var mine: int = points.get(PLAYER, 0)
	if not board.is_empty() and board[0].player:
		out.append(WIN + difficulty)
		if mine == races_done * POINTS[0]:
			out.append(WIN_EVERY + difficulty)
		var ci := _list(game.settings.get_string("", "available cars")).find(car_folder)
		if ci >= 0 and difficulty == 2:
			out.append(EXPERT_CAR + ci)
		if ci >= 0 and difficulty == 3:
			out.append(INSANE_CAR + ci)
	# Last every time: no points, and last place in every race.
	var last_every := not history.is_empty()
	for race: Array in history:
		for e: Dictionary in race:
			if e.player and e.place != cars_in_race:
				last_every = false
	if last_every:
		out.append(LAST_EVERY)
	out.append_array(hot_laps)
	return out


## The award for beating Ratbag's hot lap on a track, or -1.
static func hot_lap_award(game: GameData, section: String, best_lap: float) -> int:
	if best_lap <= 0.0:
		return -1
	var track := section.trim_suffix(" parameters")
	if track.to_lower() == "speedway night track":
		track = "speedway track"
	var times := StrSettings.from_archive(game.store, "data/misc/racetimes.str")
	if times == null or not times.has_key("emergent gun times", track):
		return -1
	var hot := times.get_float("emergent gun times", track)
	if best_lap > hot:
		return -1
	var ti := _list(game.settings.get_string("", "available tracks")).find(track)
	return HOT_TIME + ti if ti >= 0 else -1


## Which fruit (index into FRUIT) an award id is.
static func fruit_of(id: int) -> int:
	if id >= LAST_EVERY:
		return 11
	if id >= HOT_TIME:
		return 10
	if id >= INSANE_CAR:
		return 9
	if id >= EXPERT_CAR:
		return 8
	return id


## "You have been awarded an apple for winning the Novice Championship".
static func award_text(game: GameData, id: int, car_title := "", track_title := "") -> String:
	var k := fruit_of(id)
	var reason: String = REASONS[k]
	if k == 8 or k == 9:
		reason = reason % car_title
	elif k == 10:
		reason = reason % track_title
	return "You have been awarded %s for %s" % [FRUIT[k], reason]


# --- Saving ----------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"difficulty": difficulty, "car_name": car_name, "car_folder": car_folder, "driver": driver,
		"tracks": tracks, "races_done": races_done, "points": points, "history": history, "awards": awards, "hot_laps": hot_laps,
		"videos_shown": videos_shown}


static func from_dict(d: Dictionary) -> Championship:
	if d.is_empty() or not d.has("tracks"):
		return null
	var c := Championship.new()
	c.difficulty = d.difficulty
	c.car_name = d.car_name
	c.car_folder = d.car_folder
	c.driver = d.driver
	c.tracks = PackedStringArray(d.tracks)
	c.races_done = d.races_done
	c.points = d.points
	c.history = d.history
	c.awards = d.get("awards", [])
	c.hot_laps = d.get("hot_laps", [])
	c.videos_shown = d.get("videos_shown", false)
	return c


## The championship in progress (or just finished), or null.
static func current() -> Championship:
	return from_dict(SaveData.get_progress("current", {}))


func store() -> void:
	SaveData.set_progress("current", to_dict())
	if is_finished():
		var won: Array = SaveData.get_progress("awards", [])
		for a in awards:
			if not won.has(a):
				won.append(a)
		SaveData.set_progress("awards", won)
	SaveData.save()


static func clear_current() -> void:
	SaveData.set_progress("current", null)
	SaveData.save()
