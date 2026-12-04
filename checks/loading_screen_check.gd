extends "res://checks/check.gd"
## Retail loading screens: the configured images resolve from the owned
## install, repeated settings keys keep retail's list/index law, the bar
## follows 83B60B8's width law and the cEngine easing, text changes only with
## the bar width, and a save shows SAVEGAME.BMP then hands the frame back.
const Loading := preload("res://view/retail_loading_screen.gd")
class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)

func _init() -> void:
	super()
	allow_frames(4000)
	call_deferred("exercise")

func exercise() -> void:
	var install := Sacred.find_install()
	var cfg_path := "user://loading_screen_check.cfg"
	var f := FileAccess.open(cfg_path, FileAccess.WRITE)
	f.store_string("GFXLOADING : first.bmp\r\nGFXLOADING : second.bmp\r\nSOUND : 1\r\n")
	f.close()
	var listed := Sacred.SettingsCfg.new(ProjectSettings.globalize_path(cfg_path))
	expect(listed.lists["GFXLOADING"] == PackedStringArray(["first.bmp", "second.bmp"]),
		"repeated keys keep every value in file order")
	expect(Loading.setting_image(listed, "GFXLOADING") == "first.bmp",
		"retail's (int)(r*(n-1)) never reaches the last entry")
	expect(Loading.setting_image(listed, "GFXSTARTUP") == "LOADING0.BMP",
		"an unset key falls back to LOADING0.BMP")
	var retail := Sacred.SettingsCfg.new(install.path_join("settings.cfg"))
	var screen := Loading.new(install)
	root.add_child(screen)
	var graphical := DisplayServer.get_name() != "headless"
	var mouse_mode := Input.mouse_mode
	screen.open(Loading.setting_image(retail, "GFXLOADING"))
	if graphical:
		expect(Input.mouse_mode == Input.MOUSE_MODE_HIDDEN, "startup hides the platform pointer before software cursor setup")
	expect(screen._image != null and screen._full != null and screen._empty != null and screen._font != null,
		"configured image, both bar halves and the shipped font resolve case-insensitively")
	expect(screen._drawn_width == 23, "an empty bar still draws the 23px cap")
	await screen.step(60, "Initgame")
	expect(screen._value < 1.0 and screen._drawn_text == "",
		"a target within 60 crawls instead of jumping, and an unchanged width keeps the old text")
	await screen.step(95, "Loading savegame")
	var engine_value: float = screen._value
	screen.set_image("LOADGAME.BMP")
	await screen.direct(0.0, "")
	await screen.direct(100.0, "")
	expect(screen._drawn_width == 790 and screen._drawn_text == "" and screen._value == engine_value,
		"the save reader draws its own textless bar without moving the engine's value")
	await screen.step(98, "Scripts")
	expect(screen._drawn_text == "Scripts",
		"after the reader the engine label returns as soon as its eased width differs")
	await screen.step(100, "Ready")
	expect(screen._drawn_width == 790 and screen._drawn_text == "Ready",
		"a target above 99 snaps to the full bar with its label")
	screen._value = 0.0
	screen._clock -= 1.0
	screen._target = 30
	screen._text = "Views"
	screen._process(0.0)
	expect(screen._drawn_text == "Views", "the bar keeps easing on later frames, not only at step calls")
	screen.close()
	if graphical:
		expect(Input.mouse_mode == mouse_mode, "the platform pointer returns after startup")
	screen.queue_free()
	var host := Host.new()
	root.add_child(host)
	host._loading = Loading.new(install)
	host.add_child(host._loading)
	if graphical:
		host._cursor = RetailCursor.new()
		host.add_child(host._cursor)
		expect(host._cursor.configure(Sacred.Pak.new(install.path_join("pak/texture.pak"))), "retail cursor mounts")
		host._loading.visibility_changed.connect(host._update_cursor)
		host._loading.open("LOADGAME.BMP")
		expect(not host._cursor.visible and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN,
			"loading hides both pointers before the first draw")
		host._loading.open("SAVEGAME.BMP")
		host._loading.close()
		expect(host._cursor.visible and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN,
			"closing a reused loading layer restores only the retail pointer")
	var path := "user://loading_screen_check_save.json"
	var problem: String = await host._write_save(path, {"schema": 1})
	expect(problem == "" and FileAccess.file_exists(path), "the save still writes: " + problem)
	expect(not host._loading.visible, "the save screen closes after writing")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
	if graphical:
		host._loading.open("LOADGAME.BMP")
	host.queue_free()
	await process_frame
	if graphical:
		expect(Input.mouse_mode == mouse_mode, "scene teardown during loading releases the global pointer")
	finish()
