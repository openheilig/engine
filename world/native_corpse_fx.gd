extends RefCounted
## Native source effects for the bounded ordinary unmounted corpse family.
## LGP: 81E61AC (00016:29549-29789), postfinish (00015:25030-25097),
## 843278E/843244A/8432510 (00027:936-1083), 8430D00/843092A
## (00026:11509-11724), 8444DC8/8444AA4 (00028:2063-2358).
## Independent Gold ENG: 76DE50/76DF00/76E150 (00031:3612-3830),
## 76C9D0/76CD10 (00031:2558-2806), 77BA90/77BD70 (00032:1861-2210).
## No scene, resource, private RNG or wall clock is serialized here.
const Common := preload("res://formats/common.gd")
const SELECTORS := [20, 43, 44, 6, 7]
const PART_BITS := [0x20, 0x40, 0x80, 0x100, 0x200]
const VERSION := 1
var _owner := ""
var _time := 0.0
var _draw: Callable
var _floor: Callable
var _metadata: Callable
var _submit: Callable
var _create_fx: Callable
var _preflight: Callable
var _diffuse: Callable
var _bindings: Dictionary = {}
var _receipts: Dictionary = {}
var _pending: Dictionary = {}
var _effects: Array[Dictionary] = []
var error := ""

## metadata(actor)->actual CorpseSourceMetadata context; floor(actor,delta,mode)
## -> {ok:true,raw_position:Vector2i,height:float,position:Vector3}; world_floor0
## additionally returns admitted:bool. position is SOURCE render-space/native
## Z-up. world_floor0 performs80D79D6 with CWorld layer0 +80ED884 +80EDE18;
## actor_origin preserves actual raw28/32,height132; pose_world transforms the
## sampled composed bone WITHOUT new floor admission or ground clamping.
## submit(effect)->{ok:true} only after the actual encoded floor target accepts.
func configure(owner: String, source_time: float, draw: Callable, floor_query: Callable,
		metadata: Callable, submit: Callable, create_fx: Callable = Callable(),
		preflight: Callable = Callable(), diffuse: Callable = Callable()) -> Dictionary:
	if owner.is_empty() or not is_finite(source_time) or source_time < 0.0 \
			or not draw.is_valid() or not floor_query.is_valid() \
			or not metadata.is_valid() or not submit.is_valid():
		return _fail("native corpse FX requires actual owner, clock, ambient RNG, floor, metadata and compositor bindings")
	_owner = owner
	_time = source_time
	_draw = draw
	_floor = floor_query
	_metadata = metadata
	_submit = submit
	_create_fx = create_fx
	_preflight = preflight
	_diffuse = diffuse
	return {"ok": true}

## pose(selector)->{ok:true,present:bool,transform:Transform3D}; surface()->
## {ok:true,positions:PackedVector3Array}; part(choice,apply)->{ok:true,...}.
## All callbacks refer to the SAME rendered body; Main calls bind after placement.
func bind(actor_id: int, source_reference: int, body: int, pose: Callable,
		surface: Callable, part: Callable, actor: ActorState = null) -> Dictionary:
	if actor_id <= 0 or source_reference <= 0 or body not in [1, 313, 308] \
			or not pose.is_valid() or not surface.is_valid() or not part.is_valid():
		return _fail("native corpse FX body binding/identity differs")
	_bindings[actor_id] = {"reference": source_reference, "body": body,
		"pose": pose, "surface": surface, "part": part, "actor": actor}
	# Reconstitute source controlled poses independently of a sector/view rebuild.
	for receipt: Dictionary in _receipts.values():
		if receipt["actor_id"] == actor_id and receipt["source_reference"] == source_reference \
				and receipt["part"] >= 0 and actor != null and actor.native_corpse.requested \
				and receipt["generation"] == actor.native_corpse.generation:
			var result: Dictionary = part.call(int(receipt["part"]), true)
			if result.has("error"): return _fail(result["error"])
	# Pending908 already installed zero-SS before factory insertion. A cold
	# retry must restore that pose without replaying construction/RNG/audio.
	for staged: Dictionary in _pending.values():
		var effect: Dictionary = staged["effect"]
		if effect["actor_id"] == actor_id and effect["source_reference"] == source_reference \
				and staged["part"] >= 0 and actor != null and actor.native_corpse.requested \
				and effect["generation"] == actor.native_corpse.generation:
			var result: Dictionary = part.call(int(staged["part"]), true)
			if result.has("error"): return _fail(result["error"])
	return {"ok": true}

