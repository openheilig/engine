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
	print("native_motion_check\tfails=%d" % fails)
	finish(1 if fails else 0)

func _expect(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		printerr(message)
