extends CanvasLayer
## Retail's World Map window (cUI_WorldMap): ctor 857C312, open/close 857782E,
## draw 857A7BA, input 8578350. The 1024x768 canvas shows an 8x11 mosaic of
## 256px tiles (2048x2816, +786744/+786746) scrolled so the hero sits at
## 512,384 (857C28C), seen through the black strip's 70..954 x 70..698 hole
## inside frame style 1 at 48,48 928x672 (85F9ED8).
## ponytail: region labels, portal icons (85799AA), party members and the
## hold-LMB overview lens (788084/857D496) still need their native consumers.
signal closed

const NativeActorShadow := preload("res://view/native_actor_shadow.gd")
const HudTooltip := preload("res://view/hud_tooltip.gd")
const Resources := preload("res://formats/resources.gd")
const Merchants := preload("res://formats/merchants.gd")
const MERCHANT_ART := ["MOUSE_TRADER.TGA", "MOUSE_BLACKSMITH.TGA", "MOUSE_COMBO.TGA", "MOUSE_HORSETRADER.TGA"]
const CANVAS := Vector2(1024, 768)
const MAP_SIZE := Vector2(2048, 2816)
const WINDOW := Rect2(48, 48, 928, 672)
const VIEW := Rect2(70, 70, 884, 628)
const CENTER := Vector2(512, 384)
## 857C312: the two bar statics (elements 229/230) meet at x=512, y=750-64;
## +787712 is their 32px-widened hit rect, which the map input ignores.
const BAR := Rect2(401, 686, 222, 64)
const EDGE_CURSORS := ["MOUSE_DIRNW.TGA", "MOUSE_DIRN.TGA", "MOUSE_DIRNE.TGA",
	"MOUSE_DIRW.TGA", "MOUSE_MAIN.TGA", "MOUSE_DIRE.TGA",
	"MOUSE_DIRSW.TGA", "MOUSE_DIRS.TGA", "MOUSE_DIRSE.TGA"]
## 857B84A: unrevealed sector quads are 0xBF000000; corners touching a
## revealed neighbour fade to 0x00FFFFFF.
const FOG := Color(0, 0, 0, 191.0 / 255.0)
const CLEAR := Color(1, 1, 1, 0)
## 857B84A neighbour bit k -> [sector offset, softened corners (0 top, 1 left,
## 2 right, 3 bottom)]. The offsets are the geometric reading of its corner
## masks; the native neighbour-slot order itself is not transcribed.
const NEIGHBOURS := [[Vector2i(-1, -1), [0]], [Vector2i(0, -1), [0, 2]], [Vector2i(1, -1), [2]],
	[Vector2i(1, 0), [2, 3]], [Vector2i(1, 1), [3]], [Vector2i(0, 1), [3, 1]],
	[Vector2i(-1, 1), [1]], [Vector2i(-1, 0), [1, 0]]]

var scroll := Vector2.ZERO
var tiles: Array[Texture2D] = []
var placing := false
var _session: GameSession
var _pak: Sacred.Pak
var _root := Control.new()
var _map := Control.new()
var _pin: Texture2D
var _quest_icons: Dictionary[String, AtlasTexture] = {}
var _merchant_icons: Array[Texture2D] = []
var _merchant_source := ""
var _merchants: Array[Vector3i] = []
var _visible_merchants: Array[Dictionary] = []
var _tooltip: HudTooltip
var _step := Vector2.ZERO


func _init() -> void:
	layer = 112
	visible = false
	var shade := ColorRect.new()
	shade.color = Color.BLACK
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_root.size = CANVAS
	_root.gui_input.connect(_on_input)
	add_child(_root)
	_map.position = VIEW.position
	_map.size = VIEW.size
	_map.clip_contents = true
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.draw.connect(_draw_map)
	_root.add_child(_map)
	_step = sector_top(Vector2i(2, 1)) - sector_top(Vector2i(1, 1))


