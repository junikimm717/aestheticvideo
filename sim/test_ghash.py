import cocotb
import os
import random
import sys
from math import log
import logging
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import Timer, ClockCycles, RisingEdge, FallingEdge, ReadOnly,with_timeout
from cocotb.utils import get_sim_time as gst
from cocotb_tools.runner import get_runner
from random import getrandbits
from utils import reset, ghash, reverse_bits

from Crypto.Cipher import AES
from Crypto.Random import get_random_bytes

test_file = os.path.basename(__file__).replace(".py","")

@cocotb.test()
async def test_ghash(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    # set all inputs to 0
    await reset(dut.rst, dut.clk)
    dut.en.value = 1
    dut.restart.value = 0
    dut.seed.value = 0
    await ReadOnly()
    assert dut.data_out.value == 0
    await ClockCycles(dut.clk, 1)

    data = [int.from_bytes(get_random_bytes(16), byteorder='big') for _ in range(10)]
    key = get_random_bytes(16)
    key = int.from_bytes(key, byteorder='big')
    dut.secret.value = reverse_bits(key, 128)

    for i, d in enumerate(data):
        await ClockCycles(dut.clk, 3)
        print('iter', i)

        dut.data_in.value = d
        dut.data_in_valid.value = 1
        await ClockCycles(dut.clk, 1)
        dut.data_in_valid.value = 0

        async def cb(i):
            await ClockCycles(dut.clk, 1)
            await ReadOnly()
            exp = reverse_bits(ghash(data[:i+1], key), 128)
            print('expected', exp)
            assert dut.data_out.value == exp
        cocotb.start_soon(cb(i))

    await ClockCycles(dut.clk, 4)
    # should freeze if enable is low

    await reset(dut.rst, dut.clk)

    data = [int.from_bytes(get_random_bytes(16), byteorder='big') for _ in range(10)]
    key = get_random_bytes(16)
    key = int.from_bytes(key, byteorder='big')
    dut.secret.value = reverse_bits(key, 128)

    for i, d in enumerate(data):
        await ClockCycles(dut.clk, 3)
        print('iter', i)

        dut.data_in.value = d
        dut.data_in_valid.value = 1
        dut.en.value = 0 # pull low
        await ClockCycles(dut.clk, 1)
        dut.en.value = 1 # pull low
        await ClockCycles(dut.clk, 1)
        dut.data_in_valid.value = 0

        async def cb(i):
            await ClockCycles(dut.clk, 1)
            await ReadOnly()
            exp = reverse_bits(ghash(data[:i+1], key), 128)
            print('expected', exp)
            assert dut.data_out.value == exp
        cocotb.start_soon(cb(i))

    await ClockCycles(dut.clk, 4)

def test_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "crypto_common.sv"]
    build_test_args = ["-Wall"]
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "ghasher"
    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel=hdl_toplevel,
        always=True,
        build_args=build_test_args,
        parameters=parameters,
        timescale = ('1ns','1ps'),
        waves=True
    )
    run_test_args = []
    runner.test(
        hdl_toplevel=hdl_toplevel,
        test_module=test_file,
        test_args=run_test_args,
        waves=True
    )

if __name__ == "__main__":
    test_runner()
