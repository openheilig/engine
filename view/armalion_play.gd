extends Node3D
## Original selected starts on the shared actor, item and floor owners.

const Source := preload("res://formats/armalion_source.gd")
const ActorModel := preload("res://view/armalion_actor_model.gd")
const Checkpoint := preload("res://world/armalion_checkpoint.gd")
const ModelCanvas := preload("res://view/model_canvas.gd")
const PlayerSettings := preload("res://view/player_settings.gd")
const PlacementFx := preload("res://view/armalion_placement_fx.gd")
const TextureFormat := preload("res://formats/texture.gd")
const Arrow := preload("res://world/armalion_arrow.gd")
const MoveCurve := preload("res://world/armalion_move_curve.gd")
const Night := preload("res://view/armalion_night.gd")

var _source: Source
var _session: GameSession
var _hero: ActorState
var _body: ModelView
var _floor: ArmalionFloorView
var _night: Night
var _camera: Camera3D
var _camera_offset: Vector3
var _ground: Dictionary[Vector2i, bool] = {}
var _ground_span := Rect2i()
var _actors: Dictionary[int, ModelView] = {}
var _raised_actor_captures: Dictionary[int, ModelCanvas] = {}
var _view_sector := Source.MISSING_SECTOR
var _speech: AudioStreamPlayer
var _music: AudioStreamPlayer
var _placement_layer: CanvasLayer
var _placement_texture: Texture2D
var _notice_layer: CanvasLayer
var _notice_slots: Array[Label] = [null, null, null, null]
var _notice_theme: Theme
var _dialogue_layer: CanvasLayer
var _dialogue_lines: VBoxContainer
var _arrow_projection := ActorModel.NativeProjection.model_to_port().scaled(Vector3(0.5, 0.5, 1.0))
var _arrow_curve := MoveCurve.new()
var _nocked_arrows: Dictionary[int, ModelView] = {}
var _flying_arrows: Dictionary[int, ModelView] = {}
var _flying_arrow_captures: Dictionary[int, ModelCanvas] = {}
var _arrow_entry := -1


func start(path: String, type := 3, resume_path := "", september_crt_state := -1) -> String:
	var source := Source.new(path)
	if not source.error.is_empty(): return source.error
	if september_crt_state >= 0 and source.build != "2001-09-20":
		return "The September startup state cannot be used with the December image."
	var session: GameSession
	if resume_path.is_empty():
		session = GameSession.new()
		session.registry = ActorRegistry.new()
		session.items = ItemInstances.new()
		var started := session.run_armalion_september_character(source, type, september_crt_state) \
			if source.build == "2001-09-20" else session.run_armalion_december_character(source, type)
		if not started["ok"]: return started["error"]
	else:
		var restored := Checkpoint.restore(source, SaveStore.load(resume_path, Checkpoint.SCHEMA))
		if not restored.has("session"): return restored["error"]
		session = restored["session"]
	var hero := session.registry.get_actor(session.player_id)
	var floor := ArmalionFloorView.new()
	var sector := Movement.native_cell(hero.native_movement.world_position) / 64
	var issue := floor.set_armalion_sector(source, sector, session._armalion_triggers)
	if not issue.is_empty():
		floor.free()
		return issue
	var body := ActorModel.build_live(source, session, hero.id)
	if body == null:
		floor.free()
		return "The original character could not be placed on the world floor."
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = [384.0, 768.0, 192.0][session.native_source_context.get("armalion_active_view", 0)]
	var spawn := source.start_geometry()
	var center: Vector2i = spawn["screen_center"]
	var origin: Vector2i = spawn["position"]
	var start_port := Vector3((origin.x - origin.y) * (24.0 / Movement.CELL_TO_WORLD),
		-(origin.x + origin.y) * (12.0 / Movement.CELL_TO_WORLD), 0.0)
	_camera_offset = Vector3(center.x * 0.5, -center.y * 0.5, 512.0) - start_port
	camera.position = body.position + _camera_offset
	floor.configure(camera, null)
	floor.set_armalion_shadow_alpha(GameSession.ArmalionClock.shadow_alpha(session.armalion_clock_seconds))
	_ground[sector] = true
	_source = source
	_session = session
	_hero = hero
	_body = body
	_floor = floor
	_camera = camera
	add_child(camera)
	add_child(floor)
	add_child(body)
	return ""


