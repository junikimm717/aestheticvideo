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
from utils import reset, ghash, reverse_bits, aes_ctr, aes128_encrypt, TAG_MASK_COUNTER, full_aes


test_file = os.path.basename(__file__).replace(".py", "")

# Must be exactly the same as the verilog!!
AES_DELAY = 11
GHASH_DELAY = 1
NUM_F_BLOCKS = 5

# aes is the only bottleneck, but we compute AES_K(J0) last
PIPELINE_DELAY = 1 + AES_DELAY


def send_data(dut, data, is_hash, tlast):
    dut.up_data.value = data
    dut.up_is_hash.value = is_hash 
    dut.up_tlast.value = tlast
    dut.up_valid.value = 1

def sample(dut):
    return (
        dut.data_out.value, 
        dut.out_is_G_block.value, 
        dut.out_ghash_correct.value, 
        dut.tlast.value
    )

def check_beats(data, beats):
    # check all the data
    for i in range(len(data)-1):
        dout, is_g, correct, tlast = beats[i]
        assert dout == data[i]
        assert is_g == 0

    dout, is_g, correct, tlast = beats[-1]
    assert is_g == 1 
    # NOT part of spec technically but is very helpful for debugging
    assert correct == 1

#TODO: a test for tlast
@cocotb.test()
async def test_decryptor(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    secret = getrandbits(128)
    data = [getrandbits(128) for i in range(NUM_F_BLOCKS)]
    data = [i for i in range(NUM_F_BLOCKS)]
    nonce = getrandbits(96)
    encrypted_blocks = full_aes(secret, data, nonce)

    dut.up_valid.value = 0
    dut.up_data.value = 0
    dut.up_is_hash.value = 0
    dut.up_tlast.value = 0
    dut.down_ready.value = 0
    dut.secret.value = secret
    dut.hash_secret.value = aes128_encrypt(secret, 0)
    await reset(dut.rst, dut.clk)

    # we need to trigger the detector to actually start
    dut.up_is_hash.value = 1
    dut.up_valid.value = 1
    await ClockCycles(dut.clk, 1)

    # one slot per cycle, each comes out PIPELINE_DELAY cycles later.
    # if we're computing a mask, that slot should hold upstream off for a cycle and never come out.
    dut.down_ready.value = 1
    beats = []
    for i in range(len(encrypted_blocks) + PIPELINE_DELAY - 1):
        if i < len(encrypted_blocks):
            send_data(dut, encrypted_blocks[i], i == len(encrypted_blocks)-1, 0)
        else:
            dut.up_valid.value = 0
            dut.up_is_hash.value = 0

        await ClockCycles(dut.clk, 1)
        assert dut.ready.value == 1
        print(i)
        if i >= PIPELINE_DELAY:
            assert dut.valid.value == 1
            beats.append(sample(dut))
        else:
            assert dut.valid.value == 0
    await ClockCycles(dut.clk, 1)
    assert dut.valid.value == 0
    check_beats(data, beats)
    return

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
        proj_path / "hdl" / "decryptor.sv",
    ]
    build_test_args = ["-Wall"]
    parameters = {"NUM_F_BLOCKS": NUM_F_BLOCKS}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "decryptor"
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
