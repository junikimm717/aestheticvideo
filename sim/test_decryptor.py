import cocotb
import os
import random
import sys
import random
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
from utils import reset, aes128_encrypt, full_aes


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

def clear_inputs(dut, secret):
    dut.up_valid.value = 0
    dut.up_data.value = 0
    dut.up_is_hash.value = 0
    dut.up_tlast.value = 0
    dut.down_ready.value = 0
    dut.secret.value = secret
    dut.hash_secret.value = aes128_encrypt(secret, 0)


def check_beats(data, beats, tlasts, ghash_correct, check_data=True, stall_len=0):
    assert len(beats) == len(data) + 1
    if check_data:
        for i in range(len(data)-1):
            dout, is_g, correct, tlast = beats[i]
            assert dout == data[i]
            assert tlast == tlasts[i]
            assert is_g == 0

    dout, is_g, correct, tlast = beats[-1]
    assert is_g == 1 
    assert correct == ghash_correct

async def drive(dut, encrypted_blocks, tlasts):
    tlasts.append(0)
    beats = []
    for i in range(len(encrypted_blocks) + PIPELINE_DELAY - 1):
        if i < len(encrypted_blocks):
            send_data(dut, encrypted_blocks[i], i == len(encrypted_blocks)-1, tlasts[i-1])
        else:
            dut.up_valid.value = 0
            dut.up_is_hash.value = 0

        await ClockCycles(dut.clk, 1)
        assert dut.ready.value == 1
        if i >= PIPELINE_DELAY:
            assert dut.valid.value == 1
            beats.append(sample(dut))
        else:
            assert dut.valid.value == 0
    await ClockCycles(dut.clk, 1)
    assert dut.valid.value == 0
    return beats

async def drive_with_stall(dut, encrypted_blocks, tlasts, stall_len):
    beats = []
    for i in range(len(encrypted_blocks) + PIPELINE_DELAY - 1 + stall_len):
        if i < len(encrypted_blocks):
            send_data(dut, encrypted_blocks[i], i == len(encrypted_blocks)-1, tlasts[i])
        elif i < len(encrypted_blocks) + stall_len:
            dut.down_ready.value = 0
            dut.up_data.value = getrandbits(128)
        else:
            dut.down_ready.value = 1
            dut.up_valid.value = 0
            dut.up_is_hash.value = 0

        await ClockCycles(dut.clk, 1)
        assert dut.ready.value == 1
        if PIPELINE_DELAY <= i <= PIPELINE_DELAY + len(encrypted_blocks) - 2:
            assert dut.valid.value == 1
            beats.append(sample(dut))
        else:
            assert dut.valid.value == 0
    await ClockCycles(dut.clk, 1)
    assert dut.valid.value == 0
    return beats

