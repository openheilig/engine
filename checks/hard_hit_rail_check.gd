extends "res://checks/check.gd"

const DOOR := Vector2i(3419, 2565)
const CHAPEL_PARENT := 758529
const CHAPEL_CHILD := 758530

class BlockerControl extends Interior:
	var blocker := false
	var cell_reads := 0
	var select_distinct_chapel_grid := false

	func support_region(substate_id: int) -> Dictionary:
		# Only redirect grid identity; the selected record is real mounted Gold.
		return super.support_region(CHAPEL_CHILD if select_distinct_chapel_grid and substate_id == CHAPEL_PARENT else substate_id)

	func cell_data(cell: Vector2i, substate_id: int = 0) -> PackedByteArray:
		cell_reads += 1
		var data := super.cell_data(cell, substate_id)
		# Gold's mounted fixture has no bit8 on this record; flip only the
		# returned copy to exercise the runtime blocker without asset writes.
		if blocker and cell == DOOR and data.size() == Sacred.CELL:
			data[30] |= 8
		return data

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(not install.is_empty() and Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var triggers := Interior.Triggers.new(install.path_join("world/triggers.pak"))
	var terrain := BlockerControl.new(Sacred.World.new(install.path_join("world")),
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))), triggers)

	# The real terrain here admits the entire nonflat rail, including class2.
	var start := Vector3(18448.03125, 171730.015625, 32.0)
	var rail: Dictionary = terrain.hard_hit_rail(start, Vector3(3, 0, 4))
	var samples: Array = rail["samples"]
	if expect(samples.size() == 25 and rail["extent"] == 1000, "25 accepts cap range at 1000"):
		expect(samples[0] == {"center": start, "direction": Vector3(0.6, 0, 0), "raw": Vector2i(184636, 145085)}, "first event104 preserves release center and truncates raw projection")
		expect(samples[1] == {"center": Vector3(18472.03125, 171730.015625, 32), "direction": Vector3(0.6, 0, 0), "raw": Vector2i(184662, 145059)}, "second event uses 3D normalization before clearing Z")
		expect(samples[24] == {"center": Vector3(19024.03125, 171730.015625, 32), "direction": Vector3(0.6, 0, 0), "raw": Vector2i(185254, 144467)}, "25th event is the last accepted center, not the extent endpoint")
		print("hard_hit_rail cap: first=", samples[0], " second=", samples[1], " last=", samples[24], " extent=", rail["extent"])

	var overflow_rail := terrain.hard_hit_rail(start, Vector3(1e20, 0, 0))
	var stationary_sample := {"center": start, "direction": Vector3.ZERO, "raw": Vector2i(184636, 145085)}
	expect(overflow_rail["samples"].size() == 25 and overflow_rail["extent"] == 1000.0,
		"finite aim with a float32 length overflow still admits 25 probes")
	for sample: Dictionary in overflow_rail["samples"]:
		expect(sample == stationary_sample, "overflowing length normalizes finite aim to zero without changing the center or raw probe")
	print("hard_hit_rail finite aim overflow: sample=", stationary_sample, " count=", overflow_rail["samples"].size(), " extent=", overflow_rail["extent"])

	var edge := Vector3(18290.546875, 171542.75, 32)
	var edge_rail: Dictionary = terrain.hard_hit_rail(edge, Vector3.ZERO)
	var edge_samples: Array = edge_rail["samples"]
	if expect(edge_samples.size() == 25, "native projection lands across the mounted class1 boundary"):
		expect(edge_samples[0] == {"center": edge, "direction": Vector3.ZERO, "raw": Vector2i(184288, 145074)}, "camera Y coefficient must differ from the lattice coefficient")
		print("hard_hit_rail projection edge: ", edge_samples[0])

	var before := terrain.cell_reads
	for fixture: Array in [
		[Vector3(start.x, start.y, INF), Vector3.ZERO],
		[Vector3(NAN, start.y, start.z), Vector3.ZERO],
		[start, Vector3(0, 0, INF)],
		[start, Vector3(NAN, 1, 0)],
		[Vector3(4.0e9, start.y, 0), Vector3.ZERO],
		[Vector3(-4.0e9, start.y, 0), Vector3.ZERO],
		[Vector3(3.0e38, start.y, 0), Vector3.ZERO],
	]:
		var rejected: Dictionary = terrain.hard_hit_rail(fixture[0], fixture[1])
		expect(rejected["extent"] == 0 and rejected["samples"].is_empty() and terrain.cell_reads == before,
			"nonfinite/overflowing geometry %s must stop before any world lookup" % [fixture])

	var closed := Vector2i(3433, 2703)
	var class_two := Vector2i(3433, 2688)
	var approach := Vector3(18300.345703125, 171542.75, 32)
	expect(terrain.cell_data(closed).slice(30) == PackedByteArray([0, 193]), "mounted class1 rejection byte")
	expect(terrain.cell_data(class_two).slice(30) == PackedByteArray([0, 178]), "mounted class2 exception byte")
	expect(terrain.cell_data(DOOR).slice(30) == PackedByteArray([7, 217]) and terrain.parent_for_cell(DOOR).get("id", 0) == 812655, "mounted attr30 bit4 + parent chain fixture")
	var cutoff: Dictionary = terrain.hard_hit_rail(approach, Vector3.LEFT)
	expect(cutoff["extent"] == 40 and cutoff["samples"].size() == 1, "class1 stops the rail after one accepted world cell")
	print("hard_hit_rail cutoff: ", cutoff)

	var class_two_origin := Vector3(18648.28125, 171115.109375, 0)
	var door_origin := Vector3(21376.6875, 167285.828125, 0)
	expect(terrain.hard_hit_rail(door_origin, Vector3.ZERO)["extent"] == 1000, "authored bit4 without a coordinate record does not veto an open supported cell")
	terrain.blocker = true
	expect(terrain.hard_hit_rail(door_origin, Vector3.ZERO)["extent"] == 0, "bit8 rejects the otherwise-open world record")
	terrain.blocker = false
	var gate := triggers.create_script_trigger("hard_hit_rail_control", 0x81, 2)
	expect(triggers.patch_script_trigger("hard_hit_rail_control", [Vector3i(DOOR.x, DOOR.y, 0), Vector3i(closed.x, closed.y, 1), Vector3i(class_two.x, class_two.y, 0)]), "live coordinate patches must bind to real mounted cells")
	expect(terrain.hard_hit_rail(door_origin, Vector3.ZERO)["extent"] == 0, "state 2 denies through the mounted bit4 override")
	expect(terrain.hard_hit_rail(class_two_origin, Vector3.ZERO)["extent"] == 1000, "class2 admits even after the trigger predicate denies")
	terrain.blocker = true
	expect(triggers.replace_state(gate, 3), "update the live raw trigger word")
	expect(terrain.hard_hit_rail(door_origin, Vector3.ZERO)["extent"] == 1000, "state 3 overrides bit8 through bit zero")
	expect(terrain.hard_hit_rail(approach, Vector3.LEFT)["extent"] > 40, "layer 1 shares the layer 0 coordinate key and bit4 is applied to the live class1 cell")
	print("hard_hit_rail trigger: cells=", [DOOR, closed, class_two], " states=2/3 id=", gate)
	_check_trigger_record(terrain, triggers)
	finish()

