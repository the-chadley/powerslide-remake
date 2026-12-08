class_name StrSettings
extends RefCounted
## Reader for Powerslide .str settings files (powerslide.str, params.str, ...).
##
## The files are INI-like text with every byte XOR-ed with 0xED (as in
## STRLoader from dm999/powerslideremake, MIT). Sections look like
## "[desert track parameters]" and values like "key = value",
## "key = {1.0, 2.0, 3.0}" or "base directory = data\\tracks\\desert\\".
## Section and key lookups are case-insensitive.

const XOR_KEY := 0xED

## lower-case section -> { lower-case key -> raw string value }
var sections: Dictionary = {}
## Section names in file order, original case.
var section_names := PackedStringArray()


static func from_archive(archive: PFArchive, file_path: String) -> StrSettings:
	var bytes := archive.read_file(file_path)
	if bytes.is_empty():
		return null
	return from_bytes(bytes)


static func from_bytes(bytes: PackedByteArray) -> StrSettings:
	var plain := bytes.duplicate()
	for i in plain.size():
		plain[i] = plain[i] ^ XOR_KEY
	var s := StrSettings.new()
	s._parse(plain.get_string_from_ascii())
	return s


func has_section(section: String) -> bool:
	return sections.has(section.to_lower())


func has_key(section: String, key: String) -> bool:
	var sec: Dictionary = sections.get(section.to_lower(), {})
	return sec.has(key.to_lower())


func get_string(section: String, key: String, default: String = "") -> String:
	var sec: Dictionary = sections.get(section.to_lower(), {})
	return sec.get(key.to_lower(), default)


func get_float(section: String, key: String, default: float = 0.0) -> float:
	var v := get_string(section, key)
	return default if v == "" else v.to_float()


## Parses "{a, b, c}" into floats.
func get_floats(section: String, key: String) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var v := get_string(section, key).strip_edges().trim_prefix("{").trim_suffix("}")
	if v == "":
		return out
	for part in v.split(","):
		out.append(part.strip_edges().to_float())
	return out


func get_vector3(section: String, key: String, default := Vector3.ZERO) -> Vector3:
	var f := get_floats(section, key)
	return default if f.size() < 3 else Vector3(f[0], f[1], f[2])


## Last folder of a path value such as "data\\cars\\feral max\\" -> "feral max".
func get_folder_name(section: String, key: String) -> String:
	var parts := get_string(section, key).replace("\\", "/").split("/", false)
	return "" if parts.is_empty() else parts[parts.size() - 1]


func _parse(text: String) -> void:
	# Keys before any [section] (as in params.str) go in section "".
	var current: Dictionary = {}
	sections[""] = current
	for raw_line in text.split("\n"):
		var line := raw_line.strip_edges()
		if line == "" or line.begins_with(";") or line.begins_with("//"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			var sec_name := line.substr(1, line.length() - 2).strip_edges()
			section_names.append(sec_name)
			current = sections.get(sec_name.to_lower(), {})
			sections[sec_name.to_lower()] = current
			continue
		var eq := line.find("=")
		if eq <= 0:
			continue
		current[line.substr(0, eq).strip_edges().to_lower()] = line.substr(eq + 1).strip_edges()
