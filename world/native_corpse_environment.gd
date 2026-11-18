extends RefCounted
## FX diffuse inputs owned by source cEnvironment/cCalendar, not floor UV light.
## LGP00021:5204-5242,5424-5442,7610-7850,8146-8196; calendar00012:
## 9475-9490,9516-9537,9655-9678,9766-9783. Independent Gold ENG00002:
## 1881-1903,3789-4020,4339-4380 corroborates tables and solar boundaries.
## This owner never draws RNG, changes global graphics, or reads a wall clock.
const Settings := preload("res://formats/settings_cfg.gd")
const Pak := preload("res://formats/pak.gd")
const Common := preload("res://formats/common.gd")
const VERSION := 1
const CONTEXT_KEY := "corpse_environment"
const STATE_KEYS := ["version", "flags16", "transparency77188", "hour32", "minute34",
	"second36", "fraction40", "elapsed_days", "calendar_rate12", "day_rate16",
	"night_rate20", "sunrise_start77178", "sunrise_end77180", "sunset_start77182",
	"sunset_end77184", "night_darkness", "settings_path", "light_frame"]


## Actual source constructors:08:00:00,24 game-seconds/second, modifiers1;
## flags16=0, solar77188=255 before the first83ADFDE update. A native saved
## calendar/script override must be restored explicitly, never initialized here.
static func new_game(install: String) -> Dictionary:
	var path := Pak.resolve(install.path_join("settings.cfg"))
	var settings := Settings.new(path)
	if not settings.found:
		return _error("native environment requires actual mounted settings.cfg: " + path)
	#80A5536 reads NIGHT_DARKNESS via literal86D4DC3 (assembly), atoi*float.01.
	# Its absent/empty branch INSERTS50 but RETURNS0 on this first observation.
	var darkness := 0.0
	if settings.values.has("NIGHT_DARKNESS") and not settings.values["NIGHT_DARKNESS"].is_empty():
		darkness = _f32(float(settings.int_value("NIGHT_DARKNESS", 0)) * _f32(0.01))
	if darkness < 0.0 or darkness > 1.0:
		darkness = 0.0
	var state := {"version": VERSION, "flags16": 0, "transparency77188": 255,
		"hour32": 8, "minute34": 0, "second36": 0, "fraction40": Common.float64_hex(0.0),
		"elapsed_days": 0, "calendar_rate12": 24.0, "day_rate16": 1.0, "night_rate20": 1.0,
		"sunrise_start77178": 200, "sunrise_end77180": 320,
		"sunset_start77182": 1220, "sunset_end77184": 1340,
		"night_darkness": darkness, "settings_path": path,
		"light_frame": {"complete": false, "origin4": 0, "origin8": 0, "lights": []}}
	_solar(state)
	return {"ok": true, "state": state}


## Call ONCE per actual unpaused source environment advance; use its elapsed,
## not ambient.clock_ms (that is epoch-biased platform time). Preflight can call
## this pure transition without publishing state or consuming an input twice.
static func advance(state: Dictionary, elapsed: float) -> Dictionary:
	var reason := validate_snapshot(state)
	if not reason.is_empty(): return _error(reason)
	if not is_finite(elapsed) or elapsed < 0.0:
		return _error("native calendar requires finite nonnegative source elapsed")
	var next := state.duplicate(true)
	var modifier: float = next["day_rate16"] if next["hour32"] > 6 and next["hour32"] <= 19 else next["night_rate20"]
	#80F5E62 stores the scaled x87 product once to a float stack argument.
	var scaled := _f32(_f32(elapsed) * float(next["calendar_rate12"]) * modifier)
	#80F55B4 stores f32 but tests/truncates the retained x87 sum, not the
	# rounded store. A value just below1 can therefore store exactly1.
	var accumulator := Common.float64_value(next["fraction40"]) + scaled
	var fraction := _f32(accumulator)
	if accumulator >= 1.0:
		var whole := int(accumulator)
		fraction = _f32(accumulator - float(whole))
		# Preserve native WORD addition before each carry, including overflow.
		var seconds := (int(next["second36"]) + whole) & 0xffff
		next["second36"] = seconds % 60 if seconds > 59 else seconds
		if seconds > 59:
			var minutes := (int(next["minute34"]) + int(seconds / 60)) & 0xffff
			next["minute34"] = minutes % 60 if minutes > 59 else minutes
			if minutes > 59:
				var hours := (int(next["hour32"]) + int(minutes / 60)) & 0xffff
				next["hour32"] = hours % 24 if hours > 23 else hours
				if hours > 23: next["elapsed_days"] += int(hours / 24)
	next["fraction40"] = Common.float64_hex(fraction)
	_solar(next)
	return {"ok": true, "state": next}