func _check_trigger_record(terrain: BlockerControl, triggers: Interior.Triggers) -> void:
	var wall := Vector2i(3242, 2509)
	var origin := Vector3(18347.90625, 160773.28125, 0)
	expect(terrain.parent_for_cell(wall).get("id", 0) == CHAPEL_PARENT, "the native chain selects the chapel parent")
	expect(terrain.support_region(CHAPEL_PARENT).get("size") == Vector2i.ZERO
		and terrain.cell_data(wall, CHAPEL_PARENT).slice(30) == PackedByteArray([3, 209]),
		"the real chapel parent aliases the base class1 cell")
	expect(terrain.support_region(CHAPEL_CHILD).get("size") == Vector2i(34, 30)
		and terrain.cell_data(wall, CHAPEL_CHILD).slice(30) == PackedByteArray([0, 209]),
		"the distinct mounted chapel grid has an unmarked class1 record")
	var gate := triggers.create_script_trigger("hard_hit_base_record", 0x81, 3)
	expect(triggers.patch_script_trigger("hard_hit_base_record", [Vector3i(wall.x, wall.y, 0)])
		and triggers.script_trigger_at(wall, 0) == gate, "register a base-only patch on the mounted wall")
	expect(terrain.hard_hit_rail(origin, Vector3.ZERO)["extent"] == 1000, "an open coordinate trigger admits the aliased base record")
	terrain.select_distinct_chapel_grid = true
	expect(terrain.hard_hit_rail(origin, Vector3.ZERO)["extent"] == 0, "an open base trigger cannot admit the distinct unmarked wall")
	print("hard_hit_rail trigger record: cell=", wall, " base alias=", CHAPEL_PARENT, " controlled distinct grid=", CHAPEL_CHILD)
