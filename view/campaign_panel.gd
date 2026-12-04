extends Control
signal selected(selection: Dictionary)
signal cancelled

const Start := preload("res://view/campaign_start.gd")
const Preview := preload("res://view/campaign_preview.gd")
const Water := preload("res://shaders/campaign_basin.gdshader")
const CANVAS := Vector2i(1024, 768)
const Preferences := preload("res://view/player_settings.gd")
const WideArt := preload("res://view/wide_menu_art.gd")
const WIDE_MODEL_PAD := 64
const DESCRIPTION_IDS := [1061,1060,1064,1062,1063,1065]
const GOLD := Color("#f1dea5")
const BUNDLED := {
	"type_npc_zwerg": ["hero06.pax", "BundledDwarf", Preview.ROSTER[6][4], -1.0],
	"type_npc_daemonin": ["hero07.pax", "BundledDaemon", Preview.ROSTER[7][4], 1.0],
}
const EMPTY_SLOT_CENTERS := [Vector2(93,498), Vector2(218,381), Vector2(357,392),
	Vector2(527,446), Vector2(637,374), Vector2(716,426)]
const FOOTER := Rect2i(300,563,424,168)
const FRAME := Rect2i(320,583,384,128)
const SEPARATOR := Rect2i(300,683,424,16)

var campaign := ""
var _install := ""
var _class := ""
var _hovered := ""
var _basin: ShaderMaterial
var _basin_art: ColorRect
var _wide := WideArt.new(true)
var _has_reflection := false
var _ripple_time := 0.0
var _chrome: RetailChrome
var _viewport: SubViewport
var _preview: Preview
var _fresh_stage: Node3D
var _export_stage: Node3D
var _fresh_art: Control
var _export_art: Control
var _roster: Control
var _bundled_roster: Control
var _bundled_buttons: Dictionary[String, Button] = {}
var _bundled: Dictionary[String, Sacred.Hero] = {}
var _captions: Dictionary[String, ColorRect] = {}
var _caption_font: FontFile
var _empty_slots: Array[Button] = []
var _footer: ColorRect
var _name_plate: Panel
var _difficulty_buttons: Array[Button] = []
var _difficulty_names := PackedStringArray(["Bronze", "Silver"])
var _difficulty_index := 0
var _import_origin: Button
var _imported_path := ""
var _import_button: Button
var _import_file: FileDialog
var _heroes: Dictionary[String, Button] = {}
var _resources: Sacred.Resources
var _description: Control
var _description_font := preload("res://view/tooltip_font.gd").new()
var _description_layout: Dictionary = {}
var _chosen: Label
var _difficulty: Control
var _status: Label
var _begin: Button
var _back: Button
var _built := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = CANVAS
	_fresh_art = _holder()
	_export_art = _holder()
	add_child(_wide)
	_description = _holder()
	_description.position = Vector2(322,568)
	_description.size = Vector2(390,136)
	_description.clip_contents = true
	_description.draw.connect(_draw_description)
	_description.hide()
	_roster = _holder()
	_bundled_roster = _holder()
	for spec: Array in Preview.ROSTER:
		var key: String = spec[0]
		_heroes[key] = _hero_button(key, "Choose_" + key, spec[4], _roster)
	for key: String in BUNDLED:
		_bundled_buttons[key] = _hero_button(key, BUNDLED[key][1], BUNDLED[key][2], _bundled_roster)
	for center: Vector2 in EMPTY_SLOT_CENTERS:
		var empty := _button("<empty>", Rect2(center - Vector2(46,17),Vector2(92,34)))
		empty.reparent(_bundled_roster, false)
		empty.flat = true
		empty.accessibility_name = "Import an exported hero into an empty slot"
		empty.add_theme_font_size_override("font_size", 21)
		empty.pressed.connect(_open_import.bind(empty))
		_empty_slots.append(empty)

	# LGP 8543F16: transition, name and action positions on the 1024×768 canvas.
	_footer = ColorRect.new()
	_footer.color = Color8(0,0,0,159)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_footer, Rect2(FOOTER))
	move_child(_description, _footer.get_index()+1)
	_name_plate = Panel.new()
	_name_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_name_plate, Rect2(350,574,324,24))
	_chosen = _label(Rect2(384,575,273,24),20)
	_chosen.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_chosen.clip_text = true
	_bundled_roster.hide()
	_difficulty = _holder()
	_difficulty.position = Vector2(414,605)
	_difficulty.size = Vector2(196,34)
	_label(Rect2(28,0,140,34),20,_difficulty).name = "Tier"
	for direction in [-1,1]:
		var arrow := _button("‹" if direction < 0 else "›",
			Rect2(0 if direction < 0 else 156,0,40,34))
		arrow.reparent(_difficulty,false)
		arrow.accessibility_name = "Previous difficulty" if direction < 0 else "Next difficulty"
		arrow.pressed.connect(_cycle_difficulty.bind(direction))
		_difficulty_buttons.append(arrow)
	_back = _button("Back", Rect2(324,698,184,36))
	_back.pressed.connect(func() -> void: cancelled.emit())
	_begin = _button("OK", Rect2(516,698,184,36))
	_begin.name = "StartCampaign"
	_begin.pressed.connect(_start)
	_status = _label(Rect2(300,737,424,30), 16)
	_status.clip_text = true
	_import_button = _button("Import", Rect2(402,646,220,36))
	_import_button.name = "ImportHero"
	_import_button.pressed.connect(_open_import.bind(_import_button))
	_import_file = FileDialog.new()
	_import_file.name = "ImportHeroFile"
	_import_file.title = "Import an exported hero"
	_import_file.access = FileDialog.ACCESS_FILESYSTEM
	_import_file.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_file.filters = PackedStringArray(["*.pax,*.PAX ; Sacred hero export"])
	_import_file.transient = true
	_import_file.exclusive = true
	_import_file.file_selected.connect(_select_import)
	_import_file.canceled.connect(_restore_import_focus)
	add_child(_import_file)
	hide()


