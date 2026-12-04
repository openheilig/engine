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
	preload("res://view/player_settings.gd").initialize(Sacred.SettingsCfg.load_startup("", install))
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
	expect(host._music_player != null and host._music_player.playing
		and host._music_player.stream is AudioStreamOggVorbis
		and host._music_player.stream.loop,
		"opening the main menu starts its owned looping music")
	expect(host._music_now == 6700 and host._music_player.bus == "OpenHeilig music",
		"menu uses MENU_ADDON and the user's music volume bus")
	var menu_stream := host._music_player.stream if host._music_player != null else null
	expect(menu.missing.is_empty(), "tiles, sky, basin, fonts, text and credits resolve: %s" % ", ".join(menu.missing))
	expect(menu._canvas.get_children().filter(func(n: Node) -> bool: return n is TextureRect).size() == 12,
		"gui_option1..12 form the 4x3 backdrop")
	var title_tile: TextureRect = menu._canvas.get_children().filter(func(n: Node) -> bool: return n is TextureRect)[0]
	var basic := menu._texture("GUI_OPTION1.TGA").get_image()
	var gold := menu._texture("GUI_UW_OPTION1.TGA").get_image()
	expect(title_tile.texture.get_image().get_data() == gold.get_data(), "Gold uses the owned Underworld title art by default")
	menu.set_menu_art(0)
	expect(title_tile.texture.get_image().get_data() == basic.get_data(), "switching to Basic replaces the visible title tile")
	menu.set_menu_art(1)
	var resources := Sacred.Resources.new(install.path_join("scripts/us/global.res"))
	expect(menu.items["ancaria"].position == Vector2(384,270) and menu.items["quit"].position == Vector2(384,494)
		and menu.items["options"].position == Vector2(384,366), "remaining title rows match the retail witness")
	expect(menu.items["load"]._text == resources.by_id(1045).strip_edges()
		and menu.items["underworld"]._text == resources.by_name("UI_MAINMENU_CAMPAIGN_ADDON").strip_edges(),
		"labels are global.res text")
	expect(not menu.items.has("multiplayer"), "Multiplayer is absent from both display and navigation")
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
	expect(host._music_player.stream == menu_stream and host._music_player.playing,
		"returning from Options preserves menu playback instead of restarting it")
	# The class pick must change what the visible Start button submits, not
	# just what is highlighted. Do not load the world in this menu check.
	panel.new_game_requested.disconnect(host._on_new_game_requested)
	menu.items["ancaria"].pressed.emit()
	await process_frame
	await process_frame
	var dwarf := panel.find_child("Choose_type_npc_zwerg", true, false) as Button
	var start := panel.find_child("StartCampaign", true, false) as Button
	var selector = panel._campaign_setup
	expect(start.position == Vector2(516,698) and start.text == resources.by_id(1029).strip_edges()
		and selector._back.position == Vector2(324,698) and selector._difficulty.position == Vector2(414,605),
		"Ancaria resolves the wider retail controls and their measured positions")
	expect(start.disabled and not selector._difficulty.visible and selector._import_button.visible,
		"retail Ancaria opens with no hero selected and offers Import")
	selector._hover_hero("type_npc_seraphim")
	var presented := ""
	var highlighted := false
	for line: Dictionary in selector._description_layout.get("lines", []):
		for token: Dictionary in line["tokens"]:
			presented += token["char"]
			if token["char"] == "S" and token["color"] == Color8(255,255,128):
				highlighted = true
		presented += " "
	expect(selector._description.visible and "The Seraphim are descended" in presented
		and "<colorw=" not in presented and highlighted and start.visible and selector._back.visible
		and not selector._difficulty.visible,
		"retail hover colors the hero name, keeps the actions and temporarily hides difficulty")
	selector._hover_hero("")
	expect(start.visible and start.disabled and not selector._difficulty.visible and not selector._description.visible \
		and selector._import_button.visible, "leaving a hero restores Ancaria's unselected controls")
	if expect(dwarf != null and start != null and dwarf.is_visible_in_tree(),
			"Ancaria presents a directly selectable Dwarf and Start button"):
		for button: Button in [dwarf, start]:
			for pressed: bool in [true, false]:
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.position = button.get_global_transform_with_canvas() * (button.size * 0.5)
				click.pressed = pressed
				Input.parse_input_event(click)
				await process_frame
		expect(panel.start_selection.get("class") == "type_npc_zwerg"
			and panel.start_selection.get("campaign") == "" and panel.start_selection.get("hero_path") == ""
			and panel.start_selection.get("difficulty") == 0,
			"starting after clicking Dwarf submits a fresh Dwarf in Ancaria")
	panel._campaign_setup.cancelled.emit()
	var packaged := {"Dwarf": "hero06.pax", "Daemon": "hero07.pax"}
	for title: String in packaged:
		menu.items["underworld"].pressed.emit()
		await process_frame
		var supplied_dwarf := panel.find_child("BundledDwarf", true, false) as Button
		var supplied_daemon := panel.find_child("BundledDaemon", true, false) as Button
		expect(start.position == Vector2(516,698) and start.disabled and not selector._import_button.visible \
			and supplied_dwarf.position.x > 750.0 and supplied_daemon.position.x > supplied_dwarf.position.x \
			and selector._empty_slots.size() == 6, "retail Underworld puts its two imports in the last slots")
		if expect(supplied_dwarf != null and supplied_dwarf.is_visible_in_tree()
				and supplied_daemon != null and supplied_daemon.is_visible_in_tree(),
				"Underworld shows both supplied heroes without opening a dropdown"):
			var pick := supplied_dwarf if title == "Dwarf" else supplied_daemon
			for button: Button in [pick, selector._difficulty_buttons[1], start]:
				for pressed: bool in [true, false]:
					var click := InputEventMouseButton.new()
					click.button_index = MOUSE_BUTTON_LEFT
					click.position = button.get_global_transform_with_canvas() * (button.size * 0.5)
					click.pressed = pressed
					Input.parse_input_event(click)
					await process_frame
			var expected_class := "type_npc_zwerg" if title == "Dwarf" else "type_npc_daemonin"
			expect(panel.start_selection.get("class") == expected_class
				and panel.start_selection.get("campaign") == "underworld"
				and panel.start_selection.get("hero_path") == install.path_join("save").path_join(packaged[title])
				and panel.start_selection.get("difficulty") == 1,
				"clicking " + title + " starts with that supplied export, not a new template")
		panel._campaign_setup.cancelled.emit()
	for action: String in ["ancaria", "underworld"]:
		menu.items[action].pressed.emit()
		expect(panel._campaign_setup.visible and panel._campaign_setup.campaign == ("underworld" if action == "underworld" else ""),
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
	expect(menu._confirm.visible and menu._quit_prompt.text == resources.by_name("UI_BUSY_REALLY_QUIT1"),
		"Escape asks the retail question on the scaled menu canvas")
	var prompt_bounds: Rect2 = menu._quit_prompt.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, menu._quit_prompt.size)
	expect(root.get_visible_rect().encloses(prompt_bounds) and prompt_bounds.size.x > 200.0,
		"the quit text is readable and fits entirely in the current window")
	var quit_actions := menu._confirm.find_children("*", "Button", true, false)
	var captions: Array[String] = []
	for button: Button in quit_actions:
		captions.append(button.text)
	expect(captions.has(resources.by_name("UI_NET_OK").strip_edges()) \
		and captions.has(resources.by_name("UI_NET_CANCEL").strip_edges()) and captions.size() == 2,
		"Quit uses the retail confirmation labels, not the inventory window controls")
	_escape(menu)
	expect(not menu._confirm.visible and menu.items["quit"].has_focus(), "cancelling returns focus to Quit")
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
