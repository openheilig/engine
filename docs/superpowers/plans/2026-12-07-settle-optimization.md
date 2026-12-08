# Settle-Stage Optimization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Cut the two settle stages that still dominate launch → settled — FloorView composition (344 ms boot median) and sector cell decode/assembly (307 ms boot median) — by at least half of their combined 651 ms, without changing any frame or state.

**Architecture:** Task 7 of the 2026-12-06 plan landed per-stage settle timers, gated off by default: `SectorView.stage_usec` build-stage CPU (sector stages, with `<stage>-image` for texture decode inside a span), `FloorView` composition under `floor-compose`, and `main.gd` process/draw/gap frame attribution at settle; `tools/load_bench.gd` `view.region-3x3` reports the split in its note. This plan targets every stage measured ≥ 150 ms in the 2026-12-07 evidence below. `stream` is the parent of the sector stages, not a target of its own; `gap` is a residual by construction.

**Tech Stack:** Godot 4.7.2 stable, GDScript, Forward+/Vulkan (desktop), Mobile renderer (Android).

**Spec:** this file's Evidence section; the timers landed with this plan (2026-12-06 plan, Task 7).

## Global Constraints

- Godot `4.7.2.stable`; no API newer than 4.7.2; must keep working on Android Mobile renderer.
- Native parity rule: zero unexplained full-frame differences; no masking, tolerance or re-baselining.
- Fail closed: a cache or memo may only skip work under the same trust the code already has; a mismatch must fall back to full work.
- GDExtension only on measured need; nothing in this plan adds one.
- No retail bytes, hashes of retail payloads or captures in the repository; goldens live under a private `--output-root`.
- Boot counters must not regress: `#pak-opens` ≤ 10, `#items-builds` = 1.
- The stage timers must keep costing nothing when `--boot-phases` is off (one bool test per boundary); no task may add unconditional timing work.

## Evidence (2026-12-07, RTX 5070 Ti laptop, NVMe, warm cache)

`python3 tools/boot_bench.py --runs 10` (windowed 1024x768, source, `--boot-phases`): settle wall **1209.5 ms** median over 21.5 frames; `settled-ms` 6817 (pre-plan baseline 7447.5; `#pak-opens` 9, `#items-builds` 1). Windowed `load_bench --only=view. --repeat=5` at 640x480: `view.region-3x3` median 3807 ms (baseline 3886).

| Settle stage | boot median ms | 3×3 windowed ms |
|---|---|---|
| stream — parent: all sector-build CPU | 573.5 | 858 |
| ├ cells — cell decode + quad assembly | **307** | **372** |
| │  └ of which texture decode (`cells-image`) | 24 | 28 |
| ├ statics-sprites (+ `statics-sprites-image`) | 63 (+40.5) | 72 (+40) |
| ├ statics-chain | 59.5 | 73 |
| ├ liquid | 32 | 58 |
| ├ terrain-array | 25.5 | 133 |
| ├ statics-array | 20.5 | 65 |
| └ admission + sector-other + commit | 4 | 9 |
| floor-compose — FloorView.sync every settle frame | **344** | **2172** |
| process outside stream | 62.5 | — |
| draw — render + present | 40.5 | — |
| gap — physics/input/frame-pacing residual | 189 | — |

The attribution is exact: process + draw + gap + floor-compose = 1209.5 = settle wall; the sector stages sum to 511.5 of the 573.5 stream.

Stages ≥ 150 ms get a task below — `cells` and `floor-compose`. Two ≥ 150 ms rows deliberately do not: `stream` is the parent of its children (a task on it would double-count `cells`; its 62.5 ms unattributed remainder is below the bar), and `gap` is the residual by construction (`wall − process − draw − floor`: physics, input, vsync/idle, the partial frame the pump began in) — the whole render/present + idle envelope is 229.5 ms, of which only 40.5 is render, so there is no single code path to target.

## Review Focus

1. **The composed floor is the presented canvas** — S1 must leave the first presented frame after settle pixel-identical. The known gate is task 6 round 2 of the 2026-12-06 plan: byte-identical outside the HUD corner, because HEAD itself varies inside (0,594)-(84,768) between runs.
2. **Sector meshes stay byte-identical** — S2 touches the pos/uv/col/idx buffers; golden-hash them before and after (task 5 pattern).
3. **`is_settled()` contract** — floor composition must still complete before settle ends (`FloorView.is_settled` gates `SectorView.is_settled`); deferral may move work, never drop it.
4. **Timers stay free when off** — `--boot-phases` off must remain one bool test per boundary.

## Before starting

- [ ] Record baselines privately: `python3 tools/boot_bench.py --runs 10` (keep the `settle`, `settle-floor-compose`, `settle-cells`, `settled-ms` medians) and the windowed `load_bench --only=view. --repeat=5` split note, under the private output root. Every task compares against these.

