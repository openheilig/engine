extends RefCounted
## LGP 847082A subtype0 -> 84232E8 flags17: retint the real spark
## texture and emit camera-facing ONE/ONE quads in the source floor slot.
const Source := preload("res://world/native_morph_burst.gd")
const ADD_SHADER := preload("res://shaders/native_corpse_add.gdshader")
var _spark: Texture2D
var _material := ShaderMaterial.new()
var _positions := PackedVector2Array()
var _uvs := PackedVector2Array()
var _triangles := PackedInt32Array()
var _tint := PackedColorArray([Color(1, 64.0 / 255.0, 64.0 / 255.0, 1)])
var _billboard := Basis.IDENTITY


static func sample(install: String, models: Sacred.Models, items: Sacred.Items,
		actor: ActorState, height: float) -> Dictionary:
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	for name: String in preload("res://view/native_morph_sigil_view.gd").TEXTURES \
			+ [Source.SPARK_TEXTURE, Source.BLOODLINES_TEXTURE]:
		var texture := Sacred.TextureFormat.find_model_texture(pak, name)
		if texture < 0 or Sacred.TextureFormat.decode_texture(pak, texture, false) == null:
			return {"error": "Region19 morph requires " + name}
	var sounds := Sacred.Pak.new(install.path_join("pak/sound.pak"))
	const vo := 2082
	if vo >= sounds.kinds.size(): return {"error": "FX866 sound2082 is not mounted"}
	var bytes := sounds.blob(vo)
	match int(sounds.kinds[vo]):
		0x20:
			if preload("res://formats/sound_stream.gd").decode_wave(bytes).has("error"):
				return {"error": "FX866 sound2082 wave decode refused"}
		0x21:
			if AudioStreamOggVorbis.load_from_buffer(bytes) == null:
				return {"error": "FX866 sound2082 Ogg decode refused"}
		_:
			return {"error": "FX866 sound2082 codec is unsupported"}
	var view := PlayerView.new(models, items.name_of(45), pak, items.texture_of(45))
	var node := view.node as ModelView
	if node == null: return {"error": "FX856 needs the source gargoyle mesh"}
	var basis := PlayerView.NativeActorShadow.actor_basis(actor.cell, actor.facing, models.native_scale(view.model_index))
	view._place_native_transform(actor.cell, basis, height)
	var result := node.native_corpse_surface() if basis.is_finite() and view.apply_native_motion(models, actor.native_motion) \
		else {"error": "FX856 needs the source gargoyle pose"}
	node.free()
	return result


func mount(pak: Sacred.Pak, billboard: Basis) -> String:
	if not billboard.is_finite(): return "FX856 requires the original camera basis"
	var id := Sacred.TextureFormat.find_model_texture(pak, Source.SPARK_TEXTURE)
	var image := Sacred.TextureFormat.decode_texture(pak, id, false) if id >= 0 else null
	if image == null: return "FX856 requires the mounted spark texture"
	_spark = ImageTexture.create_from_image(image)
	_material.shader = ADD_SHADER
	_billboard = billboard
	return ""


func draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	if _spark == null or not item.is_valid() or not project.is_valid():
		return {"error": "FX856 needs its mounted art, native floor slot and projected body vertices"}
	RenderingServer.canvas_item_clear(item)
	var state: Dictionary = packet["state"]
	var size: float = state["size"]
	if size <= 0.0: return {"ok": true}
	var points: PackedVector3Array = state["points"]
	if _positions.size() != points.size() * 4:
		_resize(points.size())
	var x := _billboard.x * size
	var y := _billboard.y * size
	for i in points.size():
		var p := points[i]
		var vertex := i * 4
		_positions[vertex] = project.call(p - x - y)
		_positions[vertex + 1] = project.call(p - x + y)
		_positions[vertex + 2] = project.call(p + x - y)
		_positions[vertex + 3] = project.call(p + x + y)
	RenderingServer.canvas_item_set_material(item, _material.get_rid())
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	RenderingServer.canvas_item_add_triangle_array(item, _triangles, _positions, _tint, _uvs,
		PackedInt32Array(), PackedFloat32Array(), _spark.get_rid())
	return {"ok": true}


func _resize(count: int) -> void:
	_positions.resize(count * 4)
	_uvs.resize(count * 4)
	_triangles.resize(count * 6)
	for i in count:
		var vertex := i * 4
		_uvs[vertex] = Vector2(0, 1)
		_uvs[vertex + 1] = Vector2(0, 0)
		_uvs[vertex + 2] = Vector2(1, 1)
		_uvs[vertex + 3] = Vector2(1, 0)
		_triangles[i * 6] = vertex
		_triangles[i * 6 + 1] = vertex + 1
		_triangles[i * 6 + 2] = vertex + 2
		_triangles[i * 6 + 3] = vertex + 2
		_triangles[i * 6 + 4] = vertex + 1
		_triangles[i * 6 + 5] = vertex + 3
