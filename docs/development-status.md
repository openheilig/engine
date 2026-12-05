# Development status

The [November 28 gallery](screenshots/README.md) records the exact builds
shown. The route and device results below describe later qualification work;
they do not imply a release.

## Running

The launcher requires Godot 4.7.2 stable. Linux gameplay has been exercised
with Forward+/Vulkan. Import the project, then pass the owned install:

```sh
godot --headless --editor --path . --import
sh run.sh --install=/path/to/owned/sacred
```

There is no dependency installation or asset download in these commands. Derived
caches and engine-owned saves live under Godot's `user://`, not the source tree.
Other operating systems/rendering backends are not qualified by the Linux checks.

## Current playable reach

The mounted Underworld Quest 12 fixture originally refused its own save
because it created the Valor cast without running Quest 11 setup. The corrected
fixture runs that setup and preserves the immutable cast origin. A forged origin
still refuses before replacing live state.

The mounted Quest 24 test covers both Prutuk party choices, the two Tuktuk trap
boundaries, 17 barriers, companion transport and re-entry after save/load.
Tuktuk's death starts Quest 25. Taking Ceriri's glyph opens the original
portal to Quest 26. The mounted test cold-loads that arrival without
replacing the first Sakkara's corpse or duplicating the second Sakkara's
glyph. Both Vilya party choices and both Prutuk replies reach the closing
scene. The check reloads between its four timer callbacks, rejects a bad
final update without changing the scene, and verifies that Valor's reply
starts Quest 31 with Percy and three other pirates.
Percy's next reply starts Quest 32 and its named autosave. The mounted check
covers all twelve death callbacks, the survivor compass, the pirate crew's
transfer, and the original side quests and stable stock unlocked after the
last death. It cold-loads a partial fight and the completed fight.
Later mounted checks cover the crab queen, the navigator's release and
return, both Vernon replies, and the three amulet pickups. The three
volcano thresholds close Quest 34 and bring the same Percy and his crew
to Quest 35. A cold load retains their identities and the pending hero wait.
Percy's original reply turns the same five pirates hostile. The mounted check
cold-loads that fight with Percy's death callback still registered.
The ordinary Dwarf route accepted Jaraduk's Quest 13 reply, cold-loaded that
save, then chose the solo route at Gargaduk. Walking to the main mine closed
Quest 13 and started Quest 14. The Dwarf opened eight mine passage doors by
clicking their rendered models, defeated Ssskrak, and took his glyph. A cold
load retained the glyph; the Dwarf crossed the dimension gate alive and
started Quest 15. The Dwarf then defeated Sakkara, took the second glyph,
and reached Chapter Two when the closing timers finished. From that cold
save, both Valor replies started Quest 22 and led out of the mine. The
recruit reply brought the same Vilya; the solo reply left her behind.
The recruited Dwarf reached Ashanti, crossed the three supported sections
of the stone bridge and defeated both Prutuk guards by clicking their
rendered actors. The first death left the prison locked; the second opened
it. Both original Prutuk replies started Quest 24 from the same cold save.
The recruit branch reached the trap alive, installed its 17 barriers and
landed with the same Vilya and Prutuk. The Dwarf defeated Tuktuk and Ceriri
with ordinary attacks, collected Ceriri's glyph, and used the gate to
Quest 26. After restarting there, the Dwarf defeated the second Sakkara,
took his glyph and walked onto the closing rectangle. Vilya left the party;
the same Prutuk stayed. The four timers closed the gate and brought Valor.
After a cold load, the Dwarf acknowledged Valor's original reply and saved
with Quest 31 active and Potty Percy on the compass. The Dwarf crossed the archer road,
used his carried healing potion, reached Percy, and took the original reply.
Quest 32 started with twelve enemies. A fresh process cold-loaded `uw_autosave_06`
with those same twelve actor references. The Dwarf crossed the first compass
rectangle on foot and entered the dungeon with Prutuk still following. The
ordinary route has not reached the pirate camp.

