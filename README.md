# OpenHeilig — engine

An open reimplementation of the *Sacred Gold* engine on Godot 4.7.

It reads **your own retail install** at runtime. No retail archives, executable,
textures, models or audio are bundled as game resources; without a legally
obtained copy of the game it does nothing. The documentation screenshots below
depict retail artwork; they are not runtime assets or an asset licence.

## Status

**Playable early alpha.** One bounded Seraphim opening route was tested through
movement, dialogue, quests, combat, generated loot, equipment, and Save followed
by Load/Continue in a fresh process. This does not establish complete campaigns,
all class tutorials, or retail parity.

The **December 5, 2026 source snapshot** extends the played Ancaria route
through Treville and Wilbur to Prince Valor’s Quest 44 audience. The played
Underworld route reaches Percy’s Quest 32 and cold-loads the named autosave
with the same twelve enemies. Mounted checks exercise later Underworld quests
through the volcano and toward Fingoniel. See the [development status](docs/development-status.md)
for the observed routes and the [parity ledger](docs/parity-ledger.md) for the
remaining comparisons. The gallery shows the November 28 builds.

**PS Vita experiment (December 6, 2026).** A patched Vita3K build reached the
Seraphim opening dialogue and HUD. The chapel and character models remain
unrendered because the Vita renderer lacks the required shader and offscreen
3D support. The builds and evidence are archived privately. Vita work is
parked, and physical hardware testing remains open.

## Screenshots

Actual OpenHeilig frames captured with Godot 4.7.2 and an owned Sacred Gold
install. The capture notes identify the build and platform for each image;
none is a native-retail comparison.

<details>
<summary>Show screenshots</summary>

![Seraphim inside the chapel with the Linux gameplay HUD](docs/screenshots/seraphim-chapel-linux.png)


**Inventory and equipment:** the public snapshot's backpack grid and paper doll.

![Backpack grid and equipment paper doll open over the chapel scene](docs/screenshots/inventory.png)

**Seraphim opening dialogue on Linux:**

![The Seraphim opening dialogue over the chapel scene](docs/screenshots/seraphim-opening-linux.png)

**Qualcomm Android private preview:**

![OpenHeilig main menu running on the Qualcomm Android test device](docs/screenshots/qualcomm-android-menu.png)

![Seraphim outside the chapel with touch controls on Qualcomm Android](docs/screenshots/qualcomm-android-gameplay.png)

</details>

[Capture provenance and media notice](docs/screenshots/README.md).

## Coverage

Backpack positions now survive a fresh load, including an item deliberately
placed away from its first available slot. The title menu selects `MENU_ADDON`
and keeps it playing when a submenu opens. Exact mix, timing and complete UI
coverage remain unverified.

| Area | Present in this snapshot | Not yet established |
|---|---|---|
| Retail resources/world | Runtime readers, sector streaming, terrain/statics, interiors and native-style floor composition | Complete scene breadth, actor visibility and strict full-frame parity |
| Models | Granny meshes/poses/animation, equipment rendering, all eight class body mappings including native Vampiress day body | Complete action/equipment/form selection, opening chronology or all class tutorials |
| Movement | Click/direct-held commands, elapsed-time native integer movement, actor registry, path windows and camera follow | Complete Gold admission and frozen native C1 chronology |
| Character/session | Template-derived HP, item instances, progression commands and content-bound state owner | Complete authoritative equipment/stat/action state |
| Combat | Ordinary six-robber quest9 melee/death/reward/natural-generation route, with once-only source callbacks | Native cadence/arts, strict presentation and full encounter coverage |
| Inventory | Owned-instance backpack grid, class equipment panel, equip/unequip/drop and model previews | Complete tabs/socket/gold controls and exact clicked-slot assignment |
| Scripts/dialogue | Installed tutorial/NPC callbacks, ordinary actor-pick/talk approach, source FIFO and durable acknowledgement presentation | Complete campaign/task lifecycle, quest encounters and full native chronology |
| Persistence | Schema17 engine JSON; ordinary Save/Exit, fresh Load/Continue and transactional refusal paths | Retail save interchange and native continuation equality |
| HUD/audio | Retail-backed taskbar, portraits, journal/compass, world/overview maps, recovery indicators, music and script speech | Complete presentation/annotation coverage and audible native chronology |
| Menus/movies | Retail-backed main-menu and loading-screen presentation, campaign/load/options flows and explicit movie playback | Complete character-selection/cinematic coverage, menu audio and all retail effects |
| Mods/cache | Data-only whole-file profiles, exact identity, early mounting and source-keyed derived texture caches | Record merges, media replacements, executable mods or hot reload |

