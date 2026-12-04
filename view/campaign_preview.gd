extends Node3D
## Linux1002 UI_CHARACTER's eight 80-byte descriptors at 08834940.
## 853C9E2 builds the preview kit; 85A39DC and 85A2738 consume it (not the
## level-one gameplay template). The keys below are the native preview slots.
const Model := preload("res://view/model_view.gd")
const HeroLighting := preload("res://shaders/campaign_hero.gdshader")
const ROSTER := [
	["type_npc_gladiator", 2, Vector3(-100, -82.5, -59), -30, Rect2(35, 320, 120, 320), {13:1726, 1:4054}],
	["type_npc_seraphim", 1, Vector3(-86.66667, -120, -26), -45, Rect2(170, 220, 100, 290), {13:4008, 1:4004, 0:4007, 2:4005, 4:4001, 17:4006}],
	["type_npc_daemonin", 9, Vector3(-40, -92.5, -31), 0, Rect2(300, 230, 120, 290), {13:1242, 12:1246, 1:1220, 0:1222, 2:1219, 4:1221}],
	["type_npc_zwerg", 8, Vector3(6.666667, -110, -31.3), -45, Rect2(465, 330, 125, 200), {13:1853, 1:3009, 0:3012, 2:3008, 4:3011}],
	["type_npc_elve", 5, Vector3(40, -150, -14.3), -85, Rect2(605, 240, 65, 230), {12:1743}],
	["type_npc_magician", 3, Vector3(66.66667, -110, -34.3), 45, Rect2(680, 280, 75, 260), {13:1716, 0:3219}],
	["type_npc_darkelve", 4, Vector3(100, -140, -20.6), -45, Rect2(760, 250, 90, 220), {13:1865, 12:1862}],
	["type_npc_vampirelady", 6, Vector3(93.33334, -82.5, -57), 0, Rect2(860, 345, 90, 310), {13:1726, 0:4028}],
]
# shortcut: menu-footage yaw/handedness fits until the native sequence basis is recovered.
const STOCK_FACING := {
	1: Vector2(135, 1), 2: Vector2(150, -1), 3: Vector2(60, 1),
	5: Vector2(255, 1), 6: Vector2(165, 1), 9: Vector2(180, -1),
}

var _models: Sacred.Models
var _items: Sacred.Items
var _weapons: Sacred.Weapons
var _armour: Sacred.Armour
var _textures: Sacred.Pak
var _figure_meshes: Dictionary[Node3D, Array] = {}
var _materials: Dictionary = {}


func highlight(stage: Node3D, selected: String, hovered: String) -> void:
	for figure: Node3D in stage.get_children():
		var lit: bool = figure.name == selected or figure.name == hovered
		for mesh: MeshInstance3D in _figure_meshes[figure]:
			mesh.set_instance_shader_parameter(&"highlighted", lit)


func _ready() -> void:
	RenderingServer.frame_pre_draw.connect(_prepare_visible_figures)


func _prepare_visible_figures() -> void:
	if not (get_viewport().get_parent() as Control).is_visible_in_tree():
		return
	for stage: Node3D in get_children():
		if stage.visible:
			for figure: ModelView in stage.get_children():
				figure.prepare_render()


func mount(install: String, textures: Sacred.Pak) -> void:
	_textures = textures
	_models = Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	_items = Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	_weapons = Sacred.Weapons.new(install.path_join("pak/weapon.pak"))
	_armour = Sacred.Armour.new(install, _items)


func add_fresh(stage: Node3D) -> void:
	for row: Array in ROSTER:
		var body: int = row[1]
		var facing: Vector2 = STOCK_FACING.get(body, Vector2(row[3], 1))
		_add_figure(stage, row[0], body, row[2], facing, row[5])


func add_export(stage: Node3D, hero: Sacred.Hero, side: float) -> void:
	var kit := {}
	var worn := hero.worn_references()
	for record: Dictionary in hero.items():
		var slot := worn.find(record["source_ref"])
		if slot < 0:
			continue
		var id := int(record["definition_id"])
		if _items.is_worn(id):
			id = _armour.worn_record(id, record["native_inline"], hero.character_type)
		if id > 0:
			kit[slot] = id
	# The two shipped level-29 exports occupy import slots 7 and 8.
	var left := side < 0.0
	var slot: Array = ROSTER[6 if left else 7]
	var facing := Vector2(285, 1) if left else Vector2(225, -1)
	_add_figure(stage, hero.class_dir(), hero.character_type, slot[2], facing, kit)


