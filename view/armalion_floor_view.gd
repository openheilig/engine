class_name ArmalionFloorView
extends FloorView
## Armalion-dialect floor presentation for the 2001 builds: terrain, building
## lights and the pinned capture clock. Split out of the shared FloorView
## compositor so the base carries no Armalion knowledge. The base exposes three
## neutral virtual hooks (_collect_light_span, _set_object_dialect_params,
## _admit_span) that this subclass overrides. The per-generation light-span
## storage stays on FloorView.Generation as its lifecycle-correct home; only
## this subclass reads or writes it.

const ArmalionFloor := preload("res://view/armalion_floor.gd")
const ArmalionSource := preload("res://formats/armalion_source.gd")

var _armalion_shadow_alpha := 255
var _armalion_capture_clock_ms := -1
var _armalion_triggers: RefCounted


func set_armalion_shadow_alpha(alpha: int) -> void:
	if _armalion_triggers == null or _shadow_material == null or alpha == _armalion_shadow_alpha: return
	_armalion_shadow_alpha = alpha
	_shadow_material.set_shader_parameter(&"shadow_opacity", alpha / 255.0)
	if _target != null: _target.render_target_update_mode = SubViewport.UPDATE_ONCE


func set_armalion_sector(source: ArmalionSource, coordinates: Vector2i, triggers: RefCounted = null) -> String:
	var terrain := ArmalionFloor.build(source, coordinates)
	if terrain.has("error"): return terrain["error"]
	if _armalion_triggers == null or (triggers != null and triggers != _armalion_triggers):
		var owner := triggers if triggers != null else source.open_trigger_state()
		if owner == null: return "Armalion building art requires the original trigger owner"
		var shadow_id := 2148 if source.build == "2001-09-20" else 2772
		var shadow := Sacred.TextureFormat.decode_texture(source.textures, shadow_id)
		if shadow == null or shadow.get_size() != Vector2i(256, 256):
			return "invalid original Armalion shadow atlas"
		_bind_shadow_atlas(ImageTexture.create_from_image(shadow))
		if _armalion_triggers != null:
			_armalion_triggers.state_changed.disconnect(_armalion_building_storey_changed)
		_armalion_triggers = owner
		_armalion_triggers.state_changed.connect(_armalion_building_storey_changed)
	var opaque: ArmalionFloor.Surface = terrain["opaque"]
	var masked: ArmalionFloor.Surface = terrain["masked"]
	var key := coordinates.y * 100 + coordinates.x
	set_sector(key, terrain["texture"], opaque.arrays(), masked.arrays(), opaque.metadata, masked.metadata)
	set_objects(key, terrain["objects"])
	return ""


func armalion_light_publication() -> Vector3i:
	if _armalion_triggers == null or _displayed == null or not _displayed.ready:
		return Vector3i(-1, -1, -1)
	return Vector3i(_displayed.epoch, _displayed.revision, _displayed.admission_revision)


func armalion_lights(origin: Vector2i, scale := 1.0) -> Array[Vector3i]:
	var lights: Array[Vector3i] = []
	if _displayed == null or _armalion_triggers == null: return lights
	for span: Dictionary in _displayed.armalion_light_spans:
		var trigger: int = span["trigger"]
		if trigger >= 0 and (not _armalion_triggers.has_trigger(trigger) \
				or _armalion_triggers.state(trigger) != span["armalion_state"]): continue
		var lamp: Vector3i = span["armalion_light"]
		var point := Vector2i(Vector2(Vector2i(lamp.x, lamp.y) - origin - Vector2i(512, 384)) * scale) + Vector2i(512, 384)
		if not Rect2i(-512, -512, 2048, 1792).has_point(point): continue
		lights.append(Vector3i(point.x, point.y, int(lamp.z * scale)))
		if lights.size() == 1024: break
	return lights


func _armalion_building_storey_changed(_id: int, _before: int, _state: int) -> void:
	invalidate_objects()


## Pin an original capture's counter without changing Gold or the live clock.
func set_armalion_capture_clock_ms(milliseconds: int) -> bool:
	if milliseconds < -1 or milliseconds > 0x7fffffff:
		return false
	if milliseconds == _armalion_capture_clock_ms: return true
	_armalion_capture_clock_ms = milliseconds
	for data: Dictionary in _object_sectors.values():
		if not data.has("layer_arrays"): continue
		for material: ShaderMaterial in data["materials"].values():
			material.set_shader_parameter(&"armalion_capture_clock_ms", milliseconds)
	return true


## --- Virtual hook overrides; FloorView declares the neutral defaults. ---

func _collect_light_span(span: Dictionary, g: FloorView.Generation) -> void:
	if span.has("armalion_light"): g.armalion_light_spans.append(span)


func _set_object_dialect_params(material: ShaderMaterial) -> void:
	material.set_shader_parameter(&"armalion_capture_clock_ms", _armalion_capture_clock_ms)


func _admit_span(span: Dictionary) -> bool:
	if span.has("armalion_state"):
		var trigger: int = span["trigger"]
		return _armalion_triggers != null and _armalion_triggers.has_trigger(trigger) \
				and _armalion_triggers.state(trigger) == span["armalion_state"]
	return span["admitted"]
