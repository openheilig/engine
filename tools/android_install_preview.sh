#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

fail() { printf '%s\n' "$*" >&2; exit 1; }
case $# in
    1) apk="$1/OpenHeilig-Preview.apk"; archive="$1/openheilig-retail.tar" ;;
    2) apk=$1; archive=$2 ;;
    *) fail "Usage: $0 KIT_DIR | APK RETAIL_TAR (with SHA256SUMS beside the APK)" ;;
esac
sums="$(dirname -- "$apk")/SHA256SUMS"
apk=$(realpath -e -- "$apk")
archive=$(realpath -e -- "$archive")
[[ -f $apk && -f $archive && -f $sums ]] || fail 'Expected the preview APK, checksum manifest and verified retail TAR.'
: "${ANDROID_HOME:?Set the Android SDK path}"
: "${JAVA_HOME:?Set the Java SDK path}"
ANDROID_HOME=$(realpath -e -- "$ANDROID_HOME")
JAVA_HOME=$(realpath -e -- "$JAVA_HOME")
export ANDROID_HOME JAVA_HOME PATH="$JAVA_HOME/bin:$PATH"
build_tools="$ANDROID_HOME/build-tools/37.0.0"
for exe in "$JAVA_HOME/bin/java" "$build_tools/"{aapt2,apksigner}; do
    [[ -x $exe ]] || fail "Required executable not found: $exe"
done
adb="$ANDROID_HOME/platform-tools/adb"
[[ -x $adb ]] || fail "Android Platform Tools missing: $adb"
pkg=org.openheilig.privatepreview

apk_digest=$(awk '$2 == "OpenHeilig-Preview.apk" && NF == 2 { print $1 }' "$sums")
checksum=$(sha256sum < "$apk")
[[ $apk_digest =~ ^[0-9a-f]{64}$ && ${checksum%% *} == "$apk_digest" ]] || fail 'Preview APK checksum mismatch.'
"$build_tools/apksigner" verify "$apk"
badging=$("$build_tools/aapt2" dump badging "$apk")
if ! grep -Eq "^package: name='org\.openheilig\.privatepreview' " <<< "$badging" ||
        ! grep -Fxq "native-code: 'arm64-v8a'" <<< "$badging" ||
        ! grep -Fxq "minSdkVersion:'24'" <<< "$badging" ||
        ! grep -Fxq 'application-debuggable' <<< "$badging"; then
    fail 'Not the private ARM64 preview APK.'
fi
if grep -Eq '^uses-permission' <<< "$badging"; then fail 'The preview must not request Android permissions.'; fi

device=(-d)
if [[ -n ${ANDROID_SERIAL:-} ]]; then device=(-s "$ANDROID_SERIAL"); fi
phone() { "$adb" "${device[@]}" "$@"; }
[[ $(phone get-state) == device ]] || fail 'Connect and authorize the phone; set ANDROID_SERIAL for Wi-Fi ADB.'
abi=$(phone shell -T getprop ro.product.cpu.abilist)
[[ ,$abi, == *,arm64-v8a,* ]] || fail "ARM64 Android required; device ABIs: $abi"
api=$(phone shell -T getprop ro.build.version.sdk)
if ! [[ $api =~ ^[1-9][0-9]{0,3}$ ]] || ((api < 24)); then
    fail 'Android 7.0 or newer required.'
fi
vulkan=$(phone shell -T pm list features | awk -F= '$1 == "feature:android.hardware.vulkan.version" { print $2 }')
if ! [[ $vulkan =~ ^[1-9][0-9]{0,9}$ ]] || ((vulkan < 4198400)); then
    fail 'Vulkan 1.1 or newer required for Forward+.'
fi

# Authenticate the retained, previously checked TAR before letting Android extract it.
archive_digest=${PREVIEW_RETAIL_SHA256:-}
if [[ -z $archive_digest ]]; then
    archive_digest=$(awk '$2 == "openheilig-retail.tar" && NF == 2 { print $1 }' "$sums")
fi
[[ $archive_digest =~ ^[0-9a-f]{64}$ ]] || fail 'Supply the verified retail archive SHA-256 via PREVIEW_RETAIL_SHA256 or the private kit manifest.'
checksum=$(sha256sum < "$archive")
[[ ${checksum%% *} == "$archive_digest" ]] || fail 'Retail TAR is not the verified preview archive.'
bytes=$(stat -c '%s' -- "$archive")
need_kib=$(( (bytes + 1023) / 1024 + 524288 ))

# Expansion belongs to the phone. Only the fixed package, hash and space estimate cross as arguments.
remote=$(cat <<'REMOTE'
set -eu
umask 077
retail=files/retail
[ ! -L files ] || { echo "Linked app files directory; left untouched." >&2; exit 1; }
mkdir -p files
complete() {
    for dir in bin pak world scripts templates movie mp3 font resource; do
        [ -d "$1/$dir" ] && [ ! -L "$1/$dir" ] || return 1
    done
    for file in sacred settings.cfg credits2.txt; do
        [ -f "$1/$file" ] && [ -s "$1/$file" ] && [ ! -L "$1/$file" ] || return 1
    done
}
if [ -e "$retail" ] || [ -L "$retail" ]; then
    marker="$retail/.openheilig-package"
    if [ ! -L "$retail" ] && [ -f "$marker" ] && [ ! -L "$marker" ] &&
        [ "$(cat "$marker")" = "$1" ] && complete "$retail"; then
        echo "Retail data already installed."
        exit 0
    fi
    echo "Different or incomplete retail data exists; left untouched." >&2
    exit 1
fi
free=$(df -k . | awk "END {print \$4}")
[ "$free" -ge "$2" ] || { echo "Not enough app-private storage: need $2 KiB free." >&2; exit 1; }
lock=files/.openheilig-install-lock
mkdir "$lock" || { echo "Another data install is in progress." >&2; exit 1; }
stage=""
cleanup() {
    if [ -n "$stage" ]; then rm -rf -- "$stage"; fi
    rmdir "$lock"
}
trap cleanup EXIT
trap "exit 1" HUP INT TERM
[ ! -e "$retail" ] && [ ! -L "$retail" ] || { echo "Retail data already exists; left untouched." >&2; exit 1; }
stage=$(mktemp -d files/.retail-stage.XXXXXX)
echo "Copying private retail data to the selected phone."
toybox tar -xf - -C "$stage"
complete "$stage" || { echo "Retail data is incomplete." >&2; exit 1; }
printf "%s\n" "$1" > "$stage/.openheilig-package"
toybox mv -nT "$stage" "$retail"
[ ! -e "$stage" ] || { echo "Retail data already exists; left untouched." >&2; exit 1; }
stage=""
REMOTE
)
install_data() { phone shell -T "run-as $pkg sh -c '$remote' sh $archive_digest $need_kib" < "$archive"; }

# On upgrades, refuse mismatched retail data before changing the installed APK.
installed=$(phone shell -T pm list packages "$pkg")
if grep -Fxq "package:$pkg" <<< "$installed"; then
    install_data
    phone install -r "$apk"
else
    phone install -r "$apk"
    install_data
fi
phone shell -T am force-stop "$pkg"
launch=$(phone shell -T am start -W -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$pkg")
printf '%s\n' "$launch"
grep -Fxq 'Status: ok' <<< "$launch" || fail 'Android did not report a successful launcher start.'
