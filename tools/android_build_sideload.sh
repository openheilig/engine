#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

# Builds the private sideload APK (org.openheilig.game) with the Godot gradle
# template and the OpenHeiligUpdater plugin, then signs it with the owner's
# private release key. Nothing here touches production services or a device.

fail() { printf '%s\n' "$*" >&2; exit 1; }
: "${SIDELOAD_OUT:?Set a new private output directory outside the engine worktree}"
: "${SIDELOAD_RELEASE_TEMPLATE:?Set the matching Godot 4.7.2 android_release.apk path}"
: "${SIDELOAD_SOURCE_TEMPLATE:?Set the matching Godot 4.7.2 android_source.zip path}"
: "${SIDELOAD_KEYSTORE:?Set the path to the private release keystore}"
: "${SIDELOAD_KEYSTORE_PASS:?Set the keystore passphrase}"
: "${SIDELOAD_KEY_PASS:?Set the signing key passphrase}"
: "${ANDROID_HOME:?Set the Android SDK path}"
: "${JAVA_HOME:?Set the Java SDK path}"
version_code=${SIDELOAD_VERSION_CODE:-1}
version_name=${SIDELOAD_VERSION_NAME:-0.1-sideload}
key_alias=${SIDELOAD_KEY_ALIAS:-openheilig}
keystore_pass=$SIDELOAD_KEYSTORE_PASS
key_pass=$SIDELOAD_KEY_PASS
unset SIDELOAD_KEYSTORE_PASS SIDELOAD_KEY_PASS

root=$(realpath -e -- "$(dirname -- "$0")/..")
out=$(realpath -m -- "$SIDELOAD_OUT")
[[ $out != "$root" && $out != "$root/"* && ! -e $out ]] || fail 'SIDELOAD_OUT must be new and outside the engine worktree.'
release_template=$(realpath -e -- "$SIDELOAD_RELEASE_TEMPLATE")
source_template=$(realpath -e -- "$SIDELOAD_SOURCE_TEMPLATE")
keystore=$(realpath -e -- "$SIDELOAD_KEYSTORE")
for input in "$release_template" "$source_template" "$keystore"; do
    [[ -f $input && -s $input && $input != "$root/"* ]] || fail 'Templates and signing key must be private files outside the engine worktree.'
done
ANDROID_HOME=$(realpath -e -- "$ANDROID_HOME")
JAVA_HOME=$(realpath -e -- "$JAVA_HOME")
export ANDROID_HOME JAVA_HOME PATH="$JAVA_HOME/bin:$PATH"
build_tools="$ANDROID_HOME/build-tools/36.1.0"
for exe in "$JAVA_HOME/bin/java" "$build_tools/"{aapt,aapt2,apksigner,zipalign}; do
    [[ -x $exe ]] || fail "Required executable not found: $exe"
done
godot=${GODOT:-godot}
godot_version=$("$godot" --version)
[[ $godot_version == 4.7.2.stable || $godot_version == 4.7.2.stable.* ]] || fail 'This export requires Godot 4.7.2 stable.'

