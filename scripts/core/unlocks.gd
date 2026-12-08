class_name Unlocks
extends RefCounted
## The original's unlocks, used only with Options > Game > Original unlocks
## (off by default; the installed game ships with everything open). From a
## fresh start you have the first three tracks, four cars and Novice; each
## championship win opens more, as the original: Novice opens Devil's Elbow
## and Mineshafted, Advanced the Freezer, Urban Brawl, Nutopia, the Stunt
## track, the Pickup and the Skeeto, Expert the Luge and the Supercar. Each
## difficulty opens with a win on the one before. The Fox and Hounds
## arenas are always open. Wins come from the championship awards kept in
## SaveData (Championship.WIN + difficulty).

const LEVELS := ["Novice", "Advanced", "Expert", "Insane"]
## Track or car -> the difficulty whose championship win opens it.
const NEEDS := {
	"mountain forest track": 0, "mineshaft": 0,
	"alpine track": 1, "city track": 1, "nutopia track": 1, "stunt track": 1, "pickup": 1, "skeeto": 1,
	"luge track": 2, "supercar": 2,
}


static func active() -> bool:
	return GameSettings.original_unlocks


static func has_won(level: int) -> bool:
	return SaveData.get_progress("awards", []).has(Championship.WIN + level)


## What opens a track (section without " parameters", any case) or car
## folder: "" when open, else e.g. "Win the Novice Championship to unlock".
static func lock_of(key: String) -> String:
	if not active():
		return ""
	var level: int = NEEDS.get(key.to_lower(), -1)
	if level < 0 or has_won(level):
		return ""
	return "Win the %s Championship to unlock" % LEVELS[level]


static func difficulty_lock(level: int) -> String:
	if not active() or level == 0 or has_won(level - 1):
		return ""
	return "Win the %s Championship to unlock" % LEVELS[level - 1]
