# checks — single-purpose gates

Each script here answers one question against the retail install and exits 0
or 1. They are meant to be run, not read for narrative: a check that passes is
a fact, and a check that fails is a bug report.

```
godot --headless --path . --script res://checks/<name>.gd
```

Every one states its own question and command line in its header comment.

## Focused, visible verification

Use the scoped runner for maintained verification, rather than trusting exit0
alone. It requires an explicit owned install and a private artifact root outside
both the checkout and install. This selected batch does not qualify the suite:

```sh
sh /path/to/engine/run.sh --checks \
  --install=/path/to/owned/lgp-install --output-root=/private/check-runs \
  --only=native_recovery_glow_check,compose_check,game_session_check --jobs=2
CHECKS_TEST_TMPDIR=/private/check-test-tmp \
  python3 -m unittest discover -s /path/to/engine/tools -p test_checks_runner.py
```

Create an explicit writable test scratch directory outside the source checkout
and owned install; `CHECKS_TEST_TMPDIR` (or explicit `TMPDIR`) is required.
Controls refuse implicit/system `/tmp` scratch and clean only their own unique
child directories. The runner respects `GODOT` or explicit `--godot=EXECUTABLE`;
ordinary launch retains the same environment-selected executable.

`--only` accepts exact `_check` stems (repeatable or comma-separated), not
substring matches; unknown/duplicate names and names outside `--profile` refuse.
Profiles are `all`, `headless`, `graphical`, and `protocol` (authored
`scenario_checkpoint_check` and `quaternion_control_check`). With no selection,
`--checks` still selects **every** check, including known failures. Graphical
consumers include `campaign_lighting_check`, `gamepad_input_check`,
`script_presentation_check`, `hero_death_check`, `native_recovery_glow_check`
and `ui_windows_graphical_check`.
They use Forward+/Vulkan and qualified atomic
`xvfb-run -d`, with explicit Dummy audio; there is no unsafe `-a` or
dummy-headless graphics fallback. Dummy audio is recorded in the scope and
does not qualify playback; isolated graphical component checks do not need a
desktop ALSA device. Unexpected audio errors are still failures. Full selection
requires the actual current absolute encounter snapshot passed after `--`, as
`-- --hero-death-input=/private/current-before-death-snapshot.json`, described
below. The runner checks its existence; the real consumer admits its
contract and owned-install compatibility. It does not synthesize a fixture.

`START` and `DONE`/`FAIL` report every process and its log. Each fresh `checks-*`
run contains `summary.json`, per-check `process.log` (complete combined stdout
and stderr), `result.json`, and private HOME/XDG/TMPDIR/output directories.
JSON records exact commands, selected/not-selected scope, source hashes
(including dirty authored source), executable hash/version, install path,
exit code, diagnostics, timeout and observed duration. Selected checks alone
contribute verdicts: excluded checks are not PASS. Nothing asserts an ordinary
player-route, native parity, or replacement full-suite qualification.

Defaults are strict: **SCRIPT ERROR/ERROR fails even at exit0**. For an
intentional negative input, explicitly repeat
`--expect-diagnostic='NAME_check=ERROR: exact diagnostic line'` once per expected
occurrence. The policy belongs only to that selected check and must match the
whole stripped diagnostic line; a missing/extra occurrence or any other error
fails. SCRIPT ERROR assertions cannot be admitted as expected refusals. An
expected refusal remains visible as `EXPECTED_REFUSAL`, not PASS; nonzero exits
and timeouts always fail. There is no automatic policy or known-failure
exclusion. A successful classified run can exit0 but its summary separately
counts expected refusals.

`--timeout=300` is the default per-check deadline. `--jobs=1` is the default;
bounded `--jobs=2` through8 runs only headless checks concurrently, each with
isolated user scratch. Graphical checks remain serial within the run and own
atomic Xvfb displays across runs. Timeout termination targets only the child's
owned process group. **All consumer arguments must follow `--`**; options before
it are parsed strictly, so a typo such as `--onyl` refuses before any process or
artifact creation, rather than silently running the suite. For example,
`-- --pe-exe=/path/to/owned/Sacred.exe` forwards that raw consumer argument.
The explicit install cannot be overridden through forwarded arguments. Known
Main/Drive output flags must use private relative or `user://` paths, never
absolute external paths, `res://`, or parent traversal. Relative paths resolve
in that check's owned working directory. A forwarded Drive/shot request with no
explicit output receives a private per-check `--drive-out`, not Drive's shared
legacy `/tmp` default. Ordinary scenario captures retain their separate runner.


