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
async def test_a(dut):

    DATA_WIDTH = int(dut.DATA_WIDTH.value)
    DATA_BYTES = (DATA_WIDTH + 7) // 8
    BAUD_BIT_PERIOD = int(dut.INPUT_CLOCK_FREQ.value) // int(dut.BAUD_RATE.value)

    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
        

    dut._log.info("Starting...")
    dut._log.info("Holding reset...")
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut.rst.value = 0


    for t in range(10):
        n = randomBinary(DATA_WIDTH)
        dut.din.value = n
        expected = [t] + split(n, 8, DATA_BYTES)
        for i in range(DATA_BYTES+1):
            await FallingEdge(dut.dout) # wait for transaction start
            await ClockCycles(dut.clk, BAUD_BIT_PERIOD // 2) # middle of period
            assert dut.dout.value == 0 # start bit
            byte = 0
            for j in range(8):
                await ClockCycles(dut.clk, BAUD_BIT_PERIOD)
                byte |= int(dut.dout.value) << j
            assert byte == expected[i]
            await ClockCycles(dut.clk, BAUD_BIT_PERIOD)
            assert dut.dout.value == 1 # stop bit



    

def uart_sampler_runner():
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "uart.sv"]
    build_test_args = ["-Wall"]
    parameters = [
        {'DATA_WIDTH': d, 'BAUD_RATE': b}
        for d in [16, 23, 24, 37, 134]
        for b in [10000000, 24242424, 555555]

    ]
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "uart_sampler"
    for p in parameters:
        runner = get_runner(sim)
        runner.build(
            sources=sources,
            hdl_toplevel=hdl_toplevel,
            always=True,
            build_args=build_test_args,
            parameters=p,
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
    uart_sampler_runner()