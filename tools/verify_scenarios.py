#!/usr/bin/env python3
"""Strict engine repeat gate; not a native-retail equality certificate.

python3 tools/verify_scenarios.py --install /owned/install \
    --output-root /private/scenario-runs [--engine-root /checkout] [--scenario NAME]

Every declared PNG must have a fresh, validated after-input state in its
schema-2 ordered envelope. All state and all pixels compare exactly.
"""
import argparse
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import uuid

GODOT_VERSION = "4.7.2.stable.arch_linux.ed1daf0bf"
SCHEMA = 2
SIZE = (1024, 768)


def integer(value, minimum=0):
    return (type(value) in (int, float) and minimum <= value < 2**63
            and math.isfinite(value) and value == int(value))


def number(value):
    return type(value) in (int, float) and -1e308 < value < 1e308 and math.isfinite(value)


def vector(value):
    return isinstance(value, list) and len(value) == 2 and all(map(number, value))


def profile_error(profile):
    if not isinstance(profile, dict) or set(profile) != {"schema", "policy", "sha256", "packages"}:
        return "missing or malformed content profile"
    if profile["schema"] != 1 or type(profile["schema"]) is bool \
            or profile["policy"] != "whole-file-data-v1" \
            or not isinstance(profile["sha256"], str) \
            or re.fullmatch(r"[0-9a-f]{64}", profile["sha256"]) is None:
        return "unsupported or unset content profile"
    if not isinstance(profile["packages"], list):
        return "malformed content packages"
    for package in profile["packages"]:
        if not isinstance(package, dict) or set(package) != {"id", "version"} \
                or any(not isinstance(package[k], str) or not package[k]
                       for k in ("id", "version")):
            return "malformed content package identity"
    return ""


def dialogue_error(dialogue, cast_records, actor_ids):
    if dialogue is None:
        return ""
    fields = {"definitions", "completed", "quest_targets", "cast_bindings",
              "script_vars", "book", "autosaves", "quest_info"}
    if not isinstance(dialogue, dict) or set(dialogue) != fields \
            or not isinstance(dialogue["definitions"], list) \
            or not isinstance(dialogue["completed"], list) \
            or not isinstance(dialogue["book"], list) \
            or any(not isinstance(dialogue[k], dict)
                   for k in ("quest_targets", "cast_bindings", "script_vars")) \
            or not integer(dialogue["autosaves"]) \
            or not integer(dialogue["quest_info"], -2**63):
        return "malformed dialogue snapshot"
    for definition in dialogue["definitions"]:
        if not isinstance(definition, dict) or set(definition) != {
                "id", "name", "procedure", "state", "actor_id"} \
                or not isinstance(definition["name"], str) \
                or any(not integer(definition[k], -2**63)
                       for k in ("id", "procedure", "state")) \
                or not integer(definition["actor_id"]):
            return "malformed dialogue definition"
    if not all(integer(v, -2**63) for v in dialogue["completed"]):
        return "malformed completed quest state"
    for quest, target in dialogue["quest_targets"].items():
        if not isinstance(quest, str) or re.fullmatch(r"-?\d+", quest) is None \
                or not isinstance(target, dict) or set(target) != {"cell", "radius"} \
                or not vector(target["cell"]) \
                or not all(integer(v, -2**63) for v in target["cell"]) \
                or not integer(target["radius"], -2**63):
            return "malformed quest target"
    binding_handles = set()
    for handle, binding in dialogue["cast_bindings"].items():
        if isinstance(handle, str) and handle.lower() in binding_handles:
            return "duplicate case-insensitive dialogue handle"
        if isinstance(handle, str):
            binding_handles.add(handle.lower())
        if not isinstance(handle, str) or not handle or not isinstance(binding, dict) \
                or set(binding) != {"actor_id", "dialogue", "main", "off", "layer", "deleted", "bootstrap"} \
                or any(not integer(binding[k], -2**63)
                       for k in ("actor_id", "dialogue", "main", "off", "layer")) \
                or binding["actor_id"] < 0 or binding["dialogue"] < 0 \
                or binding["dialogue"] >= len(dialogue["definitions"]) \
                or any(type(binding[k]) is not bool for k in ("deleted", "bootstrap")):
            return "malformed dialogue binding"
    if any(not isinstance(k, str) or not integer(v, -2**63)
           for k, v in dialogue["script_vars"].items()):
        return "malformed script variable"
    for line in dialogue["book"]:
        if not isinstance(line, dict) or not {"quest", "kind", "key", "text"} <= line.keys() \
                or not integer(line["quest"], -2**63) or not integer(line["kind"], -2**63) \
                or not isinstance(line["key"], str) or not isinstance(line["text"], str):
            return "malformed quest book line"
    incoming = {entry["handle"].lower() for entry in cast_records}
    if len(incoming) != len(dialogue["cast_bindings"]):
        return "dialogue cast membership differs"
    for handle, binding in dialogue["cast_bindings"].items():
        if handle.lower() not in incoming:
            return "dialogue handle missing from cast"
        actor = binding["actor_id"]
        if actor != 0 and not binding["deleted"] and actor not in actor_ids:
            return "dialogue actor missing from registry"
    # Multiple NPCs can share a definition; native retains only its last
    # actor back-reference, not a one-to-one mapping.
    for index, definition in enumerate(dialogue["definitions"]):
        actor = definition["actor_id"]
        if actor != 0 and not any(binding["dialogue"] == index
                and binding["actor_id"] == actor and not binding["deleted"]
                for binding in dialogue["cast_bindings"].values()):
            return "dialogue actor back-reference has no bound NPC"
    return ""