##83ACB7C admissions use absolute source projected XY;83ACC04 callers first
## apply80D620C to raw world XY. Supply the actual completed draw traversal,
## in source order, NOT all map lights or WLD per-corner bytes. Radius<=10 is
## rejected by source; the first1024 admitted entries own the next query frame.
## origin must be the source environment origin AT ADMISSION, which can differ
## from the next camera. This models52548->40256 at83A9F*, not a guessed frame.
static func commit_light_frame(state: Dictionary, origin: Vector2i, admissions: Array) -> Dictionary:
	var reason := validate_snapshot(state)
	if not reason.is_empty(): return _error(reason)
	var lights: Array = []
	for admission: Variant in admissions:
		if not admission is Dictionary or not _integer(admission.get("x")) \
				or not _integer(admission.get("y")) or not _integer(admission.get("radius")):
			return _error("native light admission requires actual projected integer x/y/radius")
		if int(admission["radius"]) <= 10: continue
		if lights.size() == 1024: break
		lights.append({"x": int(admission["x"]) - origin.x + 512,
			"y": int(admission["y"]) - origin.y + 384, "radius": int(admission["radius"])})
	var next := state.duplicate(true)
	next["light_frame"] = {"complete": true, "origin4": origin.x, "origin8": origin.y, "lights": lights}
	return {"ok": true, "state": next}


## source_sector is the active WorldView+40 sector, not support/roof interior.
## camera_source is80BC560/578 -> active source view+20/+24 (projected XY),
## before Godot zoom/viewport transform. Pass the same80D620C callback to the
## SectorView configure method. Empty admission is permitted ONLY when the
## native white gate makes the light array unreachable, never as an RGB fallback.
static func profile(state: Dictionary, sectors: RefCounted, source_sector: Vector2i,
		camera_source: Vector2i) -> Dictionary:
	var reason := validate_snapshot(state)
	if not reason.is_empty(): return _error(reason)
	if sectors == null or not sectors.has_method("native_environment_metadata"):
		return _error("native environment requires the existing mounted Sectors reader")
	var metadata: Dictionary = sectors.native_environment_metadata(source_sector)
	if metadata.has("error"): return metadata
	var interior: bool = metadata["interior40252"]
	var white := not interior and ((int(state["flags16"]) & 0x20) == 0 or int(state["transparency77188"]) == 0)
	var frame: Dictionary = state["light_frame"]
	if not white and not bool(frame["complete"]):
		return _error("active native environment needs actual completed prior-frame83ACB7C/83ACC04 light admissions")
	var tables := _tables(float(state["night_darkness"]))
	return {"ok": true, "profile": {"flags16": state["flags16"],
		"interior40252": interior, "transparency77188": state["transparency77188"],
		"origin4": camera_source.x, "origin8": camera_source.y,
		"lights_complete": frame["complete"], "lights": frame["lights"].duplicate(true),
		"outside": tables["outside"], "inside": tables["inside"],
		"source_sector": source_sector, "source_sector_id": metadata["sector_id"],
		"source_minutes": int(state["hour32"]) * 60 + int(state["minute34"]),
		"source_light_origin4": frame["origin4"], "source_light_origin8": frame["origin8"],
		"provenance": "80F4FEE/80D6DB4+83ADFDE+83A6_constructor"}}


## Constructor-generated source shifted RGB arrays, not bundled retail data.
## The source blue factor is the binary float0.33333334, not exact1/3.
static func _tables(darkness: float) -> Dictionary:
	var outside: Array = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	var inside: Array = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	for channel in 3:
		outside[channel].resize(256)
		inside[channel].resize(256)
	var ambient := darkness * 64.0
	for level in 256:
		var rg := int(float(level) * 0.25 + ambient + 64.0)
		var blue := int(float(level) * _f32(0.33333334) + ambient + 64.0)
		var indoor := int(float(level) * 0.75 + 64.0)
		outside[0][level] = rg << 16
		outside[1][level] = rg << 8
		outside[2][level] = blue
		inside[0][level] = indoor << 16
		inside[1][level] = indoor << 8
		inside[2][level] = indoor
	return {"outside": outside, "inside": inside}


