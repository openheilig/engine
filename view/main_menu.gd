extends CanvasLayer
## Retail's boot main menu, cUI_MainMenu (linux1002): ctor 0x857027A,
## createControls 0x8572292, draw 0x857188A, message handler 0x8571532,
## page switch 0x8570EFC, Esc/back 0x85711FC, credits parser 0x85742DE. Items
## are cLabelButtons (ctor 0x8530F7E, draw 0x8532378) in font 4 (Carolingia
## size 20, default font table 0x8731D00). Art and text come from the install:
## gui_option1..12 tiles from the gfx element table, UI_MAIN_SKY.TGA and the
## cConsoleFX basin texture from texture.pak, labels from global.res.
##
## The menu only presents and dispatches; the owner runs every flow behind it.

signal campaign_requested(campaign: String)
signal load_requested
signal options_requested
signal movie_requested(native_id: int)
signal quit_requested

const Resources := preload("res://formats/resources.gd")
const TooltipFont := preload("res://view/tooltip_font.gd")
const CANVAS := Vector2(1024, 768)
## Item column: x 384, width 256, height 30, rows 32 px from y 238 (the
## sub_80AA502() == 0 branch; that build check is hard-wired to 0).
const ITEM := Rect2(384, 238, 256, 30)
const ROW := 32.0
const Preferences := preload("res://view/player_settings.gd")
const WideArt := preload("res://view/wide_menu_art.gd")
var _wide := WideArt.new(false)
var _art_layers: Array[CanvasItem] = []
var _menu_tiles: Array[TextureRect] = []
var _menu_art := -1
## Carolingia at the title's measured 1024×768 glyph pitch.
const ITEM_FONT_PX := 28
## UI_STATIC_SKY's u0/u1 advance by elapsed seconds * 0.005 every draw.
const SKY_SPEED := 0.005
## Credits: start at y 768, scroll 50 px/s (draw 0x857188A page 3).
const CREDITS_SPEED := 50.0
const CREDITS_SUB := Color(1.0, 1.0, 128.0 / 255.0)   # SUB lines: ARGB 0xFFFFFF80
const SHADOW := Color(0, 0, 0, 160.0 / 255.0)          # 0xA0000000 at +4,+2

## Pages as cUI_MainMenu numbers them: 0 main, 1 multiplayer, 2 extras, 3 credits.
## Each item: [row, text key (String name or int id), action].
const PAGES := {
	0: [[1, "UI_MAINMENU_CAMPAIGN_SACRED", "ancaria"], [2, "UI_MAINMENU_CAMPAIGN_ADDON", "underworld"],
		[4, 1043, "options"], [5, 1045, "load"], [6, 1044, "extras"], [8, 1046, "quit"]],
	# ponytail: Extro (row 3) and Underworld Extro are gated on completion
	# flags (sub_809E26A / sub_809E708) the port does not record; both stay
	# hidden as retail hides them before completion, shifting UW Intro to row 3.
	2: [[1, "UI_MAIN_CREDITS", "credits"], [2, "UI_MAIN_INTRO", "intro"],
		[3, "UI_MAIN_INTRO_UW", "intro_uw"], [5, "UI_NET_BACK", "back"]],
}
## Native movie ids sub_8571532 passes to 0x83D0FB4.
const MOVIES := {"intro": 1, "intro_uw": 12}

const TEXT_SHADER := """
shader_type canvas_item;
uniform sampler2D base_tex : repeat_enable, filter_linear;
uniform sampler2D glow_tex : repeat_enable, filter_linear;
varying vec2 at;
void vertex() { at = VERTEX / 128.0; }
void fragment() {
	vec3 base = texture(base_tex, at + vec2(sin(TIME * 0.024), sin(TIME * 0.032))).rgb;
	vec3 glow = texture(glow_tex, at + vec2(sin(TIME * 0.033), sin(TIME * 0.058))).rgb;
	COLOR = vec4(min(base + glow, vec3(1.0)), COLOR.a);
}
"""
const HALO_SHADER := """
shader_type canvas_item;
render_mode blend_add;
uniform sampler2D glow_tex : repeat_enable, filter_linear;
uniform float strength = 0.0;
varying vec2 at;
void vertex() { at = VERTEX / 128.0; }
void fragment() { COLOR = vec4(texture(glow_tex, at).rgb * strength, COLOR.a); }
"""

