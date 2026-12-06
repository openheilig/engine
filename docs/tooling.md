# Tooling and verification

**Status:** Development-snapshot audit, 2026-10-05. Installed, mounted, exercised and release-qualified are different states.

## Dependency tiers

| Purpose | Required | Not required |
|---|---|---|
| Play the engine | Godot 4.7; Forward+/Vulkan-capable graphics drivers; legally owned compatible Sacred Gold install; working audio output for sound | Python, Node, AI skills/MCP, IDA, Ghidra, Wine, retail shims |
| Current media CLI/probe | User-provided `ffmpeg`/`ffprobe` with Theora/Vorbis support; graphical/audio run | Bundled codecs, converted retail video in the repository |
| Maintainer checks/captures | POSIX shell, `timeout`, Godot; Python/Pillow for image tools; Xvfb/xauth for isolated graphics; some tools additionally use NumPy or ImageMagick | Research databases or AI tooling for ordinary component checks |
| Retail oracle/reverse engineering | Owned runnable retail copy, appropriate local launcher and our rebuilt 32-bit shims; optionally multilib GCC, GDB, apitrace, IDA/Hex-Rays or Ghidra/JDK | A public copy of our private install, databases, captures or decompilation |

The exercised engine build is `4.7.2.stable.arch_linux.ed1daf0bf`, Linux, Forward+/Vulkan. Other platforms/backends/build strings are not implicitly qualified. Godot's import cache is regenerable, not published. On a fresh checkout import the project before standalone script checks:

```sh
godot --headless --editor --path /path/to/engine --import --quit
sh /path/to/engine/run.sh --install=/path/to/owned/sacred
```

Explicit install selection is the reliable public entrypoint. The engine then remembers it in `user://openheilig.cfg`; no developer absolute path or purchased assets are needed in `res://`. Python/AI tools are not part of this launch chain.

## Existing checks: how to run and what they prove

```sh
sh /path/to/engine/run.sh --checks --install=/path/to/owned/lgp-install
sh /path/to/engine/run.sh --layers --install=/path/to/owned/lgp-install
sh /path/to/engine/run.sh --flags
```

The check/layer wrapper forwards the selected install. These checks are currently **corpus-qualified component checks**, not universal tests against any edition. Some require the LGP data and its shipped `save/game01.pak`. The optional cross-build UI-table arm needs an owned Gold Windows executable:

```sh
sh /path/to/engine/run.sh --checks --install=/path/to/owned/lgp-install --pe-exe=/path/to/owned/Sacred.exe
```

Without `--pe-exe`, that PE arm reports SKIP, not cross-build success. Engine-owned check scratch and converted caches go under `user://`; do not commit or upload them. Individual checks can be run with `godot --headless --path /path/to/engine --script res://checks/NAME_check.gd -- --install=...`.

| Instrument | Valid proof | Invalid conclusion |
|---|---|---|
| Component checks | The named decoder/state/command invariant exercised by that check | Completed player journey or retail visual parity |
| Independent reader parity | Agreement on declared sampled inputs from two implementations | All fields/builds or complete gameplay |
| Record/replay | Repeated simulation intent/output and divergence controls | Native quest causality or correct rendering/audio |
| Windowed production smoke | The actual commands, frames and state observed | Other unexercised controls, paths or audible playback with Dummy/muted audio |
| `tools/verify_scenarios.py` | Strict full-frame engine repeats with one validated after-input state per required image | Native-retail equality or 0.0.1 completion |
| Tools `parity/start_scene_gate.sh` | Historical world-band regression ratchet | Zero pixel difference, HUD parity or a completed 1:1 reel |

The scenario gate is fail-closed: unknown/empty selections, incomplete loading, invalid state/identity, missing/stale/wrong-size captures, unmet per-shot expectations and any state/pixel mismatch fail with a nonzero exit. No flame budget, animation-time epsilon or advisory travel PASS is permitted. Existing scene/movement/render defects may correctly leave these workloads red; a repeat PASS is not certification of the selected native Seraphim route.

```sh
python3 /path/to/engine/tools/verify_scenarios.py \
  --engine-root /path/to/engine --install /path/to/owned/lgp-install \
  --output-root /private/scenario-runs --scenario click-walk-arrive
python3 -m unittest discover -s /path/to/engine/tools -p test_verify_scenarios.py
godot --headless --path /path/to/engine --script res://checks/scenario_checkpoint_check.gd
```

