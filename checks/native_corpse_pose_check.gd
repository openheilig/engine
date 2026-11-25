extends "res://checks/check.gd"
## Corpse geometry belongs to the actual placed body, not an optional shadow.
## Covers the outdoor/projected branch that failed the ordinary robber death.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var items := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	items.bind_creatures(creatures)
	var models := Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	var textures := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var actor := PlayerView.new(models, "THIEF2_MAL.GRN", textures)
	assert(actor.node != null)
	root.add_child(actor.node)
	actor.configure_actor(313, items, creatures)
	var raw := Vector2i(173688, 134781)
	actor.update_native_actor(raw, actor.initial_shadow_heading,
		0.0, 0, false, 2, false, false)
	var model: ModelView = actor.node
	expect(Vector2(model.position.x, model.position.y) == Vector2(34799.4765625, -137951.53125),
		"placed figure projects its original native XY without losing an integer world unit")
	assert(actor.shadow_branch == PlayerView.NativeActorShadow.Branch.PROJECTED)
	assert(model.blob_shadow() == null)
	var outdoor := model.native_corpse_pose(20)
	assert(outdoor.get("ok", false) and outdoor.get("present", false),
		"actual outdoor head pose depends on a nonexistent SHADOWDOT owner")
	var surface := model.native_corpse_surface()
	assert(surface.get("ok", false), "actual outdoor body vertices depend on a nonexistent shadow")
	# Destroying/recreating the optional draw branch cannot change body pose.
	actor.update_native_actor(raw, actor.initial_shadow_heading,
		0.0, 0, false, 0, false, false)
	assert(model.blob_shadow() != null)
	var blob := model.native_corpse_pose(20)
	assert(blob["transform"] == outdoor["transform"] and blob["orientation"] == outdoor["orientation"],
		"shadow branch selection changed the actual corpse bone")
	actor.disable_blob_shadow()
	var detached := model.native_corpse_pose(20)
	assert(detached["transform"] == outdoor["transform"] and detached["orientation"] == outdoor["orientation"],
		"shadow destruction removed the actual corpse projection binding")
	# Splitting each stored contribution across both four-slot lanes must leave
	# the actual CPU corpse surface unchanged; a four-slot stride loses half.
	var before_wide: PackedVector3Array = model.native_corpse_surface()["positions"]
	var original_bones: PackedInt32Array = model._corpse_bind_bones
	var original_weights: PackedFloat32Array = model._corpse_bind_weights
	var wide_bones := PackedInt32Array()
	var wide_weights := PackedFloat32Array()
	for vertex in before_wide.size():
		for slot in 8:
			wide_bones.append(original_bones[vertex * 4 + slot % 4])
			wide_weights.append(original_weights[vertex * 4 + slot % 4] * 0.5)
	model._corpse_bind_bones = wide_bones
	model._corpse_bind_weights = wide_weights
	var after_wide: PackedVector3Array = model.native_corpse_surface()["positions"]
	var surface_error := 0.0
	for vertex in before_wide.size():
		surface_error = maxf(surface_error, before_wide[vertex].distance_to(after_wide[vertex]))
	expect(surface_error < 0.0001, "eight-slot corpse skinning lost a stored influence")
	model._corpse_bind_bones = original_bones
	model._corpse_bind_weights = original_weights
	# Native zero-SS affects geometry but retains the separate rotation lane.
	var controlled := model.native_corpse_part(0, true)
	assert(controlled.get("present", false))
	var severed := model.native_corpse_pose(20)
	assert((severed["transform"] as Transform3D).basis.determinant() == 0.0,
		"actual named head did not receive the source zero-SS control")
	assert(severed["orientation"] == outdoor["orientation"],
		"zero-SS destroyed the independently composed native rotation lane")
	model.free()
	print("native_corpse_pose_check\tOK\tplaced body survives optional shadow lifecycle and zero-SS")
	finish()
