extends SceneTree
## The original's videos: FFmpeg found, a clip converted to Ogg Theora in
## user://fmv and playable, award clips mapped, and the front end carrying on
## to the title when videos can't play (headless).
##   godot --headless --path . --script res://tests/fmv_test.gd

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(Fmv.award_clip(Championship.WIN) == "apple", "Novice win is the apple")
	_check(Fmv.award_clip(Championship.HOT_TIME + 3) == "rberry", "a hot lap is the raspberry")
	_check(Fmv.award_clip(Championship.LAST_EVERY) == "brussel", "coming last every race is the sprout")
	_check(Fmv.award_clip(Championship.INSANE_CAR + 2) == "mango", "Insane with a car is the mango")

	if not Fmv.available():
		print("skip FFmpeg or the install not found: conversion not tested")
	else:
		var path := ProjectSettings.globalize_path(Fmv.DIR.path_join("passion.ogv"))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		var t := Time.get_ticks_msec()
		var got := Fmv.convert_clip("passion")
		_check(got != "" and FileAccess.file_exists(got), "a clip converts (%d ms)" % (Time.get_ticks_msec() - t))
		_check(Fmv.ready_path("passion") == got, "and is then ready")
		var f := FileAccess.open(got, FileAccess.READ)
		_check(f != null and f.get_buffer(4).get_string_from_ascii() == "OggS", "as an Ogg file")
		var stream := VideoStreamTheora.new()
		stream.file = got
		var vp := VideoStreamPlayer.new()
		root.add_child(vp)
		vp.stream = stream
		vp.play()
		await process_frame
		_check(vp.is_playing() and vp.get_stream_length() > 3.0, "Godot plays it as Theora (%.1f s)" % vp.get_stream_length())
		vp.queue_free()
		_check(Fmv.convert_clip("nosuchclip") == "", "a clip that isn't there gives nothing")

	# The championship remembers that its videos were shown.
	var c := Championship.new()
	c.tracks = PackedStringArray(["a"])
	c.videos_shown = true
	_check(Championship.from_dict(c.to_dict()).videos_shown, "videos_shown survives a save")

	# Headless: the player does nothing and finishes at once.
	var p := FmvPlayer.play(root, ["intro"])
	var done := [false]
	p.finished.connect(func() -> void: done[0] = true)
	for i in 5:
		await process_frame
	_check(done[0], "headless, the player finishes straight away")

	print("FAILURES: %d" % failures)
	quit(failures)