**Historical bounded qualification, 2026-10-10:**102 component scripts complete:
99 headless and3 actual Forward+/Vulkan consumers;27 Python scenario regressions
pass. This is component/source qualification, not native frame/audio/C5 parity.
The headline/fade/cinematic framebuffer check requires Xvfb and the shipping
renderer; `run.sh --checks` launches that check graphically rather than claiming
dummy-headless pixels as proof. The actual CLI paused-help/continuation surfaces
are separate private acceptance captures, not implied by the component total.
Twenty-two intentional negative-input diagnostics are retained and classified;
exit0 with unexpected script errors is a failed qualification.


~~**All 43 pass, and every one needs nothing but the retail install** —
measured by running the loop below end to end on 2026-08-25.~~
**STALE since before 2026-09-01:** `clip_layout_check` is RED on master —
`HORS_DYING_A.GRN`, its own pinned sampled-variant entry, refuses to
decode (`Models.clip: entry … not a walkable motion entry`), failing the
check's line-94 assert. Stash-proven pre-existing: identical failure on
the tree before the interpolation commit (2d52ff6) touched either file it
did. Logged as an open decoder defect (findings row 1220,
open-questions.md); everything else in this directory passed the loop the
last time it was run end to end. The lesson this file itself teaches
applies to its own claim: a README that describes a gate as green hides a
gate that has gone red.

**2026-09-07, latest:** consolidated run **51 pass, 0 fail** (finding 1235).
The earlier **49 pass, 2 fail** result is superseded: the explicit animation
record format flag replaces the count-zero heuristic that refused
`HORS_DYING_A.GRN`. Both `clip_layout_check` and `fx_hybrid_clip_check` now
pass. The stale total-coverage assertion was removed; discriminating sampled,
hybrid-merge and variable-count layout assertions remain.

**2026-09-21, latest:** **55 pass, 0 fail** after shared composition and
actor shape/lighting repair. `affine_skin_check` rejects lossy TRS transport
for the actual wolf's sheared bones. `dynamic_support_check` covers authored admission,
including lowest-set-bit precedence, raw-zero hiding and independent base
emission. Separate Forward+/Vulkan smoke runs exercise actual occlusion,
same-cell ordering, hide/restore, full view re-entry and sector unload/revisit.
Those rendered checks are not implied by a headless pass.
Actor validation also uses a guarded native matrix oracle,
topology-grounded native normal comparisons, GPU normal readback, and twelve
inspected wolf idle/walk/run poses. A whole-scene score cannot substitute for
these checks: the default benchmark contains no wolf.

The obsolete family/rectangle `interior_swap_check` and
`footprint_bind_check` were removed with that renderer.
~~`door_transition_check` qualified the production door handler.~~
**2026-10-06 correction:** that handler still synchronously teleported from a
rectangle/nearest-floor guess. It and its implementation-only check are removed.
`navigation_command_check` rejects pre-tick door/stair displacement; support
and boundary checks exercise actual collision-swept travel, resolved facing,
same-cell/fractional arrival, rejected goals and direct/live contact parity.
`actor_admission_check` catches an unprivileged actor crossing a native class2
blocker while retaining actual class0 movement. Native privilege/effect and
coordinate-override branches remain unqualified. Nonfocus support controls
use admitted authored door/STEP cells, distinguish relation-only ordinal
retention, verify actual exterior draw phases and snapshot identity, and keep
focus raw trigger state unchanged.

