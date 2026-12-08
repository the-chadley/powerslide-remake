class_name ITSSound
extends RefCounted
## Reads the game's .its sound files, which are Impulse Tracker samples
## ("IMPS" header, 80 bytes):
##   18 u8  flags: 1 sample present, 2 16-bit, 16 loop
##   46 u8  convert: 1 signed samples
##   48 u32 length (samples), 52 u32 loop start, 56 u32 loop end
##   60 u32 playback rate (C5 speed), 72 u32 offset of the sample data
## dm999/powerslideremake (MIT) reads the same files as signed 8-bit; the rate
## and loop points come from the Impulse Tracker layout.


## The sample as a Godot stream, or null. loop forces looping on or off;
## leave it null to use the file's own loop flag.
static func load(archive: PFArchive, path: String, loop: Variant = null) -> AudioStreamWAV:
	var b := archive.read_file(path)
	if b.size() < 80 or b.slice(0, 4).get_string_from_ascii() != "IMPS":
		return null
	var flags := b[18]
	var signed := (b[46] & 1) != 0
	var sixteen := (flags & 2) != 0
	var length := b.decode_u32(48)
	var loop_start := b.decode_u32(52)
	var loop_end := b.decode_u32(56)
	var rate := b.decode_u32(60)
	var offset := b.decode_u32(72)
	var width := 2 if sixteen else 1
	var data := b.slice(offset, offset + length * width)
	if not signed:
		# Godot wants signed samples.
		if sixteen:
			for i in range(0, data.size() - 1, 2):
				data.encode_s16(i, data.decode_u16(i) - 32768)
		else:
			for i in data.size():
				data[i] = (data[i] + 128) & 0xFF
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS if sixteen else AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = rate if rate > 0 else 22050
	s.stereo = false
	s.data = data
	var looping: bool = (flags & 16) != 0 if loop == null else bool(loop)
	if looping:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if loop_end <= loop_start or loop_end > data.size() / width:
			loop_start = 0
			loop_end = data.size() / width
		s.loop_begin = loop_start
		s.loop_end = loop_end
	return s
