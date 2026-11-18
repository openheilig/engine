extends CompositorEffect
## Both stages borrow the same engine-owned RGBA16F model buffer. No readback,
## copied geometry, source clock, global environment mutation or saved resource.
const COLOR_PROGRAM: RDShaderFile = preload("res://shaders/native_model_color.glsl")
static var _shared_program: WeakRef

class Program:
	extends RefCounted
	var shader := RID()
	var pipeline := RID()
	var ready := false
	var mutex := Mutex.new()

	func _init() -> void:
		RenderingServer.call_on_render_thread(_prepare)

	func _prepare() -> void:
		var device := RenderingServer.get_rendering_device()
		if device == null:
			return # Data-only headless checks never execute a graphics callback.
		shader = device.shader_create_from_spirv(COLOR_PROGRAM.get_spirv())
		if not shader.is_valid():
			push_error("native model color program did not compile on the rendering device")
			return
		pipeline = device.compute_pipeline_create(shader)
		mutex.lock()
		ready = pipeline.is_valid()
		mutex.unlock()
		if not pipeline.is_valid():
			push_error("native model color compute pipeline is unavailable")

	func is_ready() -> bool:
		mutex.lock()
		var result := ready
		mutex.unlock()
		return result

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and shader.is_valid():
			var owned := shader
			shader = RID()
			pipeline = RID()
			# The shader owns pipeline/cached-set dependencies. No borrowed image
			# is freed; this callable retains only the owned RID, not dying self.
			RenderingServer.call_on_render_thread(func():
				var device := RenderingServer.get_rendering_device()
				if device != null: device.free_rid(owned))

var _program: Program
var _decode := false
var _uniform := RDUniform.new()
var _uniforms: Array[RDUniform] = []
var _constants := PackedFloat32Array([0, 0, 0, 0])

func _init(decode: bool = false) -> void:
	_decode = decode
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT if decode else EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	if _shared_program != null:
		_program = _shared_program.get_ref()
	if _program == null:
		_program = Program.new()
		_shared_program = weakref(_program)
	_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	_uniform.binding = 0
	_uniforms.append(_uniform)
	_constants[2] = 1.0 if decode else 0.0

func is_ready() -> bool:
	return _program.is_ready()

func _render_callback(stage: int, data: RenderData) -> void:
	if stage != effect_callback_type or not _program.pipeline.is_valid():
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	# Resolved writes cannot modify the following multisample draw target.
	# Current shipped capture is single-sample; never silently disable MSAA.
	if buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED:
		push_error("native encoded model target requires the qualified single-sample framebuffer")
		return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	_constants[0] = size.x
	_constants[1] = size.y
	var device := RenderingServer.get_rendering_device()
	for layer in buffers.get_view_count():
		_uniform.clear_ids()
		_uniform.add_id(buffers.get_color_layer(layer))
		var set := UniformSetCacheRD.get_cache(_program.shader, 0, _uniforms)
		var commands := device.compute_list_begin()
		device.compute_list_bind_compute_pipeline(commands, _program.pipeline)
		device.compute_list_bind_uniform_set(commands, set, 0)
		device.compute_list_set_push_constant(commands, _constants.to_byte_array(), 16)
		device.compute_list_dispatch(commands, (size.x + 7) / 8, (size.y + 7) / 8, 1)
		device.compute_list_end()
