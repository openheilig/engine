# Load-Time Optimization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Cut New Game launch → settled world from 7.26 s (source) / 6.76 s (binary-token pck) to under 5 s warm, and remove the measured per-frame and first-use spikes, without changing any frame or state.

**Architecture:** Every task targets one measured cost from `tools/load_bench.gd` / `tools/boot_bench.py` (2026-12-06 runs, below). Quick zero-risk deduplication first, then the profile check, then decoders, then the parity-gated terrain change. Each task is accepted on its bench number plus its checks; pixel-affecting tasks additionally need byte-identical scenario captures.

**Tech Stack:** Godot 4.7.2 stable, GDScript, Forward+/Vulkan (desktop), Mobile renderer (Android).

**Spec:** this file's Evidence section; background in the research report and council verdict of 2026-12-06 (session notes, not tracked).

## Global Constraints

- Godot `4.7.2.stable`; no API newer than 4.7.2; must keep working on Android Mobile renderer.
- Native parity rule: zero unexplained full-frame differences; no masking, tolerance or re-baselining.
- Fail closed: a cache or memo may only skip work under the same trust the code already has (size + mtime + content hash memo); a mismatch must fall back to full work.
- GDExtension only on measured need; nothing in this plan adds one.
- No retail bytes, hashes of retail payloads or captures in the repository; goldens live under a private `--output-root`.
- Boot counters must not regress: `#pak-opens` ≤ 10, `#items-builds` = 1.

## Evidence (2026-12-06, RTX 5070 Ti laptop, NVMe, warm cache)

| Measurement | Median |
|---|---|
| boot_bench source → settled | 7258 ms (session 205, hud+env 659, cast+views 275, settle 1253) |
| boot_bench pck → settled | 6758 ms |
| compile.main / game_session / sacred (fresh process) | 2181 / 1674 / 1609 ms |
| profile.memo | 608 ms = **546 ms re-hashing ~300 files < 4 MiB** + 69 ms archive validation |
| view.region-3x3 (headless / windowed) | 2292 / 4636 ms; terrain decode alone measured 481 ms in-game |
| session.new_game | 362 ms incl. items 141; `SpawnLevels` built twice (86 ms each) |
| texture.decode-gdscript (64) | 312 ms (4.9 ms/texture) vs Image.convert path 40 ms |
| loot.ground-views (16) | 169 headless / 289 windowed ms (fresh Models each drop) |
| models.mesh / clips(16) | 11 / 10 ms |
| texture.stems / cursor-scan | 54 / 24 ms (25 535 and 14 797 single reads) |
| pak.open texture/sound/mixed/items | 13 / 16 / 12 / 11 ms |
| fx.frame.teleport | **1.8–2.9 ms per frame** (500 particles × 4 bound `project` calls × 2 endpoints) |
| fx.mount.* first use | 10–114 ms (first texture-name scan + cold display cache) |

## Review Focus

1. **Mod overlay profiles** — shared readers and memos must key on the content identity, so a mod-mounted `models.pak`/`items.pak` never reuses the vanilla table (Tasks 1, 4).
2. **Underworld campaign** — `SpawnLevels` must come from `bin/addon/<class>` for `campaign == "underworld"`; today `_open_native_readers` loads `bin/<class>` first (Task 1).
3. **A file changing or truncating while it is hashed in parallel** must still produce the existing refusal text, exactly once (Task 2).
4. **Non-affine projection** — the teleport fast path must fall back to per-point projection when the floor projection has perspective (`w != 1`) (Task 8).
5. **RGBA4444 Texture2DArray on Android Mobile and Compatibility** — terrain must still render; refuse loudly rather than show garbage (Task 6).

## Before starting

- [ ] Record baselines privately: `python3 tools/boot_bench.py --runs 10 > /private/load-opt/boot-src.tsv`, same with `--pack`, `godot --headless --path . -s res://tools/load_bench.gd > /private/load-opt/load-headless.tsv`, and a windowed `load_bench` run. Every task compares against these files.

