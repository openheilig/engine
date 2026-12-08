## drive.gd -- script the port with retail's own autopilot grammar, so one
## step list drives both engines and the two can be compared at the same
## moment rather than at two moments nobody wrote down.
##
##   godot --resolution 1024x768 --path . -- \
##       --drive="1000 click 512 300; 2000 key iso_right 1500" \
##       --shots=0,2000,5000 --drive-out=/tmp/drive-x/port
##
## The grammar is `ms verb args`, semicolon-separated, taken verbatim from
## analysis/tools/shim/autopilot.c so a script written for retail runs here
## unchanged. Two deliberate divergences, both additive:
##
##   key NAME [MS]  -- retail's `key` is press+release. Here NAME is an Input
##                     Map ACTION (iso_left/iso_right/iso_up/iso_down) or a
##                     Godot key name, and the optional MS holds it down.
##                     Panning is read by IsoCamera through Input.get_vector,
##                     which samples HELD state -- a press+release inside one
##                     frame moves the camera by nothing at all.
##   text           -- not implemented. The port takes no typed input; a
##                     script using it fails loudly rather than silently
##                     doing nothing.
##
## Actions are injected as InputEventAction rather than as key events on
## purpose: project.godot binds panning to *physical* keycodes, so a synthetic
## InputEventKey would have to reproduce that mapping and would go stale the
## day somebody rebinds a key. InputEventAction updates the same action state
## Input.get_vector reads, and cannot disagree with the Input Map.
##
## ponytail: no alignment, no retry, no per-frame video. Shots are "the first
## frame at or after ms" and the line printed for each says the ms actually
## reached, so a slow settle is visible instead of averaged away.
class_name Drive
extends RefCounted

## Retail's glReadPixels grab is hard-coded to 1024x768 (autopilot.c shot_w /
## shot_h). Comparing a port frame of any other size against it compares
## nothing -- png_delta.py refuses on a size mismatch, and a human eyeballing
## two differently-framed pictures is worse than refusing. So --shots= is
## gated on this exact size.
const RETAIL_W := 1024
const RETAIL_H := 768

## How long to keep rendering after the last step and the last shot. Without
## it the process quits on the same frame it captured, and a shot scheduled at
## the very end races the quit.
const TAIL_MS := 300


static func wanted(argv: Array) -> bool:
	for a: String in argv:
		if a.begins_with("--drive=") or a.begins_with("--shots="):
			return true
	return false


static func _flag(argv: Array, prefix: String, fallback: String) -> String:
	for a: String in argv:
		if a.begins_with(prefix):
			return a.trim_prefix(prefix)
	return fallback


## "1000 click 512 300; 2500 key iso_right 1500" -> [{ms, verb, args}, ...],
## sorted by ms. A malformed step is fatal: a driver that silently drops the
## one step the run was about produces a capture of nothing happening, which
## is indistinguishable from the bug it was launched to find.
static func parse(script: String) -> Array[Dictionary]:
	var steps: Array[Dictionary] = []
	for raw in script.split(";", false):
		var f := raw.strip_edges().split(" ", false)
		if f.is_empty():
			continue
		if f.size() < 2 or not f[0].is_valid_int():
			printerr("drive\tmalformed step (want `ms verb args`): %s" % raw.strip_edges())
			return []
		var step := {"ms": int(f[0]), "verb": f[1], "args": f.slice(2)}
		var error := validate_step(step)
		if error != "":
			printerr("drive\t%s: %s" % [error, raw.strip_edges()])
			return []
		step["order"] = steps.size()
		steps.append(step)
	steps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["ms"] < b["ms"] or (a["ms"] == b["ms"] and a["order"] < b["order"]))
	for step: Dictionary in steps:
		step.erase("order")
	return steps


