# 0.0.1 — playable Seraphim retail slice

**Status:** Approved scope, unreleased. Publishing the development repositories does not complete this milestone.
**Scope decision:** Playable Seraphim slice selected on 2026-10-05.
**Goal:** Run one real Ancaria opening journey through ordinary controls, with retail-equivalent presentation and consequences: start → walk → talk/quest → fight → loot/equip → save → restart/load → continue.

This contract controls **0.0.1 release scope**. The [retail-parity implementation plan](implementation-plan-2026-09-29.md) remains the subsystem reference and longer-term roadmap. Its broader class, campaign, service, compatibility and modernization work is not automatically part of this release. Complete a route, not another decoder census or engine rewrite.

The [remaining port plan](superpowers/plans/2026-12-04-remaining-game-port.md)
covers work beyond this release contract. It does not expand 0.0.1 or mark it released.

## What will work

- A user supplies a legally obtained Sacred Gold installation; the engine reads it at runtime. Source and eventual engine-only packages contain no game assets or converted caches.
- Seraphim, Ancaria, the authored Silver Creek opening at cell 3236,2511: actual starting attributes, equipment, position/layer and initial quest state, not the demonstration encounter's state.
- Continuous click movement and camera follow through the chapel and the bounded exterior route, with native support heights, collision, doors/storeys and correct roof/wall admission where the route encounters them.
- Authored NPC appearance, identity, placement, movement and interaction; original dialogue and choices, with the quest and journal changes those choices actually cause.
- One actual retail encounter reached by that route. Targeting, approach, animation, hit/block/damage, retaliation, death, rewards and the demonstrated combat-art behavior must follow recovered retail contracts.
- Dropped item instances can be picked up, managed in inventory, equipped and unequipped through the UI. The displayed weapon, statistics, ownership and saved state agree.
- The visible route's world, hero, NPCs, shadows, lighting, animation chronology, cursor, HUD, inventory/dialogue and audio agree with the declared retail reference. Sacred's combat-art recovery is not replaced with an invented mana pool.
- Engine-owned session save and restore through normal controls, including a process restart. Actors, items, progression, quest/dialogue bindings, world state and pending durable script work resume consistently. A save is bound to the exact content profile.
- A repeatable, state-aligned showreel capture route and an asset-free, documented way to run the released engine.

This is a **bounded route promise**, not certification of every cell in Ancaria. Existing exploration or class-selection flags outside that route remain experimental unless separately qualified.

## What will not be promised

| Outside 0.0.1 | Boundary |
|---|---|
| Complete Ancaria or Underworld campaigns | No full-campaign progression, endings or all-side-quest claim. |
| All eight playable classes | Native body support is not complete tutorial, ability or form support. Vampiress/Daemon transformations and Dwarf-specific systems are not this slice. |
| Every art, skill, weapon and item roll | Only behavior actually used by the chosen route is certified; unsupported operations must refuse explicitly. |
| Every service | Trading, smithing, combos, rune exchange, stash and horses are excluded unless the frozen route genuinely requires them. |
| Multiplayer | No LAN, internet, co-op or server compatibility. |
| Retail world-save interchange | Engine JSON sessions are not retail `gameNN.pak` saves. A hero `.pax` reader is a separate compatibility feature. |
| Complete retail menus, Extras and cinematics | Full menu/movie coverage does not block the selected gameplay reel. A cinematic is required only if the frozen retail route actually invokes it. |
| Arbitrary executable mods | No GDScript/PCK/native plugins or claimed arbitrary-code sandbox. Existing data-only profiles remain experimental; the fidelity reel uses an unmodified base profile. |
| Broad platform/build/locale support | Initial qualification is Linux, Forward+/Vulkan and the measured LGP retail-data installation. Windows Gold ENG/RUS binaries are independent semantic cross-checks, not proof of an engine platform or locale port. |
| Performance superiority | No “faster than retail” claim without matched route, quality and state measurements. |

## Meaning of 1:1

“Looks similar” and a passing regression ratchet are insufficient. Acceptance has four separate gates; a result cannot average one failure away with another success.