func configure(install: String, chrome: RetailChrome) -> void:
	_install = install
	_resources = Sacred.Resources.new(install.path_join("scripts/us/global.res"))
	_back.text = _resources.by_name("UI_NET_BACK").strip_edges()
	_begin.text = _resources.by_id(1029).strip_edges()
	var import_text := _resources.by_name("UI_IMPORT").strip_edges()
	if not import_text.is_empty():
		_import_button.text = import_text
	var empty_text := _resources.by_name("UI_SAVE_EMPTY").strip_edges()
	if not empty_text.is_empty():
		for slot: Button in _empty_slots:
			slot.text = empty_text
	_description_font.mount(install.path_join("font/antqs__.ttf"), _description_font.HINT_SIZE)
	for index in 2:
		var label := _resources.by_name(["UI_DIFFICULTY_BRONZE", "UI_DIFFICULTY_SILVER"][index]).strip_edges()
		if not label.is_empty(): _difficulty_names[index] = label
	_chrome = chrome
	var caption_font := FontFile.new()
	if caption_font.load_dynamic_font(install.path_join("font/caroling.ttf")) == OK:
		_caption_font = caption_font
	for slot: Button in _empty_slots:
		slot.add_theme_color_override("font_color",Color.WHITE)
	theme = chrome.theme
	for button: Button in [_back, _begin, _import_button] + _difficulty_buttons:
		chrome.style_button(button)
		button.add_theme_font_size_override("font_size", 17)
		button.add_theme_color_override("font_outline_color", Color.BLACK)
		button.add_theme_constant_override("outline_size", 5)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = GOLD
	focus.set_border_width_all(2)
	for button: Button in [_back, _begin, _import_button] + _difficulty_buttons:
		button.add_theme_stylebox_override("focus", focus)
	for button: Button in _heroes.values() + _bundled_buttons.values():
		button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		button.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	if chrome.ui != null:
		_decorate_retail_controls()


