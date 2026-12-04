"""Deterministic real-process controls; no Godot, assets or process mocks."""
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import checks_runner as runner

def private_temporary_directory():
    # Explicit ownership: tempfile's implicit system-/tmp fallback is forbidden.
    value = os.environ.get("CHECKS_TEST_TMPDIR") or os.environ.get("TMPDIR")
    if not value:
        raise RuntimeError("set CHECKS_TEST_TMPDIR or TMPDIR to an existing private scratch directory")
    root = Path(value)
    if not root.is_absolute() or not root.is_dir():
        raise RuntimeError("test scratch root must be an existing absolute private directory")
    root = root.resolve()
    if any(root == system or system in root.parents
           for system in (Path("/tmp"), Path("/var/tmp"))):
        raise RuntimeError("test scratch must not be under the system temporary directories")
    return tempfile.TemporaryDirectory(prefix="checks-runner-test-", dir=root)


class ProcessBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.temp = private_temporary_directory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def child(self, body, *, name="control_check", timeout=3, expected=(), scope=None):
        # These authored scripts exercise child lifecycle and filesystem effects,
        # not a fake engine's argument echo or a source-text assertion.
        script = self.root / (name + ".py")
        script.write_text(body)
        directory = self.root / name
        directory.mkdir()
        with contextlib.redirect_stdout(io.StringIO()):
            return runner.run_process(name, [sys.executable, str(script)],
                                      directory, timeout, expected, scope=scope)

    def test_clean_exit_keeps_complete_stdout_and_stderr(self):
        result = self.child("import sys\nprint('ordinary output')\nprint('notice', file=sys.stderr)\n")
        self.assertEqual(result["verdict"], "PASS")
        self.assertEqual(result["exit_code"], 0)
        log = Path(result["log"]).read_text()
        self.assertIn("ordinary output", log)
        self.assertIn("notice", log)
        self.assertEqual(result["diagnostics"], [])
        self.assertEqual(json.loads(Path(result["result"]).read_text())["verdict"], "PASS")

    def test_exit_zero_script_error_cannot_pass(self):
        result = self.child("print('SCRIPT ERROR: Assertion failed.')\nprint('check OK')\n")
        self.assertEqual(result["exit_code"], 0)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertEqual(result["diagnostics"][0]["classification"], "unexpected")

    def test_script_error_cannot_be_admitted_as_expected_refusal(self):
        result = self.child("print('SCRIPT ERROR: Assertion failed.')\n",
                            expected=("SCRIPT ERROR: Assertion failed.",))
        self.assertEqual(result["exit_code"], 0)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertEqual(result["diagnostics"][0]["classification"], "unexpected")

    def test_exit_zero_error_cannot_pass(self):
        result = self.child("import sys\nprint('ERROR: broken resource', file=sys.stderr)\n")
        self.assertEqual(result["verdict"], "FAIL")

    def test_nonzero_exit_cannot_pass(self):
        result = self.child("raise SystemExit(7)\n")
        self.assertEqual(result["exit_code"], 7)
        self.assertEqual(result["verdict"], "FAIL")

    def test_timeout_stops_owned_process_group_and_retains_partial_log(self):
        result = self.child("import time\nprint('before sleep', flush=True)\ntime.sleep(20)\n", timeout=1)
        self.assertTrue(result["timed_out"])
        self.assertEqual(result["verdict"], "FAIL")
        self.assertIn("before sleep", Path(result["log"]).read_text())
        self.assertLess(result["duration_seconds"], 5)

    def test_exact_expected_refusal_is_separate_from_pass(self):
        result = self.child("print('ERROR: deliberately refused authored input')\n",
                            expected=("ERROR: deliberately refused authored input",))
        self.assertEqual(result["verdict"], "EXPECTED_REFUSAL")
        self.assertEqual(result["diagnostics"][0]["classification"], "expected_refusal")

    def test_expected_refusal_does_not_mask_other_error_or_bad_exit(self):
        expected = ("ERROR: deliberately refused authored input",)
        result = self.child("print('ERROR: deliberately refused authored input')\nprint('ERROR: unrelated failure')\n",
                            expected=expected)
        self.assertEqual(result["verdict"], "FAIL")
        result = self.child("print('ERROR: deliberately refused authored input')\nraise SystemExit(9)\n",
                            name="bad_exit_check", expected=expected)
        self.assertEqual(result["verdict"], "FAIL")

    def test_missing_or_repeated_expected_diagnostic_is_a_failure(self):
        result = self.child("print('clean')\n", expected=("ERROR: required refusal",))
        self.assertEqual(result["verdict"], "FAIL")
        self.assertEqual(result["missing_expected_diagnostics"], ["ERROR: required refusal"])
        result = self.child("print('ERROR: required refusal')\nprint('ERROR: required refusal')\n",
                            name="repeated_check", expected=("ERROR: required refusal",))
        self.assertEqual(result["verdict"], "FAIL")

    def test_each_child_writes_only_to_its_fresh_owned_environment(self):
        body = """import os
from pathlib import Path
for key in ('HOME', 'TMPDIR', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_CACHE_HOME', 'XDG_STATE_HOME', 'XDG_RUNTIME_DIR', 'CHECK_OUTPUT_ROOT'):
    root = Path(os.environ[key])
    assert not (root / 'owned-write').exists(), key
    (root / 'owned-write').write_text(key)
"""
        first = self.child(body)
        second = self.child(body, name="second_check")
        for result in (first, second):
            self.assertEqual(result["verdict"], "PASS")
            for key, path in result["environment"].items():
                self.assertTrue(Path(path).is_relative_to(Path(result["directory"])))
                self.assertEqual((Path(path) / "owned-write").read_text(), key)
        self.assertNotEqual(first["environment"]["TMPDIR"], second["environment"]["TMPDIR"])

    def test_new_directory_never_reuses_stale_log_or_result(self):
        directory = self.root / "stale"
        directory.mkdir()
        (directory / "process.log").write_text("old green")
        with self.assertRaises(ValueError):
            runner.run_process("stale_check", [sys.executable, "-c", "print('new')"], directory, 1)
        self.assertFalse((directory / "result.json").exists())

    def test_missing_executable_is_visible_failure(self):
        result = runner.run_process("missing_check", [str(self.root / "absent")],
                                    self.root / "missing", 1)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertIsNone(result["exit_code"])
        self.assertIn("No such file", result["launch_error"])

    def graphical(self, child_exit, wrapper_exit, name):
        body = f"""import json, os, subprocess, sys
from pathlib import Path
child = subprocess.run([sys.executable, '-c', 'raise SystemExit({child_exit})'])
status = Path(os.environ['CHECK_OUTPUT_ROOT']) / 'child-status.json'
status.write_text(json.dumps({{'exit_code': child.returncode, 'launch_error': None}}))
raise SystemExit({wrapper_exit})
"""
        return self.child(body, name=name, scope={"mode": "graphical"})

    def test_graphical_wrapper_failure_does_not_replace_child_status(self):
        for child_exit in (0, 7):
            with self.subTest(child_exit=child_exit):
                result = self.graphical(child_exit, 1, f"cleanup_{child_exit}")
                self.assertEqual(result["exit_code"], 1)
                self.assertEqual(result.get("graphical_child_exit_code"), child_exit)
                self.assertEqual(result["verdict"], "FAIL")

    def test_graphical_child_failure_cannot_hide_behind_outer_zero(self):
        result = self.graphical(7, 0, "hidden_child_failure")
        self.assertEqual(result["exit_code"], 0)
        self.assertEqual(result["verdict"], "FAIL")
        self.assertEqual(result.get("graphical_child_exit_code"), 7)

    def test_graphical_missing_or_invalid_child_status_cannot_pass(self):
        for index, payload in enumerate((None, "{broken", '{"exit_code":false,"launch_error":null}',
                                         '{"exit_code":0.0,"launch_error":null}', "{}")):
            body = "print('outer finished')\n"
            if payload is not None:
                body += ("import os\nfrom pathlib import Path\n"
                         "(Path(os.environ['CHECK_OUTPUT_ROOT']) / 'child-status.json')"
                         f".write_text({payload!r})\n")
            with self.subTest(payload=payload):
                result = self.child(body, name=f"invalid_graphical_{index}",
                                    scope={"mode": "graphical"})
                self.assertEqual(result["exit_code"], 0)
                self.assertEqual(result["verdict"], "FAIL")
                self.assertTrue(result.get("graphical_child_status_error"))

    def test_graphical_recorder_retains_launch_failure_and_signal(self):
        recorder = Path(runner.__file__).with_name("graphical_child.py")
        cases = [
            ("launch", [str(self.root / "absent")], 127, None),
            ("signal", [sys.executable, "-c",
                        "import os, signal; os.kill(os.getpid(), signal.SIGTERM)"], 143, -15),
        ]
        for name, command, wrapper_exit, child_exit in cases:
            with self.subTest(name=name):
                environment, owned = runner.private_environment(self.root / ("recorder_" + name))
                actual = subprocess.run([sys.executable, str(recorder), *command],
                                        env=environment, capture_output=True, text=True, timeout=3)
                self.assertEqual(actual.returncode, wrapper_exit)
                status = json.loads((Path(owned["CHECK_OUTPUT_ROOT"]) / "child-status.json").read_text())
                self.assertEqual(status["exit_code"], child_exit)
                if child_exit is None:
                    self.assertIn("No such file", status["launch_error"])
                else:
                    self.assertIsNone(status["launch_error"])


