#!/bin/sh

set -eu

DIR="$(realpath "$(dirname "$0" )" )"

cd "$DIR/.."

PERIODS="9.0 8.5 8.25 8.125 8.0 7.875 7.75 7.625 7.5"

KEY=dist/receiver/data/secret.mem
if [ ! -e "$KEY" ]; then
    KEY=data/secret.mem
    [ -e "$KEY" ] || ./scripts/gen_secret_mem.py
fi
echo "using key $KEY"

for p in $PERIODS; do
    OUT="dist/sender_$p"
    rm -rf "$OUT"
    mkdir -p "$OUT"
    cp -r hdl xdc data sender.tcl "$OUT/"
    cp "$KEY" "$OUT/data/secret.mem"

    sed -i '' "/\`ifdef SENDER/,/\`else/ s/PIPELINE_CLK_OUT_DIV = [0-9.]*;/PIPELINE_CLK_OUT_DIV = $p;/" "$OUT/hdl/constants.sv"
    grep -A1 '`ifdef SENDER' "$OUT/hdl/constants.sv" | grep -q "OUT_DIV = $p;"

    echo "=== building $OUT"
    (cd "$OUT" && lab-bc build ./ sender.tcl) || echo "=== $OUT failed"
done