func _decorate_retail_controls() -> void:
	var sheets := {}
	var action := _strip_style([281,282,283],sheets)
	if action != null:
		var inactive := action.duplicate() as StyleBoxTexture
		inactive.modulate_color.a = 0.55
		for button: Button in [_back, _begin, _import_button]:
			for state: String in ["normal","hover","pressed"]:
				button.add_theme_stylebox_override(state,action)
			button.add_theme_stylebox_override("disabled",inactive)
	var name_skin := _strip_style([332,334,335],sheets)
	if name_skin != null:
		_name_plate.add_theme_stylebox_override("panel",name_skin)
	var tier_skin := _strip_style([325,334,326],sheets)
	if tier_skin != null:
		var track := Panel.new()
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_theme_stylebox_override("panel",tier_skin)
		_place(track,Rect2(Vector2.ZERO,_difficulty.size),_difficulty)
		_difficulty.move_child(track,0)
		for arrow: Button in _difficulty_buttons:
			arrow.text = ""
			for state: String in ["normal","hover","pressed","disabled"]:
				arrow.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	_chrome.ornate_frame(_footer, Rect2i(FRAME.position-FOOTER.position, FRAME.size))
	# The separator is style 2, flag 4, not the top edge of the frame.
	var a := _chrome.frame_piece_size(297).x
	var b := _chrome.frame_piece_size(298).x
	var at := Vector2(SEPARATOR.position-FOOTER.position)
	_chrome.frame_piece(_footer,297,at,Vector2.ZERO)
	_chrome.frame_piece(_footer,295,at+Vector2(a,0),Vector2(SEPARATOR.size.x-a-b,0))
	_chrome.frame_piece(_footer,298,at+Vector2(SEPARATOR.size.x-b,0),Vector2.ZERO)


func _strip_style(ids: Array[int], sheets: Dictionary) -> StyleBoxTexture:
	var ui: UiElements = _chrome.ui
	var rects: Array[Rect2i] = []
	var size := Vector2i.ZERO
	for id: int in ids:
		var rect := ui.rect(id)
		if not rect.has_area(): return null
		rects.append(rect)
		size.x += rect.size.x
		size.y = maxi(size.y,rect.size.y)
	var joined := Image.create_empty(size.x,size.y,false,Image.FORMAT_RGBA8)
	var x := 0
	for i in ids.size():
		var sheet := ui.sheet(ids[i],_chrome.tex_pak,sheets)
		if sheet == null: return null
		var image := sheet.get_image()
		image.convert(Image.FORMAT_RGBA8)
		var rect := rects[i]
		@warning_ignore("integer_division")
		joined.blit_rect(image,rect,Vector2i(x,(size.y-rect.size.y)/2))
		x += rect.size.x
	var style := StyleBoxTexture.new()
	style.texture = ImageTexture.create_from_image(joined)
	style.set_texture_margin(SIDE_LEFT,rects[0].size.x)
	style.set_texture_margin(SIDE_RIGHT,rects[2].size.x)
	return style


func _cycle_difficulty(direction: int) -> void:
	_difficulty_index = posmod(_difficulty_index + direction,_difficulty_names.size())
	(_difficulty.get_node("Tier") as Label).text = _difficulty_names[_difficulty_index]