func configure(session: GameSession, pak: Sacred.Pak, ui: UiElements, install: String) -> void:
	_session = session
	var source := install.path_join("bin/addon/merc.bin" if session.campaign == "underworld" else "bin/merc.bin")
	if _merchant_source != source:
		_merchant_source = source
		_merchants = Merchants.decode(FileAccess.get_file_as_bytes(Sacred.Pak.resolve(source)))
	if _pak != null:
		return
	_pak = pak
	for name: String in MERCHANT_ART:
		var id := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.TextureFormat.decode_texture(pak, id, false) if id >= 0 else null
		_merchant_icons.append(ImageTexture.create_from_image(image) if image != null else null)
	var cache := {}
	# 82A5F48 returns native book indices 138/139 (one-based catalog 139/140).
	for slot: String in ["main","side"]:
		var id := 139 if slot == "main" else 140
		var icon := AtlasTexture.new()
		icon.atlas = ui.sheet(id,pak,cache)
		icon.region = Rect2(ui.rect(id))
		_quest_icons[slot] = icon
	# 857C312: statics 229/230, then pin (231/232) and quit (233/234).
	_piece(ui, cache, 229, Vector2(CENTER.x - ui.rect(229).size.x, 750 - ui.rect(229).size.y))
	_piece(ui, cache, 230, Vector2(CENTER.x, 750 - ui.rect(230).size.y))
	var text := Resources.new(install.path_join("scripts/us/global.res"))
	_tooltip = HudTooltip.new()
	_tooltip.mount(install, pak, ui)
	for spec: Array in [[231, 232, Vector2(432, 685), "UI_TOOLTIP_MAP1", begin_waypoint],
			[233, 234, Vector2(558, 685), "UI_TOOLTIP_MAP2", close]]:
		var button := TextureButton.new()
		for state: Array in [["texture_normal", spec[0]], ["texture_pressed", spec[1]]]:
			var atlas := AtlasTexture.new()
			atlas.atlas = ui.sheet(int(state[1]), pak, cache)
			atlas.region = Rect2(ui.rect(int(state[1])))
			button.set(state[0], atlas)
		button.position = spec[2]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(spec[4])
		var hint := Resources.presentation_text(text.by_name(spec[3]))
		_tooltip.bind_hint(button, hint, Vector2(button.texture_normal.get_width() / 2, -20), true)
		_root.add_child(button)
	_frame(ui, cache)
	_root.add_child(_tooltip)
	var pin := Sacred.TextureFormat.find_model_texture(pak, "MOUSE_PUSHPIN.TGA")
	if pin >= 0:
		_pin = ImageTexture.create_from_image(Sacred.decode_texture(pak, pin))


## 857C312: row i 0..2 is ui_worldMapUW<i><j>, rows 3..10 ui_worldMapX<i-3><j>.
static func tile_name(i: int, j: int) -> String:
	return ("UI_WORLDMAPUW%d%d.TGA" % [i, j]) if i <= 2 else ("UI_WORLDMAPX%d%d.TGA" % [i - 3, j])


## Index j+8*i; a missing tile stays null and draws nothing.
func load_tiles() -> int:
	if not tiles.is_empty():
		return tiles.count(null)
	var missing := 0
	for i in 11:
		for j in 8:
			var id := Sacred.TextureFormat.find_model_texture(_pak, tile_name(i, j))
			var image: Image = Sacred.decode_texture(_pak, id) if id >= 0 else null
			tiles.append(ImageTexture.create_from_image(image) if image != null else null)
			missing += 1 if image == null else 0
	return missing


## 857C1B2: 80D620C's iso lattice, then the map's own scale/offset.
static func world_to_map(world: Vector2) -> Vector2:
	var x := NativeActorShadow.LATTICE_X
	var y := NativeActorShadow.LATTICE_Y
	return Vector2(0.0074459999 * (x.x * world.x + y.x * world.y) + 1018.7499,
		0.014914 * (x.y * world.x + y.y * world.y) - 186.94739)


## 857C204: the inverse scale, then 80D624E's lattice inverse.
static func map_to_world(map: Vector2) -> Vector2:
	var sx := (map.x - 1018.7499) * 134.30029
	var sy := (map.y + 186.94739) * 67.051094
	var x := NativeActorShadow.LATTICE_X
	var y := NativeActorShadow.LATTICE_Y
	var det := x.x * y.y - x.y * y.x
	return Vector2((sx * y.y - sy * y.x) / det, (sy * x.x - sx * x.y) / det)


