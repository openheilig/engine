extends "res://checks/check.gd"
## Corpse FX share painter order but must not replace actor target rectangles.
func _init() -> void:
	super()
	var view := SectorView.new()
	var model := Node3D.new()
	var capture := preload("res://view/model_canvas.gd").new()
	var rect := Rect2i(16, 24, 35, 49)
	capture._pick_bounds = rect
	var floor := view._floor_view
	floor._actors[model.get_instance_id()] = {"model": model, "capture": capture,
		"phases": [Vector3i(3, -1, 0)], "cell": 100, "sequence": 1}
	floor._native_corpse_fx["actual-blood"] = {"phases": [Vector3i(3, -1, 1)],
		"cell": 100, "sequence": 2, "effect": {"type": 907}}
	floor._rebuild_actor_order()
	floor._actor_commands.assign(floor._actor_order)
	var boxes := view.actor_pick_boxes()
	expect(boxes == [{"model_id": model.get_instance_id(), "rect": rect}],
		"shared native FX must not truncate or fabricate the real actor picking surface")
	expect(is_same(boxes, view.actor_pick_boxes()), "HUD and cursor share the same published pick boxes")
	floor.remove_actor(model.get_instance_id())
	expect(view.actor_pick_boxes().is_empty(), "retirement immediately invalidates the pick snapshot")
	capture.free()
	model.free()
	view.free()
	finish()
