"""Authored protocol fixtures, not retail state or reference captures.

These exercise the reader/comparator's public failure boundaries without
launching Godot. Rendered after-input ownership is also a required smoke.
"""
import copy
import json
import math
import os
from pathlib import Path
import subprocess
import struct
import sys
import tempfile
import time
import unittest

from PIL import Image

import verify_scenarios as gate


def movement():
    return {
        "configured": True, "steering_qualified": True,
        "walk_speed": 10, "run_speed": 20, "percentage": 100,
        "actor_multiplier": 1.0, "game_speed": 1.0, "mode": 2, "rate": 20,
        "creature_flags": 0, "is_horse": False, "linked_ref": 0,
        "state252": 0, "substate254": 0, "positioned": False,
        "world_position": [0, 0], "distance_q16": 32123,
        "axis_q10": [613, -217], "previous_direction": [1.0, 0.0],
        "turn_accumulator": 0.0, "elapsed": 0.375, "last_update": 12,
        "local_target": [14.5, 22.5], "previous_cell": [10, 20],
        "older_cell": [10, 20], "direct_active": False,
        "turn_context_a": -1, "turn_context_b": -1,
    }


class VariantSequence(tuple):
    """Authored Variant framing, independent of the admission decoder."""
    def __new__(cls, kind, values):
        result = super().__new__(cls, values)
        result.kind = kind
        return result

    def __getnewargs__(self):
        return self.kind, tuple(self)


def variant_hex(value):
    """Independent authored fixtures for Godot4 data-only Variant packets."""
    if value is None:
        packet = struct.pack("<I", 0)
    elif type(value) is bool:
        packet = struct.pack("<II", 1, int(value))
    elif type(value) is int:
        packet = struct.pack("<Ii", 2, value) if -(2**31) <= value < 2**31 \
            else struct.pack("<Iq", 2 | 0x10000, value)
    elif type(value) is float:
        packet = struct.pack("<Id", 3 | 0x10000, value)
    elif isinstance(value, str):
        raw = value.encode("utf-8")
        packet = struct.pack("<II", 4, len(raw)) + raw + b"\0" * (-len(raw) % 4)
    elif isinstance(value, VariantSequence):
        if value.kind in (5, 6, 9, 10, 17):
            code = "f" if value.kind in (5, 9, 17) else "i"
            packet = struct.pack("<I" + code * len(value), value.kind, *value)
        elif value.kind == 30:
            packet = struct.pack("<II", value.kind, len(value)) + struct.pack(
                "<" + "i" * len(value), *value)
        else:
            raise TypeError(value.kind)
    elif isinstance(value, bytes):
        packet = struct.pack("<II", 29, len(value)) + value + b"\0" * (-len(value) % 4)
    elif isinstance(value, list):
        packet = struct.pack("<II", 28, len(value)) + b"".join(
            bytes.fromhex(variant_hex(member)) for member in value)
    elif isinstance(value, dict):
        packet = struct.pack("<II", 27, len(value)) + b"".join(
            bytes.fromhex(variant_hex(key) + variant_hex(member))
            for key, member in value.items())
    else:
        raise TypeError(type(value))
    return packet.hex()


def pursuit():
    return {"target_xy": [0, 0], "endpoint": [0, 0], "layer": 0, "support": 0,
            "mode": 0, "stop_mode": 0, "radius": 0, "live_reference": 0,
            "transient_reference": 0, "inverted": False, "secondary": 0, "substate": 0,
            "retry": 0, "attempt": 0, "retreat_attempt": 0, "force": 0,
            "last_endpoint": [0, 0], "request_counter": 0, "points": [],
            "cursor": 0, "admission": 0, "ray_result": 0}


def corpse():
    return dict.fromkeys(
        ("source_id", "source_reference", "source_body", "source_model_entry",
         "generation", "primary", "primary_substate", "secondary",
         "secondary_substate", "selected_motion", "control_identity", "selection_draws"), 0
    ) | dict.fromkeys(
        ("requested", "selection_done", "finished_latch", "post_effects",
         "spatial_retired", "removed", "recovery_emitted"), False
    ) | {"entry_draw": -1, "death_time": struct.pack("<d", 0.0).hex()}


def native_source():
    return {"reference": 0, "runtime": variant_hex({}), "profile": variant_hex({}),
            "profile_revision": -1, "profile_level": -1, "target_id": 0,
            "melee": dict.fromkeys(
                ("phase", "substate", "source_id", "target_id", "generation",
                 "cycle", "control_identity", "motion_id", "byte396", "byte397",
                 "byte398", "skill_id", "skill_mode", "event_serial"), 0)
            | {"scale": struct.pack("<d", 1.0).hex(), "pending_events": variant_hex([])},
            "pursuit": pursuit(), "corpse": corpse(),
            "death_consumed": False, "reward_consumed": False, "generation_consumed": False}


def native_world():
    return {"next_reference": 17, "encounter_quest": -1, "callbacks": [],
            "pending_events": [], "transitions": [], "rarity_thresholds": [],
            "last_rune_ref": 0, "last_accessory_ref": 0, "currency": [],
            "pending_currency_ref": 0,
            "context": {"rune_feature_enabled": False, "global_flags": 0,
                        "cell_entry_serial": 0, "groups29968": {}},
            "item_revision": 0,
            "equipment_revisions": {}, "hero_dead": False,
            "retired_actors": [], "corpse_effects": [], "corpse_fx": {}}


def born_runtime(reference=17, order=1):
    return {"reference": reference, "flags": 0, "weapon_mode": 0, "level": 1,
            "action96": 3, "dialogue581": 1, "flags695": 2, "class": 4,
            "flags500": 9, "flags512": 1, "flags696": 3, "hp_cache": 8,
            "flags176": 0, "flags177": 0, "flags179": 0, "field288": 0,
            "recovery701": 0, "recovery705": 0, "recovery709": 0,
            "state336": 3, "secondary": 3, "cell_entry_order": order,
            "state338": 3, "group": 0, "primary_interval516": 5.0, "primary_clock520": 12.5,
            "relations924": VariantSequence(30, [1, 2]),
            "occupancy_cell": VariantSequence(6, [0, 0]),
            "occupancy_support": 77, "occupancy_layer": 1,
            "motion_admission_error": "authored metadata refusal"}


def born_profile(reference=17):
    return {"hp_max": 10, "movement": 100, "level": 1, "weapon_mode": 0,
            "reference": reference, "type": 7, "class": 4, "flags": 0, "flags696": 3}


def born_source(reference=17, order=1):
    source = native_source()
    source.update(reference=reference, profile_revision=0, profile_level=1,
                  runtime=variant_hex(born_runtime(reference, order)),
                  profile=variant_hex(born_profile(reference)))
    return source


def state():
    return {
        "sim_tick": 12, "player_id": 1, "player_cell": [10.5, 20.5],
        "player_facing": [1.0, 0.0], "player_hp": 8, "player_hp_max": 10,
        "player_flags": 1, "next_actor_id": 2, "actor_count": 1,
        "cast_handles": {}, "quest_states": {}, "quest_entered": [],
        "quest_lines": 0, "anim_clip_name": "IDLE", "anim_clip_time": 0.35,
        "scene_ready": True, "pending_goal": None, "path_goal_active": False,
        "click_goal": None, "click_goal_count": 0,
        "input_clock": {"clock": 1000.125, "press_clock": 999.0,
                        "last_moving_poll": 1000.125,
                        "left_down": False, "direct_active": False},
        "session": {
            "schema": 17, "tick": 12, "tick_hz": 60, "player_id": 1,
            "next_actor_id": 2,
            "actors": [{"id": 1, "record_id": 7, "cell_x": 10.5,
                        "cell_y": 20.5, "facing_x": 1.0, "facing_y": 0.0,
                        "hp": 8, "hp_max": 10, "flags": 1, "ticks": 12,
                        "support_layer": 1, "support_ref": 77,
                        "native_type": 7, "native_flags": 0,
                        "heading_x": 0.0, "heading_y": 0.0,
                        "movement_phase": 0, "direct_movement": False,
                        "local_command_direct": False,
                        "native_movement": movement(), "native_motion": None,
                        "native_source": native_source()}],
            "quest_states": {}, "quest_entered": [], "cast": [],
            "content_identity": {"schema": 1, "policy": "whole-file-data-v1",
                                 "sha256": "a" * 64, "packages": []},
            "start_class": "authored-class", "dialogue": None, "items": [],
            "hero_level": 1, "hero_xp": 0, "hero_skill_points": 0,
            "hero_gold": 0, "hero_base_stk": 1, "hero_base_rephy": 1,
            "hero_base_attributes": [1] * 6, "hero_attribute_points": [0] * 6,
            "hero_skills": [], "next_item_id": 1,
            "sector_lifecycle": {"current": None, "visited": []},
            "trigger_states": [],
            "script_triggers": {"records": [], "names": {}, "patches": []},
            "ambient_source": {"rng_state": 1, "last_region": 0xffffffff,
                               "clock_ms": 1000, "stats_duration_ms": 0,
                               "difficulty": 0, "detail_level": 2, "last_tick": 12,
                               "hero_set_counts": [0] * 100, "hero_source_class": 1,
                               "hero_personal_flags": 0, "sectors": [], "actors": []},
            "native_world": variant_hex(native_world()),
            "script_lifetime": {"game_active": True, "requests": [], "pending_pickup_id": 0,
                                "talk": {"hero_id": 0, "target_id": 0, "hero_body": 0,
                                         "target_body": 0, "equipment": [0, 0, 0, 0],
                                         "primary": 0, "secondary": "idle",
                                         "endpoint": None, "layer": -1, "radius": 0}},
            "sim": {"tick": 12, "tick_hz": 60, "last_elapsed": struct.pack("<d", 0.017).hex(),
                    "capped_elapsed": struct.pack("<d", 0.0).hex(), "focus_actor_id": 1,
                    "counter_rate": struct.pack("<d", 60.0).hex(),
                    "pending_goal_actor_id": 0, "pending_goal": [-1000000, -1000000],
                    "pending_goal_tick": -1, "pending_origin_offset": [0, 0],
                    "path_step": 1, "path_window": None},
        },
    }


def state_with_dialogue():
    live = state()
    live.update(next_actor_id=3, actor_count=2,
                cast_handles={"authored:npc": 42, "authored:other": 43})
    session = live["session"]
    session["next_actor_id"] = 3
    session["actors"].append(dict(copy.deepcopy(session["actors"][0]), id=2, record_id=8, cell_x=12.5))
    session["cast"] = [
        {"handle": handle, "creature": creature, "name": "Authored NPC", "task": "",
         "art": "", "cell_x": 12, "cell_y": 20, "compass": False,
         "spawn_world": [600, 1000], "goto_set": False,
         "actor_id": 2 if handle == "authored:npc" else 1, "deleted": False,
         "creation": variant_hex({}), "main": 0, "off": 0, "layer": 0, "bootstrap": False}
        for handle, creature in live["cast_handles"].items()]
    session["dialogue"] = {
        "definitions": [{"id": 0, "name": "", "procedure": 0, "state": 0, "actor_id": 0},
                        {"id": 1, "name": "Authored", "procedure": 0, "state": 0, "actor_id": 2}],
        "completed": [], "quest_targets": {}, "script_vars": {}, "book": [],
        "autosaves": 0, "quest_info": 0,
        "presentation": {},
        "source_state": {"mode": 0, "hero_definition": "", "commands": [],
                         "base_trigger_count": 0, "base_triggers": [], "effects": []},
        "cast_bindings": {
            "AUTHORED:NPC": {"actor_id": 2, "dialogue": 1, "main": 0, "off": 0,
                             "layer": 0, "deleted": False, "bootstrap": False},
            "authored:other": {"actor_id": 1, "dialogue": 1, "main": 0, "off": 0,
                               "layer": 0, "deleted": False, "bootstrap": False}}}
    return live


def authored_runtime(reference=17, order=1, offset=41, handle="authored:npc"):
    runtime = born_runtime(reference, order)
    runtime.update(origin="authored", group=10, source_offset=offset, handle=handle,
                   creation_tags=[[17, 8], [31, 9], [17, 10]])
    return runtime


def state_with_authored_groups():
    live = state_with_dialogue()
    session = live["session"]
    third = copy.deepcopy(session["actors"][1])
    third.update(id=3, record_id=9)
    session["actors"].append(third)
    live.update(actor_count=3, next_actor_id=4)
    session["next_actor_id"] = 4
    third_entry = copy.deepcopy(session["cast"][0])
    third_entry.update(handle="authored:third", creature=44, actor_id=3)
    session["cast"].append(third_entry)
    live["cast_handles"]["authored:third"] = 44
    session["dialogue"]["cast_bindings"]["authored:third"] = {
        "actor_id": 3, "dialogue": 1, "main": 0, "off": 0,
        "layer": 0, "deleted": False, "bootstrap": False}
    for actor, entry, reference, order, offset in (
            (session["actors"][1], session["cast"][0], 17, 1, 41),
            (session["actors"][2], third_entry, 18, 2, 42)):
        actor["native_source"] = born_source(reference, order)
        actor["native_source"]["runtime"] = variant_hex(
            authored_runtime(reference, order, offset, entry["handle"]))
        entry["creation"] = variant_hex(
            {"group": 10, "source_offset": offset, "tags": [[17, 8], [31, 9], [17, 10]]})
    world = native_world()
    world["next_reference"] = 19
    world["context"].update(cell_entry_serial=2, groups29968={10: [17, 18]})
    session["native_world"] = variant_hex(world)
    return live