class SelectionBoundaryTests(unittest.TestCase):
    def test_unknown_cli_selection_refuses_before_launch_or_output_creation(self):
        with private_temporary_directory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            (engine / "checks").mkdir(parents=True)
            (engine / "project.godot").write_text("; authored selection fixture\n")
            (engine / "checks/clean_check.gd").write_text("; authored selection fixture\n")
            install = root / "owned"
            install.mkdir()
            out = root / "private"
            child = subprocess.run([sys.executable, str(Path(runner.__file__).resolve()),
                                    "--engine-root", str(engine), "--install", str(install),
                                    "--output-root", str(out), "--only", "unknown_check"],
                                   capture_output=True, text=True, timeout=5)
            self.assertNotEqual(child.returncode, 0)
            self.assertIn("unknown check", child.stderr)
            self.assertFalse(out.exists())

    def test_cli_refuses_unsafe_scope_policies_and_missing_real_fixture(self):
        with private_temporary_directory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            (engine / "checks").mkdir(parents=True)
            (engine / "project.godot").write_text("; authored preflight fixture\n")
            for name in ("clean_check", "hero_death_check", "dwarf_ground_fire_check"):
                (engine / "checks" / (name + ".gd")).write_text("; authored preflight fixture\n")
            install = root / "owned"
            install.mkdir()
            out = root / "private"
            base = [sys.executable, str(Path(runner.__file__).resolve()),
                    "--engine-root", str(engine), "--install", str(install),
                    "--output-root", str(out)]
            cases = [
                (["--only=clean_check", "--", "--save=" + str(install / "changed.json")],
                 "owned relative or user://"),
                (["--only=clean_check", "--", "--dump=../escaped.json"],
                 "owned relative or user://"),
                (["--only=clean_check", "--", "--install=" + str(root)],
                 "cannot override"),
                (["--only=clean_check", "--expect-diagnostic=hero_death_check=ERROR: refused"],
                 "expected diagnostic"),
                (["--only=clean_check", "--expect-diagnostic=clean_check=SCRIPT ERROR: Assertion failed."],
                 "expected diagnostic"),
                (["--only=hero_death_check"], "requires one actual absolute"),
                (["--only=dwarf_ground_fire_check", "--profile=graphical"], "requires --dwarf-ground-fire-input"),
                (["--only=dwarf_ground_fire_check", "--dwarf-ground-fire-input", str(out / "none.json")],
                 "readable fixture file"),
            ]
            for arguments, reason in cases:
                with self.subTest(arguments=arguments):
                    child = subprocess.run(base + arguments, capture_output=True,
                                           text=True, timeout=5)
                    self.assertNotEqual(child.returncode, 0)
                    self.assertIn(reason, child.stderr)
                    self.assertFalse(out.exists())
            self.assertFalse((install / "changed.json").exists())
            self.assertFalse((root / "escaped.json").exists())

    def test_cli_option_typo_refuses_instead_of_launching_full_suite(self):
        with private_temporary_directory() as temporary:
            root = Path(temporary)
            engine = root / "engine"
            (engine / "checks").mkdir(parents=True)
            (engine / "project.godot").write_text("; authored parser fixture\n")
            (engine / "checks/clean_check.gd").write_text("; authored parser fixture\n")
            install = root / "owned"
            install.mkdir()
            output = root / "private"
            base = [sys.executable, str(Path(runner.__file__).resolve()),
                    "--engine-root", str(engine), "--install", str(install),
                    "--output-root", str(output)]
            for arguments in (["--onyl=clean_check"],
                              ["--only=clean_check", "--pe-exe=/owned/Sacred.exe"]):
                with self.subTest(arguments=arguments):
                    child = subprocess.run(base + arguments, capture_output=True,
                                           text=True, timeout=5)
                    self.assertEqual(child.returncode, 2)
                    self.assertIn("unrecognized arguments", child.stderr)
                    self.assertNotIn("START ", child.stdout)
                    self.assertFalse(output.exists())

    def test_duplicate_selection_and_profile_mismatch_refuse(self):
        names = ["compose_check", "hero_death_check", "scenario_checkpoint_check",
                 "dwarf_ground_fire_check"]
        with self.assertRaises(ValueError):
            runner.select_checks(names, ["compose_check", "compose_check"], None)
        with self.assertRaises(ValueError):
            runner.select_checks(names, ["hero_death_check"], "headless")
        self.assertEqual(runner.select_checks(names, [], None), sorted(set(names) - {"dwarf_ground_fire_check"}))
        self.assertEqual(runner.select_checks(names, [], "graphical"), ["hero_death_check"])
        self.assertEqual(runner.select_checks(names, ["dwarf_ground_fire_check"], "graphical"),
                         ["dwarf_ground_fire_check"])
        self.assertEqual(runner.select_checks(names, [], "graphical", dwarf_fixture=True),
                         ["dwarf_ground_fire_check", "hero_death_check"])
        self.assertEqual(runner.select_checks(names, [], "protocol"), ["scenario_checkpoint_check"])

    def test_default_policies_apply_only_to_selected_checks_and_yield_to_explicit(self):
        defaults = runner.DEFAULT_POLICIES["save_state_check"]
        self.assertEqual(runner.parse_policies([], ["save_state_check"])["save_state_check"], defaults)
        self.assertNotIn("save_state_check", runner.parse_policies([], ["compose_check"]))
        explicit = runner.parse_policies(["save_state_check=ERROR: only"], ["save_state_check"])
        self.assertEqual(explicit["save_state_check"], ["ERROR: only"])


if __name__ == "__main__":
    unittest.main()
