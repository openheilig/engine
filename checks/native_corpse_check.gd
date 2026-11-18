extends "res://checks/check.gd"
## Actual mounted controls; deterministic ambient inputs, never fake clip tables.
const Corpse := preload("res://world/corpse_action.gd")
const Common := preload("res://formats/common.gd")
var draws: Array[int] = []
var draw_index := 0
var models: Sacred.Models
var definitions: Sacred.Items
var balance: Sacred.Balance

func _init() -> void:
	super()
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "native corpse check requires the owned install"):
		finish()
		return
	models = Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	definitions = Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	balance = Sacred.Balance.new(install)
	for body in [1, 313, 308]:
		_check_body(body)
	_check_guards()
	_check_hero()
	_check_retained_and_restore()
	_check_detail_deadlines()
	_check_entry_effect_draw()
	finish()

func _draw() -> int:
	expect(draw_index < draws.size(), "corpse selector must not consume an unqualified extra ambient draw")
	var value := draws[draw_index] if draw_index < draws.size() else 0
	draw_index += 1
	return value

func _context(body: int) -> Dictionary:
	var motion := ActorMotion.new()
	var model := models.index_of(definitions.name_of(body))
	expect(motion.configure(models, model, 0, 2, balance.f32(1792), 1.0) == "",
		"actual selected body has native idle/control metadata")
	return {"motion": motion, "source_id": 17, "source_reference": 17,
		"source_body": body, "source_model_entry": model, "source_time": 100.0,
		"multiplier713": 1.0, "flags20": 0, "flags176": 0, "flags500": 0,
		"flags512": 0x40 if body == 1 else 0, "flags695": 0,
		"category5": false, "install1228": 0, "relation581": 0, "relation593": 0,
		"hero_id": 17 if body == 1 else 1, "corpse_detail": 2,
		"nearby869": false, "callback_present": false, "dialogue_present": false,
		"generation_exempt": true, "body_effect1388": 0, "effect25": false, "field288": 0,
		"draw": _draw, "blood_enabled": false, "definition_kind": 0, "blood_kind127": 0}

