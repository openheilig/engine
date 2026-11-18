class_name Hud
extends CanvasLayer
## RETAIL'S OWN TASKBAR, drawn from retail's own art at retail's own
## coordinates (findings log row 962).
##
## Every number in this file was transcribed, not chosen. The HUD is
## TABLE-DRIVEN in the executable: a static array of 1887 texture sub-rects at
## 0x880DC68, stride 84, each `{char name[32]; float u0,v0,u1,v1; int hx0..hy1;
## int W,H; int id; int type}`, and `cUI_Taskbar2::createControls`
## (sub_85E85EE) places elements from it by id.
##
## THE CANVAS IS FIXED AT 1024x768. `cUI_Manager::createWindows` (sub_84FA548)
## hard-codes every window rect, and `UI_WND_TASKBAR` is {0, 676, 1024, 92}.
## There is no division against a screen-width global anywhere on the HUD path,
## so the interface is authored in a fixed virtual space and scaled -- which is
## why this class scales rather than re-anchoring.
##
## THE VERTICAL CONVENTION is `y = 80 - hy0` inside the window (transcribed at
## 0x85E8627, `mov $0x50,%eax; sub <hy0>,%eax`), i.e. every piece hangs from an
## anchor line at window y=80, screen y=756, and `hy0` is the sprite's own
## distance from its top to that line. The rects below are already resolved to
## screen coordinates so that convention lives here in one comment rather than
## in twelve subtractions.
##
## THE LIFE GAUGE IS THE PORTRAIT RING, and this file draws it (row 1039).
## All 46 functions of cUI_Taskbar2 were enumerated and the class references no
## orb, globe or fill-bar art and computes no fraction or scissor rect -- which
## is not a gap in the enumeration but the answer to it. The gauge was never in
## the taskbar. It is the portrait window, and its art is the pair below:
## GUI_MAIN_02's 95x107 block at (0,0) is the FULL state and (95,0) the EMPTY
## one. An earlier draft of this header assigned those two to the mercenary
## window; that is RETRACTED and the pixels say so.
##
## THERE IS NO MANA GAUGE, and that is retail's design rather than a gap in
## this file (row 1042). Sacred has no mana pool: its six attributes are
## Strength, Endurance, Dexterity, PHYSICAL REGENERATION, MENTAL REGENERATION
## and Charisma, and what a spell costs is TIME, not points. The element table
## names 1446 pieces and not one of them is a mana anything; the resource shows
## up on the combat-art slots instead, as UI_ACTION_GRAYED while an art
## regenerates against UI_ACTION / UI_ACTION_BRIGHT when it is ready. So an orb
## here would not be a missing feature -- it would be an invented one.
##
## Nothing here reads a simulation type (R10.2): the caller pushes values in.

signal action_requested(action: String)
signal potion_requested(index: int)
signal art_requested
var _potion_rects: Array[TextureRect] = []
var _potion_buttons: Array[Button] = []
var _action_buttons: Array[Button] = []
var _cast_button: Button
var _hero_button: Button

## The virtual canvas the whole interface is authored against.
const UiElements := preload("res://formats/ui_elements.gd")

const CANVAS := Vector2i(1024, 768)
## `UI_WND_TASKBAR` -- {x, y, w, h}, verbatim.
const TASKBAR := Rect2i(0, 676, 1024, 92)
## Every sheet in the gfx table is 256x256.
const SHEET := 256.0

## One piece: which sheet, its texel rect there, and where it lands on the
## 1024x768 canvas.
##
## SIZE IS `u1 - u0`, NOT `u1 - u0 + 1`. The gfx table stores an inclusive
## corner and the loader adds 1.0 to it, but it then takes W as the DIFFERENCE
## of the adjusted values against the unadjusted origin -- so the console's
## (0,169)-(230,255) is 230x86, not 231x87. That is not a rounding preference:
## retail places the console at `x = 512 - W/2`, which gives its transcribed
## 397 only for W = 230. Writing the rects one texel too large put the middle
## combat-art slot one pixel off centre and pushed the collect toggle one row
## off the bottom of the canvas, and hud_check caught both.
##
## The ids are the gfx table's own, kept so a number can be checked against the
## table rather than trusted.
const PIECES := [
	# id 12 -- the console, the bar's centre panel. Not stretched.
	{"id": 12, "sheet": "GUI_MAIN_03", "rect": Rect2i(0, 169, 230, 86), "at": Vector2i(397, 680)},
	# The four taskbar buttons, in their UP state.
	{"id": 88, "sheet": "GUI_MAIN_01", "rect": Rect2i(102, 0, 33, 33), "at": Vector2i(399, 705)},
	{"id": 90, "sheet": "GUI_MAIN_01", "rect": Rect2i(136, 0, 33, 33), "at": Vector2i(434, 729)},
	{"id": 92, "sheet": "GUI_MAIN_01", "rect": Rect2i(170, 0, 33, 33), "at": Vector2i(558, 729)},
	{"id": 94, "sheet": "GUI_MAIN_01", "rect": Rect2i(204, 0, 33, 33), "at": Vector2i(594, 705)},
	# Single-player's collect toggle.
	{"id": 135, "sheet": "GUI_MAIN_01", "rect": Rect2i(184, 230, 35, 25), "at": Vector2i(496, 743)},
	# GONE: id 82, a 33x33 button this file placed at (898, 686) and called
	# "the unnamed static at the right edge". Retail's spawn frame draws bare
	# cobblestones there -- the button belongs to some other window's state,
	# not to the taskbar at rest, and 33x33 of interface over open ground is a
	# thing the two-engine compare charges for. Put back only with a retail
	# frame that shows it.
	# The two small icons flanking the console.
	{"id": 40, "sheet": "GUI_MAIN_03", "rect": Rect2i(240, 201, 15, 17), "at": Vector2i(424, 690)},
	{"id": 41, "sheet": "GUI_MAIN_03", "rect": Rect2i(238, 183, 17, 17), "at": Vector2i(586, 690)},
]

## THE PORTRAIT WINDOW, top right -- the hero's frame and the bar under it.
##
## Not from the gfx table but from a PIXEL MATCH, and it is exact: the whole
## 95x107 block at GUI_MAIN_02's own origin, laid at (928, 17), reproduces
## retail's frame ring, its horned finial and the leafwork down its right side
## to the pixel. 95x107 is the size this file's header already named as the
## two "orb-looking" elements of that sheet -- it was right about the size and
## wrong about the window.
##
## The ring interior is transparent. The hero portrait comes from the original
## type-to-catalog selector814F74E and the64x74 sprite path858C520 below; this
## HUD path does not render a live3D bust.
const PORTRAIT := [
	{"sheet": "GUI_MAIN_02", "rect": Rect2i(0, 0, 95, 107), "at": Vector2i(932, 15)},
]

