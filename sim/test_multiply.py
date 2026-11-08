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
from utils import reset, reverse_bits


test_file = os.path.basename(__file__).replace(".py","")

@cocotb.test()
async def test_multiply(dut):
    # supposedly this is a standard test
    dut.X.value = reverse_bits(0x53, 8)
    dut.Y.value = reverse_bits(0xCA, 8)

    await Timer(10, 'ns')
    await ReadOnly()
    print(dut.Z.value)
    print(dut.V.value)
    assert dut.out.value == reverse_bits(0x01, 8)

    await Timer(10, 'ns')
    dut.X.value = reverse_bits(0x57, 8)
    dut.Y.value = reverse_bits(0x83, 8)

    await Timer(10, 'ns')
    await ReadOnly()
    print(dut.Z.value)
    print(dut.V.value)
    assert dut.out.value == reverse_bits(0xc1, 8)



def test_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "crypto_common.sv"]
    build_test_args = ["-Wall"]
    parameters = {'WIDTH': 8, 'POLY': 0b1101_1000} 
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "multiply"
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
