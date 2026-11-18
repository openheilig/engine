extends RefCounted
## Opt-in, synchronous post-draw observation. Never schedules draws or changes
## camera, admission, readiness, target sizes or viewport dependencies.
## Call after frame_post_draw; Images stay private to the caller's capture path.

static func capture(floor_view: Node3D) -> Dictionary:
	var camera: Camera3D = floor_view._camera
	var consumer: Viewport = camera.get_viewport()
	var target: SubViewport = floor_view._target
	var result := {
		"frame": Engine.get_process_frames(),
		"drawn_frames": Engine.get_frames_drawn(),
		"consumer": _viewport(consumer),
		"consumer_image": consumer.get_texture().get_image(),
		"revision": floor_view._revision, "epoch": floor_view._epoch,
		"admission_revision": floor_view._admission_revision,
		"settled": floor_view.is_settled(),
		"displayed": _generation(floor_view._displayed),
		"building": _generation(floor_view._build),
		"rendered": _generation(floor_view._rendered),
		"retired": [], "models": [],
		"camera_transform": camera.get_camera_transform(),
		"camera_projection": camera.get_camera_projection(),
	}
	for generation: RefCounted in floor_view._retired:
		result["retired"].append(_generation(generation))
	if is_instance_valid(target):
		result["floor"] = _viewport(target)
		result["floor_image"] = target.get_texture().get_image()
		var bound: Texture2D = floor_view._display_material.get_shader_parameter(&"image")
		result["display_texture_rid"] = bound.get_rid().get_id() if bound != null else 0
		result["display_visible"] = floor_view._plane.is_visible_in_tree()
		result["canvas_position"] = floor_view._canvas.position
	for id: int in floor_view._actors:
		var actor: Dictionary = floor_view._actors[id]
		var model_capture: Variant = actor["capture"]
		if not is_instance_valid(model_capture) or not is_instance_valid(model_capture._viewport):
			continue
		var viewport: SubViewport = model_capture._viewport
		var bound: Texture2D = actor["material"].get_shader_parameter(&"image")
		var entry := {"actor_id": id, "rect": actor["rect"],
			"viewport": _viewport(viewport),
			"requested_parent_rid": model_capture._requested_render_parent.get_id(),
			"material_texture_rid": bound.get_rid().get_id() if bound != null else 0,
			"phases": actor["phases"].duplicate()}
		if actor["rect"].has_area():
			entry["image"] = viewport.get_texture().get_image()
		result["models"].append(entry)
	return result

static func _viewport(viewport: Viewport) -> Dictionary:
	var result := {"node_id": viewport.get_instance_id(),
		"viewport_rid": viewport.get_viewport_rid().get_id(),
		"texture_rid": viewport.get_texture().get_rid().get_id(),
		"size": viewport.get_visible_rect().size,
		"world_2d_canvas_rid": viewport.find_world_2d().get_canvas().get_id()}
	if viewport is SubViewport:
		result["update_mode"] = viewport.render_target_update_mode
		result["clear_mode"] = viewport.render_target_clear_mode
		result["own_world_3d"] = viewport.own_world_3d
	return result

static func _generation(generation: RefCounted) -> Dictionary:
	if generation == null:
		return {}
	return {"id": generation.get_instance_id(), "root_rid": generation.root.get_id(),
		"revision": generation.revision, "epoch": generation.epoch,
		"ready": generation.ready, "items": generation.items.size(),
		"size": generation.size, "anchor": generation.anchor,
		"viewport_rid": generation.viewport.get_id(),
		"admission_revision": generation.admission_revision}
