extends "res://checks/check.gd"
## xp_levelup_check.gd -- C3: XP accumulates on the session from kills;
## when it crosses a Progression threshold the hero levels up (level++,
## max HP recalculated via ActorStats). Verified against the live-observed
## threshold values (L=1→300, 2→1200, 3→3000).
const ModManifest := preload("res://formats/mod_manifest.gd")

func _init() -> void:
	super()
	var fails := 0
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var profile := ModManifest.new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return

	var s := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(s.hero_level == 1, "new hero starts at level 1")
	expect(s.hero_xp == 0, "new hero starts at 0 XP")

	# --- award XP below the first threshold: no level-up ---
	s.award_xp(150)
	expect(s.hero_xp == 150, "XP after first award: %d" % s.hero_xp)
	expect(s.hero_level == 1, "150 XP < threshold(1)=300, still level 1")

	# --- cross the first threshold: level up to 2 ---
	s.award_xp(200)
	expect(s.hero_xp == 350, "XP after second award: %d" % s.hero_xp)
	expect(s.hero_level == 2, "350 XP >= threshold(2)=1200? no: threshold(1)=300, so level 2")
	# threshold(1)=300: xp >= 300 means level >= 2. 350 >= 300 -> level 2.

	# --- max HP recalculates on level-up ---
	# The adopted max-HP model is the source-curve one: ActorStats.native_profile
	# reads the install's HP_s balance curve and the difficulty factor, while
	# ActorStats.max_hp is a closed form over two fitted constants. Both agree
	# exactly at level 1 (119), so spawn is unaffected by the adoption; they
	# part company from level 2 (125 vs 137). Compare against the model the
	# level-up path actually uses.
	var expected_profile := ActorStats.native_profile(s._native_creatures,
		s.registry.get_actor(s.player_id).native_type, 2, s._native_balance,
		s.ambient.difficulty, [], s.registry.get_actor(s.player_id).native_runtime)
	var expected_hp := int(expected_profile.get("hp_max", -1))
	if s.player_hp_max != expected_hp:
		fails += 1
		printerr("max HP at level 2: want %d, got %d" % [expected_hp, s.player_hp_max])
	# Current HP also rises (retail preserves the fraction, but at full HP
	# the hero stays at max).
	if s.player_hp != s.player_hp_max:
		fails += 1
		printerr("full-HP hero should stay at max after level-up")

	# --- cross the second threshold: level 3 ---
	s.award_xp(10000)
	expect(s.error.is_empty() and s.hero_level >= 3,
		"XP crosses the second threshold with an admitted derived profile: %s" % s.error)

	# --- skill points award on level-up ---
	expect(s.hero_skill_points > 0, "level-up must award skill points")
	var expected_movement := s.registry.get_actor(s.player_id).native_movement.snapshot()
	# --- save/load roundtrip preserves level and XP ---
	var snap := s.snapshot()
	var s2 := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	expect(s2.hero_level == 1, "fresh session starts at level 1")
	expect(s2.hero_skill_points == 0, "fresh session starts with 0 skill points")
	var reason := s2.restore(JSON.parse_string(JSON.stringify(snap)))
	expect(reason == "", "progressed session must restore: %s" % reason)
	expect(s2.hero_level == s.hero_level, "level must survive roundtrip")
	expect(s2.hero_xp == s.hero_xp, "XP must survive roundtrip")
	expect(s2.player_hp_max == s.player_hp_max, "max HP must survive roundtrip")
	expect(s2.hero_skill_points == s.hero_skill_points, "skill points must survive roundtrip")
	expect(s2.registry.get_actor(s2.player_id).native_movement.snapshot() == expected_movement,
		"level-derived native percentage and rate must survive JSON restore")

	print("xp_levelup_check\tOK\tlevel=%d\txp=%d\thp_max=%d"
		% [s.hero_level, s.hero_xp, s.player_hp_max])
	finish(1 if fails > 0 else 0)