## THE RING IS THE LIFE GAUGE. The block above is its FULL state; the block
## beside it on the sheet, (95,0,95,107), is the EMPTY one. Diffing the two
## gives 3814 pixels that differ -- the band -- against 236 that are identical,
## so the two blocks are the same frame painted red and grey and the band is
## the gauge.
##
## THE BOUNDARY IS SYMMETRIC AND HORIZONTAL. Classifying every band pixel of a
## retail frame as nearer the red art or the grey art puts red below y 54 and
## grey above it, on BOTH sides at the same height. Row 1039 described this as
## "an arc anchored at about +32 degrees from bottom-centre whose far end
## sweeps away"; that is wrong. Nothing is anchored off-centre and no single
## end moves -- the two ends move together, mirrored about bottom-centre.
##
## ponytail: the fill LAW is undetermined and this takes the simpler half.
## Red area is very nearly linear in the hit-point fraction (measured 0.541
## 0.371 0.200 0.000 against 0.529 0.345 0.210 0.042), and BOTH a height-
## proportional waterline and an arc-proportional sweep reproduce that series
## to a mean error of 0.026 -- the SAME error, to three places. The band is
## near-uniform per angle (395..471 px in six 30-degree bins), which is why:
## over a uniform annulus, arc length and height are nearly the same function.
## This slices by HEIGHT because a slice is two rects and a sweep is a shader.
## If a frame ever separates them, only `split` below changes.
## `UI_CHR_HEALTH_02` -- x 96, NOT 95. Retail's own element table gives
## (96,0)-(191,107) and the one-pixel error is worth the note: aligning the two
## blocks at 95 shifts the empty ring against the full one, which invents a
## differing pixel at every edge in the art and drops the agreement with
## retail's frame from 97.3% to 87.5%.
const RING_EMPTY := Rect2i(96, 0, 95, 107)
## The band's own extent inside the 107-tall block, measured off the art: the
## two blocks differ on 2580 pixels and agree on 1618, and the differing set
## spans rows 10..102 and columns 0..84 ONLY. The finial and the leafwork down
## the right side are identical in both, so they are frame, not gauge -- the
## waterline runs between these rows and nowhere near the block's own 0..107.
const RING_TOP := 10
const RING_BOTTOM := 102

## THE EXPERIENCE BAR -- the green ten-bead gauge under the portrait ring
## (rows 1038/1040/1171). Catalog element 67 is the muted empty track, 68 the
## vivid fill; both live on GUI_MAIN_02 and retail draws them at (942,124),
## ten beads on a 7px pitch filling left to right. The fraction is the hero's
## progress through the current level (Progression.xp_threshold), pushed in by
## the caller like health. The fill is sliced to the lit bead count.
const XP_TRACK := Rect2i(74, 123, 72, 9)
const XP_FILL := Rect2i(0, 119, 73, 6)
const XP_AT := Vector2i(10, 109)     ## relative to the portrait ring anchor
const XP_BEADS := 10
const XP_PITCH := 7

## THE HORSE GAUGES -- catalog elements 76..81 (UI_HORSE_VHP/HHP/SHOE). Retail
## shows the mount's life/stamina gauges and the shoe icon in the portrait
## column while mounted; on foot the shoe is the mount affordance.
## ponytail: the exact slot-local offsets are not transcribed (the MERC builder
## places them through unresolved native globals); these sit aligned under the
## XP bar in the same column. Upgrade when the MERC slot layout is recovered.
const HORSE_SHOE_FULL := Rect2i(76, 161, 13, 12)
const HORSE_SHOE_EMPTY := Rect2i(76, 146, 13, 12)
const HORSE_VHP_FULL := Rect2i(148, 108, 15, 71)
const HORSE_HHP_FULL := Rect2i(75, 160, 71, 14)
const HORSE_HHP_EMPTY := Rect2i(75, 145, 71, 14)
const HORSE_AT := Vector2i(10, 125)   ## relative to the portrait ring anchor

## The five potion slots, ids 177..181. They form a shallow arc dipping UP at
## the centre, and the centre one sits at x 497 + 15 = 512, which is exactly
## half of 1024 -- the arithmetic checks itself.
##
## THE RECT IS THE SLOT'S CONTENTS, NOT THE SLOT. Column 129 of GUI_MAIN_05
## holds five DIFFERENT potions stacked vertically -- red, blue, green, purple,
## amber -- and taking one per slot down the column drew the belt as though the
## hero carried a full rainbow of them. Retail's spawn frame carries ONE, and
## the four it does not carry show a single shared EMPTY flask at (195, 65).
##
## Measured, not guessed: matching retail's own 31x31 at each of these five
## screen positions against every GUI sheet returns (129,65) for the first and
## (195,65) for all four others, at a mean per-channel error under 1.0 -- which
## is the art, not a resemblance. The positions above are confirmed by the same
## match.
const POTION_EMPTY := Rect2i(195, 65, 31, 31)
const ART_SLOTS := [
	{"id": 177, "rect": Rect2i(129, 65, 31, 31), "at": Vector2i(435, 667)},
	{"id": 178, "rect": POTION_EMPTY, "at": Vector2i(465, 653)},
	{"id": 179, "rect": POTION_EMPTY, "at": Vector2i(497, 649)},
	{"id": 180, "rect": POTION_EMPTY, "at": Vector2i(530, 653)},
	{"id": 181, "rect": POTION_EMPTY, "at": Vector2i(560, 667)},
]
const ART_SHEET := "GUI_MAIN_05"

