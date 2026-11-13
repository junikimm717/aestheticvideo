#!/bin/sh

set -eu

cd "$(realpath "$(dirname "$0")")/.."

OTHER="$1"
KEY=data/secret.mem
OTHER_KEY="dist/$OTHER/data/secret.mem"

[ -e "$KEY" ] || ./scripts/gen_secret_mem.py

if [ -e "$OTHER_KEY" ] && ! cmp -s "$KEY" "$OTHER_KEY"; then
    echo "WARNING: the last $OTHER build used a different key than $KEY." >&2
    echo "The boards can't talk to each other until $OTHER is rebuilt with this key." >&2
    printf "Build anyway? [y/N] " >&2
    if ! read -r answer 2>/dev/null </dev/tty; then
        answer=""
        echo >&2
    fi
    case "$answer" in
        y | Y | yes) ;;
        *)
            echo "Aborting." >&2
            exit 1
            ;;
    esac
fi