Ordinary KiTalk consumers in `talk_command_check` and `dialogue_check` cover
stored integer XY (not float32 cell-adapter truncation), retained raw final
targets, primary handoff before secondary travel, and movement failure versus
explicit supersession. The session consumer uses the installed novice binding;
the arithmetic traversal control mounts an open admission grid. Pending talk
and queued/active dialogue ownership must survive JSON restore. These controls
do not establish native A* tie ordering, the exact approach trajectory, or
source-frame/elapsed cadence parity; they never fit an endpoint or shrink the
body-table radius.
The ordinary clear-ray consumer checks actual Sim displacement before/after
the near-cell path branch and a blocked adjacent corner that must retain
obstacle routing. The authored creation and departed-cell history consumers
catch their distinct integer-position mistakes; elapsed replay preserves the
exact path cursor and residues across JSON restore. These checks do not
substitute for the unchanged native timeline or strict full-frame comparison.
`player_input_release_check` moves the installed hero on actual support, holds
and releases real Input state, then requires a new short-click destination to
physically arrive under repeated Main hardware reconciliation. It retains the
held negative and released winddown; the complete consumer fails before the
live-intent guard and passes after it. Earlier incomplete owner fixtures are
not causal evidence.
`dialogue_pause_input_check` consumes the installed acknowledgement, pauses the
actual input owner, releases behind the menu and activates Continue. Its real
JSON save/restore retains source pause/FIFO and rejects stale acknowledgement;
hardware-up reconciliation cannot clear a currently held or visible source
dialogue. Neither isolated control qualifies ordinary cold process Load.

`game_session_check` roundtrips the actual native float recovery timer and
rejects missing, nonnumeric, negative or nonfinite timers without replacing
live owners. Constructor defaults are not an all-integer save schema.
`hero_death_check` is a graphical Main consumer: pass
`--hero-death-input=/private/current-before-death-snapshot.json`. It requires an
actual current encounter capture and its owned retail install; no fixture or
asset is bundled. The check activates normal Continue after cold admission,
observes source recovery, then checks next-tick support/cutaway, once-only
gold/history and cold/repeated-death continuation. `run.sh --checks` routes it
through Xvfb/Forward+, not dummy-headless presentation.
The recovery consumer waits for the real armed robber's native retirement
before its cold candidate, so a container missing saved equipment revision
history cannot pass merely because every corpse is still live. Pickup controls
use actual carried retail instances, session drop and source LOS/class-remap
owners; source-ref0 geometry/debug items are not pickup fixtures.
`actor_fx_pick_check` builds the existing shared model/FX painter entries and
requires the real model rectangle to survive a preceding corpse-FX command.
Target picking selects packet kind before accessing model/capture fields;
corpse FX remain in the painter stream but are not creature interaction boxes.
`ambient_callback_check` executes both installed sector50,38 FillSector records
and verifies that a pre-bound consumer draws from the current committed stream
after each population boundary. It fails if the session replaces the ambient
owner or leaves a consumer on an old RNG state.
`native_recovery_glow_check` exercises the real ModelCanvas on Forward+/Vulkan:
zero-alpha RGB adds once; overlapping channels add in encoded space and clamp;
nonuniform UVs repeat; nearer geometry occludes; retirement restores the base.
Native partial-alpha body pixels retain encoded MIX/coverage, including cutout
pixels with additive RGB and alpha0. The test reaches the paired GPU conversion
and mesh-instance target tag, not merely a standalone overlay pointer.
`run.sh --checks` runs it graphically. Current qualification is single-sample;
native raster/equal-depth/per-write integer rounding remain separate limits.





**2026-10-07, historical:** the integrated explicit-LGP/Gold RUS2.28 PE run returns
**95 pass, 0 fail**. The earlier94-pass/1-fail contact run crossed an actual
class2 obstruction; the contact fixture now uses an admitted contiguous
approach while retaining its physical displacement/direction assertions.
Real graphical input keeps blocked-destination refusal separate from admitted
short-release travel, requires direct physical motion, then checks release
quiescence. FIFO/raw-admission/current-color lifetime,1280-frame pan/reverse and
full-per-quad culling controls require Forward+/Vulkan and remain separate from
the headless total. None certifies frozen native C1/C2 or full-frame parity.

**2026-10-09, latest:**101 component checks complete with exit0 and no unexpected
script/assertion/runtime errors. Four checks intentionally retain refused-input
diagnostics; the suite is not qualified by hiding all stderr. The native novice
check now uses installed quest1's real creation/Goto route and saves on both
sides of the doorway. Native wear checks cover actual default headwear,
definition/descriptor aliases, wrong bodies, unknown payloads and missing bones;
the two standalone composition roots are freed after their controls.
The graphical dense six-pixel pan/reverse fixture now passes1280/1280 frames,
with at most two owned generations. Independent per-tile submission compares
whole compositor/display frames against batched A/B/A opaque/alpha ordering.
`sector_scheduler_check` runs the installed six-NPC Enter body. It checks disk
restore, unchanged actor count and ID watermark on same-sector load, sector exit
and re-entry, and refusal of unsupported hooks or malformed lifecycle data
without replacing live state. The rendered CLI load/walk keeps 13 actors
and all 12 NPC views. Native C1/C2, ordinary save/load UI and the complete
approved C5 reward/equipment continuation remain unqualified.