var page := 0
var missing := PackedStringArray()
var items: Dictionary = {}          ## action -> Item
var credit_lines: Array[Dictionary] = []   ## {text, color}
var _resources: Resources
var _pak
var _font: FontFile
var _credits_font: TooltipFont
var _canvas: Control
var _backdrop: ColorRect
var _sky: Control
var _sky_offset := 0.0
var _water: ShaderMaterial
var _waves: BasinWave
var _pages: Dictionary = {}
var _credits: Control
var _credits_y := 0.0
var _confirm: ColorRect
var _quit_prompt: Label
var _cancel_quit: Button
var _movie_status: Label
var _shown := true
var _keyboard_navigation := false


func _init(install: String, pak) -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_pak = pak
	_resources = Resources.new(install.path_join("scripts/us/global.res"))
	_backdrop = ColorRect.new()
	_backdrop.color = Color.BLACK
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)
	add_child(_wide)
	_canvas = Control.new()
	_canvas.size = CANVAS
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_font = FontFile.new()
	if _font.load_dynamic_font(install.path_join("font/caroling.ttf")) != OK:
		missing.append("font/caroling.ttf")
		_font = null
	_credits_font = TooltipFont.new()
	if not _credits_font.mount(install.path_join("font/antqs__.ttf")):
		missing.append(_credits_font.error)
	_build_basin()
	_build_sky()
	_build_tiles(install)
	var face := ShaderMaterial.new()
	face.shader = Shader.new()
	face.shader.code = TEXT_SHADER
	face.set_shader_parameter("base_tex", _texture("fx_multiTexBase06.tga"))
	face.set_shader_parameter("glow_tex", _texture("fx_multiTexGlow01.tga"))
	var halo_shader := Shader.new()
	halo_shader.code = HALO_SHADER
	var halo_texture := _texture("fx_multiTexGlow02.tga")
	for number: int in PAGES:
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_canvas.add_child(holder)
		_pages[number] = holder
		for spec: Array in PAGES[number]:
			var item := Item.new(_label(spec[1]), _font, face, halo_shader, halo_texture)
			item.position = ITEM.position + Vector2(0, ROW * int(spec[0]))
			item.size = ITEM.size
			item.pressed.connect(_activate.bind(String(spec[2])))
			holder.add_child(item)
			items[String(spec[2])] = item
	_build_credits(install)
	_build_quit_confirmation(RetailChrome.new(install, pak))
	_movie_status = Label.new()
	_movie_status.position = Vector2(192,540)
	_movie_status.size = Vector2(640,100)
	_movie_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_movie_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_movie_status.add_theme_font_size_override("font_size", 20)
	_movie_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_movie_status.add_theme_constant_override("outline_size", 5)
	_pages[2].add_child(_movie_status)
	set_page(0)


func _ready() -> void:
	get_viewport().size_changed.connect(_rescale)
	_rescale()


## Fit the retail 1024x768 canvas centred, like the loading screen.
func _rescale() -> void:
	var win := Vector2(get_viewport().get_visible_rect().size)
	if win.x <= 0.0 or win.y <= 0.0:
		return
	var s := minf(win.x / CANVAS.x, win.y / CANVAS.y)
	_backdrop.size = win
	_canvas.scale = Vector2(s, s)
	_canvas.position = ((win - CANVAS * s) * 0.5).round()
	_wide.position = _canvas.position
	_wide.scale = _canvas.scale
	_wide.fit(win.x / s)


