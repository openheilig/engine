extends "res://checks/check.gd"
const Ambient := preload("res://world/ambient_state.gd")

func _init() -> void:
	super()
	var actor_rows: Array = [{"id": 2, "native_type": 516, "flags": 0,
		"cell_x": 3236.5, "cell_y": 2570.5}]
	var source := Ambient.new()
	source.hero_set_counts.resize(100)
	source.actors.append({"actor_id": 2, "type": 516, "level": 1,
		"facing_degrees": 360, "membership": 0, "alert": 100,
		"source_flags": 0, "source_class": 6, "script_word": 0x8000,
		"flags500": 0x1000040, "personal_flags512": 0x20,
		"state252": 0, "state336": 0, "life1232": 5})
	source.sectors[Vector2i(50, 40)] = {"region": 1,
		"environment_timestamp_ms": 1000, "timestamp_ms": 1000,
		"retained": [2], "spawn_count_percent": 50,
		"spawn_level_low": 1, "spawn_level_high": 4}
	var valid := source.snapshot()
	expect(Ambient.validate(valid, actor_rows) == "", "dormant actor is retained by its actual sector")
	var disk: Variant = JSON.parse_string(JSON.stringify(valid))
	expect(Ambient.validate(disk, JSON.parse_string(JSON.stringify(actor_rows))) == "",
		"integral JSON representation retains the same spatial ownership")
	var wrong := valid.duplicate(true)
	wrong["sectors"][0]["sector"] = [51, 40]
	expect(Ambient.validate(wrong, actor_rows) != "",
		"foreign sector cannot revive a dormant body at its original location")
	var active_rows := actor_rows.duplicate(true)
	active_rows[0]["flags"] = ActorState.FLAG_ALIVE
	var duplicated := valid.duplicate(true)
	var extra: Dictionary = duplicated["sectors"][0].duplicate(true)
	extra["sector"] = [51, 40]
	duplicated["sectors"].append(extra)
	expect(Ambient.validate(duplicated, active_rows) != "",
		"one actor cannot belong to two cache owners even while active")
	var malformed_rows := actor_rows.duplicate(true)
	malformed_rows[0]["cell_x"] = true
	expect(Ambient.validate(valid, malformed_rows) != "",
		"boolean position cannot bypass dormant ownership validation")
	var deer := valid.duplicate(true)
	deer["actors"][0]["type"] = 530
	deer["actors"][0]["flags500"] = 0x40
	var deer_rows := actor_rows.duplicate(true)
	deer_rows[0]["native_type"] = 530
	expect(Ambient.validate(JSON.parse_string(JSON.stringify(deer)), deer_rows) == "",
		"ordinary class6 deer retains its real registry and dormant sector ownership")
	for mutation: int in [0, 65536]:
		var invalid_deer := deer.duplicate(true)
		invalid_deer["actors"][0]["type"] = mutation
		expect(Ambient.validate(invalid_deer, deer_rows) != "",
			"species admission still refuses absent/out-of-range source definitions")
	var wrong_class := deer.duplicate(true)
	wrong_class["actors"][0]["source_class"] = 1
	expect(Ambient.validate(wrong_class, deer_rows) != "",
		"ordinary animal continuation cannot claim a hero source class")
	finish()