func consume(actor: ActorState, operation: String, operand: Variant) -> Dictionary:
	if _owner.is_empty() or actor == null or not _bindings.has(actor.id):
		return _fail("native corpse FX has no actual rendered body binding")
	var binding: Dictionary = _bindings[actor.id]
	if binding["reference"] != actor.native_reference or binding["body"] != actor.native_type \
			or not actor.native_corpse.requested or actor.native_corpse.generation <= 0:
		return _fail("native corpse FX source/body/generation identity differs")
	var key := "%d:%d:%s" % [actor.native_reference, actor.native_corpse.generation, operation]
	if _receipts.has(key):
		var previous: Dictionary = _receipts[key]
		if previous["actor_id"] != actor.id or previous["operand"] != operand:
			return _fail("native corpse FX replayed receipt identity/operand differs")
		return {"ok": true, "receipt": key, "duplicate": true}
	_bindings[actor.id]["actor"] = actor
	if _pending.has(key):
		var staged: Dictionary = _pending[key]
		if staged["operand"] != operand or staged["operation"] != operation \
				or staged["effect"]["actor_id"] != actor.id:
			return _fail("native corpse pending effect identity/operand differs")
		return _accept_pending(key, actor)
	var context: Dictionary = _metadata.call(actor)
	if context.has("error"): return _fail(context["error"])
	if not context.get("source_time") is float or context["source_time"] != _time:
		return _fail("native corpse FX consumer must update to the exact source clock before delivery")
	var effect := {"id": key, "actor_id": actor.id, "source_reference": actor.native_reference,
		"generation": actor.native_corpse.generation, "body": actor.native_type,
		"type": 0, "created": _time, "age": 0.0, "position": Vector3.ZERO,
		"basis": Basis.IDENTITY, "phase": 0, "growth": _f32(0.05), "alpha": 1.0,
		"texture": "", "particles": [], "emitted": 0.0, "previous_position": Vector3.ZERO,
		"selector": -1, "blood_kind": int(context.get("blood_kind127", -1)),
		"detail": int(context.get("corpse_detail", -1)), "audio": [], "floor_height": 0.0, "alive": true,
		"raw_position": Vector2i.ZERO, "layer": 0, "support_ref": 0, "phase_flags20": 0,
		"effect_reference": 0, "diffuse": 0}
	var part := -1
	match operation:
		"post_animation_effect907":
			if not operand is Dictionary or operand.get("event_kind") != 119 \
					or operand.get("source_id") != actor.id or operand.get("source_body") != actor.native_type \
					or not operand.get("bone_selector") is int or not operand.get("texture_reference") is int:
				return _fail("native event119 admission packet differs")
			# Admission helper8137468 already drew BEFORE bone/floor; its selected
			# texture is NOT passed into event119's actual-body field+56.
			var pose: Dictionary = binding["pose"].call(int(operand["bone_selector"]))
			if pose.has("error"): return _fail(pose["error"])
			if not pose.get("present") is bool: return _fail("native corpse bone query lacks its real presence result")
			if not pose["present"]: return _receipt(key, actor, operation, operand, "missing_native_bone", -1)
			var floor_result: Dictionary = _floor.call(actor, (pose["transform"] as Transform3D).origin, "world_floor0")
			var reason := _floor_error(floor_result, true)
			if not reason.is_empty(): return _fail(reason)
			if not floor_result["admitted"]: return _receipt(key, actor, operation, operand, "floor80ED884_rejected", -1)
			if effect["blood_kind"] not in [0, 1, 2]:
				return _fail("native helper81376E4 has no mounted eight-texture blood family")
			effect["type"] = 907
			effect["position"] = floor_result["position"]
			effect["position"].z = float(floor_result["height"])
			effect["floor_height"] = float(floor_result["height"])
			effect["raw_position"] = floor_result["raw_position"]
			var tint_reason := _capture_diffuse(effect, floor_result)
			if not tint_reason.is_empty(): return _fail(tint_reason)
			var birth_reason := _construct(actor, effect)
			if not birth_reason.is_empty(): return _fail(birth_reason)
			# Explicit layer0 packet25054..57; constructor+44 remains0.
			# Second, independent source draw81376E4 AFTER the guards and creation.
			var value := _next()
			if value < 0: return _fail(error)
			var suffix: String = ["R", "G", "B"][effect["blood_kind"]]
			effect["texture"] = "FX_BLOOD2_%d_%s.TGA" % [value % 8 + 1, suffix]
		"retirement_effect":
			if not operand is int or operand not in [780, 781]: return _fail("native retirement effect type differs")
			var floor_result: Dictionary = _floor.call(actor, Vector3.ZERO, "actor_origin")
			var reason := _floor_error(floor_result)
			if not reason.is_empty(): return _fail(reason)
			# Retirement780 is at the actor's actual retained +132 source height;
			# floor callback position carries that coordinate (no new floor gate).
			var surface: Dictionary = binding["surface"].call()
			if surface.has("error"): return _fail(surface["error"])
			if not surface.get("positions") is PackedVector3Array: return _fail("native 842AE3C requires actual composed rendering-state vertices")
			var positions: PackedVector3Array = surface["positions"]
			if operand == 781 and (not context.get("wind") is Vector3 or not context["wind"].is_finite()):
				return _fail("native effect25/781 variant5 requires actual world wind83A64E6 vector22..24 times scalar25")
			effect["type"] = operand
			effect["texture"] = "PARTICLE_SPARK06.TGA" if operand == 780 else "PARTICLE_SMOKE03.TGA"
			effect["basis"] = Basis.IDENTITY if operand == 780 else Basis(Vector3.ZERO, Vector3.ZERO, context["wind"])
			effect["position"] = floor_result["position"]
			effect["floor_height"] = float(floor_result["height"])
			effect["raw_position"] = floor_result["raw_position"]
			effect["layer"] = actor.support_layer
			if actor.support_layer != 0:
				if not floor_result.get("support_ref") is int:
					return _fail("native FX factory requires actual80ED570 support container for nonzero layer")
				effect["support_ref"] = floor_result["support_ref"]
			var birth_reason := _construct(actor, effect)
			if not birth_reason.is_empty(): return _fail(birth_reason)
			var count := mini(500 if operand == 780 else 150, positions.size())
			var stride := maxi(1, positions.size() / maxi(1, count))
			for index in count:
				var particle := _particle(positions[index * stride] + effect["position"],
					Vector3.ZERO, -50.0, 5.0, 255.0, 0.0, 0.0)
				if operand == 781:
					var velocity := Vector3.ZERO
					for axis in 3:
						var value := _next()
						if value < 0: return _fail(error)
						velocity[axis] = _f32(float(value) * 3.0 * 9.3132257e-10 - 3.0)
					var mass_draw := _next()
					if mass_draw < 0: return _fail(error)
					var angle_draw := _next()
					if angle_draw < 0: return _fail(error)
					var spin_draw := _next()
					if spin_draw < 0: return _fail(error)
					var atlas_draw := _next()
					if atlas_draw < 0: return _fail(error)
					particle = _particle(positions[index * stride] + effect["position"], velocity,
						_f32(-16.0 + float(mass_draw) * 8.0 * 9.3132257e-10 - 8.0), 7.0, 255.0,
						_f32(3.1415927410125732 + float(angle_draw) * 3.1415927410125732 * 9.3132257e-10 - 3.1415927410125732),
						_f32(0.5 + float(spin_draw) * 0.20000000298023224 * 9.3132257e-10 - 0.20000000298023224))
					particle["atlas"] = atlas_draw % 4
				effect["particles"].append(particle)
		"body_effect_request":
			if not operand is Dictionary or not operand.get("effect") is int or operand.get("dead_argument") != 1:
				return _fail("native 81E61AC body-effect choice/dead argument differs")
			if not context.get("blood_enabled") is bool or not context.get("flags176") is int:
				return _fail("native body effect requires actual809CA66/flags176 guard")
			if not context["blood_enabled"] or (int(context["flags176"]) & 0x20) != 0:
				return _receipt(key, actor, operation, operand, "native81E61AC_blood_or_dead_head_guard", -1)
			part = int(operand["effect"])
			if part == 5:
				return _receipt(key, actor, operation, operand, "native81E61AC_choice5_no_branch", -1)
			if part < 0 or part >= 5:
				return _fail("native body effect choice is outside ordinary constructor rand%6 family")
			var part_result: Dictionary = binding["part"].call(part, false)
			if part_result.has("error"): return _fail(part_result["error"])
			var pose: Dictionary = binding["pose"].call(SELECTORS[part])
			if pose.has("error"): return _fail(pose["error"])
			if not pose.get("present", false):
				return _fail("native attached908 bone is absent; source manager fallback has not been admitted")
			var floor_result: Dictionary = _floor.call(actor, (pose["transform"] as Transform3D).origin, "pose_world")
			var reason := _floor_error(floor_result)
			if not reason.is_empty(): return _fail(reason)
			effect["type"] = 908
			effect["selector"] = SELECTORS[part]
			effect["position"] = floor_result["position"]
			effect["floor_height"] = float(floor_result["height"])
			#83840B8/8116B46 register the FX at its OWNER raw position and
			#copy owner's +44/support, independently of particle bone position.
			effect["raw_position"] = actor.native_movement.world_position
			effect["layer"] = actor.support_layer
			effect["support_ref"] = actor.support_ref
			if not pose.get("orientation") is Basis: return _fail("native908 requires actual Granny rotation lane2")
			effect["basis"] = pose["orientation"]
			effect["texture"] = "particle_dots03.tga"
			if effect["blood_kind"] not in [0, 1, 2] or effect["detail"] < 0: return _fail("native908 requires mounted blood-kind/detail operands")
			var tint_reason := _capture_diffuse(effect, floor_result)
			if not tint_reason.is_empty(): return _fail(tint_reason)
			#81E61AC applies the zero-SS controlled pose BEFORE creating908.
			#Resource readiness is checked before that reached mutation.
			if not _preflight.is_valid(): return _fail("native corpse FX has no real resource preflight owner")
			var ready: Dictionary = _preflight.call(effect)
			if ready.get("ok") != true: return _fail(str(ready.get("error", "native FX resources are not admitted")))
			var applied: Dictionary = binding["part"].call(part, true)
			if applied.has("error"): return _fail(applied["error"])
			var origin: Dictionary = _floor.call(actor, Vector3.ZERO, "actor_origin")
			var origin_reason := _floor_error(origin)
			if not origin_reason.is_empty(): return _fail(origin_reason)
			var birth_reason := _construct(actor, effect, origin)
			if not birth_reason.is_empty(): return _fail(birth_reason)
			# 8444DC8 makes two ambient draws for source audio710/711, then
			# clears all particle alpha lanes. Audio remains an actual request.
			var audio_choice := _next()
			if audio_choice < 0: return _fail(error)
			var audio_volume := _next()
			if audio_volume < 0: return _fail(error)
			effect["audio"] = [{"sound": 710 + int(float(audio_choice) * 4.6566129e-10 * 1.999),
				"volume": _f32(float(audio_volume) * 4.6566129e-10 * 0.2 + 0.40000001), "parameter": 0.5}]
		"death_effect789":
			return _fail("bossdeath789 is outside admitted ordinary flags: actor=%d body=%d flags176=%x flags500=%x operand=%s" % [
				actor.id, actor.native_type, int(context.get("flags176", 0)), int(context.get("flags500", 0)), str(operand)])
		_:
			return _fail("native corpse FX does not own operation " + operation)
	# A rejected real compositor delivery retains the fully generated packet.
	# Retrying neither redraws RNG nor marks the durable queue consumed.
	_pending[key] = {"effect": effect, "operation": operation, "operand": operand, "part": part}
	return _accept_pending(key, actor)

