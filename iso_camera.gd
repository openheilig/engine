class_name IsoCamera
extends Camera3D
## Orthographic camera over Sacred's isometric cell grid.
##
## The projection is  sx = (x-y)*HW,  sy = -(x+y)*HH, so world units here are
## retail screen pixels at 1x zoom. HW/HH describe the 96x48 world lattice,
## not the padded terrain atlas. Everything the streamer needs to know about
## what is on screen comes from visible_cells().

## The true iso cell is 96x48. Not derived from the terrain atlas -- that gives
## 104x50, which is the slot PITCH including padding, and 100x49 of drawn art,
## which overlaps its cell by ~2 px the way hand-authored iso tiles usually do.
## 96x48 comes from the object data, which is ground truth: fitting every static
## object's stored position against its cell gives ox = 48.0058*(cx-cy) and
## oy = 24.0235*(cx+cy) over 32428 samples, with the residual quantised to
## sub-cell offsets. Terrain samples retail's four asymmetric atlas UV tips
## and renders each cell with a 0.2-pixel overdraw margin at its tips.
const HW := 48.0    ## iso half-width
const HH := 24.0    ## iso half-height

## Historical fixed-cell inspection anchor. Native following uses its integer
## projection below instead of applying this offset to the actor's raw XY.
const VIEW_ORIGIN := Vector2(-1.0, 1.0)

## LGP 80D7B70: stored forward-basis lanes and reciprocal determinant.
const NATIVE_BASIS_X := 0.8944271802902222
const NATIVE_BASIS_Y := 0.4472135901451111
const NATIVE_INV_DET := 1.25

## Beyond this many world units of follow distance the ease is bypassed and
## the camera snaps. Retail never crossed a teleport while followed in the
## captured runs, so the eased law is unmeasured there; 40 cells is far
## beyond any walk a click can produce and far below any sector jump.
const TELEPORT_SNAP_DIST := 1920.0

## Native projected world origin before zoom-dependent display quantization.
var _cam_world := Vector2i.ZERO
var _cam_valid := false

## Cell coordinate limits. Sacred's world is 100x100 sectors of 64 cells.
@export var cell_limit := Vector2(6400.0, 6400.0)
@export var pan_speed := 900.0        ## world units/second at the widest zoom

## Sacred has THREE discrete zoom steps, not a continuous zoom, and the wheel
## steps between them. Scale is relative to the captured 1024x768 game view:
## at the middle stop its vertical span is 768 world units, not one world
## unit per physical pixel on every monitor.
##
## MEASURED from the retail game, 2026-08-07, not guessed. Method: added mouse
## wheel support to install/shim/autopilot.c (SDL 1.2 buttons 4/5), loaded the
## shipped save headlessly under Xvfb, stepped the wheel and captured each step,
## then recovered the ratio by resizing one capture until it best correlated
## with the next. One step down is 0.50x (corr 0.84) and one step up is 2.00x
## (corr 0.96); further steps in either direction change nothing, confirming
## exactly three levels. Which one is native comes from the tile pitch in the
## reference screenshots -- 48 px, i.e. the 96x48 cell -- so the MIDDLE step is
## 1:1, the closest upscales 2x and the widest halves.
const ZOOM_SCALES: Array[float] = [2.0, 1.0, 0.5]
const RETAIL_VIEW_HEIGHT := 768.0

## Bounding the zoom bounds the number of streamed sectors, which is what
## stopped the texture cache thrashing at the old 12000 free-zoom.
var zoom_index := 0

signal move_click(cell: Vector2i, raw: Vector2i)
signal move_steer(heading: Vector2)
signal steer_released()

## LGP 0x080C6348 / Gold ENG 0x006172C0 / RUS 0x00617640:
## destination while press age <=0.5, direct steering afterward. LGP's
## independent moving-actor poll 0x080B9816 emits only on its UI update cadence.
const DIRECT_PRESS_SECONDS := 0.5
const MOVING_POLL_SECONDS := 0.4
const POINTER_POLL_SECONDS := 0.1
var movement_active := false
## Android's emulated primary input issues a single destination, not a held drag.
var tap_only_emulated := false
## Composition resolves object interaction before a ground gesture is armed.
var primary_interaction: Callable
var world_input_blocked: Callable
var frame_input_clock: Callable
## Native UI clock: milliseconds since the retained 2008 epoch bias. The
## press stamp is float32 while current time is double; its calendar-dependent
## age is a shipped behavior, not a universal half-second gesture timer.
const INPUT_EPOCH_MS := 1219300000000
var _input_clock := 0.0
var _press_clock := 0.0
var _last_moving_poll := 0.0
var _clock_injected := false
var _press_float := PackedFloat32Array([0.0])
var _poll_elapsed := PackedFloat32Array([0.0])
var _last_poll_frame_clock := 0.0