func _ready() -> void:
	if _session == null: return
	_night = Night.new()
	add_child(_night)
	if _source.build == "2001-09-20":
		_session.armalion_arrow_anchor = _arrow_anchor
		_session.armalion_arrow_intersection = _arrow_intersection
		_arrow_entry = _source.item_definition_by_id(Arrow.TYPE).get("model", {}).get("entry", -1)
	_session._armalion_triggers.state_changed.connect(_storey_changed)
	_session.armalion_speech_requested.connect(_play_speech)
	_session.armalion_effect_requested.connect(_play_effect)
	_session.armalion_notice_requested.connect(_show_notice)
	_session.armalion_dialogue_changed.connect(_show_dialogue)
	_session.armalion_actors_changed.connect(_refresh_sector_actors)
	_session.armalion_placement_effect.connect(_show_placement)
	_session.armalion_music_requested.connect(_play_music)
	_session.armalion_scene_changed.connect(_apply_script_camera)
	_session.armalion_actor_morphed.connect(_replace_sector_actor)
	var scene: Dictionary = _session.native_source_context.get("armalion_scene", {})
	if not scene.is_empty(): _apply_script_camera(scene)
	var music_slot: int = _session.native_source_context.get("armalion_music_slot", 0)
	if music_slot != 0:
		var stream := _source.sound_stream("de" if _source.variant == "de" else "us", music_slot)
		if stream != null: _play_music(stream)
	var pending: Dictionary = _session.native_source_context.get("armalion_dialogue", {})
	if not pending.is_empty(): _show_dialogue(pending)
	_refresh_sector_actors()


func _storey_changed(_id: int, _previous: int, _value: int) -> void:
	_refresh_sector_actors.call_deferred()


func _apply_script_camera(scene: Dictionary) -> void:
	if scene.get("lock") == 2 and scene.has("center"):
		var center: Vector2i = scene["center"]
		_camera.position = Vector3(center.x * 0.5, -center.y * 0.5, _camera.position.z)
	else:
		_camera.position = _body.position + _camera_offset


func _play_speech(stream: AudioStreamMP3) -> void:
	if _speech == null:
		if AudioServer.get_bus_index(PlayerSettings.VOICE_BUS) < 0:
			PlayerSettings._bus(PlayerSettings.VOICE_BUS, float(PlayerSettings.read_saved().get("voice", 1.0)))
		_speech = AudioStreamPlayer.new()
		_speech.bus = PlayerSettings.VOICE_BUS
		add_child(_speech)
	_speech.stream = stream
	_speech.play()


func _play_effect(stream: AudioStreamMP3) -> void:
	if AudioServer.get_bus_index(PlayerSettings.SFX_BUS) < 0:
		PlayerSettings._bus(PlayerSettings.SFX_BUS, float(PlayerSettings.read_saved().get("effects", 1.0)))
	var player := AudioStreamPlayer.new()
	player.bus = PlayerSettings.SFX_BUS
	player.stream = stream
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


func _play_music(stream: AudioStreamMP3) -> void:
	if _music == null:
		if AudioServer.get_bus_index(PlayerSettings.MUSIC_BUS) < 0:
			PlayerSettings._bus(PlayerSettings.MUSIC_BUS, float(PlayerSettings.read_saved().get("music", 1.0)))
		_music = AudioStreamPlayer.new()
		_music.bus = PlayerSettings.MUSIC_BUS
		add_child(_music)
	elif _music.stream != null and _music.stream.resource_name == stream.resource_name:
		return
	_music.stream = stream
	_music.play()