func _accept_pending(key: String, actor: ActorState) -> Dictionary:
	var staged: Dictionary = _pending[key]
	var effect: Dictionary = staged["effect"]
	var part: int = staged["part"]
	var accepted: Dictionary = _submit.call(effect)
	if accepted.has("error") or accepted.get("ok") != true:
		return _fail(str(accepted.get("error", "native corpse effect was not accepted by the real compositor")))
	if part >= 0:
		#Controlled pose was installed in81E61AC order before construction;
		#this reached post-event flag mutation remains once-only.
		var flags: int = int(actor.native_runtime["flags176"]) | PART_BITS[part]
		actor.native_runtime["flags176"] = flags
		if actor.native_runtime.has("flags177"): actor.native_runtime["flags177"] = (flags >> 8) & 0xff
	_effects.append(effect)
	_pending.erase(key)
	return _receipt(key, actor, staged["operation"], staged["operand"], "accepted", part, int(effect["effect_reference"]))

func update(source_time: float) -> Dictionary:
	if _owner.is_empty() or not is_finite(source_time) or source_time < _time:
		return _fail("native corpse FX clock/owner regressed")
	var dt := _f32(source_time - _time)
	if dt == 0.0:
		return {"ok": true}
	# Refuse missing live-owner geometry BEFORE advancing the durable clock or
	# any particle/RNG lane. Restores can bind cold without a partial update.
	var follow := {}
	var colors := {}
	for effect: Dictionary in _effects:
		if effect["type"] != 907: continue
		if not _diffuse.is_valid():
			return _fail("live native corpse907/908 requires the actual83ACEC6 RGB query owner")
		var value: Dictionary = _diffuse.call(effect["raw_position"])
		if not value.get("diffuse") is int or value["diffuse"] < 0 or value["diffuse"] > 0xffffff:
			return _fail(str(value.get("error", "live native FX diffuse query differs")))
		colors[effect["id"]] = int(value["diffuse"])
	for effect: Dictionary in _effects:
		if effect["type"] != 908: continue
		var binding: Dictionary = _bindings.get(int(effect["actor_id"]), {})
		if binding.is_empty() or binding.get("actor") == null:
			return _fail("live attached908 requires its actual retained source owner")
		var actor: ActorState = binding["actor"]
		var corpse := _generation_corpse(actor.native_runtime, actor.native_corpse.snapshot(),
			int(effect["generation"]))
		if actor.native_reference != effect["source_reference"] or actor.native_type != effect["body"] \
				or corpse.is_empty():
			return _fail("live attached908 owner source identity/generation differs")
		if actor.native_corpse.removed:
			follow[effect["id"]] = {"removed": true}
			continue
		var pose: Dictionary = binding["pose"].call(int(effect["selector"]))
		if pose.has("error") or not pose.get("present", false) or not pose.get("orientation") is Basis:
			return _fail("live attached908 lost its actual Granny bone/rotation lane2")
		var world: Dictionary = _floor.call(actor, (pose["transform"] as Transform3D).origin, "pose_world")
		var reason := _floor_error(world)
		if not reason.is_empty(): return _fail(reason)
		follow[effect["id"]] = {"removed": false, "pose": pose, "world": world}
		if not world.get("diffuse") is int or world["diffuse"] < 0 or world["diffuse"] > 0xffffff:
			return _fail("live native908 requires actual83ACEC6 RGB at its registered owner position")
		colors[effect["id"]] = int(world["diffuse"])
	_time = source_time
	for effect: Dictionary in _effects:
		if colors.has(effect["id"]): effect["diffuse"] = colors[effect["id"]]
		effect["age"] = _f32(float(effect["age"]) + dt)
		match int(effect["type"]):
			907:
				match int(effect["phase"]):
					0:
						effect["growth"] = _f32(float(effect["growth"]) + dt * 0.30000001)
						if effect["growth"] > 1.0:
							effect["growth"] = 1.0
							effect["phase"] = 1
					1:
						if effect["age"] > 20.0: effect["phase"] = 2
					2:
						effect["alpha"] = _f32(float(effect["alpha"]) - dt)
						if effect["alpha"] < 0.0:
							effect["alpha"] = 0.0
							effect["alive"] = false
			780:
				effect["alive"] = false
				for particle: Dictionary in effect["particles"]:
					if particle["alpha"] > 0.0 and particle["size"] > 0.0:
						effect["alive"] = true
					_integrate(particle, dt, -100.0, -2.0, false, effect["position"].z)
			781:
				effect["alive"] = false
				for particle: Dictionary in effect["particles"]:
					if particle["alpha"] <= 0.0 or particle["size"] <= 0.0: continue
					effect["alive"] = true
					var mass_step := _f32(dt * float(particle["mass"]))
					_integrate(particle, dt, -100.0, 8.0, false, float(effect["floor_height"]))
					particle["velocity"] += (effect["basis"] as Basis).z * mass_step
					particle["mass"] = _f32(float(particle["mass"]) - dt * 10.0)
					particle["angle"] = _f32(float(particle["angle"]) + dt)
			908:
				var sample: Dictionary = follow[effect["id"]]
				if sample["removed"]:
					#8399FB6 /83840B8 pop the FX when its actual object-manager
					#owner has been removed. No HP/viewport-visibility surrogate.
					effect["alive"] = false
					continue
				if effect["age"] > 5.0:
					effect["alpha"] = _f32(float(effect["alpha"]) - dt * 0.5)
					if effect["alpha"] < 0.0:
						effect["alpha"] = 0.0
						effect["alive"] = false
				effect["basis"] = sample["pose"]["orientation"]
				effect["position"] = sample["world"]["position"]
				effect["floor_height"] = float(sample["world"]["height"])
				var actor: ActorState = _bindings[int(effect["actor_id"])]["actor"]
				effect["raw_position"] = actor.native_movement.world_position
				effect["layer"] = actor.support_layer
				effect["support_ref"] = actor.support_ref
				for particle: Dictionary in effect["particles"]:
					_integrate(particle, dt, -180.0, 12.0, true, float(effect["floor_height"]))
				# Source emits on the tick crossing alpha below zero as well.
				var emitted := _emit_fountain(effect)
				if not emitted.is_empty(): return _fail(emitted)
	# Liveness is each source subclass' byte, not inferred from visible alpha.
	#907/908 use strict <0;780/781 report pre-update particle liveness.
	for index in range(_effects.size() - 1, -1, -1):
		if not _effects[index]["alive"]: _effects.remove_at(index)
	return {"ok": true}

