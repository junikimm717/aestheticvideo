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
test_file = os.path.basename(__file__).replace(".py","")

async def reset(rst,clk):
    """ Helper function to issue a reset signal to our module """
    rst.value = 1
    await ClockCycles(clk,3)
    rst.value = 0
    await ClockCycles(clk,2)

def reverse_bits(n,size):
    reversed_n = 0
    for i in range(size):
        reversed_n = (reversed_n << 1) | (n & 1)
        n >>= 1
    return reversed_n

@cocotb.test()
async def test_tmds(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    # set all inputs to 0
    data = 0xABCD_EF12
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    dut.rst.value = 0
    reversed = reverse_bits(data, 32)
    dut.din_valid.value = 1
    for i in range(32):
        dut.din.value = reversed % 2
        reversed >>= 1
        await ClockCycles(dut.clk, 1)
        print(dut.dout.value)



def test_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "crc32_mpeg2.sv"]
    build_test_args = ["-Wall"]
    """
    parameters = {'ACTIVE_H_PIXELS': 5, 'ACTIVE_LINES':3,
                  'H_BACK_PORCH':1,'H_SYNC_WIDTH':2, 'H_FRONT_PORCH':1,
                  'V_FRONT_PORCH':1,'V_BACK_PORCH':1,'FPS':60, "V_SYNC_WIDTH":2} 
    """
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "crc32_mpeg2"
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
