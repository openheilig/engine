extends "res://checks/check.gd"
const Pursuit := preload("res://world/native_pursuit.gd")
const Route := preload("res://world/native_route.gd")

class GridAdmission extends Walkable:
	func _init() -> void:
		super(null)
	func is_open(cx: int, cy: int) -> bool:
		return cx >= 0 and cy >= 0 and cx < 64 and cy < 64 \
			and not (cx == 12 and cy >= 5 and cy < 15)
	func is_open_at_support(cx: int, cy: int, _support: int, _layer: int) -> bool:
		return is_open(cx, cy)

func _init() -> void:
	super()
	var walk := GridAdmission.new()
	var reg := ActorRegistry.new()
	var hero_id := reg.spawn(1, Vector2(10, 10), 100, 100)
	var foe_id := reg.spawn(313, Vector2(16, 10), 50, 50)
	var hero := reg.get_actor(hero_id)
	var foe := reg.get_actor(foe_id)
	for actor: ActorState in [hero, foe]:
		actor.native_reference = 1 if actor == hero else 31
		actor.native_type = 1 if actor == hero else 313
		actor.native_runtime = {"class": 1 if actor == hero else 14, "secondary": 0, "flags512": 0}
		actor.native_movement.configure(70, 180, 100, 1.25, 1.0, 2)
		actor.native_movement.configure_steering(0, false, 0)
		actor.native_movement.bind_position(actor.cell, actor.facing)
	var models := Sacred.Models.new(Sacred.Pak.new(Sacred.find_install().path_join("pak/models.pak")))
	hero.native_motion = ActorMotion.new()
	expect(hero.native_motion.configure(models, models.index_of("SERAPHIM.GRN"), 1, 2, 1.25, 1.0).is_empty(), "blocked command owns an actual mounted native clip selector")
	var pursuit := hero.native_pursuit
	pursuit.approach(hero, foe, 115, false)
	hero.native_movement.state252 = 4
	hero.native_movement.substate254 = 2
	expect(pursuit.endpoint == foe.native_movement.world_position and pursuit.stop_mode == 15 and pursuit.live_reference == 31, "ordinary primary retains actual target and source live radius metadata")
	var result := Route.request(hero, pursuit.endpoint, walk, false)
	expect(int(result["result"]) != 0 and result["points"].size() > 2, "blocked ordinary ray invokes the bounded source search instead of local heading")
	pursuit.install(result, 1)
	var clone := Pursuit.new()
	var encoded: Variant = JSON.parse_string(JSON.stringify(pursuit.snapshot()))
	if not expect(clone.restore(encoded).is_empty(), "owned native route restores before physical continuation"):
		finish(1)
		return
	hero.native_pursuit = clone
	pursuit = clone
	var malformed: Dictionary = encoded.duplicate(true)
	malformed["cursor"] = malformed["points"].size() + 1
	expect(not clone.restore(malformed).is_empty(), "malformed route cursor is refused before mutation")
	var sim := Sim.new()
	sim.walk = walk
	sim.focus_actor_id = hero_id
	sim.path_window = PathWindow.new(walk)
	sim.path_window.track(Vector2i(10,10),Vector2i(11,10),Vector2i.ZERO)
	var focus_path := sim.path_window.snapshot()
	var origin := hero.native_movement.world_position
	for tick in range(1, 801):
		sim.tick_once(reg, hero.cell, 1.0 / 60.0)
		if pursuit.substate == 2: break
	expect(hero.native_movement.world_position != origin and pursuit.substate == 2, "actual Sim secondary traverses obstacle with one native movement budget and live stop")
	expect(foe.native_pursuit.points.is_empty(), "hero route cannot steal another actor's route")
	expect(sim.path_window.snapshot()==focus_path, "owned pursuit never commandeers or clears the focus talk/PathWindow")
	var terminal_cursor := pursuit.cursor
	sim.tick_once(reg,hero.cell,1.0/60.0)
	expect(pursuit.secondary==2 and pursuit.substate==2 and pursuit.cursor==terminal_cursor
		and not pursuit.points.is_empty(), "next secondary retires movement without erasing native retained route/cursor operands")
	pursuit.clear()
	expect(pursuit.points.is_empty() and pursuit.live_reference == 0 and pursuit.transient_reference == 0, "cancellation clears only owned secondary route and live/transient operands")
	foe.native_movement.world_position += Vector2i(53, 0)
	pursuit.approach(hero, foe, 115, false)
	expect(pursuit.endpoint == foe.native_movement.world_position, "moving target refresh retains actual live raw XY")
	pursuit.substate = 1
	expect(not pursuit.live_stop(Vector2i.ZERO, Vector2i(115,0)) and pursuit.live_stop(Vector2i.ZERO,Vector2i(114,0)), "source live radius comparison is strict")
	pursuit.inverted = true
	expect(not pursuit.live_stop(Vector2i.ZERO,Vector2i(115,0)) and pursuit.live_stop(Vector2i.ZERO,Vector2i(116,0)), "retreat inverts the strict live stopping test")
	pursuit.inverted = false
	var direct := Route.request(hero, hero.native_movement.world_position + Vector2i(20, 0), walk, false)
	expect(direct["ray_result"] == 2 and direct["points"].size() == 2, "same-cell native admission keeps raw two-point path")
	_check_native_command()
	finish()

