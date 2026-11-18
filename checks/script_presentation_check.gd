extends "res://checks/check.gd"
## Owned-resource behavioral and actual framebuffer regression. Run with a real
## rendering backend; dummy/headless rendering is refused, not called pixel proof.
## No retained captions, fonts, glyphs or screenshots are embedded/written.
const View := preload("res://view/script_presentation.gd")
const Elements := preload("res://formats/ui_elements.gd")
const HEADLINE := {"kind": "InfoPlayer", "mode": 1, "resource_key": "res:CHAP_01",
	"audio_event": 9, "audio_subtype": 201, "audio_value": 1,
	"event": 11, "action": 16, "font": 3, "color": 0}
const FADE := {"kind": "InfoPlayer", "mode": 7, "event": 19,
	"subtype": 4, "value": 0, "parameter": 0}
const CINEMATIC := {"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 1}
const PLAY := {"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 0}
var viewport: SubViewport
var presentation: View

func _init() -> void:
	super()
	allow_frames(30000)
	call_deferred("_exercise")

func _exercise() -> void:
	if not expect(RenderingServer.get_rendering_device() != null or DisplayServer.get_name() != "headless",
			"requires a real graphical renderer, not dummy headless framebuffer"):
		finish(1)
		return
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "requires owned retail install"):
		finish(1)
		return
	viewport = SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var background := ColorRect.new()
	background.color = Color.WHITE
	background.size = Vector2(1024, 768)
	viewport.add_child(background)
	presentation = View.new()
	viewport.add_child(presentation)
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var configured: Dictionary = presentation.configure_retail(install,
		SettingsCfg.new(install.path_join("settings.cfg")), Elements.new(install, pak))
	if not expect(configured["ok"], "owned presentation admission: %s" % configured["error"]):
		finish(1)
		return
	expect(configured["nominal"] == 21 and not configured["metric_qualification"].is_empty(),
		"native nominal/font backend qualification is explicit")
	var authored := "Authored start<n>" + "W".repeat(100) + "<n>Authored end"
	var segmented: Dictionary = presentation._segments(authored)
	expect(segmented["error"].is_empty() \
		and "".join(segmented["texts"]) == "Authored start\n" + "W".repeat(100) + "\nAuthored end",
		"headline markup and width splitting preserve every visible character")
	expect(segmented["texts"].size() > 1, "authored wide headline exercises a raw substring boundary")
	var visible := ""
	for segment: String in segmented["texts"]:
		var layout: Dictionary = presentation._headline_layout(segment)
		for index in layout["lines"].size():
			if index > 0:
				visible += "\n"
			for token: Dictionary in layout["lines"][index]["tokens"]:
				visible += str(token["char"])
	expect(visible == "Authored start\n" + "W".repeat(100) + "\nAuthored end",
		"split headline layouts preserve authored glyphs and both newline boundaries")
	var decorated := "Authored<color=FF123456> color\\r  space\\n\\gFF65432100000001<n>end"
	var decorated_segments: Dictionary = presentation._segments(decorated)
	if expect(decorated_segments["error"].is_empty() and decorated_segments["texts"].size() == 1,
			"short authored color/icon/spacing text admits without a width split"):
		var admitted: String = decorated_segments["texts"][0]
		var units: Array[Dictionary] = presentation._units(admitted)
		var characters := ""
		var icons := 0
		var boundaries_match := true
		for unit: Dictionary in units:
			if unit.has("icon"):
				icons += 1
				boundaries_match = boundaries_match \
					and admitted.substr(int(unit["start"]), 18) == "\\gFF65432100000001" \
					and int(unit["icon"]) == 1
			else:
				characters += str(unit["char"])
				boundaries_match = boundaries_match \
					and admitted.substr(int(unit["start"]), 1) == unit["char"]
		expect(characters == "Authored color  space\nend" and icons == 1 and boundaries_match,
			"normalized markup and backslash controls retain visible units and their raw boundaries")
	var empty: Dictionary = presentation.presentation_snapshot()
	var bad: Dictionary = FADE.duplicate()
	bad["value"] = 1
	expect(not presentation.handle_effect(bad).is_empty(), "unassigned fade1 form refuses")
	bad = CINEMATIC.duplicate()
	bad["value"] = true
	expect(not presentation.handle_effect(bad).is_empty(), "boolean is not source numeric mode1")
	bad = HEADLINE.duplicate()
	bad["item"] = 201
	expect(not presentation.handle_effect(bad).is_empty(), "invented UI201 field refuses")
	expect(not presentation.handle_effect({"kind": "InfoPlayer", "mode": 100, "movie_mode": 3}).is_empty(),
		"Movie100 remains parent-owned")
	expect(presentation.presentation_snapshot() == empty, "refusal cannot mutate presentation")
	expect(presentation.handle_effect(HEADLINE).is_empty(), "installed headline admits")
	presentation.advance(5.0, 0.0, false)
	var held: Dictionary = presentation.presentation_snapshot()
	expect(held["headline_count"] == 1 and held["headlines"][0]["text_length"] > 0
		and held["headlines"][0]["age"] == 0.0 and held["headlines"][0]["opacity"] == 1.0
		and held["headlines"][0]["color"] == -1 and held["headlines"][0]["font"] == 3,
		"resource-derived native queue record is held under competing modal")
	expect(held["measure_rect"] == Rect2(0, 0, 800, 400)
		and held["headline_rect"] == Rect2(0, 170, 1024, 32),
		"measurement and centered draw rectangles are distinct native values")
	var image := await _capture()
	expect(_colored_pixels(image, Rect2i(0, 150, 1024, 100)) == 0,
		"queued headline does not draw through denied gameplay admission")
	presentation.advance(0.25, 0.0, true)
	image = await _capture()
	expect(_colored_pixels(image, Rect2i(0, 163, 1024, int(configured["height"]) + 14)) > 0,
		"early sine-colored repeated glyph field renders before main-text pi/6 threshold")
	presentation.advance(0.95, 0.0, true)
	image = await _capture()
	var glyphs := _colored_pixels(image, Rect2i(0, 170, 1024, int(configured["height"])))
	expect(glyphs > 0, "real owned headline glyphs render at native y170 after glow ends")
	expect(_colored_pixels(image, Rect2i(0, 0, 1024, 150)) == 0,
		"headline is not moved to a generic modal or tooltip location")
	var retained_age: float = presentation.presentation_snapshot()["headlines"][0]["age"]
	expect(presentation.handle_effect(CINEMATIC).is_empty(), "cinematic mode1 admits")
	presentation.advance(10.0, 1.0, true)
	var entering: Dictionary = presentation.presentation_snapshot()
	expect(entering["bar_height"] == 30.0 and entering["headlines"][0]["age"] == retained_age,
		"bars use simulation elapsed while cinematic branch defers real-time headline age")
	image = await _capture()
	expect(image.get_pixel(20, 10).is_equal_approx(Color.BLACK)
		and image.get_pixel(20, 758).is_equal_approx(Color.BLACK)
		and image.get_pixel(512, 384).is_equal_approx(Color.WHITE),
		"actual framebuffer draws both black cinematic bars and not a full-screen lock")
	expect(_colored_pixels(image, Rect2i(0, 150, 1024, 100)) == 0,
		"active cinematic branch defers actual headline drawing")
	expect(presentation.handle_effect(PLAY).is_empty(), "mode0 after one sim second begins reverse")
	presentation.advance(10.0, 0.5, false)
	var reversing: Dictionary = presentation.presentation_snapshot()
	expect(reversing["cinematic_flags"] == 0x30 and reversing["bar_height"] == 49.0,
		"reverse transition starts from64 and advances30 pixels per simulation second")
	presentation.advance(10.0, 0.0, false)
	expect(presentation.presentation_snapshot()["bar_height"] == 49.0,
		"paused simulation stalls bars despite real elapsed, without GameActive override")
	expect(presentation.handle_effect(FADE).is_empty(), "source fade0 admits")
	presentation.advance(0.0006, 0.0, false)
	expect(presentation.presentation_snapshot()["fade_ms"] == 0
		and presentation.presentation_snapshot()["fade_alpha"] == 255,
		"fade accumulates trunc(dt*1000) per call, not rounded or fractional milliseconds")
	presentation.advance(1.25, 0.0, false)
	var fading: Dictionary = presentation.presentation_snapshot()
	expect(fading["fade_ms"] == 1250 and fading["fade_alpha"] == 128 and fading["fade_active"],
		"fade0 progressively reveals over2500ms even under denied gameplay admission")
	image = await _capture()
	var midpoint := image.get_pixel(512, 384)
	expect(absf(midpoint.r - 127.0 / 255.0) < 0.01
		and absf(midpoint.g - midpoint.r) < 0.01 and absf(midpoint.b - midpoint.r) < 0.01,
		"actual fade framebuffer midpoint is gray, not immediately clear or opaque")
	presentation.advance(1.25, 0.0, false)
	expect(not presentation.presentation_snapshot()["fade_active"], "fade reaches2500ms and clears progress")
	image = await _capture()
	expect(image.get_pixel(512, 384).is_equal_approx(Color.WHITE), "fade completion actually clears overlay")
	presentation.advance(10.0, 2.0, true)
	var completed: Dictionary = presentation.presentation_snapshot()
	expect(completed["cinematic_flags"] == 0 and completed["headlines"][0]["age"] == retained_age,
		"reverse completion clears both bits but preserves that frame's cinematic branch admission")
	presentation.advance(float(configured["chat_delay"]) - retained_age, 0.0, true)
	expect(presentation.presentation_snapshot()["headlines"][0]["opacity"] == 1.0,
		"exact CHAT_DELAY threshold does not start fading until age exceeds it")
	presentation.advance(0.25, 0.0, true)
	expect(is_equal_approx(presentation.presentation_snapshot()["headlines"][0]["opacity"], 0.75),
		"admitted real-time update after CHAT_DELAY decreases opacity by its full delta")
	presentation.advance(0.75, 0.0, true)
	expect(presentation.presentation_snapshot()["headline_count"] == 0, "zero-opacity queue entry is removed")
	expect(presentation.handle_effect(CINEMATIC).is_empty(), "second cinematic enter admits")
	presentation.advance(0.5, 0.5, true)
	expect(presentation.handle_effect(PLAY).is_empty()
		and (int(presentation.presentation_snapshot()["cinematic_flags"]) & 0x10) == 0,
		"mode0 before one simulation second removes bars immediately")
	var mode0: Dictionary = HEADLINE.duplicate()
	mode0["mode"] = 0
	mode0["audio_subtype"] = 200
	var before_mode0: Dictionary = presentation.presentation_snapshot()
	bad = mode0.duplicate()
	bad["audio_subtype"] = 201
	expect(not presentation.handle_effect(bad).is_empty()
		and presentation.presentation_snapshot() == before_mode0,
		"mode0 cannot consume the mode1 independent audio subtype")
	expect(presentation.handle_effect(mode0).is_empty()
		and presentation.presentation_snapshot()["headline_count"] == 1,
		"actual callback mode0 uses the same installed headline queue without invented sound")
	viewport.queue_free()
	finish()

func _capture() -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func _colored_pixels(image: Image, rectangle: Rect2i) -> int:
	var count := 0
	for y in range(rectangle.position.y, rectangle.end.y):
		for x in range(rectangle.position.x, rectangle.end.x):
			if not image.get_pixel(x, y).is_equal_approx(Color.WHITE):
				count += 1
	return count
