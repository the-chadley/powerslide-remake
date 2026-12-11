class_name GameInstall
extends RefCounted
## Finds the player's own Powerslide install. The remake never ships or copies
## original assets: everything is read from this folder at runtime, read-only.
##
## Lookup order:
##   1. --powerslide-dir=<path> on the command line (after "--")
##   2. POWERSLIDE_DIR environment variable
##   3. "install_dir" in user://settings.cfg, section [game] (set when the
##      player browses to it from the "Powerslide not found" screen)
##   4. A "Powerslide" folder next to the remake's own program
##   5. Every Steam library (Windows: Steam's path from the registry; Linux:
##      ~/.steam and ~/.local/share/Steam, Flatpak; Mac: Application
##      Support), then GOG's registry entries and common folders.
## A folder counts if it holds data.pf and store.pf.

const COMMON := [
	"C:/Steam/steamapps/common/Powerslide",
	"C:/Program Files (x86)/Steam/steamapps/common/Powerslide",
	"C:/Program Files/Steam/steamapps/common/Powerslide",
	"C:/GOG Games/Powerslide",
	"C:/Program Files (x86)/GOG Galaxy/Games/Powerslide",
	"C:/Program Files/GOG Galaxy/Games/Powerslide",
]

static var _found := "?"


static func find_install_dir() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--powerslide-dir="):
			# Asked for a folder: that one or none (no searching).
			var dir := arg.trim_prefix("--powerslide-dir=")
			return dir if is_valid_install(dir) else ""

	var env := OS.get_environment("POWERSLIDE_DIR")
	if env != "" and is_valid_install(env):
		return env

	GameSettings.ensure_loaded()
	if is_valid_install(GameSettings.install_dir):
		return GameSettings.install_dir

	# The searching below runs programs and reads files: do it once.
	if _found == "?":
		_found = ""
		for dir in candidates():
			if is_valid_install(dir):
				_found = dir
				break
	return _found


## Every place worth looking, most likely first.
static func candidates() -> PackedStringArray:
	var out := PackedStringArray()
	if OS.has_feature("template"):
		out.append(OS.get_executable_path().get_base_dir().path_join("Powerslide"))
	for lib in steam_libraries():
		out.append(lib.path_join("steamapps/common/Powerslide"))
		out.append(lib.path_join("steamapps/common/powerslide"))
	out.append_array(_gog_paths())
	out.append_array(COMMON)
	return out


## Steam library folders on this machine.
static func steam_libraries() -> PackedStringArray:
	var roots := PackedStringArray()
	match OS.get_name():
		"Windows":
			var out: Array = []
			if OS.execute("reg", ["query", "HKCU\\Software\\Valve\\Steam", "/v", "SteamPath"], out) == 0 and not out.is_empty():
				for line in String(out[0]).split("\n"):
					if line.contains("SteamPath"):
						roots.append(line.get_slice("REG_SZ", 1).strip_edges())
			roots.append("C:/Program Files (x86)/Steam")
		"Linux", "FreeBSD":
			var home := OS.get_environment("HOME")
			roots.append_array([home.path_join(".steam/steam"), home.path_join(".local/share/Steam"),
				home.path_join(".var/app/com.valvesoftware.Steam/.local/share/Steam")])
		"macOS":
			roots.append(OS.get_environment("HOME").path_join("Library/Application Support/Steam"))
	var libs := PackedStringArray()
	for root in roots:
		root = root.replace("\\", "/")
		if root == "" or libs.has(root):
			continue
		libs.append(root)
		var vdf := root.path_join("steamapps/libraryfolders.vdf")
		if FileAccess.file_exists(vdf):
			for path in parse_library_folders(FileAccess.get_file_as_string(vdf)):
				if not libs.has(path):
					libs.append(path)
	return libs


## The "path" entries of Steam's libraryfolders.vdf.
static func parse_library_folders(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var re := RegEx.create_from_string("\"path\"\\s+\"([^\"]+)\"")
	for m in re.search_all(text):
		out.append(m.get_string(1).replace("\\\\", "/").replace("\\", "/"))
	return out


## GOG Galaxy and the GOG installers record their games in the registry.
static func _gog_paths() -> PackedStringArray:
	var out := PackedStringArray()
	if OS.get_name() != "Windows":
		return out
	for key in ["HKLM\\SOFTWARE\\WOW6432Node\\GOG.com\\Games", "HKLM\\SOFTWARE\\GOG.com\\Games"]:
		var res: Array = []
		if OS.execute("reg", ["query", key, "/s", "/v", "path"], res) != 0 or res.is_empty():
			continue
		for line in String(res[0]).split("\n"):
			if line.contains("REG_SZ") and line.to_lower().contains("powerslide"):
				out.append(line.get_slice("REG_SZ", 1).strip_edges().replace("\\", "/"))
	return out


## Remember the folder the player picked (in settings.cfg, through
## GameSettings so its own saves keep it).
static func save_install_dir(dir: String) -> void:
	GameSettings.install_dir = dir
	GameSettings.save()
	_found = "?"


## The install for a folder the player picked. Forgiving, since people often
## pick one level off: the install itself, a folder inside it (music), the
## folder above it (steamapps/common) or a whole Steam library. "" if none.
static func resolve_pick(dir: String) -> String:
	dir = dir.replace("\\", "/").rstrip("/")
	if dir == "":
		return ""
	var tries := PackedStringArray([dir, dir.get_base_dir()])
	for sub in ["Powerslide", "powerslide", "common/Powerslide", "steamapps/common/Powerslide"]:
		tries.append(dir.path_join(sub))
	for t in tries:
		if is_valid_install(t):
			return t
	return ""


static func is_valid_install(dir: String) -> bool:
	return dir != "" and FileAccess.file_exists(dir.path_join("data.pf")) \
		and FileAccess.file_exists(dir.path_join("store.pf"))
