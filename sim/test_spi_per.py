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
test_file = os.path.basename(__file__).replace(".py","")

# utility function to reverse bits:
def reverse_bits(n,size):
    reversed_n = 0
    for i in range(size):
        reversed_n = (reversed_n << 1) | (n & 1)
        n >>= 1
    return reversed_n


@cocotb.test()
async def test_a(dut):
    """cocotb test for the SPI module"""
    dut._log.info("Starting...")
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    cocotb.start_soon(Clock(dut.dclk, 100, unit="ns").start())
    dut._log.info("Holding reset...")
    dut.rst.value = 1
    dut.down_ready.value = 1
    dut.cs.value = 1
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 3)

    # set CS low and set COPIs on falling edges of dclk
    dut.cs.value = 0 
    dut.copi.value = 0b11110
    await  FallingEdge(dut.dclk)
    assert dut.ready.value == 0
    dut.copi.value = 0b00110
    await  FallingEdge(dut.dclk)
    assert dut.ready.value == 0
    dut.copi.value = 0b01111
    await  FallingEdge(dut.dclk)
    assert dut.ready.value == 0
    dut.copi.value = 0b010101

    # check for single-cycle valid high right after next falling edge of dclk
    await  FallingEdge(dut.dclk)
    dut.cs.value = 1 # controller will set cs high here
    assert dut.data_out_valid.value == 0
    await  FallingEdge(dut.clk)
    assert dut.data_out_valid.value == 1
    assert dut.data_out.value == 0xABCDE
    await FallingEdge(dut.clk)
    assert dut.data_out_valid.value == 0
    assert dut.ready.value == 1



    

def spi_per_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "spi.sv"]
    build_test_args = ["-Wall"]
    parameters = {'DATA_WIDTH': 20, 'NUM_COPI_WIRES':5, 'DATA_CLK_PERIOD': 10}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "spi_per"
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
    spi_per_runner()