def validate_state(state):
    """Refuse unset values before comparison; cross-check the live session."""
    if not isinstance(state, dict):
        return "checkpoint state is not an object"
    required = {"sim_tick", "player_id", "player_cell", "player_facing",
                "player_hp", "player_hp_max", "player_flags", "next_actor_id",
                "actor_count", "cast_handles", "quest_states", "quest_entered",
                "quest_lines", "anim_clip_name", "anim_clip_time", "scene_ready",
                "pending_goal", "path_goal_active", "click_goal", "click_goal_count",
                "session"}
    if set(state) != required:
        return f"checkpoint fields missing/unknown: {sorted(required ^ set(state))}"
    for key in ("sim_tick", "player_hp", "player_flags", "quest_lines", "click_goal_count"):
        if not integer(state[key]):
            return f"invalid {key}"
    for key in ("player_id", "player_hp_max", "next_actor_id", "actor_count"):
        if not integer(state[key], 1):
            return f"invalid {key}"
    if state["player_hp"] > state["player_hp_max"]:
        return "player HP exceeds maximum"
    for key in ("player_cell", "player_facing"):
        if not vector(state[key]):
            return f"invalid {key}"
    if state["scene_ready"] is not True:
        return "presented scene is not ready"
    if type(state["path_goal_active"]) is not bool:
        return "invalid path goal state"
    for key in ("pending_goal", "click_goal"):
        if state[key] is not None and (not vector(state[key])
                or not all(integer(v) for v in state[key])):
            return f"invalid {key}"
    if (state["click_goal_count"] == 0) != (state["click_goal"] is None):
        return "missing click consequence identity"
    for key in ("cast_handles", "quest_states"):
        if not isinstance(state[key], dict) or any(
                not isinstance(k, str) or not k or not integer(v)
                for k, v in state[key].items()):
            return f"invalid {key}"
    if not isinstance(state["quest_entered"], list) \
            or not all(integer(v) for v in state["quest_entered"]):
        return "invalid entered quest state"
    clip, clip_time = state["anim_clip_name"], state["anim_clip_time"]
    if not isinstance(clip, str) or (clip and (not number(clip_time) or clip_time < 0)) \
            or (not clip and clip_time is not None):
        return "animation identity/time missing or malformed"
    session = state["session"]
    if not isinstance(session, dict):
        return "missing live session"
    session_fields = {"schema", "tick", "tick_hz", "player_id", "next_actor_id",
                      "actors", "quest_states", "quest_entered", "cast",
                      "content_identity", "start_class", "dialogue", "items",
                      "hero_level", "hero_xp", "hero_skill_points", "hero_gold",
                      "hero_base_stk", "hero_base_rephy"}
    if not session_fields <= session.keys() or session["schema"] != 4 \
            or not integer(session["schema"], 1):
        return "missing or unsupported session state"
    why = profile_error(session["content_identity"])
    if why:
        return why
    if not isinstance(session["start_class"], str) or not session["start_class"]:
        return "session class unset"
    for key in ("tick", "hero_xp", "hero_skill_points", "hero_gold",
                "hero_base_stk", "hero_base_rephy"):
        if not integer(session[key]):
            return f"invalid session {key}"
    for key in ("tick_hz", "hero_level"):
        if not integer(session[key], 1):
            return f"invalid session {key}"
    for key in ("player_id", "next_actor_id"):
        if not integer(session[key], 1):
            return f"invalid session {key}"
    if not isinstance(session["quest_states"], dict) or any(
            not isinstance(k, str) or not k or not integer(v)
            for k, v in session["quest_states"].items()):
        return "invalid session quest_states"
    if not isinstance(session["quest_entered"], list) \
            or not all(integer(v) for v in session["quest_entered"]):
        return "invalid session quest_entered"
    for left, right in (("player_id", "player_id"), ("next_actor_id", "next_actor_id"),
                        ("quest_states", "quest_states"), ("quest_entered", "quest_entered")):
        if not values_equal(state[left], session[right]):
            return f"{left} disagrees with live session"
    if not isinstance(session["actors"], list) or len(session["actors"]) != state["actor_count"]:
        return "actor count disagrees with session"
    actor_ids = set()
    player = None
    for actor in session["actors"]:
        if not isinstance(actor, dict) or not {"id", "record_id", "cell_x", "cell_y",
                "facing_x", "facing_y", "hp", "hp_max", "flags", "ticks"} <= actor.keys():
            return "malformed session actor"
        for key in ("id", "record_id", "hp", "hp_max", "flags", "ticks"):
            if not integer(actor[key], 1 if key in ("id", "hp_max") else 0):
                return f"invalid actor {key}"
        if any(not number(actor[k]) for k in ("cell_x", "cell_y", "facing_x", "facing_y")) \
                or actor["id"] in actor_ids or actor["id"] >= state["next_actor_id"]:
            return "invalid actor cell/identity"
        actor_ids.add(actor["id"])
        if actor["id"] == state["player_id"]:
            player = actor
    if player is None:
        return "player missing from live registry"
    for left, right in (("player_hp", "hp"), ("player_hp_max", "hp_max"), ("player_flags", "flags")):
        if state[left] != player[right]:
            return f"{left} disagrees with live actor"
    if state["player_cell"] != [player["cell_x"], player["cell_y"]] \
            or state["player_facing"] != [player["facing_x"], player["facing_y"]]:
        return "player pose disagrees with live actor"
    if not isinstance(session["items"], list) or not isinstance(session["cast"], list):
        return "malformed session items/cast"
    item_ids = set()
    for item in session["items"]:
        if not isinstance(item, dict) or set(item) != {
                "instance_id", "definition_id", "location", "owner_id", "cell_x", "cell_y", "slot"} \
                or not integer(item["instance_id"], 1) or item["instance_id"] in item_ids \
                or not integer(item["definition_id"]) or not integer(item["owner_id"]) \
                or not integer(item["location"]) or item["location"] > 3 \
                or any(not integer(item[k], -2**63) for k in ("cell_x", "cell_y", "slot")):
            return "malformed session item"
        item_ids.add(item["instance_id"])
    handles = {}
    for entry in session["cast"]:
        if not isinstance(entry, dict) or not {"handle", "creature", "name", "task",
                "art", "cell_x", "cell_y", "compass"} <= entry.keys() \
                or not isinstance(entry["handle"], str) or not entry["handle"] \
                or any(not isinstance(entry[k], str) for k in ("name", "task", "art")) \
                or type(entry["compass"]) is not bool \
                or any(not integer(entry[k], -2**63)
                       for k in ("creature", "cell_x", "cell_y")) \
                or entry["handle"] in handles:
            return "invalid cast entry"
        handles[entry["handle"]] = entry["creature"]
    if handles != state["cast_handles"]:
        return "cast identity disagrees with live session"
    why = dialogue_error(session["dialogue"], session["cast"], actor_ids)
    if why:
        return why
    if "trigger_states" in session and (not isinstance(session["trigger_states"], list)
            or not all(integer(v) for v in session["trigger_states"])):
        return "invalid session trigger states"
    return ""


