#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

fail() { printf '%s\n' "$*" >&2; exit 1; }
case "$#:${1-}" in
    0:) preset='Private Android'; package=org.openheilig.privatepreview; filename=OpenHeilig-Preview.apk ;;
    1:--mobile) preset='Android Mobile'; package=org.openheilig.mobilepreview; filename=OpenHeilig-Mobile.apk ;;
    *) fail 'Usage: android_build_preview.sh [--mobile]' ;;
esac
: "${PREVIEW_OUT:?Set a new private output directory outside the engine worktree}"
: "${PREVIEW_DEBUG_TEMPLATE:?Set the matching Godot 4.7.2 android_debug.apk path}"
: "${PREVIEW_KEYSTORE:?Set the path to the existing preview.jks}"
: "${PREVIEW_KEYSTORE_PASS:?Set the preview keystore passphrase}"
: "${PREVIEW_KEY_PASS:?Set the preview signing key passphrase}"
: "${ANDROID_HOME:?Set the Android SDK path}"
: "${JAVA_HOME:?Set the Java SDK path}"

keystore_pass=$PREVIEW_KEYSTORE_PASS
key_pass=$PREVIEW_KEY_PASS
unset PREVIEW_KEYSTORE_PASS PREVIEW_KEY_PASS

root=$(realpath -e -- "$(dirname -- "$0")/..")
out=$(realpath -m -- "$PREVIEW_OUT")
[[ $out != "$root" && $out != "$root/"* && ! -e $out ]] || fail 'PREVIEW_OUT must be new and outside the engine worktree.'
template=$(realpath -e -- "$PREVIEW_DEBUG_TEMPLATE")
keystore=$(realpath -e -- "$PREVIEW_KEYSTORE")
for input in "$template" "$keystore"; do
    [[ -f $input && -s $input && $input != "$root/"* ]] || fail 'The template and signing key must be private files outside the engine worktree.'
done
ANDROID_HOME=$(realpath -e -- "$ANDROID_HOME")
JAVA_HOME=$(realpath -e -- "$JAVA_HOME")
export ANDROID_HOME JAVA_HOME PATH="$JAVA_HOME/bin:$PATH"
build_tools="$ANDROID_HOME/build-tools/37.0.0"
for exe in "$JAVA_HOME/bin/java" "$ANDROID_HOME/platform-tools/adb" "$build_tools/"{aapt,aapt2,apksigner,zipalign}; do
    [[ -x $exe ]] || fail "Required executable not found: $exe"
done
godot=${GODOT:-godot}
godot_version=$("$godot" --version)
[[ $godot_version == 4.7.2.stable || $godot_version == 4.7.2.stable.* ]] || fail 'This export requires Godot 4.7.2 stable.'
"$build_tools/aapt" dump xmltree "$template" AndroidManifest.xml | awk '
    /="org\.godotengine\.library\.version"/ { getline; version = ($0 ~ /="4\.7\.2\.stable"/) }
    END { exit !version }
' || fail 'The APK template does not declare Godot 4.7.2 stable.'