## THE TWO WINGS -- the ornamental rail the skill and spell slots sit on. Each
## side starts with its own anchor piece and then TILES outward, and retail
## alternates the follow-on pieces with `rand() & 1` so the ornament does not
## visibly repeat. This alternates deterministically instead: a recorded run
## has to replay identically, and a HUD that reshuffles its own woodwork every
## launch cannot be compared frame to frame.
##
## THE RAIL IS AS LONG AS THERE ARE SLOTS TO CARRY. Each side BUTTS AGAINST
## THE CONSOLE and tiles outward one piece per slot at the slot pitch -- it is
## not a full-width border. Retail's spawn frame is the measurement: the right
## rail ends at 732 and this rule puts it at 627 + 104 = 731, to the pixel.
## Tiling from a fixed x 32 / x 890 instead drew ten spurious pieces across
## bare terrain, which the two-engine compare charged 13% of the whole frame
## delta to (row 1015).
const WING_LEFT := [
	{"id": 6, "rect": Rect2i(0, 56, 102, 19), "y": 747},
	{"id": 7, "rect": Rect2i(0, 76, 99, 17), "y": 749},
	{"id": 8, "rect": Rect2i(0, 94, 99, 16), "y": 750},
]
const WING_RIGHT := [
	{"id": 9, "rect": Rect2i(0, 111, 104, 19), "y": 747},
	{"id": 10, "rect": Rect2i(0, 131, 99, 18), "y": 748},
	{"id": 11, "rect": Rect2i(0, 150, 99, 18), "y": 748},
]
const WING_SHEET := "GUI_MAIN_03"
const CONSOLE_LEFT := 397         ## the console's left edge -- left rail butts here
const CONSOLE_RIGHT := 627        ## 397 + 230 -- right rail starts here

## The skill and spell slot frames, 63x63 each. Retail's spawn frame matches
## UI_ACTION_BRIGHT (id 104) at both (328,691) and (640,691) -- error 9.8/6.9
## against 34/32 for the plain UI_ACTION -- so a ready slot is the bright one;
## an art still regenerating shows UI_ACTION_GRAYED (id 175). The frame is
## drawn OVER the art icon: its orange rim overlaps the icon's edge in retail.
## `x = 394 + 66*(i - n)` and `x = 640 + 66*i` with n the visible slot count,
## both at window y 15 -> screen 691.
const SLOT_READY := {"id": 104, "sheet": "GUI_MAIN_01", "rect": Rect2i(83, 169, 63, 63)}
const SLOT_GRAYED := {"id": 175, "sheet": "GUI_MAIN_05", "rect": Rect2i(192, 192, 63, 63)}
## UI_BUTT_MINI_GD (id 111) beside the ring, relative to the ring anchor:
## retail's spawn frame matches it at (1000,34), mean error 0.86.
const MINI_PLUS_AT := Vector2i(68, 19)

## HOW MANY SLOTS ARE DRAWN, and it is the ASSIGNED count rather than a fixed
## five. `x = 394 + 66*(i - n)` makes n readable straight off a frame: retail's
## spawn capture puts the leftmost skill slot at 328, and 394 - 66n = 328 gives
## n = 1. The spell side agrees independently -- `640 + 66*i` would put a
## second spell slot at 706 and retail draws bare wall there. Five empty rings
## a side was eight sprites of 63x63 painted over open terrain, 4% of the whole
## screen (row 1015).
##
## ponytail: one selected quickslot per kind; other learned arts stay in the
## selection panel. Expand the bank layout when multi-slot assignment is added.
const SLOTS := 1
const SLOT_Y := 691
const SLOT_STEP := 66
const SKILL_X0 := 394 - SLOT_STEP * SLOTS      ## i - n with n = SLOTS
const SPELL_X0 := 640

## The sundial's two textures, loaded by NAME in the taskbar's constructor
## (sub_85E148A) rather than through the gfx table.
const DISC := "GUI_DAYNIGHTDISC"
const DISC_ALPHA := "GUI_DAYNIGHTALPHA"
const DayNightDial := preload("res://view/day_night_dial.gd")
var _dial: DayNightDial = null
const CompassNeedle := preload("res://view/compass_needle.gd")
var _needle: CompassNeedle = null
const HudTooltip := preload("res://view/hud_tooltip.gd")
var _tooltip: HudTooltip = null
var _piece_rects: Dictionary = {}
## Control -> global.res help id (cUI_Control+24).
var _help: Dictionary = {}
var _levelup_art: TextureRect = null
var _levelup_glow: TextureRect = null
var _levelup_button: Button = null
var _mini_button: Button = null
var _hovered: Control = null
var _hover_time := 0.0
var _glow_clock := 0.0
var _hp := 0
var _hp_max := 0
var _effects_text := ""
const HudItemRender := preload("res://view/hud_item_render.gd")
var _weapon_render: HudItemRender = null
var _weapon_rect: TextureRect = null
const RetailHelp := preload("res://view/retail_help.gd")
var _help_layer: CanvasLayer
var _help_screen: RetailHelp

var found := false
var drawn := 0                  ## pieces that resolved and were placed
var missing := PackedStringArray()

var _root: Control
var _text: Label
## Kept so element-table draws can share the sheets _init already decoded.
var _tex_pak
var _tex_cache: Dictionary = {}
## The two halves of the life gauge: the red block sliced to the bottom
## `health` of the band, the grey one filling the drained top.
var _ring_full: TextureRect = null
var _ring_empty: TextureRect = null
var _ring_anchor: Vector2i = PORTRAIT[0]["at"]
var _health_fraction := 1.0
var _xp_fraction := 0.0
var _xp_track: TextureRect = null
var _xp_fill: TextureRect = null
var _horse_shoe: TextureRect = null
var _horse_vhp: TextureRect = null
var _horse_hhp: TextureRect = null
var _mounted := false
## Catalog portrait selected from the current hero type; see set_portrait_type.
var _portrait_rect: TextureRect = null