def compare_state(a, b):
    for label, state in (("actual", a), ("reference", b)):
        why = validate_state(state)
        if why:
            return f"{label}: {why}"
    for key in a:
        if not values_equal(a[key], b[key]):
            return f"{key} differs: {a[key]!r} vs {b[key]!r}"
    return ""


def values_equal(actual, reference):
    """JSON numeric equality only; booleans never impersonate numbers."""
    if isinstance(actual, dict):
        return (isinstance(reference, dict) and actual.keys() == reference.keys()
                and all(values_equal(value, reference[key]) for key, value in actual.items()))
    if isinstance(actual, list):
        return (isinstance(reference, list) and len(actual) == len(reference)
                and all(values_equal(a, b) for a, b in zip(actual, reference)))
    if type(actual) in (int, float):
        return number(actual) and number(reference) and actual == reference
    return type(actual) is type(reference) and actual == reference


def validate_expectations(state, checkpoint, initial_cell=None):
    why = validate_state(state)
    if why:
        return why
    if not isinstance(checkpoint, dict) or not set(checkpoint) <= {
            "expect", "arrive", "expect_anim", "require_click_goal"}:
        return "unsupported checkpoint expectation"
    expect = checkpoint.get("expect", {})
    if not isinstance(expect, dict):
        return "malformed expected state"
    for field, value in expect.items():
        if field not in state or not values_equal(state[field], value):
            return f"expected {field}={value!r}; got {state.get(field)!r}"
    if "expect_anim" in checkpoint and state["anim_clip_name"] != checkpoint["expect_anim"]:
        return f"expected animation {checkpoint['expect_anim']!r}"
    for field in ("arrive", "require_click_goal"):
        if field in checkpoint and checkpoint[field] is not True:
            return f"{field} must be an explicit true requirement"
    if checkpoint.get("require_click_goal") or checkpoint.get("arrive"):
        if state["click_goal_count"] < 1 or state["click_goal"] is None:
            return "input never produced a live click goal"
    if checkpoint.get("arrive"):
        if not vector(initial_cell) or state["player_cell"] == initial_cell:
            return "arrival lacks an observed pre-input displacement"
        goal = [v + 0.5 for v in state["click_goal"]]
        if math.dist(state["player_cell"], goal) > 0.6:
            return "player did not arrive within 0.6 cells of clicked centre"
        if state["pending_goal"] is not None or state["path_goal_active"]:
            return "movement still has a pending/active goal"
    return ""


