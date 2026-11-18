extends "res://checks/check.gd"
## Retail World Map window (857C312/857A7BA/8578350): every one of the 88
## mosaic tiles resolves from the install, 857C1B2 puts the hero at the window
## centre, unrevealed sectors are fogged and revealed ones are not, the frame's
## mirrored pieces resolve, and the HUD "map" action, M and Exit open/close it.
const WorldMap := preload("res://view/world_map.gd")
class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)

func _init() -> void:
	super()
	allow_frames(20000)
	call_deferred("exercise")

func exercise() -> void:
	var install := Sacred.find_install()
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var s := GameSession.new_game(install,Vector2(3236.5,2511.5))
	if not expect(preload("res://checks/native_item_fixture.gd").bind(s) == "","opening owners bind"):
		finish(1)
		return
	var host := Host.new()
	root.add_child(host)
	host._startup_ready = true
	host._session = s
	host._install_ref = install
	host._tex_pak_ref = pak
	host._hud = Hud.new(pak)
	host.add_child(host._hud)
	host._hud.mount_text(install)
	host._persistence_panel = PersistencePanel.new()
	host.add_child(host._persistence_panel)
	host._persistence_panel.visible = false
	host._inventory_panel = Sacred.InventoryPanel.new()
	host.add_child(host._inventory_panel)
	host._inventory_panel.configure(install,pak)
	host._hero_panel = preload("res://view/hero_panel.gd").new()
	host.add_child(host._hero_panel)
	host._world_map = WorldMap.new()
	host.add_child(host._world_map)
	host._world_map.closed.connect(host._on_hero_panel_closed)
	host._ui_paused = false
	await process_frame
	host._on_hud_action("map")
	var map: WorldMap = host._world_map
	expect(map.visible and host._world_input_blocked() and host._ui_paused,"map action opens the world map and pauses world input")
	expect(not host._hero_panel.visible,"map action no longer opens the hero panel")
	expect(map.tiles.size() == 88 and map.load_tiles() == 0,"all 88 ui_worldMap tiles resolve from texture.pak")
	for i in 11:
		for j in 8:
			expect(Sacred.TextureFormat.find_model_texture(pak,WorldMap.tile_name(i,j)) >= 0,"tile %s" % WorldMap.tile_name(i,j))
	var ui: UiElements = host._hud.ui_elements(install,pak)
	for id in [313,314,320,321,322]:
		expect(not ui.mirrored(id).is_empty(),"frame style 1 mirrored element %d resolves" % id)
	expect(not Sacred.Resources.presentation_text(Sacred.Resources.new(install.path_join("scripts/us/global.res")).by_name("UI_TOOLTIP_MAP1")).is_empty(),
		"pin tooltip text resolves")
	# 857C28C: the hero's map point minus the scroll is the canvas centre.
	expect((map.hero_map()-map.scroll).distance_to(WorldMap.CENTER) < 1.0,
		"hero centred: %s scroll %s" % [map.hero_map(),map.scroll])
	var world := Vector2(s.registry.get_actor(s.player_id).native_movement.world_position)
	expect(WorldMap.map_to_world(WorldMap.world_to_map(world)).distance_to(world) < 2.0,"857C204 inverts 857C1B2")
	# Fog: the hero's sector clears once revealed, a far one stays fogged.
	var cell := Vector2i(s.registry.get_actor(s.player_id).cell)
	var sector := Vector2i(cell.x >> 6,cell.y >> 6)
	s.map_visibility().reveal(cell,0)
	expect(not map.sector_fogged(sector),"revealed hero sector is not fogged")
	expect(map.sector_fogged(sector+Vector2i(6,6)) and map.sector_fogged(Vector2i(-1,0)),"unrevealed sectors are fogged")
	var top := WorldMap.sector_top(sector)
	var step := WorldMap.sector_top(Vector2i(2,1))-WorldMap.sector_top(Vector2i(1,1))
	expect(Geometry2D.is_point_in_polygon(map.hero_map(),PackedVector2Array([top,top+step,top+Vector2(0,2*step.y),top+Vector2(-step.x,step.y)])),
		"hero lies inside its sector's fog diamond")
	var m := InputEventKey.new()
	m.keycode = KEY_M
	m.pressed = true
	Input.parse_input_event(m)
	await process_frame
	expect(not map.visible and not host._ui_paused,"M closes the world map and resumes")
	m.pressed = false
	Input.parse_input_event(m)
	await process_frame
	host._on_hud_action("map")
	var exit: TextureButton = null
	for child in map._root.get_children():
		if child is TextureButton and child.position == Vector2(558,685): exit = child
	expect(exit != null,"exit button sits at 558,685")
	if exit != null: exit.pressed.emit()
	expect(not map.visible and not host._world_input_blocked(),"Exit closes the world map")
	finish()