## Map point of a sector's first cell centre: the top corner of its quad.
static func sector_top(sector: Vector2i) -> Vector2:
	return world_to_map(Vector2(Movement.cell_center(sector * 64)))


func hero_map() -> Vector2:
	var actor := _session.registry.get_actor(_session.player_id) if _session != null else null
	return world_to_map(Vector2(actor.native_movement.world_position)) if actor != null else CENTER


## ponytail: retail's sector flag +49&0x10 is approximated by "any of the
## port's 32x32 reveal bits set" (formats/map_visibility.gd).
func sector_fogged(sector: Vector2i, map: RefCounted = null) -> bool:
	if map == null and _session != null: map = _session.map_visibility()
	return map == null or map.bits_for(sector).is_empty()


func open() -> void:
	load_tiles()
	_visible_merchants.clear()
	if _session != null:
		var regions := _session.discovered_map_regions()
		for row: Vector3i in _merchants:
			var cell := Vector2i(row.x, row.y)
			if regions.has(_session.map_region(Vector2i(cell.x >> 6, cell.y >> 6))):
				_visible_merchants.append({"kind": row.z, "point": world_to_map(Vector2(Movement.cell_center(cell)))})
	_center_on_hero()
	placing = false
	_follow_canvas()
	visible = true
	_map.queue_redraw()


func _merchant_points() -> Array[Dictionary]:
	return _visible_merchants


func close() -> void:
	if not visible: return
	visible = false
	_session = null
	_visible_merchants.clear()
	placing = false
	_tooltip.visible = false
	closed.emit()


## Pin button: the next left release on the map drops the compass marker.
func begin_waypoint() -> void:
	placing = true


## 8577568 / 8577608 / 85776E4: pin owns the image until placement ends.
func cursor_image(pointer: Vector2) -> String:
	if placing:
		return "MOUSE_PUSHPIN.TGA"
	var mouse := (pointer - _root.position) / _root.scale
	var edge := _mouse_edge(mouse)
	return EDGE_CURSORS[(edge.y + 1) * 3 + edge.x + 1]


func _mouse_edge(at: Vector2) -> Vector2i:
	if not Rect2(Vector2.ZERO, CANVAS).has_point(at) or BAR.has_point(at):
		return Vector2i.ZERO
	return Vector2i(-1 if at.x < 1.0 else (1 if at.x >= 1023.0 else 0),
		-1 if at.y < 1.0 else (1 if at.y >= 767.0 else 0))


func _follow_canvas() -> void:
	if not is_inside_tree(): return
	var canvas := RetailChrome.reference_canvas(get_viewport().get_visible_rect().size)
	_root.scale = canvas.get_scale()
	_root.position = canvas.origin


func _clamp() -> void:
	scroll = scroll.clamp(Vector2.ZERO, MAP_SIZE - CANVAS)


func _center_on_hero() -> void:
	scroll = (hero_map() - CENTER).floor()  # 857C28C
	_clamp()


func _place_waypoint_at(at: Vector2) -> void:
	var world := map_to_world(at + scroll)
	_session.set_map_waypoint(Vector2i(int(world.x), int(world.y)))
	placing = false
	_map.queue_redraw()


func _process(_delta: float) -> void:
	if not visible: return
	_follow_canvas()
	var mouse := _root.get_local_mouse_position()
	# 857A7BA: off the bar and not placing, the screen edge scrolls 4px a frame.
	if not placing:
		var edge := _mouse_edge(mouse)
		if edge != Vector2i.ZERO:
			scroll += Vector2(edge) * 4.0
			_clamp()
	_map.queue_redraw()


## Waypoint pin rect in canvas pixels: drawn 64x64 with the tip at its 16,16.
func _pin_rect() -> Rect2:
	var at := world_to_map(Vector2(_session.map_waypoint_world)) - scroll - Vector2(16, 16)
	return Rect2(at, Vector2(64, 64))


