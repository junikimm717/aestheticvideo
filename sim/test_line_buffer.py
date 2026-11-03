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

HRES = 10
VRES = 7



@cocotb.test()
async def test_line_buffer(dut):
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())
    # set all inputs to 0
    dut.data_in_valid.value = 0
    await reset(dut.rst, dut.clk)
    # basic test
    for i in range(HRES * VRES):
        h = i % HRES
        v = i // HRES
        dut.data_in_valid.value = 1
        dut.pixel_data_in.value = i
        dut.h_count_in.value = h
        dut.v_count_in.value = v
        await ClockCycles(dut.clk, 1)
        dut.data_in_valid.value = 0
        async def cb(i, h, v):
            await Timer(1, "ns")
            # assert dut.data_out_valid.value == 0
            await ClockCycles(dut.clk, 1)
            await Timer(1, "ns")
            assert dut.data_out_valid.value == 1
            if i > 31:
                print(i, h, v)
                print(dut.line_buffer_out.value[15:0])
                print(dut.line_buffer_out.value[:])
                assert dut.h_count_out.value == h % HRES
                assert dut.v_count_out.value == (v - 2) % VRES
                assert dut.line_buffer_out.value[15:0] == i - 30
                assert dut.line_buffer_out.value[31:16] == i - 20
                assert dut.line_buffer_out.value[47:32] == i - 10
        cocotb.start_soon(cb(i, h, v))
        await ClockCycles(dut.clk, random.randint(0, 4))

    for i in range(HRES * VRES):
        h = i % HRES
        v = i // HRES
        dut.data_in_valid.value = 1
        dut.pixel_data_in.value = i
        dut.h_count_in.value = h
        dut.v_count_in.value = v
        await ClockCycles(dut.clk, 1)
        dut.data_in_valid.value = 0
        async def cb(i, h, v):
            await Timer(1, "ns")
            # assert dut.data_out_valid.value == 0
            await ClockCycles(dut.clk, 1)
            await Timer(1, "ns")
            assert dut.data_out_valid.value == 1
            if i > 31:
                print(i, h, v)
                print(dut.line_buffer_out.value[15:0])
                print(dut.line_buffer_out.value[:])
                assert dut.h_count_out.value == h % HRES
                assert dut.v_count_out.value == (v - 2) % VRES
                assert dut.line_buffer_out.value[15:0] == i - 30
                assert dut.line_buffer_out.value[31:16] == i - 20
                assert dut.line_buffer_out.value[47:32] == i - 10
        cocotb.start_soon(cb(i, h, v))
        await ClockCycles(dut.clk, 2)


def test_runner():
    """Simulate the counter using the Python runner."""
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "line_buffer.sv", 
               proj_path / "hdl" / "xilinx_true_dual_port_read_first_1_clock_ram.v"]
    build_test_args = ["-Wall"]
    parameters = {'HRES': HRES, 'VRES': VRES} 
    # parameters = {}
    sys.path.append(str(proj_path / "sim"))
    hdl_toplevel = "line_buffer"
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