1. **Content/state:** Same retail build/data identity, class/template, difficulty, location/layer, actor/handle identities, equipment, quest/dialogue/world state and relevant random decisions. Record commands, resulting state and causality at every checkpoint.
2. **Chronology:** Same movement, actions, NPC paths, animation selection/phase, dialogue/event order and sound triggers against a documented simulation timeline. Freezing an idle pose can validate a still, not a walking/combat reel.
3. **Presentation:** Compare the complete 1024×768 frame, including HUD, actors and cursor, plus the actual audio events. Do not hide actors, crop away failed UI, use a replacement hero, choose an easier state or post-align images to make the comparison pass. Strict aligned deterministic frames require zero unexplained differing pixels. A backend-specific difference remains a named failure unless a separate, explicitly approved exception changes the claim.
4. **Interaction/persistence:** Real input produces the native consequences; save/restart/load preserves them and continuation does not duplicate rewards, actors or tasks. A batch flag or a direct test-host call cannot substitute for the player-facing journey.

Retail's own repeated runs establish temporal/random variability; they do not authorize a blanket pixel allowance or a hidden mask. Store per-region deltas and mean error for diagnosis, but neither a nonzero percentage nor an improved mean error is the release verdict.

`tools/parity/start_scene_gate.sh` in the tools repository is a **historical world-band regression ratchet**. Its nonzero baseline, 0.10 percentage-point tolerance and advisory HUD band mean PASS does **not** establish this contract. The engine's former pre-drive/frozen-pose/advisory-travel repeat runner also did not establish retail equivalence. The 2026-10-06 schema2 replacement validates ordered after-input state/image pairs and strict whole-frame engine repeats, with no advisory travel PASS; that correctness upgrade still does not certify native C0–C5 or waive existing movement/render failures.

## Frozen showreel route: required evidence before implementation resumes

The opening anchor is known: Seraphim template `hero01.ptx`, chapel sector50,39, authored start cell3236,2511 and quest1's `novizin1` handle (`res:17095`, creature679, destination3237,2514). Native tag9 binding and ordinary `exit01` acknowledgement are source-cross-checked and observed: quest1 finishes successfully, quest9 starts, and the novice rebinds to `auftrag09`. Six authored `tot1` robber callbacks are the selected encounter, not quest74. **The native continuous C0–C5 reference is now observed and its input routes are declared; this freezes the oracle, not a claim that the engine implements or matches it.**

The first release-blocking work item records the actual retail opening and freezes the following route manifest from observed behavior:

| Checkpoint | Required witness |
|---|---|
| C0 — ready opening | Build/content identity; template, HP/loadout, start/layer; initial quests; visible actors and camera. |
| C1 — chapel exit/travel | Exact input destinations and resulting player/NPC cells, support/storey/trigger state; moving and arrived frames. |
| C2 — authored conversation | Actor handle/type/cell, dialogue/procedure identity, exact selected choices, accepted/declined outcomes, journal/compass state. |
| C3 — native objective/encounter | The quest/script/world cause for the encounter, foe identity and statistics, actions and event timeline. |
| C4 — death/reward/loot/equip | Native reward and drop-generation inputs/outcomes; acquired instance, ownership/slot, resulting hero stats and appearance. |
| C5 — restart/continue | Save before exit; fresh-process load; same authoritative state; resumed route with no replayed reward or lost script/dialogue binding. |

Keep exact trace/capture/save evidence private. Commit only our authored manifest and descriptions of the observed contracts. Do not invent the currently missing dialogue, objective, foe, reward or drop witness. In particular, the existing quest-74 demonstration and its port-authored kill/reward connections are **not** an approved replacement for C2–C4.

The reel records this same ordinary-input run. Edited excerpts may show the checkpoints, but a separate continuous run must prove the whole journey. No fabricated transitions, injected loot, automatic test-only kills, skipped failures or claim that missing UI is intentionally retail-equivalent. Captures stay outside the source repositories; this publication does not authorize uploading retail media.

## Release-blocking work, in dependency order

Each row is one independently rejectable outcome. Read its source and research before editing; update the session/save contract with every newly durable field. Use the existing modules, not parallel state owners or a new engine.

