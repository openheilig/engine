extends "res://checks/check.gd"

func _init() -> void:
	super()
	var sectors := Sacred.Sectors.new(Sacred.find_install())
	var rain := sectors.weather_profile(Vector2i(51,43))
	var fog := sectors.weather_profile(Vector2i(50,39))
	var snow := sectors.weather_profile(Vector2i(11,27))
	var cave := sectors.weather_profile(Vector2i(0,43))
	for pair: Array in [[rain, 0], [fog, 1], [snow, 2]]:
		var profile: Dictionary = pair[0]
		var index: int = pair[1]
		expect(Sacred.Sectors.weather_strength(profile, 0.0) == Vector3.ZERO, "new game starts clear")
		var active := Sacred.Sectors.weather_strength(profile, 650.0)
		expect(active[index] >= 0.2 and active[index] <= 0.4, "authored kind and intensity after the clear interval")
		expect(Sacred.Sectors.weather_strength(profile, 1250.0) == Vector3.ZERO, "weather clears after the active interval")
	expect(cave.get("interior") == true and Sacred.Sectors.weather_strength(cave, 650.0) == Vector3.ZERO, "dungeon does not inherit surface precipitation")
	var session := GameSession.new_game(Sacred.find_install(), Vector2(3236.5,2511.5))
	session.sim.last_elapsed = 2400.5
	session._advance_calendar()
	expect(session.day_seconds == 12.0 and session.weather_seconds == 2400.5,
		"midnight wraps the sundial, not the weather cycle")
	finish()