static func validate_step(step: Dictionary) -> String:
	if not step.has("ms") or not step.has("verb") or not step.has("args") \
			or not (step["ms"] is int or step["ms"] is float) \
			or not is_finite(float(step["ms"])) or step["ms"] != int(step["ms"]) \
			or step["ms"] < 0 or not step["verb"] is String:
		return "malformed step identity"
	var args: Variant = step["args"]
	if not (args is Array or args is PackedStringArray):
		return "step args must be an array"
	for value: Variant in args:
		if not value is String or value.is_empty() or ";" in value \
				or " " in value or "\n" in value or "\r" in value:
			return "step args must be nonempty single tokens"
	match step["verb"]:
		"move", "click", "hold":
			if args.size() != 2 or not args[0].is_valid_float() or not args[1].is_valid_float() \
					or not is_finite(float(args[0])) or not is_finite(float(args[1])):
				return "mouse step wants two finite coordinates"
		"release":
			if not args.is_empty():
				return "release takes no arguments"
		"wheel":
			if args.size() < 1 or args.size() > 2 or args[0] not in ["4", "5"] \
					or (args.size() == 2 and (not args[1].is_valid_int() or int(args[1]) < 1)):
				return "wheel wants 4/5 and an optional positive repeat count"
		"key":
			if args.size() < 1 or args.size() > 2 \
					or (args.size() == 2 and (not args[1].is_valid_int() or int(args[1]) < 0)):
				return "key wants NAME and an optional nonnegative hold duration"
			if not InputMap.has_action(StringName(args[0])) \
					and OS.find_keycode_from_string(args[0]) == KEY_NONE:
				return "unknown key/action"
		_:
			return "unsupported input verb %s" % step["verb"]
	return ""


static func _mouse(pos: Vector2, button: int, pressed: bool, mask: int) -> void:
	var e := InputEventMouseButton.new()
	e.position = pos
	e.global_position = pos
	e.button_index = button
	e.pressed = pressed
	e.button_mask = mask
	Input.parse_input_event(e)


static func _motion(from: Vector2, to: Vector2, mask: int) -> void:
	var e := InputEventMouseMotion.new()
	e.position = to
	e.global_position = to
	e.relative = to - from
	e.button_mask = mask
	Input.parse_input_event(e)


## Input.action_press/release, NOT parse_input_event(InputEventAction). A
## synthetic InputEventAction propagates through the SceneTree to _input
## handlers but never reaches the singleton's own action state, so
## Input.get_vector -- which is how IsoCamera pans -- keeps reading zero.
## Measured: a 1200ms `key iso_right` through InputEventAction moved the camera
## by 0.25% of pixels, i.e. by nothing but the hero's own animation.
static func _action(name: String, pressed: bool) -> void:
	if pressed:
		Input.action_press(StringName(name), 1.0)
	else:
		Input.action_release(StringName(name))


static func _key(name: String, pressed: bool) -> void:
	var code := OS.find_keycode_from_string(name)
	if code == KEY_NONE:
		printerr("drive\tunknown key/action: %s" % name)
		return
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)


