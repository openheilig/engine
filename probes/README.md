# probes — one-shot investigations

These scripts investigate individual questions about retail data. Some print
records; others write files. For example, `chest_id_probe.gd` saves a PNG and
`export_sera.gd` writes derived model data. Check the output path before running
a probe and keep the results outside the public checkout.

[research/formats/](https://github.com/openheilig/research/tree/main/formats) and the findings log record what
the probes measured. Rerun the probe to check a claim. Most probe headers
name the findings-log row they answer.

```
godot --headless --path . --script res://probes/<name>.gd
```

Each states its own question and any environment variables it takes (`SIDS=`,
and so on) in its header comment.

## Selected probe families

| Family | Question it was chasing |
|---|---|
| `floor_*` (15) | `world/floor.pak` fields: the tile index, the top 15 bits, layer resolution, spawn and stat fields. |
| `cell1e_*`, `cell08_*` (7) | Region cell classes — what the `0x1e` and `0x08` classes mean, and which are walkable. |
| `trigger_*`, `unnamed_trigger_probe` (4) | Trigger records: rosters, links to creatures, and the unnamed ones. |
| `npc_*`, `creature_*`, `chest_*` (8) | Where an NPC's model, fields and creature record come from; chest and container ids. |
| `corner3_*`, `depth_probe`, `band_probe`, `h0c_probe` (5) | Terrain corner heights, draw depth and height bands. |
| `kapelle_*`, `loggia_scan`, `static_layer_probe`, `overhead_census` (5) | Named buildings and the static/overhead layers, including the roofed-overhang case. |
| `class_*`, `route_class_probe`, `spawninfo_probe`, `defpos_probe` (5) | Class nibbles, route classes, spawn info and default positions. |
| `sector_*`, `f32_probe`, `flag_census`, `itemrec_probe`, `pax_c8`, `snd_count` (7) | Sector tails, float layout, flag and sound censuses, item records, one PAX section. |

## A probe is not a check

A probe prints observations without a verdict. A [check](../checks/) asserts
the expected result and exits nonzero on failure. Several probes became
checks to catch regressions.
