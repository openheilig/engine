#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 NEW_STAGE_DIRECTORY" >&2
    exit 2
fi

prototype=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
engine=$(CDPATH= cd -- "$prototype/../.." && pwd)
stage=$1
mkdir -- "$stage"
mkdir -- "$stage/formats"
cp -- "$prototype/project.godot" "$prototype/export_presets.cfg" \
    "$prototype/main.tscn" "$prototype/probe.gd" "$stage/"
for reader in common pak sectors world; do
    cp -- "$engine/formats/$reader.gd" "$stage/formats/"
done
