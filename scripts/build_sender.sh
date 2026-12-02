#!/bin/sh

set -eu

DIR="$(realpath "$(dirname "$0" )" )"

cd "$DIR/.."

# catch key mismatches before we start panicking
./scripts/prepare_secret.sh receiver

OUT=dist/sender
mkdir -p "$OUT"
rm -rf "$OUT/hdl" "$OUT/xdc" "$OUT/data" "$OUT/sender.tcl"
cp -r hdl xdc data sender.tcl "$OUT/"

cd "$OUT"
sudo lab-bc build ./ sender.tcl
