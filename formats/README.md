# formats — the runtime readers

Readers resolve source data from the user's own mounted install. Derived cache
files live under `user://`; no retail artwork is bundled.

These were a single 3800-line `sacred.gd` until they were split out. The
public API did not change: [`../sacred.gd`](../sacred.gd) is now a facade that
preloads each of these under its old name, so `Sacred.Pak`, `Sacred.SECT` and
`Sacred.find_install()` mean exactly what they always did.

| File | Reads |
|---|---|
| `common.gd` | The shared layout constants (`SECT`, `CELL`, `PAK_*`, `KEY_*`) and zlib `inflate`. |
| `pak.gd` | `.pak` archives, on demand — `texture.pak` is 820 MB and is never slurped whole. |
| `statics.gd` | Placed objects. The mandatory population scan reads up to 4,096 validated adjacent 64-byte records together; irregular runs use ordinary indexed reads in the original order. |
| `tiles.gd` | `tiles.pak`: 64-byte records — source `.tga` name, texture id, and an orientation that is exactly `tile_id % 18`. The table is a product: 18 tile ids per art group. |
| `world.gd` | `sectors.keyx` + `sectors.wldx`. keyx is the shipped index: no scan, no cache. |
| `texture.gd` | ARGB4444 decode, the 18-diamond terrain atlas geometry `slot_uv()` resolves, and `find_model_texture()` — a creature skin is one whole image, found in `texture.pak` by STEM because the `.GRN`'s authoring names say `.bmp` where the pak says `.tga`. |
| `display_texture_cache.gd` | Disposable decoded RGBA8 for HUD/model images in `user://display-rgba-v1`. Full source SHA-256 and pixel checksum checked on read; misses and corruption decode from source. Not used for encoded terrain. |
| `mixed.gd` | `pak/mixed.pak` — the sprite table `static.pak`'s type id indexes. `size_of()` peeks the 16-byte header so a sector can be painter-ordered without decoding its art twice. **Do not apply the header's `dx,dy`**: it is the negation of the sprite's minimum tile `dst` corner, so adding it cancels an offset the tiles already carry (row 1017). |
| `regions.gd` | Region grids and cell classes — what walkability is derived from. |
| `footprints.gd` | Correspondence between region footprints and placed art. |
| `items.gd` | Item and levelled-object records. |
| `models.gd` | Granny `.GRN`: meshes, skeletons, bind poses, weights and clips. Each open reader indexes names as it searches, preserving the first match in archive order and a separate first motion match for duplicate names. |
| `pax.gd` | `.pax` hero saves. |
| `funk.gd` | `Start/FunkCode.bin` script bytecode. |
| `startcode.gd` | `startcode.bin` opcodes 23/1/8 — which NPCs and objects exist, their body and hand items, and the cells they start in. Refuses an unlisted tag rather than shifting its cursor. |
| `factions.gd` | The faction hostility matrix. |
| `creatures.gd` | `creature.pak` records. |
| `rigs.gd` | Rig identity across models — which skeletons are the same rig. |
| `armour.gd` | Armour piece grouping. |
| `resources.gd` | `scripts/<lang>/global.res`, both namespaces — `res:N` by slot for the bytecode, and the engine's own name hash so a numeric resource id resolves. |

Display cache slots replace on collision: at most 1,024 entries up to 256 KiB
and 16 more up to 4 MiB (320 MiB pixel payload, plus headers). Larger images
decode without disk caching; texture decode refuses dimensions above 64 MiB
of RGBA8. Deleting the display cache while the game is closed only makes the
next launch rebuild it. Neither saves nor source archives are changed.

## Dependencies point one way

`common.gd` has no dependencies. Each reader preloads only what it uses
(`footprints.gd` → `items`, `regions`, `statics`; `rigs.gd` → `models`).
`Sacred` already preloads the readers, so they cannot preload `Sacred`.
Shared constants live in `common.gd` to avoid that cycle.

## The format documentation

[research/formats/](https://github.com/openheilig/research/tree/main/formats) documents the formats.
[tools/formats/](https://github.com/openheilig/tools/tree/main/formats) contains independent Python readers.
See [`../parity/`](../parity/) for the comparisons.