func open(install: String, chosen_campaign: String = "") -> void:
	_install = install
	campaign = chosen_campaign
	var underworld := campaign == "underworld"
	_hovered = ""
	var gold_art := int(Preferences.active.get("menu_art", Preferences.DEFAULTS["menu_art"])) == 1
	_fresh_art.visible = not gold_art
	_export_art.visible = gold_art
	_roster.visible = not underworld
	_bundled_roster.visible = underworld
	_cycle_difficulty(-_difficulty_index)
	if _chrome != null and not _built:
		_build_stage()
	if _basin != null:
		_basin.set_shader_parameter("reflection_enabled", _has_reflection and not gold_art)
	var layers: Array[CanvasItem] = []
	if _basin_art != null:
		layers.append(_basin_art)
	for tile: TextureRect in (_export_art if gold_art else _fresh_art).get_children():
		layers.append(tile)
	_wide.set_art(int(gold_art), layers)
	show()
	set_busy(false)
	if _fresh_stage != null:
		_fresh_stage.visible = not underworld
		_export_stage.visible = underworld
	if underworld:
		_load_bundled_heroes()
	if _fresh_stage != null:
		var stage := _export_stage if underworld else _fresh_stage
		for figure: Node3D in stage.get_children():
			var animation := figure.get_node_or_null("AnimationPlayer") as AnimationPlayer
			if animation != null:
				animation.seek(0.0,true)
	_select_hero("")


func fit_widescreen(reference_width: float) -> void:
	_wide.fit(reference_width)
	if _viewport == null:
		return
	var pad := WIDE_MODEL_PAD if reference_width > CANVAS.x + 1.0 else 0
	var render_width := CANVAS.x + 2 * pad
	if _viewport.size.x != render_width:
		# With vertical FOV locked, symmetric padding reveals the clipped models
		# without shifting a projected point inside the original frame.
		_viewport.size.x = render_width
		var texture := _viewport.get_parent() as TextureRect
		texture.position.x = -pad
		texture.size.x = render_width


func close() -> void:
	_import_file.hide()
	hide()


func set_busy(busy: bool) -> void:
	var underworld := campaign == "underworld"
	_begin.disabled = busy or _class.is_empty() or (underworld and _imported_path.is_empty() and not _bundled.has(_class))
	_import_button.disabled = busy
	_back.disabled = busy
	for arrow: Button in _difficulty_buttons:
		arrow.disabled = busy
	for button: Button in _heroes.values():
		button.disabled = busy
	for key: String in _bundled_buttons:
		_bundled_buttons[key].disabled = busy or not _bundled.has(key)
	for button: Button in _empty_slots:
		button.disabled = busy
	if busy:
		_status.text = "Starting campaign…"


func show_error(message: String) -> void:
	set_busy(false)
	_status.text = message


func popup_open() -> bool:
	return _import_file.visible


func _hero_button(key: String, node_name: String, rect: Rect2, parent: Control) -> Button:
	var button := Button.new()
	button.name = node_name
	button.accessibility_name = Start.CLASSES[key]
	button.toggle_mode = true
	button.flat = true
	button.pressed.connect(_select_hero.bind(key))
	button.mouse_entered.connect(_hover_hero.bind(key))
	button.mouse_exited.connect(_hover_hero.bind(""))
	button.focus_entered.connect(_update_hero_lighting)
	button.focus_exited.connect(_update_hero_lighting)
	_place(button, rect, parent)
	return button


func _bundled_path(key: String) -> String:
	return _install.path_join("save").path_join(BUNDLED[key][0])

func _open_import(origin: Button) -> void:
	_import_origin = origin
	var folder := _install.path_join("save")
	if DirAccess.dir_exists_absolute(folder) and _imported_path.is_empty():
		_import_file.current_dir = folder
	_import_file.popup_centered_clamped(Vector2i(744,520),0.92)


func _restore_import_focus() -> void:
	if _import_origin != null and _import_origin.is_visible_in_tree():
		_import_origin.grab_focus()


func _select_import(path: String) -> void:
	_restore_import_focus()
	if path.get_extension().to_lower() != "pax" or not FileAccess.file_exists(path):
		show_error("Choose a readable Sacred .pax hero export.")
		return
	var hero := Sacred.Hero.new(path)
	if not hero.found:
		show_error("Choose a readable Sacred .pax hero export.")
		return
	var key := hero.class_dir()
	var reason := Start.validate({"campaign":campaign,"class":key,
		"difficulty":_difficulty_index,"hero_path":path},_install)
	if not reason.is_empty():
		show_error(reason)
		return
	_select_hero(key,path)