func effects() -> Array[Dictionary]:
	return _effects

## Factory insertion precedes compositor acceptance. Pending delivery retains
## spatial identity and allocator ownership even when no canvas item exists.
func pending_deliveries() -> Dictionary:
	return _pending


func _emit_fountain(effect: Dictionary) -> String:
	# Source842798C emits once when6692==0, then floors elapsed/interval;
	# dead-slot collection is bounded400 and occurs BEFORE emission.
	var factor := 1.0 if effect["detail"] == 2 else 1.5 if effect["detail"] == 1 else 2.2
	var interval := _f32(factor * 0.0049999999)
	var first: bool = effect["emitted"] == 0.0
	var span := float(effect["age"]) - float(effect["emitted"])
	var amount := 1 if first else int(span / interval)
	var available: Array[int] = []
	for index in effect["particles"].size():
		var particle: Dictionary = effect["particles"][index]
		if particle["alpha"] <= 0.0 or particle["size"] <= 0.0: available.append(index)
	var count := mini(amount, available.size() + 400 - effect["particles"].size())
	var origin: Vector3 = effect["previous_position"]
	var step := Vector3.ZERO if first else ((effect["position"] as Vector3) - origin) * (interval / span) if span > 0.0 else Vector3.ZERO
	for emission in count:
		var slot := available[emission] if emission < available.size() else -1
		var position: Vector3 = effect["position"] if first else origin + step * float(emission + 1)
		var velocity: Vector3 = (effect["basis"] as Basis) * Vector3(35.0 * float(effect["alpha"]), 0.0, 0.0)
		# Exact842798C order: position xyz, velocity xyz, size(skip zero
		# variance), mass, angle, angular velocity(skip zero variance), atlas.
		for axis in 3:
			var value := _next()
			if value < 0: return error
			position[axis] = _f32(position[axis] + float(value) * 9.3132257e-10 - 1.0)
		for axis in 3:
			var value := _next()
			if value < 0: return error
			velocity[axis] = _f32(velocity[axis] + float(value) * 3.0 * 9.3132257e-10 - 3.0)
		var mass_draw := _next()
		if mass_draw < 0: return error
		var angle_draw := _next()
		if angle_draw < 0: return error
		var mass := _f32(45.0 + float(mass_draw) * 10.0 * 9.3132257e-10 - 10.0)
		var angle := _f32(3.0 + float(angle_draw) * 3.1415927410125732 * 9.3132257e-10 - 3.1415927410125732)
		var particle := _particle(position, velocity, mass, 5.0, 255.0, angle, 3.1415927410125732)
		if not first:
			#842798C catches each new particle up to this source tick; it does
			#not apply8427804's ground-collision test during this catch-up.
			var catchup := _f32(span - float(emission + 1) * interval)
			_integrate(particle, catchup, -180.0, 12.0, false, float(effect["floor_height"]))
		if slot < 0: effect["particles"].append(particle)
		else: effect["particles"][slot] = particle
	if count > 0:
		effect["emitted"] = _f32(float(effect["age"])) if first else _f32(float(effect["emitted"]) + float(count) * interval)
		effect["previous_position"] = effect["position"] if first else origin + step * float(count)
	return ""