def state_with_retired_corpse(return_world=False):
    live = state_with_authored_groups()
    session = live["session"]
    retired = session["actors"].pop(1)
    live["actor_count"] = len(session["actors"])
    retired.update(native_type=313, native_flags=0x10000000, hp=0, flags=0,
                   movement_phase=0, direct_movement=False)
    retired["native_movement"].update(state252=9, substate254=2, positioned=False)
    source = retired["native_source"]
    source.update(death_consumed=True, reward_consumed=True, generation_consumed=True,
                  target_id=1)
    runtime = authored_runtime()
    runtime.update(flags=0x10000000, secondary=6, state336=6, state338=3,
                   primary_substate=2, death_time=0.5, field288=1,
                   corpse_nearby869=False, hp_cache=0, flags176=2, **{"class": 14})
    source["runtime"] = variant_hex(runtime)
    profile = born_profile()
    profile.update(type=313, flags=0x10000000, **{"class": 14})
    source["profile"] = variant_hex(profile)
    source["corpse"].update(source_id=2, source_reference=17, source_body=313,
                            source_model_entry=31, generation=1, primary=9, primary_substate=2,
                            secondary=6, secondary_substate=3, selected_motion=173,
                            control_identity=2, selection_draws=2, requested=True,
                            selection_done=True, post_effects=True,
                            spatial_retired=True, removed=True,
                            death_time=struct.pack("<d", 0.5).hex())
    integers = {"model_entry": 31, "weapon_mode": 0, "mode": 2, "active": 173, "queued": 0,
                "generation": 1, "sample_active": 173, "sample_queued": 0,
                "sample_generation": 1, "active_repetitions": 1, "queued_repetitions": 0,
                "active_identity": 2, "queued_identity": 0, "control_serial": 2,
                "request_motion": 0, "request_repetitions": 0, "request_identity": 0,
                "native_death_type": 313}
    clocks = {"game_speed": 1.0, "multiplier": 1.0, "elapsed": 10.0,
              "active_time": 2.5, "queued_time": 0.0, "active_rate": 1.0, "queued_rate": 0.0,
              "blend_duration": 0.0, "blend_left": 0.0, "active_evaluated": 2.5,
              "queued_evaluated": 0.0, "sample_active_time": 2.5,
              "sample_queued_time": 0.0, "sample_weight": 0.0, "active_start": 0.0,
              "queued_start": 0.0, "request_argument": 0.0, "request_delay": 0.0}
    retired["native_motion"] = integers | {
        key: struct.pack("<d", value).hex() for key, value in clocks.items()}
    session["cast"][0].update(deleted=True, creature=313)
    live["cast_handles"]["authored:npc"] = 313
    session["dialogue"]["cast_bindings"]["AUTHORED:NPC"]["deleted"] = True
    session["dialogue"]["definitions"][1]["actor_id"] = 3
    world = native_world()
    world.update(next_reference=19, retired_actors=[retired])
    world["transitions"] = [{"kind": "generation", "victim": 2, "ledger": {
        "events269": [], "produced": [], "last_rune_source_ref": 0,
        "last_accessory_source_ref": 0, "rarity_thresholds": [], "draw_count": 3,
        "temporary_instances": [], "construction_requests": [], "allocation_events": [],
        "last_equipment_index": -1}}]
    world["context"].update(cell_entry_serial=2, groups29968={10: [18]})
    session["native_world"] = variant_hex(world)
    return (live, world) if return_world else live


def corpse_environment():
    return {"version": 1, "flags16": 0, "transparency77188": 0, "hour32": 8,
            "minute34": 0, "second36": 12, "fraction40": struct.pack("<d", 0.5).hex(),
            "elapsed_days": 0, "calendar_rate12": 24.0, "day_rate16": 1.0,
            "night_rate20": 1.0, "sunrise_start77178": 200, "sunrise_end77180": 320,
            "sunset_start77182": 1220, "sunset_end77184": 1340,
            "night_darkness": 0.5, "settings_path": "/mounted/settings.cfg",
            "light_frame": {"complete": True, "origin4": 200, "origin8": -30,
                            "lights": [{"x": 521, "y": 392, "radius": 64}]}}


def state_with_corpse_fx(pending=False, retained=False):
    live, world = state_with_retired_corpse(return_world=True)
    if retained:
        actor = world["retired_actors"].pop()
        actor["native_source"]["corpse"]["removed"] = False
        live["session"]["actors"].insert(1, actor)
        live["actor_count"] += 1
        live["session"]["cast"][0]["deleted"] = False
        live["session"]["dialogue"]["cast_bindings"]["AUTHORED:NPC"]["deleted"] = False
        world["context"]["groups29968"][10] = [17, 18]
    key = "17:1:retirement_effect"
    receipt = {"actor_id": 2, "source_reference": 17, "generation": 1, "body": 313,
               "operation": "retirement_effect", "operand": 780, "time": 0.75,
               "guard": "accepted", "part": -1, "effect_reference": 19}
    effect = {"id": key, "actor_id": 2, "source_reference": 17, "generation": 1,
              "body": 313, "effect_reference": 19, "type": 780, "created": 0.75,
              "age": 0.0 if pending else 0.25, "position": VariantSequence(9, [1, 2, 3]),
              "basis": VariantSequence(17, [1, 0, 0, 0, 1, 0, 0, 0, 1]),
              "phase": 0, "growth": struct.unpack("<f", struct.pack("<f", 0.05))[0],
              "alpha": 1.0, "texture": "PARTICLE_SPARK06.TGA",
              "particles": [{"position": VariantSequence(9, [1, 2, 3]),
                             "velocity": VariantSequence(9, [0, 0, 0]), "mass": -50.0,
                             "size": 5.0, "alpha": 230.0, "angle": 0.0, "spin": 0.0,
                             "atlas": 0}], "emitted": 0.0,
              "previous_position": VariantSequence(9, [0, 0, 0]), "selector": -1,
              "blood_kind": 0, "detail": 2, "audio": [], "floor_height": 3.0,
              "alive": True, "raw_position": VariantSequence(6, [0, 0]),
              "layer": 1, "support_ref": 77, "phase_flags20": 0, "diffuse": 0}
    world["corpse_fx"] = {
        "version": 1, "owner": "native-corpse:authored-class:" + "a" * 64,
        "source_time": struct.pack("<d", 1.0).hex(),
        "receipts": variant_hex({} if pending else {key: receipt}),
        "effects": variant_hex([] if pending else [effect]),
        "pending": variant_hex({key: {"effect": effect, "operation": "retirement_effect",
                                     "operand": 780, "part": -1}} if pending else {})}
    world["next_reference"] = 20
    world["context"]["corpse_environment"] = corpse_environment()
    world["context"]["corpse_object_population"] = {
        "schema": 1, "boundary": "ordinary-seraphim-quest9",
        "bootstrap_sha256": "b" * 64, "funkcode_sha256": "c" * 64,
        "static_records": 12, "static869_declarations": 0, "object_declarations": 0,
        "bootstrap869_declarations": 0, "procedure_scopes": [], "door_declarations": 0,
        "door_offsets": [], "blocked_producers": ["native_art1044", "world_save_import",
            "unadmitted_createobj8", "unadmitted_native_factory"],
        "door_population_complete": True, "door_execution_outcomes": [],
        "execution_serial": 1, "executions": [{"serial": 1, "source_reference": 19,
            "scope": "native-corpse:17:1", "offset": 780, "type": 780}],
        "refused_producer": ""}
    world["context"]["corpse_objects"] = [{
        "type": 780, "flags20": 0x10000000, "position": VariantSequence(6, [0, 0]), "layer": 1,
        "source_reference": 19, "sector_id": 1, "itembin52": 0, "door_registered": False,
        "producer": "corpse_fx", "source_scope": "native-corpse:17:1",
        "source_offset": 780, "birth_serial": 1, "definition_kind": 12, "support_ref": 77}]
    if pending:
        world["corpse_effects"] = [{"actor_id": 2, "source_reference": 17, "generation": 1,
                                  "operation": "retirement_effect", "operand": 780}]
    live["session"]["native_world"] = variant_hex(world)
    return live, world, receipt, effect

def state_with_recovered_hero(repeated=False, expired=False):
    """Authored completed resource/penalty/event episode plus older FX birth."""
    live, world, old_receipt, old_effect = state_with_corpse_fx()
    session = live["session"]
    hero = session["actors"][0]
    source = born_source(1, 3)
    runtime = born_runtime(1, 3)
    runtime.update(origin="template", **{"class": 1},
                   primary_interval516=struct.unpack("<f", struct.pack("<f", 0.3))[0],
                   state336=0, secondary=0, state338=0, hp_cache=10,
                   base_attributes=VariantSequence(30, [1] * 6),
                   allocated=VariantSequence(30, [0] * 6), relations924=VariantSequence(30, []),
                   flags176=2, flags512=0x100001, field92=0, action96=4, action104=5.0, action108=0,
                   recovery701=0, recovery705=0, recovery709=1,
                   recovery_anchors_owned=True, corpse_nearby869=False, effects=[])
    profile = born_profile(1)
    profile.update(type=1, **{"class": 1})
    completed = corpse()
    completed.update(source_id=1, source_reference=1, source_body=1, source_model_entry=31,
                     generation=1, primary=9, primary_substate=1, secondary=6,
                     secondary_substate=2, requested=True, selection_done=True,
                     selected_motion=173, control_identity=2, selection_draws=2,
                     post_effects=True, death_time=struct.pack("<d", 0.5).hex())
    runtime["corpse_history"] = [{"corpse": completed, "flags176": 2}]
    source["corpse"] = dict(completed, primary=0, primary_substate=0, secondary=0,
                            secondary_substate=0, recovery_emitted=True)
    hero.update(hp=10, native_type=1, cell_x=0.0, cell_y=0.0)
    hero["native_movement"]["positioned"] = True
    live["player_cell"] = [0.0, 0.0]
    hero["native_motion"] = copy.deepcopy(world["retired_actors"][0]["native_motion"])
    hero["native_motion"]["native_death_type"] = 0
    hero["native_source"] = source
    recovery = {"kind": "hero_recovery", "actor_id": 1, "source_reference": 1, "generation": 1,
                "gold_before": 103, "gold_after": 98, "difficulty": 0, "hp_max": 10, "hp_cache": 10,
                "flags512_before": 0x8001, "flags512_after": 0x100001,
                "positioned": True, "world_position": [0, 0], "support_layer": 1,
                "support_ref": 77, "field92": 0, "event265": {"argument1": 4, "argument2": 5},
                "owner_event1": 1, "source_reset_event": 361, "reset_event361_transport": False}
    world["transitions"].append(recovery)
    session["hero_gold"] = 98
    world["context"]["cell_entry_serial"] = 3
    key = "1:1:post_animation_effect907"
    receipt = dict(old_receipt, actor_id=1, source_reference=1, body=1, effect_reference=20,
                   operation="post_animation_effect907", operand={
                       "event_kind": 119, "source_id": 1, "source_body": 1,
                       "bone_selector": 24, "texture_reference": 123})
    effect = dict(old_effect, id=key, actor_id=1, source_reference=1, body=1,
                  effect_reference=20, type=907, texture="FX_BLOOD2_1_R.TGA", particles=[])
    world["corpse_fx"]["receipts"] = variant_hex({old_effect["id"]: old_receipt, key: receipt})
    world["corpse_fx"]["effects"] = variant_hex([old_effect] + ([] if expired else [effect]))
    population = world["context"]["corpse_object_population"]
    population["execution_serial"] = 2
    population["executions"].append({"serial": 2, "source_reference": 20,
                                    "scope": "native-corpse:1:1", "offset": 907, "type": 907})
    if not expired:
        world["context"]["corpse_objects"].append(dict(
            world["context"]["corpse_objects"][0], source_reference=20, source_scope="native-corpse:1:1",
            source_offset=907, birth_serial=2, type=907))
    world["next_reference"] = 21
    if repeated:
        source.update(death_consumed=True, reward_consumed=False, generation_consumed=False)
        source["corpse"] = dict(completed, generation=2, death_time=struct.pack(
            "<d", struct.unpack("<f", struct.pack("<f", 0.9))[0]).hex())
        hero.update(hp=0, flags=0)
        hero["native_movement"].update(state252=9, substate254=1)
        hero["native_motion"]["native_death_type"] = 1
        runtime.update(hp_cache=0, state336=6, secondary=6, state338=2,
                       primary_substate=1, corpse_nearby869=False,
                       death_time=struct.unpack("<f", struct.pack("<f", 0.9))[0], field288=1)
        world["hero_dead"] = True
    source.update(runtime=variant_hex(runtime), profile=variant_hex(profile))
    live.update(player_hp=hero["hp"], player_flags=hero["flags"])
    session["native_world"] = variant_hex(world)
    return live, world, runtime, recovery, receipt, effect


def state_with_presentation():
    live = state_with_dialogue()
    live["session"]["dialogue"]["presentation"] = {
        "definition": "Authored", "handle": "authored:npc", "owner_id": 2,
        "texts": ["AUTHORED_HELP", "AUTHORED_DETAIL"],
        "choices": [{"key": "AUTHORED_ACK", "procedure": "Acknowledge"},
                    {"key": "AUTHORED_MORE", "procedure": "More"}]}
    return live


