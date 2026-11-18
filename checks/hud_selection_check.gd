extends "res://checks/check.gd"
## A live cooldown update must not replace the art the player is choosing.
func _init() -> void:
	super()
	allow_frames(1000)
	call_deferred("_run")

func _run() -> void:
	var panel := preload("res://view/hero_panel.gd").new()
	root.add_child(panel)
	var state := {"selected_art": 1071, "arts": [
		{"id": 1071, "name": "Attack", "level": 1, "remaining": 0.0, "cast_supported": true},
		{"id": 18, "name": "Irritation", "level": 1, "remaining": 3.0, "cast_supported": true}]}
	panel.open(2, state)
	expect(panel.arts.get_selected_items() == PackedInt32Array([0]), "opening selects the equipped art")
	panel.arts.select(1)
	state["arts"][1]["remaining"] = 2.5
	panel.refresh(state)
	expect(panel.arts.get_selected_items() == PackedInt32Array([1]), "cooldown refresh preserves the player's pending choice")
	panel.close()
	panel.open(2, state)
	expect(panel.arts.get_selected_items() == PackedInt32Array([0]), "reopening selects the current session art")
	panel.queue_free()
	finish()
