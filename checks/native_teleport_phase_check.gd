extends "res://checks/check.gd"

const Effect := preload("res://world/native_teleport_phase.gd")


func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "select the owned Gold content for the source particle check"):
		finish(); return
	var pack := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var sprite := Sacred.TextureFormat.find_model_texture(pack, Effect.SPARK)
	var image := Sacred.TextureFormat.decode_texture(pack, sprite, false) if sprite >= 0 else null
	expect(image != null and image.get_size() == Vector2i(32, 32)
			and image.get_pixel(0, 0) == Color.BLACK and image.get_pixel(16, 16) == Color.WHITE,
			"Gold Teleport uses an RGB spark: additive black contributes nothing, white retains the visible core")
	_landing(install)
	var warm := Effect.start()
	var untouched := warm.duplicate()
	expect(not Effect.advance(warm, 1.01, 1.0) and warm == untouched,
		"the native emitter refuses an elapsed update above one second")
	for dt: float in [1.0, 0.1, 0.01, 1.0, 1.0, 0.01, 0.29]:
		expect(not Effect.advance(warm, dt, 1.0), "the source may not transport before its expanded ring finishes holding")
	if not expect(warm[0] == 2.0 and warm[2] == 50.0 and warm[3] > 0.0,
			"Teleport reaches the full source ring with a not-yet-consumed hold"):
		finish(); return
	var cold: PackedFloat32Array = bytes_to_var(var_to_bytes(warm))
	expect(Effect.advance(warm, 0.02, 1.0) and Effect.advance(cold, 0.02, 1.0) and warm == cold,
		"warm and cold dispatch the single event8 boundary on the same tick")
	for dt: float in [0.31, 1.0, 1.0, 0.01, 1.0, 0.2, 0.01, 0.01]:
		var emitted := Effect.advance(warm, dt, 1.0)
		var restored := Effect.advance(cold, dt, 1.0)
		expect(not emitted and not restored and warm == cold, "neither retirement nor restore repeats the transfer")
	expect(warm[0] == Effect.RETIRED, "the source ring contracts and releases its effect owner")
	finish()


func _landing(install: String) -> void:
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var shore := Movement.cell_center(Vector2i(3202, 2510))
	var water := Movement.cell_center(Vector2i(3202, 2511))
	var kind := func(point: Vector2i) -> int:
		var raw := interior.cell_data(Movement.native_cell(point))
		return raw[31] & 15 if raw.size() == Sacred.CELL and raw[30] & 12 == 0 else -1
	var passable := func(point: Vector2i) -> bool: return kind.call(point) in [0, 2]
	var standable := func(point: Vector2i) -> bool: return kind.call(point) == 0
	expect(kind.call(water) == 2 and kind.call(shore) == 0,
		"the mounted source fixture has a dry shore and actual traversable water")
	expect(Effect.landing(shore, water, 7, true, passable, standable) == shore + Vector2i(0, 20),
		"a spell ending over water keeps the last legal ten-unit sample")
	var across := Effect.landing(shore, water, 13, true, passable, standable)
	expect(across == shore + Vector2i(0, 120) and Movement.native_cell(across) == Vector2i(3202, 2512),
		"the scripted NPC keeps sampling its ray beyond the clicked water and lands on the opposite shore")
	expect(Effect.landing(shore, water, 13, false, passable, standable) == shore + Vector2i(0, 20),
		"the player ray stops at the clicked distance instead of the scripted NPC distance")
