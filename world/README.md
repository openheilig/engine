# world — the simulation

The elapsed-time simulation layer owns actors, movement, motion controls and
walkability. It is deliberately ignorant of Godot's scene tree: no `Node3D`,
`add_child`, `get_tree`, threads or `call_deferred`.

That is enforced, not just intended — `parity/verify.gd`'s `LAYER_RULES` scans
this directory for those names and fails if one appears.

| File | What |
|---|---|
| `sim.gd` | One update per `advance()` using actual bounded elapsed time; no fixed-step accumulator or invented catch-up frames. Replay supplies exact recorded intervals. |
| `actor_registry.gd` | Actor handles and lookup. |
| `actor_state.gd` | Per-actor state. |
| `movement.gd` | Source-derived creature/stat/game-speed rate, native integer world coordinates, Q16 distance/Q10 direction and actor-owned local admission. |
| `actor_motion.gd` | Authored IDLE/WALK/RUN selection, active/queued controls and blends; previously evaluated phases retain their own clip/generation identity. |
| `path_window.gd` | Bounded pathfinding; masks/paths rebuild when origin or the actor's actual support changes. |
| `walkable.gd` | Bounded unprivileged native actor admission on its support-aware cell; class1/class2, liquid and missing cells remain forbidden. Native privilege/effect/coordinate overrides stay unqualified. |
| `interior.gd` | Authored parent/child support identity and raw u16 trigger state. Per-actor ordinal/reference is distinct from physical height; saved focus rebinding preserves raw trigger words. |
| `record_store.gd` | The record/replay id space and storage. |
| `replay.gd` | Format2 records exact float64 elapsed intervals and explicit resolved controls; skipped input, positional nudge and shifted origin remain opt-in divergence controls. |
| `script.gd` | The `funkcode.bin` interpreter. Refuses a whole hook it cannot run — including when the HOST, not the opcode set, is the narrow part. |
| `quest_log.gd` | Quest state and the player's quest book: the host `script.gd` writes into. |
| `quest_cast.gd` | Keeps each scripted actor's creation point separate from retained Goto intent and durable handle identity; `main.gd` binds the actual view, not a fitted destination placement. |
| `game_session.gd` | Authoritative composite save owner, including current sector and canonical visited history; validation precedes restoration. |
| `ambient_state.gd` | Stable session-owned population/RNG lifetime; admitted private copies commit state without invalidating retained draw consumers. |
| `sector_scheduler.gd` | Resolves mounted sector procedures, distinguishes absence from refusal, and stops a failed Init before Enter. |


Building art compares its authored mask with the exact trigger state. Zero
is a valid state, not an absent value. `formats/triggers.gd` loads the raw
table; `replace_state`, `set_bits`, and `reset_bits` notify every resident
sprite using that trigger. Family names and overlapping rectangles do not
determine visibility. Engine-owned trigger/support snapshot restoration exists;
script-created trigger slots and the complete native interaction-event and
prerequisite pipeline remain separately unqualified.

Ordinary destination commands and direct held steering are separate intents.
The session clears retained path intent when direct steering starts; release
ends direct input without cancelling a short click's destination. Hardware
button state stays at the composition/input boundary. The simulation owns
collision-swept displacement, contact and held facing, not a root-level
footprint/nearest-floor teleport. Native step/door support changes follow the
authored cell reached by simulation.

Population admission may stage a private RNG/cache copy, but execution commits
that state into the existing ambient owner. Corpse and pursuit consumers retain
valid draw callables across FillSector commits and continue the same stream;
they must not draw from a freed or pre-entry population copy.

Sector-created actors retain authored support on `ActorState`; views, collision
and saves consume the same identity. A nonfocus ordinary creature reaching an
authored class9 parent doorway acquires that parent's actual first child and
derived ordinal, not the hero's support. Walking/contact refresh only the moved
actor. Supported STEP releases to base ordinal0; loss of parent membership alone
clears the relation. None rewrites focus trigger words. The installed novice
Goto regression crosses the real exterior/chapel boundary and continues from
saved states on both sides.

Sector lifecycle is session state, not a view's visitation cache. A first
boundary crossing stages Init and Enter; later re-entry stages only Enter.
Loading the saved current sector runs neither and cannot create new actors.
Successful missing hooks still record the boundary. Refused hooks do not
advance current/history or publish staged placements. Composite schema7
requires bounded integer pairs, sorted unique visited history and a current
sector present in that history; a new session uses null/empty state. Malformed
or older snapshots refuse before replacing live actors/items/quest state.
`main.gd` rebuilds NPC views from restored registry identities without
re-running births. Environment/music view bookkeeping remains transient.

## Why determinism matters here

A change that alters simulation output is caught by replaying a recording and
diffing, not by argument — `tools/parity/replay_diff.sh` is that gate, and
`--control` proves the gate can still fail by perturbing a run on purpose.
