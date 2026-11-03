#!/bin/sh

set -eu

DIR="$(realpath "$(dirname "$0" )" )"

cd "$DIR/.."

openFPGALoader -b arty_s7_50 ./obj/receiver/final.bit