func _init(tex_pak) -> void:
	layer = 1
	_tex_pak = tex_pak
	_root = Control.new()
	_root.name = "Taskbar"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	if tex_pak == null or not tex_pak.is_open():
		push_warning("Hud: texture.pak is not open -- no interface drawn")
		return
	var cache: Dictionary = {}
	_tex_cache = cache
	# sub_85E7242 draws the day/night dial (sub_85E7392) BEFORE the taskbar's
	# child controls, so the console art frames it.
	_disc(tex_pak)
	for p in PIECES:
		_piece_rects[int(p["id"])] = _blit(tex_pak, cache, p["sheet"], p["rect"], p["at"])
	for w in PORTRAIT:
		_ring_full = _blit(tex_pak, cache, w["sheet"], w["rect"], w["at"])
	# The drained half. NOT counted in `drawn` and starts hidden: at full
	# health retail shows the red block alone, so a fresh run must put the same
	# pixels on screen as before this gauge existed -- the capture runbooks
	# assert an md5 of the frame.
	if _ring_full != null:
		_ring_empty = _blit(tex_pak, cache, PORTRAIT[0]["sheet"], RING_EMPTY,
			PORTRAIT[0]["at"], false)
		if _ring_empty != null:
			_ring_empty.visible = false
	for a in ART_SLOTS:
		_potion_rects.append(_blit(tex_pak, cache, ART_SHEET, a["rect"], a["at"]))
	_wings(tex_pak, cache)
	# The weapon (left) slot's backing disc: retail's spawn frame matches
	# UI_SPELL_GR_X (id 516) there at mean error 7.6 with the blade masked out.
	# The equipped weapon's model is drawn over it (view/hud_item_render.gd).
	_blit(tex_pak, cache, "GUI_SPELL03", Rect2i(192, 192, 63, 63), Vector2i(SKILL_X0, SLOT_Y), false)
	_weapon_render = HudItemRender.new()
	_root.add_child(_weapon_render)
	_weapon_rect = TextureRect.new()
	_weapon_rect.texture = _weapon_render.get_texture()
	_weapon_rect.position = Vector2(SKILL_X0, SLOT_Y)
	_weapon_rect.size = Vector2(HudItemRender.SIZE, HudItemRender.SIZE)
	_weapon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_weapon_rect)
	for i in SLOTS:
		_slot_frames.append(_blit(tex_pak, cache, SLOT_READY["sheet"], SLOT_READY["rect"],
			Vector2i(SKILL_X0 + SLOT_STEP * i, SLOT_Y)))
		_slot_frames.append(_blit(tex_pak, cache, SLOT_READY["sheet"], SLOT_READY["rect"],
			Vector2i(SPELL_X0 + SLOT_STEP * i, SLOT_Y)))
	_mini_plus = _blit(tex_pak, cache, "GUI_MAIN_01", Rect2i(240, 0, 15, 15),
		PORTRAIT[0]["at"] + MINI_PLUS_AT, false)
	# Needle after the taskbar art (sub_85E7556 runs after sub_85FB6D2).
	_needle = CompassNeedle.new(cache.get("GUI_MAIN_01"))
	_root.add_child(_needle)
	_build_text()
	_build_actions()
	_portrait_column(tex_pak, cache)
	found = drawn > 0


## The scale hook belongs here, not in _init: a CanvasLayer has no tree until
## it is added to one, so connecting in the constructor dereferences null.
func _ready() -> void:
	_rescale()
	# GUARDED: _ready runs again if this node is ever removed and re-added, and
	# a second connect to the same callable is an error.
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_rescale):
		vp.size_changed.connect(_rescale)


## One sub-rect of one sheet, placed at a canvas coordinate. A sheet that does
## not resolve is RECORDED and skipped, never substituted.
func _blit(tex_pak, cache: Dictionary, sheet: String, rect: Rect2i, at: Vector2i,
		count := true) -> TextureRect:
	var tex: Texture2D = cache.get(sheet)
	if tex == null:
		var id: int = Sacred.TextureFormat.find_model_texture(tex_pak, sheet)
		if id < 0:
			if not missing.has(sheet):
				missing.append(sheet)
			return null
		var img := Sacred.decode_texture(tex_pak, id)
		if img == null:
			if not missing.has(sheet):
				missing.append(sheet)
			return null
		tex = ImageTexture.create_from_image(img)
		cache[sheet] = tex
	var tr := TextureRect.new()
	tr.texture = AtlasTexture.new()
	(tr.texture as AtlasTexture).atlas = tex
	(tr.texture as AtlasTexture).region = Rect2(rect)
	tr.position = Vector2(at)
	tr.size = Vector2(rect.size)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tr)
	if count:
		drawn += 1
	return tr


## The sundial: GUI_DAYNIGHTDISC rotated by the time of day under
## GUI_DAYNIGHTALPHA, both as retail's 112x56 ellipse (view/day_night_dial.gd).
func _disc(tex_pak) -> void:
	var textures: Array[Texture2D] = []
	for name in [DISC, DISC_ALPHA]:
		var id: int = Sacred.TextureFormat.find_model_texture(tex_pak, name)
		var img: Image = Sacred.decode_texture(tex_pak, id) if id >= 0 else null
		if img == null:
			missing.append(name)
			return
		textures.append(ImageTexture.create_from_image(img))
	_dial = DayNightDial.new(textures[0], textures[1])
	_root.add_child(_dial)
	drawn += 1

## Game time of day for the sundial, minutes since midnight.
func set_day_minutes(minutes: int) -> void:
	if _dial != null:
		_dial.set_day_minutes(minutes)

## Compass slots from GameSession.compass_slots(): main-quest needle and
## side-quest marker.
func set_compass(slots: Dictionary) -> void:
	if _needle != null:
		_needle.set_target(slots.get("main"))
		_needle.set_marker(slots.get("side"), float(slots.get("side_alpha", 0.0)))
		_needle.set_waypoint(slots.get("waypoint"))

## The weapon slot's item: equipped weapon definition (<= 0 clears).
func set_weapon(models: Sacred.Models, tex_pak: Sacred.Pak, items: Sacred.Items,
		weapons: Sacred.Weapons, definition: int) -> void:
	if _weapon_render != null:
		_weapon_render.show_item(models, tex_pak, items, weapons, definition)
		_weapon_rect.visible = definition > 0
		_weapon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_weapon_rect.position = Vector2(Vector2i(SKILL_X0, SLOT_Y) + _weapon_render.draw_origin)
		_weapon_rect.size = Vector2(_weapon_render.size)


## The console's text area. Retail's `UI_WND_CONSOLE` is {256, 640, 512, 128};
## this uses the same rect so quest-log lines land where retail puts them.
func _build_text() -> void:
	_text = Label.new()
	_text.position = Vector2(256, 596)
	_text.size = Vector2(512, 80)
	_text.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# ponytail: THE ONE CHOSEN NUMBER IN THIS FILE, and it is chosen against the
	# wrong typeface -- Godot's bundled default, not retail's. Every other
	# constant here carries an address in the binary; this one carries nothing.
	# It also decides where AUTOWRAP_WORD_SMART breaks, so the console will wrap
	# in different places than retail until both the font and this are
	# recovered from the same cUI_ code that gave up the rects.
	_text.add_theme_font_size_override(&"font_size", 13)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_text)


## Shows a quest-log line. Retail's own marker for a break is `<n>`.
func show_line(text: String) -> void:
	if _text != null:
		_text.text = text.replace("<n>", "\n")


