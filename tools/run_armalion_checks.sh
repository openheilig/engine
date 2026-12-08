#!/usr/bin/env sh
# Run the Armalion oracle check suite against an owned armalion-install media tree.
#
# Why this wrapper exists: the armalion_*_check gates take POSITIONAL args (source
# image, capture path) and the rendering ones need a real display. The whole-suite
# gate (checks_runner.py via `run.sh --checks`) prepends --install= -- which lands
# as args[0] and breaks the positional contract -- and its GRAPHICAL set excludes
# every armalion check, so they would run headless and fail their DisplayServer
# guards. This script feeds each check its correct args, media and xvfb harness, in
# dependency order (raised_actor write produces the checkpoint live_storey resumes),
# and prints a summary. It changes no check code.
#
# Usage:
#   tools/run_armalion_checks.sh [options]
#     --armalion-install=<path>  media tree
#                               (default: <workspace>/donotpublish/armalion-install)
#     --output-root=<dir>        captures/checkpoints
#                               (default: <workspace>/donotpublish/tmp/armalion-checks)
#     --godot=<bin>              Godot binary (default: $GODOT or godot; needs 4.7.2 stable)
#     --only=<a,b,...>           subset; bare name (september_view) or full basename
#     -h, --help                 this help
#
# Media layout expected under --armalion-install:
#   september/armalion_us.exe + september/{PAK,Scripts,World}/   September build
#   december.bin                                                 December disc image
# Graphical gates need xvfb-run. Scratch stays under the workspace tmp (AGENTS.md),
# never system /tmp.
set -u

DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ENGINE=$(CDPATH= cd -- "$DIR/.." && pwd)
WORKSPACE=$(CDPATH= cd -- "$ENGINE/.." && pwd)
GODOT=${GODOT:-godot}

ARMALION_INSTALL=
OUTPUT_ROOT=
ONLY=
while [ $# -gt 0 ]; do
	case "$1" in
		--armalion-install=*) ARMALION_INSTALL=${1#*=} ;;
		--output-root=*)      OUTPUT_ROOT=${1#*=} ;;
		--godot=*)            GODOT=${1#*=} ;;
		--only=*)             ONLY=${1#*=} ;;
		-h|--help)            sed -n '2,28p' "$0"; exit 0 ;;
		*) echo "run_armalion_checks: unknown option '$1' (try --help)" >&2; exit 2 ;;
	esac
	shift
done

ARMALION_INSTALL=${ARMALION_INSTALL:-$WORKSPACE/donotpublish/armalion-install}
SEP_DIR=$ARMALION_INSTALL/september
SEP_EXE=$SEP_DIR/armalion_us.exe
DEC_IMG=$ARMALION_INSTALL/december.bin

missing=0
[ -f "$SEP_EXE" ] || { echo "run_armalion_checks: missing media: $SEP_EXE" >&2; missing=1; }
[ -f "$DEC_IMG" ] || { echo "run_armalion_checks: missing media: $DEC_IMG" >&2; missing=1; }
for d in PAK Scripts World; do
	[ -d "$SEP_DIR/$d" ] || { echo "run_armalion_checks: missing September tree dir: $SEP_DIR/$d" >&2; missing=1; }
done
[ "$missing" -eq 0 ] || { echo "run_armalion_checks: media incomplete; pass --armalion-install=<path>" >&2; exit 2; }
command -v "$GODOT" >/dev/null 2>&1 || { echo "run_armalion_checks: Godot binary not found: $GODOT" >&2; exit 2; }

if [ -z "$OUTPUT_ROOT" ]; then OUTPUT_ROOT=$WORKSPACE/donotpublish/tmp/armalion-checks; fi
CKPT=$OUTPUT_ROOT/ckpt
RAISED=$OUTPUT_ROOT/raised
CAPS=$OUTPUT_ROOT/caps
SHOTS=$OUTPUT_ROOT/shots
mkdir -p "$CKPT" "$RAISED" "$CAPS/magician" "$CAPS/night" "$CAPS/sector" "$CAPS/pointer" "$SHOTS" \
	|| { echo "run_armalion_checks: cannot create output dirs under $OUTPUT_ROOT" >&2; exit 2; }

