extends "res://checks/check.gd"
func _init() -> void:
	super()
	allow_frames(5000)
	call_deferred("_run")

func _run() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var view := preload("res://view/quest_markers.gd").new()
	view.configure(Sacred.Pak.new(install.path_join("pak/texture.pak")))
	root.add_child(view)
	var states: Dictionary[int, int] = {7: 0, 8: 8, 9: 13}
	var bounds: Dictionary[int, Rect2] = {7: Rect2(100,100,40,100), 8: Rect2(150,100,40,100), 9: Rect2(200,100,40,100)}
	var references: Dictionary[int, int] = {7: 37, 8: 38, 9: 39}
	const CLOCK_MS := 4294967337
	view.update_markers(states, bounds, references, CLOCK_MS)
	var widget: TextureRect = view._widgets.get(7)
	if not expect(widget != null and widget.visible, "live dialogue state0 draws the owned combined quest sign"):
		view.queue_free()
		finish()
		return
	expect(widget.texture.get_size() == Vector2(32,32) and widget.self_modulate == Color.YELLOW,
		"owned 32px quest artwork uses native yellow tint")
	expect(widget.get_rect() == bounds[7], "quest sign preserves its projected billboard rectangle instead of using sprite bounds")
	expect((widget.get_child(0) as TextureRect).self_modulate == Color8(108, 108, 108),
		"the additive pulse uses the native reference and wrapped scene milliseconds")
	expect(not view._widgets.has(8) and not view._widgets.has(9), "native states8/13 draw no sign")
	expect(view.mouse_filter == Control.MOUSE_FILTER_IGNORE and widget.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"floating signs never intercept NPC or movement clicks")
	var original := widget.position
	var first_texture := widget.texture
	bounds[7].position += Vector2(50,10)
	states[7] = 1
	view.update_markers(states, bounds, references, CLOCK_MS)
	expect(widget.position == original + Vector2(50,10) and widget.texture != first_texture,
		"moving NPC and changed dialogue update position and actual icon")
	states[7] = 10
	view.update_markers(states, bounds, references, CLOCK_MS)
	expect(widget.self_modulate == Color.hex(0x3f3f3fff), "inactive variant uses source grey tint")
	states[7] = 13
	view.update_markers(states, bounds, references, CLOCK_MS)
	expect(not widget.visible, "changing a marked NPC to hidden state removes its sign immediately")
	states[7] = 0
	bounds.clear()
	view.update_markers(states, bounds, references, CLOCK_MS)
	expect(not widget.visible, "unpublished/offscreen actor cannot leave a stale screen marker")
	states.clear()
	view.update_markers(states, bounds, references, CLOCK_MS)
	expect(widget.is_queued_for_deletion(), "retiring the marker owner frees its rendered sign")
	view.queue_free()
	finish()