| Order | Outcome and existing ownership | Acceptance |
|---|---|---|
| 1 | Freeze the native route and aligned oracle. E1/F; engine `drive.gd`, `tools/checkpoint.gd`, `tools/scenarios.json`; tools `drive/` and `parity/`; research `engine/game-wiring.md`, `formats/script-bytecode.md`. | Actual retail C0–C5 run recorded; install/settings/state/timing identities and negative controls documented. Unknown causal links remain explicit blockers. |
| 2 | Restore visible opening and continuous travel. W1/F; `main.gd`, `iso_camera.gd`, `world/{sim,movement,walkable,interior}.gd`, `view/{sector_view,floor_view,player_view,hud}.gd`. | Hero and required NPCs remain correctly visible; native chronology/support/admission; no unexplained IDLE/WALK oscillation or walk-in-place; full-frame opening/travel parity. |
| 3 | Complete causal talk/quest and script lifecycle for the frozen route. S1/G; `world/{dialogue,script,quest_cast,quest_log,talk_command,game_session}.gd`, `formats/{startcode,vectoren}.gd`, `view/dialogue_view.gd`. | Real approach → selected choice → native quest/journal/world effect; refusal is pre-mutation; handles and scheduled work survive view unload and restart. Validate both choice branches and cancellation. |
| 4 | Replace demonstration combat/item shortcuts on the route. C/B/U; `world/{ai,combat,encounter,actor_stats,item_state,game_session}.gd`, relevant `formats/` readers, inventory/loot/player/HUD views. | Native target, range, cooldown, loadout, HP, damage, death, reward and item generation; ordinary pickup/equip; no fixed fake drop, HP or quest completion. |
| 5 | Qualify the complete save/restart/load continuation. P; `world/{game_session,save_state}.gd`, dialogue/script/item owners and normal save/load UI. | Fresh-process C5 matches pre-save authoritative state and resumes behavior; wrong profile/class/schema and malformed state refuse without mutating the live session. No duplication after a second reload. |
| 6 | Complete route presentation, sound and runtime budget. U/A/Q/F; route views/HUD, audio/controller paths and profiled streaming/decoder code. | Complete frame and event/timing parity, visible feedback during loading, real audio observed, measured traversal/combat/UI frame distributions and bounded memory across repeat/revisit/reload. |
| 7 | Qualify and package, then tag. X/Q; engine-only export, public checkout instructions, release notes and artifact/history admission. | Fresh public checkout and declared retail install run C0–C5; inspected source/package contains no retail/private bytes; every gate below passes. Only then create `v0.0.1`. |

Do not reopen all eight classes, optional movies, arbitrary mod APIs or campaign services while this route is incomplete. Research is demand-driven by a named failed checkpoint, not a new whole-corpus sweep.

## Runtime and distribution gates

- Declare the exact Godot build, renderer, OS/GPU, resolution, install/content identity and settings in the qualification report. The currently exercised engine is Godot 4.7.2, Forward+/Vulkan on Linux; another backend is a separate qualification, not a fallback for failing pixels.
- Performance target on the declared reference hardware: 60 Hz, route p95 frame time ≤16.7 ms, p99 ≤33.3 ms, no >100 ms stall during settled ordinary traversal; input/loading feedback within 100 ms. These are release targets, **not current measurements or guarantees**. Record actual time-to-ready and memory/VRAM bounds; include warm/cold process/cache conditions. Never report offline fixed-FPS capture time as throughput.
- Run the existing checks and independent-reader/replay gates, but also exercise the actual visible/input/audio/save journey. A count of passing checks is not retail parity.
- Repeat from a fresh process and after save/load, with negative controls for lost input, wrong quest/actor/profile state, unfinished loading and a visibly displaced actor/HUD frame. Each must refuse or fail, not produce a reassuring score.
- Audit every reachable published Git object and each exported package. No retail assets, converted textures/models/audio, caches, saves, screenshots, traces, symbol tables, databases, decompiler output, third-party proprietary binaries or credentials.
- Engine-only export is permitted by the 2026-10-04 policy in the implementation plan. This does not permit bundling retail data, private reference media or an install with the engine.

## Current evidence and blockers — 2026-10-05

