extends "res://checks/check.gd"
## One SpawnLevels per new game, read from the campaign's own class directory.

func _init() -> void:
	super()
	var install := Sacred.find_install()
	for campaign in ["", "underworld"]:
		var before := Sacred.SpawnLevels.builds
		# The stock template is below Underworld's level 25 gate; restore admits it.
		var session := GameSession.new_game(install, Vector2(3236.5, 2511.5), "", "", 0, campaign) if campaign.is_empty() \
				else GameSession.restore_candidate(install, "", campaign, 0)
		if not expect(session.error.is_empty(), "%s new_game: %s" % [campaign, session.error]):
			continue
		expect(Sacred.SpawnLevels.builds - before == 1,
			"%s new_game builds SpawnLevels once, got %d" % [campaign, Sacred.SpawnLevels.builds - before])
		var dir := install.path_join("bin/addon" if campaign == "underworld" else "bin").path_join(session.start_class)
		expect(session._source_levels != null and session._source_levels.source_dir == dir,
			"%s bands read from %s" % [campaign, dir])
	finish()