static func _integrate(particle: Dictionary, dt: float, alpha_rate: float, size_rate: float,
		floor_kill: bool, height: float) -> void:
	if particle["alpha"] <= 0.0 or particle["size"] <= 0.0: return
	particle["position"] += (particle["velocity"] as Vector3) * dt
	particle["velocity"].z = _f32(float(particle["velocity"].z) - dt * float(particle["mass"]))
	particle["angle"] = _f32(_f32(float(particle["angle"]) + dt * float(particle["spin"])))
	if floor_kill and particle["position"].z <= height: particle["alpha"] = 0.0
	particle["alpha"] = _f32(float(particle["alpha"]) + dt * alpha_rate)
	particle["size"] = _f32(float(particle["size"]) + dt * size_rate)

static func _particle(position: Vector3, velocity: Vector3, mass: float, size: float,
		alpha: float, angle: float, spin: float) -> Dictionary:
	return {"position": position, "velocity": velocity, "mass": mass,
		"size": size, "alpha": alpha, "angle": angle, "spin": spin, "atlas": 0}

func _receipt(key: String, actor: ActorState, operation: String, operand: Variant,
		guard: String, part: int, effect_reference: int = 0) -> Dictionary:
	_receipts[key] = {"actor_id": actor.id, "source_reference": actor.native_reference,
		"generation": actor.native_corpse.generation, "body": actor.native_type,
		"operation": operation, "operand": operand, "time": _time, "guard": guard, "part": part,
		"effect_reference": effect_reference}
	return {"ok": true, "receipt": key, "guard": guard}


## Actual cObjectManager factory reservation occurs BEFORE subtype init RNG.
## Parent persists its once-only birth map and exposes the actual reference.
func _construct(actor: ActorState, effect: Dictionary, origin: Dictionary = {}) -> String:
	if not _create_fx.is_valid() or not _preflight.is_valid():
		return "native corpse FX construction requires the actual source factory and mounted-resource preflight"
	var ready: Dictionary = _preflight.call(effect)
	if ready.get("ok") != true: return str(ready.get("error", "native corpse FX resources are not admitted"))
	var raw: Vector2i = effect["raw_position"] if origin.is_empty() else origin["raw_position"]
	var support: int = effect["support_ref"]
	if not origin.is_empty():
		support = 0
		if effect["layer"] != 0:
			if not origin.get("support_ref") is int:
				return "native908 factory requires actual80ED570 support at actor_origin"
			support = int(origin["support_ref"])
	var birth: Dictionary = _create_fx.call(actor, int(effect["type"]), raw,
		int(effect["layer"]), support)
	if birth.get("ok") != true or not birth.get("reference") is int or birth["reference"] <= 0:
		return str(birth.get("error", "native corpse FX factory did not create an actual source reference"))
	if birth["reference"] == actor.native_reference:
		return "native FX factory reference aliases its creature owner"
	for receipt: Dictionary in _receipts.values():
		if receipt["effect_reference"] == birth["reference"]:
			return "native FX factory reference aliases another consumed birth"
	for staged: Dictionary in _pending.values():
		if staged["effect"]["effect_reference"] == birth["reference"]:
			return "native FX factory reference aliases another pending birth"
	effect["effect_reference"] = int(birth["reference"])
	return ""


static func _capture_diffuse(effect: Dictionary, world: Dictionary) -> String:
	if not world.get("diffuse") is int or world["diffuse"] < 0 or world["diffuse"] > 0xffffff:
		return "native corpse907/908 requires actual environment83ACEC6 RGB or its proven native white guard"
	effect["diffuse"] = int(world["diffuse"])
	return ""