---

### Task S1: Compose the floor once, not every settle frame

**Files:** Modify `view/floor_view.gd` (`_sync_frame`, settle slice ~l.599); read-only context `main.gd:_pump_until_settled`.

**Interfaces:** `sync()` / `_sync_frame()` signatures unchanged; `FloorView.is_settled()` unchanged; `stage_usec["floor-compose"]` accounting unchanged.

**Measured:** 344 ms boot median (≈16 ms × 21.5 frames), 2172 ms in the 3×3 bench — 57 % of that case. `main.gd` states nothing of the world is presented until `_pump_until_settled` returns, yet composition runs a full sliced pass every frame while sectors stream in.

- [x] **Step 1: Sub-split the floor stage** — extend the floor stage timing with the existing parts of `_sync_frame` (build slice, retire slice, actor targets, admission apply), printed under the same `--boot-phases` gate, so compose-pass vs bookkeeping cost is measured before changing anything.
- [x] **Step 2: Defer or dirty-gate composition** — while the sector stream is still loading in settle mode, run only the bookkeeping/retire slices and compose the floor in the final pass(es); keep the play-time pan/urgency and `complete_before_draw` paths untouched. If the parity gate in Step 3 shows any presented frame changed during settle, fall back to dirty-sector-only composition instead of deferral.
- [x] **Step 3: Verify parity** — `python3 tools/verify_scenarios.py --engine-root . --install $I --output-root <private> --scenario spawn-settled` and `--scenario click-walk-arrive`: every PNG byte-identical outside the known HUD corner (task 6 round 2 gate; both scenarios have pre-existing HEAD failures unrelated to the floor — compare against fresh HEAD references, do not mask).
- [x] **Step 4: Run** `floor_check,floor_sort_check,sector_scheduler_check` → PASS; boot_bench `settle-floor-compose` median ≤ 150 ms with `settle` wall median not worse than +50 ms and `settled-cumulative`/`settled-ms` not regressed; windowed `load_bench --only=view.` note `floor-compose` ≤ 500 ms.
- [x] **Step 5: Commit.**

### Task S2: Bulk-decode sector cells

**Files:** Modify `view/sector_view.gd` `_build_sector` cell loop (~l.780–950) and the per-cell `_h`/light-byte reads. Precedent: task 5 of the 2026-12-06 plan (GRN bulk decode).

**Interfaces:** `_build_sector` return value unchanged; `job` dict keys unchanged.

**Measured:** 307 ms boot median, 372 ms in the 3×3 bench — the largest build stage. Only 24–28 ms of the span is texture decode (`cells-image`); the rest is per-cell `decode_u8` height/light reads, `_tile_stack`/`texture_id`/`slot_uv` lookups and per-corner `Packed*Array` appends.

- [ ] **Step 1: Record a private golden** — probe script hashes `var_to_bytes()` of the pos/uv/uv2/col/idx buffers and the masked buffers for the 3×3 start region into `<private>/cells-golden.tsv` (task 5 pattern).
- [ ] **Step 2: Implement** — read each sector's cell bytes once into typed arrays (`slice().to_int32_array()` &co), precompute the per-tile quad UV tables, append corners from strided views; keep the per-corner height/light gather but vectorized.
- [ ] **Step 3: Verify** — probe output equals the golden byte-for-byte; windowed `load_bench --only=view.` `cells` stage ≤ 150 ms (from 372); boot_bench `settle-cells` median drops ≥ 100 ms.
- [ ] **Step 4: Run** `floor_check,floor_sort_check,sector_scheduler_check,texture_cache_check` → PASS.
- [ ] **Step 5: Commit.**

## Final verification

- [ ] `python3 tools/boot_bench.py --runs 10`: `settled-ms` and every `settle-*` median vs the 2026-12-07 evidence above; counters `#pak-opens` ≤ 9, `#items-builds` = 1.
- [ ] Headless + windowed `load_bench.gd` full run exits 0; the `view.region-3x3` split note shows the new stage distribution.

## Deferred (needs a decision, not in this plan)

| Item | Cost | Why deferred |
|---|---|---|
| settle `gap` (frame pacing / idle) | 189 ms | Residual by construction, not a code path; the draw+gap envelope is 229.5 ms with only 40.5 ms render. Cutting it means changing pump pacing or vsync policy — a design decision. |
| stream remainder (unattributed sector CPU) | 62.5 ms | Below the 150 ms bar; reconcile/unload/sort work spread across frames. |
| terrain-array in the 3×3 bench | 133 ms | Below the bar in boot (25.5 ms); `create_from_images` upload scales with sector count, not a boot problem. |