func _build_quit_confirmation(chrome: RetailChrome) -> void:
	_confirm = ColorRect.new()
	_confirm.color = Color8(0,0,0,175)
	_confirm.size = CANVAS
	_canvas.add_child(_confirm)
	# DEFAULT_BUSYDLG uses the ornamental frame, never inventory edge tiles.
	var panel := chrome.window(_confirm, Rect2i(302,292,420,184), "")
	chrome.ornate_frame(panel, Rect2i(16,25,388,131))
	_quit_prompt = Label.new()
	_quit_prompt.text = _resources.by_name("UI_BUSY_REALLY_QUIT%d" % randi_range(1, 7))
	_quit_prompt.position = Vector2(24,22)
	_quit_prompt.size = Vector2(372,84)
	_quit_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quit_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quit_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_quit_prompt.add_theme_font_size_override("font_size", 22)
	_quit_prompt.theme = chrome.theme
	panel.add_child(_quit_prompt)
	var accept := Button.new()
	_cancel_quit = Button.new()
	for button: Button in [_cancel_quit, accept]:
		chrome.style_button(button)
		button.add_theme_font_size_override("font_size", 20)
		button.size = Vector2(132,44)
		panel.add_child(button)
	_cancel_quit.position = Vector2(62,115)
	_cancel_quit.text = _label("UI_NET_CANCEL")
	_cancel_quit.pressed.connect(_dismiss_quit)
	accept.position = Vector2(226,115)
	accept.text = _label("UI_NET_OK")
	accept.pressed.connect(func() -> void: quit_requested.emit())
	_confirm.hide()

func _ask_quit() -> void:
	_pages[0].hide()
	_confirm.show()
	_cancel_quit.grab_focus()

func _dismiss_quit() -> void:
	_confirm.hide()
	_pages[0].show()
	items["quit"].grab_focus()


func set_page(number: int) -> void:
	page = number
	_movie_status.text = ""
	for key: int in _pages:
		_pages[key].visible = key == number
	_credits.visible = number == 3
	if number == 3:
		_credits_y = CANVAS.y
	_focus_first.call_deferred()


## A sub-window (campaign, load, options) returned: retail reopens the menu.
func show_items(shown: bool = true) -> void:
	_shown = shown
	for key: int in _pages:
		_pages[key].visible = shown and key == page
	_credits.visible = shown and page == 3
	if shown:
		_focus_first.call_deferred()


func _activate(action: String) -> void:
	match action:
		"ancaria", "underworld":
			show_items(false)
			campaign_requested.emit("" if action == "ancaria" else "underworld")
		"options":
			show_items(false)
			options_requested.emit()
		"load":
			show_items(false)
			load_requested.emit()
		"extras":
			set_page(2)
		"credits":
			set_page(3)
		"intro", "intro_uw":
			_movie_status.text = ""
			movie_requested.emit(MOVIES[action])
		"back":
			set_page(0)
		"quit":
			_ask_quit()

func show_movie_error(message: String) -> void:
	_movie_status.text = "Could not play the installed movie.\n" + message


func _process(delta: float) -> void:
	_sky_offset = fposmod(_sky_offset + delta * SKY_SPEED, 1.0)
	_sky.position.x = -_sky_offset * CANVAS.x
	if _shown:
		_waves.advance(delta)
	if page == 3 and _credits.visible:
		_credits_y -= CREDITS_SPEED * delta
		# 0x857188A leaves the roll once (lines + 4) heights have passed the top.
		if -float(credit_lines.size() + 4) * _credits_font.height > _credits_y:
			set_page(2)
		_credits.queue_redraw()


func _input(event: InputEvent) -> void:
	var keyboard := event is InputEventKey or event is InputEventJoypadButton
	if not keyboard and not (event is InputEventMouse or event is InputEventScreenTouch):
		return
	if _keyboard_navigation == keyboard:
		return
	_keyboard_navigation = keyboard
	for key: String in items:
		if items[key] is Item:
			items[key].keyboard_navigation = keyboard


