extends RefCounted
## Ordinary item branch of LGP 81655F8 / 81656F0. Simulation supplies the
## elapsed frame and native support supplies the height; neither comes from the view.
const Geometry := preload("res://view/native_actor_shadow.gd")
const GRAVITY := -290.81
const CHEST_DURATION := 0.89999998
const CHEST_HEIGHT := 80.0

static func launch(placement: Dictionary, raw: Vector3i, support: int, interior: Interior) -> Dictionary:
	if interior == null or not (placement.has("linear_impulse") or placement.has("chest_target")):
		return {}
	var floor_height := _height(interior, Vector2i(raw.x, raw.y), support)
	if not is_finite(floor_height): return {}
	var point := Vector3(raw.x, raw.y, floor_height + float(placement.get("launch_height", 0.0)))
	var flight := {"point": point, "velocity": placement.get("linear_impulse", Vector3.ZERO),
		"rotation": Vector3.ZERO, "spin": placement.get("angular_impulse", Vector3.ZERO), "airborne": true}
	if placement.has("chest_target"):
		flight["transfer"] = {"start": Vector2i(raw.x, raw.y), "target": placement["chest_target"], "elapsed": 0.0}
	return flight

static func advance(flight: Dictionary, layer: int, support: int, interior: Interior, dt: float) -> Vector2i:
	if flight.has("transfer"):
		return _advance_chest(flight, layer, support, interior, dt)
	var point: Vector3 = flight["point"]
	var velocity: Vector3 = flight["velocity"]
	var next := point + velocity * Vector3(0.1, 0.1, 1.0) * dt
	var raw := Vector2i(int(next.x), int(next.y))
	var cell := Movement.native_cell(raw)
	var floor_height := NAN
	var admitted := _support_at(interior, cell, layer)
	var next_layer := admitted.x
	var next_support := admitted.y
	if next_layer >= 0:
		floor_height = _height(interior, raw, next_support)
	velocity += Vector3(-0.1 * velocity.x, -0.1 * velocity.y, GRAVITY) * dt
	flight["rotation"] = Vector3(flight["rotation"]) + Vector3(flight["spin"]) * dt
	if next_layer < 0:
		# Source retains its last admitted cell at an unavailable world edge.
		next.x = point.x
		next.y = point.y
		velocity.x = -velocity.x
		velocity.y = -velocity.y
		next_layer = layer
		next_support = support
		floor_height = _height(interior, Vector2i(int(point.x), int(point.y)), support)
	if next.z < floor_height:
		next.z = floor_height
		velocity = Vector3.ZERO
		flight["airborne"] = false
	flight["point"] = next
	flight["velocity"] = velocity
	return Vector2i(next_layer, next_support)

## 81656F0's -1000 sentinel is a separate timed placement, not a ballistic toss.
static func _advance_chest(flight: Dictionary, layer: int, support: int, interior: Interior, dt: float) -> Vector2i:
	var transfer: Dictionary = flight["transfer"]
	var elapsed := minf(CHEST_DURATION, float(transfer["elapsed"]) + dt)
	transfer["elapsed"] = elapsed
	var phase := elapsed / CHEST_DURATION
	var raw := Vector2i(Vector2(transfer["start"]).lerp(Vector2(transfer["target"]), phase))
	var admitted := _support_at(interior, Movement.native_cell(raw), layer)
	if admitted.x >= 0:
		var height := _height(interior, raw, admitted.y)
		flight["point"] = Vector3(raw.x, raw.y, height + CHEST_HEIGHT * 4.0 * phase * (1.0 - phase))
	elif phase < 1.0:
		return Vector2i(layer, support)
	else:
		var point := raw_position(flight)
		raw = Vector2i(point.x, point.y)
		flight["point"] = Vector3(raw.x, raw.y, _height(interior, raw, support))
		admitted = Vector2i(layer, support)
	if phase >= 1.0:
		flight["airborne"] = false
		flight.erase("transfer")
	return admitted


static func _support_at(interior: Interior, cell: Vector2i, layer: int) -> Vector2i:
	for level in range(layer, -1, -1):
		var support := interior.support_ref_at(cell, level)
		if level > 0 and support == 0: continue
		var grid := interior.cell_data(cell, support)
		if grid.size() != Sacred.CELL: continue
		# 80EE194 excludes walls and the hard collision bit unless a live
		# script trigger supplies the cell's admission override.
		var trigger := interior.triggers.script_trigger_at(cell, level) if interior.triggers != null else -1
		if ((interior.state(trigger) & 1) != 0 if trigger >= 0 else Walkable._open_flags(grid[30], grid[31])):
			return Vector2i(level, support)
	return Vector2i(-1, 0)

static func raw_position(flight: Dictionary) -> Vector3i:
	return Vector3i(flight["point"])

static func valid(placement: Dictionary, raw: Vector3i) -> bool:
	if placement.has("registration") and (not placement["registration"] is int
			or placement["registration"] < 1 or placement["registration"] >= 9007199254740991):
		return false
	if not placement.has("flight"): return true
	var flight: Variant = placement["flight"]
	if not flight is Dictionary or flight.size() != (6 if flight.has("transfer") else 5) or not flight.get("airborne") is bool:
		return false
	for key: String in ["point", "velocity", "rotation", "spin"]:
		var value: Variant = flight.get(key)
		if not value is Vector3 or not value.is_finite() or value.length_squared() >= 1e14:
			return false
	if flight.has("transfer"):
		var transfer: Variant = flight["transfer"]
		if not flight["airborne"] or not transfer is Dictionary or transfer.size() != 3 \
				or not transfer.get("start") is Vector2i or not transfer.get("target") is Vector2i \
				or not transfer.get("elapsed") is float or not is_finite(transfer["elapsed"]) \
				or transfer["elapsed"] < 0.0 or transfer["elapsed"] >= CHEST_DURATION:
			return false
	return raw_position(flight) == raw and (flight["airborne"] or flight["velocity"] == Vector3.ZERO)

static func _height(interior: Interior, raw: Vector2i, support: int) -> float:
	var grid := interior.cell_data(Movement.native_cell(raw), support)
	var base := 0.0
	if support != 0:
		var record := interior._statics.blob(support)
		if record.size() <= 51: return NAN
		base = float(record[51]) * 28.0
	return Geometry.support_height_native(raw, grid, 0, base)