On Linux, ordinary inputs took the Seraphim from Porto to Treville. The
`SergantTreville41` reply completed Quest 22 and pointed Quest 43 at Wilbur.
After a cold load, speaking to Treville again offered `ok40` and left the
completion journal entry and class rune counts at one each.
The Seraphim saved alive inside Wilbur's encounter and the original champion
appeared. Clicking a roadside well restored HP from 25 to 154. The winged
Seraphim sold a spare weapon and bought healing from the original merchant,
then cleared supporting goblins from the south approach and reached level six.
Irritation and ordinary hammer strikes defeated the champion. The hero saved
alive at 250 HP; Quest 43's release bit was set. The Seraphim entered through
the unlocked doorway onto support `658497`, cold-loaded inside the cage,
and recruited the same Wilbur. They took the road south of the fortress,
reached the court, and unlocked the original guard trigger. After another
cold load, clicking the rendered Prince Valor opened his Quest 44 audience
with Wilbur still following. Valor's original reply closed Quest 43, started
Quest 44, and gave the same Wilbur his authored weapon. After restarting, the
hero picked up the court rune; that registered the three original portal-init
rectangles. The court rectangle still refuses its item predicate.
On the OPPO CPH2791 (Mobile/Vulkan), touch started
Bronze Seraphim and Dwarf campaigns. The Dwarf crossed the ritual
portal and saved alive in Quest 11. A Porto save made the Linux → Android →
Linux round trip with quest flags, gold and all four hero-owned item records
intact. A Quest 26 checkpoint also made that round trip, preserving quest
flags, gold, items, both companions and both Sakkara references. On the OPPO,
Android Back opened the pause menu; a fresh process loaded the phone-written
save. The same-signer test-app update preserved all four previous saves
byte for byte. Neither campaign ending is verified.

The Linux Bronze campaign menu opened a living hero for all eight classes.
The Dark Elf now uses `DARKELVE.GRN`, the rig that owns his native controls.

The installed Ancaria extro played to its end in a separate Linux media
test. The test captured two different frames, measured nonzero mixed audio
and recorded one return to the caller. It did not run Quest 81.

A Linux Forward+/Vulkan run at 1280×720 under Xvfb missed the frame budget.
The 120-frame travel sample had wall-clock p95 of 339 ms and p99 of 439 ms.
A separate fresh-profile restart settled at 47.7 s from the boot baseline.
These runs do not qualify the desktop budgets or the two-hour memory test.

- Bounded Seraphim opening: movement, ordinary NPC approach/dialogue, quest
  progression, source-driven encounters, combat, generated loot and equipment.
- Campaign-menu starts place the hero at the authored cell center before
  converting to native world coordinates, not at the cell origin.
- The Seraphim opening samples its rest pose until the startup self-dialogue
  releases the first idle control. A save made during Help preserves that state.
- Ordinary conversation installs the actor's TALK control on handoff and
  releases it when the modal closes. Checkpoints label the sampled TALK pose
  separately from IDLE.
- The title screen plays the owned menu track. Fresh starts select the
  daytime ambience, and mono script speech uses equal-power stereo centering.
- Following the hero uses the native integer camera origin. The streamer
  tests both the cell and screen axes of the padded viewport, excluding
  far corner sectors that cannot contribute to the presented frame.
- When new sector data arrives, the floor keeps the last covered frame
  instead of publishing a camera-only prefetch of the old data.
- Sector streaming and floor composition lend each other unused build
  time within the existing per-frame allocation.
- Ground input in followed view truncates the native inverse projection
  before selecting a cell, including clicks on shared cell edges.
- Gameplay runs the native resident-sector Init/Enter/Exit hooks separately
  from terrain streaming. Save/restore preserves which hooks have run.
- Actors remain simulated across the resident window; their visual rigs are
  built near the viewport unless an off-screen corpse consumer needs one.
- Simulation and pointer dispatch share the live scene's millisecond sample.
  Pointer events choose their mode by press age; the independent moving poll
  cannot turn a stationary hold into a new destination.
- Blocking world input does not freeze the pointer clock, including during
  controlled-clock replay.
- A point command reissued on button release uses the release position, not
  the last delivered mouse-motion position.
- Water and reflection use the native cell-local UV tiles. The renderer
  selects the animation layer from the same millisecond clock as simulation.
- Exterior daylight leaves water surface RGB untinted; reflections retain
  their separate additive blend.
- Actor rendering projects the simulation's original integer coordinates
  for placement, orientation, and support height.
- Floating quest signs follow the posed head rather than the actor's
  picking rectangle. The native 20-unit billboard and additive pulse
  use the current scene clock and actor reference.
- Dialogue choices use the unhighlighted native color until hovered;
  keyboard and controller navigation still show the focused choice.
- The dialogue atlas preserves the original bitmap colors in zero-alpha
  texels so filtered glyph edges use retail's luminance.
- The portrait life gauge has bounded full, partial and empty states. The HUD
  check also covers returning from partial health to full health.
- Portrait sprites sample the inclusive native atlas bounds and far-edge
  half-texel bias.
- Ordinary item previews use the native unlit texture pass, independent of
  world daylight.
