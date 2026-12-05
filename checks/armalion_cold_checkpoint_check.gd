extends "res://checks/check.gd"

const Source := preload("res://formats/armalion_source.gd")
const Checkpoint := preload("res://world/armalion_checkpoint.gd")


func _init() -> void:
	super()
	var args := OS.get_cmdline_user_args()
	if not expect(args.size() == 3 and args[0] in ["write", "read"], "pass mode, owned original source and checkpoint directory"):
		finish(); return
	var source := Source.new(args[1])
	if not expect(source.error.is_empty(), source.error):
		finish(); return
	var path := args[2].path_join("checkpoint.json")
	var expected := args[2].path_join("continued.json")
	if source.build == "2001-09-20":
		_september(source, args[0], path, expected)
		finish()
		return
	if args[0] == "write":
		var session := GameSession.new()
		session.registry = ActorRegistry.new()
		session.items = ItemInstances.new()
		if not expect(session.run_armalion_december_character(source, 2)["ok"], "original Warrior selected"):
			finish(); return
		session.update_armalion_december_sector_window(Vector2i(64, 97))
		var born := session.run_armalion_sector_hook(source, Vector2i(51, 34))
		if not expect(born["ok"] and born["born"] == PackedInt64Array([2]), "real authored wildlife in the saved registry"):
			finish(); return
		session._armalion_triggers.replace_state(166, 3)
		if not expect(session.request_armalion_move(Movement.cell_center(Vector2i(4128, 6243)), 2),
				"submit the original Warrior run beyond its native stop radius"):
			finish(); return
		for _i in 9: session.tick_armalion_move(1.0 / 60.0)
		expect(session._armalion_distance > 0.0 and not session._armalion_route.is_empty(), "save during a live blend and curve")
		var written := SaveStore.save(path, Checkpoint.capture(session))
		expect(written.is_empty(), "write checkpoint atomically: " + written)
		for _i in 110: session.tick_armalion_move(1.0 / 60.0)
		written = SaveStore.save(expected, Checkpoint.capture(session))
		expect(written.is_empty(), "capture the uninterrupted comparison: " + written)
	else:
		var data := SaveStore.load(path, Checkpoint.SCHEMA)
		var restored := Checkpoint.restore(source, data)
		if not expect(restored.has("session"), str(restored.get("error", "open the checkpoint in a fresh process"))):
			finish(); return
		var session: GameSession = restored["session"]
		var legacy := data.duplicate()
		legacy["calendar_seconds"] = session.armalion_clock_seconds
		var old := Checkpoint.restore(source, legacy)
		expect(old.has("session") and old["session"].armalion_clock_seconds == session.armalion_clock_seconds,
			"existing numeric calendar fields remain readable")
		legacy["calendar_seconds"] = "not-a-clock"
		expect(Checkpoint.restore(source, legacy).has("error"), "malformed exact clocks refuse")
		var hero := session.registry.get_actor(session.player_id)
		expect(hero.native_type == 2 and session.registry.get_actor(2).native_type == 59
			and session.native_source_context["armalion_lookup"] == {517: 2}
			and session._armalion_triggers.state(166) == 3 and session.items.count() == 20
			and hero.native_motion.queued_entry() >= 0,
			"cold load retains original class, separate bag copies, actor reference, trigger and mid-blend state")
		for _i in 110: session.tick_armalion_move(1.0 / 60.0)
		var actual := Checkpoint.capture(session)
		var exact := JSON.stringify(actual, "\t", true, true) == FileAccess.get_file_as_string(expected)
		if not exact: SaveStore.save(args[2].path_join("resumed.json"), actual)
		expect(hero.native_runtime["occupancy_cell"] == Vector2i(4128, 6242) and exact,
			"cold position %s and serialized state must equal uninterrupted travel" % hero.native_runtime["occupancy_cell"])
		var wrong := data.duplicate(true)
		wrong["content_identity"] = "another image"
		expect(not Checkpoint.restore(source, wrong).has("session"), "a different source identity cannot load")
		wrong = data.duplicate(true)
		wrong["items"][0]["owner_id"] = 90
		expect(not Checkpoint.restore(source, wrong).has("session"), "an orphaned starter weapon cannot load")
		wrong = data.duplicate(true)
		var native: Array = bytes_to_var(wrong["native_world"].hex_decode())
		native[1][4] += 3.0
		wrong["native_world"] = var_to_bytes(native).hex_encode()
		expect(not Checkpoint.restore(source, wrong).has("session"), "a route distance that no longer owns the position cannot load")
	finish()


