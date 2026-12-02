#!/usr/bin/env bash

set -eu

DIR="$(realpath "$(dirname "$0" )" )"
OUT="$(realpath "$DIR/../dist/receiver")"

ARG="$(echo "${1:-}" | tr '[:upper:]' '[:lower:]')"
USB_ID=""
USB_SAVE="$OUT/usb_id"
if test -z "$ARG"; then
  USB_ID="$(cat "$USB_SAVE" 2>/dev/null || true)"
  if ! test -z "$USB_ID"; then
    echo "Using USB ID $USB_ID from $USB_SAVE ..."
  fi
else
  case "$ARG" in
    juni|16|0x16|j)
      USB_ID="8874292302E8"
      ;;
    eric|rice|64|0x64|e|r)
      USB_ID="88742923009F"
      ;;
    srinivas|sarun|65|0x65|s)
      USB_ID="887429230199"
      ;;
    *)
      echo "Unknown board '$ARG' (use juni, eric or sarun)" >&2
      exit 1
      ;;
  esac
  if ! test -z "$USB_ID"; then
    echo "Saving USB ID $USB_ID for future default use into $USB_SAVE ..."
    echo "$USB_ID" > "$USB_SAVE"
  fi
fi


cd "$DIR/.."

set -x
if ! test -z "$USB_ID"; then
  openFPGALoader -b arty_s7_50 --ftdi-serial "$USB_ID" "$OUT/obj/final.bit"
else
  openFPGALoader -b arty_s7_50 "$OUT/obj/final.bit"
fi
set +x
