extends "res://checks/check.gd"
## Source cursor policy, complete images, signed offsets and held-image priority.
const Cursor := preload("res://view/cursor.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var cursor := Cursor.new()
	root.add_child(cursor)
	if not expect(cursor.configure(pak), "retail cursor data mounts"):
		finish()
		return
	for name: String in ["MOUSE_MAIN.TGA", "MOUSE_ACTION.TGA", "MOUSE_ATTACK.TGA",
			"MOUSE_ATTACKA.TGA", "MOUSE_GUN.TGA", "MOUSE_DIALOG04.TGA"]:
		cursor.select(name, false)
		expect(cursor.current_name == name and cursor.image_size == Vector2(64, 64)
			and cursor.image_offset == Vector2.ZERO and cursor.texture != null,
			"action cursor resolves the complete retail quad: " + name)
	for modes: Array in [[0, 0, "MOUSE_ATTACK.TGA"], [7, 0, "MOUSE_ATTACKA.TGA"],
			[0, 12, "MOUSE_ATTACKA.TGA"], [13, 7, "MOUSE_GUN.TGA"], [0, 14, "MOUSE_GUN.TGA"]]:
		expect(Cursor.attack_image(modes[0], modes[1], 0) == modes[2], "attack family follows raw equipped descriptors")
	expect(Cursor.attack_image(7, 0, 0x2000) == "MOUSE_ATTACK.TGA", "object byte21 bit20 suppresses ATTACKA")
	expect(Cursor.attack_image(13, 0, 0x2000) == "MOUSE_GUN.TGA", "GUN branch precedes the attack flag")
	for pair: Array in [[0x7000, "MOUSE_TRADER.TGA"], [0x5000, "MOUSE_COMBO.TGA"],
			[0x04001000, "MOUSE_BLACKSMITH.TGA"], [0x04000000, "MOUSE_HORSETRADER.TGA"],
			[0, "MOUSE_DIALOG04.TGA"]]:
		expect(Cursor.npc_image(pair[0], 0, 40, true) == pair[1], "service priority follows world cursor, not floating signs")
	expect(Cursor.npc_image(0x10, 0, 40, true) == "MOUSE_MAIN.TGA"
		and Cursor.npc_image(0, 0x40000, 40, true) == "MOUSE_MAIN.TGA"
		and Cursor.npc_image(0, 0, 1, true) == "MOUSE_MAIN.TGA", "source dialogue guards preserve the base pointer")
	cursor.select("MOUSE_PUSHPIN.TGA", false)
	expect(cursor.image_offset == Vector2(-16, -16), "pin tip is under the pointer, not its texture corner")
	cursor.select("MOUSE_DIRE.TGA", false)
	expect(cursor.image_offset == Vector2(-40, -16), "east arrow uses its own signed hotspot")
	cursor.select("MOUSE_ACTION.TGA", true)
	expect(cursor.glowing, "admitted action targets enable the retail positive glow")
	var held_texture := cursor.texture
	cursor.hold({"texture": held_texture, "size": Vector2(64, 64), "offset": Vector2(-32, -32)})
	expect(cursor.held and not cursor.glowing and cursor.texture == held_texture
		and cursor.image_offset == Vector2(-32, -32), "held image replaces the pointer and suppresses target glow")
	cursor.select("MOUSE_MAIN.TGA", false)
	expect(not cursor.held and not cursor.glowing and cursor.image_offset == Vector2.ZERO,
		"clearing carried state restores the unshifted pointer")
	print("cursor_check: retail actions, priorities, hotspots and carried-image lifecycle OK")
	finish()