func _load_bundled_heroes() -> void:
	if not _bundled.is_empty():
		return
	for key: String in BUNDLED:
		var path := _bundled_path(key)
		if not FileAccess.file_exists(path):
			continue
		var hero := Sacred.Hero.new(path)
		if not hero.found or hero.class_dir() != key or hero.level < 25:
			continue
		_bundled[key] = hero
		var label := "%s · Level %d" % [Start.CLASSES[key], hero.level]
		_bundled_buttons[key].accessibility_name = label
		var at := Vector2(760,432) if key == "type_npc_zwerg" else Vector2(860,617)
		var plate := ColorRect.new()
		plate.color = Color(0,0,0,0.65)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_place(plate,Rect2(at,Vector2(90,40)),_bundled_roster)
		_captions[key] = plate
		var caption := _label(Rect2(0,-2,90,40),17,plate)
		caption.text = "%s\nLevel: %d" % [Start.CLASSES[key],hero.level]
		if _caption_font != null:
			caption.add_theme_font_override("font",_caption_font)
		caption.add_theme_color_override("font_color",
			Color("#38dddc") if key == "type_npc_zwerg" else Color("#ef8b31"))
		if _preview != null:
			_preview.add_export(_export_stage, hero, BUNDLED[key][3])


func _hover_hero(key: String) -> void:
	_hovered = key
	for id: String in _captions:
		var active := id == key or (id == _class and _imported_path.is_empty())
		_captions[id].color = Color(0.13,0.13,0.5,0.56) if active else Color(0,0,0,0.65)
	_update_hero_lighting()
	_description.hide()
	if _resources != null and not key.is_empty() and key != _class and campaign.is_empty():
		for spec: Array in Preview.ROSTER:
			if spec[0] != key: continue
			var index: int = spec[1]
			var text := _resources.by_id(DESCRIPTION_IDS[index-1]) if index <= 6 else \
				_resources.by_name("UI_DEFAULT_ZWERG_INFO" if index == 8 else "UI_DEFAULT_DAEMONIN_INFO")
			if not text.is_empty() and _description_font.height > 0:
				_description_layout = _description_font.layout(text, 390, true, true, Color8(198,202,187))
				_description.show()
				_description.queue_redraw()
			break
	_chosen.visible = not _class.is_empty() and not _description.visible
	_name_plate.visible = (campaign == "underworld" or not _class.is_empty()) and not _description.visible
	_difficulty.visible = _chosen.visible
	_import_button.visible = campaign.is_empty() and not _description.visible


func _draw_description() -> void:
	if not _description_layout.is_empty():
		_description_font.draw(_description, _description_layout, Vector2.ZERO, 390, Callable())


func _update_hero_lighting() -> void:
	if _preview != null:
		var lit := _hovered
		if lit.is_empty() and is_inside_tree():
			var focused := get_viewport().gui_get_focus_owner()
			var buttons := _bundled_buttons if campaign == "underworld" else _heroes
			for key: String in buttons:
				if buttons[key] == focused:
					lit = key
					break
		_preview.highlight(_export_stage if campaign == "underworld" else _fresh_stage,
			_class if _imported_path.is_empty() else "", lit)


func _select_hero(key: String, path: String = "") -> void:
	_imported_path = path
	_class = key
	var underworld := campaign == "underworld"
	var buttons := _bundled_buttons if underworld else _heroes
	for candidate: String in buttons:
		var button: Button = buttons[candidate]
		var chosen := candidate == key and path.is_empty()
		button.set_pressed_no_signal(chosen)
	_hover_hero(_hovered)
	set_busy(false)
	_chosen.text = "" if key.is_empty() else Start.CLASSES[key]
	_status.text = path.get_file() if not path.is_empty() else ""


