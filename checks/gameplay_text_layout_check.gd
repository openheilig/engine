extends "res://checks/check.gd"
class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)

func _init() -> void:
	super()
	allow_frames(10000)
	run.call_deferred()

func run() -> void:
	var host := Host.new()
	root.add_child(host)
	var dialogue_layer := CanvasLayer.new()
	host.add_child(dialogue_layer)
	host._dialogue_view = preload("res://view/dialogue_view.gd").new()
	dialogue_layer.add_child(host._dialogue_view)
	host._dialogue_view.position = Vector2(192,330)
	host._dialogue_view.size = Vector2(640,108)
	var text_layer := CanvasLayer.new()
	host.add_child(text_layer)
	host._script_presentation = preload("res://view/script_presentation.gd").new()
	text_layer.add_child(host._script_presentation)
	for resolution: Vector2i in [Vector2i(1024,768),Vector2i(1600,900),Vector2i(2880,1800)]:
		root.size = resolution
		await process_frame
		host._layout_scaled_presentations()
		var panel: Rect2 = host._dialogue_view.get_global_transform_with_canvas() * Rect2(Vector2.ZERO,host._dialogue_view.size)
		var viewport := root.get_visible_rect()
		expect(panel.get_center().distance_to(viewport.get_center()) < 1.0, 'dialogue centered at '+str(resolution))
		expect(is_equal_approx(panel.size.x,viewport.size.y * 640.0/768.0), 'dialogue retains retail text scale at '+str(resolution))
		var headline := text_layer.transform * Vector2(512,170)
		expect(headline.distance_to(Vector2(viewport.size.x/2,viewport.size.y*170/768))<1.0,'headline at retail reference row')
	host.queue_free()
	finish()