func _next() -> int:
	var value: Variant = _draw.call()
	if not value is int or value < 0 or value > 2147483647:
		error = "native corpse FX ambient draw is outside RAND_MAX"
		return -1
	return value

static func _floor_error(result: Dictionary, require_admission: bool = false) -> String:
	if result.has("error"): return str(result["error"])
	if result.get("ok") != true:
		return "native corpse source coordinate query was not accepted"
	if require_admission:
		if not result.get("admitted") is bool:
			return "native corpse floor query lacks actual80ED884 admission"
		if not result["admitted"]: return ""
	if not result.get("position") is Vector3 or not result["position"].is_finite() \
			or not result.get("raw_position") is Vector2i or not _number(result.get("height")):
		return "native corpse floor query lacks source world conversion/height"
	return ""

func snapshot() -> Dictionary:
	if _owner.is_empty(): return {}
	return {"version": VERSION, "owner": _owner, "source_time": Common.float64_hex(_time),
		"receipts": var_to_bytes(_receipts).hex_encode(), "effects": var_to_bytes(_effects).hex_encode(),
		"pending": var_to_bytes(_pending).hex_encode()}

static func validate_snapshot(state: Variant, source_time: float) -> String:
	if not is_finite(source_time) or source_time < 0.0:
		return "saved native corpse FX clock is invalid"
	if state is Dictionary and state.is_empty():
		return ""
	if not state is Dictionary or state.size() != 6 or state.get("version") != VERSION \
			or not state.get("owner") is String or state["owner"].is_empty() \
			or Common.float64_value(state.get("source_time")) != source_time:
		return "saved native corpse FX owner/version/exact source time differs"
	var receipts: Variant = ActorState.decode_source_data(state.get("receipts"))
	var effects_value: Variant = ActorState.decode_source_data(state.get("effects"))
	var pending: Variant = ActorState.decode_source_data(state.get("pending"))
	if not receipts is Dictionary or not effects_value is Array or not pending is Dictionary:
		return "saved native corpse FX is not data-only receipt/effect/pending state"
	receipts = receipts.duplicate(true)
	effects_value = effects_value.duplicate(true)
	for key: Variant in pending:
		var staged: Variant = pending[key]
		if not key is String or receipts.has(key) or not staged is Dictionary \
				or staged.size() != 4 or not staged.get("effect") is Dictionary \
				or not staged.get("operation") is String or not staged.get("part") is int \
				or not staged.has("operand"):
			return "saved native corpse staged delivery shape differs"
		var row: Dictionary = staged["effect"]
		receipts[key] = {"actor_id": row.get("actor_id"), "source_reference": row.get("source_reference"),
			"generation": row.get("generation"), "body": row.get("body"),
			"operation": staged["operation"], "operand": staged["operand"],
			"time": row.get("created"), "guard": "pending", "part": staged["part"],
			"effect_reference": row.get("effect_reference")}
		effects_value.append(row)
	for key: Variant in receipts:
		var row: Variant = receipts[key]
		if not key is String or not row is Dictionary or row.size() != 10:
			return "saved native corpse FX receipt shape differs"
		for field in ["actor_id", "source_reference", "generation", "body", "part", "effect_reference"]:
			if not row.get(field) is int: return "saved native corpse FX receipt integer differs"
		if row["actor_id"] <= 0 or row["source_reference"] <= 0 or row["generation"] <= 0 \
				or row["body"] not in [1, 313, 308] or row["part"] < -1 or row["part"] > 4 \
				or not row.get("operation") is String or not row.get("guard") is String \
				or not _number(row.get("time")) or row["time"] > source_time \
				or not row.has("operand") or key != "%d:%d:%s" % [row["source_reference"], row["generation"], row["operation"]]:
			return "saved native corpse FX receipt identity/time differs"
		if row["effect_reference"] < 0 or row["effect_reference"] == row["source_reference"] \
				or (row["guard"] in ["accepted", "pending"]) != (row["effect_reference"] > 0):
			return "saved native FX construction/receipt reference differs"
		if row["time"] < 0.0 or row["operation"] not in ["post_animation_effect907", "retirement_effect", "body_effect_request"] \
				or row["guard"] not in ["accepted", "pending", "missing_native_bone", "floor80ED884_rejected",
					"native81E61AC_blood_or_dead_head_guard", "native81E61AC_choice5_no_branch"]:
			return "saved native corpse FX operation/guard differs"
		match String(row["operation"]):
			"retirement_effect":
				if row["operand"] not in [780, 781] or row["part"] != -1:
					return "saved native retirement FX operand differs"
			"body_effect_request":
				if not row["operand"] is Dictionary or row["operand"].size() != 2 \
						or not row["operand"].get("effect") is int or row["operand"]["effect"] not in [0, 1, 2, 3, 4, 5] \
						or row["operand"].get("dead_argument") != 1:
					return "saved native body FX operand differs"
				if row["effect_reference"] > 0 and row["part"] != row["operand"]["effect"]:
					return "saved native body FX controlled-part receipt differs"
			"post_animation_effect907":
				var operand: Variant = row["operand"]
				if not operand is Dictionary or operand.size() != 5 or operand.get("event_kind") != 119 \
						or operand.get("source_id") != row["actor_id"] or operand.get("source_body") != row["body"] \
						or operand.get("bone_selector") not in [20, 43, 44, 6, 7, 24] \
						or not operand.get("texture_reference") is int or operand["texture_reference"] <= 0:
					return "saved native event119 operand differs"
	var factory_refs := {}
	for row: Dictionary in receipts.values():
		if row["effect_reference"] == 0: continue
		if factory_refs.has(row["effect_reference"]): return "saved native FX references alias separate births"
		factory_refs[row["effect_reference"]] = true
	var ids := {}
	for row: Variant in effects_value:
		if not row is Dictionary or row.size() != 29 or not row.get("id") is String \
				or not receipts.has(row["id"]) or ids.has(row["id"]): return "saved native corpse FX effect receipt/shape differs"
		ids[row["id"]] = true
		for field in ["actor_id", "source_reference", "generation", "body", "effect_reference"]:
			if row.get(field) != receipts[row["id"]][field]: return "saved native corpse FX effect owner differs"
		for field in ["type", "phase", "selector", "blood_kind", "detail", "layer", "support_ref", "phase_flags20", "diffuse"]:
			if not row.get(field) is int: return "saved native corpse FX integer state differs"
		if row["diffuse"] < 0 or row["diffuse"] > 0xffffff:
			return "saved native FX source diffuse differs"
		if not row.get("raw_position") is Vector2i or row["layer"] < 0 or row["layer"] > 255 \
				or row["support_ref"] < 0 or row["phase_flags20"] != 0:
			return "saved native corpse FX source spatial/phase identity differs"
		for field in ["created", "age", "growth", "alpha", "emitted", "floor_height"]:
			if not _number(row.get(field)): return "saved native corpse FX effect scalar differs"
		if row["created"] > source_time or row["age"] < 0.0 or row["type"] not in [780, 781, 907, 908] \
				or not row.get("position") is Vector3 or not row["position"].is_finite() \
				or not row.get("basis") is Basis or not row["basis"].is_finite() \
				or not row.get("texture") is String or not row.get("particles") is Array \
				or not row.get("audio") is Array or row["particles"].size() > (400 if row["type"] == 908 else 500):
			return "saved native corpse FX geometry/type/lifetime differs"
		if not row.get("alive") is bool or not row["alive"]:
			return "saved native corpse FX source liveness differs"
		if not row.get("previous_position") is Vector3 or not row["previous_position"].is_finite() \
				or row["phase"] not in [0, 1, 2] or row["growth"] < 0.0 or row["growth"] > 1.0 \
				or row["alpha"] < 0.0 or row["alpha"] > 1.0 or row["emitted"] < 0.0 or row["emitted"] > row["age"]:
			return "saved native corpse FX emitter/liveness state differs"
		var expected_operation := "post_animation_effect907" if row["type"] == 907 else \
			"body_effect_request" if row["type"] == 908 else "retirement_effect"
		if receipts[row["id"]]["operation"] != expected_operation \
				or receipts[row["id"]]["guard"] not in ["accepted", "pending"]:
			return "saved native corpse FX creation receipt differs"
		if row["type"] in [780, 781] and receipts[row["id"]]["operand"] != row["type"]:
			return "saved native retirement FX type/receipt differs"
		if row["type"] == 908:
			var part: int = receipts[row["id"]]["part"]
			if part < 0 or part >= SELECTORS.size() or row["selector"] != SELECTORS[part]:
				return "saved native fountain controlled-part/selector differs"
		var expected_texture := "PARTICLE_SPARK06.TGA" if row["type"] == 780 else \
			"PARTICLE_SMOKE03.TGA" if row["type"] == 781 else "particle_dots03.tga"
		if row["type"] == 907:
			if row["blood_kind"] not in [0, 1, 2] or not row["particles"].is_empty():
				return "saved native bloodpuddle family differs"
			var prefix := "FX_BLOOD2_"
			var suffix := "_%s.TGA" % ["R", "G", "B"][row["blood_kind"]]
			if not row["texture"].begins_with(prefix) or not row["texture"].ends_with(suffix) \
					or row["texture"] not in [prefix + "1" + suffix, prefix + "2" + suffix, prefix + "3" + suffix,
						prefix + "4" + suffix, prefix + "5" + suffix, prefix + "6" + suffix, prefix + "7" + suffix, prefix + "8" + suffix]:
				return "saved native bloodpuddle mounted-name family differs"
		elif row["texture"] != expected_texture:
			return "saved native particle mounted-name family differs"
		if row["type"] == 908 and (row["selector"] not in SELECTORS or row["blood_kind"] not in [0, 1, 2] or row["detail"] < 0):
			return "saved native fountain attachment/blood/detail differs"
		if row["audio"].size() != (1 if row["type"] == 908 else 0):
			return "saved native corpse FX audio packet count differs"
		for sound: Variant in row["audio"]:
			if not sound is Dictionary or sound.size() != 3 or sound.get("sound") not in [710, 711] \
					or not _number(sound.get("volume")) or sound["volume"] < 0.4 or sound["volume"] > 0.61 \
					or sound.get("parameter") != 0.5:
				return "saved native fountain audio packet differs"
		for particle: Variant in row["particles"]:
			if not particle is Dictionary or particle.size() != 8 \
					or not particle.get("position") is Vector3 or not particle["position"].is_finite() \
					or not particle.get("velocity") is Vector3 or not particle["velocity"].is_finite():
				return "saved native corpse FX particle geometry differs"
			for field in ["mass", "size", "alpha", "angle", "spin"]:
				if not _number(particle.get(field)): return "saved native corpse FX particle scalar differs"
			if not particle.get("atlas") is int or particle["atlas"] < 0 or particle["atlas"] > 3:
				return "saved native corpse FX particle atlas differs"
	return ""

