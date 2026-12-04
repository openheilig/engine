extends CompositorEffect
## Mobile color has sampling and attachment usage, but neither storage nor
## copy-from. Raster through one render-buffer-owned scratch image per crop.

const PROGRAM: RDShaderFile = preload("res://shaders/native_model_color_mobile.glsl")
const CONTEXT := &"native_model_color"
const SCRATCH := &"raster_scratch"
const RGBA16F := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
static var _shared: WeakRef

class Program:
	extends RefCounted
	var shader := RID()
	var sampler := RID()
	var pipelines: Dictionary[int, RID] = {}
	var lock := Mutex.new()
	var ready := false
	var copy_constant := PackedInt32Array([2, 0, 0, 0]).to_byte_array()

	func _init() -> void:
		RenderingServer.call_on_render_thread(_prepare)

	func _prepare() -> void:
		var device := RenderingServer.get_rendering_device()
		shader = device.shader_create_from_spirv(PROGRAM.get_spirv())
		sampler = device.sampler_create(RDSamplerState.new())
		lock.lock()
		ready = shader.is_valid() and sampler.is_valid()
		lock.unlock()
		if not ready: push_error("native Mobile model color program did not compile")

	func is_ready() -> bool:
		lock.lock()
		var result := ready
		lock.unlock()
		return result

	func pipeline(device: RenderingDevice, frame: RID) -> RID:
		var format := device.framebuffer_get_format(frame)
		if not pipelines.has(format):
			var blend := RDPipelineColorBlendState.new()
			blend.attachments = [RDPipelineColorBlendStateAttachment.new()]
			pipelines[format] = device.render_pipeline_create(shader, format, -1,
				RenderingDevice.RENDER_PRIMITIVE_TRIANGLES, RDPipelineRasterizationState.new(),
				RDPipelineMultisampleState.new(), RDPipelineDepthStencilState.new(), blend)
		return pipelines[format]

	func _notification(what: int) -> void:
		if what != NOTIFICATION_PREDELETE: return
		var owned_shader := shader
		var owned_sampler := sampler
		RenderingServer.call_on_render_thread(func() -> void:
			var device := RenderingServer.get_rendering_device()
			if device == null: return
			if owned_shader.is_valid(): device.free_rid(owned_shader)
			if owned_sampler.is_valid(): device.free_rid(owned_sampler))

var _program: Program
var _convert: PackedByteArray
var _uniform := RDUniform.new()
var _uniforms: Array[RDUniform] = []
var _scene := RID()
var _scratch := RID()
var _scene_frame := RID()
var _scratch_frame := RID()


func _init(post_transparent: bool = false) -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT if post_transparent else EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	_convert = PackedInt32Array([int(post_transparent), 0, 0, 0]).to_byte_array()
	if _shared != null: _program = _shared.get_ref()
	if _program == null:
		_program = Program.new()
		_shared = weakref(_program)
	_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	_uniform.binding = 0
	_uniforms.append(_uniform)


func is_ready() -> bool:
	return _program.is_ready()


func _render_callback(stage: int, data: RenderData) -> void:
	if stage != effect_callback_type or not _program.shader.is_valid() or not _program.sampler.is_valid(): return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null: return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0: return
	if buffers.get_view_count() != 1 or buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED:
		push_error("native Mobile model color requires a single-view, single-sample capture")
		return
	var device := RenderingServer.get_rendering_device()
	var scene := buffers.get_color_layer(0)
	if scene != _scene:
		var format := device.texture_get_format(scene)
		if format == null or format.format != RGBA16F:
			push_error("native Mobile model color requires RGBA16F capture alpha")
			return
	var scratch := buffers.get_texture(CONTEXT, SCRATCH) if buffers.has_texture(CONTEXT, SCRATCH) else \
		buffers.create_texture(CONTEXT, SCRATCH, RGBA16F, RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT, RenderingDevice.TEXTURE_SAMPLES_1,
			size, 1, 1, true, false)
	if not scratch.is_valid(): return
	if scene != _scene or scratch != _scratch:
		_release(device, _scene_frame, _scratch_frame)
		_scene = scene
		_scratch = scratch
		_scene_frame = device.framebuffer_create([scene])
		_scratch_frame = device.framebuffer_create([scratch])
	if not _scene_frame.is_valid() or not _scratch_frame.is_valid(): return
	_draw(device, _scene, _scratch_frame, _convert)
	_draw(device, _scratch, _scene_frame, _program.copy_constant)


func _draw(device: RenderingDevice, source: RID, frame: RID, constants: PackedByteArray) -> void:
	var pipeline := _program.pipeline(device, frame)
	if not pipeline.is_valid(): return
	_uniform.clear_ids()
	_uniform.add_id(_program.sampler)
	_uniform.add_id(source)
	var set := UniformSetCacheRD.get_cache(_program.shader, 0, _uniforms)
	var draw := device.draw_list_begin(frame)
	device.draw_list_bind_render_pipeline(draw, pipeline)
	device.draw_list_bind_uniform_set(draw, set, 0)
	device.draw_list_set_push_constant(draw, constants, 16)
	device.draw_list_draw(draw, false, 1, 3)
	device.draw_list_end()


static func _release(device: RenderingDevice, scene_frame: RID, scratch_frame: RID) -> void:
	if scene_frame.is_valid() and device.framebuffer_is_valid(scene_frame): device.free_rid(scene_frame)
	if scratch_frame.is_valid() and device.framebuffer_is_valid(scratch_frame): device.free_rid(scratch_frame)


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE: return
	var scene_frame := _scene_frame
	var scratch_frame := _scratch_frame
	RenderingServer.call_on_render_thread(func() -> void:
		var device := RenderingServer.get_rendering_device()
		if device != null: _release(device, scene_frame, scratch_frame))
