extends "res://checks/check.gd"
## trigger_state_check.gd -- W2: trigger states persist through the session
## save/load roundtrip. A door opened or a storey entered before saving must
## still be open/entered after loading -- retail saves the whole trigger
## state table, and a world whose doors reset on load is a different world.
const ModManifest := preload("res://formats/mod_manifest.gd")

func _init() -> void:
	super()
	var fails := 0
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return

	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var triggers := preload("res://formats/triggers.gd").new(install.path_join("world/triggers.pak"))

	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	s.sim.interior = Interior.new(world, statics, triggers)

	# Open something: set bit 1 on the chapel's parent trigger (the storey
	# select), and an arbitrary second trigger through the raw setter.
	var cell := Vector2i(3236, 2511)
	var parent: Dictionary = s.sim.interior.parent_for_cell(Vector2(cell))
	assert(not parent.is_empty(), "chapel parent must resolve")
	var t1: int = parent["trigger"]
	s.sim.interior.triggers.set_bits(t1, 2)
	var t2 := 0
	s.sim.interior.triggers.set_bits(t2, 0x20)
	var state1: int = s.sim.interior.triggers.state(t1)

	# Roundtrip.
	var snap: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	var s2 := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	s2.sim.interior = Interior.new(world, statics,
		preload("res://formats/triggers.gd").new(install.path_join("world/triggers.pak")))
	var reason := s2.restore(snap)
	expect(reason == "", "raw trigger session must restore: %s" % reason)
	expect(s2.sim.interior.triggers.state(t1) == state1,
		"chapel trigger state %d did not survive (got %d)"
			% [state1, s2.sim.interior.triggers.state(t1)])
	expect(s2.sim.interior.triggers.state(t2) == 0x20,
		"raw trigger state did not survive (got %d)"
			% s2.sim.interior.triggers.state(t2))
	# And an untouched trigger stays at its authored value in both.
	expect(s2.sim.interior.triggers.state(5) == s.sim.interior.triggers.state(5),
		"untouched trigger drifted")

	var before := s2.snapshot()
	var retained_actor := s2.registry.get_actor(s2.player_id)
	var retained_items := s2.items
	for invalid: Variant in [null, [], [0.5]]:
		var malformed := snap.duplicate(true)
		malformed["trigger_states"] = invalid
		expect(s2.restore(malformed) != "" and s2.snapshot() == before
			and s2.registry.get_actor(s2.player_id) == retained_actor and s2.items == retained_items,
			"invalid trigger payload refuses without replacing any live owner")
	var absent := snap.duplicate(true)
	absent.erase("trigger_states")
	expect(s2.restore(absent) != "" and s2.snapshot() == before,
		"missing raw trigger payload cannot silently retain unrelated live state")

	print("trigger_state_check\tOK\tt1=%d" % state1)
	finish(1 if fails > 0 else 0)