The current checkout is the default engine root. Install and private output roots are mandatory; no `godot-port` workspace alias or remembered install is used by this runner. It passes the prepared `LC_ALL=C`, `TZ=UTC`, `PYTHONHASHSEED=0` environment to both the version probe and engine subprocesses. Each run uses a unique private directory and input/output nonce. There is no `--check` mode.

Scenario/checkpoint schema 2 replaces the old pre-drive checkpoint completely. `--checkpoint-out=PATH` now writes an ordered envelope with explicit engine/install/content-profile/class/campaign/template identity, route, input timeline, shot list, declared still freeze and `captures`. `complete:true` is written only after every required PNG succeeds; a refused route may retain `complete:false` and its earlier valid capture pairs for private diagnosis, never qualification. Every capture carries requested `shot_ms`, actual `at_ms`, presented frame, completed input count, exact image basename and live state/session. Drive dispatches and flushes inputs before simulation/render and invokes the state callback immediately before saving that frame's image. Only input-free stills may declare `freeze_anim`; driven routes keep motion live. Per-shot `checkpoints` enforce explicit expected fields, required click consequences and final arrival/quiescence against live state. The walk workload also captures shot 0 to prove actual displacement from its observed pre-input state.

Direct engine scenario callers must supply `--scenario-run-id=UNIQUE_ID` together with `--scenario` and `--checkpoint-out`. Optional `--checkpoint-ref` consumes only a complete schema-2 envelope with matching identity/timeline and compares the corresponding after-input capture state/metadata; it is a state gate, not a pixel oracle. Old schema-1 files are refused, not migrated or aliased. Ordinary `--drive`/`--shots` use the same timeline; Drive now returns capture/error ownership to the caller, which exits nonzero on failure. All captures, logs and sidecars remain private, outside the checkout.

The GDScript codec check exercises persisted typed/packed state, exact floating-point round-trip, reference refusals and actual JSON-deserialized scenario admission. Validated integral shot values use one canonical integer lookup; undeclared/noncanonical checkpoint keys, fractional times and booleans are refused. Python protocol regressions exercise the real readers/comparators against authored non-retail fixtures, including inherited opening state, malformed identity/state, stale/missing output and RGB/alpha one-pixel mismatches. The pixel count uses exact per-channel maxima and a histogram, not deprecated pixel iteration or a brightness conversion. Scenario output uses full-precision JSON; state comparisons have no numeric epsilon.

The state reader independently validates mirrored session actor/quest values before type-preserving comparison. Captured dialogue bindings must match the case-insensitive cast membership, refer to a live registry actor unless deleted, and satisfy definition back-references. Multiple NPCs may share a definition; only its retained last-actor back-reference must have a non-deleted binding. Reference admission requires all ten schema-2 fields, including explicit nullable `freeze_anim`; an unrelated field cannot substitute for it.

Held-key durations start at actual input dispatch, not the requested timestamp: a positive sub-frame hold must reach the real held-action consumer even when its first dispatch occurs after the nominal deadline. The rendered, asset-free regression exercises actual `Drive` → `Input` → `IsoCamera` panning (not parsing/mocked events) and requires a graphical renderer:

```sh
xvfb-run -a -s '-screen 0 1024x768x24' \
  godot --path /path/to/engine --fixed-fps 60 \
  --rendering-method forward_plus --rendering-driver vulkan --audio-driver Dummy \
  --script res://tools/drive_held_action_check.gd
```


The start-scene ratchet permits nonzero disagreement, gates only the world band and can rewrite its tracked baseline on improvement. An existing-directory invocation is therefore not strictly read-only. Preserve its historical measurements; do not silently change the reference/baseline or call the ratchet a strict equality gate.

Boot time is measured with `tools/boot_bench.py`: ten windowed New Game launches to the settled world, median/min/max per `--boot-phases` line, plus counters for archive opens, archive reads and items-table builds. `--cold` evicts the install from the page cache before each launch; `--pack` exports the `Linux Desktop` preset (compressed binary-token scripts) once and runs that `.pck`. Wall clock varies by about a second between launches, so compare medians and treat changed open/build counters as the regression signal. It exits nonzero only when those two counters differ between runs.