def select_scenarios(manifest, wanted=None):
    scenarios = manifest.get("scenarios") if isinstance(manifest, dict) else None
    if not isinstance(scenarios, list) or not scenarios:
        raise ValueError("manifest selection is empty")
    names = []
    for scenario in scenarios:
        if not isinstance(scenario, dict) or not isinstance(scenario.get("name"), str) \
                or re.fullmatch(r"[a-zA-Z0-9_-]+", scenario["name"]) is None:
            raise ValueError("invalid scenario name")
        names.append(scenario["name"])
    if len(set(names)) != len(names):
        raise ValueError("duplicate scenario names")
    selected = scenarios if wanted is None else [s for s in scenarios if s["name"] == wanted]
    if not selected:
        raise ValueError(f"unknown/empty scenario selection: {wanted!r}")
    for scenario in selected:
        if not isinstance(scenario.get("route"), str) or not scenario["route"] \
                or not isinstance(scenario.get("class"), str) or not scenario["class"] \
                or not isinstance(scenario.get("campaign"), str):
            raise ValueError("scenario lacks explicit route/class/campaign identity")
        shots = scenario.get("shots_ms")
        if not isinstance(shots, list) or not shots or not all(integer(v) for v in shots) \
                or shots != sorted(set(shots)):
            raise ValueError("scenario needs unique ordered nonnegative shots_ms")
        steps = scenario.get("steps")
        if not isinstance(steps, list):
            raise ValueError("scenario lacks an input timeline")
        previous = -1
        for step in steps:
            if not isinstance(step, dict) or set(step) != {"ms", "verb", "args"} \
                    or not integer(step["ms"]) or step["ms"] < previous \
                    or not isinstance(step["verb"], str) or not isinstance(step["args"], list) \
                    or not all(isinstance(a, str) and a and not any(c in a for c in "; \n\r")
                               for a in step["args"]):
                raise ValueError("malformed input timeline")
            previous = step["ms"]
        checkpoints = scenario.get("checkpoints")
        if not isinstance(checkpoints, dict) or any(str(k) not in {str(s) for s in shots}
                                                   for k in checkpoints):
            raise ValueError("expectations must belong to a declared shot")
        if "freeze_anim" in scenario and (steps or not number(scenario["freeze_anim"])
                                          or scenario["freeze_anim"] < 0):
            raise ValueError("freeze_anim is valid only for an input-free still")
        if any(key in scenario for key in ("pixel_gate", "pixel_gate_reason", "checkpoint")):
            raise ValueError("obsolete advisory/default checkpoint manifest")
    return selected


