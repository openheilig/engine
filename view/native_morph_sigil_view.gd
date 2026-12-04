extends RefCounted
## LGP 847BAC6 draws two ground quads, then their matching ONE/ONE glows.
const TEXTURES := ["FX_PENTA.TGA", "FX_TRIBALS3_VAMP.TGA", "FX_PENTA_G.TGA", "FX_TRIBALS3_VAMP_G.TGA"]
const ADD_SHADER := preload("res://shaders/native_corpse_add.gdshader")
const CORNERS := [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]
var _textures: Array[Texture2D] = []
var _add: ShaderMaterial
var _points := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _uv := PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(0, 1)])
var _indices := PackedInt32Array([0, 1, 2, 2, 1, 3])
var _color := PackedColorArray([Color.WHITE])


func mount(pak: Sacred.Pak) -> String:
	var loaded: Array[Texture2D] = []
	for name: String in TEXTURES:
		var id := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.TextureFormat.decode_texture(pak, id, false) if id >= 0 else null
		if image == null: return "FX866 cannot decode its authored texture " + name
		loaded.append(ImageTexture.create_from_image(image))
	_textures = loaded
	_add = ShaderMaterial.new()
	_add.shader = ADD_SHADER
	return ""


func draw(item: RID, packet: Dictionary, project: Callable, additive: RID) -> Dictionary:
	if _textures.size() != 4 or not item.is_valid() or not additive.is_valid() or not project.is_valid():
		return {"error": "FX866 lacks its exact textures, two floor slots or projection"}
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_clear(additive)
	RenderingServer.canvas_item_set_material(additive, _add.get_rid())
	for layer: RID in [item, additive]:
		RenderingServer.canvas_item_set_default_texture_filter(layer, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	var phase: Vector3 = packet["state"]["phase"]
	var intensity := float(int(255.0 * float(phase.z))) / 255.0
	if intensity == 0.0: return {"ok": true}
	var center: Vector3 = packet["position"]
	for sigil in 2:
		var half_size := 30.0 if sigil == 0 else 40.0
		var angle := -phase.y if sigil == 0 else phase.y
		for corner in 4:
			var offset: Vector2 = CORNERS[corner].rotated(angle) * half_size
			var projected: Variant = project.call(center + Vector3(offset.x, offset.y, 0.0))
			if not projected is Vector2 or not projected.is_finite():
				return {"error": "FX866 requires the actual displayed floor projection"}
			_points[corner] = projected
		_color[0] = Color(1.0, 1.0, 1.0, intensity)
		RenderingServer.canvas_item_add_triangle_array(item, _indices, _points, _color, _uv,
			PackedInt32Array(), PackedFloat32Array(), _textures[sigil].get_rid())
		_color[0] = Color(intensity, intensity, intensity, 1.0)
		RenderingServer.canvas_item_add_triangle_array(additive, _indices, _points, _color, _uv,
			PackedInt32Array(), PackedFloat32Array(), _textures[sigil + 2].get_rid())
	return {"ok": true}
