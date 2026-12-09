#!/bin/sh

set -eu

DIR="$(realpath "$(dirname "$0" )" )"

cd "$DIR/.."

# catch key mismatches before we start panicking
./scripts/prepare_secret.sh receiver

OUT=dist/sender_ecc
mkdir -p "$OUT"
rm -rf "$OUT/hdl" "$OUT/xdc" "$OUT/data" "$OUT/sender_ecc.tcl"
cp -r hdl xdc data sender_ecc.tcl "$OUT/"

cd "$OUT"
lab-bc build ./ sender_ecc.tcl
