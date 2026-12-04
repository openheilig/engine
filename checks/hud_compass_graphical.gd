extends "res://checks/check.gd"
## Direct opt-in: Forward+/Vulkan with --install=<owned Gold> and private CHECK_OUTPUT_ROOT.

const RIGHT := Vector2(1000, -1000)
const LEFT := -RIGHT
const INNER := Rect2i(533, 701, 18, 18)
const OUTER := Rect2i(561, 701, 18, 18)
const WAYPOINT := Rect2i(445, 701, 18, 18)
const COMPASS := Rect2i(435, 675, 154, 70)

var viewport: SubViewport
var hud: Hud


func _init() -> void:
	super()
	allow_frames(8000)
	_run.call_deferred()


func _run() -> void:
	if not expect(RenderingServer.get_rendering_device() != null, "requires a real graphical renderer"):
		finish()
		return
	var install := Sacred.find_install()
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak")) if not install.is_empty() else null
	if not expect(pak != null and pak.is_open(), "requires owned Gold texture.pak"):
		finish()
		return
	viewport = SubViewport.new()
	viewport.size = Vector2i(1024, 768)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	hud = Hud.new(pak)
	viewport.add_child(hud)

	var empty := await _capture({})
	var baseline := await _capture({"waypoint": LEFT})
	var known_blue := await _capture({"side": RIGHT, "side_alpha": 1.0})
	var known_red := await _capture({"waypoint": RIGHT})
	var slots := {"waypoint": LEFT, "temporary": RIGHT}
	hud.set_compass(slots)
	expect(hud._needle.is_processing(), "active temporary marker follows presentation time")
	var red := await _capture(slots, 299)
	var blue := await _capture(slots, 300)
	var next_red := await _capture(slots, 600)
	var wrapped_blue := await _capture(slots, 0x100000000 + 300)
	hud._needle.set_process(true) # restore live time before clearing the slot
	var cleared := await _capture({"waypoint": LEFT, "temporary": null})
	expect(not hud._needle.is_processing(), "cleared temporary marker no longer needs a frame tick")

	var outer_changes := _changed_pixels(baseline, red, OUTER)
	var inner_changes := _changed_pixels(baseline, blue, INNER)
	expect(_changed_pixels(empty, baseline, WAYPOINT) > 40, "normal waypoint draws on the outer left orbit")
	expect(outer_changes > 40 and _changed_pixels(known_red, red, OUTER) == 0,
		"299ms temporary marker draws the normal red atlas sprite on the outer right orbit")
	expect(inner_changes > 40 and _changed_pixels(known_blue, blue, INNER) == 0,
		"300ms temporary marker draws the normal blue atlas sprite on the inner right orbit")
	expect(_changed_pixels(baseline, red, COMPASS) == outer_changes
		and _changed_pixels(baseline, blue, COMPASS) == inner_changes,
		"each phase draws only one temporary marker and leaves the simultaneous waypoint intact")
	expect(_changed_pixels(blue, wrapped_blue, COMPASS) == 0, "native uint32 clock wrap keeps the phase")
	expect(_changed_pixels(red, next_red, COMPASS) == 0, "600ms returns to the outer red phase")
	expect(_changed_pixels(baseline, cleared, COMPASS) == 0, "null hides only the temporary marker")

	var out := OS.get_environment("CHECK_OUTPUT_ROOT")
	if not out.is_empty():
		var frames := {"red": red, "blue": blue, "cleared": cleared}
		for phase: String in frames:
			var frame: Image = frames[phase]
			expect(frame.get_region(COMPASS).save_png(out.path_join("compass-%s.png" % phase)) == OK,
				"write private %s capture" % phase)
	print("hud_compass_graphical\touter_red_pixels=%d\tinner_blue_pixels=%d" % [outer_changes, inner_changes])
	finish()


func _capture(slots: Dictionary, milliseconds := -1) -> Image:
	hud.set_compass(slots)
	if milliseconds >= 0:
		hud._needle.set_process(false)
		hud._needle._update_temporary_phase(milliseconds)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _changed_pixels(a: Image, b: Image, area: Rect2i) -> int:
	var changed := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			changed += int(a.get_pixel(x, y) != b.get_pixel(x, y))
	return changed
