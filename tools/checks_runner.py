#!/usr/bin/env python3
"""Focused component checks with strict diagnostics and private process artifacts."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from datetime import datetime, timezone

DWARF_GROUND_FIRE = "dwarf_ground_fire_check"
GRAPHICAL = frozenset({"script_presentation_check", "hero_death_check",
                       "native_hard_hit_check", "native_recovery_glow_check", "ui_windows_graphical_check",
                       "gamepad_input_check", "campaign_lighting_check", "enemy_ring_overlap_check",
                       "script_npc_combat_check", "cursor_target_check", "game_scale_layout_check",
                       "loading_screen_check", "gunfire_flash_check", "pistol_point_light_check",
                       DWARF_GROUND_FIRE})
# Authored JSON protocol and arithmetic controls, not an ordinary player route.
PROTOCOL = frozenset({"scenario_checkpoint_check", "quaternion_control_check"})
DIAGNOSTIC = re.compile(r"(?:^|\s)(?:SCRIPT ERROR|ERROR):")
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
# Checks that deliberately exercise refusal paths. Exact lines, one occurrence each;
# an explicit --expect-diagnostic for the same check replaces its default.
DEFAULT_POLICIES = {
    "anim_freeze_check": [
        "ERROR: ModelView.sample_bone_pose: the AnimationPlayer is still advancing. Call freeze_anim(t) first -- a pose read against a running player is a read of some later frame (autoresearch row 784).",
    ],
    "save_state_check": [
        "ERROR: Parse JSON failed. Error at line 0: Expected key",
        "ERROR: SaveStore: user://_save_state_test/save.json is not a JSON object",
        "ERROR: SaveStore: user://_save_state_test/save.json has schema 107.0, engine speaks 8 -- refusing",
        "ERROR: SaveStore: user://_save_state_test/save.json has schema 8.5, engine speaks 8 -- refusing",
        "ERROR: SaveStore: user://_save_state_test/save.json has schema 8, engine speaks 8 -- refusing",
        "ERROR: SaveStore: no save at user://_save_state_test/never-written.json",
    ],
}
PRINT_LOCK = threading.Lock()


def announce(message):
    with PRINT_LOCK:
        print(message, flush=True)


def write_json(path, data):
    # Never replace a prior run's evidence.
    with path.open("x", encoding="utf-8") as stream:
        json.dump(data, stream, indent=2, sort_keys=True)
        stream.write("\n")


## Set by main() from --output-root so every child in a run shares ONE content
## fingerprint memo. It is a derivative cache of retail file digests keyed by
## (path, size, mtime) -- not user data -- so it lives beside the run artifacts
## rather than inside each isolated HOME, where it would be cold on every check.
## Left None when run_process is called directly (the tests), so the isolated
## environment they assert is unchanged.
SHARED_CACHE = None


def private_environment(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    paths = {"HOME": "home", "TMPDIR": "tmp", "XDG_CONFIG_HOME": "config",
             "XDG_DATA_HOME": "data", "XDG_CACHE_HOME": "cache",
             "XDG_STATE_HOME": "state", "XDG_RUNTIME_DIR": "runtime",
             "CHECK_OUTPUT_ROOT": "output"}
    owned = {}
    for key, name in paths.items():
        path = directory / name
        path.mkdir(mode=0o700)
        owned[key] = str(path)
    environment = os.environ.copy()
    environment.update(owned)
    environment.update(TMP=owned["TMPDIR"], TEMP=owned["TMPDIR"],
                       LC_ALL="C", TZ="UTC", PYTHONHASHSEED="0", NO_COLOR="1")
    if SHARED_CACHE is not None:
        SHARED_CACHE.parent.mkdir(parents=True, exist_ok=True)
        environment["OPENHEILIG_PROFILE_CACHE"] = str(SHARED_CACHE)
    return environment, owned


def run_process(name, command, directory, timeout, expected=(), *, scope=None):
    """Execute a real owned child session; exit0 never overrides diagnostics.

    Each exact expected diagnostic consumes one occurrence, so new/missing
    refusals cannot silently expand a policy. Nonzero exits always fail.
    """
    directory = Path(directory).resolve()
    if directory.exists() and any(directory.iterdir()):
        raise ValueError(f"process directory is not fresh: {directory}")
    environment, owned = private_environment(directory)
    log = directory / "process.log"
    result_path = directory / "result.json"
    started = time.monotonic()
    timestamp = datetime.now(timezone.utc).isoformat()
    announce(f"START {name} log={log}")
    exit_code = None
    timed_out = False
    launch_error = None
    with log.open("xb") as stream:
        try:
            process = subprocess.Popen(command, cwd=directory, env=environment,
                                       stdout=stream, stderr=subprocess.STDOUT,
                                       start_new_session=True)
            try:
                exit_code = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                # Only this child's newly owned session, including Xvfb, is killed.
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                exit_code = process.wait()
        except OSError as error:
            launch_error = str(error)
            stream.write(("runner launch failure: " + launch_error + "\n").encode())
    graphical = scope is not None and scope.get("mode") == "graphical"
    child_exit_code = None
    child_launch_error = None
    child_status_error = None
    child_status_path = Path(owned["CHECK_OUTPUT_ROOT"]) / "child-status.json"
    if graphical:
        try:
            status = json.loads(child_status_path.read_text(encoding="utf-8"))
            if not isinstance(status, dict) or set(status) != {"exit_code", "launch_error"}:
                raise ValueError("invalid graphical child status fields")
            code, error = status["exit_code"], status["launch_error"]
            if not ((type(code) is int and error is None)
                    or (code is None and isinstance(error, str) and error)):
                raise ValueError("invalid graphical child exit or launch error")
            child_exit_code, child_launch_error = code, error
        except (OSError, ValueError) as error:
            child_status_error = str(error)
    remaining = Counter(expected)
    diagnostics = []
    for number, raw in enumerate(log.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        line = ANSI.sub("", raw).strip()
        if not DIAGNOSTIC.search(line):
            continue
        classification = "unexpected"
        if line.startswith("ERROR:") and remaining[line] > 0:
            remaining[line] -= 1
            classification = "expected_refusal"
        diagnostics.append({"line_number": number, "text": line,
                            "classification": classification})
    missing = list(remaining.elements())
    failed = (exit_code != 0 or timed_out or launch_error is not None or missing
              or any(item["classification"] == "unexpected" for item in diagnostics)
              or (graphical and (child_status_error is not None
                                 or child_launch_error is not None or child_exit_code != 0)))
    verdict = "FAIL" if failed else "EXPECTED_REFUSAL" if diagnostics else "PASS"
    result = {"name": name, "command": list(command), "scope": scope,
              "directory": str(directory), "environment": owned,
              "started_at": timestamp, "duration_seconds": time.monotonic() - started,
              "exit_code": exit_code, "timed_out": timed_out, "launch_error": launch_error,
              "expected_diagnostics": list(expected), "missing_expected_diagnostics": missing,
              "diagnostics": diagnostics, "verdict": verdict,
              "log": str(log), "result": str(result_path)}
    if graphical:
        result.update(graphical_child_exit_code=child_exit_code,
                      graphical_child_launch_error=child_launch_error,
                      graphical_child_status_error=child_status_error,
                      graphical_child_status=str(child_status_path))
    write_json(result_path, result)
    announce(f"{'FAIL' if failed else 'DONE'} {name} verdict={verdict} "
             f"exit={exit_code}" + (f" child_exit={child_exit_code}" if graphical else "") +
             f" diagnostics={len(diagnostics)} "
             f"elapsed={result['duration_seconds']:.3f}s log={log}")
    return result


def select_checks(available, requested, profile, *, dwarf_fixture=False):
    available = sorted(available)
    requested = [name for item in requested for name in item.split(",")]
    if len(set(requested)) != len(requested):
        raise ValueError("duplicate check selection")
    unknown = sorted(set(requested) - set(available))
    if unknown:
        raise ValueError("unknown check selection: " + ", ".join(unknown))
    allowed = {"all": set(available), "headless": set(available) - GRAPHICAL,
               "graphical": set(available) & GRAPHICAL,
               "protocol": set(available) & PROTOCOL}[profile or "all"]
    if set(requested) - allowed:
        raise ValueError("selected checks are outside the explicit profile")
    # This capture-dependent check is opt-in; its fixture must not gate a
    # default or profile-wide run of otherwise independent component checks.
    if not dwarf_fixture and not requested:
        allowed.discard(DWARF_GROUND_FIRE)
    selected = requested or sorted(allowed)
    if not selected:
        raise ValueError("selection contains no checks")
    return selected


def parse_policies(values, selected):
    policies = {}
    for value in values:
        name, separator, line = value.partition("=")
        if name not in selected or not separator or not line.startswith("ERROR:"):
            raise ValueError("expected diagnostic must be SELECTED_check=ERROR: exact line; "
                             "SCRIPT ERROR assertions cannot be admitted as refusals")
        policies.setdefault(name, []).append(line)
    for name, lines in DEFAULT_POLICIES.items():
        if name in selected and name not in policies:
            policies[name] = list(lines)
    return policies


def sha256(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def source_identity(engine):
    # Identity includes dirty authored sources, not merely the base commit.
    suffixes = {".gd", ".gdshader", ".glsl", ".tscn", ".tres"}
    excluded = {".git", ".godot", "tmp", "install", "data", "export", "donotpublish",
                "assets", "analysis", "decomp", "captures", "traces", "cache", "vendor"}
    sources = []
    for directory, subdirs, files in os.walk(engine):
        subdirs[:] = sorted(name for name in subdirs if name not in excluded)
        for name in sorted(files):
            path = Path(directory) / name
            relative = path.relative_to(engine).as_posix()
            if path.suffix in suffixes or relative in {
                    "project.godot", "run.sh", "tools/checks_runner.py"}:
                sources.append((relative, sha256(path)))
    digest = hashlib.sha256()
    for name, identity in sorted(sources):
        digest.update((name + "\0" + identity + "\n").encode())
    return {"engine_root": str(engine), "authored_source_sha256": digest.hexdigest(),
            "authored_source_files": len(sources), "runner_sha256": sha256(__file__)}


def positive_float(value):
    number = float(value)
    if not math.isfinite(number) or number <= 0:
        raise argparse.ArgumentTypeError("must be finite and positive")
    return number


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    # Runner options are strict; raw consumer flags belong only after "--".
    separator = argv.index("--") if "--" in argv else len(argv)
    raw = argv[separator + 1:] if separator < len(argv) else []
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--engine-root", type=Path, default=Path(__file__).resolve().parent.parent)
    parser.add_argument("--install", type=Path, required=True)
    parser.add_argument("--output-root", type=Path, required=True,
                        help="private artifacts outside engine and retail roots")
    parser.add_argument("--godot", default=os.environ.get("GODOT") or "godot")
    parser.add_argument("--only", action="append", default=[], metavar="NAME[,NAME]")
    parser.add_argument("--profile", choices=("all", "headless", "graphical", "protocol"))
    parser.add_argument("--dwarf-ground-fire-input", type=Path,
                        help="read-only Dwarf arrival save, for the graphical ground-fire check only")
    parser.add_argument("--jobs", type=int, choices=range(1, 9), default=1)
    parser.add_argument("--timeout", type=positive_float, default=300)
    parser.add_argument("--expect-diagnostic", action="append", default=[],
                        metavar="NAME=ERROR: exact line")
    args = parser.parse_args(argv[:separator])
    forwarded = raw
    try:
        engine, install, output = (path.resolve() for path in
                                   (args.engine_root, args.install, args.output_root))
        if not (engine / "project.godot").is_file() or not install.is_dir():
            raise ValueError("engine project and explicit owned install directory must exist")
        if any(output == root or root in output.parents for root in (engine, install)):
            raise ValueError("output root must be private and outside engine and retail roots")
        # Path only. Creating the directory here would let a REFUSED invocation
        # leave output behind, which the selection-boundary tests forbid; the
        # directory is made when a child is actually launched.
        global SHARED_CACHE
        SHARED_CACHE = output / "profile-cache.json"
        available = sorted(path.stem for path in (engine / "checks").glob("*_check.gd"))
        selected = select_checks(available, args.only, args.profile,
                                 dwarf_fixture=args.dwarf_ground_fire_input is not None)
        dwarf_fixture = None
        if DWARF_GROUND_FIRE in selected:
            if args.dwarf_ground_fire_input is None:
                raise ValueError(f"{DWARF_GROUND_FIRE} requires --dwarf-ground-fire-input")
            dwarf_fixture = args.dwarf_ground_fire_input.resolve()
            if not dwarf_fixture.is_file() or not os.access(dwarf_fixture, os.R_OK):
                raise ValueError("--dwarf-ground-fire-input must be a readable fixture file")
            if any(flag == "--load" or flag.startswith("--load=") for flag in forwarded):
                raise ValueError(f"{DWARF_GROUND_FIRE} only accepts its dedicated arrival fixture option")
        policies = parse_policies(args.expect_diagnostic, selected)
        if any(flag == "--install" or flag.startswith("--install=") for flag in forwarded):
            raise ValueError("forwarded arguments cannot override the explicit install scope")
        # Main/Drive consumers must not bypass the owned output boundary.
        writable_flags = {"--drive-out", "--save", "--record", "--dump",
                          "--checkpoint-out", "--shot", "--export-sera"}
        for flag in forwarded:
            key, separator, value = flag.partition("=")
            if key not in writable_flags:
                continue
            relative = value.removeprefix("user://")
            if (not separator or not relative or Path(relative).is_absolute()
                    or "://" in relative or ".." in Path(relative).parts):
                raise ValueError(f"{key} must use an owned relative or user:// output path")
        if "hero_death_check" in selected:
            inputs = [flag.split("=", 1)[1] for flag in forwarded
                      if flag.startswith("--hero-death-input=")]
            if len(inputs) != 1 or not Path(inputs[0]).is_absolute() or not Path(inputs[0]).is_file():
                raise ValueError("hero_death_check requires one actual absolute "
                                 "--hero-death-input=/private/current-before-death-snapshot.json")
        godot = shutil.which(args.godot)
        if godot is None:
            raise ValueError(f"Godot executable not found: {args.godot}")
        godot = str(Path(godot).resolve())
        xvfb = shutil.which("xvfb-run") if GRAPHICAL & set(selected) else None
        if GRAPHICAL & set(selected) and xvfb is None:
            raise ValueError("graphical checks require qualified atomic xvfb-run -d; no -a fallback")
        identity = source_identity(engine)
        binary = {"path": godot, "sha256": sha256(godot)}
        output.mkdir(parents=True, exist_ok=True)
        run = Path(tempfile.mkdtemp(prefix="checks-", dir=output)).resolve()
        scope = {"profile": args.profile or ("focused" if args.only else "all"),
                 "selected": selected, "not_selected": sorted(set(available) - set(selected)),
                 "whole_suite": set(selected) == set(available), "install": str(install),
                 "source": identity, "binary": binary, "output_root": str(output),
                 "shared": ({"OPENHEILIG_PROFILE_CACHE": str(SHARED_CACHE)}
                            if SHARED_CACHE is not None else {}),
                 "run_directory": str(run), "forwarded_check_args": forwarded,
                 "headless_jobs": args.jobs, "graphical_resource_group": "serial-owned-xvfb-displayfd"}
        announce(f"SCOPE profile={scope['profile']} selected={','.join(selected)} "
                 f"whole_suite={scope['whole_suite']} output={run}")
        version = run_process("godot_version", [godot, "--version"], run / "version", 15, scope=scope)
        binary["version"] = Path(version["log"]).read_text(encoding="utf-8", errors="replace").strip()
        results = []
        supported = re.fullmatch(r"4\.7\.2\.stable(?:\.[A-Za-z0-9_-]+)*", binary["version"]) is not None
        if not supported:
            announce(f"REFUSED: OpenHeilig requires Godot 4.7.2 stable; found {binary['version'] or 'no version'}")
        if version["verdict"] == "PASS" and supported:
            def check(name):
                command = [godot, "--path", str(engine), "--script", f"res://checks/{name}.gd"]
                mode = "headless"
                if name in GRAPHICAL:
                    command = [xvfb, "-d", sys.executable,
                               str(Path(__file__).resolve().with_name("graphical_child.py")), *command,
                               "--rendering-method", "forward_plus", "--rendering-driver", "vulkan",
                               "--audio-driver", "Dummy"]
                    mode = "graphical"
                else:
                    command.insert(1, "--headless")
                command += ["--", f"--install={install}", *forwarded]
                if name == DWARF_GROUND_FIRE:
                    command.append(f"--load={dwarf_fixture}")
                if (any(flag.startswith(("--drive=", "--shots=")) for flag in forwarded)
                        and not any(flag.startswith("--drive-out=") for flag in forwarded)):
                    command.append(f"--drive-out={run / name / 'output' / 'drive'}")
                check_scope = {**scope, "mode": mode,
                               "audio_driver": "Dummy" if mode == "graphical" else "headless-default",
                               "audio_qualified": False,
                               "check_source_sha256": sha256(engine / "checks" / (name + ".gd"))}
                return run_process(name, command, run / name, args.timeout,
                                   policies.get(name, ()), scope=check_scope)

            headless = [name for name in selected if name not in GRAPHICAL]
            with ThreadPoolExecutor(max_workers=args.jobs) as workers:
                results.extend(workers.map(check, headless))
            # Graphical checks never compete within this runner. -d atomically
            # leases each display, including across independent runner processes.
            results.extend(check(name) for name in selected if name in GRAPHICAL)
        counts = Counter(item["verdict"] for item in results)
        failed = (version["verdict"] != "PASS" or not supported
                  or counts["FAIL"] > 0 or len(results) != len(selected))
        summary = {"schema": 1, "scope": scope, "version_probe": version, "checks": results,
                   "counts": {key: counts[key] for key in ("PASS", "FAIL", "EXPECTED_REFUSAL")},
                   "not_run": sorted(set(selected) - {item["name"] for item in results}),
                   "verdict": "FAIL" if failed else "EXPECTED_REFUSALS" if counts["EXPECTED_REFUSAL"] else "PASS",
                   "qualification": "component checks only; not ordinary route or native parity"}
        write_json(run / "summary.json", summary)
        announce(f"SUMMARY {summary['verdict']} PASS={counts['PASS']} FAIL={counts['FAIL']} "
                 f"EXPECTED_REFUSAL={counts['EXPECTED_REFUSAL']} "
                 f"NOT_RUN={len(summary['not_run'])} json={run / 'summary.json'}")
        return 1 if failed else 0
    except (OSError, ValueError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