class ScenarioGateTests(unittest.TestCase):
    def test_recovery_and_repeated_death_keep_prior_live_or_expired_fx_ownership(self):
        for repeated in (False, True):
            for expired in (False, True):
                live, _, _, _, _, _ = state_with_recovered_hero(repeated, expired)
                with self.subTest(repeated=repeated, expired=expired):
                    self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")

    def test_recovery_cold_packet_rejects_unspent_duplicate_or_forged_episode(self):
        valid, original, runtime, recovery, receipt, effect = state_with_recovered_hero()
        for mutation in ("lost_history", "lost_receipt", "duplicate_receipt", "penalty",
                         "event", "resource0", "transport", "generation", "revive_nonhero",
                         "unspent_latch", "history_alias", "stale_old_fx", "reused_factory"):
            bad, world, owner = copy.deepcopy(valid), copy.deepcopy(original), copy.deepcopy(runtime)
            row = world["transitions"][-1]
            if mutation == "lost_history": owner["corpse_history"] = []
            elif mutation == "lost_receipt": world["transitions"].pop()
            elif mutation == "duplicate_receipt": world["transitions"].append(copy.deepcopy(row))
            elif mutation == "penalty": row["gold_after"] = 97
            elif mutation == "event": row["event265"]["argument2"] = 4
            elif mutation == "resource0": row["hp_cache"] = 9
            elif mutation == "transport": row["reset_event361_transport"] = True
            elif mutation == "generation": row["generation"] = 2
            elif mutation == "revive_nonhero":
                bad["session"]["actors"][0]["native_source"]["corpse"]["source_body"] = 313
            elif mutation == "unspent_latch":
                bad["session"]["actors"][0]["native_source"]["death_consumed"] = True
            elif mutation == "history_alias": owner["corpse_history"] *= 2
            elif mutation == "stale_old_fx":
                forged = dict(effect, generation=2)
                world["corpse_fx"]["effects"] = variant_hex([forged])
            else: world["next_reference"] = 20
            bad["session"]["actors"][0]["native_source"]["runtime"] = variant_hex(owner)
            bad["session"]["native_world"] = variant_hex(world)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_prior_fountain_flags_belong_to_completed_generation_not_new_death(self):
        live, world, runtime, _, receipt, effect = state_with_recovered_hero(repeated=True)
        runtime["corpse_history"][0]["flags176"] = 0x22
        key = "1:1:body_effect_request"
        receipt.update(operation="body_effect_request", operand={"effect": 0, "dead_argument": 1}, part=0)
        effect.update(id=key, type=908, texture="particle_dots03.tga", selector=20,
                      audio=[{"sound": 710, "volume": 0.5, "parameter": 0.5}])
        world["corpse_fx"].update(receipts=variant_hex({key: receipt}), effects=variant_hex([effect]))
        # The independent nonhero birth retains its own receipt after expiration.
        old_key = "17:1:retirement_effect"
        old_receipt = {"actor_id": 2, "source_reference": 17, "generation": 1, "body": 313,
                       "operation": "retirement_effect", "operand": 780, "time": 0.75,
                       "guard": "accepted", "part": -1, "effect_reference": 19}
        world["corpse_fx"]["receipts"] = variant_hex({old_key: old_receipt, key: receipt})
        world["context"]["corpse_object_population"]["executions"][1].update(type=908, offset=908)
        world["context"]["corpse_objects"] = [dict(world["context"]["corpse_objects"][1],
                                                  type=908, source_offset=908)]
        hero = live["session"]["actors"][0]
        hero["native_source"]["runtime"] = variant_hex(runtime)
        live["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")
        runtime["corpse_history"][0]["flags176"] = 2
        hero["native_source"]["runtime"] = variant_hex(runtime)
        self.assertTrue(gate.compare_state(live, copy.deepcopy(live)))

    def test_second_completed_recovery_preserves_two_spent_penalty_event_episodes(self):
        live, world, runtime, recovery, _, _ = state_with_recovered_hero(expired=True)
        source = live["session"]["actors"][0]["native_source"]
        previous = runtime["corpse_history"][0]
        second = dict(previous["corpse"], generation=2, death_time=struct.pack(
            "<d", struct.unpack("<f", struct.pack("<f", 0.9))[0]).hex())
        runtime["corpse_history"].append({"corpse": second, "flags176": 2})
        source["corpse"] = dict(second, primary=0, primary_substate=0, secondary=0,
                                secondary_substate=0, recovery_emitted=True)
        source["runtime"] = variant_hex(runtime)
        world["transitions"].append(dict(recovery, generation=2, gold_before=98, gold_after=94))
        live["session"]["hero_gold"] = 94
        live["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")
        world["transitions"][-1]["generation"] = 1
        live["session"]["native_world"] = variant_hex(world)
        self.assertTrue(gate.compare_state(live, copy.deepcopy(live)))

    def test_basis_wire_kind_and_precision_are_independently_decoded(self):
        values = (1, 2, 3, 4, 5, 6, 7, 8, 9)
        for header, code in ((17, "f"), (17 | 0x10000, "d")):
            decoded = gate.source_data(struct.pack("<I" + code * 9, header, *values).hex())
            self.assertEqual(decoded.kind, 17)
            self.assertEqual(tuple(decoded), values)
        for packet in (struct.pack("<I8f", 17, *values[:8]),
                       struct.pack("<I9f", 17 | 0x20000, *values),
                       struct.pack("<I9f", 17, *values[:-1], float("inf"))):
            with self.assertRaises(ValueError):
                gate.source_data(packet.hex())

    def test_double_basis_cannot_overflow_the_actual_real_t_owner(self):
        live, world, _, _ = state_with_corpse_fx()
        basis32 = struct.pack("<I9f", 17, 1, 0, 0, 0, 1, 0, 0, 0, 1).hex()
        basis64 = struct.pack("<I9d", 17 | 0x10000, 1e200, 0, 0, 0, 1, 0, 0, 0, 1).hex()
        world["corpse_fx"]["effects"] = world["corpse_fx"]["effects"].replace(basis32, basis64, 1)
        live["session"]["native_world"] = variant_hex(world)
        self.assertTrue(gate.compare_state(live, copy.deepcopy(live)))

    def test_corpse_fx_retained_retired_and_staged_births_admit_independently(self):
        for pending, retained in ((False, False), (False, True), (True, True)):
            live, _, _, _ = state_with_corpse_fx(pending, retained)
            self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")
        live, world, _, _ = state_with_corpse_fx()
        world["corpse_fx"]["effects"] = variant_hex([])
        world["context"]["corpse_objects"] = []
        live["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")

    def test_corpse_receipt_order_uses_the_native_float32_primary_timestamp(self):
        live, world, receipt, effect = state_with_corpse_fx()
        actor = world["retired_actors"][0]
        source = actor["native_source"]
        runtime = authored_runtime()
        runtime.update(flags=0x10000000, secondary=6, state336=6, state338=3,
                       primary_substate=2, field288=1, corpse_nearby869=False,
                       hp_cache=0, flags176=2, **{"class": 14})
        # Literal large-clock boundary: 1223290.951 rounds UP to1223291.
        # Primary's stored float cannot make its same-tick effect predate death.
        source["corpse"]["death_time"] = struct.pack("<d", 1223291.0).hex()
        runtime["death_time"] = 1223291.0
        source["runtime"] = variant_hex(runtime)
        live["session"]["ambient_source"]["clock_ms"] = 1223291200
        world["corpse_fx"]["source_time"] = struct.pack("<d", 1223291.2).hex()
        receipt["time"] = 1223290.951
        effect["created"] = 1223290.951
        world["corpse_fx"]["receipts"] = variant_hex({effect["id"]: receipt})
        world["corpse_fx"]["effects"] = variant_hex([effect])
        live["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")
        receipt["time"] = 1223290.8
        effect["created"] = 1223290.8
        world["corpse_fx"]["receipts"] = variant_hex({effect["id"]: receipt})
        world["corpse_fx"]["effects"] = variant_hex([effect])
        live["session"]["native_world"] = variant_hex(world)
        self.assertTrue(gate.compare_state(live, copy.deepcopy(live)))

    def test_blood_and_attached_fountain_require_real_geometry_part_and_audio_packets(self):
        for subtype in (907, 908):
            live, world, receipt, effect = state_with_corpse_fx(retained=True)
            operation = "post_animation_effect907" if subtype == 907 else "body_effect_request"
            key = "17:1:" + operation
            receipt.update(operation=operation, part=-1 if subtype == 907 else 0,
                           operand={"event_kind": 119, "source_id": 2, "source_body": 313,
                                    "bone_selector": 20, "texture_reference": 91} if subtype == 907 else
                                   {"effect": 0, "dead_argument": 1})
            effect.update(id=key, type=subtype, particles=[], selector=-1 if subtype == 907 else 20,
                          texture="FX_BLOOD2_3_R.TGA" if subtype == 907 else "particle_dots03.tga",
                          audio=[] if subtype == 907 else [{"sound": 710, "volume": 0.5, "parameter": 0.5}])
            effect["diffuse"] = 0xffffff
            if subtype == 908:
                runtime = authored_runtime()
                runtime.update(flags=0x10000000, secondary=6, state336=6, state338=3,
                               primary_substate=2, death_time=0.5, field288=1,
                               corpse_nearby869=False, hp_cache=0, flags176=0x22, **{"class": 14})
                live["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
            world["context"]["corpse_object_population"]["executions"][0].update(type=subtype, offset=subtype)
            world["context"]["corpse_objects"][0].update(type=subtype, source_offset=subtype)
            world["corpse_fx"].update(receipts=variant_hex({key: receipt}), effects=variant_hex([effect]))
            live["session"]["native_world"] = variant_hex(world)
            self.assertEqual(gate.compare_state(live, copy.deepcopy(live)), "")
            for mutation in ("wrong_type", "wrong_blood", "audio", "selector"):
                bad, changed, row = copy.deepcopy(live), copy.deepcopy(world), copy.deepcopy(effect)
                if mutation == "wrong_type": row["type"] = 781
                elif mutation == "wrong_blood": row["blood_kind"] = 3
                elif mutation == "audio": row["audio"] = [{"sound": 712, "volume": 0.5, "parameter": 0.5}]
                elif subtype == 908: row["selector"] = 43
                else: changed["corpse_fx"]["receipts"] = variant_hex({key: dict(receipt, part=0)})
                changed["corpse_fx"]["effects"] = variant_hex([row])
                bad["session"]["native_world"] = variant_hex(changed)
                with self.subTest(subtype=subtype, mutation=mutation):
                    self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_callback_delivery_preserves_original_declared_dead_actor(self):
        valid, world = state_with_retired_corpse(return_world=True)
        valid["session"]["cast"][0]["creation"] = variant_hex({
            "group": 10, "source_offset": 41, "tags": [[17, 8], [31, 9], [17, 10]],
            "death_callback": "AuthoredDeath"})
        delivery = {"kind": "callback", "victim": 2, "source_ref": 17,
                    "procedure": "AuthoredDeath", "error": ""}
        world["transitions"].insert(0, delivery)
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for mutation in ("lost", "duplicate", "foreign_procedure", "wrong_reference"):
            bad, changed = copy.deepcopy(valid), copy.deepcopy(world)
            if mutation == "lost": changed["transitions"].pop(0)
            elif mutation == "duplicate": changed["transitions"].insert(0, copy.deepcopy(delivery))
            elif mutation == "foreign_procedure": changed["transitions"][0]["procedure"] = "OtherDeath"
            else: changed["transitions"][0]["source_ref"] = 18
            bad["session"]["native_world"] = variant_hex(changed)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_destroyed_generation_construction_keeps_allocator_reservation(self):
        valid, world = state_with_retired_corpse(return_world=True)
        world["next_reference"] = 20
        ledger = world["transitions"][0]["ledger"]
        ledger["construction_requests"] = [{"definition": 401, "retained": False, "source_reference": 19}]
        ledger["allocation_events"] = [{"kind": "construction", "index": 0}]
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for mutation in ("reissuable", "victim_alias", "double_allocation"):
            bad, changed = copy.deepcopy(valid), copy.deepcopy(world)
            if mutation == "reissuable": changed["next_reference"] = 19
            elif mutation == "victim_alias":
                changed["transitions"][0]["ledger"]["construction_requests"][0]["source_reference"] = 17
            else: changed["transitions"][0]["ledger"]["allocation_events"] *= 2
            bad["session"]["native_world"] = variant_hex(changed)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_corpse_fx_rejects_owner_clock_geometry_and_factory_impersonation(self):
        valid, original, receipt, effect = state_with_corpse_fx()
        for mutation in ("owner", "clock", "victim", "generation", "basis_array", "basis_packed",
                         "position", "texture", "particle", "alias", "reservation",
                         "birth_scope", "birth_type", "lost_spatial", "spatial_alias"):
            bad, world = copy.deepcopy(valid), copy.deepcopy(original)
            row, geometry = copy.deepcopy(receipt), copy.deepcopy(effect)
            fx, context = world["corpse_fx"], world["context"]
            if mutation == "owner": fx["owner"] = "native-corpse:other:" + "a" * 64
            elif mutation == "clock": fx["source_time"] = struct.pack("<d", 1.001).hex()
            elif mutation == "victim": row["actor_id"] = geometry["actor_id"] = 3
            elif mutation == "generation":
                row["generation"] = geometry["generation"] = 2
                geometry["id"] = "17:2:retirement_effect"
                context["corpse_object_population"]["executions"][0]["scope"] = "native-corpse:17:2"
                context["corpse_objects"][0]["source_scope"] = "native-corpse:17:2"
            elif mutation == "basis_array": geometry["basis"] = list(effect["basis"])
            elif mutation == "basis_packed": geometry["basis"] = VariantSequence(30, effect["basis"])
            elif mutation == "position": geometry["position"] = VariantSequence(10, [1, 2, 3])
            elif mutation == "texture": geometry["texture"] = "unmounted.tga"
            elif mutation == "particle": geometry["particles"][0]["atlas"] = 4
            elif mutation == "alias": row["effect_reference"] = geometry["effect_reference"] = 17
            elif mutation == "reservation": world["next_reference"] = 19
            elif mutation == "birth_scope":
                context["corpse_object_population"]["executions"][0]["scope"] = "native-corpse:18:1"
                context["corpse_objects"][0]["source_scope"] = "native-corpse:18:1"
            elif mutation == "birth_type":
                context["corpse_object_population"]["executions"][0].update(type=781, offset=781)
                context["corpse_objects"][0].update(type=781, source_offset=781)
            elif mutation == "lost_spatial": context["corpse_objects"] = []
            else: context["corpse_objects"][0]["position"] = VariantSequence(6, [1, 0])
            fx["receipts"] = variant_hex({geometry["id"]: row})
            fx["effects"] = variant_hex([geometry])
            bad["session"]["native_world"] = variant_hex(world)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_pending_corpse_delivery_cannot_alias_receipt_or_advance_before_acceptance(self):
        valid, original, receipt, effect = state_with_corpse_fx(pending=True, retained=True)
        for mutation in ("accepted_alias", "lost_birth", "age", "part", "operand", "lost_request"):
            bad, world = copy.deepcopy(valid), copy.deepcopy(original)
            staged = {"effect": copy.deepcopy(effect), "operation": "retirement_effect",
                      "operand": 780, "part": -1}
            if mutation == "accepted_alias":
                world["corpse_fx"]["receipts"] = variant_hex({effect["id"]: receipt})
            elif mutation == "lost_birth": world["context"]["corpse_objects"] = []
            elif mutation == "age": staged["effect"]["age"] = 0.25
            elif mutation == "part": staged["part"] = 0
            elif mutation == "lost_request": world["corpse_effects"] = []
            else: staged["operand"] = 781
            world["corpse_fx"]["pending"] = variant_hex({effect["id"]: staged})
            bad["session"]["native_world"] = variant_hex(world)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_environment_requires_calendar_solar_and_light_admission_provenance(self):
        valid, original, _, _ = state_with_corpse_fx()
        for mutation in ("missing", "fraction", "rate_precision", "solar", "gate", "settings",
                         "unpublished", "radius", "origin", "extra"):
            bad, world = copy.deepcopy(valid), copy.deepcopy(original)
            environment = world["context"]["corpse_environment"]
            if mutation == "missing": del world["context"]["corpse_environment"]
            elif mutation == "fraction": environment["fraction40"] = struct.pack("<d", 0.1).hex()
            elif mutation == "rate_precision": environment["calendar_rate12"] = 24.1
            elif mutation == "solar": environment["sunrise_end77180"] = 321
            elif mutation == "gate": environment["transparency77188"] = 255
            elif mutation == "settings": environment["settings_path"] = ""
            elif mutation == "unpublished": environment["light_frame"]["complete"] = False
            elif mutation == "radius": environment["light_frame"]["lights"][0]["radius"] = 10
            elif mutation == "origin": environment["light_frame"]["origin4"] = True
            else: environment["inferred"] = 0
            bad["session"]["native_world"] = variant_hex(world)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_native_transitions_cannot_replay_or_impersonate_consumed_lifetimes(self):
        valid, world = state_with_retired_corpse(return_world=True)
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for mutation in ("lost_generation", "duplicate_generation", "foreign_victim",
                         "false_latch", "forged_reward", "foreign_callback"):
            bad, changed = copy.deepcopy(valid), copy.deepcopy(world)
            if mutation == "lost_generation": changed["transitions"] = []
            elif mutation == "duplicate_generation": changed["transitions"] *= 2
            elif mutation == "foreign_victim": changed["transitions"][0]["victim"] = 3
            elif mutation == "false_latch":
                changed["retired_actors"][0]["native_source"]["generation_consumed"] = False
            elif mutation == "forged_reward":
                changed["transitions"].append({"kind": "reward", "event": {
                    "action": 269, "source_ref": 18, "receiver_ref": 0, "word2": 18,
                    "word3": 0, "word5": 0, "word6": 18, "word7": 1, "word8": 12,
                    "amount": 12}})
            else:
                changed["transitions"].append({"kind": "callback", "victim": 2,
                    "source_ref": 18, "procedure": "OtherDeath", "error": ""})
            bad["session"]["native_world"] = variant_hex(changed)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_native_source_packets_refuse_truncation_objects_and_trailing_data(self):
        valid = state()
        self.assertEqual(gate.validate_state(valid), "")
        for packet in ("", "1b000000", "1b00000001000000", "180001000100000000000000",
                       "19000000", "1a000000", variant_hex({}) + "00000000",
                       variant_hex({"x": float("nan")}),
                       struct.pack("<Iff", 5, float("inf"), 0).hex()):
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][0]["native_source"]["runtime"] = packet
            self.assertTrue(gate.validate_state(bad), packet)
        labels = struct.pack("<II", 34, 2) + struct.pack("<I", 1) + b"\0" * 4 \
            + struct.pack("<I", 4) + b"foo\0"
        self.assertEqual(gate.source_data(labels.hex()), ("", "foo"))
        with self.assertRaises(ValueError):
            gate.source_data((labels[:-1] + b"x").hex())

    def test_corpse_lifecycle_preserves_distinct_control_and_retirement_stages(self):
        active = corpse()
        active.update(source_id=2, source_reference=17, source_body=313,
                      source_model_entry=31, generation=1, primary=9, primary_substate=1,
                      secondary=6, secondary_substate=1, selected_motion=173,
                      control_identity=2, selection_draws=2, requested=True,
                      selection_done=True, finished_latch=True,
                      death_time=struct.pack("<d", 12.5).hex())
        retired = copy.deepcopy(active)
        retired.update(primary_substate=2, secondary_substate=3,
                       finished_latch=False, post_effects=True, spatial_retired=True)
        removed = copy.deepcopy(retired)
        removed["removed"] = True
        for admitted in (active, retired, removed):
            self.assertEqual(gate.corpse_error(admitted), "")
        for mutation in ("missing_control", "premature_remove", "lost_spatial_stage",
                         "alive_primary", "lost_selection", "restart_idle"):
            bad = copy.deepcopy(active)
            if mutation == "missing_control":
                bad["control_identity"] = 0
            elif mutation == "premature_remove":
                bad["removed"] = True
            elif mutation == "lost_spatial_stage":
                bad["spatial_retired"] = True
            elif mutation == "alive_primary":
                bad["primary"] = 4
            elif mutation == "lost_selection":
                bad["selection_done"] = False
            else:
                bad["selected_motion"] = 1
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.corpse_error(bad))

    def test_recovered_corpse_requires_completed_hero_episode(self):
        recovered = corpse()
        recovered.update(source_id=1, source_reference=1, source_body=1,
                         source_model_entry=31, generation=1, requested=True,
                         selection_done=True, selected_motion=173, control_identity=2,
                         selection_draws=2, post_effects=True, recovery_emitted=True,
                         death_time=struct.pack("<d", 0.5).hex())
        self.assertEqual(gate.corpse_error(recovered), "")
        for field, value in (("source_body", 313), ("generation", 0),
                             ("primary_substate", 1), ("secondary_substate", 2),
                             ("finished_latch", True), ("post_effects", False)):
            bad = dict(recovered, **{field: value})
            with self.subTest(field=field):
                self.assertTrue(gate.corpse_error(bad))

    def test_corpse_timestamp_and_latches_refuse_malformed_continuation(self):
        for field, value in (("requested", 1), ("primary", True),
                             ("selection_draws", 7), ("entry_draw", 101),
                             ("death_time", struct.pack("<d", float("nan")).hex()),
                             ("death_time", "not-an-exact-clock"),
                             ("secondary_substate", 2)):
            bad = corpse()
            bad[field] = value
            with self.subTest(field=field, value=value):
                self.assertTrue(gate.corpse_error(bad))
        missing = state()
        del missing["session"]["actors"][0]["native_source"]["corpse"]
        self.assertTrue(gate.compare_state(missing, copy.deepcopy(missing)))

    def test_retired_identity_stays_reserved_without_live_actor_presence(self):
        valid, world = state_with_retired_corpse(return_world=True)
        self.assertEqual(gate.validate_state(valid), "")
        retired = world["retired_actors"][0]
        for mutation in ("live_duplicate", "callback_replay", "reference_reissued",
                         "lost_removed_latch", "live_cast", "control_swapped"):
            bad = copy.deepcopy(valid)
            changed = copy.deepcopy(world)
            if mutation == "live_duplicate":
                bad["session"]["actors"].append(copy.deepcopy(retired))
                bad["actor_count"] += 1
            elif mutation == "callback_replay":
                changed["callbacks"] = [{"actor_id": 2, "source_ref": 17,
                                         "procedure": "AuthoredDeath", "source_offset": 41}]
            elif mutation == "reference_reissued":
                changed["next_reference"] = 17
            elif mutation == "lost_removed_latch":
                changed["retired_actors"][0]["native_source"]["corpse"]["removed"] = False
            elif mutation == "live_cast":
                bad["session"]["cast"][0]["deleted"] = False
            else:
                changed["retired_actors"][0]["native_motion"]["active_identity"] = 1
            bad["session"]["native_world"] = variant_hex(changed)
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_native_lethal_stage_and_callback_identity_survive_validation(self):
        valid = state_with_dialogue()
        source = valid["session"]["actors"][1]["native_source"] = born_source()
        world = native_world()
        world.update(next_reference=18, encounter_quest=9,
                     callbacks=[{"actor_id": 2, "source_ref": 17,
                                 "procedure": "AuthoredDeath", "source_offset": 41}])
        world["context"]["cell_entry_serial"] = 1
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(valid), "")
        for key in ("reward_consumed", "generation_consumed"):
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][1]["native_source"][key] = True
            self.assertTrue(gate.validate_state(bad), key)
        for mutation in ("duplicate", "wrong_ref", "old_watermark", "lost_target"):
            changed = copy.deepcopy(world)
            if mutation == "duplicate":
                changed["callbacks"].append(copy.deepcopy(changed["callbacks"][0]))
            elif mutation == "wrong_ref":
                changed["callbacks"][0]["source_ref"] = 1
            elif mutation == "old_watermark":
                changed["next_reference"] = 17
            else:
                changed["callbacks"][0]["actor_id"] = 999
            bad = copy.deepcopy(valid)
            bad["session"]["native_world"] = variant_hex(changed)
            self.assertTrue(gate.validate_state(bad), mutation)

    def test_source_world_context_requires_typed_owned_fields_without_pinning_values(self):
        for feature, flags, serial in ((False, 0, 0), (True, 0xffffffff, 2**31 - 1)):
            valid = state()
            world = native_world()
            world["context"].update(rune_feature_enabled=feature, global_flags=flags,
                                    cell_entry_serial=serial, groups={"authored": [1, 2]})
            valid["session"]["native_world"] = variant_hex(world)
            self.assertEqual(gate.validate_state(valid), "")
        for field, values in (("rune_feature_enabled", (None, 0, 1)),
                              ("global_flags", (None, True, -1, 2**32)),
                              ("cell_entry_serial", (None, True, -1, 2**31))):
            for value in values:
                bad = state()
                world = native_world()
                if value is None:
                    del world["context"][field]
                else:
                    world["context"][field] = value
                bad["session"]["native_world"] = variant_hex(world)
                with self.subTest(field=field, value=value):
                    self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad = state()
        bad["session"]["schema"] = 15
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_born_actor_occupancy_uses_native_signed_cells_and_unique_entry_orders(self):
        valid = state_with_dialogue()
        world = native_world()
        world["next_reference"] = 19
        world["context"]["cell_entry_serial"] = 2
        for index, actor in enumerate(valid["session"]["actors"]):
            actor["native_source"] = born_source(17 + index, 1 + index)
        hero = valid["session"]["actors"][0]
        runtime = born_runtime()
        runtime.update(base_attributes=VariantSequence(30, [1] * 6),
                       allocated=VariantSequence(30, [0] * 6))
        hero["native_source"]["runtime"] = variant_hex(runtime)
        npc = valid["session"]["actors"][1]
        npc["native_movement"].update(world_position=[-54, 107], positioned=True)
        npc.update(cell_x=gate.f32(-54 * 0.018633900210261345),
                   cell_y=gate.f32(107 * 0.018633900210261345))
        runtime = born_runtime(18, 2)
        runtime.update(occupancy_cell=VariantSequence(6, [-1, 1]))
        npc["native_source"]["runtime"] = variant_hex(runtime)
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(valid), "")
        numeric_support = copy.deepcopy(valid)
        runtime = born_runtime(18, 2)
        runtime.update(occupancy_cell=VariantSequence(6, [-1, 1]), occupancy_support=77.0)
        numeric_support["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
        self.assertEqual(gate.validate_state(numeric_support), "")
        for field, value in (("occupancy_cell", VariantSequence(6, [-2, 1])),
                             ("occupancy_cell", VariantSequence(5, [-1, 1])),
                             ("occupancy_cell", VariantSequence(30, [-1, 1])),
                             ("occupancy_support", 78),
                             ("occupancy_layer", 2), ("occupancy_layer", True),
                             ("cell_entry_order", 0), ("cell_entry_order", 3),
                             ("cell_entry_order", 1), ("cell_entry_order", True)):
            bad = copy.deepcopy(valid)
            runtime = born_runtime(18, 2)
            runtime["occupancy_cell"] = VariantSequence(6, [-1, 1])
            runtime[field] = value
            bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
            with self.subTest(field=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad = copy.deepcopy(valid)
        source = bad["session"]["actors"][1]["native_source"]
        source["reference"] = 17
        source["profile"] = variant_hex(born_profile(17))
        runtime = born_runtime(17, 2)
        runtime["occupancy_cell"] = VariantSequence(6, [-1, 1])
        source["runtime"] = variant_hex(runtime)
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_born_actor_runtime_profile_latches_and_cache_owners_are_not_optional(self):
        valid = state_with_dialogue()
        source = valid["session"]["actors"][1]["native_source"] = born_source()
        world = native_world()
        world["next_reference"] = 18
        world["context"]["cell_entry_serial"] = 1
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(valid), "")
        runtime = born_runtime()
        for field in ("action96", "dialogue581", "flags695", "state336", "class",
                      "flags500", "flags512", "flags696", "hp_cache", "cell_entry_order",
                      "state338", "group"):
            changed = dict(runtime)
            del changed[field]
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(changed)
            with self.subTest(missing=field):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for field, value in (("reference", 18), ("flags", 1), ("secondary", 0),
                             ("hp_cache", -1), ("hp_cache", 11),
                             ("relations924", [1, 2]),
                             ("relations924", VariantSequence(6, [1, 2])),
                             ("motion_admission_error", None)):
            changed = dict(runtime)
            changed[field] = value
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(changed)
            with self.subTest(runtime=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for field, value in (("profile_revision", -1), ("profile_revision", 1),
                             ("profile_level", 2), ("profile", variant_hex({})),
                             ("runtime", variant_hex({"reference": 17}))):
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][1]["native_source"][field] = value
            with self.subTest(source=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for field, value in (("hp_max", 11), ("level", 2), ("weapon_mode", 1),
                             ("reference", 18), ("type", 8), ("class", 5),
                             ("flags", 1), ("flags696", 0)):
            bad = copy.deepcopy(valid)
            profile = born_profile()
            profile[field] = value
            bad["session"]["actors"][1]["native_source"]["profile"] = variant_hex(profile)
            with self.subTest(profile=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        world["equipment_revisions"][2] = 1
        bad = copy.deepcopy(valid)
        bad["session"]["native_world"] = variant_hex(world)
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad["session"]["actors"][1]["native_source"]["profile_revision"] = 1
        self.assertEqual(gate.validate_state(bad), "")

        source["runtime"] = variant_hex(dict(runtime, weapon_mode=13))
        source["profile"] = variant_hex(dict(born_profile(), weapon_mode=13))
        self.assertEqual(gate.validate_state(valid), "")
        source["profile"] = variant_hex(dict(born_profile(), weapon_mode=8))
        self.assertIn("runtime/reference/profile join", gate.validate_state(valid))
        source["runtime"] = variant_hex(dict(runtime, weapon_mode=14))
        source["profile"] = variant_hex(dict(born_profile(), weapon_mode=14))
        self.assertIn("runtime/reference/profile join", gate.validate_state(valid))

    def test_source_hero_permanent_inputs_must_join_the_saved_runtime(self):
        valid = state()
        runtime = born_runtime(1)
        runtime.update(base_attributes=VariantSequence(30, [1] * 6),
                       allocated=VariantSequence(30, [0] * 6))
        source = valid["session"]["actors"][0]["native_source"] = born_source(1)
        source["runtime"] = variant_hex(runtime)
        world = native_world()
        world["context"]["cell_entry_serial"] = 1
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(valid), "")
        for field, value in (("base_attributes", VariantSequence(30, [2] + [1] * 5)),
                             ("allocated", VariantSequence(30, [1] + [0] * 5)),
                             ("base_attributes", [1] * 6),
                             ("allocated", [0] * 6)):
            bad = copy.deepcopy(valid)
            changed = dict(runtime)
            changed[field] = value
            bad["session"]["actors"][0]["native_source"]["runtime"] = variant_hex(changed)
            with self.subTest(field=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_source_fill_group_requires_the_witness_and_bounded_birth_cell(self):
        session = state_with_dialogue()["session"]
        session["sector_lifecycle"] = {"current": [12, 13], "visited": [[12, 13]]}
        actor = session["actors"][1]
        actor["native_type"] = 207
        actor["native_source"] = born_source()
        runtime = dict(born_runtime(), origin="ambient", group=5000, group_fill=2093690,
                       group_cell=VariantSequence(6, [790, 840]),
                       group_anchor=VariantSequence(6, [788, 842]))
        actor["native_source"]["runtime"] = variant_hex(runtime)
        world = native_world()
        world["next_reference"] = 18
        world["context"].update(cell_entry_serial=1, groups29968={5000: [17]})
        self.assertEqual(gate.source_world_error(session, world), "")
        actor["native_type"] = 7
        self.assertIn("mounted fill provenance", gate.source_world_error(session, world))
        actor["native_type"] = 207
        actor["native_source"]["runtime"] = variant_hex(
            dict(runtime, group_cell=VariantSequence(6, [789, 845])))
        self.assertIn("birth cells disagree", gate.source_world_error(session, world))

    def test_source_world_pending_packet_retains_actual_reference_and_hand(self):
        valid = state_with_dialogue()
        valid["session"]["actors"][1]["native_source"] = born_source()
        world = native_world()
        world["next_reference"] = 18
        world["context"]["cell_entry_serial"] = 1
        payload = struct.pack("<IIIIIIIf", 7, 13, 17, 0, 0, 1, 0, 0.5)
        event = {"event_kind": 5, "source_id": 2, "target_id": 1,
                 "source_reference": 17, "profile": {}, "serial": 1, "marker": 2,
                 "attack_payload": payload,
                 "source_operands": {"held": {"definition": 7, "reference": 13},
                                     "effect49": False, "second_hand": 0}}
        world["pending_events"] = [event]
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(valid), "")
        for field, value in (("attack_payload", payload[:-1]),
                             ("attack_payload", list(payload)),
                             ("attack_payload", struct.pack("<IIIIIIIf", 7, 13, 18, 0, 0, 1, 0, 0.5)),
                             ("attack_payload", struct.pack("<IIIIIIIf", 8, 13, 17, 0, 0, 1, 0, 0.5)),
                             ("attack_payload", struct.pack("<IIIIIIIf", 7, 14, 17, 0, 0, 1, 0, 0.5)),
                             ("attack_payload", payload[:28] + struct.pack("<f", float("inf"))),
                             ("source_reference", 18), ("target_id", 999),
                             ("source_operands", {"held": {}, "effect49": False, "second_hand": 0}),
                             ("source_operands", {"held": event["source_operands"]["held"],
                                                  "effect49": 0, "second_hand": 0}),
                             ("source_operands", {"held": event["source_operands"]["held"],
                                                  "effect49": False, "second_hand": 32352})):
            changed = copy.deepcopy(world)
            changed["pending_events"][0][field] = value
            bad = copy.deepcopy(valid)
            bad["session"]["native_world"] = variant_hex(changed)
            with self.subTest(field=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_source_world_rarity_and_currency_preserve_native_vector_kinds(self):
        valid = state()
        world = native_world()
        world.update(next_reference=19, pending_currency_ref=18,
                     rarity_thresholds=[VariantSequence(6, [0, 3]), VariantSequence(6, [8, 0])],
                     currency=[{"reference": 18, "position": VariantSequence(10, [-54, 107, 0]),
                                "consumed": False, "quantity": 2, "support_layer": 1, "support_ref": 77}])
        valid["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(valid), "")
        for thresholds in ([VariantSequence(6, [0, 3]), VariantSequence(6, [0, 4])],
                           [VariantSequence(6, [8, 0]), VariantSequence(6, [0, 3])],
                           [VariantSequence(6, [0, -1])], [VariantSequence(5, [0, 3])],
                           [VariantSequence(30, [0, 3])]):
            changed = copy.deepcopy(world)
            changed["rarity_thresholds"] = thresholds
            bad = copy.deepcopy(valid)
            bad["session"]["native_world"] = variant_hex(changed)
            self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for field, value in (("position", VariantSequence(30, [-54, 107, 0])),
                             ("consumed", True), ("reference", 19)):
            changed = copy.deepcopy(world)
            changed["currency"][0][field] = value
            bad = copy.deepcopy(valid)
            bad["session"]["native_world"] = variant_hex(changed)
            self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_source_variant_semantics_do_not_replace_exact_saved_bytes(self):
        left, right = state(), state()
        world = native_world()
        world["context"] = dict(reversed(list(world["context"].items())))
        right["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(left), "")
        self.assertEqual(gate.validate_state(right), "")
        self.assertTrue(gate.compare_state(left, right))

    def test_source_group_vectors_use_original_ordered_actor_references(self):
        valid = state_with_authored_groups()
        self.assertEqual(gate.validate_state(valid), "")
        for groups in (None, [], {}, {10: []}, {10: [18, 17]}, {10: [17, 17]},
                       {10: [2, 3]}, {10: [13, 18]}, {10: [17, 19]},
                       {10: [17.0, 18]}, {0: [17, 18]}, {2**32: [17, 18]},
                       {"10": [17, 18]}, {10: [17, 18], 11: [17]}, {10: [17] * 1001}):
            world = native_world()
            world["next_reference"] = 19
            world["context"]["cell_entry_serial"] = 2
            if groups is None:
                del world["context"]["groups29968"]
            else:
                world["context"]["groups29968"] = groups
            bad = copy.deepcopy(valid)
            bad["session"]["native_world"] = variant_hex(world)
            with self.subTest(groups=groups):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad = state_with_dialogue()
        runtime = born_runtime()
        runtime["group"] = 10
        bad["session"]["actors"][1]["native_source"] = born_source()
        bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
        world = native_world()
        world["next_reference"] = 18
        world["context"].update(cell_entry_serial=1, groups29968={10: [17]})
        bad["session"]["native_world"] = variant_hex(world)
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_source_authored_groups_join_last_tag17_and_unique_cast_declarations(self):
        valid = state_with_authored_groups()
        self.assertEqual(gate.validate_state(valid), "")
        for field, value in (("group", 0), ("group", True), ("source_offset", 43),
                             ("creation_tags", [[17, 10]]), ("handle", "authored:foreign")):
            bad = copy.deepcopy(valid)
            runtime = authored_runtime()
            runtime[field] = value
            bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
            with self.subTest(runtime=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for tags, group in (([[17, 8], [17, 10]], 8), ([[17, True]], 10),
                            ([[17, 2**32]], 10), ([[17, 10, 1]], 10), ([], 10)):
            bad = copy.deepcopy(valid)
            bad["session"]["cast"][0]["creation"] = variant_hex(
                {"group": group, "source_offset": 41, "tags": tags})
            runtime = authored_runtime()
            runtime["creation_tags"] = tags
            bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
            with self.subTest(tags=tags, group=group):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad = copy.deepcopy(valid)
        bad["session"]["cast"][2]["creation"] = variant_hex(
            {"group": 10, "source_offset": 41, "tags": [[17, 8], [31, 9], [17, 10]]})
        bad["session"]["actors"][2]["native_source"]["runtime"] = variant_hex(
            authored_runtime(18, 2, 41, "authored:third"))
        self.assertEqual(gate.validate_state(bad), "",
                         "NON_UNIQUE reentry repeats provenance with distinct native birth identities")
        bad["session"]["cast"][0]["bootstrap"] = True
        bad["session"]["cast"][2]["bootstrap"] = True
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad = copy.deepcopy(valid)
        bad["session"]["cast"][2]["actor_id"] = 2
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        bad = copy.deepcopy(valid)
        bad["session"]["cast"][0]["actor_id"] = 0
        self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_cast_source_binding_metadata_requires_the_current_snapshot_shape(self):
        valid = state_with_dialogue()
        self.assertEqual(gate.validate_state(valid), "")
        for field, value in (("main", -1), ("off", 2**32), ("layer", 16), ("bootstrap", 1)):
            bad = copy.deepcopy(valid)
            bad["session"]["cast"][0][field] = value
            with self.subTest(field=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for field in ("main", "off", "layer", "bootstrap"):
            bad = copy.deepcopy(valid)
            del bad["session"]["cast"][0][field]
            self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)), field)

    def test_source_group_scheduler_persists_clock_without_pinning_birth_latches(self):
        valid = state_with_authored_groups()
        for clock in (-151.25, 0, 250.5):
            changed = copy.deepcopy(valid)
            runtime = authored_runtime()
            runtime.update(primary_clock520=clock, flags500=2)
            changed["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
            self.assertEqual(gate.validate_state(changed), "")
        for field, value in (("primary_interval516", None), ("primary_interval516", 0.3),
                             ("primary_interval516", True), ("primary_clock520", None),
                             ("primary_clock520", True), ("primary_clock520", float("inf")),
                             ("state338", -1), ("state338", 65536), ("state338", 1.0)):
            bad = copy.deepcopy(valid)
            runtime = authored_runtime()
            if value is None:
                del runtime[field]
            else:
                runtime[field] = value
            bad["session"]["actors"][1]["native_source"]["runtime"] = variant_hex(runtime)
            with self.subTest(field=field, value=value):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        hero = state()
        runtime = born_runtime(1)
        runtime["class"] = 1
        runtime.update(primary_interval516=struct.unpack("<f", b"\x9a\x99\x99\x3e")[0],
                       base_attributes=VariantSequence(30, [1] * 6),
                       allocated=VariantSequence(30, [0] * 6))
        source = hero["session"]["actors"][0]["native_source"] = born_source(1)
        source["runtime"] = variant_hex(runtime)
        profile = born_profile(1)
        profile["class"] = 1
        source["profile"] = variant_hex(profile)
        world = native_world()
        world["context"]["cell_entry_serial"] = 1
        hero["session"]["native_world"] = variant_hex(world)
        self.assertEqual(gate.validate_state(hero), "")
        runtime["primary_interval516"] = 0.3
        source["runtime"] = variant_hex(runtime)
        self.assertTrue(gate.compare_state(hero, copy.deepcopy(hero)))

    def test_authored_scheduler_interval_uses_original_flag_options_not_mutable_flags500(self):
        for options, interval in (([[18], [69], [80]], 2.5),
                                  ([[19], [18]], 2.5),
                                  ([[18], [19]], 5.0),
                                  ([[18], [133]], 5.0),
                                  ([[18], [138]], 5.0)):
            valid = state_with_authored_groups()
            tags = options + [[17, 10]]
            runtime = authored_runtime()
            runtime.update(creation_tags=tags, primary_interval516=interval,
                           primary_clock520=5.0, flags500=0 if interval == 2.5 else 1)
            source = valid["session"]["actors"][1]["native_source"]
            source["runtime"] = variant_hex(runtime)
            valid["session"]["cast"][0]["creation"] = variant_hex(
                {"group": 10, "source_offset": 41, "tags": tags})
            with self.subTest(options=options, interval=interval):
                self.assertEqual(gate.validate_state(valid), "")
                runtime["primary_interval516"] = 5.0 if interval == 2.5 else 2.5
                source["runtime"] = variant_hex(runtime)
                self.assertTrue(gate.compare_state(valid, copy.deepcopy(valid)))

    def test_native_residue_controls_and_source_clock_are_required(self):
        valid = state()
        self.assertEqual(gate.validate_state(valid), "")
        for field, value in (("distance_q16", -1), ("axis_q10", [1024, 0]),
                             ("world_position", [2**31, 0]), ("mode", True),
                             ("elapsed", float("nan")),
                             ("direct_active", 1), ("local_target", [None, 0])):
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][0]["native_movement"][field] = value
            with self.subTest(field=field):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))
        for field in valid["session"]["actors"][0]["native_movement"]:
            bad = copy.deepcopy(valid)
            del bad["session"]["actors"][0]["native_movement"][field]
            self.assertTrue(gate.validate_state(bad), field)
        for field, value in (("clock", float("inf")), ("press_clock", True),
                             ("left_down", 1), ("direct_active", None)):
            bad = copy.deepcopy(valid)
            bad["input_clock"][field] = value
            self.assertTrue(gate.validate_state(bad), field)
        for field in valid["input_clock"]:
            bad = copy.deepcopy(valid)
            del bad["input_clock"][field]
            self.assertTrue(gate.validate_state(bad), field)

    def test_dual_control_lifecycle_and_native_item_bytes_refuse_corruption(self):
        valid = state()
        motion = {"model_entry": 1, "weapon_mode": 0, "mode": 2, "game_speed": 1.0,
                  "multiplier": 1.0, "active": 1, "queued": 40,
                  "elapsed": 0.031, "active_time": 0.125, "queued_time": 0.031,
                  "active_rate": 1.0, "queued_rate": 1.13,
                  "blend_duration": 0.125, "blend_left": 0.094,
                  "active_evaluated": 0.125, "queued_evaluated": 0.01,
                  "generation": 2, "sample_active": 1, "sample_queued": 40,
                  "sample_generation": 2, "sample_active_time": 0.125,
                  "sample_queued_time": 0.01, "sample_weight": 0.248,
                  "active_start": -0.094, "queued_start": 0.0,
                  "active_repetitions": 10000, "queued_repetitions": 10000,
                  "active_identity": 1, "queued_identity": 2, "control_serial": 2,
                  "native_death_type": 0,
                  "request_motion": 0, "request_repetitions": 0, "request_identity": 0,
                  "request_argument": 0.0, "request_delay": 0.0}
        integer_fields = {"model_entry", "weapon_mode", "mode", "active", "queued",
                          "generation", "sample_active", "sample_queued", "sample_generation",
                          "active_repetitions", "queued_repetitions", "active_identity",
                          "queued_identity", "control_serial", "request_motion",
                          "request_repetitions", "request_identity", "native_death_type"}
        motion = {key: value if key in integer_fields else struct.pack("<d", value).hex()
                  for key, value in motion.items()}
        valid["session"]["actors"][0]["native_motion"] = motion
        item = {"instance_id": 1, "definition_id": 7, "location": 2,
                "owner_id": 1, "cell_x": 0, "cell_y": 0, "slot": 2,
                "source_ref": 13, "source_type": 7, "source_flags": 0,
                "source_relation": 0, "native_inline": "00" * 130,
                "native_modifiers": ["01" * 130], "native_state": variant_hex({})}
        valid["session"]["items"] = [item]
        valid["session"]["next_item_id"] = 2
        self.assertEqual(gate.validate_state(valid), "")
        motion["weapon_mode"] = 13
        self.assertEqual(gate.validate_state(valid), "")
        for field, value in (("queued", 0), ("blend_left", struct.pack("<d", 0.2).hex()),
                             ("active_rate", struct.pack("<d", 0.0).hex()), ("game_speed", None),
                             ("weapon_mode", 14), ("queued_identity", 3),
                             ("active_repetitions", 0), ("request_identity", 1)):
            bad = copy.deepcopy(valid)
            bad["session"]["actors"][0]["native_motion"][field] = value
            self.assertTrue(gate.validate_state(bad), field)
        for field, value in (("native_inline", ""), ("native_modifiers", ["00"]),
                             ("source_type", 8), ("owner_id", 999),
                             ("slot", 19), ("source_flags", True)):
            bad = copy.deepcopy(valid)
            bad["session"]["items"][0][field] = value
            self.assertTrue(gate.validate_state(bad), field)
        changed = copy.deepcopy(valid)
        changed["session"]["actors"][0]["native_movement"]["distance_q16"] += 1
        self.assertTrue(gate.compare_state(valid, changed),
                        "fractional state must participate in determinism")

    def test_saved_simulation_and_progression_are_not_optional_defaults(self):
        for field, value in (("next_item_id", 0), ("hero_base_attributes", [1] * 5),
                             ("hero_attribute_points", [256] * 6),
                             ("hero_skills", [{"id": 0, "level": 1}]),
                             ("sim", {})):
            bad = state()
            bad["session"][field] = value
            self.assertTrue(gate.validate_state(bad), field)
        bad = state()
        bad["session"]["sim"]["pending_goal_actor_id"] = 1
        self.assertTrue(gate.validate_state(bad))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.scenario = {"name": "authored", "route": "test-route",
                         "class": "authored-class", "campaign": "",
                         "steps": [], "shots_ms": [0], "checkpoints": {}}
        self.identity = {"engine_root": str(self.root / "engine"),
                         "install_root": str(self.root / "install"),
                         "profile": state()["session"]["content_identity"],
                         "class": "authored-class", "campaign": "",
                         "template": "authored.ptx"}
        self.started = time.time_ns()

    def tearDown(self):
        self.tmp.cleanup()

    def write_run(self):
        image = self.root / "port-0.png"
        Image.new("RGB", (1024, 768), "black").save(image)
        envelope = {"schema": 2, "run_id": "fresh-run",
                    "identity": self.identity, "scenario": "authored",
                    "route": "test-route", "steps": [], "shots_ms": [0],
                    "freeze_anim": None, "complete": True,
                    "captures": [{"shot_ms": 0, "at_ms": 17, "frame": 1,
                                  "completed_steps": 0, "image": "port-0.png",
                                  "state": state()}]}
        self.sidecar = self.root / "authored.json"
        self.sidecar.write_text(json.dumps(envelope))
        return envelope

    def read_run(self):
        return gate.read_run(self.sidecar, self.scenario, self.identity,
                             "fresh-run", self.started)

    def test_unknown_and_empty_selection_refuse_before_launch(self):
        for scenarios, wanted in [([], None), ([self.scenario], "missing"),
                                  ([self.scenario], "")]:
            with self.subTest(scenarios=scenarios, wanted=wanted):
                with self.assertRaises(ValueError):
                    gate.select_scenarios({"scenarios": scenarios}, wanted)
        runner = Path(gate.__file__)
        for args in (["--scenario", "missing"], ["--scenario", ""], ["--check"]):
            result = subprocess.run([sys.executable, str(runner),
                                     "--install", str(self.root),
                                     "--output-root", str(self.root / "outputs"),
                                     *args], capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn("\tPASS\t", result.stdout)
            self.assertFalse((self.root / "outputs").exists())

    def test_two_invalid_states_never_compare_equal(self):
        for invalid in ({}, None, {"sim_tick": -1},
                        dict(state(), player_cell=[float("nan"), 1]),
                        dict(state(), anim_clip_time=None),
                        dict(state(), scene_ready=False),
                        dict(state(), session={})): 
            with self.subTest(invalid=invalid):
                self.assertTrue(gate.compare_state(invalid, copy.deepcopy(invalid)))

    def test_missing_required_state_field_refuses(self):
        for key in state():
            bad = state()
            del bad[key]
            with self.subTest(key=key):
                self.assertTrue(gate.compare_state(bad, bad))

    def test_required_output_missing_stale_wrong_size_and_corrupt_refuse(self):
        self.write_run()
        self.assertEqual(len(self.read_run()["captures"]), 1)
        image = self.root / "port-0.png"
        image.unlink()
        with self.assertRaises(ValueError):
            self.read_run()
        Image.new("RGB", (1024, 768), "black").save(image)
        old = self.started - 10_000_000_000
        os.utime(image, ns=(old, old))
        with self.assertRaises(ValueError):
            self.read_run()
        Image.new("RGB", (32, 32), "black").save(image)
        with self.assertRaises(ValueError):
            self.read_run()
        image.write_bytes(b"not a PNG")
        with self.assertRaises(ValueError):
            self.read_run()
        self.sidecar.unlink()
        with self.assertRaises(ValueError):
            self.read_run()

    def test_wrong_run_input_capture_identity_and_incomplete_refuse(self):
        original = self.write_run()
        mutations = [("run_id", "old-run"), ("scenario", "other"),
                     ("route", "other"), ("complete", False),
                     ("shots_ms", [1]), ("steps", [{"ms": 0, "verb": "click", "args": ["1", "1"]}]),
                     ("shots_ms", [False]),
                     ("identity", dict(self.identity, **{"class": "other"})),
                     ("captures", []),
                     ("captures", [dict(original["captures"][0], image="port-1.png")]),
                     ("captures", [dict(original["captures"][0], at_ms=-1)]),
                     ("captures", [dict(original["captures"][0], shot_ms=False)]),
                     ("captures", [dict(original["captures"][0], completed_steps=1)])]
        for key, value in mutations:
            bad = copy.deepcopy(original)
            bad[key] = value
            self.sidecar.write_text(json.dumps(bad))
            with self.subTest(key=key, value=value):
                with self.assertRaises(ValueError):
                    self.read_run()

    def test_after_input_expectation_rejects_inherited_opening_state(self):
        opening = state()
        arrived = state()
        arrived.update(sim_tick=90, player_cell=[11.5, 20.5],
                       click_goal=[11, 20], click_goal_count=1)
        arrived["session"]["tick"] = 90
        arrived["session"]["sim"]["tick"] = 90
        actor = arrived["session"]["actors"][0]
        actor.update(cell_x=11.5, ticks=90)
        actor["native_movement"]["world_position"] = [round(11.5 / 0.018633900210261345),
                                                      round(20.5 / 0.018633900210261345)]
        expectation = {"arrive": True, "expect_anim": "IDLE",
                       "expect": {"player_cell": [11.5, 20.5]}}
        self.assertEqual(gate.validate_expectations(arrived, expectation, opening["player_cell"]), "")
        self.assertTrue(gate.validate_expectations(opening, expectation, opening["player_cell"]))
        self.assertTrue(gate.validate_expectations(arrived, expectation))
        self.assertTrue(gate.validate_expectations(arrived, expectation, arrived["player_cell"]))
        unfinished = copy.deepcopy(arrived)
        unfinished["path_goal_active"] = True
        self.assertTrue(gate.validate_expectations(unfinished, expectation, opening["player_cell"]))
        wrong_cell = copy.deepcopy(arrived)
        wrong_cell["player_cell"] = [10.5, 20.5]
        self.assertTrue(gate.validate_expectations(wrong_cell, {"arrive": True}, opening["player_cell"]))

    def test_animation_and_single_pixel_mismatch_are_strict(self):
        a = state()
        b = state()
        b["anim_clip_time"] += 0.001
        self.assertTrue(gate.compare_state(a, b))
        left, right = self.root / "left.png", self.root / "right.png"
        Image.new("RGB", (1024, 768), "black").save(left)
        image = Image.new("RGB", (1024, 768), "black")
        image.putpixel((0, 0), (1, 0, 0))
        image.save(right)
        equal, _, changed = gate.pixel_paths_equal(left, right)
        self.assertFalse(equal)
        self.assertEqual(changed, 1)

    def test_alpha_and_multi_channel_changes_count_each_pixel_once(self):
        left, right = self.root / "left.png", self.root / "right.png"
        Image.new("RGB", (1024, 768), "black").save(left)
        for pixel in ((1, 2, 3, 254), (0, 0, 0, 254)):
            image = Image.new("RGBA", (1024, 768), (0, 0, 0, 255))
            image.putpixel((1023, 767), pixel)
            image.save(right)
            with self.subTest(pixel=pixel):
                equal, _, changed = gate.pixel_paths_equal(left, right)
                self.assertFalse(equal)
                self.assertEqual(changed, 1)

    def test_actor_and_profile_identity_must_match_live_session(self):
        self.write_run()
        for field, value in (("player_id", 2), ("player_hp", 9),
                             ("player_cell", [99.5, 99.5])):
            bad = state()
            bad[field] = value
            self.assertTrue(gate.compare_state(bad, bad))
        envelope = self.write_run()
        envelope["captures"][0]["state"]["session"]["content_identity"]["sha256"] = "b" * 64
        self.sidecar.write_text(json.dumps(envelope))
        with self.assertRaises(ValueError):
            self.read_run()

    def test_sector_lifecycle_rejects_forged_current_or_visit_history(self):
        valid = state()
        valid["session"]["sector_lifecycle"] = {
            "current": [50, 39], "visited": [[50, 38], [50, 39]]}
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for lifecycle in (None, {}, {"current": None, "visited": [[50, 39]]},
                          {"current": [51, 39], "visited": [[50, 39]]},
                          {"current": [50, 39], "visited": [[50, 39], [50, 39]]},
                          {"current": [50, 39], "visited": [[50, 39], [50, 38]]},
                          {"current": [True, 39], "visited": [[True, 39]]},
                          {"current": [50.5, 39], "visited": [[50.5, 39]]},
                          {"current": [100, 39], "visited": [[100, 39]]},
                          {"current": [50, -1], "visited": [[50, -1]]}):
            bad = copy.deepcopy(valid)
            bad["session"]["sector_lifecycle"] = lifecycle
            with self.subTest(lifecycle=lifecycle):
                self.assertTrue(gate.compare_state(bad, bad))

    def test_script_trigger_snapshot_preserves_definition_and_cell_identity(self):
        valid = state()
        session = valid["session"]
        session["trigger_states"] = [0, 3]
        session["script_triggers"] = {
            "records": [{"self": 2, "flags": 0x81, "ref": 0, "state": 1, "prerequisite": 0}],
            "names": {"authored-door": 2},
            "patches": [[10, 20, 0, 2], [11, 20, 2, 2]]}
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for mutation in ("missing", "alias_layer", "foreign_id", "bool_id", "duplicate_cell",
                         "wrong_base", "oversized_state", "old_schema"):
            bad = copy.deepcopy(valid)
            source = bad["session"]["script_triggers"]
            if mutation == "missing":
                del bad["session"]["script_triggers"]
            elif mutation == "alias_layer":
                source["patches"][0][2] = 1
            elif mutation == "foreign_id":
                source["names"]["authored-door"] = 3
            elif mutation == "bool_id":
                source["patches"][0][3] = True
            elif mutation == "duplicate_cell":
                source["patches"].append(source["patches"][0][:])
            elif mutation == "wrong_base":
                source["records"][0]["self"] = 1
            elif mutation == "oversized_state":
                source["records"][0]["state"] = 65536
            else:
                bad["session"]["schema"] = 9
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, bad))

    def test_deer_continuation_keeps_registry_identity_and_animal_type_bounds(self):
        valid = state()
        valid.update(next_actor_id=3, actor_count=2)
        session = valid["session"]
        session["next_actor_id"] = 3
        session["actors"].append(dict(session["actors"][0], id=2, record_id=530,
                                      native_type=530, flags=0, cell_x=3457.5, cell_y=2577.5))
        source = session["ambient_source"]
        source["actors"] = [{
            "actor_id": 2, "type": 530, "level": 1, "facing_degrees": 90,
            "membership": 0, "alert": 100, "source_flags": 0,
            "source_class": 6, "script_word": 0x8000, "flags500": 0x40,
            "personal_flags512": 0x20, "state252": 0, "state336": 0, "life1232": 8}]
        source["sectors"] = [{
            "sector": [54, 40], "region": 1, "environment_timestamp_ms": 1000,
            "timestamp_ms": 1000, "retained": [2],
            "spawn_count_percent": 50, "spawn_level_low": 1, "spawn_level_high": 4}]
        self.assertEqual(gate.compare_state(valid, json.loads(json.dumps(valid))), "")
        for mutation in ("hero_class", "zero_type", "oversized_type", "foreign_definition"):
            bad = copy.deepcopy(valid)
            row = bad["session"]["ambient_source"]["actors"][0]
            if mutation == "hero_class":
                row["source_class"] = 1
            elif mutation == "foreign_definition":
                row["type"] = 531
            else:
                row["type"] = 0 if mutation == "zero_type" else 65536
                bad["session"]["actors"][1]["native_type"] = row["type"]
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, bad))

    def test_ambient_snapshot_rejects_foreign_or_duplicated_retained_bodies(self):
        valid = state()
        valid.update(next_actor_id=3, actor_count=2)
        session = valid["session"]
        session["next_actor_id"] = 3
        session["actors"].append(dict(session["actors"][0], id=2, record_id=516,
                                      native_type=516, flags=0, cell_x=3236.5, cell_y=2570.5))
        session["ambient_source"]["actors"] = [{
            "actor_id": 2, "type": 516, "level": 1, "facing_degrees": 360,
            "membership": 0, "alert": 100, "source_flags": 0x1000040,
            "source_class": 6, "script_word": 0x8000,
            "flags500": 0x1000040, "personal_flags512": 0,
            "state252": 0, "state336": 0, "life1232": 8}]
        session["ambient_source"]["sectors"] = [{
            "sector": [50, 40], "region": 1, "environment_timestamp_ms": 1000,
            "timestamp_ms": 1000, "retained": [2],
            "spawn_count_percent": 50, "spawn_level_low": 1, "spawn_level_high": 4}]
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for mutation in ("missing", "foreign_id", "duplicate_id", "wrong_type",
                         "future_tick", "zero_rng", "bool_clock", "duplicate_sector",
                         "bool_spawn_band", "oversized_spawn_percent",
                         "wrong_sector_owner", "multiple_sector_owners"):
            bad = copy.deepcopy(valid)
            source = bad["session"]["ambient_source"]
            if mutation == "missing":
                del bad["session"]["ambient_source"]
            elif mutation == "foreign_id":
                source["sectors"][0]["retained"] = [3]
            elif mutation == "duplicate_id":
                source["sectors"][0]["retained"] = [2, 2]
            elif mutation == "wrong_type":
                source["actors"][0]["type"] = 592
            elif mutation == "future_tick":
                source["last_tick"] = 13
            elif mutation == "zero_rng":
                source["rng_state"] = 0
            elif mutation == "bool_clock":
                source["clock_ms"] = True
            elif mutation == "bool_spawn_band":
                source["sectors"][0]["spawn_level_high"] = True
            elif mutation == "oversized_spawn_percent":
                source["sectors"][0]["spawn_count_percent"] = 65536
            elif mutation == "wrong_sector_owner":
                source["sectors"][0]["sector"] = [51, 40]
            elif mutation == "multiple_sector_owners":
                extra = copy.deepcopy(source["sectors"][0])
                extra["sector"] = [51, 40]
                source["sectors"].append(extra)
            else:
                source["sectors"].append(copy.deepcopy(source["sectors"][0]))
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, bad))

    def test_pending_presentation_effects_preserve_recovered_event_semantics(self):
        valid = state_with_dialogue()
        effects = [{"kind": "InfoPlayer", "mode": 100, "movie_mode": 3},
                   {"kind": "InfoPlayer", "mode": 7, "event": 19, "subtype": 4, "value": 0, "parameter": 0},
                   {"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": 1},
                   {"kind": "InfoPlayer", "mode": 1, "resource_key": "res:AuthoredHeadline",
                    "audio_event": 9, "audio_subtype": 201, "audio_value": 1,
                    "event": 11, "action": 16, "font": 3, "color": 0},
                   {"kind": "InfoPlayer", "mode": 0, "resource_key": "res:AuthoredKillHeadline",
                    "audio_event": 9, "audio_subtype": 200, "audio_value": 1,
                    "event": 11, "action": 16, "font": 3, "color": 0}]
        valid["session"]["dialogue"]["source_state"]["effects"] = effects
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for effect in ({"kind": "InfoPlayer", "mode": 100, "movie_mode": 1},
                       {"kind": "ActorTaskMode", "event": 19, "subtype": 3, "value": True},
                       {"kind": "InfoPlayer", "mode": 7, "event": 19, "subtype": 4, "value": 1, "parameter": 0},
                       {"kind": "InfoPlayer", "mode": 1, "resource_key": "res:AuthoredHeadline",
                        "group": 9, "item": 201, "event": 11, "action": 16, "subtype": 3},
                       {"kind": "InfoPlayer", "mode": 0, "resource_key": "res:AuthoredKillHeadline",
                        "audio_event": 9, "audio_subtype": 201, "audio_value": 1,
                        "event": 11, "action": 16, "font": 3, "color": 0},
                       {"kind": "InfoPlayer", "mode": 1, "resource_key": "res:AuthoredHeadline",
                        "audio_event": 9, "audio_subtype": 200, "audio_value": 1,
                        "event": 11, "action": 16, "font": 3, "color": 0},
                       {"kind": "Invented", "caption": "not source data"}):
            bad = copy.deepcopy(valid)
            bad["session"]["dialogue"]["source_state"]["effects"] = [effect]
            with self.subTest(effect=effect):
                self.assertTrue(gate.compare_state(bad, bad))
        consumed = copy.deepcopy(valid)
        consumed["session"]["dialogue"]["source_state"]["effects"] = []
        self.assertTrue(gate.compare_state(valid, consumed))

    def test_source_command_lifetime_requires_real_owners_and_retained_fifo(self):
        valid = state_with_dialogue()
        lifetime = valid["session"]["script_lifetime"]
        lifetime["talk"] = {"hero_id": 1, "target_id": 2, "hero_body": 7,
                            "target_body": 42, "equipment": [0, 0, 0, 0],
                            "primary": 1, "secondary": "moving",
                            "endpoint": [800, 1100], "layer": 1, "radius": 130}
        source = valid["session"]["dialogue"]["source_state"]
        source["commands"] = [{"handle": "AUTHORED:NPC", "kind": 1, "cell": [13, 20],
                               "layer": 1, "started": True, "attempts": 1, "origin": [500, 1000, 1]},
                              {"handle": "AUTHORED:NPC", "kind": 9, "cell": [13, 21], "layer": 0},
                              {"handle": "AUTHORED:NPC", "kind": 1, "cell": [13, 22],
                               "layer": 1, "started": False, "attempts": 0, "origin": None}]
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        for mutation in ("absent", "foreign_talk", "wrong_body", "inactive_residue",
                         "foreign_task", "unknown_task", "missing_phase", "foreign_request"):
            bad = copy.deepcopy(valid)
            lifetime = bad["session"]["script_lifetime"]
            commands = bad["session"]["dialogue"]["source_state"]["commands"]
            if mutation == "absent":
                del bad["session"]["script_lifetime"]
            elif mutation == "foreign_talk":
                lifetime["talk"]["target_id"] = 99
            elif mutation == "wrong_body":
                lifetime["talk"]["hero_body"] = True
            elif mutation == "inactive_residue":
                lifetime["talk"]["target_id"] = 0
            elif mutation == "foreign_task":
                commands[0]["handle"] = "absent"
            elif mutation == "unknown_task":
                commands[1]["kind"] = 99
            elif mutation == "missing_phase":
                del commands[0]["started"]
            else:
                lifetime["requests"] = [{"definition": "Authored", "owner_id": 99, "handle": ""}]
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, bad))
        reordered = copy.deepcopy(valid)
        reordered["session"]["dialogue"]["source_state"]["commands"].reverse()
        self.assertTrue(gate.compare_state(valid, reordered))

    def test_native_rate_cache_survives_physical_mode_fallback(self):
        cached = state()
        movement = cached["session"]["actors"][0]["native_movement"]
        movement["mode"] = 1
        self.assertEqual(gate.validate_state(cached), "")
        recomputed = copy.deepcopy(cached)
        recomputed["session"]["actors"][0]["native_movement"]["rate"] = 10
        self.assertTrue(gate.compare_state(cached, recomputed))
        for rate in (-1, 32768, True):
            bad = copy.deepcopy(cached)
            bad["session"]["actors"][0]["native_movement"]["rate"] = rate
            with self.subTest(rate=rate):
                self.assertTrue(gate.validate_state(bad))

    def test_simulation_elapsed_clock_retains_exact_bits_and_refuses_decimal_state(self):
        valid = state()
        valid["session"]["sim"]["last_elapsed"] = struct.pack("<d", 1 / 60).hex()
        self.assertEqual(gate.validate_state(valid), "")
        changed = copy.deepcopy(valid)
        changed["session"]["sim"]["last_elapsed"] = struct.pack("<d", math.nextafter(1 / 60, math.inf)).hex()
        self.assertTrue(gate.compare_state(valid, changed))
        for value in (1 / 60, "", "0" * 15, "g" * 16,
                      struct.pack("<d", math.nan).hex(), struct.pack("<d", -0.1).hex()):
            bad = copy.deepcopy(valid)
            bad["session"]["sim"]["last_elapsed"] = value
            with self.subTest(value=value):
                self.assertTrue(gate.validate_state(bad))

    def test_pending_point_destination_must_belong_to_its_route_cell(self):
        valid = state()
        sim = valid["session"]["sim"]
        sim.update(focus_actor_id=1, pending_goal_actor_id=1, pending_goal=[3253, 2489],
                   point_destination_raw=[174607, 133591])
        self.assertEqual(gate.validate_state(valid), "")
        for raw in (None, [174661, 133591], [174607.5, 133591]):
            with self.subTest(raw=raw):
                sim["point_destination_raw"] = raw
                self.assertIn("point destination", gate.validate_state(valid))

    def test_talk_approach_preserves_raw_endpoint_and_support_on_restore(self):
        valid = state_with_dialogue()
        valid["session"]["script_lifetime"]["talk"] = {
            "hero_id": 1, "target_id": 2, "hero_body": 7, "target_body": 42,
            "equipment": [0, 0, 0, 0], "primary": 1, "secondary": "move_failed",
            "endpoint": [117, 37], "layer": 1, "radius": 130}
        self.assertEqual(gate.validate_state(valid), "")
        for change in ({"endpoint": None}, {"endpoint": [117, True]},
                       {"endpoint": [117.5, 37]}, {"endpoint": [117, 37, 1]},
                       {"endpoint": [2147483648, 37]}, {"layer": -1},
                       {"radius": 0}, {"secondary": "idle"}, {"secondary": "cancelled"}):
            bad = copy.deepcopy(valid)
            bad["session"]["script_lifetime"]["talk"].update(change)
            with self.subTest(change=change):
                self.assertTrue(gate.validate_state(bad))
        moved_endpoint = copy.deepcopy(valid)
        moved_endpoint["session"]["script_lifetime"]["talk"]["endpoint"] = [118, 37]
        self.assertTrue(gate.compare_state(valid, moved_endpoint))

    def test_talk_handoff_requires_fifo_or_live_npc_presentation(self):
        queued = state_with_dialogue()
        lifetime = queued["session"]["script_lifetime"]
        lifetime["talk"] = {
            "hero_id": 1, "target_id": 2, "hero_body": 7, "target_body": 42,
            "equipment": [0, 0, 0, 0], "primary": 2, "secondary": "talk_queued",
            "endpoint": None, "layer": -1, "radius": 130}
        lifetime["requests"] = [{"definition": "Authored", "owner_id": 2, "handle": "AUTHORED:NPC"}]
        self.assertEqual(gate.validate_state(queued), "")
        missing_owner = copy.deepcopy(queued)
        missing_owner["session"]["script_lifetime"]["requests"] = []
        self.assertTrue(gate.validate_state(missing_owner))
        live = state_with_presentation()
        live["session"]["script_lifetime"]["talk"] = dict(lifetime["talk"], secondary="talking")
        self.assertEqual(gate.validate_state(live), "")
        consumed = copy.deepcopy(live)
        consumed["session"]["dialogue"]["presentation"] = {}
        self.assertTrue(gate.validate_state(consumed))
        consumed["session"]["script_lifetime"]["talk"].update(primary=3, secondary="talk_completed")
        self.assertEqual(gate.validate_state(consumed), "")

    def test_session_mirrors_reject_boolean_actor_quest_masks_and_ids(self):
        for field, value in (("player_id", True), ("quest_states", {"authored": True}),
                             ("quest_entered", [True])):
            valid = state()
            valid.update(quest_states={"authored": 1}, quest_entered=[1])
            valid["session"].update(quest_states={"authored": 1}, quest_entered=[1])
            bad = copy.deepcopy(valid)
            bad["session"][field] = value
            with self.subTest(field=field):
                self.assertTrue(gate.compare_state(valid, bad))
                self.assertTrue(gate.compare_state(bad, bad))
                envelope = self.write_run()
                envelope["captures"][0]["state"] = bad
                self.sidecar.write_text(json.dumps(envelope))
                with self.assertRaises(ValueError):
                    self.read_run()

    def test_reader_refuses_old_sessions_and_absent_presentation(self):
        valid = state_with_dialogue()
        envelope = self.write_run()
        envelope["captures"][0]["state"] = valid
        self.sidecar.write_text(json.dumps(envelope))
        self.assertEqual(len(self.read_run()["captures"]), 1)
        for mutation in ("old_schema", "missing", "null", "array"):
            bad = copy.deepcopy(valid)
            if mutation == "old_schema":
                bad["session"]["schema"] = 8
            elif mutation == "missing":
                del bad["session"]["dialogue"]["presentation"]
            else:
                bad["session"]["dialogue"]["presentation"] = None if mutation == "null" else []
            envelope["captures"][0]["state"] = bad
            self.sidecar.write_text(json.dumps(envelope))
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.validate_state(bad))
                with self.assertRaises(ValueError):
                    self.read_run()

    def test_presentation_reader_accepts_live_npc_and_hero_resource_identities(self):
        valid = state_with_presentation()
        for handle, owner, texts, choices in (
                ("authored:npc", 2, ["AUTHORED_HELP"], []),
                ("AuThOrEd:NpC", 2.0, [], [{"key": "AUTHORED_ACK", "procedure": "Acknowledge"}]),
                ("", 1, ["AUTHORED_HELP"], []),
                ("", 1, [], [{"key": f"AUTHORED_CHOICE_{i}", "procedure": f"Choice{i}"}
                             for i in range(5)])):
            live = copy.deepcopy(valid)
            live["session"]["dialogue"]["presentation"].update(
                handle=handle, owner_id=owner, texts=texts, choices=choices)
            envelope = self.write_run()
            envelope["captures"][0]["state"] = live
            self.sidecar.write_text(json.dumps(envelope))
            with self.subTest(handle=handle, owner=owner, choices=len(choices)):
                self.assertEqual(gate.validate_state(live), "")
                self.assertEqual(len(self.read_run()["captures"]), 1)

    def test_presentation_rejects_malformed_resource_and_callback_state(self):
        valid = state_with_presentation()
        changes = [
            {"definition": ""}, {"definition": "Absent"}, {"definition": 1},
            {"handle": None}, {"texts": None}, {"texts": "AUTHORED_HELP"},
            {"texts": [""]}, {"texts": [True]}, {"texts": [{}]},
            {"choices": None}, {"choices": {}}, {"choices": [None]},
            {"choices": [{"key": "AUTHORED_ACK"}]},
            {"choices": [{"procedure": "Acknowledge"}]},
            {"choices": [{"key": "", "procedure": "Acknowledge"}]},
            {"choices": [{"key": "AUTHORED_ACK", "procedure": ""}]},
            {"choices": [{"key": 1, "procedure": "Acknowledge"}]},
            {"choices": [{"key": "AUTHORED_ACK", "procedure": True}]},
            {"choices": [{"key": "AUTHORED_ACK", "procedure": "Acknowledge", "revision": 4}]},
            {"choices": [{"key": "AUTHORED_ACK", "procedure": "Acknowledge"}] * 6},
            {"texts": [], "choices": []},
            {"plaintext": "Paused help"}, {"revision": 4}, {"rectangle": [0, 0, 10, 10]},
        ]
        for change in changes:
            bad = copy.deepcopy(valid)
            bad["session"]["dialogue"]["presentation"].update(change)
            with self.subTest(change=change):
                self.assertTrue(gate.validate_state(bad))
        for field in valid["session"]["dialogue"]["presentation"]:
            bad = copy.deepcopy(valid)
            del bad["session"]["dialogue"]["presentation"][field]
            with self.subTest(missing=field):
                self.assertTrue(gate.validate_state(bad))
        sentinel = copy.deepcopy(valid)
        sentinel["session"]["dialogue"]["definitions"][0]["name"] = "Sentinel"
        sentinel["session"]["dialogue"]["presentation"]["definition"] = "Sentinel"
        self.assertTrue(gate.validate_state(sentinel))

    def test_presentation_requires_exact_live_owner_not_foreign_or_deleted_binding(self):
        valid = state_with_presentation()
        for owner in (True, False, 0, -1, 2.5, "2", None, 99, 2**53):
            bad = copy.deepcopy(valid)
            bad["session"]["dialogue"]["presentation"]["owner_id"] = owner
            with self.subTest(owner=owner):
                self.assertTrue(gate.validate_state(bad))
        for handle in ("", "absent", "authored:other"):
            bad = copy.deepcopy(valid)
            bad["session"]["dialogue"]["presentation"]["handle"] = handle
            with self.subTest(handle=handle):
                self.assertTrue(gate.validate_state(bad))
        deleted = copy.deepcopy(valid)
        deleted["session"]["dialogue"]["presentation"].update(handle="authored:other", owner_id=1)
        deleted["session"]["dialogue"]["cast_bindings"]["authored:other"]["deleted"] = True
        deleted["session"]["cast"][1]["deleted"] = True
        self.assertTrue(gate.validate_state(deleted))

    def test_comparison_retains_presentation_identity_callbacks_and_order(self):
        valid = state_with_presentation()
        valid["session"]["dialogue"]["definitions"].append(
            {"id": 2, "name": "AuthoredAlternate", "procedure": 0, "state": 0, "actor_id": 0})
        self.assertEqual(gate.compare_state(valid, copy.deepcopy(valid)), "")
        changes = [
            {"definition": "AuthoredAlternate"},
            {"handle": "AUTHORED:NPC"},
            {"handle": "authored:other", "owner_id": 1},
            {"handle": "", "owner_id": 1},
            {"texts": ["AUTHORED_DETAIL", "AUTHORED_HELP"]},
            {"texts": ["AUTHORED_CHANGED", "AUTHORED_DETAIL"]},
            {"texts": []},
            {"choices": [{"key": "AUTHORED_ACK", "procedure": "Changed"},
                         {"key": "AUTHORED_MORE", "procedure": "More"}]},
            {"choices": [{"key": "AUTHORED_CHANGED", "procedure": "Acknowledge"},
                         {"key": "AUTHORED_MORE", "procedure": "More"}]},
            {"choices": [{"key": "AUTHORED_MORE", "procedure": "More"},
                         {"key": "AUTHORED_ACK", "procedure": "Acknowledge"}]},
            {"choices": []},
        ]
        for change in changes:
            changed = copy.deepcopy(valid)
            changed["session"]["dialogue"]["presentation"].update(change)
            with self.subTest(change=change):
                self.assertEqual(gate.validate_state(changed), "")
                self.assertTrue(gate.compare_state(valid, changed))
                self.assertTrue(gate.compare_state(changed, valid))
        dropped = copy.deepcopy(valid)
        dropped["session"]["dialogue"]["presentation"] = {}
        self.assertEqual(gate.validate_state(dropped), "")
        self.assertTrue(gate.compare_state(valid, dropped))
        self.assertTrue(gate.compare_state(dropped, valid))

    def test_dialogue_bindings_require_live_registry_cast_and_back_references(self):
        valid = state_with_dialogue()
        envelope = self.write_run()
        envelope["captures"][0]["state"] = valid
        self.sidecar.write_text(json.dumps(envelope))
        self.assertEqual(len(self.read_run()["captures"]), 1)
        for mutation in ("missing_actor", "orphan_definition", "unknown_handle",
                         "missing_cast", "duplicate_case", "deleted_back_reference",
                         "cast_actor_disagrees", "cast_lifecycle_disagrees"):
            bad = copy.deepcopy(valid)
            dialogue = bad["session"]["dialogue"]
            bindings = dialogue["cast_bindings"]
            if mutation == "missing_actor":
                bindings["AUTHORED:NPC"]["actor_id"] = 999999
            elif mutation == "orphan_definition":
                dialogue["definitions"][1]["actor_id"] = 999999
            elif mutation == "unknown_handle":
                bindings["authored:unknown"] = bindings.pop("AUTHORED:NPC")
            elif mutation == "missing_cast":
                bad["session"]["cast"].pop()
                bad["cast_handles"].pop("authored:other")
            elif mutation == "duplicate_case":
                bindings["authored:npc"] = copy.deepcopy(bindings["AUTHORED:NPC"])
            elif mutation == "cast_actor_disagrees":
                bad["session"]["cast"][0]["actor_id"] = 1
            elif mutation == "cast_lifecycle_disagrees":
                bad["session"]["cast"][0]["deleted"] = True
            else:
                bindings["AUTHORED:NPC"]["deleted"] = True
            envelope["captures"][0]["state"] = bad
            self.sidecar.write_text(json.dumps(envelope))
            with self.subTest(mutation=mutation):
                self.assertTrue(gate.compare_state(bad, bad))
                with self.assertRaises(ValueError):
                    self.read_run()
        # Production permits a deleted binding's absent actor and multiple
        # live NPCs sharing a definition, whose back-reference names only one.
        deleted = copy.deepcopy(valid)
        deleted["session"]["dialogue"]["definitions"][1]["actor_id"] = 0
        binding = deleted["session"]["dialogue"]["cast_bindings"]["AUTHORED:NPC"]
        binding.update(actor_id=999999, deleted=True)
        deleted["session"]["cast"][0].update(actor_id=999999, deleted=True)
        envelope["captures"][0]["state"] = deleted
        self.sidecar.write_text(json.dumps(envelope))
        self.assertEqual(len(self.read_run()["captures"]), 1)

    def test_boolean_expectation_cannot_stand_in_for_numeric_state(self):
        self.assertTrue(gate.validate_expectations(state(), {"expect": {"player_flags": True}}))

    def test_nested_unset_session_data_never_equals_into_success(self):
        for key, value in (("items", [{}]), ("cast", [{}]), ("dialogue", {}),
                           ("actors", [{}]), ("hero_level", None),
                           ("content_identity", {})):
            bad = state()
            bad["session"][key] = value
            with self.subTest(key=key):
                self.assertTrue(gate.compare_state(bad, copy.deepcopy(bad)))

    def test_late_capture_and_stale_envelope_refuse(self):
        envelope = self.write_run()
        envelope["captures"][0].update(frame=60, at_ms=1000)
        self.sidecar.write_text(json.dumps(envelope))
        with self.assertRaises(ValueError):
            self.read_run()
        self.write_run()
        old = self.started - 10_000_000_000
        os.utime(self.sidecar, ns=(old, old))
        with self.assertRaises(ValueError):
            self.read_run()

    def test_run_comparison_rejects_full_frame_visual_disagreement(self):
        self.write_run()
        left = self.read_run()
        other = self.root / "repeat"
        other.mkdir()
        image = Image.new("RGB", (1024, 768), "black")
        image.putpixel((1023, 767), (0, 0, 1))
        image.save(other / "port-0.png")
        self.assertTrue(gate.compare_runs(left, copy.deepcopy(left), self.root, other))

    def test_route_reader_rejects_opening_state_reused_for_later_images(self):
        self.scenario.update(
            steps=[{"ms": 500, "verb": "click", "args": ["640", "400"]}],
            shots_ms=[0, 2500, 6000],
            checkpoints={"2500": {"require_click_goal": True},
                         "6000": {"arrive": True, "expect_anim": "IDLE"}})
        envelope = self.write_run()
        envelope["steps"] = self.scenario["steps"]
        envelope["shots_ms"] = [0, 2500, 6000]
        travel = state()
        travel.update(sim_tick=75, player_cell=[11.0, 20.5],
                      click_goal=[11, 20], click_goal_count=1,
                      path_goal_active=True, anim_clip_name="WALK",
                      anim_clip_time=0.5)
        travel["session"]["actors"][0].update(cell_x=11.0, ticks=75)
        travel["session"]["tick"] = 75
        travel["session"]["sim"]["tick"] = 75
        arrived = copy.deepcopy(travel)
        arrived.update(sim_tick=180, player_cell=[11.5, 20.5],
                       path_goal_active=False, anim_clip_name="IDLE")
        arrived["session"]["actors"][0].update(cell_x=11.5, ticks=180)
        arrived["session"]["tick"] = 180
        arrived["session"]["sim"]["tick"] = 180
        for ms, frame, live in ((2500, 150, travel), (6000, 360, arrived)):
            Image.new("RGB", (1024, 768), "black").save(self.root / f"port-{ms}.png")
            envelope["captures"].append(
                {"shot_ms": ms, "at_ms": ms, "frame": frame, "completed_steps": 1,
                 "image": f"port-{ms}.png", "state": live})
        self.sidecar.write_text(json.dumps(envelope))
        self.assertEqual(len(self.read_run()["captures"]), 3)
        for index in (1, 2):
            wrong = copy.deepcopy(envelope)
            wrong["captures"][index]["state"] = state()
            self.sidecar.write_text(json.dumps(wrong))
            with self.subTest(index=index):
                with self.assertRaises(ValueError):
                    self.read_run()


if __name__ == "__main__":
    unittest.main()
