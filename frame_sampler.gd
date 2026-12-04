extends RefCounted
## frame_sampler.gd -- per-frame frame-time sampler with percentiles.
##
## WHY THIS EXISTS. `debug_overlay.gd` refreshes a label every REFRESH seconds
## and keeps no samples, so the p95/p99 figures E3 and H1 declare cannot be
## computed from it. This collects one sample per frame and reduces them.
##
## WHAT IT CANNOT DO. GPU time is not observable here: godot 4 exposes process
## and physics monitors, and no GPU monitor is used. A GPU split needs MangoHud
## or similar, which is not installed. Report CPU numbers only.
##
## USAGE. This is RefCounted, not a Node, on purpose: main.gd owns the single
## per-frame entry point (R10.2), so it constructs the sampler and calls
## `_push(delta)` from its own _process. Nothing here has a _process of its own.
## `_push()` takes the delta explicitly so a check can drive it without a
## frame loop.

const DEFAULT_WARMUP: int = 120
const DEFAULT_SAMPLE: int = 1800

@export var warmup: int = DEFAULT_WARMUP
@export var sample: int = DEFAULT_SAMPLE
@export var output_path: String = "user://frame_samples.json"
## Samples above this many ms are listed with their frame index, so a stall can
## be tied to a streaming event instead of being reported as "somewhere".
@export var spike_ms: float = 33.34

var _phys: PackedFloat64Array = PackedFloat64Array()
var _frame: PackedFloat64Array = PackedFloat64Array()
## Wall-clock interval between pushes: the engine clamps `delta` (max physics
## steps per frame), so a long stall shows up only here at its true length.
var _wall: PackedFloat64Array = PackedFloat64Array()
var _last_usec: int = 0
var _ready_ms: int = 0
var _peak := {"static_bytes": 0, "video_bytes": 0, "texture_bytes": 0, "buffer_bytes": 0}
var _seen: int = 0
var _running: bool = false
var _spikes: Array[Dictionary] = []
enum Lane { MESH_DECODE, SURFACE_SUBMIT, FLOOR_SYNC, CROP_PIXELS }
static var enabled := false
static var counters := Vector4.ZERO
var _phases := [PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array()]

static func begin() -> int:
	return Time.get_ticks_usec() if enabled else 0

static func elapsed(lane: int, started: int) -> void:
	if started != 0:
		counters[lane] += (Time.get_ticks_usec() - started) * 0.001


func start() -> void:
	enabled = true
	counters = Vector4.ZERO
	for lane in 4:
		_phases[lane] = PackedFloat64Array()
	_phys.clear()
	_frame.clear()
	_wall.clear()
	_spikes.clear()
	_seen = 0
	_last_usec = Time.get_ticks_usec()
	_ready_ms = Time.get_ticks_msec()
	for key: String in _peak:
		_peak[key] = 0
	_running = true


func is_running() -> bool:
	return _running


## Warmup frames are discarded, then samples are collected until the window
## closes. Returns true on the frame that completes the window.
func _push(delta: float) -> bool:
	if not _running:
		return false
	_seen += 1
	var now := Time.get_ticks_usec()
	var wall_ms := float(now - _last_usec) / 1000.0
	_last_usec = now
	var measured := counters
	counters = Vector4.ZERO
	if _seen <= warmup:
		return false
	_phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	var ms: float = delta * 1000.0
	_frame.append(ms)
	_wall.append(wall_ms)
	for lane in 4:
		_phases[lane].append(measured[lane])
	_sample_memory()
	if maxf(ms, wall_ms) > spike_ms:
		_spikes.append({"frame": _seen, "ms": ms, "wall_ms": wall_ms, "t_ms": Time.get_ticks_msec()})
	if _frame.size() < sample:
		return false
	_running = false
	enabled = false
	_write()
	return true


func _sample_memory() -> void:
	for pair: Array in [["static_bytes", Performance.MEMORY_STATIC],
			["video_bytes", Performance.RENDER_VIDEO_MEM_USED],
			["texture_bytes", Performance.RENDER_TEXTURE_MEM_USED],
			["buffer_bytes", Performance.RENDER_BUFFER_MEM_USED]]:
		_peak[pair[0]] = maxi(int(_peak[pair[0]]), int(Performance.get_monitor(pair[1])))


func report() -> Dictionary:
	return {
		"physics_ms": percentiles(_phys),
		"frame_ms": percentiles(_frame),
		"wall_ms": percentiles(_wall),
		"rig_mesh_decode_ms": percentiles(_phases[0]),
		"rig_surface_submit_cpu_ms": percentiles(_phases[1]),
		"floor_sync_cpu_ms": percentiles(_phases[2]),
		"actor_crop_pixels": percentiles(_phases[3]),
		"warmup_frames": warmup,
		"sample_frames": sample,
		"gpu_split": "unavailable",
		"spike_ms_threshold": spike_ms,
		"spikes": _spikes,
		# Bounded-memory evidence is the peak over the window; VRAM is Godot's
		# own accounting of its allocations, not the driver's total.
		"peak_memory": _peak.duplicate(),
		"ready_ms_since_start": _ready_ms,
		"process": process_identity(),
	}


## What the numbers were measured on: one run's numbers mean nothing without it.
static func process_identity() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var window_size := tree.root.size if tree != null and tree.root != null else Vector2i.ZERO
	return {
		"pid": OS.get_process_id(),
		"engine": Engine.get_version_info()["string"],
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"cpu": "%s x%d" % [OS.get_processor_name(), OS.get_processor_count()],
		"display_server": DisplayServer.get_name(),
		"adapter": "%s / %s" % [RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_name()],
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"vsync_mode": DisplayServer.window_get_vsync_mode() if DisplayServer.get_name() != "headless" else -1,
		"window_size": [window_size.x, window_size.y],
		"max_physics_steps_per_frame": Engine.max_physics_steps_per_frame,
		"profile_cache": OS.get_environment("OPENHEILIG_PROFILE_CACHE"),
		"profile_refresh": OS.get_environment("OPENHEILIG_PROFILE_REFRESH"),
	}


func _write() -> void:
	if output_path.is_empty():
		return
	var f: FileAccess = FileAccess.open(output_path, FileAccess.WRITE)
	if f == null:
		push_error("frame_sampler: cannot open %s" % output_path)
		return
	f.store_string(JSON.stringify(report(), "  "))
	f.close()


## Nearest-rank percentiles. An empty set returns {}, so a caller cannot read a
## zero percentile out of a run that collected nothing.
static func percentiles(values: PackedFloat64Array) -> Dictionary:
	if values.is_empty():
		return {}
	var sorted: PackedFloat64Array = values.duplicate()
	sorted.sort()
	var last: int = sorted.size() - 1
	return {
		"n": float(sorted.size()),
		"p50": sorted[_rank(last, 0.50)],
		"p95": sorted[_rank(last, 0.95)],
		"p99": sorted[_rank(last, 0.99)],
		"max": sorted[last],
	}


static func _rank(last: int, q: float) -> int:
	var rank: float = ceil(q * float(last + 1))
	return clampi(int(rank) - 1, 0, last)
