extends "res://checks/check.gd"
const Fixture := preload("res://checks/native_item_fixture.gd")
func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "",profile.error_text()): finish(1); return
	var s := GameSession.new_game(install, Vector2(3236.5,2511.5))
	if not expect(Fixture.bind(s).is_empty(), "bind installed world"): finish(1); return
	var h := s.registry.get_actor(s.player_id)
	s.award_xp(Progression.xp_threshold(s.hero_level)-s.hero_xp)
	var pool := int(h.native_runtime.free_attribute_points)
	var before := int(h.native_profile.attributes[0])
	expect(s.spend_attribute(0)=="" and int(h.native_runtime.free_attribute_points)==pool-1 and h.native_profile.attributes[0]>before, "one click spends one point and recalculates strength")
	var skill: Dictionary = s.hero_skills[0]
	var id := int(skill.id)
	var rank := int(skill.level)
	var points := s.hero_skill_points
	expect(s.spend_skill(0) != "" and s.hero_skill_points == points, "unknown skill does not spend")
	expect(s.spend_skill(id) == "" and skill.level == rank + 1 and s.hero_skill_points == points - 1, "one point raises one permanent rank")
	expect(h.native_runtime.free_attribute_points == pool - 1 and h.native_runtime.skills[0].level == rank + 1, "rebuild skill without spending attributes")
	s.hero_skill_points += 1
	expect(s.spend_skill(id) != "" and s.hero_skill_points == points, "permanent rank cannot exceed hero level")
	var snap:=s.snapshot()
	var reason:=s.restore(snap)
	if not expect(reason.is_empty(), "allocation restores: "+reason): finish(1); return
	h=s.registry.get_actor(s.player_id)
	expect(h.native_runtime.free_attribute_points==pool-1 and h.native_profile.attributes[0]>before,"allocation survives reload")
	expect(s.hero_skills[0].level == rank + 1 and s.hero_skill_points == points, "rank and pool survive restore")
	expect(not s.spend_attribute(-1).is_empty() and h.native_runtime.free_attribute_points==pool-1, "invalid attribute never spends another point")
	expect(s.learn_skill(12) != "", "no learning before first unlock")
	s.award_xp(Progression.xp_threshold(s.hero_level) - s.hero_xp)
	var rank_pool := s.hero_skill_points
	expect(s.skill_choices() == PackedByteArray([12,25,1,3,4,10,9,22]), "first eight unlearned Seraphim choices in class order")
	for invalid in [2, 6, 0]:
		expect(s.learn_skill(invalid) != "" and h.native_runtime.learn_points == 1, "learned, later and invalid IDs cannot spend")
	expect(s.learn_skill(12) == "" and s.hero_skills.back() == {"id":12,"level":1}
		and h.native_runtime.learn_points == 0 and s.hero_skill_points == rank_pool, "learning spends only the independent point")
	reason = s.restore(s.snapshot())
	if not expect(reason.is_empty(), "learned skill reload: " + reason): finish(1); return
	h = s.registry.get_actor(s.player_id)
	expect(h.native_runtime.skills.back() == {"id":12,"level":1} and h.native_runtime.learn_points == 0 and s.hero_skill_points == rank_pool, "reload preserves learned rank and both pools")
	var bottles:=[]
	for item in s.items.all_instances():
		if item.definition_id==5171: bottles.append(item.instance_id)
	h=s.registry.get_actor(s.player_id); h.hp=1; h.native_runtime.hp_cache=1
	expect(s.drink_item(bottles[-1])=="" and s.items.instance(bottles[-1])==null and s.items.instance(bottles[0])!=null,"consume clicked instance, not first matching belt item")
	var gear := s.items.instance(bottles[0])
	var original := gear.native_inline.duplicate()
	gear.native_inline[21] = 250
	gear.native_inline[26] = 4
	gear.native_inline[27] = 99
	gear.native_inline.encode_u32(74,815)
	gear.native_inline.encode_s16(106,3)
	gear.native_inline.encode_s16(30,12)
	gear.native_inline.encode_s16(38,18)
	gear.native_inline.encode_s16(56,9)
	for row in s.inventory_rows():
		if row.instance_id == gear.instance_id:
			expect("Strength: 250" in row.details and "Sword Lore: 99" in row.details and "Strength +3" in row.details,
				"show actual unmet requirements and resolved bonus: "+row.details)
			expect("Fire damage: 12–18" in row.details and "Poison armour: 9" in row.details,
				"elemental-only damage and protection are visible: " + row.details)
	gear.native_inline = original
	s.pending_pickup_id=bottles[0]; s.native_pending_currency_ref=99; s.pending_container={"cell":Vector2i.ZERO}
	s.move_command(Vector2i(h.cell)); expect(s.pending_pickup_id==0 and s.native_pending_currency_ref==0 and s.pending_container.is_empty(),"redirection clears all arrival actions")
	s.pending_container={"cell":Vector2i(h.cell)}
	s.steer_command(Vector2.RIGHT)
	expect(s.pending_container.is_empty(),"steering supersedes a previous chest approach")
	expect(not s.hud_state().has("journal") and not s.hud_state().has("character"),"closed HUD does not request panel pages")
	finish()
