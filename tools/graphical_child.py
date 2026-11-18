#!/usr/bin/env python3
"""Record the real graphical child's status before the display wrapper cleans up."""
import os
from pathlib import Path
import subprocess
import sys

from checks_runner import write_json


def main(command):
    if not command:
        raise SystemExit("usage: graphical_child.py COMMAND [ARG ...]")
    exit_code = None
    launch_error = None
    try:
        exit_code = subprocess.run(command).returncode
    except OSError as error:
        launch_error = str(error)
        print("ERROR: graphical child launch failure: " + launch_error, file=sys.stderr)
    write_json(Path(os.environ["CHECK_OUTPUT_ROOT"]) / "child-status.json",
               {"exit_code": exit_code, "launch_error": launch_error})
    return 127 if exit_code is None else exit_code if exit_code >= 0 else 128 - exit_code


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