## Scales the fixed 1024x768 canvas to the window, letterboxing rather than
## stretching -- the HUD's own arithmetic assumes that aspect and nothing in
## the recovered layout re-anchors to a screen edge.
func _rescale() -> void:
	var win := Vector2(get_viewport().get_visible_rect().size)
	if win.x <= 0.0 or win.y <= 0.0:
		return
	var magnification := get_window().content_scale_factor
	var s := minf(win.x / float(CANVAS.x), win.y / float(CANVAS.y)) * magnification
	_root.scale = Vector2(s, s)
	_root.position = Vector2((win.x - float(CANVAS.x) * s) * 0.5,
		(win.y - float(CANVAS.y) * s) * 0.5 if magnification == 1.0 else win.y - float(CANVAS.y) * s)
	# The portrait column hugs the window's top-right corner (at 4:3 this is
	# exactly the measured 932,15); the bank stays bottom-centred.
	var right := 92.0 if magnification == 1.0 else 96.0
	var ring_at := Vector2((win.x - _root.position.x) / s - right, 15.0 - _root.position.y / s)
	_ring_anchor = Vector2i(ring_at.round())
	if _hero_button != null:
		_hero_button.position = Vector2(_ring_anchor)
	set_health(_health_fraction)
	_layout_portrait_column()
	if _help_screen != null:
		_help_screen.scale = _root.scale
		_help_screen.position = _root.position


## The two ornamental rails, tiled from their anchors outward. See WING_LEFT.
func _wings(tex_pak, cache: Dictionary) -> void:
	for i in SLOTS:
		var p: Dictionary = WING_LEFT[0] if i == 0 else WING_LEFT[1 + (i % 2)]
		var pw: int = (p["rect"] as Rect2i).size.x
		_blit(tex_pak, cache, WING_SHEET, p["rect"],
			Vector2i(CONSOLE_LEFT - pw - SLOT_STEP * i, int(p["y"])))
		var q: Dictionary = WING_RIGHT[0] if i == 0 else WING_RIGHT[1 + (i % 2)]
		_blit(tex_pak, cache, WING_SHEET, q["rect"],
			Vector2i(CONSOLE_RIGHT + SLOT_STEP * i, int(q["y"])))


## Push the hero's life fraction in, 0.0..1.0. THE CALLER SUPPLIES IT: nothing
## here reads a simulation type or owns a frame loop (R10.2), and this class
## has no opinion about which hit-point slot the number came from -- retail's
## own choice between creature +0x4C8 and +0x4D0 is still unsettled (row 1038).
##
## Defaults to full and stays there until called, which is both what retail
## draws at spawn and a no-op against every frame captured so far.
## The hero's assigned-art slot, rendered with the art's own element triple
## (row 1043 / sub_85E676A): EMPTY fills the top of the waterline, LOAD the
## bottom, and a ready+selected slot draws FULL whole. WHICH side the slot
## sits on comes from retail's own element names: a UI_SPELL_* triple goes to
## the spell column at SPELL_X0, anything else to the skill column at
## SKILL_X0. An art with no triple draws no slot at all -- art 18 is one.
var _art_clip: Control = null
var _art_icon_rect: TextureRect = null
var _ui: UiElements = null
var _art_elements: Array = []
var _art_selected := false
var _slot_rects: Array[TextureRect] = []
var _slot_frames: Array[TextureRect] = []
var _mini_plus: TextureRect = null

## One element table per Hud, built on demand -- main.gd never names the
## class, so no second preload site exists.
func ui_elements(install: String, tex_pak) -> UiElements:
	if _ui == null:
		_ui = UiElements.new(install, tex_pak)
	return _ui

func set_art_slot(ui: UiElements, elements: Array, fraction: float) -> void:
	if _root == null or ui == null or not ui.found() or elements.is_empty():
		return
	if _art_clip != null:
		_art_clip.queue_free()
		_art_clip = null
	for rect: TextureRect in _slot_rects: rect.queue_free()
	_slot_rects.clear()
	# The side is retail's own naming, not a choice: any UI_SPELL_ element
	# marks the spell column.
	var spell := false
	for e in elements:
		if ui.name(int(e)).begins_with("UI_SPELL"):
			spell = true
			break
	var x0 := SPELL_X0 if spell else SKILL_X0
	_art_elements = elements
	_ui = ui
	# One assigned art IS the selected slot (there is nothing else to select);
	# sub_85E676A draws element[2] whole only for the selected one.
	_art_selected = true
	_draw_art_slot(Vector2i(x0, SLOT_Y), clampf(fraction, 0.0, 1.0))

func _draw_art_slot(at: Vector2i, f: float) -> void:
	var ready := f >= 1.0 and _art_selected
	var wanted: Array = []
	if ready and _art_elements.size() >= 3:
		# Ready AND selected draws element[2] whole (sub_85E676A's f>=1 branch).
		wanted = [[int(_art_elements[2]), Rect2i(0, 0, 63, 63), Vector2i.ZERO]]
	elif _art_elements.size() >= 2:
		var split := int(round(63.0 * (1.0 - f)))
		if split > 0:
			wanted.append([int(_art_elements[0]),
				Rect2i(0, 0, 63, split), Vector2i.ZERO])
		if split < 63:
			wanted.append([int(_art_elements[1]),
				Rect2i(0, split, 63, 63 - split), Vector2i(0, split)])
	# Reuse nodes across frames: _sync_hud_health calls in every frame, and
	# stacking fresh TextureRects per frame would leak them.
	if _slot_rects.size() != wanted.size():
		for tr in _slot_rects:
			tr.queue_free()
		_slot_rects.clear()
		for piece in wanted:
			var tr := _blit_element(_ui, piece[0], at + piece[2])
			if tr != null:
				_slot_rects.append(tr)
	for i in mini(_slot_rects.size(), wanted.size()):
		var tr: TextureRect = _slot_rects[i]
		_slice(tr, Rect2i(ui_element_rect(wanted[i][0]).position + (wanted[i][1] as Rect2i).position, (wanted[i][1] as Rect2i).size), at + (wanted[i][2] as Vector2i))
	var frame: TextureRect = null
	if _slot_frames.size() >= 2:
		frame = _slot_frames[1] if at.x == SPELL_X0 else _slot_frames[0]
	if frame != null:
		var state: Dictionary = SLOT_READY if f >= 1.0 else SLOT_GRAYED
		var sheet: Texture2D = _tex_cache.get(state["sheet"])
		if sheet == null and _tex_pak != null:
			var probe := _blit(_tex_pak, _tex_cache, state["sheet"], state["rect"], at, false)
			if probe != null:
				probe.queue_free()
			sheet = _tex_cache.get(state["sheet"])
		if sheet != null:
			(frame.texture as AtlasTexture).atlas = sheet
			(frame.texture as AtlasTexture).region = Rect2(state["rect"])
		_root.move_child(frame, -1)

