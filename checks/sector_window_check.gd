extends "res://checks/check.gd"

func _init() -> void:
	super()
	_exercise.call_deferred()

func _exercise() -> void:
	root.size = Vector2i(1024, 768)
	var camera := IsoCamera.new()
	root.add_child(camera)
	camera.set_zoom_index(1)
	camera.position = Vector3(32400, -139054, 1000)
	var terrain := SectorView.new()
	terrain._world = Sacred.World.new(Sacred.find_install().path_join("world"))
	terrain._cam = camera
	var wanted := terrain._wanted_sectors()
	expect(wanted.has(3950) and wanted.has(4050) and wanted.has(4150),
		"the chapel exit retains the occupied sector and its southern prefetch runway")
	expect(not wanted.has(4149), "the far diagonal sector cannot intersect the padded exit viewport")
	camera.look_at_cell(Vector2(3175, 2654))
	expect(terrain._wanted_sectors().has(4149), "the same sector loads when the camera actually approaches it")
	terrain.free()
	camera.free()
	finish()
