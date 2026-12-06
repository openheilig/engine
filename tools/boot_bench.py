#!/usr/bin/env python3
"""Boot-time harness: N launches to the settled world, medians plus counters.

Wall clock varies about +-1 s between launches, as much as most single
fixes, so report medians over several runs and treat the deterministic
counters (archive opens/reads, items table builds) as the regression signal.

    tools/boot_bench.py                    10 warm runs from source
    tools/boot_bench.py --cold             evict the install from the page cache first
    tools/boot_bench.py --pack             export binary-token scripts once, run the .pck
    tools/boot_bench.py -- --class=type_npc_zwerg   extra main.gd flags

Each launch is stopped after it prints its settled counters; nothing is saved.
"""
import argparse
import configparser
import os
from pathlib import Path
import re
import statistics
import subprocess
import sys
import tempfile
import time

ENGINE = Path(__file__).resolve().parent.parent
CFG = Path.home() / ".local/share/godot/app_userdata/OpenHeilig/openheilig.cfg"
LAST_COUNTER = "boot-counter\titems-builds\t"
PHASE = re.compile(r"^boot-phase\t([^\t]+)\t(\d+)ms")
SETTLE = re.compile(r"^boot-phase\tsettle-frames\t(\d+) frames in (\d+)ms")
ABSOLUTE = re.compile(r"^(to-first-ui-ms|settled-ms)=(\d+)")
COUNTER = re.compile(r"^boot-counter\t([^\t]+)\t(\d+)")


def remembered_install() -> str:
    parser = configparser.ConfigParser()
    parser.read(CFG)
    return parser.get("game", "install_path", fallback="").strip('"')


def evict(root: Path) -> None:
    for directory, _, files in os.walk(root):
        for name in files:
            try:
                fd = os.open(os.path.join(directory, name), os.O_RDONLY)
            except OSError:
                continue
            try:
                os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
            finally:
                os.close(fd)


def launch(command: list[str], cwd: Path, timeout: float) -> dict[str, int]:
    started = time.monotonic()
    process = subprocess.Popen(command, cwd=cwd, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True, bufsize=1)
    metrics: dict[str, int] = {}
    errors: list[str] = []
    finished = False
    try:
        for line in process.stdout:
            line = line.rstrip("\n")
            if "SCRIPT ERROR" in line or line.startswith("ERROR:"):
                errors.append(line)
            if (m := SETTLE.match(line)) and "settle-frames" not in metrics:
                metrics["settle-frames"] = int(m.group(1))
                metrics["settle"] = int(m.group(2))
            elif (m := PHASE.match(line)) and m.group(1) not in metrics:
                metrics[m.group(1)] = int(m.group(2))
            elif m := ABSOLUTE.match(line):
                metrics[m.group(1)] = int(m.group(2))
            elif m := COUNTER.match(line):
                metrics["#" + m.group(1)] = int(m.group(2))
                if line.startswith(LAST_COUNTER):
                    finished = True
                    break
            if time.monotonic() - started > timeout:
                break
    finally:
        process.kill()
        process.wait()
    if errors:
        raise RuntimeError("launch reported errors:\n" + "\n".join(errors[:10]))
    if not finished:
        raise RuntimeError(f"no settled counters within {timeout:.0f}s: {' '.join(command)}")
    return metrics


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--runs", type=int, default=10)
    parser.add_argument("--cold", action="store_true", help="evict install files before each run")
    parser.add_argument("--pack", action="store_true", help="run an exported binary-token .pck")
    parser.add_argument("--preset", default="Linux Desktop")
    parser.add_argument("--install", default="")
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--timeout", type=float, default=120.0)
    parser.add_argument("extra", nargs="*", help="main.gd flags (after --)")
    args = parser.parse_args()
    install = args.install or remembered_install()
    if not install or not Path(install).is_dir():
        parser.error("no install: pass --install=/path/to/retail")
    game = ["--new-game", "--class=type_npc_seraphim"] if not args.extra else args.extra
    user = ["--", f"--install={install}", "--boot-phases", *game]
    window = ["--windowed", "--resolution", "1024x768"]
    with tempfile.TemporaryDirectory(prefix="boot-bench-") as scratch:
        cwd = ENGINE
        target = ["--path", str(ENGINE)]
        if args.pack:
            pck = Path(scratch) / "openheilig.pck"
            subprocess.run([args.godot, "--headless", "--path", str(ENGINE),
                            "--export-pack", args.preset, str(pck)],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
            cwd, target = Path(scratch), ["--main-pack", str(pck)]
        runs = []
        for index in range(args.runs):
            if args.cold:
                evict(Path(install))
            runs.append(launch([args.godot, *target, *window, *user], cwd, args.timeout))
            print(f"run {index + 1}/{args.runs}\tsettled-ms={runs[-1].get('settled-ms')}",
                  file=sys.stderr)
    keys = list(dict.fromkeys(key for run in runs for key in run))
    print(f"metric\tmedian\tmin\tmax\t(n={len(runs)}, {'cold' if args.cold else 'warm'}, "
          f"{'pck' if args.pack else 'source'})")
    unstable = []
    for key in keys:
        values = [run[key] for run in runs if key in run]
        print(f"{key}\t{statistics.median(values):g}\t{min(values)}\t{max(values)}")
        if key.startswith("#") and len(set(values)) > 1:
            unstable.append(key)
    if unstable:
        # Streaming settle frame count varies (22-31 measured), so read counts
        # drift by a few records; opens and table builds must not.
        print("counters differ between runs: " + ", ".join(unstable), file=sys.stderr)
    return 1 if any(key in unstable for key in ("#pak-opens", "#items-builds")) else 0


if __name__ == "__main__":
    sys.exit(main())