## Owns one timeline and its PNGs, but returns ownership of the result/quit.
## Input is dispatched before _process, flushed, then allowed to simulate and
## render. The optional callback reads live state at frame_post_draw, with no
## input or additional frame between that read and the associated PNG.
static func run(host: Node, argv: Array, before_capture: Callable = Callable()) -> Dictionary:
	var out := _flag(argv, "--drive-out=", "/tmp/drive/port")
	var script := _flag(argv, "--drive=", "")
	var shots: Array[int] = []
	for token in _flag(argv, "--shots=", "").split(",", false):
		if not token.strip_edges().is_valid_int() or int(token.strip_edges()) < 0:
			return {"ok": false, "error": "--shots= requires nonnegative integer times"}
		var ms := int(token.strip_edges())
		if ms in shots:
			return {"ok": false, "error": "duplicate shot time"}
		shots.append(ms)
	shots.sort()
	var steps := parse(script)
	if script != "" and steps.is_empty():
		return {"ok": false, "error": "invalid input script"}
	if steps.is_empty() and shots.is_empty():
		return {"ok": false, "error": "empty drive selection"}
	if not shots.is_empty():
		var size := host.get_viewport().get_visible_rect().size
		if int(size.x) != RETAIL_W or int(size.y) != RETAIL_H:
			return {"ok": false, "error": "shots require a 1024x768 viewport"}
		if DirAccess.make_dir_recursive_absolute(out) != OK:
			return {"ok": false, "error": "cannot create output directory %s" % out}
	if not await host._await_settled():
		return {"ok": false, "error": "world did not finish loading"}
	# Scenario runs pass --settle-frames: the world can settle after a varying number
	# of frames, so run a fixed count, then start the timeline from a rebased clock.
	var settle_frames := int(_flag(argv, "--settle-frames=", "0"))
	for _settle in settle_frames:
		await host.get_tree().process_frame
	if settle_frames > 0:
		host.begin_scenario_timeline()

	var frame_clock := "--drive-clock=frames" in argv
	const FRAME_MS := 1000.0 / 60.0
	var t0 := Time.get_ticks_msec()
	# Timeline times are relative to t0; printing it lets a frame sampler's
	# engine-relative tick be mapped onto the timeline.
	print("drive-start-ms=%d" % t0)
	var frames := 0
	var last_ms := 0
	for step: Dictionary in steps:
		last_ms = maxi(last_ms, int(step["ms"]))
		if step["verb"] == "key" and step["args"].size() == 2:
			last_ms = maxi(last_ms, int(step["ms"]) + int(step["args"][1]))
	for ms: int in shots:
		last_ms = maxi(last_ms, ms)
	var si := 0
	var shi := 0
	var mask := 0
	var pos := Vector2(RETAIL_W, RETAIL_H) * 0.5
	var releases: Array[Dictionary] = []
	var captures: Array[Dictionary] = []
	print("drive\tsteps=%d\tshots=%d\tout=%s%s" % [steps.size(), shots.size(), out,
		"\tclock=frames" if frame_clock else ""])
	while true:
		await host.get_tree().process_frame
		if not is_instance_valid(host):
			return {"ok": false, "error": "drive host was freed"}
		frames += 1
		var t := int(round(frames * FRAME_MS)) if frame_clock \
			else Time.get_ticks_msec() - t0
		while si < steps.size() and int(steps[si]["ms"]) <= t:
			var step: Dictionary = steps[si]
			var args: PackedStringArray = step["args"]
			match String(step["verb"]):
				"move", "click", "hold":
					var target := Vector2(float(args[0]), float(args[1]))
					_motion(pos, target, mask)
					pos = target
					if step["verb"] == "click":
						_mouse(pos, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
						_mouse(pos, MOUSE_BUTTON_LEFT, false, 0)
					elif step["verb"] == "hold":
						mask = MOUSE_BUTTON_MASK_LEFT
						_mouse(pos, MOUSE_BUTTON_LEFT, true, mask)
				"release":
					mask = 0
					_mouse(pos, MOUSE_BUTTON_LEFT, false, 0)
				"wheel":
					var button := MOUSE_BUTTON_WHEEL_UP if int(args[0]) == 4 else MOUSE_BUTTON_WHEEL_DOWN
					for _i in int(args[1]) if args.size() > 1 else 1:
						_mouse(pos, button, true, 0)
						_mouse(pos, button, false, 0)
				"key":
					var key_name := args[0]
					var action := InputMap.has_action(StringName(key_name))
					if action:
						_action(key_name, true)
					else:
						_key(key_name, true)
					var hold_ms := int(args[1]) if args.size() > 1 else 0
					releases.append({"ms": t + hold_ms,
						"name": key_name, "action": action})
			si += 1
			print("drive\tt=%d\t%s %s" % [t, step["verb"], " ".join(args)])
		var held: Array[Dictionary] = []
		for release: Dictionary in releases:
			if int(release["ms"]) <= t:
				if bool(release["action"]):
					_action(String(release["name"]), false)
				else:
					_key(String(release["name"]), false)
			else:
				held.append(release)
		releases = held
		Input.flush_buffered_events()
		await RenderingServer.frame_post_draw
		if not is_instance_valid(host):
			return {"ok": false, "error": "drive host was freed before capture"}
		while shi < shots.size() and shots[shi] <= t:
			var want: int = shots[shi]
			var capture := {"shot_ms": want, "at_ms": t, "frame": frames,
				"completed_steps": si, "image": "port-%d.png" % want}
			if before_capture.is_valid():
				var result: Variant = before_capture.call(capture)
				if not result is Dictionary or not result.has("state"):
					return {"ok": false, "captures": captures,
						"error": str(result.get("error", "invalid capture callback"))
						if result is Dictionary else "invalid capture callback result"}
				capture["state"] = result["state"]
			var path := out.path_join(capture["image"])
			var error := host.get_viewport().get_texture().get_image().save_png(path)
			print("shot\t%s\twant=%d\tat=%d\t%s" % [path, want, t, error_string(error)])
			if error != OK:
				return {"ok": false, "captures": captures,
					"error": "required PNG write failed: %s" % path}
			captures.append(capture)
			shi += 1
		if si >= steps.size() and shi >= shots.size() and releases.is_empty() \
				and t > last_ms + TAIL_MS:
			break
	return {"ok": true, "captures": captures}