The development snapshot is not a completed 0.0.1 candidate. A fresh 1024×768 Forward+/Vulkan production run opened the Seraphim world, accepted a click (`click_goal` cell 3243,2508), and displayed the `I` inventory panel. Actual presented frames showed an obscured hero and a text-only empty inventory. The run used Dummy audio and the retail configuration had sound muted; it does not prove audible playback. Startup also printed repeated IDLE↔WALK transitions. These observations block fidelity/travel/presentation claims; they are not causes inferred from pixels.

Source includes authoritative session/item/progression work, selected-class dialogue/talk integration, native-body mappings, data-only profiles, engine-owned saves, audio and movie paths. Presence and component checks do not establish the combined C0–C5 journey. Remaining exact causal/timing/UI/stat/save contracts must pass the gates above. No 0.0.1 tag, finished reel or full-game parity claim is authorized by repository publication.

### Oracle correctness and native recovery — 2026-10-06

The scenario runner now refuses unknown selection, incomplete loading/state,
wrong actor/profile/binding identity, stale or missing image/state pairs and
any full-frame state/pixel disagreement. A real rendered `click-walk-arrive`
attempt records actual input and live states, then refuses its final shot
because no pre-input displacement was observed. This is the correct result
for the existing travel defect, not permission to loosen arrival. Sixteen
Python protocol regressions, the GDScript JSON/reference codec and an actual
held-key camera consumer passed; ordinary `--drive` still captures the reachable
text-only inventory, without pretending it is the required retail interface.

The owned native observer now binds guarded state to each presented frame,
records actual event enqueue/drain counts, fails on queue overflow or a missing
observer, and requires a final capture covering every declared input. Its
explicit runner pins the executable, owns the passwd-based LGP profile and
actual game/Xvfb processes, and clones rather than mutates a previous save profile.
Captures and saves remain private. Capture completeness is not checkpoint acceptance.

Native ordinary right-click changed held sword18 to starting carried torch22;
ordinary Save wrote an owned retail file. A fresh process restored the compared
live/max/cache HP119, XP50, selected carried/held references, position,
quest/journal/dialogue bindings and remaining five robber callbacks. Subsequent
ordinary walking changed layer1→0 with XP/counter unchanged. These are real
inventory/persistence component witnesses, **not** the approved C4–C5 chain:
that source save originated after a death/recovery, and the torch is starting
inventory rather than a proved generated drop. A separate native fight observed
XP35, one removed robber callback and liveHP92/119 before pausing.

