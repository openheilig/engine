extends "res://checks/check.gd"

const Drop := preload("res://world/native_meteor_drop.gd")


func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "select owner data for the native Meteor effect"):
		finish(); return
	var arts := CombatArts.new(install)
	var balance := Sacred.Balance.new(install)
	var channels := arts.meteor_damage_channels(9)
	var power := balance.npc_spell_power(9)
	expect(arts.positioned_spell(26, 9).get("meteor_count") == 7
			and channels == Vector4i(96, 21, 0, 0)
			and Vector4i(Vector4(channels) * power) == Vector4i(73, 16, 0, 0),
			"mounted rank9 delivers seven separate drops with the original damage lanes and NPC amplification")
	expect(balance.npc_spell_rank(40, 0, 0) == 9 and balance.npc_spell_rank(40, 0, 0x40) == 10 \
			and balance.npc_spell_rank(40, 0x80000, 0x40) == 12,
		"ordinary, champion and boss ranks use the mounted coefficients; boss wins and truncates")
	var pack := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	for name: String in Drop.TEXTURES:
		var id := Sacred.TextureFormat.find_model_texture(pack, name)
		expect(id >= 0 and Sacred.TextureFormat.decode_texture(pack, id, false) != null,
			"the original Meteor surface must resolve from the mounted pack: " + name)
	var models := Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	var rock := models.index_of(Drop.ROCK)
	expect(rock >= 0 and not models.mesh_arrays(rock).is_empty(), "the falling gibs mesh has original geometry")
	var sounds := Sacred.Pak.new(install.path_join("pak/sound.pak"))
	for id in [2024, 2025]:
		expect(id < sounds.kinds.size() and sounds.kinds[id] in [0x20, 0x21] and sounds.blob(id).size() > 44,
			"original Meteor fall sample %d is present in the mounted archive" % id)
	var drop := Drop.start(Vector2i(326900, 181500), Vector3i(0, 240, 800))
	var rng := RandomNumberGenerator.new()
	rng.seed = 823
	var draw := func() -> int: return rng.randi() & 0x7fffffff
	expect(drop.point == Vector2i(327020, 181380), "original scatter has asymmetric rolls at both 120-unit edges")
	expect(not Drop.advance(drop, 0.799, draw) and drop.phase == 0, "800 ms draw waits through the prior tick")
	expect(not Drop.advance(drop, 0.002, draw) and drop.phase == 1 and drop.offset == Vector2(-100, 500),
		"the exact delayed source event starts falling without consuming that tick's displacement")
	expect(not Drop.advance(drop, 0.5, draw) and drop.offset == Vector2(-20, 100), "the rock falls independently from its world scatter")
	expect(Drop.advance(drop, 0.125, draw) and drop.offset == Vector2.ZERO and not Drop.advance(drop, 0.1, draw),
		"only the crossing of ground emits impact, not the subsequent spent phase")
	expect(drop.phase == 2 and drop.smoke.size() > Drop.Smoke.HEADER + 10 * Drop.Smoke.STRIDE,
		"impact retains trail particles and emits a distinct ten-particle burst")
	for _i in 30:
		if drop.phase != 2: break
		Drop.advance(drop, 0.1, draw)
	expect(drop.phase == 3 and drop.crater_clock == 15.0 and drop.smoke.size() == Drop.Smoke.HEADER,
		"high-detail crater hold starts only after smoke exhausts")
	Drop.advance(drop, 15.0, draw)
	expect(drop.phase == 4 and Drop.crater_alpha(drop) == 1.0 and not Drop.retired(drop),
		"the three-second alpha fade starts on the next phase")
	Drop.advance(drop, 1.5, draw)
	expect(Drop.crater_alpha(drop) == 127.0 / 255.0, "8457AC0 fades the crater through the native 85/second byte")
	Drop.advance(drop, 1.5, draw)
	expect(Drop.retired(drop), "crater retires only after its fade")
	finish()
