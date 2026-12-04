extends "res://checks/check.gd"
## The transfer contract unequip_item depends on.
##
##   godot --headless --path . --script res://checks/unequip_check.gd
##
## WHY THIS TESTS transfer AND NOT unequip_item. unequip_item (game_session.gd)
## is four lines over _stage_items + transfer + _commit_item_container. Its whole
## correctness rests on transfer's behaviour, so those behaviours are gated here
## directly. Calling unequip_item itself needs a full GameSession (registry,
## native items, source adapters, a spawned hero), and no such harness exists in
## checks/ yet -- writing one blind would gate nothing.
##
## THE RULING THIS ENCODES. unequip must never consult _item_admission. A
## wear-permission rule can stop holding (class change, a requirement no longer
## met, an adapter refusing), and gating removal on it leaves the hero stuck in
## gear they cannot take off. If someone later "fixes" unequip by copying
## equip_item's head, the admission call reappears -- and only a human reading
## that diff would notice. So the rule is stated here, where the code lives.
func _init() -> void:
	super()

	# --- leaving EQUIPPED lands in INVENTORY, slot cleared, owner revision bumped ---
	var items: ItemInstances = ItemInstances.new()
	var hero: int = 1
	var id: int = items.spawn(4748, Vector2i(3232, 2512))
	expect(items.transfer(id, ItemInstances.Location.INVENTORY, hero, 1) == "",
		"a hero can pick the item up")
	var slot: int = 0  # NATIVE_WORN_SLOTS is the count 19, not a list
	expect(items.transfer(id, ItemInstances.Location.EQUIPPED, hero, 1, slot) == "",
		"and can then wear it in its first native slot")
	expect(items.instance(id).slot == slot, "wearing records the slot")

	var revision_before: int = items.equipment_revision(hero)
	expect(items.transfer(id, ItemInstances.Location.INVENTORY, hero, 1) == "",
		"unequipping returns it to the inventory")
	var worn: ItemInstances.Instance = items.instance(id)
	expect(worn.location == ItemInstances.Location.INVENTORY, "location is INVENTORY")
	expect(worn.slot == -1, "the worn slot is cleared by transfer, not by the caller")
	expect(items.equipment_revision(hero) > revision_before,
		"leaving EQUIPPED bumps the owner's equipment revision - the profile cache key")

	# --- idempotence: the guard unequip_item applies BEFORE staging ---
	var revision_after_first: int = items.equipment_revision(hero)
	expect(items.transfer(id, ItemInstances.Location.INVENTORY, hero, 1) == "",
		"a second transfer to INVENTORY still succeeds")
	expect(worn.location == ItemInstances.Location.INVENTORY, "and leaves it there")
	expect(items.equipment_revision(hero) == revision_after_first,
		"an INVENTORY -> INVENTORY move does not bump the revision - which is why "
		+ "unequip_item returns early instead of staging a no-op")

	# --- the transactional gate: an invalid transfer changes NOTHING ---
	var before: Dictionary = items.instance(id).duplicate()
	var bad: String = items.transfer(id, ItemInstances.Location.EQUIPPED, 99999, 1)
	expect(bad != "", "an invalid worn slot is refused")
	expect(items.instance(id).location == int(before["location"]),
		"a refused transfer leaves the location untouched")
	expect(items.instance(id).owner_id == int(before["owner_id"]),
		"and leaves the owner untouched")

	finish(0)
