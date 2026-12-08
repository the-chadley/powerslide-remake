class_name RaceLineup
extends RefCounted
## Picks the 11 opponents for a race the way the original does for each
## difficulty, and which of the track's AI brains (slots) each one uses.
## Port of RacingGridGeneration from dm999/powerslideremake (MIT).
## Grid order follows the original: opponents fill start positions 0-10 and
## the player starts at the back, in position 11.

const DIFFICULTIES := ["easy", "medium", "hard", "insane"]
const OPPONENTS := 11

# Character index -> AI slot (easy, medium, hard).
const SLOT_REMAP := [0, 1, 5, 1, 2, 6, 4, 2, 3, 4, 7, 7, 0, 3, 8, 9, 3, 4, 9, 1, 6, 10, 11, 5, 8, 2, 7, 8, 9, 6, 5, 0]
const INSANE_SLOTS := {29: 6, 26: 7, 6: 4, 13: 3, 27: 8, 25: 2, 28: 9, 19: 1, 30: 5, 16: 10, 5: 11}

# The original's fixed "random" picks from the character roster.
const PICKS := {
	"easy": [8, 20, 10, 9, 14, 15, 2, 21, 22, 1, 0, 7],
	"medium": [16, 5, 3, 11, 24, 18, 4, 17, 23, 12, 8, 20],
	"hard": [29, 26, 6, 13, 27, 25, 28, 19, 30, 31, 16, 5],
	"insane": [29, 26, 6, 13, 27, 25, 28, 19, 30, 31, 16, 5],
}


## Returns OPPONENTS entries {"character", "car", "slot"} for grid positions 0..10.
## player_character is left out of the field (another driver takes their place).
static func build(game: GameData, difficulty: String, player_character: String) -> Array[Dictionary]:
	var pool: Array[String] = []
	for c in _available_characters(game):
		if _car_of(game, c) != "supercar":
			pool.append(c)
	var picks: Array = PICKS.get(difficulty, PICKS.medium)
	var insane := difficulty == "insane"

	var out: Array[Dictionary] = []
	for q in OPPONENTS:
		# With a full field the original's ordering is 0..10, taken in reverse.
		var idx: int = picks[OPPONENTS - 1 - q]
		out.append(_entry(game, pool, idx, insane))

	# If the player's driver is in the field, swap in the first unused pick.
	for i in out.size():
		if out[i].character != player_character.to_lower():
			continue
		for idx: int in picks:
			var c := pool[idx % pool.size()]
			if c == player_character.to_lower() or out.any(func(e: Dictionary) -> bool: return e.character == c):
				continue
			out[i] = _entry(game, pool, idx, insane)
			break
	return out


static func _entry(game: GameData, pool: Array[String], idx: int, insane: bool) -> Dictionary:
	var c := pool[idx % pool.size()]
	var slot: int = INSANE_SLOTS.get(idx, idx % 12) if insane else SLOT_REMAP[idx]
	return {"character": c, "car": _car_of(game, c), "slot": slot}


static func _available_characters(game: GameData) -> PackedStringArray:
	var raw := game.settings.get_string("", "available characters")
	var out := PackedStringArray()
	for c in raw.trim_prefix("{").trim_suffix("}").split(","):
		if c.strip_edges() != "":
			out.append(c.strip_edges().to_lower())
	return out


static func _car_of(game: GameData, character: String) -> String:
	return game.settings.get_string(character + " parameters", "car").to_lower()