Individual load pieces are measured without launching the game by `tools/load_bench.gd` (`godot --headless --path . -s res://tools/load_bench.gd -- --list`, then `--only=PREFIX[,PREFIX]`, `--repeat=N`, `--all` for slow cases such as a full profile rehash). Each case times one reader, decoder, compile graph (in a fresh process), session construction or `SectorView.load_region` with fresh per-repeat state, and reports median/min/max plus archive reads, KiB, opens and items-table builds. `loot.*` builds ground-item views and HUD weapon icons for 16 spread definitions; `fx.mount.*` mounts each spell/effect painter's textures (max is first use, median a warm display cache); `fx.frame.*` admits gunfire, hard-hit, teleport or ritual effects through their real painter `sync()` on a settled opening view and reports the CPU milliseconds per frame of state step plus floor command rebuild. A case that logs an engine or script error, or whose painter refuses, is reported as FAILED and the run exits nonzero. Headless runs use the dummy renderer: `texture.upload` needs a windowed run, `view.*`/`rig.*`/`loot.*` exclude real GPU work unless run windowed, and `fx.frame.*` never includes GPU draw time.

## Tools repository and private oracle boundaries

[OpenHeilig tools](https://github.com/openheilig/tools) contains authored readers, analysis helpers, capture drivers and shims. It is not a bundled runnable retail installation.

- Explicit-input readers and image analysis are the portable starting points. For example, `python3 TOOLS/parity/png_delta.py PRIVATE/retail.png PRIVATE/port.png --mae` analyzes existing frames without launching either game. Its rounded percentage can print `0.00` for a nonzero changed-pixel count; strict release acceptance must retain the exact count.
- `SACRED_INSTALL` and `SACRED_PORT` are used by some tools. They are **not universal overrides**, and the engine's install selection is its CLI/config mechanism. Several legacy wrappers still call through private `analysis/tools` aliases. Check the invoked script rather than trusting the old blanket fresh-clone promise.
- `look.sh`, `shot.sh`, `session.sh`, replay/follow/race drivers and probes launch processes and write output. Some legacy retail drivers also delete shared `/tmp` captures/logs, terminate `sacred`, change persistent retail preferences or use the private `play.sh` launcher. Do not run them as read-only health checks, concurrently against another owned oracle run, or blindly in public CI.
- Merely setting `TMPDIR` cannot redirect the legacy hardcoded capture/profile chain. The tools `drive/native_route.py` path now explicitly owns its output directory, passwd-based private LGP profile, actual game and Xvfb lifetime; it checks every required frame/state pair, event drain, final-input coverage and qualified bounded item/life witness. This does not silently modernize `look.sh`/`shot.sh`/`session.sh` or turn a complete capture set into accepted C0–C5. See the [native-driver contract](https://github.com/openheilig/tools/blob/main/drive/README.md#native-001-observation).
- Binary patch/save helpers can mutate their inputs or write executable outputs. `live/patch_1002.py --check` has an explicit no-write mode; its default does not. Read each header and retain originals before an intentionally mutating research operation.
- Ghidra/IDA rename, type, comment, open, import, patch and save operations are not read-only. A session-list reply is not a successful decompilation or a runtime witness.
- The Bevy and DLSS depth-export experiments are retired. Neither is required
  to run the engine. The [depth experiment](https://github.com/openheilig/research/blob/main/engine/dlss-depth-experiment.md) records the result; no converted media is bundled.

No automatic public CI, GDScript lint pass or complete standalone retail-driving setup is claimed by this snapshot. The [0.0.1 contract](milestone-0.0.1.md) requires a fresh-checkout and engine-only package qualification before release.

## Skills, MCP and optional research tools

| Tool/workflow | Audit evidence | Correct role |
|---|---|---|
| Godot + Xvfb | Fresh production input/render run exercised | Runtime and actual surface verification |
| IDA MCP | Mounted routes; session enumeration replied with no open database | Primary existing private corpus/Hex-Rays workflow once an owned database is opened; no new function-output proof from enumeration |
| Ghidra 12.1.2 + JDK 21 | Installed; prior process-local provider admission recorded in research finding 1385 | Optional independent native analysis, not redistributed |
| REA 3.1.0 | Installed CLI; no REA MCP routes mounted here; prior PE import succeeded but requested function timed out | Selective second opinion; not original-source recovery or replacement for our corpus. Do not repeat bulk imports/setup to claim progress. |
| graft 0.20.0 | Actual map covered one Python file, six symbols, eighteen edges | Limited source navigation; no GDScript coverage or engine gate. Queries may refresh local caches. |
| Context7 CLI 0.5.12 | Installed metadata; Context7 MCP not mounted | Optional Godot/library documentation; not evidence of retail mechanics |
| wigolo MCP | Not mounted here | A skill mentioning it does not make it callable; use available read/search sources instead |
| Godot AI/MCP 5.0.5 | Installed metadata; no mounted Godot route or required project addon integration qualified | Not a working editor/runtime dependency in this project |
| LSP/lint | No language servers configured for this assistant project; no GDScript lint executable qualified | Do not claim a lint/editor diagnostic pass. Use the real Godot import/runtime checks. |
| Stitch | Mounted, not exercised or needed | Not a retail engine/release verifier |

Process skills are useful procedure, not proof. Use research discipline and result/control/private-output rules; read current source and format documents before reverse engineering. The project's retail-data reader map was stale (it claimed no weapon reader despite `formats/weapons.gd`), so skill inventories must be checked against current files. Generic Godot recommendations for authored Resources, autoloads, GUT/gdUnit4 or avoiding pixel comparisons do not override this project's runtime `RefCounted` readers, existing check convention and explicit retail-parity contract. Do not install/upgrade or change persistent MCP/global configuration merely because a skill suggests it.

Optional-tool metadata and the earlier REA assessment are not fresh execution claims. The maintainer's installed software is not a dependency list for players. Public source does not contain the private credentials, databases or binaries needed for optional proprietary research workflows.

## Current qualification

The current development snapshot reaches the windowed Seraphim scene and accepts input; the `I` text panel is visibly reachable. That observation does not close ordinary talk, pickup/equip, save UI, canonical combat/rewards, movement/actor visibility or complete save continuation. Audio requires an actual audible or mixer-side witness, not a printed `playing=true` on a muted/Dummy run.

Observed on 2026-10-05: a fresh source checkout imported, then passed
`PASS=87 FAIL=0` with explicit LGP install and Windows Gold PE fixture.
A separate actual Forward+/Vulkan intro-media run produced two differing
decoded frames, mixer peak 0.537200 and one `extras-smoke` skipped return.
That is real media-component proof, not world→movie→world or audible
gameplay-event parity. The normal scene smoke was muted/Dummy and cannot
inherit the media probe's audio evidence.

Observed on 2026-10-06 after the oracle cutover: the complete component wrapper
returned `PASS=88 FAIL=0` with the explicit LGP install and owned Gold RUS2.28
PE fixture, plus16 Python protocol regressions and the GDScript scenario codec.
Native `continuous-native-08`/`continuous-restart-09` supply the actual recovered
reference journey, including a naturally generated/auto-equipped item and live
restart continuation. They do not make the engine's arrival/visibility/UI paths
qualified; the current real arrival scenario remains red.


The layer verifier was also exercised after publication cleanup:
`files=41 violations=0`, exit 0. A temporary forbidden scene mutation under
`world/` produced `violations=1`, exit 1, and was removed. The old scanner
printed violations but exited successfully; this false-green behavior is
corrected without weakening the boundary. Inventory presentation now lives
in `view/`; the self-ticking movie lifecycle controller lives at the root,
like the existing camera and debug-overlay controllers.

Qualification of **0.0.1** requires the selected authored C0–C5 Seraphim route, after-action state checkpoints, aligned full-frame retail presentation, actual audio and fresh-process save/load continuation, plus negative controls and inspected asset-free artifacts. Research tools and passing component totals cannot waive those requirements.

### Historical findings-log gate

The research ledger's shape checker currently rejects five older anomalies:
decimal-bearing slugs in findings 996/1129, missing paragraphs 1172/1173 and
the physical ordering of 1151 before 1150. New publication rows are validated
as four fields. Existing evidence is kept append-only; repairing provenance
requires tracing the original records, not silently renumbering, inventing
missing findings or pretending this checker passed.
