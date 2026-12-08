extends "res://checks/check.gd"

const ModManifest := preload("res://formats/mod_manifest.gd")
const ArmalionModels := preload("res://formats/armalion_models.gd")


func _init() -> void:
	super()
	var inputs := {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--armalion-") and arg.contains("="):
			inputs[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
	var september := str(inputs.get("--armalion-september", ""))
	if inputs.get("--armalion-only") == "arrow-geometry":
		var source := preload("res://formats/armalion_source.gd").new(september.path_join("armalion_us.exe"))
		if expect(source.error.is_empty(), "the original September US fixture must mount"):
			_september_arrow_geometry(source)
		finish()
		return
	if inputs.get("--armalion-only") == "npc-guard":
		var source := preload("res://formats/armalion_source.gd").new(september.path_join("armalion_us.exe"))
		var fighter := GameSession.new()
		fighter.registry = ActorRegistry.new()
		fighter.items = ItemInstances.new()
		var begun := fighter.run_armalion_september_character(source, 3, 1)
		if expect(source.error.is_empty() and begun.get("ok", false),
				"mount the original September staff class and encounter: " + str(begun)):
			_september_inn_experience(fighter, fighter.registry.get_actor(fighter.player_id), false, true)
			var retreat := GameSession.new()
			retreat.registry = ActorRegistry.new()
			retreat.items = ItemInstances.new()
			if expect(retreat.run_armalion_september_character(source, 3, 1).get("ok", false),
					"mount a fresh September retreat fixture") \
					and _september_inn_experience(retreat, retreat.registry.get_actor(retreat.player_id)):
				_september_low_health_retreat(retreat)
		finish()
		return
	var december := str(inputs.get("--armalion-december", ""))
	if not expect(DirAccess.dir_exists_absolute(september) and FileAccess.file_exists(december),
			"both owned Armalion media paths are required"): finish(); return
	var path := "res://formats/armalion_source.gd"
	if not expect(ResourceLoader.exists(path), "the engine cannot mount either original Armalion build"): finish(); return
	var Source: Script = load(path)
	for suffix: String in ["", "_us", "_de"]:
		var sep: RefCounted = Source.new(september.path_join("armalion%s.exe" % suffix))
		if not expect(sep.error.is_empty() and sep.build == "2001-09-20" and sep.variant == suffix.trim_prefix("_")
				and sep.sector_count == 1201 and sep.script_id("INIT") == 1 and sep.script_words(1).size() == 1336,
				"September variant %s opens its 1201-sector map and original init: %s" % [suffix, sep.error]): finish(); return
		var callback: Dictionary = sep.static_script(351876)
		if not expect(callback == {"name": "spTrigger20", "sector": 1172, "id": 17}
				and sep.script_words(17) == PackedInt32Array([255, 59, 134, 1, 33, 0, 0, 0, 17, 17, 255, 63, 1098, 255, 57, 134, 1])
				and sep.static_script(393765).is_empty(),
				"the owned placed object follows its actual static ID to the authored conditional and speech record"): finish(); return
		if not expect(sep.has_method("initial_actor_life") \
				and sep.initial_actor_life(24, 5) == {"level": 5, "hp": 1700, "hp_max": 1700},
				"each September executable selects its own level-scaled life table"): finish(); return
		if not expect(sep.september_weapon_parameters(131) == Vector4i(3, 1, 6, 1)
				and sep.september_weapon_parameters(144) == Vector4i(4, 1, 6, 2)
				and sep.september_weapon_parameters(148) == Vector4i(9, 1, 6, 3)
				and sep.september_weapon_parameters(13).x == -1,
				"September starter staff, sword, and bow retain distinct original potency; creature types cannot enter the weapon table"):
			finish(); return
		if not expect(sep.september_weapon_random_byte(0) == 0 and sep.september_weapon_random_byte(1) == 8
				and sep.september_weapon_random_byte(2) == 109 and sep.september_weapon_random_byte(255) == 249
				and sep.september_weapon_random_byte(-1) == -1 and sep.september_weapon_random_byte(256) == -1,
				"the dedicated original weapon random ring retains both boundaries on every September executable"):
			finish(); return
		if not _september_attack_motion_contract(sep): finish(); return
		if not expect(sep.september_parry(13, 5, PackedByteArray()) == 3
				and sep.september_armor_points(262) == 1000 and sep.september_armor_points(144) == -1
				and sep.september_melee_motion(144, false, -1) == 0 \
				and sep.september_melee_motion(144, false, 30) == 131 \
				and sep.september_melee_motion(144, false, 31) == 130 \
				and sep.september_melee_motion(148, false, 0) < 0,
				"original armor, NPC parry, sword threshold and ranged exclusion use their own tables"):
			finish(); return
		if not expect(sep.september_ranged_motion(146) == 141 and sep.september_ranged_motion(147) == 141 \
				and sep.september_ranged_motion(148) == 140 and sep.september_ranged_motion(149) == 140 \
				and sep.september_ranged_motion(194) == 140 and sep.september_ranged_motion(195) == 141 \
				and sep.september_ranged_motion(196) == 140 and sep.september_ranged_motion(144) < 0 \
				and sep.september_ranged_motion(556) < 0,
				"all source bows use their own weapon flag; an arrow or sword cannot start an aimed pose"):
			finish(); return
		var arrow: Dictionary = sep.item_definition_by_id(556).get("model", {})
		if not expect(arrow == {"name": "ARROW_LONG_XXL.GRN", "entry": 130, "length": 6036, "grn_root": 1264},
				"original type556 points at the authored in-flight arrow, not the bow or a Gold arrow"):
			finish(); return
		if suffix == "_us" and not _september_arrow_geometry(sep): finish(); return
		if not _september_selected_start(sep): finish(); return
		if suffix == "_us":
			var fighter := GameSession.new()
			fighter.registry = ActorRegistry.new()
			fighter.items = ItemInstances.new()
			var begun := fighter.run_armalion_september_character(sep, 3, 1)
			if not expect(begun["ok"], str(begun.get("error", "open the original right-hand staff class"))):
				finish(); return
			if not _september_inn_experience(fighter, fighter.registry.get_actor(fighter.player_id), true):
				finish(); return
	var dec: RefCounted = Source.new(december)
	expect(dec.error.is_empty() and dec.build == "2001-12-11" and dec.sector_count == 1251,
		"December opens from its original unmodified image: " + str(dec.error))
	expect(dec.september_weapon_parameters(144).x == -1 and dec.september_weapon_random_byte(1) == -1,
		"December cannot consume September's weapon profile or random-byte table")
	expect(dec.september_ranged_motion(148) < 0, "December cannot borrow the September ranged weapon selector")
	expect(dec.script_id("init") == 0 and dec.script_id("onSectorEnter064097") == 0
		and dec.script_id("onSectorEnter038029") == 1 and dec.script_words(0) == PackedInt32Array([64, 0, 0]),
		"December resolves absence to its own ID0 stub, not September's init or the #026 alternate")
	if not expect(dec.has_method("script_instructions"), "the source reader cannot frame native ACS instructions"): finish(); return
	var sep: RefCounted = Source.new(september.path_join("armalion_us.exe"))
	if not _instruction_contract(sep, dec): finish(); return
	if not _placed_speech_contract(sep): finish(); return
	if not _item_definition_contract(sep, dec): finish(); return
	if not _bootstrap_contract(sep, dec): finish(); return
	if not _geometry_contract(sep, dec): finish(); return
	if not _texture_contract(sep, dec): finish(); return
	if not _terrain_contract(sep, dec): finish(); return
	if not _scenery_contract(sep, dec): finish(); return
	if not _software_sprite_contract(sep, dec): finish(); return
	if not _saved_view_contract(sep, dec, december): finish(); return
	if not _selected_start_contract(sep, dec): finish(); return
	if not _december_local_wave_contract(dec): finish(); return
	var wrong: RefCounted = Source.new(Sacred.find_install().path_join("sacred"))
	expect(not wrong.error.is_empty() and wrong.script_words(1).is_empty(), "Gold cannot enter the Armalion interpretation path")
	var receipt := str(inputs.get("--armalion-mixed", ""))
	if expect(FileAccess.file_exists(receipt), "an original wrong-archive control is required"):
		var mixed: RefCounted = Source.new(receipt)
		expect(not mixed.error.is_empty() and mixed.sector_count == 0 and mixed.script_words(1).is_empty(),
			"a trusted September executable with a different build's valid archive publishes nothing")
	finish()


func _september_attack_motion_contract(source: RefCounted) -> bool:
	var staff := ArmalionMotion.from_armalion_character(source.models, 50, 0, true)
	var sword := ArmalionMotion.from_armalion_character(source.models, 26, 0, true)
	if not expect(staff != null and sword != null, "bind the exact original bodies before loading their attack clips"):
		return false
	for fixture: Array in [[staff, 138, 556, 2899, 950], [sword, 130, 352, 1780, 600], [sword, 131, 338, 1860, 600]]:
		var owner: ActorMotion = fixture[0]
		var descriptor := owner.descriptor(fixture[1])
		if not expect(descriptor.get("entry") == fixture[2] and descriptor.get("duration_ms") == fixture[3]
				and descriptor.get("contact_ms") == fixture[4] and descriptor.get("duration", 0.0) > 0.0,
				"each original weapon pose exposes the authored event clock separately from its Granny timeline"):
			return false
	var skeleton := ArmalionMotion.from_armalion_character(source.models, source.item_definition_by_id(13)["model"]["entry"], 0, true)
	if not expect(skeleton != null and skeleton.descriptor(140).get("entry") == 599 \
			and skeleton.descriptor(140).get("duration_ms") == 2260 and skeleton.descriptor(140).get("contact_ms") == 850 \
			and skeleton.descriptor(141).is_empty() and staff.descriptor(141).get("entry") == 551 \
			and staff.descriptor(141).get("contact_ms") == 950,
			"the skeleton owns the shortbow clock while human crossbow timing has a different clip and release"):
		return false
	return expect(staff.descriptor(139).is_empty() and staff.descriptor(142).is_empty(),
		"an unsupported and an unresolved original attack pose cannot be substituted")


func _september_arrow_geometry(source: RefCounted) -> bool:
	const Arrow := preload("res://world/armalion_arrow.gd")
	const MoveCurve := preload("res://world/armalion_move_curve.gd")
	var sampler := Arrow.new()
	var curve := MoveCurve.new()
	var ground := func(_cell: Vector2i) -> bool: return true
	if not expect(sampler.in_sight(Vector3.ZERO, Vector3(828, 0, 0), ground) \
			and not sampler.in_sight(Vector3.ZERO, Vector3(828.001, 0, 0), ground),
			"the original aim range admits 828 native units but not the next sample"):
		return false
	var from := curve.project_base(Vector2(Movement.cell_center(Vector2i(4013, 6178))))
	var to := curve.project_base(Vector2(Movement.cell_center(Vector2i(4013, 6185))))
	var blocked := func(cell: Vector2i) -> bool: return cell != Vector2i(4013, 6182)
	if not expect(not sampler.in_sight(Vector3(from.x, from.y, 56), Vector3(to.x, to.y, 56), blocked) \
			and Arrow.advance(Vector3(10, 20, 30), Vector3.RIGHT, 0.25) == Vector3(135, 20, 30),
			"an intermediate world cell can obstruct aim; released flight moves exactly 125 units in 250 ms"):
		return false
	var entry: int = source.item_definition_by_id(13)["model"]["entry"]
	var skeleton := ModelView.new()
	skeleton.set_texture_pak(source.textures)
	var control := ArmalionMotion.from_armalion_character(source.models, entry, 0, true)
	if not skeleton.setup(source.models, entry, false) or not control.begin_armalion_combat_pose(140, 1.0):
		skeleton.free()
		return expect(false, "original archer geometry and its motion must load together")
	control.advance(0.8)
	var sampled := skeleton.apply_native_motion(source.models, control)
	var chest := skeleton.native_bone_position("Bip01 Spine2")
	var from_chest := chest + Vector3(100, 0, 0)
	var hit := skeleton.native_body_ray(from_chest, Vector3.LEFT)
	var miss := skeleton.native_body_ray(from_chest + Vector3(0, 0, 200), Vector3.LEFT)
	skeleton.free()
	return expect(sampled and hit.is_finite() and not miss.is_finite() \
			and Arrow.contacts_mesh(Vector3.ZERO, Vector3(20, 0, 0)) \
			and not Arrow.contacts_mesh(Vector3.ZERO, Vector3(20.01, 0, 0)),
			"the original animated skeleton admits a real chest ray, refuses an overhead miss and retains the 20-unit contact bound")


func _december_local_wave_contract(dec: RefCounted) -> bool:
	const Wave := preload("res://world/armalion_local_wave.gd")
	var origin := Vector2i(4128, 6240)
	var enter := func(cell: Vector2i) -> bool:
		return dec.armalion_base_floor_open(dec.world_patch(cell))
	for row: Array in [[Vector2i(4128, 6241), 254], [Vector2i(4128, 6246), 249],
			[Vector2i(4126, 6244), 249], [Vector2i(4134, 6241), 248]]:
		var target: Vector2i = row[0]
		var grid := Wave.strict(origin, target, enter)
		var delta := target - origin
		if not expect(grid.size() == 2601 and grid[Wave.CENTER + delta.x + delta.y * Wave.EDGE] == row[1],
				"the original start's strict weighted route seed differs at %s" % str(target)): return false
	if not expect(Wave.route(origin, Vector2i(4128, 6241), enter) == PackedVector2Array([
			Vector2(4128, 6240), Vector2(4128, 6241)]) \
			and Wave.route(origin, Vector2i(4126, 6244), enter) == PackedVector2Array([
				Vector2(4128, 6240), Vector2(4128, 6241), Vector2(4128, 6242),
				Vector2(4127, 6243), Vector2(4126, 6244)]),
			"the native score gradient and open-corner merge produce the expected route cells"): return false
	return expect(Wave.strict(origin, Vector2i(4108, 6220), enter).is_empty()
		and Wave.strict(origin, origin + Vector2i(0, 25), enter).is_empty(),
		"closed native terrain and the strict window rim cannot seed a local route")

func _software_sprite_contract(sep: RefCounted, dec: RefCounted) -> bool:
	for row: Array in [[sep, 8192], [dec, 15360]]:
		var source: RefCounted = row[0]
		var sprite: Dictionary = source.software_sprite(row[1])
		var image: Image = sprite.get("image")
		if not expect(image != null and image.get_size() == Vector2i(54, 127) \
				and _sha(image.get_data()) == "8bdf8098e4d42b1d66b134c375179049931ccb06c4022e93142f8ef046c3acc8",
				"the real software-only sprite keeps literal color and transparent span positions"): return false
		var anchored: Dictionary = source.software_sprite(21)
		if not expect(anchored.get("anchor") == Vector2i(-1, -1) \
				and source.software_sprite(0).is_empty() and source.software_sprite(65536).is_empty(),
				"software sprites preserve signed anchors and reject IDs outside their own index"): return false
	for row: Array in [[sep, Vector2i(4122, 5907), 359373, 8196, Vector2i(77, 348)],
			[dec, Vector2i(2481, 1913), 132823, 15433, Vector2i(45, 67)]]:
		var source: RefCounted = row[0]
		var placed: Dictionary = source.static_chain(source.world_patch(row[1])["static"])[0]
		var sequence: Dictionary = source.static_sequence(placed["type"])
		if not expect(placed["id"] == row[2] and placed["flags"] == 0 and not sequence.is_empty()
				and sequence["frames"].size() == 1 and sequence["frames"][0]["id"] == row[3]
				and sequence["frames"][0]["size"] == row[4],
				"original exterior statics bind their own software-only images"): return false
	const Software := preload("res://formats/armalion_gfx.gd")
	var bad := "GraphiMix".to_ascii_buffer()
	bad.resize(30)
	bad.encode_u32(10, 12)
	bad.encode_u16(18, 1)
	bad.encode_u16(20, 1)
	bad.encode_u16(26, 2)
	bad[28] = 0x81
	return expect(Software.decode(bad).is_empty(), "a literal pixel cannot borrow the next row's bytes")


func _saved_view_contract(sep: RefCounted, dec: RefCounted, disc: String) -> bool:
	if not expect(sep.bundled_view().is_empty() and dec.bundled_view() == {
			"slot": 0, "kind": 0x83, "object_refs": Vector2i(5, 5), "screen_center": Vector2i(-27685, 125813)},
			"December's actual selected cWorldView2 preserves the native centre and both object operands"): return false
	var file := FileAccess.open(disc, FileAccess.READ)
	file.seek(539158 * 2048)
	var packet := file.get_buffer(627319)
	const SaveView := preload("res://formats/armalion_save_view.gd")
	packet.encode_u32(41188 + 6 + 4, 41564)
	if not expect(SaveView.selected(packet).is_empty(), "a view extent cannot cross into the next save chunk"): return false
	packet.encode_u32(41188 + 6 + 4, 41386)
	packet.encode_u16(41188 + 4, 8)
	return expect(SaveView.selected(packet).is_empty(), "an unoccupied selected slot cannot borrow slot zero")


func _selected_start_contract(sep: RefCounted, dec: RefCounted) -> bool:
	for source: RefCounted in [sep, dec]:
		var geometry: Dictionary = source.start_geometry()
		if not expect(geometry.get("screen_center") == Vector2i(-101376, 248856) \
				and geometry["position"] == Vector2i(221558, 334900) \
				and geometry["patch"]["sector"] == (1173 if source == sep else 1223),
				"each WLK header selects its exact native starting patch"): return false
	for row: Array in [[Vector2i(4128, 6240), true], [Vector2i(1494, 2784), true],
			[Vector2i(4428, 1350), false], [Vector2i(4456, 1352), false],
			[Vector2i(1829, 3088), false], [Vector2i(1850, 3092), false], [Vector2i(-1, 0), false]]:
		if not expect(dec.armalion_base_floor_open(dec.world_patch(row[0])) == row[1],
				"December plain terrain admission differs at %s" % str(row[0])): return false
	var blocked: Dictionary = dec.world_patch(Vector2i(4128, 6240))
	blocked["flags"] = int(blocked["flags"]) | 0x80000000
	if not expect(not dec.armalion_base_floor_open(blocked) \
			and sep.armalion_base_floor_open(sep.start_geometry()["patch"]),
			"both builds use their own WLD patch, and the native obstruction bit refuses passage"): return false
	const Bootstrap := preload("res://world/armalion_bootstrap.gd")
	const Model := preload("res://view/armalion_actor_model.gd")
	var mage: Dictionary = Bootstrap.prepare_selected_character(dec, 3)
	if not expect(mage["ok"] and mage["type"] == 3 \
			and mage["model"]["name"] == "MAGICAN.GRN" and mage["life"]["hp"] == 30 \
			and mage["equipment"].size() == 1 and mage["equipment"][10]["type"] == 1715,
			"the original December type-3 branch owns its body and the one authored starting staff"): return false
	var bodies := ["AMAZONE.GRN", "WARRIOR.GRN", "MAGICAN.GRN", "SORCERESS.GRN", "ELVE_MAGICAN.GRN",
		"ELVE_SORCESS.GRN", "WITCH.GRN", "DRUID.GRN", "BOR_PRIESTES.GRN", "BOR_PRIEST.GRN",
		"PX_THIEF_FEM.GRN", "PX_THIEF_MAL.GRN"]
	for type: int in range(1, 13):
		var selected := Bootstrap.prepare_selected_character(dec, type)
		if not expect(selected["ok"] and selected["type"] == type and selected["model"]["name"] == bodies[type - 1] \
				and selected["position"] == Vector2i(221558, 334900) \
				and selected["character_settings"].decode_u32(0) == type \
				and selected["character_settings"][0x7e] == 4, "original selected body and level4 packet for type %d" % type):
			return false
		var worn: Dictionary = selected["equipment"]
		var bag: PackedInt32Array = selected["inventory"]
		var hand := 1724 if type == 2 else (1715 if type >= 3 and type <= 10 else 1729)
		if not expect(worn[10]["type"] == hand and worn.size() == (2 if type == 1 else 1),
				"original selected worn slots for type %d" % type): return false
		match type:
			1:
				if not expect(worn[1]["type"] == 3082 and bag == PackedInt32Array([1755, 1766, 1772, 1728,
						3085, 3086, 3087, 3088]), "Amazon owns its armor and eight authored inventory insertions"):
					return false
			2:
				if not expect(bag == PackedInt32Array([1755, 1712, 1772, 1756, 1715, 1717, 1720, 1726, 1731,
						1732, 1764, 1766, 3145, 3146, 3147, 3148, 4864, 4864, 1754]),
						"Warrior preserves start inventory order and two separate seal rings"): return false
			11, 12:
				if not expect(bag == PackedInt32Array([1712]), "original thief starts with one bagged dagger"): return false
			_:
				if not expect(bag.is_empty(), "staff-only branch must not acquire other starter items"): return false
		var live := GameSession.new()
		live.registry = ActorRegistry.new()
		live.items = ItemInstances.new()
		if not expect(live.run_armalion_december_character(dec, type)["ok"], "publish original class %d" % type): return false
		var who := live.registry.get_actor(live.player_id)
		var actual_bag := PackedInt32Array()
		for item: ItemInstances.Instance in live.items.all_instances():
			if not expect(item.owner_id == who.id, "starter gear has only the new actor as its owner"): return false
			if item.location == ItemInstances.Location.INVENTORY: actual_bag.append(item.definition_id)
			else:
				if not expect(item.location == ItemInstances.Location.EQUIPPED and worn[item.slot]["type"] == item.definition_id,
						"starter gear is worn in its authored slot, never dropped"): return false
		if not expect(actual_bag == bag, "the authoritative bag retains distinct original copies in order"): return false
		var group := 2 if type == 2 else 1
		var model_entry: int = selected["model"]["entry"]
		var rig := Model.build_live(dec, live, who.id)
		var rig_ok := rig != null and rig.worn_attached == worn.size()
		if rig != null: rig.free()
		if not expect(rig_ok, "the selected original type %d builds its own worn rig" % type): return false
		if not expect(who.native_motion.begin_armalion_pose(2, 1.0)
				and who.native_motion.queued_entry() == dec.models.native_motion_entry(model_entry, 80 + group),
				"selected type %d binds the original equipped run descriptor" % type): return false
	if not expect(not Bootstrap.prepare_selected_character(dec, 0)["ok"] \
			and not Bootstrap.prepare_selected_character(dec, 13)["ok"],
			"non-roster type never borrows a valid starter branch"): return false
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	var wrong := session.run_armalion_december_character(sep, 3)
	if not expect(not wrong["ok"] and session.registry.count() == 0 and session.items.count() == 0,
			"an unsupported build cannot publish a selected player or allocate gear"): return false
	var started := session.run_armalion_december_character(dec, 3)
	if not expect(started["ok"] and session.player_id == 1 and session.registry.count() == 1,
			"the owned original branch publishes one selected player"): return false
	var hero := session.registry.get_actor(session.player_id)
	var packet: PackedByteArray = hero.native_runtime["armalion_character_settings"]
	if not expect(_sha(packet) == "4f991013f420d524970e03f6280adabd5792bd368f32f5c40ec2f088fa7eb4aa" \
			and hero.native_movement.world_position == Vector2i(221558, 334900) \
			and hero.native_runtime["occupancy_cell"] == Vector2i(4128, 6240) \
			and session.items.instance(1).owner_id == hero.id,
			"native level-four settings, occupancy and worn staff share the real player identity"): return false
	var entry: int = mage["model"]["entry"]
	if not expect(dec.models.native_motion_entry(entry, 1) == 384 \
			and dec.models.native_motion_entry(entry, 72) == 381 \
			and dec.models.native_motion_entry(entry, 80) == 382 \
			and hero.native_motion.sample_active_entry() == 384,
			"December resolves actual idle, walk and run ordinals without Gold rows"): return false
	var walk: Vector3i = ArmalionModels.travel_fields(dec.models, entry, 72)
	if not expect(walk == Vector3i(4411, 6283, 100) \
			and ArmalionModels.travel_fields(dec.models, entry, 80) == Vector3i(11456, 3141, 100) \
			and ArmalionModels.travel_fields(dec.models, entry, 255) == Vector3i(-1, -1, -1),
			"December's movement descriptors retain their own integral fields"): return false
	hero.native_motion.advance(0.31)
	hero.native_motion.advance(0.02)
	var actors := SaveState.snapshot({"registry": session.registry})
	var cold := ActorRegistry.new()
	var factory := func(row: Dictionary, _motion: Dictionary) -> Variant:
		return ArmalionMotion.from_armalion_character(dec.models, entry, 1) if int(row["native_type"]) == 3 \
			else {"error": "wrong source actor for the selected idle"}
	if not expect(not session.run_armalion_december_character(dec, 3)["ok"] \
			and SaveState.restore(actors, {"registry": cold, "native_motion_factory": factory}).is_empty() \
			and cold.get_actor(hero.id).native_runtime["armalion_character_settings"] == packet \
			and cold.get_actor(hero.id).native_motion.snapshot() == hero.native_motion.snapshot(),
			"repeat start refuses; the shared actor fragment restores the character packet and pose phase"): return false
	var body: ModelView = Model.build_live(dec, session, session.player_id)
	var attached := body != null and body.worn_attached == 1 and body.textured_surfaces > 0 \
		and body.anim_bound == 54 and is_equal_approx(body.anim_length, 1.18) \
		and is_equal_approx(hero.native_motion.sample_active_time, 0.31)
	if body != null: body.free()
	if not expect(attached, "the live wearer samples its own animated rig and committed staff"): return false
	var motion := hero.native_motion
	if not expect(motion.begin_armalion_pose(1, 1.0) and motion.queued_entry() == 381 \
			and motion.blend_duration == 0.25 and not motion.begin_armalion_pose(3, 1.0),
			"the original walk replaces idle through the December envelope"): return false
	motion.advance(0.125)
	if not expect(motion.sample_weight == 0.5 and motion.sample_active_entry() == 384,
			"the shared sampler retains half of the original idle at the blend midpoint"): return false
	motion.advance(0.125)
	motion.advance(0.0)
	if not expect(motion.action_name() == "WALK" and motion.sample_active_entry() == 381 \
			and motion.begin_armalion_pose(2, 1.0) and motion.queued_entry() == 382,
			"the prototype walk and run are not misclassified as Gold attacks"): return false
	var goal := Vector2i(4128, 6241)
	var narrow_goal := Vector2i(4123, 6240)
	if not expect(session.plan_armalion_route(narrow_goal) == PackedVector2Array([
			Vector2(4128, 6240), Vector2(4127, 6240), Vector2(4126, 6240),
			Vector2(4125, 6240), Vector2(4124, 6240), Vector2(4123, 6240)]),
			"the December route can traverse the original narrow path when the strict pass cannot"): return false
	var path := PackedVector2Array([Vector2(4128, 6240), Vector2(goal)])
	if not expect(session.plan_armalion_route(goal) == path \
			and session.plan_armalion_route(Vector2i(4108, 6220)).is_empty(),
			"the live selected Magician gets its real route but not a water route"): return false
	var admitted := session.run_armalion_sector_hook(dec, Vector2i(51, 34))
	if not expect(admitted["ok"] and admitted["born"].size() == 1,
			"the original December sector supplies a second creature as the route control"): return false
	var occupant := session.registry.get_actor(admitted["born"][0])
	occupant.native_movement.bind_native_position(Movement.cell_center(goal), occupant.facing)
	occupant.cell = Movement.world_to_cell(occupant.native_movement.world_position)
	session._stamp_native_cell(occupant)
	if not expect(session.plan_armalion_route(goal).is_empty(),
			"another live creature in the accepted cell blocks the proposed route"): return false
	hero.native_target_id = occupant.id
	if not expect(session.plan_armalion_route(goal) == path,
			"the native selected-target exception admits the same cell"): return false
	hero.native_target_id = 0
	var living_hp := occupant.hp
	occupant.hp = 0
	if not expect(session.plan_armalion_route(goal) == path \
			and hero.native_movement.world_position == Vector2i(221558, 334900),
			"a dead occupant no longer blocks; route planning cannot commit displacement"): return false
	const NativeCurve := preload("res://world/armalion_move_curve.gd")
	var curve := NativeCurve.new()
	var from := curve.project_base(Vector2(hero.native_movement.world_position))
	var stamp: int = hero.native_runtime["cell_entry_order"]
	if not expect(curve.bind(from, 0.0, 0.0, 8.0) and session.commit_armalion_base_sample(curve, 24.0) \
			and hero.native_movement.world_position == Vector2i(221583, 334874) \
			and hero.native_runtime["cell_entry_order"] == stamp,
			"a genuine within-cell sample moves without a duplicate occupancy insertion"): return false
	var next_cell := Vector2i(4128, 6239)
	occupant.hp = living_hp
	occupant.native_movement.bind_native_position(Movement.cell_center(next_cell), occupant.facing)
	occupant.cell = Movement.world_to_cell(occupant.native_movement.world_position)
	session._stamp_native_cell(occupant)
	var speed := float(walk.x) / 100.0
	if not expect(session.advance_armalion_base_sample(curve, 24.0, 0.025, speed, 25.0) == 24.0 \
			and hero.native_movement.world_position == Vector2i(221583, 334874) \
			and hero.native_runtime["cell_entry_order"] == stamp,
			"an occupied sample refuses before changing position or occupancy"): return false
	occupant.hp = 0
	var prior_order: int = session.native_source_context["cell_entry_serial"]
	return expect(session.advance_armalion_base_sample(curve, 24.0, 0.025, speed, 25.0) == 25.0 \
		and hero.native_movement.world_position == Vector2i(221584, 334873) \
		and hero.native_runtime["occupancy_cell"] == next_cell \
		and hero.native_runtime["cell_entry_order"] == prior_order + 1,
		"an admitted curve sample crosses the original WLD edge and publishes one occupancy change")


func _geometry_contract(sep: RefCounted, dec: RefCounted) -> bool:
	for row: Array in [[sep, 18, 1874, Vector3(2.1676824, 6.6355314, 55.7911263)],
			[dec, 18, 1874, Vector3(2.1676824, 6.6355314, 55.7911263)],
			[sep, 166, 60, Vector3(1.2192477, 35.6786041, 0.9322947)],
			[dec, 169, 60, Vector3(1.2192477, 35.6786041, 0.9322947)]]:
		var source: RefCounted = row[0]
		var entry: int = row[1]
		var geometry: Dictionary = source.models.mesh_arrays(entry)
		if not expect(geometry.get("triangle_count", 0) == row[2] \
				and geometry["positions"][0].is_equal_approx(row[3]),
				"%s model %d decodes its original vertices and triangle indices" % [source.build, entry]):
			return false
		print("ARMALION mesh %s %d: %d triangles, %d vertices, %d UVs" % [source.build,
			entry, geometry["triangle_count"], geometry["vertex_count"], geometry["uvs"].size()])
	return true


func _texture_contract(sep_source: RefCounted, dec_source: RefCounted) -> bool:
	var sep: Sacred.Pak = sep_source.textures
	var dec: Sacred.Pak = dec_source.textures
	for row: Array in [[sep, "soldier_cloth.tga", 2436, Vector2i(256, 256), "6d2c6272c3a982138dea6f3485a3872819562212606a07dd60cd2face775aebc"],
			[dec, "soldier_cloth.tga", 3080, Vector2i(256, 256), "1b21d5a8fd9b8623284acf1b9f383d232ec5ddbf55098acbdf38f3964fbf8711"],
			[sep, "sword.bmp", 2341, Vector2i(16, 64), "0d49384a86ff09fcd798f34530b7b83dfaefdfa8e19a2bfd3926a6d81262ac14"],
			[dec, "sword.bmp", 2955, Vector2i(16, 64), "b301b6521ce2a55a1d218edee66daae9f18fe090bf035ef23455b6c1a9476803"],
			[sep, "UI_IV_WEAPON_SWORD2H_BORON.TGA", 536, Vector2i(64, 64), "ba77159bb7f4cdaf25f5a338ca68182fcfe2617a877fafc3915359681766a2f2"],
			[dec, "UI_IV_WEAPON_SWORD2H_BORON.TGA", 539, Vector2i(64, 64), "de5f3380e54529c5fb785c2cd1c7d26bcc20f3190282583eb53c75fe2cd3f2ce"],
			[sep, "UI_TB_LEAF04.TGA", 5, Vector2i(256, 256), "bda38c8de895c023f9237643b6ce465f0bd45c75a920185da2c2e1201e3ed5f7"],
			[dec, "UI_WMAP_CLOUD3.TGA", 345, Vector2i(128, 128), "554d00dba02499e953f90b3f86f04350d9f034c8791592418bdab3b00a44357f"]]:
		var pak: Sacred.Pak = row[0]
		var id := Sacred.TextureFormat.find_model_texture(pak, row[1])
		var img := Sacred.TextureFormat.decode_texture(pak, id) if id >= 0 else null
		if not expect(id == row[2] and img != null and img.get_size() == row[3] \
				and _sha(img.get_data()) == row[4],
				"prototype texture %s decodes its build's exact RGBA pixels" % row[1]): return false
	var canvas_raw := Sacred.TextureFormat.decode_texture(sep, 2436, true)
	if not expect(canvas_raw != null and _sha(canvas_raw.get_data()) \
			== "bd87a3e8acde8c3dbdbc6248d862ee06851481b8b9e8317b687e94e0a509c607",
			"raw prototype pixels present alpha first when consumed by the floor painter"): return false
	for row: Array in [[sep_source, [18, 166]], [dec_source, [18, 169]]]:
		for entry: int in row[1]:
			var view := ModelView.new()
			view.set_texture_pak(row[0].textures)
			var ready := view.setup(row[0].models, entry, false)
			var applied := view.textured_surfaces
			view.free()
			if not expect(ready and applied == 1,
					"%s mesh %d builds with its original texture, not a flat material" \
					% [row[0].build, entry]): return false
	return true


func _terrain_contract(sep: RefCounted, dec: RefCounted) -> bool:
	for row: Array in [[sep, Vector2i(2802, 2834), 586, 1001, 10, "iso32.tga",
			"2036d319e8a0b6fba0bf1ba592e561a179d874ca1b4e61563af7b88ca4062cd4",
			Vector4i(0, -7, -7, 0), Vector4i(225, 223, 225, 225), PackedInt32Array([3666, 0])],
			[dec, Vector2i(3284, 2223), 468, 802, 0, "iso26.tga",
			"578790cfe2ec3bde95ee2cb4eccb0979ffa23e2a6aa92665decb4d7ed9da0255",
			Vector4i.ZERO, Vector4i(255, 253, 255, 255), PackedInt32Array()]]:
		var source: RefCounted = row[0]
		if not expect(source.has_method("terrain_tile"), "a v4 birth cell cannot resolve its original ground"): return false
		var ground: Dictionary = source.terrain_tile(row[1])
		if not expect(ground == {"tile": row[2], "texture": row[3], "slot": row[4], "name": row[5],
				"heights": row[7], "light": row[8], "overlays": row[9], "static": 0, "flags": 0},
				"%s v4 birth patch points to its own ISO record and atlas slot" % source.build): return false
		var img := Sacred.TextureFormat.decode_texture(source.textures, ground["texture"], true)
		if not expect(img != null and img.get_size() == Vector2i(256, 256) and _sha(img.get_data()) == row[6],
				"terrain painter receives alpha-first encoded color from the original atlas"): return false
	var masked: Dictionary = sep.terrain_tile(Vector2i(2806, 2834))
	if not expect(masked.get("overlays") == PackedInt32Array([586, 1478, 3666, 0]),
			"prototype floor takes masked color from the high tile and coverage from low"): return false
	var steep: Dictionary = dec.terrain_tile(Vector2i(3299, 2211))
	var raw: Dictionary = dec.world_patch(Vector2i(3299, 2211))
	if not expect(raw.get("heights") == Vector4i(1, 2, 1, 1) and steep.get("heights") == Vector4i.ZERO \
			and steep.get("light") == Vector4i(255, 255, 255, 255) \
			and steep.get("overlays") == PackedInt32Array([5092, 0]),
			"native flag 2 leaves base vertices flat white while retaining raw world heights"): return false
	return expect(dec.terrain_tile(Vector2i(8 * 64, 69 * 64)).is_empty(),
		"missing December sector returns no ground instead of sampling tile zero")


func _scenery_contract(sep: RefCounted, dec: RefCounted) -> bool:
	for row: Array in [[sep, Vector2i(2801, 2841), 179106, 1701, Vector2i(-2110, 134992),
			401, Vector2i(381, 426), 36, 3500, Rect2i(46, 0, 64, 64), Rect2(0, 0, 0.25, 0.25)],
			[dec, Vector2i(3289, 2221), 253308, 10307, Vector2i(51215, 132086),
			2138, Vector2i(93, 203), 5, 12383, Rect2i(22, 0, 64, 64), Rect2(0, 0, 1, 1)]]:
		var source: RefCounted = row[0]
		var head: int = source.world_patch(row[1])["static"]
		var chain: Array[Dictionary] = source.static_chain(head)
		if not expect(head == row[2] and not chain.is_empty() and chain[0]["type"] == row[3] \
				and chain[0]["position"] == row[4], "%s original cell owns this placed static" % source.build): return false
		var result: Dictionary = source.static_sequence(row[3])
		if not expect(not result.is_empty() and result["frames"].size() == 1 and result["ticks"] == 0,
				"still-art records publish one frame and no clock"): return false
		var sprite: Dictionary = result["frames"][0]
		if not expect(sprite.get("id") == row[5] and sprite.get("size") == row[6] \
				and sprite["tiles"].size() == row[7] \
				and sprite["tiles"][0] == {"tex": row[8], "dst": row[9], "src": row[10]},
				"%s ITM selects its own MIX packet and authored TEX UVs" % source.build): return false
		var texture := Sacred.TextureFormat.decode_texture(source.textures, row[8], true)
		if not expect(texture != null and texture.get_size() == (Vector2i(256, 256) if source == sep else Vector2i(64, 64)),
				"the selected native MIX tile resolves to its original-sized image"): return false
	var stacked: Array[Dictionary] = sep.static_chain(sep.world_patch(Vector2i(2804, 2825))["static"])
	if not expect(stacked.size() >= 2 and stacked[0]["id"] == 179048 and stacked[1]["id"] == 179049 \
			and sep.static_chain(0).is_empty() and dec.static_chain(0xffffffff).is_empty() \
			and dec.static_sequence(0).is_empty() and sep.static_sequence(0xffffffff).is_empty() \
			and sep.static_sequence(3231).is_empty(), "invalid or incomplete sprite frames cannot publish"): return false
	for row: Array in [[sep, 3138, Vector2i(4017, 6194), 342071],
			[dec, 10306, Vector2i(3291, 2254), 253758]]:
		var source: RefCounted = row[0]
		var head: int = source.world_patch(row[2])["static"]
		var objects: Array[Dictionary] = source.static_chain(head)
		var sequence: Dictionary = source.static_sequence(row[1])
		if not expect(objects.any(func(o: Dictionary) -> bool: return o["id"] == row[3] and o["type"] == row[1]) \
				and sequence.get("ticks") == 30 and sequence["frames"].size() == 8 \
				and sequence["frames"][0]["id"] == 4000 and sequence["frames"][7]["id"] == 4007 \
				and sequence["frames"][0]["anchor"] != sequence["frames"][7]["anchor"],
				"%s authentic placement consumes eight distinct frame records at 300 ms each" % source.build): return false
	if not expect(sep.projected_scenery_material(1000) == Vector2i(675, 12)
			and dec.projected_scenery_material(1033) == Vector2i(681, 12)
			and dec.projected_scenery_material(0).x == -1,
			"both authored decal types resolve only through their original build's material fields"): return false
	return true


func _instruction_contract(sep: RefCounted, dec: RefCounted) -> bool:
	for row: Array in [[sep, 59, 1279], [dec, 18, 1681]]:
		var total := 0
		for id in int(row[1]):
			var body: Dictionary = row[0].script_instructions(id)
			if not expect(body["ok"], "owned function %d did not frame: %s" % [id, body.get("error", "")]): return false
			total += body["instructions"].size()
		if not expect(total == row[2], "no argument words are mistaken for opcodes or discarded"): return false
	var init: Array = sep.script_instructions(1)["instructions"]
	if not expect(init[0]["arguments"] == ["TYPE_NPC_SOLDIER_black_leather", 2802, 2834, 0] \
			and init[0]["name"] == "item_createOnPatch" and init[0]["writes_r0"] \
			and init[1]["opcode"] == 3 and init[2]["arguments"] == [0, "npcDialog008"],
			"first actor and dialogue preserve string position, numeric operands and register-mode entry"): return false
	var trigger: Array = sep.script_instructions(17)["instructions"]
	if not expect(trigger[1] == {"word": 4, "opcode": 33, "arguments": [0, 0, 0]} \
			and trigger[2] == {"word": 8, "opcode": 17, "arguments": [17]} \
			and trigger[3]["name"] == "playSpeechResource" and trigger[3]["arguments"] == [1098],
			"the original placed trigger frames AND, taken branch to the end and speech as separate instructions"): return false
	var sector: Array = dec.script_instructions(3)["instructions"]
	return expect(sector[0]["id"] == 33 and sector[0]["name"] == "item_getLookup" \
		and sector[0]["arguments"] == [517] and sector[1] == {"word": 3, "opcode": 5, "arguments": [0, -1]} \
		and sector[4]["id"] == 28 and sector[4]["name"] == "item_createOnPatch" \
		and sector[4]["arguments"].slice(1) == [3284, 2223, 0] \
		and not dec.script_instructions(18)["ok"],
		"December uses its own API IDs and signed comparison, and refuses an invalid function index")


func _placed_speech_contract(source: RefCounted) -> bool:
	var path := "res://world/armalion_placed_script.gd"
	if not expect(ResourceLoader.exists(path), "the engine cannot execute the owned placed speech triggers"): return false
	var Runtime: Script = load(path)
	var us: RefCounted = Runtime.new(source, "us", source.open_trigger_state())
	var original: PackedInt32Array = us.triggers.snapshot_states()
	if not expect(not us.enter(351876, 1171, {})["ok"] and us.triggers.snapshot_states() == original,
			"the right static id in the wrong sector does not consume its trigger"): return false
	var first: Dictionary = us.enter(351876, 1172, {})
	if not expect(first["ok"] and first["speech"].size() == 1 and us.triggers.state(134) == 1,
			"actual spTrigger20 sets its original trigger bit and issues one speech asset"): return false
	var english: AudioStreamMP3 = first["speech"][0]
	if not expect(english.resource_name == "US_INHABITANTS_11_2.MP3" and english.get_length() > 0.0 \
			and _sha(english.data) == "c1d1d6b9b3d1842142caa198fb1414d4bc3ddf9e3ed445866b3db2faf617e4b0",
			"US speech decodes the complete indexed MPEG payload from the owned sound bank"): return false
	var saved: PackedInt32Array = us.triggers.snapshot_states()
	var de: RefCounted = Runtime.new(source, "de", source.open_trigger_state())
	if not expect(de.triggers.restore_states(saved), "a fresh source TRG owner restores the authored state"):
		return false
	var spent: Dictionary = de.enter(351876, 1172, {})
	if not expect(spent["ok"] and spent["speech"].is_empty() and de.triggers.snapshot_states() == saved,
			"the recovered bitwise condition skips the side effects on cold reentry"): return false
	var second: Dictionary = de.enter(342426, 1171, {})
	if not expect(second["ok"] and second["speech"].size() == 1 and de.triggers.state(134) == 3,
			"spTrigger21 uses its independent mask, preserving the spent bit from spTrigger20"): return false
	var german: AudioStreamMP3 = second["speech"][0]
	return expect(german.resource_name == "DE_INHABITANTS_12_1.MP3" and german.get_length() > 0.0 \
			and _sha(german.data) == "cf4b9417e038f5d2cfebfe6cecda2a2da4d2479accc17f0a475683728df3b1c2",
			"the DE bank selects the designated original speech, not the US slot with the same index")


func _sha(data: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()


func _item_definition_contract(sep: RefCounted, dec: RefCounted) -> bool:
	if not expect(sep.has_method("item_definition"), "the source mount cannot resolve authored item types"): return false
	var cases := [
		[sep, "TYPE_NPC_SOLDIER_BLACK_LEATHER", 93, 3, 258, "dcebd75cb8c7ea74be9c3a8b7451cd92b779b2efa1e74164d58d522a3eaaa2ca"],
		[sep, "TYPE_WEAPON_SWORD", 145, 5, 2622210, "39aa37390b0449e096bdd9e06df1d4ed8f95c5c5b1651e148c2998ffa439ac5f"],
		[dec, "type_npc_soldier_black_cloth", 59, 3, 4354, "cada04634c30dec1c248739b40595ea5b299a216d80176e62dbed2476a3aa0d1"],
	]
	for row: Array in cases:
		var found: Dictionary = row[0].item_definition(row[1])
		if not expect(not found.is_empty() and [found["type"], found["category"], found["flags"], _sha(found["raw"])] == row.slice(2),
				"the source symbol yields the original binary record: " + str(row[1])): return false
	for profile: Array in [[sep, 59, 19], [dec, 18, 33]]:
		var names := {}
		for id in int(profile[1]):
			var instructions: Array = profile[0].script_instructions(id)["instructions"]
			for record: Dictionary in instructions:
				if record.get("name") not in ["item_create", "item_createOnPatch", "item_createOnPatchX", "creature_equipItem"]:
					continue
				for operand: Variant in record["arguments"]:
					if operand is String: names[operand] = true
		if not expect(names.size() == profile[2], "the comparison includes every authored creation/equip name"): return false
		for name: String in names:
			if not expect(not profile[0].item_definition(name).is_empty(), "no Gold item alias for " + name): return false
	return expect(sep.item_definition("not_an_original_item").is_empty() and dec.item_definition("TYPE_INVALID").is_empty(),
		"missing and invalid symbols do not alias a real type")


func _bootstrap_contract(sep: RefCounted, dec: RefCounted) -> bool:
	if not expect(sep.has_method("world_patch"), "the source mount cannot resolve an original v4 birth patch"): return false
	var path := "res://world/armalion_bootstrap.gd"
	if not expect(ResourceLoader.exists(path), "the engine cannot execute the original initializer into a birth plan"): return false
	var Bootstrap: Script = load(path)
	var init: Dictionary = Bootstrap.prepare(sep)
	if not expect(init["ok"] and init["actors"].size() == 30 and init["lookup"].size() == 22,
			"complete September init stages all 30 original births and the 22 distinct lookup keys: " + str(init.get("error", ""))): return false
	var first: Dictionary = init["actors"][0]
	if not expect(first.get("model") == {"name": "SOLDIER_CLOTH.GRN", "entry": 18, "length": 302960, "grn_root": 1264},
			"the initializer does not bind its original model packet"): return false
	if not expect(first["type"] == 93 and first["position"] == Vector2i(150397, 152115) \
			and first["dialogue"] == sep.script_id("npcDialog008") and first["level"] == 4 \
			and first["equipment"].get(10) == {"type": 145, "model": {"name": "SWORD.GRN", "entry": 166,
				"length": 9464, "grn_root": 1264}, "socket": "Bip01 R Hand", "grip": "Bone_weapon_01"} \
			and init["lookup"][41] == 1,
			"register-mode operands bind the actual first soldier, script level, dialogue and sword without Gold slot aliases"): return false
	if not expect(first.get("life") == {"level": 4, "hp": 1000, "hp_max": 1000},
			"September type 93 keeps its real level-4 default native life"): return false
	if not expect(first.get("birth_facing") == {"degrees": 0.0} \
			and init["actors"].any(func(actor: Dictionary) -> bool:
				return actor["type"] == 61 and actor.get("birth_facing") == {"degrees": 45.0}),
			"prototype soldier and farmer keep their distinct constructor headings"): return false
	var patch: Dictionary = first["patch"]
	if not expect(patch == {"sector": 878, "flags": 0, "tile": 586, "static": 0, "ambient": 0, "floor": 1306627,
			"heights": Vector4i(0, -7, -7, 0), "light": Vector4i(225, 223, 225, 225), "surface": 0},
			"the first birth attaches to the key's actual uncompressed 32-byte patch, without adding a header twice"): return false
	var supported: Dictionary[Vector2i, int] = {}
	for birth: Dictionary in init["actors"]:
		if birth["placement_argument"] == 1:
			supported[Movement.native_cell(birth["position"])] = int(birth.get("support", {}).get("ref", -1))
	if not expect(supported == {Vector2i(2837, 2832): 189575, Vector2i(2838, 2836): 189575,
			Vector2i(2867, 2840): 189684, Vector2i(2871, 2841): 189684,
			Vector2i(4011, 6178): 341830, Vector2i(2824, 2697): 188579},
			"all six authored upper-layer births follow the signed parent offsets and original child references"):
		return false
	for row: Array in [[Vector2i(1829, 3088), Vector2i(1831, 3092), 50101, 50102],
			[Vector2i(1850, 3092), Vector2i(1846, 3089), 50040, 50041]]:
		var raised: Dictionary = dec.world_patch(row[0])
		if not expect(dec.support_binding(row[0], raised, 1) == {"ref": row[3],
				"layer": 1, "parent": row[2], "parent_cell": row[1]} \
				and dec.support_binding(row[0], raised, 2).is_empty(),
				"December follows both signs of parent offsets without crossing a missing child"): return false
	var blocked_support: Dictionary = dec.world_patch(Vector2i(1829, 3088), 1)
	var door_support: Dictionary = dec.world_patch(Vector2i(1850, 3092), 1)
	if not expect(blocked_support.get("surface") == 1 and blocked_support.get("sector") == 980 \
			and blocked_support.get("static") == 0 and door_support.get("flags") == 4 \
			and door_support.get("static") == 50111 and door_support.get("surface") == 28 \
			and dec.world_patch(Vector2i(1850, 3092), 2).is_empty() \
			and dec.world_patch(Vector2i(4128, 6240), 1).is_empty(),
			"December raises use their own physical WLD rows with no fallback to base ground"): return false
	var triggers: RefCounted = dec.open_trigger_state()
	if not expect(triggers != null and triggers.count() == 1333 \
			and triggers.record(149) == {"self": 149, "flags": 16, "ref": 199907, "state": 0, "prerequisite": 0},
			"December opens the physical disc-member trigger table, not September's"): return false
	var initially_closed: Dictionary = dec.world_patch(Vector2i(2845, 2996))
	var initially_open: Dictionary = dec.world_patch(Vector2i(2505, 1939))
	if not expect(not dec.armalion_base_floor_open(initially_closed, triggers) \
			and dec.armalion_base_floor_open(initially_open, triggers) \
			and not dec.armalion_base_floor_open(initially_open),
			"both original conditional passages use their mounted trigger state"): return false
	if not expect(triggers.replace_state(149, 2) and not dec.armalion_base_floor_open(initially_closed, triggers) \
			and triggers.replace_state(149, 3) and dec.armalion_base_floor_open(initially_closed, triggers) \
			and triggers.replace_state(166, 0) and not dec.armalion_base_floor_open(initially_open, triggers) \
			and not dec.armalion_base_floor_open(blocked_support, triggers) \
			and not dec.armalion_base_floor_open(door_support, triggers) \
			and triggers.replace_state(1026, 1) and dec.armalion_base_floor_open(door_support, triggers) \
			and dec.open_trigger_state().state(149) == 0,
			"a zero mask uses bit 0, and a fresh disc mount does not inherit the live mutation"): return false
	var overwritten: Dictionary = init["actors"][init["lookup"][35] - 1]
	if not expect(init["lookup"][35] == 14 and overwritten["position"] == Vector2i(154744, 153027) \
			and init["actors"][5]["position"] != overwritten["position"],
			"the original duplicate lookup points to the latest actor without deleting the former actor"): return false
	if not _armed_view_contract(sep, first): return false
	var cow: Dictionary = init["actors"][init["lookup"][15] - 1]
	if not expect(cow["type"] == 44 and cow["position"] == Vector2i(216513, 332539) \
			and not cow.has("level") and not cow.has("dialogue"),
			"the original final creation and lookup retain unspecified fields rather than inventing defaults"): return false
	if not expect(cow.get("life") == {"level": 1, "hp": 1000, "hp_max": 1000},
			"a September non-hero birth without a script level starts at native level one"): return false
	if not expect(cow.get("birth_facing") == {"random_max_degrees": 360.0},
			"the authentic cow birth consumes a native facing draw, not a Gold default"): return false
	if not _september_world_owner_contract(sep): return false
	var december_patch: Dictionary = dec.world_patch(Vector2i(3284, 2223))
	if not expect(december_patch.get("sector") == 475 and december_patch.get("tile") == 468 \
			and dec.world_patch(Vector2i(539, 4444)).is_empty(),
			"December resolves its own existing sector and refuses a birth outside the primary directory"): return false
	var absent: Dictionary = Bootstrap.prepare(dec)
	if not expect(absent["ok"] and absent["actors"].is_empty() and absent["lookup"].is_empty(),
			"December's actual slot-zero instructions finish without borrowing the September initialization"): return false
	if not expect(Bootstrap.get_script_method_list().any(func(row: Dictionary) -> bool: return row["name"] == "prepare_sector"),
			"the engine cannot prepare the original December sector callback"): return false
	var born: Dictionary = Bootstrap.prepare_sector(dec, Vector2i(51, 34), {})
	if not expect(born["ok"] and born["actors"].size() == 1 and born["lookup"] == {517: 1},
			"the original zero lookup state admits one December birth: " + str(born.get("error", ""))): return false
	var soldier: Dictionary = born["actors"][0]
	if not expect(soldier["type"] == 59 and soldier["position"] == Vector2i(176264, 119325) \
			and soldier["patch"]["sector"] == 475 and soldier["dialogue"] == 0 \
			and soldier.get("model") == {"name": "SOLDIER_CLOTH.GRN", "entry": 18, "length": 302960, "grn_root": 1264} \
			and soldier["behaviour_event6"] == [1, 3284, 2223, 2, 0, 0, 0] \
			and soldier["alliance"] == [[2, 1, 2223], [4, 2, 2223]],
			"the original December callback binds its own actor, behaviour and actual missing-dialogue ID0"): return false
	if not expect(soldier.get("life") == {"level": 1, "hp": 34, "hp_max": 34} \
			and dec.initial_actor_life(59, 25) == {"level": 20, "hp": 110, "hp_max": 110},
			"December uses its native life units, type-59 slope and level cap"): return false
	if not expect(soldier.get("birth_facing") == {"degrees": 0.0},
			"December retains the actual type-59 facing from its own item record"): return false
	if not _december_world_owner_contract(dec): return false
	var retired: Dictionary = Bootstrap.prepare_sector(dec, Vector2i(51, 34), {517: -1})
	return expect(retired["ok"] and retired["actors"].is_empty() and retired["lookup"] == {517: -1} \
		and not Bootstrap.prepare_sector(dec, Vector2i(8, 69), {})["ok"],
		"the original retired lookup and the missing source sector cannot publish a new actor")


func _september_selected_start(source: RefCounted) -> bool:
	const Bootstrap := preload("res://world/armalion_bootstrap.gd")
	const Model := preload("res://view/armalion_actor_model.gd")
	var roster := PackedByteArray()
	for type: int in [1, 4, 6, 7, 9, 11, 2, 3, 5, 8, 10, 12]:
		var selected := Bootstrap.prepare_selected_character(source, type)
		if not expect(selected["ok"] and selected["position"] == Vector2i(221558, 334900),
				"September %s class %d uses the original start: %s" % [source.variant, type, selected.get("error", "")]):
			return false
		roster.append_array(selected["character_settings"])
		var hand := 9 if type in [7, 8] else 10
		var gear: Dictionary = selected["equipment"]
		var bag: PackedInt32Array = selected["inventory"]
		var expected := 140 if type == 2 else (131 if type >= 3 and type <= 10 else 145)
		if not expect(gear[hand]["type"] == expected and gear.size() == (2 if type == 1 else 1),
				"September original hand placement differs by class"): return false
		if not expect(bag.size() == (7 if type == 1 else (8 if type == 2 else (1 if type > 10 else 0))),
				"September observes its own starter inventory rules"): return false
	if not expect(_sha(roster) == "cb884dd2708bae7fec4d434daabf9c2656af1818aa230adc21882963fb7deb68",
			"all twelve September settings packets match independently assembled native bytes"): return false
	var live := GameSession.new()
	live.registry = ActorRegistry.new()
	live.items = ItemInstances.new()
	var started := live.run_armalion_september_character(source, 8, 1)
	if not expect(started["ok"] and live.player_id == 1 and live.registry.count() == 31 \
			and live.native_source_context["armalion_lookup"][41] == 2 \
			and live.native_source_context["armalion_facing_rng_state"] == 752224798,
			"the selected player precedes the 30 real September births and does not consume their CRT draws"):
		return false
	var model := Model.build_live(source, live, live.player_id)
	var drawn := model != null and model.worn_attached == 1
	if model != null: model.free()
	var closed := Vector2i(4125, 6239)
	var route := live.plan_armalion_route(closed)
	if not expect(not source.armalion_base_floor_open(source.world_patch(closed)) and route.size() >= 2 \
			and Vector2i(route[-1]) != closed and source.armalion_base_floor_open(source.world_patch(Vector2i(route[-1]))),
			"September's native wave snaps a closed water goal to reachable original ground"):
		return false
	var hero := live.registry.get_actor(live.player_id)
	var approach := Vector2i(4046, 6226)
	var tile := Vector2i(4045, 6226)
	var position := Movement.cell_center(approach)
	hero.native_movement.bind_native_position(position, hero.facing)
	hero.cell = Movement.world_to_cell(position)
	live._stamp_native_cell(hero)
	var heard: Array[AudioStreamMP3] = []
	live.armalion_speech_requested.connect(func(stream: AudioStreamMP3) -> void: heard.append(stream))
	for goal: Vector2i in [tile, approach, tile]:
		if not expect(live.request_armalion_move(Movement.cell_center(goal), 1), "ordinary movement to the placed speech tile"):
			return false
		for _frame in 150: live.tick_armalion_move(1.0 / 60.0)
		if not expect(hero.native_runtime["occupancy_cell"] == goal, "arrive on the original September trigger or its approach"):
			return false
	var locale: String = "DE" if source.variant == "de" else "US"
	if not expect(live._armalion_triggers.state(134) == 1 and heard.size() == 1
			and heard[0].resource_name == "%s_INHABITANTS_11_2.MP3" % locale,
			"moving onto the same tile twice emits only the original selected language and commits the shared one-shot bit"):
		return false
	if not _september_placed_effects(live, hero): return false
	if not expect(source.september_text_resource(1038) == "I wonder what these strange symbols stand for."
			and source.september_text_resource(4096).ends_with("lately!")
			and source.september_text_resource(0).is_empty() and source.september_text_resource(8192).is_empty(),
			"owned RES records keep exact text, separating the paired voice filename and refusing invalid slots"):
		return false
	var silent: Dictionary = live._armalion_placed_script.enter(351953, 1172, {1: 7})
	if not expect(silent.get("notices", [null]).is_empty() and live._armalion_triggers.state(136) == 1,
			"the authored narrative is silent after all three quest bits are set"): return false
	var notice: Dictionary = live._armalion_placed_script.enter(351953, 1172, {1: 3})
	if not expect(notice.get("notices", []) == ["I wonder what these strange symbols stand for."],
			"the original placed narrative instruction commits: %s" % notice):
		return false
	var first_floor: Dictionary = source.world_patch(Vector2i(2824, 2697), 1)
	var second_floor: Dictionary = source.world_patch(Vector2i(2824, 2697), 2)
	var second_slot: Dictionary = source.world_patch(Vector2i(2837, 2832), 1)
	if not expect(first_floor.get("support_ref") == 188579 and first_floor.get("heights") == Vector4i(15, 15, 15, 15)
			and second_floor.get("support_ref") == 188580 and second_floor.get("support_height") == 224
			and second_slot.get("support_ref") == 189575 and source.world_patch(Vector2i(2837, 2832), 2).is_empty(),
			"the original September 24-byte descriptors resolve distinct child slots and reject an absent floor"):
		return false
	if not _september_magician_quest(live, hero): return false
	if not _september_inn_experience(live, hero): return false
	if not _september_placed_births(live, hero): return false
	return expect(drawn and live.items.instance(1).slot == 9 and live.items.instance(1).definition_id == 131 \
			and live.registry.get_actor(1).native_type == 8,
			"the original September Druid shows the actual staff in the left hand")


func _september_inn_experience(live: GameSession, hero: ActorState, real_combat := false, guard_only := false) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var source := live._armalion_source
	var settings := source.september_character_settings(hero.native_type)
	var near := source.september_add_experience(settings, 3999)
	var promoted := source.september_add_experience(near, 1)
	if not expect(near.decode_u32(4) == 11999 and near[0x28] == 4 \
			and promoted.decode_u32(4) == 12000 and promoted[0x28] == 5 \
			and promoted.decode_u32(8) == promoted.decode_u32(12) \
			and promoted.decode_u32(12) > near.decode_u32(12) and promoted[0x48] == near[0x48] + 1,
			"September uses its exact 12000-XP boundary and refills and grants points only on promotion"):
		return false
	live.native_source_context.get("armalion_quest_flags", {}).erase(1)
	# The dialogue-only fixture stands on a furniture patch (surface 4).
	var start := Movement.cell_center(Vector2i(4013 if real_combat else 4012, 6178))
	hero.native_movement.bind_native_position(start, hero.facing)
	hero.cell = Movement.world_to_cell(start)
	hero.support_ref = 341830
	hero.support_layer = 1
	live._stamp_native_cell(hero)
	live._armalion_triggers.replace_state(1202, 2)
	if not expect(live.request_armalion_talk(17), "address the original inn landlord on his physical floor"):
		return false
	var state: Dictionary = live.native_source_context.get("armalion_dialogue", {})
	var stats := live._armalion_current_settings(hero)
	if not expect(stats.decode_u32(4) == 10000 and stats[0x28] == 4 \
			and state.get("choices") == {1: 4097, 2: 4098} \
			and live.native_source_context["armalion_quest_flags"][1] == 16 \
			and live.native_source_context["armalion_diary"].slice(-2) == [[2, 1, 1, 0, 2048], [2, 0, 1, 0, 2049]],
			"the original first inn dialogue awards 2000 XP and journals once before asking its two original choices"):
		return false
	var snap := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(source, snap)
	if not expect(restored.has("session"), str(restored.get("error", "restore after the real inn award"))):
		return false
	var cold: GameSession = restored["session"]
	if not expect(cold._armalion_current_settings(cold.registry.get_actor(cold.player_id)).decode_u32(4) == 10000 \
			and cold.choose_armalion_dialogue(1) and live.choose_armalion_dialogue(1) \
			and Checkpoint.capture(cold) == Checkpoint.capture(live),
			"answering the actual first inn question after restore never repeats the original award"):
		return false
	var effects := PackedInt32Array()
	var score: Array[String] = []
	live.armalion_placement_effect.connect(func(id: int, _seed: int) -> void: effects.append(id))
	live.armalion_music_requested.connect(func(stream: AudioStreamMP3) -> void: score.append(stream.resource_name))
	for _step in 4:
		if not expect(live.choose_armalion_dialogue(1) and cold.choose_armalion_dialogue(1),
				"the original Continue advances the exact landlord branch"):
			return false
	if not expect(live.registry.count() == 42 and live.items.count() == 16
			and effects == PackedInt32Array([32, 33, 34]) and score == ["MUSIC_ARMADIEVERWANDLUNG.MP3"]
			and Checkpoint.capture(cold) == Checkpoint.capture(live),
			"the authored responses publish eleven original births, three placement effects and the original score"):
		return false
	var cells := [Vector2i(4011, 6189), Vector2i(4013, 6188), Vector2i(4014, 6183)]
	for i in cells.size():
		var actor := live.registry.get_actor(32 + i)
		var worn := live.items.equipped_by(actor.id)
		if not expect(actor.native_runtime["occupancy_cell"] == cells[i] and actor.support_ref == 341830 \
				and actor.native_runtime.get("armalion_on_death") == 50 \
				and worn.size() == 1 and worn[0].slot == (9 if i == 2 else 10) \
				and worn[0].definition_id == source.item_definition("TYPE_WEAPON_BOW_SHORT" if i == 2 else "TYPE_WEAPON_SWORD_SHORT")["type"],
				"each original skeleton keeps its exact support, weapon and death-function registration"):
			return false
	var final := Checkpoint.restore(source, JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)))
	if not expect(final.has("session") and final["session"].native_source_context["armalion_lookup"].values().has(42),
			"cold restore retains the complete original cohort and its native lookup aliases"):
		return false
	if guard_only: return _september_npc_guard_contract(live)
	return _september_live_strikes(live, source) if real_combat else _september_death_timeline(live)


func _september_live_strikes(live: GameSession, source: RefCounted) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var wanted := live.registry.get_actor(34)
	var initial := wanted.hp
	if not expect(live.request_armalion_interaction(wanted.id), "hostile interaction must admit an original unforced approach"):
		return false
	for _frame in 300:
		live.tick_armalion_move(1.0 / 60.0)
		if live.native_source_context.has("armalion_melee"): break
	if not expect(live.native_source_context.has("armalion_melee") and wanted.hp == initial
			and not live.native_source_context.has("armalion_weapon_roll_index"),
			"hostile approach ended with position=%s target=%d route=%s strike=%s" % [
				live._armalion_hero().native_runtime["occupancy_cell"], live._armalion_hero().native_target_id,
				live._armalion_route, live.native_source_context.get("armalion_melee", [])]):
		return false
	var wire := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(source, wire)
	if not expect(restored.has("session"), str(restored.get("error", "cold restore of active weapon control"))): return false
	var cold: GameSession = restored["session"]
	if not _september_defense_contract(source, wire): return false
	for _attack in 24:
		live.tick_armalion_move(3.0)
		cold.tick_armalion_move(3.0)
		if not expect(Checkpoint.capture(live) == Checkpoint.capture(cold),
				"the same contact and random draw expire identically across cold restore"):
			return false
		if wanted.hp == 0: break
		if not expect(live.request_armalion_interaction(wanted.id) and cold.request_armalion_interaction(wanted.id),
				"ordinary interaction can start another strike on the same living actor"):
			return false
	if not expect(wanted.hp == 0 and wanted.native_death_consumed
			and live.native_source_context["armalion_quest_flags"][1] == 17
			and not live.request_armalion_interaction(wanted.id),
			"ordinary staff damage reaches the registered original death without direct HP injection"):
		return false
	return _september_incoming_strike(live, source)


func _september_incoming_strike(live: GameSession, source: RefCounted) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var hero := live._armalion_hero()
	var npc := live.registry.get_actor(33)
	if not expect(live.request_armalion_interaction(npc.id), "approach the original sword wielder by ordinary interaction"):
		return false
	for _frame in 300:
		live.tick_armalion_move(1.0 / 60.0)
		if live.native_source_context.has("armalion_melee"): break
	if not expect(live.native_source_context.has("armalion_melee") and npc.native_motion == null,
			"the unobserved NPC must not have already scheduled contact"):
		return false
	# This control requires the reciprocal attack branch, not the 25% guard.
	live.native_source_context["armalion_facing_rng_state"] = 5000
	live.observe_armalion_npc(npc.id)
	live.tick_armalion_move(0.01)
	var actions: Dictionary = live.native_source_context.get("armalion_npc_melee", {})
	if not expect(actions.has(npc.id) and actions[npc.id][0] == hero.id and npc.native_motion.active in [130, 131],
			"the recently rendered original NPC selects and animates a hostile sword strike"):
		return false
	live.tick_armalion_move(0.82)
	var open_wire := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var exposed_result := Checkpoint.restore(source, open_wire)
	if not expect(exposed_result.has("session"), str(exposed_result.get("error", "restore an in-flight NPC sword action"))):
		return false
	if not expect(live.request_armalion_defense(npc.id), "input can defend before the actual incoming sword marker"):
		return false
	var saved := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var guarded_result := Checkpoint.restore(source, saved)
	if not expect(guarded_result.has("session"), str(guarded_result.get("error", "restore both defense and NPC sword owners"))):
		return false
	var guarded: GameSession = guarded_result["session"]
	var initial := hero.hp
	var rolls: int = live.native_source_context["armalion_weapon_roll_index"]
	for session: GameSession in [live, guarded]:
		var parries: Array[Vector2i] = []
		session.armalion_attack_parried.connect(func(a: int, d: int) -> void: parries.append(Vector2i(a, d)))
		session.tick_armalion_move(0.04)
		if not expect(parries == [Vector2i(npc.id, hero.id)] and session._armalion_hero().hp == initial
				and session.native_source_context["armalion_weapon_roll_index"] == rolls,
				"guard consumes the real NPC sword contact before a damage or hit draw"):
			return false
	if not expect(Checkpoint.capture(live) == Checkpoint.capture(guarded), "incoming parry remains byte-identical after cold restore"):
		return false
	var exposed: GameSession = exposed_result["session"]
	var exposed_hero := exposed._armalion_hero()
	for _round in 8:
		exposed.tick_armalion_move(2.0)
		if exposed_hero.hp < initial: break
		exposed.observe_armalion_npc(npc.id)
		exposed.tick_armalion_move(0.01)
	return expect(exposed_hero.hp < initial, "without guard the original NPC sword eventually removes actual player HP")


func _place_armalion_combat_contact(live: GameSession, hero: ActorState, npc: ActorState) -> bool:
	var source := live._armalion_source
	var origin: Vector2i = npc.native_runtime["occupancy_cell"]
	var placed := false
	for direction: Vector2i in [Vector2i.LEFT, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP]:
		var cell := origin + direction
		var floor := source.world_patch(cell, npc.support_layer)
		if floor.get("support_ref", 0) != npc.support_ref \
				or not source.armalion_base_floor_open(floor, live._armalion_triggers): continue
		var busy := false
		for id: int in live.registry.ids():
			if live._armalion_blocking_cell(hero, id, npc.support_ref) == cell:
				busy = true
				break
		if busy: continue
		hero.support_ref = npc.support_ref
		hero.support_layer = npc.support_layer
		var position := Movement.cell_center(cell)
		hero.native_movement.bind_native_position(position, hero.facing)
		hero.cell = Movement.world_to_cell(position)
		live._stamp_native_cell(hero)
		return true
	return placed

func _retreat_sweep_geometry() -> bool:
	var sweep := GameSession.ArmalionCurve.new()
	sweep.bind(Vector2.ZERO, 0.0, PI / 2.0, 10.0)
	var near_arc := Vector2(0, 10) + Vector2(1, -1).normalized() * 12.0
	return expect(is_equal_approx(sweep.sweep_distance_squared(near_arc, 0.0, 25.0), 4.0)
		and sweep.sweep_distance_squared(near_arc, 12.0, 25.0) > 4.0
		and is_equal_approx(sweep.sweep_distance_squared(Vector2(13, 15), 0.0, 25.0), 9.0),
		"the sweep catches arc and tangent overlap without including the expired arc")



func _september_npc_guard_contract(live: GameSession) -> bool:
	if not _retreat_sweep_geometry(): return false
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var source := live._armalion_source
	var hero := live._armalion_hero()
	var npc := live.registry.get_actor(33)
	# Isolate the combat receiver from the blocked stairwell route.
	var placed := _place_armalion_combat_contact(live, hero, npc)
	if not expect(placed and live._armalion_close_for_talk(hero, npc, 1.5) \
			and live.request_armalion_interaction(npc.id),
			"the original sword skeleton has legal same-support contact for ordinary attack input"): return false
	var swing: Array = live.native_source_context.get("armalion_melee", [])
	if not expect(not swing.is_empty() and swing[0] == npc.id and not swing[4]
			and (npc.hp > 300 or npc.native_type in [13, 14]), "actual reciprocal windup, swing=%s actor=%d/%d" \
				% [swing, npc.native_type, npc.hp]):
		return false
	expect(GameSession.ArmalionPursuit.retreat_aim(Vector2i(40, 90), Vector2i(10, 20)) == Vector2i(70, 170),
		"native retreat uses target X in both axes, not reflection across the target point")
	var headings := GameSession.ArmalionPursuit._retreat_alternatives(0.0)
	expect(is_equal_approx(headings[0], 3.9820409 - PI) and is_equal_approx(headings[1], 2.3011401 + PI)
		and is_equal_approx(headings[2], PI / 4.0) and is_equal_approx(headings[3], -PI / 4.0),
		"native steering probes the nearer lattice heading first, then the two 45-degree offsets")
	var contact: int = hero.native_motion.descriptor(swing[2])["contact_ms"]
	live.tick_armalion_move(float(contact - 220) * 0.001)
	live.native_source_context["armalion_facing_rng_state"] = 1
	live.observe_armalion_npc(npc.id)
	live.tick_armalion_move(0.01)
	var guard: Array = live.native_source_context.get("armalion_npc_guard", {}).get(npc.id, [])
	var wielded := live._armalion_melee_weapon(npc)
	var pose: int = source.september_defense_motion(wielded.x, wielded.y != 0)
	if not expect(guard == [hero.id, wielded.x, pose] and npc.native_motion.active == pose
			and not live.native_source_context.get("armalion_npc_melee", {}).has(npc.id)
			and live.native_source_context["armalion_facing_rng_state"] == 2745024,
			"the original CRT value 41 requests the skeleton's actual guard, not an outgoing strike"): return false
	var wire := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(source, wire)
	if not expect(restored.has("session"), str(restored.get("error", "cold NPC guard remains owned"))): return false
	var cold: GameSession = restored["session"]
	var initial := npc.hp
	var weapon_roll: int = live.native_source_context.get("armalion_weapon_roll_index", 0)
	for session: GameSession in [live, cold]:
		var parries: Array[Vector2i] = []
		session.armalion_attack_parried.connect(func(attacker: int, defender: int) -> void:
			parries.append(Vector2i(attacker, defender)))
		for _frame in 24:
			session.tick_armalion_move(1.0 / 60.0)
			if not parries.is_empty(): break
		if not expect(parries == [Vector2i(hero.id, npc.id)] and session.registry.get_actor(npc.id).hp == initial
				and session.native_source_context.get("armalion_weapon_roll_index", 0) == weapon_roll
				and session.native_source_context["armalion_facing_rng_state"] == 2745024,
				"the native NPC guard intercepts event10 before either damage stream, warm and cold"): return false
	for _frame in 160:
		live.tick_armalion_move(1.0 / 60.0)
		cold.tick_armalion_move(1.0 / 60.0)
		# Beyond this boundary the warm renderer still owns observation;
		# the restored session has not drawn its first idle frame yet.
		if not live.native_source_context.has("armalion_npc_guard") \
				or not cold.native_source_context.has("armalion_npc_guard"): break
	print("NPC guard pose ", pose, " cold parry HP ", initial, " → ", npc.hp)
	var warm_packet := Checkpoint.capture(live)
	var cold_packet := Checkpoint.capture(cold)
	var calendar_delta := absf(float(warm_packet["calendar_seconds"]) - float(cold_packet["calendar_seconds"]))
	warm_packet.erase("calendar_seconds")
	cold_packet.erase("calendar_seconds")
	if not expect(not live.native_source_context.has("armalion_npc_guard") \
		and not cold.native_source_context.has("armalion_npc_guard") \
		and warm_packet == cold_packet and calendar_delta < 1.0e-8,
		"guard retires on the same update with identical action/world bytes; JSON calendar delta %.12f s" % calendar_delta):
		return false
	# Exercise the timed movement consumer directly; the skeleton is exempt from AI retreat.
	cold._armalion_npc_seen.clear()
	if not expect(cold._armalion_pursuit.begin_retreat(cold, cold.registry.get_actor(npc.id), cold._armalion_hero()),
		"mode two admits the mounted run pose and timer"): return false
	var initial_position := cold.registry.get_actor(npc.id).native_movement.world_position
	for _i in 15: cold.tick_armalion_move(1.0 / 60.0)
	if not expect(cold.registry.get_actor(npc.id).native_movement.world_position != initial_position,
		"mode-two run publishes movement before its saved timeout"): return false
	var resumed := Checkpoint.restore(source, JSON.parse_string(JSON.stringify(Checkpoint.capture(cold), "", true, true)))
	if not expect(resumed.has("session"), str(resumed.get("error", "mid-retreat checkpoint restores"))): return false
	var retreat: Array = cold.native_source_context["armalion_retreats"][npc.id]
	var remaining: float = retreat[4]
	retreat[4] = 3.256
	var bad_restore := Checkpoint.restore(source, Checkpoint.capture(cold))
	retreat[4] = remaining
	if not expect(bad_restore.get("error") == "September checkpoint has no matching original retreat",
		"a deadline outside the native byte-ring range is rejected"): return false
	# Aim a separate replay down the occupied contact cell to exercise steering.
	var blocked_result := Checkpoint.restore(source, Checkpoint.capture(cold))
	if not expect(blocked_result.has("session"), "restore the occupied-cell control"): return false
	var blocked: GameSession = blocked_result["session"]
	var runner := blocked.registry.get_actor(npc.id)
	var blocker := blocked._armalion_hero()
	var occupied := Movement.native_cell(blocker.native_movement.world_position)
	var pivot := runner.native_movement.world_position
	var aim := blocker.native_movement.world_position
	var fleeing: Array = blocked.native_source_context["armalion_retreats"][npc.id]
	fleeing[0] = pivot
	fleeing[1] = aim
	fleeing[2] = Vector2(aim - pivot).normalized()
	fleeing[3] = 0.0
	for _i in 150:
		blocked.tick_armalion_move(1.0 / 60.0)
		if not expect(Movement.native_cell(runner.native_movement.world_position) != occupied,
			"retreat steering cannot enter an occupied cell"): return false
		if fleeing.size() == 6 and runner.native_movement.world_position != fleeing[0]: break
	if not expect(fleeing.size() == 6 and runner.native_movement.world_position != fleeing[0],
		"an alternate heading advances the runner without occupying the blocker"):
		return false
	var steered_result := Checkpoint.restore(source, JSON.parse_string(JSON.stringify(Checkpoint.capture(blocked), "", true, true)))
	if not expect(steered_result.has("session"), str(steered_result.get("error", "alternate heading restores"))):
		return false
	var steered: GameSession = steered_result["session"]
	for _i in 12:
		blocked.tick_armalion_move(1.0 / 60.0)
		steered.tick_armalion_move(1.0 / 60.0)
	if not expect(runner.native_movement.world_position == steered.registry.get_actor(npc.id).native_movement.world_position,
		"cold replay continues the alternate heading at sixty hertz"): return false
	var fresh: GameSession = resumed["session"]
	for _i in 180:
		cold.tick_armalion_move(1.0 / 60.0)
		fresh.tick_armalion_move(1.0 / 60.0)
	return expect(not cold.native_source_context.has("armalion_retreats") \
		and cold.native_source_context == fresh.native_source_context \
		and cold.registry.get_actor(npc.id).native_movement.world_position == fresh.registry.get_actor(npc.id).native_movement.world_position,
		"retreat expires with matching saved world and position across cold replay")


func _september_defense_contract(source: RefCounted, attack_wire: Dictionary) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var fitting := Checkpoint.restore(source, attack_wire)
	if not expect(fitting.has("session"), str(fitting.get("error", "restore the original action before defense"))): return false
	var live: GameSession = fitting["session"]
	var victim := live.registry.get_actor(34)
	var hero := live._armalion_hero()
	var initial := victim.hp
	if not expect(not live.request_armalion_defense(17) and live.request_armalion_defense(victim.id)
			and hero.native_motion.active == 193 and not live.native_source_context.has("armalion_melee")
			and not live.native_source_context.has("armalion_weapon_roll_index"),
			"friendly defense is refused and an original staff guard replaces the unfinished hostile attack"):
		return false
	var wire := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(source, wire)
	if not expect(restored.has("session"), str(restored.get("error", "cold restore of active defense"))): return false
	var cold: GameSession = restored["session"]
	for session: GameSession in [live, cold]:
		session.tick_armalion_move(4.0)
	return expect(not live.native_source_context.has("armalion_defense") and victim.hp == initial
		and not live.native_source_context.has("armalion_weapon_roll_index")
		and Checkpoint.capture(live) == Checkpoint.capture(cold),
		"guard winds down after cold restore without replaying a canceled impact")


func _september_death_timeline(live: GameSession) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var landlord := live.registry.get_actor(17)
	var origin := landlord.native_movement.world_position
	if not expect(not live.armalion_hostile_target(live.player_id) and not live.armalion_hostile_target(17)
			and live.armalion_hostile_target(32) and live.armalion_hostile_target(33)
			and live.armalion_hostile_target(34),
			"original friendship separates the landlord from the hostile skeleton cohort"):
		return false
	for i in 3:
		var target := live.registry.get_actor(32 + i)
		# Keep lethal-state injection separate from qualifying prototype combat damage.
		target.hp = 0
		live.tick_armalion_move(1.0 / 60.0)
		if not expect(target.native_death_consumed and not live.armalion_hostile_target(target.id)
				and live.native_source_context["armalion_quest_flags"][1] == [17, 19, 23][i],
				"the authored registered death advances the exact original bit sequence"):
			return false
	var scene: Dictionary = live.native_source_context.get("armalion_scene", {})
	if not expect(scene == {"locked": true, "lock": 2, "center": Vector2i(-104021, 244695)}
			and live.native_source_context.get("armalion_timers") == [[51, 10.0], [52, 13.0]]
			and live.native_source_context["armalion_diary"].slice(-2) == [[2, 1, 1, 0, 2054], [2, 0, 1, 0, 2055]]
			and not live.request_armalion_move(Movement.cell_center(Vector2i(4012, 6179)), 1),
			"the third original death locks input and the view, schedules two real callbacks, and journals once"):
		return false
	live.tick_armalion_move(9.95)
	var snap := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(live._armalion_source, snap)
	if not expect(restored.has("session") and landlord.native_type != 22,
			str(restored.get("error", "cold pre-morph delay retains the original actor"))): return false
	var cold: GameSession = restored["session"]
	for session: GameSession in [live, cold]:
		session.tick_armalion_move(0.06)
		var transformed := session.registry.get_actor(17)
		if not expect(transformed.native_type == 22 and transformed.native_movement.world_position == origin
				and transformed.native_runtime["dialogue"] == 0 and transformed.native_runtime["level"] == 8
				and session.native_source_context["armalion_lookup"][2] == 17
				and session.armalion_hostile_target(17) and session._september_actor_faction(transformed) == Vector2i(16, 50)
				and session.native_source_context["armalion_scene"]["locked"],
				"ten-second script transforms the original actor in place before control returns"):
			return false
		var diary: Array = session.native_source_context["armalion_diary"].duplicate(true)
		session.tick_armalion_move(3.0)
		if not expect(not session.native_source_context.has("armalion_timers") \
				and session.native_source_context["armalion_scene"] == {"locked": false, "lock": 1}
				and session.native_source_context["armalion_diary"] == diary,
				"thirteen-second script releases both locks without replaying prior effects"):
			return false
	return expect(Checkpoint.capture(live) == Checkpoint.capture(cold),
		"cold and warm original delayed effects finish with the same actor and world ownership")


func _september_low_health_retreat(live: GameSession) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var npc := live.registry.get_actor(17)
	var hero := live._armalion_hero()
	if not expect(_place_armalion_combat_contact(live, hero, npc),
		"the transformed landlord has an open contact cell"): return false
	var selection := Checkpoint.restore(live._armalion_source, Checkpoint.capture(live))
	if not expect(selection.has("session"), str(selection.get("error", "restore the threshold control"))):
		return false
	var control: GameSession = selection["session"]
	control.registry.get_actor(npc.id).hp = 301
	control.native_source_context["armalion_facing_rng_state"] = 1
	control.observe_armalion_npc(npc.id)
	control.tick_armalion_move(1.0 / 60.0)
	if not expect(not control.native_source_context.get("armalion_retreats", {}).has(npc.id)
		and control.native_source_context.get("armalion_npc_melee", {}).has(npc.id),
		"the same landlord and RNG seed start a melee swing at 301 HP"): return false
	npc.hp = 300
	live.native_source_context["armalion_facing_rng_state"] = 1
	live.observe_armalion_npc(npc.id)
	live.tick_armalion_move(1.0 / 60.0)
	return expect(live.native_source_context.get("armalion_retreats", {}).has(npc.id)
		and not live.native_source_context.get("armalion_npc_melee", {}).has(npc.id),
		"the original transformed landlord at 300 HP retreats instead of starting a melee swing")


func _september_placed_births(live: GameSession, hero: ActorState) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var source := live._armalion_source
	var target := Vector2i(4062, 6186)
	var start := Vector2i.ZERO
	for step in [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN]:
		var cell: Vector2i = target + step
		if source.armalion_base_floor_open(source.world_patch(cell), live._armalion_triggers) \
				and source.september_step_script(source.world_patch(cell)) == 0:
			start = cell
			break
	if not expect(start != Vector2i.ZERO and source.september_step_script(source.world_patch(target)) == 351180,
			"original surface65 leads to the shared placed birth callback"): return false
	var position := Movement.cell_center(start)
	hero.native_movement.bind_native_position(position, hero.facing)
	hero.cell = Movement.world_to_cell(position)
	hero.support_ref = 0
	hero.support_layer = 0
	live._stamp_native_cell(hero)
	var born: Array[int] = []
	live.armalion_placement_effect.connect(func(id: int, _seed: int) -> void: born.append(id))
	var initial := live.registry.count()
	var old: int = live._armalion_triggers.state(135)
	live.native_source_context["armalion_quest_flags"][1] = 3
	for goal: Vector2i in [target, start, target, start, target]:
		if not expect(live.request_armalion_move(Movement.cell_center(goal), 1), "ordinary movement to or from an authored birth trigger"):
			return false
		for _frame in 80: live.tick_armalion_move(1.0 / 60.0)
		if not expect(hero.native_runtime["occupancy_cell"] == goal, "reach the exact authored cell"): return false
		if live.native_source_context["armalion_quest_flags"][1] == 3:
			if not expect(born.is_empty() and live.registry.count() == initial and live._armalion_triggers.state(135) == old,
					"the incomplete original quest word must not spend the trigger or publish any actors"):
				return false
			live.native_source_context["armalion_quest_flags"][1] = 7
	if not expect(born.size() == 3 and live.registry.count() == initial + 3
			and live._armalion_triggers.state(135) == (old | 32),
			"the original completed mask publishes the three births exactly once; count=%d, trigger=%d" %
			[born.size(), live._armalion_triggers.state(135)]): return false
	var cells := [Vector2i(2850, 2704), Vector2i(2848, 2696), Vector2i(2857, 2700)]
	var sword: int = source.item_definition("TYPE_WEAPON_SWORD_SHORT")["type"]
	for i in born.size():
		var actor := live.registry.get_actor(born[i])
		var equipment := live.items.equipped_by(actor.id)
		if not expect(actor.native_runtime["occupancy_cell"] == cells[i] and actor.support_ref == 0 \
				and actor.native_runtime.get("armalion_on_death", 0) == 0 and equipment.size() == 1
				and equipment[0].definition_id == sword and equipment[0].slot == (9 if i == 2 else 10),
				"remote birth %d: cell=%s support=%d layer=%d death=%d level=%d type=%d items=%s" % [
					i, actor.native_runtime["occupancy_cell"], actor.support_ref, actor.support_layer,
					actor.native_runtime.get("armalion_on_death", 0), actor.native_runtime["level"],
					actor.native_type, equipment.map(func(item: ItemInstances.Instance) -> Array:
						return [item.definition_id, item.slot])]):
			return false
	var snap := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(source, snap)
	return expect(restored.has("session") and Checkpoint.capture(restored["session"]) == Checkpoint.capture(live),
		"cold restore retains remote placed births and spent trigger: " + str(restored.get("error", "")))


func _september_magician_quest(live: GameSession, hero: ActorState) -> bool:
	const Checkpoint := preload("res://world/armalion_checkpoint.gd")
	var position := Movement.cell_center(Vector2i(3888, 5901))
	hero.native_movement.bind_native_position(position, hero.facing)
	hero.cell = Movement.world_to_cell(position)
	live._stamp_native_cell(hero)
	if not expect(live.request_armalion_talk(23) and live.native_source_context["armalion_quest_flags"][2] == 1 \
			and not live.native_source_context.has("armalion_diary"),
			"the original magician sets the opening quest bit before the first actual response"):
		return false
	for page: int in [4106, 4107]:
		var dialog: Dictionary = live.native_source_context.get("armalion_dialogue", {})
		if not expect(dialog.get("rows", []).has(page) and dialog.get("choices") == {1: 1026} \
				and live.choose_armalion_dialogue(1), "wait for the actual Continue at original resource %d" % page):
			return false
	var snap := JSON.parse_string(JSON.stringify(Checkpoint.capture(live), "", true, true)) as Dictionary
	var restored := Checkpoint.restore(live._armalion_source, snap)
	if not expect(restored.has("session"), str(restored.get("error", "restore before the quest transfer"))): return false
	var cold: GameSession = restored["session"]
	if not expect(live.choose_armalion_dialogue(1) and cold.choose_armalion_dialogue(1)
			and Checkpoint.capture(live) == Checkpoint.capture(cold)
			and live._armalion_triggers.state(130) == 1 and live._armalion_triggers.state(131) == 2
			and live.native_source_context["armalion_diary"] == [[2, 1, 2, 0, 2050], [2, 0, 2, 0, 2051]],
			"the third original response changes both real triggers and appends the exact diary entries once"):
		return false
	return expect(live.request_armalion_talk(23) and live.choose_armalion_dialogue(1) \
			and live.native_source_context["armalion_diary"].size() == 2,
			"the authored already-met branch does not replay the quest transfer")


func _september_placed_effects(live: GameSession, hero: ActorState) -> bool:
	var heard: Array[AudioStreamMP3] = []
	live.armalion_effect_requested.connect(func(stream: AudioStreamMP3) -> void: heard.append(stream))
	for row in [
		[Vector2i(4024, 6194), Vector2i(4023, 6194), 3, 0, 0],
		[Vector2i(4024, 6194), Vector2i(4023, 6194), 7, 1, 1],
		[Vector2i(4001, 6146), Vector2i(4001, 6147), 7, 3, 1],
		[Vector2i(4024, 6194), Vector2i(4023, 6194), 7, 3, 1],
	]:
		var origin := Movement.cell_center(row[0])
		hero.native_movement.bind_native_position(origin, hero.facing)
		hero.cell = Movement.world_to_cell(origin)
		live._stamp_native_cell(hero)
		live.native_source_context["armalion_quest_flags"] = {1: row[2]}
		if not expect(live.request_armalion_move(Movement.cell_center(row[1]), 1), "approach the original placed sound cell"):
			return false
		for _frame in 150: live.tick_armalion_move(1.0 / 60.0)
		if not expect(hero.native_runtime["occupancy_cell"] == row[1] \
				and live._armalion_triggers.state(135) == row[3] and heard.size() == row[4],
				"the original named effect checks every quest bit, preserves one-shot masks, and permits a missing literal"):
			return false
	return expect(heard[0].resource_name == "SPEECH_YELL_AIIAAAH.MP3" and heard[0].get_length() > 0.0,
		"the admitted sound uses the exact original case-insensitive bank key, not a voice-bank substitute")


func _september_world_owner_contract(source: RefCounted) -> bool:
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	session.items = ItemInstances.new()
	if not expect(session.has_method("run_armalion_init"),
			"September initializer cannot publish into the shared actor and item owners"): return false
	var invalid: Dictionary = session.call("run_armalion_init", source, -1)
	if not expect(not invalid["ok"] and session.registry.count() == 0 and session.items.count() == 0,
			"an invalid constructor RNG state refuses before allocating anything"): return false
	var init: Dictionary = session.call("run_armalion_init", source, 1)
	if not expect(init["ok"] and session.registry.count() == 30 and session.items.count() == 12,
			"original init commits all 30 actors and 12 equipped items: " + str(init.get("error", ""))): return false
	var lookup: Dictionary = session.native_source_context["armalion_lookup"]
	var first := session.registry.get_actor(lookup[41])
	var support := session.registry.get_actor(3)
	var sword := session.items.instance(1)
	var rabbit := session.registry.get_actor(23)
	if not expect(first.id == 1 and first.native_type == 93 and first.hp == 1000 \
			and support.support_ref == 189575 and support.support_layer == 1 \
			and support.native_runtime["occupancy_support"] == 189575 \
			and sword.definition_id == 145 and sword.owner_id == first.id \
			and sword.location == ItemInstances.Location.EQUIPPED and sword.slot == 10 \
			and session.registry.get_actor(6) != null and lookup[35] == 14 \
			and rabbit.facing.is_equal_approx(Vector2(0.5677895, -0.5502099)) \
			and session.native_source_context["armalion_facing_rng_state"] == 752224798,
			"support, equipped ownership, duplicate lookup, and seven ordered facing draws survive publication"):
		return false
	var world := SaveState.snapshot({"registry": session.registry})
	var gear := session.items.snapshot()
	var next_item := session.items.next_id()
	if not expect(session.items.spawn_equipped_definition(145, first.id, 10) == 0 \
			and session.items.next_id() == next_item and session.items.snapshot() == gear,
			"a second item for an occupied original slot leaves identity and equipment untouched"): return false
	var cold := GameSession.new()
	cold.registry = ActorRegistry.new()
	cold.items = ItemInstances.from_snapshot(gear)
	if not expect(cold.items != null and SaveState.restore(world, {"registry": cold.registry}).is_empty(),
			"original prototype actor and worn-slot fragments restore using the shared owners"): return false
	cold.native_source_context = bytes_to_var(var_to_bytes(session.native_source_context))
	var duplicate: Dictionary = cold.call("run_armalion_init", source, 1)
	return expect(not duplicate["ok"] and cold.registry.count() == 30 and cold.items.snapshot() == gear \
		and cold.items.instance(1).owner_id == cold.registry.get_actor(lookup[41]).id \
		and cold.registry.get_actor(3).support_ref == 189575,
		"cold restored initialization cannot duplicate actors, re-equip or lose the original support")


func _december_world_owner_contract(source: RefCounted) -> bool:
	var neighbors: Array[Vector2i] = source.december_sector_neighborhood(Vector2i(64, 97))
	if not expect(neighbors == [Vector2i(63, 96), Vector2i(64, 96), Vector2i(65, 96), Vector2i(65, 97),
			Vector2i(65, 98), Vector2i(64, 98), Vector2i(63, 98), Vector2i(63, 97), Vector2i(64, 97)],
			"December schedules the original ordered WLK links and the center last"): return false
	var live := GameSession.new()
	live.registry = ActorRegistry.new()
	live.items = ItemInstances.new()
	if not expect(live.run_armalion_december_character(source, 3)["ok"], "seed the owned December controller"): return false
	var arrived := live.update_armalion_december_sector_window(Vector2i(52, 33))
	var retained := live.update_armalion_december_sector_window(Vector2i(51, 33))
	var departed := live.update_armalion_december_sector_window(Vector2i(53, 33))
	var returned := live.update_armalion_december_sector_window(Vector2i(52, 33))
	if not expect(arrived["born"] == PackedInt64Array([2]) and arrived["errors"].is_empty() \
			and retained["born"].is_empty() and retained["retired"].is_empty() and retained["errors"].is_empty() \
			and departed["retired"] == PackedInt64Array([2]) and departed["errors"].is_empty() \
			and returned["born"] == PackedInt64Array([3]) and returned["errors"].is_empty() \
			and live.registry.get_actor(3).native_type == 59,
			"the original neighborhood creates, retains, retires and recreates a source-owned actor"): return false
	var session := GameSession.new()
	session.registry = ActorRegistry.new()
	if not expect(session.has_method("run_armalion_sector_hook"),
			"ordinary December sector effects cannot reach the shared world owners"): return false
	var retired := session.registry.spawn(59, Vector2.ZERO, 34, 34)
	session.registry.despawn(retired)
	var first: Dictionary = session.call("run_armalion_sector_hook", source, Vector2i(51, 34))
	var actor := session.registry.get_actor(retired + 1)
	if not expect(first["ok"] and first["born"] == PackedInt64Array([retired + 1]) and actor != null
			and actor.native_type == 59 and actor.hp == 34 and actor.hp_max == 34
			and actor.native_movement.world_position == Vector2i(176264, 119325)
			and actor.native_runtime["occupancy_cell"] == Vector2i(3284, 2223)
			and session.native_source_context["armalion_lookup"] == {517: retired + 1},
			"original sector callback publishes a real positioned actor and live lookup using the registry watermark"):
		return false
	if not expect(actor.facing.is_equal_approx(Vector2(0.559017, -0.559017)),
			"native screen-facing zero resolves to opposite lattice components, not world +X"): return false
	var gold := ModManifest.new(Sacred.find_install())
	if not expect(gold.ok() and not session.bind_content_profile(gold).is_empty(),
			"a live Armalion registry cannot switch back to Gold content"): return false
	var world := SaveState.snapshot({"registry": session.registry})
	var context := var_to_bytes(session.native_source_context)
	var again: Dictionary = session.call("run_armalion_sector_hook", source, Vector2i(51, 34))
	var next_id := retired + 2
	if not expect(again["ok"] and again["born"] == PackedInt64Array([next_id]) \
			and session.registry.count() == 2 and session.registry.get_actor(retired + 1) == actor \
			and session.native_source_context["armalion_lookup"] == {517: next_id} \
			and session.registry.get_actor(next_id).native_runtime["cell_entry_order"] == 2,
			"positive lookup is not -1: the authored callback births again without deleting the old actor"): return false
	var cold := GameSession.new()
	cold.registry = ActorRegistry.new()
	if not expect(SaveState.restore(world, {"registry": cold.registry}).is_empty(),
			"the live prototype actor survives the shared registry snapshot round trip"): return false
	cold.native_source_context = bytes_to_var(context)
	var loaded: Dictionary = cold.call("run_armalion_sector_hook", source, Vector2i(51, 34))
	if not expect(loaded["ok"] and loaded["born"] == PackedInt64Array([next_id]) and cold.registry.count() == 2 \
			and SaveState.actor_snapshot(cold.registry.get_actor(retired + 1)) == SaveState.actor_snapshot(actor) \
			and cold.native_source_context == session.native_source_context,
			"restore followed by the same callback retains the previous actor and repeats the authored transition"): return false
	cold.registry.despawn(next_id)
	var committed := var_to_bytes(cold.native_source_context)
	var stale: Dictionary = cold.call("run_armalion_sector_hook", source, Vector2i(51, 34))
	if not expect(not stale["ok"] and cold.registry.count() == 1 \
			and var_to_bytes(cold.native_source_context) == committed,
			"orphaned positive lookup refuses atomically rather than aliasing a different actor"): return false
	session.native_source_context["armalion_lookup"][518] = next_id
	session.native_source_context["armalion_lookup"][519] = -1
	var exited := session.run_armalion_sector_hook(source, Vector2i(51, 34), false)
	if not expect(exited["ok"] and exited["retired"] == PackedInt64Array([next_id]) \
			and session.registry.count() == 1 and session.registry.get_actor(retired + 1) == actor \
			and session.native_source_context["armalion_lookup"] == {517: 0, 518: 0, 519: -1},
			"native exit destroys only the live lookup target, clears aliases, and keeps permanent retirement"): return false
	var empty_exit := session.run_armalion_sector_hook(source, Vector2i(51, 34), false)
	var reentered := session.run_armalion_sector_hook(source, Vector2i(51, 34))
	return expect(empty_exit["ok"] and empty_exit["retired"].is_empty() \
			and reentered["ok"] and reentered["born"] == PackedInt64Array([next_id + 1]) \
			and session.native_source_context["armalion_lookup"][517] == next_id + 1,
			"an empty exit repeats harmlessly and the source sector creates a new actor on reentry")


func _armed_view_contract(source: RefCounted, actor: Dictionary) -> bool:
	var assembler := load("res://view/armalion_actor_model.gd") as Script
	var body: ModelView = assembler.build(source, actor, false)
	if not expect(body != null and body.textured_surfaces == 1
			and body.sockets_attached == 1 and body.sockets_refused == 0,
			"the authentic authored sword is rendered on the soldier, not in a stand-alone preview"):
		if body != null: body.free()
		return false
	var socket := body.find_child("Socket_Bip01 R Hand_166", true, false) as BoneAttachment3D
	var sword := socket.get_child(0) as ModelView if socket != null else null
	var skeleton := socket.get_parent() as Skeleton3D if socket != null else null
	var docked := false
	if sword != null and sword.textured_surfaces == 1 and skeleton != null \
			and skeleton.get_bone_name(socket.bone_idx) == "Bip01 R Hand":
		var grip: Transform3D = sword.socket_rest("Bone_weapon_01")
		docked = (sword.transform * grip).is_equal_approx(Transform3D.IDENTITY)
	body.free()
	if not expect(docked, "both authored transforms align the sword grip with the right-hand bone"):
		return false
	var invalid := actor.duplicate(true)
	invalid["equipment"][10]["grip"] = "not_an_authored_grip"
	var refused: ModelView = assembler.build(source, invalid, false)
	if refused != null: refused.free()
	return expect(refused == null, "an invalid grip refuses the armed view rather than losing or floating the weapon")
