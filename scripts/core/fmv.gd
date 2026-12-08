class_name Fmv
extends RefCounted
## The original's full-motion videos (gameshell.pf: ratbag.avi, intro.avi,
## cup.avi and the fruit award clips). They are Cinepak AVIs, which Godot
## can't play, so each is converted once to Ogg Theora with FFmpeg into
## user://fmv on this machine. Nothing is copied into the project.
##
## FFmpeg is looked for on PATH, then where winget puts it, then at the path
## in settings.cfg ([video] ffmpeg). Without it the videos are skipped.

const DIR := "user://fmv"
## Every clip the game uses, in the order to convert them in the background.
const CLIPS := ["ratbag", "intro", "cup", "apple", "banana", "orange", "sberry", "tangelo", "peach",
	"passion", "cherry", "papaya", "mango", "rberry", "brussel"]

static var _ffmpeg := "?"
static var _mutex := Mutex.new()
static var _busy := {}            # clip -> true while converting
static var _thread: Thread


## The clip's .ogv path, if it has been converted, else "".
static func ready_path(clip: String) -> String:
	var p := ProjectSettings.globalize_path(DIR.path_join(clip + ".ogv"))
	_mutex.lock()
	var busy: bool = _busy.has(clip)
	_mutex.unlock()
	return p if not busy and FileAccess.file_exists(p) else ""


static func available() -> bool:
	return ffmpeg() != "" and GameInstall.find_install_dir() != ""


## Convert one clip now (blocking; a few seconds for the intro). Safe to
## call from a thread. Returns its path, or "" if it can't be done.
static func convert_clip(clip: String) -> String:
	var done := ready_path(clip)
	if done != "":
		return done
	var exe := ffmpeg()
	var dir := GameInstall.find_install_dir()
	if exe == "" or dir == "":
		return ""
	_mutex.lock()
	if _busy.has(clip):
		_mutex.unlock()
		return ""
	_busy[clip] = true
	_mutex.unlock()
	var out := ""
	var bytes := PackedByteArray()
	for pf in ["patch.pf", "gameshell.pf"]:
		var a := PFArchive.new()
		if a.open(dir.path_join(pf)) == OK and a.has_file("data/gameshell/%s.avi" % clip):
			bytes = a.read_file("data/gameshell/%s.avi" % clip)
			break
	if not bytes.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
		var avi := ProjectSettings.globalize_path(DIR.path_join(clip + ".tmp.avi"))
		var part := ProjectSettings.globalize_path(DIR.path_join(clip + ".tmp.ogv"))
		var f := FileAccess.open(avi, FileAccess.WRITE)
		if f:
			f.store_buffer(bytes)
			f.close()
			var args := ["-v", "error", "-y", "-i", avi, "-c:v", "libtheora", "-q:v", "9",
				"-c:a", "libvorbis", "-q:a", "6", "-ar", "44100", "-f", "ogg", part]
			if OS.execute(exe, args) == 0 and FileAccess.file_exists(part):
				out = ProjectSettings.globalize_path(DIR.path_join(clip + ".ogv"))
				DirAccess.rename_absolute(part, out)
			DirAccess.remove_absolute(avi)
			if FileAccess.file_exists(part):
				DirAccess.remove_absolute(part)
	_mutex.lock()
	_busy.erase(clip)
	_mutex.unlock()
	return out


## Convert whatever isn't done yet, in the background, the given clips
## first.
static func prepare_all(first: Array = []) -> void:
	if not available():
		return
	var order: Array = first.duplicate()
	for c: String in CLIPS:
		if not order.has(c):
			order.append(c)
	var todo: Array = order.filter(func(c: String) -> bool: return ready_path(c) == "")
	if todo.is_empty() or preparing():
		return
	if _thread != null:
		_thread.wait_to_finish()
	_thread = Thread.new()
	_thread.start(func() -> void:
		for c: String in todo:
			convert_clip(c))


## The background conversion is running.
static func preparing() -> bool:
	return _thread != null and _thread.is_alive()


## Wait for the background conversion (at exit).
static func finish() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## The clip for an award (Championship award id), as the original's fruit.
static func award_clip(id: int) -> String:
	return ["apple", "banana", "orange", "sberry", "tangelo", "peach", "passion",
		"cherry", "papaya", "mango", "rberry", "brussel"][Championship.fruit_of(id)]


static func ffmpeg() -> String:
	if _ffmpeg != "?":
		return _ffmpeg
	_ffmpeg = ""
	GameSettings.ensure_loaded()
	var candidates: Array[String] = []
	var custom := GameSettings.ffmpeg_path
	if custom != "":
		candidates.append(custom)
	for p in OS.get_environment("PATH").split(";" if OS.get_name() == "Windows" else ":", false):
		candidates.append(p.path_join("ffmpeg.exe" if OS.get_name() == "Windows" else "ffmpeg"))
	var winget := OS.get_environment("LOCALAPPDATA").path_join("Microsoft/WinGet/Packages")
	var d := DirAccess.open(winget)
	if d:
		for pkg in d.get_directories():
			if pkg.to_lower().contains("ffmpeg"):
				var inner := DirAccess.open(winget.path_join(pkg))
				if inner:
					for sub in inner.get_directories():
						candidates.append(winget.path_join(pkg).path_join(sub).path_join("bin/ffmpeg.exe"))
	for c in candidates:
		if FileAccess.file_exists(c):
			_ffmpeg = c
			break
	return _ffmpeg