This file used to say that `pax_check` was the exception, needing a
third-party `$SACRED_CHARS` corpus and exiting 1 without one. That stopped
being true when the check was rewritten to read the install's own
`templates/hero00.ptx` … `hero07.ptx`, which are `.pax` files in all but
extension; see that check's own header for why a template *is* a savegame.
`$SACRED_CHARS` is still honoured when set, as an EXTRA corpus. The claim
here outlived the code by long enough to be worth naming: a README that
describes a gate as conditionally red hides a gate that has gone green.

```
for f in checks/*_check.gd; do
  godot --headless --path . --script "res://$f" || echo "FAILED $f"
done
```

## Inventory ownership and menu music

`inventory_grid_check` exercises retained backpack anchors, fresh Save/Load,
legacy schema17 migration, malformed/overlapping input refusal, self-overlap
moves, and full-pack pickup/unequip with no lost instances.
`inventory_window_check` drives the real backpack/doll controls, including
non-first-fit placement, close/reopen retention, clicked ring slots and
requirement/class-slot refusal. `main_menu_check` checks MENU_ADDON playback
and submenu continuity through the existing music bus. Graphical inventory
art is covered separately by `ui_windows_graphical_check`; Dummy audio is not
audible-output qualification.

`campaign_lighting_check` captures both campaign screens and checks that
selecting a hero lights that figure without changing an unrelated figure, and
that the authored reflection contributes to water pixels but not cave walls.

## Retail cursor contract

`cursor_check` checks runtime texture-name resolution, complete logical quads,
weapon/service priority, signed map offsets, held-image replacement and glow
suppression. `hud_gameplay_check` verifies cursor admission does not cast, draw
RNG or change saved state. Inventory and map checks exercise their actual cursor
owners. `ui_windows_graphical_check` additionally renders action/attack/dialogue,
map and held-item cursor frames under Forward+/Vulkan and checks visible texels
at source-derived hotspots plus the positive-glow pass. This is source/renderer
proof, not a native gameplay/raster comparison.
`cursor_target_check` uses authored overlapping render rectangles with real
session actors and an actual art cast: left-click, hover and right-click must
choose the same closest enemy, with tracked-target fallback preserved.
Graphical checks also keep the software pointer above an embedded modal and
verify that freeing its owner restores the previous mouse mode.

## `check.gd` — why the base class exists

A failed `assert()` halts the script but leaves the SceneTree running. The
check then hangs without printing a result. One run took 280 seconds and was
mistaken for a slow check (findings log row 745).

`check.gd` arms a failsafe on the first processed frame: reaching a frame at
all means `_init` returned without finishing, which is exactly what a failed
assertion looks like, and the run exits 1 immediately.

**An assertion outside `_init` must use `expect()`, not `assert()`.** A mutation
test on 2026-08-15 exposed the difference. A failed `assert()` inside a helper
function does not abort `_init`: Godot prints `SCRIPT ERROR`, the function
returns, and `_init` goes on to print its OK line and exit 0. The check reports
success while its assertions fail on screen, which is worse than the hang this
base class was written to fix, because a hang is at least visible. Eight
assertions across four checks sat behind that hole, including the BEAR/WOLF
spot checks that exist precisely so a human recognises a wrong result.
`expect()` records the failure and makes `finish()` exit 1 whatever code it is
handed.

Two rules every check follows, both learned by measurement:

1. Call `super()` as the **first** line of its own `_init`. GDScript does not
   call a base `_init` when the child defines one; without it the failsafe is
   never armed and the hang comes straight back.
2. Exit through `finish()`, never `quit()`. `quit()` leaves the failsafe armed,
   so a *successful* run reports exit 1.

Enforcing rule 2 by overriding `SceneTree.quit()` was tried first and is not
possible: this project treats the "overrides a native method" warning as an
error.

## Related

The byte-for-byte parity harness lives in [`../parity/`](../parity/); the
one-shot investigations that preceded these gates are in
[`../probes/`](../probes/).
