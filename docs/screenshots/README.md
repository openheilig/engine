# Documentation screenshots

These are actual OpenHeilig frames, captured on 2026-11-18 from the public engine
checkout at source revision `82a944b`. They are not images from the original
retail executable, mockups or screenshots of unpublished local changes.

| File | What it shows |
|---|---|
| `seraphim-outdoors.png` | Seraphim in the outdoor chapel courtyard, scenery and HUD |
| `inventory.png` | The retained chapel scene with the backpack and equipment paper doll open |

Capture environment: Godot 4.7.2, Linux, Forward+/Vulkan, 1024×768. The application
loaded an existing engine-owned session near the Seraphim opening. The unchanged
inventory frame was captured using the ordinary `I` key. For the outdoor frame,
the documented `--walk-to=3226,2521` destination moved the hero through the authored
chapel exit; capture required the live hero to reach that cell on outdoor layer0.
No actor position or support was overridden. Frames were saved from the actual
viewport without compositing, recolouring or adding interface elements. The save,
retail install and capture drivers are not included.

The screenshots illustrate this source snapshot. They do not prove whole-game
coverage, native timing, audio or pixel parity. Persistent cell placement and the
new contextual software cursors remain unpublished local work and are not shown.

## Media and licence boundary

The images depict Sacred Gold artwork read from a legally owned installation.
Rights in that artwork remain with the respective rights holders; the project's
MIT source licence does not grant rights in it. These files are documentation
illustrations, not retail assets offered for reuse or a replacement game install.

Only these two reviewed PNG paths are allowed by the repository's media rule.
Other captures, raw game resources, saves, traces and analysis files remain
excluded. `.gdignore` prevents this directory from entering Godot's resource scan
and normal export asset discovery.