pass=0
fail=0
failed=""
# run_check <headless|graphical> <check-basename-without-.gd> [args...]
run_check() {
	harness=$1
	name=$2
	shift 2
	short=$(printf '%s' "$name" | sed -E 's/^armalion_//; s/_check$//')
	if [ -n "$ONLY" ]; then
		case ",$ONLY," in
			*",$short,"* | *",$name,"*) ;;
			*) return 0 ;;
		esac
	fi
	if [ "$harness" = graphical ]; then
		if ! command -v xvfb-run >/dev/null 2>&1; then
			echo "SKIP  $short (xvfb-run not available)"
			fail=$((fail + 1))
			failed="$failed $short(no-xvfb)"
			return 0
		fi
		out=$(timeout 300 xvfb-run -a -s '-screen 0 1024x768x24' "$GODOT" --path "$ENGINE" \
			--rendering-method forward_plus --rendering-driver vulkan --audio-driver Dummy \
			--script "res://checks/$name.gd" -- "$@" 2>&1)
	else
		out=$(timeout 300 "$GODOT" --headless --path "$ENGINE" --script "res://checks/$name.gd" -- "$@" 2>&1)
	fi
	code=$?
	if [ "$code" -eq 0 ]; then
		pass=$((pass + 1))
		printf 'PASS  %s\n' "$short"
	else
		fail=$((fail + 1))
		failed="$failed $short"
		printf 'FAIL  %s (exit %s)\n' "$short" "$code"
		printf '%s\n' "$out" | grep -iE 'CHECK FAILED|did not hold|SCRIPT ERROR|Parse Error' | head -2 | sed 's/^/        /'
	fi
}

echo "== Armalion oracle suite =="
echo "media:  $ARMALION_INSTALL"
echo "output: $OUTPUT_ROOT"
echo "godot:  $GODOT"
echo

# --- headless: logic only, no display ---
run_check headless armalion_move_curve_check
run_check headless armalion_december_cohorts_check "$DEC_IMG"
run_check headless armalion_move_command_check "$DEC_IMG"
run_check headless armalion_cold_checkpoint_check write "$DEC_IMG" "$CKPT"
run_check headless armalion_cold_checkpoint_check read "$DEC_IMG" "$CKPT"

# --- graphical: xvfb + forward+/vulkan ---
run_check graphical armalion_magician_pose_check "$DEC_IMG" "$CAPS/magician"
run_check graphical armalion_night_view_check "$DEC_IMG" "$CAPS/night"
run_check graphical armalion_terrain_render_check "$DEC_IMG" "$SHOTS/terrain.png"
run_check graphical armalion_sector_play_check "$DEC_IMG" "$CAPS/sector"
run_check graphical armalion_pointer_move_check "$DEC_IMG" "$CAPS/pointer"
run_check graphical armalion_scenery_animation_check "$DEC_IMG" "$SHOTS/scenery-left.png" "$SHOTS/scenery-right.png"
run_check graphical armalion_software_scenery_check "$DEC_IMG" "$SHOTS/software-left.png" "$SHOTS/software-right.png"
run_check graphical armalion_layer_move_check "$DEC_IMG"
run_check graphical armalion_september_view_check "$SEP_EXE" "$SHOTS/september-start.png"
# raised_actor write must precede live_storey: live_storey resumes its checkpoint.
run_check graphical armalion_raised_actor_check write "$DEC_IMG" "$RAISED"
run_check graphical armalion_raised_actor_check draw "$DEC_IMG" "$RAISED"
run_check graphical armalion_live_storey_check "$DEC_IMG" "$RAISED/raised-checkpoint.json" "$SHOTS/live-storey.png"

echo
echo "== summary: $pass passed, $fail failed =="
if [ "$fail" -eq 0 ]; then
	echo "captures under $OUTPUT_ROOT"
else
	echo "failed:$failed" >&2
	exit 1
fi
