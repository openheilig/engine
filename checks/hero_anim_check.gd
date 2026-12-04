extends "res://checks/check.gd"
## Gameplay poses sample authored native controls, including two distinct clocks.
## Explicit play_clip/freeze remains the independent diagnostic sampling route.
const Main := preload("res://main.gd")
const Common := preload("res://formats/common.gd")
const SAMPLES := 12

func _init() -> void:
	super()
	allow_frames(60000)
	_exercise.call_deferred()

func _exercise() -> void:
	var pak := Sacred.Pak.new(Sacred.find_install().path_join("pak/models.pak"))
	expect(pak.is_open(), "models.pak did not open")
	if not pak.is_open():
		finish()
		return
	var models := Sacred.Models.new(pak)
	var root := Node3D.new()
	get_root().add_child(root)
	var animated := 0
	for tree in Main.CampaignStart.MODELS:
		var name: String = Main.CampaignStart.MODELS[tree]
		var pv := PlayerView.new(models, name)
		expect(pv.node != null, "%s authored body must build" % name)
		if pv.node == null:
			continue
		root.add_child(pv.node)
		var motion := ActorMotion.new()
		var reason := motion.configure(models, pv.model_index, 0, 2, 1.25, 1.0)
		expect(reason.is_empty(), "%s native IDLE must configure: %s" % [name, reason])
		if not reason.is_empty():
			continue
		expect(pv.apply_native_motion(models, motion), "%s native IDLE must render" % name)
		var mv := pv.node as ModelView
		var initial := _poses(mv)
		var changed := false
		for i in SAMPLES:
			motion.step(0, false, mv.anim_length / (SAMPLES * motion.active_rate), 125, 1.0, 2)
			expect(pv.apply_native_motion(models, motion), "%s retained IDLE must sample" % name)
			changed = changed or _different(initial, _poses(mv))
		expect(changed, "%s authored IDLE must change pose across its own clock" % name)
		animated += 1
		print("hero_native_idle\tbody=%s\tclip=%d\tlength=%.6f" % [name, motion.active_entry(), mv.anim_length])
	_check_dual(models, root)
	await _check_affine_native(models, root)
	root.free()
	print("hero_anim_check\tbodies=%d" % animated)
	finish(0)

func _check_dual(models: Sacred.Models, root: Node3D) -> void:
	var pv := PlayerView.new(models, "SERAPHIM.GRN")
	root.add_child(pv.node)
	var mv := pv.node as ModelView
	var control := ActorMotion.new()
	expect(control.configure(models, pv.model_index, 1, 2, 1.25, 1.0).is_empty(), "armed Seraphim native metadata configures")
	control.advance(0.37)
	control.step(1, true, 0.0, 132, 1.0, 2)
	var prior_local := control.active_local()
	control.advance(control.blend_duration * 0.4)
	expect(control.active_entry() != control.queued_entry() and control.active_local() != control.queued_local(),
		"dual witness must contain distinct IDLE/RUN content and local phases")
	expect(pv.apply_native_motion(models, control), "dual native controls must bind")
	expect(mv.anim_time() == prior_local,
		"native context advance renders the previous evaluated phase, not the new clock")
	var dual := _poses(mv)
	var active := ModelView.new()
	var secondary := ModelView.new()
	expect(active.setup(models, pv.model_index, false) and secondary.setup(models, pv.model_index, false), "independent endpoint rigs build")
	root.add_child(active)
	root.add_child(secondary)
	active.play_clip(models, control.sample_active_entry())
	active.freeze_anim(control.sample_active_time)
	secondary.play_clip(models, control.sample_queued_entry())
	secondary.freeze_anim(control.sample_queued_time)
	expect(_different(dual, _poses(active)) and _different(dual, _poses(secondary)),
		"a mid-blend pose must differ from BOTH independently sampled endpoints")
	var skel := mv.get_node("Skeleton") as Skeleton3D
	var askel := active.get_node("Skeleton") as Skeleton3D
	var bskel := secondary.get_node("Skeleton") as Skeleton3D
	for bone in skel.get_bone_count():
		if skel.get_bone_parent(bone) < 0:
			continue
		var position := askel.get_bone_pose_position(bone).lerp(bskel.get_bone_pose_position(bone), control.sample_weight)
		var rotation := askel.get_bone_pose_rotation(bone).slerp(bskel.get_bone_pose_rotation(bone), control.sample_weight)
		expect(skel.get_bone_pose_position(bone).distance_to(position) < 0.0001
			and skel.get_bone_pose_rotation(bone).angle_to(rotation) < 0.001,
			"dual pose must blend real TRS samplers at each control's distinct time")
	var retained := control.snapshot()
	expect(pv.apply_native_motion(models, control) and control.snapshot() == retained and not _different(dual, _poses(mv)),
		"rendering repeated retained controls must not advance/restart simulation phase")
	mv.freeze_anim(0.2)
	expect(mv.anim_frozen and not mv.is_playing() and is_equal_approx(mv.anim_time(), 0.2),
		"native manual controls preserve explicit freeze and observation contracts")
	pv.apply_native_motion(models, control)
	expect(not mv.anim_frozen and mv.is_playing(), "new authoritative application resumes manual native state")
	control.step(2, true, 0.0, 132, 1.0, 1)
	expect(control.active == 28 and control.queued == 0, "actual direct continuation selects authored WALK immediately")
	var previously_sampled := pv.action
	expect(pv.apply_native_motion(models, control) and pv.action == previously_sampled,
		"a command replacement retains the composed pose until native evaluation")
	control.advance(0.0)
	expect(pv.apply_native_motion(models, control) and pv.action == "WALK", "rendered WALK follows native control, not displacement")
	# Native IDLE aliases share one entry but remain independent controls/phases.
	var aliases := retained.duplicate(true)
	aliases["active"] = 1
	aliases["queued"] = 2
	aliases["active_time"] = Common.float64_hex(0.1)
	aliases["queued_time"] = Common.float64_hex(0.7)
	aliases["sample_active"] = 1
	aliases["sample_queued"] = 2
	aliases["sample_active_time"] = Common.float64_hex(0.1)
	aliases["sample_queued_time"] = Common.float64_hex(0.7)
	aliases["sample_weight"] = Common.float64_hex(0.5)
	aliases["queued_rate"] = aliases["active_rate"]
	aliases["blend_duration"] = Common.float64_hex(0.125)
	aliases["blend_left"] = Common.float64_hex(0.0625)
	expect(control.restore(aliases).is_empty(), "real native alias metadata validates")
	expect(control.active_entry() == control.queued_entry() and pv.apply_native_motion(models, control),
		"same-entry aliases must retain two independently sampled phases")
	var alias_dual := _poses(mv)
	active.play_clip(models, control.active_entry())
	active.freeze_anim(control.active_local())
	secondary.play_clip(models, control.queued_entry())
	secondary.freeze_anim(control.queued_local())
	expect(_different(alias_dual, _poses(active)) and _different(alias_dual, _poses(secondary)),
		"same-entry aliases cannot collapse to one control's pose")