func _show_placement(actor_id: int, seed: int) -> void:
	var actor := _session.registry.get_actor(actor_id)
	var location := ActorModel.live_transform(_source, actor)
	if not location.is_finite(): return
	if _placement_texture == null:
		var image := TextureFormat.decode_texture(_source.textures, 711)
		if image == null: return
		_placement_texture = ImageTexture.create_from_image(image)
		_placement_layer = CanvasLayer.new()
		add_child(_placement_layer)
	var effect := PlacementFx.new()
	effect.start(_camera, _placement_texture, location.origin, seed)
	_placement_layer.add_child(effect)


## 50A600 fills the first free slot and 509990 defaults to 5000 ms.
func _show_notice(text: String) -> void:
	var slot := 0
	while slot < _notice_slots.size() and is_instance_valid(_notice_slots[slot]): slot += 1
	if slot == _notice_slots.size(): return
	if _notice_layer == null:
		_notice_layer = CanvasLayer.new()
		add_child(_notice_layer)
		var font := SystemFont.new()
		font.font_names = ["Arial", "Liberation Sans", "sans-serif"]
		font.font_weight = 500
		var background := StyleBoxFlat.new()
		background.bg_color = Color(0, 0, 0, 127.0 / 255.0)
		background.content_margin_left = 2
		background.content_margin_right = 2
		background.content_margin_top = 2
		background.content_margin_bottom = 2
		_notice_theme = Theme.new()
		_notice_theme.set_font("font", "Label", font)
		_notice_theme.set_font_size("font_size", "Label", 11)
		_notice_theme.set_stylebox("normal", "Label", background)
	var label := Label.new()
	label.theme = _notice_theme
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.text = text
	_notice_layer.add_child(label)
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	var metrics := label.get_combined_minimum_size()
	label.offset_left = -metrics.x * 0.5
	label.offset_right = metrics.x * 0.5
	label.offset_top = slot * (metrics.y + 2.0)
	label.offset_bottom = label.offset_top + metrics.y
	_notice_slots[slot] = label
	get_tree().create_timer(5.0, false).timeout.connect(label.queue_free)


## September 45D5A0 / 45D950 append original dialogue at (70, 92), width 570.
func _show_dialogue(state: Dictionary) -> void:
	if _dialogue_layer == null:
		if state.is_empty(): return
		_dialogue_layer = CanvasLayer.new()
		_dialogue_layer.layer = 2
		add_child(_dialogue_layer)
		var panel := PanelContainer.new()
		_dialogue_layer.add_child(panel)
		panel.position = Vector2(70, 92)
		panel.custom_minimum_size.x = minf(570, maxf(220, get_viewport().get_visible_rect().size.x - 140))
		_dialogue_lines = VBoxContainer.new()
		panel.add_child(_dialogue_lines)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0, 0, 0, 0.75)
		style.content_margin_left = 6
		style.content_margin_right = 6
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		panel.add_theme_stylebox_override("panel", style)
	for child: Node in _dialogue_lines.get_children():
		_dialogue_lines.remove_child(child)
		child.queue_free()
	_dialogue_layer.visible = not state.is_empty()
	if state.is_empty(): return
	for id: int in state["rows"]:
		var line := Label.new()
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.text = _source.september_text_resource(id)
		_dialogue_lines.add_child(line)
	var first := true
	for answer: int in state["choices"]:
		var choice := Button.new()
		choice.text = _source.september_text_resource(state["choices"][answer])
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.pressed.connect(_session.choose_armalion_dialogue.bind(answer))
		_dialogue_lines.add_child(choice)
		if first: choice.grab_focus()
		first = false


func save_to(path: String) -> String:
	if _session == null: return "No original Armalion session to save."
	if _source.build == "2001-12-11":
		_sync_sector_hooks(Movement.native_cell(_hero.native_movement.world_position) / 64)
	return SaveStore.save(path, Checkpoint.capture(_session))


