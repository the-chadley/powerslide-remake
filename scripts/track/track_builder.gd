class_name TrackBuilder
extends RefCounted
## Turns a track's .de2 mesh and .tex textures from the player's install into
## Godot nodes. One surface per texture, highest LOD of every part.

const TRACKS_ROOT := "data/tracks"

## When true, materials ignore scene lights and show the game's baked vertex
## lighting, like the original. When false, they are lit by the scene.
var faithful_lighting := true

var _texture_cache: Dictionary = {}


## Lists track meshes in the archive as {"folder": "desert", "de2": "deserttrack.de2"}.
static func list_tracks(archive: PFArchive) -> Array:
	var out: Array = []
	for p in archive.list_files(TRACKS_ROOT):
		var rel := p.trim_prefix(TRACKS_ROOT + "/")
		var bits := rel.split("/")
		if bits.size() == 2 and bits[1].ends_with(".de2"):
			out.append({"folder": bits[0], "de2": bits[1]})
	return out


## Returns a MeshInstance3D for the track, or null if it cannot be read.
func build(archive: PFArchive, folder: String, de2_name: String) -> MeshInstance3D:
	var base := TRACKS_ROOT.path_join(folder)
	var bytes := archive.read_file(base.path_join(de2_name))
	if bytes.is_empty():
		push_error("Track mesh not found: %s/%s" % [base, de2_name])
		return null
	var de2 := DE2Mesh.parse(bytes)
	if de2 == null:
		push_error("Could not parse %s/%s" % [base, de2_name])
		return null

	var mesh := build_mesh(de2)
	var tex_folder := base.path_join("textures")
	for s in mesh.get_surface_count():
		var tex_name := mesh.surface_get_name(s)
		mesh.surface_set_material(s, _make_material(archive, tex_folder, tex_name))

	var mi := MeshInstance3D.new()
	mi.name = folder
	mi.mesh = mesh
	return mi


## Triangles with this flag and the placeholder texture are invisible walls
## (collision only); the original doesn't draw them. Devil's Elbow has 374,
## which showed as flat white panels along the road.
const HIDDEN_FLAG := 16
const PLACEHOLDER_TEXTURE := "defaulttexture"


## Builds an ArrayMesh with one surface per texture, named after the texture.
## By default uses the most detailed LOD of every part; pass part_indices to
## build only some parts (e.g. one wheel of a car). Invisible walls are left
## out (collision is read separately, by TrackCollision).
static func build_mesh(de2: DE2Mesh, part_indices := PackedInt32Array()) -> ArrayMesh:
	# texture base name -> SurfaceTool
	var tools: Dictionary = {}
	if part_indices.is_empty():
		part_indices = de2.highest_lod_parts
	if part_indices.is_empty():
		part_indices = PackedInt32Array(range(de2.parts.size()))

	for pi in part_indices:
		if pi < 0 or pi >= de2.parts.size():
			continue
		var tris: PackedInt32Array = de2.parts[pi].tris
		for t in range(0, tris.size(), 8):
			var tex_name := de2.texture_base_name(tris[t + 7])
			if (tris[t + 6] & HIDDEN_FLAG) != 0 and tex_name.to_lower() == PLACEHOLDER_TEXTURE:
				continue
			var st: SurfaceTool = tools.get(tex_name)
			if st == null:
				st = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[tex_name] = st
			var decal := (tris[t + 6] & 3) == 0
			# Mirroring Z (left-handed -> Godot's right-handed) flips the
			# winding, so emit the corners in reverse order.
			for k in [0, 2, 1]:
				var v := de2.vertices[tris[t + k]]
				var ti := tris[t + 3 + k]
				if decal:
					st.set_color(Color.WHITE)
					st.set_uv(de2.decal_uvs[ti] if ti < de2.decal_uvs.size() else Vector2.ZERO)
				else:
					st.set_color(de2.uv_colors[ti] if ti < de2.uv_colors.size() else Color.WHITE)
					st.set_uv(de2.uvs[ti] if ti < de2.uvs.size() else Vector2.ZERO)
				st.add_vertex(Coords.position(v))

	var mesh := ArrayMesh.new()
	var names := tools.keys()
	names.sort()
	for tex_name: String in names:
		var st: SurfaceTool = tools[tex_name]
		st.generate_normals()
		st.commit(mesh)
		mesh.surface_set_name(mesh.get_surface_count() - 1, tex_name)
	return mesh


func _make_material(archive: PFArchive, folder: String, tex_name: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	if faithful_lighting:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var tex := _load_texture(archive, folder, tex_name)
	if tex != null:
		mat.albedo_texture = tex
	else:
		mat.albedo_color = Color(1, 0, 1)
	return mat


func _load_texture(archive: PFArchive, folder: String, tex_name: String) -> Texture2D:
	var key := folder + "/" + tex_name
	if _texture_cache.has(key):
		return _texture_cache[key]
	var img := TexImage.load_from_archive(archive, folder, tex_name)
	var tex: Texture2D = null
	if img != null:
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	else:
		push_warning("Missing texture %s/%s" % [folder, tex_name])
	_texture_cache[key] = tex
	return tex
