extends "res://checks/check.gd"

const Drop := preload("res://world/native_meteor_drop.gd")


func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "select owner data for the native Meteor effect"):
		finish(); return
	var pack := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	for name: String in Drop.TEXTURES:
		var id := Sacred.TextureFormat.find_model_texture(pack, name)
		expect(id >= 0 and Sacred.TextureFormat.decode_texture(pack, id, false) != null,
			"the original Meteor surface must resolve from the mounted pack: " + name)
	var models := Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	var rock := models.index_of(Drop.ROCK)
	expect(rock >= 0 and not models.mesh_arrays(rock).is_empty(), "the falling gibs mesh has original geometry")
	var drop := Drop.start(Vector2i(326900, 181500), Vector3i(0, 240, 800))
	expect(drop.point == Vector2i(327020, 181380), "original scatter has asymmetric rolls at both 120-unit edges")
	expect(not drop.advance(0.799) and drop.phase == 0, "800 ms draw waits through the prior tick")
	expect(not drop.advance(0.002) and drop.phase == 1 and drop.offset == Vector2(-100, 500),
		"the exact delayed source event starts falling without consuming that tick's displacement")
	expect(not drop.advance(0.5) and drop.offset == Vector2(-20, 100), "the rock falls independently from its world scatter")
	expect(drop.advance(0.125) and drop.offset == Vector2.ZERO and not drop.advance(0.1),
		"only the crossing of ground emits impact, not the subsequent spent phase")
	finish()
