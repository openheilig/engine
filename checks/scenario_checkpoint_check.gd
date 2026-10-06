extends "res://checks/check.gd"
## Consumer protocol regression: a JSON reference must accept the same live
## typed/packed values without rounding a pose or coercing booleans to IDs.
## Only authored numeric data is written to private user scratch.

func _init() -> void:
	super()
	var cell: Array[float] = [10.5, 20.5]
	var live := {"shot_ms": 0, "at_ms": 17, "frame": 1,
		"completed_steps": 0, "image": "port-0.png",
		"state": {"player_id": 1, "player_cell": cell,
			"anim_clip_time": 0.10000000000000002,
			"trigger_states": PackedInt32Array([0, 3])}}
	var path := "user://scenario-checkpoint-check.json"
	var error := ScenarioCheckpoint.save_envelope(path, live)
	if not expect(error == "", "private checkpoint encoding must succeed"):
		finish(1)
		return
	var decoded: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if not expect(decoded is Dictionary, "checkpoint must decode to a JSON object"):
		finish(1)
		return
	expect(ScenarioCheckpoint.matches_json(live, decoded),
		"the persisted reference must preserve live pose precision and typed array values")
	var wrong: Dictionary = decoded.duplicate(true)
	wrong["state"]["player_id"] = true
	expect(not ScenarioCheckpoint.matches_json(live, wrong),
		"a boolean must not impersonate actor ID 1")
	wrong = decoded.duplicate(true)
	wrong.erase("state")
	expect(not ScenarioCheckpoint.matches_json(live, wrong),
		"a reference without state must be refused")
	wrong = decoded.duplicate(true)
	wrong["state"]["anim_clip_time"] = 0.1
	expect(not ScenarioCheckpoint.matches_json(live, wrong),
		"even a sub-epsilon pose change must be refused")
	expect(not ScenarioCheckpoint.matches_json(NAN, NAN),
		"two unset animation times must never compare equal")
	# Exercise the same JSON -> definition boundary as production startup,
	# including both integral JSON floats and authored integer arrays.
	var definition: Variant = JSON.parse_string('{"name":"authored-route","route":"authored","class":"authored-class","campaign":"","steps":[],"shots_ms":[0,2500,6000],"checkpoints":{"2500":{"require_click_goal":true},"6000":{"arrive":true}}}')
	if not expect(definition is Dictionary, "authored JSON route must decode"):
		finish(1)
		return
	expect(ScenarioCheckpoint.validate_scenario(definition) == "",
		"JSON-decoded checkpoint times must bind to their declared shots")
	definition["shots_ms"] = [0, 2500, 6000]
	expect(ScenarioCheckpoint.validate_scenario(definition) == "",
		"authored integer shot arrays must use the same numeric admission")
	var malformed: Dictionary = definition.duplicate(true)
	malformed["checkpoints"]["6250"] = {"arrive": true}
	expect(ScenarioCheckpoint.validate_scenario(malformed) != "",
		"an undeclared checkpoint time must still be refused")
	malformed = definition.duplicate(true)
	malformed["checkpoints"]["02500"] = {"arrive": true}
	expect(ScenarioCheckpoint.validate_scenario(malformed) != "",
		"a noncanonical checkpoint key must not evade live per-shot expectations")
	malformed = definition.duplicate(true)
	malformed["shots_ms"] = [0, 2500.25, 6000]
	expect(ScenarioCheckpoint.validate_scenario(malformed) != "",
		"a fractional shot must not be truncated into a declared checkpoint")
	malformed = definition.duplicate(true)
	malformed["shots_ms"] = [false, 2500, 6000]
	expect(ScenarioCheckpoint.validate_scenario(malformed) != "",
		"a boolean shot must not be coerced into time zero")
	var metadata := {
		"identity": {"engine_root": "/authored/engine", "install_root": "/authored/install",
			"profile": {"schema": 1, "policy": "whole-file-data-v1",
				"sha256": "a".repeat(64), "packages": []},
			"class": "authored-class", "campaign": "", "template": "authored.ptx"},
		"scenario": "authored", "route": "authored", "steps": [],
		"shots_ms": [0], "freeze_anim": null}
	var envelope := metadata.duplicate(true)
	envelope.merge({"schema": 2, "run_id": "authored-reference", "complete": true,
		"captures": [live]})
	var reference: Variant = JSON.parse_string(JSON.stringify(envelope, "", true, true))
	expect(ScenarioCheckpoint.reference_error(reference, metadata) == "",
		"a complete JSON reference must admit its explicit nullable freeze identity")
	var missing_freeze: Dictionary = reference.duplicate(true)
	missing_freeze.erase("freeze_anim")
	missing_freeze["unrelated"] = null
	expect(ScenarioCheckpoint.reference_error(missing_freeze, metadata) != "",
		"an unrelated field must not substitute for omitted nullable freeze_anim")
	finish()