The third LGP HP word is authoritative live HP; positive eased/cache HP cannot
prove survival. Source-cross-checked reward, randomized generation, ownership,
auto-equip and action-slot contracts are in the
[authored native route research](https://github.com/openheilig/research/blob/main/engine/seraphim-native-route.md).
The continuous native reference now fights actual foes, acquires generated
armour1535/type6673 and auto-equips it through ordinaryA, saves alive at119HP/
XP75/group2, then fresh-loads and walks while preserving item bytes/progress.
Its declared inputs are `tools/drive/menu.sh m001-new`/`m001-load`.
The native no-item random-outcome control fails C4 rather than receiving a
fixed drop or reassuring capture PASS. The older starter-torch/death-recovery
control remains separate; it is not substituted for this successful route.

Remaining blockers are the **actual engine** journey, aligned native/engine
chronology, full-frame presentation, audible/event parity, complete support/
trigger coverage and final repeat/package admission. Correct oracle plumbing
and recovered native causality do not authorize `v0.0.1` or a 1:1 claim.

### C0–C1 held-input witness

The ordinary Bronze route reaches the ready opening with no hero animation
control. Earlier runs matched the frozen chapel-exit position and exterior
support, but strict qualification still fails. The native runner can now
bind clock samples to its presented frames. One same-settings C0–C1 repeat
recorded 3,995 consecutive updates with no gaps or resets; its approach
was still two native Y units from the frozen run and every full frame
differed. The frozen capture has no corresponding per-update trace.
Neither this repeat nor a nearest-position frame replaces it.

The exterior now executes the resident-sector hooks, not just the center
sector's. Like LGP `80DB27C`, it initializes the nine slots before entering
newly resident sectors and exiting removed ones in slot order. The southern
neighbor's population is present before the hero crosses into it. The
resident window survives restore without replaying those births. The
streamer now excludes sectors outside the padded screen footprint, and the
ordinary run presents the original exit checkpoint without waiting for
late corner sectors.

The port can reach the frozen exit coordinate while held and still walk
again on release: a negative age from float32 press rounding takes the
native point-command branch. The frozen press occurred in a different
rounding phase. A separate diagnostic bounded that phase using the original
capture times; it reproduced the frozen exit position, support and motion
but not the full frame. The strict realtime gate refuses that diagnostic.

The sector streamer and floor compositor now share unused per-frame build
time without admitting a stale image or increasing retained generations.
The latest ordinary run presented all four checkpoints and matched the
frozen exit position, support, HP and idle motion. The first settled
matching exit frame preceded the capture deadline by about four seconds.

The admitted exit images still differ in animated water and surrounding
actors. With identical inputs and exit position, a native-to-native repeat
differed by 133,058 pixels. The port's population draws use its saved local
PRNG; they do not reproduce the unrecorded native random stream.

A separate guarded native repeat captured 1,600 consecutive frame clock
samples and the executable's three `srand` calls. All 258,969 observed game
draws after the campaign reseed matched libc `rand`; the earlier bootstrap
span did not. The same executable, settings and input prefix ended one
native X cell farther east than the frozen exit. This is a second diagnostic
witness, not a replacement oracle or a recovered frozen seed.

A separate native capture joined 1,619 consecutive presented frames to
both the scene clock and a cumulative RNG draw count. It matched the frozen
exit state but differed by 136,790 pixels there. All 244,001 observed
campaign draws through its last checkpoint matched libc `rand`; that
capture cannot recover the frozen run's seed or elapsed samples.
Replaying the two measured timestep sequences through the movement
integrator reproduced every sampled novice-approach position in each
run (17 native, 13 port), including their different stopping points.

The opening comparison now carries the mouse coordinate left by the
native setup click into the port's gameplay viewport. Taskbar hints use
the retail's control-centered placement and font size. A real rendered
Log book hover confirms it appears above the button, not at the pointer.
That checks the hint's placement and size, not exact glyph pixels.
The post-fix ordinary run presented all four checkpoints; opening and
exit position, support, HP and motion matched. The strict comparison
still refused: 55,305 opening and 229,257 chapel-exit pixels differed,
and the intermediate novice positions did not match the frozen run.

Liquid reflections now add RGB before the ordinary alpha-blended water
pass, matching LGP `80E3F34`/`83B4232`. The Forward+/Vulkan compositor
check verifies that zero texture alpha does not suppress reflection RGB,
and that both static objects and actors still draw above the liquid.
The reflection texture binding and ambient-light inputs are not yet
matched frame-for-frame.

Private PCM captures now cover both engines. The owned menu and woodland
ambience tracks were identified in both mixes; the steady reference windows
agree in gain to about 0.001 and correlate above 0.99. The native mix used
its ALSA output routed to an isolated PipeWire monitor. This does not prove
event-by-event or sample-exact parity, and the frozen run retained no
audio recording.

## GitHub tracking

[Milestone 0.0.1](https://github.com/openheilig/engine/milestone/1) remains open.
Work order follows the contract, not issue-number or creation order:

1. [Native C0–C5 route and fail-closed oracle](https://github.com/openheilig/engine/issues/2).
2. [Opening visibility and continuous travel](https://github.com/openheilig/engine/issues/6).
3. [Ordinary talk and causal quests](https://github.com/openheilig/engine/issues/3).
4. [Native combat, loot and equipment](https://github.com/openheilig/engine/issues/7).
5. [Transactional save and restart continuation](https://github.com/openheilig/engine/issues/5).
6. [Route UI, audio and runtime budget](https://github.com/openheilig/engine/issues/1).
7. [Fresh-checkout/package qualification before tagging](https://github.com/openheilig/engine/issues/4).

The separate [historical findings-log repair](https://github.com/openheilig/research/issues/1)
preserves provenance rather than silently rewriting old evidence. Publication
does not authorize resuming the entire broader implementation plan.
