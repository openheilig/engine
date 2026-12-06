# OpenHeilig PS Vita probe

This experimental build checks startup, owned-data reads and persistence.
It reads a record from `pak/items.pak` and decodes all 4,096 cells of sector
`(50, 39)` using the engine readers. A shader-free diagnostic texture shows
tile IDs in synthetic colors. The screen and log report the read/decode
timings and the previous successful launch number.

## Build

Use the matched [Godot4Vita v0.3 Linux exporter][vita]. Keep its bundled
`vita/` folder beside the executable. From the engine checkout, create a
new staging directory outside the checkout:

```sh
sh prototypes/vita/stage.sh /absolute/path/vita-stage
/path/to/Godot4Vita --headless --path /absolute/path/vita-stage --editor --import --quit
/path/to/Godot4Vita --headless --path /absolute/path/vita-stage \
  --export-release "PS Vita" /absolute/path/OpenHeiligVitaProbe.vpk
```

The staging script copies four engine readers and the probe source. The
export produces the VPK and `openheilig_vita/game.pck` beside it. The VPK
includes the exporter’s default LiveArea assets.

## Device check

1. On a homebrew-enabled Vita with kubridge, install the VPK using VitaShell.
2. Copy the generated `openheilig_vita` folder, including `game.pck`, under
   `ux0:data/`. Place the owned game data under
   `ux0:data/openheilig_vita/retail/`. The probe opens `pak/items.pak`,
   `world/sectors.keyx` and `world/sectors.wldx` relative to that directory.
3. Launch, close the application, and launch again. Look for the sector
   receipt, the colored grid, and the previous launch number on the second
   run. Keep both startup/runtime logs from `ux0:data/openheilig_vita/logs/`.

For a desktop smoke check of the staged source, use
`godot --headless --path /absolute/path/vita-stage -- --install=/path/to/owned/install`.
Run twice with the same isolated `XDG_DATA_HOME`. A missing install exits with
status 1. This probe receipt is independent of gameplay saves.

## Verification and next gate

The v0.3 exporter produced the VPK and data pack. Two Linux headless processes
decoded the sector and advanced the receipt from 0 to 1 to 2. A missing-data
control refused. Physical Vita startup, drawing, persistence and performance
remain unverified. The texture-creation timing measures the API call on the
current renderer. A headless result gives no GPU upload measurement.

After the device check, prototype ordinary 2D terrain textures with
independent masks and corner lighting, then verify the cropped actor target
on both sides of foreground occlusion. Measure frame times and memory across
repeated sector crossings before expanding to the Seraphim route. The proposed
prototype target is 30 FPS (33.3 ms per frame). This experiment is outside the
desktop 0.0.1 milestone.

[vita]: https://github.com/WolffsRoom/godot4-psvita/releases/tag/v0.3