func _on_input(event: InputEvent) -> void:
	if _session == null: return
	if event is InputEventMouseMotion and not placing and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		scroll -= event.relative  # 857A7BA: right drag pulls the map
		_clamp()
	elif event is InputEventMouseButton and not BAR.has_point(event.position):
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			# 8578350: right on the marker removes it; otherwise cancels placing.
			if _session.map_waypoint_world != Vector2i.ZERO and _pin_rect().has_point(event.position):
				_session.set_map_waypoint(Vector2i.ZERO)
			placing = false
		elif event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and placing:
			_place_waypoint_at(event.position)
	_root.accept_event()


func _input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or _session == null:
		return
	var key: Key
	if event is InputEventKey and not event.echo:
		key = event.keycode
	elif event is InputEventJoypadButton:
		if event.is_action_pressed(&"pad_map"):
			key = KEY_M
		else:
			match event.button_index:
				JOY_BUTTON_DPAD_LEFT: key = KEY_LEFT
				JOY_BUTTON_DPAD_RIGHT: key = KEY_RIGHT
				JOY_BUTTON_DPAD_UP: key = KEY_UP
				JOY_BUTTON_DPAD_DOWN: key = KEY_DOWN
				JOY_BUTTON_A: key = KEY_ENTER
				JOY_BUTTON_X: key = KEY_DELETE
				JOY_BUTTON_Y: key = KEY_HOME
				JOY_BUTTON_B: key = KEY_ESCAPE
	var direction := Vector2.ZERO
	match key:
		KEY_LEFT: direction = Vector2.LEFT
		KEY_RIGHT: direction = Vector2.RIGHT
		KEY_UP: direction = Vector2.UP
		KEY_DOWN: direction = Vector2.DOWN
		KEY_ENTER, KEY_KP_ENTER: _place_waypoint_at(CENTER)
		KEY_DELETE:
			_session.set_map_waypoint(Vector2i.ZERO)
			placing = false
		KEY_HOME: _center_on_hero()
		KEY_ESCAPE:
			if placing: placing = false
			else: close()
		KEY_M: close()
		_: return
	if direction != Vector2.ZERO:
		scroll += direction * 64.0
		_clamp()
	get_viewport().set_input_as_handled()
	_map.queue_redraw()


func _unhandled_input(_event: InputEvent) -> void:
	if visible: get_viewport().set_input_as_handled()


func _draw_map() -> void:
	var origin := -scroll - VIEW.position
	# 857A420: tile (j,i) at j*256,i*256 minus the scroll.
	for i in 11:
		for j in 8:
			var at := Vector2(j, i) * 256.0 + origin
			if tiles.size() > j + 8 * i and tiles[j + 8 * i] != null \
					and Rect2(at, Vector2(256, 256)).intersects(Rect2(Vector2.ZERO, VIEW.size)):
				_map.draw_texture(tiles[j + 8 * i], at)
	for merchant: Dictionary in _merchant_points():
		var icon := _merchant_icons[int(merchant["kind"])]
		var point: Vector2 = merchant["point"]
		if icon != null:
			var bounds := Rect2((point + origin - Vector2(16, 16)).floor(), Vector2(32, 32))
			if bounds.intersects(Rect2(Vector2.ZERO, VIEW.size)):
				_map.draw_texture_rect(icon, bounds, false)
	_draw_fog(origin)
	if _session == null: return
	var hero_actor := _session.registry.get_actor(_session.player_id)
	var targets := _session.compass_slots()
	for slot: String in _quest_icons:
		if targets[slot] == null: continue
		var world := Vector2(hero_actor.native_movement.world_position) + Vector2(targets[slot])
		var icon := _quest_icons[slot]
		_map.draw_texture(icon, (world_to_map(world) + origin - icon.get_size()*0.5).round())
	# 8579BA8: the hero is an untextured white 22x22 cross.
	var hero := hero_map() + origin
	_map.draw_line(hero + Vector2(-11, -11), hero + Vector2(11, 11), Color.WHITE)
	_map.draw_line(hero + Vector2(11, -11), hero + Vector2(-11, 11), Color.WHITE)
	if _pin == null: return
	if _session.map_waypoint_world != Vector2i.ZERO:
		var rect := _pin_rect()
		_map.draw_texture_rect(_pin, Rect2(rect.position - VIEW.position, rect.size), false)
	elif targets["temporary"] is Vector2:
		# 8577764/857A7BA: selector 3 truncates the projected point and centres the pin quad.
		var world := Vector2(hero_actor.native_movement.world_position) + Vector2(targets["temporary"])
		var at := Vector2(Vector2i(world_to_map(world))) + origin - Vector2(32, 32)
		_map.draw_texture_rect(_pin, Rect2(at, Vector2(64, 64)), false)