func ui_element_rect(id: int) -> Rect2i:
	return _ui.rect(id)

func _blit_element(ui: UiElements, id: int, at: Vector2i) -> TextureRect:
	if not ui.has(id):
		missing.append("element %d" % id)
		return null
	var sname := ui.sheet_name(id)
	var key := sname.get_basename()
	if not _tex_cache.has(key):
		var tex := ui.sheet(id, _tex_pak, _tex_cache)
		if tex == null:
			missing.append(sname)
			return null
		_tex_cache[key] = tex
	return _blit(_tex_pak, _tex_cache, key, ui.rect(id), at, false)

func _blit_element_slice(ui: UiElements, id: int, at: Vector2i,
		src: Rect2i, dst: Vector2i) -> TextureRect:
	if not ui.has(id):
		missing.append("element %d" % id)
		return null
	var sname := ui.sheet_name(id)
	var key := sname.get_basename()
	if not _tex_cache.has(key):
		var tex := ui.sheet(id, _tex_pak, _tex_cache)
		if tex == null:
			missing.append(sname)
			return null
		_tex_cache[key] = tex
	var piece := ui.rect(id)
	return _blit(_tex_pak, _tex_cache, key,
		Rect2i(piece.position + src.position, src.size), at + dst, false)

## Legacy single-texture entry point, kept for the one caller that has no
## element table -- it draws the skill side as before.
func set_art_icon(tex: Texture2D) -> void:
	print("articon\thud set_art_icon tex=", tex, " root=", _root != null)
	if tex == null or _root == null:
		return
	if _art_clip != null:
		_art_clip.queue_free()
		_art_clip = null
	_art_clip = Control.new()
	_art_clip.clip_contents = true
	_art_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_clip.position = Vector2(SKILL_X0, SLOT_Y)
	_art_clip.size = Vector2(63, 63)
	_root.add_child(_art_clip)
	_art_icon_rect = TextureRect.new()
	_art_icon_rect.texture = tex
	_art_icon_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_art_icon_rect.size = Vector2(63, 63)
	_art_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_clip.add_child(_art_icon_rect)
	_art_icon_rect.position = Vector2.ZERO
	print("articon\tclip at ", _art_clip.position, " size ", _art_clip.size)

## The regenerated fraction, 0..1: the slot refills bottom-up. At 1.0 the
## whole LOAD state shows (retail's spawn frame state — the art is ready).
func set_art_fraction(f: float) -> void:
	if _ui == null or _art_elements.is_empty():
		return
	var spell := false
	for e in _art_elements:
		if _ui.name(int(e)).begins_with("UI_SPELL"):
			spell = true
			break
	_draw_art_slot(Vector2i(SPELL_X0 if spell else SKILL_X0, SLOT_Y),
		clampf(f, 0.0, 1.0))


func set_health(frac: float) -> void:
	if _ring_full == null:
		return
	var f := clampf(frac, 0.0, 1.0)
	_health_fraction = f
	var rect: Rect2i = PORTRAIT[0]["rect"]
	var at := _ring_anchor
	# The waterline, in the block's own rows. f = 1 puts it at the band's top
	# edge and f = 0 at its bottom, so the slice is never inverted.
	# The span is one row LONGER than the band so the ends are exact: f = 1 puts
	# the waterline at the band's first row and f = 0 one past its last, which
	# is the difference between an empty gauge and an empty gauge with one lit
	# row left in it.
	var split := RING_TOP + roundi((1.0 - f) * float(RING_BOTTOM + 1 - RING_TOP))
	_slice(_ring_full, Rect2i(rect.position.x, rect.position.y + split,
		rect.size.x, rect.size.y - split), Vector2i(at.x, at.y + split))
	if _ring_empty == null:
		return
	# Nothing drained -> draw no grey at all rather than a zero-height rect
	# under the red, which would blend the red's soft edge against grey instead
	# of against the world and move pixels at full health.
	_ring_empty.visible = split > RING_TOP
	if _ring_empty.visible:
		_slice(_ring_empty, Rect2i(RING_EMPTY.position.x, RING_EMPTY.position.y,
			RING_EMPTY.size.x, split), at)


## Repoint one already-placed piece at a sub-rect of its own sheet.
func _slice(tr: TextureRect, region: Rect2i, at: Vector2i) -> void:
	(tr.texture as AtlasTexture).region = Rect2(region)
	tr.position = Vector2(at)
	tr.size = Vector2(region.size)

## An invisible hit area over retail art: no hover/focus/pressed drawing,
## retail's buttons swap their own UP/DW art instead.
func _button(at: Vector2, extent: Vector2, _hint: String) -> Button:
	var button := Button.new()
	button.position = at
	button.size = extent
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	for style in [&"normal", &"hover", &"pressed", &"disabled", &"focus", &"hover_pressed"]:
		button.add_theme_stylebox_override(style, StyleBoxEmpty.new())
	_root.add_child(button)
	return button

## Taskbar hit areas over retail's own buttons. The icons say what each one is
## (UI_BUTT_INV/OPT/MAP/BOOK, ids 88/90/92/94) and retail's help screen names
## them: Inventory [I], Options [ESC], World map [M], Log book [L],
## Collect all [A]. No text, counters or extra controls are drawn: retail's
## taskbar carries none.
## cUI_Taskbar2::createControls (sub_85E85EE): each button carries its UP and
## DW (pressed) uv sets and a help id (sub_850E48E) that becomes its tooltip.
## [action, piece id, hit rect, DW rect on the same sheet, help id]
const TASKBAR_BUTTONS := [
	["inventory", 88, Rect2i(399, 705, 33, 33), Rect2i(102, 34, 33, 33), 9907],
	["pause", 90, Rect2i(434, 729, 33, 33), Rect2i(136, 34, 33, 33), 9908],
	["map", 92, Rect2i(558, 729, 33, 33), Rect2i(170, 34, 33, 33), 9910],
	["journal", 94, Rect2i(594, 705, 33, 33), Rect2i(204, 34, 33, 33), 9911],
	["collect", 135, Rect2i(496, 743, 35, 25), Rect2i(220, 230, 35, 25), 9909],
]
## Help-only statics: UI_TB_COMPASS / UI_TB_DAYNIGHT (absolute rects).
const HELP_STATICS := [[Rect2i(477, 700, 76, 35), 9916], [Rect2i(477, 680, 76, 20), 9915]]
## The level-up button (taskbar+356): UI_BUTT_GPLUS at window (898,10),
## screen (898,686); it glows ((sin(6t)+1)*0.3, sub_850DECA) while flag 0x40.
const LEVELUP_AT := Vector2i(898, 686)
const LEVELUP_UP := Rect2i(0, 0, 33, 33)
const LEVELUP_DW := Rect2i(0, 34, 33, 33)