- The experience track and its partial fill share the same screen anchor.
- The taskbar sundial uses the native linear filter for the disc and mask.
- The owned gameplay cursor is drawn into the game frame; platform windows
  keep the OS cursor.
- Engine-owned schema-17 Save and fresh-process Load/Continue, with candidate
  validation before replacing live state and atomic save-file replacement.
- Older art rows without recovery timers are rebuilt on restore. Their missing
  cooldowns restart ready; this does not reconstruct an unknown historical timer.
- Retail-backed main menu, loading screens, taskbar, portraits, help, journal,
  compass, world map and held TAB/middle-mouse local overview.
- Owned-instance backpack grid and class equipment panel using the existing
  equip/unequip/drop commands. Retail artwork is read on demand from the install.
- Sector streaming, source-keyed texture caches, shared model decoders/textures/
  clips, bounded rig construction and off-screen pose culling.

The checkout contains widescreen menu art. It also contains Armalion-specific
readers and checkpoint checks; those checks do not qualify either full prerelease.

## Verification and reproduction

On December 4, the corrected `underworld_glorb_check`,
`underworld_guard_class_check` and `save_restore_check` passed. The original
public baseline `6c8cfaf` failed the Quest 12 fixture as noted above.
The latest four-pair Linux Gold comparison with the owned FreeType cache
admitted all four 1024×768 Bronze Seraphim pairs. HP, support and motion matched
at all four; the two middle hero positions differed by `(1,2)` native units
and every pair had unmasked RGB differences. Exact frame equality remains open.
The Gold admission, Android staging, pointer and action strip checks also
passed on Linux. They do not cover a revoked grant on a physical phone.
The cooldown check also advances an active spell after loading, then loads
the new save with the exact remaining time. It does not repair saves already
written with mismatched cooldown values.

The December 5 snapshot checks passed the mounted Underworld route through
Quest 37, the ordinary pickup-walk control, and the mounted and opening-route
save/restore checks. The save-state check exercised its expected refusals.
Both owned Armalion builds passed the separate write/read checkpoint test.
The broad Sacred run still reports failures that reproduce on the previous
public baseline and checks that need separate Armalion media or private
fixtures. The focused reruns establish the two snapshot fixes. Full-suite
and release qualification remain open.

The November 28 run recorded 135 passing headless checks, two expected refusals
that needed additional owned fixtures, and three passing graphical checks.
Those are historical results, not a pass count for the current tree. To check a
specific change, select its owning check and its caller rather than quoting that total.

Supply a writable artifact directory outside both checkout and owned install:

```sh
sh run.sh --checks --install=/path/to/owned/sacred \
  --output-root=/path/to/private/check-runs --profile=headless --jobs=6
sh run.sh --checks --install=/path/to/owned/sacred \
  --output-root=/path/to/private/graphical-runs \
  --only=ui_windows_graphical_check,script_presentation_check,native_recovery_glow_check --jobs=1
```

Graphical checks require the installed graphical runner prerequisites and use
Dummy audio. They do not prove audible playback. The full graphical set also
requires a separately owned hero-death input; it is not supplied in this repo.
See `checks/README.md` and individual check headers for each input contract.

## Known limits

- Performance remains above the target frame budget in parts of traversal;
  sector entry and some simulation work can stall. Deferred rigs may appear a
  few frames after entry. Frame sampling now separates wall-clock intervals
  from capped engine deltas and reports memory/process provenance.
- Backpack anchors persist through Save/Load. The inventory checks cover legacy
  anchor migration, overlapping-anchor refusal and selected equipment slots.
  Complete socket, tab, gold and class-specific behavior remains unverified.
- On Linux, the title menu played track 6700 and delivered audio through
  PulseAudio. Combat and ambience mixing and timing against retail remain
  unverified. World-map annotations, character selection, campaign branches
  and Irritation effects still need comparison.
- Multiplayer, retail world-save interchange and executable mods are not supported.
- For the LGP reference, generate the
  [owned FreeType cache](https://github.com/openheilig/tools/tree/main/formats#lgp-dialogue-metrics-and-glyphs)
  for dialogue metrics and glyph coverage. Without it, layout and drawing use
  Godot's font backend. Native glyph coverage alone does not certify composition
  or frame equality.
- No check count or local screenshot establishes 1:1 retail frames, chronology,
  audio, RNG order or complete-game equivalence. See `parity-ledger.md`.

Private workflow plans and capture infrastructure are not prerequisites for
running this authored source. Older planning documents describe historical work
and must not be interpreted as current acceptance evidence.