@cocotb.test()
async def test_decryptor(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    secret = getrandbits(128)
    data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
    tlasts = [random.randint(0, 1) for _ in range(NUM_F_BLOCKS + 2)]
    nonce = getrandbits(96)
    encrypted_blocks = full_aes(secret, data, nonce)

    clear_inputs(dut, secret)
    await reset(dut.rst, dut.clk)

    # we need to trigger the detector to actually start
    dut.up_is_hash.value = 1
    dut.up_valid.value = 1

    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    beats = await drive(dut, encrypted_blocks, tlasts)
    check_beats(data, beats, tlasts, 1)

    # same thing again!
    secret = getrandbits(128)
    data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
    tlasts = [random.randint(0, 1) for _ in range(NUM_F_BLOCKS + 2)]
    nonce = getrandbits(96)
    encrypted_blocks = full_aes(secret, data, nonce)

    clear_inputs(dut, secret)

    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    beats = await drive(dut, encrypted_blocks, tlasts)
    check_beats(data, beats, tlasts, 1)

    # now we do the same thing, but with a bit flip in the ghash...
    secret = getrandbits(128)
    data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
    tlasts = [random.randint(0, 1) for _ in range(NUM_F_BLOCKS + 2)]
    nonce = getrandbits(96)
    encrypted_blocks = full_aes(secret, data, nonce)
    encrypted_blocks[-1] ^= 1 << 67

    clear_inputs(dut, secret)

    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    beats = await drive(dut, encrypted_blocks, tlasts)
    check_beats(data, beats, tlasts, 0)

    # now we do the same thing, but with a bit flip in the data...
    secret = getrandbits(128)
    data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
    tlasts = [random.randint(0, 1) for _ in range(NUM_F_BLOCKS + 2)]
    nonce = getrandbits(96)
    encrypted_blocks = full_aes(secret, data, nonce)
    encrypted_blocks[2] ^= 1 << 5

    clear_inputs(dut, secret)

    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    beats = await drive(dut, encrypted_blocks, tlasts)
    check_beats(data, beats, tlasts, 0, check_data=False)

    # now, we check pipeline stalling
    secret = getrandbits(128)
    data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
    tlasts = [random.randint(0, 1) for _ in range(NUM_F_BLOCKS + 2)]
    nonce = getrandbits(96)
    encrypted_blocks = full_aes(secret, data, nonce)
    encrypted_blocks[2] ^= 1 << 5
    STALL_LEN = 5

    clear_inputs(dut, secret)

    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    beats = await drive_with_stall(dut, encrypted_blocks, tlasts, STALL_LEN)
    check_beats(data, beats, tlasts, 0, check_data=False, stall_len=STALL_LEN)

    # spam everything!!
    secret = getrandbits(128)
    clear_inputs(dut, secret)
    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    iters_remaining = 5
    expected = []
    for i in range(iters_remaining):
        dat_idx = 0
        tlast = 0
        data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
        expected.extend(data)
        expected.append(None)
        nonce = getrandbits(96)
        encrypted_blocks = full_aes(secret, data, nonce)
        while dat_idx < len(encrypted_blocks):
            send_data(dut, encrypted_blocks[dat_idx], dat_idx == NUM_F_BLOCKS + 1, tlast)
            await ClockCycles(dut.clk, 1)
            await ReadOnly()
            if dut.valid.value == 1 and dut.down_ready.value == 1:
                exp = expected.pop(0)
                if exp is not None:
                    assert dut.data_out.value == exp
            dat_idx += 1
            await Timer(1, "ns")

    # let stuff clear out properly
    await ClockCycles(dut.clk, 100)

    # spam everything with short stalls!
    secret = getrandbits(128)
    clear_inputs(dut, secret)
    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    iters_remaining = 10
    expected = []
    for i in range(iters_remaining):
        dat_idx = 0
        tlast = 0
        data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
        expected.extend(data)
        expected.append(None)
        nonce = getrandbits(96)
        encrypted_blocks = full_aes(secret, data, nonce)
        while dat_idx < len(encrypted_blocks):
            dut.down_ready.value = random.randint(0, 1)
            send_data(dut, encrypted_blocks[dat_idx], dat_idx == NUM_F_BLOCKS + 1, tlast)
            await ReadOnly()
            if dut.ready.value == 1:
                dat_idx += 1
            await ClockCycles(dut.clk, 1)
            async def cb():
                await ReadOnly()
                if dut.valid.value == 1 and dut.down_ready.value == 1:
                    exp = expected.pop(0)
                    if exp is not None:
                        assert dut.data_out.value == exp
            cocotb.start_soon(cb())

    # let stuff clear out properly
    await ClockCycles(dut.clk, 100)

    # spam everything with long stalls!
    secret = getrandbits(128)
    clear_inputs(dut, secret)
    dut.down_ready.value = 1
    await ClockCycles(dut.clk, 1)

    iters_remaining = 10
    expected = []
    time = 0
    for i in range(iters_remaining):
        dat_idx = 0
        tlast = 0
        data = [getrandbits(128) for _ in range(NUM_F_BLOCKS)]
        expected.extend(data)
        expected.append(None)
        nonce = getrandbits(96)
        encrypted_blocks = full_aes(secret, data, nonce)
        while dat_idx < len(encrypted_blocks):
            time += 1
            dut.down_ready.value = 1 if time % 100 == 0 else 0
            send_data(dut, encrypted_blocks[dat_idx], dat_idx == NUM_F_BLOCKS + 1, tlast)
            await ReadOnly()
            if dut.ready.value == 1:
                dat_idx += 1
            await ClockCycles(dut.clk, 1)
            async def cb():
                await ReadOnly()
                if dut.valid.value == 1 and dut.down_ready.value == 1:
                    exp = expected.pop(0)
                    if exp is not None:
                        assert dut.data_out.value == exp
            cocotb.start_soon(cb())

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