func set_input_clock(clock: float) -> void:
	assert(is_finite(clock), "source input clock must be finite")
	_input_clock = clock
	_clock_injected = true

func input_clock_snapshot() -> Dictionary:
	return {"clock": _input_clock, "press_clock": _press_clock,
		"last_moving_poll": _last_moving_poll, "left_down": _drag_active,
		"direct_active": _drag_direct}

func _read_input_clock() -> float:
	if _clock_injected:
		return _input_clock
	if frame_input_clock.is_valid():
		return frame_input_clock.call()
	return float(int(Time.get_unix_time_from_system() * 1000.0) - INPUT_EPOCH_MS) / 1000.0

func native_local_target(actor_cell: Vector2) -> Vector2:
	var relative := _drag_pointer - get_viewport().get_visible_rect().size * 0.5
	var dx := int(relative.x)
	var dy := int(relative.y)
	return Movement.world_to_cell(Movement.cell_to_world(actor_cell) \
		+ Vector2i(dx + dy, dy - int(float(dx) / 2.0)))

## Input Map actions, defined in project.godot [input] (WASD + arrows). Held as
## StringName literals so the per-frame Input.get_vector does not allocate.
const PAN_LEFT := &"iso_left"
const PAN_RIGHT := &"iso_right"
const PAN_UP := &"iso_up"
const PAN_DOWN := &"iso_down"


func _ready() -> void:
	projection = PROJECTION_ORTHOGONAL
	far = 4000.0
	for action: StringName in [PAN_LEFT, PAN_RIGHT, PAN_UP, PAN_DOWN]:
		if not InputMap.has_action(action):
			push_error("IsoCamera: action '%s' missing from the Input Map "
				% action + "(project.godot [input]). Panning will not work.")
	# A change in whole-game magnification resizes the logical viewport.
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	set_zoom_index(zoom_index)


## Reapply magnification without resetting the player's wheel stop.
func _on_viewport_resized() -> void:
	set_zoom_index(zoom_index)


## Camera panning is visual, not simulation, so it belongs in _process --
## _physics_process would tie it to the fixed tick and judder on other refresh
## rates. (Continuous *gameplay* movement is the case that wants physics.)
func _process(delta: float) -> void:
	# The source stamp keeps running while UI owns the pointer. Only world
	# command dispatch and its periodic poll are suspended by the modal.
	var now := _input_clock + delta if _clock_injected else _read_input_clock()
	var poll_delta := delta if _clock_injected or _last_poll_frame_clock == 0.0 else now - _last_poll_frame_clock
	_last_poll_frame_clock = now
	_input_clock = now
	# Hardware release is observed even behind a UI gate; never resume a
	# stale held gesture or submit a new destination through the overlay.
	var blocked: bool = world_input_blocked.is_valid() and world_input_blocked.call()
	if _drag_active and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_release_pointer(blocked)
	if blocked:
		return
	# The ordinary actor-control surface reserves A for collecting. Keyboard
	# camera panning remains an inspection-mode control, not a second command.
	var dir := Vector2.ZERO if primary_interaction.is_valid() \
		else Input.get_vector(PAN_LEFT, PAN_RIGHT, PAN_DOWN, PAN_UP)
	if dir != Vector2.ZERO:
		_move(dir * pan_speed * delta / zoom_scale())
	_poll_elapsed[0] += poll_delta
	if _poll_elapsed[0] > POINTER_POLL_SECONDS:
		_poll_elapsed[0] = 0.0
		if not _drag_active or not movement_active:
			_last_moving_poll = now
		elif now - _last_moving_poll > MOVING_POLL_SECONDS:
			_steer_pointer()


## Coalesce identical raw requests, not distinct positions in one cell.
var _drag_goal := PathWindow.NO_GOAL
var _drag_active := false
var _drag_pointer := Vector2.ZERO
var _drag_direct := false


