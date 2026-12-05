# parity — the Godot side of the gates

Two scripts, both written to be diffed against an independent implementation
in the [tools](https://github.com/openheilig/tools/tree/main/parity) repo. Neither forms a verdict; each prints
facts in a fixed order so a diff can.

| Script | Diffed against | Run |
|---|---|---|
| `verify.gd` | `tools/parity/verify_ref.py` | `godot --headless --path . --script res://parity/verify.gd` |
| `grnwalk.gd` | `tools/formats/grn_tagwalk.py`, via `tools/parity/grn_parity.sh` | `... --script res://parity/grnwalk.gd --corpus` |

The two `.GRN` walkers were written independently. `grnwalk.gd` followed a
written spec; the Python walker used direct byte reads. Translating either
implementation would make the comparison repeat the same mistakes.

`LAYER_RULES` in `verify.gd` scans the top-level `world/` and `view/` scripts.
Its original view rule rejects per-frame callbacks that the current HUD, menu
and Armalion views implement. The camera still lives at `iso_camera.gd`.
Report a rule violation separately from a decoder mismatch. For gameplay checks, see
[`../checks/`](../checks/).

Order matters in both files: the gate is a line-for-line diff, not a set
comparison, so a reordered print is a failure.