func _check_native_command() -> void:
	var install := Sacred.find_install()
	var session := GameSession.new_game(install, Movement.world_to_cell(Vector2i(173660,133613)))
	expect(session.error.is_empty(), "actual ordinary Seraphim command starts from native newgame inputs")
	if not session.error.is_empty(): return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var triggers := preload("res://formats/triggers.gd").new(install.path_join("world/triggers.pak"))
	session.sim.interior = Interior.new(world,statics,triggers,session._native_items,session._native_creatures)
	session.sim.walk = Walkable.new(world)
	var source := session.registry.get_actor(session.player_id)
	var foe := session.registry.get_actor(session.registry.spawn(0,Movement.world_to_cell(Vector2i(174171,133707)),50,50))
	foe.native_reference = session._allocate_native_reference()
	foe.native_flags = 0x10400000
	foe.native_type = 313
	foe.native_runtime = session._constructor_runtime(foe.native_reference,313,session._ambient_class_of(313),foe.native_flags,0,0)
	foe.native_runtime["origin"] = "authored"
	foe.native_runtime["level"] = 2
	foe.native_runtime["hostile_to_current_hero"] = true
	expect(session.bind_native_actor(foe,313).is_empty(), "target owns the real313 creature rate and authored model")
	expect(session._refresh_actor_profile(foe).is_empty(), "target has actual native stats rather than an empty combat profile")
	session._stamp_native_cell(foe)
	session.native_source_context.merge(SourceEventMetadata.source_context({"balance":session._native_balance},{}),true)
	session._source_event_adapter = SourceEventMetadata.new(session.registry,session.sim.interior,session.sim.walk,
		session._native_items,session._native_creatures,session._native_factions,statics,session.native_source_context)
	session.native_event_metadata = Callable(session._source_event_adapter,"event")
	session.game_active = true
	session._talk_command()
	var command := session.request_attack(foe.id)
	expect(command.get("ok",false), "public attack command admits the actual live hostile source identities")
	if not command.get("ok",false): return
	var initial := source.native_movement.world_position
	var sampled_target := foe.native_movement.world_position
	for _tick in 4:
		sampled_target = foe.native_movement.world_position
		session.sim.tick_once(session.registry,source.cell,1.0/60.0)
	expect(session.error.is_empty() and source.native_pursuit.live_reference==foe.native_reference
		and source.native_pursuit.target_xy==sampled_target
		and source.native_pursuit.points.size()>2, "public caller creates an owned native route using the live target sampled before its own update")
	var retained_hero := source.native_pursuit.snapshot()
	foe.native_pursuit.approach(foe,source,115,false)
	var foe_route := Route.request(foe,foe.native_pursuit.endpoint,session.sim.walk,false,session._native_navigation_admission)
	expect(not foe_route.has("error") and int(foe_route["result"])!=0, "nonfocus313 admits its own ordinary blocked native route")
	foe.native_pursuit.install(foe_route,session.sim.tick)
	expect(source.native_pursuit.snapshot()==retained_hero and foe.native_pursuit.points!=source.native_pursuit.points,
		"nonfocus route request leaves hero retained endpoint/cursor/route untouched")
	var old_target := foe.native_movement.world_position
	var moved := false
	for _tick in 120:
		session.sim.tick_once(session.registry,source.cell,1.0/60.0)
		if foe.native_movement.world_position != old_target:
			moved = true
			var moved_target := foe.native_movement.world_position
			session.sim.tick_once(session.registry,source.cell,1.0/60.0)
			expect(source.native_pursuit.target_xy==moved_target
				and source.native_pursuit.last_endpoint==source.native_pursuit.endpoint
				and source.native_movement.substate254==2,
				"moving native secondary refreshes its preceding accepted target without restarting primary ownership")
			break
	expect(moved, "the nonfocus actor physically traverses its admitted native secondary route")
	var fragment := SaveState.snapshot(session._as_session_dict())
	var canonical: Dictionary = JSON.parse_string(JSON.stringify(fragment))
	var before := source.native_snapshot()
	var malformed: Dictionary = canonical.duplicate(true)
	malformed["actors"][0]["native_source"]["pursuit"]["cursor"] = 100
	expect(not SaveState.restore(malformed,session._as_session_dict()).is_empty()
		and source.native_snapshot()==before, "fragment8 rejects malformed pursuit before live actor/control cutover")
	expect(SaveState.restore(canonical,session._as_session_dict()).is_empty(), "actual mounted pursuit actor/control restores through fragment8 JSON")
	source = session.registry.get_actor(session.player_id)
	foe = session.registry.get_actor(foe.id)
	for _tick in 1800:
		session.sim.tick_once(session.registry,source.cell,1.0/60.0)
		if source.native_melee.active() or session.error!="": break
	expect(session.error.is_empty() and source.native_movement.world_position!=initial
		and source.native_melee.active() and source.native_movement.state252==0,
		"captured ordinary obstacle traverses to the real primary4-to-secondary3 melee handoff")
	session.cancel_attack(source.id)
	expect(source.native_target_id==0 and source.native_pursuit.points.is_empty()
		and source.native_movement.substate254==0, "actual cancellation clears primary and only its owned raw route")
