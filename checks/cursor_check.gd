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
	# The exact-name index must agree with the old ascending byte scan, cold
	# and warm, for a known name and one that occurs twice (found here, never
	# hard-coded). Cold means a fresh pak: find_exact builds the index there;
	# the check's own pak is warm -- select() already ran the stem pass.
	var reference := func(nm: String) -> int:
		var want := nm.to_ascii_buffer()
		var n := want.size()
		if n <= 0 or n >= 32:
			return -1
		for i in pak.count():
			var raw := pak.read_at(pak.entry_offset(i), 32)
			if raw.size() < n + 1 or raw[n] != 0:
				continue
			if raw.slice(0, n) == want:
				return i
		return -1
	var dup := ""
	var seen := {}
	for i in pak.count():
		var b := pak.read_at(pak.entry_offset(i), 32)
		if b.size() < 32:
			continue
		var nul := b.find(0)
		if nul <= 0:
			continue
		var nm := b.slice(0, nul).get_string_from_ascii()
		if seen.has(nm):
			dup = nm
			break
		seen[nm] = true
	expect(not dup.is_empty(), "texture.pak retains a duplicated exact name for the index check")
	var cold := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	for nm: String in [Cursor.MAIN, dup]:
		var want_id: int = reference.call(nm)
		expect(want_id >= 0, "the ascending byte scan finds %s" % nm)
		expect(Sacred.TextureFormat.find_exact(cold, nm) == want_id,
			"find_exact matches the ascending byte scan on a cold pak: %s" % nm)
		expect(Sacred.TextureFormat.find_exact(pak, nm) == want_id,
			"the cached exact-name index matches the ascending byte scan: %s" % nm)
		expect(Cursor.find_named(pak, nm) == want_id,
			"find_named delegates to the same lowest index: %s" % nm)
	var warm_started := Time.get_ticks_usec()
	for nm: String in [Cursor.MAIN, dup]:
		Sacred.TextureFormat.find_exact(pak, nm)
	print("cursor_check: exact-name index agrees with the byte scan; warm lookup %.3fms for 2 names"
		% [(Time.get_ticks_usec() - warm_started) / 1000.0])
	print("cursor_check: retail actions, priorities, hotspots and carried-image lifecycle OK")
	finish()
