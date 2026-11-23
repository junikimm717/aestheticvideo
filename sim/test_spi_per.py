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

def split(n, k, m): 
    # returns list of numbers,
    # formed by splitting n's digits in binary
    # into m pieces of length k
    # LSB first

    return [(n >> (k * i)) & ((1 << k) - 1) for i in range(m)]

def randomBinary(d):
    # returns random positive integer
    # with d digits in binary
    return random.randint(0, (1 << d)-1)


@cocotb.test()
@cocotb.parametrize(
    data_clk_period=[10, 2, 2.71]
)
async def test_a(dut, data_clk_period):
    """cocotb test for the SPI module"""

    DATA_WIDTH = int(dut.DATA_WIDTH.value)
    NUM_COPI_WIRES = int(dut.NUM_COPI_WIRES.value)
    DATA_CLK_PERIOD = float(data_clk_period)
    TOTAL_TRANSACTIONS = int(dut.TOTAL_TRANSACTIONS.value)
    
    for _ in range(1):
        n = randomBinary(DATA_WIDTH)
        chunks = split(n, NUM_COPI_WIRES, TOTAL_TRANSACTIONS)

        clk_task = cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
        dclk_task = cocotb.start_soon(Clock(dut.dclk, DATA_CLK_PERIOD*10, unit="ns").start())
        

        dut._log.info("Starting...")
        dut._log.info("Holding reset...")
        dut.rst.value = 1
        dut.down_ready.value = 1
        dut.cs.value = 1
        await ClockCycles(dut.clk, 3)
        await  FallingEdge(dut.clk)
        dut.rst.value = 0
        await ClockCycles(dut.clk, 3)

        # set CS low and set COPIs on falling edges of dclk
        await  FallingEdge(dut.dclk)
        dut.cs.value = 0 
        dut.copi.value = chunks[0]

        for i in range(1, TOTAL_TRANSACTIONS):
            await  FallingEdge(dut.dclk)
            assert dut.ready.value == 0
            dut.copi.value = chunks[i]

        # check for single-cycle valid high right after next falling edge of dclk
        await  FallingEdge(dut.dclk)
        dut.cs.value = 1 # controller will set cs high here
        assert dut.data_out_valid.value == 0

        # time for receiver to notice falling edge edge and react to it
        await  RisingEdge(dut.clk)
        await  ClockCycles(dut.clk, 2)

        # check that data is correct
        assert dut.data_out_valid.value == 1
        assert dut.data_out.value == n

        # wait another clock cycle and check that data is no longer valid
        await  ClockCycles(dut.clk, 1)
        assert dut.data_out_valid.value == 0
        assert dut.ready.value == 1

        

        clk_task.cancel()
        dclk_task.cancel()
    

def test_spi_per_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "spi.sv"]
    build_test_args = ["-Wall"]
    parameters = [
        {'DATA_WIDTH': 20, 'NUM_COPI_WIRES':5, 'DATA_CLK_PERIOD': 10},
        {'DATA_WIDTH': 20, 'NUM_COPI_WIRES':5, 'DATA_CLK_PERIOD': 2},
        {'DATA_WIDTH': 271, 'NUM_COPI_WIRES':7, 'DATA_CLK_PERIOD': 2},
        {'DATA_WIDTH': 271, 'NUM_COPI_WIRES':7, 'DATA_CLK_PERIOD': 2.71}
    ]
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "spi_per"
    for p in parameters:
        runner = get_runner(sim)
        runner.build(
            sources=sources,
            hdl_toplevel=hdl_toplevel,
            always=True,
            build_args=build_test_args,
            parameters={'DATA_WIDTH': p['DATA_WIDTH'], 'NUM_COPI_WIRES': p['NUM_COPI_WIRES']},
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
    test_spi_per_runner()