func _unhandled_input(event: InputEvent) -> void:
	if _session != null and _source.build == "2001-12-11" and event is InputEventKey \
			and event.pressed and not event.echo and event.keycode == KEY_V:
		# 47D670 cycles startup view indices 0,1,2: stock, half, double.
		var next := (int(_session.native_source_context.get("armalion_active_view", 0)) + 1) % 3
		_session.native_source_context["armalion_active_view"] = next
		_camera.size = [384.0, 768.0, 192.0][next]
		_sync_night()
		get_viewport().set_input_as_handled()
		return
	if _session == null or not event is InputEventMouseButton or not event.pressed \
			or event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] or not _floor.is_settled():
		return
	if _dialogue_layer != null and _dialogue_layer.visible:
		get_viewport().set_input_as_handled()
		return
	if _source.build == "2001-09-20":
		var target := _pick_armalion_actor(event.position)
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if target != 0 and _session.request_armalion_defense(target):
				get_viewport().set_input_as_handled()
			return
		if target != 0 and _session.request_armalion_interaction(target):
			get_viewport().set_input_as_handled()
			return
	if event.button_index != MOUSE_BUTTON_LEFT: return
	var offset := 0.0
	if _hero.support_layer > 0:
		var current := _hero.native_movement.world_position
		offset = _body.position.y + (current.x + current.y) * (12.0 / Movement.CELL_TO_WORLD)
	var world := _ground_point(event.position, offset)
	if not _ground.get(Movement.native_cell(world) / 64, false): return
	# September 473C4C / December 48B5E8 dispatch the default ground move.
	_session.request_armalion_move(world, 1)
	get_viewport().set_input_as_handled()


func _pick_armalion_actor(screen: Vector2) -> int:
	# 479280/45D3C0 pick the frontmost published actor rectangle.
	var chosen := 0
	var closest := INF
	for id: int in _actors:
		var actor := _session.registry.get_actor(id)
		if actor == null or actor.hp <= 0: continue
		var mesh := _actors[id].get_node_or_null("Skeleton/Mesh") as MeshInstance3D
		if mesh == null: continue
		var bounds := mesh.get_aabb()
		var transform := mesh.global_transform
		var rect := Rect2(_camera.unproject_position(transform * bounds.position), Vector2.ZERO)
		for corner in range(1, 8):
			rect = rect.expand(_camera.unproject_position(transform * bounds.get_endpoint(corner)))
		if rect.has_point(screen) and mesh.global_position.y <= closest:
			chosen = id
			closest = mesh.global_position.y
	return chosen


func _physics_process(delta: float) -> void:
	if _session == null: return
	var before := _hero.native_movement.world_position
	var facing := _hero.facing
	_session.tick_armalion_move(delta)
	_floor.set_armalion_shadow_alpha(GameSession.ArmalionClock.shadow_alpha(_session.armalion_clock_seconds))
	_body.apply_native_motion(_source.models, _hero.native_motion)
	if _source.build == "2001-09-20":
		for id: int in _actors:
			var model: ModelView = _actors[id]
			if _camera.is_position_in_frustum(model.global_position): _session.observe_armalion_npc(id)
			var actor := _session.registry.get_actor(id)
			if actor.native_motion != null:
				model.apply_native_motion(_source.models, actor.native_motion)
				var npc_pose := ActorModel.live_transform(_source, actor)
				if npc_pose.is_finite() and npc_pose != model.transform:
					model.transform = npc_pose
					if _raised_actor_captures.has(id):
						var cell := Movement.native_cell(actor.native_movement.world_position)
						_floor.set_actor(model, _raised_actor_captures[id], (cell.x + cell.y) * 6400 + cell.x,
							actor.native_runtime["cell_entry_order"], [Vector3i(3, -1, 0)])
		_sync_arrow_views()
	if before != _hero.native_movement.world_position or facing != _hero.facing:
		var placement := ActorModel.live_transform(_source, _hero)
		if not placement.is_finite(): return
		_body.transform = placement
		_apply_script_camera(_session.native_source_context.get("armalion_scene", {}))
		_sync_sector_hooks(Movement.native_cell(_hero.native_movement.world_position) / 64)
	_sync_night()


