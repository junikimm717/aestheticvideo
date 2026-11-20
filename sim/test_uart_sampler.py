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


@cocotb.test()
async def test_a(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
        

    dut._log.info("Starting...")
    dut._log.info("Holding reset...")
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    await  FallingEdge(dut.clk)
    dut.rst.value = 0
    dut.din.value = 0xABCD

    expected = [0, 0xCD, 0xAB]
    for i in range(3):
        await FallingEdge(dut.dout) # wait for transaction start
        await ClockCycles(dut.clk, 5) # middle of period
        assert dut.dout.value == 0 # start bit
        byte = 0
        for j in range(8):
            await ClockCycles(dut.clk, 10)
            byte |= int(dut.dout.value) << j
        assert byte == expected[i]
        await ClockCycles(dut.clk, 10)
        assert dut.dout.value == 1 # stop bit

    dut.din.value = 0x1234
    expected = [1, 0x34, 0x12]
    for i in range(3):
        await FallingEdge(dut.dout) # wait for transaction start
        await ClockCycles(dut.clk, 5) # middle of period
        assert dut.dout.value == 0 # start bit
        byte = 0
        for j in range(8):
            await ClockCycles(dut.clk, 10)
            byte |= int(dut.dout.value) << j
        assert byte == expected[i]
        await ClockCycles(dut.clk, 10)
        assert dut.dout.value == 1 # stop bit
    
    dut.din.value = 0x6767
    expected = [2, 0x67, 0x67]
    for i in range(3):
        await FallingEdge(dut.dout) # wait for transaction start
        await ClockCycles(dut.clk, 5) # middle of period
        assert dut.dout.value == 0 # start bit
        byte = 0
        for j in range(8):
            await ClockCycles(dut.clk, 10)
            byte |= int(dut.dout.value) << j
        assert byte == expected[i]
        await ClockCycles(dut.clk, 10)
        assert dut.dout.value == 1 # stop bit



    

def uart_sampler_runner():
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "uart.sv"]
    build_test_args = ["-Wall"]
    parameters = [
        {'DATA_WIDTH': 16, 'BAUD_RATE': 10000000}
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