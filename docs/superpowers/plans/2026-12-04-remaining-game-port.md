# Remaining game port implementation plan

> For implementers: use `superpowers:executing-plans` after review. Work one failing player interaction at a time. This document orders the public work; it does not start a run, change the private work queue or authorize a release.

**Goal:** A player can start either Sacred Gold campaign, finish its required story branches, save, quit and continue on the supported desktop and physical Android targets. Qualify each Armalion prerelease separately after Gold.

**Architecture:** Keep `GameSession` responsible for durable state. The VM prepares reachable script effects before applying them. Desktop input, touch and scripted checks must go through the same gameplay commands. Views consume committed state; a visible change alone does not prove a quest advanced.

**Tech stack:** Godot 4.7.2 stable, GDScript and the existing Python check runner. Linux Forward+/Vulkan is the desktop reference here; Android ARM64 Mobile/Vulkan and Windows need their own results.

**Spec and starting evidence:** [development status](../../development-status.md), [0.0.1 scope](../../milestone-0.0.1.md), [subsystem requirements](../../implementation-plan-2026-09-29.md) and [parity ledger](../../parity-ledger.md). Public baseline: `6c8cfaf`. A mounted fixture starts from a deliberately prepared session. The private candidate reached Quest 24 this way; the public run stopped at Quest 12. Neither result establishes ordinary travel or a campaign ending.

## Global constraints

- Use an owned, positively identified install. Never ship retail data, saves, captures, signing materials or converted caches. Keep existing saves and the original install intact.
- Preserve schema-17 continuation, item and actor identity, event order and RNG state. An unknown required operand must refuse before mutation. Do not repair a route by setting a quest flag, teleporting the test player past a blocker or inventing a reward.
- Record build, content identity, platform, starting state and inputs for every result. Separate mounted component checks, ordinary play, physical-device runs and matched original comparisons. For a milestone needing host and phone, leave it open until both pass. A missing device blocks the device claim, not host work.
- Keep the 0.0.1 contract unchanged. Do not turn optional rendering experiments into campaign dependencies. No new native run, device install, online service access or release follows from approval of this document alone.

## Review focus

1. A bad second trap rectangle must not leave the first one installed (task 1).
2. A rejected purchase or stale click must not spend gold or issue an extra world action (tasks 2–3).
3. Loading after a quest handoff must not replay companion transport, rewards or the finale (tasks 1 and 4).
4. Losing folder access or power during import must leave the previous working content and saves usable (task 5).
5. A different build's scripts or save must never silently select Gold behavior (task 6).

## How to verify each change

Run from the engine checkout with `INSTALL` pointing to an owned install and `OUT` to a new private directory outside the checkout and install. Use the comma-separated check names in each task as `CHECKS`:

```sh
sh run.sh --checks --install="$INSTALL" --output-root="$OUT" --only="$CHECKS" --jobs=1
```

Require exit 0 and the named verdicts in `summary.json`. A missing input or expected refusal is not a positive route result. For each implementation slice: add the failing assertion, run it against the current owner, fix that owner, rerun it and its direct caller, and commit those changes together. For ordinary play, use `sh run.sh --install="$INSTALL"` with an isolated user profile. Save the first unmet condition when blocked. A check can pass without an ending, a presented frame or audible output.

## Task 0: Restore the public Quest 12 checkpoint

The failing check already exists. `checks/underworld_glorb_check.gd` mounts the earlier cast, starts Quest 12 and accepts Lareniar's choice. In `_check_collection`, `s.restore(JSON.parse_string(JSON.stringify(accepted)))` refuses a snapshot the session just wrote: `saved Valor ghost lost its mounted setup frame or immutable cast origin`.

