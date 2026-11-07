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
from utils import reset

from Crypto.Cipher import AES
from Crypto.Random import get_random_bytes

test_file = os.path.basename(__file__).replace(".py","")

def get_tag(key: bytes, plaintext: bytes) -> bytes:
    nonce = get_random_bytes(12)
    cipher = AES.new(key, AES.MODE_GCM, nonce=nonce)
    ciphertext, tag = cipher.encrypt_and_digest(plaintext)
    return tag

@cocotb.test()
async def test_tmds(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    # set all inputs to 0
    await reset(dut.rst, dut.clk)
    dut.en.value = 1
    await ReadOnly()
    assert dut.data_out.value == 0
    await ClockCycles(dut.clk, 1)

    data = [get_random_bytes(16) for _ in range(10)]
    key = get_random_bytes(16)
    key = bytes(16)
    dut.secret.value = int.from_bytes(key, byteorder='big')

    dut.data_in.value = int.from_bytes(d, byteorder='big')
    dut.data_in_valid.value = 1

    cur_data = bytes(0)
    for i, d in enumerate(data):
        await ClockCycles(dut.clk, 3)
        print('iter', i)
        cur_data += int.to_bytes(1)
        exp = get_tag(key, cur_data) 
        print(exp)
        print(d)
        dut.data_in.value = int.from_bytes(d, byteorder='big')
        dut.data_in_valid.value = 1
        async def cb():
            await ClockCycles(dut.clk, 2)
            await ReadOnly()
            assert dut.data_out.value.to_bytes(byteorder='big') == exp
        cocotb.start_soon(cb())
        await ClockCycles(dut.clk, 1)
        dut.data_in.valid = 0

    # should freeze if enable is low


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
    hdl_toplevel = "ghash"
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