func _add_figure(stage: Node3D, key: String, body: int, source_position: Vector3,
		facing: Vector2, kit: Dictionary) -> void:
	var entry := _models.index_of(_items.name_of(body))
	var figure := Model.new()
	figure.set_texture_pak(_textures)
	if entry < 0 or not figure.setup(_models, entry, false):
		figure.free()
		push_warning("campaign selector: missing body for " + key)
		return
	figure.name = key
	stage.add_child(figure)
	var radians := deg_to_rad(facing.x)
	var sine := sin(radians)
	var cosine := cos(radians)
	var source_basis := Basis(Vector3(-sine, 0, cosine),
		Vector3(cosine, 0, sine) * facing.y, Vector3.UP)
	figure.transform = Transform3D(source_basis, Vector3(source_position.x, source_position.z, source_position.y))
	for slot: int in kit:
		var id: int = kit[slot]
		if id == 0:
			continue
		var model := _models.index_of(_items.name_of(id))
		if model < 0:
			continue
		var texture := _items.texture_of(id)
		var effect := _items.material_fx_of(id)
		if slot == 12 or slot == 13:
			var right := slot == 13
			var category := _items.category_of(id)
			var side := "R" if right else "L"
			var socket := "Bip01 " + side + " Hand"
			var grip := "Bone_weapon_01" if right else "Bone_weapon_02"
			if right and category == 5 and figure.socket_rest(grip) != null:
				socket = grip
			elif category == 13:
				socket = "Bip01 " + side + " Forearm"
				if not right and figure.socket_rest(socket) == null:
					socket = "Bip01 L ForeArm"
			figure.attach_socket(_models, model, socket, texture, grip, false, effect)
		elif slot == 17:
			var wing := figure.attach_socket(_models, model, "Bip01 Spine2", texture, "Bone_spine", true, effect)
			if id == 4006 and wing != null:
				# shortcut: measured stock dock roll until Granny's bind-space
				# conversion is carried through the selector's attached rigs.
				wing.transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(-25.0)), Vector3.ZERO) * wing.transform
		elif slot <= 7 or slot in [14, 15, 16, 18]:
			figure.attach_authored_skin(_models, model, texture, effect)
	var meshes := figure.find_children("*", "MeshInstance3D", true, false)
	_figure_meshes[figure] = meshes
	for mesh: MeshInstance3D in meshes:
		for surface in mesh.get_surface_override_material_count():
			var source := mesh.get_surface_override_material(surface)
			if source is StandardMaterial3D:
				mesh.set_surface_override_material(surface, _lit_material(source))
			elif source is ShaderMaterial and source.shader == PlayerView.NativeObjectShader:
				var lit := ShaderMaterial.new()
				lit.shader = HeroLighting
				for parameter in [&"skin", &"gear_mode", &"gear_texture", &"gear_glow"]:
					lit.set_shader_parameter(parameter, source.get_shader_parameter(parameter))
				mesh.set_surface_override_material(surface, lit)
	# Native stance table at 087938E0, row 0 or row 3 (Dark Elf/Vampiress).
	var main := int(kit.get(13, 0))
	var off := int(kit.get(12, 0))
	var mode := _weapons.mode(_items.weapon_row_of(main if main != 0 else off))
	if main != 0 and off != 0 and _items.category_of(off) != 13:
		mode = 8
	var row := 14 if body == 4 or body == 6 else 1
	var motion := 0
	if mode < 13:
		motion = row + mode
	elif mode == 13:
		motion = 236 if row == 14 else 235
	elif mode == 14:
		motion = row + 12
	var clip := _models.native_motion_entry(entry, motion)
	if clip >= 0:
		figure.play_clip(_models, clip)


func _lit_material(source: StandardMaterial3D) -> ShaderMaterial:
	var skin := source.albedo_texture
	var key: Variant = skin if skin != null else source.albedo_color
	if not _materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = HeroLighting
		material.set_shader_parameter("textured", skin != null)
		if skin != null:
			material.set_shader_parameter("skin", skin)
		else:
			var color := source.albedo_color
			material.set_shader_parameter("plain_color", Vector3(color.r, color.g, color.b))
		_materials[key] = material
	return _materials[key]
