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
    dut._log.info("Holding reset...")
    dut.rst.value = 1
    dut.data_in_valid.value = 0
    dut.data_in.value = 0xABCDE # 10101 | 01111 | 00110 | 11110
    dut.receiver_ready.value = 1
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut._log.info("Setting data_in_valid")
    dut.data_in_valid.value = 1
    await ClockCycles(dut.clk, 1,rising=False)
    dut.data_in.value = 0x12345 # change data in, shouldn't affect anything

    assert dut.num_transactions.value == 0
    assert dut.is_transmitting.value == 1
    assert dut.cs.value == 0
    assert dut.ready.value == 0
    assert dut.dclk.value == 0
    assert dut.copi.value == 0b11110

    await ClockCycles(dut.clk, 5,rising=False)
    dut.data_in.value = 0x67676 # change data in, shouldn't affect anything
    assert dut.num_transactions.value == 1
    assert dut.is_transmitting.value == 1
    assert dut.cs.value == 0
    assert dut.ready.value == 0
    assert dut.dclk.value == 1
    assert dut.copi.value == 0b11110
    await ClockCycles(dut.clk, 10,rising=False)
    dut.data_in.value = 0x54321 # change data in, shouldn't affect anything
    assert dut.num_transactions.value == 2
    assert dut.is_transmitting.value == 1
    assert dut.cs.value == 0
    assert dut.ready.value == 0
    assert dut.dclk.value == 1
    assert dut.copi.value == 0b00110
    await ClockCycles(dut.clk, 10,rising=False)
    dut.data_in.value = 0x76767 # change data in, shouldn't affect anything
    assert dut.num_transactions.value == 3
    assert dut.is_transmitting.value == 1
    assert dut.cs.value == 0
    assert dut.ready.value == 0
    assert dut.dclk.value == 1
    assert dut.copi.value == 0b01111
    await ClockCycles(dut.clk, 10,rising=False)
    assert dut.num_transactions.value == 4
    assert dut.is_transmitting.value == 1
    assert dut.cs.value == 0
    assert dut.ready.value == 0
    assert dut.dclk.value == 1
    assert dut.copi.value == 0b10101
    dut.data_in_valid.value = 0 # set data_in_valid back to 0
    # done
    await ClockCycles(dut.clk, 5,rising=False)
    assert dut.is_transmitting.value == 0
    assert dut.cs.value == 1
    assert dut.ready.value == 1
    assert dut.dclk.value == 0

    dut.data_in_valid.value = 1
    dut.receiver_ready.value = 0 # nothing should start
    dut.data_in.value = 0xFFFFF
    for _ in range(20):
        await ClockCycles(dut.clk, 1,rising=False)
        assert dut.ready.value == 0
        assert dut.is_transmitting.value == 0
        assert dut.cs.value == 1
        assert dut.copi.value == 0b10101
        await ClockCycles(dut.clk, 1,rising=False)

    dut.receiver_ready.value = 1 # now it should start transmitting 0xFFFFF
    await ClockCycles(dut.clk, 10,rising=False)
    assert dut.is_transmitting.value == 1
    assert dut.cs.value == 0
    assert dut.ready.value == 0
    assert dut.copi.value == 0b11111



    

def spi_con_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "spi.sv"]
    build_test_args = ["-Wall"]
    parameters = {'DATA_WIDTH': 20, 'NUM_COPI_WIRES':5, 'DATA_CLK_PERIOD': 10}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "spi_con"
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
    spi_con_runner()