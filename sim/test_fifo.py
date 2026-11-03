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

queue = []

async def reset(rst,clk):
    """ Helper function to issue a reset signal to our module """
    rst.value = 1
    global queue
    queue = []
    await ClockCycles(clk,3)
    rst.value = 0
    await ClockCycles(clk,2)


async def write(clk, write, command_in, dat):
    write.value = 1
    command_in.value = dat
    if len(queue) < 31:
        queue.append(dat)
    await ClockCycles(clk, 1)
    write.value = 0
    await ClockCycles(clk, 1)

def check(command_out):
    if len(queue) > 0:
        assert command_out.value == queue[0]

async def read(clk, read):
    read.value = 1
    await ClockCycles(clk, 1)
    read.value = 0
    await ClockCycles(clk, 1)
    queue.pop(0)

@cocotb.test()
async def test_tmds(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    # set all inputs to 0
    await reset(dut.rst, dut.clk)
    dut.write.value = 0
    dut.read.value = 0

    # read and write
    # note that pointer is left in offset position
    for i in range(60):
        assert dut.full.value == 0
        assert dut.empty.value == 1
        await write(dut.clk, dut.write, dut.command_in, i)
        assert dut.empty.value == 0
        check(dut.command_out)
        await read(dut.clk, dut.read)


    # write until full
    for i in range(31):
        assert dut.full.value == 0
        await write(dut.clk, dut.write, dut.command_in, i)

    assert dut.full.value == 1

    for i in range(31):
        check(dut.command_out)
        await read(dut.clk, dut.read)
        assert dut.full.value == 0

    assert dut.empty.value == 1

    await reset(dut.rst, dut.clk)

    # write until full
    for i in range(31):
        assert dut.full.value == 0
        await write(dut.clk, dut.write, dut.command_in, i)

    assert dut.full.value == 1

    # don't fully clear
    for i in range(8):
        check(dut.command_out)
        await read(dut.clk, dut.read)
        assert dut.full.value == 0

    await reset(dut.rst, dut.clk)

    # attempt to write past buffer
    for i in range(50):
        await write(dut.clk, dut.write, dut.command_in, i)
        if i >= 30:
            assert dut.full.value == 1
        else:
            assert dut.full.value == 0

    # repeated checks
    for i in range(31):
        check(dut.command_out)
        await ClockCycles(dut.clk, 1)
        check(dut.command_out)
        check(dut.command_out)
        await read(dut.clk, dut.read)
        assert dut.full.value == 0

    assert dut.empty.value == 1

    # continuous write 
    dut.write.value = 1
    for i in range(31):
        val = 29 * i # bigger number
        dut.command_in.value = val
        queue.append(val)
        await ClockCycles(dut.clk, 1)
    dut.write.value = 0

    for i in range(31):
        check(dut.command_out)
        await read(dut.clk, dut.read)
        assert dut.full.value == 0



def test_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [
        proj_path / "hdl" / "command_fifo.sv",
    ]
    build_test_args = ["-Wall"]
    # parameters = {'DEPTH': 32, 'WIDTH': 16}
    parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "command_fifo"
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