## Exercise the already independently qualified wolf shear through BOTH
## native controls and the existing diagnostic affine consumer.
func _check_affine_native(models: Sacred.Models, parent_node: Node3D) -> void:
	var body := models.index_of("WOLF.GRN")
	var native := ModelView.new()
	var first := ModelView.new()
	var second := ModelView.new()
	for view in [native, first, second]:
		parent_node.add_child(view)
		expect(view.setup(models, body, false), "wolf affine witness must build")
	var control := ActorMotion.new()
	expect(control.configure(models, body, 0, 1, 1.25, 1.0).is_empty(), "wolf authored controls must configure")
	control.advance(0.31)
	control.step(1, false, 0.0, 125, 1.0, 1)
	control.advance(control.blend_duration * 0.4)
	expect(native.apply_native_motion(models, control), "wolf dual native controls must render")
	first.play_clip(models, control.sample_active_entry())
	first.freeze_anim(control.sample_active_time)
	second.play_clip(models, control.sample_queued_entry())
	second.freeze_anim(control.sample_queued_time)
	# The diagnostic AnimationPlayer and Skeleton3D publish their palette on
	# the following frame; comparison before publication reads their old pose.
	if DisplayServer.get_name() == "headless":
		await process_frame
	else:
		await RenderingServer.frame_post_draw
	native.prepare_render()
	first.prepare_render()
	second.prepare_render()
	var skeleton := native.get_node("Skeleton") as Skeleton3D
	var askel := first.get_node("Skeleton") as Skeleton3D
	var bskel := second.get_node("Skeleton") as Skeleton3D
	var witnessed_shear := false
	for bone in skeleton.get_bone_count():
		var parent := skeleton.get_bone_parent(bone)
		if parent < 0:
			continue
		var a := _global(first, bone)
		var b := _global(second, bone)
		a = _global(first, parent).affine_inverse() * a
		b = _global(second, parent).affine_inverse() * b
		var a_rotation := askel.get_bone_pose_rotation(bone)
		var b_rotation := bskel.get_bone_pose_rotation(bone)
		var a_ss := Basis(a_rotation).inverse() * a.basis
		var b_ss := Basis(b_rotation).inverse() * b.basis
		var w := control.queued_weight()
		var ss := Basis(a_ss.x.lerp(b_ss.x, w), a_ss.y.lerp(b_ss.y, w), a_ss.z.lerp(b_ss.z, w))
		var expected := Transform3D(Basis(a_rotation.slerp(b_rotation, w)) * ss, a.origin.lerp(b.origin, w))
		var actual := native.affine_global_poses[parent].affine_inverse() * native.affine_global_poses[bone]
		for point in [Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			expect((actual * point).distance_to(expected * point) < 0.0002,
				"dual render palette must preserve all nine blended SS elements and parent composition")
		witnessed_shear = witnessed_shear or not ss.is_equal_approx(Basis.from_scale(Vector3(ss.x.x, ss.y.y, ss.z.z)))
	expect(witnessed_shear, "wolf dual witness must distinguish full SS from three scale values")

func _global(view: ModelView, bone: int) -> Transform3D:
	var skeleton := view.get_node("Skeleton") as Skeleton3D
	return view.affine_global_poses[bone] if skeleton.has_meta(&"affine_global_poses") \
		else skeleton.get_bone_global_pose(bone)

func _poses(mv: ModelView) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var skel := mv.get_node("Skeleton") as Skeleton3D
	for bone in skel.get_bone_count():
		poses.append(skel.get_bone_pose(bone))
	return poses

func _different(a: Array[Transform3D], b: Array[Transform3D]) -> bool:
	for i in a.size():
		if a[i].origin.distance_to(b[i].origin) > 0.00001 or not a[i].basis.is_equal_approx(b[i].basis):
			return true
	return false
