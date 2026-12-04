extends RefCounted
## Retail starting instances and real session drop/LOS owners, not fake loot.
static func bind(session: GameSession) -> String:
	var world := Sacred.World.new(session.install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(session.install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics,
		Interior.Triggers.new(session.install.path_join("world/triggers.pak")))
	var walk := Walkable.new(world)
	walk.interior = interior
	walk.bind_chests(session._source_bootstrap.objects, session.native_items())
	session.sim.walk = walk
	session.sim.interior = interior
	session.sim.path_window = PathWindow.new(walk)
	session.sim.focus_actor_id = session.player_id
	var hero := session.registry.get_actor(session.player_id)
	interior.place_focus(hero.cell, hero.native_type, 1)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	session._stamp_native_cell(hero)
	var context := SourceEventMetadata.source_context({"balance": session._native_balance}, {})
	if context.has("error"): return str(context["error"])
	session.native_source_context.merge(context, true)
	session._source_event_adapter = SourceEventMetadata.new(session.registry, interior, walk,
		session._native_items, session._native_creatures, session._native_factions, statics,
		session.native_source_context,session.ambient)
	session.native_event_metadata = Callable(session._source_event_adapter, "event")
	session._source_item_adapter = preload("res://world/source_item_metadata.gd").new(
		session.install, session._native_items, session._native_weapons,
		session._native_creatures, session._native_armour, session._native_balance,
		null, {"wpmod": session._native_wpmod})
	var source_context: Dictionary = session._source_item_adapter.source_context()
	if source_context.has("error"): return str(source_context["error"])
	return ""

static func drop_carried(session: GameSession, cell: Vector2i) -> Dictionary:
	for item: ItemInstances.Instance in session.items.all_instances():
		if item.location != ItemInstances.Location.INVENTORY or item.owner_id != session.player_id:
			continue
		var id := item.instance_id
		var reason := session.drop_item(id, cell)
		if not reason.is_empty(): return {"error": reason}
		return {"id": id}
	return {"error": "actual native hero has no carried instance for the drop/pickup control"}
