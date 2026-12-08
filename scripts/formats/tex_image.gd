class_name TexImage
extends RefCounted
## Decoder for Powerslide .tex textures.
##
## Format, ported from TEXLoader in dm999/powerslideremake (MIT, (c) 2024
## Dmitry Polubotko):
##   u8[20]  unknown
##   u32     width
##   u32     height
##   u32     depth     16 = RGB565, otherwise 32-bit BGRA
##   pixels, row by row from the top
##
## Track textures come as a mip chain of separate files: name_m_1.tex is the
## largest, then _m_2, _m_3, _m_4.

const HEADER_SIZE := 32


## Decodes .tex bytes into an RGBA8 Image, or returns null.
static func decode(bytes: PackedByteArray) -> Image:
	if bytes.size() < HEADER_SIZE:
		return null
	var w := bytes.decode_u32(20)
	var h := bytes.decode_u32(24)
	var depth := bytes.decode_u32(28)
	if w == 0 or h == 0 or w > 8192 or h > 8192:
		return null

	var count := w * h
	var rgba := PackedByteArray()
	rgba.resize(count * 4)

	if depth == 16:
		if bytes.size() < HEADER_SIZE + count * 2:
			return null
		for i in count:
			var px := bytes.decode_u16(HEADER_SIZE + i * 2)
			var r := (px >> 11) & 0x1F
			var g := (px >> 5) & 0x3F
			var b := px & 0x1F
			var o := i * 4
			rgba[o] = (r << 3) | (r >> 2)
			rgba[o + 1] = (g << 2) | (g >> 4)
			rgba[o + 2] = (b << 3) | (b >> 2)
			rgba[o + 3] = 255
	else:
		if bytes.size() < HEADER_SIZE + count * 4:
			return null
		for i in count:
			var s := HEADER_SIZE + i * 4
			var o := i * 4
			rgba[o] = bytes[s + 2]
			rgba[o + 1] = bytes[s + 1]
			rgba[o + 2] = bytes[s]
			rgba[o + 3] = bytes[s + 3]

	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)


## Loads the largest available mip of a texture from a folder in the archive.
## base_name is the texture name without extension, e.g. "sandt3dcopy".
static func load_from_archive(archive: PFArchive, folder: String, base_name: String) -> Image:
	for level in range(1, 5):
		var p := "%s/%s_m_%d.tex" % [folder, base_name, level]
		if archive.has_file(p):
			return decode(archive.read_file(p))
	var plain := "%s/%s.tex" % [folder, base_name]
	if archive.has_file(plain):
		return decode(archive.read_file(plain))
	return null