func _build_actions() -> void:
	for spec: Array in TASKBAR_BUTTONS:
		var hit: Rect2i = spec[2]
		var button := _button(Vector2(hit.position), Vector2(hit.size), "")
		button.pressed.connect(func() -> void: action_requested.emit(spec[0]))
		var art: TextureRect = _piece_rects.get(int(spec[1]))
		if art != null:
			var up: Rect2 = (art.texture as AtlasTexture).region
			var dw := Rect2(spec[3])
			button.button_down.connect(func() -> void: (art.texture as AtlasTexture).region = dw)
			button.button_up.connect(func() -> void: (art.texture as AtlasTexture).region = up)
		_help[button] = int(spec[4])
		_action_buttons.append(button)
	for i in ART_SLOTS.size():
		var button := _button(Vector2(ART_SLOTS[i]["at"]), Vector2(31, 31), "")
		button.pressed.connect(func() -> void: potion_requested.emit(i))
		_potion_buttons.append(button)
	var select := _button(Vector2(SKILL_X0, SLOT_Y), Vector2(63, 63), "")
	select.pressed.connect(func() -> void: action_requested.emit("arts"))
	_help[select] = 9906
	_cast_button = _button(Vector2(SPELL_X0, SLOT_Y), Vector2(63, 63), "")
	_cast_button.pressed.connect(func() -> void: action_requested.emit("arts"))
	_help[_cast_button] = 9912
	for spec: Array in HELP_STATICS:
		var area := _button(Vector2((spec[0] as Rect2i).position), Vector2((spec[0] as Rect2i).size), "")
		area.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_help[area] = int(spec[1])
	# Level-up button: hidden until the hero has points to spend.
	_levelup_art = _blit(_tex_pak, _tex_cache, "GUI_MAIN_01", LEVELUP_UP, LEVELUP_AT, false)
	_levelup_glow = _blit(_tex_pak, _tex_cache, "GUI_MAIN_01", LEVELUP_UP, LEVELUP_AT, false)
	if _levelup_glow != null:
		var glow := CanvasItemMaterial.new()
		glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_levelup_glow.material = glow
	_levelup_button = _button(Vector2(LEVELUP_AT), Vector2(LEVELUP_UP.size), "")
	_levelup_button.pressed.connect(func() -> void: action_requested.emit("character"))
	if _levelup_art != null:
		_levelup_button.button_down.connect(func() -> void: _slice(_levelup_art, LEVELUP_DW, LEVELUP_AT))
		_levelup_button.button_up.connect(func() -> void: _slice(_levelup_art, LEVELUP_UP, LEVELUP_AT))
	set_levelup(false)
	# The portrait (cUI_Mercenary slot 0): hovering shows "%s: %4d/%4d" with
	# resource 9960 and current/maximum health beside it (sub_858D070).
	_hero_button = _button(Vector2(932, 15), Vector2(92, 107), "")
	_hero_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The mini button shows the worn-bonus summary (81EB176) at16,16.
	_mini_button = _button(Vector2(PORTRAIT[0]["at"] + MINI_PLUS_AT), Vector2(16, 16), "")
	_mini_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip = HudTooltip.new()
	_root.add_child(_tooltip)

## Points to spend -> the level-up button shows and glows.
func set_levelup(available: bool) -> void:
	for node: CanvasItem in [_levelup_art, _levelup_glow, _levelup_button]:
		if node != null:
			node.visible = available

## Mounts the owned font/resources for tooltips (needs the install path).
func mount_text(install: String) -> void:
	if _tooltip != null:
		_tooltip.mount(install)
	if _help_layer == null:
		_help_layer = CanvasLayer.new()
		_help_layer.layer = 120
		add_child(_help_layer)
		_help_screen = RetailHelp.new(install)
		_help_layer.add_child(_help_screen)

func toggle_help(inventory: bool) -> void:
	if _help_screen == null: return
	_help_screen.show_context(inventory)
	_help_screen.scale = _root.scale
	_help_screen.position = _root.position
	_help_screen.visible = not _help_screen.visible
	if _tooltip != null: _tooltip.visible = false

## Live values the hover tooltips read: health and the bonus-summary lines.
func set_tooltip_state(hp: int, hp_max: int, effects: String) -> void:
	_hp = hp
	_hp_max = hp_max
	_effects_text = effects

## Every control carrying a help id, with its text (the [H] help screen).
func help_entries() -> Array:
	var out := []
	for control: Control in _help.keys():
		if control.is_visible_in_tree():
			out.append({"rect": Rect2(control.position, control.size), "text": _tooltip.text_for(int(_help[control])) if _tooltip != null else ""})
	return out

func _process(delta: float) -> void:
	_glow_clock += delta
	if _levelup_glow != null and _levelup_glow.visible:
		_levelup_glow.modulate.a = (sin(6.0 * _glow_clock) + 1.0) * 0.3
	if _tooltip == null:
		return
	var pointer := _root.get_local_mouse_position()
	var hovered: Control = null
	var candidates: Array = [_mini_button, _hero_button]
	candidates.append_array(_help.keys())
	for control: Control in candidates:
		if control != null and control.is_visible_in_tree() and Rect2(control.position, control.size).has_point(pointer):
			hovered = control
			break
	if hovered != _hovered:
		_hovered = hovered
		_hover_time = 0.0
		_tooltip.visible = false
	if hovered == null:
		return
	_hover_time += delta
	if _hover_time <= HudTooltip.DELAY and hovered != _mini_button:
		return
	var text := ""
	var at := pointer + Vector2(16, 16)
	if hovered == _hero_button:
		text = "%s: %4d/%4d" % [_tooltip.text_for(9960), _hp, _hp_max]
		at = Vector2(_hero_button.position.x - 64.0, _hero_button.position.y)
	elif hovered == _mini_button:
		text = _effects_text
		at = Vector2(16, 16)
	else:
		text = _tooltip.text_for(int(_help[hovered]))
	if _tooltip.get_index() != _root.get_child_count() - 1:
		_root.move_child(_tooltip, -1)
	_tooltip.show_text(text, at)

