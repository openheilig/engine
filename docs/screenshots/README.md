# Documentation screenshots

These are actual OpenHeilig frames, captured on 2026-11-18 from the public engine
checkout at source revision `82a944b`. They are not images from the original
retail executable, mockups or screenshots of unpublished local changes.

| File | What it shows |
|---|---|
| `seraphim-outdoors.png` | Seraphim in the outdoor chapel courtyard, scenery and HUD |
| `inventory.png` | The retained chapel scene with the backpack and equipment paper doll open |
| `seraphim-opening-linux.png` | Opening dialogue after booting desktop revision `6c7d94f` |
| `qualcomm-android-menu.png` | Main menu on the Qualcomm Lahaina Android test device, private preview |
| `qualcomm-android-gameplay.png` | Seraphim courtyard gameplay with the Android touch shortcuts on the same device |

Original two captures: Godot 4.7.2, Linux, Forward+/Vulkan, 1024×768. The application
loaded an existing engine-owned session near the Seraphim opening. The unchanged
inventory frame was captured using the ordinary `I` key. For the outdoor frame,
the documented `--walk-to=3226,2521` destination moved the hero through the authored
chapel exit; capture required the live hero to reach that cell on outdoor layer0.
No actor position or support was overridden. Frames were saved from the actual
viewport without compositing, recolouring or adding interface elements. The save,
retail install and capture drivers are not included.

The newer Linux frame was captured at 1024×768 using the engine's screenshot
flag. The Qualcomm frames were captured over wireless ADB at 2340×1080 from the
installed private ARM64 preview. Its source revision was not independently
verified; it is not evidence of Android support in this desktop checkout.

These screenshots do not prove whole-game coverage, native timing, audio or
pixel parity.

## Media and licence boundary

The images depict Sacred Gold artwork read from a legally owned installation.
Rights in that artwork remain with the respective rights holders; the project's
MIT source licence does not grant rights in it. These files are documentation
illustrations, not retail assets offered for reuse or a replacement game install.

Only the individually allowlisted PNG paths are permitted by the media rule.
Other captures, raw game resources, saves, traces and analysis files remain
excluded. `.gdignore` prevents this directory from entering Godot's resource scan
and normal export asset discovery.