## Press and pointer events pick a command by press age. Independent polls
## only refresh moving actors; an idle hold never invents a new destination.
## Release ends direct steering, but must not cancel a short-click destination.
##
## Panning the camera on left-drag, which this did before, was already DEAD in
## normal play and not a behaviour being taken away: main.gd:735 calls
## follow_world every tick, so any drag-pan was overwritten before the
## next frame. It survives on MIDDLE drag, where it is actually reachable --
## the --at=/--sector= inspection modes build no player and so never follow.
func _unhandled_input(e: InputEvent) -> void:
	if world_input_blocked.is_valid() and world_input_blocked.call():
		get_viewport().set_input_as_handled()
		return
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		_move(Vector2(-e.relative.x, e.relative.y) * (size / 1000.0))
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and _drag_active:
		_drag_pointer = e.position
		_input_clock = _read_input_clock()
		_dispatch_pointer()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton:
		if tap_only_emulated and e.device == InputEvent.DEVICE_ID_EMULATION \
				and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_release_pointer(true)
				if not primary_interaction.is_valid() or not primary_interaction.call(e.position):
					_retarget_walk(e.position)
					_drag_goal = PathWindow.NO_GOAL
			get_viewport().set_input_as_handled()
			return
		if not e.pressed:
			if e.button_index == MOUSE_BUTTON_LEFT:
				# Retail resolves the current cursor when it dispatches mouse-up.
				_drag_pointer = e.position
				_release_pointer()
			return
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom_index(zoom_index - 1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom_index(zoom_index + 1)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if primary_interaction.is_valid() and primary_interaction.call(e.position):
				get_viewport().set_input_as_handled()
				return
			_drag_active = true
			_input_clock = _read_input_clock()
			_press_float[0] = _input_clock
			_press_clock = _press_float[0]
			_drag_direct = false
			_drag_pointer = e.position
			_retarget_walk(_drag_pointer)
			get_viewport().set_input_as_handled()
			if _input_clock - _press_clock > DIRECT_PRESS_SECONDS:
				_steer_pointer()


func _retarget_walk(pointer: Vector2) -> void:
	var raw := Movement.cell_to_world(_viewport_cell_position(pointer))
	if raw != _drag_goal:
		_drag_goal = raw
		move_click.emit(Movement.native_cell(raw), raw)


func _dispatch_pointer() -> void:
	if _input_clock - _press_clock > DIRECT_PRESS_SECONDS:
		_steer_pointer()
	else:
		_drag_direct = false
		_retarget_walk(_drag_pointer)


func _steer_pointer() -> void:
	_drag_direct = true
	move_steer.emit(native_steering_heading(
		_drag_pointer, get_viewport().get_visible_rect().size, Vector2.ZERO))

func _release_pointer(suppress_destination: bool = false) -> void:
	if not _drag_active:
		return
	_input_clock = _read_input_clock()
	# Release dispatch runs before clearing native engine bit0x10. A short
	# source age can reissue one ordinary goal, even after direct polling.
	if _input_clock - _press_clock > DIRECT_PRESS_SECONDS:
		steer_released.emit()
	else:
		if _drag_direct:
			steer_released.emit()
		if not suppress_destination:
			_drag_goal = PathWindow.NO_GOAL
			_retarget_walk(_drag_pointer)
	_drag_active = false
	_drag_direct = false
	_drag_goal = PathWindow.NO_GOAL

## EiMove direct helper LGP0x08249872, ENG0x004FB7E0/RUS0x004FBBF0.
## Native x/y world deltas are dx+dy and dy-trunc(dx/2), not inverse-isometric
## unprojection followed by a far-cell AStar request. Native view-pan offsets
## are explicit inputs; the ordinary followed C1 view keeps them zero.
static func native_steering_heading(pointer: Vector2, viewport_size: Vector2,
		view_offset: Vector2) -> Vector2:
	var relative := pointer + view_offset * 2.0 - viewport_size * 0.5
	var dx := int(relative.x)
	var dy := int(relative.y)
	return Vector2(dx + dy, dy - int(float(dx) / 2.0)).normalized()


## Centre the view on a cell coordinate.
func look_at_cell(cell: Vector2) -> void:
	var p := cell_to_world(cell) + VIEW_ORIGIN
	position = Vector3(p.x, p.y, 1000.0)
	_cam_valid = false


## 80D620C stores the native basis projection to float32 before 80D9D7E
## truncates it. Subsequent scroll steps halve the remaining integer delta;
## the last world unit is retained, as in the native settled walk samples.
func follow_world(raw: Vector2i) -> void:
	var h := get_viewport().get_visible_rect().size.y
	if int(h) % 2 != 0:
		push_error("IsoCamera: viewport height %d is odd -- the view centre falls on a half pixel, breaking follow's pixel-grid snap" % int(h))
	# LGP 80D7B70 float32 basis; Godot projects positive Y up.
	var projected := Vector2((raw.x - raw.y) * NATIVE_BASIS_X,
		-(raw.x + raw.y) * NATIVE_BASIS_Y)
	var target := Vector2i(projected)
	var delta := target - _cam_world
	if not _cam_valid or delta.length_squared() > TELEPORT_SNAP_DIST * TELEPORT_SNAP_DIST:
		_cam_world = target
		_cam_valid = true
	else:
		_cam_world += delta / 2
	var shown := _cam_world
	if zoom_scale() < 1.0:
		# LGP 80E0368 rounds the native X and downward Y origin up to even.
		shown += Vector2i(shown.x & 1, -(shown.y & 1))
	position = Vector3(shown.x, shown.y, 1000.0)



static func cell_to_world(cell: Vector2) -> Vector2:
	return Vector2((cell.x - cell.y) * HW, -(cell.x + cell.y) * HH)

static func world_to_cell(w: Vector2) -> Vector2:
	var u := w.x / HW      # x - y
	var v := -w.y / HH     # x + y
	return Vector2((v + u) * 0.5, (v - u) * 0.5)


## Converts a viewport click to the containing world cell. Orthographic camera
## projection is renderer-independent here: the viewport centre maps to the
## camera's XY position, and screen-down maps to decreasing world Y.
func viewport_to_cell(viewport_position: Vector2) -> Vector2i:
	var viewport_size := get_viewport().get_visible_rect().size
	if _cam_valid:
		# 80DFC28/80D624E spill the projection and inverse to float32.
		# Truncate native XY before deriving the cell in 80ED884.
		var point := Vector2i(viewport_position) - Vector2i(viewport_size) / 2
		var zoom := 1.0 / zoom_scale()
		var projected := Vector2(position.x + point.x * zoom, -position.y + point.y * zoom)
		var native := Vector2((projected.x * NATIVE_BASIS_Y + projected.y * NATIVE_BASIS_X) * NATIVE_INV_DET,
			(projected.y * NATIVE_BASIS_X - projected.x * NATIVE_BASIS_Y) * NATIVE_INV_DET)
		return Movement.native_cell(Vector2i(native))
	var world := viewport_to_world(viewport_position, viewport_size,
		Vector2(position.x, position.y), size)
	var cell := world_to_cell(world)
	return Vector2i(floori(cell.x), floori(cell.y))

func _viewport_cell_position(viewport_position: Vector2) -> Vector2:
	var viewport_size := get_viewport().get_visible_rect().size
	return world_to_cell(viewport_to_world(viewport_position, viewport_size,
		Vector2(position.x, position.y), size))


## Pure form used by the deterministic click-equivalent check as well as the
## node method above. `camera_world` is the camera XY position and `camera_size`
## is the orthographic world height visible in the viewport.
static func viewport_to_world(viewport_position: Vector2, viewport_size: Vector2,
		camera_world: Vector2, camera_size: float) -> Vector2:
	var scale := camera_size / viewport_size.y if viewport_size.y > 0.0 else 1.0
	var centre := viewport_size * 0.5
	return camera_world + Vector2(
		(viewport_position.x - centre.x) * scale,
		-(viewport_position.y - centre.y) * scale)


## Cell-space bounding box of what the viewport currently covers, grown by
## `margin` cells. The iso projection turns the screen rectangle into a diamond
## in cell space, so this is the diamond's AABB -- deliberately generous.
func visible_cells(margin: float = 0.0) -> Rect2:
	var half_y := size * 0.5
	var half_x := half_y * _aspect()
	var c := Vector2(position.x, position.y)
	var box := Rect2()
	for i in 4:
		var corner := c + Vector2(half_x if i & 1 else -half_x, half_y if i & 2 else -half_y)
		var cell := world_to_cell(corner)
		if i == 0:
			box = Rect2(cell, Vector2.ZERO)
		else:
			box = box.expand(cell)
	return box.grow(margin)


func _aspect() -> float:
	var vp := get_viewport().get_visible_rect().size
	return vp.x / vp.y if vp.y > 0.0 else 1.0


func _move(screen_delta: Vector2) -> void:
	var p := Vector2(position.x, position.y) + screen_delta
	# Clamp in cell space, not screen space: the world is a diamond on screen.
	var cell := world_to_cell(p).clamp(Vector2.ZERO, cell_limit)
	var w := cell_to_world(cell)
	position = Vector3(w.x, w.y, position.z)


## Keep the retail vertical framing at every resolution. Widescreen adds
## horizontal coverage; the separate whole-game magnification still zooms in.
func set_zoom_index(i: int) -> void:
	zoom_index = clampi(i, 0, ZOOM_SCALES.size() - 1)
	var window := get_viewport() as Window
	var magnification := window.content_scale_factor if window != null else 1.0
	size = RETAIL_VIEW_HEIGHT / (zoom_scale() * magnification)


func zoom_scale() -> float:
	return ZOOM_SCALES[zoom_index]