---

### Task 1: One SpawnLevels per session

**Files:** Modify `world/game_session.gd:3145,3267`, `formats/spawn_levels.gd` (counter). Create `checks/session_reader_reuse_check.gd`.

**Interfaces:** Produces `SpawnLevels.builds: int` (static, incremented in `_init`), printed with the other `boot-counter` lines in `main.gd`.

- [ ] **Step 1: Write the failing check** — `session_reader_reuse_check`: for `campaign in ["", "underworld"]`, record `Sacred.SpawnLevels.builds`, call `GameSession.new_game(install, Vector2(3236.5, 2511.5), "", "", 0, campaign)`, `expect(builds delta == 1)` and `expect(session._source_levels` was read from `bin/addon/<class>` when underworld, `bin/<class>` otherwise`)` (expose the directory as `SpawnLevels.source_dir: String`).
- [ ] **Step 2: Run** `./run.sh --checks --install=$I --output-root=$O --only=session_reader_reuse_check` → FAIL (delta 2).
- [ ] **Step 3: Implement** — `_open_native_readers` stops building `_source_levels`; the campaign-aware construction at 3145 is the only owner. Find every caller of `_open_native_readers` that later reads `_source_levels` (restore path) and give it the same campaign-aware construction through one helper `_mount_source_levels() -> void`.
- [ ] **Step 4: Run** the new check plus `game_session_check,save_restore_check,sector_scheduler_check,quest_check` → PASS; `load_bench --only=session` drops ≥ 80 ms.
- [ ] **Step 5: Commit.**

### Task 2: Hash the profile's small files in parallel

**Files:** Modify `formats/mod_manifest.gd:113-117,364-396`. Create `checks/profile_parallel_hash_check.gd`.

**Interfaces:** `_fingerprint()` keeps its return shape; a new `_fingerprint_all(entries: Array) -> Array[Dictionary]` fans un-memoised files out with `WorkerThreadPool.add_group_task` (one `FileAccess` + `HashingContext` per file) and returns results in input order. Errors are collected per index and appended to `_errors` in sorted logical order after the group completes.

- [ ] **Step 1: Write the failing check** — build the profile, then independently SHA-256 five small files (`bin/type_npc_seraphim/funkcode.bin`, `scripts/us/global.res`, `pak/weapon.pak`, `pak/texture.tmp`, `mp3/menu_addon.ogg`) with a serial `HashingContext` and `expect` equality with the profile entries; `expect(profile.identity()["sha256"])` equal across two constructions; and time the construction, `expect(ms < 200)` (fails today at ~600).
- [ ] **Step 2: Run** it → FAIL on the time bound only.
- [ ] **Step 3: Implement** `_fingerprint_all`. The memo (`_memoised`, `CACHE_MIN_BYTES`) and the trust policy stay unchanged; the cache dict is written only on the calling thread after the group joins.
- [ ] **Step 4: Run** the check plus `mod_profile_check,mod_overlay_check,install_profile_check,gold_admission_check` → PASS; `load_bench --only=profile` ≤ 150 ms.
- [ ] **Step 5: Commit.**

### Task 3: Bulk PAK index decode

**Files:** Modify `formats/pak.gd:118-152` (`_validate_index`). Create `checks/pak_index_bulk_check.gd`.

**Interfaces:** None change; `offsets/sizes/kinds/_physical_sizes` contents are identical.

