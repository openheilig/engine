extends CanvasLayer
## Android action shortcuts. Main owns mounting, visibility, and the commands.

signal action_requested(action: StringName)

const ACTIONS: Dictionary[StringName, String] = {
	&"pause": "Pause", &"map": "Map", &"inventory": "Inventory",
	&"collect": "Collect", &"heal": "Heal", &"art": "Cast art",
}
const BUTTONS_PER_SIDE := 3
const TARGET_DP := 48.0
const GAP_DP := 8.0
# The highest potion slot starts 27 reference pixels above Hud.TASKBAR.
const POTION_OVERHANG := 27.0

var _buttons: Array[Button] = []
var _portrait := Rect2()
var _map := Rect2()
var _bank := Rect2()
var _columns: Array[Rect2] = []
var _can_collect := false


func set_compact_geometry(portrait: Rect2, map: Rect2, bank: Rect2, columns: Array[Rect2] = []) -> void:
	_portrait = portrait
	_map = map
	_bank = bank
	_columns = columns
	_buttons[1].flat = bank.has_area()
	_buttons[1].text = "" if bank.has_area() else "Map"
	_buttons[1].accessibility_name = "Map"
	if not bank.has_area():
		_buttons[4].text = "Heal"
		_buttons[5].text = "Cast art"
		_buttons[4].disabled = false
		_buttons[5].disabled = false
	_relayout()


func set_compact_status(collect_available: bool, potions: int, art_ready: bool) -> void:
	if not _bank.has_area():
		return
	var heal := "Heal · %d" % potions
	var art := "Cast art" if art_ready else "Art charging"
	var changed := _can_collect != collect_available or _buttons[4].text != heal or _buttons[5].text != art
	_can_collect = collect_available
	_buttons[4].text = heal
	_buttons[4].disabled = potions == 0
	_buttons[5].text = art
	_buttons[5].disabled = not art_ready
	if changed:
		_relayout()


func _layout_compact(safe: Rect2, target: Vector2, gap: Vector2) -> void:
	var pause := Rect2(Vector2(_portrait.end.x + gap.x, safe.position.y), target)
	var left := _compact_shortcuts(safe, target, gap, false)
	var right := _compact_shortcuts(safe, target, gap, true)
	var up := Vector2(0, target.y + gap.y)
	var bounds: Array[Rect2] = [pause, _map, Rect2(left, target),
		Rect2(left - up, target), Rect2(right - up, target), Rect2(right, target)]
	for i in _buttons.size():
		var button := _buttons[i]
		var rect := bounds[i]
		button.visible = rect.has_area() and (i == 1 or safe.encloses(rect)) \
			and (i != 3 or _can_collect)
		if button.visible:
			button.position = rect.position
			button.size = rect.size
	_buttons[1].modulate.a = 0.0
	if _buttons[1].visible:
		_buttons[1].mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


## Keep the large touch shortcuts immediately inside the icon columns.
## On narrow safe areas, stack them above the HUD instead of crossing its center.
func _compact_shortcuts(safe: Rect2, target: Vector2, gap: Vector2, right: bool) -> Vector2:
	var x := safe.end.x - target.x if right else safe.position.x
	var column := _columns[int(right)] if not _columns.is_empty() else Rect2()
	if column.has_area():
		var inset := minf(x, column.position.x - target.x - gap.x) if right \
			else maxf(x, column.end.x + gap.x)
		var fits_half := inset >= safe.get_center().x if right else inset + target.x <= safe.get_center().x
		if fits_half:
			x = inset
	var bottom := safe.end.y
	for obstacle: Rect2 in [column, _bank]:
		if obstacle.has_area() and x + target.x + gap.x > obstacle.position.x and x - gap.x < obstacle.end.x:
			bottom = minf(bottom, obstacle.position.y - gap.y)
	return Vector2(x, bottom - target.y)


func _init() -> void:
	layer = 2 # Above the taskbar (1), below modal panels.
	for action: StringName in ACTIONS:
		var button := Button.new()
		button.name = action
		button.text = ACTIONS[action]
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		button.pressed.connect(func() -> void: action_requested.emit(action))
		add_child(button)
		_buttons.append(button)


func configure(chrome: RetailChrome) -> void:
	if chrome != null and chrome.ok:
		for button: Button in _buttons:
			chrome.style_button(button)
	if is_node_ready():
		_relayout()


func _ready() -> void:
	get_viewport().size_changed.connect(_relayout)
	_relayout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready():
		_relayout.call_deferred()


func _relayout() -> void:
	var viewport := get_viewport()
	_layout(viewport.get_visible_rect(), DisplayServer.get_display_safe_area(),
		viewport.get_screen_transform(), DisplayServer.screen_get_dpi(),
		get_window().content_scale_factor)


func _layout(view: Rect2, safe_pixels: Rect2i, to_screen: Transform2D, dpi: int,
		hud_magnification: float) -> void:
	if not view.has_area() or is_zero_approx(to_screen.determinant()):
		return
	var safe := view
	if safe_pixels.has_area():
		safe = view.intersection(to_screen.affine_inverse() * Rect2(safe_pixels))

	var px_per_dp := float(dpi) / 160.0 if dpi > 0 else 1.0
	var dp := Vector2(px_per_dp / to_screen.x.length(), px_per_dp / to_screen.y.length())
	var gap := (dp * GAP_DP).ceil()
	safe = safe.grow_individual(-gap.x, -gap.y, -gap.x, -gap.y)
	var minimum := Vector2.ZERO
	for button: Button in _buttons:
		minimum = minimum.max(button.get_combined_minimum_size())
	var target := (dp * TARGET_DP).ceil().max(minimum)
	if _bank.has_area():
		_layout_compact(safe, target, gap)
		return
	_buttons[1].modulate.a = 1.0
	var width := minf(target.x, floorf((safe.size.x - gap.x) * 0.5))
	var left := safe.position.x
	var right := safe.end.x - width
	var bottom := safe.end.y

	# Match the retail HUD's bottom-centred reference scale, not the safe area's centre.
	var hud_scale := RetailChrome.reference_canvas(view.size).get_scale().x * hud_magnification
	var hud_half_width := Hud.TASKBAR.size.x * hud_scale * 0.5
	var center := view.get_center().x
	if left + width + gap.x > center - hud_half_width or right - gap.x < center + hud_half_width:
		bottom = minf(bottom, view.end.y - (Hud.TASKBAR.size.y + POTION_OVERHANG) * hud_scale - gap.y)

	# Shrink only if the safe area cannot fit 48dp, and never clip the labels.
	var height := minf(target.y, floorf((bottom - safe.position.y - 2.0 * gap.y) / BUTTONS_PER_SIDE))
	var fits := width >= minimum.x and height >= minimum.y
	for i in _buttons.size():
		var button := _buttons[i]
		button.visible = fits
		if fits:
			button.size = Vector2(width, height)
			button.position = Vector2(left if i < BUTTONS_PER_SIDE else right,
				bottom - height - (BUTTONS_PER_SIDE - 1 - i % BUTTONS_PER_SIDE) * (height + gap.y))