def _unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON field {key}")
        result[key] = value
    return result


def read_json(path):
    try:
        return json.loads(path.read_text(), object_pairs_hook=_unique_object,
                          parse_constant=lambda s: (_ for _ in ()).throw(ValueError(f"nonfinite JSON: {s}")))
    except (OSError, ValueError) as error:
        raise ValueError(f"cannot read valid JSON at {path}: {error}") from error


def _fresh(path, started_ns):
    if not path.is_file() or path.stat().st_mtime_ns < started_ns:
        raise ValueError(f"missing/stale required output: {path}")


def read_run(sidecar, scenario, expected_identity, run_id, started_ns):
    """Validate every exact declared time/state/image association before diffing."""
    from PIL import Image
    _fresh(sidecar, started_ns)
    run = read_json(sidecar)
    required = {"schema", "run_id", "identity", "scenario", "route", "steps",
                "shots_ms", "freeze_anim", "complete", "captures"}
    if not isinstance(run, dict) or set(run) != required or run["schema"] != SCHEMA \
            or not integer(run["schema"], 1) or run["complete"] is not True:
        raise ValueError("invalid/incomplete capture envelope")
    if not isinstance(run["run_id"], str) or not run["run_id"] or run["run_id"] != run_id:
        raise ValueError("wrong input/output run identity")
    if not isinstance(run["shots_ms"], list) or not all(integer(v) for v in run["shots_ms"]) \
            or not isinstance(run["steps"], list):
        raise ValueError("malformed output timeline identity")
    for step in run["steps"]:
        if not isinstance(step, dict) or set(step) != {"ms", "verb", "args"} \
                or not integer(step["ms"]) or not isinstance(step["verb"], str) \
                or not isinstance(step["args"], list) \
                or not all(isinstance(value, str) for value in step["args"]):
            raise ValueError("malformed completed-input identity")
    if run["freeze_anim"] is not None and not number(run["freeze_anim"]):
        raise ValueError("malformed still-freeze identity")
    for field in ("scenario", "route", "steps", "shots_ms"):
        expected = scenario["name"] if field == "scenario" else scenario[field]
        if run[field] != expected:
            raise ValueError(f"wrong input/output {field}")
    if run["freeze_anim"] != scenario.get("freeze_anim"):
        raise ValueError("wrong declared still freeze")
    identity = run["identity"]
    if not isinstance(identity, dict) or set(identity) != {
            "engine_root", "install_root", "profile", "class", "campaign", "template"}:
        raise ValueError("missing capture identity")
    for field in ("engine_root", "install_root", "class", "template"):
        if not isinstance(identity[field], str) or not identity[field]:
            raise ValueError(f"unset identity {field}")
    if not isinstance(identity["campaign"], str):
        raise ValueError("missing campaign identity")
    why = profile_error(identity["profile"])
    if why:
        raise ValueError(why)
    for key, value in expected_identity.items():
        if key not in identity or identity[key] != value:
            raise ValueError(f"wrong capture identity {key}")
    captures = run["captures"]
    if not isinstance(captures, list) or len(captures) != len(scenario["shots_ms"]):
        raise ValueError("missing/extra required captures")
    expected_images = {f"port-{ms}.png" for ms in scenario["shots_ms"]}
    if {p.name for p in sidecar.parent.glob("port-*.png")} != expected_images:
        raise ValueError("missing/extra declared PNG output")
    last_frame = 0
    last_tick = -1
    player_id = None
    initial_cell = None
    for shot, capture in zip(scenario["shots_ms"], captures):
        fields = {"shot_ms", "at_ms", "frame", "completed_steps", "image", "state"}
        if not isinstance(capture, dict) or set(capture) != fields \
                or not integer(capture["shot_ms"]) or capture["shot_ms"] != shot \
                or capture["image"] != f"port-{shot}.png":
            raise ValueError("wrong capture time/image association")
        expected_frame = max(1, math.ceil((shot - 0.5) * 60 / 1000))
        if not integer(capture["frame"], 1) or capture["frame"] < last_frame \
                or capture["frame"] != expected_frame \
                or not integer(capture["at_ms"]) or capture["at_ms"] < shot \
                or capture["at_ms"] != int(math.floor(capture["frame"] * 1000 / 60 + 0.5)):
            raise ValueError("wrong deterministic presented frame/time")
        completed = sum(step["ms"] <= capture["at_ms"] for step in scenario["steps"])
        if not integer(capture["completed_steps"]) or capture["completed_steps"] != completed:
            raise ValueError("wrong completed input steps at capture")
        why = validate_expectations(capture["state"], scenario["checkpoints"].get(str(shot), {}),
                                    initial_cell)
        if why:
            raise ValueError(f"shot {shot}: {why}")
        state = capture["state"]
        if state["session"]["content_identity"] != identity["profile"] \
                or state["session"]["start_class"] != identity["class"]:
            raise ValueError("live state belongs to another class/profile")
        if state["sim_tick"] < last_tick or (player_id is not None and player_id != state["player_id"]):
            raise ValueError("route changed actor identity or reversed simulation time")
        last_frame, last_tick, player_id = capture["frame"], state["sim_tick"], state["player_id"]
        if initial_cell is None and shot == 0 and completed == 0:
            initial_cell = state["player_cell"]
        path = sidecar.parent / capture["image"]
        _fresh(path, started_ns)
        try:
            with Image.open(path) as image:
                if image.format != "PNG" or image.size != SIZE:
                    raise ValueError(f"wrong PNG size/format: {path}")
                image.load()
        except OSError as error:
            raise ValueError(f"invalid PNG {path}: {error}") from error
    return run


