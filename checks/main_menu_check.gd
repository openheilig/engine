extends "res://checks/check.gd"
## The boot main menu is retail's cUI_MainMenu (createControls 0x8572292):
## its art, text and item rects resolve from the owned install, and every item
## dispatches to the port's existing flow through Main's wiring.
const Menu := preload("res://view/main_menu.gd")
class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)

func _init() -> void:
	super()
	allow_frames(30000)
	call_deferred("exercise")

func _escape(menu: Menu) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	menu._unhandled_input(event)

func exercise() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), "owned install mounts"):
		finish()
		return
	root.size = Vector2i(1024, 768)
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var host := Host.new()
	host._install_ref = install
	host._tex_pak_ref = pak
	root.add_child(host)
	host._build_persistence_panel()
	host._open_main_menu()
	var menu: Menu = host._main_menu
	var panel: PersistencePanel = host._persistence_panel
	expect(menu.missing.is_empty(), "tiles, sky, basin, fonts, text and credits resolve: %s" % ", ".join(menu.missing))
	expect(menu._canvas.get_children().filter(func(n: Node) -> bool: return n is TextureRect).size() == 12,
		"gui_option1..12 form the 4x3 backdrop")
	var resources := Sacred.Resources.new(install.path_join("scripts/us/global.res"))
	expect(menu.items["ancaria"].position == Vector2(384, 270) and menu.items["quit"].position == Vector2(384, 494)
		and menu.items["options"].size == Vector2(256, 30), "items sit on createControls' 384 / 238+32n column")
	expect(menu.items["load"]._text == resources.by_id(1045).strip_edges()
		and menu.items["underworld"]._text == resources.by_name("UI_MAINMENU_CAMPAIGN_ADDON").strip_edges(),
		"labels are global.res text")
	expect(menu.items["multiplayer"].disabled, "Multiplayer is shown but not offered")
	var far := Menu.basin_point(0.0, -32.0)
	expect(far.x == 512.0 and far.y > 480.0 and far.y < 520.0 and Menu.basin_point(0.0, 32.0).y > 768.0,
		"the basin plane recedes from below the screen edge to behind the portal")
	await process_frame
	await process_frame
	# A real click on the scaled canvas reaches Load Game.
	var center: Vector2 = menu.items["load"].get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = center
		click.pressed = pressed
		Input.parse_input_event(click)
		await process_frame
	await process_frame
	expect(panel.visible and panel._page == "saves" and not menu._pages[0].visible,
		"Load Game opens the save list over the menu")
	panel._go_home()
	expect(not panel.visible and menu._pages[0].visible, "Back from the save list returns to the menu")
	menu.items["options"].pressed.emit()
	expect(panel.visible and panel._settings.visible, "Options opens the settings window")
	panel._close_settings()
	expect(not panel.visible and menu._pages[0].visible, "closing settings returns to the menu")
	for action: String in ["ancaria", "underworld"]:
		menu.items[action].pressed.emit()
		expect(panel._campaign_setup.visible and panel._campaign_setup._campaign.selected == (1 if action == "underworld" else 0),
			"%s opens campaign setup on its own campaign" % action)
		panel._campaign_setup.cancelled.emit()
		expect(not panel.visible and menu._pages[0].visible, "leaving campaign setup returns to the menu")
	expect(menu.quit_requested.is_connected(quit), "Quit closes the application")
	expect(menu.movie_requested.get_connections().size() == 1, "Extras movies reach Main's movie controller")
	menu.items["extras"].pressed.emit()
	expect(menu.page == 2 and menu._pages[2].visible and not menu._pages[0].visible, "Extras switches to page 2")
	menu.items["credits"].pressed.emit()
	expect(menu.page == 3 and menu.credit_lines.size() > 100 and menu.credit_lines[1]["text"] == "SACRED",
		"Credits rolls credits2.txt through global.res")
	_escape(menu)
	expect(menu.page == 2, "Escape leaves the credits for Extras")
	_escape(menu)
	expect(menu.page == 0, "Escape leaves Extras for the main page")
	_escape(menu)
	expect(menu._confirm.visible and menu._confirm.dialog_text == resources.by_name("UI_BUSY_REALLY_QUIT1"),
		"Escape on the main page asks retail's quit question")
	menu._confirm.hide()
	# Bare menu: movie ids without starting a conversion.
	var bare := Menu.new(install, pak)
	root.add_child(bare)
	var movies: Array[int] = []
	bare.movie_requested.connect(func(id: int) -> void: movies.append(id))
	bare.set_page(2)
	bare.items["intro"].pressed.emit()
	bare.items["intro_uw"].pressed.emit()
	expect(movies == [1, 12], "Intro / Underworld Intro request native movies 1 and 12")
	bare.queue_free()
	host.queue_free()
	print("main_menu_check: retail art, layout and dispatch OK")
	finish()