func _check_body(body: int) -> void:
	var context := _context(body)
	var motion: ActorMotion = context["motion"]
	var has228 := not motion.descriptor(228).is_empty()
	var has174 := not motion.descriptor(174).is_empty()
	var threshold := 19 if has228 else 49
	for first in [threshold - 1, threshold]:
		draws = [first, 0]
		draw_index = 0
		var current := _context(body)
		var owner: ActorMotion = current["motion"]
		owner.apply_locomotion(1, true, 132, 1.0, 2)
		owner.advance(0.01)
		var attack := 0
		for candidate in range(79, 144):
			if not owner.descriptor(candidate).is_empty():
				attack = candidate
				break
		if not expect(attack != 0, "selected foe/hero body has an actual cancellable melee control"):
			return
		owner.queue_attack(attack, 100, 1.0, 1.0)
		var previous_sample := owner.sample_active
		var corpse := Corpse.new()
		var result := corpse.request(current)
		var desired := 173 if first < threshold or not has174 else 174
		expect(result.get("outcome") == "entered" and corpse.selected_motion == desired,
			"availability changes the exact 173/174 threshold and unavailable174 skips variation")
		expect(owner.active == desired and owner.active_repetitions == 1 and owner.queued == 0
			and owner.request_motion == 0 and owner.sample_active == previous_sample,
			"death installs immediately, clears pending melee/idle, retains the already-sampled frame")
		var expected_draws := 2 if has228 and (desired != 173 or first < threshold) else 1
		expect(draw_index == expected_draws, "only reached availability branches draw")
		var descriptor := owner.descriptor(desired)
		var authored := float(descriptor["descriptor_rate"])
		var factor := authored if authored != 0.0 and authored != 1.0 \
			and authored >= 0.800000011920929 and authored < 5.0 else 1.0
		expect(is_equal_approx(owner.active_rate, factor * balance.f32(1792)),
			"death uses authored descriptor and actual global rate rather than attack speed")
		var identity := owner.active_identity
		owner.finish_attack(identity, 100)
		owner.apply_locomotion(3, false, 100, 1.0, 2)
		expect(owner.start_attack(desired, 100, 1.0, 1.0) == 0
			and owner.active_identity == identity and not owner.pending_control(),
			"canceled actions and locomotion cannot replace a native corpse control")
		var count_before := draw_index
		corpse.request(current)
		expect(draw_index == count_before, "duplicate lethal dispatch cannot select or draw twice")
		corpse.step(current)
		expect(corpse.secondary_substate == 2 and corpse.finished_latch,
			"secondary1 advances on its next invocation, not animation completion")
		var endpoint := float(owner.control_window()["end"])
		owner.advance(endpoint - owner.elapsed)
		corpse.step(current)
		expect(corpse.finished_latch, "exact end does not clear the strict finished latch")
		owner.advance(0.000001)
		corpse.step(current)
		expect(not corpse.finished_latch and is_equal_approx(
			float(owner.control_window()["end"]), owner.elapsed + 0.005),
			"strict end passage rebases and zero-delta samples the terminal authored pose")
		owner.advance(0.01)
		expect(is_equal_approx(owner.active_local(), float(descriptor["duration"])),
			"finite death control holds its authored endpoint, never loops back to standing")
		var restored_motion := ActorMotion.new()
		restored_motion.configure(models, owner.model_entry, 0, 2, balance.f32(1792), 1.0)
		expect(restored_motion.restore(owner.snapshot()) == "", "death-control snapshot restores actual metadata")
		var restored := Corpse.new()
		expect(restored.restore(corpse.snapshot()) == "", "pure corpse stage/latch/selection snapshot restores")
		var resumed := current.duplicate()
		resumed["motion"] = restored_motion
		restored.step(resumed)
		expect(draw_index == count_before and restored.selected_motion == desired,
			"restored body neither restarts the death control nor consumes selector RNG")
		if body != 1:
			current["source_time"] = 120.0
			corpse.step(current)
			expect(not corpse.spatial_retired, "detail2 exact20s retains the body spatial presence")
			current["source_time"] = 120.000001
			corpse.step(current)
			expect(not corpse.spatial_retired, "sub-float32 clock increment preserves exact source deadline")
			current["source_time"] = 120.001
			var retired: Dictionary = corpse.step(current)
			expect(corpse.spatial_retired and retired.get("unregister_spatial") == true
				and retired.get("flags20_set") == 0x10000000,
				"detail2 past20s retires spatial/render presence independently of clip duration")
			current["source_time"] = 125.0
			corpse.step(current)
			expect(not corpse.removed, "stage3 retains original timestamp at exact25s")
			current["source_time"] = 125.001
			var removed: Dictionary = corpse.step(current)
			expect(corpse.removed and removed.get("remove_identity") == 17,
				"source final deadline returns identity for retirement without losing death ledgers")
			var invalid := restored.snapshot()
			invalid.erase("selected_motion")
			var before := restored.snapshot()
			expect(restored.restore(invalid) != "" and restored.snapshot() == before,
				"missing mandatory corpse state refuses transactionally")
	if has228:
		for variant in 5:
			draws = [0, 1, 1, variant]
			draw_index = 0
			var current := _context(body)
			var owner: ActorMotion = current["motion"]
			var corpse := Corpse.new()
			corpse.request(current)
			var desired := 229 + variant if not owner.descriptor(229 + variant).is_empty() else 228
			expect(corpse.selected_motion == desired and draw_index == 4,
				"actual229–233 availability admits variant or retains228 with exactly four draws")

