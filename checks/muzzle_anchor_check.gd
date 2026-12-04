extends "res://checks/check.gd"
## muzzle_anchor_check.gd -- the ONE mounted check for the event175 muzzle
## seam: the real Dwarf body722 wearing its own pistol1856 (mesh1501
## Pistol_nice.grn), posed by the consumed 235/241 mode13 control and read
## at the fixed tick with no viewport, camera or rendered frame.
##
##   XDG_DATA_HOME=$(mktemp -d) timeout 120s godot --headless \
##     --audio-driver Dummy --path . \
##     --script res://checks/muzzle_anchor_check.gd \
##     -- --install=/path/to/owned/install
##
## The seam is 00016.c:23291-23347 reading the item's Canon_fx01 after the
## 8163278/80F772E bone bond, as measured on the owned install:
##   * the read is the CONSUMED blended sample -- issuing attack241 only
##     queues it and cannot move the answer;
##   * position is lattice_to_native(raw world integers) + sampled support
##     height + actor_basis * (S * T * M).origin, so translating the raw
##     integers moves exactly the lattice image and the height moves exactly
##     Z -- no compositor +2.0 in authoritative XYZ;
##   * raw_position is the actor's integer world_position, the painter's
##     floor key, never the reprojected muzzle or the placement's
##     int(cell*CELL_UNITS) point;
##   * direction is the muzzle's local +Y through the authored rotation
##     lane, NOT the right hand and NOT the facing;
##   * the leaf's exact contract refuses everything else: another weapon
##     definition (even a same-mesh alias), another actor type/body, a
##     non-mode13 control, unpositioned movement, a missing dock, an
##     unknown anchor name and degenerate grip lanes. No fake anchor is
##     ever seeded.
const NativeActorShadow := preload("res://view/native_actor_shadow.gd")
const BODY := "DWARF.GRN"
const BODY_ENTRY := 722
const WEAPON := 1856
const WEAPON_ENTRY := 1501
const ATTACK := 241
const IDLE := 235
const HAND := "Bip01 R Hand"
## Saved Dwarf arrival (creature type8), not a chosen point: raw world
## 125067/66840, cell 2330.486/1245.490, facing -0.903313/0.428981.
const RAW_WORLD := Vector2i(125067, 66840)
const CELL := Vector2(2330.486083984375, 1245.4898681640625)
const FACING := Vector2(-0.9033134579658508, 0.42898112535476685)
const HEIGHT := 0.0
## The consumed fixed samples as measured on the owned install (attack241
## entry3175 at t=0.3225/0.7256, raw-integer ground). Z is bit-stable; the
## ~0.05 tolerance only absorbs float32 clip-time promotion.
const SAMPLE1_POSITION := Vector3(27123.41, 99937.71, 62.67282)
const SAMPLE2_POSITION := Vector3(27112.81, 99932.91, 42.56086)
const SAMPLE1_DIRECTION := Vector3(0.737287, 0.287252, -0.611469)
const SAMPLE2_DIRECTION := Vector3(0.924404, 0.378956, 0.043228)
## Shield 3096 (family13, 8433-8438/83646B4) shares neither the pistol's
## family5/33 constructor nor its mesh, so it is the honest wrong control.
const SHIELD := 3096