## Recovery retains immutable source episodes while releasing the live body.
## Old FX keep their real factory/provenance owner, not the next death's flags.
static func _generation_corpse(runtime: Dictionary, current: Dictionary, generation: int) -> Dictionary:
	if current.get("requested", false) and not current.get("recovery_emitted", false) \
			and int(current["generation"]) == generation:
		return current
	for episode: Dictionary in runtime.get("corpse_history", []):
		var corpse: Dictionary = episode["corpse"]
		if int(corpse["generation"]) == generation:
			return corpse
	return {}

static func _generation_flags(runtime: Dictionary, current: Dictionary, generation: int) -> int:
	if current.get("requested", false) and not current.get("recovery_emitted", false) \
			and int(current["generation"]) == generation:
		return int(runtime["flags176"])
	for episode: Dictionary in runtime.get("corpse_history", []):
		if int(episode["corpse"]["generation"]) == generation:
			return int(episode["flags176"])
	return -1

## Packet shape alone cannot admit a foreign victim, reused factory reference
## or lost pending insertion. GameSession supplies its already validated owners.
static func validate_bindings(state: Dictionary, actors: Dictionary, retired_ids: Dictionary,
		context: Dictionary, requests: Array, next_reference: int, expected_owner: String) -> String:
	var births := {}
	var population: Dictionary = context.get("corpse_object_population", {})
	for birth: Dictionary in population.get("executions", []):
		births[int(birth["source_reference"])] = birth
	var spatial := {}
	for row: Dictionary in context.get("corpse_objects", []):
		if row["producer"] == "corpse_fx":
			spatial[int(row["source_reference"])] = row
	if state.is_empty():
		if not spatial.is_empty():
			return "unopened native corpse FX retained orphaned spatial factory births"
		for birth: Dictionary in births.values():
			if str(birth["scope"]).begins_with("native-corpse:"):
				return "unopened native corpse FX lost its factory receipt history"
		return ""
	if state["owner"] != expected_owner:
		return "saved native corpse FX is bound to another content/class owner"
	var receipts: Dictionary = ActorState.decode_source_data(state["receipts"])
	var pending: Dictionary = ActorState.decode_source_data(state["pending"])
	var active: Array = ActorState.decode_source_data(state["effects"])
	var all_receipts := receipts.duplicate()
	for key: String in pending:
		var staged: Dictionary = pending[key]
		var effect: Dictionary = staged["effect"]
		var actor_id := int(effect["actor_id"])
		if retired_ids.has(actor_id):
			return "pending native corpse factory lost its live body owner"
		var found := false
		for request: Dictionary in requests:
			if request["actor_id"] == actor_id and request["source_reference"] == effect["source_reference"] \
					and request["generation"] == effect["generation"] and request["operation"] == staged["operation"] \
					and request["operand"] == staged["operand"]:
				found = true
				break
		if not found:
			return "pending native corpse delivery lost its durable source request"
		all_receipts[key] = {"actor_id": actor_id, "source_reference": effect["source_reference"],
			"generation": effect["generation"], "body": effect["body"],
			"operation": staged["operation"], "effect_reference": effect["effect_reference"],
			"operand": staged["operand"]}
		active.append(effect)
	var factory_refs := {}
	for receipt: Dictionary in all_receipts.values():
		var actor_id := int(receipt["actor_id"])
		if not actors.has(actor_id):
			return "native corpse receipt refers to an absent live/retired victim"
		var actor: Dictionary = actors[actor_id]
		var source: Dictionary = actor["native_source"]
		var runtime: Dictionary = ActorState.decode_source_data(source["runtime"])
		var corpse := _generation_corpse(runtime, source["corpse"], int(receipt["generation"]))
		if receipt["source_reference"] != source["reference"] or receipt["body"] != actor["native_type"] \
				or corpse.is_empty():
			return "native corpse receipt lost its actual victim/body/generation"
		if receipt.get("guard") == "accepted" and int(receipt.get("part", -1)) >= 0 \
				and (_generation_flags(runtime, source["corpse"], int(receipt["generation"])) \
					& PART_BITS[int(receipt["part"])]) == 0:
			return "native corpse controlled-part receipt lost its source episode flags"
		var reference := int(receipt["effect_reference"])
		if reference == 0:
			continue
		if reference >= next_reference or not births.has(reference):
			return "native corpse factory reference is absent or would be reissued"
		var type := 907 if receipt["operation"] == "post_animation_effect907" else \
			908 if receipt["operation"] == "body_effect_request" else int(receipt["operand"])
		var birth: Dictionary = births[reference]
		if birth["scope"] != "native-corpse:%d:%d" % [int(source["reference"]), int(corpse["generation"])] \
				or birth["offset"] != type or birth["type"] != type:
			return "native corpse factory birth lost its operation/victim provenance"
		factory_refs[reference] = true
	for birth: Dictionary in births.values():
		if str(birth["scope"]).begins_with("native-corpse:") \
				and not factory_refs.has(int(birth["source_reference"])):
			return "native corpse factory birth lost its durable receipt"
	var live := {}
	for effect: Dictionary in active:
		var reference := int(effect["effect_reference"])
		if not spatial.has(reference):
			return "live/pending native corpse factory lost its spatial insertion"
		var row: Dictionary = spatial[reference]
		if row["type"] != effect["type"] or row["position"] != effect["raw_position"] \
				or row["layer"] != effect["layer"] or row["support_ref"] != effect["support_ref"]:
			return "native corpse effect and actual spatial factory disagree"
		live[reference] = true
	if live.size() != spatial.size():
		return "native corpse spatial roster retained an expired/nonowned factory"
	return ""

func restore(state: Variant, source_time: float) -> Dictionary:
	var reason := validate_snapshot(state, source_time)
	if not reason.is_empty(): return _fail(reason)
	if state.is_empty():
		if _owner.is_empty(): return _fail("native corpse FX unopened restore requires a configured owner")
		_receipts.clear()
		_pending.clear()
		_effects.clear()
		_time = source_time
		return {"ok": true}
	if _owner.is_empty() or state["owner"] != _owner: return _fail("saved native corpse FX runtime owner differs")
	_receipts = ActorState.decode_source_data(state["receipts"])
	_effects.assign(ActorState.decode_source_data(state["effects"]))
	_pending = ActorState.decode_source_data(state["pending"])
	_time = source_time
	return {"ok": true}

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _f32(value: float) -> float:
	var exact := PackedFloat32Array([value])
	return exact[0]

func _fail(reason: String) -> Dictionary:
	error = reason
	return {"error": reason}