parent=$(dirname -- "$out")
mkdir -p -- "$parent"
stage=$(mktemp -d -- "$parent/.android-preview.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' HUP INT TERM
project="$stage/project"
export XDG_CONFIG_HOME="$stage/config" XDG_DATA_HOME="$stage/data" XDG_CACHE_HOME="$stage/cache" TMPDIR="$stage/tmp"
templates="$XDG_DATA_HOME/godot/export_templates/4.7.2.stable"
mkdir -p -- "$project" "$templates" "$XDG_CONFIG_HOME/godot" "$XDG_CACHE_HOME" "$TMPDIR" "$stage/output"
cp -- "$template" "$templates/android_debug.apk"

# Stage only runtime source, including dirty edits; never copy caches, links or retail data.
(
    cd -- "$root"
    for dir in formats shaders tools view world; do
        [[ -d $dir && ! -L $dir ]] || fail "Missing or linked source directory: $dir"
    done
    files=(project.godot export_presets.cfg main.tscn tools/checkpoint.gd tools/checkpoint.gd.uid tools/scenarios.json
           shaders/gear_fx.gdshaderinc shaders/native_model_color.glsl
           shaders/native_model_color_mobile.glsl view/android_preview_icon.svg)
    for file in "${files[@]}"; do
        [[ -f $file && ! -L $file ]] || fail "Missing or linked source file: $file"
    done
    cp --parents -t "$project" -- "${files[@]}"
    find . -maxdepth 1 -type f \( -name '*.gd' -o -name '*.gd.uid' \) -exec cp --parents -t "$project" -- {} +
    find formats shaders view world \
        \( -type d \( -name '.*' -o -name data -o -name retail -o -name install -o -name tmp -o -name export \
        -o -name assets -o -name cache -o -name donotpublish -o -name vendor -o -name graft \
        -o -name analysis -o -name decomp -o -name captures -o -name traces \) -prune \) -o \
        \( -type f \( -name '*.gd' -o -name '*.gdshader' -o -name '*.uid' -o -name '*.tscn' -o -name '*.tres' \) \
        -exec cp --parents -t "$project" -- {} + \)
)

setting_path() {
    [[ $1 != *[$'\r\n']* ]] || fail 'SDK paths cannot contain line breaks.'
    local value=${1//\\/\\\\}
    printf '"%s"' "${value//\"/\\\"}"
}
java_setting=$(setting_path "$JAVA_HOME")
android_setting=$(setting_path "$ANDROID_HOME")
{
    printf '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
    printf 'export/android/java_sdk_path = %s\n' "$java_setting"
    printf 'export/android/android_sdk_path = %s\n' "$android_setting"
} > "$XDG_CONFIG_HOME/godot/editor_settings-4.7.tres"

run_godot() {
    local phase=$1
    shift
    local log="$stage/$phase.log"
    "$@" > "$log" 2>&1 || { tail -n 100 "$log" >&2; fail "Godot $phase failed."; }
    if grep -nE '^(SCRIPT ERROR:|ERROR:)' "$log" >&2; then fail "Godot $phase logged errors."; fi
}
run_godot import xvfb-run -d "$godot" --editor --path "$project" --import
run_godot export "$godot" --headless --path "$project" --export-debug "$preset" "$stage/unsigned.apk"
if ! grep -Eq '^[0-9]+ param: --boot-phases$' "$stage/export.log" ||
        ! grep -Eq '^[0-9]+ param: --sample-frames=600$' "$stage/export.log"; then
    fail 'Missing expected Android profiling arguments.'
fi
if [[ $preset == 'Android Mobile' ]] && { ! grep -Eq '^[0-9]+ param: --rendering-method$' "$stage/export.log" ||
        ! grep -Eq '^[0-9]+ param: mobile$' "$stage/export.log"; }; then
    fail 'The APK did not select the Mobile renderer.'
fi

apk="$stage/output/$filename"
"$build_tools/zipalign" -f -P 16 4 "$stage/unsigned.apk" "$stage/aligned.apk"
PREVIEW_KEYSTORE_PASS=$keystore_pass PREVIEW_KEY_PASS=$key_pass \
"$build_tools/apksigner" sign --ks "$keystore" --ks-key-alias preview \
    --ks-pass env:PREVIEW_KEYSTORE_PASS --key-pass env:PREVIEW_KEY_PASS --v4-signing-enabled false \
    --out "$apk" "$stage/aligned.apk"
"$build_tools/apksigner" verify --verbose "$apk"
"$build_tools/zipalign" -c -P 16 4 "$apk"
"$build_tools/aapt2" dump badging "$apk" > "$stage/badging"
"$build_tools/aapt" dump xmltree "$apk" AndroidManifest.xml > "$stage/manifest"
if ! grep -Fq "package: name='$package' " "$stage/badging" ||
        ! grep -Fxq "native-code: 'arm64-v8a'" "$stage/badging" ||
        ! grep -Fxq "minSdkVersion:'24'" "$stage/badging" ||
        ! grep -Fxq 'application-debuggable' "$stage/badging" ||
        ! grep -Eq 'allowBackup.*=\(type 0x12\)0x0$' "$stage/manifest" ||
        ! grep -Fq 'android.intent.category.LAUNCHER' "$stage/manifest"; then
    fail 'Unexpected Android package metadata.'
fi
if grep -Eq '^uses-permission' "$stage/badging" || grep -Eq '^ *E: uses-permission' "$stage/manifest"; then
    fail 'The preview must not request Android permissions.'
fi

unzip -Z1 "$apk" | awk '
    function reject() { print "Unexpected APK entry: " $0 > "/dev/stderr"; bad = 1 }
    seen[$0]++ { reject(); next }
    /(^|\/)(pak|retail|sacred)(\/|$)|\.(pak|wldx|keyx|tar|jks|keystore)$/ { reject(); next }
    /^lib\// { if ($0 !~ /^lib\/arm64-v8a\/[^\/]+\.so$/) reject(); next }
    !/^assets\// { next }
    /^assets\/(project\.binary|assets\.sparsepck|_cl_|main\.tscn\.remap)$/ { next }
    /^assets\/((formats|view|world)\/([[:alnum:]_-]+\/)*)?[[:alnum:]_-]+\.(gdc|gd\.remap|tscn(\.remap)?|tres(\.remap)?)$/ { next }
    /^assets\/tools\/(checkpoint\.(gdc|gd\.remap)|scenarios\.json)$/ { next }
    /^assets\/shaders\/([[:alnum:]_]+\.gdshader|gear_fx\.gdshaderinc|native_model_color(_mobile)?\.glsl\.import)$/ { next }
    /^assets\/view\/android_preview_icon\.svg(\.import)?$/ { next }
    /^assets\/\.godot\/(global_script_class_cache\.cfg|uid_cache\.bin)$/ { next }
    /^assets\/\.godot\/imported\/(native_model_color(_mobile)?\.glsl-[[:xdigit:]]+\.res|android_preview_icon\.svg-[[:xdigit:]]+\.ctex)$/ { next }
    /^assets\/\.godot\/exported\/[[:digit:]]+\/export-[[:xdigit:]]+-[[:alnum:]_-]+\.(scn|res)$/ { next }
    { reject() }
    END {
        if (!seen["lib/arm64-v8a/libgodot_android.so"] || !seen["assets/project.binary"] ||
            !seen["assets/main.gdc"] || !seen["assets/main.tscn.remap"] || !seen["assets/_cl_"] ||
            !seen["assets/tools/checkpoint.gdc"] || !seen["assets/tools/scenarios.json"] ||
            !seen["assets/shaders/gear_fx.gdshaderinc"]) {
            print "Required Android runtime resources are missing." > "/dev/stderr"
            bad = 1
        }
        exit bad
    }
' || fail 'Unexpected APK payload.'

(cd -- "$stage/output" && sha256sum "$filename" > SHA256SUMS)
mv -nT -- "$stage/output" "$out"
[[ ! -e $stage/output ]] || fail "Output already exists: $out"
printf 'Verified private preview: %s/%s\n' "$out" "$filename"