func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "the owned install is unavailable"):
		finish(1)
		return
	var models := Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	var items := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	var tex := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var body := models.index_of(BODY)
	var pistol := models.index_of(items.name_of(WEAPON))
	expect(body == BODY_ENTRY, "Dwarf body entry is %d, not the mounted 722" % body)
	expect(items.has_definition(WEAPON) and pistol == WEAPON_ENTRY,
		"pistol1856 does not resolve to its own mesh1501 (entry %d)" % pistol)

	var view := PlayerView.new(models, BODY, tex)
	if not expect(view.node != null, "the real Dwarf body did not build"):
		finish(1)
		return
	root.add_child(view.node)
	view.configure_actor(8, items, creatures)
	# Production placement path for an animated actor (main.gd:7154 route).
	view.update_native_actor(CELL, FACING, HEIGHT, 0, false, 2, false, false)
	expect(view.equip_item(models, items, WEAPON, 1),
		"the production equip path refused the actual pistol1856")
	expect(view.equipped() == 1, "pistol1856 docked but was not counted")

	# Authored asset identity of the docked piece.
	var mv := view.node as ModelView
	var piece := mv.attached_piece(ModelView.SOCKET_MAIN)
	expect(piece != null and piece.entry() == WEAPON_ENTRY,
		"the docked main-hand piece is not mesh1501")
	var grip: Variant = piece.socket_rest(ModelView.SOCKET_MAIN)
	var muzzle: Variant = piece.socket_rest("Canon_fx01")
	expect(grip != null and muzzle != null, "the docked pistol lost a grip or muzzle rest")
	var g := grip as Transform3D
	var m := muzzle as Transform3D
	expect(g.origin.length() < 0.001
		and (g.basis * Vector3.RIGHT).is_equal_approx(Vector3(0.0, -1.0, 0.0)),
		"pistol1856's Bone_weapon_01 grip rest is not the measured unit basis at origin 0")
	expect(m.origin.is_equal_approx(Vector3(0.891445, -30.25503, 4.256535)),
		"pistol1856's Canon_fx01 rest origin is not the authored one")
	expect(absf(m.basis.x.x - 0.385152) < 0.001
		and absf(m.basis.y.y - 0.385152) < 0.001,
		"Canon_fx01 does not carry its authored 0.385152 uniform rest scale")

	# The body rig has no Canon_fx01: the muzzle exists only on the item rig.
	expect(mv.native_bone_transform("Canon_fx01").origin == Vector3.INF,
		"the body rig must not name Canon_fx01 -- the muzzle is the item's")

	# The fixture actor: type8, its movement POSITIONED through the real
	# native admission (bind_native_position), never a bare field write.
	var actor := ActorState.new()
	actor.cell = CELL
	actor.facing = FACING
	actor.native_type = 8

	# Refusals that need no consumed pose at all: no motion control docked.
	expect(view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT).has("error"),
		"a missing motion control must refuse")
	expect(mv.native_docked_anchor(ModelView.SOCKET_OFF, "Canon_fx01").has("error"),
		"an empty off-hand socket must refuse, not guess a piece")
	expect(mv.native_docked_anchor(ModelView.SOCKET_MAIN, "NoSuchAnchor").has("error"),
		"an unknown muzzle anchor name must refuse")
	# Degenerate lanes the finiteness guard passes (measured, Godot 4.7.2):
	# orthonormalized() answers zero/parallel bases with zero axes, not NaN.
	expect(not ModelView._is_rotation_lane(
			Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO).orthonormalized()),
		"a zero basis must not be accepted as a rotation lane")
	expect(not ModelView._is_rotation_lane(
			Basis(Vector3(1, 0, 0), Vector3(2, 0, 0), Vector3(0, 0, 1)).orthonormalized()),
		"a parallel-axis basis must not be accepted as a rotation lane")
	expect(ModelView._is_rotation_lane(g.basis.orthonormalized()),
		"the pistol's own grip lane must be accepted")

	# Real consumed control: Gold mode13 pistol column, idle235 -> attack241.
	var motion := ActorMotion.new()
	expect(motion.configure(models, body, 13, 2, 1.25, 1.0).is_empty()
		and motion.active == IDLE, "mode13 configure must land the table idle235")
	actor.native_motion = motion
	# Exact-contract refusals, each reaching its own guard in order.
	expect(view.native_muzzle_anchor(models, actor, items, 999999, HEIGHT).has("error"),
		"an unknown weapon definition must refuse")
	expect(view.native_muzzle_anchor(models, actor, items, SHIELD, HEIGHT).has("error"),
		"the shield's family13 definition must not pass for the docked pistol")
	var alias := -1
	for r in range(1, items.count()):
		if r != WEAPON and items.has_definition(r) and items.name_of(r) == items.name_of(WEAPON):
			alias = r
			break
	expect(alias < 0 or view.native_muzzle_anchor(models, actor, items, alias, HEIGHT).has("error"),
		"same-mesh alias %d must refuse: exact definition 1856 is the contract" % alias)
	expect(view.native_muzzle_anchor(models, actor, items, WEAPON, NAN).has("error"),
		"a non-finite support height must refuse")
	actor.native_type = 9
	expect(view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT).has("error"),
		"another actor type must not pass for the Dwarf's seam")
	actor.native_type = 8
	var walk_control := ActorMotion.new()
	expect(walk_control.configure(models, body, 2, 2, 1.25, 1.0).is_empty(),
		"the Dwarf's ordinary mode2 control must configure for the negative")
	actor.native_motion = walk_control
	expect(view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT).has("error"),
		"a non-mode13 control must not pass for the pistol seam")
	actor.native_motion = motion
	expect(view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT).has("error"),
		"unpositioned movement must refuse the muzzle anchor")
	actor.native_movement.bind_native_position(RAW_WORLD, FACING)

	var dt := 1.0 / 60.0
	var pre: Dictionary
	var hand_at_sample := Vector3.INF
	var samples: Array[Dictionary] = []
	var recorded := 0
	for tick in 90:
		motion.advance(dt)
		if tick == 20:
			# Native order: advance() composed the old clock's sample; the new
			# attack request must not change what the tick already consumed.
			pre = view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT)
			expect(not pre.has("error"), "the pre-command anchor refused: %s" % [pre.get("error", "")])
			expect(pre.get("raw_position", Vector2i.ZERO) == RAW_WORLD,
				"the packet floor key is not the actor's integer world_position")
			expect(motion.sample_active == IDLE,
				"the consumed sample before the command is not idle235")
			motion.start_attack(ATTACK, 129, 1.0, 1.0)
			expect(motion.queued == ATTACK and motion.sample_active == IDLE,
				"start_attack must only queue 241 and leave the consumed sample idle235")
			var post: Dictionary = view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT)
			expect(post == pre,
				"issuing the attack changed the consumed-pose read -- the anchor must answer the pre-command sample")
			continue
		if motion.sample_active != ATTACK:
			continue
		var t: float = motion.sample_active_time
		if recorded == 0 and t >= 0.30:
			samples.append(view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT))
			hand_at_sample = view.native_projectile_anchor(models, actor, HAND, HEIGHT)
			recorded += 1
		elif recorded == 1 and t >= 0.70:
			samples.append(view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT))
			recorded += 1
	if not expect(recorded == 2, "two distinct consumed attack samples were not reached (%d)" % recorded):
		finish(1)
		return
	var first: Dictionary = samples[0]
	var second: Dictionary = samples[1]
	if not expect(not first.has("error") and not second.has("error"),
			"a consumed attack sample refused: %s" % [first.get("error", second.get("error", ""))]):
		finish(1)
		return
	var p1: Vector3 = first["position"]
	var p2: Vector3 = second["position"]
	var d1: Vector3 = first["direction"]
	var d2: Vector3 = second["direction"]
	expect(first["raw_position"] == RAW_WORLD and second["raw_position"] == RAW_WORLD,
		"both attack samples must keep the actor's raw integer floor key")
	# The golden consumed pose: two distinct fixed samples of the real clip.
	expect(_near(p1, SAMPLE1_POSITION, 0.05),
		"sample1 position %s is not the measured consumed pose %s" % [p1, SAMPLE1_POSITION])
	expect(_near(p2, SAMPLE2_POSITION, 0.05),
		"sample2 position %s is not the measured consumed pose %s" % [p2, SAMPLE2_POSITION])
	expect(_near(d1, SAMPLE1_DIRECTION, 0.002),
		"sample1 direction %s is not the measured lane %s" % [d1, SAMPLE1_DIRECTION])
	expect(_near(d2, SAMPLE2_DIRECTION, 0.002),
		"sample2 direction %s is not the measured lane %s" % [d2, SAMPLE2_DIRECTION])
	expect(d1.is_normalized() and d2.is_normalized(), "the direction lane is not normalized")

	# Not the right hand and not the facing, at the SAME consumed tick as the
	# first attack sample (measured dot with the saved facing is 0.454).
	expect(hand_at_sample.is_finite() and hand_at_sample.distance_to(p1) > 20.0,
		"the muzzle anchor collapsed onto the right-hand node (grip/aim substitution)")
	var actor_basis := NativeActorShadow.actor_basis(CELL, FACING, models.native_scale(body))
	var forward := (actor_basis * Vector3.RIGHT).normalized()
	expect(absf(d1.dot(forward)) < 0.9,
		"the muzzle direction is the facing/aim axis, not the authored local +Y")

	# Everything below reads the control's CURRENT consumed sample, so take one
	# baseline here: each single-input variation must compare like-for-like
	# against the same tick, not against the mid-loop sample above.
	var base: Dictionary = view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT)
	if not expect(not base.has("error"), "the baseline anchor refused: %s" % [base.get("error", "")]):
		finish(1)
		return
	var p0: Vector3 = base["position"]
	var d0: Vector3 = base["direction"]

	# Translating the raw integers moves exactly the lattice image, and the
	# height moves exactly Z: no compositor +2.0 ever lands in stored XYZ.
	var moved := Vector2i(100, 0)
	actor.native_movement.bind_native_position(RAW_WORLD + moved, FACING)
	var shifted: Dictionary = view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT)
	var ground_delta := NativeActorShadow.lattice_to_native(Vector2(RAW_WORLD + moved)) \
		- NativeActorShadow.lattice_to_native(Vector2(RAW_WORLD))
	expect(shifted["raw_position"] == RAW_WORLD + moved,
		"the moved packet does not carry the moved raw integers")
	var delta: Vector3 = (shifted["position"] as Vector3) - p0
	expect(delta.is_equal_approx(Vector3(ground_delta.x, ground_delta.y, 0.0)),
		"translating the raw position did not move exactly the lattice image (delta %s)" % delta)
	expect((shifted["direction"] as Vector3).is_equal_approx(d0),
		"a translation must not rotate the direction lane")
	actor.native_movement.bind_native_position(RAW_WORLD, FACING)
	var lifted: Dictionary = view.native_muzzle_anchor(models, actor, items, WEAPON, HEIGHT + 5.0)
	var rise: Vector3 = (lifted["position"] as Vector3) - p0
	expect(absf(rise.z - 5.0) < 0.001 and absf(rise.x) < 0.001 and absf(rise.y) < 0.001,
		"the support height must move exactly Z -- a compositor depth term leaked into authoritative XYZ (rise %s)" % rise)

	# The tick-side composition equals the rendered dock subtree: no rendered
	# frame is needed to produce this anchor.
	var docked: Dictionary = mv.native_docked_anchor(ModelView.SOCKET_MAIN, "Canon_fx01")
	var attachment := piece.get_parent() as BoneAttachment3D
	expect((attachment.transform * piece.transform * m).origin.is_equal_approx(
		(docked["transform"] as Transform3D).origin),
		"the composed muzzle model transform diverged from the rendered attachment subtree")

	print("muzzle_anchor_check\tsample1=%s\tdir1=%s\tsample2=%s\tdir2=%s" % [p1, d1, p2, d2])
	finish(1 if _failures > 0 else 0)


func _near(actual: Vector3, expected: Vector3, tolerance: float) -> bool:
	return (absf(actual.x - expected.x) <= tolerance
		and absf(actual.y - expected.y) <= tolerance
		and absf(actual.z - expected.z) <= tolerance)