parent=$(dirname -- "$out")
mkdir -p -- "$parent"
stage=$(mktemp -d -- "$parent/.android-sideload.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' HUP INT TERM
project="$stage/project"
export XDG_CONFIG_HOME="$stage/config" XDG_DATA_HOME="$stage/data" XDG_CACHE_HOME="$stage/cache" TMPDIR="$stage/tmp"
templates="$XDG_DATA_HOME/godot/export_templates/4.7.2.stable"
mkdir -p -- "$project/android/build" "$templates" "$XDG_CONFIG_HOME/godot" "$XDG_CACHE_HOME/godot" "$TMPDIR" "$stage/output"
cp -- "$release_template" "$templates/android_release.apk"
cp -- "$source_template" "$templates/android_source.zip"


# Recreate the stock Gradle template on every build; only authored overrides
# belong in a fresh checkout.
unzip -q "$source_template" -d "$project/android/build"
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
    /usr/bin/find . -maxdepth 1 -type f \( -name '*.gd' -o -name '*.gd.uid' \) -exec cp --parents -t "$project" -- {} +
    /usr/bin/find formats shaders view world \
        \( -type d \( -name '.*' -o -name data -o -name retail -o -name install -o -name tmp -o -name export \
        -o -name assets -o -name cache -o -name donotpublish -o -name vendor -o -name graft \
        -o -name analysis -o -name decomp -o -name captures -o -name traces \) -prune \) -o \
        -type f \( -name '*.gd' -o -name '*.gdshader' -o -name '*.uid' -o -name '*.tscn' -o -name '*.tres' \) \
        -exec cp --parents -t "$project" -- {} +
    cp --parents -t "$project" -- android/.build_version android/build/build.gradle \
        android/build/src/main/AndroidManifest.xml
    /usr/bin/find android/build/src/main/java/com/godot/game/updater -type f -name '*.kt' \
        -exec cp --parents -t "$project" -- {} +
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

sed -i "s|^version/code=.*|version/code=$version_code|; s|^version/name=.*|version/name=\"$version_name\"|" \
    "$project/export_presets.cfg"

run_godot() {
    local phase=$1
    shift
    local log="$stage/$phase.log"
    "$@" > "$log" 2>&1 || { tail -n 100 "$log" >&2; fail "Godot $phase failed."; }
    if grep -nE '^(SCRIPT ERROR:|ERROR:)' "$log" >&2; then fail "Godot $phase logged errors."; fi
}
run_godot import xvfb-run -d "$godot" --editor --path "$project" --import
run_godot export "$godot" --headless --path "$project" --export-release "Android Sideload" "$stage/unsigned.apk"
[[ -s $stage/unsigned.apk ]] || fail 'The gradle export produced no APK.'

apk="$stage/output/OpenHeilig-Sideload-$version_code.apk"
"$build_tools/zipalign" -f -P 16 4 "$stage/unsigned.apk" "$stage/aligned.apk"
SIDELOAD_KEYSTORE_PASS=$keystore_pass SIDELOAD_KEY_PASS=$key_pass \
"$build_tools/apksigner" sign --ks "$keystore" --ks-key-alias "$key_alias" \
    --ks-pass env:SIDELOAD_KEYSTORE_PASS --key-pass env:SIDELOAD_KEY_PASS --v4-signing-enabled false \
    --out "$apk" "$stage/aligned.apk"
"$build_tools/apksigner" verify --verbose "$apk"
"$build_tools/zipalign" -c -P 16 4 "$apk"
"$build_tools/aapt2" dump badging "$apk" > "$stage/badging"
"$build_tools/aapt" dump xmltree "$apk" AndroidManifest.xml > "$stage/manifest"
if ! grep -Fq "package: name='org.openheilig.game' " "$stage/badging" ||
        ! grep -Fxq "native-code: 'arm64-v8a'" "$stage/badging" ||
        ! grep -Fxq "minSdkVersion:'24'" "$stage/badging" ||
        grep -Fq 'application-debuggable' "$stage/badging"; then
    fail 'Unexpected Android package metadata.'
fi
grep -Fq 'android.permission.REQUEST_INSTALL_PACKAGES' "$stage/manifest" || fail 'Missing install permission.'
grep -Fq 'com.godot.game.updater.UpdaterService' "$stage/manifest" || fail 'Missing updater service.'
grep -Fq 'com.godot.game.updater.InstallResultReceiver' "$stage/manifest" || fail 'Missing installer callback receiver.'
grep -Fq 'org.godotengine.plugin.v2.OpenHeiligUpdater' "$stage/manifest" || fail 'Missing updater plugin registration.'
grep -Fq 'android.permission.FOREGROUND_SERVICE_DATA_SYNC' "$stage/manifest" || fail 'Missing foreground transfer permission.'
unzip -p "$apk" classes.dex | grep -aF 'com/godot/game/updater/Controller' >/dev/null \
    || fail 'The updater classes are missing from the APK payload.'

(cd -- "$stage/output" && sha256sum "$(basename "$apk")" > SHA256SUMS)
mv -nT -- "$stage/output" "$out"
[[ ! -e $stage/output ]] || fail 'The output move did not complete cleanly.'
printf 'Verified private sideload build: %s/%s\n' "$out" "$(basename "$apk")"
