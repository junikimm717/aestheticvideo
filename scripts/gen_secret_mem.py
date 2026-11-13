#!/usr/bin/env python3

import argparse
import secrets
import sys
from pathlib import Path

SIM_DIR = Path(__file__).resolve().parent.parent / "sim"
sys.path.insert(0, str(SIM_DIR))
from utils import aes128_encrypt

parser = argparse.ArgumentParser()
parser.add_argument("--key", help="128-bit AES key in hex (random if not supplied)")
parser.add_argument("--out", type=Path, default=SIM_DIR.parent / "data" / "secret.mem")
args = parser.parse_args()

key = args.key
if not args.key:
    key = secrets.randbits(128)

# I think endianness is fine bc the hdl multiply will just use GCM's bit order.
hash_key = aes128_encrypt(key % (1 << 128), 0)

args.out.write_text(f"{key:032x}\n{hash_key:032x}\n")
print(f"wrote key to {args.out}")
