extends "res://checks/check.gd"
## A real FillSector commit cannot strand consumers on an old RNG owner.
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	session.sim.interior = Interior.new(world, statics,
		Interior.Triggers.new(install.path_join("world/triggers.pak")),
		session._native_items, session._native_creatures)
	var dir := install.path_join("bin/type_npc_seraphim")
	var table := Sacred.Vectoren.new(dir)
	var code := FileAccess.get_file_as_bytes(dir.path_join("funkcode.bin"))
	var procedure := table.procedure("Sector50038Enter")
	var records := ScriptVM.new().decode(code, int(procedure["offset"]), int(procedure["length"]))
	var draw := Callable(session.ambient, "draw")
	var fills := 0
	for record: Dictionary in records:
		if int(record["op"]) != ScriptVM.OP_FILL_SECTOR: continue
		var result := session.fill_ambient(record["args"], Vector2i(50, 38))
		if not expect(result.get("ok", false), str(result.get("error", ""))):
			finish()
			return
		fills += 1
		if not expect(draw.is_valid(), "actual population commit preserves the bound session draw owner"):
			finish()
			return
		var before: int = session.ambient.rng_state
		var expected := (before * 16807) % 2147483647
		expect(draw.call() == expected and session.ambient.rng_state == expected,
			"consumer draw advances the current committed population stream, not its pre-entry copy")
	expect(fills == 2, "actual sector50038 has both executed FillSector boundaries")
	finish()
