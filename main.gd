extends Node3D
## OpenHeilig composition root: resolves the retail install, constructs the
## shared readers (pak/world/static/mixed/items), parses every CLI flag,
## prints the startup banner, and owns the actor world layer (registry,
## record store, sim) and the camera.
##
## Sector streaming and mesh assembly live in view/sector_view.gd
## (SectorView) -- this file constructs it once in _ready(), drives it from
## _process() alongside the sim accumulator, and never duplicates its logic.
## _process() is the single per-frame entry point: it calls SectorView.stream()
## then Sim.advance() (via _advance_sim), never two independently-ordered node
## callbacks (R10.2).
##
## Ordinary boot offers New Game or real saved slots before source opening.
## Mouse: hostile attack / NPC talk / ground pickup / movement; A: collect;
## I: per-instance inventory; Escape: Save/Load/Continue/Exit. UI gates are
## transient and never overwrite durable source GameActive/dialogue pause.
## Explicit maintainer entry:
##   --new-game         bypass boot selection for deterministic smoke
##   --region=cx,cy,r   load exactly that fixed block, print the counts, stop
##                      streaming. This is the regression check -- 50,50,1 must
##                      stay "28672 quads, 63 textures".

const SECT: int = Sacred.SECT
const ContentLoading := preload("res://view/content_loading.gd")
const RetailDataSetup := preload("res://view/retail_data_setup.gd")
const RetailLoading := preload("res://view/retail_loading_screen.gd")
const LiquidScript := preload("res://view/liquid.gd")
## Retail's one loading screen (cLoadingScreen); see retail_loading_screen.gd.
var _loading: RetailLoading
## Gameplay rig construction budget per frame (at least one rig always builds).
const RIG_SLICE_USEC := 4000
const OPENING_RIG_LIMIT := 8
## Cells beyond the visible ground box within which NPC rigs keep posing;
## covers tall rigs whose feet are off-screen while the body still shows.
const ACTOR_VIEW_MARGIN := 16.0
const MoviePlayer := preload("res://movie_player.gd")
const DialogueRuntime := preload("res://world/dialogue.gd")
const DialoguePanel := preload("res://view/dialogue_view.gd")
const ScriptPresentation := preload("res://view/script_presentation.gd")
const PersistencePanel := preload("res://view/persistence_panel.gd")
const MerchantPanel := preload("res://view/merchant_panel.gd")
const MainMenu := preload("res://view/main_menu.gd")
const CampaignStart := preload("res://view/campaign_start.gd")
const PlayerSettings := preload("res://view/player_settings.gd")
const FrameSampler := preload("res://frame_sampler.gd")
signal boot_choice_ready

var _persistence_panel: PersistencePanel
var _merchant_panel: MerchantPanel
var _main_menu: MainMenu
var _ui_paused := true
var _startup_ready := false
var _restored_on_boot := false
var _last_item_revision := -1
var _last_hero_dress_key := ""
## The F3 developer overlay. Preloaded, not `class_name`d: a newly added
## global class is not in Godot's script-class cache for a `--path` run until
## the project is reimported (view/rig_placement.gd documents the same trap).
const DebugOverlayScript := preload("res://debug_overlay.gd")
var _debug_overlay: DebugOverlayScript

## Where the default run opens. Overwritten in _ready() by the class tree's own
## StartPosition record (Startcode.start_cell) -- for START_CLASS below that is
## cell 3236,2511, sector 50,39, which is retail's new-game spawn for that
## class rather than a cell anyone chose. The literal here is the FALLBACK for
## an install whose tree carries no such record, and it is deliberately the old
## sector-50,50 centre so a missing record degrades to the previously shipped
## behaviour instead of to (0,0).
@export var start_cell := Vector2(3232.0, 3232.0)  ## fallback: middle of sector 50,50

## CLI default; the ordinary main menu selects the actual class/template before boot.
const START_CLASS := "type_npc_seraphim"
## Template ids are not class order; _apply_retail_start joins them through CharacterType.
const START_TEMPLATE := "hero01.ptx"

## Explicit --dress-garments composition diagnostic: set6, Uriel's Legacy.
## Ordinary equipment comes only from actual session instances and native
## default initialization, never from this set or an inferred bare loadout.
const START_SET := 6

## Script tree -> native class body. Vampiress type 6 is VLADY_D.GRN;
## type 7 is her distinct night form VLADY_N.GRN, not a selectable class.
## Both forms are identified by items.pak and the native render trace
## (research/formats/granny-grn.md, row 902). Unknown classes still refuse
## startup rather than borrowing another hero's body.
var _export_sera := false               ## --export-sera=path: dump the hero mesh as OBJ for Bevy
var _export_sera_path := ""

# --- Semantic capture protocol (tools/scenarios.json, tools/checkpoint.gd) ---
var _scenario_requested := false
var _scenario_name := ""
## Scenario runs: the simulation and gear tick stay still until the timeline starts,
## so settle frames (a varying count) cannot change the state the first shot captures.
var _scenario_timeline_active := false
var _timeline_start_frame := 0
var _scenario_route := ""
var _scenario_checkpoints: Dictionary = {}
var _scenario_steps: Array = []
var _scenario_shots: Array[int] = []
var _scenario_run_id := ""
var _scenario_identity: Dictionary = {}
var _scenario_reference: Dictionary = {}
var _scenario_capture_index := 0
var _scenario_click_goal := PathWindow.NO_GOAL
var _scenario_click_goal_count := 0
var _scenario_initial_cell := Vector2.INF
var _checkpoint_path := ""
var _checkpoint_ref := ""
var _checkpoint_made := false
var _scenario_freeze_at := NAN  ## Input-free stills only; never moving routes.
var _scenario_visual_frozen := false
## Explicit maintainer persistence: --save=PATH captures and exits;
## --load=PATH restores before any opening quest/tick/presentation.
## Ordinary players use PersistencePanel and SaveStore's real slot list.
var _save_path := ""
var _load_path := ""
## S0: the ONE owner of authoritative state (world/game_session.gd).
## Constructed by the default streaming path; _registry/_quest_log/_sim/
## _player_id become aliases of its members so pre-session call sites keep
## working while the cutover proceeds.
var _session: GameSession = null
## Transient hardware-button ownership, never reconstructed from a save.
var _held_move_active := false
const PAD_DEADZONE_SQ := 0.24 * 0.24
var _pad_device := -1
var _pad_unclaimed_axes: Dictionary[int, Vector4] = {}
var _pad_left := Vector2.ZERO
var _pad_right := Vector2.ZERO
var _pad_steering := false
var _pad_recenter := false
var _pad_focused := true
var _pad_targeting := false
const OVERVIEW_TAB := 1
const OVERVIEW_MOUSE := 2
const OVERVIEW_PAD := 4
var _overview_holds := 0
var _owns_stationary_press := false
var _android := false
var _android_touch := false
var _android_suspended := false
const AndroidActionStrip := preload("res://view/android_action_strip.gd")
var _android_actions: AndroidActionStrip
var _retail_data_setup: RetailDataSetup
var _android_safe_area := Rect2i()
## Combat and its timing are session-owned, never a view-stepped brain.
## Live quest state is session-owned; checkpoints read its actual cast.
var _quest_log: QuestLog = null
var _quest_cast: QuestCast = null
var _dialogue_view: Control
var _script_presentation: Control
var _retail_settings: SettingsCfg
var _script_sound_pak: Sacred.Pak
const SoundStream := preload("res://formats/sound_stream.gd")
const SoundProfiles := preload("res://formats/sound_profiles.gd")
const SfxPosition := preload("res://world/native_sfx_position.gd")
var _sound_profiles: SoundProfiles
var _script_speech: AudioStreamPlayer
const NativeCorpseFxOwner := preload("res://world/native_corpse_fx.gd")
const ScriptedApparitionShader := preload("res://shaders/scripted_apparition.gdshader")
var _apparition_view: ModelView
var _apparition_material: ShaderMaterial
var _apparition_reference := 0
var _apparition_sample := -1.0
const NativeStargate := preload("res://world/native_stargate.gd")
const NativeStargateView := preload("res://view/native_stargate_view.gd")
var _stargate_view: RefCounted
var _stargate_visible := false
const MorphBurstView := preload("res://view/native_morph_burst_view.gd")
const MorphSigilView := preload("res://view/native_morph_sigil_view.gd")
const MorphSigil := preload("res://world/native_morph_sigil.gd")
var _morph_burst_view: RefCounted
var _morph_sigil_view: RefCounted
const NativeCorpseFxView := preload("res://view/native_corpse_fx_view.gd")
const NativeCorpseEnvironment := preload("res://world/native_corpse_environment.gd")
const NativeCorpseAudio := preload("res://view/native_corpse_audio.gd")
const NativeObjectPopulation := preload("res://world/source_object_population.gd")
const NativeCorpseMetadata := preload("res://world/corpse_source_metadata.gd")
var _teleport_view := preload("res://view/native_teleport_view.gd").new()
var _meteor_view := preload("res://view/native_meteor_view.gd").new()
var _native_corpse_fx: RefCounted
var _native_corpse_fx_view: RefCounted
var _native_corpse_audio: Node
var _native_gunfire_view := preload("res://view/native_gunfire_view.gd").new()
var _native_pistol_light_position := Vector3.INF
var _native_corpse_bound_session: GameSession
var _native_corpse_bindings: Dictionary = {}
var _native_corpse_last_tick := -1


## The selected native class body. Startup resolves it before session
## creation; an unknown or unmapped class refuses rather than using this
## diagnostic-only initial default.
var _player_model := PlayerView.MODEL_NAME
var _player_type := 0
var _shadow_items: Sacred.Items
var _shadow_creatures: Sacred.Creatures
var _shadow_statics: Sacred.Statics
## The retained native render configuration (byte 0x08906DA0), not an
## always-blob switch: support and creature flags still select the branch.
const ACTOR_SHADOW_DETAIL := 2
var _player_shadow_heading := Vector2(NAN, NAN)
var _player_shadow_last_facing := Vector2(NAN, NAN)

## START_CLASS's StartPosition cell, or (-1,-1) when the tree declares none.
## Separate from start_cell because start_cell is a Vector2 the camera pans to
## and may be moved by other modes, while this stays the exact integer cell the
## file gave, which is what _resolve_spawn tests for walkability.
var _retail_start := Vector2i(-1, -1)
var _retail_start_layer := 0

## Native controls belong to actor simulation state. The view samples their
## authored entries, independent local clocks and queued blend without choosing
## a bank or reseeking a fitted spawn phase.
var _anim_models: Sacred.Models = null
var _last_camera_tick := -1


func _animate_hero(models: Sacred.Models) -> void:
	if _player_view == null or _player_view.node == null:
		return
	if not _animate_player:
		print("hero_anim\tskipped\treason=--noanim")
		return
	var actor := _registry.get_actor(_player_id)
	if actor == null or actor.native_motion == null:
		push_error("hero animation requires authoritative native controls")
		return
	_anim_models = models
	var ok := _player_view.apply_native_motion(models, actor.native_motion)
	print("hero_anim\tmodel=%s\tmotion=%d\tclip=%d\tadmitted=%s" % [
		_player_model, actor.native_motion.active, actor.native_motion.active_entry(), ok])




var _cam: IsoCamera
var _view: SectorView
## --sample-frames only; owned here and stepped from _process (R10.2).
var _frame_sampler: FrameSampler = null
var _world: Sacred.World

## Actor world layer (world/actor_registry.gd, world/sim.gd). Constructed
## once in _ready(), never added to the scene tree -- see
## world/actor_registry.gd's header for why (the OpenMW-regret this phase
## exists to avoid).
var _registry: ActorRegistry
var _records: RecordStore
var _sim: Sim
var _tick_hz: int = Sim.TICK_HZ           ## --tickhz=N override, clamped [1,240]
var _probe_ticks := 0                     ## --actor-probe=N; <= 0 disables the probe
var _probe_route := "a"                   ## --probe-route=a|b
var _probe_active := false                ## true while _actor_probe() drives ticks by exact count
const PROBE_FOCUS := Vector2(3232.0, 3232.0)  ## middle of sector 50,50
const VIEW_SETTLE_TIMEOUT_MS := 120000

# Phase 4: record / replay. Nothing below is read unless --record= or
# --replay= is present -- every other mode's behaviour is byte-for-byte
# unchanged from before this phase.
var _record_path := ""                    ## --record=PATH: write intent+tick to this recording file
var _replay_path := ""                    ## --replay=PATH: replay a recording from this file instead of live input
var _dump_path := ""                      ## --dump=PATH: per-tick state-dump destination, record or replay mode
var _autoplay_ticks := 0                  ## --autoplay=N: ticks to record before quitting; <= 0 disables
var _has_spawn_override := false          ## true once --spawn=cx,cy has been parsed
var _spawn_override := Vector2.ZERO       ## --spawn=cx,cy: skip derivation, use this cell exactly
var _falsify_tick := -1                   ## --falsify=TICK: perturb this tick during replay (Task 2); < 0 disables
var _falsify_mode := ""                   ## --falsify-mode=nudge|skip, paired with --falsify=
var _player_id: int = ActorRegistry.INVALID_ID
var _recorder: Replay.Recorder
var _dumper: Replay.Dumper
var _replay_active := false               ## true while replay drives ticks by count -- suppresses _process()'s normal advance call, exactly like _probe_active
const RECORD_FRAME_BUDGET := 20000        ## generous upper bound; --autoplay=600 finishes in a small fraction of this

# Plan 04-02: sliding path window. Nothing below is read unless a record or
# replay run is in progress -- every other mode is untouched.
var _path_window: PathWindow = null
var _goal_cell := PathWindow.NO_GOAL      ## BFS-derived once per record/replay run; NO_GOAL if none could be derived
var _supported_route := false             ## --walk-route=supported-in-out; test-only measured-cell route
var _input_clock_start := NAN
const GOAL_REQUEST_TICK := 250            ## the one scripted tick that requests a path (well after spawn, well before autoplay ends)
## Measured 06-02 OZELT1 footprint in sector 53,28: the direct-cell route is
## explicitly a deterministic harness fallback because 06-03 measured 0/20
## walkable-into tents under the current FLOOR/DOOR/STEP allowlist.
const SUPPORTED_ROUTE_INTERIOR_TICK := 30
const SUPPORTED_ROUTE_EXTERIOR_TICK := 60
## The route walks a REAL path, both ways, through OZELT3 at region 53,28,0 --
## the tent next door to the OZELT1 one this gate used to use. OZELT1 is a
## CLOSED POCKET under the production navmesh (row 752: 86 reachable cells, all
## inside its own rect, zero walkable neighbours outside it), so no route
## through it could ever be walked in from the outside. A world scan (row 753)
## found the navmesh admits tents per FAMILY rather than not at all -- OZELT3
## 5 of 5, TENT6 6 of 6, TENT2 3 of 3 escape, while OZELT1 0 of 7 and OZELT2
## 0 of 5 do not -- and 53,28,0 is an OZELT3 in the SAME camp and the same
## sector, so the gate keeps its streaming and its scenery and gains a route
## that is walked end to end.
const SUPPORTED_ROUTE_REGION := Vector3i(53, 28, 0)       ## measured OZELT3 key
## Interior floor -> DOOR 3425,1829 -> STEP 3425,1830 -> outside, 20 cells,
## every consecutive pair 4-adjacent and every cell open under Walkable,
## derived by breadth-first search and verified before use. Walked forwards to
## leave and backwards to enter; there is no teleport anywhere in this route.
const SUPPORTED_ROUTE_PATH: Array[Vector2i] = [
	Vector2i(3427, 1818), Vector2i(3427, 1819), Vector2i(3427, 1820),
	Vector2i(3427, 1821), Vector2i(3426, 1821), Vector2i(3426, 1822),
	Vector2i(3425, 1822), Vector2i(3425, 1823), Vector2i(3425, 1824),
	Vector2i(3425, 1825), Vector2i(3425, 1826), Vector2i(3425, 1827),
	Vector2i(3425, 1828), Vector2i(3425, 1829), Vector2i(3425, 1830),
	Vector2i(3426, 1830), Vector2i(3426, 1831), Vector2i(3426, 1832),
	Vector2i(3426, 1833), Vector2i(3426, 1834),
]
## Index 13 is the DOOR: arriving there from outside is what flips INTERIOR.
## Index 14 is the STEP: arriving there from inside is what flips EXTERIOR.
## Both are measured positions in the path above, not tuning knobs -- they are
## what pins the two swaps to SUPPORTED_ROUTE_INTERIOR_TICK and
## SUPPORTED_ROUTE_EXTERIOR_TICK while the legs either side are walked.
const SUPPORTED_ROUTE_DOOR_INDEX := 13
const SUPPORTED_ROUTE_STEP_INDEX := 14
const SUPPORTED_ROUTE_OUTSIDE := Vector2i(3426, 1834)
const SUPPORTED_ROUTE_INTERIOR := Vector2i(3427, 1818)  ## measured interior FLOOR
const SUPPORTED_ROUTE_DOOR := Vector2i(3425, 1829)
const SUPPORTED_ROUTE_STEP := Vector2i(3425, 1830)## WHY THE OUTSIDE LEGS ARE STILL TELEPORTS, measured rather than assumed. A
## BFS over open cells from the interior floor reaches 86 cells, bounded to
## 3413,1833..3423,1845 -- entirely inside the region rect 3410,1829..3425,1847
## -- and the number of walkable cells OUTSIDE that rect adjacent to the
## reachable set is ZERO. The door and the step are both reachable; nothing
## beyond them is. The tent is a closed pocket under the production navmesh,
## which is row 632's "no camp tent is walkable-into" reproduced from the
## inside out. So the in-tent leg below is a real walk and the two outside legs
## cannot be; making them walkable needs a navmesh that admits the tent, not a
## different cell list.

## Task 3's origin perturbation: a plain number, sourced here at the
## composition root, never inside godot-port/world/ -- large enough
## (one whole window edge) to guarantee the shifted window never coincides
## with the true one, regardless of the actor's exact position.
const ORIGIN_PERTURB_OFFSET := Vector2i(PathWindow.WINDOW_EDGE, PathWindow.WINDOW_EDGE)

# Plan 04-03: the player view (the real posed mesh, drawn and depth-sorted in
# the streamed world) and camera follow. Nothing below is read unless the
# default streaming branch runs -- fixed-region, single-model, window-probe
# and record/replay modes are all unaffected.
var _player_view: PlayerView = null
## --creatures: the spawn tables, drawn. One built rig per rolled creature in
## the player's own sector, each playing the clip Sacred.Rigs picked for its
## mesh by bone geometry. Held so _process can keep them placed and so the
## tree frees them on quit exactly like the player's rig.
var _show_creatures := false
## --npcs: the scripted cast from startcode.bin, drawn at its REAL cells rather
## than scattered (row 832). Shares _creature_views so the tree frees these
## rigs exactly like the rolled ones -- the difference is where they stand,
## not how they are owned.
var _show_npcs := false
## --noquests: do NOT run the starting quest's OnEnter hook. Default OFF, i.e.
## the hook DOES run, because running it is what retail does -- `cInterpretSQW`
## fires a quest's hooks as the player arrives, and quest 1 (`Tutorial`) is what
## puts the novice nun beside the Seraphim at the start. Drawing her is fidelity
## rather than a feature, so this is an opt-OUT in the style of --noplayer and
## --noobjects, not an opt-in in the style of --npcs.
##
## She is worth 0.918pp of the world band (row 1105) -- more than the whole hero
## -- so a run that suppresses her is a run whose parity number cannot be
## compared with the gate's. That is why the `quest` fact line reports the flag
## rather than simply going quiet.
var _run_quests := true
var _creature_views: Array[PlayerView] = []
var _scripted_objects_by_sector: Dictionary[int, Array] = {}
var _scripted_models: Sacred.Models = null
var _scripted_object_jobs: Array[Dictionary] = []
var _cage_view: ModelView
var _cage_view_reference := 0
var _cage_view_open := false
var _bellevue_view: ModelView
var _bellevue_reference := 0
var _bellevue_open := false
var _bellevue_sector_node: Node3D
## Clickable authored containers (category-4 opcode-8 objects) by trigger.
## Entries die with their sector node; picking skips freed views.
var _container_views: Dictionary[String, Dictionary] = {}
var _hovered_stash: MeshInstance3D
var _wells: Array[Dictionary] = []
var _creature_cells: Array[Vector2] = []
## Scripted-cast rigs keyed by their simulation actor id. Filled by
## _build_quest_cast; _process follows these actors every frame exactly like
## the hero, so a scripted NPC_Goto becomes real movement.
var _scripted_views: Dictionary[int, PlayerView] = {}
## C2: one view per GROUND item instance; rebuilt whenever `_loot_dirty`.
const GroundLootView := preload("res://view/ground_loot_view.gd")
var _loot_views: Dictionary[int, GroundLootView] = {}
var _pickup_text: Node2D
var _arrow_views: Dictionary[int, ModelView] = {}
var _loot_dirty := false
## Held from _ready for loot-view construction (sector views own their own
## copies; loot views are world-space and outlive sectors).
var _tex_pak_ref: Sacred.Pak
## Held from _ready; lets the loot path build models.pak lazily when no
## scripted-object job has done it yet.
var _install_ref := ""
## --spawn-loot=<defid>: debug drop at the spawn cell (0 = disabled).
var _spawn_loot_def := 0
## C3: the death fact line fires once per death (reset by respawn).
var _hero_dead_reported := false
var _hero_place_reported := false
## Item generation and first-kill state are session-owned and persisted.
## P2: --hero=<path> imports a retail hero save instead of the template.
var _hero_path := ""
## G1: --class=<dir> selects the playable class (default Seraphim).
var _start_class := START_CLASS
## G2: the class-data base ("bin" or "bin/addon" for the Underworld).
var _campaign := ""
var _start_template := START_TEMPLATE
var _difficulty: int = 0
var _autosave_elapsed: float = 0.0
var _tracked_enemy: int = ActorRegistry.INVALID_ID
var _mouse_attack_target: int = ActorRegistry.INVALID_ID
var _area_map: Control
## U0: the inventory panel (I toggles it).
var _inventory_panel: Sacred.InventoryPanel
var _cursor: RetailCursor
## M1: UI text scale (--ui-scale, 0.5..3.0).
var _ui_scale := 1.0
## F1: --opening-walk=<dx,dy> scripts the hero's entry walk (0,0 = off).
var _opening_walk := Vector2i.ZERO
## Mounted selected-class procedures; script lifecycle is session-owned.
var _sector_vec: Sacred.Vectoren
var _sector_funkcode := PackedByteArray()
var _opening_rig_sector := Vector2i(-1, -1)
var _opening_rigs: Dictionary[int, Array] = {}
signal _sector_rig_slice
var _sector_rig_building := false
var _sector_rig_exiting := false
var _sector_rig_deadline := 0
## A0-followup: the fight-music state machine (cMSS::update sub_84E06E8's
## shape). Hostile count over living combat-capable actors; start after the
## >1 s cooldown; end plays a fight-over jingle then restores sector music.
var _fight_music_active := false
var _fight_cooldown := 0.0
## Fight-track table @0x880DB40 (6537 absent from the name table -- retail
## bug preserved by excluding it).
const FIGHT_TRACKS: PackedInt32Array = [6530, 6531, 6532, 6533, 6534, 6535, 6564, 6565, 6536, 6709, 6708]
const JINGLE_FIGHT_OVER: PackedInt32Array = [6570, 6571, 6572, 6573, 6574]
var _script_music_control := false
var _show_player := true   ## --noplayer: suppress building the player view entirely (Task 3's Gate 1 needs the camera following the player with the player itself not drawn), in the style of --noobjects.
## --hideplayer: build the player view and keep the camera following it
## exactly like the ordinary case, but never make its mesh visible. A
## genuinely different mechanism from --noplayer (Task 2's own fix means
## --noplayer now also stops the camera following, per the commit on
## iso_camera.gd/main.gd) -- Gate 1's A/B/C captures need the camera actively
## chasing the player while nothing player-shaped reaches the frame, which
## only PlayerView.set_shown(false) on an otherwise-normal player gives.
var _hide_player_mesh := false
## --noanim: build the hero but leave it in its rest pose. See the flag parse.
var _animate_player := true
## The hero's dress state. Findings row 1101: a stock retail Seraphim starts
## BARE -- no `equip=` line ships in the balance text -- and carries exactly
## ONE blade. Three settings:
##   default           bare body + the set's one dockable blade (retail match)
##   --nodress         bare rig, wearing and carrying nothing
##   --dress-garments  Uriel's Legacy kit (garments + blades) -- the old
##                      default, kept reachable so the garment path is still
##                      exercised by tests/parity, not dead code.
## (START_SET still selects which set's members are iterated; only the GARMENTS
## are skipped by default now. See research/formats/balance-bin.md.)
var _dress_player_enabled := true   ## --nodress: suppress all dressing
var _wear_garments := false         ## --dress-garments: also wear the kit's garments
## (There is deliberately no `_last_heading` here any more. Holding the last
## non-zero heading in the SCENE SCRIPT could not work: nothing in an ordinary
## run ever writes ActorState.heading -- click-to-move goes through
## Sim._path_delta, which by design never stores its direction back -- so the
## held value never left its seed and the hero faced one fixed direction for a
## whole session. The held facing now lives on ActorState.facing, written by
## Sim._step_actor from the delta the body actually moved. See that field's
## header for the seed and its derivation.)
## --nohud suppresses the taskbar. Every capture runbook that asserts an md5 of
## the world needs the interface out of the frame, and the HUD covers the
## bottom 92 rows of it.
var _show_hud := true
var _hud: Hud = null
var _world_cursor: Sprite2D

## RETAIL'S SECTOR-CHANGE PATH (sub_80DB27C), link 6c of research/engine/
## game-wiring.md. Retail does NOT pick music on sector ENTRY -- sector Enter
## (sub_80DB06C) runs placements and triggers and selects nothing. A separate
## path fires only when the player's current sector CHANGES, reads that
## sector's 256-byte cSectorEnvironment out of world/sectors.keyx, and hands
## music id + climate + region to the sound engine:
##
##     env = world.sectors[id].env
##     if env.music: cMSS::receive_event(mss, 2, 0, env.region, env.music, climate, ...)
##     if env.atmo2: sub_84C9342(mss, env.atmo2)
##
## THIS PORT HAS NO AUDIO LAYER, so the selection half is wired and the
## playback half is not. That is deliberate: Sacred.Sectors had a correct
## reader and a passing gate (sectorenv_check) but ZERO production callers, so
## the recovered environment never reached a running frame and the wiring
## table's "yes" for this link was not true of the game. Selecting and
## reporting it makes the link real and observable now; a sound layer later
## consumes `_sector_env` instead of re-deriving it.
##
## `_sector_now` starts at an impossible sector so the first frame counts as a
## change and the starting sector's environment is reported like any other.
var _sectors = null                                  ## Sacred.Sectors
var _sector_now := Vector2i(-1, -1)
var _sector_env := {}                                ## the current sector's env
var _weather_profile: Dictionary = {}
## A0: retail's cMSS equivalent -- one looping stream, swapped on the same
## sector-change condition _update_sector_env already implements. Id 0
## inherits (retail's own guard), a resolved-but-missing file warns once.
const MENU_MUSIC := 6700
var _music_player: AudioStreamPlayer
var _ambience_player: AudioStreamPlayer
var _climate := -1
var _ambience_id := -1
var _music_now := 0
var _movie_player: MoviePlayer
var _movies_enabled := true
var _movie_tree_was_paused := false
var _movie_music_was_paused := false
var _movie_cli := false
var _new_campaign_intro := false

# Plan 05-08: crowd benchmark. Opt-in only -- _has_crowd stays false unless
# --crowd= is literally present, so a bare "0" or a negative value still
# reaches the refuse-and-name-it path in _run_crowd() rather than silently
# doing nothing (T-05-44).
var _has_crowd := false
var _crowd_n := 0
var _crowd_arg := ""


var _boot_baseline_ms := 0
var _native_frame_ms := 0
var _live_elapsed := false
var _fixed_scene_seconds := 0.0
var _settle_stats: Dictionary = {"frames": 0}
## RP1 measurement scaffolding. Off by default so a delivered build prints
## nothing extra; pass --boot-phases to reproduce the baseline numbers.
var _boot_phases := false
## --trace-hero: print the hero's native cell when it changes. Screenshot-driven
## navigation cannot tell "walked 40 cells" from "walked 0", so a drive script
## that walks needs this anchor; it changes nothing but the log.
var _trace_hero := false
var _traced_cell := Vector2i(-2147483648, -2147483648)
## --walk-to=cx,cy: re-issue one click-to-move goal until the hero stands on it.
## A drive script cannot see the camera, so a fixed screen coordinate lands on a
## different cell after every step; a cell goal cannot drift. Debug harness only:
## it calls the same _session.move_command a click does.
var _walk_to := PathWindow.NO_GOAL
var _walk_to_frame := 0


func _boot_phase(label: String, value: int) -> void:
	if _boot_phases:
		print("boot-phase\t%s\t%dms" % [label, value])


func _ready() -> void:
	GameLog.start(GameLog.device_context())
	_android = OS.get_name() == "Android"
	_android_touch = _android
	if _android:
		get_tree().quit_on_go_back = false
		get_window().go_back_requested.connect(_on_android_back)
		_android_safe_area = DisplayServer.get_display_safe_area()
		# A 180° rotation moves the cutout without resizing the viewport.
		var insets := Timer.new()
		insets.process_mode = Node.PROCESS_MODE_ALWAYS
		insets.wait_time = 0.15
		insets.autostart = true
		insets.timeout.connect(_update_android_safe_area)
		add_child(insets)
	Input.joy_connection_changed.connect(_on_pad_connection_changed)
	_boot_baseline_ms = Time.get_ticks_msec()
	var argv := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	var prototype_type := 3
	var september_crt_state := -1
	var prototype_resume := ""
	var prototype_save := ""
	for argument: String in argv:
		if argument.begins_with("--armalion-character="):
			var value := argument.trim_prefix("--armalion-character=")
			prototype_type = value.to_int() if value.is_valid_int() else 0
		elif argument.begins_with("--armalion-crt-state="):
			var value := argument.trim_prefix("--armalion-crt-state=")
			september_crt_state = value.to_int() if value.is_valid_int() else -1
		elif argument.begins_with("--load="):
			prototype_resume = argument.trim_prefix("--load=")
		elif argument.begins_with("--save="):
			prototype_save = argument.trim_prefix("--save=")
	for argument: String in argv:
		var september := argument.begins_with("--armalion-september=")
		if not september and not argument.begins_with("--armalion-december="): continue
		if september and prototype_resume.is_empty() and (september_crt_state < 0 or september_crt_state > 0xffffffff):
			push_error("OpenHeilig: September startup requires the recorded --armalion-crt-state.")
			get_tree().quit(1)
			return
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		var play := preload("res://view/armalion_play.gd").new()
		var path := argument.substr(argument.find("=") + 1)
		var issue := play.start(path, prototype_type, prototype_resume, september_crt_state if september else -1)
		if not issue.is_empty():
			play.free()
			push_error("OpenHeilig: %s" % issue)
			get_tree().quit(1)
		else:
			add_child(play)
			if not prototype_save.is_empty():
				var failure := play.save_to(prototype_save)
				if not failure.is_empty(): push_error("OpenHeilig: %s" % failure)
				get_tree().quit(0 if failure.is_empty() else 1)
		return
	var install := Sacred.find_install()
	# A refused explicit --install= stays find_install()'s hard error (R0); a
	# windowed run with nothing found asks for the folder, as Android always does.
	var explicit_install := Array(argv).any(func(arg: String) -> bool: return arg.begins_with("--install="))
	if install.is_empty() and (_android or (DisplayServer.get_name() != "headless" and not explicit_install)):
		if (await _choose_game_data()).is_empty():
			get_tree().quit()
			return
		install = Sacred.find_install()
	if install.is_empty():
		push_error("OpenHeilig: no retail install found. Pass --install=/path/to/install, "
			+ "or write install_path into user://openheilig.cfg.")
		return

	_native_frame_ms = int(Time.get_unix_time_from_system() * 1000.0) - IsoCamera.INPUT_EPOCH_MS
	_live_elapsed = DisplayServer.get_name() != "headless" and "--fixed-fps" not in OS.get_cmdline_args()
	_boot_phases = "--boot-phases" in argv
	_trace_hero = "--trace-hero" in argv
	for arg in argv:
		if arg.begins_with("--walk-to="):
			var to := arg.trim_prefix("--walk-to=").split(",")
			if to.size() == 2 and to[0].is_valid_int() and to[1].is_valid_int():
				_walk_to = Vector2i(to[0].to_int(), to[1].to_int())
	# Resolve and validate the content profile before any archive or table opens.
	var mod_roots: Array[String] = []
	for arg in argv:
		if arg.begins_with("--mod="):
			mod_roots.append(arg.trim_prefix("--mod="))
	# U1: the user's retail config (~/.lgp/sacred/settings.cfg), read first:
	# it also names the GFXSTARTUP/GFXLOADING images (8099ADC/809A3C0).
	# A first-run profile has no ~/.lgp user file; retail starts from the
	# install template, so use it and report that origin (never as the user's).
	var windows_gold := Sacred.last_profile != null and Sacred.last_profile.family == InstallProfile.Family.WINDOWS_GOLD
	var user_settings := "" if windows_gold else OS.get_environment("HOME").path_join(".lgp/sacred/settings.cfg")
	_retail_settings = Sacred.SettingsCfg.load_startup(user_settings, install)
	PlayerSettings.initialize(_retail_settings, argv)
	_loading = RetailLoading.new(install)
	add_child(_loading)
	_loading.visibility_changed.connect(_update_cursor)
	# 8097A42: GFXSTARTUP from the first frame, bar at 0 with no text.
	var _tl := Time.get_ticks_msec()
	_loading.open(RetailLoading.setting_image(_retail_settings, "GFXSTARTUP"))
	if _boot_phases: _boot_phase("loading-open", Time.get_ticks_msec() - _tl)
	await _loading.direct(0.0, "")
	var loading := ContentLoading.new()
	add_child(loading)
	# Launch-to-first-UI. NOT the plan's input/loading feedback latency (<=100 ms):
	# this counts from engine start, including init and archive probing.
	# The plan bounds this at <=100 ms (release-plan:329); it is a different
	# quantity from settled-ms, which is when the world is ready.
	if _boot_phases:
		print("to-first-ui-ms=%d" % Time.get_ticks_msec())
	# The bar advances with the bytes hashed, up to retail's 50 below.
	var profile = await loading.prepare(install, mod_roots,
		func(share: float) -> void: _loading.direct(50.0 * share, ""))
	if _boot_phases: _boot_phase("content-verify", Time.get_ticks_msec() - _tl)
	loading.queue_free()
	if not is_inside_tree():
		return
	if profile == null:
		printerr("content profile: verification did not complete")
		get_tree().quit(1)
		return
	if not profile.ok():
		printerr("content profile: ", profile.error_text())
		get_tree().quit(1)
		return
	var profile_error := Sacred.Pak.configure_profile(profile)
	if profile_error != "":
		printerr("content profile: ", profile_error)
		get_tree().quit(1)
		return
	for diagnostic in profile.diagnostics():
		print("content profile: ", diagnostic)
	# Retail's direct startup draw after its type tables: 50, no text.
	await _loading.direct(50.0, "")

	var tiles_path := install.path_join("pak/tiles.pak")
	var tex_pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	_tex_pak_ref = tex_pak
	_install_ref = install
	# E2 baseline instrumentation: one line per boot phase, so a 46s cold boot
	# can be attributed instead of guessed. Remove once RP1 baselines are bound.
	var _boot_t0 := Time.get_ticks_msec()
	_world = Sacred.World.new(install.path_join("world"))
	_boot_phase("world", Time.get_ticks_msec() - _boot_t0)
	var world := _world
	if not (FileAccess.file_exists(Sacred.Pak.resolve(tiles_path)) and tex_pak.is_open() and world.is_open()):
		printerr("startup: required tiles/texture/world data could not be opened")
		get_tree().quit(1)
		return
	# Sacred's own pointer, straight from texture.pak. Cosmetic and non-fatal --
	# a failure warns and leaves the platform cursor. Skipped under --headless,
	# where there is no cursor to set and the scan would be pure waste.
	if DisplayServer.get_name() != "headless":
		var pointer := RetailCursor.apply(tex_pak)
		if pointer != null:
			var pointer_canvas := CanvasLayer.new()
			pointer_canvas.layer = 500
			add_child(pointer_canvas)
			_world_cursor = Sprite2D.new()
			_world_cursor.texture = pointer
			_world_cursor.centered = false
			_world_cursor.position = get_viewport().get_mouse_position()
			_world_cursor.hide()
			pointer_canvas.add_child(_world_cursor)
	_boot_phase("checkpoint-cursor", Time.get_ticks_msec() - _boot_baseline_ms)

	var _boot_t1 := Time.get_ticks_msec()
	var tiles := Sacred.Tiles.new(tiles_path)
	_boot_phase("tiles", Time.get_ticks_msec() - _boot_t1)
	var statics: Sacred.Statics
	var static_pak := Sacred.Pak.new(install.path_join("world/static.pak"))
	if static_pak.is_open():
		var _boot_t2 := Time.get_ticks_msec()
		statics = Sacred.Statics.new(static_pak)
		_boot_phase("statics", Time.get_ticks_msec() - _boot_t2)
	var mixed: Sacred.Mixed
	var mixed_pak := Sacred.Pak.new(install.path_join("pak/mixed.pak"))
	if mixed_pak.is_open():
		mixed = Sacred.Mixed.new(mixed_pak)
	var items: Sacred.Items = Sacred.Items.shared(install.path_join("pak/items.pak"))
	_shadow_items = items
	var _bt := Time.get_ticks_msec()
	_shadow_creatures = Sacred.Creatures.new(install.path_join("pak"))
	_boot_phase("creatures", Time.get_ticks_msec() - _bt)
	_shadow_statics = statics
	_bt = Time.get_ticks_msec()
	_records = RecordStore.new(items, mixed)
	_boot_phase("records", Time.get_ticks_msec() - _bt)
	# The per-cell OVERLAY TILE layer (row 695). 188 MB, so it is read by
	# handle and never bulk-loaded; a missing or unreadable file just means the
	# terrain draws without its overlays, exactly as it did before.
	var floor_pak := Sacred.Pak.new(install.path_join("world/floor.pak"))
	_boot_phase("checkpoint-floor-pak", Time.get_ticks_msec() - _boot_baseline_ms)
	if not floor_pak.is_open():
		floor_pak = null
	var _bt2 := Time.get_ticks_msec()
	var footprints: Sacred.Footprints = null
	if statics != null and items != null:
		footprints = Sacred.Footprints.new(statics, items)
	_boot_phase("footprints", Time.get_ticks_msec() - _bt2)
	var stats := "--stats" in argv
	var markers := "--markers" in argv
	var objects := not ("--noobjects" in argv)
	_show_player = not ("--noplayer" in argv)
	_hide_player_mesh = "--hideplayer" in argv
	# --noanim builds the identical hero rig and SKIPS the clip, so a capture
	# pair differs in exactly one variable. Same shape as --creatures-noanim,
	# and it exists because the clip-to-rig binding is MEASURED rather than
	# certain (row 609): a body whose clip splays it must still be drawable.
	_animate_player = not ("--noanim" in argv)
	_dress_player_enabled = not ("--nodress" in argv)
	# --spawn-loot=<defid>: drop a ground item at the hero's spawn cell so
	# the loot-view path (kill drop + pickup) is exercisable without a fight.
	# Debug only, same class as --spawn.
	for a in argv:
		if a.begins_with("--spawn-loot="):
			_spawn_loot_def = int(a.trim_prefix("--spawn-loot="))
	_wear_garments = "--dress-garments" in argv
	_show_hud = not ("--nohud" in argv)
	var retail_cfg = _retail_settings
	PlayerSettings.apply_retail(retail_cfg)
	_movies_enabled = not _android and "--no-movies" not in argv and retail_cfg.int_value("SHOWMOVIE", 1) != 0
	if not _android and "--movies" in argv:
		_movies_enabled = true
	for argument in argv:
		var movie_kind := ""
		var movie_value := ""
		for prefix in ["--movie=", "--movie-ui=", "--movie-native="]:
			if argument.begins_with(prefix):
				movie_kind = prefix
				movie_value = argument.trim_prefix(prefix)
				break
		if movie_kind != "":
			_movie_cli = true
			var problem := _request_movie(install, movie_kind, movie_value, &"cli")
			if problem != "":
				printerr("movie: ", problem)
				get_tree().quit(1)
			return
	for a in argv:
		if a.begins_with("--walk-route="):
			var route_name := a.trim_prefix("--walk-route=")
			if route_name == "supported-in-out":
				_supported_route = true
			else:
				printerr("walk-route\tunsupported=%s" % route_name)
				get_tree().quit(1)
				return
	var show_regions := "--regions" in argv
	# --flags1e: paint WldxEntry +0x1e as an overlay (row 708). Debug only.
	var show_flags1e := "--flags1e" in argv
	var show_classhi := "--classhi" in argv
	# --spawns: tint each sector by what its script spawn tables roll there
	# (rows 728-737). Built here rather than in SectorView so the view keeps
	# taking plain data and never opens a file of its own.
	var show_spawns := "--spawns" in argv
	_show_creatures = "--creatures" in argv
	# --npcs: the scripted cast at its real cells (rows 831-833). Independent of
	# --creatures on purpose -- one is retail placement, the other a seeded
	# stand-in, and mixing them in one flag would blur exactly that distinction.
	_show_npcs = "--npcs" in argv
	_run_quests = not ("--noquests" in argv)
	var exterior := "--exterior" in argv
	var hide_levels := 0
	for a in argv:
		if a.begins_with("--hidelevel="):
			for d in a.trim_prefix("--hidelevel=").split(","):
				hide_levels |= 1 << int(d)
	var only_flag := -1
	for a in argv:
		if a.begins_with("--onlyflag="):
			only_flag = int(a.trim_prefix("--onlyflag="))
	var sortcube := Vector2i(-1, -1)
	for a in argv:
		if a.begins_with("--sortcube="):
			var p := a.trim_prefix("--sortcube=").split(",")
			if p.size() == 2:
				sortcube = Vector2i(int(p[0]), int(p[1]))
	# Single-model mode. NAME is only ever looked up in the pak's own name
	# table by Models.index_of -- it is never joined into a path, and never
	# opened as a file.
	var grn_name := ""
	for a in argv:
		if a.begins_with("--grn="):
			grn_name = a.trim_prefix("--grn=")
	# --figure=NAME [--stage=skeleton|mesh|textured|equipped] -- the STAGED model
	# viewer. One model, no world, no streamer, and one layer added at a time, so
	# a fault is attributed to the layer that introduced it instead of being
	# guessed at from a 60-pixel character in a camp. --grn= renders geometry only
	# and never passes texture.pak; this route is where the skin and the equipment
	# are looked at.
	var figure_name := ""
	var figure_stage := "equipped"
	var figure_yaw := 270.0
	var figure_surface := -1
	for a in argv:
		if a.begins_with("--figure="):
			figure_name = a.trim_prefix("--figure=")
		elif a.begins_with("--stage="):
			figure_stage = a.trim_prefix("--stage=")
		elif a.begins_with("--surface="):
			figure_surface = int(a.trim_prefix("--surface="))
		elif a.begins_with("--figure-yaw="):
			figure_yaw = float(a.trim_prefix("--figure-yaw="))
	# Single-clip mode. NAME is only ever looked up in the pak's own name
	# table by Models.clip_index_of -- kind-scoped, never joined into a path.
	var clip_name := ""
	for a in argv:
		if a.begins_with("--clip="):
			clip_name = a.trim_prefix("--clip=")
	# Task 2 counterfactual, the Godot-side twin of grn_tagwalk.py's
	# --falsify=N applied to the clip path: displaces the clip record's
	# base offset by N bytes before its count fields are read, so a real
	# desync can be shown to collapse the decode on this side too.
	var clip_falsify := 0
	for a in argv:
		if a.begins_with("--clip-falsify="):
			clip_falsify = int(a.trim_prefix("--clip-falsify="))
	# 05-12 Task 1: --anim=NAME, valid only alongside --grn=NAME -- it
	# plays NAME on the single-mesh rig --grn= already builds. NAME is
	# resolved through Models.clip_index_of, the identical kind-scoped
	# lookup --clip= uses, so it can never silently land on a mesh entry.
	var anim_name := ""
	for a in argv:
		if a.begins_with("--anim="):
			anim_name = a.trim_prefix("--anim=")
	var native_motion := -1
	for a in argv:
		if a.begins_with("--motion="):
			var value := a.trim_prefix("--motion=")
			if not value.is_valid_int() or int(value) < 0 or int(value) >= 256:
				printerr("motion\t--motion requires an integer enum in 0..255")
				get_tree().quit(1)
				return
			native_motion = int(value)
	if native_motion >= 0 and (grn_name.is_empty() or not anim_name.is_empty()):
		printerr("motion\tuse --motion with --grn, without --anim")
		get_tree().quit(1)
		return
	# 05-12 Task 2 counterfactual: deliberately breaks the clip-bone-name to
	# model-bone-name join build_animation() performs, to show that join is
	# load-bearing. "offset" resolves to find_bone(name) PLUS ONE; "drop"
	# skips the name lookup and binds every track to skeleton bone 0. Empty
	# is the normal, correct join and is what --anim= uses by default.
	var anim_falsify := ""
	for a in argv:
		if a.begins_with("--anim-falsify="):
			anim_falsify = a.trim_prefix("--anim-falsify=")
	# Explicit source-clock origin makes calendar-dependent native input
	# qualification reproducible without changing a retail process or pose.
	for a in argv:
		if a.begins_with("--input-clock="):
			_input_clock_start = float(a.trim_prefix("--input-clock="))
	# 05-12 Task 2: settles, in GDScript, which within-file mapping (directory
	for a in argv:
		if a.begins_with("--export-sera="):
			_export_sera = true
			_export_sera_path = a.trim_prefix("--export-sera=")
	# rather than cited from planning, against the bone's own stored rest
	# translation (decoded by different code from a different structure).
	var anim_key_report := ""
	for a in argv:
		if a.begins_with("--anim-key-report="):
			anim_key_report = a.trim_prefix("--anim-key-report=")
	# 05-12 Task 2: measures whether a clip's skeleton and the model's
	# skeleton are the SAME rig -- matched by exact bone NAME only, never by
	# index, never by parent_effective shape, never by the record's id.
	# --equip=PREFIX[,PREFIX...] draws every mesh whose name begins with any of
	# the prefixes on ONE shared pose -- the R1.4 demonstration (row 741). The
	# set is explicit rather than inferred: "GLAD" alone names 80 meshes, every
	# armour variant the Gladiator has, and overlaying all of them at once is
	# not an outfit. `--equip=GLADIATOR.GRN,GLAD_SA5` is a body plus one set.
	var equip_spec := ""
	for a in argv:
		if a.begins_with("--equip="):
			equip_spec = a.trim_prefix("--equip=")

	var anim_rigcheck := ""
	for a in argv:
		if a.begins_with("--anim-rigcheck="):
			anim_rigcheck = a.trim_prefix("--anim-rigcheck=")
	# --anim-riganchor=NAME runs the SAME measurement re-anchored at ANIM_ANCHOR.
	# It does not revise --anim-rigcheck=, whose REFUTED verdict (row 609) stands
	# as measured for file-root anchoring; it tests row 609's own named structural
	# explanation for that refutation -- an extra coordinate-alignment bone above
	# Bip01 present in the mesh file and absent from the clip file -- by removing
	# the differing root chain from both sides instead of the threshold from the
	# test. Same epsilon, same control, same verdict rule.
	for a in argv:
		if a.begins_with("--anim-riganchor="):
			anim_rigcheck = a.trim_prefix("--anim-riganchor=")
			_anim_rig_anchor = ANIM_ANCHOR
	for a in argv:
		if a.begins_with("--tickhz="):
			_tick_hz = clampi(int(a.trim_prefix("--tickhz=")), 1, 240)
		elif a.begins_with("--actor-probe="):
			_probe_ticks = int(a.trim_prefix("--actor-probe="))
		elif a.begins_with("--probe-route="):
			_probe_route = a.trim_prefix("--probe-route=")
		elif a.begins_with("--record="):
			_record_path = a.trim_prefix("--record=")
		elif a.begins_with("--replay="):
			_replay_path = a.trim_prefix("--replay=")
		elif a.begins_with("--dump="):
			_dump_path = a.trim_prefix("--dump=")
		elif a.begins_with("--autoplay="):
			_autoplay_ticks = int(a.trim_prefix("--autoplay="))
		elif a.begins_with("--spawn="):
			var p := a.trim_prefix("--spawn=").split(",")
			if p.size() == 2:
				_spawn_override = Vector2(float(p[0]), float(p[1]))
				_has_spawn_override = true
		elif a.begins_with("--falsify-mode="):
			_falsify_mode = a.trim_prefix("--falsify-mode=")
		elif a.begins_with("--falsify="):
			_falsify_tick = int(a.trim_prefix("--falsify="))
		elif a.begins_with("--scenario="):
			_scenario_requested = true
			_scenario_name = a.trim_prefix("--scenario=")
		elif a.begins_with("--scenario-run-id="):
			_scenario_run_id = a.trim_prefix("--scenario-run-id=")
		elif a.begins_with("--checkpoint-out="):
			_checkpoint_path = a.trim_prefix("--checkpoint-out=")
		elif a.begins_with("--checkpoint-ref="):
			_checkpoint_ref = a.trim_prefix("--checkpoint-ref=")
		elif a.begins_with("--save="):
			_save_path = a.trim_prefix("--save=")
		elif a.begins_with("--load="):
			_load_path = a.trim_prefix("--load=")
		elif a.begins_with("--ui-scale="):
			# M1: scale the text surfaces (inventory panel) for readability.
			_ui_scale = clampf(float(a.trim_prefix("--ui-scale=")), 0.5, 3.0)
		elif a.begins_with("--campaign="):
			# G2: the Underworld campaign's class data lives under
			# bin/addon/<class> (its own startcode/vectoren); its start
			# fingerprint is cell 6265,3864 for every class.
			_campaign = a.trim_prefix("--campaign=")
		elif a.begins_with("--class="):
			# G1: select the playable class; the template resolves from the
			# class's own templates by CharacterType (see _apply_retail_start).
			_start_class = a.trim_prefix("--class=")
		elif a.begins_with("--difficulty="):
			_difficulty = a.trim_prefix("--difficulty=").to_int()
		elif a.begins_with("--hero="):
			# P2: import a retail hero save (.pax) instead of the start
			# template -- level, XP, gold and skill points come with the file.
			_hero_path = a.trim_prefix("--hero=")
		elif a.begins_with("--crowd="):
			_has_crowd = true
			_crowd_arg = a.trim_prefix("--crowd=")
			_crowd_n = int(_crowd_arg)

	_registry = ActorRegistry.new()
	_sim = Sim.new(_tick_hz)
	if statics != null:
		_sim.interior = Interior.new(world, statics,
			Sacred.Triggers.new(install.path_join("world/triggers.pak")), _shadow_items, _shadow_creatures)

	# Resolve explicit scenario identity before mode dispatch. An empty flag
	# is not ordinary play, and a route without required captures is refused.
	if not _scenario_requested and (_checkpoint_path != "" or _checkpoint_ref != "" \
			or _scenario_run_id != ""):
		push_error("scenario: checkpoint/run identity flags require --scenario")
		get_tree().quit(1)
		return
	if _scenario_requested:
		# Scenario runs are a determinism harness: drive the sim from the fixed tick,
		# never the wall clock. Without this, _live_elapsed stays on whenever
		# --fixed-fps isn't seen in get_cmdline_args(), reintroducing run-to-run jitter.
		_live_elapsed = false
		if _scenario_name.is_empty() or _checkpoint_path.is_empty() or _scenario_run_id.is_empty():
			push_error("scenario requires nonempty --scenario, --checkpoint-out and --scenario-run-id")
			get_tree().quit(1)
			return
		for argument: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
			if argument.begins_with("--drive=") or argument.begins_with("--shots=") \
					or argument.begins_with("--drive-out=") or argument.begins_with("--drive-clock="):
				push_error("scenario: input/shot timeline is owned by the manifest; overrides are refused")
				get_tree().quit(1)
				return
		if not _checkpoint_path.is_absolute_path() or _checkpoint_path.begins_with("res://") \
				or _checkpoint_path.begins_with("user://"):
			push_error("scenario: checkpoint output must be an explicit private absolute path")
			get_tree().quit(1)
			return
		_checkpoint_path = _checkpoint_path.simplify_path()
		var checkout := ProjectSettings.globalize_path("res://").trim_suffix("/")
		if _checkpoint_path == checkout or _checkpoint_path.begins_with(checkout + "/"):
			push_error("scenario: capture artifacts must stay outside the engine checkout")
			get_tree().quit(1)
			return
		var manifest := _load_scenario_manifest("res://tools/scenarios.json")
		var definitions: Variant = manifest.get("scenarios")
		if not definitions is Array or definitions.is_empty():
			push_error("scenario: empty/malformed manifest selection")
			get_tree().quit(1)
			return
		var selected: Dictionary = {}
		var names: Dictionary = {}
		for definition: Variant in definitions:
			if not definition is Dictionary:
				push_error("scenario: malformed definition")
				get_tree().quit(1)
				return
			var error := ScenarioCheckpoint.validate_scenario(definition)
			if error != "" or names.has(definition.get("name")):
				push_error("scenario: %s" % (error if error != "" else "duplicate name"))
				get_tree().quit(1)
				return
			names[definition["name"]] = true
			if definition["name"] == _scenario_name:
				selected = definition
		if selected.is_empty() or selected["class"] != _start_class or selected["campaign"] != _campaign:
			push_error("scenario: unknown route or selected class/campaign mismatch")
			get_tree().quit(1)
			return
		_scenario_route = selected["route"]
		_scenario_checkpoints = selected["checkpoints"]
		_scenario_steps = selected["steps"]
		for time: Variant in selected["shots_ms"]:
			_scenario_shots.append(int(time))
		if selected.has("freeze_anim"):
			_scenario_freeze_at = float(selected["freeze_anim"])
		print("scenario\tname=%s\troute=%s\tsteps=%d\tshots=%d\tout=%s" % [
			_scenario_name, _scenario_route, _scenario_steps.size(),
			_scenario_shots.size(), _checkpoint_path])

	# Streaming mode otherwise prints nothing at all, so a successful run and a
	# silently-failed one look identical from the terminal.
	print("OpenHeilig\t%s" % install)
	# R0: the profile is DECLARED at startup, gaps included -- a Windows tree
	# whose UI tables cannot be read announces that here, not as a mid-render
	# missing-table error.
	if Sacred.last_profile != null:
		print(Sacred.last_profile.summary_line())
		for gap in Sacred.last_profile.capability_gaps:
			push_warning("install capability gap: %s" % gap)
	print("  world\t%d of %d sectors present, %dx%d grid" % [
		world.count(), world.size.x * world.size.y, world.size.x, world.size.y])
	print("  tiles\t%d records -> %d textures" % [tiles.count(), tex_pak.count()])
	print("  statics\t%s\titems\t%s\trecords\t%s" % [
		"%d" % statics.count() if statics else "unavailable",
		"%d interior, %d levelled" % [items.count(), items.level_count()] if items else "unavailable",
		"%d" % _records.count() if _records.is_open() else "unavailable"])
	print("  sim\ttick %d Hz\tr_sim %.0f\tr_render %.0f\tr_load %.0f\tordered %s" % [
		_tick_hz, Sim.R_SIM, Sim.R_RENDER, Sim.R_LOAD,
		Sim.R_SIM < Sim.R_RENDER and Sim.R_RENDER < Sim.R_LOAD])
	_boot_phase("content-block-cumulative", Time.get_ticks_msec() - _boot_baseline_ms)
	if _boot_phases:
		print("boot-phase\tarchive-read\t%.1fms\t%d bytes\tdecode+logic\t%.1fms" % [
			Sacred.Pak.read_usec / 1000.0, Sacred.Pak.read_bytes,
			(Time.get_ticks_msec() - _boot_baseline_ms) - Sacred.Pak.read_usec / 1000.0])

	# Before every mode branch below, because the record/replay and crowd paths
	# each return without reaching the streaming block and each read start_cell.
	for a in argv:
		if a.begins_with("--fight="):
			push_error("--fight uses a retired quest74 contract; use ordinary hostile clicks")
			get_tree().quit(1)
			return
	var boot_request: Dictionary = CampaignStart.pending
	CampaignStart.pending = {}
	if boot_request.has("load"):
		_load_path = str(boot_request["load"])
	if not _load_path.is_empty():
		var load_selection := _select_saved_campaign(_load_path)
		if not load_selection.is_empty():
			push_error(load_selection)
			get_tree().quit(1)
			return
	var maintainer_start := _scenario_requested or _save_path != "" or _load_path != "" \
		or Drive.wanted(argv) or "--new-game" in argv or "--drawcalls" in argv \
		or _region_arg() != Vector3i.ZERO or _probe_ticks > 0 or figure_name != "" \
		or _has_crowd or _record_path != "" or _replay_path != ""
	for argument: String in argv:
		if argument.begins_with("--shot=") or argument.begins_with("--export-sera="):
			maintainer_start = true
	if boot_request.get("main_menu", false):
		maintainer_start = false
	# The application is started: the startup screen gives way to the menu,
	# or to the maintainer mode that owns the frame from here.
	var _bt_cur := Time.get_ticks_msec() if _boot_phases else 0
	_loading.close()
	# Finish the loading layer's platform-pointer ownership before claiming it.
	if DisplayServer.get_name() != "headless":
		_cursor = RetailCursor.new()
		add_child(_cursor)
		if not _cursor.configure(tex_pak):
			push_warning("retail cursor data unavailable; retaining the platform pointer")
			_cursor.queue_free()
			_cursor = null
		else:
			_update_cursor()
	if _bt_cur != 0:
		_boot_phase("pre-cursor", Time.get_ticks_msec() - _bt_cur)
	if not maintainer_start:
		_build_persistence_panel()
		_ui_paused = true
		_open_main_menu()
		await boot_choice_ready
		_main_menu.queue_free()
		_main_menu = null
		# Stay paused until the world is settled (cleared at startup-ready): a
		# clock advancing under the loading screen desyncs restored corpse FX.
	var _bt_rs := Time.get_ticks_msec() if _boot_phases else 0
	if _session == null and not _apply_retail_start(install):
		get_tree().quit(1)
		return
	if _bt_rs != 0:
		_boot_phase("pre-retail-start", Time.get_ticks_msec() - _bt_rs)
	_player_type = _resolve_player_type()

	if figure_name != "":
		await _show_figure(install, figure_name, figure_stage, anim_name, figure_yaw, figure_surface)
		return

	if equip_spec != "":
		await _show_equip(install, equip_spec, anim_name)
		return

	if grn_name != "":
		await _show_model(install, grn_name, anim_name, anim_falsify, anim_key_report, anim_rigcheck, native_motion)
		return

	if clip_name != "":
		_show_clip(install, clip_name, clip_falsify)
		return

	if "--window-probe" in argv:
		_window_probe(world)
		return

	if "--interior-probe" in argv:
		_interior_probe(world, statics, items)
		return

	if "--follow-probe" in argv:
		_follow_probe()
		return

	if "--level-census" in argv:
		_level_census(items)
		return

	var family_scan := ""
	for a in argv:
		if a.begins_with("--family-scan="):
			family_scan = a.trim_prefix("--family-scan=")
	if family_scan != "":
		_family_scan(world, statics, items, family_scan.split(",", false))
		return


	if _has_crowd:
		await _run_crowd(install, world, tex_pak, tiles, statics, mixed, items)
		return

	if _record_path != "" or _replay_path != "":
		await _run_record_or_replay(world, install, tex_pak, tiles, statics, mixed, items, footprints)
		return

	# cEngine (80AFCDE): GFXLOADING, "Initializing" at 0. The menu's New
	# Game / Load handlers already opened it when the player chose.
	var _bt_views := Time.get_ticks_msec() if _boot_phases else 0
	if not _loading.visible:
		_loading.open(RetailLoading.setting_image(_retail_settings, "GFXLOADING"))
		await _loading.step(0, "Initializing")
	await _loading.step(30, "Views")
	_cam = IsoCamera.new()
	_cam.tap_only_emulated = _android
	_cam.cell_limit = Vector2(world.size) * SECT
	_cam.world_input_blocked = _world_input_blocked
	add_child(_cam)
	if is_finite(_input_clock_start):
		_cam.set_input_clock(_input_clock_start)
	elif _live_elapsed:
		_cam.frame_input_clock = _native_input_seconds

	_view = SectorView.new()
	_view.name = "SectorView"
	_view.setup(_cam, tex_pak, tiles, world, statics, mixed, items, {
		"stats": stats, "markers": markers, "objects": objects,
		"interior": _sim.interior, "regions": show_regions, "flags1e": show_flags1e, "classhi": show_classhi, "exterior": exterior, "hide_levels": hide_levels,
		"spawns": _spawn_tiers(install) if show_spawns else {},
		"only_flag": only_flag, "sortcube": sortcube,
		"floor_pak": floor_pak,
	})
	_view.sector_built.connect(_draw_scripted_objects.bind(_view, install))
	add_child(_view)
	var detail := _retail_settings.native_corpse_detail()
	if not detail.has("error"):
		_view._floor_view.configure_loot_sparkles(tex_pak, int(detail["corpse_detail"]))
	if _bt_views != 0:
		_boot_phase("pre-views", Time.get_ticks_msec() - _bt_views)

	# F3 overlay. Hidden until pressed, so captures and gates see the frame
	# they saw before it existed. Preloaded rather than named as a global
	# class -- see the script header.
	_debug_overlay = DebugOverlayScript.new()
	_debug_overlay.setup(_cam, _view, _sim, _registry)
	_debug_overlay.preferences(bool(PlayerSettings.active["diagnostics"]), bool(PlayerSettings.active["compact_hud"]))
	if "--overlay" in argv: _debug_overlay.visible = true
	# --sample-frames writes per-frame percentiles to user://frame_samples.json.
	# Off by default: a normal run must not pay for it or write the file.
	var sample_window: int = -1
	for argument: String in argv:
		if argument == "--sample-frames":
			sample_window = 0
		elif argument.begins_with("--sample-frames="):
			sample_window = maxi(1, argument.split("=")[1].to_int())
	if sample_window >= 0:
		_frame_sampler = FrameSampler.new()
		# N shortens the window; a full E3 run leaves it at 1800 frames.
		if sample_window > 0:
			_frame_sampler.sample = sample_window
		# --sample-from=ready measures the LOAD phase deliberately; the default
		# opens at settle and measures driven gameplay. Report which was used.
		if "--sample-from=ready" in argv:
			_frame_sampler.start()
	add_child(_debug_overlay)

	var region := _region_arg()

	# Plan 04-03: the player, spawned on real walkable ground exactly like
	# _run_record_or_replay's own Walkable/_resolve_spawn/_registry.spawn/
	# _sim.walk= sequence -- never a second implementation of spawn
	# derivation. Non-fatal on failure, matching the cursor's cosmetic degrade:
	# streaming mode drew nothing extra before this plan and keeps doing so
	# rather than aborting a run that has no walkable ground to stand on.
	#
	# Gated to the true default-streaming case only (no fixed region, no
	# --actor-probe=) -- both of those modes are pre-existing, self-contained
	# regression harnesses (28672-quad/63-texture region count; --actor-probe='s
	# id1..id19 fixed set and its PROBE_FOCUS-relative order/bands lines) that
	# assume nothing else occupies the registry or the frame. Spawning the
	# player there would not just shift ids, it would put an extra actor at
	# PROBE_FOCUS's own sector and change _actor_probe's band COUNTS, which
	# are geometric (in_radius().size()), not id-keyed. "The fixed region
	# mode, the single-model mode, the probe -- the camera keeps behaving
	# exactly as it does today" (plan 04-03 Task 2) states this as the
	# intended shape for those modes.
	if region == Vector3i.ZERO and _probe_ticks <= 0:
		var _bt_ig := Time.get_ticks_msec() if _boot_phases else 0
		_build_persistence_panel()
		if _boot_phases:
			_boot_phase("pre-panel", Time.get_ticks_msec() - _bt_ig)
		var _bt_ig2 := Time.get_ticks_msec() if _boot_phases else 0
		await _loading.step(60, "Initgame")
		if _bt_ig2 != 0:
			_boot_phase("pre-step-initgame", Time.get_ticks_msec() - _bt_ig2)
		if _load_path != "":
			# cEngine "Loading savegame" 95, then the save reader (80CCA20) with
			# a3=1: the GFXLOADING screen and its label stay. Only the in-game
			# load (80B803E, a3=0) swaps to PAK\LOADGAME.BMP and a textless bar.
			await _loading.step(95, "Loading savegame")
			var load_error := _load_session(_load_path)
			if load_error != "":
				push_error(load_error)
				get_tree().quit(1)
				return
			await _loading.step(95, "Loading savegame")
			_restored_on_boot = true
		# Startup selection precedes class/template/world derivation.
		var _bt_spawn := Time.get_ticks_msec() if _boot_phases else 0
		var walk := Walkable.new(world)
		walk.interior = _sim.interior
		if walk.interior != null:
			walk.support_layer = _retail_start_layer
			walk.support_ref = walk.interior.initial_support_ref(
				_retail_start, _player_type, _retail_start_layer)
		var spawn := _resolve_spawn(walk)
		if _bt_spawn != 0:
			_boot_phase("pre-spawn", Time.get_ticks_msec() - _bt_spawn)
		if spawn.is_empty():
			push_warning("player: no walkable spawn cell found -- drawing nothing")
		else:
			var player_cell: Vector2 = spawn["cell"]
			# S0: the session OWNS the authoritative state. The hero's HP is
			# derived inside new_game() from the template's (STK, REPHY) pair
			# -- the same derivation the renderless check exercises, so both
			# paths produce identical state by construction. _registry/
			# _quest_log/_player_id remain as aliases for the many call sites
			# that predate the session; they are the same objects.
			# Scenario/checkpoint runs are a determinism harness: seed the ambient
			# sim from a fixed rng_state + clock instead of the wall clock and
			# Godot's random global seed, so repeat runs are bit-identical.
			if _scenario_requested:
				GameSession.deterministic_ambient_rng = 1
				GameSession.deterministic_ambient_clock_ms = 0
			var _bt_session := Time.get_ticks_msec()
			if _session == null:
				_session = GameSession.new_game(install, player_cell, _hero_path,
					_start_template, _difficulty, _campaign)
			else:
				player_cell = _session.player_cell
			_boot_phase("session", Time.get_ticks_msec() - _bt_session)
			var _bt_tail := Time.get_ticks_msec() if _boot_phases else 0
			if _session.error != "":
				push_error(_session.error)
				get_tree().quit(1)
				return
			# F1: retail's Seraphim WALKS on entry (the tutorial's opening
			# walk; the gate's 4 s retail frame is from a followed camera ~1
			# cell south). --opening-walk=<dx,dy> scripts the same walk so
			# both frames come from the same walked state. Default off.
			if not _restored_on_boot and _opening_walk != Vector2i.ZERO:
				_session.move_command(Vector2i(int(player_cell.x), int(player_cell.y)) + _opening_walk)
			_registry = _session.registry
			_bind_loot_events()
			_quest_log = _session.quest_log
			# The session owns its own Sim, which knows nothing about the
			# interior built above -- dropping it here silently moved the
			# start scene outside the chapel (start_scene_gate FAIL, world
			# band 98.51% vs the 11.00% baseline). Carry it over.
			var carried_interior := _sim.interior
			_sim = _session.sim
			_debug_overlay.setup(_cam, _view, _sim, _registry)
			_sim.interior = carried_interior
			if _sim.interior == null:
				push_error("session cutover: interior lost -- the start scene will render outside")
			_player_id = _session.player_id
			print("player\thp=%d\tderived=session new_game (%s)" % [
				_session.player_hp, _session.start_template])
			_sim.focus_actor_id = _player_id
			if not _restored_on_boot:
				_sim.walk = walk
				walk.bind_chests(_session._source_bootstrap.objects, _session.native_items())
				_path_window = PathWindow.new(walk)
				_sim.path_window = _path_window
			else:
				_path_window = _sim.path_window
			_cam.move_click.connect(_on_move_click)
			_cam.move_steer.connect(_on_move_steer)
			_cam.steer_released.connect(_on_steer_released)
			_cam.primary_interaction = _on_primary_interaction
			_cam.world_input_blocked = _world_input_blocked
			if _sim.interior != null and not _restored_on_boot:
				_sim.interior.place_focus(player_cell, _player_type, _retail_start_layer)
				var player := _registry.get_actor(_player_id)
				player.support_ref = _sim.interior.support_ref()
				player.support_layer = _sim.interior.support_layer()
				walk.support_ref = player.support_ref
				walk.support_layer = player.support_layer
			if not _restored_on_boot:
				var _bt_step := Time.get_ticks_msec() if _boot_phases else 0
				await _loading.step(70, "Initquest")
				if _bt_step != 0:
					_boot_phase("tail-step-initquest", Time.get_ticks_msec() - _bt_step)
			var _bt_dlg := Time.get_ticks_msec() if _boot_phases else 0
			_initialize_dialogue_runtime(install)
			if _bt_dlg != 0:
				_boot_phase("tail-dialogue", Time.get_ticks_msec() - _bt_dlg)
			if not _restored_on_boot:
				var _bt_step2 := Time.get_ticks_msec() if _boot_phases else 0
				await _loading.step(90, "Openquest")
				if _bt_step2 != 0:
					_boot_phase("tail-step-openquest", Time.get_ticks_msec() - _bt_step2)
			if not _restored_on_boot:
				var _bt_mat := Time.get_ticks_msec() if _boot_phases else 0
				var materialization_error := _session.materialize_source_actors(9)
				if _bt_mat != 0:
					_boot_phase("tail-materialize", Time.get_ticks_msec() - _bt_mat)
				if materialization_error != "":
					push_error(materialization_error)
					get_tree().quit(1)
					return
			# C2 debug: drop the requested item at the spawn so the loot-view
			# path photographs without a fight.
			if _spawn_loot_def > 0 and _session != null:
				var drop := Vector2i(int(player_cell.x) + 2, int(player_cell.y))
				var iid := _session.spawn_item_ground(_spawn_loot_def, drop)
				_loot_dirty = iid > 0
				print("loot\tspawned=%d\tdef=%d\tcell=%d,%d"
					% [iid, _spawn_loot_def, drop.x, drop.y])
			print("spawn\tcell=%.6f,%.6f\tclass=%d\tcomponent=%d\tsectors=%d" % [
				player_cell.x, player_cell.y, spawn["class"], spawn["component"], spawn["sectors"]])
			# The models pak is opened whenever ANY rig is wanted, not only when
			# the player is drawn. --noplayer is what every capture runbook passes
			# (row 616's settle race), so hanging the NPC and creature builds off
			# _show_player would make them silently absent from exactly the runs
			# that photograph them.
			var _bt_rig := Time.get_ticks_msec() if _boot_phases else 0
			var models: Sacred.Models = Sacred.Models.shared(install.path_join("pak/models.pak"))
			if _show_player:
				if models != null:
					# texture.pak, exactly as the creature and NPC builds below
					# pass it. Without it PlayerView documents its own result as
					# "clay", and clay is what the hero was: measured on the same
					# model, 0 coloured pixels in the world against 1364 once the
					# pak is passed. Every other rig in the world already got it;
					# the player was the one rig that did not.
					_player_view = PlayerView.new(models, _player_model,
						tex_pak, items.texture_of(_player_type) if items != null else -1)
					if _player_view.node != null:
						add_child(_player_view.node)
						_player_view.configure_actor(_player_type, items, _shadow_creatures)
						_player_shadow_heading = _player_view.initial_shadow_heading
						_player_shadow_last_facing = _registry.get_actor(_player_id).facing
						if _hide_player_mesh:
							_player_view.set_shown(false)
						print("player\tmodel=%s\tindex=%d\tverts=%d\ttris=%d" % [
							_player_model, _player_view.model_index,
							_player_view.vertex_count, _player_view.triangle_count])
						_dress_player(install, models, items)
						_animate_hero(models)
			if _bt_rig != 0:
				_boot_phase("tail-player-rig", Time.get_ticks_msec() - _bt_rig)
			if _bt_tail != 0:
				_boot_phase("tail-session", Time.get_ticks_msec() - _bt_tail)
			var _bt_hud := Time.get_ticks_msec()
			_build_hud(tex_pak)
			_build_sector_env(install)
			_boot_phase("hud+env", Time.get_ticks_msec() - _bt_hud)
			# _run_quests is in this list because the quest cast is rigs like any
			# other: without the light they build and render as black cut-outs,
			# which reads as a placement bug rather than a lighting one.
			if _show_player or _show_creatures or _show_npcs or _run_quests:
				_ensure_rig_light()
			await _loading.step(98, "Scripts")
			var _bt_cast := Time.get_ticks_msec()
			if not _restored_on_boot:
				if _show_creatures and models != null:
					_build_creatures(install, models, player_cell)
					if _boot_phases: _boot_phase("cast-creatures", Time.get_ticks_msec() - _bt_cast)
				if _show_npcs and models != null:
					_build_npcs(install, models, player_cell)
					if _boot_phases: _boot_phase("cast-npcs", Time.get_ticks_msec() - _bt_cast)
				if models != null:
					_build_quest_cast(install, models, items, tex_pak)
					if _boot_phases: _boot_phase("cast-quest", Time.get_ticks_msec() - _bt_cast)
					_scripted_models = models
					if _scenario_requested:
						# Determinism harness: complete every boot rig mount (and its
						# authored-listener sim write) before the timeline starts.
						await _spawn_sector_views(_registry.ids(), _scripted_models, items, tex_pak)
					else:
						_spawn_sector_views(_registry.ids(), _scripted_models, items, tex_pak)
					if _boot_phases: _boot_phase("cast-sector-views", Time.get_ticks_msec() - _bt_cast)
			_boot_phase("cast+views", Time.get_ticks_msec() - _bt_cast)

	if region != Vector3i.ZERO:
		await _view.load_region(region.x, region.y, region.z)
	else:
		_cam.set_zoom_index(1)   # middle of Sacred's three steps
		_cam.look_at_cell(_session.player_cell if _restored_on_boot else start_cell)
	for arg in argv:
		if arg.begins_with("--zoom="):
			_cam.set_zoom_index(int(arg.trim_prefix("--zoom=")))
		elif arg.begins_with("--at="):
			var p := arg.trim_prefix("--at=").split(",")
			if p.size() == 2:
				_cam.look_at_cell(Vector2(float(p[0]), float(p[1])))
		elif arg.begins_with("--sector="):
			var p := arg.trim_prefix("--sector=").split(",")
			if p.size() == 2:
				_cam.look_at_cell((Vector2(float(p[0]), float(p[1])) + Vector2(0.5, 0.5)) * SECT)
	if _restored_on_boot:
		var started := Time.get_ticks_msec()
		_reconcile_restored_session(false)
		_boot_phase("restore+views", Time.get_ticks_msec() - started)
	var at := _cam.world_to_cell(Vector2(_cam.position.x, _cam.position.y))
	print("  view\tcell %d,%d (sector %d,%d)\tzoom %d\t%s%s" % [
		at.x, at.y, at.x / SECT, at.y / SECT, _cam.size,
		"fixed region" if region != Vector3i.ZERO else "streaming",
		"\tmarkers on" if markers else ""])
	if _session != null:
		# The source clock stays paused until the real camera/world has a
		# presented floor target. Restored live FX must never acknowledge
		# their canvas lifetime against a not-yet-published generation.
		_boot_phase("pre-settle-cumulative", Time.get_ticks_msec() - _boot_baseline_ms)
		# Construct the first weapon preview and art texture under the loading
		# screen. The live HUD reads the same loadout if it changes after play.
		if _hud != null:
			_sync_hud_loadout(_session.hud_state())
		_prepare_opening_rigs()
		await _loading.step(100, "Ready")
		if not await _pump_until_settled():
			return
		_boot_phase("settled-cumulative", Time.get_ticks_msec() - _boot_baseline_ms)
		var corpse_mount := _mount_native_corpse_consumers()
		if corpse_mount != "":
			push_error(corpse_mount)
			get_tree().quit(1)
			return
		var corpse_sync: Dictionary = _native_corpse_fx_view.sync(_native_corpse_fx.effects()) \
			if _native_corpse_fx_view != null else {"ok": true}
		if corpse_sync.has("error"):
			push_error(str(corpse_sync["error"]))
			get_tree().quit(1)
			return
		var spell_sync := _sync_positioned_fx()
		if not spell_sync.is_empty():
			push_error(spell_sync)
			get_tree().quit(1)
			return
		if not await _pump_until_settled():
			return
		_startup_ready = true
		# Wall clock to the settled world: the loading/prefetch budget F3 asks about.
		if _boot_phases:
			print("settled-ms=%d" % Time.get_ticks_msec())
			print("boot-counter\tpak-opens\t%d" % Sacred.Pak.opens)
			print("boot-counter\tpak-reads\t%d" % Sacred.Pak.read_calls)
			print("boot-counter\tpak-read-bytes\t%d" % Sacred.Pak.read_bytes)
			print("boot-counter\titems-builds\t%d" % Sacred.Items.builds)
			print("boot-counter\tspawn-levels-builds\t%d" % Sacred.SpawnLevels.builds)
		# Started here, not in _ready: loading and sector building happen before
		# this point, so a window opened earlier measures the load phase and can
		# close before a driven timeline issues its first step.
		if _frame_sampler != null:
			_frame_sampler.start()
		_ui_paused = false
		if _restored_on_boot and _load_path.is_empty():
			_open_persistence("pause")
		_checkpoint_made = true
		if _export_sera:
			_export_pending = true
	# The engine is ready and the world presented: the game frame replaces
	# the loading screen (every harness mode falls through here as well).
	_loading.close()
	if _new_campaign_intro:
		var intro_error := _request_movie(_install_ref, "--movie-native=", "1", &"campaign")
		if not intro_error.is_empty():
			push_warning("Ancaria opening movie: " + intro_error)
	if _session == null:
		_ui_paused = false
	if _probe_ticks > 0:
		await _actor_probe(_probe_ticks, _probe_route)
	elif _scenario_name != "":
		# E1: scenario dispatch is BEFORE Drive.wanted() because a scenario
		# run passes --shots= for its own captures, and Drive.wanted() would
		# otherwise claim the run and bypass the checkpoint entirely --
		# exactly what the first verification run showed.
		await _run_scenario()
	elif _save_path != "" or _load_path != "":
		await _run_save_or_load()
	elif Drive.wanted(OS.get_cmdline_user_args() + OS.get_cmdline_args()):
		# --drive=/--shots= hand the streamed world to drive.gd, which owns the
		# timeline, the captures and the quit. Without this branch those flags
		# are parsed by nobody, _maybe_screenshot() sees no --shot= and returns
		# at once, and the process streams forever at 99% CPU until an outer
		# timeout kills it with no PNG written -- which is exactly how this
		# harness broke.
		var result: Dictionary = await Drive.run(self, OS.get_cmdline_user_args() + OS.get_cmdline_args())
		if not result["ok"]:
			push_error("drive: %s" % result["error"])
		get_tree().quit(0 if result["ok"] else 1)
	else:
		await _maybe_screenshot()


## Scenario definitions and ordered capture envelopes are schema 2. Old
## pre-input checkpoints cannot be silently interpreted as per-image state.
func _load_scenario_manifest(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("scenario: cannot open manifest %s (%s)" % [
			path, error_string(FileAccess.get_open_error())])
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("scenario: %s is not a JSON object" % path)
		return {}
	if parsed.get("schema") != ScenarioCheckpoint.SCHEMA:
		push_error("scenario: unsupported manifest schema -- refusing to guess the format")
		return {}
	return parsed


## Explicit --save/--load capture routes bypass boot UI, not source contracts.
## Load was staged before source opening; Save rejects empty snapshots and
## exits after its optional capture. They are not evidence of player UI paths.
func _run_save_or_load() -> void:
	if _session == null or _player_id == ActorRegistry.INVALID_ID or _quest_log == null:
		push_error("save/load: no authoritative game session")
		get_tree().quit(1)
		return
	if _save_path != "":
		var snap := _session.snapshot()
		if snap.is_empty():
			push_error("save: authoritative snapshot was refused")
			get_tree().quit(1)
			return
		var err: String = SaveStore.save(_save_path, snap)
		if err != "":
			push_error("save: %s" % err)
			get_tree().quit(1)
			return
		print("save\twritten=%s\tactors=%d\tquests=%d\ttick=%d" % [
			_save_path, snap["actors"].size(), snap["quest_states"].size(),
			snap["tick"]])
		await _maybe_screenshot()
		get_tree().quit()
		return
	var p := _registry.get_actor(_player_id)
	print("load\trestored=%s\tcell=%.6f,%.6f\thp=%d\tquests=%d" % [
		_load_path, p.cell.x, p.cell.y, p.hp, _quest_log.vars().size()])
	await _maybe_screenshot()
func _build_persistence_panel() -> void:
	if _persistence_panel != null:
		return
	_persistence_panel = PersistencePanel.new()
	_persistence_panel.layer = 200
	add_child(_persistence_panel)
	_persistence_panel.save_requested.connect(_on_save_requested)
	_persistence_panel.load_requested.connect(_on_load_requested)
	_persistence_panel.continue_requested.connect(_on_continue_requested)
	_persistence_panel.new_game_requested.connect(_on_new_game_requested)
	_persistence_panel.install_path = _install_ref
	# configure() is the panel's only expensive step (RetailChrome theme, button
	# art, settings/campaign sub-panels -- measured 211 of the 234 ms boot cost).
	# Defer it to first display: the object and its signal wiring exist now, so
	# every .visible check and menu_returned connection keeps working, but a boot
	# that never opens the persistence menu does not pay for the chrome.
	_persistence_panel.tex_pak = _tex_pak_ref
	_persistence_panel.main_menu_requested.connect(_return_to_main_menu)
	_persistence_panel.settings_applied.connect(_apply_player_settings)
	_persistence_panel.data_import_requested.connect(_replace_game_data)


func _choose_game_data() -> String:
	_retail_data_setup = RetailDataSetup.new()
	add_child(_retail_data_setup)
	var selected: String = await _retail_data_setup.finished
	_retail_data_setup.queue_free()
	_retail_data_setup = null
	return selected


func _replace_game_data() -> void:
	if _retail_data_setup != null: return
	_persistence_panel.hide()
	if (await _choose_game_data()).is_empty():
		_persistence_panel.show()
		return
	get_tree().reload_current_scene()


## Retail's boot menu (view/main_menu.gd); its sub-windows run the existing
## campaign, load and settings flows on the persistence panel.
func _open_main_menu() -> void:
	# 84FB034 sends MSS event12/2; 84CAF66 selects MENU_ADDON (6700).
	_play_music(6700)
	_main_menu = MainMenu.new(_install_ref, _tex_pak_ref)
	add_child(_main_menu)
	_play_music(MENU_MUSIC)
	for gap: String in _main_menu.missing:
		push_warning("main menu: unresolved %s" % gap)
	_main_menu.campaign_requested.connect(func(campaign: String) -> void:
		_persistence_panel.open_from_menu("campaign", _save_slots(), campaign))
	_main_menu.load_requested.connect(func() -> void: _persistence_panel.open_from_menu("load", _save_slots()))
	_main_menu.options_requested.connect(func() -> void: _persistence_panel.open_from_menu("settings", _save_slots()))
	_main_menu.movie_requested.connect(func(id: int) -> void:
		var problem := _request_movie(_install_ref, "--movie-native=", str(id), &"main_menu")
		if problem != "":
			_main_menu.show_movie_error(problem)
			push_warning("main menu movie %d: %s" % [id, problem]))
	_main_menu.quit_requested.connect(get_tree().quit)
	_persistence_panel.menu_returned.connect(_main_menu.show_items)

const QUICK_SLOT := "user://quicksave/quick.json"
const POTION_KEYS := {KEY_SPACE: 0, KEY_Q: 3, KEY_W: 1, KEY_E: 2, KEY_R: 4}

func _save_slots() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if FileAccess.file_exists(QUICK_SLOT):
		rows.append({"path": QUICK_SLOT,"label": "Quicksave","modified": FileAccess.get_modified_time(QUICK_SLOT)})
	for path: String in SaveStore.list_slots():
		rows.append({"path": path, "label": path.get_file().get_basename(),
			"modified": FileAccess.get_modified_time(path)})
	return rows

func _inventory_open() -> bool:
	return _inventory_panel != null and _inventory_panel.visible

func _help_context() -> int:
	if _persistence_panel != null and _persistence_panel.visible: return 0
	if _world_map != null and _world_map.visible: return 6
	if _inventory_open(): return 2
	return 0 if _world_input_blocked() else 1

func _sync_ui_input_gate() -> void:
	if _android_actions != null:
		_android_actions.visible = _startup_ready and not _world_input_blocked()
	if _area_map != null and _hud.compact_hud and _overview_holds == 0:
		_sync_overview_visibility()
	if _hud != null:
		_hud.hints_blocked = _world_input_blocked()
		if _hud._help_screen != null and _hud._help_screen.visible:
			var context := _help_context()
			if context != 0: _hud._help_screen.show_context(context)
			else: _hud._help_screen.hide()
	if _dialogue_view != null:
		var enabled: bool = not _android_suspended and not _ui_paused and not _inventory_open() \
			and not (_hero_panel != null and _hero_panel.visible) and not (_world_map != null and _world_map.visible)
		# The retail opening frame still shows the taskbar's passive Log book hint.
		if _hud != null and enabled and _dialogue_view.visible and (_persistence_panel == null or not _persistence_panel.visible):
			_hud.hints_blocked = Rect2(Vector2.ZERO, _dialogue_view.size).has_point(_dialogue_view.get_local_mouse_position())
		if enabled:
			_dialogue_view.reconcile_hardware_release()
		_dialogue_view.set_process_input(enabled)
	if _inventory_panel != null:
		_inventory_panel.set_process_unhandled_key_input(
			not _ui_paused and (_inventory_open() or not _world_input_blocked()))

func _open_persistence(mode: String) -> void:
	_ui_paused = true
	if _inventory_panel != null:
		_inventory_panel.visible = false
	if _hero_panel != null: _hero_panel.visible = false
	_persistence_panel.open(mode, _save_slots(), _session != null, _session != null)
	_sync_ui_input_gate()

func _on_new_game_requested() -> void:
	if _startup_ready or _session != null:
		_persistence_panel.show_error("New Game is only available at startup")
		return
	if not _persistence_panel.start_selection.is_empty():
		var selection: Dictionary = _persistence_panel.start_selection
		var reason := CampaignStart.validate(selection, _install_ref)
		if not reason.is_empty():
			_persistence_panel.show_error(reason)
			return
		_campaign = selection["campaign"]
		_start_class = selection["class"]
		_difficulty = selection["difficulty"]
		_hero_path = selection["hero_path"]
		# Choosing builds the engine: GFXLOADING appears at once (80AFCDE).
		await _open_engine_loading()
		if not _apply_retail_start(_install_ref):
			_loading.close()
			_persistence_panel.show_error("The selected hero's start could not be resolved.")
			return
		# The session converts the authored cell center to native world coordinates.
		var spawn := Vector2(_retail_start) + Vector2(0.5, 0.5)
		var candidate := GameSession.new_game(_install_ref, spawn, _hero_path, _start_template, _difficulty, _campaign)
		if not candidate.error.is_empty():
			_loading.close()
			_persistence_panel.show_error(candidate.error)
			return
		_session = candidate
		_new_campaign_intro = _movies_enabled and _campaign.is_empty()
	_persistence_panel.close()
	boot_choice_ready.emit()

func _on_continue_requested() -> void:
	if _session == null or not _startup_ready:
		_persistence_panel.show_error("There is no ready session to continue")
		return
	_persistence_panel.close()
	_ui_paused = false
	_release_restored_hardware()
	_sync_ui_input_gate()

func _on_save_requested(path: String) -> void:
	if path == QUICK_SLOT:
		_persistence_panel.show_error("The quickslot is reserved for F9.")
		return
	if _session == null or not _startup_ready:
		_persistence_panel.show_error("There is no ready session to save")
		return
	var problem := await _write_save(path, _session.snapshot())
	if problem != "":
		_persistence_panel.show_error(problem)
		return
	_persistence_panel.open("pause", _save_slots(), true, true)
	_persistence_panel.show_success("Saved: " + path)

## cEngine::save (80C9FC6) shows PAK\SAVEGAME.BMP for every save, autosave
## included, stepping its stage table; the port's stages are its two phases.
## Harness hosts without a screen write directly.
func _write_save(path: String, snapshot: Dictionary) -> String:
	if snapshot.is_empty():
		return _session.error if _session != null and not _session.error.is_empty() else "The authoritative snapshot was refused"
	if _loading != null:
		_loading.open("SAVEGAME.BMP")
		await _loading.direct(RetailLoading.SAVE_STAGES["Init"], "Init")
		await _loading.direct(RetailLoading.SAVE_STAGES["Hdd"], "Hdd")
	var problem := SaveStore.save(path, snapshot)
	if _loading != null:
		_loading.close()
	return problem

## GFXLOADING at "Initializing" 0, presented before the blocking build.
func _open_engine_loading() -> void:
	_loading.open(RetailLoading.setting_image(_retail_settings, "GFXLOADING"))
	await _loading.step(0, "Initializing")

func _mount_dialogue_runtime(session: GameSession, ordinary_birth: bool) -> String:
	if not _run_quests:
		return ""
	var base := "bin/addon" if session.campaign == "underworld" else "bin"
	var dir := session.install.path_join(base).path_join(session.start_class)
	var cast := session.quest_log
	cast.bind_runtime(session)
	session.region19_surface_sampler = MorphBurstView.sample
	var _bt_m0 := Time.get_ticks_msec() if _boot_phases else 0
	var start := Sacred.Startcode.new(dir)
	if _bt_m0 != 0:
		_boot_phase("mount-startcode", Time.get_ticks_msec() - _bt_m0)
	cast.quest_origin = start.start_cell
	var _bt_m1 := Time.get_ticks_msec() if _boot_phases else 0
	var resources := Sacred.Resources.for_install(session.install)
	if _bt_m1 != 0:
		_boot_phase("mount-resources", Time.get_ticks_msec() - _bt_m1)
	var _bt_m2 := Time.get_ticks_msec() if _boot_phases else 0
	var runtime := DialogueRuntime.new(dir, cast, resources)
	if not runtime.bootstrap(start):
		return "dialogue bootstrap: %s" % runtime.last_error
	if _bt_m2 != 0:
		_boot_phase("mount-runtime", Time.get_ticks_msec() - _bt_m2)
	session.dialogue_runtime = runtime
	if ordinary_birth and session.campaign.is_empty() and session.start_class == "type_npc_seraphim":
		if session.sim.interior == null:
			return "ordinary corpse producer census requires the actual static/world mount"
		var _bt_m3 := Time.get_ticks_msec() if _boot_phases else 0
		var admission: Dictionary = preload("res://world/source_object_population.gd").certify_ordinary(
			session._source_bootstrap, runtime.vm, runtime.table, runtime.code,
			session.sim.interior._statics, session._native_items, session.native_source_context,
			runtime.boot_records, runtime.boot_code)
		if _bt_m3 != 0:
			_boot_phase("mount-certify", Time.get_ticks_msec() - _bt_m3)
		# The census consumed the stashed decode; release it so the session does
		# not retain the full StartCode decode + bytes after mount.
		runtime.boot_records = []
		runtime.boot_code = PackedByteArray()
		if admission.has("error"):
			return str(admission["error"])
	return ""

func _load_session(path: String, validate_only: bool = false) -> String:
	var snapshot := SaveStore.load(path, GameSession.SCHEMA)
	if snapshot.is_empty():
		return "No usable composite-schema save at %s (missing, unreadable or invalid)" % path
	return _restore_snapshot(snapshot, validate_only)

func _restore_snapshot(snapshot: Dictionary, validate_only: bool = false) -> String:
	# Candidate-only bootstrap installs owned definitions for validation. No
	# opening quest, source tick, movie, sound or presentation is dispatched.
	var saved_class: Variant = snapshot.get("start_class")
	var saved_campaign: Variant = snapshot.get("campaign", "")
	if not CampaignStart.CLASSES.has(saved_class) or saved_campaign not in ["", "underworld"]:
		return "Save campaign or hero identity is invalid."
	var template := _start_template if saved_class == _start_class else ""
	if template.is_empty():
		for file: String in _list_ptx(_install_ref.path_join("templates")):
			var hero := Sacred.Hero.new(_install_ref.path_join("templates").path_join(file))
			if hero.found and hero.class_dir() == saved_class:
				template = file
				break
	if template.is_empty():
		return "The saved hero's template is unavailable."
	var ambient: Variant = snapshot.get("ambient_source")
	if not ambient is Dictionary or not (ambient.get("difficulty") is int or ambient.get("difficulty") is float):
		return "Save difficulty is invalid."
	var candidate := GameSession.restore_candidate(_install_ref, template, saved_campaign,
		int(ambient["difficulty"]))
	if candidate.error != "":
		return candidate.error
	if _sim == null or _sim.interior == null:
		return "Load requires the mounted world/support owner"
	# Keep mutable triggers/focus isolated as well as registry/script/items.
	# A late candidate refusal cannot change the currently presented session.
	candidate.sim.interior = Interior.new(_world, _sim.interior._statics,
		Sacred.Triggers.new(_install_ref.path_join("world/triggers.pak")),
		_shadow_items, _shadow_creatures)
	var walk := Walkable.new(_world)
	walk.interior = candidate.sim.interior
	walk.bind_chests(candidate._source_bootstrap.objects, _shadow_items)
	candidate.sim.walk = walk
	candidate.sim.path_window = PathWindow.new(walk)
	candidate.sim.focus_actor_id = candidate.player_id
	var problem := _mount_dialogue_runtime(candidate, false)
	if problem == "":
		problem = candidate.restore(snapshot)
	if problem == "" and not validate_only:
		problem = candidate.materialize_romata()
	if problem != "":
		return problem
	if validate_only:
		return ""
	if _view != null:
		_teleport_view.clear(_view)
		_meteor_view.clear(_view)
	if _session != null and _session.meteor_fall.is_connected(_on_meteor_fall):
		_session.meteor_fall.disconnect(_on_meteor_fall)
	if is_instance_valid(_native_corpse_audio):
		_native_corpse_audio.dispose()
		_native_corpse_audio.queue_free()
		_native_corpse_audio = null
	_native_corpse_last_tick = -1
	_set_native_pistol_light(Vector3.INF)
	_session = candidate
	_registry = candidate.registry
	_bind_loot_events()
	_quest_log = candidate.quest_log
	_quest_cast = candidate.quest_log
	_sim = candidate.sim
	if _debug_overlay != null: _debug_overlay.setup(_cam, _view, _sim, _registry)
	_path_window = candidate.sim.path_window
	_player_id = candidate.player_id
	if _view != null:
		var previous := _view._interior
		var changed := Callable(_view, "_on_trigger_state_changed")
		if previous != null and previous.state_changed.is_connected(changed):
			previous.state_changed.disconnect(changed)
		_view._interior = candidate.sim.interior
		candidate.sim.interior.state_changed.connect(changed)
		_view.refresh_material_13()
		_view._admission_revision += 1
		for run: Dictionary in _view._object_data.values():
			_view._apply_run_admission(run)
	return ""

func _on_load_requested(path: String, quick: bool = false) -> void:
	if not _startup_ready and _view == null:
		await _open_engine_loading()
		var validation := _load_session(path, true)
		if not validation.is_empty():
			_loading.close()
			_persistence_panel.show_error(validation)
			return
		var reason := _select_saved_campaign(path)
		if not reason.is_empty():
			_loading.close()
			_persistence_panel.show_error(reason)
			return
		_load_path = path
		_persistence_panel.close()
		boot_choice_ready.emit()
		return
	if quick and not FileAccess.file_exists(path):
		_hud.show_line("No quicksave yet.")
		return
	var metadata := SaveStore.load(path, GameSession.SCHEMA)
	if metadata.is_empty():
		_report_load_error("Save is unreadable or invalid.", quick)
		return
	if _startup_ready and (metadata.get("start_class", "") != _start_class or metadata.get("campaign", "") != _campaign):
		var reason := _restore_snapshot(metadata, true)
		if not reason.is_empty():
			_report_load_error(reason, quick)
			return
		CampaignStart.pending = {"load": path}
		var status := get_tree().reload_current_scene()
		if status != OK:
			CampaignStart.pending = {}
			_report_load_error(error_string(status), quick)
		return
	# The save reader (80CCA20) draws PAK\LOADGAME.BMP, progress without text.
	if not quick:
		_loading.open("LOADGAME.BMP")
		await _loading.direct(0.0, "")
	var problem := _restore_snapshot(metadata)
	if problem != "":
		if not quick: _loading.close()
		_report_load_error(problem, quick)
		return
	if not _startup_ready:
		_restored_on_boot = true
		_persistence_panel.close()
		boot_choice_ready.emit()
		return
	_reconcile_restored_session()
	if quick:
		_hud.show_line("Quickload")
		return
	await _loading.direct(100.0, "")
	_loading.close()
	_persistence_panel.open("pause", _save_slots(), true, true)
	_persistence_panel.show_success("Loaded: %s. Continue resumes without acknowledging source dialogue." % path)


func _report_load_error(reason: String, quick: bool) -> void:
	if quick: _hud.show_line("Quickload: " + reason)
	else: _persistence_panel.show_error(reason)

func _select_saved_campaign(path: String) -> String:
	var saved := SaveStore.load(path, GameSession.SCHEMA)
	if saved.is_empty() or not CampaignStart.CLASSES.has(saved.get("start_class")) \
			or saved.get("campaign", "") not in ["", "underworld"]:
		return "The save does not contain a valid campaign and hero."
	_start_class = saved["start_class"]
	_campaign = saved.get("campaign", "")
	_difficulty = int(saved.get("ambient_source", {}).get("difficulty", 0))
	return ""


func _return_to_main_menu() -> void:
	CampaignStart.pending = {"main_menu": true}
	get_tree().reload_current_scene()

func _release_restored_hardware() -> void:
	if _session == null or _pad_steering or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	var actor := _session.local_move_actor()
	# direct_movement retains the last physical phase, not a live button intent.
	if actor != null and actor.local_command_direct and actor.heading != Vector2.ZERO:
		_session.end_steering()
	_held_move_active = false

func _reconcile_restored_session(reset_camera := true) -> void:
	_discard_opening_rigs()
	_pad_steering = false
	_stop_pad_steering()
	_scenario_visual_frozen = false
	_hero_dead_reported = false
	_tracked_enemy = ActorRegistry.INVALID_ID
	_mouse_attack_target = ActorRegistry.INVALID_ID
	_owns_stationary_press = false
	_last_camera_tick = -1
	var actor := _registry.get_actor(_player_id)
	if reset_camera and actor != null and _cam != null:
		_cam.look_at_cell(actor.cell)
		_cam.follow_world(actor.native_movement.world_position)
	_restore_actor_views()
	for trigger: String in _container_views:
		if trigger == QuestCast.REGION22_DOOR_TRIGGER: continue
		var object: PlayerView = _container_views[trigger]["view"]
		if object == null or not is_instance_valid(object.node):
			continue
		var opened: bool = _container_views[trigger]["record"].get("model", 0) != GameSession.HERO_CHEST \
			and _session.opened_containers.has(trigger)
		if opened or (object.node as ModelView).anim_length > 0.0:
			_play_stash_open(object, true, opened)
	if _script_presentation != null:
		var presentation_parent := _script_presentation.get_parent()
		presentation_parent.remove_child(_script_presentation)
		_script_presentation.queue_free()
		_script_presentation = ScriptPresentation.new()
		presentation_parent.add_child(_script_presentation)
		var ui := UiElements.new(_install_ref, _tex_pak_ref)
		var admission: Dictionary = _script_presentation.configure_retail(
			_install_ref, _retail_settings, ui)
		if not admission["ok"]:
			push_error("restored script presentation: %s" % admission["error"])
			get_tree().quit(1)
			return
	if _dialogue_view != null:
		_dialogue_view.bind_runtime(_session.dialogue_runtime)
		_dialogue_view.restore_presentation()
	_reconcile_item_views(true)
	if _area_map != null: _area_map.configure(_world, _session, _tex_pak_ref)
	if actor != null:
		_sync_hud_health(actor)
	_sector_now = Vector2i(-1, -1)
	_fight_music_active = false
	_fight_cooldown = 0.0
	_release_restored_hardware()
	_sync_ui_input_gate()
	if _startup_ready:
		var corpse_mount := _mount_native_corpse_consumers()
		if corpse_mount != "":
			push_error(corpse_mount)
			get_tree().quit(1)
			return
		var spell_sync := _sync_positioned_fx()
		if not spell_sync.is_empty():
			push_error(spell_sync)
			get_tree().quit(1)

func _reconcile_item_views(force: bool = false) -> void:
	if _session == null:
		return
	if not force and _last_item_revision == _session.items.revision:
		return
	_last_item_revision = _session.items.revision
	# Retire all obsolete worn/socket meshes before exact-instance attachment.
	# Only the hero's own equipment (or body type) changes her rig; any other
	# item event (sector scripts arming spawned NPCs, ground loot) used to
	# rebuild it too, a ~0.4 s stall while walking into new sectors.
	var hero := _registry.get_actor(_player_id)
	var dress_key := "%d:%d" % [_session.items.equipment_revision(_player_id),
		hero.native_type if hero != null else 0]
	if _show_player and _player_view != null and (force or dress_key != _last_hero_dress_key):
		_last_hero_dress_key = dress_key
		if is_instance_valid(_player_view.node):
			_player_view.node.queue_free()
		var actor := hero
		_player_view = PlayerView.new(_session.native_models(), _player_model, _tex_pak_ref,
			_shadow_items.texture_of(actor.native_type))
		if _player_view.node != null:
			add_child(_player_view.node)
			_player_view.configure_actor(actor.native_type, _shadow_items, _shadow_creatures)
			_player_shadow_heading = _player_view.initial_shadow_heading
			_player_shadow_last_facing = actor.facing
			_player_view.set_shown(not _hide_player_mesh)
			_dress_player(_install_ref, _session.native_models(), _shadow_items)
			_player_view.update(actor.cell)
			_face_player(actor)
			_drive_hero_action(actor)
			if _native_pistol_light_position.is_finite():
				_player_view.update_native_pistol_light(_native_pistol_light_position)
			_update_hud_portrait()
	if force:
		for view: PlayerView in _loot_views.values():
			if is_instance_valid(view.node):
				view.node.queue_free()
		_loot_views.clear()
	_sync_loot_views()
	_refresh_inventory()
	_sync_hud_health(_registry.get_actor(_player_id))

func _refresh_inventory() -> void:
	if _inventory_open() and _session != null:
		var hero := _registry.get_actor(_player_id)
		_inventory_panel.refresh(_session.inventory_rows(), _player_id,
			hero.native_type if hero != null else 1, _session.native_models(),
			_session.native_items(), _session.native_weapons())
		if hero != null:
			_inventory_panel.set_character_text(_session.character_text())

func _on_inventory_open_changed(opened: bool) -> void:
	_refresh_inventory()
	_sync_ui_input_gate()
	# LGP cMSS event14/subtype2/verb1 selects the inventory's open/close cue.
	if _startup_ready and _retail_settings != null and _retail_settings.wants_sound():
		var problem := _play_sound_slot(7111 if opened else 7112, false, 0.5)
		if not problem.is_empty():
			push_warning("inventory sound: " + problem)

func _on_equip_requested(instance_id: int, slot: int) -> void:
	var problem := _session.equip_item(instance_id, slot)
	_inventory_panel.show_error(problem)
	if problem.is_empty():
		_reconcile_item_views()

func _on_unequip_requested(instance_id: int) -> void:
	var problem := _session.unequip_item(instance_id)
	_inventory_panel.show_error(problem)
	if problem.is_empty():
		_reconcile_item_views()

func _on_inventory_place_requested(instance_id: int, cell: Vector2i) -> void:
	var problem := _session.place_inventory_item(instance_id, cell)
	_inventory_panel.show_error(problem)
	if problem.is_empty():
		_reconcile_item_views()

func _on_inventory_autosort_requested(by_rows: bool) -> void:
	var problem := _session.autosort_inventory(by_rows)
	_inventory_panel.show_error(problem)
	if problem.is_empty():
		_reconcile_item_views()

func _on_drop_requested(instance_id: int) -> void:
	var actor := _registry.get_actor(_player_id)
	if actor == null:
		_inventory_panel.show_error("The player actor is unavailable")
		return
	var problem := _session.drop_item(instance_id, Vector2i(floori(actor.cell.x), floori(actor.cell.y)))
	_inventory_panel.show_error(problem)
	if problem.is_empty():
		_reconcile_item_views()

func _on_merchant_interaction(actor_id: int, refusal: String) -> void:
	if not refusal.is_empty():
		_show_world_refusal({"ok": false, "error": refusal})
		return
	if _world_input_blocked():
		return
	_open_exchange_panel()
	_merchant_panel.open(actor_id, _session.hero_gold, _merchant_rows(actor_id))

func _open_exchange_panel() -> void:
	if _merchant_panel == null:
		_merchant_panel = MerchantPanel.new()
		add_child(_merchant_panel)
		_merchant_panel.checkout_requested.connect(_on_merchant_checkout)
		_merchant_panel.storage_requested.connect(_on_storage_transfer)
		_merchant_panel.closed.connect(_on_hero_panel_closed)
	_ui_paused = true
	_sync_ui_input_gate()

func _on_hero_chest_opened() -> void:
	_open_exchange_panel()
	_merchant_panel.open(0, _session.hero_gold, _storage_rows(), true)

func _storage_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for item: ItemInstances.Instance in _session.items.all_instances():
		if item.owner_id != _player_id or item.definition_id in GameSession.InventoryGrid.COSMETIC_HAIR: continue
		if item.location in [ItemInstances.Location.HERO_CHEST, ItemInstances.Location.INVENTORY]:
			rows.append({"id": item.instance_id, "label": _session.item_label(item),
				"tab": 0 if item.location == ItemInstances.Location.HERO_CHEST else 3})
	return rows

func _on_storage_transfer(id: int, withdraw: bool) -> void:
	var reason := _session.transfer_chest_item(id, withdraw)
	_merchant_panel.refresh(_session.hero_gold, _storage_rows(), reason)

func _merchant_rows(actor_id: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for item: ItemInstances.Instance in _session.items.all_instances():
		if item.location != ItemInstances.Location.INVENTORY: continue
		var buying := item.owner_id == actor_id
		if not buying and item.owner_id != _player_id: continue
		var price := _session.merchant_price(actor_id, item.instance_id, buying)
		if price < 0: continue
		var label := _session.item_label(item)
		if label.is_empty(): label = _session.native_items().name_of(item.definition_id)
		rows.append({"id": item.instance_id, "label": label, "price": price,
			"tab": int(item.native_state["inventory_owner_ref"]) - 20 if buying else 3})
	return rows

func _on_merchant_checkout(actor_id: int, item_id: int, buying: bool, price: int) -> void:
	if not _merchant_panel.visible or actor_id != _merchant_panel.merchant_id: return
	var problem := _session.merchant_checkout(actor_id, item_id, buying, price)
	_merchant_panel.refresh(_session.hero_gold, _merchant_rows(actor_id), problem if not problem.is_empty() \
		else ("%s for %d gold." % ["Bought" if buying else "Sold", price]))
	if problem.is_empty():
		_refresh_inventory()
		_hud_elapsed = 1.0

func _show_world_refusal(result: Dictionary) -> void:
	if _hud != null and not result.get("ok", false):
		_hud.show_line(str(result.get("error", "Command refused")))
	if not result.get("ok", false):
		print("world-refusal\t%s" % str(result.get("error", "Command refused")))



## The authoritative-state dictionary SaveState consumes: the session's own
## objects when one exists (default streaming path), else the raw members
## (modes that predate the session -- probe, record/replay, fixed region).
func _session_dict() -> Dictionary:
	if _session != null:
		return _session._as_session_dict()
	return {"registry": _registry, "quest_log": _quest_log,
		"player_id": _player_id, "tick": _sim.tick, "tick_hz": _tick_hz, "sim": _sim}


func _run_scenario() -> void:
	if _session == null or _player_id == ActorRegistry.INVALID_ID \
			or _quest_log == null or not _checkpoint_made:
		push_error("scenario: no authoritative new-game state")
		get_tree().quit(1)
		return
	if not _hero_path.is_empty() or not _save_path.is_empty() or not _load_path.is_empty() \
			or _has_spawn_override or _opening_walk != Vector2i.ZERO or _hide_player_mesh:
		push_error("scenario: undeclared hero/save/spawn/opening/hidden-hero input changes route identity")
		get_tree().quit(1)
		return
	var hero := Sacred.Hero.new(_session.install.path_join("templates").path_join(_start_template))
	if not hero.found or hero.attributes().size() < 4 or hero.class_dir() != _start_class:
		push_error("scenario: selected retail hero template is missing/invalid; no fallback qualification")
		get_tree().quit(1)
		return
	_scenario_identity = {
		"engine_root": ProjectSettings.globalize_path("res://").trim_suffix("/"),
		"install_root": _session.install,
		"profile": _session.content_identity(),
		"class": _start_class, "campaign": _campaign, "template": _start_template,
	}
	var declared_freeze: Variant = null if is_nan(_scenario_freeze_at) else _scenario_freeze_at
	if _checkpoint_ref != "":
		_scenario_reference = _read_json(_checkpoint_ref)
		var reference_error := ScenarioCheckpoint.reference_error(_scenario_reference, {
			"identity": _scenario_identity, "scenario": _scenario_name,
			"route": _scenario_route, "steps": _scenario_steps,
			"shots_ms": _scenario_shots, "freeze_anim": declared_freeze})
		if reference_error != "":
			push_error("scenario: %s" % reference_error)
			get_tree().quit(1)
			return
	if not is_nan(_scenario_freeze_at):
		if not _scenario_steps.is_empty():
			push_error("scenario: refusing to freeze a moving route")
			get_tree().quit(1)
			return
		if _player_view != null and _player_view.node is ModelView:
			(_player_view.node as ModelView).freeze_anim(_scenario_freeze_at)
		for id: int in _scripted_views:
			var model := _scripted_views[id].node as ModelView
			if model != null:
				model.freeze_anim(_scenario_freeze_at)
		_scenario_visual_frozen = true
	# Hermetic gate viewport: saved player window settings must not alter the
	# declared qualification surface (drive.gd RETAIL_W/H). Force a windowed
	# 1024x768 at 1:1 content scale for the scenario run only, and let the
	# resize settle before Drive.run measures the viewport.
	var gate_window := (Engine.get_main_loop() as SceneTree).root
	gate_window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	gate_window.content_scale_factor = 1.0
	gate_window.mode = Window.MODE_WINDOWED
	gate_window.size = Vector2i(Drive.RETAIL_W, Drive.RETAIL_H)
	await get_tree().process_frame
	await get_tree().process_frame
	var script := ""
	for step: Dictionary in _scenario_steps:
		script += "%d %s %s; " % [int(step["ms"]), step["verb"],
			" ".join(PackedStringArray(step["args"]))]
	var result: Dictionary = await Drive.run(self, [
		"--drive=" + script,
		"--shots=" + ",".join(_scenario_shots.map(func(time: int) -> String: return str(time))),
		"--drive-out=" + _checkpoint_path.get_base_dir(), "--drive-clock=frames", "--settle-frames=600"],
		_scenario_before_capture)
	var envelope := {
		"schema": ScenarioCheckpoint.SCHEMA, "run_id": _scenario_run_id,
		"identity": _scenario_identity, "scenario": _scenario_name,
		"route": _scenario_route, "steps": _scenario_steps,
		"shots_ms": _scenario_shots,
		"freeze_anim": null if is_nan(_scenario_freeze_at) else _scenario_freeze_at,
		"complete": result["ok"], "captures": result.get("captures", []),
	}
	var error := ScenarioCheckpoint.save_envelope(_checkpoint_path, envelope)
	if error != "":
		push_error("scenario: required envelope write failed: %s" % error)
		get_tree().quit(1)
		return
	if not result["ok"]:
		push_error("scenario: %s" % result["error"])
		get_tree().quit(1)
		return
	print("scenario\tcheckpoint=%s\tcaptures=%d\tcomplete=true" % [
		_checkpoint_path, result["captures"].size()])
	get_tree().quit()


func _scenario_before_capture(context: Dictionary) -> Dictionary:
	var checkpoint := ScenarioCheckpoint.new()
	var error := checkpoint.capture(self)
	if error == "":
		error = checkpoint.expect(_scenario_checkpoints.get(str(context["shot_ms"]), {}),
			_scenario_initial_cell)
	if error != "":
		return {"error": "shot %d: %s" % [context["shot_ms"], error]}
	if context["shot_ms"] == 0 and context["completed_steps"] == 0:
		_scenario_initial_cell = Vector2(checkpoint.state["player_cell"][0],
			checkpoint.state["player_cell"][1])
	var capture := context.duplicate()
	capture["state"] = checkpoint.state
	if not _scenario_reference.is_empty():
		var reference: Variant = _scenario_reference["captures"][_scenario_capture_index]
		if not ScenarioCheckpoint.matches_json(capture, reference):
			return {"error": "shot %d: state/time/input reference mismatch" % context["shot_ms"]}
	_scenario_capture_index += 1
	print("scenario\tshot=%d\tat=%d\tsteps=%d\tsim_tick=%d\tcell=%s" % [
		context["shot_ms"], context["at_ms"], context["completed_steps"],
		checkpoint.state["sim_tick"], str(checkpoint.state["player_cell"])])
	return {"state": checkpoint.state}

func _initialize_dialogue_runtime(install: String) -> void:
	if _session == null or not _run_quests:
		return
	var base := "bin/addon" if _campaign != "" else "bin"
	var dir := install.path_join(base).path_join(_start_class)
	var cast := _session.quest_log
	var runtime = _session.dialogue_runtime
	var _bt_dlg_mount := Time.get_ticks_msec() if _boot_phases else 0
	if runtime == null:
		var mounted := _mount_dialogue_runtime(_session, not _restored_on_boot)
		if mounted != "":
			push_error(mounted)
			get_tree().quit(1)
			return
		runtime = _session.dialogue_runtime
	if _bt_dlg_mount != 0:
		_boot_phase("tail-dlg-mount", Time.get_ticks_msec() - _bt_dlg_mount)
	_quest_cast = cast
	_quest_log = cast
	var layer := CanvasLayer.new()
	layer.layer = 105
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_dialogue_view = DialoguePanel.new()
	_dialogue_view.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(_dialogue_view)
	_dialogue_view.bind_runtime(runtime)
	_dialogue_view.resized.connect(_layout_scaled_presentations)
	var _bt_dlg_ui := Time.get_ticks_msec() if _boot_phases else 0
	var ui := _hud.ui_elements(install, _tex_pak_ref) if _hud != null \
		else UiElements.new(install, _tex_pak_ref)
	var admission: Dictionary = _dialogue_view.configure_retail(install, _tex_pak_ref, ui)
	if not admission["ok"]:
		push_error("dialogue retail presentation: %s" % admission["error"])
		get_tree().quit(1)
		return
	if _bt_dlg_ui != 0:
		_boot_phase("tail-dlg-configure", Time.get_ticks_msec() - _bt_dlg_ui)
	_dialogue_view.result_ready.connect(_on_dialogue_result)
	var presentation_layer := CanvasLayer.new()
	presentation_layer.layer = 100
	presentation_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(presentation_layer)
	_script_presentation = ScriptPresentation.new()
	presentation_layer.add_child(_script_presentation)
	var _bt_dlg_pres := Time.get_ticks_msec() if _boot_phases else 0
	var presentation_admission: Dictionary = _script_presentation.configure_retail(install, _retail_settings, ui)
	if not presentation_admission["ok"]:
		push_error("script retail presentation: %s" % presentation_admission["error"])
		get_tree().quit(1)
		return
	if _bt_dlg_pres != 0:
		_boot_phase("tail-dlg-present", Time.get_ticks_msec() - _bt_dlg_pres)
	_layout_scaled_presentations()


func _on_dialogue_result(result: Dictionary) -> void:
	if not result.get("ok", false):
		push_error("dialogue refused: %s" % result.get("error", "unknown execution error"))
		get_tree().quit(1)
		return
	if _ui_paused or _inventory_open():
		return
	_drain_script_effects()
	_sync_deleted_script_actors()
	_drain_dialogue_requests.call_deferred()
	_sync_ui_input_gate()


func _world_input_blocked() -> bool:
	return _android_suspended or _ui_paused or (_inventory_panel != null and _inventory_panel.visible) \
		or (_hero_panel != null and _hero_panel.visible) \
		or (_world_map != null and _world_map.visible) \
		or (_persistence_panel != null and _persistence_panel.visible) \
		or (_dialogue_view != null and _dialogue_view.blocks_world_input()) \
		or (_session != null and not _session.game_active) \
		or (_movie_player != null and _movie_player._active)


func _on_primary_interaction(pointer: Vector2) -> bool:
	if _world_input_blocked() or _session == null or _view == null or _registry == null:
		return false
	if Input.is_key_pressed(KEY_CTRL):
		if _owns_stationary_press:
			return true
		if _cam._drag_active:
			_cam._release_pointer(true)
		var picked := _primary_actor_at(pointer)
		var aim := Vector2(_cam.viewport_to_cell(pointer)) + Vector2(0.5, 0.5)
		var raw := Movement.cell_to_world(_cam._viewport_cell_position(pointer))
		var result := _session.request_stationary_attack(picked if _session.is_hostile(picked) else 0,
			aim, raw, picked == ActorRegistry.INVALID_ID)
		_owns_stationary_press = result.get("ok", false)
		_show_world_refusal(result)
		return true
	var selected := _primary_actor_at(pointer)
	if selected != ActorRegistry.INVALID_ID:
		var mount := _session.is_mount_target(_registry.get_actor(selected))
		var requested: Dictionary = _session.request_mount_interaction(selected) if mount else \
			(_session.request_attack(selected) if _session.is_hostile(selected) else _session.request_talk(selected))
		print("primary-interaction\t%s\tactor=%d\tok=%s" % [
			"mount" if mount else ("attack" if _session.is_hostile(selected) else "talk"), selected,
			str(requested.get("ok", false))])
		_show_world_refusal(requested)
		if not mount and _session.is_hostile(selected) and requested.get("ok", false):
			_tracked_enemy = selected
			_mouse_attack_target = selected
		return true
	var ground_id := _ground_instance_at(pointer)
	if ground_id != 0:
		var problem := _session.request_pickup(ground_id) if ground_id > 0 else _session.request_currency(-ground_id)
		print("primary-interaction\tpickup\tinstance=%d\tok=%s" % [ground_id, str(problem.is_empty())])
		_show_world_refusal({"ok": problem.is_empty(), "error": problem})
		return true
	if _bellevue_door_hit(pointer):
		var opening := _session.request_bellevue_door(_bellevue_reference)
		_show_world_refusal({"ok": opening.is_empty(), "error": opening})
		return true
	var container := _container_at(pointer)
	if not container.is_empty():
		var opening := _session.request_open_container(container)
		print("primary-interaction\tcontainer\ttrigger=%s\tok=%s" % [container["trigger"], str(opening.is_empty())])
		_show_world_refusal({"ok": opening.is_empty(), "error": opening})
		return true
	var cell := _cam.viewport_to_cell(pointer)
	for instance: ItemInstances.Instance in _session.items.all_instances():
		if instance.location == ItemInstances.Location.GROUND and instance.cell == cell:
			var problem := _session.request_pickup(instance.instance_id)
			_show_world_refusal({"ok": problem.is_empty(), "error": problem})
			return true
	var hero := _registry.get_actor(_player_id)
	if hero != null:
		var hotspot := _session.script_hotspot_at(cell, hero.support_layer)
		if not hotspot.is_empty():
			var reason := _session.request_open_container(hotspot)
			_show_world_refusal({"ok": reason.is_empty(), "error": reason})
			return true
	return false


## Shared with the click owner: a cursor must describe the same picked actor.
func _primary_actor_at(pointer: Vector2) -> int:
	var selected := ActorRegistry.INVALID_ID
	var best := INF
	for box: Dictionary in _view.actor_pick_boxes():
		var rect: Rect2i = box["rect"]
		if pointer.x < rect.position.x or pointer.x > rect.end.x \
				or pointer.y < rect.position.y or pointer.y > rect.end.y:
			continue
		var distance := pointer.distance_squared_to(Vector2(rect.position + rect.size / 2))
		if not distance < best: continue
		var model := instance_from_id(int(box["model_id"])) as Node3D
		if model == null: continue
		var id := int(model.get_meta(&"scripted_actor_id", ActorRegistry.INVALID_ID))
		var view: PlayerView = _scripted_views.get(id)
		if view == null or view.node != model: continue
		if id == ActorRegistry.INVALID_ID or id == _player_id:
			continue
		var actor := _registry.get_actor(id)
		if actor == null or actor.hp <= 0 or (actor.flags & ActorState.FLAG_ALIVE) == 0 \
				or (not _session.is_hostile(id) and not _session.can_talk_to(actor)
					and not _session.is_mount_target(actor)):
			continue
		best = distance
		selected = id
	return selected


func _cursor_actor_image(id: int) -> String:
	var actor := _registry.get_actor(id)
	var hero := _registry.get_actor(_player_id)
	if actor == null or hero == null or (hero.support_layer > 1 and actor.support_layer != hero.support_layer):
		return RetailCursor.MAIN
	if _session.is_hostile(id):
		var first := 0
		var second := 0
		for item: ItemInstances.Instance in _session.items.all_instances():
			if item.owner_id != _player_id or item.location != ItemInstances.Location.EQUIPPED \
					or item.slot not in [12, 13] or _session.native_items().category_of(item.definition_id) != 5:
				continue
			var mode := _session.native_weapons().mode(_session.native_items().weapon_row_of(item.definition_id))
			if item.slot == 12: second = mode
			else: first = mode
		return RetailCursor.attack_image(first, second, hero.native_flags)
	if _session._is_merchant(actor): return "MOUSE_TRADER.TGA"
	return RetailCursor.npc_image(int(actor.native_runtime.get("flags512", 0)),
		int(actor.native_runtime.get("flags500", 0)), actor.native_reference,
		_session.can_talk_to(actor))


func _update_cursor() -> void:
	var stash := _update_cursor_target()
	if stash != _hovered_stash:
		if is_instance_valid(_hovered_stash):
			_hovered_stash.set_instance_shader_parameter(&"native_hover_ambient", -1.0)
		_hovered_stash = stash
	if stash != null:
		# LGP 80E7416 overrides this target's ambient light for one frame.
		var phase := float(Time.get_ticks_msec() % 400)
		stash.set_instance_shader_parameter(&"native_hover_ambient", absf(0.8 - phase * 0.004) + 0.2)


func _update_cursor_target() -> MeshInstance3D:
	if _cursor == null:
		return null
	if (_loading != null and _loading.visible) or (_movie_player != null and _movie_player.is_active()) \
			or (_android_touch and not _inventory_open()):
		_cursor.hide()
		return null
	var pointer := get_viewport().get_mouse_position()
	_cursor.move_to(pointer)
	if _inventory_open():
		var carried := _inventory_panel.held_cursor()
		if not carried.is_empty():
			_cursor.show()
			_cursor.hold(carried)
			return null
	if _android_touch:
		_cursor.hide()
		return null
	_cursor.show()
	if _world_map != null and _world_map.visible:
		_cursor.select(_world_map.cursor_image(pointer), false)
		return null
	if not _startup_ready or _world_input_blocked() or _session == null or _view == null \
			or _cam == null or _registry == null or get_viewport().gui_get_hovered_control() != null:
		_cursor.select(RetailCursor.MAIN, false)
		return null
	var target := _primary_actor_at(pointer)
	if target != ActorRegistry.INVALID_ID:
		var art_target := _art_target(target)
		_cursor.select(_cursor_actor_image(target), art_target == target \
			and bool(_session.selected_art_target(art_target).get("ok", false)))
		return null
	if _ground_instance_at(pointer) != 0 or _bellevue_door_hit(pointer):
		_cursor.select("MOUSE_ACTION.TGA", false)
		return null
	var container := _container_at(pointer)
	if not container.is_empty():
		_cursor.select("MOUSE_ACTION.TGA", false)
		return _container_views.get(container["trigger"], {}).get("stash_mesh")
	var cell := _cam.viewport_to_cell(pointer)
	for item: ItemInstances.Instance in _session.items.all_instances():
		if item.location == ItemInstances.Location.GROUND and item.cell == cell:
			_cursor.select("MOUSE_ACTION.TGA", false)
			return null
	var hero := _registry.get_actor(_player_id)
	if hero != null and not _session.script_hotspot_at(cell, hero.support_layer).is_empty():
		_cursor.select("MOUSE_ACTION.TGA", false)
		return null
	_cursor.select(RetailCursor.MAIN, false)
	return null


## The authored container whose rendered mesh bounds contain the pointer.
func _container_at(pointer: Vector2) -> Dictionary:
	var selected := {}
	var best := INF
	for trigger: String in _container_views.keys():
		var entry: Dictionary = _container_views[trigger]
		var view: PlayerView = entry["view"]
		if view == null or not is_instance_valid(view.node) or not is_instance_valid(view._mesh):
			_container_views.erase(trigger)
			continue
		if trigger == QuestCast.REGION16_DOOR_TRIGGER: continue
		if _session.opened_containers.has(trigger) and entry["record"].get("model", 0) != GameSession.HERO_CHEST:
			continue
		if view._mesh.mesh == null or not view._mesh.is_visible_in_tree():
			continue
		var rect := _screen_bounds(view._mesh)
		if not rect.has_point(pointer):
			continue
		var distance := pointer.distance_squared_to(rect.get_center())
		if distance < best:
			best = distance
			selected = entry["record"]
	# Stashes have real mesh bounds; wells are authored screen regions.
	if selected.is_empty():
		var hero := _registry.get_actor(_player_id)
		if hero != null:
			for well: Dictionary in _wells:
				if well["layer"] == hero.support_layer and not _session.opened_containers.has(well["trigger"]) \
						and _well_bounds(well).has_point(pointer):
					return well
	return selected


func _well_bounds(well: Dictionary) -> Rect2:
	var world := IsoCamera.cell_to_world(Vector2(well["cell"]) + Vector2(0.5, 0.5))
	var scale := get_viewport().get_visible_rect().size.y / _cam.size
	var offsets := Rect2(well["offsets"])
	return Rect2(_cam.unproject_position(Vector3(world.x, world.y, 0)) + offsets.position * scale,
		offsets.size * scale)


func _screen_bounds(mesh: MeshInstance3D) -> Rect2:
	var bounds := mesh.mesh.get_aabb()
	var rect := Rect2()
	for corner in 8:
		var local := bounds.position + bounds.size * Vector3(
			1.0 if (corner & 1) != 0 else 0.0,
			1.0 if (corner & 2) != 0 else 0.0,
			1.0 if (corner & 4) != 0 else 0.0)
		var screen := _cam.unproject_position(mesh.global_transform * local)
		rect = Rect2(screen, Vector2.ZERO) if corner == 0 else rect.expand(screen)
	return rect


## Ordinary ground picking follows the exact instance's rendered mesh bounds.
## No fitted screen coordinates, source definition aliases or pickup radius.
func _ground_instance_at(pointer: Vector2) -> int:
	var selected := 0
	var best := INF
	for id: int in _loot_views:
		var view: PlayerView = _loot_views[id]
		if view == null or not is_instance_valid(view._mesh) or view._mesh.mesh == null:
			continue
		var rect := _screen_bounds(view._mesh)
		if not rect.has_point(pointer):
			continue
		var distance := pointer.distance_squared_to(rect.get_center())
		if distance < best:
			best = distance
			selected = id
	return selected

func _drain_dialogue_requests() -> void:
	if _ui_paused or _inventory_open() or _session == null or _dialogue_view == null \
			or _dialogue_view.blocks_world_input() \
			or (_movie_player != null and _movie_player._active):
		return
	var request: Dictionary = _session.take_dialogue_request()
	if request.is_empty():
		return
	if not str(request["handle"]).is_empty():
		_dialogue_view.show_dialogue(str(request["handle"]))
	else:
		_dialogue_view.show_definition(str(request["definition"]), int(request["owner_id"]))
	print("dialogue-open\tdefinition=%s\towner=%d\thandle=%s" % [
		request["definition"], request["owner_id"], request["handle"]])


func _sync_deleted_script_actors() -> void:
	for id: int in _scripted_views.keys():
		var actor := _registry.get_actor(id)
		var view: PlayerView = _scripted_views[id]
		if actor != null and _session.ambient_actor_active(id) \
				and (actor.native_type <= 0 or view.actor_type == actor.native_type):
			continue
		_scripted_views.erase(id)
		var index := _creature_views.find(view)
		if index >= 0:
			_creature_views.remove_at(index)
			_creature_cells.remove_at(index)
		if is_instance_valid(view.node):
			view.node.queue_free()


func _drain_script_effects() -> void:
	if _session == null:
		return
	var effects := _session.quest_log.effects
	_session.quest_log.effects = []
	for effect: Dictionary in effects:
		match effect.get("kind", ""):
			"MineAutosave":
				var path := "user://saves/%s.json" % effect["slot"]
				var problem := await _write_save(path, _session.snapshot())
				if not problem.is_empty(): _show_world_refusal({"ok":false, "error":problem})
			"Region19MorphSound":
				if _retail_settings != null and _retail_settings.wants_sound() and _cam != null:
					var raw := Vector2i(effect["x"], effect["y"])
					var listener := _native_corpse_listener()
					var lanes := SfxPosition.evaluate(raw, listener["camera_raw"], listener["source_zoom"],
						int(_retail_settings.native_sfx_preferences()["quality"]), 0.5, 1)
					if lanes.get("gain", 0.0) > 0.0:
						var problem := _play_sound_slot(MorphSigil.SOUND, false, lanes["gain"], lanes["al_position"])
						if not problem.is_empty():
							push_error(problem)
							get_tree().quit(1)
							return
			"PlaySound":
				var problem := _play_script_sound(str(effect["name"]))
				if not problem.is_empty():
					push_error("script sound refused: %s" % problem)
					get_tree().quit(1)
					return
			"MusicControl":
				_script_music_control = int(effect["value"]) == 1
			"CourtMusic":
				_play_music_id(int(effect["id"]), false, _play_sector_music)
			"CourtJingle", "QuestFanfare":
				var quest_fanfare: bool = effect["kind"] == "QuestFanfare"
				# 9:66 chooses fanfare02 on one draw out of three, otherwise fanfare01.
				var id := (6542 if randi() % 3 == 2 else 6541) if quest_fanfare else int(effect["id"])
				var stream := Sacred.SoundNames.music_stream(id, _install_ref, false)
				if stream == null:
					if quest_fanfare:
						push_warning("quest fanfare cannot decode from its owned soundtrack")
						continue
					push_error("court jingle cannot decode from its owned soundtrack")
					get_tree().quit(1)
					return
				var jingle := AudioStreamPlayer.new()
				jingle.bus = PlayerSettings.MUSIC_BUS
				jingle.stream = stream
				add_child(jingle)
				jingle.finished.connect(jingle.queue_free)
				jingle.play()
			"InfoPlayer":
				if int(effect["mode"]) == 100:
					var problem := _request_movie(_install_ref, "--movie-native=",
						str(effect["movie_mode"]), &"script")
					if problem != "":
						push_error("script movie refused: %s" % problem)
						get_tree().quit(1)
						return
				else:
					var problem: String = _script_presentation.handle_effect(effect)
					if problem != "":
						push_error("script presentation refused: %s" % problem)
						get_tree().quit(1)
						return
			"ActorTaskMode":
				var problem: String = _script_presentation.handle_effect(effect)
				if problem != "":
					push_error("script actor presentation refused: %s" % problem)
					get_tree().quit(1)
					return
			_:
				push_error("script effect: unsupported presentation %s" % effect)
				get_tree().quit(1)
				return


func _play_script_sound(name: String) -> String:
	var id := 0
	var names := Sacred.SoundNames.table(_install_ref)
	var wanted := name.to_upper().trim_prefix(Sacred.SoundNames.PREFIX)
	for candidate in names:
		if str(names[candidate]).nocasecmp_to(wanted) == 0:
			id = int(candidate)
			break
	if id == 0:
		return "" # Native getSndType miss creates no sound request.
	return _play_sound_slot(id, not wanted.contains("_SFX"))


func _on_hero_weapon_swing(mode: int, raw: Vector2i) -> void:
	# 84CAF66, event 5:2: ordinary swings use slot 5 of the mode's profile.
	const PROFILES := [503, 500, 500, 509, 505, 503, 504, 0, 500, 506, 506]
	if mode < 0 or mode >= PROFILES.size() or PROFILES[mode] == 0: return
	_play_positional_profile(PROFILES[mode], 5, raw, 0.5 * (0.97500002 + (randi() % 5) * 0.011111111))


func _on_hero_footstep(profile: int, slot: int, raw: Vector2i) -> void:
	_play_positional_profile(profile, slot, raw, randf_range(0.4, 0.6) if profile == 105 else 1.0)


func _on_creature_voice(type: int, slot: int, raw: Vector2i) -> void:
	# 84D847E uses the actor's body, not the sound profile of its weapon.
	var profile: int = {267: 2065, 268: 2065, 269: 2033, 270: 2033, 271: 2033,
		259: 2103, 304: 2104, 305: 2105, 306: 2032, 307: 2109, 308: 2024,
		313: 2023, 314: 2032, 677: 2055, 678: 2055, 679: 2055}.get(type, 0)
	if type in [512, 567, 568, 569, 570, 571, 573, 574, 575, 576, 577, 578,
			579, 580, 581, 582, 583, 584, 585, 586, 587, 588, 599]:
		profile = 2014
	if profile == 0 or (slot == 7 and type in NativeCorpseMetadata.BODY_TYPES): return
	_play_positional_profile(profile, slot, raw, 0.45 + (randi() % 10) * 0.011111111)

var _next_town_voice := 0

func _update_town_voices() -> void:
	var now := Time.get_ticks_msec()
	if now < _next_town_voice or _world_input_blocked() or _retail_settings == null or not _retail_settings.wants_sound():
		return
	_next_town_voice = now + 1000
	var sources: Array[ActorState] = []
	var screen := get_viewport().get_visible_rect()
	for id: int in _scripted_views:
		var actor := _registry.get_actor(id)
		if not _session._native_alive(actor) or _session.is_hostile(id) or actor.native_target_id != 0:
			continue
		if GameSession.civilian_voice_bank(actor.native_type) == Vector2i.ZERO: continue
		var model: PlayerView = _scripted_views[id]
		if model != null and _pad_world_visible(model.node, screen): sources.append(actor)
	if sources.is_empty() or (randi() & 1) != 0: return
	var source := sources.pick_random() as ActorState
	# shortcut: one local idle sample at a time; the retail scheduler also tracks active samples per actor.
	_next_town_voice = now + 10000
	_play_civilian_reply(source)

func _play_civilian_reply(actor: ActorState) -> void:
	var raw := actor.native_movement.world_position
	var bank := GameSession.civilian_voice_bank(actor.native_type)
	if bank != Vector2i.ZERO:
		_play_positional_sound(bank.x + randi() % bank.y, _positional_sound_lanes(raw, 0.65))
	elif actor.native_type in [677, 678, 679]:
		_play_positional_profile(2055, 0, raw, 0.65)

func _positional_sound_lanes(raw: Vector2i, gain: float) -> Dictionary:
	if _retail_settings == null or not _retail_settings.wants_sound() or _cam == null:
		return {}
	var listener := _native_corpse_listener()
	var quality := int(_retail_settings.native_sfx_preferences()["quality"])
	# The effects bus owns master SFX gain; the local source only applies distance.
	return SfxPosition.evaluate(raw, listener["camera_raw"], listener["source_zoom"], quality, gain, 1)

func _play_positional_profile(profile: int, slot: int, raw: Vector2i, gain: float = 1.0) -> void:
	var lanes := _positional_sound_lanes(raw, gain)
	if not lanes.has("gain") or lanes["gain"] <= 0.0: return
	if _sound_profiles == null:
		_sound_profiles = SoundProfiles.new(_install_ref)
	var variants := _sound_profiles.sound_ids(profile, slot)
	if variants.is_empty(): return
	var id := variants[randi_range(0, variants.size() - 1)] # Cosmetic RNG, never Ambient.
	_play_positional_sound(id, lanes)

func _play_positional_sound(id: int, lanes: Dictionary) -> void:
	if id == 0 or float(lanes.get("gain", 0.0)) <= 0.0: return
	var error := _play_sound_slot(id, false, float(lanes["gain"]), lanes["al_position"])
	if not error.is_empty(): push_warning(error)


func _play_sound_slot(id: int, speech: bool, gain: float = 1.0, relative: Variant = null) -> String:
	if _script_sound_pak == null:
		_script_sound_pak = Sacred.Pak.new(_install_ref.path_join("pak/sound.pak"))
	if id >= _script_sound_pak.kinds.size():
		return "sound ID %d is outside the owned archive" % id
	var bytes := _script_sound_pak.blob(id)
	var stream: AudioStream
	var mono := false
	match int(_script_sound_pak.kinds[id]):
		0x20:
			var decoded := SoundStream.decode_wave(bytes)
			if decoded.has("error"):
				return "sound ID %d: %s" % [id, decoded["error"]]
			stream = decoded["stream"]
		0x21:
			var decoded := SoundStream.decode_compressed(bytes)
			if decoded.has("error"):
				return "sound ID %d: %s" % [id, decoded["error"]]
			stream = decoded["stream"]
			mono = decoded["mono"]
		_:
			return "sound ID %d has unsupported codec flag" % id
	if stream == null:
		return "sound ID %d cannot decode from its owned archive slot" % id
	# Native084E746E replaces the previous non-_SFX speech channel; effects
	# remain independent. Neither kind is resolved through mp3/ music paths.
	if speech and is_instance_valid(_script_speech):
		_script_speech.stop()
		_script_speech.queue_free()
	if relative is Vector3:
		var spatial := AudioStreamPlayer3D.new()
		spatial.process_mode = Node.PROCESS_MODE_ALWAYS
		spatial.bus = PlayerSettings.SFX_BUS
		spatial.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		spatial.attenuation_filter_db = 0.0
		spatial.area_mask = 0
		spatial.stream = stream
		spatial.volume_linear = gain
		add_child(spatial)
		spatial.top_level = true
		spatial.global_position = _cam.get_camera_transform() * (relative as Vector3)
		spatial.finished.connect(spatial.queue_free)
		spatial.play()
		return ""
	var player := AudioStreamPlayer.new()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.stream = stream
	player.volume_linear = gain
	player.bus = PlayerSettings.VOICE_BUS if speech else PlayerSettings.SFX_BUS
	if speech and mono:
		# Godot duplicates mono into stereo at full gain; retail centers it at equal power.
		player.volume_linear = sqrt(0.5)
	add_child(player)
	player.finished.connect(player.queue_free)
	if speech:
		_script_speech = player
	player.play()
	print("script-sound\tid=%d\tcodec=%s\tduration=%.3f\tplaying=%s" % [
		id, stream.get_class(), stream.get_length(), player.playing])
	return ""


## The controller returns to this exact owner after audio stops and conversion
## joins. No arbitrary scene/resource path comes from the movie or a save.
func _request_movie(install: String, kind: String, value: String, owner: StringName) -> String:
	if _movie_player == null:
		_movie_player = MoviePlayer.new()
		_movie_player.returned.connect(_on_movie_returned)
		add_child(_movie_player)
	_movie_player.movies_enabled = _movies_enabled
	var problem := ""
	match kind:
		"--movie=":
			problem = _movie_player.play_movie(install, value, owner)
		"--movie-ui=":
			if not value.is_valid_int():
				return "native UI movie command is not an integer"
			problem = _movie_player.play_native_ui(install, int(value), owner)
		"--movie-native=":
			if not value.is_valid_int():
				return "native movie ID is not an integer"
			problem = _movie_player.play_native_movie(install, int(value), owner)
		_:
			return "unknown movie request kind"
	if problem != "":
		return problem
	_movie_tree_was_paused = get_tree().paused
	_movie_music_was_paused = _music_player.stream_paused if _music_player != null else false
	if _music_player != null:
		_music_player.stream_paused = true
	_show_world_cursor(false)
	_update_cursor()
	get_tree().paused = true
	return ""


func _on_movie_returned(movie_id: String, owner: StringName, outcome: StringName, message: String) -> void:
	get_tree().paused = _movie_tree_was_paused
	if _music_player != null:
		_music_player.stream_paused = _movie_music_was_paused
	print("movie\tid=%s\towner=%s\toutcome=%s\tmessage=%s" % [movie_id, owner, outcome, message])
	_update_cursor()
	if outcome == &"error":
		if owner == &"main_menu" and is_instance_valid(_main_menu):
			_main_menu.show_movie_error(message)
		push_error("movie: %s" % message)
	if _movie_cli:
		get_tree().quit(1 if outcome == &"error" else 0)



func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


## Cursor teardown belongs to its CanvasLayer, before RenderingServer exits.
func _exit_tree() -> void:
	_show_world_cursor(false)
	RetailCursor.clear()
	if RenderingServer.frame_pre_draw.is_connected(_update_quest_markers):
		RenderingServer.frame_pre_draw.disconnect(_update_quest_markers)
	if _frame_sampler != null:
		FrameSampler.enabled = false
	_sector_rig_exiting = true
	_sector_rig_slice.emit()
	_set_native_pistol_light(Vector3.INF)
	_discard_opening_rigs()
	if _native_corpse_fx_view != null:
		_native_corpse_fx_view.dispose()
	if is_instance_valid(_native_corpse_audio):
		_native_corpse_audio.dispose()


func _show_world_cursor(shown: bool) -> void:
	if _world_cursor == null or _world_cursor.visible == shown:
		return
	_world_cursor.visible = shown
	if _cursor == null:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if shown else Input.MOUSE_MODE_VISIBLE


func _native_input_seconds() -> float:
	return float(_native_frame_ms) / 1000.0


func _scene_clock_ms() -> int:
	if _live_elapsed:
		return _native_frame_ms
	return roundi(_fixed_scene_seconds * 1000.0)


func _update_android_safe_area() -> void:
	var safe := DisplayServer.get_display_safe_area()
	if safe == _android_safe_area:
		return
	_android_safe_area = safe
	if is_instance_valid(_hud):
		_hud._rescale()
	if is_instance_valid(_android_actions):
		_android_actions._relayout()
	if is_instance_valid(_retail_data_setup):
		_retail_data_setup._layout()
	if is_instance_valid(_debug_overlay):
		_debug_overlay._layout()


func _process(delta: float) -> void:
	if _android_suspended:
		return
	_sector_rig_deadline = Time.get_ticks_usec() + RIG_SLICE_USEC
	if _sector_rig_building:
		_sector_rig_slice.emit()
	var gear_tick := Time.get_ticks_msec()
	if _scenario_name != "":
		# Determinism: count sim ticks, not host-paced process frames — frame
		# counts at capture diverge between repeat runs under xvfb jitter.
		gear_tick = _sim.tick if (_scenario_timeline_active and _sim != null) else 0
	RenderingServer.global_shader_parameter_set(&"native_gear_tick", gear_tick & 0xffff)
	# Scenario runs are a determinism harness: drive sim + scene clock from a fixed
	# tick, not the _process delta, whose host timing (xvfb jitter even at --fixed-fps)
	# diverged repeat runs. Ordinary play (no --scenario) keeps the real delta.
	var fdelta := delta
	if _scenario_name != "" and not _live_elapsed and _sim != null:
		fdelta = _sim.tick_dt()
	var elapsed := 0.0 if _scenario_name != "" and not _scenario_timeline_active else fdelta
	if _live_elapsed:
		var now := int(Time.get_unix_time_from_system() * 1000.0) - IsoCamera.INPUT_EPOCH_MS
		elapsed = (now - _native_frame_ms) * 0.001
		_native_frame_ms = now
	else:
		_fixed_scene_seconds += fdelta
	_show_world_cursor(_startup_ready and _show_hud and not _ui_paused)
	# Modifier/button lifetimes are sampled before advancing the one sim clock.
	if _startup_ready and _session != null:
		if _owns_stationary_press and Input.is_key_pressed(KEY_CTRL) and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _world_input_blocked():
			if _cam._drag_active:
				_cam._release_pointer(true)
			var pointer := get_viewport().get_mouse_position()
			_session.request_stationary_attack(maxi(0,_hovered_enemy()),
				Vector2(_cam.viewport_to_cell(pointer))+Vector2(0.5,0.5))
		else:
			_owns_stationary_press = false
			_session.release_stationary_attack()
		_update_world_names()
	if _trace_hero and _session != null and _player_id != ActorRegistry.INVALID_ID:
		var traced: ActorState = _registry.get_actor(_player_id) if _registry != null else null
		if traced != null:
			var knot: Vector2i = Movement.native_cell(traced.native_movement.world_position)
			if knot != _traced_cell:
				_traced_cell = knot
				print("hero-cell\t%d,%d" % [knot.x, knot.y])
	# --sample-frames: E3/H1 percentiles. Driven from here because R10.2 makes
	# this the single per-frame entry point; the sampler has no callback of its own.
	if _frame_sampler != null:
		_frame_sampler._push(delta)
	_sync_ui_input_gate()
	if _startup_ready:
		_release_restored_hardware()
	_update_pad_steering()
	if _export_pending:
		_export_frame += 1
		if _export_frame >= 3:
			_export_pending = false
			_export_hero_obj(_export_sera_path)
			return
	if _walk_to != PathWindow.NO_GOAL and _session != null and _player_id != ActorRegistry.INVALID_ID:
		_walk_to_frame += 1
		var walker: ActorState = _registry.get_actor(_player_id)
		if walker != null:
			var at := Movement.native_cell(walker.native_movement.world_position)
			if at == _walk_to:
				print("walk-to\treached=%d,%d\tframes=%d" % [at.x, at.y, _walk_to_frame])
				_walk_to = PathWindow.NO_GOAL
			elif _walk_to_frame % 30 == 0:
				_session.move_command(_walk_to)
				print("walk-to\tissue=%d,%d\tat=%d,%d" % [_walk_to.x, _walk_to.y, at.x, at.y])
	if _view != null:
		LiquidScript.set_frame_clock(_scene_clock_ms())
		_view.stream(delta)
	_update_working_hud(delta)
	if elapsed > 0.0 and not _ui_paused and not _inventory_open() and not _probe_active \
			and not _replay_active and (_session == null or _session.game_active):
		_advance_sim(elapsed, _focus_cell())
	if _session != null and not _ui_paused and not _inventory_open():
		var had_pending := _session.pending_pickup_id != GameSession.NO_PICKUP
		if elapsed > 0.0 or not _session.game_active:
			_session.after_tick()
		_update_player_preferences(delta)
		var corpse_problem := ""
		if _native_corpse_last_tick != _sim.tick:
			corpse_problem = _advance_native_corpse_consumers(_sim.last_elapsed)
			if corpse_problem.is_empty() and is_instance_valid(_native_corpse_audio):
				var audio: Dictionary = _native_corpse_audio.update(float(_session.ambient.clock_ms) * 0.001)
				if audio.has("error"):
					corpse_problem = str(audio["error"])
		if corpse_problem != "":
			push_error(corpse_problem)
			get_tree().quit(1)
			return
		_drain_script_effects()
		_drain_dialogue_requests()
	if _script_presentation != null:
		var simulation_delta := elapsed if not _ui_paused and not _inventory_open() \
			and (_session == null or _session.game_active) else 0.0
		_script_presentation.advance(delta, simulation_delta, not _ui_paused and not _inventory_open() \
			and (_dialogue_view == null or not _dialogue_view.visible))
	# C3: after combat resolves, check whether the hero died.
	if _session != null and not _ui_paused and not _inventory_open():
		_session.check_hero_death()
		if _session.hero_dead and not _hero_dead_reported:
			_hero_dead_reported = true
			var hp := _session.registry.get_actor(_session.player_id)
			print("hero-death\tcell=%s\thp=%d\tlevel=%d"
				% [hp.cell if hp != null else Vector2.ZERO,
					hp.hp if hp != null else 0, _session.hero_level])
		elif not _session.hero_dead:
			_hero_dead_reported = false
	# A0-followup: the fight-music state machine.
	if _session != null and _registry != null and not _ui_paused and not _inventory_open():
		_update_fight_music(delta)
	if _session != null and _last_item_revision != _session.items.revision:
		_reconcile_item_views()
	elif _loot_dirty or (_session != null and _session.loot_dirty):
		_sync_loot_views()
	# Plan 04-03 Task 2: --noplayer means no player at all, not just an
	# invisible one -- the camera must keep behaving exactly as it does today
	# (Task 2's own reference-capture regression: --sector=50,50 with the
	# player suppressed, unchanged md5) when --noplayer is passed, which it
	# only would if follow is gated on _show_player too, not on _player_id
	# alone. Fixed-region mode, the probe and --grn= never reach here with a
	# valid _player_id at all (Task 1's fix gates player-spawn to the true
	# default-streaming case only), so those modes are unaffected either way.
	if _show_player and _player_id != ActorRegistry.INVALID_ID:
		var p := _registry.get_actor(_player_id)
		if p != null:
			_sync_hud_health(p)
			if _player_view != null:
				_player_view.update(p.cell)
				_face_player(p)
				_drive_hero_action(p)
			if _cam != null and p.ticks_simulated != _last_camera_tick:
				_last_camera_tick = p.ticks_simulated
				var focus_id: int = _session.native_source_context.get("script_camera_actor", _player_id)
				var camera_actor := _registry.get_actor(focus_id)
				_cam.follow_world((camera_actor if camera_actor != null else p).native_movement.world_position)
			# Retail's sector-change path keys off the PLAYER's sector, not the
			# camera's -- panning the view does not change the music.
			if not _ui_paused and not _inventory_open():
				_update_sector_env(p.cell)
				_update_world_sky(p)
	if _pickup_text != null:
		_pickup_text.advance(delta if not _ui_paused and not _inventory_open() else 0.0)
	# Sector exit, cache invalidation and actor retirement all precede this
	# draw boundary, including successful entries with no executable hooks.
	_sync_deleted_script_actors()
	if _session != null and _scripted_models != null:
		if _startup_ready:
			_spawn_sector_views(_registry.ids(), _scripted_models, _shadow_items, _tex_pak_ref, true)
		_sync_cage_door_view()
		_sync_bellevue_door_view()
		_sync_region_chest_view()
		_sync_authored_chest_view(_session.daemon_opening_chest(),QuestCast.DAEMON_CHEST_TRIGGER)
		_sync_authored_chest_view(_session.daemon_opening_chest(QuestCast.DAEMON_INNER_CHEST),QuestCast.DAEMON_INNER_CHEST)
		_sync_quest_door_view(QuestCast.REGION22_DOOR_TRIGGER, QuestCast.REGION22_DOOR_CELL)
		_sync_quest_door_view(QuestCast.REGION16_DOOR_TRIGGER, QuestCast.REGION16_DOOR_CELL)
		for trigger: String in QuestCast.UNDERWORLD_DOORS:
			_sync_quest_door_view(trigger, QuestCast.UNDERWORLD_DOORS[trigger][2])
		for door: Array in QuestCast.PORTO_DOORS.values():
			_sync_quest_door_view(door[1], door[2])
	_sync_shortbow_views()
	# Scripted-cast actors are simulation state. Their rigs follow the same
	# actor records the hero does, so an NPC_Goto walks rather than teleporting.
	# Pose sampling is a pure function of the sim-owned control state, so an
	# actor outside the view (plus a margin for tall rigs) is sampled again on
	# the frame it comes back. Off-screen captures are already disabled.
	var on_screen := _cam.visible_cells(ACTOR_VIEW_MARGIN) if _cam != null else Rect2()
	if _startup_ready and _session != null:
		var teleport_problem := _teleport_view.sync(_view, _registry, _tex_pak_ref, _native_corpse_height, _native_corpse_to_port)
		if not teleport_problem.is_empty(): push_error(teleport_problem)
		var ritual_problem := _ritual_view.sync(_view, _session.native_source_context.get("script_cast_effect791", []),
			_session.native_source_context.get("script_ritual_barriers", {}), _scripted_models, _tex_pak_ref,
			_native_corpse_height, _native_corpse_to_port)
		if not ritual_problem.is_empty(): push_error(ritual_problem)
		var meteor_problem := _meteor_view.sync(_view, _session.native_source_context.get(GameSession.PositionedMeteor.FLIGHTS, []),
			_scripted_models, _tex_pak_ref, _native_corpse_height, _native_corpse_to_port)
		if not meteor_problem.is_empty(): push_error(meteor_problem)
		_sync_native_gunfire()
	for id: int in _scripted_views:
		var view: PlayerView = _scripted_views[id]
		var actor: ActorState = _registry.get_actor(id)
		if view == null or actor == null:
			continue
		var draw := _cam == null or on_screen.has_point(actor.cell) \
			or actor.native_type in NativeCorpseMetadata.BODY_TYPES
		view.node.visible = draw
		if not draw:
			continue
		view.update(actor.cell)
		if actor.native_runtime.get("origin") == "authored" \
				and actor.native_runtime.get("source_listener8", -1) != 0x80 \
				and _view != null and is_instance_valid(view.node) \
				and _view._floor_view.has_actor_phase(view.node.get_instance_id()) \
				and _pad_world_visible(view.node, get_viewport().get_visible_rect()):
			_session.observe_authored_listener(actor)
		# Scripted actors are born with their authored/drawn facing, and the sim
		# turns them as they move. `elapsed` stays 0 while walking, so gating on
		# it drew every NPC at the item default heading (moonwalking, all alike).
		var heading := actor.facing
		if actor.native_motion != null and not _scenario_visual_frozen:
			_apply_npc_motion(view, actor, false)
		if _sim.interior != null:
			_update_native_actor(view, actor.native_movement.world_position, heading,
				actor.support_ref, actor.support_layer)
		if actor.native_runtime.has("morph_state_offset"):
			var morph_elapsed := float(actor.native_runtime["action104"]) if actor.native_runtime["action96"] == 11 else -1.0
			if not view.update_native_bloodlines(morph_elapsed):
				push_error("Region19 morph requires its actual skinned bloodlines material")
				get_tree().quit(1)
	if _session != null and _session.campaign == "underworld":
		var passenger_id := int(_session.quest_log.entry("res:17790").get("actor_id", 0))
		var passenger := _registry.get_actor(passenger_id)
		if passenger != null and passenger.native_runtime.has("ritual_carrier") and _scripted_views.has(passenger_id):
			var carrier_id: int = passenger.native_runtime["ritual_carrier"]
			if _scripted_views.has(carrier_id):
				if not _scripted_views[passenger_id].attach_actor(_scripted_views[carrier_id], "Bip01 Pelvis", "Bip01 R Hand"):
					push_error("Underworld carry requires both original actor bones")
	if _session != null and _player_view != null:
		var rider := _registry.get_actor(_player_id)
		if rider != null and rider.is_attached_rider():
			var horse := _session.local_move_actor()
			if horse != null and _scripted_views.has(horse.id):
				_player_view.seat_on_horse(_scripted_views[horse.id])
	# Publish ring state after actor placement, before the world compositor runs.
	if _startup_ready and _enemy_health != null and _session != null:
		_update_enemy_hud()
	if _startup_ready and _session != null:
		var spell_sync := _sync_positioned_fx()
		if not spell_sync.is_empty():
			push_error(spell_sync)
	if _startup_ready and _native_corpse_fx != null and _native_corpse_bound_session == _session:
		var corpse_sync: Dictionary = _native_corpse_fx_view.sync(_native_corpse_fx.effects())
		if corpse_sync.has("error"):
			push_error(str(corpse_sync["error"]))
			get_tree().quit(1)
	if _startup_ready and _session != null:
		var apparition_error := _sync_scripted_apparition()
		if not apparition_error.is_empty():
			push_error(apparition_error)
			get_tree().quit(1)
		var portal_error := _sync_native_stargate()
		if not portal_error.is_empty():
			push_error(portal_error)
			get_tree().quit(1)
		var morph_error := _sync_region19_morph_fx()
		if not morph_error.is_empty():
			push_error(morph_error)
			get_tree().quit(1)
	_update_cursor()


func _sync_scripted_apparition() -> String:
	var effect: Dictionary = _session.native_source_context.get(QuestCast.APPARITION, {})
	var reference := int(effect.get("reference", 0))
	if is_instance_valid(_apparition_view) and reference != _apparition_reference:
		_apparition_view.queue_free()
		_apparition_view = null
		_apparition_material = null
		_apparition_sample = -1.0
	if reference == 0: return ""
	if not is_instance_valid(_apparition_view):
		var models := _session.native_models()
		var entry := models.index_of(QuestCast.APPARITION_MODEL)
		var clip := models.native_motion_entry(entry, 154)
		var texture_id := Sacred.TextureFormat.find_model_texture(_tex_pak_ref, QuestCast.APPARITION_SKIN)
		var skin := Sacred.TextureFormat.decode_texture(_tex_pak_ref, texture_id, false) if texture_id >= 0 else null
		if skin == null or clip < 0: return "FX917 requires its mounted texture and motion"
		var model := ModelView.new()
		if not model.setup(models, entry, false) or not model.play_clip(models, clip, "", true):
			model.free()
			return "FX917 cannot bind the retail demon motion"
		var mesh := model.get_node_or_null("Skeleton/Mesh") as MeshInstance3D
		if mesh == null:
			model.free()
			return "FX917 requires a skinned demon mesh"
		var material := ShaderMaterial.new()
		material.shader = ScriptedApparitionShader
		material.set_shader_parameter(&"skin", ImageTexture.create_from_image(skin))
		mesh.material_override = material
		model.name = "Apparition_%d" % reference
		model.set_meta(&"native_additive_crop", true)
		var screen := _native_corpse_source_screen(QuestCast.APPARITION_RAW)
		var xy := Vector2(screen.x, -screen.y)
		# 848AE78 supplies the complete XY rotation and the literal world Z.
		var transform_basis := Basis(Vector3.BACK, -3.926991) * Basis.from_scale(Vector3(1, -1, 1))
		model.transform = Transform3D(PlayerView.NativeActorShadow.model_to_port() * transform_basis,
			Vector3(xy.x, xy.y, SectorView.ground_depth(xy)))
		add_child(model)
		_apparition_view = model
		_apparition_material = material
		_apparition_reference = reference
		_apparition_sample = -1.0
	if _view != null:
		_view.place_actor(_apparition_view, 917, Movement.world_to_cell(QuestCast.APPARITION_RAW), 0)
	var age := _session.apparition_age(effect, _session.ambient.clock_ms)
	if age != _apparition_sample:
		var duration := _session.apparition_duration()
		var brightness := int(clampf(3.0 * sin(3.1415927 * age / duration), 0.0, 1.0) * 255.0)
		_apparition_material.set_shader_parameter(&"intensity", float(brightness) / 255.0)
		_apparition_view.freeze_anim(age * 0.5)
		_apparition_sample = age
	return ""


func _sync_native_stargate() -> String:
	var state: Dictionary = _session.native_source_context.get(NativeStargate.KEY, {})
	if state.is_empty() or _focus_cell().distance_squared_to(Vector2(NativeStargate.CELL)) > Sim.R_RENDER * Sim.R_RENDER:
		if _stargate_visible and _view != null: _view.remove_native_corpse_fx(NativeStargate.KEY)
		_stargate_visible = false
		return ""
	if _view == null or _view.native_corpse_fx_target().has("error"): return ""
	if _stargate_view == null:
		if not _session.stargate_assets_available(): return "FX802 needs all native maps and swirl textures"
		var images := _session._stargate_images
		if images.is_empty(): images = NativeStargate.mount(_tex_pak_ref)
		if images.is_empty(): return "FX802 cannot mount the original texture atlas"
		_stargate_view = NativeStargateView.new(images)
		_session._stargate_images = []
	var raw := Movement.cell_center(NativeStargate.CELL)
	var center := PlayerView.NativeActorShadow.lattice_to_native(Vector2(raw))
	var support := _native_corpse_height(raw, 0)
	if not is_finite(support): return "FX802 cannot resolve its original ground support"
	var result := _view.register_native_corpse_fx({"id": NativeStargate.KEY, "type": NativeStargate.TYPE,
		"raw_position": raw, "support_ref": 0, "layer": 0, "phase_flags20": 0,
		"position": Vector3(center.x, center.y, support), "age": state["motion"].x, "state": state},
		Callable(_stargate_view, "draw"), _native_corpse_to_port)
	_stargate_visible = result.get("ok", false)
	return str(result.get("error", ""))


func _sync_region19_morph_fx() -> String:
	if _view == null: return ""
	var fx: Dictionary = _session.native_source_context.get(GameSession.REGION19_MORPH_FX, {})
	if fx.is_empty():
		_view.remove_native_corpse_fx("region19-sigil")
		_view.remove_native_corpse_fx("region19-burst")
		return ""
	if _view.native_corpse_fx_target().has("error"): return ""
	for kind: String in ["sigil", "burst"]:
		var id := "region19-" + kind
		var state: Dictionary = fx[kind]
		if state.is_empty():
			_view.remove_native_corpse_fx(id)
			continue
		var sigil := kind == "sigil"
		if sigil and _morph_sigil_view == null:
			_morph_sigil_view = MorphSigilView.new()
			var problem: String = _morph_sigil_view.mount(_tex_pak_ref)
			if not problem.is_empty(): return problem
		elif not sigil and _morph_burst_view == null:
			_morph_burst_view = MorphBurstView.new()
			var problem: String = _morph_burst_view.mount(_tex_pak_ref, PlayerView.NativeActorShadow.CAMERA.inverse())
			if not problem.is_empty(): return problem
		var type := 866 if sigil else 856
		var result := _view.register_native_corpse_fx({"id": id, "type": type, "raw_position": fx["raw"],
			"support_ref": 0, "layer": 0, "phase_flags20": 0, "position": fx["origin"], "age": 0.0,
			"state": state}, Callable(_morph_sigil_view if sigil else _morph_burst_view, "draw"), _native_corpse_to_port)
		if result.has("error"): return str(result["error"])
	return ""


## The composition boundary between simulation state and HUD pixels. ActorState
## remains scene-tree-free; Hud remains simulation-free. Unknown/zero maximum
## HP renders full rather than dividing by zero -- spawn already defaults full,
## so incomplete records do not invent damage.
func _sync_hud_health(actor: ActorState) -> void:
	if _hud == null or actor == null:
		return
	var fraction := 1.0 if actor.hp_max <= 0 else float(actor.hp) / float(actor.hp_max)
	_hud.set_health(fraction)


## Native HUD portrait selector follows the current hero type, including
## class transformations; cUI_Mercenary uses catalog art, not a 3D viewport.
func _update_hud_portrait() -> void:
	if _hud == null or _registry == null:
		return
	var actor := _registry.get_actor(_player_id)
	if actor != null:
		_hud.set_portrait_type(actor.native_type, _install_ref)


## The ONLY Sim per-frame advance call site outside godot-port/world/ -- a
## hard constraint, not a style preference: it is what makes "one tick loop"
## a greppable fact rather than a claim. Every caller of the sim goes
## through this one function -- including the record run below, which never
## drives ticks any other way, so recording stays on the real input path
## rather than a parallel one.
##
## When recording, the player's intent for the WHOLE frame is set once,
## before the one real call below, from _scripted_intent(pre_tick) -- a
## pure function of the tick count at the start of this frame -- and every
## tick that call runs is written to the recorder afterwards carrying that
## same intent (D-01, D-06).
func _advance_sim(dt: float, focus: Vector2) -> int:
	if _scenario_name != "" and not _scenario_timeline_active:
		dt = 0.0
	if _sim == null:
		return 0
	if _session != null:
		var problem := _session.refresh_hero_movement()
		if problem != "":
			push_error(problem)
			get_tree().quit(1)
			return 0
		if _cam != null:
			var walk := _pad_left.length_squared() < 0.25 if _pad_steering else Input.is_key_pressed(KEY_SHIFT)
			problem = _session.set_hero_rate_mode(1 if walk else 2)
			if problem != "":
				push_error(problem)
				get_tree().quit(1)
				return 0
	var pre_tick := _sim.tick
	var recording := _recorder != null and _recorder.is_open()
	var intent := Vector2.ZERO
	var route_cell := PathWindow.NO_GOAL
	var player := _registry.get_actor(_player_id)
	if _held_move_active and player != null and player.local_command_direct and player.heading != Vector2.ZERO:
		# EiMove evaluates its held target against the actor's current position.
		player.native_movement.local_target = _cam.native_local_target(player.cell)
	if recording and player != null:
		intent = Vector2.ZERO if _supported_route else _scripted_intent(pre_tick)
		player.heading = intent
		player.local_command_direct = intent != Vector2.ZERO
		if _supported_route:
			route_cell = _supported_route_cell(pre_tick + 1)
			player.native_movement.rebind_position(Vector2(route_cell) + Vector2(0.5, 0.5))
			player.cell = Movement.world_to_cell(player.native_movement.world_position)
	if recording and _goal_cell != PathWindow.NO_GOAL and _sim.pending_goal_tick < 0 \
			and pre_tick < GOAL_REQUEST_TICK:
		_sim.pending_goal_actor_id = _player_id
		_sim.pending_goal = _goal_cell
		_sim.pending_goal_tick = GOAL_REQUEST_TICK
	var goal := _goal_cell if recording and pre_tick + 1 == GOAL_REQUEST_TICK else PathWindow.NO_GOAL
	var local_target := player.native_movement.local_target if player != null else Vector2(INF, INF)
	var mode := player.native_movement.mode if player != null else 2
	var clock := _cam.input_clock_snapshot() if _cam != null else {}
	_sim.native_ring_alt_pressed = Input.is_key_pressed(KEY_ALT)
	var ran := _sim.advance(dt, _registry, focus)
	if recording and ran > 0:
		var reason := _recorder.write_input(_sim.tick, intent, dt, goal,
			route_cell, intent != Vector2.ZERO, mode, local_target, clock)
		if reason != OK:
			push_error("native elapsed input could not be recorded")
			get_tree().quit(1)
	return ran


## Help and modifier releases must survive a focused inventory/list consuming
## unhandled keys. Observe these before GUI dispatch; world commands remain
## on the ordinary unhandled-input path.
func _input(event: InputEvent) -> void:
	if _android_suspended:
		get_viewport().set_input_as_handled()
		return
	if _retail_data_setup != null: return
	if _android and event is InputEventMouse:
		_android_touch = event.device == InputEvent.DEVICE_ID_EMULATION
	if _merchant_panel != null and _merchant_panel.visible:
		return
	if event is InputEventJoypadMotion:
		_on_pad_axis(event)
		return
	if event is InputEventJoypadButton:
		_on_pad_button(event)
		return
	if event is InputEventMouseMotion and event.relative.length_squared() > 4.0:
		_pad_targeting = false
	elif event.is_pressed() and not event.is_echo() and (event is InputEventMouseButton or event is InputEventKey):
		_pad_targeting = false
		_stop_pad_steering()
	if _world_cursor != null and event is InputEventMouse:
		_world_cursor.position = event.position.floor()
	# 80C76E8: middle mouse up hides UI_WND_OVERVIEWMAP (message 18), as TAB up does.
	var b := event as InputEventMouseButton
	# GUI controls consume the wheel before IsoCamera's world input sees it.
	if b != null and b.pressed and _cam != null and _inventory_open() \
			and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_cam.set_zoom_index(_cam.zoom_index + (-1 if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1))
		get_viewport().set_input_as_handled()
		return
	if b != null and b.button_index == MOUSE_BUTTON_LEFT:
		_mouse_attack_target = ActorRegistry.INVALID_ID
		if not b.pressed:
			_owns_stationary_press = false
			if _session != null: _session.release_stationary_attack()
		if _handle_panel_close_click(b):
			get_viewport().set_input_as_handled()
			return
	if b != null and b.button_index == MOUSE_BUTTON_MIDDLE and not b.pressed:
		_set_overview_hold(OVERVIEW_MOUSE, false)
		return
	var k := event as InputEventKey
	if k == null or k.echo: return
	if k.keycode == KEY_CTRL and not k.pressed:
		_owns_stationary_press = false
		if _session != null: _session.release_stationary_attack()
	if k.keycode == KEY_TAB and not k.pressed:
		_set_overview_hold(OVERVIEW_TAB, false)
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_H and k.pressed and _hud != null and _startup_ready and _help_context() != 0:
		_hud.toggle_help(_help_context())
		get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo: return
	if k.keycode == KEY_ESCAPE and _session != null and _startup_ready:
		if _merchant_panel != null and _merchant_panel.visible:
			_merchant_panel.close()
			get_viewport().set_input_as_handled()
			return
		_open_persistence("pause")
		get_viewport().set_input_as_handled()
		return
	# World shortcuts run after GUI handling; Space still activates focused modal controls.
	if k.keycode in [KEY_L, KEY_M] and not _world_input_blocked():
		_on_hud_action({KEY_L: "journal", KEY_M: "map"}[k.keycode])
		get_viewport().set_input_as_handled()
		return
	if _world_input_blocked():
		return
	if _startup_ready and _session != null:
		if POTION_KEYS.has(k.keycode):
			get_viewport().set_input_as_handled()
			_on_hud_potion(POTION_KEYS[k.keycode])
			return
		if k.keycode == KEY_F8:
			get_viewport().set_input_as_handled()
			_on_load_requested(QUICK_SLOT, true)
			return
	if k.keycode == KEY_F9 and _startup_ready and _session != null and not _session.hero_dead:
		get_viewport().set_input_as_handled()
		var snap := _session.snapshot()
		var reason := _session.error if snap.is_empty() and not _session.error.is_empty() else SaveStore.save(QUICK_SLOT,snap)
		if reason.is_empty():
			if _hud != null: _hud.show_line("Quicksave")
		else: _show_world_refusal({"ok":false,"error":reason})
		return
	if k.keycode == KEY_TAB and _area_map != null:
		_set_overview_hold(OVERVIEW_TAB, true)
		get_viewport().set_input_as_handled()
		return
	if k.keycode in [KEY_MINUS, KEY_KP_SUBTRACT, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD] and _cam != null:
		_cam.set_zoom_index(_cam.zoom_index + (1 if k.keycode in [KEY_MINUS, KEY_KP_SUBTRACT] else -1))
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_A and _session != null:
		_collect_nearby_loot()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_F11:
		get_viewport().set_input_as_handled()
		var status := PlayerSettings.toggle_fullscreen()
		if status != OK: _show_world_refusal({"ok": false, "error": "Display setting not saved: " + error_string(status)})


func _on_move_click(goal: Vector2i, raw: Vector2i = PathWindow.NO_GOAL) -> void:
	if _world_input_blocked() or _player_id == ActorRegistry.INVALID_ID or _sim == null or _sim.path_window == null:
		return
	if goal.x < 0 or goal.y < 0 or goal.x >= int(_cam.cell_limit.x) or goal.y >= int(_cam.cell_limit.y):
		return
	_held_move_active = false
	# S0: commands enter through the session. When no session exists (probe/
	# record-replay/fixed-region modes), the direct sim write remains -- those
	# modes are self-contained harnesses, not the production path.
	if _session != null:
		_session.move_command(goal, raw)
	else:
		_sim.pending_goal_actor_id = _player_id
		_sim.pending_goal = goal
		_sim.point_destination_raw = raw
		_sim.pending_goal_tick = -1
	print("click_goal\tcell=%d,%d\tactor=%d" % [goal.x, goal.y, _player_id])
	if _scenario_requested:
		_scenario_click_goal = goal
		_scenario_click_goal_count += 1


func _on_move_steer(heading: Vector2) -> void:
	if _world_input_blocked() or _session == null or _player_id == ActorRegistry.INVALID_ID:
		return
	_held_move_active = true
	var actor := _session.local_move_actor()
	if actor != null:
		_session.steer_command(heading, _cam.native_local_target(actor.cell))

func _on_steer_released() -> void:
	_held_move_active = false
	if _session != null:
		_session.end_steering()


func _notification(what: int) -> void:
	if _android:
		if what == NOTIFICATION_APPLICATION_PAUSED:
			_android_suspended = true
			_cancel_android_input()
		elif what == NOTIFICATION_APPLICATION_RESUMED:
			_android_suspended = false
			_sync_ui_input_gate()
		elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
			_cancel_android_input()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_mouse_attack_target = ActorRegistry.INVALID_ID
		_pad_focused = false
		_pad_targeting = false
		_pad_unclaimed_axes.clear()
		_pad_right = Vector2.ZERO
		_stop_pad_steering()
		_set_overview_hold(_overview_holds, false)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_pad_focused = true


func _cancel_android_input() -> void:
	if _cam != null:
		_cam._release_pointer(true)
	if _held_move_active:
		_on_steer_released()
	_owns_stationary_press = false
	if _session != null:
		_session.release_stationary_attack()
	_stop_pad_steering()
	_set_overview_hold(_overview_holds, false)
	_sync_ui_input_gate()


func _on_android_back() -> void:
	if _android_suspended:
		return
	if _retail_data_setup != null:
		_retail_data_setup.back()
		return
	_cancel_android_input()
	# Route to the existing modal/cancel owner, not a second layer of menu state.
	var back := InputEventKey.new()
	back.keycode = KEY_ESCAPE
	back.pressed = true
	get_viewport().push_input(back, true)


func _on_android_action(action: StringName) -> void:
	if not _startup_ready or _world_input_blocked():
		return
	_cancel_android_input()
	match action:
		&"art": _cast_hud_art()
		&"heal": _on_hud_potion(0)
		_: _on_hud_action(String(action))


func _on_pad_connection_changed(device: int, connected: bool) -> void:
	if connected:
		return
	_pad_unclaimed_axes.erase(device)
	if device != _pad_device:
		return
	_stop_pad_steering()
	_set_overview_hold(OVERVIEW_PAD, false)
	_pad_left = Vector2.ZERO
	_pad_right = Vector2.ZERO
	_pad_device = -1
	_pad_recenter = false
	_pad_targeting = false


func _pad_can_play() -> bool:
	return _pad_focused and _startup_ready and _session != null and _cam != null \
		and not _session.hero_dead and not _replay_active and not _probe_active \
		and not _world_input_blocked()


func _claim_pad(device: int) -> void:
	var axes: Vector4 = _pad_unclaimed_axes.get(device, Vector4.ZERO)
	_pad_device = device
	_pad_left = Vector2(axes.x, axes.y)
	_pad_right = Vector2(axes.z, axes.w)
	_pad_unclaimed_axes.clear()


func _on_pad_axis(event: InputEventJoypadMotion) -> void:
	if event.axis > JOY_AXIS_RIGHT_Y or not _startup_ready:
		return
	if _pad_device == -1:
		if not _pad_focused:
			return
		var axes: Vector4 = _pad_unclaimed_axes.get(event.device, Vector4.ZERO)
		axes[event.axis] = event.axis_value
		_pad_unclaimed_axes[event.device] = axes
		if Vector2(axes.x, axes.y).length_squared() <= PAD_DEADZONE_SQ \
				and Vector2(axes.z, axes.w).length_squared() <= PAD_DEADZONE_SQ:
			return
		_claim_pad(event.device)
	if event.device != _pad_device:
		return
	match event.axis:
		JOY_AXIS_LEFT_X: _pad_left.x = event.axis_value
		JOY_AXIS_LEFT_Y: _pad_left.y = event.axis_value
		JOY_AXIS_RIGHT_X: _pad_right.x = event.axis_value
		JOY_AXIS_RIGHT_Y: _pad_right.y = event.axis_value
	var play := _pad_can_play() and not _cam._drag_active
	var moving := _pad_left.length_squared() > PAD_DEADZONE_SQ
	if not moving or not play:
		_stop_pad_steering()
	if play and (moving or _pad_right.length_squared() > PAD_DEADZONE_SQ):
		_pad_targeting = true


func _stop_pad_steering() -> void:
	_pad_recenter = _pad_left.length_squared() > PAD_DEADZONE_SQ
	if not _pad_steering:
		return
	_pad_steering = false
	var actor := _session.local_move_actor() if _session != null else null
	if actor != null and actor.local_command_direct and actor.heading != Vector2.ZERO:
		_session.end_steering()


func _update_pad_steering() -> void:
	if _pad_recenter or _pad_left.length_squared() <= PAD_DEADZONE_SQ:
		return
	if not _pad_can_play() or _cam._drag_active:
		_stop_pad_steering()
		return
	_pad_steering = true
	_session.steer_command(_pad_heading(_pad_left))


func _pad_heading(stick: Vector2) -> Vector2:
	# Native isometric steering transform, without pointer or pixel quantization.
	return Vector2(stick.x + stick.y, stick.y - 0.5 * stick.x).normalized()


func _on_pad_button(event: InputEventJoypadButton) -> void:
	if event.is_action_released(&"pad_overview") and event.device == _pad_device:
		_set_overview_hold(OVERVIEW_PAD, false)
		get_viewport().set_input_as_handled()
		return
	if not event.pressed or not _pad_can_play() or (_pad_device != -1 and event.device != _pad_device):
		return
	if event.is_action_pressed(&"pad_pause"):
		_stop_pad_steering()
		_open_persistence("pause")
	elif event.is_action_pressed(&"pad_inventory") and _inventory_panel != null:
		_stop_pad_steering()
		_on_hud_action("inventory")
		_inventory_panel.show_backpack_focus()
	elif event.is_action_pressed(&"pad_map") and _world_map != null:
		_stop_pad_steering()
		_on_hud_action("map")
	elif event.is_action_pressed(&"pad_arts") and _hero_panel != null:
		_stop_pad_steering()
		_on_hud_action("arts")
		_hero_panel.arts.grab_focus()
	elif event.is_action_pressed(&"pad_journal") and _hero_panel != null:
		_stop_pad_steering()
		_on_hud_action("journal")
	elif event.is_action_pressed(&"pad_overview") and _area_map != null:
		_set_overview_hold(OVERVIEW_PAD, true)
	elif event.is_action_pressed(&"pad_collect"):
		_stop_pad_steering()
		_collect_nearby_loot()
	elif event.is_action_pressed(&"pad_interact"):
		_stop_pad_steering()
		_pad_interact()
	elif event.is_action_pressed(&"pad_attack") or event.is_action_pressed(&"pad_art"):
		var target := _pad_enemy()
		if event.is_action_pressed(&"pad_art"):
			var cast := _session.cast_selected_art(target)
			if cast.get("ok", false):
				_stop_pad_steering()
			_show_world_refusal(cast)
			_hud_elapsed = 1.0
		elif target != ActorRegistry.INVALID_ID:
			_stop_pad_steering()
			var attack := _session.request_attack(target)
			if attack.get("ok", false):
				_tracked_enemy = target
			_show_world_refusal(attack)
	elif event.is_action_pressed(&"pad_heal"): _on_hud_potion(0)
	elif event.is_action_pressed(&"pad_concentration"): _on_hud_potion(4)
	elif event.is_action_pressed(&"pad_antidote"): _on_hud_potion(2)
	else: return
	if _pad_device == -1:
		_claim_pad(event.device)
	_pad_targeting = true
	get_viewport().set_input_as_handled()


func _pad_world_visible(node: Node3D, screen: Rect2) -> bool:
	return is_instance_valid(node) and node.is_visible_in_tree() \
		and not _cam.is_position_behind(node.global_position) \
		and screen.has_point(_cam.unproject_position(node.global_position))


func _pad_enemy() -> int:
	var hero := _registry.get_actor(_player_id)
	if hero == null:
		return ActorRegistry.INVALID_ID
	var aim := hero.facing
	if _pad_right.length_squared() > PAD_DEADZONE_SQ:
		aim = _pad_heading(_pad_right)
	elif _pad_left.length_squared() > PAD_DEADZONE_SQ and not _pad_recenter:
		aim = _pad_heading(_pad_left)
	var best := INF
	var selected := ActorRegistry.INVALID_ID
	var screen := get_viewport().get_visible_rect()
	const RANGE_SQ := 12.0 * 12.0
	for id: int in _scripted_views:
		if not _session.is_hostile(id):
			continue
		var actor := _registry.get_actor(id)
		var offset := actor.cell - hero.cell
		var distance := offset.length_squared()
		if distance > RANGE_SQ or actor.support_layer != hero.support_layer \
				or not _pad_world_visible(_scripted_views[id].node, screen):
			continue
		var score := distance + (RANGE_SQ if aim.dot(offset.normalized()) < 0.7071068 else 0.0)
		if score < best or (score == best and id < selected):
			selected = id
			best = score
	return selected


func _pad_interact() -> void:
	var hero := _registry.get_actor(_player_id)
	if hero == null:
		return
	var screen := get_viewport().get_visible_rect()
	var best := 8.0 * 8.0
	var npc := ActorRegistry.INVALID_ID
	var container: Dictionary = {}
	for id: int in _scripted_views:
		if id == _player_id or _session.is_hostile(id):
			continue
		var actor := _registry.get_actor(id)
		if actor == null or actor.hp <= 0 or (actor.flags & ActorState.FLAG_ALIVE) == 0 \
				or actor.support_layer != hero.support_layer:
			continue
		var distance := hero.cell.distance_squared_to(actor.cell)
		if distance >= best or not _pad_world_visible(_scripted_views[id].node, screen):
			continue
		if _session.can_talk_to(actor) or _session.is_mount_target(actor):
			best = distance
			npc = id
	for trigger: String in _container_views:
		if trigger == QuestCast.REGION16_DOOR_TRIGGER: continue
		var candidate: Dictionary = _container_views[trigger]
		var view: PlayerView = candidate["view"]
		if view == null or not _pad_world_visible(view.node, screen) \
				or (_session.opened_containers.has(trigger) and candidate["record"].get("model", 0) != GameSession.HERO_CHEST):
			continue
		var record: Dictionary = candidate["record"]
		if int(record["layer"]) != hero.support_layer:
			continue
		var distance := hero.cell.distance_squared_to(Vector2(record["cell"]) + Vector2(0.5, 0.5))
		if distance < best:
			best = distance
			container = record
	for well: Dictionary in _wells:
		if well["layer"] != hero.support_layer or _session.opened_containers.has(well["trigger"]):
			continue
		var distance := hero.cell.distance_squared_to(Vector2(well["cell"]) + Vector2(0.5, 0.5))
		if distance < best and screen.intersects(_well_bounds(well)):
			best = distance
			container = well
	if hero.support_layer <= 1 and _session.native_source_context.has(QuestCast.HOTSPOTS):
		for hotspot: Dictionary in _session.native_source_context[QuestCast.HOTSPOTS].values():
			var center := Vector2(hotspot["cell"]) + Vector2(0.5, 0.5)
			var distance := hero.cell.distance_squared_to(center)
			var point := IsoCamera.cell_to_world(center)
			if distance < best and screen.has_point(_cam.unproject_position(Vector3(point.x, point.y, 0))):
				best = distance
				container = hotspot
	if not container.is_empty():
		var reason := _session.request_open_container(container)
		_show_world_refusal({"ok": reason.is_empty(), "error": reason})
	elif npc != ActorRegistry.INVALID_ID:
		var requested := _session.request_mount_interaction(npc) if _session.is_mount_target(_registry.get_actor(npc)) \
			else _session.request_talk(npc)
		_show_world_refusal(requested)
	else:
		_collect_nearby_loot()


func _focus_cell() -> Vector2:
	if _player_id != ActorRegistry.INVALID_ID:
		var p := _registry.get_actor(_player_id)
		if p != null:
			return p.cell
	if _cam == null:
		return start_cell
	return _cam.world_to_cell(Vector2(_cam.position.x, _cam.position.y))


## A fixed, deterministic schedule of movement directions, a pure function
## of the tick count alone -- positive x, then positive y, then a diagonal,
## then back -- chosen so all four axis-separated collision outcomes (x
## blocked / y free, y blocked / x free, both free, both blocked) are
## exercised against real walls over one recording run. Routed through the
## same `heading` field a keyboard would eventually set (world/actor_state.gd),
## so --record= records the real input path rather than a parallel one.
func _scripted_intent(tick: int) -> Vector2:
	var phase := (tick / 150) % 4
	if phase == 0:
		return Vector2(1.0, 0.0)
	elif phase == 1:
		return Vector2(0.0, 1.0)
	elif phase == 2:
		return Vector2(1.0, 1.0).normalized()
	return Vector2(-1.0, -1.0).normalized()


func _region_arg() -> Vector3i:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if not arg.begins_with("--region="):
			continue
		var p := arg.trim_prefix("--region=").split(",")
		if p.size() == 3:
			return Vector3i(int(p[0]), int(p[1]), int(p[2]))
	return Vector3i.ZERO


## Dress from actual equipped instances, retaining native definition and
## realized payload identity through body eligibility and the armour switch.
## --dress-garments is an explicit set-composition diagnostic, not a starting
## loadout. Native wear binds bones; it does not suppress base material tokens.
func _dress_player(install: String, models: Sacred.Models, items: Sacred.Items) -> void:
	if _player_view == null or items == null:
		return
	# The guard lives HERE and not at the call sites, so a third caller
	# cannot be added that quietly ignores the flag.
	if not _dress_player_enabled:
		print("dress\tset=none\tmembers=0\tworn=0\tarmed=0\tworn_refused=0\tarm_refused=0\tunresolved=0\tskipped=0")
		return
	var members := PackedInt32Array()
	var socket_for_member := PackedInt32Array()
	var payload_for_member: Array[PackedByteArray] = []
	if _wear_garments:
		# Explicit composition diagnostic, not the ordinary starting loadout.
		var sets := Sacred.Sets.new(install)
		if sets.found:
			members = sets.members_of(START_SET)
			var weapons := Sacred.Weapons.new(install.path_join("pak/weapon.pak"))
			for definition: int in members:
				payload_for_member.append(weapons.native_payload(items.weapon_row_of(definition)))
	elif _session != null:
		for instance: ItemInstances.Instance in _session.items.all_instances():
			if instance.location == ItemInstances.Location.EQUIPPED \
					and instance.owner_id == _player_id:
				members.append(instance.definition_id)
				socket_for_member.append(1 if instance.slot == 13 else 2 if instance.slot == 12 else 0)
				payload_for_member.append(instance.native_inline)
	var wearer: ActorState = _registry.get_actor(_player_id) if _registry != null else null
	var wearer_definition := wearer.native_type if wearer != null else 0
	var armour := Sacred.Armour.new(install, items)
	var unresolved := 0
	var skipped := 0
	var diagnostic_hand := 1
	for member_index in members.size():
		var rec := members[member_index]
		if items.is_worn(rec):
			_player_view.wear(models, items, armour, rec,
				payload_for_member[member_index], wearer_definition)
		elif items.is_bone_attached(rec):
			var nm := items.name_of(rec)
			if nm.is_empty() or models.index_of(nm) < 0:
				unresolved += 1
				continue
			var hand := diagnostic_hand if _wear_garments else socket_for_member[member_index]
			if _wear_garments:
				diagnostic_hand += 1
			if hand == 1 or hand == 2:
				_player_view.equip_item(models, items, rec, hand)
			else:
				skipped += 1
		else:
			# Jewelry and other non-mesh slots have no world attachment.
			skipped += 1
	print("dress\tsource=%s\tmembers=%d\tworn=%d\tarmed=%d\tworn_refused=%d\tarm_refused=%d\tunresolved=%d\tskipped=%d" % [
		"set-diagnostic" if _wear_garments else "native-instances", members.size(),
		_player_view.worn(), _player_view.equipped(), _player_view.worn_refused(),
		_player_view.equipped_refused(), unresolved, skipped])



## C2: one view per GROUND item instance. `place_object` places in world
## space (IsoCamera.cell_to_world), so the views attach to the scene root
## beside the player view and survive sector streaming. Non-GROUND or
## despawned instances free their view. Cheap: only runs when a kill or a
## pickup arrival set `_loot_dirty`.
func _sync_loot_views() -> void:
	if _session == null:
		return
	var seen := {}
	for inst in _session.items.all_instances():
		if inst.location != ItemInstances.Location.GROUND:
			continue
		seen[inst.instance_id] = true
		_place_ground_view(inst.instance_id, inst.definition_id, inst.cell, inst.native_state.get("ground", {}),
			inst.source_ref, inst.source_flags)
	# Coins use their negative native reference only as a view key; ownership stays in native_currency.
	for coin: Dictionary in _session.native_currency:
		if coin["consumed"]: continue
		var key := -int(coin["reference"])
		var raw: Vector3i = coin["position"]
		seen[key] = true
		_place_ground_view(key, coin["definition"], Movement.native_cell(Vector2i(raw.x,raw.y)),
			{"position": raw, "support": coin["support_ref"], "layer": coin["support_layer"],
			"placement": coin.get("native_generated_placement", {})}, -key, 0)
	for id in _loot_views.keys():
		if not seen.has(id):
			var v: GroundLootView = _loot_views[id]
			if is_instance_valid(v.node):
				v.node.hide()
				v.node.queue_free()
			_loot_views.erase(id)
	_loot_dirty = false
	_session.loot_dirty = false

func _place_ground_view(id: int, definition: int, tile: Vector2i, ground: Dictionary,
		reference: int, flags: int) -> void:
	var object := _loot_views.get(id) as GroundLootView
	if object != null and (not is_instance_valid(object.node) or object.definition_id != definition):
		if is_instance_valid(object.node): object.node.queue_free()
		_loot_views.erase(id)
		object = null
	if _shadow_items == null or _tex_pak_ref == null: return
	if _scripted_models == null:
		_scripted_models = Sacred.Models.shared(_install_ref.path_join("pak/models.pak"))
		if _scripted_models == null: return
	var cell := Vector2(tile) + Vector2(0.5,0.5)
	if ground.has("position"):
		var raw: Vector3i = ground["position"]
		cell = Movement.world_to_cell(Vector2i(raw.x,raw.y))
	var support := int(ground.get("support",0))
	var flight: Dictionary = ground.get("placement", {}).get("flight", {})
	var height: float = flight["point"].z if not flight.is_empty() else 0.0
	if flight.is_empty() and _sim != null and _sim.interior != null:
		var data := _sim.interior.cell_data(tile,support)
		var blob := _shadow_statics.blob(support) if support != 0 else PackedByteArray()
		if data.size() >= Sacred.CELL:
			height = PlayerView.NativeActorShadow.support_height(cell,data,0,float(blob[51])*28.0 if blob.size()>51 else 0.0)
	if object == null:
		object = GroundLootView.new(_scripted_models, _shadow_items, definition, _tex_pak_ref)
		if object.node == null: return
		if not object.place_object(cell, Vector2.RIGHT, height, _shadow_items.category_of(definition)):
			object.node.free()
			return
		if _native_pistol_light_position.is_finite():
			object.update_native_pistol_light(_native_pistol_light_position)
		object.node.name = "Loot_%d" % id
		object.definition_id = definition
		if object._mesh != null and reference > 0 and ((flags | _shadow_items.draw_flags(definition)) & 0x80000) != 0:
			object.node.set_meta(&"loot_sparkle_mesh", object._mesh)
			object.node.set_meta(&"loot_sparkle_reference", reference)
		add_child(object.node)
		_loot_views[id] = object
	var raw_point := Movement.cell_to_world(cell)
	var point := Vector3(raw_point.x, raw_point.y, height)
	if ground.has("position"):
		point.x = ground["position"].x
		point.y = ground["position"].y
	var layer := int(ground.get("layer", 0))
	if object.update_pose(flight.get("point", point), flight.get("rotation", Vector3.ZERO), support, layer) and _view != null:
		_view.place_actor(object.node, definition, cell, support, layer)




## --- E1 scenario accessors. Read-only views over authoritative state; no
## caller may mutate through them. ScenarioCheckpoint.capture is the only
## consumer.

## The scripted cast as handle -> creature id, in creation order. Read from
## the live QuestCast the hook ran, not from _scripted_views (which is
## renderer ownership and loses entries whose rig failed to build).
func _cast_snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _quest_cast != null:
		for e: Dictionary in _quest_cast.cast:
			out.append({"handle": e["handle"], "creature": e["creature"]})
	return out


## The hero's sampled animation identity/time, including an explicitly frozen
## still. Playback being stopped does not mean that its posed clip is absent.
func _anim_clip_state() -> Dictionary:
	var mv: ModelView = null
	if _player_view != null:
		mv = _player_view.node as ModelView
	if mv == null:
		return {"name": "", "time": NAN}
	var time := mv.anim_time()
	if not is_finite(time):
		return {"name": "", "time": NAN}
	return {"name": _player_view.action, "time": time}


func _apply_retail_start(install: String) -> bool:
	if not _campaign.is_empty() and _campaign != "underworld":
		printerr("start: unknown campaign %s" % _campaign)
		return false
	if not Sacred.Hero.TYPE_DIR.values().has(_start_class):
		printerr("start: unknown class %s" % _start_class)
		return false
	if not CampaignStart.MODELS.has(_start_class):
		printerr("start: %s has no supported body model; refusing class substitution" % _start_class)
		return false
	var selected_template := ""
	var tdir := install.path_join("templates")
	for f in _list_ptx(tdir):
		var h := Sacred.Hero.new(tdir.path_join(f))
		if h.found and h.class_dir() == _start_class:
			selected_template = f
			break
	if selected_template.is_empty():
		printerr("start: no matching retail template for %s" % _start_class)
		return false
	var base := "bin/addon" if _campaign != "" else "bin"
	var sc := Sacred.Startcode.new(install.path_join(base).path_join(_start_class))
	if sc.start_cell == Sacred.Startcode.NO_CELL:
		printerr("start: %s declares no StartPosition" % _start_class)
		return false
	_start_template = selected_template
	_player_model = CampaignStart.MODELS[_start_class]
	_scripted_objects_by_sector.clear()
	_wells = sc.wells
	for object: Dictionary in sc.objects:
		var cell: Vector2i = object["cell"]
		if cell == Sacred.Startcode.NO_CELL:
			continue
		var key := (cell.y / SECT) * 100 + cell.x / SECT
		if not _scripted_objects_by_sector.has(key):
			_scripted_objects_by_sector[key] = []
		_scripted_objects_by_sector[key].append(object)
	start_cell = Vector2(sc.start_cell)
	_retail_start = sc.start_cell
	_retail_start_layer = sc.start_layer
	print("start\tclass=%s\tmodel=%s\tcell=%d,%d\tlayer=%d\tsector=%d,%d" % [
		_start_class, _player_model, sc.start_cell.x, sc.start_cell.y, sc.start_layer,
		sc.start_cell.x / SECT, sc.start_cell.y / SECT])
	return true


## Opcode-8 authored objects are not the static.pak sprite list. Their model
## nodes belong to the sector, so unloading and revisiting cannot duplicate
## them or leave offscreen objects alive.
func _draw_scripted_objects(key: int, sector: Node3D, view: SectorView, install: String) -> void:
	if not view._objects or not _scripted_objects_by_sector.has(key) or view._interior == null:
		return
	var staging := Node3D.new()
	staging.name = "ScriptedObjects"
	staging.hide()
	sector.add_child(staging)
	_scripted_object_jobs.append({"sector": sector, "view": view, "install": install,
		"records": _scripted_objects_by_sector[key], "cursor": 0,
		"staging": staging})
	view.pending_scripted_objects += 1
	if not get_tree().process_frame.is_connected(_advance_scripted_objects):
		get_tree().process_frame.connect(_advance_scripted_objects)


## One shared allowance, not one independent coroutine allowance per sector.
## A single model construction is atomic; sector-sized groups are not.
func _advance_scripted_objects() -> void:
	var deadline := Time.get_ticks_usec() + 3000
	var detached_jobs := 0
	while not _scripted_object_jobs.is_empty() and Time.get_ticks_usec() < deadline:
		var job: Dictionary = _scripted_object_jobs[0]
		var view = job["view"]
		var sector = job["sector"]
		if not is_instance_valid(view) or not is_instance_valid(sector) \
				or sector.is_queued_for_deletion():
			if is_instance_valid(view):
				view.pending_scripted_objects -= 1
			_scripted_object_jobs.pop_front()
			continue
		# Temporary tree removal is not destruction. Resume this sector after
		# re-entry rather than permanently losing its unfinished objects.
		if not sector.is_inside_tree():
			_scripted_object_jobs.pop_front()
			_scripted_object_jobs.append(job)
			detached_jobs += 1
			if detached_jobs >= _scripted_object_jobs.size():
				break
			continue
		detached_jobs = 0
		if _scripted_models == null:
			_scripted_models = Sacred.Models.shared(String(job["install"]).path_join("pak/models.pak"))
			if _scripted_models == null:
				push_error("scripted objects: models.pak is unavailable")
				view.pending_scripted_objects -= 1
				job["staging"].queue_free()
				_scripted_object_jobs.pop_front()
				continue
		var records: Array = job["records"]
		if job["cursor"] < records.size():
			var record: Dictionary = records[job["cursor"]]
			job["cursor"] += 1
			if record["source_offset"] == QuestCast.PRISON_OFFSET and _session != null \
					and int(_session.native_source_context.get(QuestCast.PRISON_KEY, 0)) < 0:
				continue
			var built := _build_scripted_object(record, job["staging"], view)
			if not built.is_empty():
				# Prepare its capture under the hidden staging root. Showing
				# the completed group must not allocate every capture at once.
				view.place_actor(built["model"], built["type"], built["cell"],
					built["support"], built["layer"])
		if job["cursor"] == records.size():
			job["staging"].show()
			view.pending_scripted_objects -= 1
			_scripted_object_jobs.pop_front()
	if _scripted_object_jobs.is_empty():
		get_tree().process_frame.disconnect(_advance_scripted_objects)


func _sync_cage_door_view() -> void:
	if not _session.native_source_context.has(QuestCast.CAGE_KEY) and _cage_view_reference == 0:
		return
	var door: Dictionary = _session.native_source_context.get(QuestCast.CAGE_KEY, {})
	var parent: Node3D = _view._loaded.get(QuestCast.CAGE_SECTOR.y * 100 + QuestCast.CAGE_SECTOR.x) \
		if _view != null and _view._objects else null
	var reference := int(door.get("reference", 0)) if is_instance_valid(parent) and not parent.is_queued_for_deletion() else 0
	var new_view := reference != _cage_view_reference or (is_instance_valid(_cage_view) and _cage_view.get_parent() != parent)
	if new_view:
		if is_instance_valid(_cage_view): _cage_view.queue_free()
		_cage_view = null
		_cage_view_reference = reference
		if reference != 0:
			var built := _build_scripted_object({"model": QuestCast.CAGE_TYPE, "cell": QuestCast.CAGE_CELL,
				"layer": 0, "trigger": QuestCast.CAGE_HANDLE}, parent, _view)
			if built.is_empty(): return
			_cage_view = built["model"] as ModelView
			_view.place_actor(_cage_view, built["type"], built["cell"], built["support"], built["layer"])
	if not is_instance_valid(_cage_view): return
	var opened := (_session.sim.interior.state(door["trigger_id"]) & 1) != 0
	if new_view or opened != _cage_view_open:
		_cage_view_open = opened
		var model := _scripted_models.index_of(_view._items.name_of(QuestCast.CAGE_TYPE))
		var clip := _scripted_models.native_motion_entry(model, 170 if opened else 171)
		if clip >= 0 and _cage_view.play_clip(_scripted_models, clip, "", true) and new_view:
			_cage_view.freeze_anim(_cage_view.anim_length)


func _bellevue_door_hit(pointer: Vector2) -> bool:
	if not is_instance_valid(_bellevue_view) or not _bellevue_view.is_visible_in_tree():
		return false
	var mesh := _bellevue_view.find_child("Mesh", true, false) as MeshInstance3D
	return mesh != null and _screen_bounds(mesh).has_point(pointer)

func _sync_bellevue_door_view() -> void:
	var door: Dictionary = _session.native_source_context.get(QuestCast.BELLEVUE_DOOR_KEY, {})
	if door.is_empty() and not is_instance_valid(_bellevue_view):
		return
	var sector := QuestCast.BELLEVUE_SECTOR
	var parent := _view._loaded.get(sector.y * 100 + sector.x) as Node3D if _view != null and _view._objects else null
	var reference := int(door.get("reference", 0)) if is_instance_valid(parent) and not parent.is_queued_for_deletion() else 0
	# ModelCanvas takes the mesh under its viewport, not under the sector.
	var changed := reference != _bellevue_reference or parent != _bellevue_sector_node
	if changed:
		if is_instance_valid(_bellevue_view):
			_bellevue_view.queue_free()
		_bellevue_view = null
		_bellevue_reference = reference
		_bellevue_sector_node = parent
		if reference == 0:
			return
		var built := _build_scripted_object({"model": QuestCast.BELLEVUE_DOOR_TYPE,
			"cell": QuestCast.BELLEVUE_DOOR_CELL, "raw": QuestCast.BELLEVUE_DOOR_RAW,
			"layer": 0, "trigger": QuestCast.BELLEVUE_DOOR_TRIGGER}, parent, _view)
		if built.is_empty():
			return
		_bellevue_view = built["model"] as ModelView
		_view.place_actor(_bellevue_view, built["type"], built["cell"], built["support"], built["layer"])
	if not is_instance_valid(_bellevue_view):
		return
	var opened := (_session.sim.interior.state(door["trigger_id"]) & 1) != 0
	if changed or opened != _bellevue_open:
		_bellevue_open = opened
		var model := _scripted_models.index_of(_view._items.name_of(QuestCast.BELLEVUE_DOOR_TYPE))
		var clip := _scripted_models.native_motion_entry(model, 170 if opened else 171)
		if clip >= 0 and _bellevue_view.play_clip(_scripted_models, clip, "", true) and changed:
			_bellevue_view.freeze_anim(_bellevue_view.anim_length)


func _sync_region_chest_view() -> void:
	_sync_authored_chest_view(_session.region_chest(),QuestCast.REGION_CHEST_TRIGGER)

func _sync_authored_chest_view(record: Dictionary, trigger: String) -> void:
	var reference := int(record.get("reference",0))
	if reference == 0 and not _container_views.has(trigger): return
	var cell: Vector2i = record.get("cell",Vector2i(-64,-64)) / SECT
	var parent := _view._loaded.get(cell.y * 100 + cell.x) as Node3D if reference > 0 and _view != null and _view._objects else null
	var existing: Dictionary = _container_views.get(trigger, {})
	var object: PlayerView = existing.get("view")
	if object != null and is_instance_valid(object.node):
		if reference != 0 and existing["record"]["reference"] == reference and object.node.get_parent() == parent: return
		object.node.queue_free()
	_container_views.erase(trigger)
	if reference == 0 or not is_instance_valid(parent) or parent.is_queued_for_deletion(): return
	var built := _build_scripted_object(record, parent, _view)
	if not built.is_empty():
		_view.place_actor(built["model"], built["type"], built["cell"], built["support"], built["layer"])


func _sync_quest_door_view(trigger: String, cell: Vector2i) -> void:
	var store := _sim.interior.triggers if _sim.interior != null else null
	var reference := store.script_trigger_reference(trigger) if store != null else 0
	if reference == 0 and not _container_views.has(trigger): return
	var sector := cell / SECT
	var parent := _view._loaded.get(sector.y * 100 + sector.x) as Node3D if _view != null and _view._objects else null
	var entry: Dictionary = _container_views.get(trigger, {})
	var object: PlayerView = entry.get("view")
	var active := reference > 16 and is_instance_valid(parent) and not parent.is_queued_for_deletion()
	var built_now := false
	if object != null and (not is_instance_valid(object.node) or not active \
			or object.node.get_parent() != parent or entry["record"]["reference"] != reference):
		if is_instance_valid(object.node): object.node.queue_free()
		_container_views.erase(trigger)
		object = null
	if not active: return
	if object == null:
		var record: Dictionary
		match trigger:
			QuestCast.REGION22_DOOR_TRIGGER: record = _session.region22_door()
			QuestCast.REGION16_DOOR_TRIGGER: record = _session.region16_door()
			_: record = _session.underworld_door(trigger) if QuestCast.UNDERWORLD_DOORS.has(trigger) else _session.porto_door(trigger)
		if record.is_empty(): return
		var built := _build_scripted_object(record, parent, _view)
		if built.is_empty(): return
		_view.place_actor(built["model"], built["type"], built["cell"], built["support"], built["layer"])
		object = _container_views[trigger]["view"]
		entry = _container_views[trigger]
		built_now = true
	var opened := (store.state(entry["record"]["trigger_id"]) & 1) != 0
	if built_now or opened != entry.get("opened"):
		entry["opened"] = opened
		var node := object.node as ModelView
		var clip := _scripted_models.native_motion_entry(object.model_index, 170 if opened else 171)
		if clip >= 0 and node.play_clip(_scripted_models, clip, "", true) and built_now:
			node.freeze_anim(node.anim_length)


func _build_scripted_object(record: Dictionary, sector: Node3D, view: SectorView) -> Dictionary:
	var type_id: int = record["model"]
	# The enqueue guard checked _interior, but streaming can unload the
	# interior between the job's enqueue and this deferred build step.
	if view._interior == null:
		return {}
	var name := view._items.name_of(type_id)
	if name.is_empty():
		push_warning("scripted objects: unresolved model for type %d" % type_id)
		return {}
	var cell := Vector2(record["cell"]) + Vector2(0.5, 0.5)
	if record.has("raw"):
		cell = Movement.world_to_cell(record["raw"])
	var support_ref := view._interior.initial_support_ref(record["cell"], type_id, record["layer"])
	var base_height := 0.0
	if support_ref != 0:
		var support := view._statics.blob(support_ref)
		if support.size() <= 51:
			push_error("scripted objects: unresolved support %d" % support_ref)
			return {}
		base_height = float(support[51]) * 28.0
	var data := view._interior.cell_data(record["cell"], support_ref)
	var height := PlayerView.NativeActorShadow.support_height(cell, data, 0, base_height)
	var heading := Movement.heading_from_degrees(
		view._items.initial_heading_degrees(type_id))
	var object := PlayerView.new(_scripted_models, name, view._tex_pak,
		view._items.texture_of(type_id), view._items.material_fx_of(type_id))
	if object.node == null:
		return {}
	var category := view._items.category_of(type_id)
	if not object.place_object(cell, heading, height, category):
		push_error("scripted objects: unresolved native placement for type %d" % type_id)
		object.node.free()
		return {}
	object.node.name = "ScriptedObject_%s" % record["trigger"]
	sector.add_child(object.node)
	if (category == 4 or record.get("signpost", false) or trigger_is_quest_door(record["trigger"]) or record.get("porto", false)) \
			and not str(record["trigger"]).is_empty():
		var trigger := str(record["trigger"])
		_container_views[trigger] = {"view": object, "record": record, "stash_mesh": object._mesh if category == 4 else null}
		if type_id != GameSession.HERO_CHEST and _session != null and _session.opened_containers.has(trigger):
			_play_stash_open(object, true)
	return {"model": object.node, "type": type_id, "cell": cell,
		"support": support_ref, "layer": record["layer"]}


func trigger_is_quest_door(trigger: String) -> bool:
	return trigger in [QuestCast.REGION22_DOOR_TRIGGER, QuestCast.REGION16_DOOR_TRIGGER] or QuestCast.UNDERWORLD_DOORS.has(trigger)


func _play_stash_open(object: PlayerView, finished: bool, opened := true) -> void:
	var clip := _scripted_models.native_motion_entry(object.model_index, 170)
	var mesh_view := object.node as ModelView
	if clip >= 0 and mesh_view.play_clip(_scripted_models, clip, "", true) and finished:
		mesh_view.freeze_anim(mesh_view.anim_length if opened else 0.0)


## The chosen spawn cell as a fact line, its class, the component size and how
## many sectors were scanned. `--spawn=cx,cy` (a debugging override, not part
## of the falsifiable path) and the retail StartPosition below both skip the
## scan, so component/sectors read 0 in those cases rather than reporting a
## measurement that never ran.
func _resolve_spawn(walk: Walkable) -> Dictionary:
	if _has_spawn_override:
		var cls := walk.class_at(floori(_spawn_override.x), floori(_spawn_override.y))
		return {"cell": _spawn_override, "class": cls, "component": 0, "sectors": 0, "bbox": Rect2i()}
	# Retail's own StartPosition, used AS the spawn rather than as a search
	# seed. derive_spawn exists because nothing said where a character begins;
	# now something does, and "the largest walkable component within 121
	# sectors" is a worse answer than the cell the shipped game uses. Guarded
	# on walkability, because a cell retail accepts is not automatically open
	# under this port's navmesh -- if it is closed the derivation below still
	# runs and the run still produces a player.
	if _retail_start != Vector2i(-1, -1) and walk.is_open(_retail_start.x, _retail_start.y):
		var rc := Vector2(_retail_start) + Vector2(0.5, 0.5)
		return {"cell": rc, "class": walk.class_at(_retail_start.x, _retail_start.y),
			"component": 0, "sectors": 0, "bbox": Rect2i()}
	var centre := Vector2i(int(start_cell.x) / SECT, int(start_cell.y) / SECT)
	var best := walk.derive_spawn(centre)
	if best.is_empty():
		return {}
	var seed: Vector2i = best["seed"]
	var cell := Vector2(seed) + Vector2(0.5, 0.5)   # the cell's centre, not its lower corner
	var cls := walk.class_at(seed.x, seed.y)
	return {"cell": cell, "class": cls, "component": int(best["count"]), "sectors": int(best["sectors_scanned"]),
		"bbox": best.get("bbox", Rect2i())}


## BFS over open cells reachable from `spawn_cell`, bounded to `bbox` when
## non-empty, returning the farthest-by-cell-distance reachable cell found --
## i.e. a cell get_id_path() is GUARANTEED able to reach, since it is
## discovered by literally walking the same connectivity a path search
## would. Deliberately NOT a bbox-corner scan: a bbox corner can be open
## while belonging to a different, disconnected pocket of the same
## rectangular bbox (Walkable's own storey-ambiguity ponytail note,
## world/walkable.gd:70-74, is exactly this kind of surprise), which
## get_id_path() could never actually reach. Capped at MAX_VISITED so an
## unbounded bbox (the --spawn= override path, whose bbox is always empty)
## cannot turn one BFS into an unbounded scan.
func _goal_from_component(walk: Walkable, spawn_cell: Vector2, bbox: Rect2i) -> Vector2i:
	const MAX_VISITED := 20000
	const NEIGHBOURS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var start := Vector2i(floori(spawn_cell.x), floori(spawn_cell.y))
	if not walk.is_open(start.x, start.y):
		return PathWindow.NO_GOAL
	var bounded := bbox.size != Vector2i.ZERO
	var visited := {start: true}
	var queue: Array[Vector2i] = [start]
	var farthest := start
	var farthest_d2 := 0
	var qi := 0
	while qi < queue.size() and visited.size() < MAX_VISITED:
		var cur: Vector2i = queue[qi]
		qi += 1
		var d2 := (cur - start).length_squared()
		if d2 > farthest_d2:
			farthest_d2 = d2
			farthest = cur
		for d: Vector2i in NEIGHBOURS:
			var n := cur + d
			if bounded and not bbox.has_point(n):
				continue
			if visited.has(n) or not walk.is_open(n.x, n.y):
				continue
			visited[n] = true
			queue.append(n)
	return farthest


## --window-probe: a no-session self-check of PathWindow's pure geometry --
## no camera, no view, no registry, no Sim tick loop, only the static origin
## function and the two static geometry helpers. Task 2's acceptance gate
## parses this function's own stdout, so every printed line follows the
## house fact-line convention and every assertion prints a PASS/MISMATCH
## verdict token rather than merely trusting silence -- `grep -q MISMATCH`
## on the whole output is the gate's one failure check.
func _window_probe(world: Sacred.World) -> void:
	var stride := PathWindow.STRIDE
	# Cells spanning several stride buckets on both sides of zero -- negative
	# cells included, since origin_for() must floor-divide correctly there
	# too, matching Movement.sweep's own negative-coordinate precedent.
	var cells: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(stride - 1, 0), Vector2i(stride, 0),
		Vector2i(2 * stride, 0), Vector2i(2 * stride + 3, 3),
		Vector2i(-1, -1), Vector2i(-stride, -stride), Vector2i(-stride - 1, -stride - 1),
		Vector2i(-2 * stride, 5),
	]
	var mismatch := false
	var prev_origin := Vector2i.ZERO
	var prev_bucket := Vector2i.ZERO
	var has_prev := false
	for cell: Vector2i in cells:
		var origin := PathWindow.origin_for(cell)
		print("window\tcell=%d,%d\torigin=%d,%d" % [cell.x, cell.y, origin.x, origin.y])
		var bucket := Vector2i(floori(float(cell.x) / float(stride)), floori(float(cell.y) / float(stride)))
		if has_prev:
			if bucket == prev_bucket:
				var verdict := "PASS" if origin == prev_origin else "MISMATCH"
				if verdict == "MISMATCH":
					mismatch = true
				print("window\tcheck=same_bucket_same_origin\t%s" % verdict)
			else:
				var expect := prev_origin + (bucket - prev_bucket) * stride
				var verdict := "PASS" if origin == expect else "MISMATCH"
				if verdict == "MISMATCH":
					mismatch = true
				print("window\tcheck=adjacent_bucket_one_stride\t%s" % verdict)
		prev_origin = origin
		prev_bucket = bucket
		has_prev = true

	# Same cell twice, unrelated work between -- origin_for() is `static` and
	# reads nothing but its argument, so repeating it must reproduce exactly.
	var repeat_cell := Vector2i(37, -91)
	var first := PathWindow.origin_for(repeat_cell)
	var _unrelated := PathWindow.point_count() + int(PathWindow.max_corner_distance())
	var second := PathWindow.origin_for(repeat_cell)
	var det_verdict := "PASS" if first == second else "MISMATCH"
	if det_verdict == "MISMATCH":
		mismatch = true
	print("window\tcheck=repeat_call_determinism\t%s" % det_verdict)

	var point_count := PathWindow.point_count()
	var world_cells := int(world.size.x) * int(world.size.y) * SECT * SECT
	var ratio := float(point_count) / float(world_cells)
	print("window\tpoint_count=%d\tworld_cells=%d\tratio=%.6f" % [point_count, world_cells, ratio])

	var max_dist := PathWindow.max_corner_distance()
	print("window\tmax_corner_dist=%.6f\tr_load=%.6f\tbelow_r_load=%s" % [
		max_dist, Sim.R_LOAD, max_dist < Sim.R_LOAD])

	print("window\tresult=%s" % ("MISMATCH" if mismatch else "PASS"))
	get_tree().quit(1 if mismatch else 0)


## --level-census (06-01 Task 1): re-runs the research pass's strings-level
## family census through the real pipeline -- Sacred.Items' own `_name`
## table, the same one the swap reads, never a second parse of the pak.
## Regexes, re-stated here as named constants so a future regex edit cannot
## silently change what each arm meant in THIS measurement:
##   current         -- the exact pattern Items._init uses today.
##   trailing-letter -- current with one optional trailing ASCII letter after
##                      the final part number (the `_0_00A` / `_0_BODEN`
##                      shape), so the price and coverage of the parser-
##                      extension question are measured, not guessed.
##   control         -- deliberately wrong: requires a THREE-digit part
##                      number. It MUST differ from current on at least one
##                      named family; a census whose control cannot disagree
##                      certifies nothing -- printed as control_check.
##                      (06-01 executor note: the plan's literal two-digit
##                      variant was measured first and produced IDENTICAL
##                      counts on all six families -- their parseable parts
##                      are all already two-digit -- so it certified nothing
##                      at family level and was replaced by this stricter
##                      variant, satisfying the contract the plan itself
##                      states: the control must be able to disagree.)
## --interior-probe (06-03 Task 1): a scripted-cell tracer through the REAL
## Sim.tick_once -> Interior.derive -> output_hook -> Replay.Dumper path. Direct
## cell assignment is probe scaffolding only; Task 2 separately proves movement.
## Site is 06-02 row 625's measured OZELT1 tent: sector 53,28, region anchor
## 3410,1829 size 16x19, door 3422,1844, interior floor 3420,1840.
func _interior_probe(world: Sacred.World, statics: Sacred.Statics, items: Sacred.Items) -> void:
	if statics == null or items == null or _dump_path == "":
		printerr("interior_probe\trequires static.pak, items.pak and --dump=PATH")
		get_tree().quit(1)
		return
	var walk := Walkable.new(world)
	var footprints := Sacred.Footprints.new(statics, items)
	var resolved := footprints.resolve(world.sector(53, 28), 53, 28)
	var target_index := -1
	for index: int in resolved:
		var fp: Dictionary = resolved[index]
		if String(fp["family"]).begins_with("OZELT1"):
			target_index = index
			break
	if target_index < 0:
		printerr("interior_probe\tno OZELT1 footprint in measured sector 53,28")
		get_tree().quit(1)
		return
	var target_key := 53 * 1000000 + 28 * 1000 + target_index
	var interior := _sim.interior
	var sim := Sim.new(_tick_hz)
	var reg := ActorRegistry.new()
	var outside := Vector2(3420.5, 1826.5)  # north wall-negative side, row 625
	var actor_id := reg.spawn(_first_real_record_id(), outside, 100, 100)
	reg.get_actor(actor_id).heading = Vector2.ZERO
	sim.focus_actor_id = actor_id
	sim.interior = interior
	var dumper := Replay.Dumper.new(_dump_path)
	if not dumper.is_open():
		get_tree().quit(1)
		return
	sim.output_hook = func(tick: int, dropped: int, astar_event: Dictionary) -> void:
		dumper.write_tick(tick, reg)
		dumper.write_astar(tick, astar_event)
		dumper.write_swap(tick, interior.last_changes())
		for change: Dictionary in interior.last_changes():
			print("interior_probe\ttick=%d\tregion=%d\tfrom=%s\tstate=%s\tfamily=%s" % [
				tick, change["key"], Interior.state_name(change["from"]),
				Interior.state_name(change["to"]), change["family"]])
	var sequence: Array[Vector2] = [
		outside, Vector2(3422.5, 1844.5), Vector2(3420.5, 1840.5), outside,
	]
	for position: Vector2 in sequence:
		reg.get_actor(actor_id).cell = position
		sim.tick_once(reg, position)
	dumper.close()
	var states := interior.current()
	print("interior_probe\tresult=%s\tregion=%d\tmixed=%d" % [
		"PASS" if states.get(target_key, Interior.State.EXTERIOR) == Interior.State.EXTERIOR else "FAIL",
		target_key, footprints.mixed])
	get_tree().quit(0)


const CENSUS_RX := {
	"current": "_(\\d)(?:U(\\d))?_\\d+$",
	"trailing-letter": "_(\\d)(?:U(\\d))?_\\d+[A-Za-z]?$",
	"control": "_(\\d)(?:U(\\d))?_\\d\\d\\d+$",
}
const CENSUS_FAMILIES := [
	"OZELT1", "BLACKSMITH", "KLOSTER_KAPELLE01",
	"ARENA_V", "ARENA_DUNGEON", "KELLER_PENTA",
]
const CENSUS_RX_ORDER := ["current", "trailing-letter", "control"]

func _level_census(items: Sacred.Items) -> void:
	if items == null:
		push_error("OpenHeilig: --level-census needs items.pak")
		return
	var results := {}
	for rxname in CENSUS_RX_ORDER:
		var rx := RegEx.create_from_string(CENSUS_RX[rxname])
		results[rxname] = items.census(CENSUS_FAMILIES, rx)
		for r in results[rxname]:
			print("census\t%s\t%s\tnamed=%d\tparseable=%d" % [
				r["prefix"], rxname, r["named"], r["parseable"]])
		var t := items.census_totals(rx)
		print("census_total\t%s\tnamed=%d\tparseable=%d" % [
			rxname, t["named"], t["parseable"]])
	var differing: Array[String] = []
	for i in CENSUS_FAMILIES.size():
		var cur: Dictionary = results["current"][i]
		var ctl: Dictionary = results["control"][i]
		if ctl["parseable"] != cur["parseable"]:
			differing.append(cur["prefix"])
	print("control_check=%s\tdiffering=%s" % [
		"PASS" if differing.size() > 0 else "FAIL", ",".join(differing)])


## --family-scan=PREFIX[,PREFIX...] (06-01 Task 2): world-wide sector
## localisation by sprite-name prefix. Walks the whole sector grid in
## ascending gy*100+gx order (two runs print byte-identical output), decodes
## each cell's object handle exactly the way SectorView._build_objects does
## (the `i * Sacred.CELL + 4` offset), resolves it through
## Statics.get_object -> mixed.pak sprite id -> Items.name_of, and counts
## names beginning with each prefix. Prints one `scan` fact line per
## (prefix, sector) with a non-zero count, a `scan_progress` line every 500
## populated sectors (a stuck run is distinguishable from a slow one), one
## `arena_site` summary per prefix, a `coverage` line per hit sector (region
## records at the site -- zero records means the player cannot path there),
## and, when the run carries ARENA_V plus a cellar prefix, the
## cellar_position verdict. A full grid pass is allowed to take minutes.
func _family_scan(world: Sacred.World, statics: Sacred.Statics,
		items: Sacred.Items, prefixes: PackedStringArray) -> void:
	if statics == null or items == null:
		push_error("OpenHeilig: --family-scan needs static.pak and items.pak")
		return
	var by_sector := {}   # prefix -> {Vector2i: count}
	for p in prefixes:
		by_sector[p] = {}
	var populated := 0
	for gy in world.size.y:
		for gx in world.size.x:
			if not world.has_sector(gx, gy):
				continue
			populated += 1
			if populated % 500 == 0:
				print("scan_progress\tpopulated=%d" % populated)
			var cells := world.entries(gx, gy)
			if cells.is_empty():
				continue
			var here := {}   # prefix -> count, this sector only
			for i in Sacred.SECT * Sacred.SECT:
				var o := statics.get_object(cells.decode_u32(i * Sacred.CELL + 4))
				if o.is_empty():
					continue
				var nm := items.name_of(o["type"])
				for p in prefixes:
					if nm.begins_with(p):
						here[p] = here.get(p, 0) + 1
			for p in prefixes:
				if here.get(p, 0) > 0:
					by_sector[p][Vector2i(gx, gy)] = here[p]
					print("scan\tprefix=%s\tsector=%d,%d\tcount=%d" % [
						p, gx, gy, here[p]])
	# Per-prefix site summary: hit sectors ascending plus total sprites.
	var hit_union := {}   # Vector2i -> true
	for p in prefixes:
		var sectors: Array = by_sector[p].keys()
		sectors.sort_custom(func(a, b): return a.y * 100 + a.x < b.y * 100 + b.x)
		var total := 0
		var names: Array[String] = []
		for s in sectors:
			total += by_sector[p][s]
			names.append("%d,%d" % [s.x, s.y])
			hit_union[s] = true
		print("arena_site\tprefix=%s\tsprites=%d\tsectors=[%s]" % [
			p, total, ";".join(names)])
	print("scan_summary\tprefixes=%s\thits=%d" % [",".join(prefixes), hit_union.size()])
	# The disposition datum: does the cellar art stand at the arena, or
	# somewhere disjoint? Only computable when the run carries both sides.
	if "ARENA_V" in by_sector \
			and ("ARENA_DUNGEON" in by_sector or "KELLER_PENTA" in by_sector):
		var arena: Array = by_sector["ARENA_V"].keys()
		var cellar: Array = []
		for cp in ["ARENA_DUNGEON", "KELLER_PENTA"]:
			if cp in by_sector:
				cellar.append_array(by_sector[cp].keys())
		cellar.sort_custom(func(a, b): return a.y * 100 + a.x < b.y * 100 + b.x)
		var verdict := "absent"
		if cellar.size() > 0:
			verdict = "co-located"
			for c in cellar:
				var near := false
				for a in arena:
					if maxi(absi(c.x - a.x), absi(c.y - a.y)) <= 1:
						near = true
						break
				if not near:
					verdict = "disjoint"
					break
		var arena_names: Array[String] = []
		arena.sort_custom(func(a, b): return a.y * 100 + a.x < b.y * 100 + b.x)
		for s in arena:
			arena_names.append("%d,%d" % [s.x, s.y])
		var cellar_names: Array[String] = []
		for s in cellar:
			cellar_names.append("%d,%d" % [s.x, s.y])
		print("cellar_position=%s\tarena_sectors=[%s]\tcellar_sectors=[%s]" % [
			verdict, ";".join(arena_names), ";".join(cellar_names)])
	# Region-record coverage at every hit sector: no records, no path.
	var cov: Array = hit_union.keys()
	cov.sort_custom(func(a, b): return a.y * 100 + a.x < b.y * 100 + b.x)
	for s in cov:
		var regions := Sacred.Regions.new(world.sector(s.x, s.y), s.x, s.y)
		var recs: Array[String] = []
		for r in regions.list:
			recs.append("%d,%d %dx%d" % [
				r["cell"].x, r["cell"].y, r["size"].x, r["size"].y])
		print("coverage\tsector=%d,%d\tregions=%d\trecs=[%s]" % [
			s.x, s.y, regions.list.size(), ";".join(recs)])


## --follow-probe: IsoCamera.follow_world() fed a projected point carrying a
## deliberate sub-cell fraction, at each of the three measured ZOOM_SCALES
## steps in turn. No session, no player, no streaming -- pure geometry,
## mirroring --window-probe's shape (R3.4: the three measured steps, proven
## by a printed check rather than asserted). A real IsoCamera is built and
## added to the tree (never a hand-rolled stand-in) because follow_world's
## own odd-viewport-height guard reads get_viewport(), which needs a node
## actually in the scene tree to answer.
func _follow_probe() -> void:
	# 3232.37,3232.61: fractional in both cell axes, so cell_to_world's
	# (x-y)/(x+y) combination keeps a non-trivial fraction on both projected
	# world axes too -- verified by hand to differ from its snapped target
	# at all three zoom steps, not just a coincidental one.
	var probe_cell := Vector2(3232.37, 3232.61)
	var cam := IsoCamera.new()
	add_child(cam)
	var mismatch := false
	for i in IsoCamera.ZOOM_SCALES.size():
		cam.set_zoom_index(i)
		var scale: float = cam.get_viewport().get_visible_rect().size.y / cam.size
		var unsnapped := IsoCamera.cell_to_world(probe_cell)
		cam.follow_world(Movement.cell_to_world(probe_cell))
		var snapped := Vector2(cam.position.x, cam.position.y)
		# Independent of follow_world's own arithmetic: "on the pixel grid at
		# scale s" means snapped*s is a whole number, checked here rather
		# than trusted from how the value was produced.
		var on_grid := is_equal_approx(snapped.x * scale, roundf(snapped.x * scale)) \
			and is_equal_approx(snapped.y * scale, roundf(snapped.y * scale))
		if not on_grid:
			mismatch = true
		print("follow\tstep=%d\tscale=%.6f\tunsnapped=%.6f,%.6f\tsnapped=%.6f,%.6f\tverdict=%s" % [
			i, scale, unsnapped.x, unsnapped.y, snapped.x, snapped.y,
			"MISMATCH" if not on_grid else "PASS"])
	cam.queue_free()
	get_tree().quit(1 if mismatch else 0)




## Builds the Walkable navmesh, derives (or takes the override for) the
## spawn cell, spawns the player, and dispatches into a record run or a
## replay run. Normally builds no camera or SectorView at all --
## _focus_cell() resolves through the player once one exists (above), so
## neither mode depends on anything drawn, matching _show_model's no-view
## shape.
##
## --liveview (Task 3 Gate 2 only) is the one exception: paired with
## --record=, it builds the camera, the streamer and the player mesh exactly
## like the default streaming branch does, so the recording run has the
## whole view layer switched on -- camera following, sectors streaming,
## player drawn -- while --replay= (no --liveview passed) stays exactly the
## no-view path it always was. D-14 says camera/streaming state must never
## reach the dump; the only way to prove that is to make the two runs differ
## in nearly everything BUT the simulation, which is what this gives Gate 2.
func _run_record_or_replay(world: Sacred.World, install: String, tex_pak: Sacred.Pak,
		tiles: Sacred.Tiles, statics: Sacred.Statics, mixed: Sacred.Mixed, items: Sacred.Items,
		footprints: Sacred.Footprints) -> void:
	var argv := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	var live_view := "--liveview" in argv
	var walk := Walkable.new(world)
	walk.interior = _sim.interior
	if walk.interior != null:
		walk.support_layer = _retail_start_layer
		walk.support_ref = walk.interior.initial_support_ref(
			_retail_start, _player_type, _retail_start_layer)
	var spawn := _resolve_spawn(walk)
	if spawn.is_empty():
		printerr("record/replay\tno walkable spawn cell found")
		get_tree().quit(1)
		return
	var cell: Vector2 = spawn["cell"]
	print("spawn\tcell=%.6f,%.6f\tclass=%d\tcomponent=%d\tsectors=%d" % [
		cell.x, cell.y, spawn["class"], spawn["component"], spawn["sectors"]])

	var carried_interior := _sim.interior
	_session = GameSession.new_game(install, cell, _hero_path, _start_template)
	if _session.error != "":
		push_error(_session.error)
		get_tree().quit(1)
		return
	_registry = _session.registry
	_player_id = _session.player_id
	_sim = _session.sim
	_sim.tick_hz = _tick_hz
	_sim.interior = carried_interior
	_sim.walk = walk
	walk.bind_chests(_session._source_bootstrap.objects, items)
	_sim.focus_actor_id = _player_id
	var interior := _sim.interior
	if interior != null:
		interior.place_focus(cell, _player_type, _retail_start_layer)
		var player := _registry.get_actor(_player_id)
		player.support_ref = interior.support_ref()
		player.support_layer = interior.support_layer()
		walk.support_ref = player.support_ref
		walk.support_layer = player.support_layer

	if live_view and _record_path != "":
		_cam = IsoCamera.new()
		_cam.cell_limit = Vector2(world.size) * SECT
		add_child(_cam)
		if is_finite(_input_clock_start):
			_cam.set_input_clock(_input_clock_start)
		elif _live_elapsed:
			_cam.frame_input_clock = _native_input_seconds
		_view = SectorView.new()
		_view.name = "SectorView"
		_view.setup(_cam, tex_pak, tiles, world, statics, mixed, items,
			{"interior": interior})
		_view.sector_built.connect(_draw_scripted_objects.bind(_view, install))
		add_child(_view)
		_cam.set_zoom_index(1)
		_cam.look_at_cell(cell)
		var models_pak := Sacred.Pak.new(install.path_join("pak/models.pak"))
		if models_pak.is_open():
			_player_view = PlayerView.new(Sacred.Models.new(models_pak), _player_model,
				tex_pak, items.texture_of(_player_type) if items != null else -1)
			if _player_view.node != null:
				add_child(_player_view.node)
				_player_view.configure_actor(_player_type, items, _shadow_creatures)
				_player_shadow_heading = _player_view.initial_shadow_heading
				_player_shadow_last_facing = _registry.get_actor(_player_id).facing
				print("player\tmodel=%s\tindex=%d\tverts=%d\ttris=%d" % [
					_player_model, _player_view.model_index,
					_player_view.vertex_count, _player_view.triangle_count])
				_dress_player(install, Sacred.Models.new(models_pak), items)
				_animate_hero(Sacred.Models.new(models_pak))

	# Plan 04-02: the sliding path window and its one scripted goal request,
	# derived from the ACTUAL spawn component -- never a hardcoded cell, so
	# it stays a real goal against whatever install is loaded.
	_path_window = PathWindow.new(walk)
	_sim.path_window = _path_window
	var bbox: Rect2i = spawn.get("bbox", Rect2i())
	_goal_cell = _goal_from_component(walk, cell, bbox)
	if _supported_route:
		_goal_cell = PathWindow.NO_GOAL
		print("supported-route\tname=supported-in-out\toutside=%d,%d\tdoor=%d,%d\tinterior=%d,%d\tstep=%d,%d\tregion=%d,%d,%d\tinterior_tick=%d\texterior_tick=%d\twalked_cells=%d\tcontrol=default-zero-swap" % [
			SUPPORTED_ROUTE_OUTSIDE.x, SUPPORTED_ROUTE_OUTSIDE.y,
			SUPPORTED_ROUTE_DOOR.x, SUPPORTED_ROUTE_DOOR.y,
			SUPPORTED_ROUTE_INTERIOR.x, SUPPORTED_ROUTE_INTERIOR.y,
			SUPPORTED_ROUTE_STEP.x, SUPPORTED_ROUTE_STEP.y,
			SUPPORTED_ROUTE_REGION.x, SUPPORTED_ROUTE_REGION.y, SUPPORTED_ROUTE_REGION.z,
			SUPPORTED_ROUTE_INTERIOR_TICK, SUPPORTED_ROUTE_EXTERIOR_TICK, SUPPORTED_ROUTE_PATH.size()])
	else:
		print("goal\tcell=%d,%d" % [_goal_cell.x, _goal_cell.y])

	if _dump_path != "":
		_dumper = Replay.Dumper.new(_dump_path)
		if _dumper.is_open():
			# ponytail-adjacent bugfix, not a placeholder: the closure takes
			# tick/dropped/astar_event as call() arguments rather than
			# capturing `sim` (which IS _sim, the object this closure is
			# stored ON as output_hook) -- capturing it would make Sim hold
			# a Callable that holds a strong ref back to Sim itself, a
			# self-cycle RefCounted's plain refcounting can never collect,
			# which is exactly what leaked ~120 objects (Sim + its reg +
			# walk + walk's whole _region_cache) at process exit until this
			# fix. `path_window` is safe to capture -- it holds no reference
			# back to Sim.
			var dumper := _dumper
			var reg := _registry
			# `interior` is another non-Sim RefCounted capture, like path_window:
			# it holds no reference back to Sim, so no self-cycle is introduced.
			_sim.output_hook = func(tick: int, dropped: int, astar_event: Dictionary) -> void:
				dumper.write_tick(tick, reg)
				dumper.write_astar(tick, astar_event)
				dumper.write_swap(tick, interior.last_changes())

	if _record_path != "":
		await _run_record()
	else:
		await _run_replay()


## Drives the normal per-frame loop (via _process -> _advance_sim, the one
## real advance call site) until _autoplay_ticks ticks have run, writing
## input/gap lines the whole way, then closes the recording and the dump
## and quits.
func _run_record() -> void:
	_recorder = Replay.Recorder.new(_record_path, _sim.tick_hz, _registry.get_actor(_player_id).cell, _player_id)
	if not _recorder.is_open():
		get_tree().quit(1)
		return
	for _i in RECORD_FRAME_BUDGET:
		await get_tree().process_frame
		if not is_instance_valid(self):
			return
		if _sim.tick >= _autoplay_ticks:
			break
	_recorder.close()
	if _dumper != null:
		_dumper.close()
	get_tree().quit(0)


## Suppresses _process()'s normal advance call (_replay_active, mirroring
## _probe_active) and hands the whole drive loop to Replay.replay(), which
## drives one tick per recorded line straight through Sim's per-tick entry
## point and never touches the accumulator (D-04).
func _run_replay() -> void:
	_replay_active = true
	# Task 3: the third perturbation mode. Off unless --falsify-mode=origin
	# is passed alongside --falsify=TICK -- the offset itself is a plain
	# number sourced here at the composition root (ORIGIN_PERTURB_OFFSET),
	# never anything camera-derived and never anything inside world/.
	var origin_perturb := ORIGIN_PERTURB_OFFSET if _falsify_mode == "origin" else Vector2i.ZERO
	var err := Replay.replay(_replay_path, _sim, _registry, _player_id,
		_falsify_tick, _falsify_mode, origin_perturb)
	if _dumper != null:
		_dumper.close()
	get_tree().quit(0 if err == OK else 1)


## Pumps the same progressive streamer used during play. A frame-count limit
## is invalid once construction deliberately spans many inexpensive frames.
## Timeout is an error, never permission to measure a partially built scene.
## Scenario timelines start here: the input clock restarts from its injected value,
## and the simulation and gear tick count timeline frames only.
func begin_scenario_timeline() -> void:
	_scenario_timeline_active = true
	_timeline_start_frame = Engine.get_process_frames()
	if _cam != null and is_finite(_input_clock_start):
		_cam.set_input_clock(_input_clock_start)


func _pump_until_settled() -> bool:
	var _settle_started := Time.get_ticks_msec()
	var _settle_frames := 0
	_settle_stats = {"start_ms": _settle_started, "frames": 0}
	var deadline := Time.get_ticks_msec() + VIEW_SETTLE_TIMEOUT_MS
	# Nothing is presented until this returns, so the play-time 3 ms streaming
	# budget buys nothing here; see SectorView.SETTLE_SLICE_USEC.
	if _view != null:
		_view.set_settle_mode(true)
	var timed := _boot_phases and _view != null
	if timed:
		_settle_stats["start_usec"] = Time.get_ticks_usec()
		_view.stage_usec.clear()
		_view.stage_timing = true
		RenderingServer.frame_pre_draw.connect(_settle_pre_draw)
		RenderingServer.frame_post_draw.connect(_settle_post_draw)
	var settled := false
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not is_instance_valid(self):
			return false
		_settle_stats["frames"] += 1
		if timed:
			_settle_stats["resume"] = Time.get_ticks_usec()
			_settle_stats["floor_at"] = _view.stage_usec.get("floor-compose", 0)
		if _view.is_settled():
			settled = true
			break
	if timed:
		RenderingServer.frame_pre_draw.disconnect(_settle_pre_draw)
		RenderingServer.frame_post_draw.disconnect(_settle_post_draw)
		_view.stage_timing = false
	if _view != null:
		_view.set_settle_mode(false)
	if settled:
		if _boot_phases:
			print("boot-phase\tsettle-frames\t%d frames in %dms\t%.1fms/frame" % [
				_settle_stats["frames"], Time.get_ticks_msec() - _settle_started,
				float(Time.get_ticks_msec() - _settle_started) / max(1, _settle_stats["frames"])])
		if timed:
			_print_settle_split()
		return true
	push_error("View did not settle before the readiness deadline")
	get_tree().quit(1)
	return false


## --boot-phases: each settle frame is cut at frame_pre_draw / frame_post_draw
## into process (main loop GDScript + engine process; contains the sector
## slices, "stream") and draw (render + present), each minus the FloorView
## composition that runs inside one of them; "gap" is the rest of the wall
## clock (physics, input, vsync/idle, and the partial frame the pump began in).
func _settle_pre_draw() -> void:
	if not _settle_stats.has("resume"):
		return
	var now := Time.get_ticks_usec()
	var floor_usec: int = _view.stage_usec.get("floor-compose", 0)
	_settle_stats["process"] = _settle_stats.get("process", 0) + now - _settle_stats["resume"] \
		- (floor_usec - _settle_stats["floor_at"])
	_settle_stats.erase("resume")
	_settle_stats["pre"] = now
	_settle_stats["floor_at"] = floor_usec


func _settle_post_draw() -> void:
	if not _settle_stats.has("pre"):
		return
	var floor_usec: int = _view.stage_usec.get("floor-compose", 0)
	_settle_stats["draw"] = _settle_stats.get("draw", 0) + Time.get_ticks_usec() - _settle_stats["pre"] \
		- (floor_usec - _settle_stats["floor_at"])
	_settle_stats.erase("pre")


## One boot-phase line per settle stage. Sector stages (cells, liquid,
## statics-*, commit, ...) are CPU inside "stream"; "*-image" is texture decode.
func _print_settle_split() -> void:
	var stages: Dictionary[String, int] = _view.stage_usec.duplicate()
	var wall: int = Time.get_ticks_usec() - _settle_stats["start_usec"]
	stages["process"] = _settle_stats.get("process", 0)
	stages["draw"] = _settle_stats.get("draw", 0)
	stages["gap"] = wall - stages["process"] - stages["draw"] - stages.get("floor-compose", 0)
	for stage: String in stages:
		_boot_phase("settle-" + stage, stages[stage] / 1000)


## Plan 05-08: --crowd=N. Opt-in only, never runs without the flag.
##
## CURRENT SCOPE (05-14; set by reading the FIRST PARAGRAPHS of
## the 05-11 write-up, the 05-12 write-up and the 05-13 write-up before touching
## this code, per plan 05-14's halt_contract -- the one-landed/
## one-halted branch, so this route measures exactly what exists and every
## printed line names what is absent):
##
##   composition=ABSENT. 05-11 HALTED: "There is NO composed multi-piece
##     rig anywhere in godot-port/" (the 05-11 write-up first paragraph,
##     findings row 607); the one-shared-skeleton design is REFUTED by
##     measurement, twice, by two independent tests (05-10, rows 605/606).
##     ModelView.setup_composed()/swap_slot() and a PlayerView equipment
##     list do not exist anywhere.
##   animation=PRESENT at the ModelView/reader level ONLY. 05-12 Task 1
##     landed ModelView.build_animation()/play_clip() (commit 5c3ddbc),
##     checkpoint-verified playing a named clip on the single-mesh base
##     rig. The PlayerView/live-game-world wiring (05-12 Task 3) did NOT
##     run -- 05-12 Task 2's clip-vs-model rig-agreement measurement came
##     back REFUTED (row 609) -- so PlayerView has no play_clip() and no
##     animation plays during normal streaming. 05-13 then halted as well:
##     no anim_check.gd sequence gate exists.
##
## This route therefore builds N SINGLE-MESH PlayerView rigs -- still the
## only rig-construction code path that exists, the same one the real
## player uses -- and drives playback on each rig's ModelView through the
## identical play_clip() call main.gd's --anim= route makes. Every number
## it prints EXCLUDES composition cost (none exists) and EXCLUDES any
## live-world animation wiring (none exists): it is the cost of N
## single-mesh rigs each playing one named clip at the reader level, on
## top of a world that keeps streaming. It is NOT a full phase-5
## crowd-budget figure and must never be read as one.
##
## Existing load to read every number against (D-13 / STATE.md's carried
## defect): object build is already measured at ~54 ms mean / ~186 ms worst
## per sector, against a 33 ms per-frame budget at 30 Hz. This benchmark
## does not idle the streamer to get a flattering number -- the camera pans
## for the whole per-frame measurement window, so sectors keep streaming
## under real load exactly as D-13's own figures were taken.
const CROWD_MAX := 200              ## ponytail: T-05-44's stated ceiling -- no
	## retail capture has measured a real crowd size or formation; refuse
	## anything larger rather than let an operator-supplied N size an
	## unbounded spawn loop.
const CROWD_SPACING := 3.0          ## ponytail: synthetic grid spacing (world
	## cells) between adjacent rigs -- not a retail-measured crowd formation.
const CROWD_FRAMES := 90            ## measured frames, well past a 30-frame floor
const CROWD_PAN_STEP := Vector2(0.4, 0.25)  ## per measured frame, keeps sectors
	## streaming under load for the whole window instead of measuring an
	## idle, fully-settled scene.
const CROWD_CLIP := "GLAD_ATTACK_1H_A.GRN"  ## 05-14: the one clip
	## checkpoint-verified to bind BY NAME and play on this exact rig (05-12
	## Task 1, commit 5c3ddbc). Resolved through Models.clip_index_of (the
	## kind-scoped name lookup), never a hardcoded entry number; an
	## unresolved name degrades the run to animation=absent, labelled as
	## such on the crowd-scope line, never silently retried under another
	## name.


## Builds the streaming world exactly like the default branch above (camera +
## SectorView), spawns n PlayerView rigs in a grid around start_cell, starts
## CROWD_CLIP playing on each rig's ModelView through the same play_clip()
## call the --anim= route uses, measures build cost (clip bind included --
## that is what an animated rig costs to spawn) and per-frame cost
## separately while the camera pans, and prints exactly one `crowd` fact
## line plus an unconditional `crowd-scope` line naming what the
## measurement includes. Never asserts pass/fail -- this route measures, it
## does not gate.
func _run_crowd(install: String, world: Sacred.World, tex_pak: Sacred.Pak,
		tiles: Sacred.Tiles, statics: Sacred.Statics, mixed: Sacred.Mixed,
		items: Sacred.Items) -> void:
	if _crowd_n <= 0:
		printerr("crowd\trefused: --crowd=%s must be a positive integer" % _crowd_arg)
		get_tree().quit(1)
		return
	if _crowd_n > CROWD_MAX:
		printerr("crowd\trefused: --crowd=%d exceeds the stated ceiling of %d (T-05-44)" % [
			_crowd_n, CROWD_MAX])
		get_tree().quit(1)
		return

	var models_pak := Sacred.Pak.new(install.path_join("pak/models.pak"))
	if not models_pak.is_open():
		printerr("crowd\trefused: cannot open pak/models.pak under %s" % install)
		get_tree().quit(1)
		return
	var models := Sacred.Models.new(models_pak)
	var clip_idx := models.clip_index_of(CROWD_CLIP)

	_cam = IsoCamera.new()
	_cam.cell_limit = Vector2(world.size) * SECT
	add_child(_cam)
	_view = SectorView.new()
	_view.name = "SectorView"
	_view.setup(_cam, tex_pak, tiles, world, statics, mixed, items,
		{"interior": _sim.interior})
	_view.sector_built.connect(_draw_scripted_objects.bind(_view, install))
	add_child(_view)
	_cam.set_zoom_index(1)
	_cam.look_at_cell(start_cell)
	if not await _pump_until_settled():
		return

	# Grid centred on start_cell, CROWD_SPACING cells apart, so distinct rigs
	# occupy distinct cells rather than stacking on one point (which the
	# depth-sort would then have to fight over).
	var side := ceili(sqrt(float(_crowd_n)))
	var half := float(side - 1) * 0.5
	var rigs: Array[PlayerView] = []
	var build_times_ms: PackedFloat64Array = PackedFloat64Array()
	var verts := 0
	var tris := 0
	var rig_bones := 0
	var rig_tracks := 0
	var anim_rigs := 0
	var build_t0 := Time.get_ticks_usec()
	for i in _crowd_n:
		var gx := i % side
		var gy := i / side
		var cell := start_cell + Vector2(float(gx) - half, float(gy) - half) * CROWD_SPACING
		var t0 := Time.get_ticks_usec()
		var pv := PlayerView.new(models, _player_model, tex_pak,
			items.texture_of(_player_type) if items != null else -1)
		if pv.node == null:
			build_times_ms.append((Time.get_ticks_usec() - t0) / 1000.0)
			continue
		add_child(pv.node)
		pv.update(cell)
		pv.configure_actor(_player_type, items, _shadow_creatures)
		if _view != null and _view._interior != null:
			var support_ref := _view._interior.initial_support_ref(Vector2i(cell), _player_type, 0)
			_update_native_actor(pv, Movement.cell_to_world(cell), pv.initial_shadow_heading, support_ref,
				1 if support_ref != 0 else 0)
		# 05-14: playback through the SAME ModelView.play_clip() main.gd's
		# --anim= route calls (05-12's landed reader-level path) -- no
		# benchmark-only animation path, and no new rig builder: the rig is
		# PlayerView's, parented into the tree so the tree frees it on
		# quit exactly like the single-player path. The clip's bind/decode
		# cost belongs to the per-rig build cost of an animated rig, so
		# this call sits inside the timed region.
		var mv := pv.node as ModelView
		if mv != null and clip_idx >= 0 and mv.play_clip(models, clip_idx):
			anim_rigs += 1
		build_times_ms.append((Time.get_ticks_usec() - t0) / 1000.0)
		verts = pv.vertex_count
		tris = pv.triangle_count
		rig_bones = mv.bone_count if mv != null else 0
		rig_tracks = mv.anim_tracks if mv != null else 0
		rigs.append(pv)
	var build_total_ms := (Time.get_ticks_usec() - build_t0) / 1000.0
	var build_mean_ms := 0.0
	for bt in build_times_ms:
		build_mean_ms += bt
	if build_times_ms.size() > 0:
		build_mean_ms /= build_times_ms.size()

	if rigs.is_empty():
		printerr("crowd\tn=%d\tno rig built -- %s failed to resolve or build" % [
			_crowd_n, _player_model])
		get_tree().quit(1)
		return

	if not await _pump_until_settled():
		return

	# Per-frame cost, measured while the camera pans -- process_frame, not
	# RenderingServer.frame_post_draw: under plain --headless there is no
	# draw pass, so frame_post_draw never fires and this loop would park
	# forever (same reasoning as _pump_until_settled above). Each rig whose
	# clip resolved has its AnimationPlayer ticking on these frames through
	# the engine's own playback (D-04) -- that per-frame animation cost is
	# exactly what this window is here to measure, on top of the streaming
	# load the pan keeps alive. PlayerView.update() still runs only once
	# per rig (static grid placement baked into the root-bone pose); D-06
	# keeps the clip's root-bone tracks out of the Animation, so playback
	# and placement never fight over the same bone.
	var frame_times_ms: PackedFloat64Array = PackedFloat64Array()
	var pan := start_cell
	var draw_calls := 0
	for _f in CROWD_FRAMES:
		var ft0 := Time.get_ticks_usec()
		pan += CROWD_PAN_STEP
		_cam.look_at_cell(pan)
		await get_tree().process_frame
		if not is_instance_valid(self):
			return
		frame_times_ms.append((Time.get_ticks_usec() - ft0) / 1000.0)
		draw_calls = RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)

	frame_times_ms.sort()
	var frame_mean_ms := 0.0
	for ft in frame_times_ms:
		frame_mean_ms += ft
	if frame_times_ms.size() > 0:
		frame_mean_ms /= frame_times_ms.size()
	var p95_idx := clampi(
		int(ceil(float(frame_times_ms.size()) * 0.95)) - 1, 0, frame_times_ms.size() - 1)
	var frame_p95_ms: float = frame_times_ms[p95_idx] if frame_times_ms.size() > 0 else 0.0
	var frame_worst_ms: float = (
		frame_times_ms[frame_times_ms.size() - 1] if frame_times_ms.size() > 0 else 0.0)

	print(("crowd\tn=%d\tframes=%d\tframe_mean_ms=%.6f\tframe_p95_ms=%.6f\t"
		+ "frame_worst_ms=%.6f\tbuild_mean_ms=%.6f\tbuild_total_ms=%.6f\t"
		+ "verts=%d\ttris=%d\tdrawcalls=%d\trigverts=%d\trigtris=%d\t"
		+ "rigbones=%d\trigtracks=%d") % [
		rigs.size(), frame_times_ms.size(), frame_mean_ms, frame_p95_ms, frame_worst_ms,
		build_mean_ms, build_total_ms, verts * rigs.size(), tris * rigs.size(), draw_calls,
		verts, tris, rig_bones, rig_tracks])
	if draw_calls == 0:
		print("crowd-note\tdrawcalls=0 -- plain --headless never submits a draw call "
			+ "(RenderingServer never presents a frame there); this reading is not a "
			+ "rendering-cost measurement, only frame_mean_ms/build_mean_ms are")
	# 05-14: unconditional, on EVERY run -- this line is what stops a number
	# being read as a fuller answer than it is. pieces=1: every crowd rig is
	# the single-mesh base rig; composition does not exist (05-11 halted).
	var anim_word := "present" if anim_rigs == rigs.size() else "absent"
	var scope_reason := ""
	if anim_word == "present":
		scope_reason = ("composition absent per the 05-11 write-up (no composed "
			+ "multi-piece rig exists anywhere in godot-port/; bind-agreement REFUTED "
			+ "twice, rows 605-607); animation present at the reader level only, via "
			+ "ModelView.play_clip (05-12 Task 1, commit 5c3ddbc) -- the PlayerView/"
			+ "live-game-world wiring does not exist per the 05-12 write-up (Task 3 did "
			+ "not run; rig-agreement REFUTED, row 609) -- this measures N single-mesh "
			+ "rigs each playing one named clip at the reader level while the world "
			+ "streams, excluding composition cost and any live-world animation "
			+ "wiring; it is not a full phase-5 crowd-budget number")
	else:
		scope_reason = ("composition absent per the 05-11 write-up; animation ALSO "
			+ "absent this run -- %s resolved to clip index %d and playback started "
			+ "on %d of %d rigs (expected all, via ModelView.play_clip, 05-12 Task 1) "
			+ "-- investigate before quoting any number from this run"
			% [CROWD_CLIP, clip_idx, anim_rigs, rigs.size()])
	print("crowd-scope\tcomposition=absent\tanimation=%s\tpieces=%d\tclip=%d\treason=%s" % [
		anim_word, 1, clip_idx if anim_word == "present" else -1, scope_reason])
	get_tree().quit()


## Scans mixed.pak source indices upward from 1 for the first record that
## resolves to REAL art (def() non-empty and tiles > 0) -- 15840 of 32096
## mixed.pak entries have zero tiles, so picking blindly would land on one
## roughly half the time. Falls back to record_id 0 (an out-of-range kind,
## always resolving to the shared empty def) if none is found, which should
## not happen against any real install.
func _first_real_record_id() -> int:
	var source := 1
	while source < _records.count():
		var id := RecordStore.make_id(RecordStore.KIND_STATIC_ART, source)
		var d := _records.def(id)
		if not d.is_empty() and int(d.get("tiles", 0)) > 0:
			return id
		source += 1
	push_error("_first_real_record_id: no mixed.pak entry with tiles > 0 found")
	return 0


## --actor-probe=N end-to-end demonstration: spawns a fixed, deterministic
## actor set, ticks it by exact count through the real Sim.advance, then
## walks a real streaming route that queue_free's and rebuilds sector 50,50
## -- printing facts that let the survival and route-independence checks in
## plan 01-01's acceptance criteria be asserted with plain grep/diff.
## "Exactly n ticks" holds at ANY --tickhz=: the loop below drives advance()
## with _sim.tick_dt() (the instance's own configured delta), not the class
## constant, so tick=n regardless of the tick rate in effect.
func _actor_probe(n: int, route: String) -> void:
	# Set before anything else, so no frame pumped below can inject a
	# wall-clock tick via _process's normal _advance_sim call.
	_probe_active = true

	# 1. Settle on the probe's home sector before spawning or ticking.
	_cam.set_zoom_index(1)
	_cam.look_at_cell(PROBE_FOCUS)
	if not await _pump_until_settled():
		return

	# 2. A fixed, deterministic actor set. Actor 1 is stationary and wounded
	# -- its hp is the survival witness, untouched by Sim._step_actor by
	# construction. Every probe actor carries a REAL record_id, resolved
	# through RecordStore (plan 02) -- never a bare placeholder index.
	#
	# Offsets (task 3, R10.3) are chosen so id1/id3/id4/id2 land at strictly
	# increasing d^2 (0, 4, 36, 64) while ids 5..16 form a twelve-actor ring
	# whose d^2 is EXACTLY 25 for every member -- small-integer offsets whose
	# squares sum to 25 exactly, so the primary sort key is exactly, not
	# approximately, tied. An approximate tie would not exercise
	# Array.sort_custom's heapsort instability (R10.3, order_by_distance).
	var rec_id := _first_real_record_id()
	var id1 := _registry.spawn(rec_id, PROBE_FOCUS, 7, 149)
	_registry.get_actor(id1).heading = Vector2.ZERO
	var id2 := _registry.spawn(rec_id, PROBE_FOCUS + Vector2(0.0, 8.0), 149, 149)
	_registry.get_actor(id2).heading = Vector2(1.0, 0.0)
	var id3 := _registry.spawn(rec_id, PROBE_FOCUS + Vector2(2.0, 0.0), 149, 149)
	_registry.get_actor(id3).heading = Vector2(0.0, 1.0)
	var id4 := _registry.spawn(rec_id, PROBE_FOCUS + Vector2(0.0, 6.0), 149, 149)
	_registry.get_actor(id4).heading = Vector2(1.0, 1.0).normalized()

	# ids 5..16: the tie ring, stationary (heading=ZERO) so it cannot drift
	# and the order printed below stays exact for the whole run, not just
	# before the first tick. Spawned in exactly this order -- the order line
	# asserts the ids came out in SPAWN order among themselves, which is what
	# distinguishes "comparator broke the tie by id" from "comparator left
	# heapsort's internal order showing through".
	var tie_ring: Array[Vector2] = [
		Vector2(5.0, 0.0), Vector2(-5.0, 0.0), Vector2(0.0, 5.0), Vector2(0.0, -5.0),
		Vector2(3.0, 4.0), Vector2(4.0, 3.0), Vector2(-3.0, 4.0), Vector2(-4.0, 3.0),
		Vector2(3.0, -4.0), Vector2(4.0, -3.0), Vector2(-3.0, -4.0), Vector2(-4.0, -3.0),
	]
	for offset: Vector2 in tie_ring:
		var tid := _registry.spawn(rec_id, PROBE_FOCUS + offset, 149, 149)
		_registry.get_actor(tid).heading = Vector2.ZERO

	# ids 17..19: the three-radius boundary set (task 4, R10.2/R10.4), all
	# stationary. 17 sits at EXACTLY R_SIM -- in_radius's <= means it must
	# still tick. 18 is one cell further out -- outside R_SIM, inside
	# R_RENDER, must NOT tick. 19 sits inside R_LOAD, outside R_RENDER.
	var id17 := _registry.spawn(rec_id, PROBE_FOCUS + Vector2(Sim.R_SIM, 0.0), 149, 149)
	_registry.get_actor(id17).heading = Vector2.ZERO
	var id18 := _registry.spawn(rec_id, PROBE_FOCUS + Vector2(Sim.R_SIM + 1.0, 0.0), 149, 149)
	_registry.get_actor(id18).heading = Vector2.ZERO
	var id19 := _registry.spawn(rec_id, PROBE_FOCUS + Vector2(150.0, 0.0), 149, 149)
	_registry.get_actor(id19).heading = Vector2.ZERO

	# record\t... -- before any tick runs. Placed immediately before the
	# order (task 3) and bands (task 4) lines that land in this same slot.
	var rd := _records.def(rec_id)
	print("record\tid=%d\tkind=%d\tsprite=%d\tname=%s\ttiles=%d\treadonly=%s\tshared=%s" % [
		rec_id, RecordStore.kind_of(rec_id), RecordStore.source_of(rec_id),
		rd.get("name", ""), rd.get("tiles", 0), rd.is_read_only(),
		is_same(_records.def(rec_id), _records.def(rec_id))])

	# order\t... -- order_by_distance's composite key (dist_sq, then id) over
	# the whole registry, printed BEFORE any tick has moved actors 2/3/4 off
	# their spawn offsets -- printing after even one tick would make the
	# assertion approximate rather than exact (R10.3).
	var order := _sim.order_by_distance(_registry, PROBE_FOCUS)
	var order_strs: Array[String] = []
	for id: int in order:
		order_strs.append(str(id))
	print("order\t%s" % ",".join(order_strs))

	# bands\t... -- in_radius(PROBE_FOCUS, r) counts at each of the three
	# radii, before any tick (task 4, R10.2/R10.4). With the layout above,
	# 17 is exactly the sim boundary (inclusive), 18 the render boundary,
	# 19 the load boundary, so each band's count equals the id of the actor
	# that boundary is named after.
	print("bands\tsim=%d\trender=%d\tload=%d" % [
		_registry.in_radius(PROBE_FOCUS, Sim.R_SIM).size(),
		_registry.in_radius(PROBE_FOCUS, Sim.R_RENDER).size(),
		_registry.in_radius(PROBE_FOCUS, Sim.R_LOAD).size()])

	# 3. Exactly n ticks, driven by count, through the one real accumulator --
	# never by frame-delta, which would make the tick count route-dependent.
	# Uses _sim.tick_dt(), the INSTANCE's own configured delta (honors
	# --tickhz=), not the class constant Sim.TICK_DT -- the latter is sized
	# for the 30 Hz default only, so feeding it in here would silently drift
	# the tick count away from n whenever --tickhz differs from 30.
	for _i in n:
		_advance_sim(_sim.tick_dt(), PROBE_FOCUS)

	# 4. Walk the streaming route far enough that sector 50,50 leaves the
	# wanted set and is queue_free'd, then re-enters it. No ticks run during
	# the walk -- _probe_active is still true.
	_view.probe_unloaded = 0
	_view.probe_reloaded = 0
	var route_a: Array[Vector2] = [
		Vector2(3232.0, 3232.0), Vector2(3232.0, 3600.0), Vector2(3232.0, 3232.0)]
	var route_b: Array[Vector2] = [
		Vector2(3232.0, 3232.0), Vector2(3600.0, 3232.0),
		Vector2(3600.0, 3600.0), Vector2(3232.0, 3232.0)]
	var waypoints: Array[Vector2] = route_a if route == "a" else route_b
	for wp: Vector2 in waypoints:
		_cam.look_at_cell(wp)
		if not await _pump_until_settled():
			return

	# 5. Print, in this exact order: every registry dump line, the sim
	# summary, then one probe-diag line carrying every route-varying fact.
	# Nothing route-varying appears on any other line, so the non-diag
	# stdout is byte-identical between routes.
	var lines: Array[String] = []
	_registry.dump(lines)
	for line: String in lines:
		print(line)
	print("sim\ttick=%d\tdropped=%d" % [_sim.tick, _sim.dropped])
	print("probe-diag\troute=%s\tunloaded=%d\treloaded=%d\twaypoints=%d" % [
		route, _view.probe_unloaded, _view.probe_reloaded, waypoints.size()])

	# 6. The probe writes no files -- stdout only, then exit.
	get_tree().quit()


## --grn=NAME renders one Granny model from pak/models.pak instead of the
## sector streamer, so a single command turns retail bytes into a picture.
## Builds no SectorView at all, which is what _await_settled's no-view guard
## below exists to accommodate.
##
## NAME is resolved through Models.index_of against the pak's own 64-byte
## name fields. It never reaches the filesystem: no path_join, no
## FileAccess.open, no use of the trimmed argument as a path. An unresolvable
## name is fatal and loud -- rendering nothing while exiting 0 is the failure
## mode that makes a broken capture look like a working one.
func _show_model(install: String, name: String, anim_name: String = "", anim_falsify: String = "",
		anim_key_report: String = "", anim_rigcheck: String = "", native_motion: int = -1) -> void:
	var pak := Sacred.Pak.new(install.path_join("pak/models.pak"))
	if not pak.is_open():
		printerr("grn\tcannot open pak/models.pak under %s" % install)
		get_tree().quit(1)
		return
	var models := Sacred.Models.new(pak)
	var idx := models.index_of(name)
	if idx < 0:
		printerr("grn\tno model named %s in pak/models.pak (%d entries)" % [name, models.count()])
		get_tree().quit(1)
		return
	var view := ModelView.new()
	view.name = "ModelView"
	if not view.setup(models, idx):
		printerr("grn\t%s (index %d) has no decodable mesh" % [models.entry_name(idx), idx])
		# Never add_child'd, so nothing else frees it. quit() masks this on the
		# CLI path, but this function is the one a corpus sweep would call in a
		# loop, and there the orphans would accumulate.
		view.free()
		get_tree().quit(1)
		return
	add_child(view)
	print("grn\tindex %d\tname %s\tverts %d\ttris %d\tbasis %s" % [
		idx, models.entry_name(idx), view.vertex_count, view.triangle_count,
		"located" if view.basis_located else "unlocated"])
	# binds < count is normal, not a defect: a bone nothing is weighted to gets
	# no bind-array slot. sanitised counts bones whose stored name could not be
	# used verbatim -- currently all of them, because this format's bone record
	# stores no name.
	print("bones\tcount=%d\troots=%d\tbinds=%d\tsanitised=%d" % [
		view.bone_count, view.bone_roots, view.bind_count, view.bone_sanitised])
	# No rest-equals-bind verdict is printed any more. The assertion behind it
	# was circular -- both operands composed the same stored local rests -- so
	# it reported true unconditionally, including on a render a human rejected.
	# It is removed rather than replaced: the skeleton and skin layer is
	# unvalidated until an oracle independent of our own decode exists.
	if anim_key_report != "":
		_anim_key_report(models, anim_key_report)
	if anim_rigcheck != "":
		if not _anim_rigcheck(models, idx, anim_rigcheck):
			get_tree().quit(1)
			return
	if anim_name != "" or native_motion >= 0:
		var anim_idx := models.native_motion_entry(idx, native_motion) if native_motion >= 0 \
			else models.clip_index_of(anim_name)
		if native_motion >= 0:
			if anim_idx < 0:
				printerr("motion\tmodel %s has no motion enum %d in this archive" % [name, native_motion])
				get_tree().quit(1)
				return
			print("motion\tmodel=%s\tenum=%d\tclip=%d\tname=%s" % [
				name, native_motion, anim_idx, models.entry_name(anim_idx)])
		if anim_idx < 0:
			printerr("anim\tno motion-kind entry named %s in pak/models.pak (%d entries)" % [anim_name, models.count()])
			get_tree().quit(1)
			return
		if not view.play_clip(models, anim_idx, anim_falsify):
			printerr("anim\t%s (index %d) bound no animation tracks to %s (index %d)" % [
				models.entry_name(anim_idx), anim_idx, models.entry_name(idx), idx])
			get_tree().quit(1)
			return
		var total := view.anim_bound + view.anim_unbound_names.size()
		print("anim\tclip=%d\tname=%s\tmodel=%d\ttracks=%d\tbound=%d/%d\tlength=%.6f\tloop=%s" % [
			anim_idx, models.entry_name(anim_idx), idx, view.anim_tracks,
			view.anim_bound, total, view.anim_length, "linear"])
		if not view.anim_unbound_names.is_empty():
			print("anim-unbound\tclip=%d\tnames=%s" % [anim_idx, ",".join(view.anim_unbound_names)])
		if anim_falsify != "":
			# 05-12 Task 2 counterfactual proof: sample a fixed bone at a fixed
			# advance time under the broken join and print it verbatim. A
			# correct run's --anim= (no --anim-falsify=) sampled the same bone
			# at the same time earlier in this task's verification -- the two
			# outputs are compared by the human/task record, not by this
			# process, since each is a separate headless invocation.
			var probe_bone := "Bip01"
			var t := view.anim_length * 0.5
			view.seek_anim(t)
			var pose := view.sample_bone_pose(probe_bone)
			print("anim-falsify\tmode=%s\tbone=%s\tt=%.6f\torigin=%s\tbasis=%s" % [
				anim_falsify, probe_bone, t, pose.origin, pose.basis])
	await _maybe_screenshot()


## 05-12 Task 2: settles, in GDScript, which within-file mapping (directory
## position, id-1, id) a clip record's bone actually is -- re-derived here
## rather than cited from planning, against the bone's own stored local rest
## translation (Sacred.Models.clip_bones()), a quantity decoded by different
## code from a different structure than the record's own first translation
## keyframe -- not the circular comparison findings row 496 refuted. Prints
## one `animkey` line per rival mapping, then a corpus census line over every
## kind=65 clip in the pak. Adds no tolerance constant to sacred.gd; the
## verdict is the raw SEPARATION between mappings' means.
func _anim_key_report(models: Sacred.Models, name: String) -> void:
	var clip_idx := models.clip_index_of(name)
	if clip_idx < 0:
		printerr("animkey\tno motion-kind entry named %s in pak/models.pak (%d entries)" % [name, models.count()])
		return
	var c := models.clip(clip_idx)
	var bones := models.clip_bones(clip_idx)
	if c.is_empty() or bones.is_empty():
		printerr("animkey\tentry %d has no decodable clip/bone data" % clip_idx)
		return
	var records: Array = c["records"]
	var n_bones := bones.size()
	for mapping in ["dirpos", "id-1", "id"]:
		var sum := 0.0
		var mx := 0.0
		var n := 0
		for ri in records.size():
			var r: Dictionary = records[ri]
			var positions: PackedVector3Array = r["positions"]
			if positions.is_empty():
				continue
			var bi := -1
			match mapping:
				"dirpos": bi = ri
				"id-1": bi = int(r["id"]) - 1
				"id": bi = int(r["id"])
			if bi < 0 or bi >= n_bones:
				continue
			var rest: Vector3 = bones[bi]["position"]
			var d := positions[0].distance_to(rest)
			sum += d
			mx = maxf(mx, d)
			n += 1
		var mean := (sum / n) if n > 0 else 0.0
		print("animkey\tclip=%d\tmapping=%s\tmean=%.6f\tmax=%.6f\tn=%d" % [clip_idx, mapping, mean, mx, n])

	# Corpus census over every kind=65 entry that IS a clip (is_animation()
	# discriminates a clip from a motion-model such as GLADIATOR.GRN's own
	# entry 2845, which carries no per-bone track records at all).
	var decodable := 0
	var undecodable := 0
	var perm1 := 0
	var perm0 := 0
	var other := 0
	var countmismatch := 0
	var other_names := PackedStringArray()
	for i in models.count():
		if models.kind_of(i) != Sacred.Models.KIND_MOTION or not models.is_animation(i):
			continue
		var cc := models.clip(i)
		var bb := models.clip_bones(i)
		if cc.is_empty() or bb.is_empty():
			undecodable += 1
			continue
		decodable += 1
		var recs: Array = cc["records"]
		var nb := bb.size()
		if recs.size() != nb:
			countmismatch += 1
		var ids := PackedInt32Array()
		for r2 in recs:
			ids.append(int(r2["id"]))
		if _is_permutation(ids, 1, nb):
			perm1 += 1
		elif _is_permutation(ids, 0, nb):
			perm0 += 1
		else:
			other += 1
			other_names.append(models.entry_name(i))
	print("animkey\tcorpus=kind65\tdecodable=%d\tperm1=%d\tperm0=%d\tother=%d\tcountmismatch=%d" % [
		decodable, perm1, perm0, other, countmismatch])
	# Not part of the plan's fixed corpus-line format, printed as an honest
	# extra fact: entries clip() itself refuses outright (a decode-level
	# failure, before an id-pattern classification is even possible) are
	# NEITHER decodable nor classifiable as perm1/perm0/other under this
	# census. See the findings row and the 05-12 write-up for which entries
	# these are and why -- Task 1 already surfaced the same refusal on this
	# corpus's two named exceptions.
	if undecodable > 0:
		print("animkey\tcorpus=kind65\tundecodable=%d" % undecodable)
	if not other_names.is_empty():
		print("animkey\tcorpus=kind65\tother_names=%s" % ",".join(other_names))


## True iff every value of `ids` falls in `base..base+n-1` and each value in
## that range appears EXACTLY once -- an exact permutation, not merely a
## count match. `ids.size() != n` is an immediate false (a record/bone count
## mismatch is a different finding, counted separately as `countmismatch`).
func _is_permutation(ids: PackedInt32Array, base: int, n: int) -> bool:
	if ids.size() != n or n <= 0:
		return false
	var seen := PackedByteArray()
	seen.resize(n)
	for v in ids:
		var i := v - base
		if i < 0 or i >= n or seen[i] != 0:
			return false
		seen[i] = 1
	return true


## Composes world-space bind transforms parent-first from a stored local bone
## chain, in the SAME shape and with the SAME cycle-safety step budget
## Sacred.Models.bind_poses() already implements for kind=64 model entries.
## bind_poses() itself is hardcoded to bones() (kind=64 only, by its own doc
## comment's design), so this is the IDENTICAL algorithm applied here to
## clip_bones()'s kind=65 shape, which returns the same per-bone Dictionary
## (parent_effective, rest). Duplicated rather than added to sacred.gd
## because Task 2's own file list does not include sacred.gd -- bind_poses()
## itself already forbids a rival spelling of an EXISTING rule, and this is
## a NEW one, generic over either bone-list shape, that belongs in the file
## that consumes it.
func _compose_world(bl: Array[Dictionary]) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if bl.is_empty():
		return out
	var n := bl.size()
	var world: Array[Transform3D] = []
	var done := PackedByteArray()
	world.resize(n)
	done.resize(n)
	for i in n:
		if done[i] != 0:
			continue
		var chain: Array[int] = []
		var c := i
		var steps := 0
		while done[c] == 0:
			if steps > n:
				push_error("main._compose_world: bone %d sits on a parent cycle" % i)
				return []
			chain.append(c)
			var p: int = bl[c]["parent_effective"]
			if p == -1:
				break
			if chain.has(p):
				push_error("main._compose_world: bone %d sits on a parent cycle" % i)
				return []
			c = p
			steps += 1
		chain.reverse()
		for b in chain:
			var p2: int = bl[b]["parent_effective"]
			if p2 == -1:
				world[b] = bl[b]["rest"]
			else:
				world[b] = world[p2] * bl[b]["rest"]
			done[b] = 1
	for i in n:
		out.append(world[i])
	return out


## The wrong-character control arm (planning_measurements section 4):
## BATX_ATTACK_BH_A.GRN matches 26 bone names by generic 3ds Max Biped
## naming, so a check that only counted matches would not discriminate --
## what must discriminate is whether the matched bones AGREE in world bind
## transform. 0.01 is the same tight discriminator planning's own probe used
## on this corpus; it is not tuned here to pass, it is the value stated
## before this task ran.
const ANIM_RIGCHECK_CONTROL := "BATX_ATTACK_BH_A.GRN"
const ANIM_RIGCHECK_WITHIN := 0.01
## The real skeleton root of the Biped rig, below the file-structural __Root
## and below model 589's extra alignment bone. Anchoring here is the whole of
## what --anim-riganchor= changes.
const ANIM_ANCHOR := "Bip01"
var _anim_rig_anchor := ""

## One rig-agreement measurement, matching bones by exact NAME only (never
## index, never parent_effective shape, never the record's dword id) between
## `clip_idx`'s composed world bind transforms and `model_idx`'s. Empty
## Dictionary on an undecodable side.
func _anchor_label() -> String:
	return _anim_rig_anchor if _anim_rig_anchor != "" else "file-root"


func _rigcheck_one(models: Sacred.Models, model_idx: int, clip_idx: int) -> Dictionary:
	var model_bones := models.bones(model_idx)
	var model_world := models.bind_poses(model_idx)
	if model_bones.is_empty() or model_world.is_empty():
		printerr("animrig\tmodel entry %d has no decodable bones" % model_idx)
		return {}
	var model_by_name := {}
	for i in model_bones.size():
		var nm: String = (model_bones[i]["name"] as PackedByteArray).get_string_from_utf8()
		if nm != "" and not model_by_name.has(nm):
			model_by_name[nm] = model_world[i]

	var clip_names := models.clip_bone_names(clip_idx)
	var clip_bones := models.clip_bones(clip_idx)
	var clip_world := _compose_world(clip_bones)
	if clip_names.is_empty() or clip_world.is_empty():
		printerr("animrig\tclip entry %d has no decodable bones" % clip_idx)
		return {}

	# Re-anchor BOTH sides at their own copy of _anim_rig_anchor, so the chain
	# above it -- the only place the two files are known to differ structurally
	# -- stops contributing. A side missing the anchor is a hard failure, not a
	# silent fall back to file-root anchoring: that would report an anchored
	# verdict for an unanchored measurement.
	var clip_index_by_name := {}
	for i in clip_names.size():
		if clip_names[i] != "" and not clip_index_by_name.has(clip_names[i]):
			clip_index_by_name[clip_names[i]] = i
	if _anim_rig_anchor != "":
		if not model_by_name.has(_anim_rig_anchor) or not clip_index_by_name.has(_anim_rig_anchor):
			printerr("animrig\tanchor %s is missing from model %d or clip %d" % [
				_anim_rig_anchor, model_idx, clip_idx])
			return {}
		var minv: Transform3D = (model_by_name[_anim_rig_anchor] as Transform3D).affine_inverse()
		for nm2: String in model_by_name:
			model_by_name[nm2] = minv * (model_by_name[nm2] as Transform3D)
		var cinv := clip_world[clip_index_by_name[_anim_rig_anchor]].affine_inverse()
		for i in clip_world.size():
			clip_world[i] = cinv * clip_world[i]

	var matched := 0
	var maxorigin := 0.0
	var maxbasis := 0.0
	var within := 0
	var worstbone := ""
	for i in clip_names.size():
		var nm: String = clip_names[i]
		if nm == "" or not model_by_name.has(nm):
			continue
		matched += 1
		var a: Transform3D = clip_world[i]
		var b: Transform3D = model_by_name[nm]
		var od := a.origin.distance_to(b.origin)
		var bd := 0.0
		for axis in 3:
			bd = maxf(bd, (a.basis[axis] - b.basis[axis]).length())
		if od > maxorigin:
			maxorigin = od
			worstbone = nm
		maxbasis = maxf(maxbasis, bd)
		if od <= ANIM_RIGCHECK_WITHIN:
			within += 1
	# TEST 2 (topology) and TEST 3 (local rest), both pre-specified before this
	# ran. They ask a different question from the bind-pose agreement above: a
	# clip's stored rest need NOT equal the mesh's bind pose for the clip to be
	# correct for that rig, but its bone TOPOLOGY must match, and a local-only
	# comparison separates "wrong chain" from "genuinely different pose".
	var model_parent_name := {}
	for i in model_bones.size():
		var nm3: String = (model_bones[i]["name"] as PackedByteArray).get_string_from_utf8()
		var pe: int = model_bones[i]["parent_effective"]
		var pn := ""
		if pe >= 0 and pe < model_bones.size():
			pn = (model_bones[pe]["name"] as PackedByteArray).get_string_from_utf8()
		if nm3 != "" and not model_parent_name.has(nm3):
			model_parent_name[nm3] = pn
	var model_local := {}
	for i in model_bones.size():
		var nm4: String = (model_bones[i]["name"] as PackedByteArray).get_string_from_utf8()
		if nm4 != "" and not model_local.has(nm4):
			model_local[nm4] = model_bones[i]["rest"]
	var topo_ok := 0
	var topo_n := 0
	var local_within := 0
	var local_max := 0.0
	for i in clip_names.size():
		var nm5: String = clip_names[i]
		if nm5 == "" or not model_parent_name.has(nm5):
			continue
		topo_n += 1
		var cpe: int = clip_bones[i]["parent_effective"]
		var cpn := ""
		if cpe >= 0 and cpe < clip_names.size():
			cpn = clip_names[cpe]
		if cpn == model_parent_name[nm5]:
			topo_ok += 1
		var la: Transform3D = clip_bones[i]["rest"]
		var lb: Transform3D = model_local[nm5]
		var ld := la.origin.distance_to(lb.origin)
		local_max = maxf(local_max, ld)
		if ld <= ANIM_RIGCHECK_WITHIN:
			local_within += 1
	return {
		"matched": matched, "total": clip_names.size(), "unmatched": clip_names.size() - matched,
		"maxorigin": maxorigin, "maxbasis": maxbasis, "within": within, "worstbone": worstbone,
		"topo_ok": topo_ok, "topo_n": topo_n, "local_within": local_within, "local_max": local_max,
	}


## 05-12 Task 2 halt: whether a clip's skeleton and the model's skeleton are
## the same rig, measured by name, with the wrong-character control run
## alongside it in the SAME invocation whenever `clip_name` is not itself the
## control. Prints one `animrig` line for `clip_name` and, unless it IS the
## control, a second `animrig` line for the control -- so "two animrig lines
## exist" is true of a single `--anim-rigcheck=` run naming the real clip.
## Discriminates by AGREEMENT (maxorigin, within), never by match count --
## the control MATCHES 26 names and must still be told apart by disagreeing.
## Returns false (having printed `verdict=REFUTED`) when it does not
## separate; the caller must not proceed to Task 3 in that case. Adds no
## epsilon or tolerance constant to sacred.gd.
func _anim_rigcheck(models: Sacred.Models, model_idx: int, clip_name: String) -> bool:
	var clip_idx := models.clip_index_of(clip_name)
	if clip_idx < 0:
		printerr("animrig\tno motion-kind entry named %s in pak/models.pak (%d entries)" % [clip_name, models.count()])
		return false
	var r := _rigcheck_one(models, model_idx, clip_idx)
	if r.is_empty():
		return false
	print("animrig\tanchor=%s\tclip=%d\tmodel=%d\tmatched=%d/%d\tunmatched=%d\tmaxorigin=%.6f\tmaxbasis=%.6f\twithin=%d\tworstbone=%s\ttopo=%d/%d\tlocalwithin=%d\tlocalmax=%.6f" % [
		_anchor_label(), clip_idx, model_idx, r.matched, r.total, r.unmatched, r.maxorigin, r.maxbasis, r.within, r.worstbone, r.topo_ok, r.topo_n, r.local_within, r.local_max])

	var control_idx := models.clip_index_of(ANIM_RIGCHECK_CONTROL)
	if control_idx < 0 or control_idx == clip_idx:
		return true
	var cr := _rigcheck_one(models, model_idx, control_idx)
	if cr.is_empty():
		printerr("animrig\tcontrol entry %s unavailable for comparison" % ANIM_RIGCHECK_CONTROL)
		return true
	print("animrig\tanchor=%s\tclip=%d\tmodel=%d\tmatched=%d/%d\tunmatched=%d\tmaxorigin=%.6f\tmaxbasis=%.6f\twithin=%d\tworstbone=%s\ttopo=%d/%d\tlocalwithin=%d\tlocalmax=%.6f\tcontrol=true" % [
		_anchor_label(), control_idx, model_idx, cr.matched, cr.total, cr.unmatched, cr.maxorigin, cr.maxbasis, cr.within, cr.worstbone, cr.topo_ok, cr.topo_n, cr.local_within, cr.local_max])

	# TEST 2's own verdict, stated before running and independent of the
	# bind-pose verdict below: CONFIRMED iff the clip's parent-name agreement
	# beats the control's AND clears 0.9.
	var topo_clip := float(r.topo_ok) / maxf(1.0, float(r.topo_n))
	var topo_ctrl := float(cr.topo_ok) / maxf(1.0, float(cr.topo_n))
	if topo_clip > topo_ctrl and topo_clip >= 0.9:
		print("animrig\ttopology_verdict=CONFIRMED\tclip=%.4f\tcontrol=%.4f" % [topo_clip, topo_ctrl])
	else:
		print("animrig\ttopology_verdict=REFUTED\tclip=%.4f\tcontrol=%.4f" % [topo_clip, topo_ctrl])

	var clip_agreement := float(r.within) / maxf(1.0, float(r.total))
	var control_agreement := float(cr.within) / maxf(1.0, float(cr.total))
	if r.maxorigin >= cr.maxorigin or clip_agreement <= control_agreement:
		print("animrig\tverdict=REFUTED\treason=control-agrees-as-well-as-clip")
		return false
	var ratio: float = (cr.maxorigin / r.maxorigin) if r.maxorigin > 0.0 else INF
	print("animrig\tverdict=CONFIRMED\tseparation_ratio=%.6f" % ratio)
	return true


## --clip=NAME decodes one animation clip from pak/models.pak, mirroring
## _show_model()'s resolve-then-fail-loud shape: an unresolvable name is fatal
## and loud, because exiting 0 having decoded nothing is the failure mode that
## makes a broken run look like a working one.
##
## NAME is resolved through Models.clip_index_of, kind-scoped so the
## GLADIATOR.GRN name collision (589 mesh, 2845 motion-but-not-clip) cannot
## silently resolve to the wrong entry. Renders nothing and builds no view --
## a reader-level probe only -- so it quits itself explicitly rather than
## relying on _maybe_screenshot's settle-and-quit path, which only fires when
## --shot=/--drawcalls is also given.
func _show_clip(install: String, name: String, desync: int = 0) -> void:
	var pak := Sacred.Pak.new(install.path_join("pak/models.pak"))
	if not pak.is_open():
		printerr("clip\tcannot open pak/models.pak under %s" % install)
		get_tree().quit(1)
		return
	var models := Sacred.Models.new(pak)
	var idx := models.clip_index_of(name)
	if idx < 0:
		printerr("clip\tno motion-kind entry named %s in pak/models.pak (%d entries)" % [name, models.count()])
		get_tree().quit(1)
		return
	var decoded := models.clip(idx, desync)
	if decoded.is_empty():
		printerr("clip\t%s (index %d) carries no decodable per-bone animation records" % [models.entry_name(idx), idx])
		get_tree().quit(1)
		return
	var records: Array = decoded["records"]
	var keys := 0
	for r in records:
		keys += r["times_pos"].size() + r["times_rot"].size() + r["times_other"].size()
	var suffix := "\tfalsify=%d" % desync if desync != 0 else ""
	print("clip\tindex %d\tname %s\tbones %d\trecords %d\tlength %.6f\tkeys %d%s" % [
		idx, models.entry_name(idx), int(decoded["bones"]), records.size(), float(decoded["length"]), keys, suffix])
	get_tree().quit()


## Waits for the streamer to settle, so a measurement/screenshot reflects a
## finished view rather than whatever one frame of loading happened to
## produce. Shared by every --shot=/--drawcalls consumer below -- a second,
## differently-timed wait is the mistake this factoring exists to prevent.
## Returns false if this node was freed while the coroutine was parked on an
## await (the caller must not touch `self`/`_view` after that), true
## otherwise.
func _await_settled() -> bool:
	# --grn= builds no SectorView, so there is nothing to poll; two presented
	# frames are enough for the capture. The streaming path below is reached
	# unchanged whenever a view exists, so its behaviour and timing are
	# untouched by this guard.
	if _view == null:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(self):
			return false
		await RenderingServer.frame_post_draw
		return is_instance_valid(self)
	if not await _pump_until_settled():
		return false
	# The staged command root is complete; wait for its presented image too.
	await RenderingServer.frame_post_draw
	return is_instance_valid(self)


## --shot=FILE renders one frame, writes it, and exits. --drawcalls prints the
## per-frame RenderingServer draw-call count, read only after the same
## settle-await --shot= uses, so the value is guaranteed populated (plain
## --headless never submits a draw call and always reads 0 here). Either or
## both flags may be present in one invocation -- both share _await_settled()
## and the process quits once, after whichever branches ran. Neither flag
## present -> return immediately, preserving streaming mode's existing
## behaviour (never quits).
func _maybe_screenshot() -> void:
	var argv := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	var want_drawcalls := "--drawcalls" in argv
	var shot_path := ""
	for arg in argv:
		if arg.begins_with("--shot="):
			shot_path = arg.trim_prefix("--shot=")
			break
	if not want_drawcalls and shot_path == "":
		return
	if not await _await_settled():
		return
	# --shot-delay=SECONDS holds the settled scene for a while before capturing,
	# so two runs at different delays differ only by whatever MOVED between
	# them. Without it every capture lands on the same settled frame and an
	# animation is indistinguishable from a static pose.
	var delay := 0.0
	for arg2 in argv:
		if arg2.begins_with("--shot-delay="):
			delay = clampf(float(arg2.trim_prefix("--shot-delay=")), 0.0, 30.0)
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
		if not is_instance_valid(self):
			return
	if want_drawcalls:
		var draw_calls := RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		print("drawcalls\t%d" % draw_calls)
	if shot_path != "":
		var err := get_viewport().get_texture().get_image().save_png(shot_path)
		print("shot\t%s\t%s" % [shot_path, error_string(err)])
	get_tree().quit()


## --spawns support: sector -> tier, where the tier is what the sector's own
## opcode-51 rolls would put on the map.
##
##   1  wildlife only            green
##   2  a hostile roll, but nothing in it the hero fights   amber
##   3  a hostile roll the hero fights                      red
##
## A sector with spawn records but no rolls at all (only the group and
## per-sector opcodes) is left out, so "no tint" means "nothing rolls here".
## The join is the one from spawn_factions_check.gd: Funk says what a sector
## rolls, Creatures turns each id into a class, Factions says whether the hero
## fights that class.
func _spawn_tiers(install: String) -> Dictionary:
	const HELD := 1
	var funk := Sacred.Funk.new(install.path_join("bin/type_npc_seraphim"), true)
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	var factions := Sacred.Factions.new(install)
	var out: Dictionary[Vector2i, int] = {}
	for s: Vector2i in funk.by_sector:
		var tier := 0
		for roll in funk.rolls_for(s.x, s.y):
			if roll["kind"] == Sacred.Funk.WILDLIFE:
				tier = maxi(tier, 1)
				continue
			tier = maxi(tier, 2)
			for e: Vector3i in roll["entries"]:
				if factions.hostile(HELD, creatures.class_of(e.x)):
					tier = 3
					break
		if tier > 0:
			out[s] = tier
	print("spawns\tsectors=%d\tmatrix=%s" % [out.size(), factions.source])
	return out


## --creatures: draws what the spawn tables say lives in the player's own
## sector, animated. Every step is an existing decoded reader, joined:
##
##   Sacred.Funk       which creatures this sector rolls, and how often
##   Sacred.Items      creature id -> its Granny mesh name (row 693: the id IS
##                     the model, via the items.pak record's +0x37 name)
##   Sacred.Rigs       mesh -> the clip whose bones agree with it
##   PlayerView        build, scale, place and depth-sort the rig
##   ModelView         play the clip
##
## The roll is honoured rather than flattened: a creature is drawn once per
## weighted entry it wins, so a sector whose table is 70% wolf shows mostly
## wolves. Placement is a deterministic scatter inside the sector, NOT retail
## placement -- retail rolls spawn points at runtime from data this port does
## not read yet, so a fixed seed is the honest stand-in and the ceiling is
## named here rather than implied by the picture.
## ponytail: no wandering, no AI, no despawn -- they stand and animate. Add
## movement when the sim owns creature actors, which it does not yet.
const CREATURE_SEED := 20260814
const CREATURE_MAX := 24
const CREATURE_SPREAD := 4.0


func _build_creatures(install: String, models: Sacred.Models, player_cell: Vector2) -> void:
	var tex_pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var funk := Sacred.Funk.new(install.path_join("bin/type_npc_seraphim"), true)
	var items: Sacred.Items = Sacred.Items.shared(install.path_join("pak/items.pak"))
	var gx := int(player_cell.x) / SECT
	var gy := int(player_cell.y) / SECT
	# --creatures-only=PREFIX keeps only the rolled creatures whose mesh name
	# starts with PREFIX, and spawns that mesh even where the sector rolls
	# nothing at all. WHY IT EXISTS (row 765): the residual streak is a per-MESH
	# question, and a sector roll is a lottery -- a capture pair that does not
	# reliably contain the suspect cannot answer it. The rig, placement, clip
	# choice and seeding are otherwise untouched, so --creatures-only composes
	# with --creatures-noanim to give a one-variable pair on a chosen creature.
	# Parsed BEFORE the empty-sector return on purpose: the flag names a mesh to
	# draw, and a town sector must not silently answer "nothing here".
	var only := ""
	var forced_yaw := false
	var yaw_forced := 0.0
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--creatures-only="):
			only = a.substr("--creatures-only=".length()).to_upper()
		elif a.begins_with("--creature-yaw="):
			forced_yaw = true
			yaw_forced = float(a.substr("--creature-yaw=".length()))
	var rolls := funk.rolls_for(gx, gy)
	if rolls.is_empty() and only == "":
		print("creatures\tsector=%d,%d\trolls=0\t(a town or interior sector spawns nothing)" % [gx, gy])
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = CREATURE_SEED
	# Resolve the meshes first, so Rigs decodes the clip corpus ONCE for all of
	# them (its whole cost is that pass; asking per creature would pay it N
	# times on a cold cache).
	var picks: Array[Dictionary] = []
	var wanted := PackedInt32Array()
	for roll in rolls:
		if picks.size() >= CREATURE_MAX:
			break
		var id := funk.pick(roll, rng)
		var nm := items.name_of(id)
		if nm == "":
			continue
		if only != "" and not nm.to_upper().begins_with(only):
			continue
		var mi := models.index_of(nm)
		if mi < 0:
			continue
		picks.append({"id": id, "name": nm, "mesh": mi, "kind": roll["kind"]})
		if not wanted.has(mi):
			wanted.append(mi)
	if only != "" and picks.is_empty():
		# Diagnostic spawn still needs a real definition: model-only type -1
		# bypassed support admission and rendered outside the shared compositor.
		# Select the first matching creature definition, and print that choice.
		for type_id in _shadow_creatures.ids():
			var nm := items.name_of(type_id)
			if not nm.to_upper().begins_with(only):
				continue
			var mi := models.index_of(nm)
			if mi < 0:
				continue
			picks.append({"id": type_id, "name": nm, "mesh": mi, "kind": 0})
			wanted.append(mi)
			print("creatures\tforced_type=%d\tmodel=%s" % [type_id, nm])
			break
	if picks.is_empty():
		print("creatures\tsector=%d,%d\trolls=%d\tresolved=0" % [gx, gy, rolls.size()])
		return

	var t0 := Time.get_ticks_msec()
	var rigs := Sacred.Rigs.new(models, wanted)
	var rig_ms := Time.get_ticks_msec() - t0

	var built := 0
	var animated := 0
	var kinds := {}
	for pick in picks:
		var pv := PlayerView.new(models, pick["name"], tex_pak, items.texture_of(int(pick["id"])))
		if pv.node == null:
			continue
		add_child(pv.node)
		# Scatter around the player, deterministic under CREATURE_SEED.
		var cell := player_cell + Vector2(
			rng.randf_range(-CREATURE_SPREAD, CREATURE_SPREAD),
			rng.randf_range(-CREATURE_SPREAD, CREATURE_SPREAD))
		pv.update(cell)
		# Initial heading comes from the definition. The diagnostic override
		# uses the same native angle conversion, never a second root-bone yaw.
		if int(pick["id"]) > 0:
			pv.configure_actor(int(pick["id"]), items, _shadow_creatures)
			var heading := Movement.heading_from_degrees(yaw_forced) \
				if forced_yaw else pv.initial_shadow_heading
			var support_ref := _sim.interior.initial_support_ref(Vector2i(cell), pv.actor_type, 0)
			_update_native_actor(pv, Movement.cell_to_world(cell), heading, support_ref, 1 if support_ref != 0 else 0)
		_creature_views.append(pv)
		_creature_cells.append(cell)
		built += 1
		# --creatures-noanim builds the identical rig and SKIPS play_clip, so a
		# capture pair differs in exactly one variable: whether an animation is
		# driving the skeleton PlayerView also poses for placement (row 757's
		# open suspect).
		# rest_clip(), NOT clip_for(). clip_for is the best GEOMETRIC score and
		# for a standing character that is routinely wrong: it gives NOVIZIN02 a
		# WALK, THIEF2_MAL another character's WALK, and the Seraphim herself
		# SERA_SPECIAL_MULTI_2WAFFEN -- a two-weapon special attack. rest_clip
		# prefers IDLE, then FIDLE, then WALK, and falls back to clip_for, which
		# is why view/player_view.gd has used it for the hero all along. These
		# builders did not, and that was the whole of the "wrong pose" defect.
		var ci: int = -1 if "--creatures-noanim" in OS.get_cmdline_user_args() + OS.get_cmdline_args() \
			else rigs.rest_clip(pick["mesh"])
		var mv := pv.node as ModelView
		if mv != null and ci >= 0 and mv.play_clip(models, ci):
			animated += 1
			# Desynchronise the loops, or every wolf in the sector breathes in
			# lockstep -- which reads as one animation on many meshes.
			mv.seek_anim(rng.randf() * maxf(0.001, mv.anim_length))
		kinds[pick["name"]] = int(kinds.get(pick["name"], 0)) + 1
	print("creatures\tsector=%d,%d\trolls=%d\tbuilt=%d\tanimated=%d\tmeshes=%d\trigs=%d ms" % [
		gx, gy, rolls.size(), built, animated, wanted.size(), rig_ms])
	var listed := PackedStringArray()
	for k: String in kinds:
		listed.append("%s x%d" % [k, kinds[k]])
	print("creatures\t%s" % ", ".join(listed))


## --npcs: the world's FIXED cast, drawn where retail puts it.
##
## The difference from --creatures is PLACEMENT, and it is the whole point.
## --creatures scatters rolled creatures around the player under a fixed seed
## because retail rolls spawn POINTS at runtime and this port cannot reproduce
## that yet. startcode.bin needs no such stand-in: every opcode-1 record
## carries its own literal cell, or the name of an opcode-23 position declared
## in the same file, and placement there is CLOSED -- 18,586 of 18,586 across
## the eight classes (autoresearch row 832). So these NPCs stand exactly where
## the retail script puts them, and a disagreement with the running game is a
## bug rather than an expected difference.
##
## The join, every step an already-decoded reader (rows 831-833, 837):
##   Sacred.Startcode  which NPCs exist, their body/hand item ids, their cells
##   Sacred.Items      items.pak record -> its Granny mesh name
##   Sacred.Rigs       mesh -> the clip whose bones agree with it
##   PlayerView        build, scale, place and depth-sort the rig
##
## BODIES AND HANDS since 2026-08-15. The two questions this comment used to
## park -- does a weapon share the body's skeleton, and which bone would it hang
## from otherwise -- are both measured now, and the first answer is no:
##
##   A WEAPON IS A RIGID PROP. It carries 3..16 bones of its own and shares only
##   __Root and the socket names with a body, and 199 of the 221 entries with a
##   weapon-side grip declare no vertex weights at all. Re-using equip_check's
##   armour instrument on hands returned own == cross == 1.0000 -- the control
##   scoring as well as the subject, i.e. the instrument measuring nothing.
##
##   THE SOCKET IS NAMED ON BOTH SIDES. Bone_weapon_01/_02 appear on wearers as
##   children of Bip01 R/L Hand (235/192 entries) and on weapons as children of
##   __Root (206/176), with zero crossings. Docking is aligning one to the other.
##
## checks/compose_check.gd holds the census, the control that decides which
## socket is which hand, and the geometric test that the dock moves the mesh.
## ARMOUR is still bodies-only: nothing read so far says which armour pieces an
## NPC wears, and --equip's demonstration takes its set from the caller.
##
## ponytail: no AI, no wandering, no schedule -- they stand and animate, like
## --creatures. Facing is 0 for the same reason it is 0 there: no field in any
## record has been shown to carry it, and scattering yaw would be invention
## dressed as behaviour.
const NPC_MAX := 64
## Cells, not sectors: an NPC two sectors away is invisible but still costs a
## rig build. Sized to cover a town square at the middle zoom step.
const NPC_RADIUS := 48.0


func _build_npcs(install: String, models: Sacred.Models, player_cell: Vector2) -> void:
	var tex_pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var start := Time.get_ticks_msec()
	var base := "bin/addon" if _campaign != "" else "bin"
	var sc := Sacred.Startcode.new(install.path_join(base).path_join(_start_class))
	if sc.npcs.is_empty():
		printerr("npcs\tstartcode.bin decoded no NPC records under %s" % install)
		return
	var items: Sacred.Items = Sacred.Items.shared(install.path_join("pak/items.pak"))

	# Nearest first, so a cap truncates the far edge of the crowd rather than an
	# arbitrary slice of it -- and so whatever gets dropped is reportable rather
	# than silent. A silent cap reads as "this is everything there is".
	var near: Array[Dictionary] = []
	for n in sc.npcs:
		var c: Vector2i = n["cell"]
		if c == Sacred.Startcode.NO_CELL:
			continue
		var cell := Vector2(c)
		var d := cell.distance_to(player_cell)
		if d <= NPC_RADIUS:
			near.append({"rec": n, "cell": cell, "d": d})
	near.sort_custom(func(a, b): return a["d"] < b["d"])
	var dropped := maxi(0, near.size() - NPC_MAX)
	var in_radius := near.size()
	if dropped > 0:
		near.resize(NPC_MAX)
	if near.is_empty():
		print("npcs\tcell=%d,%d\tin_radius=0\t(no scripted NPC stands within %d cells)" % [
			int(player_cell.x), int(player_cell.y), int(NPC_RADIUS)])
		return

	# Resolve every mesh BEFORE building any rig, so Sacred.Rigs decodes the
	# clip corpus once for the whole crowd -- the same reason _build_creatures
	# does it, and that one pass is its whole cost.
	var picks: Array[Dictionary] = []
	var wanted := PackedInt32Array()
	var unresolved := 0
	var armed := 0
	for e in near:
		var rec: Dictionary = e["rec"]
		var nm := items.name_of(rec["body"])
		var mi := models.index_of(nm) if nm != "" else -1
		if mi < 0:
			unresolved += 1
			continue
		if rec["main"] != 0:
			armed += 1
		# Keep item identity through docking: the mesh can be shared by
		# different base skins and animated material modes.
		picks.append({"type": int(rec["body"]), "layer": int(rec["layer"]),
			"name": nm, "mesh": mi, "cell": e["cell"],
			"hands": [rec["main"], rec["off"]]})
		if not wanted.has(mi):
			wanted.append(mi)
	if picks.is_empty():
		print("npcs\tcell=%d,%d\tin_radius=%d\tresolved=0" % [
			int(player_cell.x), int(player_cell.y), in_radius])
		return

	var rigs := Sacred.Rigs.new(models, wanted)
	var built := 0
	var animated := 0
	var drawn_hands := 0
	var refused_hands := 0
	var no_socket_hands := 0
	var kinds := {}
	for pick in picks:
		var pv := PlayerView.new(models, pick["name"], tex_pak, items.texture_of(int(pick["type"])))
		if pv.node == null:
			continue
		add_child(pv.node)
		pv.update(pick["cell"])
		pv.configure_actor(int(pick["type"]), items, _shadow_creatures)
		var layer: int = pick["layer"]
		var support_ref := _sim.interior.initial_support_ref(Vector2i(pick["cell"]), pv.actor_type, layer)
		_update_native_actor(pv, Movement.cell_to_world(pick["cell"]), pv.initial_shadow_heading,
			support_ref, layer if layer != 0 else (1 if support_ref != 0 else 0))
		_creature_views.append(pv)
		_creature_cells.append(pick["cell"])
		built += 1
		# THE HANDS. startcode's tag-0x02 occurrences 1 and 2, docked onto the
		# body's own named sockets -- see checks/compose_check.gd for the census
		# that fixes which socket is which hand and the control that separates
		# them. equip() refuses rather than guesses, so an item the body cannot
		# carry leaves the hand empty and is counted here instead.
		for slot in [1, 2]:
			var held: int = pick["hands"][slot - 1]
			if held == 0:
				continue
			if pv.equip_item(models, items, held, slot):
				drawn_hands += 1
			else:
				refused_hands += 1
		no_socket_hands += pv.equipped_refused()
		# --npcs-noanim mirrors --creatures-noanim, and exists for the same
		# reason it does: MANY CLIPS SPLAY THE RIG THEY ARE BOUND TO. WOLF.GRN
		# under WOLF_ATTACK_BH_A comes out as a flattened ribbon with a detached
		# head -- in `--grn=` isolation, with no placement, no equipment and no
		# world, so it is the clip-to-skeleton binding and nothing downstream of
		# it. SOLDIER under SOLD_WALK_BH is fine, so it is per-clip rather than
		# universal. That is rows 609 and 739 (the clip and the mesh do not share
		# the bone chain above Bip01), still open. Without this flag a splayed
		# rig is indistinguishable from a missing one, which is exactly how it
		# was first reported.
		# rest_clip(), NOT clip_for(). clip_for is the best GEOMETRIC score and
		# for a standing character that is routinely wrong: it gives NOVIZIN02 a
		# WALK, THIEF2_MAL another character's WALK, and the Seraphim herself
		# SERA_SPECIAL_MULTI_2WAFFEN -- a two-weapon special attack. rest_clip
		# prefers IDLE, then FIDLE, then WALK, and falls back to clip_for, which
		# is why view/player_view.gd has used it for the hero all along. These
		# builders did not, and that was the whole of the "wrong pose" defect.
		var ci: int = -1 if "--npcs-noanim" in OS.get_cmdline_user_args() + OS.get_cmdline_args() \
			else rigs.rest_clip(pick["mesh"])
		var mv := pv.node as ModelView
		if mv != null and ci >= 0 and mv.play_clip(models, ci):
			animated += 1
			# Desynchronise by CELL, not by rng: these are FIXED placements, so
			# the same NPC has to look the same in every capture or a
			# screenshot pair stops being comparable.
			var c: Vector2 = pick["cell"]
			mv.seek_anim(fmod(absf(c.x * 7.0 + c.y * 13.0), maxf(0.001, mv.anim_length)))
		kinds[pick["name"]] = int(kinds.get(pick["name"], 0)) + 1
	print("npcs\tcell=%d,%d\tin_radius=%d\tbuilt=%d\tanimated=%d\tarmed=%d\thands=%d\trefused=%d\tno_socket=%d\tunresolved=%d\tdropped=%d\tmeshes=%d\t%d ms" % [
		int(player_cell.x), int(player_cell.y), in_radius, built, animated,
		armed, drawn_hands, refused_hands, no_socket_hands, unresolved, dropped,
		wanted.size(), Time.get_ticks_msec() - start])
	var listed := PackedStringArray()
	for k: String in kinds:
		listed.append("%s x%d" % [k, kinds[k]])
	print("npcs\t%s" % ", ".join(listed))


## The starting quest, run. Retail's `cInterpretSQW` fires a quest's OnEnter as
## the player arrives; quest 1 (`Tutorial`) is the one that stands a novice nun
## beside the Seraphim at the start, and until 2026-08-25 the port drew nothing
## there at a measured cost of 0.918pp of the world band -- more than the whole
## hero (row 1105).
##
## The hook does NOT carry her position on the CreateNPC. It creates her by
## handle (`res:17095`, creature 679 = NOVIZIN02.GRN) and a separate NPC_Goto
## two records later puts her at cell 3237,2514. That is why QuestCast keys on
## the handle and why nothing here reads a cell out of a create record.
##
## WHAT THIS DOES NOT DO: pick which quests are live. Retail decides that from
## sector and region entry across 11,414 script symbols, and none of that
## scheduler is ported. This runs ONE hook, the one a new game is known to
## start with, and says so on its fact line -- a stand-in that is honest about
## being one rather than a general quest system that is secretly one case.
const START_QUEST := 1
func _build_quest_cast(install: String, models: Sacred.Models, items: Sacred.Items,
		tex_pak: Sacred.Pak) -> void:
	# The guard lives HERE and not at the call site, so a second caller cannot
	# be added that quietly ignores the flag -- the --nodress lesson (row 1102).
	if not _run_quests:
		print("quest\tid=%d\tskipped=--noquests" % START_QUEST)
		return
	var start := Time.get_ticks_msec()
	if _session == null or _session.dialogue_runtime == null:
		printerr("quest\tselected-class dialogue runtime is unavailable")
		return
	var runtime = _session.dialogue_runtime
	var vec = runtime.table
	var vm = runtime.vm
	var cast := _session.quest_log
	_quest_cast = cast
	_quest_log = cast
	if _campaign.is_empty() and not runtime.start_quest(START_QUEST):
		printerr("quest\tid=%d\t%s" % [START_QUEST, runtime.last_error])
		return
	var materialization_error := _session.materialize_source_actors(9)
	if materialization_error != "":
		push_error(materialization_error)
		get_tree().quit(1)
		return
	_drain_script_effects()
	# Keep registry identity keyed by native handle, never by shared creature type.

	# Resolve every mesh BEFORE building any rig, so Sacred.Rigs decodes the
	# clip corpus ONCE for the whole cast -- the same reason _build_npcs does
	# it, and that one pass is its whole cost. Constructing a Rigs per NPC
	# inside the loop measured 8.9 s for a cast of one.
	var picks: Array[Dictionary] = []
	var unresolved := 0
	var placed := cast.placed()
	# A SCRIPTED NPC IS WORLD STATE, not a posed doll. Each placed cast entry
	# becomes a simulation actor, so NPC_Goto drives real movement and later
	# quests can walk the same res: handle (quest 9 does exactly that). The
	# renderer then follows the actor, exactly like the hero.
	var scripted: Dictionary[String, ActorState] = {}
	var registry := _registry
	for e: Dictionary in placed:
		if e.get("deleted", false) or Vector2(e["cell"]).distance_to(_session.player_cell) > NPC_RADIUS:
			continue
		var id := int(e.get("actor_id", 0))
		# A nearby bootstrap declaration may still be waiting for its authored activation.
		if id == ActorRegistry.INVALID_ID and e.get("bootstrap", false): continue
		var nm: String = items.name_of(int(e["creature"]))
		var mi := models.index_of(nm) if nm != "" else -1
		if mi < 0:
			unresolved += 1
			continue
		if id == ActorRegistry.INVALID_ID or registry.get_actor(id) == null:
			push_error("session did not materialize source cast %s" % e["handle"])
			get_tree().quit(1)
			return
		scripted[str(e["handle"])] = registry.get_actor(id)
		# Goto owns a native integer endpoint; the rig starts at the separate
		# creation point and follows the actor's accepted travel, not the target.
		picks.append({"type": int(e["creature"]), "name": nm, "mesh": mi,
			"handle": str(e["handle"]), "main": int(e.get("main", 0)), "off": int(e.get("off", 0)),
			"layer": int(e.get("layer", 0)), "cell": Movement.world_to_cell(e["spawn_world"])})

	var built := 0
	var animated := 0
	# Renderer follows the simulation actor when one exists. She walks her
	# NPC_Goto route through the same Movement sweep as the hero instead of
	# being drawn at her destination.
	var scripted_views: Dictionary[int, PlayerView] = {}
	for pick: Dictionary in picks:
		var nm: String = pick["name"]
		var mi: int = pick["mesh"]
		var pv := PlayerView.new(models, nm, tex_pak, items.texture_of(int(pick["type"])))
		if pv.node == null:
			unresolved += 1
			continue
		add_child(pv.node)
		var actor: ActorState = scripted.get(str(pick["handle"]))
		var cell: Vector2 = actor.cell if actor != null else pick["cell"]
		pv.update(cell)
		# Native item heading is the initial pose; accepted simulation facing
		# takes over once actual movement begins.
		pv.configure_actor(int(pick["type"]), items, _shadow_creatures)
		var support_ref := actor.support_ref if actor != null else \
			_sim.interior.initial_support_ref(Vector2i(cell), pv.actor_type, int(pick["layer"]))
		var layer := actor.support_layer if actor != null else \
			(int(pick["layer"]) if int(pick["layer"]) != 0 else (1 if support_ref != 0 else 0))
		var raw := actor.native_movement.world_position if actor != null else Movement.cell_to_world(cell)
		_update_native_actor(pv, raw, pv.initial_shadow_heading, support_ref, layer)
		# Shared with the rolled and scripted casts so the tree frees these rigs
		# by exactly the same route -- _build_npcs' own stated reason.
		_creature_views.append(pv)
		_creature_cells.append(cell)
		if actor != null:
			pv.node.set_meta(&"scripted_actor_id", actor.id)
			scripted_views[actor.id] = pv
		built += 1
		if actor != null and actor.native_motion != null \
				and pv.apply_native_motion(_session.native_models(), actor.native_motion):
			animated += 1
	print("quest\tid=%d\ttitle=%s\trecords=%d\tcast=%d\tplaced=%d\tbuilt=%d\tanimated=%d\tunresolved=%d\tcompass=%d\tbook=%d\t%d ms" % [
		START_QUEST, vec.title_of(START_QUEST), vm.executed, cast.cast.size(),
		placed.size(), built, animated, unresolved,
		placed.reduce(func(n: int, e: Dictionary) -> int: return n + (1 if e["compass"] else 0), 0),
		cast.lines.size(), Time.get_ticks_msec() - start])
	_scripted_views = scripted_views
	for pick: Dictionary in picks:
		var actor: ActorState = scripted.get(str(pick["handle"]))
		var entry := actor.native_motion.active_entry() if actor != null and actor.native_motion != null else -1
		print("quest\tmodel=%s\tcell=%d,%d\tclip=%s" % [
			pick["name"], int(pick["cell"].x), int(pick["cell"].y),
			models.entry_name(entry) if entry >= 0 else "<none>"])
	for e: Dictionary in placed:
		print("quest\tnpc=%s\tcreature=%d\tcompass=%s" % [
			e["name"], int(e["creature"]), e["compass"]])


## --equip=PREFIX[,PREFIX...] -- the R1.4 demonstration (autoresearch row 741):
## a character's equipment meshes share that character's skeleton, so a body and
## its armour can be drawn as separate meshes driven by ONE pose.
##
## What makes this a demonstration rather than a trick: there is NO retargeting
## step here, and no per-piece binding code. Each mesh is built by the same
## unmodified ModelView.setup() and handed the SAME clip through the same
## unmodified play_clip(), then every rig is seeked to the SAME time. If the
## pieces did not genuinely share the base's skeleton -- same bone names, same
## topology, same local rests -- they would animate independently and slide off
## the body, which is exactly what a failure looks like on screen.
##
## The clip is chosen by Sacred.Rigs (bone geometry, not name) unless --anim=
## names one, so this also exercises the picker end to end.
##
## ponytail: no equipped-item -> mesh mapping exists, because that mapping is
## unread (row 741's own stated limit). The caller names the set. Upgrade path
## is whatever table retail uses to decide which pieces an equipped item shows.
const EQUIP_MAX := 16
## Mid-clip rather than t=0: at rest every piece sits in its bind pose and a
## still frame cannot tell a shared skeleton from a coincidence. Posed, a piece
## bound to the wrong rig is obvious.
const EQUIP_SEEK := 0.35


func _show_equip(install: String, spec: String, anim_name: String = "") -> void:
	var pak := Sacred.Pak.new(install.path_join("pak/models.pak"))
	if not pak.is_open():
		printerr("equip\tcannot open pak/models.pak under %s" % install)
		get_tree().quit(1)
		return
	var models := Sacred.Models.new(pak)

	var prefixes := PackedStringArray()
	for raw in spec.split(","):
		var t := raw.strip_edges().to_upper()
		if t != "":
			prefixes.append(t)
	if prefixes.is_empty():
		printerr("equip\t--equip= needs at least one name prefix")
		get_tree().quit(1)
		return

	# Collected in PREFIX order, not pak order, so the first named prefix owns
	# the camera framing below -- a caller naming the body first gets the body
	# framed rather than whichever piece happens to sit lowest in the pak.
	var entries := PackedInt32Array()
	for pre in prefixes:
		for i in models.count():
			if models.kind_of(i) == Sacred.Models.KIND_MOTION:
				continue
			if entries.size() >= EQUIP_MAX:
				break
			if models.entry_name(i).to_upper().begins_with(pre) and not entries.has(i):
				entries.append(i)
	if entries.is_empty():
		printerr("equip\tno mesh in pak/models.pak begins with any of %s" % ", ".join(prefixes))
		get_tree().quit(1)
		return

	# THE SWITCH (rows 743/744). The FIRST prefix names the wearer; every other
	# mesh is asked what it becomes on that wearer, so a Gladiator armour set
	# can be pointed at a Seraphim and comes back as Seraphim armour. Applying
	# it unconditionally is safe because a wearer's own mesh switches to itself
	# (armour_check.gd pins that); a mesh the table does not know -- the body
	# itself, a creature, a numbered set piece -- is left exactly as it was.
	var armour := Sacred.Armour.new(install)
	var wearer := models.entry_name(entries[0])
	var switched := 0
	var multi := PackedStringArray()
	if armour.found:
		for k in range(1, entries.size()):
			var have := models.entry_name(entries[k])
			var v := armour.variants_for(have, wearer)
			if v.is_empty():
				continue
			if v.size() > 1 or armour.is_ambiguous(have):
				# Two reasons a caller must be told rather than quietly served:
				# retail lists this wearer twice in the group, or this FILENAME
				# is several armour records in different groups and only an item
				# (which --equip does not have) could say which. First taken.
				multi.append("%s->%s%s" % [have, ",".join(v),
					" [name spans %d groups]" % armour.group_count(have) if armour.is_ambiguous(have) else ""])
			var mi := models.index_of(v[0])
			if mi >= 0 and mi != entries[k]:
				entries[k] = mi
				switched += 1
	else:
		printerr("equip\tbin/rust.bin did not decode -- drawing the named meshes unswitched")

	var clip := -1
	if anim_name != "":
		clip = models.clip_index_of(anim_name)
		if clip < 0:
			printerr("equip\tno clip named %s" % anim_name)
			get_tree().quit(1)
			return
	else:
		# The picker under test, asked about the FIRST mesh only: every piece
		# then gets that one clip, which is the point being demonstrated.
		var want := PackedInt32Array()
		want.append(entries[0])
		clip = Sacred.Rigs.new(models, want).clip_for(entries[0])

	var built := 0
	var played := 0
	var verts := 0
	var tris := 0
	var names := PackedStringArray()
	# The camera goes on the first mesh that BUILDS, not on entry 0. Framing on
	# index 0 unconditionally means one undecodable mesh at the head of the list
	# leaves the whole scene unframed and captures a blank grey frame -- which
	# is exactly what it did the first time this ran, on a set whose base mesh
	# does not decode.
	var framed := false
	for k in entries.size():
		var e: int = entries[k]
		var mv := ModelView.new()
		mv.name = "Equip%d" % k
		# Only ONE rig builds a camera and light; the rest would each add a
		# competing Camera3D, exactly as PlayerView's frame_camera=false
		# comment describes.
		if not mv.setup(models, e, not framed):
			printerr("equip\t%s has no decodable mesh -- skipped" % models.entry_name(e))
			mv.free()
			continue
		framed = true
		add_child(mv)
		built += 1
		verts += mv.vertex_count
		tris += mv.triangle_count
		names.append(models.entry_name(e))
		if clip >= 0 and mv.play_clip(models, clip):
			# Same time on every rig. Nothing synchronises them afterwards --
			# they stay together only because they are the same skeleton.
			mv.seek_anim(EQUIP_SEEK)
			played += 1
	print("equip\tprefixes=%s\tmeshes=%d\tbuilt=%d\tanimated=%d\tclip=%s\tverts=%d\ttris=%d\twearer=%s\tswitched=%d" % [
		",".join(prefixes), entries.size(), built, played,
		models.entry_name(clip) if clip >= 0 else "none", verts, tris, wearer, switched])
	if not multi.is_empty():
		print("equip\tambiguous (retail lists this wearer twice, first taken): %s" % ", ".join(multi))
	print("equip\t%s" % ", ".join(names))
	if built == 0:
		printerr("equip\tnothing built -- refusing to exit 0 on an empty render")
		get_tree().quit(1)
		return
	# Same settle-and-capture path --grn= uses; without it this mode never
	# quits under --shot= and a capture run hangs instead of failing.
	await _maybe_screenshot()


## The one definition of where the scripted route puts the actor at tick `t`.
## Both the live path and the recorder's write loop call THIS -- they used to
## carry the same conditional twice, and two spellings of one rule is how a
## record/replay divergence starts.
##
## The actor WALKS in through the door and WALKS back out over the step. No leg
## of this route is a teleport -- every tick moves to a 4-adjacent open cell:
##   t < entry_start     standing on the outside end of the path
##   entry_start ..      the path REVERSED, one cell per tick, arriving on the
##                       DOOR exactly at INTERIOR_TICK -- which is the tick the
##                       INTERIOR swap fires -- then continuing to the floor
##   .. exit_start       standing on the interior floor
##   exit_start ..       the path FORWARDS, arriving on the STEP exactly at
##                       EXTERIOR_TICK, which fires the EXTERIOR swap back
##   after               standing on the outside end again, already EXTERIOR
##
## Exactly two swaps survive this: the steps are crossed on the way in while
## the state is already EXTERIOR, and the door is crossed on the way out while
## it is already INTERIOR, so neither adds a third line.
func _supported_route_cell(t: int) -> Vector2i:
	var n := SUPPORTED_ROUTE_PATH.size()
	# Walking IN is the path reversed, timed so the DOOR lands on the interior
	# tick; walking OUT is the path forwards, timed so the STEP lands on the
	# exterior tick. Crossing the steps on the way IN changes nothing (the
	# state is already EXTERIOR) and crossing the door on the way OUT changes
	# nothing (already INTERIOR), so the run still emits exactly two swaps.
	var entry_start := SUPPORTED_ROUTE_INTERIOR_TICK - (n - 1 - SUPPORTED_ROUTE_DOOR_INDEX)
	var exit_start := SUPPORTED_ROUTE_EXTERIOR_TICK - SUPPORTED_ROUTE_STEP_INDEX
	if t < entry_start:
		return SUPPORTED_ROUTE_PATH[n - 1]
	if t < entry_start + n:
		return SUPPORTED_ROUTE_PATH[n - 1 - (t - entry_start)]
	if t < exit_start:
		return SUPPORTED_ROUTE_PATH[0]
	if t < exit_start + n:
		return SUPPORTED_ROUTE_PATH[t - exit_start]
	return SUPPORTED_ROUTE_PATH[n - 1]


## One key light for the streamed world, added ONLY when a rig is actually
## built. Everything SectorView draws is SHADING_MODE_UNSHADED -- the retail
## art is already lit, so terrain, objects and markers ignore this light
## entirely and their pixels do not move. ModelView's meshes are the one lit
## material in the scene, and in the world path ModelView is built with
## frame_camera=false, so before this the rigs were lit surfaces with NO light
## at all: they rendered as near-black silhouettes. That is why --creatures
## produced figures a pixel diff could find but an eye could not.
##
## Deliberately lights and NOT an Environment: ambient would need a
## WorldEnvironment, whose background mode repaints the area outside the map,
## and several gates assert frame md5s. A light cannot touch a pixel that no lit
## material covers, so both of these are invisible to terrain by construction --
## everything SectorView draws is SHADING_MODE_UNSHADED, and the bare-wall patch
## against retail stayed 100.00% bit-identical across this change.
##
## THE FILL IS THE SECOND HALF OF THAT ARGUMENT, not a preference. With the key
## alone the shaded side of every rig fell to near-black -- ModelView's own
## documented trade-off when it has no fill, and it is why the hero read as a
## silhouette in the world while --figure= showed her properly. ModelView's
## preview buys the fill with an ambient Environment, which this scene may not
## have; one more directional light from the opposite side buys it without one.
##
## CALIBRATED AGAINST RETAIL IN THE SAME ROOM, not chosen by eye. Driving retail
## to the Seraphim's campaign start (analysis/tools/drive/menu.sh new) and
## measuring both engines' hero over the same pixels of Silver Creek's
## cathedral:
##
##            brightness p50   p90    saturation p50
##   retail        87          168        0.20
##   key only      46          102        0.35   <- unlit shaded side
##   key + fill    85          119        0.20
##
## The median and the colour land on retail. What is still short is the HIGHLIGHT
## end -- p90 119 against 168 -- which a fill cannot supply by construction: it
## lifts shadow, it does not add speculars. That gap is the key's business, or
## retail's own character shading, and it wants its own measurement rather than
## more fill (raising this further only drags saturation below retail's 0.20).
const FILL_ENERGY := 1.25
## The fill leans blue the way ModelView's ambient fill does, so a rig in the
## world reads as the same material --grn= shows rather than a warmer one.
const FILL_COLOR := Color(0.55, 0.60, 0.72)

func _ensure_rig_light() -> void:
	if has_node("RigKey"):
		return
	var key := DirectionalLight3D.new()
	key.name = "RigKey"
	key.light_energy = ModelView.KEY_ENERGY
	# Same direction ModelView frames its own previews with, so a creature in
	# the world is lit the way --grn= shows it rather than from some new angle.
	key.transform = Transform3D(Basis(), Vector3.ZERO).looking_at(
		ModelView.LIGHT_DIR.normalized(), Vector3.UP)
	add_child(key)

	var fill := DirectionalLight3D.new()
	fill.name = "RigFill"
	fill.light_energy = FILL_ENERGY
	fill.light_color = FILL_COLOR
	# Straight opposite the key: the surfaces the key grazes are exactly the
	# ones this has to reach. Shadows stay off (the default) -- a fill that
	# cast them would carve a second set of shadows into retail art the key
	# already cannot touch.
	fill.transform = Transform3D(Basis(), Vector3.ZERO).looking_at(
		-ModelView.LIGHT_DIR.normalized(), Vector3.UP)
	add_child(fill)


## --figure=NAME --stage=STAGE -- the STAGED single-model viewer.
##
## WHY IT EXISTS. Every character defect so far was diagnosed from the streamed
## world, where a character is sixty pixels wide, unlit, half behind a tent and
## possibly not in frame at all -- and where a splayed rig, an invisible one and
## an absent one are the same picture. Three defects in a row were attributed to
## the wrong layer that way. This route builds ONE model with NOTHING around it
## and adds one layer at a time, so a fault belongs to the layer that introduced
## it.
##
##   skeleton  bones only, drawn as lines, mesh hidden
##   mesh      + the geometry, untextured
##   textured  + texture.pak skins        (--grn= never passes the pak at all)
##   equipped  + whatever items dock on the named sockets
##
## Each stage is a superset of the one before, so the first stage that looks
## wrong names the culprit.
const FIGURE_STAGES := ["skeleton", "mesh", "surfaces", "textured", "equipped"]


func _show_figure(install: String, name: String, stage: String, anim_name: String = "",
		figure_yaw: float = 270.0, only_surface: int = -1) -> void:
	if not FIGURE_STAGES.has(stage):
		printerr("figure\tunknown --stage=%s, expected one of %s" % [stage, ", ".join(FIGURE_STAGES)])
		get_tree().quit(1)
		return
	var pak := Sacred.Pak.new(install.path_join("pak/models.pak"))
	if not pak.is_open():
		printerr("figure\tcannot open pak/models.pak under %s" % install)
		get_tree().quit(1)
		return
	var models := Sacred.Models.new(pak)
	var idx := models.index_of(name)
	if idx < 0:
		printerr("figure\tno model named %s in pak/models.pak" % name)
		get_tree().quit(1)
		return
	var rank := FIGURE_STAGES.find(stage)

	var view := ModelView.new()
	view.name = "Figure"
	# The pak is withheld below the textured stage rather than the material being
	# stripped afterwards, so "mesh" really is the geometry layer and cannot be
	# quietly carrying a skin.
	if rank >= 3:
		view.set_texture_pak(Sacred.Pak.new(install.path_join("pak/texture.pak")))
	if not view.setup(models, idx):
		printerr("figure\t%s has no decodable mesh" % models.entry_name(idx))
		view.free()
		get_tree().quit(1)
		return
	add_child(view)

	var skel: Skeleton3D = view.get_node_or_null("Skeleton")
	var mesh_node: MeshInstance3D = view.get_node_or_null("Skeleton/Mesh")
	if mesh_node == null:
		mesh_node = view.get_node_or_null("Mesh")

	if rank == 1 + 1:
		# SURFACES -- one flat colour per draw batch, so a batch that is missing,
		# duplicated or drawing someone else's triangles is named rather than
		# guessed at. A skin hides exactly this: a wrongly-assigned batch still
		# looks like plausible leather.
		var mesh_res: ArrayMesh = mesh_node.mesh
		for i in mesh_res.get_surface_count():
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color.from_hsv(float(i) / float(maxi(mesh_res.get_surface_count(), 1)), 0.85, 1.0)
			# --surface=N isolates one batch. Reading six hues off one picture is
			# guesswork; one batch lit against a hidden body is not.
			if only_surface >= 0 and i != only_surface:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_color = Color(0.25, 0.25, 0.28, 0.12)
			mesh_node.set_surface_override_material(i, m)
			print("  legend\tsurface=%d\thue=%.2f" % [i, float(i) / float(maxi(mesh_res.get_surface_count(), 1))])

	if rank == 0:
		# Bones only. The mesh is hidden rather than not built, because the camera
		# is framed from the mesh AABB and a skeleton drawn at a different scale
		# to the body it drives would be a picture of nothing.
		if mesh_node != null:
			mesh_node.visible = false
		if skel != null:
			view.add_child(_bone_lines(skel, view.bound_bones()))

	# --surface=N also isolates in the TEXTURED stage, which is where a batch
	# sampling the empty grey background of the wrong image has to be caught: at
	# full dress every batch carries something and the wrong one is only obvious
	# alone.
	if rank >= 3 and only_surface >= 0 and mesh_node != null and mesh_node.mesh != null:
		for i in mesh_node.mesh.get_surface_count():
			if i == only_surface:
				continue
			var hide := StandardMaterial3D.new()
			hide.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hide.albedo_color = Color(0.25, 0.25, 0.28, 0.10)
			mesh_node.set_surface_override_material(i, hide)

	var docked := PackedStringArray()
	if rank >= 4 and skel != null:
		# A carried mesh is skinned by the ITEM that carries it, so the piece is
		# reached through an items.pak record rather than by mesh name alone.
		# Twelve items name SHIELD_KITE.GRN and differ ONLY in that skin, so this
		# takes the first and prints which -- picking one silently would make the
		# viewer look like it knew something it does not.
		var ipak := Sacred.Pak.new(install.path_join("pak/items.pak"))
		var items := Sacred.Items.new(ipak) if ipak.is_open() else null
		for pair in [[ModelView.SOCKET_MAIN, "SWORD.GRN"], [ModelView.SOCKET_OFF, "SHIELD_KITE.GRN"]]:
			var socket: String = pair[0]
			var item: String = pair[1]
			var ie := models.index_of(item)
			if ie < 0:
				continue
			var rec := -1
			var skin := -1
			if items != null:
				var recs := items.records_naming(item)
				if not recs.is_empty():
					rec = recs[0]
					skin = items.texture_of(rec)
			var effect := items.material_fx_of(rec) if items != null else Vector2i.ZERO
			if view.attach_socket(models, ie, socket, skin, "", false, effect) != null:
				docked.append("%s@%s%s" % [item, socket,
					"" if rec < 0 else "(item %d skin %d)" % [rec, skin]])
	if anim_name != "":
		var ai := models.clip_index_of(anim_name)
		if ai >= 0 and view.play_clip(models, ai):
			view.seek_anim(0.35)

	_reframe(view, mesh_node, figure_yaw)
	# WHICH IMAGE LANDED ON WHICH BATCH, as data rather than as a judgement about
	# a 60-pixel render. material_groups() gives {mesh, material, triangles} and
	# texture_names() is the entry's own Texture-node order, so this is the exact
	# pairing _skin_material made, printed back.
	for i in view.surface_texture.size():
		var tris := 0
		if mesh_node != null and mesh_node.mesh != null:
			tris = mesh_node.mesh.surface_get_array_index_len(i) / 3
		print("  surface\t%d\tmaterial=%d\ttris=%d\ttexture=%s" % [
			i, view.surface_material[i], tris, view.surface_texture[i]])
	if skel != null:
		for c in skel.get_children():
			if not (c is BoneAttachment3D):
				continue
			var att2: BoneAttachment3D = c
			var bp := skel.get_bone_global_pose(att2.bone_idx)
			print("  dock\t%s\tbone=%s\tatt.origin=%s\tbone_pose.origin=%s\ttracking=%s" % [
				att2.name, skel.get_bone_name(att2.bone_idx), att2.transform.origin,
				bp.origin, att2.transform.origin.distance_to(bp.origin) < 0.01])
	print("figure\t%s\tstage=%s\tverts=%d\ttris=%d\tsurfaces=%d\ttextured=%d/%d\tbones=%d\troots=%d\tbinds=%d\tsockets=%s\trefused=%d" % [
		models.entry_name(idx), stage, view.vertex_count, view.triangle_count,
		view.surfaces, view.textured_surfaces, view.surfaces,
		view.bone_count, view.bone_roots, view.bind_count,
		",".join(docked) if not docked.is_empty() else "none", view.sockets_refused])
	await _maybe_screenshot()


## One line per bone, from its parent's rest origin to its own, in the skeleton's
## own space. Unshaded and depth-test-disabled so the rig reads as a diagram
## rather than as geometry competing with the body.
func _bone_lines(skel: Skeleton3D, bound: PackedInt32Array) -> MeshInstance3D:
	# Only the bones the skin binds. The rest are the Max scene's furniture --
	# omni lights, camera targets, the weapon sockets -- and they sit hundreds of
	# units away, so drawing them turns the diagram into four rays off the edge
	# of frame and shrinks the actual skeleton to nothing.
	var keep := {}
	for b in bound:
		keep[b] = true
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for b in skel.get_bone_count():
		if not keep.has(b):
			continue
		var p := skel.get_bone_parent(b)
		var here := skel.get_bone_global_rest(b).origin
		# Walk up to the nearest ancestor that is itself a deforming bone, so
		# skipping a helper does not break the chain into loose segments.
		while p >= 0 and not keep.has(p):
			p = skel.get_bone_parent(p)
		if p < 0:
			# A parentless bone gets a short vertical stub so a root is visible as
			# a mark rather than as nothing at all.
			im.surface_set_color(Color(1, 0.35, 0.2))
			im.surface_add_vertex(here)
			im.surface_add_vertex(here + Vector3(0, 0, 2))
			continue
		im.surface_set_color(Color(0.3, 1, 0.4))
		im.surface_add_vertex(skel.get_bone_global_rest(p).origin)
		im.surface_add_vertex(here)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.name = "BoneLines"
	mi.mesh = im
	return mi


## Re-aims the camera ModelView._frame() built, around the model's own vertical.
##
## _frame's CAM_DIR is fixed and lands GLADIATOR side-on, which is the worst
## angle for judging a skin: the chest, the belt and the face are all edge-on.
## This keeps _frame's distance -- its corner-fitting is what stops the model
## being a smudge -- and only swings the eye around, so --grn= and the parity
## dumps that depend on the canonical angle are untouched.
##
## The light is re-aimed with it and lifted, because a key fixed to the old
## direction backlights the model at any other angle.
func _reframe(view: Node3D, mesh_node: MeshInstance3D, yaw_deg: float) -> void:
	var cam: Camera3D = view.get_node_or_null("Camera")
	if cam == null or mesh_node == null or mesh_node.mesh == null:
		return
	var box: AABB = view.transform * mesh_node.mesh.get_aabb()
	var centre := box.get_center()
	var inv := view.transform.affine_inverse()
	var dist := (view.transform * cam.transform).origin.distance_to(centre)
	var dir := Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Vector3(0.35, 0.30, 1.0).normalized()
	cam.transform = inv * Transform3D(Basis(), centre + dir * dist).looking_at(centre, Vector3.UP)
	# _frame's ambient is tuned for a clay silhouette against a dark plate. A
	# SKIN needs to be read for colour and seam placement, not for outline, so
	# the fill comes up and goes neutral -- a blue-grey ambient tints every
	# judgement about a texture that is mostly browns.
	if cam.environment != null:
		cam.environment.ambient_light_color = Color(1, 1, 1)
		cam.environment.ambient_light_energy = 1.1
	var key: DirectionalLight3D = view.get_node_or_null("Key")
	if key != null:
		key.light_energy = 2.2
		key.transform = inv * Transform3D(Basis(), centre).looking_at(
			centre - dir + Vector3.UP * 0.35, Vector3.UP)


## RETAIL'S TASKBAR. Built from texture.pak at the coordinates recovered from
## cUI_Taskbar2 -- see view/hud.gd. Skipped under --nohud, which every capture
## runbook that md5s the world wants, because the bar covers the bottom 92 rows
## of a 768-row frame.
func _build_hud(tex_pak) -> void:
	if not _show_hud or tex_pak == null:
		return
	var _t := Time.get_ticks_msec() if _boot_phases else 0
	_hud = Hud.new(tex_pak)
	add_child(_hud)
	_hud.layout_changed.connect(_sync_overview_layout)
	_hud.mount_text(_install_ref)
	if _boot_phases: _boot_phase("hud-hud-mount", Time.get_ticks_msec() - _t)
	# Initial item reconciliation can finish before the HUD exists.
	_update_hud_portrait()
	_apply_player_settings(PlayerSettings.active)
	print("hud\tpieces=%d\tmissing=%s" % [_hud.drawn, _hud.missing])
	_inventory_panel = Sacred.InventoryPanel.new()
	add_child(_inventory_panel)
	_inventory_panel.configure(_install_ref, tex_pak)
	if _boot_phases: _boot_phase("hud-inventory", Time.get_ticks_msec() - _t)
	_inventory_panel.layer = 110
	_inventory_panel.weapon_slot_bounds = _hud.weapon_slot_bounds
	_inventory_panel.equip_requested.connect(_on_equip_requested)
	_inventory_panel.use_requested.connect(func(id: int) -> void:
		var definition := _session.items.instance(id).definition_id
		var problem := _session.use_inventory_item(id)
		_inventory_panel.show_error(problem)
		if problem.is_empty() and _session.native_items().book_reference(definition) != 0:
			_hero_panel.book._quest = -definition
			_on_hud_action("journal")
		_refresh_inventory()
		_hud_elapsed = 1.0)
	_inventory_panel.drop_requested.connect(_on_drop_requested)
	_inventory_panel.unequip_requested.connect(_on_unequip_requested)
	_inventory_panel.place_requested.connect(_on_inventory_place_requested)
	_inventory_panel.autosort_requested.connect(_on_inventory_autosort_requested)
	_inventory_panel.open_changed.connect(_on_inventory_open_changed)
	_hud.action_requested.connect(_on_hud_action)
	_hud.potion_requested.connect(_on_hud_potion)
	_hud.art_requested.connect(_cast_hud_art)
	_hero_panel = preload("res://view/hero_panel.gd").new()
	add_child(_hero_panel)
	_hero_panel.configure(_install_ref, tex_pak)
	if _boot_phases: _boot_phase("hud-hero", Time.get_ticks_msec() - _t)
	_hero_panel.closed.connect(_on_hero_panel_closed)
	_hero_panel.art_selected.connect(_on_hud_art_selected)
	_hero_panel.page_changed.connect(_refresh_open_panel)
	_hero_panel.attribute_requested.connect(func(index: int) -> void:
		var problem := _session.spend_attribute(index)
		if not problem.is_empty(): _show_world_refusal({"ok": false,"error": problem})
		_refresh_open_panel())
	_hero_panel.skill_requested.connect(func(id: int) -> void:
		var problem := _session.spend_skill(id)
		if not problem.is_empty(): _show_world_refusal({"ok": false,"error": problem})
		_refresh_open_panel())
	_hero_panel.learn_requested.connect(func(id: int) -> void:
		var problem := _session.learn_skill(id)
		if not problem.is_empty(): _show_world_refusal({"ok": false, "error": problem})
		_refresh_open_panel()
		_hud_elapsed = 1.0)
	if _boot_phases: _boot_phase("hud-before-map", Time.get_ticks_msec() - _t)
	_world_map = preload("res://view/world_map.gd").new()
	add_child(_world_map)
	_world_map.closed.connect(_on_hero_panel_closed)
	if _boot_phases: _boot_phase("hud-map-and-add", Time.get_ticks_msec() - _t)
	_enemy_health = preload("res://view/enemy_health.gd").new(_hud._tooltip._font.font, tex_pak)
	_hud.add_child(_enemy_health)
	_view._floor_view.configure_enemy_rings(tex_pak, PlayerView.NativeActorShadow.retail_to_port())
	if _boot_phases: _boot_phase("hud-panels-and-map", Time.get_ticks_msec() - _t)
	_quest_markers = preload("res://view/quest_markers.gd").new()
	_quest_markers.configure(tex_pak)
	_hud.add_child(_quest_markers)
	# FloorView connects first and prepares the actor poses for this draw.
	if not RenderingServer.frame_pre_draw.is_connected(_update_quest_markers):
		RenderingServer.frame_pre_draw.connect(_update_quest_markers)
	# M1: F11 toggles windowed fullscreen; the view is orthographic at a
	# fixed zoom, so a mode switch needs no re-layout.
	if _android:
		_android_actions = AndroidActionStrip.new()
		_android_actions.hide()
		_android_actions.configure(RetailChrome.new(_install_ref, tex_pak))
		_android_actions.action_requested.connect(_on_android_action)
		add_child(_android_actions)
		_sync_touch_geometry()



## Opens world/sectors.keyx once, for the sector-change path. Non-fatal: a run
## whose install lacks the file draws the world and says the environment is
## unavailable, matching every other reader here.
func _build_sector_env(install: String) -> void:
	var _ts := Time.get_ticks_msec()
	var s = Sacred.Sectors.new(install)
	if _boot_phases: _boot_phase("sector-env-open", Time.get_ticks_msec() - _ts)
	if not s.found:
		push_warning("sector-env: world/sectors.keyx unreadable -- no environment selected")
		return
	_sectors = s
	print("sector-env\tready\trecords=%d" % s.count)


## RETAIL'S sub_80DB27C, called once per frame from _process. Fires only on a
## CHANGE of the player's sector, which is retail's own condition -- entering a
## sector every frame would re-trigger the music on every frame.
##
## The cell -> sector conversion lives in Sectors.sector_of, where the
## truncate-towards-zero trap it avoids is gated by sectorenv_check rather than
## restated here.
##
## A sector whose music id is 0 INHERITS whatever is already playing -- 1892 of
## the 6050 sectors carry 0, and that is retail's own `if (env->music)` guard,
## not a decode failure. So `_sector_env` keeps the last non-zero selection and
## only the reported line shows the raw record.
func _update_sector_env(cell: Vector2) -> void:
	if _sectors == null:
		return
	var s: Vector2i = Sacred.Sectors.sector_of(cell)
	if s == _sector_now:
		return
	_sector_now = s
	if not _opening_rigs.is_empty() and s != _opening_rig_sector:
		_discard_opening_rigs()
	_weather_profile = _sectors.weather_profile(s)
	var env: Dictionary = _sectors.env_of(s.x, s.y)
	_climate = int(env.get("climate",-1))
	if env.is_empty():
		# Off the 6050-sector map. Reported rather than ignored: every in-world
		# sector is present exactly once, so a miss means the coordinate is bad.
		print("sector-env\t%d,%d\toff-map" % [s.x, s.y])
		return
	if int(env["music"]) != 0:
		var id := int(env["music"])
		if _sector_env.is_empty() and not _restored_on_boot:
			id = _initial_sector_track(id, int(env["climate"]))
		_sector_env = env
		if not _fight_music_active: _play_music(int(env["music"]))
	_run_sector_scripts(s)
	print("sector-env\t%d,%d\tmusic=%d\tclimate=%d\tregion=%d\tatmo2=%d\tplaying=%d" % [
		s.x, s.y, int(env["music"]), int(env["climate"]), int(env["region"]),
		int(env["atmo2"]), _music_now])


## LGP starts the sound owner in ambience mode2, not sector music mode3.
## These are the ordinary daytime climate arms of 84EADBA.
static func _initial_sector_track(music: int, climate: int) -> int:
	if music in [6504, 6508, 6509, 6518, 6701, 6704, 6706, 6707, 6715]:
		return music
	if music == 6551:
		return 6517 if climate == 32 else 6507
	match climate:
		16, 240: return 6500
		32: return 6501
		48, 64, 80: return 6503
		96: return 6502
		128: return 6511
	return music

func _update_world_sky(hero: ActorState) -> void:
	if _session == null or _view == null: return
	var sheltered: bool = hero.support_ref != 0 or _weather_profile.get("interior", false)
	var minute := _session.day_seconds / 60.0
	var night := 1.0 - clampf((minute - 200.0) / 120.0, 0.0, 1.0) \
		+ clampf((minute - 1220.0) / 120.0, 0.0, 1.0)
	_update_ambience(night >= 0.5)
	var strength := Vector3.ZERO if sheltered else Sacred.Sectors.weather_strength(_weather_profile, _session.weather_seconds)
	_view._floor_view.set_world_sky(0.0 if _weather_profile.get("interior", false) else night,
		strength, _session.weather_seconds)


func _update_ambience(night: bool) -> void:
	# 84EADBA selects region-specific loops by the sector score, then climate.
	var score := int(_sector_env.get("music", 0))
	var id := 0
	match score:
		6701: id = 6712
		6704, 6715: id = 6711
		6706, 6707: id = 6713
		_:
			match _climate:
				16, 240: id = 6512 if night else 6500
				32: id = 6513 if night else 6501
				48, 64, 80: id = 6515 if night else 6503
				96: id = 6514 if night else 6502
				128: id = 6516 if night else 6511
	if id == _ambience_id: return
	_ambience_id = id
	if _ambience_player != null: _ambience_player.stop()
	if id == 0: return
	var stream := Sacred.SoundNames.music_stream(id, _install_ref, true)
	if stream == null: return
	if _ambience_player == null:
		_ambience_player = AudioStreamPlayer.new()
		_ambience_player.bus = PlayerSettings.SFX_BUS
		_ambience_player.volume_db = -10.0
		add_child(_ambience_player)
	_ambience_player.stream = stream
	_ambience_player.play()

## A0: play the sector's music id through the recovered table. Retail's
## chain is getSndName -> cMSS::playMusic -> ".\MP3\<NAME>.ogg" lowercased
## by the fopen wrapper; here that is install/mp3/<stem>.ogg streamed with
## loop enabled. ATMO ids use the ambience bus volume, music ids the music
## volume -- both retail's own branch. Failures warn once and stay quiet.
func _play_music(id: int) -> void:
	if _script_music_control:
		return
	# A sector may name the climate loop itself instead of a score.
	if id in [6500,6501,6502,6503,6511,6512,6513,6514,6515,6516]:
		if _music_player != null: _music_player.stop()
		_music_now = 0
		return
	if id == _music_now and _music_player != null and _music_player.playing:
		return
	_play_music_id(id, true)


## World simulation owns native resident-sector hooks, independent of drawing.
func _run_sector_scripts(s: Vector2i) -> void:
	if _session == null:
		return
	var runtime: RefCounted = _session.dialogue_runtime
	var vec: Sacred.Vectoren
	var code: PackedByteArray
	if runtime != null:
		vec = runtime.table
		code = runtime.code
	else:
		if _sector_vec == null:
			var base := "bin/addon" if _campaign != "" else "bin"
			var dir := _install_ref.path_join(base).path_join(_start_class)
			_sector_vec = Sacred.Vectoren.new(dir)
			if _sector_vec.found:
				_sector_funkcode = FileAccess.get_file_as_bytes(
					Sacred.Pak.resolve(dir.path_join("funkcode.bin")))
		vec = _sector_vec
		code = _sector_funkcode
	var r := _session.enter_sector(s, vec, code, _world)
	if not r["ok"]:
		push_error(str(r["error"]))
		get_tree().quit(1)
		return
	if not r["entered"]: return
	var materialization_error := _session.materialize_source_actors(9)
	if materialization_error != "":
		push_error(materialization_error)
		get_tree().quit(1)
		return
	if not r["ran"]:
		return
	var phase := "Init+Enter" if r["first"] else "Enter"
	var placed: Array = r["placed"]
	for p in placed:
		var id := int(p.get("actor_id", 0))
		if id <= 0 or _registry.get_actor(id) == null:
			push_error("sector declaration lacks its session-materialized actor")
			get_tree().quit(1)
			return
	print("sector-script\tsector=%s\tphase=%s\tspawned=%d" % [s, phase, placed.size()])
	# The process draw pass admits these together with ambient spawns, once.
	if not placed.is_empty() and _scripted_models == null and _install_ref != "":
		_scripted_models = Sacred.Models.shared(_install_ref.path_join("pak/models.pak"))


## Read only the initial sector's declared bodies. Preparation never executes
## the hooks, reserves actor IDs, or mounts anything in the world.
func _prepare_opening_rigs() -> void:
	if _restored_on_boot or _scripted_models == null or _shadow_items == null:
		return
	var runtime: RefCounted = _session.dialogue_runtime
	if runtime == null or not runtime.table.found:
		return
	_opening_rig_sector = Sacred.Sectors.sector_of(_session.player_cell)
	var vm := ScriptVM.new()
	var prepared := 0
	for phase: String in ["Init", "Enter"]:
		var symbol := SectorScheduler.proc_name(_opening_rig_sector.x, _opening_rig_sector.y, phase)
		var proc: Dictionary = runtime.table.procedure(symbol)
		if proc.is_empty():
			continue
		for record: Dictionary in vm.decode(runtime.code, int(proc["offset"]), int(proc["length"])):
			if int(record["op"]) != ScriptVM.OP_CREATE_NPC:
				continue
			for arg: Array in record["args"]:
				if int(arg[0]) != 0x02:
					continue
				var type := int(arg[1])
				var model_name := _shadow_items.name_of(type)
				if not model_name.is_empty() and _scripted_models.index_of(model_name) >= 0:
					var rig := PlayerView.new(_scripted_models, model_name, _tex_pak_ref, _shadow_items.texture_of(type))
					if rig.node != null:
						if not _opening_rigs.has(type):
							_opening_rigs[type] = []
						_opening_rigs[type].append(rig)
						prepared += 1
						if prepared == OPENING_RIG_LIMIT:
							return
				break


func _discard_opening_rigs() -> void:
	for rigs: Array in _opening_rigs.values():
		for rig: PlayerView in rigs:
			rig.node.free()
	_opening_rigs.clear()


## Sector actor views consume the same authoritative authored controls as the
## opening cast; neither geometric matching nor a cell-fitted seek selects pose.
func _npc_rig_checkpoint(session: GameSession, actor: ActorState, body: int) -> bool:
	if not _sector_rig_exiting and Time.get_ticks_usec() >= _sector_rig_deadline:
		await _sector_rig_slice
	return not _sector_rig_exiting and _session == session \
		and _registry.get_actor(actor.id) == actor \
		and (actor.native_type if actor.native_type > 0 else actor.record_id) == body


func _spawn_sector_views(ids: Array[int], models: Sacred.Models,
		items: Sacred.Items, tex_pak: Sacred.Pak, staged := false) -> void:
	if _scripted_models == null:
		return
	var cull := (_startup_ready or _restored_on_boot) and _cam != null
	var visible_cells := _cam.visible_cells(ACTOR_VIEW_MARGIN) if cull else Rect2()
	var resolved: Array[Dictionary] = []
	for id: int in ids:
		var actor: ActorState = _registry.get_actor(id)
		if actor == null or id == _player_id or _scripted_views.has(id) \
				or not _session.ambient_actor_active(id):
			continue
		var corpse_bound := actor.native_type in NativeCorpseMetadata.BODY_TYPES
		if cull and not corpse_bound and not visible_cells.has_point(actor.cell):
			continue
		var type := actor.native_type if actor.native_type > 0 else actor.record_id
		var name := items.name_of(type)
		if name.is_empty() or models.index_of(name) < 0:
			continue
		resolved.append({"type": type, "name": name, "actor": id, "corpse_bound": corpse_bound})
	if resolved.is_empty():
		return
	# Gameplay spawns (sector entry, wandering into range) are spread over
	# frames: entering a sector used to build every creature rig in one frame
	# (10 rabbits ~750 ms, 4 novices ~1 s). Unbuilt actors are still simulated;
	# the per-frame call in _process picks the rest up. Cold restore mounts the
	# visible actors and every type whose corpse consumer needs a rendered body.
	var started := Time.get_ticks_usec()
	var built := 0
	var deferred := 0
	# Budget the opening mounts separately from mesh construction: even a
	# prepared rig still needs its live palette and render target on admission.
	var prepared_batch := _sector_now == _opening_rig_sector and not _opening_rigs.is_empty()
	for pick: Dictionary in resolved:
		if staged and _sector_rig_building and not pick["corpse_bound"]:
			deferred += 1
			continue
		if _startup_ready and built > 0 and not _scenario_requested and not pick["corpse_bound"] \
				and (prepared_batch or Time.get_ticks_usec() - started > RIG_SLICE_USEC):
			deferred += 1
			continue
		built += 1
		var type: int = pick["type"]
		var pv: PlayerView
		var pending := false
		var session := _session
		if _sector_now == _opening_rig_sector and _opening_rigs.has(type):
			var rigs := _opening_rigs[type]
			pv = rigs.pop_back()
			if rigs.is_empty():
				_opening_rigs.erase(type)
		else:
			pending = staged and not pick["corpse_bound"]
			pv = PlayerView.new(models, pick["name"], tex_pak, items.texture_of(type), Vector2i.ZERO, true, pending)
			if pending:
				_sector_rig_building = true
				var pending_actor := _registry.get_actor(int(pick["actor"]))
				await pv.finish_streamed_build(models, pick["name"], _npc_rig_checkpoint.bind(session, pending_actor, type))
				_sector_rig_building = false
				if _sector_rig_exiting or _session != session:
					if pv.node != null: pv.node.free()
					return
		if pv.node == null:
			continue
		add_child(pv.node)
		var actor := _registry.get_actor(int(pick["actor"]))
		if actor == null:
			pv.node.queue_free()
			continue
		var cell := actor.cell
		pv.update(cell)
		pv.configure_actor(type, items, _shadow_creatures)
		_attach_actor_hands(pv, actor, models, items)
		_update_native_actor(pv, actor.native_movement.world_position, pv.initial_shadow_heading,
			actor.support_ref, actor.support_layer)
		pv.node.set_meta(&"scripted_actor_id", actor.id)
		if _native_pistol_light_position.is_finite():
			pv.update_native_pistol_light(_native_pistol_light_position)
		_scripted_views[actor.id] = pv
		_session.observe_authored_listener(actor)
		_creature_views.append(pv)
		_creature_cells.append(cell)
		if actor.native_motion != null:
			_apply_npc_motion(pv, actor, true)
		if pending and not _scenario_requested:
			break # Remaining actors are rediscovered against the current frame and session.
	print("sector-views\tbuilt=%d\tdeferred=%d" % [built, deferred])


func _apply_npc_motion(view: PlayerView, actor: ActorState, initial: bool) -> void:
	var models := _session.native_models()
	if actor.native_death_consumed and actor.native_type not in NativeCorpseMetadata.BODY_TYPES:
		# Only the pose is shared here; extended death FX and retirement stay native-family scoped.
		if view.action == "corpse":
			return
		var clip := models.native_motion_entry(view.model_index, 173)
		var model := view.node as ModelView
		if clip >= 0 and model.play_clip(models, clip, "", true):
			view.action = "corpse"
			if initial: model.freeze_anim(model.anim_length)
		return
	if not view.apply_native_motion(models, actor.native_motion):
		push_error("NPC refused its authored native control state")

func _attach_actor_hands(view: PlayerView, actor: ActorState,
		models: Sacred.Models, items: Sacred.Items) -> void:
	var main := 0
	var off := 0
	for instance: ItemInstances.Instance in _session.items.all_instances():
		if instance.owner_id != actor.id or instance.location != ItemInstances.Location.EQUIPPED:
			continue
		if instance.slot == 13:
			main = instance.definition_id
		elif instance.slot == 12:
			off = instance.definition_id
	var entry := _session.quest_log.entry(_session.quest_log.handle_for_actor(actor.id))
	if main == 0:
		main = int(entry.get("main", 0))
	if off == 0:
		off = int(entry.get("off", 0))
	if main != 0:
		view.equip_item(models, items, main, 1)
	if off != 0:
		view.equip_item(models, items, off, 2)


## Registry identity already survived restore. Recreate its views without
## replaying sector/quest creation; transient startup rigs may represent a
## different saved actor under the same ID and must not be reused blindly.
func _restore_actor_views() -> void:
	for view: PlayerView in _scripted_views.values():
		var index := _creature_views.find(view)
		if index >= 0:
			_creature_views.remove_at(index)
			_creature_cells.remove_at(index)
		if is_instance_valid(view.node):
			view.node.queue_free()
	_scripted_views.clear()
	if _scripted_models == null:
		_scripted_models = Sacred.Models.shared(_install_ref.path_join("pak/models.pak"))
		if _scripted_models == null:
			push_error("restored actor views require mounted models")
			get_tree().quit(1)
			return
	_spawn_sector_views(_registry.ids(), _scripted_models, _shadow_items, _tex_pak_ref)


## shortcut: use committed combat targets until 84E06E8's full threat history
## and track transitions are ported. Hostile faction alone is not aggro.
func _update_fight_music(delta: float) -> void:
	if _script_music_control:
		return
	_fight_cooldown = maxf(0.0, _fight_cooldown - delta)
	var hero := _registry.get_actor(_player_id)
	var engaged := false
	if hero != null and hero.hp > 0:
		engaged = _session.is_hostile(hero.native_target_id)
		if not engaged:
			for aid: int in _registry.ids():
				var actor := _registry.get_actor(aid)
				if actor.native_target_id == _player_id and _session.is_hostile(aid):
					engaged = true
					break
	if _fight_music_active:
		if not engaged:
			_fight_music_active = false
			_play_music_id(JINGLE_FIGHT_OVER[randi() % JINGLE_FIGHT_OVER.size()],
				false, _play_sector_music)
	elif engaged and _fight_cooldown <= 0.0:
		_fight_music_active = true
		_fight_cooldown = 1.0
		_play_music_id(FIGHT_TRACKS[randi() % FIGHT_TRACKS.size()], true)


func _play_music_id(id: int, loop: bool, on_done: Callable = Callable()) -> void:
	var stream := Sacred.SoundNames.music_stream(id, _install_ref, loop)
	if stream == null:
		return
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.bus = PlayerSettings.MUSIC_BUS
		add_child(_music_player)
	if _music_player.finished.is_connected(_play_sector_music):
		_music_player.finished.disconnect(_play_sector_music)
	_music_player.volume_db = -10.0 if Sacred.SoundNames.is_atmo(id, _install_ref) else -6.0
	if on_done.is_valid():
		if not _music_player.finished.is_connected(on_done):
			_music_player.finished.connect(on_done, CONNECT_ONE_SHOT)
	_music_now = id
	_music_player.stream = stream
	_music_now = id
	_music_player.bus = PlayerSettings.MUSIC_BUS
	_music_player.volume_db = -6.0
	_music_player.play()


func _play_sector_music() -> void:
	if _sector_env.has("music"):
		_fight_cooldown = 1.0
		_play_music(int(_sector_env["music"]))


## The shipped .ptx template files (hero00..hero07), sorted.
func _list_ptx(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var resolved := InstallProfile.resolve_case(dir.get_base_dir(), dir.get_file(), true)
	if resolved.is_empty():
		return out
	var d := DirAccess.open(resolved)
	if d == null:
		return out
	for f in d.get_files():
		if f.to_lower().begins_with("hero") and f.get_extension().to_lower() in ["ptx", "pax"]:
			out.append(f)
	out.sort()
	return out


## Turns the hero to face where it is going.
##
## Reads resolved, held `facing`, not movement `heading`. Destination travel
## does not write heading; direct-held steering does. Neither intent proves
## that collision/contact actually moved the actor, so intent cannot drive
## body/shadow orientation.
##
## `ActorState.facing` is the sim's own held answer to "which way is this body
## turned", written from the delta it actually moved, seeded towards the viewer.
## No hold is needed here: the hold lives in the sim, where every actor gets it.
##
## Body and shadow share native actor orientation; no calibrated root-bone
## yaw is applied on top of the actual world-space facing.
func _face_player(p: ActorState) -> void:
	# The standing actor starts from item+87's native angle. Once simulation
	# changes facing, its held movement direction is authoritative. Magnitude
	# is simulation-owned; native float subtraction can differ at large cells.
	if p.facing != _player_shadow_last_facing:
		_player_shadow_heading = p.facing
		_player_shadow_last_facing = p.facing
	if _sim.interior != null:
		_update_native_actor(_player_view, p.native_movement.world_position, _player_shadow_heading,
			p.support_ref, p.support_layer, p.is_attached_rider())
		if not _hero_place_reported:
			_hero_place_reported = true
			var data := _sim.interior.cell_data(Vector2i(floori(p.cell.x), floori(p.cell.y)), _sim.interior.support_ref())
			var h := PlayerView.NativeActorShadow.support_height_native(p.native_movement.world_position, data, 0, 0.0)
			print("hero-place\tcell=%s\tsupport=%d\theight=%.1f"
				% [p.cell, _sim.interior.support_ref(), h])


## A class's HERO entry, joined through the authored item model name. Requiring
## uniqueness avoids assigning arbitrary mesh-sharing creature identities.
func _resolve_player_type() -> int:
	if _shadow_items == null or _shadow_creatures == null:
		return 0
	var found := 0
	for type_id in _shadow_creatures.ids():
		if _shadow_creatures.class_of(type_id) != 1 \
				or _shadow_items.name_of(type_id).to_upper() != _player_model.to_upper():
			continue
		if found != 0:
			push_error("player shadow: selected HERO model has ambiguous actor types")
			return 0
		found = type_id
	if found == 0:
		push_error("player shadow: selected HERO model has no creature type")
	return found


## Rider shadow disabled when attached; body uses authored support lookup.
func _update_native_actor(pv: PlayerView, raw: Vector2i, heading: Vector2,
		support_ref: int, support_layer: int, support_is_horse: bool = false) -> void:
	if pv.node != null and _view != null:
		_view.place_actor(pv.node, pv.actor_type, Movement.world_to_cell(raw), support_ref, support_layer)
	if _sim.interior == null:
		return
	var base_height := 0.0
	if support_ref != 0:
		var support := _shadow_statics.blob(support_ref) if _shadow_statics != null else PackedByteArray()
		if support.size() <= 51:
			push_error("actor shadow: unresolved support record %d" % support_ref)
			pv.disable_blob_shadow()
			return
		base_height = float(support[51]) * 28.0
	var data: PackedByteArray = _sim.interior.cell_data(Movement.native_cell(raw), support_ref)
	var height := PlayerView.NativeActorShadow.support_height_native(raw, data, 0, base_height)
	pv.update_native_actor(raw, heading, height, support_ref, support_is_horse,
		ACTOR_SHADOW_DETAIL, false, false)


## Render the committed controls; movement and bank selection never depend
## on a render-frame position comparison.
func _drive_hero_action(p: ActorState) -> void:
	if _cam != null:
		_cam.movement_active = p.movement_phase == 1 or p.movement_phase == 2
	if _anim_models != null and _animate_player and p.native_motion != null and not _scenario_visual_frozen:
		var pickup: ActorMotion = _session.pickup_motion if _session != null else null
		if not _player_view.apply_native_motion(_anim_models, pickup if pickup != null else p.native_motion):
			push_error("hero refused its authored native control state")
	if _session != null and not _player_view.update_native_recovery_glow(
			int(p.native_runtime["action96"]), float(p.native_runtime["action104"]),
			_session.ambient.clock_ms):
		push_error("hero recovery glow lacks its actual mounted model texture")
		get_tree().quit(1)


## Exports the hero's full scene tree to glTF (.glb) for Bevy.
## Uses Godot's built-in GLTFDocument — the same code path that powers
## the editor's glTF export. Captures all skinned meshes, materials,
## and textures in one standard-format file.
var _ex_v := 1
var _ex_t := 1
var _ex_n := 1
var _ex_surf := 0
## Texture-name prefix for the current export pass ("" for the hero,
## "_castN_" for a quest-cast rig) so a cast texture cannot overwrite the
## hero's tex_%d.png files.
var _ex_prefix := ""
## --export-sera runs from the FIRST _process frame, not _ready: the rig
## placement (PlayerView.update) and the drop shadow only exist after the
## first tick, and the meta sidecar must carry the placed values.
var _export_pending := false
var _export_frame := 0

func _export_hero_obj(out_path: String) -> void:
	_ex_v = 1
	_ex_t = 1
	_ex_n = 1
	_ex_surf = 0
	var mv := _player_view.node
	if mv == null:
		printerr("export: hero node null")
		get_tree().quit(1)
		return
	var f := FileAccess.open(out_path + ".obj", FileAccess.WRITE)
	var m := FileAccess.open(out_path + ".mtl", FileAccess.WRITE)
	if f == null or m == null:
		printerr("export: cannot open output")
		get_tree().quit(1)
		return
	m.store_line("# Seraphim materials\n")
	(mv as ModelView).prepare_render()
	_export_mesh_children(mv, f, m, out_path)
	f.close()
	m.close()
	_write_rig_meta(out_path, _player_view)
	print("export\thero done surfaces=%d verts=%d" % [_ex_surf, _ex_v])
	# The QUEST CAST rigs beside her (the novizin), same world-space pose the
	# live run drew -- each with its own counters and a tex-name prefix so the
	# texture files cannot collide with the hero's.
	for i in _creature_views.size():
		var cast_view: PlayerView = _creature_views[i]
		if cast_view.node == null:
			continue
		_ex_v = 1
		_ex_t = 1
		_ex_n = 1
		_ex_surf = 0
		_ex_prefix = "_cast%d_" % i
		var cf := FileAccess.open(out_path + "_cast%d.obj" % i, FileAccess.WRITE)
		var cm := FileAccess.open(out_path + "_cast%d.mtl" % i, FileAccess.WRITE)
		if cf == null or cm == null:
			printerr("export: cannot open cast output %d" % i)
			continue
		cm.store_line("# Cast material %d\n" % i)
		(cast_view.node as ModelView).prepare_render()
		_export_mesh_children(cast_view.node, cf, cm, out_path + "_cast%d" % i)
		cf.close()
		cm.close()
		_write_rig_meta(out_path + "_cast%d" % i, cast_view)
		print("export\tcast%d done surfaces=%d verts=%d" % [i, _ex_surf, _ex_v])
	_ex_prefix = ""
	get_tree().quit(0)

## Placement metadata. Native actor node transforms are affine, not a rotation
## plus uniform scale. OBJ vertices already contain this transform; the full
## row-major basis preserves it for diagnostic consumers without TRS loss.
func _write_rig_meta(out_path: String, pv: PlayerView) -> void:
	var mf := FileAccess.open(out_path + ".meta", FileAccess.WRITE)
	if mf == null or pv._placement == null:
		printerr("export: cannot write rig meta for %s" % out_path)
		return
	mf.store_line("scale=%f" % pv._placement.rig_scale)
	mf.store_line("yaw=%f" % pv._placement.yaw)
	mf.store_line("offset=%f,%f,%f" % [pv._placement.local_offset.x,
		pv._placement.local_offset.y, pv._placement.local_offset.z])
	var node: Node3D = pv.node
	var xf: Transform3D = node.global_transform
	var q: Quaternion = xf.basis.orthonormalized().get_rotation_quaternion().normalized()
	mf.store_line("node_origin=%f,%f,%f" % [xf.origin.x, xf.origin.y, xf.origin.z])
	mf.store_line("node_quat=%f,%f,%f,%f" % [q.w, q.x, q.y, q.z])
	mf.store_line("node_basis_rows=%f,%f,%f,%f,%f,%f,%f,%f,%f" % [
		xf.basis.x.x, xf.basis.y.x, xf.basis.z.x,
		xf.basis.x.y, xf.basis.y.y, xf.basis.z.y,
		xf.basis.x.z, xf.basis.y.z, xf.basis.z.z])
	mf.close()


func _export_mesh_children(node: Node, f: FileAccess, m: FileAccess, out_path: String) -> void:
	for child in node.get_children():
		# These are compositor packets, not model geometry: their vertices are
		# procedural shader inputs and deliberately have no normals/tri indices.
		if child is ModelView.ActorBlobShadow:
			continue
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.mesh == null:
				continue
			for s in mi.mesh.get_surface_count():
				var arrays: Array = mi.mesh.surface_get_arrays(s)
				if arrays.is_empty():
					continue
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				# CPU skinning: reproduce exactly what the GPU does for a skinned
				# surface — sum w * (bone_global_pose * bind_pose) * v — so the
				# exported OBJ carries the posed world-space vertices.
				var xf: Transform3D = mi.global_transform
				var skel: Skeleton3D = null
				if mi.skin != null and mi.skin.get_bind_count() > 0 and mi.skeleton != null:
					skel = mi.get_node_or_null(mi.skeleton) as Skeleton3D
				if skel != null:
					var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
					var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
					if bones.size() >= verts.size() * 4:
						var palette: Array[Transform3D] = []
						for bind in mi.skin.get_bind_count():
							var bone := mi.skin.get_bind_bone(bind)
							var pose: Transform3D = skel.get_meta(&"affine_global_poses")[bone] \
								if skel.has_meta(&"affine_global_poses") else skel.get_bone_global_pose(bone)
							palette.append(pose * mi.skin.get_bind_pose(bind))
						var posed_v := PackedVector3Array()
						posed_v.resize(verts.size())
						var posed_n := PackedVector3Array()
						posed_n.resize(norms.size())
						for vi in verts.size():
							var p := Vector3.ZERO
							var nn := Vector3.ZERO
							for k in 4:
								var w: float = weights[vi * 4 + k]
								if w > 0.0:
									var ki: int = bones[vi * 4 + k]
									var bp: Transform3D = palette[ki]
									p += (bp * verts[vi]) * w
									nn += (bp.basis * norms[vi]) * w
							posed_v[vi] = p
							posed_n[vi] = nn.normalized()
						verts = posed_v
						norms = posed_n
					xf = skel.global_transform
				var gname := "surf_%d" % _ex_surf
				var mat: Material = mi.get_surface_override_material(s)
				if mat == null:
					mat = mi.mesh.surface_get_material(s)
				if mat == null:
					mat = mi.material_override
				var texture: Texture2D
				if mat is StandardMaterial3D:
					texture = mat.albedo_texture
				elif mat is ShaderMaterial and mat.shader == PlayerView.NativeObjectShader:
					texture = mat.get_shader_parameter(&"skin")
				if texture != null:
					var img := texture.get_image()
					if img != null:
						img.save_png(out_path.get_base_dir() + "/tex_%s%d.png" % [_ex_prefix, _ex_surf])
						gname = "tex_%s%d" % [_ex_prefix, _ex_surf]
				m.store_line("newmtl %s\nKa 0.5 0.5 0.5\nKd 0.8 0.8 0.8\nillum 2\n" % gname)
				f.store_line("g %s" % gname)
				f.store_line("usemtl %s" % gname)
				for v in verts:
					var wp: Vector3 = xf * v
					f.store_line("v %f %f %f" % [wp.x, wp.y, wp.z])
				var normal_transform := xf.basis.inverse().transposed()
				for n in norms:
					var wn: Vector3 = (normal_transform * n).normalized()
					f.store_line("vn %f %f %f" % [wn.x, wn.y, wn.z])
				for uv in uvs:
					f.store_line("vt %f %f" % [uv.x, uv.y])
				for i in range(0, indices.size(), 3):
					f.store_line("f %d/%d/%d %d/%d/%d %d/%d/%d" % [
						indices[i] + _ex_v, indices[i] + _ex_t, indices[i] + _ex_n,
						indices[i+1] + _ex_v, indices[i+1] + _ex_t, indices[i+1] + _ex_n,
						indices[i+2] + _ex_v, indices[i+2] + _ex_t, indices[i+2] + _ex_n])
				_ex_v += verts.size()
				_ex_t += uvs.size()
				_ex_n += norms.size()
				_ex_surf += 1
		_export_mesh_children(child, f, m, out_path)


## Native corpse FX use retained raw cWorldPosition integers and the actual
## composed source pose, not the camera pick plane or a neighboring open cell.
func _native_corpse_floor(actor: ActorState, delta: Vector3, mode: String) -> Dictionary:
	if actor == null or _world == null or _sim == null or _sim.interior == null \
			or not actor.native_movement.positioned or not delta.is_finite():
		return {"error": "native corpse floor requires its actual registered actor/world/support"}
	var raw := actor.native_movement.world_position
	var height := _native_corpse_height(raw, actor.support_ref)
	if not is_finite(height):
		return {"error": "native corpse actor height132 is unavailable"}
	var native_xy := PlayerView.NativeActorShadow.lattice_to_native(Vector2(raw))
	var position := Vector3(native_xy.x, native_xy.y, height)
	var layer := actor.support_layer
	var support := actor.support_ref
	if mode == "world_floor0":
		position += delta
		var converted := PlayerView.NativeActorShadow.native_to_lattice(position)
		if not converted.is_finite():
			return {"error": "native80D79D6 conversion is nonfinite"}
		raw = Vector2i(int(converted.x), int(converted.y))
		layer = 0
		support = 0
		var cell := Movement.native_cell(raw)
		var sector_id := _world.native_id_at(cell.x / Sacred.SECT, cell.y / Sacred.SECT)
		if sector_id == 0:
			return {"ok": true, "admitted": false, "raw_position": raw,
				"position": position, "height": height, "layer": layer, "support_ref": support}
		height = _native_corpse_height(raw, 0)
		if not is_finite(height):
			return {"error": "native80EDE18 admitted base floor data is unavailable"}
	elif mode == "pose_world":
		position += delta
	elif mode != "actor_origin":
		return {"error": "native corpse floor mode is not an admitted source operation"}
	var out := {"ok": true, "admitted": true, "raw_position": raw,
		"position": position, "height": height, "layer": layer, "support_ref": support}
	if mode != "actor_origin":
		var tint: Dictionary = _view.native_corpse_diffuse(raw) if _view != null \
			else {"error": "native corpse source environment is not mounted"}
		if tint.has("error"):
			return tint
		out["diffuse"] = int(tint["diffuse"])
	return out


func _native_corpse_height(raw: Vector2i, support_ref: int) -> float:
	if _sim == null or _sim.interior == null:
		return NAN
	var base := 0.0
	if support_ref != 0:
		var support := _shadow_statics.blob(support_ref) if _shadow_statics != null else PackedByteArray()
		if support.size() <= 51:
			return NAN
		base = float(support[51]) * 28.0
	var cell := Movement.native_cell(raw)
	var data: PackedByteArray = _sim.interior.cell_data(cell, support_ref)
	return PlayerView.NativeActorShadow.support_height_native(raw, data, 0, base)


func _native_corpse_to_port(point: Vector3) -> Vector3:
	return PlayerView.NativeActorShadow.model_to_port() * point

var _ritual_view := preload("res://view/native_ritual_view.gd").new()



func _sync_positioned_fx() -> String:
	var problem := _teleport_view.sync(_view, _registry, _tex_pak_ref,
		_native_corpse_height, _native_corpse_to_port)
	if not problem.is_empty(): return problem
	var flights: Array = _session.native_source_context.get(GameSession.PositionedMeteor.FLIGHTS, [])
	var models := _session.native_models() if not flights.is_empty() else null
	return _meteor_view.sync(_view, flights, models, _tex_pak_ref,
		_native_corpse_height, _native_corpse_to_port)


func _native_corpse_source_screen(raw: Vector2i) -> Vector2:
	return Vector2(PlayerView.NativeActorShadow.LATTICE_X.x * raw.x \
			+ PlayerView.NativeActorShadow.LATTICE_Y.x * raw.y,
		PlayerView.NativeActorShadow.LATTICE_X.y * raw.x \
			+ PlayerView.NativeActorShadow.LATTICE_Y.y * raw.y)


func _mount_native_fx_audio(clock: float) -> String:
	_native_corpse_audio = NativeCorpseAudio.new()
	add_child(_native_corpse_audio)
	var audio: Dictionary = _native_corpse_audio.configure(
		Sacred.Pak.new(_install_ref.path_join("pak/sound.pak")), _retail_settings,
		_native_corpse_listener, _native_corpse_emitter, clock)
	if audio.has("error"): return str(audio["error"])
	if not _session.meteor_fall.is_connected(_on_meteor_fall):
		_session.meteor_fall.connect(_on_meteor_fall)
	if not _session.ritual_barrier_sound.is_connected(_on_ritual_barrier_sound):
		_session.ritual_barrier_sound.connect(_on_ritual_barrier_sound)
	return ""


func _mount_native_corpse_consumers() -> String:
	if _session == null or _view == null or _cam == null or _sectors == null:
		return ""
	if _native_corpse_bound_session == _session:
		return ""
	if _native_corpse_fx_view != null:
		_native_corpse_fx_view.dispose()
		_native_corpse_fx_view = null
	_native_corpse_fx = null
	if is_instance_valid(_native_corpse_audio):
		_native_corpse_audio.dispose()
		_native_corpse_audio.queue_free()
	_native_corpse_bindings.clear()
	if _session.start_class != "type_npc_seraphim" or not _campaign.is_empty():
		var refused := _mount_native_fx_audio(float(_session.ambient.clock_ms) * 0.001)
		if not refused.is_empty(): return refused
		_native_corpse_bound_session = _session
		_sync_native_gunfire()
		_native_corpse_last_tick = _sim.tick
		return ""
	var context := _session.native_source_context
	if not context.has(NativeCorpseEnvironment.CONTEXT_KEY):
		if _restored_on_boot:
			return "saved ordinary corpse continuation lacks its source environment owner"
		var environment: Dictionary = NativeCorpseEnvironment.new_game(_install_ref)
		if environment.has("error"):
			return str(environment["error"])
		context[NativeCorpseEnvironment.CONTEXT_KEY] = environment["state"]
	var problem := _bind_native_corpse_environment()
	if problem != "":
		return problem
	var clock := float(_session.ambient.clock_ms) * 0.001
	problem = _mount_native_fx_audio(clock)
	if not problem.is_empty(): return problem
	_native_corpse_fx_view = NativeCorpseFxView.new()
	var view_ready: Dictionary = _native_corpse_fx_view.configure(_tex_pak_ref,
		Callable(_native_corpse_audio, "play"))
	if view_ready.has("error"):
		return str(view_ready["error"])
	view_ready = _native_corpse_fx_view.bind(
		Callable(_view, "register_native_corpse_fx"), Callable(_view, "remove_native_corpse_fx"),
		_native_corpse_to_port, PlayerView.NativeActorShadow.CAMERA.inverse(),
		Callable(_view, "native_corpse_fx_target"))
	if view_ready.has("error"):
		return str(view_ready["error"])
	_native_corpse_fx = NativeCorpseFxOwner.new()
	var owner := "native-corpse:" + _session.start_class + ":" \
		+ str(_session.content_identity().get("sha256", ""))
	var configured: Dictionary = _native_corpse_fx.configure(owner, float(_session.ambient.clock_ms) * 0.001,
		Callable(_session.ambient, "draw"), _native_corpse_floor, _native_corpse_metadata,
		Callable(_native_corpse_fx_view, "accept"), _native_corpse_create,
		_native_corpse_preflight, Callable(_view, "native_corpse_diffuse"))
	if configured.has("error"):
		return str(configured["error"])
	problem = _session.bind_native_corpse_fx(_native_corpse_fx, _consume_native_corpse_effect)
	if problem != "":
		return problem
	_native_corpse_bound_session = _session
	_native_corpse_last_tick = _sim.tick
	for id: int in _registry.ids():
		var actor := _registry.get_actor(id)
		if actor.native_type in NativeCorpseMetadata.BODY_TYPES and _session.ambient_actor_active(id):
			var bound := _bind_native_corpse_body(actor)
			if bound.has("error"):
				return str(bound["error"])
	return ""


func _bind_native_corpse_environment() -> String:
	if _session == null or _cam == null or _sectors == null or _view == null:
		return "native corpse environment requires actual session/camera/sector owners"
	var source_sector := Sacred.Sectors.sector_of(_focus_cell())
	var origin := Vector2i(int(_cam.position.x), int(-_cam.position.y))
	var state: Dictionary = _session.native_source_context[NativeCorpseEnvironment.CONTEXT_KEY]
	var indoor: bool = _weather_profile.get("interior", false) if source_sector == _sector_now \
		else _sectors.native_environment_metadata(source_sector).get("interior40252", false)
	if indoor or int(state["transparency77188"]) > 0:
		var floor_view := _view._floor_view
		var frame := floor_view._rendered
		if DisplayServer.get_name() == "headless": frame = floor_view._displayed
		if frame != null:
			var lights: Array = []
			for span in frame.light_spans:
				if span.get("admitted", true): lights.append(span["light"])
			var hero := _registry.get_actor(_player_id)
			if hero != null and _player_view != null and is_instance_valid(_player_view.node):
				for box in _view.actor_pick_boxes():
					if box.model_id != _player_view.node.get_instance_id(): continue
					var point := _native_corpse_source_screen(hero.native_movement.world_position)
					lights.append({"x": int(point.x), "y": int(point.y),
						"radius": _session.hero_light_radius(indoor, state["transparency77188"])})
					break
			var captured := NativeCorpseEnvironment.commit_light_frame(state, origin, lights)
			if captured.has("error"): return str(captured["error"])
			state = captured["state"]
			_session.native_source_context[NativeCorpseEnvironment.CONTEXT_KEY] = state
	var profile: Dictionary = NativeCorpseEnvironment.profile(
		state,
		_sectors, source_sector, origin)
	if profile.has("error"):
		return str(profile["error"])
	if not ActorState._source_data_only(profile["profile"]):
		return "native FX environment profile is not data-only"
	var configured: Dictionary = _view.configure_native_corpse_environment(
		profile["profile"], _native_corpse_source_screen)
	return str(configured["error"]) if configured.has("error") else ""


func _bind_native_corpse_body(actor: ActorState) -> Dictionary:
	var view: PlayerView = _player_view if actor.id == _player_id else _scripted_views.get(actor.id)
	if view == null and actor.id != _player_id:
		# A sector Enter can publish a body before this frame's budgeted rig pass.
		_spawn_sector_views([actor.id], _scripted_models, _shadow_items, _tex_pak_ref)
		view = _scripted_views.get(actor.id)
	if view == null or not is_instance_valid(view.node) or not view.node is ModelView:
		return {"error": "native corpse effect requires its actual mounted rendered body%d" % actor.id}
	var model: ModelView = view.node
	var identity := Vector2i(actor.native_reference, actor.native_corpse.generation)
	if _native_corpse_bindings.get(actor.id) == identity \
			and _native_corpse_bindings.get(-actor.id) == model.get_instance_id():
		return {"ok": true}
	var bound: Dictionary = _native_corpse_fx.bind(actor.id, actor.native_reference, actor.native_type,
		Callable(model, "native_corpse_pose"), Callable(model, "native_corpse_surface"),
		Callable(model, "native_corpse_part"), actor)
	if bound.has("error"):
		return bound
	_native_corpse_bindings[actor.id] = identity
	_native_corpse_bindings[-actor.id] = model.get_instance_id()
	return {"ok": true}


func _native_corpse_metadata(actor: ActorState) -> Dictionary:
	return NativeCorpseMetadata.context(_session, actor)


func _native_corpse_preflight(effect: Dictionary) -> Dictionary:
	var ready: Dictionary = _native_corpse_audio.preflight(effect)
	if ready.has("error"):
		return ready
	return _native_corpse_fx_view.preflight(effect)


func _native_corpse_create(actor: ActorState, type: int, raw: Vector2i,
		layer: int, support: int) -> Dictionary:
	var admitted: Dictionary = NativeObjectPopulation.admit_producer(
		_session.native_source_context, "corpse_fx", type, _session._native_items)
	if admitted.has("error"):
		return admitted
	var cell := Movement.native_cell(raw)
	var sector_id := _world.native_id_at(cell.x / Sacred.SECT, cell.y / Sacred.SECT)
	if sector_id == 0:
		return {"error": "native corpse effect factory has no admitted actual sector"}
	var reference := _session.native_next_reference
	var placement: Dictionary = NativeObjectPopulation.corpse_fx_row(
		type, raw, layer, support, reference, sector_id, _session._native_items)
	if placement.has("error"):
		return placement
	var row: Dictionary = placement["row"]
	_session._allocate_native_reference()
	var birth: Dictionary = NativeObjectPopulation.record_birth(_session.native_source_context,
		row, "corpse_fx", {"scope": "native-corpse:%d:%d" % [actor.native_reference, actor.native_corpse.generation],
			"offset": type, "executed": true}, _session._native_items)
	if birth.has("error"):
		return birth
	return {"ok": true, "reference": reference}


func _consume_native_corpse_effect(actor: ActorState, operation: String, operand: Variant) -> Dictionary:
	var problem := _bind_native_corpse_environment()
	if problem != "":
		return {"error": problem}
	var bound := _bind_native_corpse_body(actor)
	if bound.has("error"):
		return bound
	var view: PlayerView = _player_view if actor.id == _player_id else _scripted_views[actor.id]
	if not view.apply_native_motion(_session.native_models(), actor.native_motion):
		return {"error": "native corpse effect cannot sample its actual actor control"}
	_update_native_actor(view, actor.native_movement.world_position, actor.facing, actor.support_ref, actor.support_layer)
	var advanced: Dictionary = _native_corpse_fx.update(float(_session.ambient.clock_ms) * 0.001)
	if advanced.has("error"):
		return advanced
	return _native_corpse_fx.consume(actor, operation, operand)


func _native_corpse_emitter(reference: int) -> Dictionary:
	var context := _session.native_source_context
	for shot: Dictionary in context.get(GameSession.NativePistolGround.FX, []):
		if shot.effect_reference == reference:
			return {"ok": true, "present": true, "reference": reference, "raw_position": shot.raw_position}
	for drop: Dictionary in context.get(GameSession.PositionedMeteor.FLIGHTS, []):
		if drop["id"] == reference:
			return {"ok": true, "present": true, "reference": reference, "raw_position": drop["point"]}
	var barriers: Dictionary = context.get("script_ritual_barriers", {})
	for label: String in barriers:
		var barrier: Dictionary = barriers[label]
		if barrier["ref"] == reference:
			return {"ok": true, "present": true, "reference": reference, "raw_position": barrier["raw"]}
	for row: Dictionary in context.get(NativeObjectPopulation.ROWS_KEY, []):
		if int(row["source_reference"]) == reference:
			return {"ok": true, "present": true, "reference": reference, "raw_position": row["position"]}
	return {"ok": true, "present": false, "reference": reference}



func _on_meteor_fall(reference: int, sample: int, gain: float, raw: Vector2i) -> void:
	if not is_instance_valid(_native_corpse_audio): return
	var result: Dictionary = _native_corpse_audio.play({"type": 823, "effect_reference": reference, "raw_position": raw},
		{"sound": sample, "volume": gain, "parameter": 0.5})
	if result.has("error"): push_warning(str(result["error"]))


func _on_ritual_barrier_sound(reference: int, raw: Vector2i) -> void:
	if not is_instance_valid(_native_corpse_audio): return
	var result: Dictionary = _native_corpse_audio.play({"type": 854, "effect_reference": reference, "raw_position": raw},
		{"sound": 2029, "volume": 0.5, "parameter": 0.5})
	if result.has("error"): push_warning(str(result["error"]))


func _native_corpse_listener() -> Dictionary:
	if _cam == null:
		return {"error": "native FX audio requires the actual current camera"}
	var cell := IsoCamera.world_to_cell(Vector2(_cam.position.x, _cam.position.y))
	return {"ok": true, "camera_raw": Movement.cell_to_world(cell),
		"source_zoom": _cam.zoom_scale(), "camera": _cam}


## One native calendar transition per actual source update. FX/audio advance at
## the session's retained clock, never a render-only wall-clock callback.
func _advance_native_corpse_consumers(elapsed: float = -1.0) -> String:
	if _native_corpse_bound_session != _session:
		return ""
	if elapsed < 0.0 and _sim != null:
		elapsed = _sim.last_elapsed
	if _session.campaign == "underworld" and is_instance_valid(_native_corpse_audio):
		var gate: Dictionary = _session.native_source_context.get("script_ritual_barriers", {}).get(QuestCast.RITUAL_GATE, {})
		var loop: Dictionary = _native_corpse_audio.sync_hellgate(gate)
		if loop.has("error"): return str(loop["error"])
	if _native_corpse_fx == null:
		if is_instance_valid(_native_corpse_audio):
			var positioned_audio: Dictionary = _native_corpse_audio.update(float(_session.ambient.clock_ms) * 0.001)
			return str(positioned_audio.get("error", ""))
		return ""
	if _native_corpse_last_tick == _sim.tick:
		return ""
	_native_corpse_last_tick = _sim.tick
	var context := _session.native_source_context
	if context.has(NativeCorpseEnvironment.CONTEXT_KEY):
		var environment: Dictionary = NativeCorpseEnvironment.advance(
			context[NativeCorpseEnvironment.CONTEXT_KEY], elapsed)
		if environment.has("error"):
			return str(environment["error"])
		context[NativeCorpseEnvironment.CONTEXT_KEY] = environment["state"]
	var problem := _bind_native_corpse_environment()
	if problem != "":
		return problem
	for id: int in _registry.ids():
		var actor := _registry.get_actor(id)
		if actor.native_type in NativeCorpseMetadata.BODY_TYPES and _session.ambient_actor_active(id):
			var bound := _bind_native_corpse_body(actor)
			if bound.has("error"):
				return str(bound["error"])
	var clock := float(_session.ambient.clock_ms) * 0.001
	var advanced: Dictionary = _native_corpse_fx.update(clock)
	if advanced.has("error"):
		return str(advanced["error"])
	return _reconcile_native_corpse_presence()


func _reconcile_native_corpse_presence() -> String:
	var active := {}
	for effect: Dictionary in _native_corpse_fx.effects():
		var reference := int(effect["effect_reference"])
		active[reference] = effect
	for delivery: Dictionary in _native_corpse_fx.pending_deliveries().values():
		var effect: Dictionary = delivery["effect"]
		active[int(effect["effect_reference"])] = effect
	var context := _session.native_source_context
	if not context.has(NativeObjectPopulation.ROWS_KEY):
		return ""
	var references: Array[int] = []
	for row: Dictionary in context[NativeObjectPopulation.ROWS_KEY]:
		if row["producer"] != "corpse_fx":
			continue
		var reference := int(row["source_reference"])
		if not active.has(reference):
			references.append(reference)
		elif int(active[reference]["type"]) == 908:
			# Source linked908 copies the actual owner's registered position.
			row["position"] = active[reference]["raw_position"]
			row["layer"] = int(active[reference]["layer"])
			var cell := Movement.native_cell(row["position"])
			var sector_id := _world.native_id_at(cell.x / Sacred.SECT, cell.y / Sacred.SECT)
			if sector_id == 0:
				return "native attached fountain lost its actual registered sector"
			row["sector_id"] = sector_id
	for reference: int in references:
		var retired: Dictionary = NativeObjectPopulation.retire(context, reference)
		if retired.has("error"):
			return str(retired["error"])
	return ""

func _apply_player_settings(_values: Dictionary) -> void:
	if PlayerSettings.active.is_empty():
		return
	if is_instance_valid(_main_menu):
		_main_menu.set_menu_art(int(PlayerSettings.active["menu_art"]))
	if _retail_settings != null:
		PlayerSettings.apply_retail(_retail_settings)
	get_viewport().msaa_3d = Viewport.MSAA_4X if PlayerSettings.active["antialiasing"] else Viewport.MSAA_DISABLED
	if not get_viewport().size_changed.is_connected(_layout_scaled_presentations):
		get_viewport().size_changed.connect(_layout_scaled_presentations)
	_layout_scaled_presentations()
	if _hud != null:
		_hud.set_weapon_damage_visible(bool(PlayerSettings.active["taskbar_icons"]))
		_hud.set_compact_hud(bool(PlayerSettings.active["compact_hud"]))
	if _debug_overlay != null:
		_debug_overlay.preferences(bool(PlayerSettings.active["diagnostics"]), bool(PlayerSettings.active["compact_hud"]))
	if _session != null:
		_session.pickup_animation_enabled = bool(PlayerSettings.active.get("pickup_animation", true))
		_session.ambient.detail_level = int(PlayerSettings.active["detail"])
		_session.native_source_context["blood_enabled"] = bool(PlayerSettings.active["blood"])
	if _native_corpse_audio != null and _retail_settings != null:
		var audio: Dictionary = _native_corpse_audio.update_preferences(_retail_settings)
		if audio.has("error"):
			_show_world_refusal({"ok": false, "error": audio["error"]})
	if _hud != null and _session != null:
		if _area_map == null:
			_area_map = preload("res://view/exploration_map.gd").new()
			_area_map.position = Vector2(preload("res://view/exploration_map.gd").RECT.position)
			# SDL keydown TAB opens; keyup closes (80551F8). No toggle.
			_area_map.visible = false
			_hud.get_node("Taskbar").add_child(_area_map)
		_area_map.configure(_world, _session, _tex_pak_ref)
		_area_map.preferences(bool(PlayerSettings.active["explore"]), float(PlayerSettings.active["map_opacity"]))
		_sync_overview_layout()


func _native_pose_anchor(actor: ActorState, bone: String) -> Vector3:
	var view: PlayerView = _player_view if actor.id == _player_id else _scripted_views.get(actor.id)
	if view == null: return Vector3.INF
	var parked_speed := _session._native_balance.f32(1792) if bone == "start_bone" \
		and actor.native_motion == null and _session._ambient_class_of(actor.native_type) == 4 else 0.0
	return view.native_projectile_anchor(_session.native_models(), actor, bone,
		_native_corpse_height(actor.native_movement.world_position, actor.support_ref), parked_speed)

func _native_muzzle_anchor(actor: ActorState, weapon: int) -> Dictionary:
	if actor.id != _player_id or _player_view == null or not is_instance_valid(_native_corpse_audio):
		return {"error": "pistol ground fire requires the actual player rig and FX owners"}
	var ready: Dictionary = _native_corpse_audio.preflight({"type": GameSession.NativePistolGround.EFFECT})
	if ready.has("error"):
		return ready
	return _player_view.native_muzzle_anchor(_session.native_models(), actor, _session.native_items(),
		weapon, _native_corpse_height(actor.native_movement.world_position, actor.support_ref))


func _on_pistol_gunfire_started(shot: Dictionary, volume: float) -> void:
	var result: Dictionary = _native_corpse_audio.play(shot, {"sound": 2127, "volume": volume, "parameter": 0.5})
	if result.has("error"): push_warning(str(result["error"]))


func _sync_native_gunfire() -> void:
	var shots: Array = _session.native_source_context.get(GameSession.NativePistolGround.FX, [])
	if shots.is_empty() and _native_gunfire_view._live.is_empty():
		return
	var refused := _native_gunfire_view.sync(_view, shots, _tex_pak_ref, _native_corpse_to_port)
	if not refused.is_empty():
		push_error(refused)
		return
	var point := Vector3.INF
	# Only the qualified single 1172 slot is reconstructed, not native eviction.
	if shots.size() == 1 and _native_gunfire_view._live.has(shots[0]["id"]):
		var shot: Dictionary = shots[0]
		var direction: Vector3 = shot["direction"]
		var length := direction.length()
		point = shot["position"]
		if length >= 1.0e-7:
			point += direction * (5.0 / length)
	_set_native_pistol_light(point)


func _set_native_pistol_light(point: Vector3) -> void:
	if point == _native_pistol_light_position:
		return
	_native_pistol_light_position = point
	if _player_view != null:
		_player_view.update_native_pistol_light(point)
	for view: PlayerView in _scripted_views.values():
		view.update_native_pistol_light(point)
	for view: GroundLootView in _loot_views.values():
		view.update_native_pistol_light(point)


func _sync_shortbow_views() -> void:
	if _session == null or _session.bow_arrows.is_empty() and _arrow_views.is_empty(): return
	var live := {}
	var models := _session.native_models()
	var projection := PlayerView.NativeActorShadow.model_to_port()
	for arrow: Dictionary in _session.bow_arrows:
		var reference: int = arrow.reference
		live[reference] = true
		var view: ModelView = _arrow_views.get(reference)
		if view == null:
			var entry := models.index_of(_session.native_items().name_of(GameSession.WoodElfBow.TYPE))
			view = ModelView.new()
			view.set_texture_pak(_tex_pak_ref)
			if entry < 0 or not view.setup(models, entry, false):
				view.free()
				continue
			_arrow_views[reference] = view
			add_child(view)
		var forward: Vector3 = arrow.direction
		var side := Vector3.BACK.cross(forward).normalized()
		if side == Vector3.ZERO: side = Vector3.RIGHT
		var basis := Basis(forward, side, forward.cross(side))
		view.transform = Transform3D(projection * basis, projection * Vector3(arrow.position))
	for reference: int in _arrow_views.keys():
		if not live.has(reference):
			_arrow_views[reference].queue_free()
			_arrow_views.erase(reference)

func _on_shortbow_release(reference: int, origin: Vector2i) -> void:
	print("shortbow-release\tref=%d\torigin=%s" % [reference, origin])

func _on_shortbow_contact(reference: int, target_id: int, damage: int) -> void:
	print("shortbow-contact\tref=%d\ttarget=%d\tdamage=%d" % [reference, target_id, damage])

func _bind_loot_events() -> void:
	for view: ModelView in _arrow_views.values(): view.queue_free()
	_arrow_views.clear()
	if _pickup_text != null: _pickup_text.clear()
	_session.native_pose_anchor = _native_pose_anchor
	_session.pickup_animation_enabled = bool(PlayerSettings.active.get("pickup_animation", true))
	_session.native_muzzle_anchor = _native_muzzle_anchor
	if not _session.pistol_gunfire_started.is_connected(_on_pistol_gunfire_started):
		_session.pistol_gunfire_started.connect(_on_pistol_gunfire_started)
	if not _session.bow_released.is_connected(_on_shortbow_release):
		_session.bow_released.connect(_on_shortbow_release)
	if not _session.bow_contact.is_connected(_on_shortbow_contact):
		_session.bow_contact.connect(_on_shortbow_contact)
	if not _session.item_picked_up.is_connected(_on_item_picked_up):
		_session.item_picked_up.connect(_on_item_picked_up)
	if not _session.container_opened.is_connected(_on_container_opened):
		_session.container_opened.connect(_on_container_opened)
	if not _session.mount_refused.is_connected(_on_collect_refused):
		_session.mount_refused.connect(_on_collect_refused)
	if not _session.hero_weapon_swing.is_connected(_on_hero_weapon_swing):
		_session.hero_weapon_swing.connect(_on_hero_weapon_swing)
	if not _session.hero_footstep.is_connected(_on_hero_footstep):
		_session.hero_footstep.connect(_on_hero_footstep)
	if not _session.creature_voice.is_connected(_on_creature_voice):
		_session.creature_voice.connect(_on_creature_voice)
	if not _session.civilian_reply.is_connected(_play_civilian_reply):
		_session.civilian_reply.connect(_play_civilian_reply)
	var contact := _play_positional_profile.bind(0.5)
	if not _session.hero_weapon_contact.is_connected(contact):
		_session.hero_weapon_contact.connect(contact)
	if not _session.merchant_interaction.is_connected(_on_merchant_interaction):
		_session.merchant_interaction.connect(_on_merchant_interaction)
	if not _session.hero_chest_opened.is_connected(_on_hero_chest_opened):
		_session.hero_chest_opened.connect(_on_hero_chest_opened)


func _on_container_opened(trigger: String) -> void:
	var object: PlayerView = _container_views.get(trigger, {}).get("view")
	if object != null and is_instance_valid(object.node):
		_play_stash_open(object, false)

func _on_collect_refused(reason: String) -> void:
	_show_world_refusal({"ok": false, "error": reason})

func _collect_nearby_loot() -> void:
	if _world_input_blocked() or _session == null: return
	var reason := _session.collect_nearby(int(PlayerSettings.active.get("pickup", 0)))
	if not reason.is_empty(): _on_collect_refused(reason)


func _on_item_picked_up(text: String, raw: Vector2i, layer: int, tint: Color, gold: bool) -> void:
	if not _show_hud or _cam == null: return
	if _pickup_text == null:
		_pickup_text = preload("res://view/native_pickup_text.gd").new(_cam, _install_ref)
		add_child(_pickup_text)
	_pickup_text.announce(text, raw, layer, tint, gold)



func _update_player_preferences(delta: float) -> void:
	if not _startup_ready or _world_input_blocked() or _session == null or not _session.game_active or _session.hero_dead:
		return
	if _area_map != null and _area_map.visible:
		_area_map.update_hero()
	if PlayerSettings.active.get("track_enemy", false) and _mouse_attack_target != ActorRegistry.INVALID_ID \
			and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _session.is_hostile(_mouse_attack_target):
		var target_view: PlayerView = _scripted_views.get(_mouse_attack_target)
		if target_view != null and is_instance_valid(target_view.node):
			for box: Dictionary in _view.actor_pick_boxes():
				if int(box["model_id"]) == target_view.node.get_instance_id():
					var rect: Rect2i = box["rect"]
					get_viewport().warp_mouse(Vector2(rect.position + rect.size / 2))
					break
	if not PlayerSettings.active.get("autosave", false):
		return
	_autosave_elapsed += delta
	if _autosave_elapsed < float(PlayerSettings.active.get("autosave_interval", 180)):
		return
	_autosave_elapsed = 0.0
	var path := "user://saves/autosave-%s-%s.json" % [_start_class, "underworld" if _campaign == "underworld" else "ancaria"]
	var problem: String = await _write_save(path, _session.snapshot())
	if not problem.is_empty():
		_show_world_refusal({"ok": false, "error": "Autosave: " + problem})

var _hero_panel
var _enemy_health
var _hud_elapsed := 0.0
var _hud_art_id := 0
var _world_map
var _panel_close_press: BaseButton


func _handle_panel_close_click(event: InputEventMouseButton) -> bool:
	var armed := _panel_close_press
	_panel_close_press = null
	if not event.pressed and armed == null: return false
	if _hud == null or not _startup_ready: return armed != null
	var candidates: Array[BaseButton] = []
	var close: Callable
	if _inventory_open():
		candidates = [_hud._action_buttons[0]]
		close = _inventory_panel.toggle
	elif _world_map != null and _world_map.visible:
		candidates = [_hud._action_buttons[2]]
		close = _world_map.close
	elif _hero_panel != null and _hero_panel.visible:
		match _hero_panel.tabs.current_tab:
			0: candidates = [_hud._levelup_button]
			1: candidates = [_hud._action_buttons[3]]
			2:
				candidates = [_hud._select_button]
				if not _hud.compact_hud or _android: candidates.append(_hud._cast_button)
		close = _hero_panel.close
	for control: BaseButton in candidates:
		var bounds := Rect2(Vector2.ZERO, control.size)
		if control.is_visible_in_tree() and bounds.has_point(
				control.get_global_transform_with_canvas().affine_inverse() * event.position):
			if event.pressed:
				_panel_close_press = control
				return true
			if armed == control:
				close.call()
				break
	return armed != null

func _on_hud_action(action: String) -> void:
	if not _startup_ready or _session == null or _persistence_panel.visible: return
	if _merchant_panel != null and _merchant_panel.visible: return
	if _dialogue_view != null and _dialogue_view.blocks_world_input(): return
	if action == "pause":
		_open_persistence("pause")
	elif action == "inventory":
		_ui_paused = false
		if _hero_panel != null: _hero_panel.visible = false
		_inventory_panel.toggle()
	elif action == "collect":
		_collect_nearby_loot()
	elif action == "map":
		_inventory_panel.visible = false
		_hero_panel.visible = false
		_ui_paused = true
		_world_map.configure(_session, _tex_pak_ref, _hud.ui_elements(_install_ref, _tex_pak_ref), _install_ref)
		_world_map.open()
	else:
		_inventory_panel.visible = false
		_ui_paused = true
		_hero_panel.open({"character": 0, "journal": 1, "arts": 2}[action], _session.hud_state())
		_refresh_open_panel()
	_sync_ui_input_gate()

func _refresh_open_panel() -> void:
	if not _hero_panel.visible: return
	match _hero_panel.tabs.current_tab:
		0:
			_hero_panel.character.text = _session.character_text()
			_hero_panel.show_skills(_session)
		1: _hero_panel.book.set_entries(_session.journal_entries())

func _on_hud_potion(index: int) -> void:
	if _world_input_blocked() or _session == null: return
	var reason := _session.use_potion(index)
	_show_world_refusal({"ok": reason.is_empty(), "error": reason})
	_refresh_inventory()
	_hud_elapsed = 1.0

func _on_hud_art_selected(id: int) -> void:
	var reason := _session.select_art(id)
	if not reason.is_empty():
		_show_world_refusal({"ok": false, "error": reason})
		return
	_hero_panel.close()
	_hud_elapsed = 1.0

func _hovered_enemy() -> int:
	if _view == null or _session == null or _registry == null:
		return ActorRegistry.INVALID_ID
	var target := _primary_actor_at(get_viewport().get_mouse_position())
	return target if _session.is_hostile(target) else ActorRegistry.INVALID_ID

func _art_target(picked_actor: int) -> int:
	return picked_actor if _session.is_hostile(picked_actor) else _tracked_enemy

var _world_names: Control

func _update_world_names() -> void:
	if _hud == null: return
	if not Input.is_key_pressed(KEY_ALT) and _world_names == null: return
	if _world_names == null:
		_world_names = preload("res://view/world_names.gd").new(_install_ref)
		_hud.add_child(_world_names)
	var rows: Array[Dictionary] = []
	if Input.is_key_pressed(KEY_ALT) and not _world_input_blocked() and _view != null:
		var models := {}
		for id: int in _scripted_views:
			var model: PlayerView = _scripted_views[id]
			if model != null and is_instance_valid(model.node):
				models[model.node.get_instance_id()] = id
		for box: Dictionary in _view.actor_pick_boxes():
			var actor := _registry.get_actor(int(models.get(int(box["model_id"]),0)))
			if actor == null: continue
			var name := _session.actor_label(actor)
			if not name.is_empty():
				var rect: Rect2 = box["rect"]
				rows.append({"name":name,"at":Vector2(rect.get_center().x,rect.position.y)})
		for id: int in _loot_views:
			var model := _loot_views[id]
			if not is_instance_valid(model.node) or not model.node.is_visible_in_tree(): continue
			var rect := _screen_bounds(model._mesh)
			var item := _session.items.instance(id)
			var name := _session.item_label(item) if item != null else ""
			if id < 0:
				for coin: Dictionary in _session.native_currency:
					if coin["reference"] == -id:
						name = "%d %s" % [coin["quantity"], _session._pickup_resource(1004)]
						break
			if not name.is_empty(): rows.append({"name":name,"at":Vector2(rect.get_center().x,rect.position.y)})
	_world_names.update_rows(rows)

func _cast_hud_art() -> void:
	if _world_input_blocked() or _session == null: return
	var target := _tracked_enemy if _android_touch else _art_target(_hovered_enemy())
	var result: Dictionary = _session.cast_selected_art(target)
	_show_world_refusal(result)
	_hud_elapsed = 1.0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if not _world_input_blocked() and _startup_ready:
			_cast_hud_art()
			get_viewport().set_input_as_handled()
	# 80C76E8: middle mouse down shows UI_WND_OVERVIEWMAP (message 17) while held.
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
		if _area_map != null and not _world_input_blocked() and _startup_ready:
			_set_overview_hold(OVERVIEW_MOUSE, true)
			get_viewport().set_input_as_handled()


func _set_overview_hold(source: int, held: bool) -> void:
	_overview_holds = (_overview_holds | source) if held else (_overview_holds & ~source)
	_sync_overview_layout()


func _sync_overview_layout() -> void:
	if _area_map == null:
		return
	var compact := _hud.compact_hud and _overview_holds == 0
	_area_map.set_compact_mode(compact, _hud.compact_map_rect() if compact else Rect2())
	if compact:
		_area_map.scale = Vector2.ONE
	else:
		var hud_transform: Transform2D = _hud._root.get_global_transform()
		var canvas := RetailChrome.reference_canvas(get_viewport().get_visible_rect().size)
		_area_map.position = hud_transform.affine_inverse() * (canvas * _area_map.position)
		_area_map.scale = canvas.get_scale() / hud_transform.get_scale()
	_sync_touch_geometry()
	_sync_overview_visibility()


func _sync_touch_geometry() -> void:
	if _android_actions == null:
		return
	var map := _hud.compact_map_rect() if _overview_holds == 0 else Rect2()
	if map.has_area():
		map = _hud._root.get_global_transform() * map
	_android_actions.set_compact_geometry(_hud.compact_touch_portrait(), map,
		_hud.compact_touch_bank(), _hud.compact_touch_columns())


func _sync_overview_visibility() -> void:
	var shown := _overview_holds != 0 or (_hud.compact_hud and _startup_ready and not _world_input_blocked())
	if shown == _area_map.visible:
		return
	_area_map.visible = shown
	if shown:
		_area_map.update_hero()


var _confusion_effects: Dictionary = {}
var _quest_markers: Control
func _update_working_hud(delta: float) -> void:
	_hud_elapsed += delta
	if _hud_elapsed < 0.1 or _hud == null or _session == null or not _startup_ready: return
	_hud_elapsed = 0.0
	_update_town_voices()
	var state := _session.hud_state()
	_hud.set_live_state(state)
	if _android_actions != null and _hud.compact_hud and _android_actions.visible:
		var art: Dictionary = state["art"]
		_android_actions.set_compact_status(_session.can_collect_nearby(int(PlayerSettings.active.get("pickup", 0))),
			int(state["potions"][0]["count"]), not art.is_empty() and Regen.ready(float(art["remaining"])))
	_hud.set_day_minutes(int(_session.day_seconds / 60.0))
	_hud.set_compass(_session.compass_slots())
	_sync_hud_loadout(state)
	_hud.set_levelup(_session.hero_skill_points > 0 or int(state["free_attributes"]) > 0 or int(state["learn_points"]) > 0)
	var lvl := int(state["level"])
	var xp_lo := Progression.xp_threshold(lvl - 1)
	var xp_hi := int(state["next_xp"])
	_hud.set_tooltip_state(int(state["hp"]), int(state["hp_max"]), _session.hero_effect_lines(),
		Vector2i(int(state["xp"]) - xp_lo, xp_hi - xp_lo))
	_hud.set_xp_fraction(0.0 if xp_hi <= xp_lo else clampf(float(int(state["xp"]) - xp_lo) / float(xp_hi - xp_lo), 0.0, 1.0))
	_update_confusion_effects()
	if _hero_panel.visible:
		_hero_panel.refresh(state)
		if _hero_panel.tabs.current_tab == 0: _hero_panel.character.text = _session.character_text()


func _update_enemy_hud() -> void:
	_enemy_health.clear()
	if _view == null: return
	var floor_view := _view._floor_view
	floor_view.enemy_rings.clear()
	var hero := _registry.get_actor(_player_id)
	if _world_input_blocked() or _cam == null or hero == null or hero.hp <= 0: return
	var focus := ActorRegistry.INVALID_ID
	if _pad_targeting:
		focus = _pad_enemy()
	elif _android_touch:
		var selected := _registry.get_actor(_tracked_enemy)
		if selected != null and selected.hp > 0:
			focus = _tracked_enemy
	elif get_viewport().gui_get_hovered_control() == null:
		focus = _hovered_enemy()
	var highlight := _sim.native_ring_alt_latched
	var pad_highlight := _pad_targeting and _pad_right.length_squared() > PAD_DEADZONE_SQ
	var screen := get_viewport().get_visible_rect()
	for id: int in _scripted_views:
		if not _session.is_hostile(id): continue
		var actor := _registry.get_actor(id)
		if actor.native_profile.is_empty() or actor.native_motion == null:
			continue
		if id != focus and not highlight and actor.native_ring_time <= 0.0:
			continue
		var model: PlayerView = _scripted_views[id]
		if model == null or not _pad_world_visible(model.node, screen): continue
		var model_id := model.node.get_instance_id()
		var level := actor.native_profile_level
		var forced := (int(actor.native_runtime["flags512"]) & 0x40) != 0
		if not forced and actor.native_ring_time < 1.0 \
				and (highlight or (id == focus and (not _pad_targeting or pad_highlight))) \
				and floor_view.has_actor_phase(model_id):
			# 80BD654 refreshes the hovered actor's one-second ring.
			actor.native_ring_time = 1.0
		if actor.native_ring_time > 0.0:
			var radius := floorf(_session.native_items().shadow_radius_of(actor.native_type) * 0.5)
			if radius == 50.0: radius = floorf(GameSession.HandMode.body_radius(actor.native_type, actor.native_motion.weapon_mode) / 3.0)
			if forced: radius = floorf(radius * 1.5)
			var tint := _enemy_health_tint(level, actor.native_ring_time)
			if tint.a8 > 0 and actor.hp_max > 0 and radius > 0.0:
				floor_view.enemy_rings[model_id] = {"radius": radius,
					"fraction": clampf(float(actor.hp) / actor.hp_max, 0.0, 1.0), "tint": tint}
		if id != focus or actor.support_layer != hero.support_layer: continue
		for box: Dictionary in _view.actor_pick_boxes():
			if int(box["model_id"]) != model_id: continue
			_enemy_health.show_target(_session.actor_label(actor),
				_enemy_kind(int(actor.native_runtime["class"])), level, actor.hp, actor.hp_max,
				actor.native_profile.get("resistance", PackedByteArray()), box["rect"], _hud._root.scale.x)
			break


static func _enemy_kind(kind: int) -> String:
	# English display labels for the mounted creature class/faction enum.
	const NAMES := ["Enemy", "Hero", "Monster", "NPC", "Horse", "Undead", "Animal",
		"Hireling", "Goblinoid", "Daemon", "Dragon", "Energy Being", "Elf", "Enemy", "Human", "Dryad"]
	return NAMES[kind] if kind >= 0 and kind < NAMES.size() else NAMES[0]


var _ring_palette: Dictionary[int, Color] = {}
var _ring_palette_level := -1
var _ring_palette_balance: Sacred.Balance

func _enemy_health_tint(level: int, remaining: float) -> Color:
	var balance := _session._native_balance
	var hero_level := _session.hero_level
	if balance != _ring_palette_balance or hero_level != _ring_palette_level:
		_ring_palette.clear()
		_ring_palette_balance = balance
		_ring_palette_level = hero_level
	if not _ring_palette.has(level):
		_ring_palette[level] = preload("res://view/native_ring_color.gd").encode(hero_level, level,
			balance.f32(2476), balance.f32(2484), balance.f32(2480))
	var color := _ring_palette[level]
	color.a8 = 255 if remaining >= 0.5 else int(remaining * 512.0)
	return color


func _sync_hud_loadout(state: Dictionary) -> void:
	_hud.set_weapon(_session.native_models(), _tex_pak_ref, _session.native_items(),
		_session.native_weapons(), int(state["weapon"]), int(state["shield"]), state["weapon_damage"])
	var chosen: Dictionary = state["art"]
	if not chosen.is_empty() and _hud_art_id != int(chosen["id"]):
		_hud_art_id = int(chosen["id"])
		_hud.set_art_slot(_hud.ui_elements(_install_ref, _tex_pak_ref), chosen["elements"],
			Regen.fraction(chosen["remaining"], chosen["total"]))

func _on_hero_panel_closed() -> void:
	if _session != null and not _session.active_hero_chest.is_empty():
		var object: PlayerView = _container_views.get(_session.active_hero_chest["trigger"], {}).get("view")
		if object != null and is_instance_valid(object.node): _play_stash_open(object, true, false)
		_session.active_hero_chest = {}
	_ui_paused = _persistence_panel != null and _persistence_panel.visible
	_sync_ui_input_gate()

func _update_confusion_effects() -> void:
	for effect: Control in _confusion_effects.values(): effect.visible = false
	for id: int in _confusion_effects.keys():
		var actor := _registry.get_actor(id)
		if actor == null or not actor.native_runtime.has("confusion"):
			_confusion_effects[id].queue_free()
			_confusion_effects.erase(id)
	var boxes := _view.actor_pick_boxes()
	for id: int in _scripted_views:
		var actor := _registry.get_actor(id)
		if actor == null or actor.hp <= 0 or not actor.native_runtime.has("confusion"): continue
		var model: PlayerView = _scripted_views[id]
		if not is_instance_valid(model.node): continue
		for box: Dictionary in boxes:
			if model.node.get_instance_id() != int(box["model_id"]): continue
			if not _confusion_effects.has(id):
				var effect := preload("res://view/confusion_effect.gd").new()
				_enemy_health.get_parent().add_child(effect)
				_confusion_effects[id] = effect
			_confusion_effects[id].update_actor(box["rect"], float(actor.native_runtime["confusion"]["remaining"]))
			break

func _update_quest_markers() -> void:
	if _quest_markers == null: return
	_quest_markers.visible = _startup_ready and _session != null and _view != null and _cam != null
	if not _quest_markers.visible: return
	var states := _session.quest_marker_states()
	var models: Dictionary[int, int] = {}
	for id: int in states:
		var model: PlayerView = _scripted_views.get(id)
		if model != null and is_instance_valid(model.node):
			models[model.node.get_instance_id()] = id
	var bounds: Dictionary[int, Rect2] = {}
	var references: Dictionary[int, int] = {}
	var viewport := get_viewport().get_visible_rect().size
	var scale := viewport * 0.5 * Vector2(
		PlayerView.NativeActorShadow.PROJECTION_X, PlayerView.NativeActorShadow.PROJECTION_Y) * _cam.zoom_scale()
	for box: Dictionary in _view.actor_pick_boxes():
		var id := int(models.get(int(box["model_id"]), 0))
		if id == 0: continue
		var actor := _registry.get_actor(id)
		var model: ModelView = _scripted_views[id].node
		var anchor := model.native_marker_world_position()
		if actor == null or not anchor.is_finite(): continue
		var head := _cam.unproject_position(anchor)
		bounds[id] = Rect2(head + Vector2(-10, -40) * scale, Vector2(20, 20) * scale)
		references[id] = actor.native_reference
	var ms := _native_frame_ms if _live_elapsed else roundi(_fixed_scene_seconds * 1000.0)
	_quest_markers.update_markers(states, bounds, references, ms)

func _layout_scaled_presentations() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var canvas := RetailChrome.reference_canvas(viewport_size)
	if _cursor != null:
		_cursor.rescale()
	if _dialogue_view != null:
		var layer := _dialogue_view.get_parent() as CanvasLayer
		var factor := canvas.get_scale().x * get_window().content_scale_factor
		var extent := _dialogue_view.size + Vector2(32,32)
		factor = minf(factor, minf(viewport_size.x / extent.x, viewport_size.y / extent.y))
		layer.transform = Transform2D(0.0, Vector2.ONE * factor, 0.0,
			viewport_size * 0.5 - Vector2(512,384) * factor)
	if _script_presentation != null:
		var layer := _script_presentation.get_parent() as CanvasLayer
		layer.transform = canvas
