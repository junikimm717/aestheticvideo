import cocotb
import os
import random
import sys
from math import log
import logging
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import (
    Timer,
    ClockCycles,
    RisingEdge,
    FallingEdge,
    ReadOnly,
    with_timeout,
)
from cocotb.utils import get_sim_time as gst
from cocotb_tools.runner import get_runner
from random import getrandbits
from utils import reset, ghash, reverse_bits, aes_ctr, aes128_encrypt


test_file = os.path.basename(__file__).replace(".py", "")

# Must be exactly the same as the verilog!!
AES_DELAY = 11
GHASH_DELAY = 1
NUM_F_BLOCKS = 5
TAG_MASK_COUNTER = 0xFFFFFFFF

# siggen stage + aes + ghash
PIPELINE_DELAY = 1 + AES_DELAY + GHASH_DELAY


def make_slots(blocks):
    slots = []
    for i, b in enumerate(blocks):
        # extra slot if you need to have the mask get processed first.
        if i % NUM_F_BLOCKS == 0:
            slots.append(None)
        slots.append(b)
    return slots


def drive_slot(dut, slots, i):
    drive(dut, slots[i] if slots[i] is not None else slots[i + 1])


def make_blocks(rows):
    return [(getrandbits(128), getrandbits(1)) for _ in range(rows * NUM_F_BLOCKS)]


def drive(dut, block):
    data, tlast = block
    dut.up_data.value = data
    dut.up_tlast.value = tlast
    dut.up_valid.value = 1


def sample(dut):
    # fin, tag, nonce, counter, tlast!!
    return (
        int(dut.fin.value),
        int(dut.ghash.value),
        int(dut.nonce.value),
        int(dut.counter.value),
        int(dut.tlast.value),
    )


def check_beats(secret, blocks, beats, seen_nonces):
    # diff aes and ghash against what we have in software.
    assert len(beats) == len(blocks)
    # same bit flip as test_ghash, because we need to reverse everything!
    ghash_key = reverse_bits(aes128_encrypt(secret, 0), 128)

    for r in range(0, len(blocks), NUM_F_BLOCKS):
        row = beats[r : r + NUM_F_BLOCKS]
        nonce = row[0][2]

        # reusing a nonce under the same key reuses the keystream!!
        assert nonce not in seen_nonces
        seen_nonces.add(nonce)

        # the decryptor hashes NFFF...F
        hashed = [nonce << 32]
        # the mask is the aes output for the nonce with the reserved counter.
        mask = aes_ctr(secret, nonce, TAG_MASK_COUNTER, 0)
        for i, (fin, tag, beat_nonce, counter, tlast) in enumerate(row):
            data, expected_tlast = blocks[r + i]
            assert beat_nonce == nonce
            assert counter == i
            assert tlast == expected_tlast
            assert fin == aes_ctr(secret, nonce, counter, data)

            hashed.append(fin)
            # TODO: implement this in actual decryptor too
            assert tag == reverse_bits(ghash(hashed, ghash_key), 128) ^ mask


async def run_stream(dut, blocks):
    # random gaps and random stalls
    beats = []
    sent = 0
    driving = False
    for _ in range(100 * len(blocks) + 100):
        if len(beats) == len(blocks):
            break

        dut.down_ready.value = int(random.random() < 0.6)
        # once up_valid is high it has to stay high until we get accepted.
        if not driving:
            if sent < len(blocks) and random.random() < 0.7:
                drive(dut, blocks[sent])
                driving = True
            else:
                dut.up_valid.value = 0

        await ClockCycles(dut.clk, 1)

        if driving and dut.ready.value == 1:
            sent += 1
            driving = False
        if dut.valid.value == 1 and dut.down_ready.value == 1:
            beats.append(sample(dut))

    assert sent == len(blocks)
    return beats


@cocotb.test()
async def test_encryptor(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    secret = getrandbits(128)
    seen_nonces = set()

    dut.up_valid.value = 0
    dut.up_data.value = 0
    dut.up_tlast.value = 0
    dut.down_ready.value = 0
    dut.secret.value = secret
    dut.hash_secret.value = aes128_encrypt(secret, 0)
    await reset(dut.rst, dut.clk)

    # one slot per cycle, each comes out PIPELINE_DELAY cycles later.
    # if we're computing a mask, that slot should hold upstream off for a cycle and never come out.
    dut.down_ready.value = 1
    blocks = make_blocks(3)
    slots = make_slots(blocks)
    beats = []
    for i in range(len(slots) + PIPELINE_DELAY):
        if i < len(slots):
            drive_slot(dut, slots, i)
        else:
            dut.up_valid.value = 0
        await ClockCycles(dut.clk, 1)
        assert dut.ready.value == (i >= len(slots) or slots[i] is not None)
        if i >= PIPELINE_DELAY and slots[i - PIPELINE_DELAY] is not None:
            assert dut.valid.value == 1
            beats.append(sample(dut))
        else:
            assert dut.valid.value == 0
    await ClockCycles(dut.clk, 1)
    assert dut.valid.value == 0
    check_beats(secret, blocks, beats, seen_nonces)

    # fill the pipeline, then stall it with junk on the inputs.
    # one slot past PIPELINE_DELAY, so the first real block is at the output.
    blocks = make_blocks(3)
    slots = make_slots(blocks)
    filled = PIPELINE_DELAY + 1
    for i in range(filled):
        drive_slot(dut, slots, i)
        await ClockCycles(dut.clk, 1)
    dut.down_ready.value = 0
    drive(dut, (getrandbits(128), 1))
    held = None
    for _ in range(5):
        await ClockCycles(dut.clk, 1)
        assert dut.valid.value == 1
        assert dut.ready.value == 0
        if held is None:
            held = sample(dut)
        assert sample(dut) == held

    # nothing should have moved or been lost, and the junk shouldn't show up.
    dut.down_ready.value = 1
    beats = []
    for i in range(len(slots) - 1):
        if filled + i < len(slots):
            drive_slot(dut, slots, filled + i)
        else:
            dut.up_valid.value = 0
        await ClockCycles(dut.clk, 1)
        if slots[i + 1] is not None:
            assert dut.valid.value == 1
            beats.append(sample(dut))
        else:
            assert dut.valid.value == 0
    await ClockCycles(dut.clk, 1)
    assert dut.valid.value == 0
    assert beats[0] == held
    check_beats(secret, blocks, beats, seen_nonces)

    # random gaps and stalls. rows should still come out perfect.
    blocks = make_blocks(8)
    beats = await run_stream(dut, blocks)
    dut.up_valid.value = 0
    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 2)
    assert dut.valid.value == 0
    check_beats(secret, blocks, beats, seen_nonces)


def test_runner():
    """Simulate the encryptor using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [
        proj_path / "hdl" / "constants.sv",
        proj_path / "hdl" / "utils.sv",
        proj_path / "hdl" / "evt_counter.sv",
        proj_path / "hdl" / "crypto_common.sv",
        proj_path / "hdl" / "encryptor.sv",
    ]
    build_test_args = ["-Wall"]
    parameters = {"NUM_F_BLOCKS": NUM_F_BLOCKS}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "encryptor"
    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel=hdl_toplevel,
        always=True,
        build_args=build_test_args,
        parameters=parameters,
        timescale=("1ns", "1ps"),
        waves=True,
    )
    run_test_args = []
    runner.test(
        hdl_toplevel=hdl_toplevel,
        test_module=test_file,
        test_args=run_test_args,
        waves=True,
    )


if __name__ == "__main__":
    test_runner()