func _check_guards() -> void:
	for protection in ["callback_present", "dialogue_present", "flags500", "relation581", "flags695"]:
		var context := _context(313)
		draws = [0, 0]
		draw_index = 0
		var corpse := Corpse.new()
		corpse.request(context)
		corpse.step(context)
		context["source_time"] = 1000.0
		context[protection] = true if protection in ["callback_present", "dialogue_present"] else \
			0x2000 if protection == "flags500" else 8 if protection == "flags695" else 1
		if protection == "dialogue_present":
			context["relation581"] = 60000
		corpse.step(context)
		expect(not corpse.spatial_retired, "current %s protects ordinary body retirement" % protection)
		context[protection] = false if protection in ["callback_present", "dialogue_present"] else 0
		if protection == "dialogue_present":
			context["relation581"] = 0
		corpse.step(context)
		expect(corpse.spatial_retired, "removing the current guard releases the already-expired source deadline")
	var guarded := _context(313)
	guarded["category5"] = true
	draws = [0, 0]
	draw_index = 0
	var retained: ActorMotion = guarded["motion"]
	var old_identity := retained.active_identity
	var corpse := Corpse.new()
	corpse.request(guarded)
	expect(corpse.control_identity == 0 and not corpse.finished_latch
		and retained.active_identity == old_identity,
		"category5 with zero1228 keeps source install guard instead of forcing a death control")
	guarded = _context(313)
	guarded["category5"] = true
	guarded["install1228"] = 1
	draw_index = 0
	corpse = Corpse.new()
	corpse.request(guarded)
	expect(corpse.control_identity > 0, "nonzero1228 permits the actual category5 death install")
	for detail in [0, 1, 2]:
		var context := _context(308)
		context["corpse_detail"] = detail
		context["nearby869"] = true
		draws = [0, 0]
		draw_index = 0
		corpse = Corpse.new()
		corpse.request(context)
		expect(corpse.death_time == 100.0 - ([1.0, 3.0, 18.0][detail]),
			"nearby869 backdates the original timestamp according to current detail")

func _check_hero() -> void:
	var context := _context(1)
	draws = [0, 0]
	draw_index = 0
	var corpse := Corpse.new()
	corpse.request(context)
	corpse.step(context)
	context["source_time"] = 105.0
	expect(corpse.step(context).get("outcome") == "waiting", "hero flag forces exact5s source guard")
	context["source_time"] = 105.001
	context["hero_recovery_blocked"] = true
	expect(corpse.step(context).get("outcome") == "waiting" and not corpse.spatial_retired,
		"native hero recovery global gate never becomes ordinary NPC retirement")
	context["hero_recovery_blocked"] = false
	context["recovery701"] = 173000
	context["recovery705"] = 135000
	context["recovery709"] = 0
	context["capacity1"] = 111
	context["penalty1006"] = 100
	context["difficulty"] = 0
	context["recovery_dependents"] = []
	var recovered: Dictionary = corpse.step(context)
	expect(recovered.get("outcome") == "hero_recovery" and recovered.get("restore_resource2") == 111
		and recovered.get("penalty_delta") == -5 and recovered.get("recovery_xy") == Vector2i(
			int(173000.0 * Movement.WORLD_TO_CELL), int(135000.0 * Movement.WORLD_TO_CELL)) and not corpse.removed,
		"hero recovery carries source anchor/capacity/penalty, never fabricated resurrection or removal")
	# The actual consumer, not the request generator, acknowledges completed
	# resource/state work before the retained latch can suppress replay.
	corpse.commit_hero_recovery()
	context["motion"].release_native_death_control()
	context["current_life"] = 111
	expect(corpse.step(context).get("outcome") == "inactive",
		"acknowledged hero recovery cannot repeat resource, penalty, event or cleanup operations")
	var resumed := Corpse.new()
	expect(resumed.restore(corpse.snapshot()) == ""
		and resumed.step(context).get("outcome") == "inactive",
		"restored recovery latch never replays penalties, callbacks or source reset events")
	var before_draws := draw_index
	expect(resumed.request(context).get("outcome") == "inactive" and draw_index == before_draws,
		"replayed lethal delivery after recovered-state restore cannot begin a second death episode")

