extends "res://checks/check.gd"
## ui_windows_check.gd -- the retail presentation copy wired into the pause,
## items and spells/character windows, plus the portrait-column gauges.
##
##   godot --headless --path . --script res://checks/ui_windows_check.gd
##
## Every assertion ties a surface to retail's OWN copy: the owned AntiquaSSK
## face, the createWindows rect (sub_84FA548), the catalog button/close art,
## the measured experience bar (rows 1038/1171) and the named horse gauges.
## Settings must keep its built appearance -- the retail theme never reaches it.


func _init() -> void:
	super()
	var install := Sacred.find_install()
	expect(not install.is_empty(), "no retail install resolved")
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	expect(pak.is_open(), "texture.pak did not open")

	# THE CHROME CARRIES RETAIL'S COPY: font, button face, close art.
	var chrome := RetailChrome.new(install, pak)
	expect(chrome.ok, "retail chrome did not initialise: %s" % [chrome.missing])
	expect(chrome.font != null, "the owned AntiquaSSK face did not mount")
	expect(chrome.theme != null and chrome.theme.default_font == chrome.font,
		"the retail theme does not carry the owned face")
	expect(chrome.button_style().texture != null, "UI_DEFAULT_BUTTON art did not resolve")
	expect(chrome.ui.has(133) and chrome.ui.has(134), "the retail close art is absent")
	expect(chrome.missing.is_empty(), "chrome reported missing art: %s" % [chrome.missing])

	# A WINDOW DRAWS RETAIL'S BACKDROP AND ITS OWN CORNER PIECES.
	var host := Control.new()
	get_root().add_child(host)
	var content := chrome.window(host, RetailChrome.RECT_INVENTORY, "inventory")
	expect(content != null, "the inventory window drew no content")
	var backdrop: ColorRect = null
	var corners := 0
	for c in host.get_children():
		if c is ColorRect:
			backdrop = c
	for c in content.get_children():
		if c is TextureRect:
			corners += 1
	expect(backdrop != null and backdrop.color == RetailChrome.BACKDROP,
		"the window backdrop is not retail's own 0x9F000000")
	expect(corners >= 4, "the inventory border placed %d corner pieces, expected >= 4" % corners)
	expect(chrome.missing.is_empty(), "window border reported missing art: %s" % [chrome.missing])

	# THE ITEMS WINDOW is retail's backpack grid + paper doll at the ctor rects
	# (8567736 / 855F4A0), wearing their own cell, ornament and border art.
	var inv := Sacred.InventoryPanel.new()
	get_root().add_child(inv)
	inv.configure(install, pak)
	expect(Rect2i(Rect2(inv._backpack.position, inv._backpack.size)) == Sacred.InventoryPanel.BACKPACK_RECT
		and Rect2i(Rect2(inv._equipment.position, inv._equipment.size)) == Sacred.InventoryPanel.EQUIPMENT_RECT,
		"the items windows are not at retail's ctor rects")
	expect(_corner_count(inv._root) >= 4, "the items window lacks retail border ornament")
	expect(inv._chrome.missing.is_empty(), "items chrome missing art: %s" % [inv._chrome.missing])

	# THE SPELLS/CHARACTER WINDOW wears retail's face, backdrop and ornament.
	var hero := preload("res://view/hero_panel.gd").new()
	get_root().add_child(hero)
	hero.configure(install, pak)
	expect(hero._shade.color == RetailChrome.BACKDROP, "the hero backdrop is not retail's")
	expect(hero._root.theme != null and hero._root.theme.default_font == hero._chrome.font,
		"the hero window does not use the owned face")
	expect(_corner_count(hero._root) >= 4, "the hero window lacks retail corner ornament")

	# THE PAUSE MENU takes retail's face/art; SETTINGS KEEPS ITS BUILT LOOK.
	var persist := PersistencePanel.new()
	get_root().add_child(persist)
	persist.configure(install, pak)
	expect((persist._root as ColorRect).color == RetailChrome.BACKDROP,
		"the pause backdrop is not retail's")
	expect(persist._menu_body.theme != null, "the pause menu lacks the retail face")
	expect(persist._settings.theme == null, "the retail theme leaked into Settings")
	expect(persist._continue_button.get_theme_stylebox("normal") is StyleBoxTexture,
		"the pause buttons do not carry retail button art")

	# THE EXPERIENCE BAR lights whole beads on the 7px pitch (row 1171).
	var hud := Hud.new(pak)
	get_root().add_child(hud)
	expect(hud._xp_track != null and hud._xp_fill != null, "the experience bar was not placed")
	for f in [0.0, 0.25, 0.5, 0.75, 1.0]:
		hud.set_xp_fraction(f)
		var want := clampi(roundi(f * Hud.XP_BEADS) * Hud.XP_PITCH, 0, Hud.XP_FILL.size.x)
		expect(hud._xp_fill.visible == (want > 0),
			"at %.2f XP the fill visibility is wrong" % f)
		if want > 0:
			var got := int((hud._xp_fill.texture as AtlasTexture).region.size.x)
			expect(got == want, "at %.2f XP the fill is %dpx, expected %dpx" % [f, got, want])
	# The bar sits at the measured (942,124) against the default ring anchor.
	expect(hud._xp_track.position == Vector2(Hud.PORTRAIT[0]["at"] + Hud.XP_AT),
		"the experience bar is at %s, not the measured column position" % hud._xp_track.position)

	# THE HORSE GAUGES and shoe appear only while mounted: retail's on-foot
	# spawn frame shows nothing under the experience bar.
	hud.set_mounted(false)
	expect(not hud._horse_vhp.visible and not hud._horse_hhp.visible,
		"the mount gauges show while on foot")
	expect(hud._horse_shoe != null and not hud._horse_shoe.visible, "the mount shoe shows while on foot")
	hud.set_mounted(true, 0.5, 0.5)
	expect(hud._horse_vhp.visible and hud._horse_hhp.visible and hud._horse_shoe.visible,
		"the mount gauges hide while mounted")
	var hhp := int((hud._horse_hhp.texture as AtlasTexture).region.size.x)
	expect(hhp == roundi(0.5 * Hud.HORSE_HHP_FULL.size.x),
		"the mount stamina gauge is %dpx at half, expected %d" % [hhp, roundi(0.5 * Hud.HORSE_HHP_FULL.size.x)])

	print("ui_windows_check\tOK\tchrome=%s\tinv=%s\thero=%s\txp_beads=%d" % [
		chrome.ok, inv._backpack.size, hero._panel.size, Hud.XP_BEADS])
	finish(0)


## Count retail corner TextureRects across a root's overlay Controls.
func _corner_count(root: Control) -> int:
	var n := 0
	for c in root.get_children():
		if c is Control and not c is ColorRect and not c is PanelContainer:
			for g in c.get_children():
				if g is TextureRect:
					n += 1
	return n