def pixel_paths_equal(left, right):
    from PIL import Image, ImageChops
    with Image.open(left) as a, Image.open(right) as b:
        if a.format != "PNG" or b.format != "PNG" or a.size != SIZE or b.size != SIZE:
            return False, f"required PNG size is {SIZE}; got {a.size} vs {b.size}", 0
        diff = ImageChops.difference(a.convert("RGBA"), b.convert("RGBA"))
        channels = diff.split()
        maximum = ImageChops.lighter(ImageChops.lighter(channels[0], channels[1]),
                                     ImageChops.lighter(channels[2], channels[3]))
        changed = SIZE[0] * SIZE[1] - maximum.histogram()[0]
        return changed == 0, f"{changed} differing pixels" if changed else "", changed


def run_engine(engine, out, scenario, install, env):
    # Unique private directories make old artifacts unselectable; the nonce and
    # freshness check independently refuse cross-run output.
    directory = Path(tempfile.mkdtemp(prefix=f"{scenario['name']}-", dir=out))
    run_id = uuid.uuid4().hex
    sidecar = directory / f"{scenario['name']}.json"
    command = ["xvfb-run", "-a", "-s", "-screen 0 1024x768x24",
               "godot", "--path", str(engine), "--resolution", "1024x768",
               "--fixed-fps", "60", "--rendering-method", "forward_plus",
               "--rendering-driver", "vulkan", "--audio-driver", "Dummy", "--",
               f"--install={install}", f"--class={scenario['class']}",
               f"--campaign={scenario['campaign']}", f"--scenario={scenario['name']}",
               f"--checkpoint-out={sidecar}", f"--scenario-run-id={run_id}"]
    log_path = directory / "engine.log"
    started_ns = time.time_ns()
    with log_path.open("w") as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT,
                                timeout=300, env=env, cwd=engine)
    if result.returncode:
        raise ValueError(f"engine exited {result.returncode}; see {log_path}")
    identity = {"engine_root": str(engine), "install_root": str(install),
                "class": scenario["class"], "campaign": scenario["campaign"]}
    return read_run(sidecar, scenario, identity, run_id, started_ns), directory