func _sync_night() -> void:
	var sector := Movement.native_cell(_hero.native_movement.world_position) / 64
	var dungeon := _source.dungeon_weather(sector)
	var darkness := 175 if dungeon else 255 - GameSession.ArmalionClock.shadow_alpha(_session.armalion_clock_seconds)
	var december := _source.build == "2001-12-11"
	var creatures: Array[Vector3i] = []
	if not december and darkness > 0:
		var center := Vector2i(int(_camera.global_position.x * 2.0), int(-_camera.global_position.y * 2.0))
		_append_creature_light(creatures, _hero, center)
		for id: int in _actors:
			_append_creature_light(creatures, _session.registry.get_actor(id), center)
	_night.present(december, darkness, _floor, _camera, creatures, dungeon)


func _append_creature_light(lights: Array[Vector3i], actor: ActorState, center: Vector2i) -> void:
	if actor == null or actor.hp <= 0: return
	var raw := actor.native_movement.world_position
	var position := Vector2i(int(float(raw.x - raw.y) * (48.0 / Movement.CELL_TO_WORLD)),
		int(float(raw.x + raw.y) * (24.0 / Movement.CELL_TO_WORLD)))
	var delta := (position - center).abs()
	var radius := 25
	for item: ItemInstances.Instance in _session.items.equipped_by(actor.id):
		# 427310 stores slot n at 4*(93+2*n); 428630 reads +452, slot 10.
		if item.slot != 10: continue
		var small: int = _source.item_definition("TYPE_WEAPON_TORCH_SMALL").get("type", -1)
		var large: int = _source.item_definition("TYPE_WEAPON_TORCH_LARGE").get("type", -1)
		if item.definition_id == small or item.definition_id == large:
			radius = 127
			break
	if delta.x <= Night.MID.x + 222 and delta.y <= Night.MID.y + 222:
		lights.append(Vector3i(position.x, position.y, radius))


func _arrow_world(actor: ActorState) -> Transform3D:
	var drawn := ActorModel.live_transform(_source, actor)
	if not drawn.is_finite(): return drawn
	var point := _arrow_curve.project_base(Vector2(actor.native_movement.world_position))
	return Transform3D(_arrow_projection.inverse() * drawn.basis,
		Vector3(point.x, point.y, drawn.origin.z / _arrow_projection.z.z))


func _arrow_actor_view(actor: ActorState) -> ModelView:
	return _body if actor.id == _hero.id else _actors.get(actor.id)


func _arrow_anchor(actor: ActorState, bone: String) -> Vector3:
	var placement := _arrow_world(actor)
	if bone.is_empty() or not placement.is_finite(): return placement.origin
	var rig := _arrow_actor_view(actor)
	if rig == null or actor.native_motion == null or not rig.apply_native_motion(_source.models, actor.native_motion):
		return Vector3.INF
	var anchor := rig.native_bone_transform(bone)
	if not anchor.is_finite(): return Vector3.INF
	if bone == "Bip01 R Hand":
		var shaft := _nocked_arrows.get(actor.id) as ModelView
		if not is_instance_valid(shaft): return Vector3.INF
		anchor *= shaft.transform
	return placement * anchor.origin


func _arrow_intersection(actor: ActorState, at: Vector3, direction: Vector3) -> Vector3:
	var rig := _arrow_actor_view(actor)
	var placement := _arrow_world(actor)
	if rig == null or not placement.is_finite() or actor.native_motion == null \
			or not rig.apply_native_motion(_source.models, actor.native_motion): return Vector3.INF
	var local := placement.affine_inverse()
	var hit := rig.native_body_ray(local * at, (local.basis * direction).normalized())
	return placement * hit if hit.is_finite() else Vector3.INF