### Verification

November 28 snapshot preparation passed **135 headless checks**, with two explicit
fixture-dependent expected refusals, plus three graphical checks. These are
bounded component/integration results, not full-campaign or retail-parity
acceptance. Private fixtures and retail input are not distributed.

### Recent desktop changes

- The camera and ground clicks use native integer coordinates. Point commands
  use the release position; modal UI does not reset the pointer clock.
- Resident sectors run authored lifecycle hooks independently of terrain
  streaming. The floor keeps the previous covered frame until the next one
  is ready, and off-screen actors do not require immediate visual rigs.
- Water and reflections use cell-local coordinates and the simulation clock.
  Dialogue text, portrait gauges, taskbar hints and the sundial received
  separate rendering fixes. These do not establish whole-frame parity.

### Biggest gaps

- **Content breadth:** classes, creatures, encounters, script effects and quest
  chains beyond the tested opening need integration and playtesting.
- **Gameplay systems:** trade, mounts, most arts and full inventory interactions
  remain unfinished.
- **Presentation and fidelity:** map annotations, complete character/menu flows,
  audio mixing and matched retail behavior/pixels remain incomplete.
- **Performance/support:** sector-entry stalls and delayed actor rigs remain;
  Linux Forward+/Vulkan is the exercised environment, not a platform-wide promise.
- **Out of scope:** multiplayer, retail world-save interchange and executable
  mods. There is no defensible overall completion percentage.

### Next priorities

1. Continue ordinary Ancaria play from Quest 44 and verify the court portal’s item predicate.
2. Play the Underworld pirate and volcano handoffs from the cold Quest 32 save and compare them with the mounted checks.
3. Exercise both campaign endings and compare matched retail presentation, audio and timing. See the [remaining port plan](docs/superpowers/plans/2026-12-04-remaining-game-port.md).

## Start here