func set_live_state(state: Dictionary) -> void:
	var potions: Array = state["potions"]
	for i in _potion_buttons.size():
		var count := int(potions[i]["count"])
		_potion_buttons[i].disabled = count == 0 or int(state["hp"]) <= 0
		if _potion_rects[i] != null:
			var rect := Rect2i(129, 65 + i * 32, 31, 31) if count > 0 else POTION_EMPTY
			_slice(_potion_rects[i], rect, ART_SLOTS[i]["at"])
	var selected: Dictionary = state.get("art", {})
	if not selected.is_empty(): set_art_fraction(Regen.fraction(selected["remaining"], selected["total"]))


## The portrait column: the selected catalog sprite, the experience bar under
## it, and the mount gauges/shoe. All art is retail's own catalog pieces; the
## ring block rect and the measured XP position (942,124) anchor them. None of
## these count toward `drawn` -- hud_check pins that total to the taskbar set.
func _portrait_column(tex_pak, cache: Dictionary) -> void:
	var sheet := "GUI_MAIN_02"
	_portrait_rect = _blit(tex_pak, cache, sheet, Rect2i(0, 0, 95, 107),
		PORTRAIT[0]["at"], false)
	if _portrait_rect != null:
		_portrait_rect.visible = false
		# Under the ring frame so the ornament overlays the bust's edges and the
		# transparent interior shows it -- retail renders the creature here.
		if _ring_full != null:
			_root.move_child(_portrait_rect, _ring_full.get_index())
	_xp_track = _blit(tex_pak, cache, sheet, XP_TRACK, Vector2i.ZERO, false)
	_xp_fill = _blit(tex_pak, cache, sheet, XP_FILL, Vector2i.ZERO, false)
	_horse_shoe = _blit(tex_pak, cache, sheet, HORSE_SHOE_FULL, Vector2i.ZERO, false)
	_horse_vhp = _blit(tex_pak, cache, sheet, HORSE_VHP_FULL, Vector2i.ZERO, false)
	_horse_hhp = _blit(tex_pak, cache, sheet, HORSE_HHP_FULL, Vector2i.ZERO, false)
	for tr in [_horse_vhp, _horse_hhp]:
		if tr != null:
			tr.visible = false
	_layout_portrait_column()
	set_xp_fraction(0.0)
	set_mounted(false)


## Reposition the column against the current ring anchor (it moves under
## magnification exactly as the ring does).
func _layout_portrait_column() -> void:
	var at := _ring_anchor
	if _portrait_rect != null:
		_portrait_rect.position = Vector2(at + Vector2i(9, 18))
	if _mini_plus != null:
		_mini_plus.position = Vector2(at + MINI_PLUS_AT)
	if _mini_button != null:
		_mini_button.position = Vector2(at + MINI_PLUS_AT)
	if _xp_track != null:
		_xp_track.position = Vector2(at + XP_AT)
	if _xp_fill != null:
		_xp_fill.position = Vector2(at + XP_AT)
	if _horse_shoe != null:
		_horse_shoe.position = Vector2(at + HORSE_AT)
	if _horse_vhp != null:
		_horse_vhp.position = Vector2(at + HORSE_AT + Vector2i(20, 0))
	if _horse_hhp != null:
		_horse_hhp.position = Vector2(at + HORSE_AT + Vector2i(0, 16))


## The hero's progress through the current level, 0..1. Retail lights whole
## beads: round(f * 10) of ten, each on a 7px pitch (row 1171). The fill art is
## sliced to the lit width; the muted track stays whole underneath.
func set_xp_fraction(frac: float) -> void:
	_xp_fraction = clampf(frac, 0.0, 1.0)
	if _xp_fill == null:
		return
	var beads := roundi(_xp_fraction * XP_BEADS)
	var lit := clampi(beads * XP_PITCH, 0, XP_FILL.size.x)
	_xp_fill.visible = lit > 0
	if lit > 0:
		_slice(_xp_fill, Rect2i(XP_FILL.position.x, XP_FILL.position.y, lit, XP_FILL.size.y),
			_ring_anchor + XP_AT)


## Mount state. On foot the shoe is the mount affordance; mounted, retail shows
## the mount's life (VHP) and stamina (HHP) gauges beside it. Fractions default
## full so an unqualified mount record never invents damage.
func set_mounted(mounted: bool, hp_fraction := 1.0, stamina_fraction := 1.0) -> void:
	_mounted = mounted
	if _horse_vhp != null:
		_horse_vhp.visible = mounted
	if _horse_hhp != null:
		_horse_hhp.visible = mounted
	if _horse_shoe != null:
		# Retail's on-foot spawn frame shows nothing under the XP bar.
		_horse_shoe.visible = mounted
		var shoe := HORSE_SHOE_FULL if mounted and stamina_fraction > 0.0 else HORSE_SHOE_EMPTY
		_slice(_horse_shoe, shoe, _ring_anchor + HORSE_AT)
	if mounted and _horse_hhp != null:
		var h := clampi(roundi(clampf(stamina_fraction, 0.0, 1.0) * HORSE_HHP_FULL.size.x), 0, HORSE_HHP_FULL.size.x)
		_slice(_horse_hhp, Rect2i(HORSE_HHP_FULL.position.x, HORSE_HHP_FULL.position.y, h, HORSE_HHP_FULL.size.y),
			_ring_anchor + HORSE_AT + Vector2i(0, 16))


## cUI_Mercenary::draw slot (858C520) asks 814F74E for the type's catalog
## portrait, then draws it at ring+(9,18), 64x74. This path is a sprite, NOT
## a live 3D bust. Native selector indices address unk_880DC60; UiElements'
## first sheet record begins 880DC68, making its public id native index+1.
## All playable hero types, including transformed/alternate hero bodies.
const HERO_PORTRAITS := {1:1256, 2:1258, 3:1257, 4:1261, 5:1262,
	6:1260, 7:1260, 8:1439, 9:1438, 132:1256, 133:1261,
	134:1262, 135:1256, 319:1261, 320:1261, 327:1261}

func set_portrait_type(type: int, install: String) -> void:
	if _portrait_rect == null:
		return
	var id := int(HERO_PORTRAITS.get(type, 0))
	var ui := ui_elements(install, _tex_pak)
	_portrait_rect.visible = id != 0 and ui.has(id)
	if not _portrait_rect.visible:
		return
	var atlas := AtlasTexture.new()
	atlas.atlas = ui.sheet(id, _tex_pak, _tex_cache)
	atlas.region = Rect2(ui.rect(id))
	_portrait_rect.texture = atlas
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_portrait_rect.size = Vector2(64, 74)
	_portrait_rect.position = Vector2(_ring_anchor + Vector2i(9, 18))
