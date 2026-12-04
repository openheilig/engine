extends "res://checks/check.gd"
const Fixture := preload("res://checks/native_item_fixture.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()):
		finish()
		return
	var session := GameSession.new_game(install, Vector2(3440, 2703), "", "hero04.ptx")
	if not expect(session.error.is_empty() and Fixture.bind(session).is_empty(), "owned bow and terrain mount: " + session.error):
		finish()
		return
	var elf := session.registry.get_actor(session.player_id)
	var id := session.registry.spawn(0, elf.cell + Vector2(5, 0), 100, 100)
	var foe := session.registry.get_actor(id)
	foe.native_reference = session._allocate_native_reference()
	foe.native_runtime = session._constructor_runtime(foe.native_reference, 313, 14, 0, 0, 0)
	foe.support_layer = elf.support_layer
	foe.support_ref = elf.support_ref
	if not expect(session.bind_native_actor(foe, 313).is_empty() and session.is_hostile(id)
			and elf.native_type == 5 and elf.native_motion.weapon_mode == 7, "Wood Elf starts with the owned ordinary bow"):
		finish()
		return
	session._stamp_native_cell(foe, true)
	var models := session.native_models()
	var rigs := {}
	for actor: ActorState in [elf, foe]:
		var view := PlayerView.new(models, session.native_items().name_of(actor.native_type))
		if not expect(view.node != null, "owned body can sample its authored bow anchor"):
			finish()
			return
		root.add_child(view.node)
		rigs[actor.id] = view
	var interior := session.sim.interior
	session.native_pose_anchor = func(actor: ActorState, bone: String) -> Vector3:
		var view: PlayerView = rigs[actor.id]
		var raw := actor.native_movement.world_position
		var data := interior.cell_data(Movement.native_cell(raw))
		var height := PlayerView.NativeActorShadow.support_height_native(raw, data, 0, 0.0)
		return view.native_projectile_anchor(models, actor, bone, height)
	session.sim.actor_admission = func(actor_id: int) -> bool: return actor_id != id
	session.ambient.rng_state = 1
	var origin := elf.native_movement.world_position
	var distance := GameSession.HandMode.raw_distance(origin, foe.native_movement.world_position)
	if not expect(distance > 175 and session._native_los(elf, foe).get("los", false), "stationary enemy begins outside melee and in line of sight"):
		finish()
		return
	var launches: Array[int] = []
	var contacts: Array[int] = []
	session.bow_released.connect(func(reference: int, _origin: Vector2i) -> void: launches.append(reference))
	session.bow_contact.connect(func(reference: int, _target: int, _damage: int) -> void: contacts.append(reference))
	expect(session.request_attack(id).get("ok", false), "shortbow can start a cancellable windup")
	session.cancel_attack(elf.id)
	_step(session, elf, 90)
	expect(launches.is_empty(), "cancelling before the marker cannot spawn an arrow")
	session.ambient.rng_state = 1
	var requested := session.request_attack(id)
	if not expect(requested.get("ok", false), "normal enemy click admits shortbow attack: " + str(requested.get("error", ""))):
		finish()
		return
	var life := foe.hp
	var midflight: Dictionary = {}
	var launch_position := Vector3.INF
	var hit_tick := 0
	for step in 360:
		session.sim.advance(1.0 / 60.0, session.registry, elf.cell)
		session.after_tick()
		if midflight.is_empty() and not session.bow_arrows.is_empty():
			var position: Vector3 = session.bow_arrows[0].position
			if not launch_position.is_finite():
				launch_position = position
			elif position != launch_position:
				expect(foe.hp == life, "release and positive flight distance precede damage")
				midflight = session.snapshot()
				session.cancel_attack(elf.id) # Changing intent cannot recall a released arrow.
		if foe.hp < life:
			hit_tick = step + 1
			break
	expect(hit_tick > 0 and elf.native_movement.world_position == origin and not elf.native_melee.active(),
		"ordinary bow must hit at range without a melee controller (tick=%d, movement=%s, error=%s)" % [
			hit_tick, elf.native_movement.world_position - origin, session.error])
	expect(launches.size() == 1 and contacts == launches, "one released projectile owns the one hit")
	if not expect(not midflight.is_empty(), "an actual in-flight save was produced: " + session.error):
		finish()
		return
	var resumed := GameSession.new_game(install, Vector2(3440, 2703), "", "hero04.ptx")
	if not expect(Fixture.bind(resumed).is_empty(), "a fresh owner mounts the same world"):
		finish()
		return
	var problem := resumed.restore(JSON.parse_string(JSON.stringify(midflight)))
	if not expect(problem.is_empty(), "the in-flight save restores: " + problem):
		finish()
		return
	var corrupt := midflight.duplicate()
	var flight: Dictionary = ActorState.decode_source_data(corrupt["native_world"])
	flight["bow_arrows"][0]["direction"] = Vector3.ZERO
	corrupt["native_world"] = var_to_bytes(flight).hex_encode()
	expect(not resumed.restore(corrupt).is_empty() and resumed.bow_arrows.size() == 1,
		"an invalid trajectory is refused without replacing the restored arrow")
	resumed.sim.actor_admission = func(actor_id: int) -> bool: return actor_id != id
	var resumed_hero := resumed.registry.get_actor(resumed.player_id)
	var resumed_foe := resumed.registry.get_actor(id)
	var replay_contacts: Array[int] = []
	resumed.bow_contact.connect(func(reference: int, _target: int, _damage: int) -> void: replay_contacts.append(reference))
	_step(resumed, resumed_hero, 180)
	expect(replay_contacts == launches and resumed_foe.hp == foe.hp and resumed.bow_arrows.is_empty(),
		"fresh load continues the same arrow and cannot replay damage")
	print("wood-elf-shortbow\torigin=%s\tdistance=%d\tHP=%d->%d\thit_tick=%d" % [origin, distance, life, foe.hp, hit_tick])
	session.native_pose_anchor = Callable()
	finish()

func _step(session: GameSession, hero: ActorState, count: int) -> void:
	for step in count:
		session.sim.advance(1.0 / 60.0, session.registry, hero.cell)
		session.after_tick()
