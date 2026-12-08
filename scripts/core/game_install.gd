class_name GameInstall
extends RefCounted
## Finds the player's own Powerslide install. The remake never ships or copies
## original assets: everything is read from this folder at runtime, read-only.
##
## Lookup order:
##   1. --powerslide-dir=<path> on the command line (after "--")
##   2. POWERSLIDE_DIR environment variable
##   3. "install_dir" in user://settings.cfg, section [game]
##   4. Common Steam / GOG locations

const DEFAULT_CANDIDATES := [
	"C:/Steam/steamapps/common/Powerslide",
	"C:/Program Files (x86)/Steam/steamapps/common/Powerslide",
	"C:/Program Files/Steam/steamapps/common/Powerslide",
	"C:/GOG Games/Powerslide",
]

const SETTINGS_PATH := "user://settings.cfg"


static func find_install_dir() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--powerslide-dir="):
			var dir := arg.trim_prefix("--powerslide-dir=")
			if is_valid_install(dir):
				return dir

	var env := OS.get_environment("POWERSLIDE_DIR")
	if env != "" and is_valid_install(env):
		return env

	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved: String = cfg.get_value("game", "install_dir", "")
		if saved != "" and is_valid_install(saved):
			return saved

	for dir in DEFAULT_CANDIDATES:
		if is_valid_install(dir):
			return dir

	return ""


static func save_install_dir(dir: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("game", "install_dir", dir)
	cfg.save(SETTINGS_PATH)


static func is_valid_install(dir: String) -> bool:
	return FileAccess.file_exists(dir.path_join("data.pf"))
