extends "res://checks/check.gd"
## hud_check.gd -- the ONE runnable check for the taskbar (row 962).
##
##   godot --headless --path . --script res://checks/hud_check.gd
##
## The HUD was the largest single thing this port did not draw -- zero lines of
## Control code against roughly a quarter of a Sacred screenshot. What makes it
## drawable rather than guessable is that retail's layout is TABLE-DRIVEN: a
## static array of 1887 texture sub-rects, placed by cUI_Taskbar2 onto a fixed
## 1024x768 canvas.
##
## WHAT THIS GATE PROTECTS. Not "does it render" -- a HUD of the wrong pieces
## in the wrong places renders perfectly. Every assertion below is an
## arithmetic relation between transcribed numbers, so a rect or a coordinate
## that drifts breaks one:
##
##   - the console is CENTRED: x = 512 - W/2 exactly
##   - the middle combat-art slot is centred: at.x + W/2 = 512 exactly
##   - the taskbar window is exactly the bottom 92 rows of 768
##   - every piece lies inside the canvas, and every rect inside its 256 sheet
const CANVAS := Vector2i(1024, 768)
const SHEET := 256
const CENTRE := 512


func _init() -> void:
	super()
	var install := Sacred.find_install()
	var tex := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	expect(tex.is_open(), "texture.pak did not open")

	# THE WINDOW. {0, 676, 1024, 92} -- and 676 + 92 is 768 exactly, so the bar
	# is flush with the bottom of the canvas rather than near it.
	expect(Hud.TASKBAR.position.x == 0 and Hud.TASKBAR.size.x == CANVAS.x,
		"the taskbar is not full width")
	expect(Hud.TASKBAR.position.y + Hud.TASKBAR.size.y == CANVAS.y,
		"the taskbar does not reach the bottom of the canvas")

	# EVERY RECT INSIDE ITS SHEET, and every placement inside the canvas. A
	# transposed coordinate usually escapes one or the other.
	var pieces := 0
	for p in Hud.PIECES:
		_bounds(p["rect"], p["at"], "piece %d" % int(p["id"]))
		pieces += 1
	for a in Hud.ART_SLOTS:
		_bounds(a["rect"], a["at"], "art slot %d" % int(a["id"]))
	expect(pieces >= 8, "only %d taskbar pieces are described" % pieces)
	# THE PORTRAIT WINDOW IS ALLOWED OFF THE RIGHT EDGE, and only there. Its
	# 95-wide frame starts at 932, so three columns of the leafwork fall past
	# 1024 -- retail clips them exactly the same way, which is visible in its
	# own capture. So this asserts the weaker true property: the piece reads
	# inside its sheet, starts on screen, and overlaps the canvas.
	for w in Hud.PORTRAIT:
		var wr: Rect2i = w["rect"]
		var wa: Vector2i = w["at"]
		expect(wr.position.x >= 0 and wr.position.y >= 0
			and wr.end.x <= SHEET and wr.end.y <= SHEET,
			"portrait piece reads %s, outside its %dx%d sheet" % [wr, SHEET, SHEET])
		expect(wa.x >= 0 and wa.y >= 0 and wa.x < CANVAS.x and wa.y < CANVAS.y,
			"portrait piece at %s does not start on the canvas" % wa)
		expect(wa.y + wr.size.y <= CANVAS.y,
			"portrait piece at %s runs off the BOTTOM, which retail never does" % wa)
	expect(not Hud.PORTRAIT.is_empty(), "the portrait window is not described")

	# THE CONSOLE IS CENTRED. Retail computes x = 512 - W/2 rather than storing
	# a literal, so this is the arithmetic and not a measurement.
	var console: Dictionary = {}
	for p in Hud.PIECES:
		if int(p["id"]) == 12:
			console = p
	expect(not console.is_empty(), "the console piece is gone")
	var cw: int = (console["rect"] as Rect2i).size.x
	expect((console["at"] as Vector2i).x == CENTRE - cw / 2,
		"the console is at x %d, expected %d for a %d-wide piece" % [
			(console["at"] as Vector2i).x, CENTRE - cw / 2, cw])

	# THE COMBAT-ART ARC. Five slots, and the MIDDLE one is centred on the
	# screen. Its neighbours must sit symmetrically about it and rise towards
	# the centre -- the arc dips UP, which is the shape of the console's rim.
	expect(Hud.ART_SLOTS.size() == 5, "there are %d combat-art slots" % Hud.ART_SLOTS.size())
	var mid: Dictionary = Hud.ART_SLOTS[2]
	expect((mid["at"] as Vector2i).x + (mid["rect"] as Rect2i).size.x / 2 == CENTRE,
		"the middle combat-art slot is not screen-centred")
	for i in 2:
		var lo: Vector2i = Hud.ART_SLOTS[i]["at"]
		var hi: Vector2i = Hud.ART_SLOTS[i + 1]["at"]
		expect(hi.x > lo.x, "the combat-art slots are not left to right")
		expect(hi.y < lo.y, "the left half of the arc does not rise towards the centre")
	for i in range(2, 4):
		var lo2: Vector2i = Hud.ART_SLOTS[i]["at"]
		var hi2: Vector2i = Hud.ART_SLOTS[i + 1]["at"]
		expect(hi2.x > lo2.x, "the combat-art slots are not left to right")
		expect(hi2.y > lo2.y, "the right half of the arc does not fall away from the centre")

	# THE TWO WINGS are symmetric about the centre in COUNT and share a row.
	expect(Hud.SKILL_X0 + Hud.SLOT_STEP * (Hud.SLOTS - 1) < Hud.SPELL_X0,
		"the skill and spell wings overlap")
	expect(Hud.SPELL_X0 + Hud.SLOT_STEP * (Hud.SLOTS - 1) + 64 <= CANVAS.x,
		"the spell wing runs off the right of the canvas")
	expect(Hud.SKILL_X0 >= 0, "the skill wing runs off the left of the canvas")

	# NOW BUILD IT. Every sheet must resolve -- and the type-6 decoder is what
	# makes that possible, so a regression there shows up here as a missing
	# sheet rather than as a silently blank interface.
	var hud := Hud.new(tex)
	get_root().add_child(hud)
	expect(hud.missing.is_empty(),
		"these sheets did not resolve: %s" % [hud.missing])
	expect(hud.found, "the HUD drew nothing")
	# The wings CARRY THE SLOTS -- one rail tile per slot per side -- so the
	# count is derived from SLOTS rather than from a fixed screen span.
	var wings := Hud.SLOTS * 2
	var want := Hud.PIECES.size() + Hud.PORTRAIT.size() + Hud.ART_SLOTS.size() \
		+ Hud.SLOTS * 2 + 1 + wings
	expect(hud.drawn == want,
		"the HUD placed %d pieces, expected %d (%d of them wing tiles)" % [
			hud.drawn, want, wings])
	# THE LIFE GAUGE. The two blocks are complementary slices of one ring, so
	# the invariant is that they TILE it: whatever the fraction, the grey rows
	# plus the red rows cover the band exactly once, with no overlap and no
	# gap. That is the property a wrong sign or an off-by-one breaks, and it is
	# checkable without a frame.
	for fixture in [[1.0, 0], [0.75, 33], [0.5, 57], [0.25, 80], [0.0, 103], [1.0, 0]]:
		var f: float = fixture[0]
		var split: int = fixture[1]
		hud.set_health(f)
		var red := (hud._ring_full.texture as AtlasTexture).region as Rect2
		expect(hud._ring_full.visible and int(red.position.y) == split and int(red.end.y) == 107 \
			and hud._ring_full.position.y == 15 + split,
			"at %.2f health the red slice starts at authored row %d" % [f, split])
		expect(hud._ring_empty.visible == (split > 0), "the grey slice hides at full health")
		if split > 0:
			var grey := (hud._ring_empty.texture as AtlasTexture).region as Rect2
			expect(int(grey.end.y) == split, "the grey slice meets the red slice")
	# THE COMPOSITION BOUNDARY. Damage mutates ActorState, while Hud owns only
	# pixels; main.gd must translate the focused actor's current/max HP into the
	# fraction above. Testing Hud.set_health() alone cannot catch that wire being
	# absent -- which left the production ring permanently full.
	var app = load("res://main.gd").new()
	app._hud = hud
	var actor := ActorState.new()
	actor.hp = 25
	actor.hp_max = 100
	app._sync_hud_health(actor)
	var live_red := (hud._ring_full.texture as AtlasTexture).region as Rect2
	var live_split := 80
	expect(int(live_red.position.y) == live_split,
		"main left the 25/100 actor's life ring at row %d, expected %d" % [
			int(live_red.position.y), live_split])
	app.free()
	# Leave it where a fresh run finds it.
	hud.set_health(1.0)
	hud.set_xp_fraction(0.5)
	expect(hud._xp_track.position == Vector2(942, 124) and hud._xp_fill.position == Vector2(942, 124),
		"XP track and partial fill share the measured anchor")
	hud.set_portrait_type(1, install)
	var portrait := hud._portrait_rect.texture as AtlasTexture
	expect(hud._portrait_rect.visible and portrait.region == Rect2(0, 0, 64.5, 71.5),
		"the Seraphim portrait samples its complete inclusive rectangle and native far-edge texel bias")
	var models := Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	var items := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var weapons := Sacred.Weapons.new(install.path_join("pak/weapon.pak"))
	hud.set_weapon(models, tex, items, weapons, 7901, 0, Vector4i.ZERO)
	var sword := hud._weapon_render._view
	if expect(sword != null, "the starting sword has a mounted HUD preview"):
		var material := sword._mesh.get_surface_override_material(0) as ShaderMaterial
		expect(material != null and material.get_shader_parameter(&"ambient_value") == 1.0,
			"ordinary weapon preview preserves skin RGB without gameplay lighting")

	# THE RAIL MUST NOT OUTRUN THE SLOTS, which is exactly what the earlier
	# full-width tiling did: ten pieces laid across bare terrain, charged 13%
	# of the whole two-engine frame delta (row 1015). Each rail butts the
	# console and reaches just far enough to carry the outermost slot.
	var lw: int = (Hud.WING_LEFT[0]["rect"] as Rect2i).size.x
	var rail_l: int = Hud.CONSOLE_LEFT - lw - Hud.SLOT_STEP * (Hud.SLOTS - 1)
	expect(rail_l <= Hud.SKILL_X0 and rail_l > Hud.SKILL_X0 - Hud.SLOT_STEP,
		"the left rail starts at %d; the outermost skill slot is at %d" % [
			rail_l, Hud.SKILL_X0])
	var rw: int = (Hud.WING_RIGHT[0]["rect"] as Rect2i).size.x
	var rail_r: int = Hud.CONSOLE_RIGHT + Hud.SLOT_STEP * (Hud.SLOTS - 1) + rw
	var spell_end: int = Hud.SPELL_X0 + Hud.SLOT_STEP * (Hud.SLOTS - 1) + 63
	expect(rail_r >= spell_end and rail_r < spell_end + Hud.SLOT_STEP,
		"the right rail ends at %d; the outermost spell slot ends at %d" % [
			rail_r, spell_end])
	# The console's own edges are the anchors, so a moved console moves both.
	expect(Hud.CONSOLE_LEFT == (console["at"] as Vector2i).x
		and Hud.CONSOLE_RIGHT == (console["at"] as Vector2i).x + cw,
		"the rail anchors have drifted off the console's %d-wide rect" % cw)
	# THE SUNDIAL IS RETAIL'S 112x56 ELLIPSE (sub_85E7392: +-28 quad, x doubled,
	# centred on 513,710.5), drawn before the console so its window frames it.
	var taskbar := hud.get_node("Taskbar")
	var dial: Hud.DayNightDial = taskbar.get_child(0) as Hud.DayNightDial
	expect(dial != null, "the day/night dial is not the first (lowest) taskbar layer")
	if dial != null:
		var quad := dial._quad(0.0)
		var box := Rect2(quad[0], Vector2.ZERO)
		for p in quad:
			box = box.expand(p)
		expect(box.is_equal_approx(Rect2(457.0, 682.5, 112.0, 56.0)),
			"the dial quad spans %s, expected retail's 112x56 at (457,682.5)" % box)
		var noon := dial._quad(720 * Hud.DayNightDial.RADIANS_PER_MINUTE)
		expect(noon[0].is_equal_approx(quad[3]), "half a day must turn the disc by 180 degrees")

	# The console shows text, and retail's own break marker becomes a newline.
	hud.show_line("Kill the demon,<n>after Shareefa has summoned it.")

	print("hud_check\tOK\tpieces=%d\tcanvas=%dx%d\tconsole_x=%d\tmissing=%d" % [
		hud.drawn, CANVAS.x, CANVAS.y, (console["at"] as Vector2i).x, hud.missing.size()])
	if DisplayServer.get_name() == "headless":
		finish()
	else:
		allow_frames(10000)
		_check_dial_filter.call_deferred(hud)


func _check_dial_filter(hud: Hud) -> void:
	hud.hide()
	root.size = CANVAS
	var stripes := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	stripes.set_pixel(0, 0, Color.RED)
	stripes.set_pixel(1, 0, Color.BLUE)
	var dial := Hud.DayNightDial.new(ImageTexture.create_from_image(stripes), null)
	dial.set_day_minutes(0)
	root.add_child(dial)
	await process_frame
	await RenderingServer.frame_post_draw
	var middle := root.get_texture().get_image().get_pixel(512, 710)
	expect(middle.r > 0.2 and middle.b > 0.2,
		"the dial interpolates both texels across the middle of its rendered disc")
	dial.queue_free()
	finish()

func _bounds(rect: Rect2i, at: Vector2i, what: String) -> void:
	expect(rect.position.x >= 0 and rect.position.y >= 0
		and rect.end.x <= SHEET and rect.end.y <= SHEET,
		"%s reads %s, outside its %dx%d sheet" % [what, rect, SHEET, SHEET])
	expect(at.x >= 0 and at.y >= 0
		and at.x + rect.size.x <= CANVAS.x and at.y + rect.size.y <= CANVAS.y,
		"%s at %s runs off the canvas" % [what, at])