## 857B84A: one diamond per unrevealed sector over the visible window.
func _draw_fog(origin: Vector2) -> void:
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := -lo
	for corner: Vector2 in [Vector2.ZERO, Vector2(VIEW.size.x, 0), Vector2(0, VIEW.size.y), VIEW.size]:
		var sector := Vector2i((map_to_world(corner - origin) * Movement.WORLD_TO_CELL / 64.0).floor())
		lo = lo.min(sector)
		hi = hi.max(sector)
	var map: RefCounted = _session.map_visibility() if _session != null else null
	for y in range(lo.y - 1, hi.y + 2):
		for x in range(lo.x - 1, hi.x + 2):
			var sector := Vector2i(x, y)
			if not sector_fogged(sector, map): continue
			var top := sector_top(sector) + origin
			var left := top + Vector2(-_step.x, _step.y)
			if not Rect2(left.x, top.y, 2.0 * _step.x, 2.0 * _step.y).intersects(Rect2(Vector2.ZERO, VIEW.size)):
				continue
			# Corners 0 top, 1 left, 2 right, 3 bottom (857B84A's strip order).
			var colors := [FOG, FOG, FOG, FOG]
			for n: Array in NEIGHBOURS:
				if not sector_fogged(sector + n[0], map):
					for corner: int in n[1]: colors[corner] = CLEAR
			_map.draw_polygon(PackedVector2Array([top, top + _step, top + Vector2(0, 2.0 * _step.y), left]),
				PackedColorArray([colors[0], colors[2], colors[3], colors[1]]))


## Frame style 1 (85F9ED8): corners 319..322, top 312, bottom 314 at +12,
## left 311 and right 313 at +15, laid out against WINDOW.
func _frame(ui: UiElements, cache: Dictionary) -> void:
	var x := WINDOW.position.x
	var y := WINDOW.position.y
	var w := WINDOW.size.x
	var h := WINDOW.size.y
	var corner := _size(ui, 319)
	_piece(ui, cache, 319, Vector2(x - corner.x, y - corner.y))
	_piece(ui, cache, 320, Vector2(x + w, y - corner.y))
	_piece(ui, cache, 321, Vector2(x - _size(ui, 321).x, y + h))
	_piece(ui, cache, 322, Vector2(x + w, y + h))
	for j in int(w) / int(_size(ui, 312).x):
		_piece(ui, cache, 312, Vector2(x + _size(ui, 312).x * j, y - corner.y))
		_piece(ui, cache, 314, Vector2(x + _size(ui, 314).x * j, y + h + 12))
	for k in int(corner.y + h) / int(_size(ui, 311).y) - 1:
		_piece(ui, cache, 311, Vector2(x - corner.x, y + _size(ui, 311).y * k))
		_piece(ui, cache, 313, Vector2(x + w + 15, y + _size(ui, 313).y * k))


static func _size(ui: UiElements, id: int) -> Vector2:
	var row := ui.mirrored(id)
	return Vector2((row["rect"] as Rect2i).size if not row.is_empty() else ui.rect(id).size)


func _piece(ui: UiElements, cache: Dictionary, id: int, at: Vector2) -> void:
	var row := ui.mirrored(id)
	var atlas := AtlasTexture.new()
	atlas.atlas = ui.sheet(id, _pak, cache)
	atlas.region = Rect2(row["rect"] if not row.is_empty() else ui.rect(id))
	var tr := TextureRect.new()
	tr.texture = atlas
	tr.position = at
	tr.size = atlas.region.size
	tr.flip_h = row.get("flip_h", false)
	tr.flip_v = row.get("flip_v", false)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tr)