func _september(source: Source, mode: String, path: String, expected: String) -> void:
	var session: GameSession
	var heard: Array[String] = []
	var speech_tile := Vector2i(4045, 6226)
	var approach := Vector2i(4046, 6226)
	if mode == "write":
		session = GameSession.new()
		session.registry = ActorRegistry.new()
		session.items = ItemInstances.new()
		if not expect(session.run_armalion_september_character(source, 8, 1)["ok"], "original September Druid selected"):
			return
		var hero := session.registry.get_actor(session.player_id)
		var start := Movement.cell_center(approach)
		hero.native_movement.bind_native_position(start, hero.facing)
		hero.cell = Movement.world_to_cell(start)
		session._stamp_native_cell(hero)
		if not expect(session.request_armalion_move(Movement.cell_center(speech_tile), 1), "approach original speech tile"):
			return
		for _i in 110: session.tick_armalion_move(1.0 / 60.0)
		if not expect(session._armalion_triggers.state(134) == 1
				and session.request_armalion_move(Movement.cell_center(approach), 1), "work from the actual spent speech trigger"):
			return
		for _i in 9: session.tick_armalion_move(1.0 / 60.0)
		expect(session._armalion_distance > 0.0 and not session._armalion_route.is_empty(),
			"preserve an unfinished original September route")
		expect(SaveStore.save(path, Checkpoint.capture(session)).is_empty(), "write September checkpoint atomically")
	else:
		var restored := Checkpoint.restore(source, SaveStore.load(path, Checkpoint.SCHEMA))
		if not expect(restored.has("session"), str(restored.get("error", "open September checkpoint in a fresh process"))):
			return
		session = restored["session"]
		expect(session.registry.count() == 31 and session.registry.get_actor(4).support_ref == 189575
			and session.items.instance(1).slot == 9 and session._armalion_triggers.state(134) == 1
			and session.native_source_context["armalion_facing_rng_state"] == 752224798,
			"cold restore keeps original roster, raised NPCs, left-hand staff, CRT state and spent trigger")
		var other := Source.new(source_path_for_variant(source))
		expect(not other.content_identity.is_empty() and other.content_identity != source.content_identity \
			and not Checkpoint.restore(other, SaveStore.load(path, Checkpoint.SCHEMA)).has("session"),
			"owned but different September executable cannot load the checkpoint")
	session.armalion_speech_requested.connect(func(stream: AudioStreamMP3) -> void: heard.append(stream.resource_name))
	for _i in 110: session.tick_armalion_move(1.0 / 60.0)
	if not expect(session.registry.get_actor(session.player_id).native_runtime["occupancy_cell"] == approach
			and session.request_armalion_move(Movement.cell_center(speech_tile), 1), "continue the stored route and reenter"):
		return
	for _i in 110: session.tick_armalion_move(1.0 / 60.0)
	expect(heard.is_empty(), "cold and warm reentry cannot replay a spent speech")
	var actual := Checkpoint.capture(session)
	if mode == "write":
		expect(SaveStore.save(expected, actual).is_empty(), "capture the uninterrupted September result")
	else:
		expect(JSON.stringify(actual, "\t", true, true) == FileAccess.get_file_as_string(expected),
			"cold continuation matches uninterrupted September state byte for byte")
		_september_talk_resume(source, session, heard)


func source_path_for_variant(source: Source) -> String:
	var directory := OS.get_cmdline_user_args()[1].get_base_dir()
	return directory.path_join("armalion_us.exe" if source.variant == "de" else "armalion_de.exe")


func _september_talk_resume(source: Source, session: GameSession, heard: Array[String]) -> void:
	var hero := session.registry.get_actor(session.player_id)
	var actor := session.registry.get_actor(18)
	var start := Movement.cell_center(Vector2i(4052, 6237))
	hero.native_movement.bind_native_position(start, hero.facing)
	hero.cell = Movement.world_to_cell(start)
	session._stamp_native_cell(hero)
	if not expect(session.request_armalion_talk(18) and hero.native_target_id == 18,
			"an out-of-range actor owns a continuing speech approach"):
		return
	for _i in 9: session.tick_armalion_move(1.0 / 60.0)
	var snap := JSON.parse_string(JSON.stringify(Checkpoint.capture(session), "", true, true)) as Dictionary
	var loaded := Checkpoint.restore(source, snap)
	if not expect(loaded.has("session"), str(loaded.get("error", "restore pending talk"))): return
	var cold: GameSession = loaded["session"]
	var voice: Array[String] = []
	cold.armalion_speech_requested.connect(func(stream: AudioStreamMP3) -> void: voice.append(stream.resource_name))
	for _i in 120:
		session.tick_armalion_move(1.0 / 60.0)
		cold.tick_armalion_move(1.0 / 60.0)
	expect(voice == heard and voice.size() == 1 and voice[0].ends_with("INHABITANTS_01_1.MP3")
		and hero.native_target_id == 0 and session._armalion_close_for_talk(hero, actor)
		and Checkpoint.capture(session) == Checkpoint.capture(cold),
		"an in-flight cold talk follows the same actor, produces one original line and retains exact occupancy")
