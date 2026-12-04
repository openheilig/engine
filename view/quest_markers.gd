extends Control
## 8101454: native NPC_DIALOG textures/colours, including hidden states8/13.
## ponytail: screen-bounds anchoring; native world-quad raster parity remains open.
## 8101454 spans -10..10 and 20..40 in the camera-aligned quad.
const SIGN_PIXELS := Vector2(512.0 * 0.00374531839042902, 384.0 * 0.004999999888241291) * 20.0
const SHEETS := {0: "NPC_DIALOG_01.TGA", 1: "NPC_DIALOG_02.TGA",
	4: "NPC_DIALOG_05.TGA", 5: "NPC_DIALOG_07.TGA",
	10: "NPC_DIALOG_01.TGA", 11: "NPC_DIALOG_02.TGA",
	14: "NPC_DIALOG_05.TGA", 15: "NPC_DIALOG_07.TGA",
	32: "npc_dialog_smith.tga", 33: "npc_dialog_trader.tga",
	34: "npc_dialog_combo.tga", 35: "npc_dialog_trader.tga"}
var _pak: Sacred.Pak
var _textures: Dictionary[String, Texture2D] = {}
var _widgets: Dictionary[int, TextureRect] = {}
var _phase := PackedFloat32Array([0.0])
var _glow_material := ShaderMaterial.new()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_glow_material.shader = preload("res://shaders/quest_marker_glow.gdshader")

func configure(pak: Sacred.Pak) -> void:
	_pak = pak

static func sheet_name(state: int) -> String:
	if state in [8, 13]: return ""
	return SHEETS.get(state, "NPC_DIALOG_02.TGA") # Native red diagnostic default.

static func tint(state: int) -> Color:
	if state in [10, 11, 14, 15]: return Color.hex(0x3f3f3fff)
	return Color.YELLOW if SHEETS.has(state) else Color.RED

func update_markers(states: Dictionary[int, int], bounds: Dictionary[int, Rect2],
		references: Dictionary[int, int], clock_ms: int) -> void:
	for id in _widgets.keys():
		if not states.has(id):
			_widgets[id].queue_free()
			_widgets.erase(id)
		else:
			_widgets[id].visible = false
	for id: int in bounds:
		if not states.has(id): continue
		var state := states[id]
		var sheet := sheet_name(state)
		if sheet.is_empty(): continue
		var texture := _texture(sheet)
		if texture == null: continue
		var widget: TextureRect = _widgets.get(id)
		if widget == null:
			widget = TextureRect.new()
			widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
			widget.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			add_child(widget)
			_widgets[id] = widget
			var glow := TextureRect.new()
			glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			glow.material = _glow_material
			widget.add_child(glow)
		widget.texture = texture
		widget.self_modulate = tint(state)
		var rect := bounds[id]
		widget.position = rect.position
		widget.size = rect.size
		var glow := widget.get_child(0) as TextureRect
		glow.texture = texture
		glow.size = widget.size
		# The executable stores the phase in float32 before FSIN.
		_phase[0] = float((clock_ms + references[id] * 100) & 0xffffffff) * 0.004999999888241291
		var pulse := int((sin(_phase[0]) + 1.0) * 127.0)
		glow.self_modulate = Color8(pulse, pulse, pulse)
		widget.visible = true

func _texture(sheet: String) -> Texture2D:
	if _textures.has(sheet): return _textures[sheet]
	var index := Sacred.TextureFormat.find_model_texture(_pak, sheet)
	var image := Sacred.TextureFormat.decode_texture(_pak, index, false) if index >= 0 else null
	var texture := ImageTexture.create_from_image(image) if image != null else null
	_textures[sheet] = texture
	if texture == null: push_warning("Quest marker texture unavailable: %s" % sheet)
	return texture