- [ ] **Step 1: Write the check** — for every `*.pak` in the install that `validate_archive` accepts, rebuild offsets/sizes/kinds with an inline scalar `decode_u32` reference loop and `expect` equality with the `Pak` arrays; plus one synthetic corrupt index in `user://` (offset past EOF) that must still refuse with `"offset exceeds file bounds"`.
- [ ] **Step 2: Run** → PASS (reference established before the change).
- [ ] **Step 3: Implement** — read each 4096-record block once, `to_int32_array()`, then build the three arrays from strided views; keep the per-record bound checks (they are the refusal contract) but run them over the int arrays.
- [ ] **Step 4: Run** the check plus `pak_extent_check,pak_lazy_check,gold_admission_check` → PASS; `load_bench --only=pak.open,profile` improves ≥ 30 ms.
- [ ] **Step 5: Commit.**

### Task 4: One shared Models reader

**Files:** Modify `formats/models.gd` (add `shared`), `main.gd:1371-1413` and `_place_ground_view`, `world/game_session.gd:3262`, `view/campaign_preview.gd:54`.

**Interfaces:** `Models.shared(path: String) -> RefCounted`, cached on `Pak.resolve(path)` + `Pak.content_identity()["sha256"]`, exactly like `Items.shared`.

- [ ] **Step 1: Prove it is safe to share** — grep for assignments to any `Models` field from outside `models.gd`; record the result in the commit message. If one exists, stop and report.
- [ ] **Step 2: Implement** `shared` and migrate the listed construction sites (maintainer-only modes may stay on `Models.new`).
- [ ] **Step 3: Run** `compose_check,rig_check,rigs_check,skin_check,affine_skin_check,hero_anim_check,anim_freeze_check,actor_rig_stream_check` → PASS; boot_bench `cast+views` median drops; `#pak-opens` ≤ 9.
- [ ] **Step 4: Commit.**

### Task 5: Bulk vertex and key decode in GRN parsing

**Files:** Modify `formats/models.gd:883-885` (`_decode_mesh_arrays`), `2393-2438`, `2474-2495` (clip keys).

**Interfaces:** Return values identical.

- [ ] **Step 1: Record a private golden** — probe script hashes `var_to_bytes()` of `mesh_arrays`, `bones`, `bind_poses`, `mesh_weights` and the first 16 `clip()` results for the 8 class bodies (`CampaignStart.MODELS`) into `/private/load-opt/grn-golden.tsv`.
- [ ] **Step 2: Implement** — contiguous runs become `slice(a, b).to_float32_array()` / `to_vector3_array()`; only the per-corner un-indexing gather stays a loop.
- [ ] **Step 3: Verify** — probe output equals the golden byte-for-byte; the Task 4 check list PASS; `load_bench --only=models.,loot.` medians drop.
- [ ] **Step 4: Commit.**

### Task 6: Terrain stays RGBA4444 on the GPU

**Files:** Modify `view/sector_view.gd:1683-1730` (`_image`), `formats/texture.gd:141-146` (render path), terrain texture-array construction in `view/sector_view.gd`; update or delete `checks/texture_cache_check.gd` assertions about `.itx` files.

**Interfaces:** `TextureFormat.decode_texture(..., render=true)` returns an `Image.FORMAT_RGBA4444` image (no convert); the `user://tex-cache/v2` `.itx` cache is removed together with its writer.

- [ ] **Step 1: Capture private references** — `python3 tools/verify_scenarios.py --engine-root . --install $I --output-root /private/load-opt/ref --scenario spawn-settled` and `--scenario click-walk-arrive`; keep the PNGs.
- [ ] **Step 2: Implement** — drop `img.convert(RGBA8)` and the `.itx` read/write; build the terrain `Texture2DArray` from RGBA4444 layers. Unsampled channel values are unchanged (n/15 either way).
- [ ] **Step 3: Verify parity** — rerun both scenarios to a new output root; every PNG must be byte-identical to Step 1. Any difference: revert this task and record the pixel counts; do not mask.
- [ ] **Step 4: Verify on Mobile** — `godot --path . --rendering-method mobile -- --new-game --class=type_npc_seraphim --boot-phases` reaches `settled-ms` with no errors.
- [ ] **Step 5: Run** `floor_check,floor_sort_check,texture_cache_check,sector_scheduler_check` → PASS; `load_bench --only=view.` and boot_bench `settle` drop.
- [ ] **Step 6: Commit.**

