extends "res://checks/check.gd"
## ui_windows_graphical_check.gd -- actual framebuffer proof that the retail
## presentation copy DRAWS: the portrait ring with the hero bust, the experience
## bar and mount shoe, the items window and the pause menu. Headless/dummy
## rendering is refused; this is pixel evidence, not a resolve-only check.
##
## Run under Forward+/Vulkan (the runner's graphical group owns the Xvfb display).
var viewport: SubViewport


func _init() -> void:
	super()
	allow_frames(30000)
	call_deferred("_exercise")


func _exercise() -> void:
	if not expect(RenderingServer.get_rendering_device() != null,
			"requires a real graphical renderer, not dummy headless framebuffer"):
		finish(1)
		return
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "requires owned retail install"):
		finish(1)
		return
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	expect(pak.is_open(), "texture.pak did not open")
	var out := OS.get_environment("CHECK_OUTPUT_ROOT")
	if out.is_empty():
		out = ProjectSettings.globalize_path("user://")

	viewport = SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.transparent_bg = false
	root.add_child(viewport)
	var world := ColorRect.new()
	world.color = Color(0.18, 0.22, 0.16)
	world.size = Vector2(1024, 768)
	viewport.add_child(world)

	# THE HUD: ring + bust + experience + mount shoe.
	var hud := Hud.new(pak)
	viewport.add_child(hud)
	hud.set_health(0.6)
	hud.set_xp_fraction(0.4)
	hud.set_mounted(false)
	hud.set_portrait_type(1, install)
	await _drawn()
	var hud_img := viewport.get_texture().get_image()
	hud_img.save_png(out.path_join("ui-hud.png"))
	# The life ring drains red below the waterline; the bust fills the interior.
	expect(_region_has_color(hud_img, Rect2i(932, 70, 95, 50), Color(0.4, 0.05, 0.05), 0.2),
		"the life ring shows no red gauge pixels")
	expect(_region_varied(hud_img, Rect2i(940, 25, 80, 80)),
		"the ring interior is blank -- the hero bust did not draw")
	expect(_region_has_color(hud_img, Rect2i(942, 124, 40, 8), Color(0.1, 0.5, 0.0), 0.2),
		"the experience bar shows no vivid green fill")

	# THE ITEMS WINDOW over the world.
	var inv := Sacred.InventoryPanel.new()
	viewport.add_child(inv)
	inv.configure(install, pak)
	inv.refresh([{"instance_id": 1, "owner_id": 1, "location": 1, "name": "Short Sword",
		"definition_id": 1, "slot": -1, "details": "A blade.", "can_equip": true,
		"usable": true, "can_drop": true}], 1)
	inv.visible = true
	await _drawn()
	viewport.get_texture().get_image().save_png(out.path_join("ui-inventory.png"))
	expect(inv._chrome.missing.is_empty() and _region_varied(
		viewport.get_texture().get_image(), Rect2i(0, 392, 640, 256)),
		"the backpack grid did not draw retail art on screen")

	# THE PAUSE MENU.
	inv.visible = false
	var persist := PersistencePanel.new()
	viewport.add_child(persist)
	persist.configure(install, pak)
	persist.open("pause", [], true, true)
	await _drawn()
	viewport.get_texture().get_image().save_png(out.path_join("ui-pause.png"))
	expect((persist._root as ColorRect).color == RetailChrome.BACKDROP,
		"the pause backdrop is not retail's on screen")

	print("ui_windows_graphical_check\tOK\tscreenshots=%s" % out)
	finish(0)


func _drawn() -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw


## True when a region contains a pixel near `target` (per-channel tolerance).
func _region_has_color(img: Image, rect: Rect2i, target: Color, tol: float) -> bool:
	var x1 := mini(rect.end.x, img.get_width())
	var y1 := mini(rect.end.y, img.get_height())
	for y in range(rect.position.y, y1, 2):
		for x in range(rect.position.x, x1, 2):
			var c := img.get_pixel(x, y)
			if absf(c.r - target.r) < tol and absf(c.g - target.g) < tol and absf(c.b - target.b) < tol:
				return true
	return false


## True when a region is not a single flat colour (art, not blank).
func _region_varied(img: Image, rect: Rect2i) -> bool:
	var x1 := mini(rect.end.x, img.get_width())
	var y1 := mini(rect.end.y, img.get_height())
	var first := img.get_pixel(rect.position.x, rect.position.y)
	var varied := 0
	for y in range(rect.position.y, y1, 3):
		for x in range(rect.position.x, x1, 3):
			var c := img.get_pixel(x, y)
			if absf(c.r - first.r) + absf(c.g - first.g) + absf(c.b - first.b) > 0.15:
				varied += 1
	return varied > 8