"""Authored protocol fixtures, not retail state or reference captures.

These exercise the reader/comparator's public failure boundaries without
launching Godot. Rendered after-input ownership is also a required smoke.
"""
import copy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

from PIL import Image

import verify_scenarios as gate


def state():
    return {
        "sim_tick": 12, "player_id": 1, "player_cell": [10.5, 20.5],
        "player_facing": [1.0, 0.0], "player_hp": 8, "player_hp_max": 10,
        "player_flags": 1, "next_actor_id": 2, "actor_count": 1,
        "cast_handles": {}, "quest_states": {}, "quest_entered": [],
        "quest_lines": 0, "anim_clip_name": "IDLE", "anim_clip_time": 0.35,
        "scene_ready": True, "pending_goal": None, "path_goal_active": False,
        "click_goal": None, "click_goal_count": 0,
        "session": {
            "schema": 4, "tick": 12, "tick_hz": 30, "player_id": 1,
            "next_actor_id": 2,
            "actors": [{"id": 1, "record_id": 7, "cell_x": 10.5,
                        "cell_y": 20.5, "facing_x": 1.0, "facing_y": 0.0,
                        "hp": 8, "hp_max": 10, "flags": 1, "ticks": 12}],
            "quest_states": {}, "quest_entered": [], "cast": [],
            "content_identity": {"schema": 1, "policy": "whole-file-data-v1",
                                 "sha256": "a" * 64, "packages": []},
            "start_class": "authored-class", "dialogue": None, "items": [],
            "hero_level": 1, "hero_xp": 0, "hero_skill_points": 0,
            "hero_gold": 0, "hero_base_stk": 1, "hero_base_rephy": 1,
        },
    }


def state_with_dialogue():
    live = state()
    live.update(next_actor_id=3, actor_count=2,
                cast_handles={"authored:npc": 42, "authored:other": 43})
    session = live["session"]
    session["next_actor_id"] = 3
    session["actors"].append(dict(session["actors"][0], id=2, record_id=8, cell_x=12.5))
    session["cast"] = [
        {"handle": handle, "creature": creature, "name": "Authored NPC", "task": "",
         "art": "", "cell_x": 12, "cell_y": 20, "compass": False}
        for handle, creature in live["cast_handles"].items()]
    session["dialogue"] = {
        "definitions": [{"id": 0, "name": "Authored", "procedure": 0, "state": 0, "actor_id": 2}],
        "completed": [], "quest_targets": {}, "script_vars": {}, "book": [],
        "autosaves": 0, "quest_info": 0,
        "cast_bindings": {
            "AUTHORED:NPC": {"actor_id": 2, "dialogue": 0, "main": 0, "off": 0,
                             "layer": 0, "deleted": False, "bootstrap": False},
            "authored:other": {"actor_id": 1, "dialogue": 0, "main": 0, "off": 0,
                               "layer": 0, "deleted": False, "bootstrap": False}}}
    return live


class ScenarioGateTests(unittest.TestCase):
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
        actor = arrived["session"]["actors"][0]
        actor.update(cell_x=11.5, ticks=90)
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

    def test_dialogue_bindings_require_live_registry_cast_and_back_references(self):
        valid = state_with_dialogue()
        envelope = self.write_run()
        envelope["captures"][0]["state"] = valid
        self.sidecar.write_text(json.dumps(envelope))
        self.assertEqual(len(self.read_run()["captures"]), 1)
        for mutation in ("missing_actor", "orphan_definition", "unknown_handle",
                         "missing_cast", "duplicate_case", "deleted_back_reference"):
            bad = copy.deepcopy(valid)
            dialogue = bad["session"]["dialogue"]
            bindings = dialogue["cast_bindings"]
            if mutation == "missing_actor":
                bindings["AUTHORED:NPC"]["actor_id"] = 999999
            elif mutation == "orphan_definition":
                dialogue["definitions"][0]["actor_id"] = 999999
            elif mutation == "unknown_handle":
                bindings["authored:unknown"] = bindings.pop("AUTHORED:NPC")
            elif mutation == "missing_cast":
                bad["session"]["cast"].pop()
                bad["cast_handles"].pop("authored:other")
            elif mutation == "duplicate_case":
                bindings["authored:npc"] = copy.deepcopy(bindings["AUTHORED:NPC"])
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
        deleted["session"]["dialogue"]["definitions"][0]["actor_id"] = 0
        binding = deleted["session"]["dialogue"]["cast_bindings"]["AUTHORED:NPC"]
        binding.update(actor_id=999999, deleted=True)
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
        arrived = copy.deepcopy(travel)
        arrived.update(sim_tick=180, player_cell=[11.5, 20.5],
                       path_goal_active=False, anim_clip_name="IDLE")
        arrived["session"]["actors"][0].update(cell_x=11.5, ticks=180)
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
