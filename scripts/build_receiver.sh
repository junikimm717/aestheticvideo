#!/bin/sh

set -eu

DIR="$(realpath "$(dirname "$0" )" )"

cd "$DIR/.."

OUT=dist/receiver
mkdir -p "$OUT"
rm -rf "$OUT/hdl" "$OUT/xdc" "$OUT/data" "$OUT/receiver.tcl"
cp -r hdl xdc data receiver.tcl "$OUT/"

cd "$OUT"
lab-bc build ./ receiver.tcl