- [ ] In `underworld_glorb_check`, compare Valor at construction, before serialization and at restore admission. Record the immutable spawn (cell `2320,1942`), current position (the Quest 11 transport destination is `2320,1246`), cast declaration, Quest 11 setup record and campaign/script-tree identity. Stop at the first discrepancy. OpenSacred found separate [off-sector transport](https://github.com/zarcsis/OpenSacred/pull/2473) and [wrong-tree reload](https://github.com/zarcsis/OpenSacred/pull/2474) bugs. Neither establishes the cause here.
- [ ] Determine whether the fixture bypassed an authored setup step or a valid writer/reader pair disagrees. If the fixture is invalid, mount the original setup through the quest owner. If a valid session writes an unrestorable value, fix its owner. Do not remove the identity guard or inject a missing record after loading.
- [ ] Run `underworld_glorb_check,underworld_guard_class_check,save_restore_check`. Require the legitimate pending objective to round-trip, a forged immutable Valor origin to refuse without changing the session, and no repeated cast birth. Commit the fix and its control separately from the Quest 24 work.

## Task 1: Underworld, both sides of the Tuktuk trap

**Inputs and owners:** Continue `checks/underworld_glorb_check.gd` from `_check_prutuk_release`. It supplies two cold-restorable party choices. Route the hero through `QuestCast.enter_runtime_base_trigger(cell, layer, actor_id)` in `world/quest_cast.gd`. Read the owned records via `formats/vectoren.gd`; use the existing VM preparation and dialogue dispatch in `world/script.gd` and `world/dialogue.gd`. No new trap subsystem.

- [ ] Extend the check with the original Quest 24 cell `(817,1066)`. Assert both named trap rectangles and their exact callbacks come from the procedure `OMO24trg_barrieren_setzen`. Baseline observation: first named creation at offset 69557 refuses opcode 4; the live state is unchanged.
- [ ] Independently decode the two owned Tuktuk declarations before changing admission. Compare tag order, position names, resolved corners, layer and callback with [OpenSacred's named-corner handling](https://github.com/zarcsis/OpenSacred/blob/cb8f12f115e54d0ea4f783456d3889c8fc9cbe52/crates/opensacred-game/src/scripts.rs#L1914-L1942) and [SacredEngineRemake's operand reader](https://github.com/Aytackydln/SacredEngineRemake/blob/139713761f5fea1e7c4581f8eaa74cd8321fb681/Sacred.Assets/GameBin/SacredBaseTriggerScriptReader.cs). The latter does not install callbacks. Treat offset 69557 as a reproducer, not a dispatch key; do not assume another dungeon's repeated-corner encoding or a converter's repaired scripts match retail.
- [ ] Add a control with a malformed downstream operand. Save `before = session.snapshot()` before entering; require a refusal and `session.snapshot() == before`, including the party, trigger state and RNG. Do not make the positive test pass by treating every opcode 4 as valid.
- [ ] Admit only the observed operands. Prepare the complete action before exposing either rectangle. Check the 17 type-854 barrier births, the authored `MAKEMICK` call and companion transport against the owned records. Save immediately before and after the trigger; cold-load each party choice. Re-entry must not create another barrier or transport the companion twice.
- [ ] Run `underworld_glorb_check,underworld_guard_class_check,save_restore_check`. Commit the trap slice. Separately resume the living Quest 13 ordinary route: record travel, input and quest consequences through Jaraduk. The mounted Quest 24 result cannot close that gap.
- [ ] Use [OpenSacred's route log](https://github.com/zarcsis/OpenSacred/issues/1099#issuecomment-6767392147) to select checkpoints from Glorb through Jaraduk, Prutuk and Tuk-Tuk. Record escort identity before and after each gate. Their assisted Seraphim route is not proof of our ordinary Dwarf route.

## Task 2: Ancaria, leave Porto and reach Treville alive

**Inputs and owners:** The retained Linux departure is at `(3199,2798)` with 137 HP. The shop and the wolf crossing the market threshold already have scoped results. Use `world/game_session.gd`, `world/quest_cast.gd` and `world/sector_scheduler.gd`; presentation or streaming must not decide whether a quest runs.

- [ ] Cold-load the living departure save. Use ordinary input toward Treville `(2654,3051)`, then Wilbur and the court. At the first wrong result, record the last good cell, support, quest, living actors and inventory. Do not use a destination fixture as proof of the intervening walk.
- [ ] For driven controls, wait with a deadline for the expected world, actor and panel before issuing input. On timeout report the last observed state. The [sacred-native chest scenario](https://github.com/Drashi/sacred-native/blob/62a7447aac5b0ebc321f981ed52f0c8e1306fd15/tests/menu/qa/dwarf-chest.script#L19-L46) illustrates staged readiness; verify the resulting ownership and focus here rather than accepting a file-open marker, screenshot or fixed delay.
- [ ] Pin that failure in `checks/quest_check.gd` or the check for the owning interaction. Keep `checks/porto_merchant_check.gd` as a control: rejected checkout leaves stock, inventory and gold unchanged. On sector return, assert no duplicate actor or repeated quest reward.
- [ ] At the first failing quest handoff, capture `(callback, quest flags, journal count)` at dispatch. Compare warm and cold sequences as well as final state: the callback must see the right flags and exactly one reward. [SacredEngineRemake's replay tests](https://github.com/Aytackydln/SacredEngineRemake/blob/139713761f5fea1e7c4581f8eaa74cd8321fb681/Sacred.Network.Tests/NativeReplay/ScriptTriggerQuestChecks.cs#L22-L74) illustrate this distinction; keep OpenHeilig's refusal contract.
- [ ] Correct the smallest shared owner. Run `porto_merchant_check,porto_pursuit_support_check,quest_check,sector_scheduler_check,save_restore_check`. Cold-load on each side of the handoff and compare actor, quest and item ownership. Commit the fix with the reproducer. Keep the next living checkpoint, not just its screenshot.

## Task 3: Fill shared gameplay gaps as routes reach them

Each row below is a separate test/fix/commit cycle. Start with a failing route or an original-data branch required by an advertised feature. Do not mark an entire family complete because one example passed.

For a disputed art, vary damage and recharge independently and retain ordinary-attack and wrong-class controls, as in [SacredBild's ability trials](https://github.com/kirides/sacred-bild/blob/41a30592988109b6b1e2a5e105a02a62decae655/docs/ability-re/ingame.md). Do not use a modded damage ratio as a retail constant. If model decoding blocks a route, author an asymmetric textured quad and check orientation, UVs and material binding before comparing screenshots ([glb2grn fixture](https://github.com/ancaria-dev/glb2grn/blob/dd2e3466ace65b808e8779a5405f4dbbfdb28d60/tests/test_core.cpp#L38-L82)). These are test designs, not runtime dependencies.

| Slice | Existing owners | Test and acceptance |
|---|---|---|
| Actors, combat and script lifecycle | `world/game_session.gd`, `world/actor_motion.gd`, `world/script.gd`, `world/sector_scheduler.gd` | `makegroup_equip_check`, `sector_scheduler_check`: group creation, first entry, exit, re-entry and cold load preserve actor identity and callback count. Malformed commands leave the next RNG draw unchanged. |
| Items, services and progression | `world/inventory_grid.gd`, `world/merchant_stock.gd`, `GameSession.merchant_checkout` | `merchant_checkout_check`, `inventory_grid_check`, `inventory_window_check`: full pack, stale quote, insufficient funds or wrong slot leaves both owners unchanged; a successful trade moves one item for one price and survives reload. Extend the same test to each source-supported chest, rune, socket and class service. |
| Arts, weapons, mounts and followers | `world/game_session.gd`, `world/actor_motion.gd`, `view/player_view.gd` | `wood_elf_bow_check`, `save_restore_check`: test release, interruption, contact and cold-load before adding the next art family. For mounts check both rider and mount, support and dismount; an unsupported weapon or target must not consume an item or start the action. |
| Panels, rendering, sound and input | `view/hud.gd`, `view/dialogue_view.gd`, `view/floor_view.gd`, `main.gd` | `ui_windows_graphical_check`, `main_menu_check`, `sound_decode_check`, `settings_runtime_check`: verify the selected actor/item, return focus and one action per input. Measure audible output separately from decoding. On screen, exercise occlusion, floor transitions, partial alpha, locale and UI scale. Keep the blended terrain shader unless matched replay supports a change. |

- [ ] Record the source branch and expected state or output for each missing interaction, then execute the owning row. Attach one refusal control to each positive case.
- [ ] Repeat accepted interactions with touch and cold-load on physical Android. Keep missing locale, difficulty, class, device and render cases explicit in the coverage matrix.

## Task 4: Finish both campaigns and their branches

**Owners:** `formats/vectoren.gd` supplies the class/campaign procedures. `world/script.gd`, `world/quest_cast.gd` and `world/dialogue.gd` dispatch them. Persist through `GameSession.snapshot()` and `GameSession.restore(snap)` rather than giving the HUD a second quest log.

- [ ] From the owned class trees, list mandatory handoffs, distinct class conditions, optional/failed/declined branches, and terminal conditions. Record which outcomes share identical inputs and effects. A discovered procedure or objective marker does not count as completion.
- [ ] Continue each living route from tasks 1 and 2. Add one regression per new refusal or wrong consequence. Cover the Underworld `15 → 21` scripted transition and the Ancaria Quest 81 finale where the source requires them. Restore before reward and before finale: one action, one reward, one ending. Refuse a wrong-campaign or malformed save without replacing the live session.
- [ ] Run `campaign_check,campaign_start_check,class_opening_quest_check,save_restore_check` and the affected quest checks. Start through the actual menu; verify all eight class starts and each distinct branch. Play both campaigns from New Game to the authored ending on desktop and phone, with a process restart at a handoff and before the finale. Record optional branch coverage separately from reaching the credits.

## Task 5: Qualify Gold installations, devices and fidelity

**Owners:** `formats/install_profile.gd`, `formats/retail_stage.gd`, `view/android_retail_setup.gd`, `world/save_store.gd` and `tools/android_build_preview.sh`. Keep the stock package free of retail assets. A gallery image or a desktop Mobile-renderer run is not physical Android evidence.

- [ ] Test absent/mixed installs, revoked folder grants, cancellation, insufficient space, interrupted copies and interrupted saves. The old staged content and save must still load. Run `gold_admission_check,android_retail_stage_check,android_pointer_check,android_action_strip_check,save_restore_check` before testing an authorized physical ARM64 device. Preserve the existing package and user data on signing mismatch.
- [ ] Repeat the campaign checkpoints on the declared phone tiers with the actual folder picker, touch input, Back, suspend/resume and process death. Verify state against the desktop route. Publish limits by build, device and renderer; separately test Windows before claiming support.
- [ ] Measure cold startup, dense travel, combat and a two-hour memory run. On the named desktop route target p95 ≤ 16.7 ms, p99 ≤ 20 ms, no stalls over 33 ms, settle ≤ 10 s and input feedback ≤ 100 ms during load. These are goals, not measurements. Record phone budgets and thermal conditions separately.
- [ ] For retail equivalence use the frozen four-pair Gold comparison: matching input, readiness, hero position, support, HP and motion, at 1024×768, Detail 2, Bronze Seraphim. Require zero unmasked RGB differences for that gate. Compare audible event identity and timing separately. If the matching original reference is unavailable, keep the claim open; do not lower the threshold or substitute another build.

## Task 6: Qualify each remaining build and close the product matrix

**Dependency:** Gold campaign and platform results first. Armalion-specific implementation is paused until resumed by the owner. Reuse its existing code rather than starting a second engine.

- [ ] In `formats/armalion_source.gd`, `formats/armalion_acs.gd`, `world/armalion_acs_vm.gd` and `world/armalion_checkpoint.gd`, distinguish the September 20 and December 11, 2001 builds. Verify each from its own original media and dialect. Start with initialization, one authored trigger and its consequence. A mixed installation or foreign save must refuse before replacing Gold state. Run `armalion_sector_play_check,armalion_december_cohorts_check,armalion_cold_checkpoint_check` and the Gold save control.
- [ ] For each supported build, complete the authored routes, optional branches, settings/locales, difficulty, save/restart, rendered and audible outcomes on desktop and physical Android. Record unsupported modes separately. Where original saves are supported, test both directions using expendable copies; never overwrite a player's original.
- [ ] Reconcile the per-build matrix against original behavior, including offline/LAN and unavailable services. Do not claim multiplayer or retail save interoperability from single-player replay. Require a separate scope decision, implementation plan and authorized environment before any networking work. Optional HDR, upscaling or frame generation gets its own evidence and never gates stock SDR or supplies reference frames.
- [ ] Sign off by original build, platform and route, listing the outstanding failures. Only call a build complete when every required row has evidence. A passing opening route, decoder count or package build is not release approval.