func _focus_first() -> void:
	if not is_inside_tree() or page == 3:
		return
	for item: Control in _pages[page].get_children():
		if item is Item and not item.disabled and item.is_visible_in_tree():
			item.grab_focus()
			return


## Esc walks back exactly like 0x85711FC: credits -> extras -> main -> confirm.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _shown or not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _confirm.visible:
		_dismiss_quit()
	elif page == 3:
		set_page(2)
	elif page == 2:
		set_page(0)
	else:
		_ask_quit()




func _label(key) -> String:
	var text := _resources.by_id(key) if key is int else _resources.by_name(key)
	if text.is_empty():
		missing.append("text %s" % key)
	return text.strip_edges()


func _texture(name: String) -> Texture2D:
	var id := Sacred.TextureFormat.find_model_texture(_pak, name.to_upper())
	var image: Image = Sacred.TextureFormat.decode_texture(_pak, id, false) if id >= 0 else null
	if image == null:
		missing.append(name)
		return null
	return ImageTexture.create_from_image(image)


## cConsoleFX's water basin (0x84FE570 grid, camera 0x84FFFC4 with
## 45 / 1.43 / 77.5 / 14.4): a 64x64-unit plane, rotated 1.43 rad about X and
## pushed 14.4 along z, seen from (0,-77.5,0) along +Y with up -Z through a
## 45 x 33.75 degree frustum. Texture u,v = x/64+0.5, z/64+0.5.
static func basin_point(x: float, z: float) -> Vector2:
	var depth := 77.5 - z * sin(1.43)
	var up := z * cos(1.43) + 14.4
	return Vector2(512.0 + 512.0 * x / (depth * tan(deg_to_rad(22.5))),
		384.0 + 384.0 * up / (depth * tan(deg_to_rad(16.875))))


