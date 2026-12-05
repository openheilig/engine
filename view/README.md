# view — rendering

[`world/`](../world/) owns Gold actor state and simulation advancement. Views
consume that state. The HUD and menu have per-frame callbacks, and the Armalion
play view has its own process and physics callbacks.
SectorView reads authored building identity and subscribes to Interior's raw
trigger-state signal; it does not advance or mutate that state.

`LAYER_RULES` in `parity/verify.gd` still checks for `ActorRegistry`, `ActorState`,
`RecordStore`, `Sim.`, `func _process(` and `func _physics_process(` in view
scripts. That token scan describes the original boundary, not a passing result
for this checkout. `iso_camera.gd` remains at the project root.

| File | What |
|---|---|
| `sector_view.gd` | Streams sectors, retains static spans/shadows and registers live models with their actual cell/type/support. Raw trigger changes refresh static and dynamic admission; model targets retain their original sector/simulation lifetime. |
| `model_view.gd` | Renders Granny meshes and clips. Non-TRS rigs preserve full affine rest/animated scale-shear matrices in GPU skin palettes; worn meshes, sockets, bounds and shadows share the resulting pose. |
| `player_view.gd` | Uses native model-header scale, heading, support height and camera projection for bodies and objects. Shared Gouraud materials replace the old flat ramp; definition texture overrides apply to actors as well as equipment. Solar modulation and projected object shadows remain incomplete. |
| `model_canvas.gd` | Private 3D world and pixel-aligned cropped target per model. Camera transforms are submitted before the first cropped render. Cached bind bounds consume exact affine poses where required; no per-frame vertex extraction or CPU texture readback. Offscreen targets shrink to 2×2. |
| `native_model_color.gd` | Paired private-camera GPU color conversion around transparent draws, shared weakly held compute program, render-thread resource cleanup and readiness. Borrows scene color; never copies geometry, reads back textures or owns gameplay state. |
| `floor_view.gd` | Shared encoded-color FIFO: all ground/masked terrain, all liquid reflections, all animated water, then static passes, model images and actor/static shadows. Statics precede support-grid and base-grid dynamics at each cell; category partitions retain placement-chain order. Skin updates run at `frame_pre_draw`; static commands remain cached. |
| `actor_blob_shadow.gd` | Five native root/foot SHADOWDOT packets, updated after skeleton modifiers. The world compositor consumes their quads directly; the spatial mesh is excluded from model captures to avoid double shadows. |
| `native_actor_shadow.gd` | Actor type/branch, native model/heading transforms, and authored support-height sampling. Projected/stencil shadows and final raster parity remain incomplete. |
| `hud.gd` | Retail's taskbar and the player-portrait frame, blitted from retail's own sheets at retail's own coordinates on a fixed 1024×768 canvas. Slot and rail counts derive from the number of ASSIGNED arts, not a constant. |
| `liquid.gd` | The cached canvas liquid materials — the 14-record table, its frame sets and fixed 2048 ms cadence — supplied to FloorView in authored cell order. |
| `cursor.gd` | Retail-data software cursors: world actions, equipment-specific attacks, NPC services/dialogue, carried-item replacement, map directions/pin and admission glow. |
| `rig_placement.gd` | A `SkeletonModifier3D` that places a rig. Deliberately has **no** `class_name`: a newly added global class is not in Godot's script-class cache for a `--path` run until the project is reimported. |

Ordinary models and liquids now share the native pass order; this is not full
renderer parity. The native special-vector branch remains outside this path.
Cropped model targets have independent self-depth; cross-model native
depth-buffer equivalence is not established. Rendered probes cover liquid/
bridge/model occlusion, same-cell placement order, category partition,
hide/restore, camera changes, tree re-entry and sector unload/revisit.
No retail assets or captured geometry are bundled.

Private model targets accumulate native body/glow RGB in encoded space using
paired GPU conversion stages and mesh-local `native_encoded_target` instance
uniforms. Opaque preview materials remain linear until the encode stage.
Glow keeps source timing and existing body coverage alpha. Single-sample
Forward+/Vulkan is qualified; MSAA is explicitly not admitted by this path.

FloorView keeps complete displayed/staging generations and a 256-pixel pan
border. Streaming changes and stopped movement do not remove coverage urgency.
If the displayed image no longer covers the current camera, the current hidden
generation must finish before drawing; this emergency composition is unbounded,
so correctness can cost a long frame. Covered frames retain cooperative slicing.
Readiness still requires current source ownership and a post-draw witness;
partial generations are never published.

Maintainer graphics checks use Forward+/Vulkan, not a headless renderer:

```sh
godot --path /path/to/engine --script res://tools/liquid_fifo_check.gd
godot --path /path/to/engine --script res://tools/moving_floor_check.gd
godot --path /path/to/engine --script res://tools/render_target_integrity_check.gd
```

`tools/render_target_integrity.gd` is an opt-in observer of actual root, floor
and cropped-model RGBA plus generation/texture identity. Its CPU readback is
diagnostic only; the production path performs no capture or file writes.

The shaders these materials use are in [`../shaders/`](../shaders/); the
readers they draw from are in [`../formats/`](../formats/).
