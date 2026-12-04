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