func _start() -> void:
	if _begin.disabled:
		return
	var request := {"campaign": campaign, "class": _class,
		"difficulty": _difficulty_index,
		"hero_path": _bundled_path(_class) if campaign == "underworld" and _imported_path.is_empty() else _imported_path}
	var reason := Start.validate(request, _install)
	if not reason.is_empty():
		show_error(reason)
		return
	selected.emit(request)


func _holder() -> Control:
	var control := Control.new()
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(control)
	return control


func _place(control: Control, rect: Rect2, parent: Control = null) -> void:
	control.position = rect.position
	control.size = rect.size
	(parent if parent != null else self).add_child(control)


func _button(text: String, rect: Rect2) -> Button:
	var button := Button.new()
	button.text = text
	_place(button, rect)
	return button


func _label(rect: Rect2, font_size: int, parent: Control = null) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	_place(label, rect, parent)
	return label


func _process(delta: float) -> void:
	if _basin != null and is_visible_in_tree():
		_ripple_time = fposmod(_ripple_time + delta, 83.6)
		_basin.set_shader_parameter("ripple_time", _ripple_time)


func _build_stage() -> void:
	_built = true
	var water := _stage_texture("UI_CHAR_CENTER.TGA")
	if water != null:
		var reflection := _stage_texture("UI_CHAR_REF.TGA")
		_has_reflection = reflection != null
		_basin = ShaderMaterial.new()
		_basin.shader = Water
		_basin.set_shader_parameter("basin", water)
		_basin.set_shader_parameter("reflection_map", reflection)
		var basin_rect := ColorRect.new()
		basin_rect.name = "SelectorBasin"
		basin_rect.material = _basin
		basin_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_place(basin_rect, Rect2(Vector2.ZERO, CANVAS))
		_basin_art = basin_rect
		# The transparent parts of the owned backdrop crop the water to the shore.
		move_child(basin_rect, 0)
	for holder: Control in [_fresh_art, _export_art]:
		var prefix := "GUI_CHAR_" if holder == _fresh_art else "GUI_UW_CHAR_"
		for i in 12:
			var file := "%s%02d.TGA" % [prefix, i + 1]
			var art := _stage_texture(file)
			if art == null:
				continue
			var tile := TextureRect.new()
			tile.texture = art
			tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			@warning_ignore("integer_division")
			_place(tile, Rect2(Vector2(i % 4, i / 4) * 256, Vector2(256, 256)), holder)
	var texture := TextureRect.new()
	texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_place(texture, Rect2(Vector2.ZERO, CANVAS))
	move_child(texture, _roster.get_index())
	_viewport = SubViewport.new()
	_viewport.size = CANVAS
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	texture.add_child(_viewport)
	texture.texture = _viewport.get_texture()
	var camera := Camera3D.new()
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.fov = 69.7 * 0.75
	camera.near = 10.0
	camera.far = 1000.0
	camera.position = Vector3(0, -5.9169, 99.8248)
	camera.rotation.x = 0.059203625
	_viewport.add_child(camera)
	_preview = Preview.new()
	_viewport.add_child(_preview)
	_preview.mount(_install, _chrome.tex_pak)
	_fresh_stage = Node3D.new()
	_export_stage = Node3D.new()
	_preview.add_child(_fresh_stage)
	_preview.add_child(_export_stage)
	_preview.add_fresh(_fresh_stage)


func _stage_texture(file: String) -> Texture2D:
	var id := Sacred.TextureFormat.find_model_texture(_chrome.tex_pak, file)
	var image := Sacred.TextureFormat.decode_texture(_chrome.tex_pak, id, false) if id >= 0 else null
	if image == null:
		push_warning("campaign selector: missing " + file)
		return null
	return ImageTexture.create_from_image(image)