## Source83ADFDE: inclusive sunrise200..320, sunset1220..1340;
## fully daylight321..1219. Preserve all unrelated owned weather flag bits.
static func _solar(state: Dictionary) -> void:
	var minute := int(state["hour32"]) * 60 + int(state["minute34"])
	var start: int = state["sunrise_start77178"]
	var end: int = state["sunrise_end77180"]
	var sunset: int = state["sunset_start77182"]
	var night: int = state["sunset_end77184"]
	if minute < start or minute > night:
		state["flags16"] |= 0x20
		state["transparency77188"] = 255
	elif minute <= end:
		state["flags16"] |= 0x20
		state["transparency77188"] = int(float(end - minute) * 2.125)
	elif minute >= sunset:
		state["flags16"] |= 0x20
		state["transparency77188"] = int(float(minute - sunset) * 2.125)
	else:
		state["flags16"] &= ~0x20
		state["transparency77188"] = 0


## Save the WHOLE state in GameSession.native_source_context[CONTEXT_KEY].
## Restore is data-only: validate before publication, then profile rebinds the
## current mounted sector/camera. Do not reread NIGHT_DARKNESS, replay elapsed,
## reset a light frame, or consume RNG during restore/preflight.
static func validate_snapshot(value: Variant) -> String:
	if not value is Dictionary or value.size() != STATE_KEYS.size():
		return "native environment snapshot fields differ"
	for key: String in STATE_KEYS:
		if not value.has(key): return "native environment snapshot lacks " + key
	if value["version"] != VERSION: return "native environment snapshot version differs"
	for key: String in ["version", "flags16", "transparency77188", "hour32", "minute34", "second36",
			"elapsed_days", "sunrise_start77178", "sunrise_end77180", "sunset_start77182", "sunset_end77184"]:
		if not _integer(value[key]) or int(value[key]) < 0:
			return "native environment snapshot has invalid " + key
	if value["flags16"] > 0xffffffff or value["transparency77188"] > 255 \
			or value["hour32"] > 23 or value["minute34"] > 59 or value["second36"] > 59:
		return "native environment clock/gate out of range"
	for key: String in ["calendar_rate12", "day_rate16", "night_rate20", "night_darkness"]:
		if not (value[key] is float or value[key] is int) or not is_finite(float(value[key])) \
				or _f32(float(value[key])) != float(value[key]):
			return "native environment snapshot has invalid/non-float32 " + key
	if value["calendar_rate12"] <= 0.0 or value["day_rate16"] < 0.2 or value["day_rate16"] > 5.0 \
			or value["night_rate20"] < 0.2 or value["night_rate20"] > 5.0 \
			or value["night_darkness"] < 0.0 or value["night_darkness"] > 1.0:
		return "native environment rates/darkness out of range"
	var fraction := Common.float64_value(value["fraction40"])
	if not is_finite(fraction) or fraction < 0.0 or fraction > 1.0 or _f32(fraction) != fraction \
			or value["fraction40"] != Common.float64_hex(fraction):
		return "native environment calendar fraction is not canonical actual float32"
	if not value["settings_path"] is String or value["settings_path"].is_empty():
		return "native environment settings provenance absent"
	if value["sunrise_start77178"] != 200 or value["sunrise_end77180"] != 320 \
			or value["sunset_start77182"] != 1220 or value["sunset_end77184"] != 1340:
		return "native environment solar windows differ from the source constructor"
	var solar: Dictionary = value.duplicate()
	_solar(solar)
	if (int(value["flags16"]) & 0x20) != (int(solar["flags16"]) & 0x20) \
			or value["transparency77188"] != solar["transparency77188"]:
		return "native environment solar gate/transparency disagree with its calendar"
	var frame: Variant = value["light_frame"]
	if not frame is Dictionary or frame.size() != 4 or not frame.get("complete") is bool \
			or not _integer(frame.get("origin4")) or not _integer(frame.get("origin8")) \
			or not frame.get("lights") is Array or frame["lights"].size() > 1024:
		return "native environment light frame malformed"
	for light: Variant in frame["lights"]:
		if not light is Dictionary or light.size() != 3 or not _integer(light.get("x")) \
				or not _integer(light.get("y")) or not _integer(light.get("radius")) or light["radius"] <= 10:
			return "native environment light point malformed"
	if not frame["complete"] and not frame["lights"].is_empty():
		return "native environment unpublished light array is nonempty"
	return ""


static func _integer(value: Variant) -> bool:
	return value is int


static func _f32(value: float) -> float:
	return PackedFloat32Array([value])[0]


static func _error(reason: String) -> Dictionary:
	return {"error": reason}