### Task 7: Attribute the remaining settle time (investigation)

**Files:** Modify `view/sector_view.gd` / `view/floor_view.gd` (timers printed only under `--boot-phases`), `tools/load_bench.gd` (`view.region-3x3` note reports the split).

- [ ] **Step 1: Add timers** for: sector cell decode, terrain image decode, static sprite build, floor composition, mesh/material creation; print one `boot-phase\tsettle-<stage>\t<ms>` line each at settle.
- [ ] **Step 2: Run** `boot_bench --runs 10` and windowed `load_bench --only=view.`; write the stage table into a new plan `docs/superpowers/plans/<date>-settle-optimization.md` with one task per stage ≥ 150 ms.
- [ ] **Step 3: Commit** timers + follow-up plan.

### Task 8: Teleport painter projects once per particle

**Files:** Modify `view/native_teleport_view.gd:103-125` (`draw`).

**Interfaces:** `draw(item, packet, project)` unchanged.

- [ ] **Step 1: Capture private references** — run `positioned_attack_operands_check` with its teleport capture output into `/private/load-opt/tp-ref`.
- [ ] **Step 2: Implement** — per draw, test affinity once (`project(c + x) + project(c - x) == 2 * project(c)` within 1e-4 px for the packet centre); when affine, project the 4 corner offsets once and each particle centre once (500 calls instead of 2000); otherwise keep the per-corner path.
- [ ] **Step 3: Verify** — check PASS and captures byte-identical to Step 1; `load_bench --only=fx.frame.teleport` ≤ 0.8 ms/frame.
- [ ] **Step 4: Commit.**

### Task 9: Exact-name texture index from the stem scan

**Files:** Modify `formats/texture.gd:237-262` (`_stems`), `view/cursor.gd:181-192` (`find_named`).

**Interfaces:** `TextureFormat.find_exact(pak: Pak, name: String) -> int` — lowest index whose NUL-terminated name equals `name` byte-for-byte; built in the same pass as `_stems` and cached in the same pak meta.

- [ ] **Step 1: Extend `cursor_check`** — `expect(find_exact(pak, "MOUSE_MAIN.TGA") == old scan result)` and the same for one name that occurs twice (pick it from the 25 known duplicates at check time).
- [ ] **Step 2: Implement** `find_exact`; `find_named` delegates to it.
- [ ] **Step 3: Run** `cursor_check,cursor_target_check,texture_cache_check` → PASS; `load_bench --only=texture.cursor` ≈ 0 after stems are built.
- [ ] **Step 4: Commit.**

### Final verification

- [ ] `python3 tools/boot_bench.py --runs 10` and `--pack`: settled medians vs baseline; counters `#pak-opens` ≤ 9, `#items-builds` = 1.
- [ ] Headless + windowed `load_bench.gd` full run exits 0; table diff vs baseline goes into the merge request.

## Deferred (needs a decision, not in this plan)

| Item | Cost | Why deferred |
|---|---|---|
| GDScript ARGB4444/BGRA conversion on display-cache misses | 4.9 ms/texture, first launch only | Fix is a shader `.gbar` swizzle in every display-texture consumer, or a GDExtension decoder; both are design decisions. |
| Small-file memo policy | ~0.5 s before Task 2, ~0.1 s after | Memoising files < 4 MiB weakens the documented "cannot mask a small-file change" guarantee. |
| Script compile 1.6–2.2 s | largest single item | Players get binary tokens via the `Linux Desktop` preset; source runs (`run.sh`) keep compiling. Further cuts mean splitting `game_session.gd`/`main.gd` or native code. |
| Meteor/stargate/morph/corpse frame benches | unknown | Need session-generated drop/state objects in `load_bench`. |
