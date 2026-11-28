# Documentation screenshots

These are actual OpenHeilig frames from the November 28 development builds,
not frames from the original retail executable or a full-parity comparison.

| File | What it shows |
|---|---|
| `seraphim-chapel-linux.png` | Seraphim inside the chapel with the desktop HUD |
| `inventory.png` | Backpack and equipment panel opened with `I` in the same chapel session |
| `seraphim-opening-linux.png` | Opening dialogue from public desktop revision `6b3db38` |
| `qualcomm-android-menu.png` | Main menu on the Qualcomm Lahaina Android test device, private preview |
| `qualcomm-android-gameplay.png` | Seraphim courtyard gameplay with the Android touch shortcuts on the same device |

Desktop: public source `6b3db38`, Godot 4.7.2, Linux Forward+/Vulkan. The
opening frame uses the engine screenshot flag.

Android: signed ARM64 preview freshly exported from the private candidate
based on `a3a84df` with local changes. APK SHA-256:
`aa38a779e4711d010bf95528ce9dffc09f190032bb438005021ea1f7cf4025cb`.
Both 2340×1080 frames were captured over wireless ADB on November 28 on
the Qualcomm Lahaina device. Gameplay cold-loaded an existing engine save.
The APK and save remain private; the public desktop checkout does not supply
this Android build.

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
