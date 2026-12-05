# OpenHeilig 0.0.1 qualification worklist

Audit of [milestone 1](https://github.com/openheilig/engine/milestone/1) against engine `ca37047`, research `79951e3`, and tools `094ee1d`. The milestone has six open issues and one closed issue. All 32 issue acceptance criteria are mapped below. GitHub state and milestone scope were preserved. This review used public source and documented evidence, with no new runtime tests or inspection of private captures.

## Scope and evidence

Qualify one ordinary-input **Ancaria Seraphim opening** on a declared Linux/Forward+/Vulkan configuration using owned, measured LGP retail data and the base profile. The four independent gates are content/state, chronology, full-frame presentation and actual audio, and interaction/persistence. Compare complete 1024×768 frames including actors, HUD and cursor. Deterministic aligned frames require zero unexplained differences. Record native timing and random variation explicitly. Keep raw captures, saves, traces and install data private. Scope excludes full campaigns and class coverage, multiplayer, executable mods, retail world-save interchange, and optional services or cinematics outside the frozen route. Windows Gold semantic cross-checks and Android results do not expand the release matrix. [Milestone contract][contract]

| Evidence | What it establishes |
|---|---|
| Frozen retail C0–C5 | The researched continuous run used ordinary inputs, killed two registered robbers, reached XP75/group2, naturally acquired armour 1535/type 6673, auto-equipped it with A, saved alive at 119 HP, then fresh-loaded and walked with the item and four callbacks remaining. A natural no-item run failed C4. These identities are observations for that run. [Native route][native] · [Native driver][driver] |
| Ordinary engine journey | The README records the 21-input opening, all six authored `tot1` callbacks, naturally generated equipment, visible Save/Exit and fresh Continue twice. Its final state was 291 XP, 5000 gold and 1 HP, with quest 9 still running. This demonstrates playable integration and idempotent continuation on that route. Retail checkpoint equality still needs a matched run. [Engine README][readme] |
| November 28 snapshot | 135 passing headless checks, two expected fixture-dependent refusals and three passing graphical checks, as documented for that snapshot. [Development status][status] |
| December 4 integration | PR #8 merged as `fab045dbf59f` and is in current engine history. Its PR body reports targeted ritual, save/restore, sector scheduler, graphical movement input, Mobile Vulkan spell rendering, main compilation and 69 scenario-tool tests. The full suite was explicitly not run. These targeted results include work outside the Seraphim release slice. [PR #8][pr] |
| December 5 snapshot | Public notes report focused opening, mounted and restore checks and the expected save-state refusals. The broad run still had failures and fixture requirements. The four-pair Linux comparison retained unmasked RGB differences in every pair and native-coordinate differences in the two middle samples. Treat historical, targeted and broad runs as separate evidence. [Development status][status] |

## Execution order

Follow the contract order for the earliest failing checkpoint. Run focused regressions as fixes land, then run one continuous qualification and release pass.

1. **P0 · #2** Pin the native reference and prepare the fail-closed C0–C5 runner. Use the existing authored native timeline. Extend its engine-side coverage where required.
2. **P0 · #6** Qualify C0/C1 visibility, arrival and movement chronology. Retain the first mismatching state and complete frame as the next debugging target.
3. **P1 · #3 → #7 → #5** Qualify authored talk, combat/item state and the save/restart seam on that same route. Use the existing implementation and add focused controls for evidence gaps.
4. **P1 · #1** Measure presentation, audible event chronology and runtime budgets on the declared hardware. Start instrumentation early and collect final results against the same matched route.
5. **P2 · #4** Qualify a fresh checkout and actual export after the route gates pass. Release notes and tagging come last.

## P0 · #2 — Freeze native route and fail-closed oracle

[Issue #2][i2]. Native route discovery is documented. Engine comparison and end-to-end admission remain release blockers.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **2.1 Actual retail C0→C5 with build/data/settings/random/state/timeline identity, held privately** | **Observed and documented.** Pin the authored reference and verify private evidence availability, build/content identity, recorded settings, state, RNG observations and timeline coverage before grading. Preserve unknown seed or timing fields explicitly. Keep the 08→09 successful pair and the 07 no-item control distinct. [Native route][native] · [Contract][contract] |
| **2.2 After-action checkpoints** | **Runner implemented.** Schema 2 validates ordered after-input state/image pairs. Verify C0 ready and each C1–C5 after-action checkpoint, including the frame/state after the last input and fresh-process continuation. The checked-in engine scenario set covers `spawn-settled` and `click-walk-arrive`. [Scenarios][scenarios] · [Verifier][verifier] · [Native driver][driver] |
| **2.3 Enforce expected state and outputs with fail-closed controls** | **Partial.** The verifier and native observer enforce identity, loading, required frame/state pairs and input receipts. Exercise unknown scenario, missing/stale frame or sidecar, lost input, unfinished loading, altered actor/quest/profile, and displaced actor/HUD against the full route. Retain explicit refusal receipts. [Verifier tests][verifier-tests] · [Native driver][driver] |
| **2.4 Compare complete frames and walking/combat chronology** | **Open.** Engine-only repeats and partial retail comparisons exist. Join real input, native/engine clocks, actions, actor states and complete frames for all checkpoints. Preserve every unexplained mismatch as a failure. No masking, pose freezing, actor hiding, cropping, post-alignment or advisory PASS. [Contract][contract] · [Development status][status] |
| **2.5 Publish authored descriptions and manifest, keep proprietary evidence private** | **Authored route published.** Research describes the witness and tools emit `m001-new` and `m001-load`. Version any additional authored checkpoint manifest with provenance and required outputs. Verify asset and private-evidence exclusion during #4. [Native route][native] · [Native driver][driver] |

## P0 · #6 — Opening visibility and travel

[Issue #6][i6]. Click/held travel and later arrival evidence supersede the original click-goal-only description. Strict C0/C1 equality is still open.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **6.1 Visible hero/NPCs with native support, layer, painter order and roof/wall admission** | **Partial.** The post-fix opening and exit comparisons have matched position/support/HP/motion there, with visible-frame differences. Record per-actor visibility, draw order, support/storey and wall/roof membership at ready, moving and arrived states. Fix the earliest mismatch in camera, movement, interior or view ownership. [Contract][contract] · [Development status][status] |
| **6.2 Continuous click movement, native camera/NPC chronology and actual arrival** | **Partial.** The ordinary engine run and movement controls establish interaction. `QuestCast.npc_goto` and `_apply_goto` give current code paths to inspect. Compare request → motion → arrival, camera follow and novice task phases on the frozen input timeline. Check destination/held branches, actual displacement, IDLE/WALK changes, support and stop point. [Quest cast][cast] · [Scenarios][scenarios] · [Native route][native] |
| **6.3 Full aligned 1024×768 opening/travel frames with zero unexplained deterministic differences** | **Open, measured failure.** The contract records 55,305 differing opening pixels and 229,257 at chapel exit in one strict comparison. The later four-pair comparison also reports differences. Resolve state/time mismatch first, then compare full frames at matched moving and arrived states with no tolerance waiver. [Contract][contract] · [Development status][status] |
| **6.4 No substitute hero, shortcut, post-alignment or hidden actor** | **Partial.** The normal Seraphim route and installed template are documented. Require the exact base profile, real input and complete viewport in the run receipts. Include misplaced-actor and HUD controls and inspect capture configuration for transformations or exclusions. [Engine README][readme] · [Contract][contract] |

## P1 · #3 — Authored talk and quest lifecycle

[Issue #3][i3]. The ordinary talk entry point exists and the positive Seraphim branch works in the documented route.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **3.1 Real approach and click open the correct conversation** | **Demonstrated on engine.** Preserve target identity for novice `res:17095` / creature 679 and confirm the intended authored binding on the actual actor, approach, range and opening. Add a friendly-click control if the existing checks do not prove the combat handoff is excluded. [Engine README][readme] · [Talk command][talk] · [Native route][native] |
| **3.2 Native accept/decline/cancel effects on quest, journal, compass and world** | **Partial.** The authored `exit01` path finishes quest 1, starts quest 9 and rebinds the novice to `auftrag09`. Compare exact journal flags, target and world effects. Exercise applicable decline/cancel/dismiss paths from equivalent pre-choice state and record which branches the authored dialogue actually exposes. [Native route][native] · [Engine README][readme] |
| **3.3 Identity and pending work survive streaming/unload and restart** | **Partial.** Talk snapshot/validation/restore and the documented fresh Continue are evidence for bounded paths. Check the same actor/handle, queued approach and durable movement/script work across an actual unload/re-entry and a cold load with pending work. [Talk command][talk] · [Session][session] |
| **3.4 Unsupported behavior refuses before mutation, without omitted or duplicate effects** | **Partial.** The positive route and repeat load are documented. Exercise an unsupported executed operation in the route's script path and compare authoritative before/after state. Replay cancellation/acknowledgement controls and verify the quest transition and side effects occur exactly once. [Script VM][script] · [Engine README][readme] |

## P1 · #7 — Combat, generated loot and equipment

[Issue #7][i7]. The demonstration description is stale. Ordinary six-robber gameplay now exists. Qualify the exact C3/C4 comparison rather than rebuilding the interaction path.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **7.1 Authored C3 cause, real foe/loadout/HP and action/range/cooldown/damage** | **Partial.** The native quest 9 `tot1` chain and the port's removal of the quest 74 demonstration and placeholder combat are documented. Trace the same native foes, loadouts, live HP, action/range/approach, cooldown and hit/block/damage receipts at matched state/time. [Engine README][readme] · [Native route][native] · [Session][session] |
| **7.2 Ordinary targeting, retaliation, demonstrated arts, death and reward/drop generation** | **Partial.** The engine route proves ordinary melee, deaths and generated loot. Align actual inputs, retaliation, animation/phase, route-required art effects, hit/death and generation chronology. Preserve any RNG, event or effect mismatch. [Engine README][readme] · [Native route][native] · [Loot rolls][loot] |
| **7.3 Pickup, inventory, equip/unequip/use and appearance/stat updates share owned instances** | **Partial.** Ordinary acquisition/equip, inventory controls and persisted equipment are documented. Trace the same generated instance through world pickup, carried and equipped state, applicable unequip/use, slot and visuals/stat changes, including after Continue. Compare the observed native worn relationship and ownership semantics at the corresponding C4 state. [Inventory panel][inventory] · [Engine README][readme] · [Native route][native] |
| **7.4 No fixed drop, fake HP/damage or completion, and no duplicated rewards on reload** | **Demonstrated for the bounded engine run.** The documented route retains quest 9 as running and preserves consequences on repeated Continue. For qualification, retain the native no-item C4 refusal, use live HP rather than eased display HP, compare the pre/post item census, and reload the matched successful C4 outcome twice. [Engine README][readme] · [Native route][native] |

## P1 · #5 — Transactional save and restart continuation

[Issue #5][i5] is **closed as completed** for the bounded engine functionality. Keep these controls in the C5 run. A closed issue does not certify the matched retail sequence.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **5.1 Ordinary post-C2–C4 Save, exit, fresh Load and Continue** | **Demonstrated on engine.** README records visible Save/Exit, process exit, fresh Load/Continue and further travel. Repeat on the same matched C4 sample used for qualification and record independent process identities and resumed input. [Engine README][readme] · [Development status][status] |
| **5.2 Coherent sparse IDs, clocks, items, equipment, quest/dialogue, triggers and pending durable work** | **Implemented with focused evidence.** Save-state covers sparse actor IDs and allocator watermark. Session restore and documented active cooldown continuation provide further coverage. Compare these owners and clocks before/after the matched run, including outstanding tasks and remaining callbacks. [Save-state check][savecheck] · [Session][session] · [Development status][status] |
| **5.3 Full validation before replacing state; malformed or wrong profile/class/schema is inert** | **Demonstrated for documented refusals.** The ordinary Load path rejects those identities and malformed item ownership. Recheck refusal against the exact release build and verify live owners, clocks and paused session remain identical. [Engine README][readme] · [Session][session] · [Save-state check][savecheck] |
| **5.4 Failed save preserves prior file and replacement is atomic** | **Implemented and partially exercised.** `SaveStore.save` writes a temporary sibling and renames it over the destination. The oversized-input control checks the old file hash after refusal. Add or run a scoped write/rename-failure control to cover the actual I/O error boundary and verify the previous file still loads. [Save store][savestore] · [Save-state check][savecheck] |
| **5.5 Repeat load never duplicates actors, rewards, quests or tasks** | **Demonstrated for route effects.** Second same-slot Continue is documented. At matched C5, compare actor/reference counts, item identities, journals, reward counters and pending task ownership across repeat loads and resumed travel. [Engine README][readme] · [Native route][native] |

## P1 · #1 — HUD, inventory, audio and runtime budget

[Issue #1][i1]. The interactive inventory and retail-backed HUD supersede the original text-only description. Measurement and parity are still open.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **1.1 Complete actionable route UI, owned carried/equipped filtering, retail appearance and recovery** | **Partial.** The public implementation has a backpack grid, equipment panel, portraits, journal/compass and recovery UI. Exercise all controls used on the frozen route with real owned items and match layout, appearance and stats. Use the actual art-recovery model with no invented mana pool. [Development status][status] · [Inventory panel][inventory] |
| **1.2 Actual native music/voice/effects and restoration, including the same-ID seam** | **Partial.** The contract documents PCM diagnostics for menu and woodland ambience. The frozen run lacked audio. Capture audible native and port route events, including speech/effects and return to the same track ID, and verify restoration after Continue. Record event ordering, timings and audible output. [Contract][contract] · [Audio tooling][audio] |
| **1.3 Full-frame actors/HUD/cursor and audio chronology match** | **Open.** The current comparisons retain RGB differences and the steady audio windows cover only a subset. Run full-frame and audible chronology comparisons on the same aligned route. Keep visual and audio failures independently visible. [Development status][status] · [Contract][contract] |
| **1.4 60 Hz target, p95 ≤16.7 ms, p99 ≤33.3 ms, no settled traversal stall >100 ms, feedback within 100 ms** | **Unqualified.** These thresholds are contractual. Measure actual presented frames and input/loading feedback on the declared hardware, renderer and route. Report percentiles and worst settled traversal stall. [Contract][contract] |
| **1.5 Record cache/process conditions, time-to-ready and bounded RAM/VRAM** | **Unqualified.** Record cold/warm process and cache state, time-to-ready, actual peak and settled memory/VRAM, and repeat/revisit/reload results. Measure real-time throughput separately from fixed-FPS recordings. [Contract][contract] · [Development status][status] |

## P2 · #4 — Fresh checkout and asset-free package

[Issue #4][i4]. This issue gates the release and tag after the route work above.

| Acceptance criterion | Evidence and remaining work |
|---|---|
| **4.1 Every C0–C5 gate and negative control passes on declared matrix** | **Open.** Declare Godot build, OS/GPU, Forward+/Vulkan, resolution, owned install/content, locale, settings, profile and run identity. Require all four independent gates on the continuous run, a repeat and cold Continue. Retain failing negative controls for lost input, wrong quest/actor/profile, unfinished loading and displaced actor/HUD. [Contract][contract] |
| **4.2 Fresh checkout and actual engine-only package run with owned install** | **Open.** Run each from a clean environment and exercise the ordinary route. Document dependencies, supported build/platform/locale and exclusions. Verify the exported package locates the owned install without needing private workspace configuration. [Engine tooling][engtool] · [Contract][contract] |
| **4.3 Audit reachable history and actual exported artifact** | **Open.** Inspect every reachable published Git object and the actual package. Exclude retail assets, converted caches/media, saves, screenshots, traces, databases, symbol tables/decompilation, proprietary third-party binaries and credentials. Review existing illustrative media explicitly against the contract. Record audit results and artifact digest. [Contract][contract] · [Engine README][readme] |
| **4.4 Component, independent-decoder, replay and layer gates pass alongside visible/audio/persistence acceptance** | **Open.** Run on the candidate SHA and record the selected checks, fixture availability, failures and explicit expected refusals. Resolve remaining failures and qualify independent decoder/replay/layer checks. The historical start-scene ratchet and targeted PR results cannot satisfy these gates by themselves. [PR #8][pr] · [Engine tooling][engtool] · [Tools parity][parity] |
| **4.5 Evidence-based release notes, then v0.0.1 tag** | **Pending all gates.** Write notes with the exact source SHA, inspected artifact digest, supported matrix, route scope and retained evidence receipts. Create the tag only once the strict qualification is complete. A reel excerpt or binary placeholder cannot stand in for the continuous playable route. [Contract][contract] |

For each work item, record the candidate SHA, owned input identity, command or ordinary input sequence, checkpoint, expected and actual result, and evidence location. Keep diagnostic comparisons separate from acceptance. If a checkpoint fails, record the earliest discrepancy and its owner before moving further along the route.

[contract]: https://github.com/openheilig/engine/blob/ca37047/docs/milestone-0.0.1.md
[readme]: https://github.com/openheilig/engine/blob/ca37047/README.md
[status]: https://github.com/openheilig/engine/blob/ca37047/docs/development-status.md
[pr]: https://github.com/openheilig/engine/pull/8
[native]: https://github.com/openheilig/research/blob/79951e3/engine/seraphim-native-route.md
[driver]: https://github.com/openheilig/tools/blob/094ee1d/drive/README.md#native-001-observation
[scenarios]: https://github.com/openheilig/engine/blob/ca37047/tools/scenarios.json
[verifier]: https://github.com/openheilig/engine/blob/ca37047/tools/verify_scenarios.py
[verifier-tests]: https://github.com/openheilig/engine/blob/ca37047/tools/test_verify_scenarios.py
[cast]: https://github.com/openheilig/engine/blob/ca37047/world/quest_cast.gd#L1906
[talk]: https://github.com/openheilig/engine/blob/ca37047/world/talk_command.gd
[script]: https://github.com/openheilig/engine/blob/ca37047/world/script.gd
[session]: https://github.com/openheilig/engine/blob/ca37047/world/game_session.gd
[inventory]: https://github.com/openheilig/engine/blob/ca37047/view/inventory_panel.gd
[loot]: https://github.com/openheilig/engine/blob/ca37047/world/loot_roll.gd
[savecheck]: https://github.com/openheilig/engine/blob/ca37047/checks/save_state_check.gd
[savestore]: https://github.com/openheilig/engine/blob/ca37047/world/save_store.gd
[audio]: https://github.com/openheilig/tools/blob/094ee1d/formats/README.md
[parity]: https://github.com/openheilig/tools/tree/094ee1d/parity
[engtool]: https://github.com/openheilig/engine/blob/ca37047/docs/tooling.md
[i1]: https://github.com/openheilig/engine/issues/1
[i2]: https://github.com/openheilig/engine/issues/2
[i3]: https://github.com/openheilig/engine/issues/3
[i4]: https://github.com/openheilig/engine/issues/4
[i5]: https://github.com/openheilig/engine/issues/5
[i6]: https://github.com/openheilig/engine/issues/6
[i7]: https://github.com/openheilig/engine/issues/7
