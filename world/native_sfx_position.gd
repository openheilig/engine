extends RefCounted
## Source-only cMSS spatial lanes. Linux84C93D6/84C96FE (00036:1416..1647),
## independently GoldENG678260/6785A0 (00022:6484..6748).
## Linux constructor47544/47552/47560..47572 =1200,260,.5,.5,f32(.9),f32(.1).
## Listener84CAF66 event4 and camera zoom80DE4E2 event9/21 own144/45912/45916.
## Inputs are registered SOURCE raw XY, not lattice cells or billboard/bone XY.
const RANGE := 1200.0
const PAN_DISTANCE := 260.0
const FAR_KNEE := 0.8999999761581421
const FAR_GAIN := 0.10000000149011612

static func relative_volume(source_zoom: float) -> float:
	var percent := clampi(int(100.0 * source_zoom), 50, 200)
	if percent == 100: return 0.75
	if percent <= 100:
		return _f32(1.0 - float(percent - 50) * 0.004999999888241291)
	return _f32(0.75 - float(percent - 100) * 0.0024999999441206455)

static func listener_position(camera_raw: Vector2i, relative: float, quality: int) -> Vector2i:
	if quality == 2: return Vector2i(camera_raw.x, camera_raw.y + 50)
	var offset := (relative - 0.75) * 15.0 + 28.0 if relative > 0.75 else (relative - 0.5) * 28.0
	return Vector2i(camera_raw.x, int(float(camera_raw.y) - offset))

static func approximate_distance(delta: Vector2i) -> int:
	var low := mini(absi(delta.x), absi(delta.y))
	var high := maxi(absi(delta.x), absi(delta.y))
	var value := 441 * low + 1007 * high
	if 16 * low > high: value -= 40 * high
	return ((value + 512) & 0xffffffff) >> 10

## playSFX stores both per-channel gain lanes as1 and calls spatial(a3=1).
## The constructor's random request.volume is NOT multiplied into this branch.
## Linux17625..17630 and updater24445/24457 prove this otherwise surprising rule.
## Fresh play calls spatial with a3=1 (17587/17531); only the periodic updater
## re-reads the record's stored scale as a3 (24445/24457 via record+188). a3
## widens range and knee/far gains (.5*a3/.1*a3, 1485/1487/1626/1628) but
## never the near-origin gain, which stays the unscaled relative volume.
static func evaluate(emitter_raw: Vector2i, camera_raw: Vector2i, source_zoom: float,
		quality: int, sfx_volume: float, emitter_reference: int, scale: float = 1.0) -> Dictionary:
	if quality not in [0, 1, 2] or not is_finite(source_zoom) or source_zoom <= 0.0 or not is_finite(sfx_volume) \
			or not is_finite(scale) or scale <= 0.0:
		return {"error": "native SFX spatial evaluation lacks actual quality/zoom/SFX volume"}
	var relative := relative_volume(source_zoom)
	var listener := listener_position(camera_raw, relative, quality)
	var delta := Vector2i(emitter_raw.x - listener.x, listener.y - emitter_raw.y)
	var limit: float
	if scale == 1.0 or quality <= 1:
		#84C93D6:1462 range=(1.5-relative)*1200*a3.
		limit = (1.5 - relative) * RANGE * scale
	else:
		#84C96FE:1589 range=.75*1200-(relative-.75)*1200*a3; at a3=1 both
		#formulas are the same unscaled expression, so the default path keeps
		#its exact previous lanes.
		limit = 0.75 * RANGE - (relative - 0.75) * RANGE * scale
	var distance := minf(float(approximate_distance(delta)), limit)
	var gain: float
	var knee_gain := 0.5 * scale
	var far_gain := FAR_GAIN * scale
	var near_knee := limit * 0.5
	var far_knee := limit * FAR_KNEE
	if distance < near_knee:
		gain = relative - (relative - knee_gain) / near_knee * distance
	elif distance < far_knee:
		gain = knee_gain - (knee_gain - far_gain) / (far_knee - near_knee) * (distance - near_knee)
	elif distance < limit:
		gain = far_gain - far_gain / (limit - far_knee) * (distance - far_knee)
	else:
		gain = 0.0
	gain = _f32(gain)
	var pan := 0.5
	var al_position := Vector3.ZERO
	var distance_gain := 1.0
	if quality <= 1:
		# Native division by zero is NOT silently replaced with a centered pan.
		if distance == 0.0:
			return {"error": "native84C93D6 has nonfinite pan at zero approximated source distance"}
		var ratio := float(delta.y) / distance
		pan = _f32(ratio)
		if delta.y <= 0:
			if delta.x > 0: pan = _f32(ratio * 0.5 + 1.0)
			if delta.x < 0: pan = _f32(ratio * -0.5)
		else:
			if delta.x > 0: pan = _f32(1.0 - ratio * 0.5)
			if delta.x < 0: pan = _f32(ratio * 0.5)
		var narrowing := clampf(1.0 - distance / PAN_DISTANCE, 0.0, 1.0)
		pan = _f32(narrowing * (0.5 - pan) + pan if pan < 0.5 else pan - narrowing * (pan - 0.5))
		if emitter_reference == 1: pan = 0.5
		#8058EF4 asm: AL_GAIN=clamped master*gain; AL_POSITION unit semicircle.
		var angle := (pan - 0.5) * 3.141592653589793
		al_position = Vector3(_f32(sin(angle)), 0.0, _f32(-cos(angle)))
	else:
		#84C96FE ->80592CE negates source Z.8058FC2 source-relative rolloff
		#is f32(.01), set by84E6130->8058696.84E6A42 sets max100/ref10+.3.
		al_position = Vector3(_f32(float(delta.x) * 0.009999999776482582), 0.0,
			-_f32(float(delta.y) * 0.009999999776482582 + 1.0))
		var reference_distance := _f32(10.0 + 0.30000001192092896)
		var al_distance := clampf(al_position.length(), reference_distance, 100.0)
		#OpenAL default AL_INVERSE_DISTANCE_CLAMPED, applied explicitly here:
		#Godot attenuation remains DISABLED, never its default 3D rolloff.
		distance_gain = reference_distance / (reference_distance + 0.009999999776482582 * (al_distance - reference_distance))
	var source_gain := _f32(clampf(_f32(sfx_volume * gain), 0.0, 1.0))
	return {"ok": true, "listener_raw": listener, "relative_volume144": relative,
		"distance": distance, "range": limit, "pan": pan, "spatial_gain": gain,
		"source_gain": source_gain, "distance_gain": distance_gain,
		"gain": source_gain * distance_gain, "al_position": al_position}

static func _f32(value: float) -> float:
	return PackedFloat32Array([value])[0]
