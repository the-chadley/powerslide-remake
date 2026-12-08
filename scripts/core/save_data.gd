class_name SaveData
extends RefCounted
## The player's records and progress, saved to user://save.cfg (a Godot
## ConfigFile, next to settings.cfg).
##
## Lap records: the original's table of the 12 best laps per track, seeded
## from the game's own data/gamestructure/hiscores.str (its made-up
## drivers and times) the first time a track is raced. As in the original
## (dm999 GameState::updateHiscores), a finished race enters your best lap,
## supercars don't count, and Speedway at night shares Speedway's table.
## Personal bests: your best lap on each track in each car, and your best
## race time on each track for each number of laps.
## Championship progress is kept here too (roadmap 1.3).
##
## Sections:
##   [records]      <track section> = [{name, character, time}, ...] best first
##   [best_laps]    "<track section>|<car folder>" = seconds
##   [best_races]   "<track section>|<laps>" = seconds
##   [championship] free-form, owned by the championship mode

const PATH := "user://save.cfg"
const RECORD_ENTRIES := 12

static var _path := ""
static var _cfg: ConfigFile = null


static func file_path() -> String:
	return _path if _path != "" else PATH


## Use another file from now on (tests).
static func use_file(path: String) -> void:
	_path = path
	_cfg = null


static func _data() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(file_path())   # missing is fine: nothing saved yet
	return _cfg


static func save() -> void:
	_data().save(file_path())


static func clear() -> void:
	_cfg = ConfigFile.new()


## The table a track's laps go in: Speedway at night uses Speedway's.
static func record_key(section: String) -> String:
	return "speedway track parameters" if section.to_lower() == "speedway night track parameters" else section


## The 12 best laps on a track: [{name, character, time}], best first.
## Seeded from hiscores.str when the track has no saved table yet.
static func records(game: GameData, section: String) -> Array:
	var key := record_key(section)
	if _data().has_section_key("records", key):
		return _data().get_value("records", key)
	var out := []
	var table := StrSettings.from_archive(game.store, "data/gamestructure/hiscores.str") if game else null
	if table:
		var names := _array(table.get_string(key, "names"))
		var chars := _array(table.get_string(key, "characters"))
		var times := table.get_floats(key, "lap times")
		for i in mini(int(table.get_string(key, "Number of Entries", "0")), times.size()):
			out.append({"name": names[i] if i < names.size() else "", "character": chars[i] if i < chars.size() else "",
				"time": times[i]})
	return out


static func _array(v: String) -> PackedStringArray:
	var out := PackedStringArray()
	for part in v.strip_edges().trim_prefix("{").trim_suffix("}").split(",", false):
		out.append(part.strip_edges())
	return out


## Enters a lap in the track's table. Returns its place (0 = new track
## record), or -1 if it isn't among the best 12.
static func enter_record(game: GameData, section: String, player_name: String, character: String, time: float) -> int:
	if time <= 0.0:
		return -1
	var table := records(game, section)
	var place := table.size()
	for i in table.size():
		if time < float(table[i].time):
			place = i
			break
	if place >= RECORD_ENTRIES:
		return -1
	table.insert(place, {"name": player_name, "character": character, "time": time})
	if table.size() > RECORD_ENTRIES:
		table.resize(RECORD_ENTRIES)
	_data().set_value("records", record_key(section), table)
	return place


static func best_lap(section: String, car_folder: String) -> float:
	return _data().get_value("best_laps", "%s|%s" % [section, car_folder], 0.0)


## Your best lap on a track in any car: {time, car} or {} if none.
static func best_lap_any(section: String) -> Dictionary:
	var best := {}
	if not _data().has_section("best_laps"):
		return best
	for k in _data().get_section_keys("best_laps"):
		var parts := k.split("|")
		if parts.size() == 2 and parts[0] == section:
			var t: float = _data().get_value("best_laps", k)
			if best.is_empty() or t < best.time:
				best = {"time": t, "car": parts[1]}
	return best


## Returns true if it beats your best lap for this track and car.
static func enter_lap(section: String, car_folder: String, time: float) -> bool:
	if time <= 0.0:
		return false
	var old := best_lap(section, car_folder)
	if old > 0.0 and old <= time:
		return false
	_data().set_value("best_laps", "%s|%s" % [section, car_folder], time)
	return true


static func best_race(section: String, laps: int) -> float:
	return _data().get_value("best_races", "%s|%d" % [section, laps], 0.0)


static func enter_race(section: String, laps: int, time: float) -> bool:
	if time <= 0.0:
		return false
	var old := best_race(section, laps)
	if old > 0.0 and old <= time:
		return false
	_data().set_value("best_races", "%s|%d" % [section, laps], time)
	return true


## Championship progress: any value under a key (for roadmap 1.3).
static func get_progress(key: String, default: Variant = null) -> Variant:
	return _data().get_value("championship", key, default)


static func set_progress(key: String, value: Variant) -> void:
	if value == null:
		if _data().has_section_key("championship", key):
			_data().erase_section_key("championship", key)
	else:
		_data().set_value("championship", key, value)