func _sync_arrow_views() -> void:
	if _arrow_entry < 0: return
	var draws: Dictionary = _session.native_source_context.get("armalion_draws", {})
	var flights: Dictionary = _session.native_source_context.get("armalion_flights", {})
	if draws.is_empty() and flights.is_empty() and _nocked_arrows.is_empty() and _flying_arrows.is_empty(): return
	for id: int in _nocked_arrows.keys():
		var existing := _nocked_arrows[id]
		if draws.has(id) and not draws[id][4] and is_instance_valid(existing): continue
		if is_instance_valid(existing):
			existing.hide()
			existing.get_parent().queue_free()
		_nocked_arrows.erase(id)
	for id: int in draws:
		if draws[id][4] or _nocked_arrows.has(id): continue
		var actor := _session.registry.get_actor(id)
		var rig := _arrow_actor_view(actor) if actor != null else null
		if rig == null: continue
		var shaft := rig.attach_socket(_source.models, _arrow_entry, "Bip01 R Hand", -1, "Bone_weapon_01")
		if shaft != null: _nocked_arrows[id] = shaft
	for serial: int in _flying_arrows.keys():
		if flights.has(serial): continue
		var old := _flying_arrows[serial]
		old.hide()
		if _flying_arrow_captures.has(serial):
			_floor.remove_actor(old.get_instance_id())
			_flying_arrow_captures[serial].queue_free()
			_flying_arrow_captures.erase(serial)
		else:
			old.queue_free()
		_flying_arrows.erase(serial)
	for serial: int in flights:
		var shot: Array = flights[serial]
		var shaft: ModelView = _flying_arrows.get(serial)
		if shaft == null:
			shaft = ModelView.new()
			shaft.set_texture_pak(_source.textures)
			if not shaft.setup(_source.models, _arrow_entry, false):
				shaft.free()
				continue
			add_child(shaft)
			_flying_arrows[serial] = shaft
			if shot[7] != 0:
				var capture := ModelCanvas.new()
				add_child(capture)
				capture.capture(shaft)
				_flying_arrow_captures[serial] = capture
		var direction: Vector3 = shot[5]
		# Shaft geometry runs along local Y. WLD screen Y is opposite the model camera's ground Y.
		var forward := Vector3(direction.x, -direction.y, 0).normalized()
		var basis := Basis(forward.cross(Vector3.BACK), forward, Vector3.BACK)
		var position: Vector3 = shot[4]
		var world := _arrow_curve.unproject_base(Vector2(position.x, position.y))
		var drawn := Vector3((world.x - world.y) * (24.0 / Movement.CELL_TO_WORLD),
			-(world.x + world.y) * (12.0 / Movement.CELL_TO_WORLD), 0.0)
		shaft.transform = Transform3D(_arrow_projection * basis, drawn + _arrow_projection.z * position.z)
		if _flying_arrow_captures.has(serial):
			# Upper-storey shafts share the source character phase, not the exterior 3D layer.
			var cell := _session._armalion_arrow_geometry.ground_cell(position)
			_floor.set_actor(shaft, _flying_arrow_captures[serial], (cell.x + cell.y) * 6400 + cell.x,
				_session.native_source_context["cell_entry_serial"] + serial, [Vector3i(3, -1, 0)])


func _sync_sector_hooks(center: Vector2i) -> void:
	if _source.build != "2001-12-11" or center == _view_sector: return
	_view_sector = center
	var changes := _session.update_armalion_december_sector_window(center)
	for issue: String in changes["errors"]:
		push_warning(issue)
	_refresh_sector_actors()


func _refresh_sector_actors() -> void:
	for id: int in _actors.keys():
		if _sector_actor_visible(_session.registry.get_actor(id)): continue
		_forget_sector_actor(id)
	for id: int in _session.registry.ids():
		if id == _hero.id or _actors.has(id): continue
		var actor := _session.registry.get_actor(id)
		if _sector_actor_visible(actor): _show_sector_actor(actor)


