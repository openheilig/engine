extends "res://checks/check.gd"
## Observable control lifecycle: queued promotion, interruption and continuation.
const Common := preload("res://formats/common.gd")
var fails := 0

func _init() -> void:
	super()
	var motion_script: Script = load("res://world/actor_motion.gd")
	var models := Sacred.Models.new(Sacred.Pak.new(Sacred.find_install().path_join("pak/models.pak")))
	var motion: RefCounted = motion_script.new()
	var body := models.index_of("SERAPHIM.GRN")
	for row: Array in [[114, 2984, 0.7362629771232605], [139, 2982, 0.5601699948310852]]:
		var descriptor := models.native_motion_metadata(body, int(row[0]))
		_expect(descriptor.get("entry") == row[1] and descriptor.get("release_property", -1.0) == row[2],
			"the mounted ranged clip resolves its exact overlaid property 8")
	for row: Array in [[28, Vector4(0.6314669847488403, 0.05882500112056732, 0, 0)],
			[41, Vector4(0.5, 9.999999974752427e-07, 0, 0)], [114, Vector4.ZERO]]:
		var descriptor := models.native_motion_metadata(body, int(row[0]))
		_expect(descriptor.get("footfall_phases") == row[1],
			"mounted motion %d keeps its exact four authored footfall phases" % row[0])
	var steps := ActorMotion.new()
	steps.configure(models, body, 1, 2, 1.25, 1.0)
	steps.step(1, true, 0.0, 125, 1.0, 2)
	_expect(steps.footfalls(0.1) == 0, "a queued run cannot sound over active idle")
	steps.advance(0.2)
	var run_duration: float = steps.descriptor(41)["duration"]
	steps.active_time = run_duration * 0.49
	var interval := run_duration / steps.active_rate
	_expect(steps.footfalls(interval * 0.02) == 1, "crossing the run midpoint produces one step")
	steps.active_time = run_duration * 0.99
	_expect(steps.footfalls(interval * 0.02) == 1, "wrapping to the early run marker produces one step")
	steps.active_time = run_duration * 0.51
	_expect(steps.footfalls(interval * 0.02) == 0, "a passed marker does not repeat")
	_expect(motion.configure(models, body, 1, 2, 1.25, 1.0) == "", "real authored motion headers must configure")
	var initial: int = motion.active
	motion.step(1, true, 0.0, 125, 1.0, 2)
	_expect(motion.active == initial and motion.queued == 41, "direct start must queue the authored RUN without instant promotion")
	motion.advance(0.05)
	var phase: float = motion.queued_time
	motion.step(2, true, 0.01, 125, 1.0, 2)
	_expect(motion.queued_time > phase and motion.queued == 41, "same-motion continuation must preserve, not restart, the queued control")
	motion.advance(0.07)
	_expect(motion.active == 41 and motion.queued == 0 and motion.active_time > 0.0, "deadline promotion must retain the new control's elapsed phase")
	motion.step(2, true, 0.0, 125, 1.0, 1)
	_expect(motion.active == 28 and motion.queued == 0 and motion.active_time == 0.0, "direct mode change is an immediate native replacement, not another blend")
	motion.step(2, false, 0.0, 125, 1.0, 2)
	_expect(motion.active == 28 and motion.queued == 41, "ordinary continuation must blend the new authored RUN")
	_expect(is_equal_approx(motion.blend_duration, 0.16), "ordinary continuation divides its nominal blend by the actual stat factor")
	motion.step(3, false, 0.0, 125, 1.0, 2)
	_expect(motion.active == 41 and motion.queued == 2, "stop must promote the interrupted secondary before queuing IDLE")
	motion.advance(motion.blend_left - 0.000001)
	_expect(motion.active == 41 and motion.queued == 2, "stop retains both controls before the float32 deadline")
	var promoted_phase: float = motion.queued_time
	motion.advance(0.000002)
	_expect(motion.active == 2 and motion.queued == 0 and motion.active_time > promoted_phase,
		"stop promotes after the actual deadline without resetting earned phase")
	var idle_time: float = motion.active_time
	motion.step(0, false, 0.05, 125, 1.0, 2)
	_expect(motion.active_time > idle_time, "idle simulation advances its retained control rather than reseeking a fitted phase")
	var retained: Dictionary = motion.snapshot()
	var invalid: Dictionary = retained.duplicate(true)
	invalid["queued_time"] = Common.float64_hex(1.0)
	_expect(motion.restore(invalid) != "" and motion.snapshot() == retained,
		"invalid absent-secondary state must refuse transactionally")
	# One representable double beyond a real authored wrap boundary. Decimal
	# JSON can move it below the boundary, changing the restored pose by a loop.
	var duration: float = models.native_motion_metadata(body, motion.active)["duration"]
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, duration)
	bytes.encode_u64(0, bytes.decode_u64(0) + 1)
	motion.active_time = bytes.decode_double(0)
	var wrapped: float = motion.active_local()
	var path := "user://_native_motion_check/save.json"
	_expect(SaveStore.save(path, {"schema": SaveState.SCHEMA, "motion": motion.snapshot()}) == "",
		"native phase boundary writes to disk")
	var restored := ActorMotion.new()
	restored.configure(models, body, 1, 2, 1.25, 1.0)
	var stored := SaveStore.load(path)
	_expect(restored.restore(stored["motion"]) == "" and restored.active_time == motion.active_time \
		and restored.active_local() == wrapped and wrapped < 0.000001,
		"disk JSON preserves the exact side and phase of the authored loop boundary")
	motion.advance(0.000001)
	restored.advance(0.000001)
	_expect(restored.snapshot() == motion.snapshot(), "restored phase continues bit-exactly")
	var ordinary: ActorMotion = motion_script.new()
	_expect(ordinary.configure(models, body, 1, 2, 1.25, 0.5) == "", "ordinary factor actor configures")
	ordinary.step(1, false, 0.0, 125, 0.5, 2)
	_expect(is_equal_approx(ordinary.blend_duration, PackedFloat32Array([0.2])[0]),
		"ordinary start applies actor multiplier in both caller and setter, with a float32 duration cap")
	var direct_start: ActorMotion = motion_script.new()
	direct_start.configure(models, body, 1, 2, 1.25, 0.5)
	direct_start.step(1, true, 0.0, 125, 0.5, 2)
	_expect(direct_start.queued_rate > ordinary.queued_rate,
		"direct start factor one differs from the ordinary effective statistic")
	direct_start.advance(0.05)
	var active_phase: float = direct_start.active_time
	var secondary_phase: float = direct_start.queued_time
	var secondary_rate: float = direct_start.queued_rate
	direct_start.step(2, true, 0.0, 150, 0.5, 2)
	_expect(direct_start.active_time == active_phase and direct_start.queued_time == secondary_phase
		and direct_start.queued_rate == secondary_rate,
		"translation builder rate refresh preserves both phases and does not refresh the secondary")
	var refreshed_rate: float = direct_start.active_rate
	direct_start.advance(0.01)
	_expect(is_equal_approx(direct_start.active_time - active_phase, refreshed_rate * 0.01),
		"a rate refresh advances from earned phase, not a retroactively rescaled epoch")
	var sim := Sim.new()
	var registry := ActorRegistry.new()
	var actor := registry.get_actor(registry.spawn(0, Vector2.ZERO, 1, 1))
	actor.native_motion = ordinary
	var sim_clock: float = ordinary.elapsed
	sim.tick_once(registry, Vector2.ZERO, 0.025)
	_expect(is_equal_approx(ordinary.elapsed - sim_clock, 0.025),
		"one committed idle/no-navigation simulation step advances its native control exactly once")
	var novice: RefCounted = motion_script.new()
	_expect(novice.configure(models, models.index_of("NOVIZIN02.GRN"), 1, 1, 1.25, 1.0) == "", "novice must use native availability fallbacks")
	_expect(novice.select(1) == 27 and novice.mode == 1, "absent armed WALK must resolve through the authored unarmed WALK, not geometry matching")
	# Gold mode13 pistol column, 00015.c dword_87938E0[20*row+13]: idle235,
	# walk237, run238 and real attack241, mounted on DWARF.GRN entry722.
	var dwarf: int = models.index_of("DWARF.GRN")
	_expect(dwarf == 722, "the Dwarf stays the mounted DWARF.GRN entry722")
	_expect(models.native_motion_metadata(dwarf, 237)["footfall_phases"] == Vector4.ZERO
		and models.native_motion_metadata(dwarf, 238)["footfall_phases"] == Vector4.ZERO,
		"Dwarf mode13 walk237/run238 keep their authored zero contact phases")
	var pistol: ActorMotion = motion_script.new()
	_expect(pistol.configure(models, dwarf, 13, 2, 1.25, 1.0) == "" and pistol.active == 235,
		"configure13 lands the exact table idle235, not arithmetic slot14")
	_expect(pistol.select(0) == 235 and pistol.select(1) == 237 and pistol.select(2) == 238,
		"mode13 selects the exact table walk237 and run238 through the existing API")
	pistol.step(1, true, 0.0, 125, 1.0, 2)
	_expect(pistol.queued == 238, "direct mode13 start queues the authored run238")
	pistol.advance(0.3)
	_expect(pistol.active == 238, "mode13 run238 promotes within its blend deadline")
	pistol.advance(0.05)
	_expect(pistol.action_name() == "RUN" and pistol.footfalls(0.05) == 0,
		"promoted mode13 run names RUN and admits only its authored zero contacts")
	pistol.step(2, true, 0.0, 125, 1.0, 1)
	_expect(pistol.active == 237, "direct mode change replaces with the exact walk237")
	pistol.advance(0.02)
	_expect(pistol.action_name() == "WALK" and pistol.footfalls(0.01) == 0,
		"the composed walk237 names WALK and counts only its authored zero contacts")
	var attack241: Dictionary = pistol.descriptor(241)
	_expect(not attack241.is_empty() and float(attack241["duration"]) > 0.0,
		"the real attack241 descriptor is present without entering melee")
	var refusal_state: Dictionary = pistol.snapshot()
	var draw_calls: Array[int] = []
	var ambient_draw := func() -> int:
		draw_calls.append(1)
		return 0
	_expect(pistol.select_attack(1, 0, 0, 0x40, ambient_draw) == 0 and draw_calls.is_empty()
		and not pistol.error.is_empty() and pistol.snapshot() == refusal_state,
		"mode13 ordinary attack refusal consumes no draws or mutation")
	_expect(SaveState._validate_motion_fields(pistol.snapshot()) == "",
		"the structural fragment admits the normalized saved mode13")
	var refused14: Dictionary = pistol.snapshot().duplicate(true)
	refused14["weapon_mode"] = 14
	_expect(SaveState._validate_motion_fields(refused14) != "",
		"the structural fragment still refuses weapon_mode14")
	var pistol_restored: ActorMotion = motion_script.new()
	_expect(pistol_restored.configure(models, dwarf, 13, 2, 1.25, 1.0) == "",
		"mode13 actor configures for restore")
	var path13 := "user://_native_motion_check/save13.json"
	_expect(SaveStore.save(path13, {"schema": SaveState.SCHEMA, "motion": pistol.snapshot()}) == "",
		"mode13 control writes to disk")
	var stored13 := SaveStore.load(path13)
	_expect(pistol_restored.restore(stored13["motion"]) == ""
		and pistol_restored.snapshot() == pistol.snapshot(),
		"mode13 control round-trips bit-exactly including its sampled identity")
	var foreign13: ActorMotion = motion_script.new()
	_expect(foreign13.configure(models, body, 13, 2, 1.25, 1.0) != "" and foreign13.active == 0,
		"a body without authored mode13 slots refuses configure rather than falling back")
	var refused_mode14: ActorMotion = motion_script.new()
	_expect(refused_mode14.configure(models, dwarf, 14, 2, 1.25, 1.0) != ""
		and refused_mode14.active == 0, "configure still refuses weapon_mode14")
	var snake: ActorMotion = motion_script.new()
	_expect(snake.configure(models, models.index_of("SNAKE_01.GRN"), 0, 1, 1.0, 1.0).is_empty()
		and snake.active == 0 and snake.validate_snapshot(snake.snapshot()).is_empty(),
		"the owned walk-only snake can start and save without an idle control")
	snake.step(1, false, 0.05, 100, 1.0, 1)
	_expect(snake.active == 27 and snake.queued == 0 and snake.validate_snapshot(snake.snapshot()).is_empty(),
		"the first walk creates an active control instead of blending from a nonexistent pose")
	print("native_motion_check\tfails=%d" % fails)
	finish(1 if fails else 0)

func _expect(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		printerr(message)
