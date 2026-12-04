#!/usr/bin/env sh
# Launch the port, or run the gates. No arguments needed: the retail install is
# found by Sacred.find_install() (a sibling of the workspace, or whatever
# --install= last recorded), so this only has to point Godot at this directory.
#
#   ./run.sh                       play it
#   ./run.sh --sector=50,39        any main.gd flag; everything is passed through
#   ./run.sh --checks --install=... --output-root=...   run every component gate
#   ./run.sh --flags               list the flags main.gd actually parses
#
# --checks keeps whole-suite selection unless --only or --profile is explicit.
# Its Python runner retains strict diagnostics and private per-process artifacts.
# Player launch and --flags do not require Python or Xvfb.
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
GODOT=${GODOT:-godot}

require_godot() {
    version=$("$GODOT" --version) || exit 2
    case "$version" in
    4.7.2.stable|4.7.2.stable.*) ;;
    *) printf 'OpenHeilig requires Godot 4.7.2 stable; found %s\n' "$version" >&2; exit 2 ;;
    esac
}

case "${1:-}" in
--checks)
	shift
	exec python3 "$DIR/tools/checks_runner.py" --engine-root "$DIR" "$@"
	;;
--flags)
	# Read out of the sources rather than listed here, so this cannot go stale.
	# drive.gd is included because --drive=/--shots=/--drive-out= are parsed
	# there, not in main.gd, and a flag list that omits them is a flag list
	# somebody will trust.
	grep -ohE '"--[a-z-]+=?' "$DIR/main.gd" "$DIR/drive.gd" | tr -d '"' | sort -u
	;;
--layers)
	shift
	require_godot
	exec "$GODOT" --headless --path "$DIR" --script res://parity/verify.gd -- "$@"
	;;
*)
	require_godot
	exec "$GODOT" --path "$DIR" -- "$@"
	;;
esac