| I want… | Read |
|---|---|
| to run it | [Running it](#running-it), below |
| to read a retail format | [formats/](formats/) |
| the simulation — actors, movement, replay | [world/](world/) |
| the rendering — streaming, models, cursor | [view/](view/) |
| to prove a decoder is right | [parity/](parity/) |
| a gate that answers one question | [checks/](checks/) |
| how a fact was originally found | [probes/](probes/) |
| **why any of this is trusted** | [How correctness is established](#how-correctness-is-established), below |

## Running it

Use Godot 4.7.2 stable and your own compatible Sacred Gold install. The Linux gameplay reference uses Forward+/Vulkan.

```
godot --path . -- --install=/path/to/sacred
```

`run.sh` wraps this. Pass `--install` explicitly on a fresh checkout, or pick
the folder in the setup screen a windowed run shows when it finds no install
(Settings → Choose game data folder changes it later); later runs may use
`Sacred.find_install()`'s remembered path. Component verification
requires `./run.sh --checks --install=/owned/install --output-root=/private/check-runs`;
optional `--only=EXACT_check[,EXACT_check]` selects a focused scope. It retains
complete private logs/JSON, streams START/DONE/FAIL and rejects unexpected
diagnostics even at exit0. Consumer-specific fixture flags follow `--`.
Some checks require additional owned fixtures. `--layers` runs
`parity/verify.gd`; `--flags` lists parsed flags. See the tooling document
for corpus requirements and the limits of each gate.

To build the Windows x86-64 executable with matching export templates:
`godot --headless --path . --export-release "Windows Desktop" /path/to/OpenHeilig.exe`.
Keep the exported `.pck` beside the `.exe`. On desktop and Android, the
folder picker accepts an owned Linux or Windows Gold installation. For
Windows Gold, keep its original `Settings.cfg` at the install root or in
GOG's `__support/app` folder.

The path is remembered in `user://openheilig.cfg` as `install_path`, so later
runs need no flag. `main.gd` is the composition root: it resolves the install,
builds the readers, and dispatches on the CLI flags (`--grn=NAME` renders a
single model, and so on).

Class selection uses `--class=type_npc_zwerg` (Dwarf), or another supported
`type_npc_*` class directory. The selected class must have a matching retail
template, a mapped body model, and an authored `StartPosition`; startup exits
with an error instead of silently substituting another class. All eight class
body mappings now include the Vampiress's native day body, `VLADY_D.GRN`
(class/type 6). `VLADY_N.GRN` is her second form, not a ninth selectable class.
This does not establish day/night transformations or completed tutorials.
Selected-class dialogue bootstraps. The bounded Seraphim tutorial → novice
acknowledgement → quest9 transition now runs through ordinary UI and unchanged
frozen inputs; campaign breadth and native full-frame chronology remain unqualified.
`--fight=N` is now refused. The obsolete quest74 arithmetic encounter,
invented attack range/cooldown, constant damage and guaranteed-first loot path
are removed. A normal New Game run completes the unchanged21-input tutorial/
novice opening, fights all six original `tot1` robbers, naturally generates,
acquires and equips real instances, then uses visible Save and Exit controls.
The actual process exits0. Its final state is291XP/5000gold with the hero alive
at1HP, all six victims retired and both generated equips retained. Quest9
correctly remains running after six callbacks; no seventh call or completion
is fabricated. Fresh ordinary Load/Continue, real held/released travel and a
second same-slot Load/Continue preserve those consequences without duplicates.
This is bounded interaction/state evidence, not native full-frame/audio parity.
Wrong-profile/class/schema and malformed item-owner files refuse through the
ordinary Load control, preserving every live owner and complete paused state.
Sector NPC/wildlife births use canonical source ownership and derived profiles.
Release reconciliation reads live direct intent, not the last movement phase,
so a released held walk cannot continually cancel its next destination, talk
or attack. Native float32 press-age can still select destination rather than
direct mode; qualification must observe that branch without forcing the clock.


`--save=<file.json>` and `--load=<file.json>` use engine-owned session saves,
not retail `gameNN.pak` files. Schema17 saves carry hero class, progression,
realized item payloads, trigger/dialogue/NPC state, support identity, native
movement, sampled/requested controls, source references and once-only lethal
ledgers, corpse/FX lifetimes and recovery generations, sector lifecycle and
source command lifetime. Native recovery's `action104` is a finite nonnegative
float timer; restore rejects missing or malformed timers without replacing
live owners.
Ordinary startup and cold Load keep input/source time paused until the existing
world compositor has presented a complete floor frame and restored live FX are
admitted to that frame. Source recovery retains its admitted actor support
through the next simulation tick and applies the source-gated destination
cutaway; its derived profile is computed from the same committed full flags.
Retired actors keep their complete source identity and profile/equipment history.
Restore stages that saved revision history on a temporary item container before
validating retired profiles; it never substitutes revision0 or mutates live
owners to make a candidate pass.
Recovery action4 now draws the actual posed body/gear with the mounted native
glow texture; action5 uses its source-defined alternating timer bands and
action0 removes the pass. The actor-local overlay reuses the same mesh/Skin/
affine palette and persists no render resources or extra clock. Actual normal
mid-glow Load preserves the complete paused source packet before Continue.
Private model targets now bracket transparent drawing with encoded/linear GPU
conversion. Recovery adds encoded RGB while preserving body coverage alpha;
same-channel, saturation, partial-alpha and cutout controls exercise that path.
Current graphical verification uses Forward+/Vulkan. Other rendering backends
are not qualified by those results. Cold recovery checks and ordinary route
observations do not establish native
recovery-glow, complete generated-item appearance or full-frame/audio equality.
Consumed dialogue stores owned resource/callback identities, not rendered UI;
restoring a paused acknowledgement rebuilds its choices without replaying the
opening procedure or rewards. Fragment saves use schema8.
Motion clocks and replay elapsed intervals preserve exact float64 bits.
Older snapshots without those required fields refuse rather than guessing.
Launch with the matching `--class` and the same selected mod packages/content
when loading. Class/profile mismatches refuse before live state is replaced.
Older identity-less saves are refused rather than guessed into new numeric
definitions. For example, use `--class=type_npc_zwerg` for saving and loading
a Dwarf, and retain the same `--mod` selection.
The session owns both the current sector and canonical visited-sector history:
loading its current sector is not a new `Enter` event. Two fresh rendered CLI
load/walk runs preserve 13 actors, all 12 NPC views, next actor ID 14 and 119 HP.
Click movement still works. The earlier load bug added six NPCs from `Enter`,
not `Init`, raising the actor count from 13 to 19. Leaving and re-entering a
sector still runs `Enter`. This test is separate from the six-victim route
with naturally generated equipment and from native C5 equality.

Repeat `--mod=<directory>` to select data-only packages. A package's `mod.json`
declares an ID/version, exact-version dependencies, and logical runtime files:

```json
{"schema":1,"type":"data-only","id":"my-items","version":"1","dependencies":[],"files":{"pak/items.pak":"pak/items.pak"}}
```

Dependencies load first; explicit selection order resolves independent ties;
the last package wins a whole file. Startup prints order, winner, and
provenance. A directory without `mod.json` becomes one explicit
content-addressed package. An items-only mod retains the base `weapon.pak`;
sibling dependencies resolve independently.

The same resolver covers admitted archive, world, balance/script, resource,
and template data. Outside paths, user saves/config, and derived caches are
not redirected. Missing/cyclic dependencies, escaping or symlinked package
paths, executable plugins, invalid archive ranges, and over-budget `.bin`
replacements are refused. The script/table replacement ceiling is 64 MiB.
Record-level merges and new record namespaces are not implemented. Arbitrary
GDScript/PCK/native code is not supported; retail bytecode still refuses
unsupported executable behavior instead of pretending to run it.

Profile identity hashes full runtime data and executable-table inputs once at
startup, using bounded streaming reads. It is not a path/mtime shortcut:
same-size byte changes produce a new identity. This conservative startup I/O
has not been qualified as a performance guarantee. Mounted inputs must remain
unchanged for the session; changing content requires restart, not hot reload.

Windowed startup presents a retail-backed loading screen while an owned worker
hashes inputs. The main thread joins it before mounting the result; closing
during verification also joins the worker. Gameplay stays paused until the
initial world frame and restored effects are ready. Headless batch startup
remains synchronous.

Decoded terrain textures are cached under `user://tex-cache/v3/`, in the
format they are uploaded in: RGBA4444 for compressed type-4 tiles, RGBA8
otherwise, with the format recorded in each file's header. Entries are keyed
by the SHA-256 of the source texture bytes, so replacing an archive at the
same path does not reuse stale pixels. Truncated, wrong-sized or
unknown-format entries are discarded and decoded again from the archive.
Older `v1`/`v2` cache directories are deleted once. These are disposable
derived files, not bundled game assets.

To inspect an authored native motion rather than choose a clip by name:

```
godot --path . -- --grn=SERAPHIM.GRN --motion=2
```

`--motion=0..255` resolves the model header's motion reference through the
archive's kind-65 table and plays that clip. Missing references fail rather
than substitute another animation. Use it with `--grn`, without `--anim`.
This is explicit motion selection in the model viewer; gameplay's
actor-state/equipment-to-motion selection remains separate.

## Layout

```
main.gd        composition root and CLI dispatch; main.tscn is the entry scene
sacred.gd      the Sacred namespace: install discovery + a facade over formats/
iso_camera.gd  the isometric camera (owns a _process, so not a view/ file)
drive.gd       --drive=/--shots=: scripted input and timed captures
debug_overlay.gd  the F3 developer overlay (owns a _process, so not a view/ file)
movie_player.gd  media lifecycle controller (owns a _process; not in view/)
formats/       the runtime readers, one file per retail format
world/         elapsed-time simulation: actors, native movement/motion, walkability, replay
view/          rendering: sector streaming, Granny models, player, cursor
parity/        verify.gd and grnwalk.gd -- what the Python side is diffed against
checks/        single-purpose gates, all sharing check.gd
probes/        one-shot investigations, kept for reproduction
shaders/       encoded floor composition, spatial objects, actors and liquids
```

| Path | What |
|---|---|
| `main.gd`, `main.tscn` | Composition root and entry scene. |
| `sacred.gd` | The `Sacred` namespace: install discovery, and a facade re-exporting everything in `formats/`. Decodes nothing itself. |
| `formats/` | [The runtime readers](formats/), one file per retail format — pak, world, texture, regions, models, saves, script bytecode. |
| `iso_camera.gd` | The isometric camera. Not in `view/` — it owns a `_process`, which `view/` forbids. |
| `debug_overlay.gd` | The developer overlay: resolution, framerate, camera and mouse cell, player, sim tick, sector residency, draw calls and memory. **F3** toggles it; `--overlay` starts it shown so a `--shot=`/`--drive` capture can carry it. Hidden by default, so a run that never presses F3 photographs exactly what it photographed before. Not in `view/` — it owns a `_process`. |
| `movie_player.gd` | The asynchronous conversion/playback/return controller. Owns its per-frame lifecycle outside the passive `view/` layer. |
| `drive.gd` | `--drive=`/`--shots=`: plays a timeline of scripted input and captures at stated milliseconds. Speaks the retail autopilot's own `ms verb args` grammar, so one script drives both engines. Refuses `--shots=` at anything but 1024×768 — the only size retail can be captured at. Front-ended by `tools/drive/session.sh`. |
| `world/` | Simulation: one elapsed-time update per `sim.gd::advance()`, actor registry/state, native integer movement and authored motion controls, path windows, walkability, interiors and exact record/replay. |
| `view/` | Rendering and passive presentation: streaming, Granny/player/cursor views, rig placement and the inventory panel. |
| `parity/` | [`verify.gd` and `grnwalk.gd`](parity/) — the two scripts the Python side diffs against. |
| `checks/` | [Single-purpose gates](checks/), all sharing `check.gd`. Each answers one question against the retail data. |
| `probes/` | [One-shot investigations](probes/). How the facts in `research/` were found; kept for reproduction, not run in normal work. |
| `shaders/` | Terrain and object shaders. |

`world/` and `view/` are a checked boundary, not a convention: `parity/verify.gd`
holds a `LAYER_RULES` table and fails if `world/` touches the scene tree or
threads, or if `view/` names a simulation type or defines its own per-frame
entry point.

## How correctness is established

Nothing here is inferred from how it looks on screen. Every reader is checked
against an independent decode:

- `parity/verify.gd` prints the same facts as the Python `verify_ref.py` in the
  [tools](https://github.com/openheilig/tools) repo, so the two implementations can be diffed byte for
  byte. Two independent decoders agreeing is the evidence; one decoder looking
  plausible is not.
- `checks/` holds single-purpose gates, each answering one question against the
  retail data.
- The replay harness gates simulation changes on identical output.

Most component checks run headless and state their command in the header.
Display/audio probes, including `probes/movie_smoke.gd`, require an actual
graphical/audio run; headless success does not prove pixels or sound:

```
godot --headless --path . --script res://checks/floor_check.gd
```

## Related

This is one of three repositories:

- [research](https://github.com/openheilig/research) — what the formats are, and how each finding was
  established.
- [tools](https://github.com/openheilig/tools) — the analysis and extraction tools, and the Python half
  of every parity gate.

See [where work belongs](https://github.com/openheilig/research#where-work-belongs)
for the publication workflow and what stays in local evidence storage.

## Licence

See [LICENSE](LICENSE) for the MIT terms. They cover the authored source only
and grant no rights in Sacred, Sacred Gold, or the retail artwork in screenshots.

## Legal

Sacred and Sacred Gold are the property of their respective rights holders.
This is an unaffiliated reimplementation that reads data the user already owns.
The five reviewed gallery images illustrate the port. No retail game resources,
saves, traces or analysis artifacts are bundled.