def compare_runs(left, right, left_dir, right_dir):
    for field in ("identity", "scenario", "route", "steps", "shots_ms", "freeze_anim"):
        if left[field] != right[field]:
            return f"run {field} differs"
    if not left["captures"] or len(left["captures"]) != len(right["captures"]):
        return "required capture count differs/is empty"
    for a, b in zip(left["captures"], right["captures"]):
        for field in ("shot_ms", "at_ms", "frame", "completed_steps", "image"):
            if a[field] != b[field]:
                return f"capture {field} differs"
        why = compare_state(a["state"], b["state"])
        if why:
            return f"shot {a['shot_ms']} state: {why}"
        same, why, _ = pixel_paths_equal(left_dir / a["image"], right_dir / b["image"])
        if not same:
            return f"shot {a['shot_ms']} pixels: {why}"
    return ""


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--install", type=Path, required=True)
    parser.add_argument("--output-root", type=Path, required=True,
                        help="private artifact directory, outside the engine checkout")
    parser.add_argument("--scenario")
    args = parser.parse_args(argv)
    try:
        engine, install, out = (p.resolve() for p in (args.engine_root, args.install, args.output_root))
        manifest = read_json(engine / "tools/scenarios.json")
        scenarios = select_scenarios(manifest, args.scenario)
        if not (engine / "project.godot").is_file() or not install.is_dir():
            raise ValueError("explicit engine/install root does not exist")
        if out == engine or engine in out.parents:
            raise ValueError("artifact root must be private and outside the engine checkout")
        env = os.environ.copy()
        env.update(LC_ALL="C", TZ="UTC", PYTHONHASHSEED="0")
        version = subprocess.check_output(["godot", "--version"], text=True, env=env).strip()
        if version != GODOT_VERSION:
            raise ValueError(f"Godot version changed: {version}; expected {GODOT_VERSION}")
        out.mkdir(parents=True, exist_ok=True)
        failed = False
        for scenario in scenarios:
            try:
                left, left_dir = run_engine(engine, out, scenario, install, env)
                right, right_dir = run_engine(engine, out, scenario, install, env)
                why = compare_runs(left, right, left_dir, right_dir)
                if why:
                    raise ValueError(why)
                print(f"SCENARIO {scenario['name']}\tPASS\tstrict state/pixels x{len(left['captures'])}")
            except (ValueError, OSError, subprocess.SubprocessError) as error:
                failed = True
                print(f"SCENARIO {scenario['name']}\tFAIL\t{error}")
        return 1 if failed else 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"verify_scenarios: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
