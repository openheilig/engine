extends "res://checks/check.gd"
## Source815970C null-record consumers, not actor admission or a lethal/RNG outcome.
const Loot := preload("res://world/loot_roll.gd")
const Reward := preload("res://world/kill_reward.gd")
const ModManifest := preload("res://formats/mod_manifest.gd")

class ObservedProducer extends Loot.Producer:
	var observed_boosts: Array[int] = []
	func quality(boost: int, chest_spawn := false) -> int:
		observed_boosts.append(boost)
		return super.quality(boost, chest_spawn)

func _init() -> void:
	super()
	var install: String = Sacred.find_install()
	assert(install != "")
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session != null and session.error.is_empty(), "supported session owns metadata bindings"):
		finish()
		return
	var directory: String = install.path_join("bin/type_npc_seraphim")
	session.quest_log.bind_runtime(session)
	var runtime := preload("res://world/dialogue.gd").new(directory, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime.bootstrap(Sacred.Startcode.new(directory)), runtime.last_error):
		finish()
		return
	session.dialogue_runtime = runtime
	var binding: String = session._bind_source_adapters()
	if not expect(binding == "", binding):
		finish()
		return
	var items: RefCounted = session._native_items
	var creatures: RefCounted = session._native_creatures
	var balance: RefCounted = session._native_balance
	if not expect(items.creature_row_of(1712) == 0,
			"the source fallback definition has a raw null creature link"):
		finish()
		return
	var beneficiary := {"level": 1, "query843": 0.0, "signed1258": 0,
		"flags179": 0, "effects33_5": [], "party_count": 0, "context_bytes": PackedByteArray()}
	var readers := {"balance": balance, "creatures": creatures, "items": items}
	var reward: Dictionary = Reward.calculate({"level": 1, "flags502": 0, "flags696": 0, "type": 1712},
		beneficiary, {"difficulty": 1}, readers)
	expect(not reward.has("error") and reward.get("amount", -1) == 0,
		"a null creature record awards no dummy-row experience")
	var linked_type: int = -1
	for type: int in creatures.ids():
		if type > 16 and items.creature_row_of(type) > 0 and creatures.exp_pair(type).x > 0:
			linked_type = type
			break
	if expect(linked_type > 0, "owned positive creature link is available"):
		var linked: Dictionary = Reward.calculate({"level": 1, "flags502": 0, "flags696": 0, "type": linked_type},
			beneficiary, {"difficulty": 1}, readers)
		expect(not linked.has("error") and linked.get("amount", 0) > 0,
			"a linked creature retains its experience award")
		_reward_difficulty_boundaries(install, items, balance, linked_type)
	var pools: Dictionary = Loot.read_native_pools(install, items)
	if not expect(not pools.has("error"), "qualified native candidate pools load"):
		finish()
		return
	var producer: ObservedProducer = ObservedProducer.new()
	producer.victim = {"type": 1712, "level": 1, "ref": 17, "flags20": 0,
		"flags502": 0, "flags696": 0, "is_hero": false,
		"position": Vector3i.ZERO, "support_layer": 0}
	producer.hero = {"type": session._hero_type_for_source(), "level": 1, "context_bytes": PackedByteArray()}
	producer.balance = balance
	producer.difficulty = 1
	producer.creature_class = 0
	producer.thresholds = balance.item_realization_tables(0)["rarity_thresholds"]
	producer.quality_weights = balance.item_quality_weights()["entries"]
	producer.readers = {"definition_metadata": session.native_definition_metadata,
		"items": items, "creatures": creatures, "weapons": session._native_weapons,
		"wpmod": session._native_wpmod, "balance": balance}
	producer.readers.merge(pools, true)
	producer.context = {}
	producer.random_draw = func() -> int: return 0
	producer.outer(0, 100, 0.0, 0)
	expect(producer.observed_boosts == [100],
		"the actual outer prefix cannot scale a null link using dummy CIF exp10")
	finish()

func _reward_difficulty_boundaries(install: String, items: RefCounted,
		balance: RefCounted, definition: int) -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(install.path_join("pak/creature.pak"))
	var offset: int = 256 + items.creature_row_of(definition) * 86 + 8
	var directory: String = "user://reward-difficulty-%d" % OS.get_process_id()
	assert(DirAccess.make_dir_recursive_absolute(directory) == OK)
	var path: String = directory.path_join("creature.pak")
	var beneficiary := {"level": 1, "query843": 0.0, "signed1258": -128,
		"flags179": 0, "effects33_5": [], "party_count": 0, "context_bytes": PackedByteArray()}
	# Complete original821369A agrees at24/53/64 bits on these integer boundaries.
	for row: Array in [[1, 55029, 80262, -128, false, 0], [2, 21863, 42574, -128, false, 0],
			[1, 7233, 11073, 0, true, 0], [2, 26193, 54104, 0, true, 0],
			[2, 35307, 132486, 0, false, 16]]:
		beneficiary["signed1258"] = row[3]
		var context := PackedByteArray()
		if row[4]:
			context.resize(20)
			context[19] = 5
		beneficiary["context_bytes"] = context
		beneficiary["flags179"] = 16 if row[5] > 0 else 0
		beneficiary["party_count"] = row[5]
		bytes.encode_u16(offset, row[1])
		bytes.encode_u16(offset + 2, 0)
		var file := FileAccess.open(path, FileAccess.WRITE)
		assert(file != null)
		file.store_buffer(bytes)
		file.close()
		var fixture := Sacred.Creatures.new(directory)
		var reward: Dictionary = Reward.calculate(
			{"level": 1, "flags502": 0, "flags696": 0, "type": definition},
			beneficiary, {"difficulty": row[0]},
			{"balance": balance, "creatures": fixture, "items": items})
		expect(not reward.has("error") and reward.get("amount", -1) == row[2],
			"reward bonus preserves source operand widths at difficulty%d" % row[0])
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