func _forget_sector_actor(id: int) -> void:
	var model: ModelView = _actors[id]
	var capture: ModelCanvas = _raised_actor_captures.get(id)
	if capture != null:
		_floor.remove_actor(model.get_instance_id())
		capture.queue_free()
		_raised_actor_captures.erase(id)
	else:
		model.queue_free()
	_actors.erase(id)


func _replace_sector_actor(id: int) -> void:
	if _actors.has(id): _forget_sector_actor(id)
	var actor := _session.registry.get_actor(id)
	if _sector_actor_visible(actor): _show_sector_actor(actor)


func _sector_actor_visible(actor: ActorState) -> bool:
	if actor == null or actor.hp <= 0: return false
	var cell := Movement.native_cell(actor.native_movement.world_position)
	if not _ground.get(cell / 64, false): return false
	if actor.support_layer == 0: return true
	var visibility := _source.building_visibility(cell)
	if visibility.x < 0 or not _session._armalion_triggers.has_trigger(visibility.x): return false
	if (visibility.y & 0x400) != 0: return true
	# 46A180 chooses the first set bit; 49980E draws only that native support.
	var state: int = _session._armalion_triggers.state(visibility.x)
	return (state & -state) == (1 << actor.support_layer)


func _show_sector_actor(actor: ActorState) -> void:
	var id := actor.id
	var model := ActorModel.build_live(_source, _session, id)
	if model == null:
		push_warning("Cannot draw original sector actor %d" % id)
		return
	_actors[id] = model
	add_child(model)
	if actor.support_layer == 0: return
	var capture := ModelCanvas.new()
	add_child(capture)
	capture.capture(model)
	_raised_actor_captures[id] = capture
	var cell := Movement.native_cell(actor.native_movement.world_position)
	_floor.set_actor(model, capture, (cell.x + cell.y) * 6400 + cell.x,
		actor.native_runtime["cell_entry_order"], [Vector3i(3, -1, 0)])


func _ground_point(screen: Vector2, floor_offset := 0.0) -> Vector2i:
	# The base WLD4 plane is half of the original 96×48 screen lattice.
	var point := _camera.project_position(screen, _camera.global_position.z)
	point.y -= floor_offset
	return Vector2i(Vector2(point.x / 48.0 - point.y / 24.0,
		-point.x / 48.0 - point.y / 24.0) * Movement.CELL_TO_WORLD)


func _process(_delta: float) -> void:
	if _session == null: return
	if _source.build == "2001-12-11" and _view_sector == Source.MISSING_SECTOR:
		_sync_sector_hooks(Movement.native_cell(_hero.native_movement.world_position) / 64)
	var bounds := get_viewport().get_visible_rect().grow(64.0)
	# Orthographic isometric axes attain both minima at top/bottom corners
	# on opposite sides. Pad to admit ground before it enters the viewport.
	var low := Movement.native_cell(_ground_point(bounds.position)).min(
		Movement.native_cell(_ground_point(Vector2(bounds.end.x, bounds.position.y))))
	var high := Movement.native_cell(_ground_point(bounds.end)).max(
		Movement.native_cell(_ground_point(Vector2(bounds.position.x, bounds.end.y))))
	var first := low.clamp(Vector2i.ZERO, Vector2i(6399, 6399)) / 64
	var last := high.clamp(Vector2i.ZERO, Vector2i(6399, 6399)) / 64
	var span := Rect2i(first, last - first + Vector2i.ONE)
	if span == _ground_span: return
	_ground_span = span
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			if _ground.has(key) or not _source.has_sector(key): continue
			var issue := _floor.set_armalion_sector(_source, key)
			_ground[key] = issue.is_empty()
			if not issue.is_empty(): push_warning(issue)
	var retain := span.grow(1)
	for key: Vector2i in _ground.keys():
		if retain.has_point(key): continue
		_floor.remove_sector(key.y * 100 + key.x)
		_ground.erase(key)
	_refresh_sector_actors()
