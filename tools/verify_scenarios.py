#!/usr/bin/env python3
"""Strict engine repeat gate; not a native-retail equality certificate.

python3 tools/verify_scenarios.py --install /owned/install \
    --output-root /private/scenario-runs [--engine-root /checkout] [--scenario NAME]

Every declared PNG must have a fresh, validated after-input state in its
schema-2 ordered envelope. All state and all pixels compare exactly.

Hero recovery does not erase a corpse episode: runtime.corpse_history retains
the completed generation and source flags176; one hero_recovery transition
owns its restored resources, difficulty gold deduction and source events.
Current latches may reopen for live dispatch only after that committed pair.
Prior live/expired FX keep their original generation and factory reservations.
Session/actor/simulation schemas17/8/6 and the21-field corpse packet stay fixed.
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
import struct
import time
import uuid

GODOT_VERSION = "4.7.2.stable.arch_linux.ed1daf0bf"
SCHEMA = 2
SIZE = (1024, 768)
NATIVE_MAX_WEAPON_MODE = 13  # ActorMotion admits the Dwarf pistol; raw 14 normalizes to 12.


def integer(value, minimum=0):
    return (type(value) in (int, float) and minimum <= value < 2**63
            and math.isfinite(value) and value == int(value))


def number(value):
    return type(value) in (int, float) and -1e308 < value < 1e308 and math.isfinite(value)


def vector(value):
    return isinstance(value, list) and len(value) == 2 and all(map(number, value))


def sector_lifecycle_error(state):
    def pair(value):
        return isinstance(value, list) and len(value) == 2 \
            and all(type(v) in (int, float) and integer(v) and v < 100 for v in value)
    if not isinstance(state, dict) or set(state) != {"current", "visited"} \
            or not isinstance(state["visited"], list) or len(state["visited"]) > 10000:
        return "missing or malformed sector lifecycle"
    previous = -1
    visits = set()
    for coordinate in state["visited"]:
        if not pair(coordinate):
            return "invalid sector visit coordinate"
        key = coordinate[1] * 100 + coordinate[0]
        if key <= previous:
            return "duplicate or noncanonical sector visits"
        previous = key
        visits.add(tuple(coordinate))
    current = state["current"]
    if current is None:
        return "sector history has no current entry" if visits else ""
    if not pair(current) or tuple(current) not in visits:
        return "invalid or unvisited current sector"
    return ""


# Mirrors formats/triggers.gd PORTO_DOOR_NAMES, UNDERWORLD_DOOR_NAMES and the
# special names validate_script_triggers accepts with a non-zero reference.
PORTO_DOOR_NAMES = ("770", "771", "772", "773", "774", "775", "776", "735")
UNDERWORLD_DOOR_NAMES = ("83", "43", "38", "50", "51", "64", "65", "66", "67", "94", "95", "962")
SPECIAL_DOOR_NAMES = ("740", "chest701", "chest_demon4", "chest_demon2", "811", "860")


def door_named(names, self_id, group):
    return any(names.get(name, -1) == self_id for name in group)


def script_triggers_error(value, states):
    if not isinstance(states, list) or not all(bounded_int(v, 0, 65535) for v in states) \
            or not isinstance(value, dict) or set(value) != {"records", "names", "patches"} \
            or not isinstance(value["records"], list) or not isinstance(value["names"], dict) \
            or not isinstance(value["patches"], list):
        return "missing or malformed source trigger state"
    base = len(states)
    limit = base + len(value["records"])
    for index, record in enumerate(value["records"]):
        if not isinstance(record, dict) or set(record) != {
                "self", "flags", "ref", "state", "prerequisite"} \
                or not all(bounded_int(v, 0, 0xffffffff) for v in record.values()) \
                or record["self"] != base + index or record["flags"] not in (0x81, 0x82, 0x2081) \
                or record["ref"] > 0x7fffffff or record["prerequisite"] != 0 \
                or record["state"] > 65535:
            return "invalid source trigger definition"
        if record["ref"] != 0 or record["flags"] == 0x2081:
            porto = door_named(value["names"], record["self"], PORTO_DOOR_NAMES)
            if record["ref"] <= 16 or record["flags"] == 0x82 \
                    or (not porto and not door_named(
                        value["names"], record["self"], SPECIAL_DOOR_NAMES + UNDERWORLD_DOOR_NAMES)):
                return "invalid source trigger definition"
    for name, identity in value["names"].items():
        if not isinstance(name, str) or not name or name != name.lower() \
                or not bounded_int(identity, base, limit - 1):
            return "invalid source trigger name binding"
    keys = set()
    for patch in value["patches"]:
        if not isinstance(patch, list) or len(patch) != 4 \
                or not all(bounded_int(v) for v in patch) \
                or patch[0] >= 6400 or patch[1] >= 6400 \
                or patch[2] > 15 or patch[2] == 1 \
                or not base <= patch[3] < limit:
            return "invalid source trigger cell binding"
        key = (int(patch[0]) << 18) | (int(patch[1]) << 4) | int(patch[2])
        if key in keys:
            return "duplicate source trigger cell binding"
        keys.add(key)
    return ""


def ambient_source_error(value, session):
    fields = {"rng_state", "last_region", "clock_ms", "stats_duration_ms",
              "difficulty", "detail_level", "hero_set_counts", "last_tick",
              "hero_source_class", "hero_personal_flags", "sectors", "actors"}
    if not isinstance(value, dict) or set(value) != fields:
        return "missing or malformed ambient source lifetime"
    for key in ("last_region", "clock_ms", "stats_duration_ms", "hero_personal_flags"):
        if not bounded_int(value[key], 0, 0xffffffff):
            return f"invalid ambient source {key}"
    if not bounded_int(value["rng_state"], 1, 2147483646) \
            or not bounded_int(value["difficulty"], 0, 4) \
            or not bounded_int(value["detail_level"], 0, 2) \
            or not bounded_int(value["last_tick"], 0, session["tick"]) \
            or not bounded_int(value["hero_source_class"], 0, 15) \
            or not isinstance(value["hero_set_counts"], list) or len(value["hero_set_counts"]) != 100 \
            or not all(bounded_int(v, 0, 255) for v in value["hero_set_counts"]) \
            or not isinstance(value["sectors"], list) or not isinstance(value["actors"], list):
        return "invalid ambient settings, clock or source tables"
    registry = {row["id"]: row for row in session["actors"]}
    source_ids = set()
    previous = -1
    actor_fields = {"actor_id", "type", "level", "facing_degrees", "membership",
                    "alert", "source_flags", "source_class", "script_word",
                    "flags500", "personal_flags512", "state252", "state336", "life1232"}
    for row in value["actors"]:
        if not isinstance(row, dict) or set(row) != actor_fields \
                or not all(bounded_int(v, -2147483648) for v in row.values()):
            return "invalid ambient actor source fields"
        identity = row["actor_id"]
        if identity <= previous or identity not in registry \
                or registry[identity]["native_type"] != row["type"] \
                or not bounded_int(row["type"], 1, 65535) \
                or not 0 <= row["level"] <= 65535 \
                or not 0 <= row["facing_degrees"] <= 360 \
                or row["membership"] != 0 or row["source_class"] != 6:
            return "ambient actor identity or birth state differs from registry"
        previous = identity
        source_ids.add(identity)
    previous = -1
    retained_owners = set()
    for row in value["sectors"]:
        if not isinstance(row, dict) or set(row) != {
                "sector", "region", "environment_timestamp_ms", "timestamp_ms", "retained",
                "spawn_count_percent", "spawn_level_low", "spawn_level_high"} \
                or not isinstance(row["sector"], list) or len(row["sector"]) != 2 \
                or not all(bounded_int(v, 0, 99) for v in row["sector"]) \
                or not bounded_int(row["region"], 0, 255) \
                or not bounded_int(row["environment_timestamp_ms"], 0, 0xffffffff) \
                or not bounded_int(row["timestamp_ms"], 0, 0xffffffff) \
                or not all(bounded_int(row[k], 0, 65535) for k in (
                    "spawn_count_percent", "spawn_level_low", "spawn_level_high")) \
                or not isinstance(row["retained"], list):
            return "invalid ambient sector cache"
        key = row["sector"][1] * 100 + row["sector"][0]
        if key <= previous:
            return "duplicate or noncanonical ambient sector cache"
        previous = key
        for identity in row["retained"]:
            if not bounded_int(identity, 1) or identity not in source_ids or identity in retained_owners:
                return "invalid or multiply owned retained ambient actor identity"
            actor = registry[identity]
            if actor["flags"] & 1 == 0 and [
                    math.floor(actor["cell_x"] / 64), math.floor(actor["cell_y"] / 64)] != row["sector"]:
                return "dormant ambient actor disagrees with its retained sector owner"
            retained_owners.add(identity)
    return ""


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


def dialogue_error(dialogue, cast_records, actor_ids, hero_id=0):
    if dialogue is None:
        return ""
    fields = {"definitions", "completed", "quest_targets", "cast_bindings",
              "script_vars", "book", "autosaves", "quest_info", "source_state", "presentation"}
    if not isinstance(dialogue, dict) or set(dialogue) - {"compass_selection", "failed"} != fields \
            or not isinstance(dialogue["definitions"], list) \
            or not isinstance(dialogue["completed"], list) \
            or not isinstance(dialogue["book"], list) \
            or any(not isinstance(dialogue[k], dict)
                   for k in ("quest_targets", "cast_bindings", "script_vars", "presentation")) \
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
    failed = dialogue.get("failed", [])
    if not isinstance(failed, list) or not all(integer(v, 0) and not 2600 <= v <= 3599 for v in failed) \
            or len(set(failed)) != len(failed) or set(failed).intersection(dialogue["completed"]):
        return "malformed failed quest state"
    selection = dialogue.get("compass_selection", [1, -1])
    if not isinstance(selection, list) or len(selection) != 2 or not all(integer(v, -1) for v in selection):
        return "malformed compass selection"
    for quest, target in dialogue["quest_targets"].items():
        if not isinstance(quest, str) or re.fullmatch(r"-?\d+", quest) is None \
                or not isinstance(target, dict) or not {"cell", "radius"} <= set(target) <= {"cell", "radius", "handle"} \
                or ("handle" in target and not isinstance(target["handle"], str)) \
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
    incoming = {entry["handle"].lower(): entry for entry in cast_records}
    if len(incoming) != len(dialogue["cast_bindings"]):
        return "dialogue cast membership differs"
    for handle, binding in dialogue["cast_bindings"].items():
        if handle.lower() not in incoming:
            return "dialogue handle missing from cast"
        actor = binding["actor_id"]
        saved = incoming[handle.lower()]
        if saved["actor_id"] != actor or saved["deleted"] != binding["deleted"]:
            return "dialogue/cast actor lifecycle differs"
        if actor != 0 and not binding["deleted"] and actor not in actor_ids:
            return "dialogue actor missing from registry"
    presentation = dialogue["presentation"]
    if presentation:
        if set(presentation) != {"definition", "handle", "owner_id", "texts", "choices"} \
                or not isinstance(presentation["definition"], str) or not presentation["definition"] \
                or presentation["definition"] not in {
                    definition["name"] for definition in dialogue["definitions"][1:]} \
                or not isinstance(presentation["handle"], str) \
                or not bounded_int(presentation["owner_id"], 1) \
                or presentation["owner_id"] not in actor_ids \
                or not isinstance(presentation["texts"], list) \
                or any(not isinstance(key, str) or not key for key in presentation["texts"]) \
                or not isinstance(presentation["choices"], list) \
                or len(presentation["choices"]) > 5 \
                or not (presentation["texts"] or presentation["choices"]):
            return "malformed dialogue presentation"
        for choice in presentation["choices"]:
            if not isinstance(choice, dict) or set(choice) != {"key", "procedure"} \
                    or any(not isinstance(choice[k], str) or not choice[k] for k in ("key", "procedure")):
                return "malformed dialogue presentation choice"
        if not presentation["handle"]:
            if presentation["owner_id"] != hero_id:
                return "self dialogue presentation has a foreign owner"
        else:
            binding = next((binding for handle, binding in dialogue["cast_bindings"].items()
                            if handle.lower() == presentation["handle"].lower()), None)
            if not binding or binding["deleted"] or binding["actor_id"] != presentation["owner_id"]:
                return "NPC dialogue presentation lost source owner"
    why = source_state_error(dialogue["source_state"], dialogue["cast_bindings"], dialogue["definitions"])
    if why:
        return why
    # Multiple NPCs can share a definition; native retains only its last
    # actor back-reference, not a one-to-one mapping.
    for index, definition in enumerate(dialogue["definitions"]):
        actor = definition["actor_id"]
        if actor == hero_id and actor in actor_ids:
            continue
        if actor != 0 and not any(binding["dialogue"] == index
                and binding["actor_id"] == actor and not binding["deleted"]
                for binding in dialogue["cast_bindings"].values()):
            return "dialogue actor back-reference has no bound NPC"
    return ""

def source_state_error(source, bindings, definitions):
    if not isinstance(source, dict) or set(source) != {
            "mode", "hero_definition", "commands", "base_trigger_count", "base_triggers", "effects"} \
            or not bounded_int(source["mode"], 0, 3) \
            or not isinstance(source["hero_definition"], str) \
            or not isinstance(source["commands"], list) \
            or not isinstance(source["base_triggers"], list) \
            or not isinstance(source["effects"], list) \
            or not bounded_int(source["base_trigger_count"]):
        return "missing or malformed source state"
    if source["hero_definition"] and source["hero_definition"] not in {
            definition["name"] for definition in definitions}:
        return "absent hero source definition"
    surviving = source["base_triggers"]
    if any(not bounded_int(v, 0, source["base_trigger_count"] - 1) for v in surviving) \
            or len(set(surviving)) != len(surviving):
        return "invalid source base trigger identity"
    by_handle = {handle.lower(): binding for handle, binding in bindings.items()}
    for task in source["commands"]:
        if not isinstance(task, dict) or not isinstance(task.get("handle"), str) \
                or not bounded_int(task.get("kind")) \
                or task["handle"].lower() not in by_handle \
                or by_handle[task["handle"].lower()]["deleted"]:
            return "source task has no live source actor"
        kind = task["kind"]
        if kind == 5:
            if set(task) != {"handle", "kind"}:
                return "malformed task terminator"
        elif kind in (1, 9):
            fields = {"handle", "kind", "cell", "layer"}
            if kind == 1:
                fields |= {"started", "attempts", "origin"}
            if set(task) != fields or not int_pair(task["cell"]) \
                    or any(not bounded_int(v, 1, 6399) for v in task["cell"]) \
                    or not bounded_int(task["layer"], -1 if kind == 1 else 0, 15):
                return "malformed source destination task"
            if kind == 1:
                origin = task["origin"]
                if type(task["started"]) is not bool or not bounded_int(task["attempts"], 0, 5):
                    return "invalid source Goto phase/counter"
                if origin is not None and (not isinstance(origin, list) or len(origin) != 3
                        or any(not bounded_int(v, -2**31, 2**31 - 1) for v in origin[:2])
                        or not bounded_int(origin[2], 0, 15)):
                    return "invalid source Goto retry origin"
                if not task["started"] and (task["attempts"] or origin is not None) \
                        or task["attempts"] > 0 and origin is None \
                        or task["started"] and task["layer"] == -1:
                    return "inconsistent source Goto lifecycle"
        else:
            return "unsupported source FIFO task"
    for effect in source["effects"]:
        if not source_effect_valid(effect):
            return "unsupported or malformed pending source effect"
    return ""

def source_effect_valid(effect):
    if not isinstance(effect, dict) or not isinstance(effect.get("kind"), str) \
            or any(not isinstance(value, str) and not integer(value, -2**63) for value in effect.values()):
        return False
    if effect["kind"] == "PlaySound":
        return set(effect) == {"kind", "name"} and isinstance(effect["name"], str) and bool(effect["name"])
    if effect["kind"] == "ActorTaskMode":
        return set(effect) == {"kind", "event", "subtype", "value"} \
            and effect["event"] == 19 and effect["subtype"] == 3 and effect["value"] in (0, 1)
    if effect["kind"] != "InfoPlayer":
        return False
    mode = effect.get("mode")
    if mode == 100:
        return effect == {"kind": "InfoPlayer", "mode": 100, "movie_mode": 3}
    if mode == 7:
        return effect == {"kind": "InfoPlayer", "mode": 7, "event": 19,
                          "subtype": 4, "value": 0, "parameter": 0}
    if mode in (0, 1):
        return set(effect) == {"kind", "mode", "resource_key", "audio_event", "audio_subtype",
                               "audio_value", "event", "action", "font", "color"} \
            and isinstance(effect["resource_key"], str) and bool(effect["resource_key"]) \
            and effect["audio_event"] == 9 and effect["audio_subtype"] == 200 + mode and effect["audio_value"] == 1 \
            and effect["event"] == 11 and effect["action"] == 16 and effect["font"] == 3 and effect["color"] == 0
    return False


def script_lifetime_error(lifetime, session, actor_ids):
    if not isinstance(lifetime, dict) or set(lifetime) != {
            "game_active", "requests", "talk", "pending_pickup_id"} \
            or type(lifetime["game_active"]) is not bool \
            or not isinstance(lifetime["requests"], list) \
            or not bounded_int(lifetime["pending_pickup_id"]):
        return "missing or malformed script lifetime"
    talk = lifetime["talk"]
    if not isinstance(talk, dict) or set(talk) != {
            "hero_id", "target_id", "hero_body", "target_body", "equipment",
            "primary", "secondary", "endpoint", "layer", "radius"} \
            or any(not bounded_int(talk[k]) for k in ("hero_id", "target_id", "hero_body", "target_body")) \
            or not isinstance(talk["equipment"], list) or len(talk["equipment"]) != 4 \
            or any(not bounded_int(v, 0, 32351) for v in talk["equipment"]) \
            or not bounded_int(talk["primary"], 0, 3) \
            or not isinstance(talk["secondary"], str) \
            or not bounded_int(talk["layer"], -1, 65535) \
            or not bounded_int(talk["radius"], 0, 480):
        return "malformed pending talk"
    endpoint = talk["endpoint"]
    if endpoint is not None and (not isinstance(endpoint, list) or len(endpoint) != 2
                                 or any(not bounded_int(v, -2147483648, 2147483647) for v in endpoint)):
        return "malformed retained talk endpoint"
    if (endpoint is None) != (talk["layer"] == -1):
        return "talk endpoint/support lifetime differs"
    phase, secondary = talk["primary"], talk["secondary"]
    if (phase == 0 and (secondary != "idle" or endpoint is not None or talk["radius"] != 0)) \
            or (phase == 1 and (endpoint is None or talk["radius"] == 0 or secondary not in {
                "queued", "moving", "move_completed", "move_failed", "completed", "failed"})) \
            or (phase == 2 and (talk["radius"] == 0 or secondary not in {
                "talk_queued", "talking", "talk_completed", "failed"})) \
            or (phase == 3 and (talk["radius"] == 0 or secondary not in {"talk_completed", "failed"})):
        return "talk primary/secondary lifetime differs"
    if talk["target_id"] == 0:
        if any(talk[k] != 0 for k in ("hero_id", "hero_body", "target_body")) \
                or phase != 0 or any(talk["equipment"]):
            return "inactive talk has retained state"
    elif talk["hero_id"] != session["player_id"] or talk["target_id"] == talk["hero_id"] \
            or talk["hero_id"] not in actor_ids or talk["target_id"] not in actor_ids \
            or any(not bounded_int(talk[k], 1, 32351) for k in ("hero_body", "target_body")):
        return "pending talk has no real hero/target/body"
    if phase == 2 and secondary in {"talk_queued", "talking"}:
        presentation = session["dialogue"]["presentation"] if session["dialogue"] else {}
        active = presentation and presentation.get("owner_id") == talk["target_id"] \
            and bool(presentation.get("handle"))
        queued = secondary == "talk_queued" and any(
            isinstance(request, dict) and request.get("owner_id") == talk["target_id"]
            and bool(request.get("handle")) for request in lifetime["requests"])
        if not active and not queued:
            return "saved secondary talk lost FIFO/presentation ownership"
    dialogue = session["dialogue"]
    definitions = {definition["name"] for definition in dialogue["definitions"]} if dialogue else set()
    bindings = {handle.lower(): binding for handle, binding in dialogue["cast_bindings"].items()} if dialogue else {}
    for request in lifetime["requests"]:
        if not isinstance(request, dict) or set(request) != {"definition", "owner_id", "handle"} \
                or not isinstance(request["definition"], str) or request["definition"] not in definitions \
                or not isinstance(request["handle"], str) or not bounded_int(request["owner_id"], 1) \
                or request["owner_id"] not in actor_ids:
            return "malformed pending dialogue request"
        if not request["handle"]:
            if request["owner_id"] != session["player_id"]:
                return "pending self dialogue has a foreign owner"
        else:
            binding = bindings.get(request["handle"].lower())
            if not binding or binding["deleted"] or binding["actor_id"] != request["owner_id"]:
                return "pending NPC dialogue lost source owner"
    pickup = lifetime["pending_pickup_id"]
    if pickup and not any(item["instance_id"] == pickup and item["location"] == 0 for item in session["items"]):
        return "pending pickup has no ground instance"
    return ""



def bounded_int(value, low=0, high=9007199254740991):
    return integer(value, low) and value <= high


def int_pair(value):
    return vector(value) and all(bounded_int(v, -2**31, 2**31 - 1) for v in value)


def f32(value):
    return struct.unpack("<f", struct.pack("<f", value))[0]


def input_clock_error(clock, optional=False):
    if optional and clock == {}:
        return ""
    fields = {"clock", "press_clock", "last_moving_poll", "left_down", "direct_active"}
    if not isinstance(clock, dict) or set(clock) != fields \
            or any(not number(clock[k]) for k in ("clock", "press_clock", "last_moving_poll")) \
            or any(type(clock[k]) is not bool for k in ("left_down", "direct_active")):
        return "invalid source input clock"
    return ""


def movement_error(m):
    fields = {
        "configured", "steering_qualified", "walk_speed", "run_speed", "percentage",
        "actor_multiplier", "game_speed", "mode", "rate", "creature_flags", "is_horse",
        "linked_ref", "state252", "substate254", "positioned", "world_position",
        "distance_q16", "axis_q10", "previous_direction", "turn_accumulator", "elapsed",
        "last_update", "local_target", "previous_cell", "older_cell", "direct_active",
        "turn_context_a", "turn_context_b",
    }
    if not isinstance(m, dict) or set(m) != fields:
        return "missing/unknown native movement fields"
    if any(type(m[k]) is not bool for k in (
            "configured", "steering_qualified", "is_horse", "positioned", "direct_active")):
        return "invalid native movement boolean"
    for key in ("walk_speed", "run_speed", "creature_flags", "state252", "substate254"):
        if not bounded_int(m[key], 0, 65535):
            return f"invalid native movement {key}"
    for key, low, high in (
            ("percentage", 0, 32767), ("mode", 0, 2), ("rate", 0, 32767),
            ("linked_ref", 0, 0xffffffff), ("distance_q16", 0, 92681),
            ("last_update", 0, 0xffffffff),
            ("turn_context_a", -1, 0xffffffff), ("turn_context_b", -1, 0xffffffff)):
        if not bounded_int(m[key], low, high):
            return f"invalid native movement {key}"
    for key in ("actor_multiplier", "game_speed", "turn_accumulator", "elapsed"):
        if not number(m[key]) or not 0 <= m[key] <= 3.4028234663852886e38:
            return f"invalid native movement {key}"
    for key in ("world_position", "axis_q10", "previous_cell", "older_cell"):
        if not int_pair(m[key]):
            return f"invalid native movement {key}"
    if any(abs(v) >= 1024 for v in m["axis_q10"]):
        return "invalid native Q10 residue"
    for key in ("previous_direction", "local_target"):
        if key == "local_target" and m[key] is None:
            continue
        if not vector(m[key]) or any(abs(v) > 3.4028234663852886e38 for v in m[key]):
            return f"invalid native movement {key}"
    if m["configured"]:
        if m["mode"] not in (1, 2) or not 0 < m["actor_multiplier"] <= 3.4028234663852886e38 \
                or not 0 < m["game_speed"] <= 3.4028234663852886e38:
            return "invalid native configured movement"
        if m["walk_speed"] == 0 and m["run_speed"] == 0:
            return "native configured speed inputs are missing"
    elif m["rate"] != 0:
        return "unconfigured native movement has a rate"
    return ""


class SourceSequence(tuple):
    """Retain Variant kind where equal tuple values have different owners."""
    def __new__(cls, kind, values):
        result = super().__new__(cls, values)
        result.kind = kind
        return result


def source_data(encoded):
    """Decode only data emitted by the source owners; never instantiate objects.

    Godot4.7.2 core/io/marshalls.cpp and core/variant/variant.h define the
    framing. Hex remains the comparison representation, preserving exact types,
    insertion order and float bits; this decode validates ownership/lifetimes.
    Vector/numeric packed tuples retain their Variant kind for owner admission;
    e.g. PackedInt32Array coordinates cannot impersonate a Vector2i cell head.
    """
    # BASIS17 stores rows[i][j], nine real_t lanes after the header; FLAG64
    # selects nine doubles, not a nested Vector3 array. Godot4.7 marshalls.cpp
    # decode533-561 / encode1684-1697; no Godot object or resource construction.
    if not isinstance(encoded, str) or len(encoded) > 16777216 \
            or not re.fullmatch(r"(?:[0-9a-f]{2})+", encoded):
        raise ValueError("noncanonical source data")
    data = bytes.fromhex(encoded)
    position = 0

    def take(size):
        nonlocal position
        if size < 0 or position + size > len(data):
            raise ValueError("truncated source data")
        value = data[position:position + size]
        position += size
        return value

    def unpack(fmt):
        return struct.unpack("<" + fmt, take(struct.calcsize("<" + fmt)))

    def string(terminated=False):
        size, = unpack("I")
        raw = take(size)
        if terminated:
            if not raw or raw[-1] != 0:
                raise ValueError("unterminated source packed string")
            raw = raw[:-1]
        value = raw.decode("utf-8")
        if any(take(-size % 4)):
            raise ValueError("noncanonical source padding")
        return value

    def declaration(kind):
        if kind == 0:
            return None
        if kind != 1:
            raise ValueError("object/script source container")
        dtype, = unpack("I")
        if dtype not in {0, 1, 2, 3, 4, 5, 6, 9, 10, 17, 21, 27, 28, 29, 30, 31, 32, 33, 34}:
            raise ValueError("unsupported source container declaration")
        return dtype

    def value(depth=0):
        if depth > 64:
            raise ValueError("source data depth exceeds owner contract")
        header, = unpack("I")
        dtype, flags = header & 0xff, header >> 16
        if header & 0xff00:
            raise ValueError("unknown source type header")
        allowed = 15 if dtype == 27 else (3 if dtype == 28 else (
            1 if dtype in {2, 3, 5, 9, 17} else 0))
        if flags & ~allowed:
            raise ValueError("unknown source data flags")
        if dtype == 0:
            result = None
        elif dtype == 1:
            boolean, = unpack("I")
            if boolean not in (0, 1):
                raise ValueError("noncanonical source boolean")
            result = bool(boolean)
        elif dtype == 2:
            result, = unpack("q" if flags else "i")
        elif dtype == 3:
            result, = unpack("d" if flags else "f")
            if not math.isfinite(result):
                raise ValueError("nonfinite source number")
        elif dtype in {4, 21}:
            result = string()
        elif dtype in {5, 6, 9, 10, 17}:
            size = 9 if dtype == 17 else (2 if dtype in {5, 6} else 3)
            code = "i" if dtype in {6, 10} else ("d" if flags else "f")
            result = SourceSequence(dtype, unpack(code * size))
            if any(not math.isfinite(member) for member in result):
                raise ValueError("nonfinite source vector")
        elif dtype in {27, 28}:
            key_type = declaration(flags & 3)
            item_type = declaration((flags >> 2) & 3) if dtype == 27 else key_type
            count, = unpack("I")
            if count > (len(data) - position) // (8 if dtype == 27 else 4):
                raise ValueError("invalid source container count")
            result = {} if dtype == 27 else []
            for _ in range(count):
                if dtype == 27:
                    key_kind, key = value(depth + 1)
                    if key_type not in (None, 0, key_kind) or type(key) not in (str, int):
                        raise ValueError("unsupported source dictionary key")
                    if key in result:
                        raise ValueError("duplicate source dictionary key")
                member_kind, member = value(depth + 1)
                if item_type not in (None, 0, member_kind):
                    raise ValueError("source container element type differs")
                if dtype == 27:
                    result[key] = member
                else:
                    result.append(member)
        elif dtype in {29, 30, 31, 32, 33, 34}:
            count, = unpack("I")
            if count > len(data) - position:
                raise ValueError("invalid source packed count")
            if dtype == 29:
                result = take(count)
                if any(take(-count % 4)):
                    raise ValueError("noncanonical source byte padding")
            elif dtype == 34:
                result = tuple(string(terminated=True) for _ in range(count))
            else:
                code = {30: "i", 31: "q", 32: "f", 33: "d"}[dtype]
                result = SourceSequence(dtype, unpack(code * count))
                if any(not math.isfinite(member) for member in result):
                    raise ValueError("nonfinite source packed number")
        else:
            raise ValueError("unsupported or object-bearing source type")
        return dtype, result

    _, result = value()
    if position != len(data):
        raise ValueError("trailing source data")
    return result


def pursuit_error(state):
    fields = {"target_xy", "endpoint", "layer", "support", "mode", "stop_mode", "radius",
              "live_reference", "transient_reference", "inverted", "secondary", "substate",
              "retry", "attempt", "retreat_attempt", "force", "last_endpoint",
              "request_counter", "points", "cursor", "admission", "ray_result"}
    if not isinstance(state, dict) or set(state) != fields:
        return "missing native actor-owned pursuit"
    for field in ("target_xy", "endpoint", "last_endpoint"):
        if not int_pair(state[field]):
            return "invalid raw pursuit " + field
    limits = {"layer": 15, "support": 0xffffffff, "stop_mode": 255, "radius": 32767,
              "live_reference": 65535, "transient_reference": 65535, "secondary": 2,
              "substate": 2, "retry": 1, "attempt": 255, "retreat_attempt": 255, "ray_result": 4}
    for field in ("layer", "support", "mode", "stop_mode", "radius", "live_reference",
                  "transient_reference", "secondary", "substate", "retry", "attempt",
                  "retreat_attempt", "force", "request_counter", "cursor", "ray_result"):
        if not bounded_int(state[field], 0, limits.get(field, 2**31 - 1)):
            return "invalid pursuit " + field
    if state["mode"] != 0 or state["force"] not in (0, 123) \
            or not bounded_int(state["admission"], -1, 1) \
            or type(state["inverted"]) is not bool \
            or not isinstance(state["points"], list) or len(state["points"]) > 15 \
            or any(not int_pair(point) for point in state["points"]):
        return "unsupported ordinary pursuit route"
    if state["cursor"] > len(state["points"]) \
            or state["live_reference"] == 0 and (state["points"] or state["transient_reference"] != 0) \
            or state["secondary"] == 1 and state["live_reference"] == 0:
        return "pursuit route lost its live secondary owner"
    return ""


def corpse_error(state):
    integers = {"source_id", "source_reference", "source_body", "source_model_entry",
                "generation", "primary", "primary_substate", "secondary",
                "secondary_substate", "selected_motion", "control_identity",
                "selection_draws", "entry_draw"}
    latches = {"requested", "selection_done", "finished_latch", "post_effects",
               "spatial_retired", "removed", "recovery_emitted"}
    if not isinstance(state, dict) or set(state) != integers | latches | {"death_time"}:
        return "missing native corpse continuation"
    if any(not bounded_int(state[key], -1 if key == "entry_draw" else 0, 0xffffffff)
           for key in integers) or any(type(state[key]) is not bool for key in latches):
        return "invalid native corpse operands/latches"
    stamp = state["death_time"]
    if not isinstance(stamp, str) or not re.fullmatch(r"[0-9a-f]{16}", stamp) \
            or not math.isfinite(struct.unpack("<d", bytes.fromhex(stamp))[0]):
        return "invalid exact native corpse timestamp"
    if state["entry_draw"] > 100 or state["selection_draws"] > 6 \
            or state["primary"] not in (0, 9) or state["primary_substate"] not in (0, 1, 2) \
            or state["secondary"] not in (0, 6) or state["secondary_substate"] not in (0, 1, 2, 3):
        return "invalid native corpse stage/conditional draws"
    if not state["requested"]:
        if any(state[key] != (-1 if key == "entry_draw" else 0) for key in integers) \
                or any(state[key] for key in latches):
            return "inactive native corpse has lifecycle operands"
        return ""
    if state["source_id"] <= 0 or state["source_reference"] <= 0 or state["generation"] <= 0 \
            or state["source_body"] not in (1, 313, 308) or not state["selection_done"] \
            or state["selected_motion"] not in (168, 173, 174, 228, 229, 230, 231, 232, 233):
        return "native corpse identity/selected motion differs"
    if state["recovery_emitted"]:
        if state["source_body"] != 1 or state["primary"] != 0 or state["secondary"] != 0 \
                or state["primary_substate"] != 0 or state["secondary_substate"] != 0 \
                or state["finished_latch"] or not state["post_effects"] \
                or state["spatial_retired"] or state["removed"]:
            return "native hero recovery stage differs"
    elif state["primary"] != 9 or state["secondary"] != 6 or state["secondary_substate"] == 0:
        return "active native corpse stage differs"
    if state["spatial_retired"] != (state["secondary_substate"] == 3) \
            or state["spatial_retired"] and state["primary_substate"] != 2 \
            or state["removed"] and not state["spatial_retired"] \
            or state["finished_latch"] and state["control_identity"] <= 0:
        return "native corpse retirement/control latch differs"
    return ""


def corpse_generation_owners(actor):
    """Return committed corpse episodes, without rebinding old FX to new life."""
    source = actor["native_source"]
    runtime = source_data(source["runtime"])
    owners = {row["corpse"]["generation"]: row for row in runtime.get("corpse_history", [])}
    corpse = source["corpse"]
    if corpse["requested"] and not corpse["recovery_emitted"]:
        owners[corpse["generation"]] = {"corpse": corpse, "flags176": runtime["flags176"]}
    return owners


def corpse_history_error(actor, runtime):
    history = runtime.get("corpse_history", [])
    if not isinstance(history, list):
        return "native corpse generation history is not an array"
    source, current = actor["native_source"], actor["native_source"]["corpse"]
    previous = 0
    for row in history:
        if not isinstance(row, dict) or set(row) != {"corpse", "flags176"} \
                or not bounded_int(row["flags176"], 0, 0xffffffff) or not row["flags176"] & 2:
            return "native corpse history lost source flags176"
        corpse = row["corpse"]
        why = corpse_error(corpse)
        if why:
            return why
        if actor["native_type"] != 1 or corpse["source_body"] != 1 \
                or corpse["source_id"] != actor["id"] or corpse["source_reference"] != source["reference"] \
                or not current["requested"] or corpse["source_model_entry"] != current["source_model_entry"] \
                or corpse["generation"] != previous + 1 or corpse["generation"] > current["generation"] \
                or corpse["secondary_substate"] != 2 or not corpse["post_effects"] \
                or corpse["control_identity"] <= 0 \
                or corpse["recovery_emitted"] or corpse["removed"] or corpse["spatial_retired"]:
            return "native corpse history aliases/uncompleted/foreign generation"
        previous = corpse["generation"]
    expected = current["generation"] - (not current["recovery_emitted"]) if current["requested"] else 0
    if actor["native_type"] == 1 and previous != expected:
        return "native hero corpse generation lost completed source history"
    if current["recovery_emitted"]:
        before = history[-1]["corpse"]
        reset = {"primary", "primary_substate", "secondary", "secondary_substate",
                 "finished_latch", "recovery_emitted"}
        if any(current[key] != before[key] for key in current if key not in reset):
            return "native recovered corpse impersonates completed source episode"
    return ""


def source_actor_error(actor, retired=False):
    source = actor["native_source"]
    fields = {"reference", "runtime", "profile", "profile_revision", "profile_level",
              "target_id", "melee", "pursuit", "corpse", "death_consumed", "reward_consumed", "generation_consumed"}
    if not isinstance(source, dict) or set(source) != fields:
        return "missing source actor continuation"
    why = pursuit_error(source["pursuit"])
    if why:
        return why
    why = corpse_error(source["corpse"])
    if why:
        return why
    for field in ("reference", "target_id", "profile_revision", "profile_level"):
        if not bounded_int(source[field], -1 if field.startswith("profile_") else 0, 2**31 - 1):
            return "invalid source actor " + field
    try:
        runtime, profile = source_data(source["runtime"]), source_data(source["profile"])
    except (ValueError, UnicodeError, struct.error) as error:
        return str(error)
    if not isinstance(runtime, dict) or not isinstance(profile, dict):
        return "source actor runtime/profile is not a dictionary"
    if source["reference"] and (not bounded_int(runtime.get("reference"), 1, 2**31 - 1)
                                or runtime["reference"] != source["reference"]):
        return "source actor creation reference differs"
    if not source["reference"] and (runtime or profile):
        return "unmapped actor acquired native source state"
    if source["reference"]:
        # Consumer-owned latches, not constructor defaults or recomputed retail stats.
        runtime_ints = ("action96", "dialogue581", "flags695", "state336", "state338",
                        "group", "class", "flags500", "flags512", "flags696",
                        "hp_cache", "cell_entry_order", "flags176", "flags177", "flags179",
                        "field288", "recovery701", "recovery705", "recovery709")
        if any(type(runtime.get(key)) is not int for key in runtime_ints) \
                or not bounded_int(runtime["hp_cache"], 0, actor["hp_max"]) \
                or type(runtime.get("secondary")) is not int \
                or runtime["state336"] != runtime["secondary"] \
                or not isinstance(runtime.get("relations924"), SourceSequence) \
                or runtime["relations924"].kind != 30 or runtime["cell_entry_order"] <= 0:
            return "source actor life/action/relations/occupancy runtime differs"
        if not bounded_int(runtime["flags176"], 0, 0xffffffff) \
                or runtime["flags177"] != (runtime["flags176"] >> 8) & 0xff \
                or runtime["flags179"] != (runtime["flags176"] >> 24) & 0xff:
            return "native full flags176 differ from their byte lanes"
        why = corpse_history_error(actor, runtime)
        if why:
            return why
        if source["corpse"]["requested"] and type(runtime.get("corpse_nearby869")) is not bool:
            return "native corpse lost its sampled primary-entry neighborhood"
        if any(not number(runtime.get(key)) for key in ("primary_interval516", "primary_clock520")):
            return "source actor group scheduler lacks finite timers"
        interval = struct.unpack("<f", struct.pack("<f", 0.3))[0] \
            if runtime["class"] == 1 and source["reference"] <= 16 else 5.0
        if runtime.get("origin") == "authored":
            tags = runtime.get("creation_tags")
            if not isinstance(tags, list):
                return "source group scheduler lacks original authored tags"
            initial_wake = False
            for tag in tags:
                if not isinstance(tag, list) or not tag or type(tag[0]) is not int:
                    return "source group scheduler original argument framing differs"
                if tag[0] == 18:
                    initial_wake = True
                elif tag[0] in (19, 20, 43, 46, 47, 48, 49, 50, 66, 67, 68, 70, 76, 133, 138):
                    initial_wake = False  # _source_creation_flags replaces the low word.
            if initial_wake:
                interval = 2.5
        if runtime["primary_interval516"] != interval or not 0 <= runtime["state338"] <= 65535:
            return "source actor group scheduler interval/substate differs"
        if not bounded_int(profile.get("hp_max"), 1, 2**31 - 1) \
                or profile["hp_max"] != actor["hp_max"]:
            return "source actor profile life owner differs"
        if runtime.get("origin") != "ambient":
            for field, expected in (("reference", source["reference"]), ("type", actor["native_type"]),
                                    ("class", runtime["class"]), ("flags", actor["native_flags"]),
                                    ("flags696", runtime["flags696"])):
                if not number(profile.get(field)) or profile[field] != expected:
                    return "source actor cached profile identity differs"
            if not bounded_int(runtime.get("flags"), 0, 0xffffffff) \
                    or runtime["flags"] != actor["native_flags"] \
                    or not bounded_int(runtime.get("weapon_mode"), 0, NATIVE_MAX_WEAPON_MODE) \
                    or not bounded_int(profile.get("weapon_mode"), 0, NATIVE_MAX_WEAPON_MODE) \
                    or runtime["weapon_mode"] != profile["weapon_mode"] \
                    or not bounded_int(profile.get("level"), 0, 2**31 - 1) \
                    or profile["level"] != source["profile_level"]:
                return "source actor runtime/reference/profile join differs"
            motion = actor["native_motion"]
            if motion is None:
                if not isinstance(runtime.get("motion_admission_error"), str):
                    return "source actor lacks motion metadata without a source refusal"
            elif profile.get("movement") != actor["native_movement"]["percentage"] \
                    or runtime["weapon_mode"] != motion["weapon_mode"]:
                return "source actor movement/control profile join differs"
    stages = ("death_consumed", "reward_consumed", "generation_consumed")
    if any(type(source[field]) is not bool for field in stages) \
            or (source["reward_consumed"] or source["generation_consumed"]) and not source["death_consumed"] \
            or source["death_consumed"] and actor["hp"] != 0 and not source["corpse"]["recovery_emitted"]:
        return "source lethal/reward/generation ordering differs"
    melee = source["melee"]
    ints = {"phase", "substate", "source_id", "target_id", "generation", "cycle",
            "control_identity", "motion_id", "byte396", "byte397", "byte398",
            "skill_id", "skill_mode", "event_serial"}
    if not isinstance(melee, dict) or set(melee) != ints | {"scale", "pending_events"} \
            or any(not bounded_int(melee[key], 0, 2**31 - 1) for key in ints):
        return "source melee continuation differs"
    if melee["phase"] not in (0, 3) or melee["substate"] not in (0, 1, 2) \
            or melee["byte396"] > 1 or melee["byte397"] not in (0, 1, 3, 7) \
            or melee["byte398"] > 255 or melee["skill_mode"] > 255 \
            or melee["source_id"] not in (0, actor["id"]):
        return "source melee ownership/latches differ"
    try:
        if not isinstance(melee["scale"], str) or not re.fullmatch(r"[0-9a-f]{16}", melee["scale"]) \
                or not math.isfinite(struct.unpack("<d", bytes.fromhex(melee["scale"]))[0]):
            return "source melee scale differs"
        events = source_data(melee["pending_events"])
    except (ValueError, UnicodeError, struct.error) as error:
        return str(error)
    if not isinstance(events, list):
        return "source melee events are not an array"
    motion = actor["native_motion"]
    if melee["phase"] == 3 and (motion is None or melee["source_id"] <= 0 \
            or melee["target_id"] <= 0 or melee["source_id"] == melee["target_id"] \
            or melee["substate"] == 1 and (melee["control_identity"] <= 0 \
                or melee["control_identity"] not in {
                    motion["active_identity"], motion["queued_identity"], motion["request_identity"]})):
        return "source melee control binding differs"
    previous = 0
    for event in events:
        if not isinstance(event, dict) or not bounded_int(event.get("serial"), previous + 1, melee["event_serial"]) \
                or any(event.get(key) != melee[key] for key in ("source_id", "target_id", "generation")) \
                or event.get("event_kind") != 5 or event.get("marker") not in (1, 2) \
                or not isinstance(event.get("profile"), dict) or not isinstance(event.get("source_operands"), dict):
            return "source melee pending event identity differs"
        previous = event["serial"]
    corpse = source["corpse"]
    if corpse["requested"]:
        if corpse["source_id"] != actor["id"] or corpse["source_reference"] != source["reference"] \
                or corpse["source_body"] != actor["native_type"] or motion is None \
                or corpse["source_model_entry"] != motion["model_entry"] \
                or corpse["removed"] != retired:
            return "native corpse lost its actor/reference/model owner"
        if not corpse["recovery_emitted"]:
            stamp = struct.unpack("<d", bytes.fromhex(corpse["death_time"]))[0]
            if not runtime["flags176"] & 2:
                return "native corpse lost source lethal flags176 ownership"
            if actor["native_type"] == 1 and (source["reward_consumed"] or source["generation_consumed"]):
                return "native hero corpse acquired nonhero reward/generation consumption"
            if not source["death_consumed"] or actor["hp"] != 0 or actor["flags"] & 1 \
                    or actor["native_movement"]["state252"] != 9 or melee["phase"] != 0 \
                    or source["pursuit"]["live_reference"] != 0 \
                    or actor["native_movement"]["substate254"] != corpse["primary_substate"]:
                return "native corpse disagrees with lethal/action ownership"
            if runtime.get("secondary") != corpse["secondary"] \
                    or runtime.get("state336") != corpse["secondary"] \
                    or runtime.get("state338") != corpse["secondary_substate"] \
                    or runtime.get("primary_substate") != corpse["primary_substate"] \
                    or runtime.get("death_time") != stamp \
                    or runtime.get("field288") != int(corpse["post_effects"]) \
                    or corpse["spatial_retired"] == actor["native_movement"]["positioned"]:
                return "native corpse runtime/timestamp/spatial joins differ"
            if motion["native_death_type"] != actor["native_type"] \
                    or corpse["control_identity"] != motion["active_identity"] \
                    or corpse["selected_motion"] != motion["active"] \
                    or corpse["finished_latch"] != bool(actor["native_flags"] & 0x02000000):
                return "native corpse lost its installed/finished control"
        else:
            #818A60C resets primary/secondary and releases corpse control. The
            #immutable history and recovery row own the spent lethal episode.
            if actor["native_type"] != 1 or actor["hp"] <= 0 or not actor["flags"] & 1 \
                    or any(source[key] for key in stages) or retired \
                    or motion["native_death_type"] != 0:
                return "native recovered hero lost restored life/spent episode ownership"
    elif retired or source["death_consumed"] and source["reference"] != 0 \
            and motion is not None and motion["native_death_type"] != 0:
        return "unrequested corpse acquired retired presence/death control"
    return ""


def population_error(context):
    key = "corpse_object_population"
    if key not in context:
        return "cObject roster has no producer boundary" if "corpse_objects" in context else ""
    proof = context[key]
    fields = {"schema", "boundary", "bootstrap_sha256", "funkcode_sha256", "static_records",
              "static869_declarations", "object_declarations", "bootstrap869_declarations",
              "procedure_scopes", "door_declarations", "door_offsets", "blocked_producers",
              "door_population_complete", "door_execution_outcomes", "execution_serial",
              "executions", "refused_producer"}
    if not isinstance(proof, dict) or set(proof) != fields \
            or proof["schema"] != 1 or proof["boundary"] != "ordinary-seraphim-quest9" \
            or any(not bounded_int(proof[field], 0, 2**31 - 1) for field in (
                "schema", "static_records", "static869_declarations", "bootstrap869_declarations",
                "object_declarations", "door_declarations", "execution_serial")) \
            or proof["static_records"] <= 0 or proof["static869_declarations"] != 0 \
            or proof["bootstrap869_declarations"] != 0 \
            or proof["blocked_producers"] != ["native_art1044", "world_save_import",
                "unadmitted_createobj8", "unadmitted_native_factory"] \
            or type(proof["door_population_complete"]) is not bool \
            or not isinstance(proof["refused_producer"], str) or proof["refused_producer"]:
        return "ordinary cObject producer boundary is malformed or refused"
    for field in ("bootstrap_sha256", "funkcode_sha256"):
        if not isinstance(proof[field], str) or not re.fullmatch(r"[0-9a-f]{64}", proof[field]):
            return "cObject producer fingerprint differs"
    if any(not isinstance(proof[field], list) for field in (
            "procedure_scopes", "door_offsets", "door_execution_outcomes", "executions")):
        return "cObject producer provenance is not an array"
    scopes = set()
    for scope in proof["procedure_scopes"]:
        if not isinstance(scope, str) or not scope or scope != scope.lower() or scope in scopes:
            return "cObject procedure provenance is malformed/duplicated"
        scopes.add(scope)
    doors = set()
    for origin in proof["door_offsets"]:
        if not isinstance(origin, dict) or set(origin) != {"scope", "offset"} \
                or not isinstance(origin["scope"], str) \
                or not bounded_int(origin["offset"], 0, 2**31 - 1) \
                or origin["scope"] != "startcode" and origin["scope"] not in scopes:
            return "cObject door provenance differs"
        identity = (origin["scope"], origin["offset"])
        if identity in doors:
            return "cObject door provenance duplicates"
        doors.add(identity)
    if len(doors) != proof["door_declarations"] or len(doors) > proof["object_declarations"]:
        return "cObject door census lost its producer"
    executions = {}
    for serial, birth in enumerate(proof["executions"], 1):
        if not isinstance(birth, dict) or set(birth) != {
                "serial", "source_reference", "scope", "offset", "type"} \
                or not isinstance(birth["scope"], str) or not birth["scope"] \
                or birth["serial"] != serial or not bounded_int(birth["serial"], 1, 2**31 - 1) \
                or not bounded_int(birth["source_reference"], 1, 0xffffffff) \
                or birth["source_reference"] in executions \
                or not bounded_int(birth["offset"], 0, 2**31 - 1) \
                or not bounded_int(birth["type"], 1, 32351) or birth["type"] == 869:
            return "cObject execution lost its committed native lifetime"
        executions[birth["source_reference"]] = birth
    if proof["execution_serial"] != len(executions):
        return "cObject execution cursor differs"
    rows = context.get("corpse_objects", [])
    if not isinstance(rows, list):
        return "cObject spatial roster is not an array"
    live = {}
    for row in rows:
        if not isinstance(row, dict) \
                or any(not bounded_int(row.get(field), 0, 0xffffffff) for field in (
                    "type", "flags20", "layer", "source_reference", "sector_id", "itembin52")) \
                or not 1 <= row["type"] <= 32351 or row["type"] == 869 \
                or not 0 <= row["layer"] <= 15 or not 1 <= row["sector_id"] <= 65535 \
                or not isinstance(row.get("position"), SourceSequence) or row["position"].kind != 6 \
                or type(row.get("door_registered")) is not bool \
                or row["source_reference"] in live or row["source_reference"] not in executions:
            return "cObject spatial row lacks its actual identity/position"
        birth = executions[row["source_reference"]]
        if row.get("birth_serial") != birth["serial"] or row.get("source_scope") != birth["scope"] \
                or row.get("source_offset") != birth["offset"] or row["type"] != birth["type"] \
                or row.get("producer") not in ("ordinary_creature", "ordinary_item", "corpse_fx", "audited_bootstrap8") \
                or row["door_registered"] and row["producer"] != "audited_bootstrap8":
            return "cObject spatial row lost its creation origin"
        if row["producer"] == "corpse_fx" and (
                row["type"] not in (780, 781, 907, 908) \
                or row["flags20"] not in (0x10000000, 0x10000800) \
                or type(row.get("definition_kind")) is not int or row["definition_kind"] != 12 \
                or type(row.get("support_ref")) is not int \
                or not 0 <= row["support_ref"] <= 0xffffffff \
                or row["door_registered"] \
                or row["layer"] == 0 and (row["support_ref"] != 0 or row["itembin52"] != 0) \
                or row["layer"] != 0 and row["support_ref"] == 0 \
                or row["type"] == 908 and row["itembin52"] != 0):
            return "native FX cObject full flags/kind/support container differs"
        live[row["source_reference"]] = row
    covered = set()
    for outcome in proof["door_execution_outcomes"]:
        if not isinstance(outcome, dict) or set(outcome) != {"scope", "offset", "reference", "status"} \
                or not isinstance(outcome["scope"], str) \
                or not bounded_int(outcome["offset"], 0, 2**31 - 1) \
                or not bounded_int(outcome["reference"], 0, 0xffffffff) \
                or outcome["status"] not in ("created", "not_reached", "native_no_birth"):
            return "cObject door execution outcome differs"
        identity = (outcome["scope"], outcome["offset"])
        if identity not in doors or identity in covered:
            return "cObject door execution coverage differs"
        if outcome["status"] == "created":
            birth = executions.get(outcome["reference"])
            if not birth or (birth["scope"], birth["offset"]) != identity \
                    or outcome["reference"] in live and not live[outcome["reference"]]["door_registered"]:
                return "cObject door outcome lacks its actual registered birth"
        elif outcome["reference"] != 0:
            return "nonbirth cObject outcome has an invented reference"
        covered.add(identity)
    if proof["door_population_complete"] and (covered != doors or "corpse_objects" not in context):
        return "complete cObject door index lacks actual execution coverage"
    return ""


def exact_source_time(value):
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{16}", value):
        raise ValueError("noncanonical exact source clock")
    result, = struct.unpack("<d", bytes.fromhex(value))
    if not math.isfinite(result):
        raise ValueError("nonfinite exact source clock")
    return result


def source_vector(value, kind):
    if not isinstance(value, SourceSequence) or value.kind != kind \
            or len(value) != {6: 2, 9: 3, 17: 9}[kind] or not all(map(number, value)):
        return False
    try:
        return kind == 6 or all(math.isfinite(f32(member)) for member in value)
    except (OverflowError, struct.error):
        return False


def corpse_environment_error(value):
    fields = {"version", "flags16", "transparency77188", "hour32", "minute34", "second36",
              "fraction40", "elapsed_days", "calendar_rate12", "day_rate16", "night_rate20",
              "sunrise_start77178", "sunrise_end77180", "sunset_start77182",
              "sunset_end77184", "night_darkness", "settings_path", "light_frame"}
    if not isinstance(value, dict) or set(value) != fields or type(value["version"]) is not int \
            or value["version"] != 1:
        return "native environment snapshot fields/version differ"
    limits = {"flags16": 0xffffffff, "transparency77188": 255, "hour32": 23,
              "minute34": 59, "second36": 59, "elapsed_days": 2**63 - 1}
    if any(type(value[key]) is not int or not 0 <= value[key] <= high
           for key, high in limits.items()):
        return "native environment clock/gate out of range"
    for key, expected in (("sunrise_start77178", 200), ("sunrise_end77180", 320),
                          ("sunset_start77182", 1220), ("sunset_end77184", 1340)):
        if type(value[key]) is not int or value[key] != expected:
            return "native environment solar constructor differs"
    for key in ("calendar_rate12", "day_rate16", "night_rate20", "night_darkness"):
        if not number(value[key]):
            return "native environment rates are nonfinite"
        try:
            if value[key] != f32(value[key]):
                return "native environment float32 field precision differs"
        except (OverflowError, struct.error):
            return "native environment float32 field overflow"
    if value["calendar_rate12"] <= 0 or not 0.2 <= value["day_rate16"] <= 5 \
            or not 0.2 <= value["night_rate20"] <= 5 or not 0 <= value["night_darkness"] <= 1:
        return "native environment rates/darkness out of range"
    try:
        fraction = exact_source_time(value["fraction40"])
    except ValueError as error:
        return str(error)
    if not 0 <= fraction <= 1 or fraction != f32(fraction):
        return "native environment calendar fraction is not float32"
    if not isinstance(value["settings_path"], str) or not value["settings_path"]:
        return "native environment settings provenance absent"
    minute = value["hour32"] * 60 + value["minute34"]
    transparency = 255 if minute < 200 or minute > 1340 else \
        int((320 - minute) * 2.125) if minute <= 320 else \
        int((minute - 1220) * 2.125) if minute >= 1220 else 0
    solar = not 320 < minute < 1220
    if bool(value["flags16"] & 0x20) != solar or value["transparency77188"] != transparency:
        return "native environment solar clock/gate differs"
    frame = value["light_frame"]
    if not isinstance(frame, dict) or set(frame) != {"complete", "origin4", "origin8", "lights"} \
            or type(frame["complete"]) is not bool \
            or any(type(frame[key]) is not int for key in ("origin4", "origin8")) \
            or not isinstance(frame["lights"], list) or len(frame["lights"]) > 1024 \
            or not frame["complete"] and frame["lights"]:
        return "native environment light frame malformed"
    for light in frame["lights"]:
        if not isinstance(light, dict) or set(light) != {"x", "y", "radius"} \
                or any(type(light[key]) is not int for key in light) or light["radius"] <= 10:
            return "native environment admitted light malformed"
    return ""


def corpse_fx_error(state, session, world, actors):
    """Admit data-only subtype packets and join durable native factory owners.

    NativeCorpseFx516-658 defines packets; Main5704/5771 defines owner/birth
    provenance. Receipts survive expiration, while live and staged births keep
    spatial presence. No renderer resource or Godot object is constructed here.
    """
    context = world["context"]
    if "corpse_environment" in context:
        why = corpse_environment_error(context["corpse_environment"])
        if why:
            return why
    if state == {}:
        if any(row["scope"].startswith("native-corpse:") for row in
               context.get("corpse_object_population", {}).get("executions", [])):
            return "native FX factory history lost its configured receipt owner"
        return ""
    if not isinstance(state, dict) or set(state) != {
            "version", "owner", "source_time", "receipts", "effects", "pending"} \
            or type(state["version"]) is not int or state["version"] != 1 \
            or state["owner"] != "native-corpse:" + session["start_class"] + ":" \
                + session["content_identity"]["sha256"] \
            or "corpse_environment" not in context:
        return "native corpse FX configured owner/environment differs"
    try:
        clock = exact_source_time(state["source_time"])
        receipts = source_data(state["receipts"])
        effects = source_data(state["effects"])
        pending = source_data(state["pending"])
    except (ValueError, UnicodeError, struct.error) as error:
        return str(error)
    if clock != session["ambient_source"]["clock_ms"] * 0.001 \
            or not isinstance(receipts, dict) or not isinstance(effects, list) \
            or not isinstance(pending, dict):
        return "native corpse FX exact clock/data-only containers differ"
    if any(isinstance(row, dict) and row.get("guard") == "pending" for row in receipts.values()):
        return "native FX pending stage masquerades as accepted receipt"
    receipts = receipts.copy()
    effects = effects[:]
    for key, staged in pending.items():
        if not isinstance(key, str) or key in receipts or not isinstance(staged, dict) \
                or set(staged) != {"effect", "operation", "operand", "part"} \
                or not isinstance(staged["effect"], dict) \
                or type(staged["part"]) is not int or not isinstance(staged["operation"], str):
            return "native corpse FX staged delivery aliases/shape differs"
        row = staged["effect"]
        if row.get("id") != key or any(row.get(field) != 0 for field in ("age", "phase", "emitted")):
            return "native corpse FX pending delivery advanced before acceptance"
        if not any(request["actor_id"] == row.get("actor_id")
                   and request["source_reference"] == row.get("source_reference")
                   and request["generation"] == row.get("generation")
                   and request["operation"] == staged["operation"]
                   and values_equal(request["operand"], staged["operand"])
                   for request in world["corpse_effects"]):
            return "native FX pending birth lost its durable source delivery request"
        receipts[key] = {field: row.get(field) for field in (
            "actor_id", "source_reference", "generation", "body", "effect_reference")}
        receipts[key].update(operation=staged["operation"], operand=staged["operand"],
                             time=row.get("created"), guard="pending", part=staged["part"])
        effects.append(row)
    fields = {"actor_id", "source_reference", "generation", "body", "operation",
              "operand", "time", "guard", "part", "effect_reference"}
    refs, receipt_types = {}, {}
    births = {row["source_reference"]: row
              for row in context.get("corpse_object_population", {}).get("executions", [])}
    spatial = {row["source_reference"]: row for row in context.get("corpse_objects", [])}
    victim_refs = {actor["native_source"]["reference"] for actor in actors.values()}
    item_refs = {item["source_ref"] for item in session["items"] if item["source_ref"]}
    guards = {"post_animation_effect907": {"accepted", "pending", "missing_native_bone",
                                          "floor80ED884_rejected"},
              "retirement_effect": {"accepted", "pending"},
              "body_effect_request": {"accepted", "pending",
                  "native81E61AC_blood_or_dead_head_guard", "native81E61AC_choice5_no_branch"}}
    for key, row in receipts.items():
        if not isinstance(key, str) or not isinstance(row, dict) or set(row) != fields \
                or any(type(row[field]) is not int for field in (
                    "actor_id", "source_reference", "generation", "body", "part", "effect_reference")) \
                or row["actor_id"] not in actors or not isinstance(row["operation"], str) \
                or not isinstance(row["guard"], str) or row["operation"] not in guards \
                or row["guard"] not in guards[row["operation"]] \
                or not number(row["time"]) or not 0 <= row["time"] <= clock \
                or not -1 <= row["part"] <= 4:
            return "native corpse FX receipt shape/operation/guard/time differs"
        actor = actors[row["actor_id"]]
        source = actor["native_source"]
        episode = corpse_generation_owners(actor).get(row["generation"])
        corpse = episode["corpse"] if episode else {}
        # Primary stores the double clock as float32. Its same-tick receipt
        # may be below an upward-rounded store; compare in that stored domain.
        if not corpse.get("requested") or row["source_reference"] != source["reference"] \
                or row["generation"] <= 0 \
                or row["body"] != actor["native_type"] or row["body"] not in (1, 313, 308) \
                or key != "%d:%d:%s" % (row["source_reference"], row["generation"], row["operation"]) \
                or f32(row["time"]) < exact_source_time(corpse["death_time"]):
            return "native corpse FX durable victim generation owner differs"
        operand, operation = row["operand"], row["operation"]
        if operation == "retirement_effect":
            if type(operand) is not int or operand not in (780, 781) or row["part"] != -1:
                return "native retirement FX operand/part differs"
            subtype = operand
        elif operation == "body_effect_request":
            if not isinstance(operand, dict) or set(operand) != {"effect", "dead_argument"} \
                    or type(operand["effect"]) is not int or not 0 <= operand["effect"] <= 5 \
                    or type(operand["dead_argument"]) is not int or operand["dead_argument"] != 1 \
                    or row["guard"] == "native81E61AC_choice5_no_branch" and operand["effect"] != 5 \
                    or row["guard"] in ("accepted", "pending") and row["part"] != operand["effect"] \
                    or row["guard"] not in ("accepted", "pending") and row["part"] != -1:
                return "native body FX controlled-part operand differs"
            subtype = 908
        else:
            if not isinstance(operand, dict) or set(operand) != {
                    "event_kind", "source_id", "source_body", "bone_selector", "texture_reference"} \
                    or any(type(operand[field]) is not int for field in operand) \
                    or operand["event_kind"] != 119 or operand["source_id"] != row["actor_id"] \
                    or operand["source_body"] != row["body"] \
                    or operand["bone_selector"] not in (20, 43, 44, 6, 7, 24) \
                    or operand["texture_reference"] <= 0 or row["part"] != -1:
                return "native event119 operand differs"
            subtype = 907
        if subtype == 908 and row["guard"] == "accepted" \
                and not episode["flags176"] & (0x20 << row["part"]):
            return "native FX accepted controlled part lost generation flags176 receipt"
        receipt_types[key] = subtype
        reference = row["effect_reference"]
        if reference < 0 or (reference > 0) != (row["guard"] in ("accepted", "pending")):
            return "native FX receipt reservation/guard differs"
        if not reference:
            continue
        if reference in refs or reference in victim_refs or reference in item_refs \
                or not 17 <= reference < world["next_reference"]:
            return "native FX factory reference aliases/would be reissued"
        birth = births.get(reference)
        if not birth or birth["scope"] != "native-corpse:%d:%d" % (
                row["source_reference"], row["generation"]) \
                or birth["offset"] != subtype or birth["type"] != subtype:
            return "native FX receipt lost its actual committed factory birth"
        refs[reference] = key
    effect_fields = {"id", "actor_id", "source_reference", "generation", "body", "type",
        "created", "age", "position", "basis", "phase", "growth", "alpha", "texture",
        "particles", "emitted", "previous_position", "selector", "blood_kind", "detail",
        "audio", "floor_height", "alive", "raw_position", "layer", "support_ref",
        "phase_flags20", "effect_reference", "diffuse"}
    ids, active_refs = set(), set()
    for row in effects:
        if not isinstance(row, dict) or set(row) != effect_fields \
                or not isinstance(row["id"], str) or row["id"] in ids or row["id"] not in receipts:
            return "native FX live/staged packet shape/receipt differs"
        key, receipt = row["id"], receipts[row["id"]]
        ids.add(key)
        if any(type(row[field]) is not int or row[field] != receipt[field] for field in (
                "actor_id", "source_reference", "generation", "body", "effect_reference")) \
                or receipt["guard"] not in ("accepted", "pending") \
                or row["type"] != receipt_types[key] or row["created"] != receipt["time"]:
            return "native FX live packet impersonates receipt owner/type/time"
        if any(type(row[field]) is not int for field in ("type", "phase", "selector",
                "blood_kind", "detail", "layer", "support_ref", "phase_flags20", "diffuse")) \
                or row["phase"] not in (0, 1, 2) or not 0 <= row["layer"] <= 15 \
                or not 0 <= row["support_ref"] <= 0xffffffff or row["phase_flags20"] != 0 \
                or not 0 <= row["diffuse"] <= 0xffffff:
            return "native FX phase/spatial/color integer differs"
        if any(not number(row[field]) for field in (
                "created", "age", "growth", "alpha", "emitted", "floor_height")) \
                or not 0 <= row["created"] <= clock or row["age"] < 0 \
                or not 0 <= row["growth"] <= 1 or not 0 <= row["alpha"] <= 1 \
                or not 0 <= row["emitted"] <= row["age"] or row["alive"] is not True \
                or not source_vector(row["position"], 9) \
                or not source_vector(row["previous_position"], 9) \
                or not source_vector(row["raw_position"], 6) or not source_vector(row["basis"], 17):
            return "native FX geometry/Basis/lifetime differs"
        subtype = row["type"]
        if subtype != 907 and row["phase"] != 0 or subtype != 908 and row["selector"] != -1:
            return "native FX subtype phase/attachment differs"
        if subtype == 908 and receipt["guard"] == "accepted":
            episode = corpse_generation_owners(actors[row["actor_id"]])[receipt["generation"]]
            if receipt["part"] not in range(5) or not episode["flags176"] & (0x20 << receipt["part"]):
                return "native FX accepted controlled part lost source flags176 mutation"
        if not isinstance(row["texture"], str) or not isinstance(row["particles"], list) \
                or len(row["particles"]) > {780: 500, 781: 150, 907: 0, 908: 400}[subtype] \
                or not isinstance(row["audio"], list) or len(row["audio"]) != (1 if subtype == 908 else 0):
            return "native FX particle/audio bounds differ"
        if subtype == 907:
            if row["blood_kind"] not in (0, 1, 2) or row["texture"] not in {
                    "FX_BLOOD2_%d_%s.TGA" % (index, "RGB"[row["blood_kind"]]) for index in range(1, 9)}:
                return "native FX blood mounted texture differs"
        elif row["texture"] != {780: "PARTICLE_SPARK06.TGA", 781: "PARTICLE_SMOKE03.TGA",
                                908: "particle_dots03.tga"}[subtype]:
            return "native FX mounted particle texture differs"
        if subtype == 908 and (receipt["part"] not in range(5) \
                or row["selector"] != (20, 43, 44, 6, 7)[receipt["part"]] \
                or row["blood_kind"] not in (0, 1, 2) or row["detail"] < 0):
            return "native FX fountain selector/blood/detail differs"
        for sound in row["audio"]:
            if not isinstance(sound, dict) or set(sound) != {"sound", "volume", "parameter"} \
                    or type(sound["sound"]) is not int or sound["sound"] not in (710, 711) \
                    or not number(sound["volume"]) or not 0.4 <= sound["volume"] <= 0.61 \
                    or not number(sound["parameter"]) or sound["parameter"] != 0.5:
                return "native FX fountain audio packet differs"
        for particle in row["particles"]:
            if not isinstance(particle, dict) or set(particle) != {
                    "position", "velocity", "mass", "size", "alpha", "angle", "spin", "atlas"} \
                    or not source_vector(particle["position"], 9) \
                    or not source_vector(particle["velocity"], 9) \
                    or any(not number(particle[field]) for field in ("mass", "size", "alpha", "angle", "spin")) \
                    or type(particle["atlas"]) is not int or not 0 <= particle["atlas"] <= 3:
                return "native FX particle geometry/scalar/atlas differs"
        reference = row["effect_reference"]
        live = spatial.get(reference)
        if not live or live["producer"] != "corpse_fx" or live["type"] != subtype \
                or live["position"] != row["raw_position"] or live["layer"] != row["layer"] \
                or live.get("support_ref") != row["support_ref"] or live["door_registered"]:
            return "native FX live/pending birth lost its actual spatial owner"
        active_refs.add(reference)
    if any(key not in ids for key in pending):
        return "native FX pending birth lost its delivery packet"
    for reference, row in spatial.items():
        if row["producer"] == "corpse_fx" and reference not in active_refs:
            return "native FX spatial birth has no live/pending receipt"
    for reference, birth in births.items():
        if birth["scope"].startswith("native-corpse:") and reference not in refs:
            return "native FX factory birth lost its durable once-only receipt"
    return ""


def native_transitions_error(world, session, actors, references):
    """GameSession3202-3327 owns latches and deliveries; no synthetic death row."""
    by_ref = {a["native_source"]["reference"]: a for a in actors.values()
              if a["native_source"]["reference"]}
    hero_ref = actors[session["player_id"]]["native_source"]["reference"]
    deliveries, generations, rewards, reservations, impacts = set(), set(), set(), set(), set()
    recoveries = set()
    declarations = {}
    for entry in session["cast"]:
        try:
            declaration = source_data(entry["creation"])
        except (ValueError, UnicodeError, struct.error) as error:
            return str(error)
        if isinstance(declaration, dict) and declaration.get("death_callback"):
            declarations[entry["actor_id"]] = declaration["death_callback"]

    def reward_error(event):
        fields = {"action", "source_ref", "receiver_ref", "word2", "word3", "word5",
                  "word6", "word7", "word8", "amount"}
        if not isinstance(event, dict) or set(event) != fields \
                or any(type(event[k]) is not int for k in fields) \
                or event["action"] != 269 or event["source_ref"] not in by_ref \
                or event["receiver_ref"] != hero_ref or hero_ref <= 0 \
                or event["word2"] != event["source_ref"] or event["word6"] != event["source_ref"] \
                or event["word3"] != hero_ref or event["word5"] != event["receiver_ref"] \
                or event["word7"] != 1 or not 0 <= event["amount"] <= 2**31 - 1 \
                or event["word8"] != event["amount"]:
            return "native event269 lost victim/recipient/amount ownership"
        source = by_ref[event["source_ref"]]["native_source"]
        return "" if source["death_consumed"] and source["reward_consumed"] else \
            "native reward impersonates unconsumed victim"

    ledger_fields = {"events269", "produced", "last_rune_source_ref", "last_accessory_source_ref",
                     "rarity_thresholds", "draw_count", "temporary_instances",
                     "construction_requests", "allocation_events", "last_equipment_index"}
    for row in world["transitions"]:
        if not isinstance(row, dict) or not isinstance(row.get("kind"), str):
            return "native transition ledger malformed"
        kind = row["kind"]
        if kind in ("hit", "miss"):
            fields = {"kind", "source", "target", "serial"} | ({"loss", "hp"} if kind == "hit" else set())
            if set(row) != fields or any(type(row[k]) is not int for k in fields - {"kind"}) \
                    or row["source"] not in actors or row["target"] not in actors \
                    or row["source"] == row["target"] or row["serial"] <= 0 \
                    or kind == "hit" and (row["loss"] < 0 or row["hp"] < 0):
                return "native impact transition lost actor/serial ownership"
            identity = row["source"], row["serial"]
            if identity in impacts: return "native impact transition delivered twice"
            impacts.add(identity)
            continue
        if kind == "level_up":
            if set(row) != {"kind", "previous", "level", "free_skill_points", "learn_points"} \
                    or any(type(row[k]) is not int or row[k] < 0 for k in row if k != "kind") \
                    or row["level"] <= row["previous"] or row["level"] > session["hero_level"]:
                return "native level transition lost permanent hero ownership"
            continue
        if kind == "reward":
            if set(row) != {"kind", "event"}: return "native reward transition shape differs"
            why = reward_error(row["event"])
            if why: return why
            reference = row["event"]["source_ref"]
            if reference in rewards: return "native reward transition delivered twice"
            rewards.add(reference)
            continue
        if kind == "hero_recovery":
            #818A60C (00015:23954-24074) owns the resources, gold and events;
            #secondary6 (26337-26352) owns the actual positioning call.
            fields = {"kind", "actor_id", "source_reference", "generation", "gold_before",
                      "gold_after", "difficulty", "hp_max", "hp_cache", "flags512_before",
                      "flags512_after", "positioned", "world_position", "support_layer",
                      "support_ref", "field92", "event265", "owner_event1",
                      "source_reset_event", "reset_event361_transport"}
            ints = fields - {"kind", "positioned", "world_position", "event265",
                             "reset_event361_transport"}
            if set(row) != fields or any(type(row[k]) is not int for k in ints) \
                    or row["actor_id"] != session["player_id"] or row["source_reference"] != hero_ref \
                    or not 0 < hero_ref <= 16 or type(row["positioned"]) is not bool \
                    or row["reset_event361_transport"] is not False \
                    or not int_pair(row["world_position"]) or not 0 <= row["support_layer"] <= 15 \
                    or not 0 <= row["support_ref"] <= 0xffffffff \
                    or row["field92"] != 0 or row["owner_event1"] != hero_ref \
                    or row["source_reset_event"] != 361 \
                    or not isinstance(row["event265"], dict) \
                    or set(row["event265"]) != {"argument1", "argument2"} \
                    or any(type(value) is not int for value in row["event265"].values()) \
                    or row["event265"] != {"argument1": 4, "argument2": 5}:
                return "native hero recovery source operation/event/position framing differs"
            hero = actors[session["player_id"]]
            runtime = source_data(hero["native_source"]["runtime"])
            history = runtime.get("corpse_history", [])
            if not 1 <= row["generation"] <= len(history) \
                    or row["generation"] != len(recoveries) + 1 or hero["native_type"] != 1:
                return "native hero recovery replays/uncommitted generation"
            if not bounded_int(row["hp_max"], 1, 2**31 - 1) or row["hp_cache"] != row["hp_max"] \
                    or not bounded_int(row["gold_before"], 0, 2**31 - 1) \
                    or not 0 <= row["difficulty"] <= 4 \
                    or not bounded_int(row["flags512_before"], 0, 0xffffffff) \
                    or row["flags512_after"] != ((row["flags512_before"] & ~0x8000) | 0x100000):
                return "native hero recovery resource/flags operands differ"
            penalty = row["gold_before"] // (20, 10, 7, 5, 2)[row["difficulty"]]
            if row["gold_after"] != row["gold_before"] - penalty:
                return "native hero recovery duplicated/forged gold penalty"
            recoveries.add(row["generation"])
            continue
        if kind not in ("callback", "generation", "generation_refused") \
                or type(row.get("victim")) is not int or row["victim"] not in actors:
            return "native transition kind/victim differs"
        victim = actors[row["victim"]]
        source = victim["native_source"]
        if not source["death_consumed"] or victim["hp"] != 0:
            return "native lethal transition lost consumed victim"
        if kind == "callback":
            if set(row) != {"kind", "victim", "source_ref", "procedure", "error"} \
                    or type(row["source_ref"]) is not int or row["source_ref"] != source["reference"] \
                    or not isinstance(row["procedure"], str) or not isinstance(row["error"], str) \
                    or declarations.get(victim["id"]) != row["procedure"] or victim["id"] in deliveries:
                return "native callback impersonates/replays original lifetime"
            deliveries.add(victim["id"])
            continue
        if victim["id"] in generations or not source["generation_consumed"] or not source["reward_consumed"]:
            return "native generation replays/unconsumed victim"
        generations.add(victim["id"])
        if kind == "generation_refused":
            if set(row) != {"kind", "victim", "error"} or not isinstance(row["error"], str) or not row["error"]:
                return "native generation refusal lost actual error"
            continue
        ledger = row.get("ledger")
        if set(row) != {"kind", "victim", "ledger"} or not isinstance(ledger, dict) \
                or set(ledger) != ledger_fields \
                or any(not isinstance(ledger[k], list) for k in ("events269", "produced",
                    "rarity_thresholds", "temporary_instances", "construction_requests", "allocation_events")) \
                or any(type(ledger[k]) is not int or not 0 <= ledger[k] < world["next_reference"]
                       for k in ("last_rune_source_ref", "last_accessory_source_ref")) \
                or type(ledger["draw_count"]) is not int or ledger["draw_count"] < 0 \
                or type(ledger["last_equipment_index"]) is not int \
                or not -1 <= ledger["last_equipment_index"] < len(ledger["produced"]):
            return "native generation ledger framing differs"
        previous = -1
        for threshold in ledger["rarity_thresholds"]:
            if not source_vector(threshold, 6) or threshold[0] <= previous or threshold[1] < 0:
                return "native generation rarity ledger differs"
            previous = threshold[0]
        for event in ledger["events269"]:
            why = reward_error(event)
            if why or event["source_ref"] != source["reference"]:
                return why or "native generation reward lost victim"
        if any(type(d) is not int or not 1 <= d <= 32351 for d in ledger["temporary_instances"]):
            return "native generation temporary definition differs"
        constructions = ledger["construction_requests"]
        for request in constructions:
            if not isinstance(request, dict) or set(request) != {"definition", "retained", "source_reference"} \
                    or type(request["definition"]) is not int or not 1 <= request["definition"] <= 32351 \
                    or type(request["retained"]) is not bool or type(request["source_reference"]) is not int:
                return "native generation construction reservation differs"
            reference = request["source_reference"]
            if not 17 <= reference < world["next_reference"] or reference in reservations \
                    or reference in by_ref or not request["retained"] and reference in references:
                return "native generation reservation aliases/would be reissued"
            if request["retained"] and reference in references and not any(
                    item["source_ref"] == reference and item["definition_id"] == request["definition"]
                    for item in session["items"]):
                return "native generation retained reservation impersonates owner"
            reservations.add(reference)
            if not request["retained"]: references.add(reference)
        allocated, temporary = set(), []
        for allocation in ledger["allocation_events"]:
            if not isinstance(allocation, dict): return "native generation allocation framing differs"
            if allocation.get("kind") == "construction":
                index = allocation.get("index")
                if set(allocation) != {"kind", "index"} or type(index) is not int \
                        or not 0 <= index < len(constructions) or index in allocated:
                    return "native generation construction allocation duplicates/lost index"
                allocated.add(index)
            elif allocation.get("kind") == "temporary":
                if set(allocation) != {"kind", "definition"} or type(allocation["definition"]) is not int:
                    return "native generation temporary allocation differs"
                temporary.append(allocation["definition"])
            else: return "native generation allocation kind differs"
        if allocated != set(range(len(constructions))) or temporary != ledger["temporary_instances"]:
            return "native generation allocation lost original construction order"
        for emitted in ledger["produced"]:
            if not isinstance(emitted, dict) or not isinstance(emitted.get("kind"), str) \
                    or emitted["kind"] not in ("currency", "item", "potion", "rune") \
                    or not isinstance(emitted.get("position"), SourceSequence) or emitted["position"].kind != 10 \
                    or type(emitted.get("support_layer")) is not int or not 0 <= emitted["support_layer"] <= 15:
                return "native generation produced placement differs"
            if emitted["kind"] == "currency":
                if emitted.get("source_ref") != source["reference"]: return "native currency lost victim"
            elif type(emitted.get("reference")) is not int or not any(
                    item["source_ref"] == emitted["reference"] and item["instance_id"] == emitted.get("instance_id")
                    and item["definition_id"] == emitted.get("definition") for item in session["items"]):
                return "native generation produced item lost retained instance"
    for actor in actors.values():
        source = actor["native_source"]
        if actor["id"] == session["player_id"]:
            history = source_data(source["runtime"]).get("corpse_history", [])
            if recoveries != set(range(1, len(history) + 1)):
                return "native hero history lost once-only recovery penalty/event receipt"
            if source["corpse"]["requested"] and world["hero_dead"] == source["corpse"]["recovery_emitted"]:
                return "native hero recovery disagrees with durable dead latch"
        if actor["id"] != session["player_id"] and actor["native_source"]["generation_consumed"] \
                and actor["id"] not in generations:
            return "native generation latch lost once-only ledger"
        if actor["id"] != session["player_id"] and source["reward_consumed"]:
            killer = actors.get(source["target_id"])
            if killer is not None and 0 < killer["native_source"]["reference"] <= 16:
                runtime = source_data(killer["native_source"]["runtime"])
                victim_runtime = source_data(source["runtime"])
                if runtime.get("owner_ref") == 0 and (victim_runtime.get("class") != 5
                        or victim_runtime.get("class5_state") == 0) \
                        and source["reference"] not in rewards:
                    return "native eligible reward latch lost once-only event269"
    return ""


def source_world_error(session, world=None):
    try:
        if world is None:
            world = source_data(session["native_world"])
    except (ValueError, UnicodeError, struct.error) as error:
        return str(error)
    fields = {"next_reference", "encounter_quest", "callbacks", "pending_events",
              "transitions", "rarity_thresholds", "last_rune_ref", "last_accessory_ref",
              "currency", "pending_currency_ref", "context", "item_revision",
              "equipment_revisions", "hero_dead", "retired_actors", "corpse_effects", "corpse_fx"}
    if not isinstance(world, dict) or set(world) != fields \
            or not isinstance(world["context"], dict) \
            or not isinstance(world["equipment_revisions"], dict) \
            or not isinstance(world["corpse_fx"], dict) \
            or type(world["hero_dead"]) is not bool:
        return "missing source world continuation"
    context = world["context"]
    if type(context.get("rune_feature_enabled")) is not bool \
            or not bounded_int(context.get("global_flags"), 0, 0xffffffff) \
            or not bounded_int(context.get("cell_entry_serial"), 0, 2**31 - 1):
        return "source feature/engine/occupancy context is malformed"
    why = population_error(context)
    if why:
        return why
    for key in ("next_reference", "encounter_quest", "last_rune_ref",
                "last_accessory_ref", "pending_currency_ref", "item_revision"):
        if not bounded_int(world[key], -1 if key == "encounter_quest" else 0, 2**31 - 1):
            return "invalid source world " + key
    if world["next_reference"] < 17 or any(not isinstance(world[key], list) for key in (
            "callbacks", "pending_events", "transitions", "rarity_thresholds", "currency",
            "retired_actors", "corpse_effects")):
        return "invalid source world allocator/ledger"
    actors = {actor["id"]: actor for actor in session["actors"]}
    live_ids = set(actors)
    retired_ids = set()
    previous_retired = 0
    for retired in world["retired_actors"]:
        why = actor_error(retired, session["tick"], retired=True)
        if why:
            return why
        identity = retired["id"]
        source = retired["native_source"]
        corpse = source["corpse"]
        if identity <= previous_retired or identity in live_ids \
                or identity >= session["next_actor_id"] or identity == session["player_id"] \
                or retired["hp"] != 0 or retired["hp_max"] <= 0 or retired["flags"] & 1 \
                or retired["movement_phase"] != 0 or retired["direct_movement"] \
                or not corpse["requested"] or not corpse["spatial_retired"] or not corpse["removed"] \
                or not all(source[key] for key in (
                    "death_consumed", "reward_consumed", "generation_consumed")) \
                or source_data(source["runtime"]).get("origin") != "authored":
            return "retired source identity retained live/reissuable/incomplete lifecycle"
        previous_retired = identity
        retired_ids.add(identity)
        actors[identity] = retired
    references = set()
    occupancy_orders = set()
    actor_runtime, expected_groups = {}, {}
    ambient_group_anchors = {}
    witness_entered = any(tuple(pair) == (12, 13)
                          for pair in session["sector_lifecycle"]["visited"])
    for actor in actors.values():
        reference = actor["native_source"]["reference"]
        if reference:
            if reference in references or reference >= world["next_reference"]:
                return "source actor reference duplicates/would be reissued"
            references.add(reference)
            source = actor["native_source"]
            try:
                runtime = source_data(source["runtime"])
            except (ValueError, UnicodeError, struct.error) as error:
                return str(error)
            order = runtime.get("cell_entry_order")
            if not bounded_int(order, 1, context["cell_entry_serial"]) or order in occupancy_orders:
                return "source cell-head entry order is malformed/duplicated"
            occupancy_orders.add(order)
            group = runtime.get("group")
            if type(group) is not int or not 0 <= group <= 0xffffffff:
                return "source actor group585 is malformed"
            if group and runtime.get("origin") != "authored":
                cell, anchor = runtime.get("group_cell"), runtime.get("group_anchor")
                if runtime.get("origin") != "ambient" or not 5000 <= group <= 10000 \
                        or actor["native_type"] not in (207, 208) or not witness_entered \
                        or runtime.get("group_fill") != 2093690 \
                        or any(not isinstance(point, SourceSequence) or point.kind != 6
                               for point in (cell, anchor)):
                    return "source ambient group lacks its mounted fill provenance"
                if any(abs(a - b) > 2 for a, b in zip(cell, anchor, strict=True)) \
                        or ambient_group_anchors.setdefault(group, anchor) != anchor:
                    return "source ambient group birth cells disagree with their leader"
            actor_runtime[actor["id"]] = runtime
            if group and actor["id"] not in retired_ids:
                expected_groups.setdefault(group, []).append(int(reference))
            cell = runtime.get("occupancy_cell")
            # Movement.native_cell uses double multiplication and signed truncation,
            # not floor or the actor's float32 renderer projection.
            native_cell = tuple(int(value * 0.018633900210261345)
                                for value in actor["native_movement"]["world_position"])
            if not isinstance(cell, SourceSequence) or cell.kind != 6 or cell != native_cell \
                    or not bounded_int(runtime.get("occupancy_support"), 0, 0xffffffff) \
                    or runtime["occupancy_support"] != actor["support_ref"] \
                    or not bounded_int(runtime.get("occupancy_layer"), 0, 15) \
                    or runtime["occupancy_layer"] != actor["support_layer"]:
                return "source cell-head entry lost its accepted position/support"
            if runtime.get("origin") != "ambient":
                level = session["hero_level"] if actor["id"] == session["player_id"] else runtime.get("level", 0)
                if not bounded_int(level, 0, 2**31 - 1) or source["profile_level"] != level \
                        or source["profile_revision"] != world["equipment_revisions"].get(actor["id"], 0):
                    return "source actor stat cache is stale"
                if actor["id"] == session["player_id"]:
                    for field, saved in (("base_attributes", "hero_base_attributes"),
                                         ("allocated", "hero_attribute_points")):
                        values = runtime.get(field)
                        if not isinstance(values, SourceSequence) or values.kind != 30 \
                                or values != tuple(session[saved]):
                            return "source hero runtime disagrees with permanent native inputs"
    # Script29968 owns original native-reference vectors, not registry IDs.
    # Final object retirement removes presence without forgetting source identities.
    groups = context.get("groups29968")
    if not isinstance(groups, dict) or len(groups) != len(expected_groups):
        return "source script29968 group map differs from actor memberships"
    group_references = set()
    for group, members in groups.items():
        if type(group) is not int or not 1 <= group <= 0xffffffff or group not in expected_groups \
                or not isinstance(members, list) or not 1 <= len(members) <= 1000:
            return "source script29968 group key/vector is malformed"
        for reference in members:
            if type(reference) is not int or reference <= 0 or reference in group_references:
                return "source script29968 membership reference is malformed/duplicated"
            group_references.add(reference)
        if members != sorted(expected_groups[group]):
            return "source script29968 lost original source-reference membership/order"
    authored_ids, creation_identities = set(), set()
    for entry in session["cast"]:
        if not isinstance(entry, dict) or not bounded_int(entry.get("actor_id"), 0, 2**31 - 1):
            return "source cast declaration is malformed"
        actor_id = entry["actor_id"]
        runtime = actor_runtime.get(actor_id, {})
        if actor_id in retired_ids and entry.get("deleted") is not True:
            return "retired source actor retained a live cast binding"
        if runtime.get("origin") != "authored":
            continue
        try:
            declaration = source_data(entry.get("creation"))
        except (ValueError, UnicodeError, struct.error) as error:
            return str(error)
        if not isinstance(declaration, dict) or type(declaration.get("group")) is not int \
                or not 0 <= declaration["group"] <= 0xffffffff \
                or not isinstance(declaration.get("tags"), list):
            return "source creation lacks its owned integer tag17 group"
        declared_group = 0
        for tag in declaration["tags"]:
            if not isinstance(tag, list) or not tag or type(tag[0]) is not int:
                return "source creation group argument framing differs"
            if tag[0] == 17:
                if len(tag) != 2 or type(tag[1]) is not int or not 0 <= tag[1] <= 0xffffffff:
                    return "source creation tag17 is not an actual DWORD group"
                declared_group = tag[1]
        if declared_group != declaration["group"]:
            return "source creation group differs from its original tag17"
        if actor_id in authored_ids or runtime["group"] != declared_group \
                or not values_equal(runtime.get("creation_tags"), declaration["tags"]) \
                or runtime.get("source_offset") != declaration.get("source_offset") \
                or not bounded_int(declaration.get("source_offset"), -1, 2**31 - 1) \
                or runtime.get("handle") != entry.get("handle"):
            return "source authored group lost its original declaration/reference binding"
        # Executed NON_UNIQUE sector reentry may legitimately repeat provenance
        # with a fresh handle/actor/reference; only bootstrap records are unique.
        if entry.get("bootstrap", False):
            identity = int(declaration["source_offset"])
            if identity in creation_identities:
                return "source authored group duplicates its bootstrap creation record"
            creation_identities.add(identity)
        authored_ids.add(actor_id)
        callback = declaration.get("death_callback", "")
        if not isinstance(callback, str):
            return "source creation callback is not a procedure name"
        if callback:
            source = actors[actor_id]["native_source"]
            registered = [row for row in world["callbacks"] if isinstance(row, dict)
                          and row.get("actor_id") == actor_id]
            delivered = [row for row in world["transitions"] if isinstance(row, dict)
                         and row.get("kind") == "callback" and row.get("victim") == actor_id]
            if len(registered) != (0 if source["death_consumed"] else 1) \
                    or len(delivered) != (1 if source["death_consumed"] else 0):
                return "source callback lost its exact-once declaration lifetime"
            for row in registered + delivered:
                if row.get("source_ref") != source["reference"] or row.get("procedure") != callback:
                    return "source callback impersonates original declaration"
            if registered and registered[0].get("source_offset") != declaration["source_offset"]:
                return "source callback registration lost its executed source offset"
    if any(runtime.get("origin") == "authored" and actor_id not in authored_ids
           for actor_id, runtime in actor_runtime.items()):
        return "source authored group actor has no original cast declaration"
    operations = {"cancel_transformation", "source_reset_event", "body_effect_request",
                  "death_effect789", "post_animation_effect907", "retirement_effect"}
    for effect in world["corpse_effects"]:
        if not isinstance(effect, dict) or set(effect) != {
                "actor_id", "source_reference", "generation", "operation", "operand"} \
                or not bounded_int(effect["actor_id"], 1, 2**31 - 1) \
                or effect["actor_id"] not in live_ids \
                or not bounded_int(effect["source_reference"], 1, 2**31 - 1) \
                or not bounded_int(effect["generation"], 1, 0xffffffff) \
                or not isinstance(effect["operation"], str) \
                or effect["operation"] not in operations:
            return "pending corpse effect lost its live operation owner"
        source = actors[effect["actor_id"]]["native_source"]
        if effect["source_reference"] != source["reference"] \
                or effect["generation"] != source["corpse"]["generation"]:
            return "pending corpse effect lost its source generation"
    for item in session["items"]:
        if not isinstance(item, dict) or not bounded_int(item.get("source_ref"), 0, 2**31 - 1):
            return "native item source reference is malformed"
        reference = item["source_ref"]
        if reference:
            if reference in references or reference >= world["next_reference"]:
                return "source item reference duplicates/would be reissued"
            references.add(reference)
    for birth in context.get("corpse_object_population", {}).get("executions", []):
        reference = birth["source_reference"]
        if reference >= world["next_reference"]:
            return "committed cObject reference would be reissued"
        if reference in references:
            if not any(item["source_ref"] == reference and item["definition_id"] == birth["type"]
                       for item in session["items"]):
                return "committed cObject reference aliases another source identity"
        else:
            references.add(reference)
    for owner, revision in world["equipment_revisions"].items():
        if type(owner) is not int or owner not in actors or not bounded_int(revision, 0, 2**31 - 1):
            return "source equipment revision lost its actor"
    callbacks = set()
    for row in world["callbacks"]:
        if not isinstance(row, dict) or set(row) != {
                "actor_id", "source_ref", "procedure", "source_offset"} \
                or not bounded_int(row["actor_id"], 1, 2**31 - 1) \
                or row["actor_id"] not in live_ids or row["actor_id"] in callbacks \
                or not isinstance(row["procedure"], str) or not row["procedure"] \
                or not bounded_int(row["source_offset"], -1, 2**31 - 1):
            return "source callback registration is malformed/duplicate"
        source = actors[row["actor_id"]]["native_source"]
        if source["reference"] != row["source_ref"] or source["death_consumed"]:
            return "source callback targets a consumed/foreign actor"
        callbacks.add(row["actor_id"])
    previous_threshold = -1
    for pair in world["rarity_thresholds"]:
        if not isinstance(pair, SourceSequence) or pair.kind != 6 \
                or pair[0] <= previous_threshold or pair[1] < 0:
            return "source rarity map lost its ordered positive integer framing"
        previous_threshold = pair[0]
    for event in world["pending_events"]:
        if not isinstance(event, dict) or event.get("event_kind") != 5 \
                or not bounded_int(event.get("source_id"), 1, 2**31 - 1) \
                or not bounded_int(event.get("target_id"), 1, 2**31 - 1) \
                or event["source_id"] not in live_ids or event["target_id"] not in live_ids \
                or event.get("source_reference") != actors[event["source_id"]]["native_source"]["reference"] \
                or not isinstance(event.get("profile"), dict) \
                or not isinstance(event.get("source_operands"), dict) \
                or not bounded_int(event.get("serial"), 1, 2**31 - 1) \
                or event.get("marker") not in (1, 2):
            return "pending source impact identity differs"
        payload, operands = event.get("attack_payload"), event["source_operands"]
        if not isinstance(payload, bytes) or len(payload) != 32 \
                or struct.unpack_from("<I", payload, 8)[0] != event["source_reference"] \
                or not math.isfinite(struct.unpack_from("<f", payload, 28)[0]) \
                or not isinstance(operands.get("held"), dict) \
                or type(operands.get("effect49")) is not bool \
                or not bounded_int(operands.get("second_hand"), 0, 32351):
            return "pending source kind5 attack packet/operands are malformed"
        held = operands["held"]
        if struct.unpack_from("<I", payload, 0)[0] != held.get("definition", 0) \
                or struct.unpack_from("<I", payload, 4)[0] != held.get("reference", 0):
            return "pending source kind5 packet lost its retained actual hand"
    why = native_transitions_error(world, session, actors, references)
    if why:
        return why
    pending_found = world["pending_currency_ref"] == 0
    for row in world["currency"]:
        if not isinstance(row, dict) or not bounded_int(row.get("reference"), 17, 2**31 - 1) \
                or row["reference"] in references or row["reference"] >= world["next_reference"] \
                or not isinstance(row.get("position"), SourceSequence) or row["position"].kind != 10 \
                or type(row.get("consumed")) is not bool \
                or not bounded_int(row.get("quantity"), 0, 2**31 - 1) \
                or not bounded_int(row.get("support_layer"), 0, 15) \
                or not bounded_int(row.get("support_ref"), 0, 0xffffffff):
            return "source currency identity/location differs"
        references.add(row["reference"])
        if row["reference"] == world["pending_currency_ref"] and not row["consumed"]:
            pending_found = True
    if not pending_found:
        return "pending source currency is absent/consumed"
    return corpse_fx_error(world["corpse_fx"], session, world, actors)


def motion_error(m):
    if m is None:
        return ""
    integer_fields = {"model_entry", "weapon_mode", "mode", "active", "queued",
                      "generation", "sample_active", "sample_queued", "sample_generation",
                      "active_repetitions", "queued_repetitions", "active_identity",
                      "queued_identity", "control_serial", "request_motion",
                      "request_repetitions", "request_identity", "native_death_type"}
    fields = integer_fields | {"game_speed", "multiplier", "elapsed", "active_time", "queued_time",
                              "active_rate", "queued_rate", "blend_duration", "blend_left",
                              "active_evaluated", "queued_evaluated", "sample_active_time",
                              "sample_queued_time", "sample_weight", "active_start", "queued_start",
                              "request_argument", "request_delay"}
    if not isinstance(m, dict) or set(m) != fields:
        return "missing/unknown native motion fields"
    if any(not bounded_int(m[key], 0, 2**31 - 1) for key in integer_fields):
        return "invalid native integer control"
    for key, low, high in (("model_entry", 0, 2**31 - 1), ("weapon_mode", 0, NATIVE_MAX_WEAPON_MODE),
                           ("mode", 1, 2), ("active", 0, 2**31 - 1),
                           ("queued", 0, 2**31 - 1), ("generation", 0, 2**31 - 1),
                           ("sample_active", 0, 2**31 - 1), ("sample_queued", 0, 2**31 - 1),
                           ("sample_generation", 0, 2**31 - 1)):
        if not bounded_int(m[key], low, high):
            return f"invalid native motion {key}"
    if m["native_death_type"] not in (0, 1, 313, 308) \
            or m["native_death_type"] != 0 and (m["queued"] != 0 or m["request_motion"] != 0):
        return "native corpse control ownership differs"
    values = {}
    for key in fields - integer_fields:
        value = m[key]
        if not isinstance(value, str) or not re.fullmatch(r"[0-9a-fA-F]{16}", value):
            return f"invalid exact native control {key}"
        values[key] = struct.unpack("<d", bytes.fromhex(value))[0]
        if not number(values[key]) or values[key] < 0 and key not in {"active_start", "queued_start"}:
            return f"invalid native control {key}"
    absent = m["active"] == 0
    if absent and (any(m[key] != 0 for key in (
            "active_identity", "active_repetitions", "control_serial", "generation", "queued",
            "request_motion", "native_death_type", "sample_active")) or any(values[key] != 0 for key in (
                "active_rate", "active_start", "active_time", "active_evaluated"))):
        return "unconstructed native control contains a live animation"
    if values["game_speed"] <= 0 or values["multiplier"] <= 0 or (not absent and values["active_rate"] <= 0) \
            or values["blend_left"] > values["blend_duration"]:
        return "invalid native control rate/blend"
    if (m["queued"] == 0 and any(values[k] != 0 for k in (
            "blend_duration", "blend_left", "queued_time", "queued_rate"))) \
            or (m["queued"] != 0 and (values["queued_rate"] <= 0
                                     or values["blend_duration"] <= 0 or values["blend_left"] <= 0)):
        return "inconsistent native dual-control lifecycle"
    if (not absent and (m["active_repetitions"] < 1 or m["active_identity"] < 1)) \
            or any(m[key] > m["control_serial"] for key in (
                "active_identity", "queued_identity", "request_identity")) \
            or m["queued"] == 0 and (m["queued_repetitions"] != 0 or m["queued_identity"] != 0) \
            or m["queued"] != 0 and (m["queued_repetitions"] < 1 or m["queued_identity"] < 1):
        return "inconsistent native control identity/repetitions"
    if m["request_motion"] == 0 and (m["request_repetitions"] != 0 \
            or m["request_identity"] != 0 or values["request_argument"] != 0 or values["request_delay"] != 0) \
            or m["request_motion"] != 0 and (m["request_repetitions"] < 1 \
                or m["request_identity"] < 1 or values["request_argument"] <= 0):
        return "inconsistent pending native control request"
    if m["sample_generation"] > m["generation"] or values["sample_weight"] > 1 \
            or m["sample_queued"] == 0 and (
                values["sample_weight"] != 0 or values["sample_queued_time"] != 0):
        return "inconsistent retained sampled control"
    if m["sample_active"] == 0 and (values["sample_active_time"] != 0 or m["sample_queued"] != 0):
        return "unsampled native control contains an evaluated pose"
    return ""


def path_error(path):
    if not isinstance(path, dict) or set(path) != {
            "origin", "has_origin", "support_ref", "support_layer", "goal", "path"} \
            or type(path["has_origin"]) is not bool \
            or not int_pair(path["origin"]) or not int_pair(path["goal"]) \
            or not bounded_int(path["support_ref"], 0, 0xffffffff) \
            or not bounded_int(path["support_layer"], 0, 15) \
            or not isinstance(path["path"], list) or len(path["path"]) > 192 * 192:
        return "invalid saved path window"
    previous = None
    for point in path["path"]:
        if not int_pair(point) or any(
                not origin <= value < origin + 192
                for value, origin in zip(point, path["origin"])) \
                or (previous is not None and sum(abs(a - b) for a, b in zip(point, previous)) != 1):
            return "invalid saved path continuity/window"
        previous = point
    if previous is not None and (not path["has_origin"] or previous != path["goal"]
                                 or path["goal"] == [-1000000, -1000000]):
        return "invalid saved path lifecycle"
    if not path["has_origin"] and (path["path"] or path["goal"] != [-1000000, -1000000]
                                   or path["origin"] != [0, 0] or path["support_ref"] != 0
                                   or path["support_layer"] != 0):
        return "uninitialized path has traversal state"
    if any(v > 2**31 - 1 - 192 for v in path["origin"]):
        return "saved path window exceeds signed coordinate domain"
    return ""


def sim_error(sim, session, actor_ids):
    required = {
        "tick", "tick_hz", "last_elapsed", "capped_elapsed", "counter_rate", "focus_actor_id",
        "pending_goal_actor_id", "pending_goal", "pending_goal_tick",
        "pending_origin_offset", "path_step", "path_window"}
    if not isinstance(sim, dict) or set(sim) - {"point_destination_raw"} != required:
        return "missing/unknown simulation continuation fields"
    for key in ("tick", "tick_hz", "focus_actor_id", "pending_goal_actor_id", "path_step"):
        if not bounded_int(sim[key]):
            return f"invalid saved simulation {key}"
    if sim["tick"] != session["tick"] or sim["tick_hz"] != session["tick_hz"]:
        return "saved simulation clock disagrees with session"
    if not bounded_int(sim["pending_goal_tick"], -1) or (
            sim["pending_goal_tick"] != -1 and sim["pending_goal_tick"] <= sim["tick"]):
        return "invalid saved goal clock"
    for key in ("last_elapsed", "capped_elapsed"):
        value = sim[key]
        if not isinstance(value, str) or not re.fullmatch(r"[0-9a-fA-F]{16}", value):
            return "invalid exact simulation elapsed clock"
        elapsed = struct.unpack("<d", bytes.fromhex(value))[0]
        if not number(elapsed) or elapsed < 0:
            return "invalid saved simulation elapsed clock"
    rate = sim["counter_rate"]
    if not isinstance(rate, str) or not re.fullmatch(r"[0-9a-fA-F]{16}", rate) \
            or not number(struct.unpack("<d", bytes.fromhex(rate))[0]) \
            or struct.unpack("<d", bytes.fromhex(rate))[0] < 1:
        return "invalid exact native update counter rate"
    if not int_pair(sim["pending_goal"]) or not int_pair(sim["pending_origin_offset"]):
        return "invalid saved elapsed/pending input"
    if any(sim[k] != 0 and sim[k] not in actor_ids
           for k in ("focus_actor_id", "pending_goal_actor_id")):
        return "saved simulation actor is absent"
    no_goal = sim["pending_goal"] == [-1000000, -1000000]
    if no_goal != (sim["pending_goal_actor_id"] == 0) \
            or (no_goal and sim["pending_goal_tick"] != -1) \
            or (not no_goal and sim["pending_goal_actor_id"] != sim["focus_actor_id"]):
        return "saved pending goal lifecycle differs"
    if sim["path_window"] is not None:
        why = path_error(sim["path_window"])
        if why:
            return why
        count = len(sim["path_window"]["path"])
        if sim["path_step"] > 192 * 192 or count > 0 and sim["path_step"] > count:
            return "saved path cursor exceeds path"
    if "point_destination_raw" in sim:
        raw = sim["point_destination_raw"]
        goal = sim["pending_goal"] if not no_goal else (
            sim["path_window"]["goal"] if sim["path_window"] is not None else None)
        if not int_pair(raw) or [int(v * 0.018633900210261345) for v in raw] != goal:
            return "saved point destination is not in its route cell"
    return ""


def item_error(item, actor_ids, ids, refs):
    fields = {"instance_id", "definition_id", "location", "owner_id", "cell_x", "cell_y",
              "slot", "source_ref", "source_type", "source_flags", "source_relation",
              "native_inline", "native_modifiers", "native_state"}
    if not isinstance(item, dict) or set(item) != fields:
        return "malformed session item fields"
    for key, low, high in (
            ("instance_id", 1, 9007199254740990), ("definition_id", 1, 0xffffffff),
            ("location", 0, 3), ("owner_id", 0, 9007199254740991),
            ("cell_x", -2**31, 2**31 - 1), ("cell_y", -2**31, 2**31 - 1),
            ("slot", -1, 18), ("source_ref", 0, 2**31 - 1),
            ("source_type", 0, 0xffffffff), ("source_flags", 0, 0xffffffff),
            ("source_relation", 0, 0xffffffff)):
        if not bounded_int(item[key], low, high):
            return f"invalid session item {key}"
    if item["instance_id"] in ids or (item["source_ref"] != 0 and item["source_ref"] in refs):
        return "duplicate item identity/source reference"
    owned = item["location"] in (1, 2)
    if owned != (item["owner_id"] != 0) or owned and item["owner_id"] not in actor_ids \
            or (item["location"] != 0 and (item["cell_x"] != 0 or item["cell_y"] != 0)) \
            or (item["location"] == 2 and item["slot"] < 0) \
            or (item["location"] != 2 and item["slot"] != -1):
        return "invalid item location/ownership"
    if item["source_ref"] and item["source_type"] != item["definition_id"]:
        return "native item type disagrees with definition"
    inline = item["native_inline"]
    if not isinstance(inline, str) or (inline != "" or item["source_ref"] != 0) and (
            len(inline) != 260 or re.fullmatch(r"[0-9a-fA-F]{260}", inline) is None):
        return "malformed native inline payload"
    if not isinstance(item["native_modifiers"], list) or len(item["native_modifiers"]) > 255 \
            or any(not isinstance(p, str) or re.fullmatch(r"[0-9a-fA-F]{260}", p) is None
                   for p in item["native_modifiers"]):
        return "malformed native modifier payload"
    try:
        if not isinstance(source_data(item["native_state"]), dict):
            return "native item continuation is not a dictionary"
    except (ValueError, UnicodeError, struct.error) as error:
        return str(error)
    ids.add(item["instance_id"])
    if item["source_ref"]:
        refs.add(item["source_ref"])
    return ""




def actor_error(actor, tick, retired=False, hero_id=0):
    fields = {"id", "record_id", "cell_x", "cell_y", "facing_x", "facing_y",
              "hp", "hp_max", "flags", "ticks", "support_layer", "support_ref",
              "native_type", "native_flags", "heading_x", "heading_y",
              "movement_phase", "direct_movement", "local_command_direct",
              "native_movement", "native_motion", "native_source"}
    if not isinstance(actor, dict) or set(actor) != fields:
        return "malformed session actor"
    for key in ("id", "record_id", "hp", "hp_max", "flags", "ticks"):
        if not bounded_int(actor[key], 1 if key == "id" else 0):
            return f"invalid actor {key}"
    if not bounded_int(actor["support_layer"], 0, 15) \
            or not bounded_int(actor["support_ref"], 0, 0xffffffff):
        return "invalid actor support identity"
    if any(not bounded_int(actor[k], 0, 0xffffffff) for k in (
            "record_id", "flags", "native_type", "native_flags")) \
            or not bounded_int(actor["movement_phase"], 0, 3) \
            or any(type(actor[k]) is not bool for k in ("direct_movement", "local_command_direct")) \
            or actor["hp"] > actor["hp_max"]:
        return "invalid native actor identity/lifecycle"
    why = movement_error(actor["native_movement"]) or motion_error(actor["native_motion"]) \
        or source_actor_error(actor, retired)
    if why:
        return why
    if any(not number(actor[k]) or abs(actor[k]) > 3.4028234663852886e38
           for k in ("cell_x", "cell_y", "facing_x", "facing_y", "heading_x", "heading_y")):
        return "invalid actor pose/heading"
    movement = actor["native_movement"]
    if actor["native_motion"] is not None and actor["native_motion"]["active"] == 0 and (
            actor["id"] != hero_id or actor["native_type"] != 1
            or movement["state252"] != 10 or movement["substate254"] != 2):
        return "saved deferred native idle lacks its startup dialogue owner"
    if actor["ticks"] > tick or movement["last_update"] > tick:
        return "actor update counter exceeds simulation clock"
    if movement["positioned"] and [actor["cell_x"], actor["cell_y"]] != [
            f32(v * 0.018633900210261345) for v in movement["world_position"]]:
        return "native position/cell projection differs"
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
                "session", "input_clock"}
    if set(state) != required:
        return f"checkpoint fields missing/unknown: {sorted(required ^ set(state))}"
    why = input_clock_error(state["input_clock"])
    if why:
        return why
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
                      "hero_base_stk", "hero_base_rephy", "hero_base_attributes",
                      "hero_attribute_points", "hero_skills", "next_item_id", "sim",
                      "sector_lifecycle", "script_lifetime", "ambient_source",
                      "trigger_states", "script_triggers", "native_world"}
    if not session_fields <= session.keys() or session["schema"] != 17 \
            or not integer(session["schema"], 1):
        return "missing or unsupported session state"
    why = profile_error(session["content_identity"])
    if why:
        return why
    why = sector_lifecycle_error(session["sector_lifecycle"])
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
    if session["tick_hz"] > 240 or session["tick"] != state["sim_tick"]:
        return "invalid/mismatched session clock"
    for key, high in (("hero_base_attributes", 65535), ("hero_attribute_points", 255)):
        if not isinstance(session[key], list) or len(session[key]) != 6 \
                or not all(bounded_int(v, 0, high) for v in session[key]):
            return f"invalid session {key}"
    if not isinstance(session["hero_skills"], list) or len(session["hero_skills"]) > 8:
        return "invalid hero skill table"
    skills = set()
    for skill in session["hero_skills"]:
        if not isinstance(skill, dict) or set(skill) != {"id", "level"} \
                or not bounded_int(skill["id"], 1, 255) \
                or not bounded_int(skill["level"], 0, 255) or skill["id"] in skills:
            return "invalid/duplicate hero skill"
        skills.add(skill["id"])
    if not bounded_int(session["next_item_id"], 1, 9007199254740990):
        return "invalid item watermark"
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
        why = actor_error(actor, session["tick"], hero_id=session["player_id"])
        if why:
            return why
        if actor["id"] in actor_ids or actor["id"] >= state["next_actor_id"]:
            return "invalid actor identity"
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
    why = sim_error(session["sim"], session, actor_ids)
    if why:
        return why
    if not isinstance(session["items"], list) or not isinstance(session["cast"], list):
        return "malformed session items/cast"
    try:
        world = source_data(session["native_world"])
    except (ValueError, UnicodeError, struct.error) as error:
        return str(error)
    why = source_world_error(session, world)
    if why:
        return why
    item_owners = actor_ids | {actor["id"] for actor in world["retired_actors"]}
    item_ids, source_refs, worn = set(), set(), set()
    for item in session["items"]:
        why = item_error(item, item_owners, item_ids, source_refs)
        if why:
            return why
        if item["instance_id"] >= session["next_item_id"]:
            return "item identity exceeds watermark"
        if item["location"] == 2:
            identity = (item["owner_id"], item["slot"])
            if identity in worn:
                return "duplicate equipped item slot"
            worn.add(identity)
    handles = {}
    for entry in session["cast"]:
        if not isinstance(entry, dict) or set(entry) != {"handle", "creature", "name", "task",
                "art", "cell_x", "cell_y", "compass", "spawn_world", "goto_set", "actor_id", "deleted",
                "creation", "main", "off", "layer", "bootstrap"} \
                or not isinstance(entry["handle"], str) or not entry["handle"] \
                or any(not isinstance(entry[k], str) for k in ("name", "task", "art")) \
                or type(entry["compass"]) is not bool \
                or type(entry["bootstrap"]) is not bool \
                or any(not bounded_int(entry[k], 0, 0xffffffff) for k in ("main", "off")) \
                or not bounded_int(entry["layer"], 0, 15) \
                or type(entry["goto_set"]) is not bool or not int_pair(entry["spawn_world"]) \
                or type(entry["deleted"]) is not bool or not bounded_int(entry["actor_id"], 0) \
                or entry["actor_id"] != 0 and not entry["deleted"] and entry["actor_id"] not in actor_ids \
                or entry["goto_set"] and [entry["cell_x"], entry["cell_y"]] == [-1, -1] \
                or any(not integer(entry[k], -2**63)
                       for k in ("creature", "cell_x", "cell_y")) \
                or entry["handle"] in handles:
            return "invalid cast entry"
        try:
            if not isinstance(source_data(entry["creation"]), dict):
                return "cast creation continuation is not a dictionary"
        except (ValueError, UnicodeError, struct.error) as error:
            return str(error)
        handles[entry["handle"]] = entry["creature"]
    if handles != state["cast_handles"]:
        return "cast identity disagrees with live session"
    why = dialogue_error(session["dialogue"], session["cast"], actor_ids, session["player_id"])
    if why:
        return why
    why = script_lifetime_error(session["script_lifetime"], session, actor_ids)
    if why:
        return why
    why = ambient_source_error(session["ambient_source"], session)
    if why:
        return why
    if "trigger_states" in session or "script_triggers" in session:
        why = script_triggers_error(session.get("script_triggers"), session.get("trigger_states"))
        if why:
            return why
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
               f"--checkpoint-out={sidecar}", f"--scenario-run-id={run_id}",
               # Fixed native UI clock: otherwise it is OS uptime and differs between repeat runs.
               "--input-clock=1000.0"]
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