func _build_basin() -> void:
	const N := 32
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	for row in N + 1:
		for column in N + 1:
			var u := float(column) / N
			var v := float(row) / N
			points.append(basin_point(u * 64.0 - 32.0, v * 64.0 - 32.0))
			uvs.append(Vector2(u, v))
	var indices := PackedInt32Array()
	for row in N:
		for column in N:
			var a := row * (N + 1) + column
			indices.append_array([a, a + 1, a + N + 1, a + 1, a + N + 2, a + N + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var basin := MeshInstance2D.new()
	basin.mesh = mesh
	_water = ShaderMaterial.new()
	_water.shader = preload("res://shaders/campaign_basin.gdshader")
	_water.set_shader_parameter("planar_uv",true)
	_waves = BasinWave.new()
	_water.set_shader_parameter("height_field", _waves.texture)
	basin.material = _water
	_canvas.add_child(basin)
	_art_layers.append(basin)


## 84FF10E/84FF1D8: a damped 64×64 basin, driven by drops near the shore.
class BasinWave:
	const SIZE := 64
	const STEP := 1.0 / 60.0
	var height := PackedFloat32Array()
	var velocity := PackedFloat32Array()
	var active := PackedInt32Array()
	var image: Image
	var texture: ImageTexture
	var remainder := 0.0
	var next_drop := 0.0
	var rng := RandomNumberGenerator.new()

	func _init() -> void:
		height.resize(SIZE * SIZE)
		velocity.resize(height.size())
		for y in range(3,62):
			for x in range(3,62):
				if (x-32)*(x-32)+(y-32)*(y-32) < 825:
					active.append(y*SIZE+x)
		image = Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RF,height.to_byte_array())
		texture = ImageTexture.create_from_image(image)

	func advance(delta: float) -> void:
		remainder += minf(delta,0.1)
		if remainder < STEP: return
		while remainder >= STEP:
			remainder -= STEP
			next_drop -= STEP
			if next_drop <= 0.0:
				var i := 57*SIZE+int(rng.randf_range(0.3,0.7)*SIZE)
				velocity[i] -= 0.15
				for d in [-SIZE,-1,1,SIZE]:
					velocity[i+d] -= 0.075
				for d in [-SIZE-1,-SIZE+1,SIZE-1,SIZE+1]:
					velocity[i+d] -= 0.0325
				next_drop = rng.randf_range(1.5,4.0)
			var total := 0.0
			for i in active:
				var axial := height[i-1]+height[i+1]+height[i-SIZE]+height[i+SIZE]
				var diagonal := height[i-SIZE-1]+height[i-SIZE+1]+height[i+SIZE-1]+height[i+SIZE+1]
				var v := velocity[i]
				if absf(v) > 0.003: v *= 0.99
				v += 0.25*(axial/6.0+diagonal/12.0-height[i])
				velocity[i] = v
				total += height[i]+v
			var mean := total / (SIZE*SIZE)
			for i in active:
				height[i] += velocity[i]-mean
		image.set_data(SIZE,SIZE,false,Image.FORMAT_RF,height.to_byte_array())
		texture.update(image)


## UI_STATIC_SKY: UI_MAIN_SKY.TGA over (0,0,1024,256), u scrolling; two
## copies side by side wrap the repeat.
func _build_sky() -> void:
	var texture := _texture("UI_MAIN_SKY.TGA")
	var clip := Control.new()
	clip.size = Vector2(CANVAS.x, 256)
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(clip)
	_art_layers.append(clip)
	_sky = Control.new()
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(_sky)
	for copy in 2:
		var rect := TextureRect.new()
		rect.texture = texture
		rect.position = Vector2(copy * CANVAS.x, 0)
		rect.size = Vector2(CANVAS.x, 256)
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sky.add_child(rect)


func _build_tiles(_install: String) -> void:
	for index in 12:
		var rect := TextureRect.new()
		rect.position = Vector2((index % 4) * 256, floori(index / 4.0) * 256)
		rect.size = Vector2(256, 256)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_canvas.add_child(rect)
		_menu_tiles.append(rect)
		_art_layers.append(rect)
	set_menu_art(int(Preferences.active.get("menu_art", Preferences.DEFAULTS["menu_art"])))


func set_menu_art(profile: int) -> void:
	if profile == _menu_art:
		return
	var prefix := "GUI_UW_OPTION" if profile == 1 else "GUI_OPTION"
	var textures: Array[Texture2D] = []
	for index in 12:
		var tile_name := "%s%d.TGA" % [prefix,index+1]
		var texture := _texture(tile_name)
		if texture == null:
			return
		textures.append(texture)
	var water_prefix := "UI_UW_MAIN_" if profile == 1 else "UI_MAIN_"
	var water := _texture(water_prefix + "CENTER.TGA")
	var reflection := _texture(water_prefix + "REF.TGA")
	if water == null or reflection == null:
		return
	_water.set_shader_parameter("basin",water)
	_water.set_shader_parameter("reflection_map",reflection)
	for index in 12:
		_menu_tiles[index].texture = textures[index]
	_menu_art = profile
	_wide.set_art(profile, _art_layers)


## credits2.txt as 0x85742DE reads it: TYPE lines white, SUB lines 0xFFFFFF80,
## NEWLINE blank; keys resolve through global.res, unknown keys draw empty.
func _build_credits(install: String) -> void:
	var file := FileAccess.open(install.path_join("credits2.txt"), FileAccess.READ)
	if file == null:
		missing.append("credits2.txt")
	else:
		for raw: String in file.get_as_text().split("\n"):
			var line := raw.strip_edges()
			if line.begins_with("TYPE="):
				credit_lines.append({"text": _resources.by_name(line.substr(5).strip_edges()), "color": Color.WHITE})
			elif line.begins_with("SUB="):
				credit_lines.append({"text": _resources.by_name(line.substr(4).strip_edges()), "color": CREDITS_SUB})
			elif line == "NEWLINE":
				credit_lines.append({"text": "", "color": Color.WHITE})
	_credits = Control.new()
	_credits.size = CANVAS
	_credits.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_credits.draw.connect(_draw_credits)
	_canvas.add_child(_credits)
	# ponytail: the roll's Cancel is retail's default button art at the
	# createControls origin (844,704); its runtime width word is unrecovered.
	var cancel := Button.new()
	cancel.text = _resources.by_name("UI_CANCEL")
	cancel.position = Vector2(844, 704)
	cancel.size = Vector2(160, 32)
	cancel.mouse_filter = Control.MOUSE_FILTER_STOP
	var chrome := RetailChrome.new(install, _pak)
	if chrome.ok:
		chrome.style_button(cancel)
	cancel.pressed.connect(set_page.bind(2))
	_credits.add_child(cancel)
	items["credits_cancel"] = cancel


func _draw_credits() -> void:
	if _credits_font.font == null:
		return
	var height := float(_credits_font.height)
	var y := _credits_y
	for line: Dictionary in credit_lines:
		if y > -height and y < CANVAS.y and not String(line["text"]).is_empty():
			_credits.draw_string(_credits_font.font, Vector2(0, y + _credits_font.font.get_ascent(TooltipFont.NOMINAL)), line["text"],
				HORIZONTAL_ALIGNMENT_CENTER, CANVAS.x, TooltipFont.NOMINAL, line["color"])
		y += height


## One cLabelButton: shadow, multitextured face, hover glow decaying 2/s.
class Item extends Button:
	var glow := 0.0
	var _text := ""
	var _font: FontFile
	var _halo: Control
	var _halo_material: ShaderMaterial
	var keyboard_navigation := false

	func _init(text: String, font: FontFile, face: ShaderMaterial, halo_shader: Shader, halo_texture: Texture2D) -> void:
		_text = text
		_font = font
		flat = true
		accessibility_name = text
		for style in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(style, StyleBoxEmpty.new())
		var shadow := _face(Vector2(4, 2), SHADOW)
		shadow.name = "Shadow"
		_halo = Control.new()
		_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_halo.size = ITEM.size
		_halo_material = ShaderMaterial.new()
		_halo_material.shader = halo_shader
		_halo_material.set_shader_parameter("glow_tex", halo_texture)
		_halo.material = _halo_material
		_halo.draw.connect(_draw_halo)
		add_child(_halo)
		var label := _face(Vector2.ZERO, Color.WHITE)
		label.name = "Face"
		label.material = face

	func _face(at: Vector2, color: Color) -> Label:
		var label := Label.new()
		label.text = _text
		label.position = at
		label.size = ITEM.size
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _font != null:
			label.add_theme_font_override("font", _font)
		label.add_theme_font_size_override("font_size", ITEM_FONT_PX)
		label.add_theme_color_override("font_color", color)
		add_child(label)
		return label

	func _process(delta: float) -> void:
		modulate.a = 0.45 if disabled else 1.0
		var target := not disabled and (is_hovered() or (has_focus() and keyboard_navigation))
		glow = 1.0 if target else maxf(0.0, glow - 2.0 * delta)
		_halo_material.set_shader_parameter("strength", 16.0 * glow / 255.0)
		_halo.visible = glow > 0.0
		if _halo.visible:
			_halo.queue_redraw()

	## Retail draws the text 36 times over a -5..5 grid in steps of 2,
	## additive with fx_multiTexGlow02 at grey 16 * glow.
	func _draw_halo() -> void:
		if _font == null:
			return
		var ascent := _font.get_ascent(ITEM_FONT_PX)
		for dx in range(-5, 6, 2):
			for dy in range(-5, 6, 2):
				_halo.draw_string(_font, Vector2(dx, dy + ascent), _text,
					HORIZONTAL_ALIGNMENT_CENTER, ITEM.size.x, ITEM_FONT_PX)
