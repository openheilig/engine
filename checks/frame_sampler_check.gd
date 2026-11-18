extends "res://checks/check.gd"
## FrameSampler's percentile and window maths.
##   godot --headless --path . --script res://checks/frame_sampler_check.gd
##
## WHY. E3 and H1 declare p95/p99 frame figures, and the sampler is the only
## thing that can produce them. A percentile silently off by one index would
## understate stalls, which is the failure those tasks exist to catch.
const FrameSampler := preload("res://frame_sampler.gd")


func _init() -> void:
	super()

	# A run that collected nothing is unknown, not perfect.
	expect(FrameSampler.percentiles(PackedFloat64Array()).is_empty(),
		"empty samples yield an empty report, not zeros")

	var one: PackedFloat64Array = PackedFloat64Array([7.0])
	var p1: Dictionary = FrameSampler.percentiles(one)
	for k: String in ["p50", "p95", "p99", "max"]:
		expect(is_equal_approx(float(p1[k]), 7.0), "single sample %s is 7.0" % k)

	# 1..100: nearest-rank p95 is the 95th value, p99 the 99th.
	var hundred: PackedFloat64Array = PackedFloat64Array()
	for i: int in range(1, 101):
		hundred.append(float(i))
	var p100: Dictionary = FrameSampler.percentiles(hundred)
	expect(is_equal_approx(float(p100["n"]), 100.0), "n is the sample count")
	expect(is_equal_approx(float(p100["p50"]), 50.0), "p50 of 1..100 is 50")
	expect(is_equal_approx(float(p100["p95"]), 95.0), "p95 of 1..100 is 95")
	expect(is_equal_approx(float(p100["p99"]), 99.0), "p99 of 1..100 is 99")
	expect(is_equal_approx(float(p100["max"]), 100.0), "max of 1..100 is 100")

	# Unsorted input is sorted, and the caller's array is left alone.
	var messy: PackedFloat64Array = PackedFloat64Array([3.0, 1.0, 2.0])
	var pmessy: Dictionary = FrameSampler.percentiles(messy)
	expect(is_equal_approx(float(pmessy["max"]), 3.0),
		"unsorted input is sorted, so max is the largest")
	expect(messy[0] == 3.0, "percentiles does not mutate the caller's array")

	# Window: warmup is discarded, then exactly `sample` frames are kept.
	var s: FrameSampler = FrameSampler.new()
	s.warmup = 3
	s.sample = 4
	s.output_path = ""
	s.start()
	for i: int in range(3):
		expect(not s._push(0.016), "warmup frame %d does not close the window" % i)
	expect(s._frame.size() == 0, "no sample is kept during warmup")
	var done: bool = false
	for i: int in range(4):
		done = s._push(0.016)
		if i < 3:
			expect(not done, "sample frame %d is not the last" % i)
	expect(done, "the sample-th frame closes the window")
	expect(s._frame.size() == 4, "exactly `sample` frames are kept")
	expect(not s.is_running(), "the sampler stops at the end of the window")
	expect(not s._push(0.016), "frames after the window are ignored")
	# A stall must be listed with its frame index, not just counted.
	var spike_sampler: FrameSampler = FrameSampler.new()
	spike_sampler.warmup = 0
	spike_sampler.sample = 2
	spike_sampler.output_path = ""
	spike_sampler.spike_ms = 10.0
	spike_sampler.start()
	spike_sampler._push(0.005)
	spike_sampler._push(0.050)
	var sp: Array = spike_sampler.report()["spikes"]
	expect(sp.size() == 1, "exactly one spike is listed")
	expect(int(sp[0]["frame"]) == 2, "the spike carries its frame index")
	expect(is_equal_approx(float(sp[0]["ms"]), 50.0), "the spike carries its duration")
	var rep: Dictionary = s.report()
	expect(String(rep["gpu_split"]) == "unavailable",
		"report states the GPU split is unavailable rather than omitting it")

	finish(0)
