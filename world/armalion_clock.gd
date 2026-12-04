extends RefCounted
## cCalendar starts both builds at 08:00, advancing one second per game second.
const START := 8.0 * 3600.0
const DAY := 24.0 * 3600.0


static func advance(time: float, elapsed: float) -> float:
	return fposmod(time + fposmod(elapsed, DAY), DAY)


## September 4586A0 / December 46E140: global shadow transparency is quantized
## to a byte from the represented local minute. The painter uses its inverse.
static func shadow_alpha(time: float) -> int:
	var minute := floori(time / 60.0)
	if minute < 300 or minute > 1140: return 0
	@warning_ignore("integer_division")
	if minute <= 420: return 255 - (420 - minute) * 255 / 120
	@warning_ignore("integer_division")
	if minute >= 1020: return 255 - (minute - 1020) * 255 / 120
	return 255