func _check_retained_and_restore() -> void:
	var context := _context(313)
	var motion: ActorMotion = context["motion"]
	motion.prepare_native_death(313)
	var identity := motion.install_native_death_control(173, 0.5)
	motion.advance(0.01)
	var before_control := motion.snapshot()
	draws = []
	draw_index = 0
	var corpse := Corpse.new()
	context["flags20"] = 0x02000000
	corpse.request(context)
	expect(corpse.selected_motion == 173 and corpse.control_identity == identity
		and draw_index == 0 and motion.snapshot() == before_control,
		"already-installed native death whitelist retains its finite control and draws nothing")
	var restored_motion := ActorMotion.new()
	restored_motion.configure(models, motion.model_entry, 0, 2, balance.f32(1792), 1.0)
	restored_motion.restore(motion.snapshot())
	var restored := Corpse.new()
	expect(restored.restore(corpse.snapshot()) == "", "pre-finish native death lifecycle restores")
	var resumed := context.duplicate()
	resumed["motion"] = restored_motion
	corpse.step(context)
	restored.step(resumed)
	expect(corpse.snapshot() == restored.snapshot() and restored_motion.snapshot() == motion.snapshot(),
		"restored unfinished latch and secondary1 retain exact old sampled/control boundaries")
	var end := float(motion.control_window()["end"])
	motion.advance(end - motion.elapsed + 0.001)
	restored_motion.advance(end - restored_motion.elapsed + 0.001)
	corpse.step(context)
	restored.step(resumed)
	expect(corpse.snapshot() == restored.snapshot() and restored_motion.snapshot() == motion.snapshot()
		and draw_index == 0, "restored finish rebase is exact without reselection or extra RNG")
	context["source_time"] = 126.0
	corpse.step(context)
	var staged := Corpse.new()
	expect(staged.restore(corpse.snapshot()) == "", "spatial-retired identity survives a data-only restore")
	context["callback_present"] = true
	expect(staged.step(context).get("outcome") == "waiting" and not staged.removed,
		"stage3 re-queries current callback protection rather than cached initial callback")
	context["callback_present"] = false
	expect(staged.step(context).get("remove_identity") == 17
		and staged.step(context).get("remove_identity", 0) == 0,
		"final retirement emits once and retains original native identity in its snapshot")

func _check_detail_deadlines() -> void:
	for detail in [0, 1, 2]:
		var context := _context(308)
		context["corpse_detail"] = detail
		draws = [0, 0]
		draw_index = 0
		var corpse := Corpse.new()
		corpse.request(context)
		corpse.step(context)
		var first: float = [2.0, 5.0, 20.0][detail]
		var final: float = [7.0, 10.0, 25.0][detail]
		context["source_time"] = 100.0 + first
		corpse.step(context)
		expect(not corpse.spatial_retired, "each source detail retains exact first deadline")
		context["source_time"] += 0.001
		corpse.step(context)
		expect(corpse.spatial_retired and corpse.finished_latch,
			"source lifetime is timestamp-based even while a long/paused authored death control remains")
		context["source_time"] = 100.0 + final
		corpse.step(context)
		expect(not corpse.removed, "each source detail retains exact original final deadline")
		context["source_time"] += 0.001
		expect(corpse.step(context).get("remove_identity") == 17,
			"source detail final deadline is original timestamp, not time since spatial retirement")
	var context := _context(308)
	draws = [0, 0]
	draw_index = 0
	var corpse := Corpse.new()
	corpse.request(context)
	corpse.step(context)
	context["source_time"] = 98.999
	corpse.step(context)
	expect(corpse.spatial_retired, "source negative clock difference below minus1 also admits retirement")

func _check_entry_effect_draw() -> void:
	for body in [313, 308]:
		for effect_roll in [0, 100]:
			var context := _context(body)
			var motion: ActorMotion = context["motion"]
			var has228 := not motion.descriptor(228).is_empty()
			context["generation_exempt"] = false
			context["body_effect1388"] = 2
			draws.assign([0, 0, effect_roll] if has228 else [0, effect_roll])
			draw_index = 0
			var corpse := Corpse.new()
			var result: Dictionary = corpse.request(context)
			expect(draw_index == (3 if has228 else 2) and corpse.entry_draw == effect_roll,
				"body-entry effect roll follows only the actually reached descriptor draws")
			expect(result.has("body_effect_request") == (effect_roll == 0),
				"native body effect request depends on its distinct modulo101 guard")
			var resumed := Corpse.new()
			expect(resumed.restore(corpse.snapshot()) == "", "body-entry conditional RNG state restores")
			resumed.request(context)
			expect(draw_index == (3 if has228 else 2),
				"restored entry stage cannot repeat conditional body effects or RNG")
