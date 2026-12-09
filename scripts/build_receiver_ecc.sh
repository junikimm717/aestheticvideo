#!/bin/sh

set -eu

DIR="$(realpath "$(dirname "$0" )" )"

cd "$DIR/.."

# check against sender build to catch key mismatch
./scripts/prepare_secret.sh sender

OUT=dist/receiver_ecc
mkdir -p "$OUT"
rm -rf "$OUT/hdl" "$OUT/xdc" "$OUT/data" "$OUT/receiver_ecc.tcl"
cp -r hdl xdc data receiver_ecc.tcl "$OUT/"

cd "$OUT"
lab-bc build ./ receiver_ecc.tcl
